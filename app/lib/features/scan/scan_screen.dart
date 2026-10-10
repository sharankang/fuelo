import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/nutrition_breakdown.dart';
import '../../widgets/states.dart';

/// S5. Capture or upload a photo, then show the dish and its per-serving
/// nutrition, clearly marked an estimate.
///
/// The estimate labelling is not decoration. The classifier guesses the dish and
/// the figures describe a standard serving of that dish, so presenting them as a
/// measurement of the food in the photo would be wrong (FR-12, A8).
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  final _picker = ImagePicker();

  /// Bytes rather than a File: a browser gives no path, and bytes are the one
  /// representation both platforms can produce. Image.memory renders them on
  /// either, so the preview needs no branch either.
  Uint8List? _imageBytes;
  String _imageName = 'meal.jpg';
  ClassifyResult? _result;

  /// The dish the user named themselves after an unsure prediction. When set it
  /// replaces the guess entirely: the user knows what they ate and the model
  /// does not.
  RecipeOption? _manual;
  bool _busy = false;
  String? _error;
  bool _permissionDenied = false;
  bool _logging = false;

  /// The dish currently on screen, named by the user if they corrected it.
  String? get _dishName => _manual?.name ?? _result?.label;

  int? get _dishRecipeId => _manual?.id ?? _result?.recipeId;

  NutritionValue? get _dishPerServing => _manual?.perServing ?? _result?.perServing;

  /// Whether to present this as an identification. A manual pick is certain by
  /// definition; a prediction is only as good as the backend says it is.
  bool get _isSure => _manual != null || (_result?.confident ?? false);

  Future<void> _pick(ImageSource source) async {
    setState(() {
      _error = null;
      _permissionDenied = false;
    });
    final XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
    } on Exception catch (error) {
      // image_picker surfaces a denied camera or photo permission as a
      // PlatformException, so guide the user to Settings rather than showing
      // a raw platform error.
      final text = error.toString().toLowerCase();
      setState(() {
        _permissionDenied =
            text.contains('permission') || text.contains('denied') || text.contains('access');
        _error = _permissionDenied
            ? null
            : 'Could not open ${source == ImageSource.camera ? 'the camera' : 'your photos'}.';
      });
      return;
    }
    if (picked == null) return;

    final bytes = await picked.readAsBytes();
    setState(() {
      _imageBytes = bytes;
      _imageName = picked!.name.isEmpty ? 'meal.jpg' : picked.name;
      _result = null;
      _manual = null;
    });
    await _classifyCurrent();
  }

  Future<void> _classifyCurrent() async {
    final bytes = _imageBytes;
    if (bytes == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _manual = null;
    });
    try {
      final result =
          await ref.read(apiClientProvider).classify(bytes, filename: _imageName);
      if (mounted) setState(() => _result = result);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Accept one of the model's own candidates.
  ///
  /// Stored the same way a manual pick is, because from here on it is the same
  /// thing: the user has named the dish, and the nutrition is resolved from
  /// that recipe exactly as it would be anywhere else in the app. The model's
  /// confidence stops mattering the moment a person decides.
  void _chooseCandidate(ClassifyCandidate candidate) {
    setState(() {
      _manual = RecipeOption(
        id: candidate.recipeId,
        key: candidate.recipeKey,
        name: candidate.label,
        dietaryCategory: '',
        perServing: candidate.perServing,
      );
    });
  }

  /// Reopen the choice after a prediction was accepted.
  ///
  /// Goes to the candidate list first rather than straight to the full search,
  /// since the right dish is in the top three about 94% of the time. Falls back
  /// to the search when there are no candidates to offer.
  Future<void> _showAlternatives() async {
    final candidates = _result?.candidates ?? const <ClassifyCandidate>[];
    if (candidates.isEmpty) {
      await _pickDish();
      return;
    }
    final chosen = await showModalBottomSheet<ClassifyCandidate>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text('What Fuelo was weighing',
                style: Theme.of(sheetContext).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final candidate in candidates)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: _CandidateTile(
                  candidate: candidate,
                  onTap: () => Navigator.of(sheetContext).pop(candidate),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.search),
                label: const Text('None of these, search all dishes'),
                onPressed: () => Navigator.of(sheetContext).pop(),
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (chosen != null) {
      _chooseCandidate(chosen);
    } else {
      await _pickDish();
    }
  }

  /// Let the user name the dish when the classifier could not.
  Future<void> _pickDish() async {
    final chosen = await showModalBottomSheet<RecipeOption>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const DishPickerSheet(),
    );
    if (chosen != null && mounted) setState(() => _manual = chosen);
  }

  Future<void> _log() async {
    final name = _dishName;
    final recipeId = _dishRecipeId;
    if (name == null) return;
    final messenger = ScaffoldMessenger.of(context);

    // Logging goes through the recipe, so the logged numbers are the same
    // grounded figures shown on the recipe screen.
    setState(() => _logging = true);
    try {
      if (recipeId == null) {
        showErrorSnackVia(
          messenger,
          'That dish is not in the recipe list yet, so it cannot be logged.',
        );
        return;
      }
      await ref.read(apiClientProvider).logRecipe(recipeId);
      ref.invalidate(statsProvider);
      ref.invalidate(todayStatsProvider);
      ref.invalidate(todayLogProvider);
      showInfoSnackVia(messenger, 'Logged $name');
    } on ApiException catch (error) {
      showErrorSnackVia(messenger, error.message);
    } finally {
      if (mounted) setState(() => _logging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Scan a meal')),
      body: ResponsiveBody(
        child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // On web the browser decides whether a camera is reachable, and in a
          // desktop browser it usually is not. Upload is the primary path there,
          // so the camera button is dropped rather than offered and then failing.
          if (kIsWeb)
            FilledButton.icon(
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Choose a photo'),
              onPressed: _busy ? null : () => _pick(ImageSource.gallery),
            )
          else
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Take photo'),
                    onPressed: _busy ? null : () => _pick(ImageSource.camera),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Choose photo'),
                    onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                  ),
                ),
              ],
            ),
          if (_permissionDenied) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Fuelo needs permission',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(color: theme.colorScheme.onErrorContainer),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Allow camera and photo access in Settings, then come back and '
                    'try again. You can also use Choose photo instead of the camera.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onErrorContainer),
                  ),
                ],
              ),
            ),
          ],
          if (_imageBytes != null) ...[
            const SizedBox(height: 20),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                _imageBytes!,
                height: 220,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: 32),
            const LoadingView(message: 'Identifying the dish'),
          ],
          if (_error != null) ...[
            const SizedBox(height: 20),
            ErrorView(
              message: _error!,
              // Retry the same photo rather than making the user pick it again.
              onRetry: _imageBytes == null ? null : _classifyCurrent,
            ),
          ],
          if (_result != null && !_busy) ...[
            const SizedBox(height: 24),

            // Two presentations, and the difference matters. A confident
            // prediction names the dish. An unsure one says so first and asks
            // the user, because a wrong name silently becomes a wrong calorie
            // count in their log.
            if (!_isSure) ...[
              _CandidatePanel(
                candidates: _result!.candidates,
                onChoose: _chooseCandidate,
                onSearch: _pickDish,
              ),
              const SizedBox(height: 20),
            ] else ...[
              // The default copy says "the dish we think this is", which stops
              // being true the moment the user names it themselves. Only the
              // serving size is still an assumption then.
              EstimateBadge(
                detail: _manual == null
                    ? null
                    : 'Estimate only. These figures are for a standard serving '
                        'of ${_manual!.name}, not a measurement of the food in '
                        'your photo.',
              ),
              const SizedBox(height: 16),
              Text(_dishName!, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                _manual != null
                    ? 'You named this dish'
                    : 'Confidence ${(_result!.confidence * 100).toStringAsFixed(0)}%',
                style:
                    theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
              ),
              const SizedBox(height: 8),
              // Offered even when the prediction was accepted. A confident
              // answer is right about 98.7% of the time, which still leaves a
              // user staring at a wrong dish with nowhere to go.
              TextButton.icon(
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Not this dish?'),
                onPressed: _showAlternatives,
              ),
              const SizedBox(height: 12),
              Text('Estimated per standard serving', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: MacroRow(
                    calories: _dishPerServing!.calories,
                    proteinG: _dishPerServing!.proteinG,
                    carbsG: _dishPerServing!.carbsG,
                    fatG: _dishPerServing!.fatG,
                  ),
                ),
              ),
              if (_dishRecipeId != null) ...[
                const SizedBox(height: 20),
                _AssumedIngredients(recipeId: _dishRecipeId!, dish: _dishName!),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                icon: _logging
                    ? const SizedBox(
                        height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.add_circle_outline),
                label: Text(_logging ? 'Logging' : 'Log this estimate'),
                onPressed: _logging ? null : _log,
              ),
            ],
          ],
          if (_imageBytes == null && !_busy && _result == null && _error == null) ...[
            const SizedBox(height: 40),
            EmptyView(
              icon: kIsWeb ? Icons.upload_file_outlined : Icons.photo_camera_outlined,
              title: 'No photo yet',
              message: kIsWeb
                  ? 'Choose a photo of your meal. Fuelo recognises twenty common '
                      'dishes, and will tell you when it is not sure.'
                  : 'Take a photo of your meal or choose one from your gallery. '
                      'Fuelo recognises twenty common dishes, and will tell you '
                      'when it is not sure.',
            ),
          ],
        ],
      ),
      ),
    );
  }
}

