import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';
import 'recommend_screen.dart' show dietLabel;

final _recipeProvider =
    FutureProvider.family<RecipeDetail, int>((ref, id) => ref.watch(apiClientProvider).recipe(id));

/// Recipe detail: ingredients, steps, required equipment, per-serving nutrition,
/// and the two actions, save and log.
class RecipeDetailScreen extends ConsumerWidget {
  const RecipeDetailScreen({super.key, required this.recipeId, required this.title});

  final int recipeId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recipe = ref.watch(_recipeProvider(recipeId));

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: recipe.when(
        loading: () => const LoadingView(),
        error: (error, _) => ErrorView(
          message: '$error',
          onRetry: () => ref.invalidate(_recipeProvider(recipeId)),
        ),
        data: (detail) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              children: [
                Chip(label: Text(dietLabel(detail.summary.dietaryCategory))),
                Chip(label: Text('${detail.servings} servings')),
                for (final item in detail.equipment)
                  Chip(label: Text(_equipmentLabel(item.name))),
              ],
            ),
            const SizedBox(height: 20),
            Text('Per serving', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: MacroRow(
                  calories: detail.summary.perServing.calories,
                  proteinG: detail.summary.perServing.proteinG,
                  carbsG: detail.summary.perServing.carbsG,
                  fatG: detail.summary.perServing.fatG,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Calculated from this recipe\'s ingredients using USDA composition data.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.outline),
            ),
            const SizedBox(height: 24),
            Text('Ingredients', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final ingredient in detail.ingredients)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    const Text('  '),
                    Expanded(child: Text(ingredient.name)),
                    Text(
                      '${_quantity(ingredient.quantity)} ${ingredient.unit}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            Text('Steps', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(detail.steps, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 28),
            FilledButton.icon(
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Save to Saved Recommendations'),
              onPressed: () => _save(context, ref, detail),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('Log this meal'),
              onPressed: () => _log(context, ref, detail),
            ),
          ],
        ),
      ),
    );
  }

  static String _quantity(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(1);

  static String _equipmentLabel(String name) => switch (name) {
        'no_cook' => 'No cooking needed',
        'air_fryer' => 'Air fryer',
        'induction' => 'Stovetop',
        _ => '${name[0].toUpperCase()}${name.substring(1)}',
      };

  Future<void> _save(BuildContext context, WidgetRef ref, RecipeDetail detail) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider).saveRecommendation(detail.summary.id);
      ref.invalidate(savedRecommendationsProvider);
      messenger.showSnackBar(
        SnackBar(content: Text('${detail.summary.name} saved to Saved Recommendations')),
      );
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _log(BuildContext context, WidgetRef ref, RecipeDetail detail) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider).logRecipe(detail.summary.id);
      ref.invalidate(statsProvider);
      ref.invalidate(todayStatsProvider);
      ref.invalidate(recommendationsProvider);
      messenger.showSnackBar(SnackBar(content: Text('Logged ${detail.summary.name}')));
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}
