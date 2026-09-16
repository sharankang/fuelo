"""Convert a measured quantity to grams.

Composition is stored per 100 g, so every quantity has to reach grams before it
can be aggregated. The conversions are fixed arithmetic, not estimates:

  g       already grams
  ml      grams = ml * the ingredient's density
  tbsp    15 ml, then as ml
  tsp     5 ml, then as ml
  cup     240 ml, then as ml
  piece   grams = count * the ingredient's grams_per_piece

Volume units need a density and "piece" needs a per-piece weight. An ingredient
that lacks the one its recipe uses is a data error, not something to guess at, so
it raises rather than silently assuming 1 g/ml.
"""

from app.models import Ingredient
from app.models.enums import MeasurementUnit

ML_PER_UNIT: dict[MeasurementUnit, float] = {
    MeasurementUnit.ml: 1.0,
    MeasurementUnit.tsp: 5.0,
    MeasurementUnit.tbsp: 15.0,
    MeasurementUnit.cup: 240.0,
}


class UnitConversionError(ValueError):
    """The ingredient lacks the conversion factor this unit needs."""


def to_grams(ingredient: Ingredient, quantity: float, unit: MeasurementUnit) -> float:
    if unit is MeasurementUnit.g:
        return quantity

    if unit is MeasurementUnit.piece:
        if ingredient.grams_per_piece is None:
            raise UnitConversionError(
                f"{ingredient.name} has no grams_per_piece, so it cannot be measured in pieces"
            )
        return quantity * ingredient.grams_per_piece

    millilitres = quantity * ML_PER_UNIT[unit]
    if ingredient.density_g_per_ml is None:
        raise UnitConversionError(
            f"{ingredient.name} has no density_g_per_ml, so it cannot be measured by volume"
        )
    return millilitres * ingredient.density_g_per_ml
