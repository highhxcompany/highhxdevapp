import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class CaseStudyScreen extends StatelessWidget {
  final Map<String, dynamic> data;

  const CaseStudyScreen({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;
    final title = data['title'] ?? 'Untitled';
    final description = data['description'] ?? '';
    final stack = (data['stack'] as List?) ?? [];
    final problem = data['problem'] as String?;
    final approach = data['approach'] as String?;
    final result = data['result'] as String?;
    final builtBy = data['builtBy'] as String?;

    return Scaffold(
      appBar: AppBar(title: Text(title, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppTheme.logoStyle(size: 26, color: textColor)),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  description,
                  style: TextStyle(fontSize: 14, color: textColor.withOpacity(0.75), height: 1.5),
                ),
              ],
              if (stack.isNotEmpty) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: stack
                      .map((tech) => Chip(
                            label: Text(tech.toString(), style: const TextStyle(fontSize: 11)),
                            backgroundColor: isDark ? AppColors.black : AppColors.white,
                            padding: EdgeInsets.zero,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ))
                      .toList(),
                ),
              ],
              if (builtBy != null && builtBy.isNotEmpty) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(Icons.people_outline, size: 14, color: AppColors.muted),
                    const SizedBox(width: 6),
                    Text('Built by $builtBy', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ],
              if (problem != null && problem.isNotEmpty) ...[
                const SizedBox(height: 28),
                _sectionBlock(textColor, isDark, 'THE PROBLEM', problem),
              ],
              if (approach != null && approach.isNotEmpty) ...[
                const SizedBox(height: 20),
                _sectionBlock(textColor, isDark, 'OUR APPROACH', approach),
              ],
              if (result != null && result.isNotEmpty) ...[
                const SizedBox(height: 20),
                _sectionBlock(textColor, isDark, 'THE RESULT', result),
              ],
              if (problem == null && approach == null && result == null) ...[
                const SizedBox(height: 28),
                Text(
                  'No further case study details added for this project yet.',
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionBlock(Color textColor, bool isDark, String label, String body) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
          const SizedBox(height: 10),
          Text(body, style: TextStyle(fontSize: 14, color: textColor.withOpacity(0.85), height: 1.5)),
        ],
      ),
    );
  }
}
