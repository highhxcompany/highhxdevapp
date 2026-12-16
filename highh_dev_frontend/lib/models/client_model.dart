import 'package:cloud_firestore/cloud_firestore.dart';

class ClientModel {
  final String id;
  final String name;
  final String companyName;
  final String email;
  final List<String> projectIds;
  final String? fcmToken;
  final String referralCode;
  final int referralCredits;

  // IDs for the live chat backend (github.com/manish08k/chat_backend) —
  // just identifiers, not secrets, so they're fine on this document.
  // The actual chat_backend login credential is NOT here and never was
  // sent to the client: it lives in a Cloud-Functions-only Firestore
  // subdocument (clients/{uid}/private/credentials), and the app gets a
  // chat session by calling the getChatToken Cloud Function, which reads
  // that credential server-side and returns only a short-lived token.
  // See ClientActionsService.getChatToken and firestore.rules.
  final String? chatUserId;
  final String? chatConversationId;

  ClientModel({
    required this.id,
    required this.name,
    required this.companyName,
    required this.email,
    required this.projectIds,
    this.fcmToken,
    required this.referralCode,
    this.referralCredits = 0,
    this.chatUserId,
    this.chatConversationId,
  });

  factory ClientModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    // Backward-compatible: older docs may still have a single projectId field.
    final List<String> ids = data['projectIds'] != null
        ? List<String>.from(data['projectIds'])
        : (data['projectId'] != null ? [data['projectId'] as String] : []);
    return ClientModel(
      id: doc.id,
      name: data['name'] ?? '',
      companyName: data['companyName'] ?? '',
      email: data['email'] ?? '',
      projectIds: ids,
      fcmToken: data['fcmToken'],
      referralCode: data['referralCode'] ?? '',
      referralCredits: (data['referralCredits'] ?? 0) as int,
      chatUserId: data['chatUserId'],
      chatConversationId: data['chatConversationId'],
    );
  }
}
