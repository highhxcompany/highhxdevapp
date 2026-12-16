import 'package:cloud_firestore/cloud_firestore.dart';

enum ProjectStage { planning, design, development, testing, delivered }

extension ProjectStageX on ProjectStage {
  String get label {
    switch (this) {
      case ProjectStage.planning:
        return 'Planning';
      case ProjectStage.design:
        return 'Design';
      case ProjectStage.development:
        return 'Development';
      case ProjectStage.testing:
        return 'Testing';
      case ProjectStage.delivered:
        return 'Delivered';
    }
  }

  static ProjectStage fromString(String value) {
    return ProjectStage.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ProjectStage.planning,
    );
  }
}

class Milestone {
  final String title;
  final bool done;
  final DateTime? date;
  final bool approved;
  final DateTime? approvedAt;

  Milestone({
    required this.title,
    required this.done,
    this.date,
    this.approved = false,
    this.approvedAt,
  });

  factory Milestone.fromMap(Map<String, dynamic> map) {
    return Milestone(
      title: map['title'] ?? '',
      done: map['done'] ?? false,
      date: map['date'] != null ? (map['date'] as Timestamp).toDate() : null,
      approved: map['approved'] ?? false,
      approvedAt: map['approvedAt'] != null ? (map['approvedAt'] as Timestamp).toDate() : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'done': done,
      'date': date != null ? Timestamp.fromDate(date!) : null,
      'approved': approved,
      'approvedAt': approvedAt != null ? Timestamp.fromDate(approvedAt!) : null,
    };
  }
}

class ProjectUpdate {
  final String message;
  final DateTime timestamp;

  ProjectUpdate({required this.message, required this.timestamp});

  factory ProjectUpdate.fromMap(Map<String, dynamic> map) {
    return ProjectUpdate(
      message: map['message'] ?? '',
      timestamp: (map['timestamp'] as Timestamp).toDate(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'message': message,
      'timestamp': Timestamp.fromDate(timestamp),
    };
  }
}

class InvoiceInfo {
  final double totalAmount;
  final double paidAmount;
  final String status; // "unpaid" | "partial" | "paid"
  final String? paymentLink;
  final String currency;

  InvoiceInfo({
    required this.totalAmount,
    required this.paidAmount,
    required this.status,
    this.paymentLink,
    this.currency = 'INR',
  });

  double get pendingAmount => (totalAmount - paidAmount).clamp(0, double.infinity).toDouble();

  factory InvoiceInfo.fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return InvoiceInfo(totalAmount: 0, paidAmount: 0, status: 'unpaid');
    }
    return InvoiceInfo(
      totalAmount: (map['totalAmount'] ?? 0).toDouble(),
      paidAmount: (map['paidAmount'] ?? 0).toDouble(),
      status: map['status'] ?? 'unpaid',
      paymentLink: map['paymentLink'],
      currency: map['currency'] ?? 'INR',
    );
  }
}

class FeedbackInfo {
  final int rating;
  final String comment;
  final DateTime? submittedAt;

  FeedbackInfo({required this.rating, required this.comment, this.submittedAt});

  factory FeedbackInfo.fromMap(Map<String, dynamic>? map) {
    if (map == null) return FeedbackInfo(rating: 0, comment: '');
    return FeedbackInfo(
      rating: (map['rating'] ?? 0) as int,
      comment: map['comment'] ?? '',
      submittedAt: map['submittedAt'] != null ? (map['submittedAt'] as Timestamp).toDate() : null,
    );
  }
}

class ProjectModel {
  final String id;
  final String clientId;
  final String title;
  final String description;
  final DateTime startDate;
  final DateTime? expectedDelivery;
  final ProjectStage stage;
  final int progressPercent;
  final List<Milestone> milestones;
  final List<ProjectUpdate> updates;
  final InvoiceInfo invoice;
  final FeedbackInfo? feedback;

  ProjectModel({
    required this.id,
    required this.clientId,
    required this.title,
    required this.description,
    required this.startDate,
    this.expectedDelivery,
    required this.stage,
    required this.progressPercent,
    required this.milestones,
    required this.updates,
    required this.invoice,
    this.feedback,
  });

  factory ProjectModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return ProjectModel(
      id: doc.id,
      clientId: data['clientId'] ?? '',
      title: data['title'] ?? 'Untitled Project',
      description: data['description'] ?? '',
      startDate: data['startDate'] != null
          ? (data['startDate'] as Timestamp).toDate()
          : DateTime.now(),
      expectedDelivery: data['expectedDelivery'] != null
          ? (data['expectedDelivery'] as Timestamp).toDate()
          : null,
      stage: ProjectStageX.fromString(data['stage'] ?? 'planning'),
      progressPercent: (data['progressPercent'] ?? 0) as int,
      milestones: ((data['milestones'] ?? []) as List)
          .map((m) => Milestone.fromMap(Map<String, dynamic>.from(m)))
          .toList(),
      updates: ((data['updates'] ?? []) as List)
          .map((u) => ProjectUpdate.fromMap(Map<String, dynamic>.from(u)))
          .toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp)),
      invoice: InvoiceInfo.fromMap(data['invoice']),
      feedback: data['feedback'] != null ? FeedbackInfo.fromMap(data['feedback']) : null,
    );
  }
}
