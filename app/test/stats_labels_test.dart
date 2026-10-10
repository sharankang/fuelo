// How the Progress screen names a day.
//
// The Day view's single bar used to be labelled "10/10", which reads as a
// fraction rather than a date. These pin the replacement, including the two
// relative cases that are the whole reason the control is usable.

import 'package:flutter_test/flutter_test.dart';
import 'package:fuelo/features/stats/stats_screen.dart';
import 'package:fuelo/state/providers.dart';

void main() {
  final today = StatsPeriod.today();

  group('dayLabel, the full name under the date control', () {
    test('today is named, not dated', () {
      expect(dayLabel(today), 'Today');
    });

    test('yesterday is named too', () {
      expect(dayLabel(today.subtract(const Duration(days: 1))), 'Yesterday');
    });

    test('anything older gets an unambiguous written date', () {
      final date = DateTime(2026, 3, 9);
      expect(dayLabel(date), '9 March 2026');
    });
  });

  group('dayAxisLabel, the short name under the bar', () {
    test('today and yesterday read the same as the control above them', () {
      expect(dayAxisLabel(today), 'Today');
      expect(dayAxisLabel(today.subtract(const Duration(days: 1))), 'Yesterday');
    });

    test('an older day is a short date, never a slash-separated pair', () {
      final label = dayAxisLabel(DateTime(2026, 3, 9));
      expect(label, '9 Mar');
      // The bug being guarded against: "9/3" reads as a fraction.
      expect(label.contains('/'), isFalse);
    });

    test('every month abbreviates to three letters', () {
      for (var month = 1; month <= 12; month++) {
        final label = dayAxisLabel(DateTime(2020, month, 15));
        expect(label.split(' ').last.length, 3, reason: 'month $month');
      }
    });
  });
}
