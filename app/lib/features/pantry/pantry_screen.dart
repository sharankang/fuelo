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
              Icon(Icons.push_pin, size: 18, color: theme.colorScheme.tertiary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pin a staple for things you always have, like salt or oil. '
                  'Staples count the same as a tick and do not clear.',
                  style: theme.textTheme.bodySmall,
                ),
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

/// Says why some ingredients cannot be ticked.
///
/// Hiding them outright was the other option, and it is worse: an ingredient
/// that silently vanishes reads as a missing catalog rather than as a setting
/// the user chose and can change. Showing them struck through with a count and
/// a route to Settings keeps the cause visible.
class _DietNote extends StatelessWidget {
  const _DietNote({required this.preference, required this.count});

  final String preference;
  final int count;

  static String _label(String value) => switch (value) {
        'vegan' => 'vegan',
        'veg' => 'vegetarian',
        'egg' => 'eggetarian',
        _ => value,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      color: theme.colorScheme.secondaryContainer,
      child: Row(
        children: [
          Icon(Icons.eco_outlined, size: 18, color: theme.colorScheme.onSecondaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$count ingredients are greyed out because your diet is set to '
              '${_label(preference)}. Change it in Settings to see them.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSecondaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the user has currently selected, above the catalog.
///
/// The catalog is 242 items behind eleven collapsed categories. Once a pantry
/// is filled in there was no way to see what had been chosen without opening
/// every category and reading the controls one row at a time, which made it
/// easy to re-tick something already ticked or to forget a cross set weeks ago.
///
/// Strictly a view of existing state. It writes through the same notifier the
/// rows write through, with the same two outcomes, so the tick and cross rules
/// are untouched: clearing a tick here is the same action as tapping its tick
/// again in the list, and ticks still clear on a new session while crosses
/// still persist until the user removes them.
///
/// The three groups are kept apart on purpose. They do not mean opposite
/// things: a staple is a durable "I always have this", a tick is a transient "I
/// have this right now", a cross is a durable "never suggest this", usually an
/// allergy. Listing them together would flatten exactly the distinctions this
/// screen exists to teach, and each heading carries its consequence so the
/// difference is readable rather than remembered.
class _SelectionSummary extends StatelessWidget {
  const _SelectionSummary({
    required this.ticked,
    required this.staples,
    required this.crossed,
    required this.onClear,
    this.excludedByDiet = const {},
  });

  final List<CatalogItem> ticked;
  final List<CatalogItem> staples;
  final List<CatalogItem> crossed;
  final ValueChanged<CatalogItem> onClear;

  /// Ids ruled out by the dietary preference. A ticked item can end up here by
  /// the user changing their preference after ticking it, in which case the
  /// catalog row loses its controls. Showing it struck through but still
  /// clearable is the only place left to undo it.
  final Set<int> excludedByDiet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (ticked.isEmpty && staples.isEmpty && crossed.isEmpty) {
      return const SizedBox.shrink();
    }

    // Staples first: they are the standing baseline, and reading them before
    // the session's ticks is the order the two actually make sense in.
    final groups = [
      if (staples.isNotEmpty)
        (
          heading: 'Always have',
          hint: 'Stays until you remove it',
          icon: Icons.push_pin,
          colour: theme.colorScheme.tertiary,
          items: staples,
        ),
      if (ticked.isNotEmpty)
        (
          heading: 'You have now',
          hint: 'Clears next session',
          icon: Icons.check_circle,
          colour: theme.colorScheme.primary,
          items: ticked,
        ),
      if (crossed.isNotEmpty)
        (
          heading: 'Excluded',
          hint: 'Stays until you remove it',
          icon: Icons.cancel,
          colour: theme.colorScheme.error,
          items: crossed,
        ),
    ];

    final parts = [
      if (staples.isNotEmpty)
        '${staples.length} ${staples.length == 1 ? 'staple' : 'staples'}',
      if (ticked.isNotEmpty) '${ticked.length} you have',
      if (crossed.isNotEmpty) '${crossed.length} excluded',
    ];

    return Theme(
      // The default divider on an ExpansionTile draws a line that reads as the
      // start of the list below it.
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        initiallyExpanded: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        title: Text('Your selections', style: theme.textTheme.titleSmall),
        subtitle: Text(parts.join(', '), style: theme.textTheme.bodySmall),
        children: [
          ConstrainedBox(
            // Capped so a full pantry cannot push the catalog off the screen.
            constraints: const BoxConstraints(maxHeight: 210),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < groups.length; i++) ...[
                    if (i > 0) const SizedBox(height: 14),
                    _group(
                      context,
                      heading: groups[i].heading,
                      hint: groups[i].hint,
                      icon: groups[i].icon,
                      colour: groups[i].colour,
                      items: groups[i].items,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(
    BuildContext context, {
    required String heading,
    required String hint,
    required IconData icon,
    required Color colour,
    required List<CatalogItem> items,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: colour),
            const SizedBox(width: 6),
            Text('$heading (${items.length})',
                style: theme.textTheme.labelLarge?.copyWith(color: colour)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hint,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 2,
          children: [
            for (final item in items)
              // Chip, not InputChip. An InputChip with no onSelected reports
              // itself to a screen reader as a disabled checkbox, which is
              // both wrong and discouraging: the chip is a label and the X
              // beside it is the only control.
              Chip(
                label: Text(
                  item.name,
                  style: excludedByDiet.contains(item.id)
                      ? TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: theme.colorScheme.outline,
                        )
                      : null,
                ),
                visualDensity: VisualDensity.compact,
                onDeleted: () => onClear(item),
                deleteIcon: const Icon(Icons.close, size: 16),
                deleteButtonTooltipMessage: 'Remove $heading: ${item.name}',
              ),
          ],
        ),
      ],
    );
  }
}

/// One row with the three-state control. Tapping tick or cross again clears it.
class _PantryRow extends StatelessWidget {
  const _PantryRow({
    required this.name,
    required this.state,
    required this.onChanged,
    this.subtitle,
    this.excludedByDiet = false,
  });

  final String name;
  final String? subtitle;
  final PantryState state;
  final ValueChanged<PantryState> onChanged;

  /// Ruled out by the user's dietary preference rather than by the user.
  ///
  /// Deliberately not stored as a cross. A cross is the user's own decision and
  /// only they remove it, so writing one here would outlive the preference that
  /// caused it: switch back to non-vegetarian and chicken would still be
  /// silently excluded, with nothing on screen to explain why. This is derived
  /// from the profile every time it is drawn, so changing the preference in
  /// Settings takes effect at once and leaves nothing behind.
  final bool excludedByDiet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isStaple = state == PantryState.staple;
    final isCrossed = state == PantryState.cross;
    // tick and staple both mean "I have it". The tick control reflects that, so
    // a staple does not read as un-ticked.
    final hasIt = isAvailable(state);

    if (excludedByDiet) {
      return ListTile(
        dense: true,
        title: Text(
          name,
          style: TextStyle(
            decoration: TextDecoration.lineThrough,
            color: theme.colorScheme.outline,
          ),
        ),
        subtitle: Text(
          'Not in your diet',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
        ),
        trailing: Icon(Icons.block, size: 20, color: theme.colorScheme.outline),
      );
    }

    return ListTile(
      dense: true,
      title: Row(
        children: [
          Flexible(
            child: Text(
              name,
              style: TextStyle(
                decoration: isCrossed ? TextDecoration.lineThrough : null,
                color: isCrossed ? theme.colorScheme.outline : null,
              ),
            ),
          ),
          // A badge beside the name, not only a filled icon in the controls.
          // Scanning a long list for which items are staples should not mean
          // reading three icons per row.
          if (isStaple) ...[
            const SizedBox(width: 8),
            _StapleBadge(),
          ],
        ],
      ),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: hasIt ? 'Clear' : 'I have this',
            icon: Icon(
              hasIt ? Icons.check_circle : Icons.check_circle_outline,
              color: hasIt ? theme.colorScheme.primary : theme.colorScheme.outline,
            ),
            onPressed: () => onChanged(hasIt ? PantryState.unset : PantryState.tick),
          ),
          IconButton(
            // Disabled while crossed. Pinning from a cross would quietly undo
            // an exclusion that is usually an allergy, which is the one thing
            // this screen must never do by accident.
            tooltip: isCrossed
                ? 'Remove the exclusion first'
                : isStaple
                    ? 'Stop treating this as a staple'
                    : 'Always have this, keep it across sessions',
            icon: Icon(
              isStaple ? Icons.push_pin : Icons.push_pin_outlined,
              color: isStaple
                  ? theme.colorScheme.tertiary
                  : theme.colorScheme.outline,
            ),
            onPressed: isCrossed
                ? null
                : () => onChanged(isStaple ? PantryState.tick : PantryState.staple),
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

/// The marker that separates a staple from an ordinary tick at a glance.
class _StapleBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.push_pin, size: 11, color: theme.colorScheme.onTertiaryContainer),
          const SizedBox(width: 3),
          Text(
            'Staple',
            style: theme.textTheme.labelSmall
                ?.copyWith(color: theme.colorScheme.onTertiaryContainer),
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

/// A box that filters the ingredient list as the user types.
///
/// The catalog is over a hundred items across eleven collapsed categories, so
/// finding one meant knowing which category it lives in and opening that
/// category first. Filtering is client side because the whole catalog is
/// already loaded and the vocabulary is fixed: this is narrowing a list the
/// user can see, not a search that could invent an ingredient. Nothing about
/// matching reaches the recommender (CLAUDE.md rule 5).
class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search ingredients',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

class _IngredientsTab extends ConsumerStatefulWidget {
  const _IngredientsTab();

  @override
  ConsumerState<_IngredientsTab> createState() => _IngredientsTabState();
}

class _IngredientsTabState extends ConsumerState<_IngredientsTab> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(ingredientCatalogProvider);
    final pantry = ref.watch(pantryProvider);
    // Watched, not read, so changing the preference in Settings redraws this
    // list rather than leaving a stale one behind.
    final preference =
        ref.watch(profileProvider).value?.profile?.dietaryPreference;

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

        final current = pantry.value ?? Pantry.empty;
        final query = _query.trim().toLowerCase();
        final matches = query.isEmpty
            ? items
            : items
                .where((item) => item.name.toLowerCase().contains(query))
                .toList();
        final excluded = items
            .where((item) => !dietAllows(preference, item.dietaryCategory))
            .map((item) => item.id)
            .toSet();
        // Derived from the pantry map on every build, so the panel follows a
        // tick or a cross made anywhere on the screen without its own state.
        final selection = splitBySelection(items, current.ingredients);

        return Column(
          children: [
            const _Legend(),
            if (excluded.isNotEmpty)
              _DietNote(preference: preference!, count: excluded.length),
            _SelectionSummary(
              ticked: selection.ticked,
              staples: selection.staples,
              crossed: selection.crossed,
              excludedByDiet: excluded,
              onClear: (item) => _write(
                context,
                () => ref
                    .read(pantryProvider.notifier)
                    .setIngredient(item.id, PantryState.unset),
              ),
            ),
            _SearchField(
              controller: _search,
              onChanged: (value) => setState(() => _query = value),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(ingredientCatalogProvider);
                  ref.invalidate(profileProvider);
                  await ref.read(pantryProvider.notifier).reload();
                },
                // While searching the results are a flat list. Keeping the
                // categories would hide every match behind a collapsed tile,
                // which defeats the point of searching.
                child: query.isEmpty
                    ? _buildGrouped(items, current, preference)
                    : _buildResults(matches, current, preference),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildGrouped(List<CatalogItem> items, Pantry current, String? preference) {
    final grouped = <String, List<CatalogItem>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.category ?? 'other', () => []).add(item);
    }
    final categories = grouped.keys.toList()..sort();

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: categories.length,
      itemBuilder: (context, index) {
        final category = categories[index];
        return ExpansionTile(
          title: Text(_label(category)),
          subtitle: Text('${grouped[category]!.length} items'),
          children: [
            for (final item in grouped[category]!) _row(item, current, preference),
          ],
        );
      },
    );
  }

  Widget _buildResults(
    List<CatalogItem> matches,
    Pantry current,
    String? preference,
  ) {
    if (matches.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          EmptyView(
            icon: Icons.search_off,
            title: 'Nothing matches "${_query.trim()}"',
            message: 'Fuelo works from a fixed ingredient list, so if it is not '
                'here you cannot add it. Try a shorter word.',
          ),
        ],
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: matches.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              matches.length == 1 ? '1 match' : '${matches.length} matches',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          );
        }
        final item = matches[index - 1];
        // The category is worth showing here, since a flat list drops the
        // heading the user would otherwise have read it under.
        return _row(item, current, preference,
            subtitle: _label(item.category ?? 'other'));
      },
    );
  }

  Widget _row(
    CatalogItem item,
    Pantry current,
    String? preference, {
    String? subtitle,
  }) =>
      _PantryRow(
        name: item.name,
        subtitle: subtitle,
        excludedByDiet: !dietAllows(preference, item.dietaryCategory),
        state: current.ingredientState(item.id),
        onChanged: (next) => _write(
          context,
          () => ref.read(pantryProvider.notifier).setIngredient(item.id, next),
        ),
      );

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
