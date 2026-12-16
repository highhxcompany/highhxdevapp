import 'package:flutter/material.dart';
import '../../services/admin_api_service.dart';
import '../../theme/app_theme.dart';

const _stages = ['planning', 'design', 'development', 'testing', 'delivered'];

class AdminProjectScreen extends StatefulWidget {
  final String projectId;

  const AdminProjectScreen({super.key, required this.projectId});

  @override
  State<AdminProjectScreen> createState() => _AdminProjectScreenState();
}

class _AdminProjectScreenState extends State<AdminProjectScreen> {
  final _adminApi = AdminApiService();
  final _updateController = TextEditingController();
  late Future<Map<String, dynamic>> _projectFuture;
  bool _saving = false;
  int? _localProgressOverride;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    setState(() => _projectFuture = _adminApi.getProject(widget.projectId));
  }

  @override
  void dispose() {
    _updateController.dispose();
    super.dispose();
  }

  Future<void> _setStage(String stage) async {
    setState(() => _saving = true);
    try {
      await _adminApi.updateProjectStatus(widget.projectId, stage: stage);
      _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Stage set to $stage — client notified.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setProgress(int percent) async {
    setState(() => _saving = true);
    try {
      await _adminApi.updateProjectStatus(widget.projectId, progressPercent: percent);
      _localProgressOverride = null;
      _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _postUpdate() async {
    final message = _updateController.text.trim();
    if (message.isEmpty) return;
    setState(() => _saving = true);
    try {
      await _adminApi.postUpdate(widget.projectId, message);
      _updateController.clear();
      _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Update posted — client notified.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Scaffold(
      appBar: AppBar(title: const Text('Manage Project')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _projectFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load project.\n${snapshot.error}',
                    textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
              ),
            );
          }

          final project = snapshot.data!;
          final currentStage = project['stage'] as String? ?? 'planning';
          final serverProgress = (project['progressPercent'] ?? 0) as int;
          final displayedProgress = _localProgressOverride ?? serverProgress;
          final updates = (project['updates'] as List?) ?? [];

          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(project['title'] ?? 'Untitled project',
                    style: AppTheme.logoStyle(size: 22, color: textColor)),
                const SizedBox(height: 4),
                Text('$displayedProgress% complete', style: const TextStyle(color: AppColors.muted)),
                const SizedBox(height: 24),

                Text('STAGE', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _stages.map((s) {
                    final selected = s == currentStage;
                    return ChoiceChip(
                      label: Text(s),
                      selected: selected,
                      onSelected: _saving ? null : (_) => _setStage(s),
                    );
                  }).toList(),
                ),

                const SizedBox(height: 24),
                Text('PROGRESS', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
                const SizedBox(height: 6),
                Slider(
                  value: displayedProgress.toDouble(),
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: '$displayedProgress%',
                  onChanged: _saving ? null : (v) => setState(() => _localProgressOverride = v.round()),
                  onChangeEnd: _saving ? null : (v) => _setProgress(v.round()),
                ),

                const SizedBox(height: 24),
                Text('POST AN UPDATE', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
                const SizedBox(height: 10),
                TextField(
                  controller: _updateController,
                  decoration: const InputDecoration(hintText: 'e.g. Backend deployed to staging'),
                  maxLines: 2,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _postUpdate,
                    child: _saving
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Post & Notify Client'),
                  ),
                ),

                const SizedBox(height: 28),
                Text('RECENT UPDATES', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
                const SizedBox(height: 10),
                if (updates.isEmpty)
                  Text('No updates yet.', style: TextStyle(color: AppColors.muted))
                else
                  ...updates.reversed.take(10).map((u) {
                    final map = u as Map;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        map['message']?.toString() ?? '',
                        style: TextStyle(fontSize: 13, color: textColor.withOpacity(0.85)),
                      ),
                    );
                  }),
              ],
            ),
          );
        },
      ),
    );
  }
}
