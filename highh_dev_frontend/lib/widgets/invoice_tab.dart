import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/project_model.dart';
import '../theme/app_theme.dart';

class InvoiceTab extends StatelessWidget {
  final InvoiceInfo invoice;

  const InvoiceTab({super.key, required this.invoice});

  Color _statusColor() {
    switch (invoice.status) {
      case 'paid':
        return AppColors.success;
      case 'partial':
        return AppColors.pending;
      default:
        return Colors.redAccent;
    }
  }

  Future<void> _pay(BuildContext context) async {
    if (invoice.paymentLink == null || invoice.paymentLink!.isEmpty) return;
    final uri = Uri.tryParse(invoice.paymentLink!);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    if (invoice.totalAmount == 0) {
      return Center(
        child: Text('No invoice has been raised yet.', style: TextStyle(color: AppColors.muted)),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('STATUS', style: AppTheme.logoStyle(size: 12, color: AppColors.muted)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: _statusColor().withOpacity(0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        invoice.status.toUpperCase(),
                        style: TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700, color: _statusColor()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _row(textColor, 'Total', '${invoice.currency} ${invoice.totalAmount.toStringAsFixed(0)}'),
                const SizedBox(height: 10),
                _row(textColor, 'Paid', '${invoice.currency} ${invoice.paidAmount.toStringAsFixed(0)}'),
                const Divider(height: 28),
                _row(
                  textColor,
                  'Pending',
                  '${invoice.currency} ${invoice.pendingAmount.toStringAsFixed(0)}',
                  bold: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          if (invoice.pendingAmount > 0 && invoice.paymentLink != null)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => _pay(context),
                child: const Text('Pay Now'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(Color textColor, String label, String value, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 14, color: textColor.withOpacity(0.7))),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 18 : 14,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: textColor,
          ),
        ),
      ],
    );
  }
}
