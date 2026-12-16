import 'package:flutter_test/flutter_test.dart';
import 'package:highh_dev_app/models/project_model.dart';

void main() {
  group('InvoiceInfo', () {
    test('pendingAmount is total minus paid', () {
      final invoice = InvoiceInfo(totalAmount: 50000, paidAmount: 20000, status: 'partial');
      expect(invoice.pendingAmount, 30000);
    });

    test('pendingAmount never goes negative if paid exceeds total', () {
      // Shouldn't happen in practice, but a typo'd overpayment shouldn't
      // show a negative "amount due" in the UI.
      final invoice = InvoiceInfo(totalAmount: 10000, paidAmount: 15000, status: 'paid');
      expect(invoice.pendingAmount, 0);
    });

    test('fromMap defaults to an empty/unpaid invoice when null', () {
      final invoice = InvoiceInfo.fromMap(null);
      expect(invoice.totalAmount, 0);
      expect(invoice.paidAmount, 0);
      expect(invoice.status, 'unpaid');
      expect(invoice.pendingAmount, 0);
    });

    test('fromMap reads integers as doubles correctly', () {
      // Firestore can return whole numbers as int, not double — the
      // model needs to handle both without throwing a type error.
      final invoice = InvoiceInfo.fromMap({
        'totalAmount': 50000,
        'paidAmount': 0,
        'status': 'unpaid',
      });
      expect(invoice.totalAmount, 50000.0);
      expect(invoice.pendingAmount, 50000.0);
    });
  });
}