/// What the per-serving figures were actually computed from.
///
/// The numbers on this screen are not a measurement of the food in the photo.
/// They are the recipe's ingredients, aggregated from USDA composition data,
/// for a standard serving. Without seeing that list the user has no way to
/// judge whether the estimate is close: a dal with cream in it and a dal
/// without are the same dish name and very different numbers.
///
/// The heading and the note both have to carry that distinction. These are the
/// ingredients of the dish Fuelo assumed, not ingredients it detected, and
/// nothing in the system can detect ingredients from a photo.
class _AssumedIngredients extends ConsumerWidget {
  const _AssumedIngredients({required this.recipeId, required this.dish});

  final int recipeId;
  final String dish;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final detail = ref.watch(recipeDetailProvider(recipeId));

    return detail.when(
      // The estimate above is already usable, so a slow or failed ingredient
      // fetch must not take the screen down with it. Both quiet states say
      // only what they know.
      loading: () => Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'Loading what this estimate assumed',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
        ),
      ),
      error: (error, _) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => ref.invalidate(recipeDetailProvider(recipeId)),
          child: const Text('Could not load the ingredient list. Try again'),
        ),
      ),
      data: (recipe) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Assumed ingredients', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Fuelo did not read these off your photo. They are the ingredients of '
            '$dish in its recipe list, and the per-serving figures above were '
            'calculated from them.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  for (final ingredient in recipe.ingredients)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(child: Text(ingredient.name)),
                          Text(
                            '${formatQuantity(ingredient.quantity)} ${ingredient.unit}',
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: theme.colorScheme.outline),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Makes ${recipe.servings} ${recipe.servings == 1 ? "serving" : "servings"}. '
            'If what you ate was bigger or smaller, so are the numbers.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
          ),
          // The estimate on a scan is the figure most worth being able to
          // check, since the dish itself was a prediction. Same breakdown the
          // recipe screen shows, from the same response.
          NutritionBreakdown(
            lines: recipe.breakdown,
            total: recipe.total,
            servings: recipe.servings,
            perServing: recipe.summary.perServing,
          ),
        ],
      ),
    );
  }
}

