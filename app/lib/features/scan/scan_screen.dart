import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../state/providers.dart';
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

/// Confidence at or below this is worth calling out to the user. The stub always
/// sits here, which is the honest presentation until a model replaces it.
const _lowConfidence = 0.6;

class _ScanScreenState extends ConsumerState<ScanScreen> {
  final _picker = ImagePicker();

  /// Bytes rather than a File: a browser gives no path, and bytes are the one
  /// representation both platforms can produce. Image.memory renders them on
  /// either, so the preview needs no branch either.
  Uint8List? _imageBytes;
  String _imageName = 'meal.jpg';
  ClassifyResult? _result;
  bool _busy = false;
  String? _error;
  bool _permissionDenied = false;
  bool _logging = false;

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
    });
    await _classifyCurrent();
  }

  Future<void> _classifyCurrent() async {
    final bytes = _imageBytes;
    if (bytes == null) return;
    setState(() {
      _busy = true;
      _error = null;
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

  Future<void> _log() async {
    final result = _result;
    if (result == null) return;
    final messenger = ScaffoldMessenger.of(context);

    // Logging goes through the recipe the classifier matched, so the logged
    // numbers are the same grounded figures shown on the recipe screen.
    setState(() => _logging = true);
    try {
      final recipeId = result.recipeId;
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
      showInfoSnackVia(messenger, 'Logged ${result.label}');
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
            const EstimateBadge(),
            const SizedBox(height: 16),
            Text(_result!.label, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'Confidence ${(_result!.confidence * 100).toStringAsFixed(0)}%',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
            if (_result!.confidence <= _lowConfidence) ...[
              const SizedBox(height: 8),
              Text(
                'This is a low-confidence guess. Check the dish name before you log it.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 20),
            Text('Estimated per standard serving', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: MacroRow(
                  calories: _result!.perServing.calories,
                  proteinG: _result!.perServing.proteinG,
                  carbsG: _result!.perServing.carbsG,
                  fatG: _result!.perServing.fatG,
                ),
              ),
            ),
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
          if (_imageBytes == null && !_busy && _result == null && _error == null) ...[
            const SizedBox(height: 40),
            EmptyView(
              icon: kIsWeb ? Icons.upload_file_outlined : Icons.photo_camera_outlined,
              title: 'No photo yet',
              message: kIsWeb
                  ? 'Choose a photo of your meal. Fuelo will name the dish and '
                      'estimate its nutrition.'
                  : 'Take a photo of your meal or choose one from your gallery. '
                      'Fuelo will name the dish and estimate its nutrition.',
            ),
          ],
        ],
      ),
      ),
    );
  }
}
