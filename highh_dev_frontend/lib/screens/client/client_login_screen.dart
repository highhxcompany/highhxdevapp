import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/auth_service.dart';
import '../../services/biometric_service.dart';
import '../../services/firestore_service.dart';
import '../../services/notification_service.dart';
import '../../theme/app_theme.dart';
import 'client_dashboard_screen.dart';
import 'project_selector_screen.dart';

class ClientLoginScreen extends StatefulWidget {
  const ClientLoginScreen({super.key});

  @override
  State<ClientLoginScreen> createState() => _ClientLoginScreenState();
}

class _ClientLoginScreenState extends State<ClientLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _idCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  bool _obscure = true;

  @override
  void dispose() {
    _idCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final authService = context.read<AuthService>();
    final error = await authService.signIn(_idCtrl.text.trim(), _passCtrl.text.trim());

    if (!mounted) return;

    if (error != null) {
      setState(() {
        _loading = false;
        _error = error;
      });
      return;
    }

    final uid = authService.currentUser?.uid;
    if (uid != null) {
      // Link this device for push notifications; failure here shouldn't
      // block login.
      NotificationService().registerTokenForClient(uid).catchError((_) {});

      // Offer biometric unlock for next time, if the device supports it.
      final biometricService = BiometricService();
      if (await biometricService.isDeviceSupported() && !(await biometricService.isEnabled())) {
        if (mounted) await _offerBiometric(biometricService);
      }
    }

    final firestoreService = FirestoreService();
    final client = await firestoreService.getCurrentClient();

    if (!mounted) return;
    setState(() => _loading = false);

    if (client == null || client.projectIds.isEmpty) {
      setState(() => _error = 'No project is linked to this account yet.');
      return;
    }

    if (client.projectIds.length == 1) {
      final projects = await firestoreService.getProjectsForClient(client.projectIds);
      if (!mounted) return;
      if (projects.isEmpty) {
        setState(() => _error = 'Project not found.');
        return;
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ClientDashboardScreen(client: client, project: projects.first),
        ),
      );
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => ProjectSelectorScreen(client: client)),
      );
    }
  }

  Future<void> _offerBiometric(BiometricService biometricService) async {
    final enable = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enable Face ID / Fingerprint?'),
        content: const Text('Unlock the app faster next time without typing your password.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enable')),
        ],
      ),
    );
    if (enable == true) {
      await biometricService.setEnabled(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: SingleChildScrollView(
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('highh', style: AppTheme.logoStyle(size: 32, color: textColor)),
                    const SizedBox(height: 8),
                    Text('Client Portal', style: TextStyle(fontSize: 15, color: textColor.withOpacity(0.6))),
                    const SizedBox(height: 32),
                    TextFormField(
                      controller: _idCtrl,
                      decoration: const InputDecoration(hintText: 'Client ID'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passCtrl,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        hintText: 'Password',
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility, size: 20),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _login,
                        child: _loading
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Log in'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Accounts are issued by highh. Contact us if you\nneed access to your project.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.4),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
