import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';
import '../recommend/recipe_detail_screen.dart';

/// S6. Two collections kept deliberately apart: My Meals are the user's own
/// recipes with steps, Saved Recommendations are dishes Fuelo suggested.
class MealsScreen extends ConsumerWidget {
  const MealsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Meals'),
          bottom: const TabBar(
            tabs: [Tab(text: 'My Meals'), Tab(text: 'Saved')],
          ),
        ),
        body: const TabBarView(children: [_OwnMealsTab(), _SavedTab()]),
      ),
    );
  }
}

class _OwnMealsTab extends ConsumerWidget {
  const _OwnMealsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meals = ref.watch(ownMealsProvider);

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Add recipe'),
        onPressed: () => _openForm(context, ref),
      ),
      body: meals.when(
        loading: () => const LoadingView(),
        error: (error, _) => ErrorView(
          message: '$error',
          onRetry: () => ref.invalidate(ownMealsProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyView(
              icon: Icons.menu_book_outlined,
              title: 'No recipes of your own yet',
              message: 'Add a recipe with its steps and it will live here, '
                  'separate from the dishes Fuelo suggests.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final meal = items[index];
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ExpansionTile(
                  title: Text(meal.title),
                  subtitle: const Text('Your recipe'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(meal.steps ?? 'No steps recorded.'),
                      ),
                    ),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Delete'),
                          onPressed: () => _delete(context, ref, meal),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, SavedMeal meal) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirmAction(
      context,
      title: 'Delete this recipe?',
      message: '${meal.title} and its steps will be removed. This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (!confirmed) return;
    try {
      await ref.read(apiClientProvider).deleteMeal(meal.id);
      ref.invalidate(ownMealsProvider);
      showInfoSnackVia(messenger, 'Deleted ${meal.title}');
    } on ApiException catch (error) {
      showErrorSnackVia(messenger, error.message);
    }
  }

  Future<void> _openForm(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _OwnMealForm(),
    );
  }
}

class _OwnMealForm extends ConsumerStatefulWidget {
  const _OwnMealForm();

  @override
  ConsumerState<_OwnMealForm> createState() => _OwnMealFormState();
}

class _OwnMealFormState extends ConsumerState<_OwnMealForm> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _steps = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _steps.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(apiClientProvider)
          .saveOwnMeal(_title.text.trim(), _steps.text.trim());
      ref.invalidate(ownMealsProvider);
      navigator.pop();
      showInfoSnackVia(messenger, 'Recipe saved to My Meals');
    } on ApiException catch (error) {
      showErrorSnackVia(messenger, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Add your own recipe',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextFormField(
              controller: _title,
              decoration: const InputDecoration(
                  labelText: 'Title', border: OutlineInputBorder()),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Give the recipe a title' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _steps,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Steps',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Write how to make it' : null,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save recipe'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedTab extends ConsumerWidget {
  const _SavedTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meals = ref.watch(savedRecommendationsProvider);

    return meals.when(
      loading: () => const LoadingView(),
      error: (error, _) => ErrorView(
        message: '$error',
        onRetry: () => ref.invalidate(savedRecommendationsProvider),
      ),
      data: (items) {
        if (items.isEmpty) {
          return const EmptyView(
            icon: Icons.bookmark_border,
            title: 'Nothing saved yet',
            message: 'Open a dish from Recommend and save it. Saved dishes '
                'stay here, separate from your own recipes.',
          );
        }
        return ListView.builder(
          itemCount: items.length,
          itemBuilder: (context, index) {
            final meal = items[index];
            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: ListTile(
                title: Text(meal.title),
                subtitle: const Text('Suggested by Fuelo'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Remove',
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final confirmed = await confirmAction(
                      context,
                      title: 'Remove this dish?',
                      message: '${meal.title} will be removed from Saved '
                          'Recommendations. You can save it again from Recommend.',
                      confirmLabel: 'Remove',
                    );
                    if (!confirmed) return;
                    try {
                      await ref.read(apiClientProvider).deleteMeal(meal.id);
                      ref.invalidate(savedRecommendationsProvider);
                      showInfoSnackVia(messenger, 'Removed ${meal.title}');
                    } on ApiException catch (error) {
                      showErrorSnackVia(messenger, error.message);
                    }
                  },
                ),
                onTap: meal.recipeId == null
                    ? null
                    : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => RecipeDetailScreen(
                              recipeId: meal.recipeId!,
                              title: meal.title,
                            ),
                          ),
                        ),
              ),
            );
          },
        );
      },
    );
  }
}
