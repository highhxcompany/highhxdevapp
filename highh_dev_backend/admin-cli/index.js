#!/usr/bin/env node

/**
 * highh dev — admin CLI
 *
 * Trusted local tool for managing client accounts and projects directly
 * via the Firebase Admin SDK. Requires serviceAccountKey.json in this
 * folder (download from Firebase Console → Project Settings →
 * Service Accounts → Generate new private key).
 *
 * Run `node index.js --help` or `node index.js <command> --help` for usage.
 */

const { Command } = require("commander");
const admin = require("firebase-admin");
const path = require("path");
const fs = require("fs");
const crypto = require("crypto");
const readline = require("readline/promises");
const WebSocket = require("ws");
require("dotenv").config({ path: path.join(__dirname, ".env") });

const CHAT_BACKEND_URL = (process.env.CHAT_BACKEND_URL || "http://localhost").replace(/\/$/, "");
const ADMIN_CHAT_USERNAME = process.env.ADMIN_CHAT_USERNAME || "highhdev_admin";
const ADMIN_CHAT_PASSWORD = process.env.ADMIN_CHAT_PASSWORD || "";
const WORKER_BASE_URL = (process.env.WORKER_BASE_URL || "").replace(/\/$/, "");
const ADMIN_NOTIFY_SECRET = process.env.ADMIN_NOTIFY_SECRET || "";

const keyPath = path.join(__dirname, "serviceAccountKey.json");
if (!fs.existsSync(keyPath)) {
  console.error(
    "\nMissing serviceAccountKey.json in admin-cli/.\n" +
      "Download it from Firebase Console → Project Settings → Service Accounts\n" +
      "→ Generate new private key, then save it as admin-cli/serviceAccountKey.json\n"
  );
  process.exit(1);
}

const serviceAccount = require(keyPath);

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount),
  storageBucket: `${serviceAccount.project_id}.appspot.com`,
});

const db = admin.firestore();
const auth = admin.auth();
const bucket = admin.storage().bucket();

const program = new Command();
program.name("highh-admin").description("Manage highh dev client accounts and projects");

function randomSuffix() {
  return Math.floor(100 + Math.random() * 900);
}

function slug(input) {
  return (input || "").toLowerCase().replace(/[^a-z0-9]/g, "").slice(0, 20);
}

function generateReferralCode(name) {
  return `${slug(name).slice(0, 6).toUpperCase()}${randomSuffix()}`;
}

// Firebase Auth and chat_backend are separate systems — issuing the same
// password to both means one leaking compromises the other. This
// generates an independent, high-entropy password for chat_backend so
// the two credentials are never the same value.
function generateChatPassword() {
  return crypto.randomBytes(18).toString("base64url");
}

// Prompts for a value only when it wasn't already given as a flag —
// so `create-client --name "Jane" --project "Acme App"` still works
// exactly as before, but running it with fewer (or no) flags falls back
// to asking instead of erroring "required option not specified".
async function promptIfMissing(value, question, { defaultValue } = {}) {
  if (value !== undefined && value !== null && value !== "") return value;
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  try {
    const suffix = defaultValue ? ` (${defaultValue})` : "";
    const answer = await rl.question(`${question}${suffix}: `);
    return answer.trim() || defaultValue || "";
  } finally {
    rl.close();
  }
}

// ============================================================
// CLIENT ACCOUNTS
// ============================================================

