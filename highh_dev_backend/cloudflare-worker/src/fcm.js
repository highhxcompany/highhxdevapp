import { getAccessToken } from "web-auth-library/google";

/**
 * Sends a push notification via FCM's HTTP v1 API. Like Firestore, this
 * needs a Google OAuth access token from the service account — a
 * different scope than Firestore's, but the same underlying mechanism
 * (web-auth-library, no Node crypto).
 */
export async function sendPushNotification(env, { token, title, body }) {
  const accessToken = await getAccessToken({
    credentials: env.GOOGLE_SERVICE_ACCOUNT_JSON,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
  });

  const url = `https://fcm.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/messages:send`;
  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      message: {
        token,
        notification: { title, body },
      },
    }),
  });

  if (!res.ok) {
    const errorText = await res.text();
    throw new Error(`FCM send failed (${res.status}): ${errorText}`);
  }
  return res.json();
}
