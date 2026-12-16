import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../config/worker_config.dart';
import '../utils/retry_policy.dart';

/// A fresh chat_backend session for the currently logged-in client.
class ChatSession {
  final String token;
  final String? userId;
  final String? conversationId;

  ChatSession({required this.token, this.userId, this.conversationId});
}

/// Calls the Cloudflare Worker (cloudflare-worker/) that replaces what
/// used to be Firebase Cloud Functions — approveMilestone, submitFeedback,
/// and getChatToken. Firestore and Firebase Auth are untouched; this is
/// specifically the "run some trusted server-side logic" layer.
///
/// Auth works the same way it always did from the app's point of view:
/// the user still logs in via Firebase Auth as before, and this service
/// just forwards their existing Firebase ID token to the Worker in an
/// Authorization header. The Worker verifies that token itself (see
/// cloudflare-worker/src/index.js's requireAuth) — nothing about login
/// changes, only where the server-side logic runs afterward.
///
/// Calls go through RetryPolicy: a dropped request retries automatically
/// on a flaky connection. Permission/validation errors are NOT retried —
/// those fail the same way every time.
class ClientActionsService {
  Future<String> _idToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Not logged in.');
    }
    final token = await user.getIdToken();
    if (token == null) {
      throw Exception('Could not get an auth token.');
    }
    return token;
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    return RetryPolicy.run(() async {
      final idToken = await _idToken();
      final res = await http.post(
        Uri.parse('${WorkerConfig.baseUrl}$path'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode(body),
      );
      final data = res.body.isNotEmpty
          ? jsonDecode(res.body) as Map<String, dynamic>
          : <String, dynamic>{};
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception(data['error'] ?? 'Request failed (${res.statusCode}).');
      }
      return data;
    });
  }

  Future<void> approveMilestone(String projectId, int milestoneIndex) async {
    await _post('/approveMilestone', {
      'projectId': projectId,
      'milestoneIndex': milestoneIndex,
    });
  }

  Future<void> submitFeedback(String projectId, int rating, String comment) async {
    await _post('/submitFeedback', {
      'projectId': projectId,
      'rating': rating,
      'comment': comment,
    });
  }

  /// Gets a chat_backend session for the current client. The client's
  /// own chatUsername/chatPassword are never sent to or stored on the
  /// device — the Worker reads them server-side (from a Firestore
  /// subdocument only it can access) and hands back only a token.
  Future<ChatSession> getChatToken() async {
    final data = await _post('/getChatToken', {});
    final token = data['token'] as String?;
    if (token == null || token.isEmpty) {
      throw Exception('Chat server did not return a token.');
    }
    return ChatSession(
      token: token,
      userId: data['userId'] as String?,
      conversationId: data['conversationId'] as String?,
    );
  }
}