program
  .command("create-client")
  .description("Create a client login + first project. Flags are optional — you'll be prompted for anything you don't pass.")
  .option("--name <name>", "Client contact name")
  .option("--company <company>", "Company name", "")
  .option("--email <email>", "Client email", "")
  .option("--password <password>", "Login password to issue (leave blank to auto-generate a strong one)")
  .option("--project <title>", "Project title")
  .option("--description <description>", "Project description", "")
  .option("--delivery <date>", "Expected delivery date, YYYY-MM-DD")
  .option("--referredBy <code>", "Referral code of the existing client who referred this one, if any")
  .action(async (opts) => {
    try {
      opts.name = await promptIfMissing(opts.name, "Client name");
      opts.company = opts.company || (await promptIfMissing(undefined, "Company name (optional, press enter to skip)", { defaultValue: "" }));
      opts.project = await promptIfMissing(opts.project, "Project title");
      if (!opts.password) {
        const generated = generateChatPassword().slice(0, 16);
        const answer = await promptIfMissing(undefined, `Login password (press enter to auto-generate)`, { defaultValue: "" });
        opts.password = answer || generated;
      }

      const loginId = slug(opts.company || opts.name) + randomSuffix();
      const internalEmail = `${loginId}@clients.highhdev.app`;

      const userRecord = await auth.createUser({
        email: internalEmail,
        password: opts.password,
        displayName: opts.name,
      });

      const projectRef = db.collection("projects").doc();
      await projectRef.set({
        clientId: userRecord.uid,
        title: opts.project,
        description: opts.description,
        startDate: admin.firestore.FieldValue.serverTimestamp(),
        expectedDelivery: opts.delivery ? new Date(opts.delivery) : null,
        stage: "planning",
        progressPercent: 0,
        milestones: [],
        updates: [],
        invoice: { totalAmount: 0, paidAmount: 0, status: "unpaid", paymentLink: null, currency: "INR" },
      });

      const referralCode = generateReferralCode(opts.name);

      // Credit whoever referred this client, if a code was given. Looked
      // up by referralCode rather than trusting a client ID directly, so
      // this only works with a code the referrer actually has and shared —
      // matching how referral codes are meant to be used.
      let referredByClientId = null;
      if (opts.referredBy) {
        const referrerSnap = await db
          .collection("clients")
          .where("referralCode", "==", opts.referredBy.trim().toUpperCase())
          .limit(1)
          .get();
        if (referrerSnap.empty) {
          console.log(`\n[warn] No client found with referral code ${opts.referredBy} — skipping credit.\n`);
        } else {
          const referrerDoc = referrerSnap.docs[0];
          await referrerDoc.ref.update({
            referralCredits: admin.firestore.FieldValue.increment(1),
          });
          referredByClientId = referrerDoc.id;
          console.log(`Credited referral to ${referrerDoc.data().name} (${referrerDoc.id}).`);
        }
      }

      // Chat backend setup (github.com/manish08k/chat_backend) — best-effort.
      // If chat_backend isn't deployed yet, the client account still gets
      // created fine; the app's chat tab will just show a setup message.
      let chatUsername = null;
      let chatPasswordIssued = null;
      let chatUserId = null;
      let chatConversationId = null;

      try {
        chatUsername = loginId;
        chatPasswordIssued = generateChatPassword(); // independent of the Firebase login password
        const reg = await chatRegister(chatUsername, chatPasswordIssued);
        chatUserId = reg.id || reg.user_id || reg.user?.id || null;

        const adminState = loadChatAdminState();
        if (!adminState) {
          console.log(
            "\n[warn] Run `node index.js chat-bootstrap-admin` once before creating clients " +
              "so conversations can be created automatically. Skipping conversation setup for now.\n"
          );
        } else {
          const adminJwt = await chatLogin(ADMIN_CHAT_USERNAME, ADMIN_CHAT_PASSWORD);
          const memberIds = [adminState.userId, chatUserId].filter(Boolean);
          if (memberIds.length === 2) {
            const conv = await chatCreateConversation(adminJwt, memberIds);
            chatConversationId = conv.id || conv.conversation_id || null;
          }
        }
      } catch (e) {
        console.log(`\n[warn] Chat backend setup skipped: ${e.message}\n`);
      }

      // Public-ish fields the client's own app reads directly (allowed by
      // firestore.rules). chatUserId/chatConversationId are just IDs, not
      // secrets, so they live here too.
      await db.collection("clients").doc(userRecord.uid).set({
        name: opts.name,
        companyName: opts.company,
        email: opts.email,
        projectIds: [projectRef.id],
        fcmToken: null,
        referralCode,
        referralCredits: 0,
        referredByClientId,
        chatUserId,
        chatConversationId,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      // The actual chat_backend login credential goes in a separate
      // subcollection doc that firestore.rules blocks ALL client access
      // to — only the getChatToken Cloud Function (Admin SDK) can read
      // it. The client's own app never sees chatPassword at all.
      if (chatUsername && chatPasswordIssued) {
        await db
          .collection("clients")
          .doc(userRecord.uid)
          .collection("private")
          .doc("credentials")
          .set({ chatUsername, chatPassword: chatPasswordIssued });
      }

      console.log("\nClient account created.\n");
      console.log(`  Login ID     : ${loginId}`);
      console.log(`  Password     : ${opts.password}`);
      console.log(`  Client UID   : ${userRecord.uid}`);
      console.log(`  Project ID   : ${projectRef.id}`);
      console.log(`  Referral Code: ${referralCode}`);
      console.log(`  Chat set up  : ${chatConversationId ? "yes" : "no (see warnings above)"}\n`);
      console.log("Give the Login ID + Password to your client — that's what they enter in the app.\n");
      process.exit(0);
    } catch (err) {
      console.error("Failed to create client:", err.message);
      process.exit(1);
    }
  });

program
  .command("list-clients")
  .description("List all client accounts and their linked projects")
  .action(async () => {
    const snap = await db.collection("clients").get();
    if (snap.empty) {
      console.log("No clients yet.");
      process.exit(0);
    }
    console.log("");
    for (const doc of snap.docs) {
      const c = doc.data();
      const projectIds = c.projectIds || [];
      const credits = c.referralCredits || 0;
      console.log(
        `${doc.id}  |  ${c.name}  |  ${c.companyName || "-"}  |  projects: ${projectIds.join(", ") || "none"}` +
          (credits > 0 ? `  |  referral credits: ${credits}` : "")
      );
    }
    console.log("");
    process.exit(0);
  });

program
  .command("delete-client")
  .requiredOption("--clientId <uid>", "Client Firebase Auth UID")
  .action(async (opts) => {
    await auth.deleteUser(opts.clientId);
    // Firestore doesn't cascade-delete subcollections when you delete a
    // parent doc — the private/credentials subdoc would otherwise be
    // orphaned (and still contain a valid chat_backend password).
    await db.collection("clients").doc(opts.clientId).collection("private").doc("credentials").delete();
    await db.collection("clients").doc(opts.clientId).delete();
    console.log("Client account deleted.");
    process.exit(0);
  });

program
  .command("credit-referral")
  .description("Manually credit a referral to whoever owns a given referral code")
  .requiredOption("--code <code>", "The referrer's referral code")
  .action(async (opts) => {
    const snap = await db
      .collection("clients")
      .where("referralCode", "==", opts.code.trim().toUpperCase())
      .limit(1)
      .get();
    if (snap.empty) {
      console.error(`No client found with referral code ${opts.code}.`);
      process.exit(1);
    }
    const doc = snap.docs[0];
    await doc.ref.update({ referralCredits: admin.firestore.FieldValue.increment(1) });
    const updated = (await doc.ref.get()).data();
    console.log(`Credited ${updated.name} — now has ${updated.referralCredits} referral credit(s).`);
    process.exit(0);
  });

// ============================================================
// PROJECTS
// ============================================================

program
  .command("add-project")
  .description("Add an additional project to an existing client (multi-project support)")
  .requiredOption("--clientId <uid>", "Existing client UID")
  .requiredOption("--project <title>", "Project title")
  .option("--description <description>", "Project description", "")
  .option("--delivery <date>", "Expected delivery date, YYYY-MM-DD")
  .action(async (opts) => {
    const clientRef = db.collection("clients").doc(opts.clientId);
    const clientDoc = await clientRef.get();
    if (!clientDoc.exists) {
      console.error("Client not found.");
      process.exit(1);
    }

    const projectRef = db.collection("projects").doc();
    await projectRef.set({
      clientId: opts.clientId,
      title: opts.project,
      description: opts.description,
      startDate: admin.firestore.FieldValue.serverTimestamp(),
      expectedDelivery: opts.delivery ? new Date(opts.delivery) : null,
      stage: "planning",
      progressPercent: 0,
      milestones: [],
      updates: [],
      invoice: { totalAmount: 0, paidAmount: 0, status: "unpaid", paymentLink: null, currency: "INR" },
    });

    await clientRef.update({
      projectIds: admin.firestore.FieldValue.arrayUnion(projectRef.id),
    });

    console.log(`Project added: ${projectRef.id}`);
    process.exit(0);
  });

program
  .command("update-status")
  .requiredOption("--projectId <id>", "Project document ID")
  .option("--stage <stage>", "planning | design | development | testing | delivered")
  .option("--progress <percent>", "Progress percent, 0-100")
  .action(async (opts) => {
    const update = {};
    if (opts.stage) update.stage = opts.stage;
    if (opts.progress) update.progressPercent = parseInt(opts.progress, 10);

    if (Object.keys(update).length === 0) {
      console.error("Provide --stage and/or --progress.");
      process.exit(1);
    }

    await db.collection("projects").doc(opts.projectId).update(update);

    const stageMsg = opts.stage ? `Your project moved to: ${opts.stage}` : "Your project has a new update.";
    await notifyProjectUpdate(opts.projectId, stageMsg);

    console.log("Project status updated. Client notified via push.");
    process.exit(0);
  });

program
  .command("add-milestone")
  .requiredOption("--projectId <id>", "Project document ID")
  .requiredOption("--title <title>", "Milestone title")
  .option("--done", "Mark as completed", false)
  .option("--date <date>", "Milestone date, YYYY-MM-DD")
  .action(async (opts) => {
    const milestone = {
      title: opts.title,
      done: !!opts.done,
      date: opts.date ? admin.firestore.Timestamp.fromDate(new Date(opts.date)) : null,
      approved: false,
      approvedAt: null,
    };
    await db.collection("projects").doc(opts.projectId).update({
      milestones: admin.firestore.FieldValue.arrayUnion(milestone),
    });
    console.log("Milestone added.");
    process.exit(0);
  });

program
  .command("post-update")
  .requiredOption("--projectId <id>", "Project document ID")
  .requiredOption("--message <message>", "Update message shown to the client")
  .action(async (opts) => {
    await db.collection("projects").doc(opts.projectId).update({
      updates: admin.firestore.FieldValue.arrayUnion({
        message: opts.message,
        timestamp: admin.firestore.Timestamp.now(),
      }),
    });
    await notifyProjectUpdate(opts.projectId, opts.message);
    console.log("Update posted. Client notified via push.");
    process.exit(0);
  });

// ============================================================
// INVOICING
// ============================================================

program
  .command("set-invoice")
  .requiredOption("--projectId <id>", "Project document ID")
  .option("--total <amount>", "Total invoice amount")
  .option("--paid <amount>", "Amount already paid")
  .option("--status <status>", "unpaid | partial | paid")
  .option("--link <url>", "Hosted payment link (Razorpay/Stripe payment link URL)")
  .option("--currency <currency>", "Currency code", "INR")
  .action(async (opts) => {
    const projectRef = db.collection("projects").doc(opts.projectId);
    const doc = await projectRef.get();
    if (!doc.exists) {
      console.error("Project not found.");
      process.exit(1);
    }
    const existing = doc.data().invoice || { totalAmount: 0, paidAmount: 0, status: "unpaid", currency: "INR" };
    const invoice = {
      totalAmount: opts.total !== undefined ? parseFloat(opts.total) : existing.totalAmount,
      paidAmount: opts.paid !== undefined ? parseFloat(opts.paid) : existing.paidAmount,
      status: opts.status || existing.status,
      paymentLink: opts.link !== undefined ? opts.link : (existing.paymentLink || null),
      currency: opts.currency || existing.currency || "INR",
    };
    await projectRef.update({ invoice });
    console.log("Invoice updated:", invoice);
    process.exit(0);
  });

// ============================================================
// FILES
// ============================================================

program
  .command("add-file")
  .description("Upload a local file to Storage and attach it to a project")
  .requiredOption("--projectId <id>", "Project document ID")
  .requiredOption("--path <localPath>", "Path to the local file to upload")
  .option("--name <name>", "Display name (defaults to the filename)")
  .action(async (opts) => {
    if (!fs.existsSync(opts.path)) {
      console.error("File not found:", opts.path);
      process.exit(1);
    }
    const fileName = opts.name || path.basename(opts.path);
    const destination = `project-files/${opts.projectId}/${Date.now()}-${fileName}`;

    try {
      const [uploaded] = await bucket.upload(opts.path, { destination });
      const [url] = await uploaded.getSignedUrl({
        action: "read",
        expires: "01-01-2100",
      });
      const stats = fs.statSync(opts.path);

      await db.collection("projects").doc(opts.projectId).collection("files").add({
        name: fileName,
        url,
        sizeBytes: stats.size,
        uploadedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      console.log("File uploaded and attached to project.");
      console.log(`  URL: ${url}`);
      process.exit(0);
    } catch (err) {
      console.error("Upload failed:", err.message);
      process.exit(1);
    }
  });

// ============================================================
// CHAT (github.com/manish08k/chat_backend)
// ============================================================

async function chatFetch(pathSuffix, options = {}) {
  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 8000);
  let res;
  try {
    res = await fetch(`${CHAT_BACKEND_URL}/api${pathSuffix}`, {
      ...options,
      headers: { "Content-Type": "application/json", ...(options.headers || {}) },
      signal: controller.signal,
    });
  } catch (err) {
    if (err.name === "AbortError") {
      throw new Error(`chat_backend ${pathSuffix} timed out after 8s — is CHAT_BACKEND_URL reachable?`);
    }
    throw new Error(`chat_backend ${pathSuffix} unreachable: ${err.message}`);
  } finally {
    clearTimeout(timeoutId);
  }
  const text = await res.text();
  let data;
  try {
    data = JSON.parse(text);
  } catch {
    data = text;
  }
  if (!res.ok) {
    throw new Error(`chat_backend ${pathSuffix} failed (${res.status}): ${text}`);
  }
  return data;
}

async function chatRegister(username, password) {
  return chatFetch("/auth/register", {
    method: "POST",
    body: JSON.stringify({ username, password }),
  });
}

async function chatLogin(username, password) {
  const data = await chatFetch("/auth/login", {
    method: "POST",
    body: JSON.stringify({ username, password }),
  });
  return data.token || data.access_token || data.jwt;
}

async function chatCreateConversation(jwt, memberIds) {
  return chatFetch("/conversations", {
    method: "POST",
    headers: { Authorization: `Bearer ${jwt}` },
    body: JSON.stringify({ type: "direct", member_ids: memberIds }),
  });
}

function wsUrlFor(httpUrl) {
  const wsBase = httpUrl.startsWith("https://")
    ? httpUrl.replace("https://", "wss://")
    : httpUrl.replace("http://", "ws://");
  return `${wsBase}/ws`;
}

/**
 * Pushes a notification to the client after a chat message is confirmed
 * sent — best-effort: if it's not configured or the Worker/chat_backend
 * is briefly unreachable, the message itself still went through fine,
 * this just means the client won't get pinged until they next open the app.
 */
async function notifyClient(conversationId, message) {
  if (!WORKER_BASE_URL || !ADMIN_NOTIFY_SECRET) {
    console.log("[info] Push notification skipped (WORKER_BASE_URL/ADMIN_NOTIFY_SECRET not set in .env).");
    return;
  }
  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 8000);
  try {
    const res = await fetch(`${WORKER_BASE_URL}/notifyChatMessage`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ conversationId, message, secret: ADMIN_NOTIFY_SECRET }),
      signal: controller.signal,
    });
    const data = await res.json();
    if (!data.notified) {
      console.log(`[info] Push not delivered: ${data.reason || data.error || "unknown reason"}`);
    }
  } catch (err) {
    console.log(`[warn] Could not reach notification endpoint: ${err.message}`);
  } finally {
    clearTimeout(timeoutId);
  }
}

