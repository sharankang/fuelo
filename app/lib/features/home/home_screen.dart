import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';
import '../scan/scan_screen.dart';
import '../settings/settings_screen.dart';

/// S2. Today's targets against today's logged intake, plus the two entry points
/// into the recommend and scan flows.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final today = ref.watch(todayStatsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Today'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(profileProvider);
          ref.invalidate(todayStatsProvider);
        },
        child: profile.when(
          loading: () => const LoadingView(),
          error: (error, _) => ErrorView(
            message: '$error',
            onRetry: () => ref.invalidate(profileProvider),
          ),
          data: (envelope) {
            final targets = envelope.targets;
            // A failed stats call used to fall through to zero, which looks
            // exactly like a day with nothing logged. Track the failure so the
            // card can say which it is.
            final intake = today.maybeWhen(
              data: _todayIntake,
              orElse: () => NutritionValue.zero,
            );
            final intakeFailed = today.hasError;
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (targets == null)
                  const EmptyView(
                    icon: Icons.person_outline,
                    title: 'No targets yet',
                    message: 'Add your profile to see your daily calorie and macro targets.',
                  )
                else ...[
                  _TargetCard(
                    targets: targets,
                    intake: intake,
                    intakeFailed: intakeFailed,
                  ),
                  const SizedBox(height: 20),
                ],
                FilledButton.icon(
                  icon: const Icon(Icons.restaurant),
                  label: const Text('Recommend a meal'),
                  onPressed: () =>
                      ref.read(selectedTabProvider.notifier).go(SelectedTab.recommend),
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Scan a meal'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const ScanScreen()),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static NutritionValue _todayIntake(Stats stats) {
    final now = DateTime.now();
    for (final day in stats.days) {
      if (day.date.year == now.year &&
          day.date.month == now.month &&
          day.date.day == now.day) {
        return day.intake;
      }
    }
    return NutritionValue.zero;
  }

}

class _TargetCard extends ConsumerWidget {
  const _TargetCard({
    required this.targets,
    required this.intake,
    required this.intakeFailed,
  });

  final Targets targets;
  final NutritionValue intake;
  final bool intakeFailed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Today against your targets', style: theme.textTheme.titleMedium),
            const SizedBox(height: 16),
            if (intakeFailed) ...[
              // Say the intake is unknown rather than drawing empty bars, which
              // would read as a confident zero.
              Row(
                children: [
                  Icon(Icons.cloud_off, size: 18, color: theme.colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Could not load today's meals, so the bars below show your "
                      'targets only.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.error),
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref.invalidate(todayStatsProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            _Bar(
              label: 'Calories',
              actual: intake.calories.toDouble(),
              target: targets.calories.toDouble(),
              unit: 'kcal',
            ),
            _Bar(
              label: 'Protein',
              actual: intake.proteinG,
              target: targets.proteinG.toDouble(),
              unit: 'g',
            ),
            _Bar(
              label: 'Carbs',
              actual: intake.carbsG,
              target: targets.carbsG.toDouble(),
              unit: 'g',
            ),
            _Bar(
              label: 'Fat',
              actual: intake.fatG,
              target: targets.fatG.toDouble(),
              unit: 'g',
            ),
            if (intake.calories == 0 && !intakeFailed) ...[
              const SizedBox(height: 8),
              Text(
                'Nothing logged yet today.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.actual,
    required this.target,
    required this.unit,
  });

  final String label;
  final double actual;
  final double target;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fraction = target <= 0 ? 0.0 : (actual / target).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: theme.textTheme.bodyMedium),
              Text(
                '${actual.toStringAsFixed(0)} of ${target.toStringAsFixed(0)} $unit',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: fraction, minHeight: 8),
          ),
        ],
      ),
    );
  }
}
