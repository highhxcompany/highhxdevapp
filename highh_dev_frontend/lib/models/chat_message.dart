import 'dart:convert';

enum MessageStatus { sending, sent, read }

/// A file/image attached to a chat message. Attachments aren't a native
/// chat_backend concept (its protocol only carries a plain text
/// `content` string) — so an attachment is just a message whose content
/// is this JSON, by convention, on both ends (client app, admin console,
/// admin-cli). Anything that doesn't match this shape is treated as an
/// ordinary text message, so this never breaks compatibility with plain
/// messages already in a conversation's history.
class ChatAttachment {
  final String name;
  final String url;
  final String mimeType;
  final int sizeBytes;

  ChatAttachment({
    required this.name,
    required this.url,
    required this.mimeType,
    required this.sizeBytes,
  });

  bool get isImage => mimeType.startsWith('image/');

  String get readableSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static ChatAttachment? tryParse(String content) {
    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map || decoded['__type'] != 'attachment') return null;
      final url = decoded['url'];
      final name = decoded['name'];
      if (url is! String || name is! String) return null;
      return ChatAttachment(
        name: name,
        url: url,
        mimeType: decoded['mimeType'] is String ? decoded['mimeType'] : 'application/octet-stream',
        sizeBytes: decoded['sizeBytes'] is int ? decoded['sizeBytes'] : 0,
      );
    } catch (_) {
      return null; // Not JSON, or not our shape — it's just a text message.
    }
  }

  String toContentString() {
    return jsonEncode({
      '__type': 'attachment',
      'name': name,
      'url': url,
      'mimeType': mimeType,
      'sizeBytes': sizeBytes,
    });
  }
}

/// A reply/quote — same convention as ChatAttachment: a message whose
/// content is this JSON shape instead of plain text. [quotedPreview] is
/// always a plain string (truncated), even when the original message
/// being replied to was itself an attachment (e.g. "📎 invoice.pdf").
class ChatReply {
  final String text;
  final String quotedPreview;
  final bool quotedWasMine;

  ChatReply({
    required this.text,
    required this.quotedPreview,
    required this.quotedWasMine,
  });

  static ChatReply? tryParse(String content) {
    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map || decoded['__type'] != 'reply') return null;
      final text = decoded['text'];
      final quotedPreview = decoded['quotedPreview'];
      if (text is! String || quotedPreview is! String) return null;
      return ChatReply(
        text: text,
        quotedPreview: quotedPreview,
        quotedWasMine: decoded['quotedWasMine'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  String toContentString() {
    return jsonEncode({
      '__type': 'reply',
      'text': text,
      'quotedPreview': quotedPreview,
      'quotedWasMine': quotedWasMine,
    });
  }
}

class ChatMessage {
  final String id;
  final String? clientMsgId;
  final String conversationId;
  final String senderId;
  final String content;
  final DateTime createdAt;
  final bool isMine;
  final MessageStatus status;

  ChatMessage({
    required this.id,
    this.clientMsgId,
    required this.conversationId,
    required this.senderId,
    required this.content,
    required this.createdAt,
    required this.isMine,
    this.status = MessageStatus.sent,
  });

  /// Non-null only when this message's content is a recognized attachment
  /// payload — check this before `content` when rendering a bubble.
  ChatAttachment? get attachment => ChatAttachment.tryParse(content);

  /// Non-null only when this message is a reply/quote. Mutually exclusive
  /// with [attachment] in practice — a message is either plain text, an
  /// attachment, or a reply, never more than one.
  ChatReply? get reply => ChatReply.tryParse(content);

  /// The text actually worth showing/searching for this message,
  /// regardless of which of the three shapes above it is.
  String get displayText {
    final r = reply;
    if (r != null) return r.text;
    final a = attachment;
    if (a != null) return a.name;
    return content;
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json, String myUserId) {
    final senderId = json['sender_id']?.toString() ?? '';
    final clientMsgId = json['client_msg_id']?.toString();
    final serverId = json['id']?.toString();
    return ChatMessage(
      id: serverId ?? clientMsgId ?? '',
      clientMsgId: clientMsgId,
      conversationId: json['conversation_id']?.toString() ?? '',
      senderId: senderId,
      content: json['content'] ?? '',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at']) ?? DateTime.now()
          : DateTime.now(),
      isMine: senderId == myUserId,
      status: json['read_at'] != null ? MessageStatus.read : MessageStatus.sent,
    );
  }

  ChatMessage copyWith({MessageStatus? status, String? id}) {
    return ChatMessage(
      id: id ?? this.id,
      clientMsgId: clientMsgId,
      conversationId: conversationId,
      senderId: senderId,
      content: content,
      createdAt: createdAt,
      isMine: isMine,
      status: status ?? this.status,
    );
  }
}
