import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';

/// S7. Intake against targets over a week or a month, plus an adherence summary.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(statsPeriodProvider);
    final stats = ref.watch(statsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Progress')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'week', label: Text('Week')),
                ButtonSegment(value: 'month', label: Text('Month')),
              ],
              selected: {period},
              onSelectionChanged: (selected) =>
                  ref.read(statsPeriodProvider.notifier).set(selected.first),
            ),
          ),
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
                    children: const [
                      SizedBox(height: 80),
                      EmptyView(
                        icon: Icons.show_chart,
                        title: 'Nothing logged in this period',
                        message: 'Log a meal from a recipe or from a scan and your '
                            'progress will show up here.',
                      ),
                    ],
                  );
                }
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    Text('Calories a day', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    SizedBox(height: 220, child: _CaloriesChart(stats: data)),
                    if (data.adherence != null) ...[
                      const SizedBox(height: 28),
                      Text('Average against target',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 12),
                      _AdherenceCard(adherence: data.adherence!),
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

class _CaloriesChart extends StatelessWidget {
  const _CaloriesChart({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = stats.targets?.calories.toDouble() ?? 0;
    final highest = stats.days
        .map((d) => d.intake.calories.toDouble())
        .fold<double>(target, (a, b) => a > b ? a : b);

    // Round the axis up to a whole step rather than an arbitrary 20% headroom.
    // Without this the top label lands on a number like 2502 and collides with
    // the edge of the chart.
    const step = 500.0;
    final maxY = highest <= 0 ? step : ((highest / step).ceil() + 1) * step;

    // A month of labels will not fit, so label roughly six points either way.
    final labelEvery = (stats.days.length / 6).ceil().clamp(1, 99);

    return BarChart(
      BarChartData(
        maxY: maxY,
        alignment: BarChartAlignment.spaceAround,
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
              '${rod.toY.round()} kcal',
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
                  value.round().toString(),
                  style: theme.textTheme.labelSmall,
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= stats.days.length) {
                  return const SizedBox.shrink();
                }
                if (index % labelEvery != 0) return const SizedBox.shrink();
                final date = stats.days[index].date;
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${date.day}/${date.month}',
                      style: theme.textTheme.labelSmall),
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
                  toY: stats.days[i].intake.calories.toDouble(),
                  color: theme.colorScheme.primary,
                  width: stats.days.length > 10 ? 6 : 14,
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
  const _AdherenceCard({required this.adherence});

  final Adherence adherence;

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
              'Averaged over every day in the period, including days with no logs.',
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
