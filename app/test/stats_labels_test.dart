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

  group('axis ticks on Week and Month', () {
    // The bug: "4/10" under a bar reads as four out of ten, or as an
    // American-ordered date. Nothing on the axis said which.
    test('a week of ticks never uses slash-separated pairs', () {
      final week = List.generate(
          7, (i) => StatsPeriod.today().subtract(Duration(days: 6 - i)));
      for (var i = 0; i < week.length; i++) {
        if (!isAxisLabelled(i, week.length)) continue;
        expect(dayAxisLabel(week[i]).contains('/'), isFalse,
            reason: 'bar $i');
      }
    });

    test('the most recent bar is always labelled, at any bar count', () {
      for (final count in [1, 2, 5, 7, 14, 28, 30, 31, 90]) {
        expect(isAxisLabelled(count - 1, count), isTrue,
            reason: '$count bars: today must carry a label');
      }
    });

    test('today reads as Today on a week chart, not as a date', () {
      final week = List.generate(
          7, (i) => StatsPeriod.today().subtract(Duration(days: 6 - i)));
      expect(dayAxisLabel(week.last), 'Today');
      expect(dayAxisLabel(week.first), isNot('Today'));
    });

    test('a month stays readable, roughly six labels rather than thirty', () {
      const count = 30;
      final labelled =
          List.generate(count, (i) => i).where((i) => isAxisLabelled(i, count)).length;
      expect(labelled, lessThanOrEqualTo(8));
      expect(labelled, greaterThanOrEqualTo(4));
    });

    test('a week labels every other bar rather than all seven', () {
      const count = 7;
      final labelled =
          List.generate(count, (i) => i).where((i) => isAxisLabelled(i, count)).length;
      expect(labelled, lessThanOrEqualTo(5));
      expect(labelled, greaterThanOrEqualTo(3));
    });

    test('a single day labels its one bar', () {
      expect(isAxisLabelled(0, 1), isTrue);
      expect(axisLabelStep(1), 1);
    });
  });
}
