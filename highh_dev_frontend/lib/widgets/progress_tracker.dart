import 'package:flutter/material.dart';
import '../models/project_model.dart';
import '../theme/app_theme.dart';

class ProgressTracker extends StatelessWidget {
  final ProjectStage currentStage;
  final int progressPercent;

  const ProgressTracker({
    super.key,
    required this.currentStage,
    required this.progressPercent,
  });

  @override
  Widget build(BuildContext context) {
    final stages = ProjectStage.values;
    final currentIndex = stages.indexOf(currentStage);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark ? AppColors.white : AppColors.black;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'PROGRESS',
              style: AppTheme.logoStyle(
                size: 12,
                color: AppColors.muted,
              ),
            ),
            Text(
              '$progressPercent%',
              style: AppTheme.logoStyle(size: 14, color: baseColor),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progressPercent / 100,
            minHeight: 8,
            backgroundColor: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: List.generate(stages.length, (i) {
            final isDone = i < currentIndex;
            final isActive = i == currentIndex;
            final color = isDone || isActive ? AppColors.accent : AppColors.muted;
            return Expanded(
              child: Column(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isDone ? AppColors.accent : Colors.transparent,
                      border: Border.all(color: color, width: 2),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    stages[i].label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                      color: isActive ? baseColor : AppColors.muted,
                    ),
                  ),
                ],
              ),
            );
          }),
        ),
      ],
    );
  }
}