/**
 * Same idea as notifyClient, but for project stage/progress changes and
 * posted updates — this replaces the onProjectUpdated Firestore trigger
 * that Cloud Functions used to fire automatically. Cloudflare Workers
 * can't subscribe to Firestore changes the way Cloud Functions can, so
 * update-status and post-update call this explicitly right after writing.
 */
async function notifyProjectUpdate(projectId, message) {
  if (!WORKER_BASE_URL || !ADMIN_NOTIFY_SECRET) {
    console.log("[info] Push notification skipped (WORKER_BASE_URL/ADMIN_NOTIFY_SECRET not set in .env).");
    return;
  }
  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 8000);
  try {
    const res = await fetch(`${WORKER_BASE_URL}/notifyProjectUpdate`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ projectId, message, secret: ADMIN_NOTIFY_SECRET }),
      signal: controller.signal,
    });
    const data = await res.json();
    if (!data.notified) {
      console.log(`[info] Push not delivered: ${data.reason || data.error || "unknown reason"}`);
    }
  } catch (err) {
    console.log(`[warn] Could not reach notification endpoint: ${err.message}`);
  } finally {
    clearTimeout(timeoutId);
  }
}

/**
 * Sends one message over a short-lived WebSocket connection — opens,
 * sends, waits briefly for the round trip, closes. Mirrors the protocol
 * the Flutter app and chat-console use (message.send / message.ack),
 * since chat_backend has no REST endpoint for sending a message.
 */
