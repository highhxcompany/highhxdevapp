import { getAccessToken } from "web-auth-library/google";

/**
 * Firestore has no client library that runs in Cloudflare Workers (the
 * official SDKs need Node.js/gRPC, which Workers' runtime doesn't
 * support) — so this talks to Firestore's REST API directly, using
 * web-auth-library to exchange the service account key for a short-lived
 * Google OAuth access token (Web Crypto API under the hood, no Node
 * crypto needed).
 *
 * REST Firestore documents are NOT plain JSON — every field is wrapped
 * in a type tag, e.g. {"stringValue": "x"} or {"integerValue": "5"}
 * (integers are transmitted as strings). The functions below convert
 * to/from that shape so the rest of this codebase can work with plain
 * JS objects, matching how the Admin SDK behaved.
 */

async function getAccessTokenForFirestore(env) {
  return getAccessToken({
    credentials: env.GOOGLE_SERVICE_ACCOUNT_JSON,
    scope: "https://www.googleapis.com/auth/datastore",
  });
}

function toFirestoreValue(value) {
  if (value === null || value === undefined) return { nullValue: null };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") {
    return Number.isInteger(value) ? { integerValue: String(value) } : { doubleValue: value };
  }
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(toFirestoreValue) } };
  }
  if (typeof value === "object") {
    const fields = {};
    for (const [k, v] of Object.entries(value)) fields[k] = toFirestoreValue(v);
    return { mapValue: { fields } };
  }
  throw new Error(`Unsupported value type for Firestore: ${typeof value}`);
}

function fromFirestoreValue(value) {
  if (!value) return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return parseInt(value.integerValue, 10);
  if ("doubleValue" in value) return value.doubleValue;
  if ("booleanValue" in value) return value.booleanValue;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("mapValue" in value) return fromFirestoreFields(value.mapValue.fields || {});
  if ("arrayValue" in value) return (value.arrayValue.values || []).map(fromFirestoreValue);
  return null;
}

function fromFirestoreFields(fields) {
  const result = {};
  for (const [k, v] of Object.entries(fields || {})) result[k] = fromFirestoreValue(v);
  return result;
}

async function firestoreFetch(env, pathAndQuery, options = {}) {
  const accessToken = await getAccessTokenForFirestore(env);
  const url = `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${pathAndQuery}`;
  return fetch(url, {
    ...options,
    headers: {
      ...(options.headers || {}),
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
  });
}

/** Reads a document. Returns null if it doesn't exist (not an error). */
export async function getDoc(env, path) {
  const res = await firestoreFetch(env, path);
  if (res.status === 404) return null;
  if (!res.ok) throw new Error(`Firestore GET ${path} failed (${res.status}): ${await res.text()}`);
  const data = await res.json();
  return fromFirestoreFields(data.fields || {});
}

/**
 * Partially updates a document — ONLY the fields passed here, leaving
 * everything else untouched. Firestore's REST PATCH replaces the whole
 * document unless you pass updateMask.fieldPaths for exactly the fields
 * you're changing; forgetting this would silently wipe every field you
 * didn't include, so every caller in this codebase goes through this
 * helper rather than calling firestoreFetch directly for writes.
 */
export async function updateDoc(env, path, partialFields) {
  const fieldNames = Object.keys(partialFields);
  const maskParams = fieldNames.map((f) => `updateMask.fieldPaths=${encodeURIComponent(f)}`).join("&");
  const fields = {};
  for (const [k, v] of Object.entries(partialFields)) fields[k] = toFirestoreValue(v);

  const res = await firestoreFetch(env, `${path}?${maskParams}`, {
    method: "PATCH",
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw new Error(`Firestore PATCH ${path} failed (${res.status}): ${await res.text()}`);
  return fromFirestoreFields((await res.json()).fields || {});
}

/** Creates a new document with an auto-generated ID in a collection. */
export async function createDoc(env, collectionPath, data) {
  const fields = {};
  for (const [k, v] of Object.entries(data)) fields[k] = toFirestoreValue(v);
  const res = await firestoreFetch(env, collectionPath, {
    method: "POST",
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) {
    throw new Error(`Firestore POST ${collectionPath} failed (${res.status}): ${await res.text()}`);
  }
  return res.json();
}

/**
 * Runs a simple equality query — the only query shape this codebase
 * actually needs (e.g. "find the client whose chatConversationId is X").
 * Uses Firestore's :runQuery endpoint with a structured query.
 */
export async function queryEquals(env, collectionId, fieldName, value, limit = 1) {
  const accessToken = await getAccessTokenForFirestore(env);
  const url = `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents:runQuery`;
  const body = {
    structuredQuery: {
      from: [{ collectionId }],
      where: {
        fieldFilter: {
          field: { fieldPath: fieldName },
          op: "EQUAL",
          value: toFirestoreValue(value),
        },
      },
      limit,
    },
  };
  const res = await fetch(url, {
    method: "POST",
    headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) {
    throw new Error(`Firestore query on ${collectionId} failed (${res.status}): ${await res.text()}`);
  }
  const rows = await res.json();
  // :runQuery returns one JSON object per matched row (or an empty
  // `{readTime}`-only object when there's no match) — filter those out.
  return rows
    .filter((r) => r.document)
    .map((r) => ({
      id: r.document.name.split("/").pop(),
      data: fromFirestoreFields(r.document.fields || {}),
    }));
}

/**
 * Lists documents in a collection (used for the admin dashboard's client
 * list — small collections only; this isn't paginated beyond Firestore's
 * own default page size, which is plenty for a client roster).
 */
export async function listCollection(env, collectionPath) {
  const res = await firestoreFetch(env, collectionPath);
  if (!res.ok) {
    throw new Error(`Firestore LIST ${collectionPath} failed (${res.status}): ${await res.text()}`);
  }
  const data = await res.json();
  return (data.documents || []).map((doc) => ({
    id: doc.name.split("/").pop(),
    data: fromFirestoreFields(doc.fields || {}),
  }));
}

export { fromFirestoreFields, toFirestoreValue };
