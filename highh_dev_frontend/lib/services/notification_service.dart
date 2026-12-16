import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'firestore_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Runs in a separate isolate when the app is backgrounded/terminated.
  // Nothing to do here — the OS shows the notification automatically for
  // notification-type FCM payloads.
}

class NotificationService {
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final FirestoreService _firestoreService = FirestoreService();

  Future<void> init() async {
    await _messaging.requestPermission(alert: true, badge: true, sound: true);

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _localNotifications.initialize(initSettings);

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    // Foreground messages don't show a system tray notification by default —
    // surface them manually so the client sees updates while the app is open.
    FirebaseMessaging.onMessage.listen((message) {
      final notification = message.notification;
      if (notification != null) {
        _localNotifications.show(
          notification.hashCode,
          notification.title,
          notification.body,
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'project_updates',
              'Project Updates',
              channelDescription: 'Notifications about your project progress',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
        );
      }
    });
  }

  /// Call after a client logs in — links this device's push token to their
  /// account so Cloud Functions can notify them.
  Future<void> registerTokenForClient(String uid) async {
    try {
      final token = await _messaging.getToken();
      if (token != null) {
        await _firestoreService.saveFcmToken(uid, token);
      }
      _messaging.onTokenRefresh.listen((newToken) {
        _firestoreService.saveFcmToken(uid, newToken);
      });
    } catch (e) {
      debugPrint('FCM token registration failed: $e');
    }
  }
}