function sendOneMessage(jwt, conversationId, content) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(`${wsUrlFor(CHAT_BACKEND_URL)}?token=${jwt}`);
    const clientMsgId = `admin-cli-${Date.now()}`;
    let settled = false;

    const timeout = setTimeout(() => {
      if (!settled) {
        settled = true;
        ws.close();
        // Not necessarily a failure — chat_backend may not ack every
        // send — but we can't confirm it landed, so say so honestly.
        resolve({ confirmed: false });
      }
    }, 4000);

    ws.on("open", () => {
      ws.send(JSON.stringify({
        type: "message.send",
        conversation_id: conversationId,
        content,
        client_msg_id: clientMsgId,
      }));
    });

    ws.on("message", (raw) => {
      try {
        const data = JSON.parse(raw.toString());
        if (
          (data.type === "message.ack" || data.type === "message.new") &&
          data.client_msg_id === clientMsgId
        ) {
          settled = true;
          clearTimeout(timeout);
          ws.close();
          resolve({ confirmed: true });
        }
      } catch {
        // Ignore frames we don't recognize.
      }
    });

    ws.on("error", (err) => {
      if (!settled) {
        settled = true;
        clearTimeout(timeout);
        reject(err);
      }
    });
  });
}

function guessMimeType(fileName) {
  const ext = fileName.split(".").pop().toLowerCase();
  const map = {
    pdf: "application/pdf",
    doc: "application/msword",
    docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    xls: "application/vnd.ms-excel",
    xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    png: "image/png",
    jpg: "image/jpeg",
    jpeg: "image/jpeg",
    txt: "text/plain",
    zip: "application/zip",
  };
  return map[ext] || "application/octet-stream";
}