/// What the screen shows when the model is not sure enough to name the dish.
///
/// The classifier knows twenty dishes. Softmax does not know that, so a photo
/// of anything else still produces a number that reads like certainty: a salad
/// came back at 69 percent and was presented as an identification. Saying "this
/// might be X" and asking is the only honest option, because the alternative is
/// a wrong dish quietly becoming a wrong calorie count in someone's log.
class _CandidatePanel extends StatelessWidget {
  const _CandidatePanel({
    required this.candidates,
    required this.onChoose,
    required this.onSearch,
  });

  final List<ClassifyCandidate> candidates;
  final ValueChanged<ClassifyCandidate> onChoose;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.help_outline, color: theme.colorScheme.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Which of these is it?',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(color: theme.colorScheme.onSecondaryContainer),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Fuelo is not sure enough to name this one. It knows twenty common '
            'dishes and nothing outside that list. Here is what it was weighing.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSecondaryContainer),
          ),
          const SizedBox(height: 12),
          for (final candidate in candidates)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CandidateTile(
                candidate: candidate,
                onTap: () => onChoose(candidate),
              ),
            ),
          const SizedBox(height: 4),
          // The way out when none of the three is right, which is the case the
          // twenty-class model hits most: the photo is of something else
          // entirely. Searching all 111 recipes is the only honest answer.
          OutlinedButton.icon(
            icon: const Icon(Icons.search),
            label: const Text('None of these, search all dishes'),
            onPressed: onSearch,
          ),
          const SizedBox(height: 10),
          Text(
            'Nothing is logged until you name the dish, so a wrong guess cannot '
            'end up in your numbers.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSecondaryContainer),
          ),
        ],
      ),
    );
  }
}

