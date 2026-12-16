import 'package:flutter/material.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/skeleton_loader.dart';
import 'case_study_screen.dart';

class PortfolioScreen extends StatelessWidget {
  const PortfolioScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final firestoreService = FirestoreService();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Scaffold(
      appBar: AppBar(title: const Text('Our Work')),
      body: StreamBuilder(
        stream: firestoreService.watchPortfolio(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return ListView(
              padding: const EdgeInsets.all(20),
              children: const [SkeletonCard(), SkeletonCard(), SkeletonCard()],
            );
          }
          if (snapshot.hasError) {
            return Center(child: Text('Could not load portfolio.', style: TextStyle(color: textColor)));
          }
          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return Center(
              child: Text('No projects published yet.', style: TextStyle(color: AppColors.muted)),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data();
              return InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => CaseStudyScreen(data: data)),
                ),
                child: Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            data['title'] ?? 'Untitled',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: textColor),
                          ),
                        ),
                        Icon(Icons.arrow_forward, size: 16, color: textColor.withOpacity(0.5)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      data['description'] ?? '',
                      style: TextStyle(fontSize: 14, color: textColor.withOpacity(0.75), height: 1.4),
                    ),
                    if ((data['stack'] as List?)?.isNotEmpty ?? false) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: (data['stack'] as List)
                            .map((tech) => Chip(
                                  label: Text(tech.toString(), style: const TextStyle(fontSize: 11)),
                                  backgroundColor: isDark ? AppColors.black : AppColors.white,
                                  padding: EdgeInsets.zero,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