/**
 * Signed upload to Cloudinary — safe to do server-side since the API
 * secret never leaves this process (unlike the Flutter app, which uses
 * an unsigned preset instead, per Cloudinary's documented pattern for
 * client-side uploads). Requires CLOUDINARY_CLOUD_NAME, CLOUDINARY_API_KEY,
 * CLOUDINARY_API_SECRET in admin-cli/.env.
 */
async function uploadToCloudinary(filePath, fileName, folder, mimeType) {
  const cloudName = process.env.CLOUDINARY_CLOUD_NAME;
  const apiKey = process.env.CLOUDINARY_API_KEY;
  const apiSecret = process.env.CLOUDINARY_API_SECRET;
  if (!cloudName || !apiKey || !apiSecret) {
    throw new Error(
      "Cloudinary credentials not set — add CLOUDINARY_CLOUD_NAME, CLOUDINARY_API_KEY, " +
        "CLOUDINARY_API_SECRET to admin-cli/.env"
    );
  }

  const timestamp = Math.floor(Date.now() / 1000);
  // Cloudinary's signature covers every param you're sending (except
  // file, cloud_name, resource_type, api_key), sorted alphabetically,
  // joined as key=value pairs, with the api_secret appended before hashing.
  const paramsToSign = `folder=${folder}&timestamp=${timestamp}`;
  const signature = crypto.createHash("sha1").update(paramsToSign + apiSecret).digest("hex");

  const resourceType = mimeType.startsWith("image/")
    ? "image"
    : mimeType.startsWith("video/")
      ? "video"
      : "raw";

  const buffer = fs.readFileSync(filePath);
  const form = new FormData();
  form.append("file", new Blob([buffer]), fileName);
  form.append("api_key", apiKey);
  form.append("timestamp", String(timestamp));
  form.append("signature", signature);
  form.append("folder", folder);

  const res = await fetch(`https://api.cloudinary.com/v1_1/${cloudName}/${resourceType}/upload`, {
    method: "POST",
    body: form,
  });
  if (!res.ok) {
    throw new Error(`Cloudinary upload failed (${res.status}): ${await res.text()}`);
  }
  return res.json();
}

