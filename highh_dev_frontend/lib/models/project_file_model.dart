import 'package:cloud_firestore/cloud_firestore.dart';

class ProjectFileModel {
  final String id;
  final String name;
  final String url;
  final int sizeBytes;
  final DateTime uploadedAt;

  ProjectFileModel({
    required this.id,
    required this.name,
    required this.url,
    required this.sizeBytes,
    required this.uploadedAt,
  });

  factory ProjectFileModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return ProjectFileModel(
      id: doc.id,
      name: data['name'] ?? 'file',
      url: data['url'] ?? '',
      sizeBytes: (data['sizeBytes'] ?? 0) as int,
      uploadedAt: data['uploadedAt'] != null
          ? (data['uploadedAt'] as Timestamp).toDate()
          : DateTime.now(),
    );
  }

  String get readableSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
