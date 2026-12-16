import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/admin_api_service.dart';
import '../../services/auth_service.dart';
import '../../services/theme_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/skeleton_loader.dart';
import 'admin_project_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final _adminApi = AdminApiService();
  late Future<List<AdminClientSummary>> _clientsFuture;

  @override
  void initState() {
    super.initState();
    _clientsFuture = _adminApi.listClients();
  }

  void _refresh() {
    setState(() => _clientsFuture = _adminApi.listClients());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Scaffold(
      appBar: AppBar(
        title: const Text('highh — Company'),
        actions: [
          IconButton(
            icon: Icon(context.watch<ThemeProvider>().isDark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => context.read<ThemeProvider>().toggle(),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await context.read<AuthService>().signOut();
              if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        child: FutureBuilder<List<AdminClientSummary>>(
          future: _clientsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return ListView(
                padding: const EdgeInsets.all(20),
                children: const [SkeletonCard(), SkeletonCard(), SkeletonCard()],
              );
            }
            if (snapshot.hasError) {
              return ListView(
                children: [
                  const SizedBox(height: 80),
                  Icon(Icons.error_outline, size: 40, color: AppColors.muted),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      'Could not load clients.\n${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Center(child: ElevatedButton(onPressed: _refresh, child: const Text('Retry'))),
                ],
              );
            }

            final clients = snapshot.data ?? [];
            if (clients.isEmpty) {
              return ListView(
                children: [
                  const SizedBox(height: 100),
                  Center(
                    child: Text('No clients yet. Create one with admin-cli.',
                        style: TextStyle(color: AppColors.muted)),
                  ),
                ],
              );
            }

            return ListView.builder(
              padding: const EdgeInsets.all(20),
              itemCount: clients.length,
              itemBuilder: (context, i) {
                final c = clients[i];
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ExpansionTile(
                    title: Text(c.name, style: TextStyle(fontWeight: FontWeight.w700, color: textColor)),
                    subtitle: Text(
                      c.companyName.isNotEmpty ? c.companyName : '${c.projectIds.length} project(s)',
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                    children: c.projectIds.isEmpty
                        ? [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Text('No projects linked.', style: TextStyle(color: AppColors.muted)),
                            ),
                          ]
                        : c.projectIds
                            .map((projectId) => ListTile(
                                  title: Text('Project $projectId', style: const TextStyle(fontSize: 13)),
                                  trailing: const Icon(Icons.arrow_forward, size: 16),
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => AdminProjectScreen(projectId: projectId),
                                    ),
                                  ),
                                ))
                            .toList(),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
