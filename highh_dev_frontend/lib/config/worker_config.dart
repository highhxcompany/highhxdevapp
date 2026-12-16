/// Base URL of the deployed Cloudflare Worker (cloudflare-worker/) that
/// replaces Firebase Cloud Functions for approveMilestone, submitFeedback,
/// and getChatToken. Firestore and Firebase Auth are unaffected — this
/// only covers the handful of server-side actions that used to be
/// callable Cloud Functions.
///
/// After `wrangler deploy`, this looks like:
///   https://highh-dev-api.<your-cloudflare-subdomain>.workers.dev
/// or your own custom domain if you attach one.
class WorkerConfig {
  static const String baseUrl = 'https://REPLACE_WITH_YOUR_WORKER_URL.workers.dev';
}
