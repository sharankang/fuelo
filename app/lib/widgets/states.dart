import 'package:flutter/material.dart';

/// The loading, empty and error presentations every screen shares, so the three
/// states look the same wherever they appear (specs/03-screens.md).

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          if (message != null) ...[
            const SizedBox(height: 16),
            Text(message!, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 16),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// The one definition of "you cannot cook anything yet".
///
/// Recommend and Surprise me both reach it, and both are answering the same
/// question, so the wording lives here rather than being written twice and
/// drifting apart.
class NothingFeasibleView extends StatelessWidget {
  const NothingFeasibleView({super.key, this.action});

  final Widget? action;

  @override
  Widget build(BuildContext context) => EmptyView(
        icon: Icons.no_meals_outlined,
        title: 'Nothing feasible yet',
        message: 'Open Pantry and tick the equipment you can cook with, '
            'then tick the ingredients you have. Fuelo only suggests '
            'dishes you can actually make.',
        action: action,
      );
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text('Something went wrong', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline),
              textAlign: TextAlign.center,
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 20),
              FilledButton.tonal(onPressed: onRetry, child: const Text('Try again')),
            ],
          ],
        ),
      ),
    );
  }
}

/// A banner marking any figure derived from a photo as an estimate. The spec
/// requires this wherever photo-derived nutrition is shown (FR-12, A8).
class EstimateBadge extends StatelessWidget {
  const EstimateBadge({super.key, this.detail});

  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: theme.colorScheme.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              detail ??
                  'Estimate only. These figures are for a standard serving of the '
                      'dish we think this is, not a measurement of the food in your photo.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onTertiaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact calories and macros row, used wherever a NutritionValue is shown.
class MacroRow extends StatelessWidget {
  const MacroRow({
    super.key,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final int calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cell(String label, String value) => Expanded(
          child: Column(
            children: [
              Text(value, style: theme.textTheme.titleMedium),
              Text(
                label,
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ),
        );
    return Row(
      children: [
        cell('kcal', '$calories'),
        cell('protein', '${proteinG.toStringAsFixed(1)} g'),
        cell('carbs', '${carbsG.toStringAsFixed(1)} g'),
        cell('fat', '${fatG.toStringAsFixed(1)} g'),
      ],
    );
  }
}

/// Inline error banner for form submissions, where the message belongs next to
/// the fields rather than in a transient snack bar.
///
/// Auth and Profile each had their own copy of this box. One widget keeps the
/// two in step and means error copy is styled the same wherever it appears.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: theme.colorScheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Report a failed action the same way everywhere: a snack bar carrying the
/// backend's sentence, which is already written for the user.
void showErrorSnack(BuildContext context, String message) =>
    showErrorSnackVia(ScaffoldMessenger.of(context), message);

/// The counterpart for a successful action, so confirmations and failures do
/// not drift apart in style.
void showInfoSnack(BuildContext context, String message) =>
    showInfoSnackVia(ScaffoldMessenger.of(context), message);

/// The same two helpers, for callers that captured the messenger before an
/// await. Holding a BuildContext across an async gap is the classic way to get
/// a "use of context after dispose" crash, so those call sites grab the
/// messenger first and pass it here.
void showErrorSnackVia(ScaffoldMessengerState messenger, String message) =>
    _show(messenger, message, const Duration(seconds: 5));

void showInfoSnackVia(ScaffoldMessengerState messenger, String message) =>
    _show(messenger, message, const Duration(seconds: 3));

void _show(ScaffoldMessengerState messenger, String message, Duration duration) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: duration,
      ),
    );
}

/// Confirm a destructive action. Deleting a recipe the user typed out by hand,
/// or signing out, should not happen on a stray tap.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return answer ?? false;
}

/// Centre a phone-shaped column inside a wide window.
///
/// Every screen here is laid out for a phone. In a maximised desktop browser
/// that same single column stretches across the whole window, which leaves list
/// rows with their text on the far left and their controls on the far right.
/// Capping the width and centring keeps the mobile layout untouched while making
/// the desktop case readable. Below the cap this is a no-op.
class ResponsiveBody extends StatelessWidget {
  const ResponsiveBody({
    super.key,
    required this.child,
    this.maxWidth = 640,
    this.shrinkVertically = false,
  });

  final Widget child;
  final double maxWidth;

  /// Size to the child's height instead of filling the available space.
  ///
  /// Needed when this wraps a Scaffold's bottomNavigationBar. Scaffold sizes
  /// that slot from its child's intrinsic height, and a plain Align reports the
  /// full available height, which pushes the body off the screen entirely.
  final bool shrinkVertically;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: shrinkVertically ? 1.0 : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Print a recipe quantity: whole numbers stay whole, anything else gets one
/// decimal. Shared so the recipe screen and the scan result agree.
String formatQuantity(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
