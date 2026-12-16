import 'package:flutter_test/flutter_test.dart';
import 'package:highh_dev_app/models/chat_message.dart';
import 'package:highh_dev_app/utils/chat_reconciliation.dart';

ChatMessage _msg({
  required String id,
  String? clientMsgId,
  required String content,
  bool isMine = false,
  MessageStatus status = MessageStatus.sent,
}) {
  return ChatMessage(
    id: id,
    clientMsgId: clientMsgId,
    conversationId: 'conv-1',
    senderId: isMine ? 'me' : 'them',
    content: content,
    createdAt: DateTime(2026, 1, 1),
    isMine: isMine,
    status: status,
  );
}

void main() {
  group('reconcileIncomingMessage', () {
    test('replaces the optimistic "sending" bubble on server confirmation', () {
      final optimistic = _msg(
        id: 'temp-123',
        clientMsgId: 'temp-123',
        content: 'hello',
        isMine: true,
        status: MessageStatus.sending,
      );
      final confirmed = _msg(
        id: 'server-999',
        clientMsgId: 'temp-123',
        content: 'hello',
        isMine: true,
      );

      final result = reconcileIncomingMessage([optimistic], confirmed);

      expect(result.length, 1, reason: 'should not duplicate — one bubble in, one bubble out');
      expect(result.first.id, 'server-999');
      expect(result.first.status, MessageStatus.sent);
    });

    test('does not duplicate a message that already exists by server id', () {
      final existing = _msg(id: 'server-1', content: 'hi');
      final redelivered = _msg(id: 'server-1', content: 'hi');

      final result = reconcileIncomingMessage([existing], redelivered);

      expect(result.length, 1);
    });

    test('appends a genuinely new incoming message', () {
      final existing = _msg(id: 'server-1', content: 'hi', isMine: true);
      final incoming = _msg(id: 'server-2', content: 'hey back', isMine: false);

      final result = reconcileIncomingMessage([existing], incoming);

      expect(result.length, 2);
      expect(result.last.content, 'hey back');
    });

    test('two different in-flight messages do not collide with each other', () {
      final first = _msg(
        id: 'a',
        clientMsgId: 'a',
        content: 'first',
        isMine: true,
        status: MessageStatus.sending,
      );
      final second = _msg(
        id: 'b',
        clientMsgId: 'b',
        content: 'second',
        isMine: true,
        status: MessageStatus.sending,
      );
      final confirmSecond = _msg(id: 'server-b', clientMsgId: 'b', content: 'second', isMine: true);

      final result = reconcileIncomingMessage([first, second], confirmSecond);

      expect(result.length, 2);
      expect(result[0].status, MessageStatus.sending, reason: 'unrelated pending message untouched');
      expect(result[1].status, MessageStatus.sent);
      expect(result[1].id, 'server-b');
    });

    test('original list is not mutated in place', () {
      final original = [_msg(id: '1', content: 'a')];
      final incoming = _msg(id: '2', content: 'b');

      reconcileIncomingMessage(original, incoming);

      expect(original.length, 1, reason: 'caller passed a list — function must not mutate it');
    });
  });
}
