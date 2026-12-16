import '../models/chat_message.dart';

/// Decides how an incoming message (from the WebSocket — either the
/// server's confirmation of something we sent, or a new message from
/// the other side) should be merged into the currently displayed list.
///
/// Pulled out of LiveChatTab as a pure function specifically so this
/// logic — the part most likely to silently regress into duplicate or
/// stuck-"sending" bubbles — can be unit tested without spinning up a
/// widget tree or a real socket connection.
List<ChatMessage> reconcileIncomingMessage(
  List<ChatMessage> messages,
  ChatMessage incoming,
) {
  final updated = List<ChatMessage>.from(messages);

  // Case 1: this is the server confirming a message we already showed
  // optimistically (matched by the client-generated ID, since the
  // optimistic bubble never had a server-assigned one).
  final pendingIndex = updated.indexWhere((m) =>
      m.status == MessageStatus.sending &&
      m.clientMsgId != null &&
      m.clientMsgId == incoming.clientMsgId);
  if (pendingIndex != -1) {
    updated[pendingIndex] = incoming.copyWith(status: MessageStatus.sent);
    return updated;
  }

  // Case 2: we've already got this exact message (e.g. a reconnect
  // redelivered it, or history and a live event overlapped) — replace
  // rather than duplicate.
  final dupeIndex = incoming.id.isNotEmpty ? updated.indexWhere((m) => m.id == incoming.id) : -1;
  if (dupeIndex != -1) {
    updated[dupeIndex] = incoming;
    return updated;
  }

  // Case 3: genuinely new — append.
  updated.add(incoming);
  return updated;
}
