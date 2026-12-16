import 'package:flutter_test/flutter_test.dart';
import 'package:highh_dev_app/models/chat_message.dart';

void main() {
  group('ChatAttachment.tryParse', () {
    test('parses a valid attachment payload', () {
      final json =
          '{"__type":"attachment","name":"invoice.pdf","url":"https://example.com/f.pdf","mimeType":"application/pdf","sizeBytes":204800}';

      final attachment = ChatAttachment.tryParse(json);

      expect(attachment, isNotNull);
      expect(attachment!.name, 'invoice.pdf');
      expect(attachment.mimeType, 'application/pdf');
      expect(attachment.isImage, false);
      expect(attachment.readableSize, '200.0 KB');
    });

    test('recognizes an image mime type', () {
      final json =
          '{"__type":"attachment","name":"photo.jpg","url":"https://example.com/p.jpg","mimeType":"image/jpeg","sizeBytes":1048576}';

      final attachment = ChatAttachment.tryParse(json);

      expect(attachment!.isImage, true);
      expect(attachment.readableSize, '1.0 MB');
    });

    test('returns null for plain text messages', () {
      expect(ChatAttachment.tryParse('hey, got a minute to chat?'), isNull);
    });

    test('returns null for unrelated JSON', () {
      expect(ChatAttachment.tryParse('{"foo":"bar"}'), isNull);
    });

    test('returns null for JSON missing required fields', () {
      expect(ChatAttachment.tryParse('{"__type":"attachment","name":"x.png"}'), isNull);
    });

    test('round-trips through toContentString', () {
      final original = ChatAttachment(
        name: 'design.fig',
        url: 'https://example.com/design.fig',
        mimeType: 'application/octet-stream',
        sizeBytes: 5000,
      );

      final parsed = ChatAttachment.tryParse(original.toContentString());

      expect(parsed!.name, original.name);
      expect(parsed.url, original.url);
      expect(parsed.sizeBytes, original.sizeBytes);
    });
  });
}
