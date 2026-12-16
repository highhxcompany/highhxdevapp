import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class ServicesScreen extends StatelessWidget {
  const ServicesScreen({super.key});

  static const List<Map<String, String>> _services = [
    {
      'title': 'Freelance Development',
      'desc': 'End-to-end product builds — web, mobile, and backend — for startups and businesses.'
    },
    {
      'title': 'Client Projects',
      'desc': 'Ongoing engineering partnerships with dedicated tracking and delivery milestones.'
    },
    {
      'title': 'Internship Program',
      'desc': 'Structured training for new engineers on real, production-grade codebases.'
    },
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Scaffold(
      appBar: AppBar(title: const Text('Services')),
      body: ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: _services.length,
        itemBuilder: (context, i) {
          final s = _services[i];
          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s['title']!,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: textColor)),
                const SizedBox(height: 6),
                Text(s['desc']!,
                    style: TextStyle(fontSize: 14, color: textColor.withOpacity(0.75), height: 1.4)),
              ],
            ),
          );
        },
      ),
    );
  }
}
