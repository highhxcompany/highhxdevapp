/// Cloudinary account details for sharing images/files in chat.
///
/// Setup (cloudinary.com console, free tier is fine):
///   1. Copy your "Cloud name" from the dashboard.
///   2. Settings → Upload → Upload presets → Add upload preset →
///      set Signing Mode to "Unsigned" → save it → copy its name here.
/// Unsigned presets are the standard, documented way to upload directly
/// from a mobile app without exposing your API secret on the device.
class CloudinaryConfig {
  static const String cloudName = 'REPLACE_WITH_YOUR_CLOUDINARY_CLOUD_NAME';
  static const String uploadPreset = 'REPLACE_WITH_YOUR_UNSIGNED_UPLOAD_PRESET';

  static String uploadUrl(String resourceType) =>
      'https://api.cloudinary.com/v1_1/$cloudName/$resourceType/upload';
}
