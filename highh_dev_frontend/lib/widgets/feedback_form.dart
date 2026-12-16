import 'package:flutter/material.dart';
import '../models/project_model.dart';
import '../services/client_actions_service.dart';
import '../theme/app_theme.dart';

class FeedbackForm extends StatefulWidget {
  final String projectId;
  final FeedbackInfo? existing;

  const FeedbackForm({super.key, required this.projectId, this.existing});

  @override
  State<FeedbackForm> createState() => _FeedbackFormState();
}

class _FeedbackFormState extends State<FeedbackForm> {
  final _actions = ClientActionsService();
  final _commentCtrl = TextEditingController();
  int _rating = 0;
  bool _submitting = false;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    if (widget.existing != null && widget.existing!.rating > 0) {
      _rating = widget.existing!.rating;
      _commentCtrl.text = widget.existing!.comment;
      _submitted = true;
    }
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_rating == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a rating.')),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      await _actions.submitFeedback(widget.projectId, _rating, _commentCtrl.text.trim());
      setState(() {
        _submitted = true;
        _submitting = false;
      });
    } catch (_) {
      setState(() => _submitting = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not submit feedback. Try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('RATE THIS PROJECT', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
          const SizedBox(height: 14),
          Row(
            children: List.generate(5, (i) {
              final starIndex = i + 1;
              return IconButton(
                padding: EdgeInsets.zero,
                onPressed: _submitted
                    ? null
                    : () => setState(() => _rating = starIndex),
                icon: Icon(
                  starIndex <= _rating ? Icons.star : Icons.star_border,
                  color: AppColors.pending,
                  size: 28,
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _commentCtrl,
            maxLines: 3,
            enabled: !_submitted,
            decoration: const InputDecoration(hintText: 'Any comments? (optional)'),
          ),
          const SizedBox(height: 14),
          if (_submitted)
            Text('Thanks for the feedback!',
                style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w600))
          else
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Submit Feedback'),
              ),
            ),
        ],
      ),
    );
  }
}
