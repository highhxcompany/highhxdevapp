import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/theme_provider.dart';
import '../../config/legal_config.dart';
import '../../theme/app_theme.dart';
import '../client/client_login_screen.dart';
import 'portfolio_screen.dart';
import 'services_screen.dart';
import 'contact_screen.dart';
import 'request_call_screen.dart';
import '../../widgets/reviews_section.dart';

class PublicHomeScreen extends StatelessWidget {
  const PublicHomeScreen({super.key});

  Future<void> _launch(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    return Scaffold(
      appBar: AppBar(
        title: const Text('highh'),
        actions: [
          IconButton(
            icon: Icon(context.watch<ThemeProvider>().isDark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => context.read<ThemeProvider>().toggle(),
          ),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ClientLoginScreen()),
            ),
            child: Text(
              'Client Login',
              style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 24),
              Text('highh', style: AppTheme.logoStyle(size: 36, color: textColor)),
              const SizedBox(height: 12),
              Text(
                'We build software that ships. Freelance engineering,\nclient products, and the developers behind them.',
                style: TextStyle(fontSize: 16, height: 1.5, color: textColor.withOpacity(0.75)),
              ),
              const SizedBox(height: 32),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ContactScreen()),
                      ),
                      child: const Text('Get in touch'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        side: BorderSide(color: textColor.withOpacity(0.3)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const PortfolioScreen()),
                      ),
                      child: Text('Our work', style: TextStyle(color: textColor)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    side: BorderSide(color: textColor.withOpacity(0.3)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const RequestCallScreen()),
                  ),
                  child: Text('Request a Call', style: TextStyle(color: textColor)),
                ),
              ),
              const SizedBox(height: 40),
              _sectionCard(
                context,
                title: 'What we do',
                subtitle: 'Services — freelance builds, client products, internships',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ServicesScreen()),
                ),
              ),
              const SizedBox(height: 12),
              _sectionCard(
                context,
                title: 'Our work',
                subtitle: 'Selected projects and case studies',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PortfolioScreen()),
                ),
              ),
              const SizedBox(height: 12),
              _sectionCard(
                context,
                title: 'Client Login',
                subtitle: 'Track your project progress',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ClientLoginScreen()),
                ),
              ),
              const SizedBox(height: 40),
              const ReviewsSection(),
              const SizedBox(height: 40),
              Text('FIND US', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                children: [
                  _socialIcon(Icons.code, () => _launch('https://github.com')),
                  _socialIcon(Icons.business_center_outlined, () => _launch('https://linkedin.com')),
                  _socialIcon(Icons.play_circle_outline, () => _launch('https://youtube.com')),
                ],
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  GestureDetector(
                    onTap: () => _launch(LegalConfig.privacyPolicyUrl),
                    child: Text(
                      'Privacy Policy',
                      style: TextStyle(fontSize: 12, color: textColor.withOpacity(0.5)),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _launch(LegalConfig.termsOfServiceUrl),
                    child: Text(
                      'Terms of Service',
                      style: TextStyle(fontSize: 12, color: textColor.withOpacity(0.5)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionCard(BuildContext context,
      {required String title, required String subtitle, required VoidCallback onTap}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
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
                  Text(title,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: textColor)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                ],
              ),
            ),
            Icon(Icons.arrow_forward, color: textColor, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _socialIcon(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: CircleAvatar(
        radius: 20,
        backgroundColor: AppColors.surfaceLight,
        child: Icon(icon, color: AppColors.black, size: 18),
      ),
    );
  }
}
