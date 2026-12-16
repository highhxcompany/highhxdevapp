import 'package:flutter_test/flutter_test.dart';
import 'package:highh_dev_app/models/chat_message.dart';

void main() {
  group('ChatReply.tryParse', () {
    test('parses a valid reply payload', () {
      final json = ChatReply(
        text: 'Sounds good, thanks!',
        quotedPreview: 'Can we push the deadline by a week?',
        quotedWasMine: false,
      ).toContentString();

      final reply = ChatReply.tryParse(json);

      expect(reply, isNotNull);
      expect(reply!.text, 'Sounds good, thanks!');
      expect(reply.quotedPreview, 'Can we push the deadline by a week?');
      expect(reply.quotedWasMine, false);
    });

    test('returns null for plain text messages', () {
      expect(ChatReply.tryParse('just a normal message'), isNull);
    });

    test('returns null for an attachment payload (different __type)', () {
      final attachmentJson = ChatAttachment(
        name: 'photo.jpg',
        url: 'https://example.com/p.jpg',
        mimeType: 'image/jpeg',
        sizeBytes: 1000,
      ).toContentString();

      expect(ChatReply.tryParse(attachmentJson), isNull);
    });

    test('returns null for reply JSON missing required fields', () {
      expect(ChatReply.tryParse('{"__type":"reply","text":"hi"}'), isNull);
    });
  });

  group('ChatMessage.displayText', () {
    ChatMessage baseMessage(String content) => ChatMessage(
          id: '1',
          conversationId: 'c1',
          senderId: 's1',
          content: content,
          createdAt: DateTime(2026, 1, 1),
          isMine: false,
        );

    test('returns the reply text for a reply message', () {
      final content = ChatReply(text: 'my reply', quotedPreview: 'original', quotedWasMine: true)
          .toContentString();
      expect(baseMessage(content).displayText, 'my reply');
    });

    test('returns the attachment name for an attachment message', () {
      final content = ChatAttachment(
        name: 'invoice.pdf',
        url: 'https://example.com/i.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 500,
      ).toContentString();
      expect(baseMessage(content).displayText, 'invoice.pdf');
    });

    test('returns the raw content for a plain text message', () {
      expect(baseMessage('hello there').displayText, 'hello there');
    });
  });
}
