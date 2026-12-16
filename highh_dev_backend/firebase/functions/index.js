/**
 * SUPERSEDED — the routes an app/admin-cli actually call (getChatToken,
 * approveMilestone, submitFeedback, notifyChatMessage,
 * notifyProjectUpdate, razorpayWebhook) now live in cloudflare-worker/
 * instead. That avoids Cloud Functions' setup surface (billing account,
 * service account juggling, App Check console steps) for the parts of
 * this app that used to need it — Firestore and Firebase Auth are
 * unaffected and still work exactly as before.
 *
 * This file is left in place, not deleted, in case you'd rather run
 * Cloud Functions instead of Cloudflare Workers, or want a reference —
 * but nothing in the Flutter app or admin-cli calls these anymore.
 * The admin-only functions below (createClientAccount, etc.) were never
 * actually called by anything either — admin-cli always talked to
 * Firestore/Auth directly via the Admin SDK, not through these.
 */

const { onCall, HttpsError, onRequest } = require("firebase-functions/v2/https");
const { onDocumentCreated, onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { setGlobalOptions } = require("firebase-functions/v2");
const admin = require("firebase-admin");
const crypto = require("crypto");

// Functions default to us-central1 if unset — for an India-based
// operation with India-based clients, that's an extra ~200-250ms of
// round-trip latency on every single call (milestone approval, feedback,
// admin actions) for no reason. Change this if you're not India-based.
setGlobalOptions({ region: "asia-south1" });

admin.initializeApp();
const db = admin.firestore();
const auth = admin.auth();
const messaging = admin.messaging();

/**
 * Every admin-only function checks this first. Set the custom claim once,
 * from a trusted environment, e.g.:
 *
 *   admin.auth().setCustomUserClaims(uid, { admin: true })
 *
 * Do this for your own founder/admin account only — never expose a path
 * that lets anyone set this claim on themselves.
 */
function assertIsAdmin(request) {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError(
      "permission-denied",
      "Only highh dev admins can perform this action."
    );
  }
}

/** Verifies the caller is a logged-in client who owns the given project. */
async function assertClientOwnsProject(request, projectId) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "You must be logged in.");
  }
  const clientDoc = await db.collection("clients").doc(request.auth.uid).get();
  if (!clientDoc.exists) {
    throw new HttpsError("permission-denied", "No client record found.");
  }
  const projectIds = clientDoc.data().projectIds || [];
  if (!projectIds.includes(projectId)) {
    throw new HttpsError("permission-denied", "You do not have access to this project.");
  }
  return clientDoc;
}

function randomSuffix() {
  return Math.floor(100 + Math.random() * 900);
}

function slug(input) {
  return (input || "").toLowerCase().replace(/[^a-z0-9]/g, "").slice(0, 20);
}

function generateReferralCode(name) {
  return `${slug(name).slice(0, 6).toUpperCase()}${randomSuffix()}`;
}

// ============================================================
// ADMIN-ONLY FUNCTIONS
// ============================================================

/**
 * Creates a client login and their first project. Clients never
 * self-register — an admin (you) calls this once per new client, then
 * hands them the returned loginId + password.
 *
 * Input: { name, companyName, email, password, projectTitle, description, expectedDelivery }
 * Output: { clientId, loginId, password, referralCode }
 */
