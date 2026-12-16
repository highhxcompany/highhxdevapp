import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/client_model.dart';
import '../../models/project_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import 'client_dashboard_screen.dart';

class ProjectSelectorScreen extends StatelessWidget {
  final ClientModel client;

  const ProjectSelectorScreen({super.key, required this.client});

  @override
  Widget build(BuildContext context) {
    final firestoreService = FirestoreService();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Your Projects'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await context.read<AuthService>().signOut();
              if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
        ],
      ),
      body: FutureBuilder<List<ProjectModel>>(
        future: firestoreService.getProjectsForClient(client.projectIds),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final projects = snapshot.data ?? [];
          if (projects.isEmpty) {
            return Center(
              child: Text('No projects linked to your account yet.',
                  style: TextStyle(color: AppColors.muted)),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: projects.length,
            itemBuilder: (context, i) {
              final p = projects[i];
              return InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ClientDashboardScreen(client: client, project: p),
                  ),
                ),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.title,
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700, color: textColor)),
                            const SizedBox(height: 4),
                            Text(p.stage.label,
                                style: const TextStyle(fontSize: 13, color: AppColors.accent)),
                          ],
                        ),
                      ),
                      Icon(Icons.arrow_forward, color: textColor, size: 18),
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
