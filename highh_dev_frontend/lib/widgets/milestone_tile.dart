import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/project_model.dart';
import '../services/client_actions_service.dart';
import '../theme/app_theme.dart';

class MilestoneTile extends StatefulWidget {
  final Milestone milestone;
  final String projectId;
  final int index;

  const MilestoneTile({
    super.key,
    required this.milestone,
    required this.projectId,
    required this.index,
  });

  @override
  State<MilestoneTile> createState() => _MilestoneTileState();
}

class _MilestoneTileState extends State<MilestoneTile> {
  final _actions = ClientActionsService();

  // Optimistic override — flips the UI the instant the button is tapped,
  // rather than waiting on the network round trip + Firestore write +
  // stream propagation before showing anything changed. The real-time
  // project stream eventually confirms it (widget.milestone.approved
  // becomes true for good), at which point this flag is just redundant
  // with reality; on failure it's rolled back and an error is shown.
  bool _optimisticApproved = false;

  Future<void> _approve() async {
    setState(() => _optimisticApproved = true);
    try {
      await _actions.approveMilestone(widget.projectId, widget.index);
    } catch (_) {
      if (mounted) {
        setState(() => _optimisticApproved = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not approve. Try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final m = widget.milestone;
    final isApproved = m.approved || _optimisticApproved;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: m.done ? AppColors.success : Colors.transparent,
              border: Border.all(
                color: m.done ? AppColors.success : AppColors.pending,
                width: 2,
              ),
            ),
            child: m.done ? const Icon(Icons.check, size: 14, color: Colors.white) : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.white : AppColors.black,
                  ),
                ),
                if (m.date != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      DateFormat('MMM d, yyyy').format(m.date!),
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ),
                if (m.done && isApproved)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Icon(Icons.verified, size: 14, color: AppColors.accent),
                        SizedBox(width: 4),
                        Text('Approved by you',
                            style: TextStyle(fontSize: 11, color: AppColors.accent)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (m.done && !isApproved)
            TextButton(
              onPressed: _approve,
              child: const Text('Approve', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
