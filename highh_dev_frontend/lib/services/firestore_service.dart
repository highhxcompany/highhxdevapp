import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/client_model.dart';
import '../models/lead_model.dart';
import '../models/project_file_model.dart';
import '../models/project_model.dart';
import '../utils/retry_policy.dart';

/// Thrown by every method below when Firebase hasn't been initialized
/// yet — lets the UI show its normal "couldn't load" state instead of a
/// raw, unhandled Firebase error.
class BackendNotReadyException implements Exception {
  @override
  String toString() => 'Not connected to a backend yet.';
}

class FirestoreService {
  FirebaseFirestore? get _dbOrNull {
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  Future<ClientModel?> getClientByUid(String uid) async {
    final db = _dbOrNull;
    if (db == null) throw BackendNotReadyException();
    final doc = await db.collection('clients').doc(uid).get();
    if (!doc.exists) return null;
    return ClientModel.fromDoc(doc);
  }

  Stream<ClientModel?> watchClient(String uid) {
    final db = _dbOrNull;
    if (db == null) return Stream.error(BackendNotReadyException());
    return db.collection('clients').doc(uid).snapshots().map(
          (doc) => doc.exists ? ClientModel.fromDoc(doc) : null,
        );
  }

  Stream<ProjectModel?> watchProject(String projectId) {
    final db = _dbOrNull;
    if (db == null) return Stream.error(BackendNotReadyException());
    return db.collection('projects').doc(projectId).snapshots().map(
          (doc) => doc.exists ? ProjectModel.fromDoc(doc) : null,
        );
  }

  /// Fetches all projects belonging to a client, for the project selector.
  Future<List<ProjectModel>> getProjectsForClient(List<String> projectIds) async {
    final db = _dbOrNull;
    if (db == null) throw BackendNotReadyException();
    if (projectIds.isEmpty) return [];
    final futures = projectIds.map((id) => db.collection('projects').doc(id).get());
    final docs = await Future.wait(futures);
    return docs.where((d) => d.exists).map((d) => ProjectModel.fromDoc(d)).toList();
  }

  Future<ClientModel?> getCurrentClient() async {
    String? uid;
    try {
      uid = FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      throw BackendNotReadyException();
    }
    if (uid == null) return null;
    return getClientByUid(uid);
  }

  /// Saves the device's FCM token onto the client's own record.
  /// Allowed by firestore.rules: a client may update only their fcmToken field.
  Future<void> saveFcmToken(String uid, String token) async {
    final db = _dbOrNull;
    if (db == null) throw BackendNotReadyException();
    await db.collection('clients').doc(uid).update({'fcmToken': token});
  }

  // --- Files ---

  Stream<List<ProjectFileModel>> watchFiles(String projectId) {
    final db = _dbOrNull;
    if (db == null) return Stream.error(BackendNotReadyException());
    return db
        .collection('projects')
        .doc(projectId)
        .collection('files')
        .orderBy('uploadedAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs.map((d) => ProjectFileModel.fromDoc(d)).toList());
  }

  // --- Public content: portfolio shown on the no-login side of the app ---

  Stream<QuerySnapshot<Map<String, dynamic>>> watchPortfolio() {
    final db = _dbOrNull;
    if (db == null) return Stream.error(BackendNotReadyException());
    return db
        .collection('portfolio')
        .orderBy('order', descending: false)
        .snapshots();
  }

  /// Client reviews — written automatically by submitFeedback when a
  /// client rates a delivered project 4 stars or higher (see the
  /// Cloudflare Worker's handleSubmitFeedback). Shown publicly on the
  /// home screen.
  Stream<QuerySnapshot<Map<String, dynamic>>> watchTestimonials() {
    final db = _dbOrNull;
    if (db == null) return Stream.error(BackendNotReadyException());
    return db
        .collection('testimonials')
        .orderBy('createdAt', descending: true)
        .limit(20)
        .snapshots();
  }

  // --- Leads: "I'm interested" / request-a-call button ---

  /// Creates a lead. A Python backend service watches this collection,
  /// assigns a reference code, places an automated follow-up call, and
  /// logs the lead to CSV. Returns the new lead's document ID so the
  /// app can watch it for the assigned code.
  ///
  /// Retried on transient failures — a dropped request here is a lost
  /// sales lead, not just a UI hiccup, so it's worth retrying before
  /// surfacing an error to the person filling out the form.
  Future<String> createLead(String name, String phone) async {
    final db = _dbOrNull;
    if (db == null) throw BackendNotReadyException();
    return RetryPolicy.run(() async {
      final doc = await db.collection('leads').add({
        'name': name,
        'phone': phone,
        'status': 'new',
        'code': null,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return doc.id;
    });
  }

  Stream<LeadModel?> watchLead(String leadId) {
    final db = _dbOrNull;
    if (db == null) return Stream.error(BackendNotReadyException());
    return db.collection('leads').doc(leadId).snapshots().map(
          (doc) => doc.exists ? LeadModel.fromDoc(doc) : null,
        );
  }
}
