import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../config/worker_config.dart';
import '../utils/retry_policy.dart';

class AdminClientSummary {
  final String id;
  final String name;
  final String companyName;
  final List<String> projectIds;

  AdminClientSummary({
    required this.id,
    required this.name,
    required this.companyName,
    required this.projectIds,
  });

  factory AdminClientSummary.fromJson(Map<String, dynamic> json) {
    return AdminClientSummary(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      companyName: json['companyName'] ?? '',
      projectIds: List<String>.from(json['projectIds'] ?? []),
    );
  }
}

/// Calls the "company side" routes on the Cloudflare Worker — the same
/// backend the client app and admin-cli both use, but these specific
/// routes require the `admin: true` custom claim on the caller's Firebase
/// Auth account (see cloudflare-worker/src/index.js's requireAdmin).
/// A client account without that claim gets a 403 from these calls, not
/// another client's data.
class AdminApiService {
  Future<String> _idToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Not logged in.');
    final token = await user.getIdToken();
    if (token == null) throw Exception('Could not get an auth token.');
    return token;
  }

  Future<Map<String, String>> _authHeaders() async {
    return {'Authorization': 'Bearer ${await _idToken()}'};
  }

  Future<List<AdminClientSummary>> listClients() async {
    return RetryPolicy.run(() async {
      final res = await http.get(
        Uri.parse('${WorkerConfig.baseUrl}/adminListClients'),
        headers: await _authHeaders(),
      );
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200) {
        throw Exception(data['error'] ?? 'Failed to load clients (${res.statusCode}).');
      }
      return (data['clients'] as List)
          .map((c) => AdminClientSummary.fromJson(c as Map<String, dynamic>))
          .toList();
    });
  }

  Future<Map<String, dynamic>> getProject(String projectId) async {
    return RetryPolicy.run(() async {
      final res = await http.get(
        Uri.parse('${WorkerConfig.baseUrl}/adminGetProject?projectId=$projectId'),
        headers: await _authHeaders(),
      );
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200) {
        throw Exception(data['error'] ?? 'Failed to load project (${res.statusCode}).');
      }
      return data;
    });
  }

  Future<void> updateProjectStatus(String projectId, {String? stage, int? progressPercent}) async {
    await RetryPolicy.run(() async {
      final res = await http.post(
        Uri.parse('${WorkerConfig.baseUrl}/adminUpdateProjectStatus'),
        headers: {'Content-Type': 'application/json', ...await _authHeaders()},
        body: jsonEncode({
          'projectId': projectId,
          if (stage != null) 'stage': stage,
          if (progressPercent != null) 'progressPercent': progressPercent,
        }),
      );
      if (res.statusCode != 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        throw Exception(data['error'] ?? 'Failed to update status (${res.statusCode}).');
      }
    });
  }

  Future<void> postUpdate(String projectId, String message) async {
    await RetryPolicy.run(() async {
      final res = await http.post(
        Uri.parse('${WorkerConfig.baseUrl}/adminPostUpdate'),
        headers: {'Content-Type': 'application/json', ...await _authHeaders()},
        body: jsonEncode({'projectId': projectId, 'message': message}),
      );
      if (res.statusCode != 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        throw Exception(data['error'] ?? 'Failed to post update (${res.statusCode}).');
      }
    });
  }
}
