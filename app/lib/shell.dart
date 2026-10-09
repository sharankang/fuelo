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

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  static const _tabs = [
    HomeScreen(),
    PantryScreen(),
    RecommendScreen(),
    MealsScreen(),
    StatsScreen(),
  ];

  /// Tabs the user has actually opened.
  ///
  /// A plain IndexedStack builds every child immediately, so all five screens
  /// used to fetch their data a second after launch even if the user never
  /// opened them. That wasted four requests on startup, and it meant a tab's
  /// data was fixed at launch time: anything that changed afterwards stayed
  /// invisible until a manual refresh.
  ///
  /// Building a tab on first view fixes both. Once built, the entry stays in
  /// the stack, so switching tabs still preserves scroll position and state.
  final Set<int> _visited = {0};

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(selectedTabProvider);
    _visited.add(index);
    return Scaffold(
      body: ResponsiveBody(
        child: IndexedStack(
          index: index,
          children: [
            for (var i = 0; i < _tabs.length; i++)
              if (_visited.contains(i)) _tabs[i] else const SizedBox.shrink(),
          ],
        ),
      ),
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
