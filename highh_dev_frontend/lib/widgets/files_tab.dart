import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/project_file_model.dart';
import '../services/firestore_service.dart';
import '../theme/app_theme.dart';
import 'skeleton_loader.dart';

class FilesTab extends StatelessWidget {
  final String projectId;

  const FilesTab({super.key, required this.projectId});

  Future<void> _open(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !await canLaunchUrl(uri)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Could not open file.')));
      }
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final firestoreService = FirestoreService();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return StreamBuilder<List<ProjectFileModel>>(
      stream: firestoreService.watchFiles(projectId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: const [SkeletonCard(), SkeletonCard()],
          );
        }
        final files = snapshot.data ?? [];
        if (files.isEmpty) {
          return Center(
            child: Text('No files shared yet.', style: TextStyle(color: AppColors.muted)),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(20),
          itemCount: files.length,
          itemBuilder: (context, i) {
            final f = files[i];
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.insert_drive_file_outlined, color: AppColors.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(f.name,
                            style: TextStyle(fontWeight: FontWeight.w600, color: textColor)),
                        const SizedBox(height: 2),
                        Text(f.readableSize, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.download, color: textColor),
                    onPressed: () => _open(context, f.url),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
