import 'package:flutter/material.dart';
import '../../models/lead_model.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';

class RequestCallScreen extends StatefulWidget {
  const RequestCallScreen({super.key});

  @override
  State<RequestCallScreen> createState() => _RequestCallScreenState();
}

class _RequestCallScreenState extends State<RequestCallScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _firestoreService = FirestoreService();

  bool _submitting = false;
  String? _leadId;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      final id = await _firestoreService.createLead(
        _nameCtrl.text.trim(),
        _phoneCtrl.text.trim(),
      );
      setState(() {
        _leadId = id;
        _submitting = false;
      });
    } catch (_) {
      setState(() => _submitting = false);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Could not submit. Please try again.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Scaffold(
      appBar: AppBar(title: const Text('Request a Call')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _leadId != null ? _buildConfirmation(textColor) : _buildForm(),
        ),
      ),
    );
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Leave your number and we\'ll call you shortly to talk through your project.',
              style: TextStyle(fontSize: 14, color: AppColors.muted, height: 1.4),
            ),
            const SizedBox(height: 24),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(hintText: 'Your name'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(hintText: 'Phone number, with country code'),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Required';
                final cleaned = v.trim().replaceAll(RegExp(r'[\s-]'), '');
                if (!RegExp(r'^\+?[0-9]{8,15}$').hasMatch(cleaned)) {
                  return 'Enter a valid phone number, e.g. +919876543210';
                }
                return null;
              },
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Request Callback'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfirmation(Color textColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return StreamBuilder<LeadModel?>(
      stream: _firestoreService.watchLead(_leadId!),
      builder: (context, snapshot) {
        final lead = snapshot.data;
        final code = lead?.code;
        final status = lead?.status ?? 'new';

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.check_circle, color: AppColors.success, size: 48),
            const SizedBox(height: 16),
            const Text(
              'Got it — we\'ll call you shortly.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 24),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('REFERENCE CODE', style: AppTheme.logoStyle(size: 11, color: AppColors.muted)),
                  const SizedBox(height: 8),
                  code != null
                      ? Text(code, style: AppTheme.logoStyle(size: 22, color: textColor))
                      : Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text('Generating...', style: TextStyle(color: AppColors.muted)),
                          ],
                        ),
                  const SizedBox(height: 14),
                  Text(
                    status == 'called'
                        ? 'Our system has placed a call to your number.'
                        : status == 'call_failed'
                            ? 'We couldn\'t reach you automatically — our team will call manually.'
                            : 'Quote this code if you contact us about this request.',
                    style: TextStyle(fontSize: 12, color: textColor.withOpacity(0.7)),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
