import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';
import '../scan/scan_screen.dart';
import 'recipe_detail_screen.dart';
import 'surprise_screen.dart';

/// S4. Ranked feasible dishes, with the gap-filler banner on top when there is one.
class RecommendScreen extends ConsumerWidget {
  const RecommendScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recommendations = ref.watch(recommendationsProvider);
    final selected = ref.watch(selectedDishTypesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Recommended'),
        actions: [
          IconButton(
            icon: const Icon(Icons.casino_outlined),
            tooltip: 'Surprise me',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SurpriseScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.photo_camera_outlined),
            tooltip: 'Scan a meal',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ScanScreen()),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(recommendationsProvider),
        child: recommendations.when(
          loading: () => const LoadingView(message: 'Finding dishes you can cook'),
          error: (error, _) => ErrorView(
            message: '$error',
            onRetry: () => ref.invalidate(recommendationsProvider),
          ),
          data: (result) {
            if (result.dishes.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 80),
                  NothingFeasibleView(),
                ],
              );
            }

            // Filtering happens here, over the list already fetched, so a chip
            // tap costs no request. The courses offered are the ones actually
            // feasible, so there is no chip that leads to an empty screen.
            final courses = [
              for (final group in groupByDishType(result.dishes)) group.dishType,
            ];
            final visible = selected.isEmpty
                ? result.dishes
                : result.dishes.where((d) => selected.contains(d.dishType)).toList();
            final groups = groupByDishType(visible);

            // The gap-filler banner stays at the top and is never grouped. It
            // is about the pantry, not about any one course, and the server
            // does not narrow it with the filter either.
            final rows = <Widget>[
              if (result.gapFiller != null) _GapFillerBanner(gap: result.gapFiller!),
              _CourseFilter(courses: courses, selected: selected),
              for (final group in groups) ...[
                _CourseHeader(dishType: group.dishType, count: group.dishes.length),
                for (final dish in group.dishes) _DishTile(dish: dish),
              ],
            ];

            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: rows.length,
              itemBuilder: (context, index) => rows[index],
            );
          },
        ),
      ),
    );
  }
}

/// Chips narrowing the list to one or more courses. "All" is the default.
class _CourseFilter extends ConsumerWidget {
  const _CourseFilter({required this.courses, required this.selected});

  /// Courses present in the feasible set, in ranked order. Only these are
  /// offered, so every chip leads somewhere.
  final List<String> courses;
  final Set<String> selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (courses.length < 2) return const SizedBox.shrink();
    final notifier = ref.read(selectedDishTypesProvider.notifier);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          ChoiceChip(
            label: const Text('All'),
            selected: selected.isEmpty,
            onSelected: (_) => notifier.clear(),
          ),
          for (final course in courses)
            FilterChip(
              label: Text(dishTypeLabel(course)),
              selected: selected.contains(course),
              onSelected: (_) => notifier.toggle(course),
            ),
        ],
      ),
    );
  }
}

/// The heading above each course's run of dishes.
class _CourseHeader extends StatelessWidget {
  const _CourseHeader({required this.dishType, required this.count});

  final String dishType;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Text(dishTypeLabel(dishType), style: theme.textTheme.titleSmall),
          const SizedBox(width: 8),
          Text(
            '$count',
            style: theme.textTheme.labelSmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}

class _GapFillerBanner extends StatelessWidget {
  const _GapFillerBanner({required this.gap});

  final GapFiller gap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dishWord = gap.unlocks == 1 ? 'dish' : 'dishes';
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.shopping_basket_outlined,
              color: theme.colorScheme.onPrimaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Buy ${gap.ingredientName}',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                ),
                Text(
                  'That unlocks ${gap.unlocks} more $dishWord you could cook.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DishTile extends StatelessWidget {
  const _DishTile({required this.dish});

  final RecipeSummary dish;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = (dish.matchRatio * 100).round();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        title: Text(dish.name),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              _Chip(label: dietLabel(dish.dietaryCategory)),
              const SizedBox(width: 8),
              _Chip(label: '$percent% of ingredients'),
            ],
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('${dish.perServing.calories}', style: theme.textTheme.titleMedium),
            Text('kcal',
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.outline)),
          ],
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => RecipeDetailScreen(recipeId: dish.id, title: dish.name),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: theme.textTheme.labelSmall),
    );
  }
}

String dietLabel(String category) => switch (category) {
      'vegan' => 'Vegan',
      'veg' => 'Vegetarian',
      'egg' => 'Egg',
      'non_veg' => 'Non-vegetarian',
      _ => category,
    };
