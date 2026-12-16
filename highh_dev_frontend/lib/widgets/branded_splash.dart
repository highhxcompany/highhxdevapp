import 'package:flutter/material.dart';

/// Shown while Firebase auth state (and, if enabled, biometric unlock)
/// resolves — the moment right after the native launch screen hands off
/// to Flutter. Without this, that handoff shows a blank screen with a
/// bare spinner for a beat, which reads as a glitch rather than a loading
/// state. Uses the same logo + background as the native splash
/// (see pubspec.yaml's flutter_native_splash config) so the transition
/// between OS splash and in-app splash is seamless, not a mismatched cut.
class BrandedSplash extends StatelessWidget {
  const BrandedSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF0A0A0A),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(28)),
              child: Image(
                image: AssetImage('assets/branding/app_icon.jpg'),
                width: 120,
                height: 120,
                fit: BoxFit.cover,
              ),
            ),
            SizedBox(height: 24),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54),
            ),
          ],
        ),
      ),
    );
  }
}
