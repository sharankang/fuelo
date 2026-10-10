import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';

/// S7. Intake against targets over a day, a week or a month, plus an adherence
/// summary.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(statsPeriodProvider);
    final nutrient = ref.watch(statsNutrientProvider);
    final stats = ref.watch(statsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Progress')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'day', label: Text('Day')),
                ButtonSegment(value: 'week', label: Text('Week')),
                ButtonSegment(value: 'month', label: Text('Month')),
              ],
              selected: {view.period},
              onSelectionChanged: (selected) =>
                  ref.read(statsPeriodProvider.notifier).set(selected.first),
            ),
          ),
          if (view.period == 'day') _DayPicker(day: view.day),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(statsProvider),
              child: stats.when(
              loading: () => const LoadingView(),
              error: (error, _) => ErrorView(
                message: '$error',
                onRetry: () => ref.invalidate(statsProvider),
              ),
              data: (data) {
                // An empty period is a normal state, not an error (FR-16, A11).
                if (!data.hasAnyIntake) {
                  // Wrapped in a scrollable so pull to refresh still works here.
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 80),
                      EmptyView(
                        icon: Icons.show_chart,
                        title: view.period == 'day'
                            ? 'Nothing logged on this day'
                            : 'Nothing logged in this period',
                        message: view.period == 'day'
                            ? 'Nothing was logged here. Use the arrows to look at '
                                'another day, or log a meal from a recipe or a scan.'
                            : 'Log a meal from a recipe or from a scan and your '
                                'progress will show up here.',
                      ),
                    ],
                  );
                }
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    Text(
                      view.period == 'day'
                          ? nutrient.label
                          : '${nutrient.label} a day',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    _NutrientSelector(selected: nutrient),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 220,
                      child: _IntakeChart(
                        stats: data,
                        nutrient: nutrient,
                        isSingleDay: view.period == 'day',
                      ),
                    ),
                    if (data.adherence != null) ...[
                      const SizedBox(height: 28),
                      Text(
                        view.period == 'day' ? 'Against target' : 'Average against target',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      _AdherenceCard(
                        adherence: data.adherence!,
                        isSingleDay: view.period == 'day',
                      ),
                    ],
                  ],
                );
              },
            ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Picks which nutrient the chart above plots.
///
/// Chips rather than a second segmented button: the period switch at the top of
/// the screen is the primary control, and giving this the same weight would
/// make two rows of identical buttons that are easy to confuse.
class _NutrientSelector extends ConsumerWidget {
  const _NutrientSelector({required this.selected});

  final Nutrient selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      spacing: 8,
      children: [
        for (final nutrient in Nutrient.values)
          ChoiceChip(
            label: Text(nutrient.label),
            selected: nutrient == selected,
            onSelected: (_) =>
                ref.read(statsNutrientProvider.notifier).set(nutrient),
          ),
      ],
    );
  }
}

const _monthsLong = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

const _monthsShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// How a single date is named, in full.
///
/// Shared by the date control and the chart beneath it. They are naming the
/// same day, so writing it two ways would let them disagree on screen.
String dayLabel(DateTime value) {
  final difference = StatsPeriod.today().difference(value).inDays;
  if (difference == 0) return 'Today';
  if (difference == 1) return 'Yesterday';
  return '${value.day} ${_monthsLong[value.month - 1]} ${value.year}';
}

/// The same date, short enough to sit under a bar.
String dayAxisLabel(DateTime value) {
  final difference = StatsPeriod.today().difference(value).inDays;
  if (difference == 0) return 'Today';
  if (difference == 1) return 'Yesterday';
  return '${value.day} ${_monthsShort[value.month - 1]}';
}

/// How many bars apart the axis labels sit.
///
/// Written dates are wider than "4/10" was, so a month cannot carry thirty of
/// them. Six or so is what fits.
int axisLabelStep(int dayCount) => (dayCount / 6).ceil().clamp(1, 99);

/// Whether the bar at [index] carries a label.
///
/// Counted back from the last bar, so the most recent day is always labelled.
/// Stepping forward from index 0 left today unlabelled whenever the bar count
/// was not a multiple of the step, which is the one label a reader looks for.
bool isAxisLabelled(int index, int dayCount) =>
    (dayCount - 1 - index) % axisLabelStep(dayCount) == 0;

/// Which day the Day view is showing, and the controls to move between days.
///
/// Without this, Day would only ever mean today and would say nothing Home does
/// not already say. Looking back at yesterday is the reason to have it.
class _DayPicker extends ConsumerWidget {
  const _DayPicker({required this.day});

