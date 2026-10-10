import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/nutrition_breakdown.dart';
import '../../widgets/states.dart';
import 'recommend_screen.dart' show dietLabel;

/// Recipe detail: ingredients, steps, required equipment, per-serving nutrition,
/// and the two actions, save and log.
class RecipeDetailScreen extends ConsumerWidget {
  const RecipeDetailScreen({super.key, required this.recipeId, required this.title});

  final int recipeId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recipe = ref.watch(recipeDetailProvider(recipeId));

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ResponsiveBody(
        child: recipe.when(
          loading: () => const LoadingView(),
          error: (error, _) => ErrorView(
            message: '$error',
            onRetry: () => ref.invalidate(recipeDetailProvider(recipeId)),
          ),
          data: (detail) => RecipeDetailBody(detail: detail),
        ),
      ),
    );
  }
}

/// The recipe itself, with no opinion about how it was fetched.
///
/// Pulled out of RecipeDetailScreen when Surprise me arrived: that screen holds
/// a dish it already has in hand rather than one it looks up by id, and both
/// must render identically. One body, two ways in.
class RecipeDetailBody extends ConsumerWidget {
  const RecipeDetailBody({super.key, required this.detail, this.header});

  final RecipeDetail detail;

  /// Optional widget above the recipe, used by Surprise me for its re-roll action.
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (header != null) ...[header!, const SizedBox(height: 16)],
        Wrap(
          spacing: 8,
          children: [
            Chip(label: Text(dietLabel(detail.summary.dietaryCategory))),
            Chip(label: Text('${detail.servings} servings')),
            for (final item in detail.equipment)
              Chip(label: Text(equipmentLabel(item.name))),
          ],
        ),
        const SizedBox(height: 20),
        Text('Per serving', style: theme.textTheme.titleMedium),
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
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
        ),
        NutritionBreakdown(
          lines: detail.breakdown,
          total: detail.total,
          servings: detail.servings,
          perServing: detail.summary.perServing,
        ),
        const SizedBox(height: 24),
        Text('Ingredients', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final ingredient in detail.ingredients)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                const Text('  '),
                Expanded(child: Text(ingredient.name)),
                Text(
                  '${formatQuantity(ingredient.quantity)} ${ingredient.unit}',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ),
          ),
        const SizedBox(height: 24),
        Text('Steps', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        RecipeSteps(steps: detail.steps),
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
    );
  }

  Future<void> _save(BuildContext context, WidgetRef ref, RecipeDetail detail) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider).saveRecommendation(detail.summary.id);
      ref.invalidate(savedRecommendationsProvider);
      showInfoSnackVia(messenger, '${detail.summary.name} saved to Saved Recommendations');
    } on ApiException catch (error) {
      showErrorSnackVia(messenger, error.message);
    }
  }

  Future<void> _log(BuildContext context, WidgetRef ref, RecipeDetail detail) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider).logRecipe(detail.summary.id);
      ref.invalidate(statsProvider);
      ref.invalidate(todayStatsProvider);
      ref.invalidate(todayLogProvider);
      ref.invalidate(recommendationsProvider);
      showInfoSnackVia(messenger, 'Logged ${detail.summary.name}');
    } on ApiException catch (error) {
      showErrorSnackVia(messenger, error.message);
    }
  }
}

String equipmentLabel(String name) => switch (name) {
      'no_cook' => 'No cooking needed',
      'air_fryer' => 'Air fryer',
      'induction' => 'Stovetop',
      _ => '${name[0].toUpperCase()}${name.substring(1)}',
    };

/// Renders the instructions as the numbered sequence they are.
///
/// The steps arrive as one string with a numbered line per step. Dropping that
/// into a single Text widget technically shows it, but every step runs into the
/// next and the numbering stops doing its job. Splitting on the line break and
/// giving each step its own row is what makes a long recipe followable while
/// cooking, which is the only situation it is ever read in.
class RecipeSteps extends StatelessWidget {
  const RecipeSteps({super.key, required this.steps});

  final String steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = steps
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    // A recipe that is not in the numbered format still has to render.
    if (lines.length < 2) {
      return Text(steps, style: theme.textTheme.bodyLarge);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(line, style: theme.textTheme.bodyLarge),
          ),
      ],
    );
  }
}
