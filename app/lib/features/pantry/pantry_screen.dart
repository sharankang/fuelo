import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';

/// S3. Two sub-tabs, ingredients and equipment, each item cycling through three
/// visual states.
///
/// The copy has to carry the asymmetry that makes this screen work: a tick is
/// "I have this right now" and clears next session, a cross is "never show me
/// this" and persists until removed (docs/data-model.md).
class PantryScreen extends ConsumerWidget {
  const PantryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pantry'),
          bottom: const TabBar(
            tabs: [Tab(text: 'Ingredients'), Tab(text: 'Equipment')],
          ),
        ),
        body: const TabBarView(
          children: [_IngredientsTab(), _EquipmentTab()],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      color: theme.colorScheme.surfaceContainerHighest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Tick means you have it now. Ticks clear next session.',
                    style: theme.textTheme.bodySmall),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.cancel, size: 18, color: theme.colorScheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Cross means exclude, for an allergy or something you do not have. '
                  'Crosses stay until you remove them.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One row with the three-state control. Tapping tick or cross again clears it.
class _PantryRow extends StatelessWidget {
  const _PantryRow({
    required this.name,
    required this.state,
    required this.onChanged,
  });

  final String name;
  final PantryState state;
  final ValueChanged<PantryState> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTicked = state == PantryState.tick;
    final isCrossed = state == PantryState.cross;

    return ListTile(
      dense: true,
      title: Text(
        name,
        style: TextStyle(
          decoration: isCrossed ? TextDecoration.lineThrough : null,
          color: isCrossed ? theme.colorScheme.outline : null,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: isTicked ? 'Clear' : 'I have this',
            icon: Icon(
              isTicked ? Icons.check_circle : Icons.check_circle_outline,
              color: isTicked ? theme.colorScheme.primary : theme.colorScheme.outline,
            ),
            onPressed: () =>
                onChanged(isTicked ? PantryState.unset : PantryState.tick),
          ),
          IconButton(
            tooltip: isCrossed ? 'Remove exclusion' : 'Exclude this',
            icon: Icon(
              isCrossed ? Icons.cancel : Icons.cancel_outlined,
              color: isCrossed ? theme.colorScheme.error : theme.colorScheme.outline,
            ),
            onPressed: () =>
                onChanged(isCrossed ? PantryState.unset : PantryState.cross),
          ),
        ],
      ),
    );
  }
}

Future<void> _write(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } on ApiException catch (error) {
    if (context.mounted) {
      showErrorSnack(context, error.message);
    }
  }
}

class _IngredientsTab extends ConsumerWidget {
  const _IngredientsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(ingredientCatalogProvider);
    final pantry = ref.watch(pantryProvider);

    return catalog.when(
      loading: () => const LoadingView(),
      error: (error, _) => ErrorView(
        message: '$error',
        onRetry: () => ref.invalidate(ingredientCatalogProvider),
      ),
      data: (items) {
        if (items.isEmpty) {
          return const EmptyView(
            icon: Icons.inventory_2_outlined,
            title: 'No ingredients',
            message: 'The ingredient catalog is empty. Seed the database and try again.',
          );
        }
        // A failed pantry load must not fall through to "everything unset".
        // A crossed allergen would render as not crossed, which is the one
        // wrong state this screen must never show.
        if (pantry.hasError) {
          return ErrorView(
            message: '${pantry.error}',
            onRetry: () => ref.read(pantryProvider.notifier).reload(),
          );
        }
        if (pantry.isLoading) return const LoadingView();

        final grouped = <String, List<CatalogItem>>{};
        for (final item in items) {
          grouped.putIfAbsent(item.category ?? 'other', () => []).add(item);
        }
        final categories = grouped.keys.toList()..sort();
        final current = pantry.value ?? Pantry.empty;

        return Column(
          children: [
            const _Legend(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(ingredientCatalogProvider);
                  await ref.read(pantryProvider.notifier).reload();
                },
                child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: categories.length,
                itemBuilder: (context, index) {
                  final category = categories[index];
                  return ExpansionTile(
                    title: Text(_label(category)),
                    subtitle: Text('${grouped[category]!.length} items'),
                    children: [
                      for (final item in grouped[category]!)
                        _PantryRow(
                          name: item.name,
                          state: current.ingredientState(item.id),
                          onChanged: (next) => _write(
                            context,
                            () => ref
                                .read(pantryProvider.notifier)
                                .setIngredient(item.id, next),
                          ),
                        ),
                    ],
                  );
                },
              ),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _label(String category) => switch (category) {
        'grain' => 'Grains and flours',
        'pulse' => 'Pulses and legumes',
        'vegetable' => 'Vegetables',
        'fruit' => 'Fruit',
        'dairy' => 'Dairy',
        'protein' => 'Protein',
        'nut' => 'Nuts and seeds',
        'fat' => 'Fats and oils',
        'spice' => 'Spices',
        'condiment' => 'Condiments',
        'herb' => 'Herbs',
        _ => category,
      };
}

class _EquipmentTab extends ConsumerWidget {
  const _EquipmentTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(equipmentCatalogProvider);
    final pantry = ref.watch(pantryProvider);

    return catalog.when(
      loading: () => const LoadingView(),
      error: (error, _) => ErrorView(
        message: '$error',
        onRetry: () => ref.invalidate(equipmentCatalogProvider),
      ),
      data: (items) {
        if (pantry.hasError) {
          return ErrorView(
            message: '${pantry.error}',
            onRetry: () => ref.read(pantryProvider.notifier).reload(),
          );
        }
        if (pantry.isLoading) return const LoadingView();

        final current = pantry.value ?? Pantry.empty;
        return Column(
          children: [
            const _Legend(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'Tick everything you can cook with. Fuelo only suggests dishes '
                'your ticked equipment can make.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final item in items)
                    _PantryRow(
                      name: _label(item.name),
                      state: current.equipmentState(item.id),
                      onChanged: (next) => _write(
                        context,
                        () => ref
                            .read(pantryProvider.notifier)
                            .setEquipment(item.id, next),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static String _label(String name) => switch (name) {
        'no_cook' => 'No cooking, salads and assembly',
        'air_fryer' => 'Air fryer',
        'induction' => 'Stovetop or induction',
        _ => '${name[0].toUpperCase()}${name.substring(1)}',
      };
}
