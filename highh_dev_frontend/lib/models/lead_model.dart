import 'package:cloud_firestore/cloud_firestore.dart';

class LeadModel {
  final String id;
  final String name;
  final String phone;
  final String? code;
  final String status; // "new" | "called" | "call_failed"

  LeadModel({
    required this.id,
    required this.name,
    required this.phone,
    this.code,
    required this.status,
  });

  factory LeadModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return LeadModel(
      id: doc.id,
      name: data['name'] ?? '',
      phone: data['phone'] ?? '',
      code: data['code'],
      status: data['status'] ?? 'new',
    );
  }
}