function loadChatAdminState() {
  const statePath = path.join(__dirname, ".chat-admin-state.json");
  if (!fs.existsSync(statePath)) return null;
  return JSON.parse(fs.readFileSync(statePath, "utf-8"));
}

function saveChatAdminState(state) {
  const statePath = path.join(__dirname, ".chat-admin-state.json");
  fs.writeFileSync(statePath, JSON.stringify(state, null, 2));
}

program
  .command("chat-bootstrap-admin")
  .description("One-time setup: registers/verifies highh dev's own chat_backend account")
  .action(async () => {
    try {
      let userId;
      try {
        const reg = await chatRegister(ADMIN_CHAT_USERNAME, ADMIN_CHAT_PASSWORD);
        userId = reg.id || reg.user_id || reg.user?.id;
        console.log("Admin chat account created.");
      } catch (e) {
        console.log("Admin chat account likely already exists, trying login instead...");
      }
      if (!userId) {
        await chatLogin(ADMIN_CHAT_USERNAME, ADMIN_CHAT_PASSWORD); // verifies creds work
        console.log("Login verified. (User ID not returned by register — check gateway's login/me response if you need it explicitly.)");
      }
      saveChatAdminState({ username: ADMIN_CHAT_USERNAME, userId: userId || null });
      console.log("Saved admin chat state to admin-cli/.chat-admin-state.json");
      process.exit(0);
    } catch (err) {
      console.error("Chat admin bootstrap failed:", err.message);
      console.error("Check CHAT_BACKEND_URL in .env and that chat_backend is running.");
      process.exit(1);
    }
  });

program
  .command("chat-status")
  .description("Check whether a client's chat account + conversation are set up")
  .requiredOption("--clientId <uid>", "Client UID")
  .option("--reveal-password", "Also print the chat_backend password (avoid unless you actually need it)", false)
  .action(async (opts) => {
    const clientRef = db.collection("clients").doc(opts.clientId);
    const doc = await clientRef.get();
    if (!doc.exists) {
      console.error("Client not found.");
      process.exit(1);
    }
    const c = doc.data();

    const credDoc = await clientRef.collection("private").doc("credentials").get();
    const cred = credDoc.exists ? credDoc.data() : null;

    console.log({
      chatUserId: c.chatUserId || "(not set up)",
      chatConversationId: c.chatConversationId || "(not set up)",
      chatUsername: cred?.chatUsername || "(not set up)",
      chatPassword: cred?.chatPassword
        ? (opts.revealPassword ? cred.chatPassword : "(hidden — pass --reveal-password to show)")
        : "(not set up)",
    });
    process.exit(0);
  });

program
  .command("send-message")
  .description("Send a plain text chat message to a client, with a push notification")
  .requiredOption("--clientId <uid>", "Client UID")
  .requiredOption("--message <message>", "Message text")
  .action(async (opts) => {
    const clientDoc = await db.collection("clients").doc(opts.clientId).get();
    if (!clientDoc.exists) {
      console.error("Client not found.");
      process.exit(1);
    }
    const conversationId = clientDoc.data().chatConversationId;
    if (!conversationId) {
      console.error("This client doesn't have a chat conversation set up yet (see 'chat-status').");
      process.exit(1);
    }

    try {
      const adminJwt = await chatLogin(ADMIN_CHAT_USERNAME, ADMIN_CHAT_PASSWORD);
      const result = await sendOneMessage(adminJwt, conversationId, opts.message);
      await notifyClient(conversationId, opts.message);

      console.log(
        result.confirmed
          ? "Message sent — confirmed by chat_backend."
          : "Message sent, but no confirmation was received within 4s — check the conversation to be sure."
      );
      process.exit(0);
    } catch (err) {
      console.error("Failed to send message:", err.message);
      process.exit(1);
    }
  });

