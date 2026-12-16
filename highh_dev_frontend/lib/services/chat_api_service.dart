import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/chat_config.dart';
import '../models/chat_message.dart';

/// Talks to chat_backend's Gateway REST API for conversation history.
/// Auth happens exclusively through ClientActionsService.getChatToken
/// (a Cloud Function) — this class deliberately has no login() method,
/// because the app is never supposed to hold a chat_backend username/
/// password to call one with.
class ChatApiService {
  /// Fetches a page of history, newest-first from the server, then
  /// returned oldest-first for display. [limit] keeps the initial load
  /// small instead of pulling an entire conversation's history at once;
  /// pass [before] (the oldest loaded message's ID) to page further back.
  ///
  /// NOTE: `before` as a message-ID cursor follows chat_backend's README
  /// spec loosely — if your deployed version expects a timestamp cursor
  /// instead, adjust the query param name here (the rest of the pagination
  /// logic in ChatTab/LiveChatTab doesn't need to change).
  Future<List<ChatMessage>> getHistory(
    String conversationId,
    String jwt,
    String myUserId, {
    int limit = 30,
    String? before,
  }) async {
    final params = {
      'limit': '$limit',
      if (before != null) 'before': before,
    };
    final uri = Uri.parse('${ChatConfig.apiBaseUrl}/conversations/$conversationId/messages')
        .replace(queryParameters: params);
    final res = await http.get(uri, headers: {'Authorization': 'Bearer $jwt'});
    if (res.statusCode != 200) {
      throw Exception('Could not load chat history (${res.statusCode}): ${res.body}');
    }
    final List<dynamic> data = jsonDecode(res.body);
    final messages = data
        .map((m) => ChatMessage.fromJson(Map<String, dynamic>.from(m), myUserId))
        .toList();
    // Servers commonly return newest-first for a "before cursor" page —
    // reverse so the UI always appends/prepends in chronological order.
    return messages.reversed.toList();
  }
}