exports.createClientAccount = onCall(async (request) => {
  assertIsAdmin(request);

  const { name, companyName, email, password, projectTitle, description, expectedDelivery } =
    request.data;

  if (!name || !password || !projectTitle) {
    throw new HttpsError("invalid-argument", "name, password, and projectTitle are required.");
  }

  const loginId = slug(companyName || name) + randomSuffix();
  const internalEmail = `${loginId}@clients.highhdev.app`;

  const userRecord = await auth.createUser({
    email: internalEmail,
    password,
    displayName: name,
  });

  const projectRef = db.collection("projects").doc();
  await projectRef.set({
    clientId: userRecord.uid,
    title: projectTitle,
    description: description || "",
    startDate: admin.firestore.FieldValue.serverTimestamp(),
    expectedDelivery: expectedDelivery ? new Date(expectedDelivery) : null,
    stage: "planning",
    progressPercent: 0,
    milestones: [],
    updates: [],
    invoice: { totalAmount: 0, paidAmount: 0, status: "unpaid", paymentLink: null, currency: "INR" },
  });

  const referralCode = generateReferralCode(name);

  await db.collection("clients").doc(userRecord.uid).set({
    name,
    companyName: companyName || "",
    email: email || "",
    projectIds: [projectRef.id],
    fcmToken: null,
    referralCode,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  return { clientId: userRecord.uid, loginId, password, referralCode, projectId: projectRef.id };
});

/**
 * Adds an additional project to an existing client (multi-project support).
 * Input: { clientId, projectTitle, description, expectedDelivery }
 */
exports.addProjectToClient = onCall(async (request) => {
  assertIsAdmin(request);
  const { clientId, projectTitle, description, expectedDelivery } = request.data;

  if (!clientId || !projectTitle) {
    throw new HttpsError("invalid-argument", "clientId and projectTitle are required.");
  }

  const clientRef = db.collection("clients").doc(clientId);
  const clientDoc = await clientRef.get();
  if (!clientDoc.exists) {
    throw new HttpsError("not-found", "Client not found.");
  }

  const projectRef = db.collection("projects").doc();
  await projectRef.set({
    clientId,
    title: projectTitle,
    description: description || "",
    startDate: admin.firestore.FieldValue.serverTimestamp(),
    expectedDelivery: expectedDelivery ? new Date(expectedDelivery) : null,
    stage: "planning",
    progressPercent: 0,
    milestones: [],
    updates: [],
    invoice: { totalAmount: 0, paidAmount: 0, status: "unpaid", paymentLink: null, currency: "INR" },
  });

  await clientRef.update({
    projectIds: admin.firestore.FieldValue.arrayUnion(projectRef.id),
  });

  return { projectId: projectRef.id };
});

/**
 * Updates a project's stage and/or progress percent. Triggers a push
 * notification to the client (see onProjectUpdated below).
 * Input: { projectId, stage?, progressPercent? }
 */
exports.updateProjectStatus = onCall(async (request) => {
  assertIsAdmin(request);
  const { projectId, stage, progressPercent } = request.data;

  if (!projectId) {
    throw new HttpsError("invalid-argument", "projectId is required.");
  }

  const update = {};
  if (stage) update.stage = stage;
  if (typeof progressPercent === "number") update.progressPercent = progressPercent;

  if (Object.keys(update).length === 0) {
    throw new HttpsError("invalid-argument", "Provide stage and/or progressPercent.");
  }

  await db.collection("projects").doc(projectId).update(update);
  return { success: true };
});

/**
 * Adds a milestone to a project.
 * Input: { projectId, title, done, date? }
 */
exports.addMilestone = onCall(async (request) => {
  assertIsAdmin(request);
  const { projectId, title, done, date } = request.data;

  if (!projectId || !title) {
    throw new HttpsError("invalid-argument", "projectId and title are required.");
  }

  const milestone = {
    title,
    done: !!done,
    date: date ? admin.firestore.Timestamp.fromDate(new Date(date)) : null,
    approved: false,
    approvedAt: null,
  };

  await db.collection("projects").doc(projectId).update({
    milestones: admin.firestore.FieldValue.arrayUnion(milestone),
  });

  return { success: true };
});

/**
 * Posts a timestamped update note to a project's feed. Triggers a push
 * notification to the client.
 * Input: { projectId, message }
 */
exports.postProjectUpdate = onCall(async (request) => {
  assertIsAdmin(request);
  const { projectId, message } = request.data;

  if (!projectId || !message) {
    throw new HttpsError("invalid-argument", "projectId and message are required.");
  }

  await db.collection("projects").doc(projectId).update({
    updates: admin.firestore.FieldValue.arrayUnion({
      message,
      timestamp: admin.firestore.Timestamp.now(),
    }),
  });

  return { success: true };
});

/**
 * Sets or updates a project's invoice details.
 * Input: { projectId, totalAmount?, paidAmount?, status?, paymentLink?, currency? }
 */
exports.setInvoice = onCall(async (request) => {
  assertIsAdmin(request);
  const { projectId, totalAmount, paidAmount, status, paymentLink, currency } = request.data;

  if (!projectId) {
    throw new HttpsError("invalid-argument", "projectId is required.");
  }

  const projectRef = db.collection("projects").doc(projectId);
  const doc = await projectRef.get();
  if (!doc.exists) {
    throw new HttpsError("not-found", "Project not found.");
  }

  const existing = doc.data().invoice || { totalAmount: 0, paidAmount: 0, status: "unpaid", currency: "INR" };
  const invoice = {
    totalAmount: typeof totalAmount === "number" ? totalAmount : existing.totalAmount,
    paidAmount: typeof paidAmount === "number" ? paidAmount : existing.paidAmount,
    status: status || existing.status,
    paymentLink: paymentLink !== undefined ? paymentLink : (existing.paymentLink || null),
    currency: currency || existing.currency || "INR",
  };

  await projectRef.update({ invoice });
  return { success: true };
});

/**
 * Records an uploaded deliverable's metadata against a project.
 * The actual file upload to Storage happens in the admin CLI; this just
 * writes the Firestore record the client's Files tab reads.
 * Input: { projectId, name, url, sizeBytes }
 */
exports.recordProjectFile = onCall(async (request) => {
  assertIsAdmin(request);
  const { projectId, name, url, sizeBytes } = request.data;

  if (!projectId || !name || !url) {
    throw new HttpsError("invalid-argument", "projectId, name, and url are required.");
  }

  await db.collection("projects").doc(projectId).collection("files").add({
    name,
    url,
    sizeBytes: sizeBytes || 0,
    uploadedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  return { success: true };
});

/**
 * Deletes a client account and revokes their login entirely.
 * Input: { clientId }
 */
exports.deleteClientAccount = onCall(async (request) => {
  assertIsAdmin(request);
  const { clientId } = request.data;

  if (!clientId) {
    throw new HttpsError("invalid-argument", "clientId is required.");
  }

  await auth.deleteUser(clientId);
  // Firestore doesn't cascade-delete subcollections when you delete a
  // parent doc — clean up the private credentials subdoc explicitly.
  await db.collection("clients").doc(clientId).collection("private").doc("credentials").delete();
  await db.collection("clients").doc(clientId).delete();

  return { success: true };
});

// ============================================================
// CLIENT-CALLABLE FUNCTIONS (auth required, ownership verified server-side)
// ============================================================

/**
 * Logs the calling client into chat_backend and returns a fresh token —
 * without the client ever holding the underlying chat_backend password.
 *
 * The credential lives in clients/{uid}/private/credentials, a
 * subcollection document that firestore.rules blocks ALL client access
 * to (read and write) — only this function, running with Admin SDK
 * trust, can read it. The client authenticates to *this* function with
 * their normal Firebase session (already proven at login), and gets back
 * a chat_backend JWT for that session only.
 *
 * Input: (none — uses request.auth.uid)
 * Output: { token, userId, conversationId }
 */
exports.getChatToken = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "You must be logged in.");
  }
  const uid = request.auth.uid;

  const credDoc = await db.collection("clients").doc(uid).collection("private").doc("credentials").get();
  if (!credDoc.exists) {
    throw new HttpsError("failed-precondition", "Chat isn't set up for this account yet.");
  }
  const { chatUsername, chatPassword } = credDoc.data();
  if (!chatUsername || !chatPassword) {
    throw new HttpsError("failed-precondition", "Chat isn't set up for this account yet.");
  }

  const chatBackendUrl = (process.env.CHAT_BACKEND_URL || "").replace(/\/$/, "");
  if (!chatBackendUrl) {
    throw new HttpsError("failed-precondition", "CHAT_BACKEND_URL isn't configured on the server.");
  }

  let loginRes;
  try {
    // Explicit timeout — without this, a hung connection to chat_backend
    // (network partition, firewall silently dropping packets) would hang
    // until the platform's own ~60s function timeout, wasting execution
    // time and leaving the client waiting far longer than necessary for
    // what should be a fast failure.
    const controller = new AbortController();
    const timeoutId = setTimeout(() => controller.abort(), 8000);
    try {
      loginRes = await fetch(`${chatBackendUrl}/api/auth/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ username: chatUsername, password: chatPassword }),
        signal: controller.signal,
      });
    } finally {
      clearTimeout(timeoutId);
    }
  } catch (err) {
    if (err.name === "AbortError") {
      throw new HttpsError("deadline-exceeded", "Chat server took too long to respond.");
    }
    throw new HttpsError("unavailable", `Could not reach chat server: ${err.message}`);
  }

  if (!loginRes.ok) {
    throw new HttpsError("internal", `Chat server login failed (${loginRes.status}).`);
  }

  const loginData = await loginRes.json();
  const token = loginData.token || loginData.access_token || loginData.jwt;
  if (!token) {
    throw new HttpsError("internal", "Chat server didn't return a token.");
  }

  const clientDoc = await db.collection("clients").doc(uid).get();
  const clientData = clientDoc.exists ? clientDoc.data() : {};

  return {
    token,
    userId: clientData.chatUserId || null,
    conversationId: clientData.chatConversationId || null,
  };
});

/**
 * A client approves a milestone that's marked done. Timestamped and
 * logged server-side — the client can never mark a milestone done
 * themselves, only approve one the admin already completed.
 * Input: { projectId, milestoneIndex }
 */
exports.approveMilestone = onCall(async (request) => {
  const { projectId, milestoneIndex } = request.data;
  if (!projectId || typeof milestoneIndex !== "number") {
    throw new HttpsError("invalid-argument", "projectId and milestoneIndex are required.");
  }
  await assertClientOwnsProject(request, projectId);

  const projectRef = db.collection("projects").doc(projectId);
  const doc = await projectRef.get();
  if (!doc.exists) {
    throw new HttpsError("not-found", "Project not found.");
  }

  const milestones = doc.data().milestones || [];
  if (milestoneIndex < 0 || milestoneIndex >= milestones.length) {
    throw new HttpsError("out-of-range", "Invalid milestone index.");
  }
  if (!milestones[milestoneIndex].done) {
    throw new HttpsError("failed-precondition", "This milestone isn't marked complete yet.");
  }

  milestones[milestoneIndex] = {
    ...milestones[milestoneIndex],
    approved: true,
    approvedAt: admin.firestore.Timestamp.now(),
  };

  await projectRef.update({ milestones });
  return { success: true };
});

/**
 * A client submits a rating + comment once their project is delivered.
 * Also publishes to the public testimonials collection when rating >= 4.
 * Input: { projectId, rating, comment }
 */
exports.submitFeedback = onCall(async (request) => {
  const { projectId, rating, comment } = request.data;
  if (!projectId || typeof rating !== "number" || rating < 1 || rating > 5) {
    throw new HttpsError("invalid-argument", "projectId and a rating (1-5) are required.");
  }
  const clientDoc = await assertClientOwnsProject(request, projectId);

  const projectRef = db.collection("projects").doc(projectId);
  const doc = await projectRef.get();
  if (!doc.exists) {
    throw new HttpsError("not-found", "Project not found.");
  }
  if (doc.data().stage !== "delivered") {
    throw new HttpsError("failed-precondition", "Feedback can only be left once a project is delivered.");
  }

  const feedback = {
    rating,
    comment: comment || "",
    submittedAt: admin.firestore.Timestamp.now(),
  };

  await projectRef.update({ feedback });

  if (rating >= 4) {
    await db.collection("testimonials").add({
      clientName: clientDoc.data().name,
      companyName: clientDoc.data().companyName || "",
      rating,
      comment: comment || "",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }

  return { success: true };
});

// ============================================================
// TRIGGERS
// ============================================================

/**
 * Fires whenever a project doc changes. Sends a push notification to the
 * owning client when the stage changes or a new update is posted.
 */
exports.onProjectUpdated = onDocumentUpdated("projects/{projectId}", async (event) => {
  const before = event.data.before.data();
  const after = event.data.after.data();

  const stageChanged = before.stage !== after.stage;
  const newUpdate = (after.updates || []).length > (before.updates || []).length;

  if (!stageChanged && !newUpdate) return;

  const clientDoc = await db.collection("clients").doc(after.clientId).get();
  if (!clientDoc.exists) return;
  const token = clientDoc.data().fcmToken;
  if (!token) return;

  let body = "Your project has a new update.";
  if (stageChanged) {
    body = `Your project moved to: ${after.stage}`;
  } else if (newUpdate) {
    const latest = after.updates[after.updates.length - 1];
    body = latest.message;
  }

  try {
    await messaging.send({
      token,
      notification: {
        title: after.title || "Project update",
        body,
      },
    });
  } catch (err) {
    console.error("Failed to send project update notification:", err.message);
  }
});

/**
 * Pushes a notification to a client when the admin sends them a chat
 * message — from admin-cli or the chat console, neither of which have a
 * Firebase Auth session to call an onCall function with. Protected by a
 * shared secret instead (ADMIN_NOTIFY_SECRET, set in functions/.env and
 * matched in admin-cli/.env / the console) since it's a plain HTTPS
 * endpoint, not gated by Firebase Auth.
 *
 * Without this, a client would only ever find out about a new chat
 * message by having the app open — the single biggest gap between this
 * and how a normal chat app is expected to behave.
 *
 * POST body: { conversationId, message, secret }
 */
/**
 * Razorpay webhook — automatically updates a project's invoice when a
 * client pays a hosted Payment Link, instead of you running
 * `set-invoice` by hand after every payment (the gap most likely to get
 * forgotten once real money is involved).
 *
 * Setup required in Razorpay's dashboard:
 *   1. When creating a Payment Link (for a project's invoice), add a
 *      note: project_id = <the Firestore project doc ID>. Without this
 *      note, the webhook has no way to know which project a payment
 *      belongs to, and it will skip processing (logged, not silently
 *      dropped).
 *   2. Settings → Webhooks → add this function's URL, subscribe to
 *      payment_link.paid, and set a webhook secret — put that same
 *      secret in functions/.env as RAZORPAY_WEBHOOK_SECRET.
 *
 * Uses req.rawBody (Firebase's raw, unparsed request body) for signature
 * verification, not JSON.stringify(req.body) — re-serializing already-
 * parsed JSON can reorder keys/whitespace and cause a false signature
 * mismatch, which is a common real-world bug in webhook handlers that
 * don't have access to a true raw body. Idempotent: each Razorpay
 * payment ID is recorded once processed, so a retried/duplicate webhook
 * delivery (which Razorpay's own docs say to expect) can't double-credit
 * a payment.
 */
exports.razorpayWebhook = onRequest(async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).send("Method not allowed");
    return;
  }

  const webhookSecret = process.env.RAZORPAY_WEBHOOK_SECRET;
  const signature = req.headers["x-razorpay-signature"];

  if (!webhookSecret) {
    console.error("RAZORPAY_WEBHOOK_SECRET isn't configured.");
    res.status(500).send("Server not configured");
    return;
  }
  if (!signature) {
    res.status(400).send("Missing signature");
    return;
  }

  const expectedSignature = crypto
    .createHmac("sha256", webhookSecret)
    .update(req.rawBody)
    .digest("hex");

  if (expectedSignature !== signature) {
    console.error("Razorpay webhook signature mismatch — request rejected.");
    res.status(400).send("Invalid signature");
    return;
  }

  const event = req.body.event;

  if (event !== "payment_link.paid") {
    // Acknowledge anything we're not specifically handling — returning
    // a non-2xx for an event we simply don't act on would make Razorpay
    // retry it forever for no reason.
    res.status(200).send("OK (event not handled)");
    return;
  }

  try {
    const paymentLink = req.body.payload.payment_link.entity;
    const payment = req.body.payload.payment.entity;
    const projectId = paymentLink.notes && paymentLink.notes.project_id;

    if (!projectId) {
      console.warn("payment_link.paid webhook has no project_id note — cannot map to a project.");
      res.status(200).send("OK (no project_id note, skipped)");
      return;
    }

    // Idempotency: Razorpay explicitly documents that the same webhook
    // can be delivered more than once — without this check, a retried
    // delivery would credit the same payment twice.
    const processedRef = db.collection("processedPayments").doc(payment.id);
    if ((await processedRef.get()).exists) {
      res.status(200).send("OK (already processed)");
      return;
    }

    const projectRef = db.collection("projects").doc(projectId);
    const projectDoc = await projectRef.get();
    if (!projectDoc.exists) {
      console.warn(`payment_link.paid webhook for unknown project ${projectId}`);
      res.status(200).send("OK (project not found, skipped)");
      return;
    }

    const existingInvoice = projectDoc.data().invoice || {
      totalAmount: 0,
      paidAmount: 0,
      status: "unpaid",
      currency: "INR",
    };
    const paidNow = (payment.amount || 0) / 100; // Razorpay amounts are in paise
    const newPaidAmount = (existingInvoice.paidAmount || 0) + paidNow;
    const totalAmount = existingInvoice.totalAmount || newPaidAmount;
    const status = newPaidAmount >= totalAmount ? "paid" : "partial";

    await projectRef.update({
      invoice: { ...existingInvoice, paidAmount: newPaidAmount, status },
      updates: admin.firestore.FieldValue.arrayUnion({
        message: `Payment received: ${existingInvoice.currency || "INR"} ${paidNow.toFixed(0)}`,
        timestamp: admin.firestore.Timestamp.now(),
      }),
    });

    await processedRef.set({
      projectId,
      amount: paidNow,
      processedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    res.status(200).send("OK");
  } catch (err) {
    console.error("razorpayWebhook processing failed:", err.message);
    // Unlike the "skipped" cases above, this is an unexpected failure
    // (e.g. Firestore briefly unavailable) — a 5xx tells Razorpay to
    // retry, which is what we want here, unlike the permanent-skip cases.
    res.status(500).send("Internal error - please retry");
  }
});

exports.notifyChatMessage = onRequest(async (req, res) => {
  res.set("Access-Control-Allow-Origin", "*");
  res.set("Access-Control-Allow-Methods", "POST, OPTIONS");
  res.set("Access-Control-Allow-Headers", "Content-Type");

  if (req.method === "OPTIONS") {
    res.status(204).send("");
    return;
  }
  if (req.method !== "POST") {
    res.status(405).json({ error: "Method not allowed" });
    return;
  }

  const { conversationId, message, secret } = req.body || {};
  const expectedSecret = process.env.ADMIN_NOTIFY_SECRET;

  if (!expectedSecret) {
    res.status(500).json({ error: "ADMIN_NOTIFY_SECRET isn't configured on the server." });
    return;
  }
  if (!secret || secret !== expectedSecret) {
    res.status(401).json({ error: "Unauthorized" });
    return;
  }
  if (!conversationId || !message) {
    res.status(400).json({ error: "conversationId and message are required." });
    return;
  }

  try {
    const snap = await db
      .collection("clients")
      .where("chatConversationId", "==", conversationId)
      .limit(1)
      .get();

    if (snap.empty) {
      res.status(200).json({ notified: false, reason: "No client found for this conversation." });
      return;
    }

    const token = snap.docs[0].data().fcmToken;
    if (!token) {
      res.status(200).json({ notified: false, reason: "Client has no push token registered yet." });
      return;
    }

    await messaging.send({
      token,
      notification: {
        title: "New message from highh",
        body: message.length > 120 ? `${message.slice(0, 117)}...` : message,
      },
    });

    res.status(200).json({ notified: true });
  } catch (err) {
    console.error("notifyChatMessage failed:", err.message);
    res.status(200).json({ notified: false, reason: err.message });
  }
});

/**
 * Logs every new contact-form inquiry server-side for visibility
 * (extend this to send yourself an email/Slack ping via a provider
 * of your choice).
 */
exports.onNewInquiry = onDocumentCreated("inquiries/{inquiryId}", async (event) => {
  const data = event.data?.data();
  console.log("New inquiry received:", data?.name, data?.email);
});
