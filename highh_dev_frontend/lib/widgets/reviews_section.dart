import 'package:flutter/material.dart';
import '../services/firestore_service.dart';
import '../theme/app_theme.dart';
import 'skeleton_loader.dart';

class ReviewsSection extends StatelessWidget {
  const ReviewsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final firestoreService = FirestoreService();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return StreamBuilder(
      stream: firestoreService.watchTestimonials(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [SkeletonCard(), SkeletonCard()],
          );
        }
        if (snapshot.hasError) {
          // Backend not reachable yet, or no testimonials collection set
          // up — this section just quietly doesn't show, rather than
          // breaking the rest of the home screen.
          return const SizedBox.shrink();
        }
        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('WHAT CLIENTS SAY', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
            const SizedBox(height: 12),
            ...docs.map((doc) {
              final data = doc.data();
              final rating = (data['rating'] ?? 0) as int;
              final comment = data['comment'] as String? ?? '';
              final clientName = data['clientName'] as String? ?? 'A client';
              final companyName = data['companyName'] as String? ?? '';

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: List.generate(
                        5,
                        (i) => Icon(
                          i < rating ? Icons.star : Icons.star_border,
                          size: 16,
                          color: AppColors.pending,
                        ),
                      ),
                    ),
                    if (comment.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        comment,
                        style: TextStyle(fontSize: 14, color: textColor.withOpacity(0.85), height: 1.4),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      companyName.isNotEmpty ? '$clientName · $companyName' : clientName,
                      style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              );
            }),
          ],
        );
      },
    );
  }
}
