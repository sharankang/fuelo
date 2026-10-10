import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';
import '../recommend/surprise_screen.dart';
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
          ref.invalidate(todayLogProvider);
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
                  icon: const Icon(Icons.casino_outlined),
                  label: const Text('Surprise me'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const SurpriseScreen()),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Scan a meal'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const ScanScreen()),
                  ),
                ),
                const SizedBox(height: 28),
                const _TodaysMeals(),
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

/// The meals logged today, with a way to undo one.
///
/// Logging used to be write-only. A meal went in, the bars above moved a little,
/// and that was the whole of the feedback: no list, no names, no way to tell a
/// double tap from a big lunch, and no way back from either. From the user's
/// side it was indistinguishable from the button doing nothing.
class _TodaysMeals extends ConsumerWidget {
  const _TodaysMeals();

  static String _time(DateTime at) {
    final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final minute = at.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${at.hour < 12 ? 'am' : 'pm'}';
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, MealLogEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirmAction(
      context,
      title: 'Remove ${entry.label}?',
      message: 'It comes off today\'s totals and out of your charts.',
      confirmLabel: 'Remove',
    );
    if (!confirmed) return;
    try {
      await ref.read(apiClientProvider).deleteLog(entry.id);
      // Both, always. The totals above and this list read the same rows, so
      // refreshing one without the other puts Home in disagreement with itself.
      ref.invalidate(todayLogProvider);
      ref.invalidate(todayStatsProvider);
      ref.invalidate(statsProvider);
      showInfoSnackVia(messenger, 'Removed ${entry.label}');
    } on ApiException catch (error) {
      showErrorSnackVia(messenger, error.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final logs = ref.watch(todayLogProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("Today's meals", style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        logs.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: LoadingView(),
          ),
          error: (error, _) => ErrorView(
            message: '$error',
            onRetry: () => ref.invalidate(todayLogProvider),
          ),
          data: (entries) {
            if (entries.isEmpty) {
              return const EmptyView(
                icon: Icons.restaurant_outlined,
                title: 'Nothing logged today',
                message: 'Meals you log from a recipe or a scan show up here, '
                    'with what they added to your totals.',
              );
            }
            return Column(
              children: [
                for (final entry in entries)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(entry.label),
                      subtitle: Text(
                        '${_time(entry.loggedAt)}  ${entry.snapshot.calories} kcal  '
                        '${entry.snapshot.proteinG.toStringAsFixed(1)} g protein  '
                        '${entry.snapshot.carbsG.toStringAsFixed(1)} g carbs  '
                        '${entry.snapshot.fatG.toStringAsFixed(1)} g fat',
                        style: theme.textTheme.bodySmall,
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove this meal',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _remove(context, ref, entry),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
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
