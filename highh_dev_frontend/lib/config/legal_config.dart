/// Both Google Play and the App Store require a privacy policy reachable
/// without logging in — not just a file in your repo. Host
/// PRIVACY_POLICY_TEMPLATE.md and TERMS_OF_SERVICE_TEMPLATE.md somewhere
/// public (a page on your own site, a GitHub Pages link, whatever's
/// simplest) once they're reviewed and finalized, then put the real
/// URLs here. Until then this points at placeholders — the footer link
/// in PublicHomeScreen will open them, but store submission will be
/// rejected with placeholder URLs, so this must be updated before
/// submitting to either store.
class LegalConfig {
  static const String privacyPolicyUrl = 'https://REPLACE_WITH_YOUR_HOSTED_PRIVACY_POLICY';
  static const String termsOfServiceUrl = 'https://REPLACE_WITH_YOUR_HOSTED_TERMS';
}
