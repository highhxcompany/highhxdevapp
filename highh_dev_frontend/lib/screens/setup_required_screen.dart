import 'package:flutter/material.dart';

/// Shown instead of crashing when Firebase isn't configured yet — most
/// commonly because firebase_options.dart still has the placeholder
/// values from the template and `flutterfire configure` hasn't been run.
/// A blank screen or a raw exception here is much harder to diagnose
/// than this being explicit about exactly what's missing and what to run.
class SetupRequiredScreen extends StatelessWidget {
  final String reason;

  const SetupRequiredScreen({super.key, required this.reason});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF0A0A0A),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.build_circle_outlined, color: Colors.white, size: 40),
                  const SizedBox(height: 16),
                  const Text(
                    'Setup required',
                    style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    reason,
                    style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.5),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'dart pub global activate flutterfire_cli\n'
                      'flutterfire configure --project=<your-firebase-project-id>',
                      style: TextStyle(
                        color: Colors.white,
                        fontFamily: 'monospace',
                        fontSize: 13,
                        height: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'This regenerates lib/firebase_options.dart with your real project\'s keys. See README.md step 1.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