program
  .command("upload-attachment")
  .description("Upload a file and send it as a chat attachment to a client")
  .requiredOption("--clientId <uid>", "Client UID")
  .requiredOption("--path <localPath>", "Path to the local file to upload")
  .option("--name <name>", "Display name (defaults to the filename)")
  .action(async (opts) => {
    if (!fs.existsSync(opts.path)) {
      console.error("File not found:", opts.path);
      process.exit(1);
    }

    const clientDoc = await db.collection("clients").doc(opts.clientId).get();
    if (!clientDoc.exists) {
      console.error("Client not found.");
      process.exit(1);
    }
    const conversationId = clientDoc.data().chatConversationId;
    if (!conversationId) {
      console.error("This client doesn't have a chat conversation set up yet (see 'chat-status').");
      process.exit(1);
    }

    const fileName = opts.name || path.basename(opts.path);
    const mimeType = guessMimeType(fileName);

    try {
      const uploaded = await uploadToCloudinary(opts.path, fileName, `chat-attachments/${conversationId}`, mimeType);
      const url = uploaded.secure_url;
      const sizeBytes = uploaded.bytes || fs.statSync(opts.path).size;

      const attachmentContent = JSON.stringify({
        __type: "attachment",
        name: fileName,
        url,
        mimeType,
        sizeBytes,
      });

      const adminJwt = await chatLogin(ADMIN_CHAT_USERNAME, ADMIN_CHAT_PASSWORD);
      const result = await sendOneMessage(adminJwt, conversationId, attachmentContent);
      await notifyClient(conversationId, `Sent you a file: ${fileName}`);

      console.log("File uploaded to Cloudinary and sent as a chat attachment.");
      console.log(`  URL: ${url}`);
      console.log(
        result.confirmed
          ? "  Delivery: confirmed by chat_backend."
          : "  Delivery: sent, but no confirmation was received within 4s — check the conversation to be sure."
      );
      process.exit(0);
    } catch (err) {
      console.error("Failed to upload/send attachment:", err.message);
      process.exit(1);
    }
  });

// ============================================================
// PORTFOLIO
// ============================================================

program
  .command("add-portfolio-item")
  .requiredOption("--title <title>", "Project title")
  .option("--description <description>", "Project description", "")
  .option("--stack <stack>", "Comma-separated tech stack, e.g. Flutter,Firebase")
  .option("--order <order>", "Sort order", "0")
  .option("--problem <problem>", "Case study: what problem was being solved")
  .option("--approach <approach>", "Case study: how you approached it")
  .option("--result <result>", "Case study: the outcome/result achieved")
  .option("--builtBy <names>", "Who worked on it, e.g. 'Jane Doe, Sam Patel'")
  .action(async (opts) => {
    await db.collection("portfolio").add({
      title: opts.title,
      description: opts.description,
      stack: opts.stack ? opts.stack.split(",").map((s) => s.trim()) : [],
      order: parseInt(opts.order, 10),
      problem: opts.problem || null,
      approach: opts.approach || null,
      result: opts.result || null,
      builtBy: opts.builtBy || null,
    });
    console.log("Portfolio item added.");
    process.exit(0);
  });

// ============================================================
// ANALYTICS
// ============================================================

program
  .command("stats")
  .description("Print a quick overview of clients, projects, and stages")
  .action(async () => {
    const [clientsSnap, projectsSnap, inquiriesSnap] = await Promise.all([
      db.collection("clients").get(),
      db.collection("projects").get(),
      db.collection("inquiries").get(),
    ]);

    const stageCounts = {};
    let totalInvoiced = 0;
    let totalPaid = 0;

    projectsSnap.docs.forEach((doc) => {
      const p = doc.data();
      stageCounts[p.stage] = (stageCounts[p.stage] || 0) + 1;
      if (p.invoice) {
        totalInvoiced += p.invoice.totalAmount || 0;
        totalPaid += p.invoice.paidAmount || 0;
      }
    });

    console.log("\n--- highh dev stats ---\n");
    console.log(`Clients          : ${clientsSnap.size}`);
    console.log(`Projects         : ${projectsSnap.size}`);
    console.log(`Contact inquiries: ${inquiriesSnap.size}`);
    console.log("\nProjects by stage:");
    Object.entries(stageCounts).forEach(([stage, count]) => {
      console.log(`  ${stage.padEnd(12)}: ${count}`);
    });
    console.log(`\nTotal invoiced   : ${totalInvoiced.toFixed(0)}`);
    console.log(`Total collected  : ${totalPaid.toFixed(0)}`);
    console.log(`Total pending    : ${(totalInvoiced - totalPaid).toFixed(0)}\n`);
    process.exit(0);
  });

// ============================================================
// SETUP HEALTH CHECK
// ============================================================

