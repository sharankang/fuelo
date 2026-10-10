import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../config.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';
import '../profile/profile_screen.dart';

/// S8. Edit the profile, review and remove persistent exclusions, and sign out.
///
/// The exclusions list matters: a cross set months ago still silently filters
/// every recommendation, so there has to be one place to see and undo them.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ResponsiveBody(
        child: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('Edit profile'),
            subtitle: const Text('Age, weight, activity level and goal'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.block),
            title: const Text('Exclusions'),
            subtitle: const Text('Things you crossed out, kept across sessions'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const _ExclusionsScreen()),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () async {
              final navigator = Navigator.of(context);
              final confirmed = await confirmAction(
                context,
                title: 'Sign out?',
                message: 'Your profile, pantry and meals stay on the server and '
                    'will be here when you log back in.',
                confirmLabel: 'Sign out',
              );
              if (!confirmed) return;
              // Settings is a pushed route, so swapping the root to the auth
              // screen leaves it sitting on top and still tappable. Pop back to
              // the root first, then sign out.
              navigator.popUntil((route) => route.isFirst);
              await ref.read(authProvider.notifier).signOut();
            },
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Connected to ${ApiConfig.baseUrl}\n'
              'Nutrition data from USDA FoodData Central.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _ExclusionsScreen extends ConsumerWidget {
  const _ExclusionsScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pantry = ref.watch(pantryProvider);
    final ingredients = ref.watch(ingredientCatalogProvider);
    final equipment = ref.watch(equipmentCatalogProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Exclusions')),
      body: ResponsiveBody(
        child: pantry.when(
        loading: () => const LoadingView(),
        error: (error, _) => ErrorView(
          message: '$error',
          onRetry: () => ref.read(pantryProvider.notifier).reload(),
        ),
        data: (current) {
          final ingredientItems = ingredients.value ?? const <CatalogItem>[];
          final equipmentItems = equipment.value ?? const <CatalogItem>[];

          final crossedIngredients = ingredientItems
              .where((i) => current.ingredientState(i.id) == PantryState.cross)
              .toList();
          final crossedEquipment = equipmentItems
              .where((e) => current.equipmentState(e.id) == PantryState.cross)
              .toList();

          if (crossedIngredients.isEmpty && crossedEquipment.isEmpty) {
            return const EmptyView(
              icon: Icons.check_circle_outline,
              title: 'Nothing excluded',
              message: 'Cross an ingredient or an appliance in Pantry and it '
                  'will be listed here until you remove it.',
            );
          }

          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'These stay excluded across sessions. Fuelo never suggests a '
                  'dish that needs any of them.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                ),
              ),
              if (crossedIngredients.isNotEmpty) ...[
                const ListTile(dense: true, title: Text('Ingredients')),
                for (final item in crossedIngredients)
                  ListTile(
                    title: Text(item.name),
                    trailing: TextButton(
                      onPressed: () => _remove(
                        context,
                        () => ref
                            .read(pantryProvider.notifier)
                            .setIngredient(item.id, PantryState.unset),
                      ),
                      child: const Text('Remove'),
                    ),
                  ),
              ],
              if (crossedEquipment.isNotEmpty) ...[
                const ListTile(dense: true, title: Text('Equipment')),
                for (final item in crossedEquipment)
                  ListTile(
                    title: Text(item.name),
                    trailing: TextButton(
                      onPressed: () => _remove(
                        context,
                        () => ref
                            .read(pantryProvider.notifier)
                            .setEquipment(item.id, PantryState.unset),
                      ),
                      child: const Text('Remove'),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
      ),
    );
  }

  Future<void> _remove(BuildContext context, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } on ApiException catch (error) {
      showErrorSnackVia(messenger, error.message);
    }
  }
}
