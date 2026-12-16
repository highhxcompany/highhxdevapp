import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/client_model.dart';
import '../../models/project_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/theme_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/live_chat_tab.dart';
import '../../widgets/branded_splash.dart';
import '../../widgets/feedback_form.dart';
import '../../widgets/files_tab.dart';
import '../../widgets/invoice_tab.dart';
import '../../widgets/lazy_tab.dart';
import '../../widgets/milestone_tile.dart';
import '../../widgets/progress_tracker.dart';
import '../../widgets/update_card.dart';

class ClientDashboardScreen extends StatelessWidget {
  final ClientModel? client;
  final ProjectModel? project;

  const ClientDashboardScreen({super.key, this.client, this.project});

  @override
  Widget build(BuildContext context) {
    final firestoreService = FirestoreService();

    // Resolve client/project if not passed directly (e.g. app re-opened
    // with an existing session pointing straight here). Combined into one
    // future rather than nested FutureBuilders — one less rebuild/frame
    // between "app opened" and "dashboard visible".
    if (client == null || project == null) {
      return FutureBuilder<(ClientModel, ProjectModel)?>(
        future: _resolveClientAndProject(firestoreService),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const BrandedSplash();
          }
          final resolved = snapshot.data;
          if (resolved == null) {
            return const Scaffold(
              body: Center(child: Text('No project linked to your account yet.')),
            );
          }
          return ClientDashboardScreen(client: resolved.$1, project: resolved.$2);
        },
      );
    }

    return _DashboardBody(client: client!, initialProject: project!);
  }

  Future<(ClientModel, ProjectModel)?> _resolveClientAndProject(
    FirestoreService firestoreService,
  ) async {
    final resolvedClient = await firestoreService.getCurrentClient();
    if (resolvedClient == null || resolvedClient.projectIds.isEmpty) return null;
    final projects = await firestoreService.getProjectsForClient([resolvedClient.projectIds.first]);
    if (projects.isEmpty) return null;
    return (resolvedClient, projects.first);
  }
}

class _DashboardBody extends StatelessWidget {
  final ClientModel client;
  final ProjectModel initialProject;

  const _DashboardBody({required this.client, required this.initialProject});

  void _shareReferral(BuildContext context) {
    if (client.referralCode.isEmpty) return;
    Share.share(
      'Work with highh — use my referral code ${client.referralCode} when you reach out.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final firestoreService = FirestoreService();

    return StreamBuilder<ProjectModel?>(
      stream: firestoreService.watchProject(initialProject.id),
      initialData: initialProject,
      builder: (context, snapshot) {
        final project = snapshot.data ?? initialProject;

        return DefaultTabController(
          length: 4,
          child: Scaffold(
            appBar: AppBar(
              title: Text(project.title, overflow: TextOverflow.ellipsis),
              actions: [
                IconButton(
                  icon: Icon(
                    context.watch<ThemeProvider>().isDark ? Icons.light_mode : Icons.dark_mode,
                  ),
                  onPressed: () => context.read<ThemeProvider>().toggle(),
                ),
                if (client.referralCode.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.share_outlined),
                    onPressed: () => _shareReferral(context),
                  ),
                IconButton(
                  icon: const Icon(Icons.logout),
                  onPressed: () async {
                    await context.read<AuthService>().signOut();
                    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                  },
                ),
              ],
              bottom: const TabBar(
                isScrollable: true,
                tabs: [
                  Tab(icon: Icon(Icons.dashboard_outlined, size: 18), text: 'Overview'),
                  Tab(icon: Icon(Icons.folder_outlined, size: 18), text: 'Files'),
                  Tab(icon: Icon(Icons.chat_bubble_outline, size: 18), text: 'Chat'),
                  Tab(icon: Icon(Icons.receipt_long_outlined, size: 18), text: 'Invoice'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _OverviewTab(client: client, project: project),
                LazyTab(index: 1, builder: (_) => FilesTab(projectId: project.id)),
                LazyTab(index: 2, builder: (_) => LiveChatTab(client: client)),
                LazyTab(index: 3, builder: (_) => InvoiceTab(invoice: project.invoice)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OverviewTab extends StatelessWidget {
  final ClientModel client;
  final ProjectModel project;

  const _OverviewTab({required this.client, required this.project});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Welcome back, ${client.name}', style: const TextStyle(fontSize: 15, color: AppColors.muted)),
          if (client.referralCredits > 0) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.card_giftcard, size: 14, color: AppColors.accent),
                const SizedBox(width: 6),
                Text(
                  '${client.referralCredits} referral credit${client.referralCredits == 1 ? '' : 's'} earned',
                  style: const TextStyle(fontSize: 12, color: AppColors.accent, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          if (project.description.isNotEmpty)
            Text(project.description,
                style: TextStyle(fontSize: 14, color: textColor.withOpacity(0.7), height: 1.4)),
          const SizedBox(height: 8),
          Text(
            'Started ${DateFormat('MMM d, yyyy').format(project.startDate)}'
            '${project.expectedDelivery != null ? ' · Expected delivery ${DateFormat('MMM d, yyyy').format(project.expectedDelivery!)}' : ''}',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(16),
            ),
            child: ProgressTracker(
              currentStage: project.stage,
              progressPercent: project.progressPercent,
            ),
          ),
          const SizedBox(height: 28),
          Text('MILESTONES', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
          const SizedBox(height: 8),
          if (project.milestones.isEmpty)
            const Text('No milestones added yet.', style: TextStyle(color: AppColors.muted))
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: List.generate(
                  project.milestones.length,
                  (i) => RepaintBoundary(
                    key: ValueKey('milestone-$i'),
                    child: MilestoneTile(
                      milestone: project.milestones[i],
                      projectId: project.id,
                      index: i,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 28),
          Text('UPDATES', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
          const SizedBox(height: 8),
          if (project.updates.isEmpty)
            const Text('No updates posted yet.', style: TextStyle(color: AppColors.muted))
          else
            ...project.updates.map(
              (u) => RepaintBoundary(
                key: ValueKey('update-${u.timestamp.microsecondsSinceEpoch}'),
                child: UpdateCard(update: u),
              ),
            ),
          if (project.stage == ProjectStage.delivered) ...[
            const SizedBox(height: 28),
            FeedbackForm(projectId: project.id, existing: project.feedback),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
