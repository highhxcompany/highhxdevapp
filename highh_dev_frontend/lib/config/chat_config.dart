/// Points the app at your deployed chat_backend
/// (https://github.com/manish08k/chat_backend).
///
/// Fill these in once you've deployed it (docker compose / k8s) and have
/// a reachable host — e.g. https://chat.highhdev.app behind nginx, or an
/// IP:port during testing. Do not commit real production URLs with
/// embedded credentials here; this file is just the endpoint, no secrets.
class ChatConfig {
  /// e.g. "https://chat.highhdev.app" or "http://192.168.1.50" — no
  /// trailing slash. nginx in chat_backend routes /api and /ws from here.
  static const String baseUrl = 'https://REPLACE_WITH_YOUR_CHAT_BACKEND_HOST';

  static String get apiBaseUrl => '$baseUrl/api';

  /// Converts the http(s) base URL into the matching ws(s) URL.
  static String get wsBaseUrl {
    if (baseUrl.startsWith('https://')) {
      return baseUrl.replaceFirst('https://', 'wss://') + '/ws';
    }
    return baseUrl.replaceFirst('http://', 'ws://') + '/ws';
  }
}