  final DateTime day;


  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(statsPeriodProvider.notifier);
    // Tomorrow has not happened, so there is nothing to show for it.
    final atToday = !day.isBefore(StatsPeriod.today());

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Previous day',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => notifier.shiftDay(-1),
          ),
          TextButton(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: day,
                // A year back is plenty for a project log and keeps the picker
                // from scrolling forever.
                firstDate: StatsPeriod.today().subtract(const Duration(days: 365)),
                lastDate: StatsPeriod.today(),
              );
              if (picked != null) notifier.setDay(picked);
            },
            child: Text(dayLabel(day)),
          ),
          IconButton(
            tooltip: atToday ? 'Today is the latest day' : 'Next day',
            icon: const Icon(Icons.chevron_right),
            onPressed: atToday ? null : () => notifier.shiftDay(1),
          ),
        ],
      ),
    );
  }
}

class _IntakeChart extends StatelessWidget {
  const _IntakeChart({
    required this.stats,
    required this.nutrient,
    required this.isSingleDay,
  });

  final Stats stats;

  /// Which nutrient is being plotted. Decides the values, the target line, the
  /// units and the scale of the y axis.
  final Nutrient nutrient;

  /// A single bar is laid out and labelled differently from a run of them.
  final bool isSingleDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final targets = stats.targets;
    final target = targets == null ? 0.0 : nutrient.targetFrom(targets);
    final highest = stats.days
        .map((d) => nutrient.intakeFrom(d.intake))
        .fold<double>(target, (a, b) => a > b ? a : b);

    // The step has to follow the nutrient. A fixed 500 is right for calories
    // and useless for fat, whose whole daily target is around 60 g.
    final step = niceAxisStep(highest);
    // Round the axis up to a whole step rather than an arbitrary 20% headroom.
    // Without this the top label lands on a number like 2502 and collides with
    // the edge of the chart.
    final maxY = highest <= 0 ? step : ((highest / step).ceil() + 1) * step;


    return BarChart(
      BarChartData(
        maxY: maxY,
        // One bar floating off-centre reads as a truncated chart, so a single
        // day is centred rather than spaced out like a series.
        alignment:
            isSingleDay ? BarChartAlignment.center : BarChartAlignment.spaceAround,
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
              nutrient.format(rod.toY),
              TextStyle(color: theme.colorScheme.onInverseSurface),
            ),
          ),
        ),
        gridData: FlGridData(show: true, drawVerticalLine: false, horizontalInterval: step),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              interval: step,
              getTitlesWidget: (value, meta) {
                // Skip the very top tick; it sits on the border and reads as clipped.
                if (value >= maxY) return const SizedBox.shrink();
                return Text(
                  step < 1 ? value.toStringAsFixed(1) : value.round().toString(),
                  style: theme.textTheme.labelSmall,
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= stats.days.length) {
                  return const SizedBox.shrink();
                }
                if (!isAxisLabelled(index, stats.days.length)) {
                  return const SizedBox.shrink();
                }
                final date = stats.days[index].date;
                // Never "4/10". A slash-separated pair reads as a score out of
                // ten, or as a US-ordered date, and nothing on this axis says
                // which. The same helper names the day here as names it in the
                // date control above, so Day, Week and Month all agree.
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(dayAxisLabel(date), style: theme.textTheme.labelSmall),
                );
              },
            ),
          ),
        ),
        // The target line is what makes the bars mean anything.
        extraLinesData: target <= 0
            ? const ExtraLinesData()
            : ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: target,
                    color: theme.colorScheme.error,
                    strokeWidth: 2,
                    dashArray: [6, 4],
                    label: HorizontalLineLabel(
                      show: true,
                      alignment: Alignment.topRight,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: theme.colorScheme.error),
                      labelResolver: (_) => 'target',
                    ),
                  ),
                ],
              ),
        barGroups: [
          for (var i = 0; i < stats.days.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: nutrient.intakeFrom(stats.days[i].intake),
                  color: theme.colorScheme.primary,
                  width: isSingleDay
                      ? 56
                      : (stats.days.length > 10 ? 6 : 14),
                  borderRadius: BorderRadius.circular(3),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _AdherenceCard extends StatelessWidget {
  const _AdherenceCard({required this.adherence, required this.isSingleDay});

  final Adherence adherence;

  /// A single day is not an average of anything, so it does not get the
  /// averaging caveat.
  final bool isSingleDay;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, double pct) {
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label, style: theme.textTheme.bodyMedium),
                Text('${pct.toStringAsFixed(0)}%', style: theme.textTheme.bodyMedium),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (pct / 100).clamp(0.0, 1.0),
                minHeight: 8,
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            row('Calories', adherence.caloriesPct),
            row('Protein', adherence.proteinPct),
            row('Carbs', adherence.carbsPct),
            row('Fat', adherence.fatPct),
            const SizedBox(height: 8),
            Text(
              isSingleDay
                  ? 'This day against your daily targets.'
                  : 'Averaged over every day in the period, including days with no logs.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
