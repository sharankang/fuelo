import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';
import '../scan/scan_screen.dart';
import 'recipe_detail_screen.dart';

/// S4. Ranked feasible dishes, with the gap-filler banner on top when there is one.
class RecommendScreen extends ConsumerWidget {
  const RecommendScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recommendations = ref.watch(recommendationsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Recommended'),
        actions: [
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
                  EmptyView(
                    icon: Icons.no_meals_outlined,
                    title: 'Nothing feasible yet',
                    message:
                        'Open Pantry and tick the equipment you can cook with, '
                        'then tick the ingredients you have. Fuelo only suggests '
                        'dishes you can actually make.',
                  ),
                ],
              );
            }
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: result.dishes.length + (result.gapFiller != null ? 1 : 0),
              itemBuilder: (context, index) {
                if (result.gapFiller != null) {
                  if (index == 0) return _GapFillerBanner(gap: result.gapFiller!);
                  return _DishTile(dish: result.dishes[index - 1]);
                }
                return _DishTile(dish: result.dishes[index]);
              },
            );
          },
        ),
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
