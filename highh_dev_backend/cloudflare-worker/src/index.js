import { verifyIdToken } from "web-auth-library/google";
import { getDoc, updateDoc, createDoc, queryEquals, listCollection } from "./firestore.js";
import { sendPushNotification } from "./fcm.js";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS },
  });
}

/**
 * Verifies the Firebase ID token the Flutter app sends in the
 * Authorization header (the same token Firebase Auth already issued at
 * login — nothing changes on the app's login flow, only what happens
 * with the token afterward). Throws a Response-shaped error the router
 * catches, so callers can just `await requireAuth(request, env)` and let
 * a bad/missing token short-circuit straight to a 401.
 */
async function requireAuth(request, env) {
  const authHeader = request.headers.get("Authorization") || "";
  const idToken = authHeader.replace(/^Bearer\s+/i, "");
  if (!idToken) {
    throw json({ error: "Missing Authorization header." }, 401);
  }
  try {
    const payload = await verifyIdToken({
      idToken,
      credentials: env.GOOGLE_SERVICE_ACCOUNT_JSON,
    });
    return payload.sub || payload.user_id;
  } catch (err) {
    throw json({ error: `Invalid or expired token: ${err.message}` }, 401);
  }
}

/**
 * Same token verification as requireAuth, but for the admin/company-side
 * routes below — additionally requires the `admin: true` custom claim
 * (set once via `admin.auth().setCustomUserClaims(uid, { admin: true })`
 * through admin-cli or the Firebase console, same as before). A client
 * account without that claim gets a 403, not access to another client's
 * data — this is the boundary between the client app and the admin
 * dashboard being the same codebase but genuinely separate access.
 */
async function requireAdmin(request, env) {
  const authHeader = request.headers.get("Authorization") || "";
  const idToken = authHeader.replace(/^Bearer\s+/i, "");
  if (!idToken) {
    throw json({ error: "Missing Authorization header." }, 401);
  }
  let payload;
  try {
    payload = await verifyIdToken({ idToken, credentials: env.GOOGLE_SERVICE_ACCOUNT_JSON });
  } catch (err) {
    throw json({ error: `Invalid or expired token: ${err.message}` }, 401);
  }
  if (payload.admin !== true) {
    throw json({ error: "Admin access required." }, 403);
  }
  return payload.sub || payload.user_id;
}

// ============================================================
// CLIENT-CALLABLE ROUTES (Firebase ID token required)
// ============================================================

async function handleApproveMilestone(request, env) {
  const uid = await requireAuth(request, env);
  const { projectId, milestoneIndex } = await request.json();

  if (!projectId || typeof milestoneIndex !== "number") {
    return json({ error: "projectId and milestoneIndex are required." }, 400);
  }

  const client = await getDoc(env, `clients/${uid}`);
  if (!client || !(client.projectIds || []).includes(projectId)) {
    return json({ error: "You do not have access to this project." }, 403);
  }

  const project = await getDoc(env, `projects/${projectId}`);
  if (!project) return json({ error: "Project not found." }, 404);

  const milestones = project.milestones || [];
  if (milestoneIndex < 0 || milestoneIndex >= milestones.length) {
    return json({ error: "Invalid milestone index." }, 400);
  }
  if (!milestones[milestoneIndex].done) {
    return json({ error: "This milestone isn't marked complete yet." }, 400);
  }

  milestones[milestoneIndex] = {
    ...milestones[milestoneIndex],
    approved: true,
    approvedAt: new Date(),
  };

  await updateDoc(env, `projects/${projectId}`, { milestones });
  return json({ success: true });
}

async function handleSubmitFeedback(request, env) {
  const uid = await requireAuth(request, env);
  const { projectId, rating, comment } = await request.json();

  if (!projectId || typeof rating !== "number" || rating < 1 || rating > 5) {
    return json({ error: "projectId and a rating (1-5) are required." }, 400);
  }

  const client = await getDoc(env, `clients/${uid}`);
  if (!client || !(client.projectIds || []).includes(projectId)) {
    return json({ error: "You do not have access to this project." }, 403);
  }

  const project = await getDoc(env, `projects/${projectId}`);
  if (!project) return json({ error: "Project not found." }, 404);
  if (project.stage !== "delivered") {
    return json({ error: "Feedback can only be left once a project is delivered." }, 400);
  }

  const feedback = { rating, comment: comment || "", submittedAt: new Date() };
  await updateDoc(env, `projects/${projectId}`, { feedback });

  if (rating >= 4) {
    await createDoc(env, "testimonials", {
      clientName: client.name,
      companyName: client.companyName || "",
      rating,
      comment: comment || "",
      createdAt: new Date(),
    });
  }

  return json({ success: true });
}

