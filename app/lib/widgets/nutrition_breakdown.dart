import 'package:flutter/material.dart';

import '../api/models.dart';
import 'states.dart';

/// The arithmetic behind a nutrition figure, line by line.
///
/// The app asserts that its numbers come from USDA composition data rather
/// than from a model. This is where that claim becomes checkable instead of
/// something the user has to take on trust: each ingredient shows how much went
/// in, what it weighs, which USDA FoodData Central row the figures were read
/// from, that row's per-100g values, and the product. The lines add up to the
/// stated total, and the total divided by the servings is the headline number.
///
/// Collapsed by default. Someone deciding what to cook does not want a
/// spreadsheet, and someone checking the maths does not want it hidden.
class NutritionBreakdown extends StatelessWidget {
  const NutritionBreakdown({
    super.key,
    required this.lines,
    required this.total,
    required this.servings,
    required this.perServing,
  });

  final List<IngredientBreakdown> lines;
  final NutritionDetail total;
  final int servings;
  final NutritionValue perServing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (lines.isEmpty) return const SizedBox.shrink();

    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        title: Text('Where these numbers come from',
            style: theme.textTheme.titleSmall),
        subtitle: Text(
          '${lines.length} ingredients, each from a USDA row',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.outline),
        ),
        children: [
          for (final line in lines) _BreakdownRow(line: line),
          const SizedBox(height: 4),
          Divider(color: theme.colorScheme.outlineVariant),
          _SumRow(
            label: 'Total for the whole recipe',
            value: '${_n(total.calories)} kcal',
            detail: 'P ${_n(total.proteinG)} g  '
                'C ${_n(total.carbsG)} g  '
                'F ${_n(total.fatG)} g',
            bold: true,
          ),
          _SumRow(
            label: 'Divided by $servings '
                '${servings == 1 ? 'serving' : 'servings'}',
            value: '${perServing.calories} kcal',
            detail: 'P ${perServing.proteinG} g  '
                'C ${perServing.carbsG} g  '
                'F ${perServing.fatG} g',
            bold: true,
          ),
          const SizedBox(height: 10),
          Text(
            'Each line is its per-100g figure times its weight. Lines are shown '
            'to one decimal place, so adding them by hand can land a fraction '
            'off the total, which is computed before rounding.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  /// One decimal, without a trailing ".0" on whole numbers.
  static String _n(double value) =>
      value == value.roundToDouble() ? value.round().toString() : value.toStringAsFixed(1);
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({required this.line});

  final IngredientBreakdown line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quantity = '${formatQuantity(line.quantity)} ${line.unit}';
    // Only worth repeating the weight when the unit was not already grams.
    final weight = line.unit == 'g'
        ? null
        : '${NutritionBreakdown._n(line.grams)} g';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(line.name, style: theme.textTheme.bodyMedium),
              ),
              Text(
                weight == null ? quantity : '$quantity = $weight',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${NutritionBreakdown._n(line.per100g.calories)} kcal per 100 g'
            '${line.usdaId == null ? '' : '  ·  FDC ${line.usdaId}'}',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  'adds ${NutritionBreakdown._n(line.contribution.calories)} kcal',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              Text(
                'P ${NutritionBreakdown._n(line.contribution.proteinG)}  '
                'C ${NutritionBreakdown._n(line.contribution.carbsG)}  '
                'F ${NutritionBreakdown._n(line.contribution.fatG)}',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ),
          if (line.proxyNote != null) ...[
            const SizedBox(height: 4),
            // A borrowed figure is the one a reader most needs flagged, so it
            // sits on the line rather than in a document they have to find.
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline,
                      size: 14, color: theme.colorScheme.onSecondaryContainer),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      line.proxyNote!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SumRow extends StatelessWidget {
  const _SumRow({
    required this.label,
    required this.value,
    required this.detail,
    this.bold = false,
  });

  final String label;
  final String value;
  final String detail;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = bold
        ? theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: style)),
              Text(value, style: style),
            ],
          ),
          Text(
            detail,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}
