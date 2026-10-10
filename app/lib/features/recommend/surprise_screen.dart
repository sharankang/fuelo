import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';
import 'recipe_detail_screen.dart';

/// "Surprise me": one feasible dish, drawn at random, with its full recipe.
///
/// The draw happens on the server, over the same feasible set the Recommend
/// list ranks, so the pantry, crosses, equipment and dietary preference all
/// apply here exactly as they do there.
class SurpriseScreen extends ConsumerStatefulWidget {
  const SurpriseScreen({super.key});

  @override
  ConsumerState<SurpriseScreen> createState() => _SurpriseScreenState();
}

class _SurpriseScreenState extends ConsumerState<SurpriseScreen> {
  late Future<RecipeDetail?> _pick;

  @override
  void initState() {
    super.initState();
    _pick = _draw();
  }

  /// The courses the Recommend screen is currently narrowed to, if any.
  ///
  /// Read at draw time rather than stored, so a surprise taken from a screen
  /// filtered to desserts is a dessert. Ignoring the filter the user is looking
  /// at would read as the button being broken.
  Set<String> get _courses => ref.read(selectedDishTypesProvider);

  Future<RecipeDetail?> _draw() =>
      ref.read(apiClientProvider).surpriseMe(dishTypes: _courses);

  void _again() => setState(() => _pick = _draw());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Surprise me')),
      body: ResponsiveBody(
        child: FutureBuilder<RecipeDetail?>(
          future: _pick,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LoadingView(message: 'Picking a dish for you');
            }
            if (snapshot.hasError) {
              return ErrorView(message: '${snapshot.error}', onRetry: _again);
            }
            final dish = snapshot.data;
            if (dish == null) {
              // Nothing feasible is not an error, so this is the same empty
              // state Recommend shows rather than a failure message. When a
              // course filter is the reason, say so: the pantry may be fine and
              // it is only this course that has nothing in it.
              if (_courses.isNotEmpty) {
                return EmptyView(
                  icon: Icons.no_meals_outlined,
                  title: 'Nothing in that course yet',
                  message: 'You can cook plenty, just nothing filed under '
                      '${_courses.map(dishTypeLabel).join(' or ')}. '
                      'Clear the filter on Recommended to draw from everything.',
                );
              }
              return const NothingFeasibleView();
            }
            return RecipeDetailBody(
              detail: dish,
              header: _AgainCard(
                name: dish.summary.name,
                courses: _courses,
                onAgain: _again,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AgainCard extends StatelessWidget {
  const _AgainCard({
    required this.name,
    required this.courses,
    required this.onAgain,
  });

  final String name;
  final Set<String> courses;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.casino_outlined, color: theme.colorScheme.onPrimaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tonight: $name',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                ),
                Text(
                  // Phrased so it reads for every label. "from the Dessert you
                  // can cook" is awkward and "from the Bread and sides you can
                  // cook" is worse; naming the filter first avoids both.
                  courses.isEmpty
                      ? 'Picked at random from what you can cook right now.'
                      : 'Filtered to ${courses.map(dishTypeLabel).join(' and ')}, '
                          'picked at random from what you can cook.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Pick another',
            color: theme.colorScheme.onPrimaryContainer,
            onPressed: onAgain,
          ),
        ],
      ),
    );
  }
}