async function handleGetChatToken(request, env) {
  const uid = await requireAuth(request, env);

  const cred = await getDoc(env, `clients/${uid}/private/credentials`);
  if (!cred || !cred.chatUsername || !cred.chatPassword) {
    return json({ error: "Chat isn't set up for this account yet." }, 412);
  }

  const chatBackendUrl = (env.CHAT_BACKEND_URL || "").replace(/\/$/, "");
  if (!chatBackendUrl) {
    return json({ error: "CHAT_BACKEND_URL isn't configured." }, 500);
  }

  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 8000);
  let loginRes;
  try {
    loginRes = await fetch(`${chatBackendUrl}/api/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ username: cred.chatUsername, password: cred.chatPassword }),
      signal: controller.signal,
    });
  } catch (err) {
    return json({ error: `Could not reach chat server: ${err.message}` }, 502);
  } finally {
    clearTimeout(timeoutId);
  }

  if (!loginRes.ok) {
    return json({ error: `Chat server login failed (${loginRes.status}).` }, 502);
  }

  const loginData = await loginRes.json();
  const token = loginData.token || loginData.access_token || loginData.jwt;
  if (!token) return json({ error: "Chat server didn't return a token." }, 502);

  const client = await getDoc(env, `clients/${uid}`);
  return json({
    token,
    userId: client?.chatUserId || null,
    conversationId: client?.chatConversationId || null,
  });
}

// ============================================================
// ADMIN ROUTES (admin: true custom claim required — this is the
// "company side" of the app, a genuinely separate access boundary from
// the client-callable routes above, not just a different screen)
// ============================================================

async function handleAdminListClients(request, env) {
  await requireAdmin(request, env);
  const clients = await listCollection(env, "clients");
  // Trim to what a client-list screen actually needs — no need to ship
  // referral codes, fcmTokens, etc. down to the admin app for a list view.
  return json({
    clients: clients.map((c) => ({
      id: c.id,
      name: c.data.name,
      companyName: c.data.companyName,
      projectIds: c.data.projectIds || [],
    })),
  });
}

async function handleAdminGetProject(request, env) {
  await requireAdmin(request, env);
  const { searchParams } = new URL(request.url);
  const projectId = searchParams.get("projectId");
  if (!projectId) return json({ error: "projectId query param is required." }, 400);

  const project = await getDoc(env, `projects/${projectId}`);
  if (!project) return json({ error: "Project not found." }, 404);
  return json({ id: projectId, ...project });
}

async function handleAdminUpdateProjectStatus(request, env) {
  await requireAdmin(request, env);
  const { projectId, stage, progressPercent } = await request.json();
  if (!projectId) return json({ error: "projectId is required." }, 400);

  const update = {};
  if (stage) update.stage = stage;
  if (typeof progressPercent === "number") update.progressPercent = progressPercent;
  if (Object.keys(update).length === 0) {
    return json({ error: "Provide stage and/or progressPercent." }, 400);
  }

  await updateDoc(env, `projects/${projectId}`, update);

  // Notify the client the same way admin-cli does — this is the
  // "company side" doing the exact same action a CLI command would, just
  // from the app instead of a terminal.
  const project = await getDoc(env, `projects/${projectId}`);
  if (project?.clientId) {
    const client = await getDoc(env, `clients/${project.clientId}`);
    if (client?.fcmToken) {
      try {
        await sendPushNotification(env, {
          token: client.fcmToken,
          title: project.title || "Project update",
          body: stage ? `Your project moved to: ${stage}` : "Your project has a new update.",
        });
      } catch (err) {
        console.error("Push send failed:", err.message);
      }
    }
  }

  return json({ success: true });
}

async function handleAdminPostUpdate(request, env) {
  await requireAdmin(request, env);
  const { projectId, message } = await request.json();
  if (!projectId || !message) return json({ error: "projectId and message are required." }, 400);

  const project = await getDoc(env, `projects/${projectId}`);
  if (!project) return json({ error: "Project not found." }, 404);

  const updates = project.updates || [];
  updates.push({ message, timestamp: new Date() });
  await updateDoc(env, `projects/${projectId}`, { updates });

  if (project.clientId) {
    const client = await getDoc(env, `clients/${project.clientId}`);
    if (client?.fcmToken) {
      try {
        await sendPushNotification(env, {
          token: client.fcmToken,
          title: project.title || "Project update",
          body: message.length > 120 ? `${message.slice(0, 117)}...` : message,
        });
      } catch (err) {
        console.error("Push send failed:", err.message);
      }
    }
  }

  return json({ success: true });
}

// ============================================================
// SHARED-SECRET ROUTES (no Firebase Auth session — called from
// admin-cli / the browser chat console / Razorpay directly)
// ============================================================

/**
 * Replaces what used to be the onProjectUpdated Firestore trigger. Cloud
 * Functions can subscribe to "a document changed" events directly;
 * Cloudflare Workers have no equivalent (nothing here can watch
 * Firestore for changes on its own) — so instead, admin-cli explicitly
 * calls this right after writing a stage/progress change or posting an
 * update, the same way it already does for chat messages.
 */
async function handleNotifyProjectUpdate(request, env) {
  const { projectId, message, secret } = await request.json();
  const expected = env.ADMIN_NOTIFY_SECRET;

  if (!expected) return json({ error: "ADMIN_NOTIFY_SECRET isn't configured." }, 500);
  if (!secret || secret !== expected) return json({ error: "Unauthorized" }, 401);
  if (!projectId || !message) {
    return json({ error: "projectId and message are required." }, 400);
  }

  const project = await getDoc(env, `projects/${projectId}`);
  if (!project || !project.clientId) {
    return json({ notified: false, reason: "Project or its owning client not found." });
  }

  const client = await getDoc(env, `clients/${project.clientId}`);
  const token = client?.fcmToken;
  if (!token) {
    return json({ notified: false, reason: "Client has no push token registered yet." });
  }

  try {
    await sendPushNotification(env, {
      token,
      title: project.title || "Project update",
      body: message.length > 120 ? `${message.slice(0, 117)}...` : message,
    });
    return json({ notified: true });
  } catch (err) {
    console.error("Push send failed:", err.message);
    return json({ notified: false, reason: err.message });
  }
}

async function handleNotifyChatMessage(request, env) {
  const { conversationId, message, secret } = await request.json();
  const expected = env.ADMIN_NOTIFY_SECRET;

  if (!expected) return json({ error: "ADMIN_NOTIFY_SECRET isn't configured." }, 500);
  if (!secret || secret !== expected) return json({ error: "Unauthorized" }, 401);
  if (!conversationId || !message) {
    return json({ error: "conversationId and message are required." }, 400);
  }

  const matches = await queryEquals(env, "clients", "chatConversationId", conversationId);
  if (matches.length === 0) {
    return json({ notified: false, reason: "No client found for this conversation." });
  }

  const token = matches[0].data.fcmToken;
  if (!token) {
    return json({ notified: false, reason: "Client has no push token registered yet." });
  }

  try {
    await sendPushNotification(env, {
      token,
      title: "New message from highh",
      body: message.length > 120 ? `${message.slice(0, 117)}...` : message,
    });
    return json({ notified: true });
  } catch (err) {
    console.error("Push send failed:", err.message);
    return json({ notified: false, reason: err.message });
  }
}

async function handleRazorpayWebhook(request, env) {
  const rawBody = await request.text();
  const signature = request.headers.get("x-razorpay-signature");
  const webhookSecret = env.RAZORPAY_WEBHOOK_SECRET;

  if (!webhookSecret) return json({ error: "Server not configured" }, 500);
  if (!signature) return json({ error: "Missing signature" }, 400);

  const expectedSignature = await hmacSha256Hex(webhookSecret, rawBody);
  if (expectedSignature !== signature) {
    console.error("Razorpay webhook signature mismatch — request rejected.");
    return json({ error: "Invalid signature" }, 400);
  }

  const body = JSON.parse(rawBody);
  if (body.event !== "payment_link.paid") {
    return json({ ok: true, handled: false });
  }

  try {
    const paymentLink = body.payload.payment_link.entity;
    const payment = body.payload.payment.entity;
    const projectId = paymentLink.notes && paymentLink.notes.project_id;

    if (!projectId) {
      console.warn("payment_link.paid webhook has no project_id note.");
      return json({ ok: true, skipped: "no project_id note" });
    }

    const alreadyProcessed = await getDoc(env, `processedPayments/${payment.id}`);
    if (alreadyProcessed) {
      return json({ ok: true, skipped: "already processed" });
    }

    const project = await getDoc(env, `projects/${projectId}`);
    if (!project) {
      console.warn(`payment_link.paid webhook for unknown project ${projectId}`);
      return json({ ok: true, skipped: "project not found" });
    }

    const existingInvoice = project.invoice || {
      totalAmount: 0,
      paidAmount: 0,
      status: "unpaid",
      currency: "INR",
    };
    const paidNow = (payment.amount || 0) / 100;
    const newPaidAmount = (existingInvoice.paidAmount || 0) + paidNow;
    const totalAmount = existingInvoice.totalAmount || newPaidAmount;
    const status = newPaidAmount >= totalAmount ? "paid" : "partial";

    const updates = project.updates || [];
    updates.push({
      message: `Payment received: ${existingInvoice.currency || "INR"} ${paidNow.toFixed(0)}`,
      timestamp: new Date(),
    });

    await updateDoc(env, `projects/${projectId}`, {
      invoice: { ...existingInvoice, paidAmount: newPaidAmount, status },
      updates,
    });

    await updateDoc(env, `processedPayments/${payment.id}`, {
      projectId,
      amount: paidNow,
      processedAt: new Date(),
    });

    return json({ ok: true });
  } catch (err) {
    console.error("razorpayWebhook processing failed:", err.message);
    return new Response("Internal error - please retry", { status: 500 });
  }
}

async function hmacSha256Hex(secret, message) {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(message));
  return [...new Uint8Array(signature)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// ============================================================
// ROUTER
// ============================================================

/**
 * A quick "is this actually working" check — no auth needed, safe to
 * hit from a browser or curl. Confirms the service account can really
 * reach Firestore (not just that the secret exists — a malformed key
 * would still "exist" but fail here) and that the other required
 * secrets are set, without exposing their values.
 */
async function handleHealth(request, env) {
  const checks = {};

  try {
    // A harmless read — this collection may be empty, that's fine, we're
    // only checking that the request itself succeeds (auth + network).
    await getDoc(env, "portfolio/__healthcheck__");
    checks.firestore = "ok";
  } catch (err) {
    checks.firestore = `failed: ${err.message}`;
  }

  checks.chatBackendUrlConfigured = Boolean(env.CHAT_BACKEND_URL);
  checks.adminNotifySecretConfigured = Boolean(env.ADMIN_NOTIFY_SECRET);
  checks.razorpaySecretConfigured = Boolean(env.RAZORPAY_WEBHOOK_SECRET);

  const healthy = checks.firestore === "ok";
  return json({ healthy, checks }, healthy ? 200 : 500);
}

const ROUTES = {
  "/approveMilestone": handleApproveMilestone,
  "/submitFeedback": handleSubmitFeedback,
  "/getChatToken": handleGetChatToken,
  "/notifyChatMessage": handleNotifyChatMessage,
  "/notifyProjectUpdate": handleNotifyProjectUpdate,
  "/razorpayWebhook": handleRazorpayWebhook,
  "/adminUpdateProjectStatus": handleAdminUpdateProjectStatus,
  "/adminPostUpdate": handleAdminPostUpdate,
};

const GET_ROUTES = {
  "/health": handleHealth,
  "/adminListClients": handleAdminListClients,
  "/adminGetProject": handleAdminGetProject,
};

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const { pathname } = new URL(request.url);

    if (request.method === "GET") {
      const getHandler = GET_ROUTES[pathname];
      if (!getHandler) return json({ error: "Not found" }, 404);
      try {
        return await getHandler(request, env);
      } catch (err) {
        // requireAuth/requireAdmin throw a pre-built Response for
        // auth failures (401/403) — without this check, those would be
        // masked as a generic 500, hiding exactly why the request failed.
        if (err instanceof Response) return err;
        console.error(`Unhandled error in ${pathname}:`, err.message);
        return json({ error: "Internal server error" }, 500);
      }
    }

    if (request.method !== "POST") {
      return json({ error: "Method not allowed" }, 405);
    }

    const handler = ROUTES[pathname];
    if (!handler) return json({ error: "Not found" }, 404);

    try {
      return await handler(request, env);
    } catch (err) {
      // requireAuth throws a pre-built Response for auth failures —
      // anything else is unexpected and worth a 500 + log.
      if (err instanceof Response) return err;
      console.error(`Unhandled error in ${pathname}:`, err.message);
      return json({ error: "Internal server error" }, 500);
    }
  },
};