program
  .command("doctor")
  .description("Check that everything is configured correctly in one shot")
  .action(async () => {
    const results = [];
    const ok = (label, detail) => results.push({ ok: true, label, detail });
    const fail = (label, detail) => results.push({ ok: false, label, detail });

    // 1. Service account key
    if (fs.existsSync(keyPath)) {
      ok("Firebase service account key", `found at ${keyPath}`);
    } else {
      fail("Firebase service account key", "missing — see README step 1");
    }

    // 2. Firebase connectivity (if we got this far, admin.initializeApp()
    // above already succeeded, but confirm we can actually reach Firestore)
    try {
      await db.collection("clients").limit(1).get();
      ok("Firestore connectivity", "reachable");
    } catch (e) {
      fail("Firestore connectivity", e.message);
    }

    // 3. Storage bucket (needed for add-file)
    try {
      await bucket.getMetadata();
      ok("Storage bucket", bucket.name);
    } catch (e) {
      fail("Storage bucket", `not reachable (${e.message}) — needed for 'add-file'`);
    }

    // 4. .env present with chat vars
    const envPath = path.join(__dirname, ".env");
    if (!fs.existsSync(envPath)) {
      fail("admin-cli/.env", "missing — copy .env.example and fill it in");
    } else if (!process.env.CHAT_BACKEND_URL || CHAT_BACKEND_URL === "http://localhost") {
      fail("admin-cli/.env: CHAT_BACKEND_URL", "not set (still the default) — chat features will silently no-op");
    } else if (!process.env.ADMIN_CHAT_PASSWORD) {
      fail("admin-cli/.env: ADMIN_CHAT_PASSWORD", "not set");
    } else {
      ok("admin-cli/.env", "present with required values");
    }

    // 5. chat_backend actually reachable
    if (process.env.CHAT_BACKEND_URL && CHAT_BACKEND_URL !== "http://localhost") {
      try {
        const res = await fetch(`${CHAT_BACKEND_URL}/api/auth/login`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ username: "__doctor_check__", password: "__doctor_check__" }),
        });
        // Any HTTP response (even 401/404) means the server is up and
        // routing /api — a network error below means it isn't.
        ok("chat_backend reachable", `${CHAT_BACKEND_URL} responded (HTTP ${res.status})`);
      } catch (e) {
        fail("chat_backend reachable", `could not reach ${CHAT_BACKEND_URL} — ${e.message}`);
      }
    }

    // 6. Admin chat bootstrap done
    const adminState = loadChatAdminState();
    if (adminState) {
      ok("chat-bootstrap-admin", `done (username: ${adminState.username})`);
    } else {
      fail("chat-bootstrap-admin", "not run yet — new clients won't get a chat conversation created");
    }

    // 7. Cloudflare Worker — actually pings it, not just checking a file
    // exists. This is the thing that replaced Cloud Functions, so it's
    // worth verifying it's really reachable and its secrets are set.
    if (!WORKER_BASE_URL) {
      fail("Cloudflare Worker", "WORKER_BASE_URL not set in admin-cli/.env — run `wrangler deploy` in cloudflare-worker/ and paste the printed URL in");
    } else {
      try {
        const controller = new AbortController();
        const timeoutId = setTimeout(() => controller.abort(), 8000);
        const res = await fetch(`${WORKER_BASE_URL}/health`, { signal: controller.signal });
        clearTimeout(timeoutId);
        const data = await res.json();
        if (data.healthy) {
          ok("Cloudflare Worker", `reachable at ${WORKER_BASE_URL}, Firestore access confirmed`);
        } else {
          fail("Cloudflare Worker", `reachable but unhealthy — ${JSON.stringify(data.checks)}`);
        }
      } catch (err) {
        fail("Cloudflare Worker", `could not reach ${WORKER_BASE_URL} — ${err.message}`);
      }
    }

    // Print results
    console.log("\n--- highh dev setup check ---\n");
    for (const r of results) {
      console.log(`${r.ok ? "✓" : "✗"} ${r.label}${r.detail ? ` — ${r.detail}` : ""}`);
    }
    const failures = results.filter((r) => !r.ok).length;
    console.log(
      failures === 0
        ? "\nEverything checks out.\n"
        : `\n${failures} issue(s) found — fix these before relying on chat/file features.\n`
    );

    // These two can't be checked via the Admin SDK (they're project-level
    // GCP infra settings, not something the API surfaces) — printed as
    // reminders every run rather than silently assumed to be handled.
    console.log("Reminders (not auto-checked — verify these yourself):");
    console.log("  • Firestore backups: run once —");
    console.log("      gcloud firestore backups schedules create --database='(default)' --recurrence=daily --retention=7d");
    console.log("  • Staging project: if you're testing against this same Firebase project as production,");
    console.log("    consider `firebase use --add` to alias a separate dev project before testing new features.\n");

    process.exit(failures === 0 ? 0 : 1);
  });

program.parse();
