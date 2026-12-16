import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../services/biometric_service.dart';
import '../theme/app_theme.dart';
import '../widgets/branded_splash.dart';
import 'admin/admin_dashboard_screen.dart';
import 'client/client_dashboard_screen.dart';
import 'public/public_home_screen.dart';

/// On launch: if a session is still active, check whether it's an admin
/// account (the `admin: true` custom claim — same claim
/// cloudflare-worker/src/index.js's requireAdmin checks server-side) or
/// a regular client, and route to the matching side of the app. This is
/// the same login screen and the same Firebase project for both — the
/// separation is the claim, not a different app or a different login
/// flow. Otherwise show the public zone. Client accounts are never
/// created here — only the admin issues credentials.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const BrandedSplash();
        }
        final user = snapshot.data;
        if (user != null) {
          return _RoleRouter(user: user);
        }
        return const PublicHomeScreen();
      },
    );
  }
}

/// Resolves the logged-in user's role (admin vs client) once, then routes
/// to the matching dashboard. A network hiccup while checking the claim
/// falls back to the client dashboard rather than blocking indefinitely —
/// the client dashboard's own data calls will surface a clear error if
/// something is actually wrong, rather than this screen hanging forever.
class _RoleRouter extends StatefulWidget {
  final User user;

  const _RoleRouter({required this.user});

  @override
  State<_RoleRouter> createState() => _RoleRouterState();
}

class _RoleRouterState extends State<_RoleRouter> {
  bool _checked = false;
  bool _isAdmin = false;

  @override
  void initState() {
    super.initState();
    _checkClaim();
  }

  Future<void> _checkClaim() async {
    try {
      final result = await widget.user.getIdTokenResult();
      if (!mounted) return;
      setState(() {
        _isAdmin = result.claims?['admin'] == true;
        _checked = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _checked = true); // falls back to _isAdmin = false
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked) return const BrandedSplash();
    if (_isAdmin) return const AdminDashboardScreen();
    return const _BiometricLock(child: ClientDashboardScreen());
  }
}

class _BiometricLock extends StatefulWidget {
  final Widget child;

  const _BiometricLock({required this.child});

  @override
  State<_BiometricLock> createState() => _BiometricLockState();
}

class _BiometricLockState extends State<_BiometricLock> {
  final _biometricService = BiometricService();
  bool _checked = false;
  bool _unlocked = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final enabled = await _biometricService.isEnabled();
    if (!enabled) {
      setState(() {
        _checked = true;
        _unlocked = true;
      });
      return;
    }
    final success = await _biometricService.authenticate();
    setState(() {
      _checked = true;
      _unlocked = success;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked) {
      return const BrandedSplash();
    }
    if (!_unlocked) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline, size: 40, color: AppColors.muted),
              const SizedBox(height: 16),
              const Text('Authentication required'),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: _check, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    return widget.child;
  }
}
