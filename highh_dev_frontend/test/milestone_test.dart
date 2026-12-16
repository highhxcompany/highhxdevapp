import 'package:flutter_test/flutter_test.dart';
import 'package:highh_dev_app/models/project_model.dart';

void main() {
  group('Milestone', () {
    test('toMap -> fromMap round-trip preserves all fields', () {
      final date = DateTime(2026, 3, 15);
      final approvedAt = DateTime(2026, 3, 16, 9, 30);
      final milestone = Milestone(
        title: 'API integration',
        done: true,
        date: date,
        approved: true,
        approvedAt: approvedAt,
      );

      final roundTripped = Milestone.fromMap(milestone.toMap());

      expect(roundTripped.title, 'API integration');
      expect(roundTripped.done, true);
      expect(roundTripped.approved, true);
      expect(roundTripped.date, date);
      expect(roundTripped.approvedAt, approvedAt);
    });

    test('fromMap handles a milestone with no date and no approval yet', () {
      final milestone = Milestone.fromMap({
        'title': 'Design mockups',
        'done': false,
      });

      expect(milestone.title, 'Design mockups');
      expect(milestone.done, false);
      expect(milestone.approved, false);
      expect(milestone.date, null);
      expect(milestone.approvedAt, null);
    });

    test('fromMap defaults an empty title rather than throwing', () {
      final milestone = Milestone.fromMap({});
      expect(milestone.title, '');
      expect(milestone.done, false);
    });
  });
}
