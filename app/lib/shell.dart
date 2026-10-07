import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/auth/auth_screen.dart';
import 'features/home/home_screen.dart';
import 'features/meals/meals_screen.dart';
import 'features/pantry/pantry_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/recommend/recommend_screen.dart';
import 'features/stats/stats_screen.dart';
import 'state/providers.dart';
import 'widgets/states.dart';

/// Picks the right surface for where the user is: auth, onboarding, or the
/// five-tab shell (specs/03-screens.md).
class AppRoot extends ConsumerWidget {
  const AppRoot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    return switch (auth.stage) {
      AuthStage.loading => const Scaffold(body: LoadingView(message: 'Starting Fuelo')),
      AuthStage.signedOut => const AuthScreen(),
      AuthStage.needsProfile => const ProfileScreen(isOnboarding: true),
      AuthStage.ready => const HomeShell(),
    };
  }
}

class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  static const _tabs = [
    HomeScreen(),
    PantryScreen(),
    RecommendScreen(),
    MealsScreen(),
    StatsScreen(),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(selectedTabProvider);
    return Scaffold(
      body: ResponsiveBody(child: IndexedStack(index: index, children: _tabs)),
      // Constrained to the same width as the body, otherwise the destinations
      // spread across a desktop window while the content sits in a column.
      bottomNavigationBar: ResponsiveBody(
        shrinkVertically: true,
        child: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (value) =>
            ref.read(selectedTabProvider.notifier).go(value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.kitchen_outlined),
            selectedIcon: Icon(Icons.kitchen),
            label: 'Pantry',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            selectedIcon: Icon(Icons.restaurant),
            label: 'Recommend',
          ),
          NavigationDestination(
            icon: Icon(Icons.bookmark_outline),
            selectedIcon: Icon(Icons.bookmark),
            label: 'Meals',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Stats',
          ),
        ],
      ),
      ),
    );
  }
}