/// One candidate, with what the model gave it and what it would cost.
class _CandidateTile extends StatelessWidget {
  const _CandidateTile({required this.candidate, required this.onTap});

  final ClassifyCandidate candidate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = (candidate.confidence * 100);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(candidate.label, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      // Below a tenth of a percent, "0%" reads as "impossible"
                      // when the model is really saying "very unlikely".
                      '${percent < 0.1 ? "under 0.1" : percent.toStringAsFixed(percent < 10 ? 1 : 0)}% '
                      'confidence  ·  ${candidate.perServing.calories} kcal a serving',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: theme.colorScheme.outline),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pick a dish by name when the classifier could not.
///
/// A fixed list with a filter, deliberately: the user is naming one of the
/// dishes Fuelo has a recipe for, not typing free text that would then have to
/// be matched to something (CLAUDE.md rule 5).
class DishPickerSheet extends ConsumerStatefulWidget {
  const DishPickerSheet({super.key});

  @override
  ConsumerState<DishPickerSheet> createState() => _DishPickerSheetState();
}

class _DishPickerSheetState extends ConsumerState<DishPickerSheet> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(recipeOptionsProvider);
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Which dish was it?', style: theme.textTheme.titleLarge),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _search,
                autofocus: true,
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Search dishes',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Flexible(
              child: options.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(32),
                  child: LoadingView(message: 'Loading dishes'),
                ),
                error: (error, _) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: ErrorView(
                    message: '$error',
                    onRetry: () => ref.invalidate(recipeOptionsProvider),
                  ),
                ),
                data: (all) {
                  final query = _query.trim().toLowerCase();
                  final matches = query.isEmpty
                      ? all
                      : all
                          .where((o) => o.name.toLowerCase().contains(query))
                          .toList();
                  if (matches.isEmpty) {
                    return EmptyView(
                      icon: Icons.search_off,
                      title: 'Nothing matches "${_query.trim()}"',
                      message: 'Fuelo only has nutrition for the dishes in its '
                          'recipe list, so if it is not here it cannot be logged.',
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final option = matches[index];
                      return ListTile(
                        title: Text(option.name),
                        subtitle: Text('${option.perServing.calories} kcal per serving'),
                        onTap: () => Navigator.of(context).pop(option),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
