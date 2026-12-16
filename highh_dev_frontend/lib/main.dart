import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'firebase_options.dart';
import 'screens/auth_gate.dart';
import 'screens/setup_required_screen.dart';
import 'services/auth_service.dart';
import 'services/notification_service.dart';
import 'services/theme_provider.dart';
import 'theme/app_theme.dart';

/// True if firebase_options.dart still has the placeholder values from
/// the template — the single most common reason the app would otherwise
/// fail to open at all, with no explanation.
bool _looksLikePlaceholderConfig() {
  try {
    final options = DefaultFirebaseOptions.currentPlatform;
    return options.apiKey.contains('REPLACE_WITH') || options.appId.contains('REPLACE_WITH');
  } catch (_) {
    return true;
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (_looksLikePlaceholderConfig()) {
    runApp(const SetupRequiredScreen(
      reason: 'lib/firebase_options.dart still has placeholder values. '
          'Run flutterfire configure to connect a real Firebase project '
          'before login (client or admin) can work.',
    ));
    return;
  }

  runZonedGuarded(() async {
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    } catch (e) {
      runApp(SetupRequiredScreen(
        reason: 'Firebase failed to initialize: $e\n\n'
            'Check that the Firebase project in lib/firebase_options.dart '
            'still exists and this device has internet access.',
      ));
      return;
    }

    // Everything below is best-effort — none of it should stop the app
    // from opening, even if unconfigured or briefly unreachable.
    try {
      await FirebaseAppCheck.instance.activate(
        androidProvider: kDebugMode ? AndroidProvider.debug : AndroidProvider.playIntegrity,
        appleProvider: kDebugMode ? AppleProvider.debug : AppleProvider.appAttest,
      );
    } catch (e) {
      debugPrint('App Check activation skipped: $e');
    }

    try {
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(!kDebugMode);
      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        FirebaseCrashlytics.instance.recordFlutterFatalError(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
    } catch (e) {
      debugPrint('Crashlytics setup skipped: $e');
    }

    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
    } catch (e) {
      debugPrint('Firestore cache settings skipped: $e');
    }

    final themeProvider = ThemeProvider();
    await themeProvider.load();

    runApp(HighhDevApp(themeProvider: themeProvider));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService().init().catchError((e) {
        debugPrint('Notification setup skipped: $e');
      });
    });
  }, (error, stack) {
    debugPrint('Uncaught error: $error');
    try {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    } catch (_) {
      // Crashlytics itself isn't available — nothing more to do here.
    }
  });
}

class HighhDevApp extends StatelessWidget {
  final ThemeProvider themeProvider;

  const HighhDevApp({super.key, required this.themeProvider});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthService()),
        ChangeNotifierProvider.value(value: themeProvider),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) {
          return MaterialApp(
            title: 'highh',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: theme.themeMode,
            home: const AuthGate(),
          );
        },
      ),
    );
  }
}
