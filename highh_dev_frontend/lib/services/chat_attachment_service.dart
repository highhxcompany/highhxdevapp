import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../config/cloudinary_config.dart';
import '../models/chat_message.dart';
import '../utils/retry_policy.dart';

/// Uploads chat attachments to Cloudinary (images/files shared between
/// client and admin). Uses an unsigned upload preset — Cloudinary's
/// documented, standard way to upload directly from a mobile app without
/// putting an API secret on the device. See lib/config/cloudinary_config.dart.
class ChatAttachmentService {
  Future<ChatAttachment> upload({
    required File file,
    required String conversationId,
    required String fileName,
    required String mimeType,
  }) async {
    return RetryPolicy.run(() async {
      final resourceType = mimeType.startsWith('image/')
          ? 'image'
          : mimeType.startsWith('video/')
              ? 'video'
              : 'raw';

      final uri = Uri.parse(CloudinaryConfig.uploadUrl(resourceType));
      final request = http.MultipartRequest('POST', uri)
        ..fields['upload_preset'] = CloudinaryConfig.uploadPreset
        // Groups every attachment from this conversation together in the
        // Cloudinary media library — makes cleanup/moderation easier later.
        ..fields['folder'] = 'chat-attachments/$conversationId'
        ..files.add(await http.MultipartFile.fromPath('file', file.path, filename: fileName));

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode != 200) {
        throw Exception('Cloudinary upload failed (${response.statusCode}): ${response.body}');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final url = data['secure_url'] as String?;
      if (url == null) {
        throw Exception('Cloudinary did not return a URL.');
      }

      return ChatAttachment(
        name: fileName,
        url: url,
        mimeType: mimeType,
        sizeBytes: (data['bytes'] as num?)?.toInt() ?? await file.length(),
      );
    });
  }
}
