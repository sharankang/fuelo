library;

/// Data transfer objects mirroring the shapes in specs/02-api.md.
///
/// Hand written rather than generated: the API surface is small and fixed, and a
/// code generator would add a build step for no real gain here.

class NutritionValue {
  const NutritionValue({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final int calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  static const zero = NutritionValue(calories: 0, proteinG: 0, carbsG: 0, fatG: 0);

  factory NutritionValue.fromJson(Map<String, dynamic> json) => NutritionValue(
        calories: (json['calories'] as num).round(),
        proteinG: (json['protein_g'] as num).toDouble(),
        carbsG: (json['carbs_g'] as num).toDouble(),
        fatG: (json['fat_g'] as num).toDouble(),
      );
}

class Targets {
  const Targets({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final int calories;
  final int proteinG;
  final int carbsG;
  final int fatG;

  factory Targets.fromJson(Map<String, dynamic> json) => Targets(
        calories: (json['calories'] as num).round(),
        proteinG: (json['protein_g'] as num).round(),
        carbsG: (json['carbs_g'] as num).round(),
        fatG: (json['fat_g'] as num).round(),
      );
}

/// The catalog items the user has ticked, kept as staples, and crossed.
///
/// A view of pantry state, nothing more. It reads the same map the rows read
/// and writes nothing, so the tick and cross rules, including that ticks clear
/// on a new session and crosses do not, are untouched by it.
///
/// Items the user has not touched are absent from both lists, which is what
/// makes this a summary rather than a second copy of the catalog.
({
  List<CatalogItem> ticked,
  List<CatalogItem> staples,
  List<CatalogItem> crossed,
}) splitBySelection(
  List<CatalogItem> catalog,
  Map<int, PantryState> states,
) {
  final ticked = <CatalogItem>[];
  final staples = <CatalogItem>[];
  final crossed = <CatalogItem>[];
  for (final item in catalog) {
    switch (states[item.id]) {
      case PantryState.tick:
        ticked.add(item);
      case PantryState.staple:
        staples.add(item);
      case PantryState.cross:
        crossed.add(item);
      case PantryState.unset:
      case null:
        break;
    }
  }
  // Alphabetical, because the catalog order is by category and a summary read
  // on its own has no category headings to anchor that order to.
  ticked.sort((a, b) => a.name.compareTo(b.name));
  staples.sort((a, b) => a.name.compareTo(b.name));
  crossed.sort((a, b) => a.name.compareTo(b.name));
  return (ticked: ticked, staples: staples, crossed: crossed);
}

/// Which nutrient the progress chart is plotting.
///
/// The chart only ever showed calories, which is the least informative of the
/// four for anyone tracking macros: two days can match on calories and be
/// nothing alike. The adherence bars below already report all four, so the
/// data was there; only the chart was fixed to one of them.
///
/// Kept here rather than in the screen so the extractors can be tested without
/// building a widget.
enum Nutrient {
  calories('Calories', 'kcal'),
  protein('Protein', 'g'),
  carbs('Carbs', 'g'),
  fat('Fat', 'g');

  const Nutrient(this.label, this.unit);

  final String label;
  final String unit;

  double intakeFrom(NutritionValue value) => switch (this) {
        Nutrient.calories => value.calories.toDouble(),
        Nutrient.protein => value.proteinG,
        Nutrient.carbs => value.carbsG,
        Nutrient.fat => value.fatG,
      };

  double targetFrom(Targets targets) => switch (this) {
        Nutrient.calories => targets.calories.toDouble(),
        Nutrient.protein => targets.proteinG.toDouble(),
        Nutrient.carbs => targets.carbsG.toDouble(),
        Nutrient.fat => targets.fatG.toDouble(),
      };

  /// How the value is written next to its unit.
  ///
  /// Calories are always whole. Macros are not: a 4 g difference matters at
  /// breakfast and rounding it away makes two different days look identical.
  String format(double value) => this == Nutrient.calories
      ? '${value.round()} $unit'
      : '${value.toStringAsFixed(value < 100 ? 1 : 0)} $unit';
}

/// A round number to step the chart's y axis by.
///
/// The chart used a fixed step of 500, which is right for calories and absurd
/// for fat, where a whole day's target is around 60 g and every bar would be
/// crushed into the bottom tenth of the plot. This picks a step that leaves
/// four or five gridlines whatever the scale.
double niceAxisStep(double highest) {
  const candidates = [1.0, 2.0, 5.0, 10.0, 20.0, 25.0, 50.0, 100.0, 250.0, 500.0, 1000.0];
  for (final step in candidates) {
    if (highest / step <= 5) return step;
  }
  return candidates.last;
}

class Profile {
  const Profile({
    required this.age,
    required this.sex,
    required this.heightCm,
    required this.weightKg,
    required this.activityLevel,
    required this.goal,
    this.dietaryPreference,
  });

  final int age;
  final String sex;
  final double heightCm;
  final double weightKg;
  final String activityLevel;
  final String goal;
  final String? dietaryPreference;

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        age: (json['age'] as num).round(),
        sex: json['sex'] as String,
        heightCm: (json['height_cm'] as num).toDouble(),
        weightKg: (json['weight_kg'] as num).toDouble(),
        activityLevel: json['activity_level'] as String,
        goal: json['goal'] as String,
        dietaryPreference: json['dietary_preference'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'age': age,
        'sex': sex,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'activity_level': activityLevel,
        'goal': goal,
        'dietary_preference': dietaryPreference,
      };
}

class ProfileEnvelope {
  const ProfileEnvelope({this.profile, this.targets});

  final Profile? profile;
  final Targets? targets;

  bool get isComplete => profile != null;

  factory ProfileEnvelope.fromJson(Map<String, dynamic> json) => ProfileEnvelope(
        profile: json['profile'] == null
            ? null
            : Profile.fromJson(json['profile'] as Map<String, dynamic>),
        targets: json['targets'] == null
            ? null
            : Targets.fromJson(json['targets'] as Map<String, dynamic>),
      );
}

class CatalogItem {
  const CatalogItem({
    required this.id,
    required this.name,
    this.category,
    this.dietaryCategory,
  });

  final int id;
  final String name;
  final String? category;

  /// The strictest diet that can eat this: vegan, veg, egg or non_veg. Null on
  /// equipment, which has no such thing.
  final String? dietaryCategory;

  factory CatalogItem.fromJson(Map<String, dynamic> json) => CatalogItem(
        id: json['id'] as int,
        name: json['name'] as String,
        category: json['category'] as String?,
        dietaryCategory: json['dietary_category'] as String?,
      );
}

/// Whether someone on [preference] can eat something tagged [itemCategory].
///
/// The vocabulary runs from most to least restrictive, and a preference admits
/// its own category and every stricter one, which is the same rule the
/// recommender applies to dishes (backend services/recommender.py). Keeping the
/// two in step matters: a pantry that offers an ingredient no recommendable dish
/// can contain would just be a list of dead ends.
///
/// An unknown or absent preference admits everything, so a user who has not
/// said sees the full catalog.
bool dietAllows(String? preference, String? itemCategory) {
  const rank = {'vegan': 0, 'veg': 1, 'egg': 2, 'non_veg': 3};
  final limit = rank[preference];
  if (limit == null) return true;
  final item = rank[itemCategory];
  if (item == null) return true;
  return item <= limit;
}

/// Three states, matching the pantry contract. "unset" means the backend holds
/// no row for the item at all.
/// What the user has said about a pantry item.
///
/// tick and staple both mean "I have this". They differ only in how long that
/// lasts: a tick is cleared when a new session starts, a staple is not. cross
/// means "never suggest this" and also persists. unset is the absence of a row.
enum PantryState { unset, tick, staple, cross }

PantryState pantryStateFrom(String value) => switch (value) {
      'tick' => PantryState.tick,
      'staple' => PantryState.staple,
      'cross' => PantryState.cross,
      _ => PantryState.unset,
    };

String pantryStateTo(PantryState state) => switch (state) {
      PantryState.tick => 'tick',
      PantryState.staple => 'staple',
      PantryState.cross => 'cross',
      PantryState.unset => 'unset',
    };

/// Whether this state means the user has the item to cook with.
///
/// The same rule the backend applies (PantryState.is_available). Written once
/// here so no screen has to remember that a staple counts as a tick.
bool isAvailable(PantryState state) =>
    state == PantryState.tick || state == PantryState.staple;

class Pantry {
  const Pantry({required this.ingredients, required this.equipment});

  /// Keyed by catalog id. An absent key means unset.
  final Map<int, PantryState> ingredients;
  final Map<int, PantryState> equipment;

  static const empty = Pantry(ingredients: {}, equipment: {});

  PantryState ingredientState(int id) => ingredients[id] ?? PantryState.unset;
  PantryState equipmentState(int id) => equipment[id] ?? PantryState.unset;

  factory Pantry.fromJson(Map<String, dynamic> json) {
    final ingredients = <int, PantryState>{};
    for (final row in (json['ingredients'] as List).cast<Map<String, dynamic>>()) {
      ingredients[row['ingredient_id'] as int] = pantryStateFrom(row['state'] as String);
    }
    final equipment = <int, PantryState>{};
    for (final row in (json['equipment'] as List).cast<Map<String, dynamic>>()) {
      equipment[row['equipment_id'] as int] = pantryStateFrom(row['state'] as String);
    }
    return Pantry(ingredients: ingredients, equipment: equipment);
  }

  Pantry withIngredient(int id, PantryState state) {
    final next = Map<int, PantryState>.from(ingredients);
    state == PantryState.unset ? next.remove(id) : next[id] = state;
    return Pantry(ingredients: next, equipment: equipment);
  }

  Pantry withEquipment(int id, PantryState state) {
    final next = Map<int, PantryState>.from(equipment);
    state == PantryState.unset ? next.remove(id) : next[id] = state;
    return Pantry(ingredients: ingredients, equipment: next);
  }
}

class RecipeSummary {
  const RecipeSummary({
    required this.id,
    required this.key,
    required this.name,
    required this.dietaryCategory,
    required this.dishType,
    required this.matchRatio,
    required this.perServing,
  });

  final int id;
  final String key;
  final String name;
  final String dietaryCategory;

  /// The course this dish belongs to, as the wire value. Kept as a string
  /// rather than an enum so a course added on the server later groups under its
  /// own heading instead of crashing the screen or vanishing from the list.
  final String dishType;

  final double matchRatio;
  final NutritionValue perServing;

  factory RecipeSummary.fromJson(Map<String, dynamic> json) => RecipeSummary(
        id: json['id'] as int,
        key: json['key'] as String,
        name: json['name'] as String,
        dietaryCategory: json['dietary_category'] as String,
        dishType: json['dish_type'] as String? ?? 'main_course',
        matchRatio: (json['match_ratio'] as num).toDouble(),
        perServing: NutritionValue.fromJson(json['per_serving'] as Map<String, dynamic>),
      );
}

class RecipeIngredient {
  const RecipeIngredient({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unit,
  });

  final int id;
  final String name;
  final double quantity;
  final String unit;

  factory RecipeIngredient.fromJson(Map<String, dynamic> json) => RecipeIngredient(
        id: json['id'] as int,
        name: json['name'] as String,
        quantity: (json['quantity'] as num).toDouble(),
        unit: json['unit'] as String,
      );
}

/// Nutrition at working precision. Calories here are a double, unlike
/// NutritionValue, because a line of arithmetic rounded to whole calories stops
/// adding up to its own total.
class NutritionDetail {
  const NutritionDetail({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  factory NutritionDetail.fromJson(Map<String, dynamic> json) => NutritionDetail(
        calories: (json['calories'] as num).toDouble(),
        proteinG: (json['protein_g'] as num).toDouble(),
        carbsG: (json['carbs_g'] as num).toDouble(),
        fatG: (json['fat_g'] as num).toDouble(),
      );
}

/// One line of the sum behind a recipe's nutrition.
class IngredientBreakdown {
  const IngredientBreakdown({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unit,
    required this.grams,
    required this.foodCompositionRef,
    required this.source,
    required this.proxyNote,
    required this.per100g,
    required this.contribution,
  });

  final int id;
  final String name;
  final double quantity;
  final String unit;
  final double grams;

  /// The source row this line's composition was read from, "USDA:168409".
  final String? foodCompositionRef;
  final String source;

  /// Set only when this ingredient borrows another food's figures.
  final String? proxyNote;

  final NutritionDetail per100g;
  final NutritionDetail contribution;

  /// The USDA FoodData Central id on its own, for showing without the prefix.
  String? get usdaId {
    final ref = foodCompositionRef;
    if (ref == null || !ref.startsWith('USDA:')) return null;
    return ref.substring(5);
  }

  factory IngredientBreakdown.fromJson(Map<String, dynamic> json) =>
      IngredientBreakdown(
        id: json['id'] as int,
        name: json['name'] as String,
        quantity: (json['quantity'] as num).toDouble(),
        unit: json['unit'] as String,
        grams: (json['grams'] as num).toDouble(),
        foodCompositionRef: json['food_composition_ref'] as String?,
        source: json['source'] as String? ?? '',
        proxyNote: json['proxy_note'] as String?,
        per100g: NutritionDetail.fromJson(json['per_100g'] as Map<String, dynamic>),
        contribution:
            NutritionDetail.fromJson(json['contribution'] as Map<String, dynamic>),
      );
}

class RecipeDetail {
  const RecipeDetail({
    required this.summary,
    required this.servings,
    required this.steps,
    required this.ingredients,
    required this.equipment,
    required this.breakdown,
    required this.total,
  });

  final RecipeSummary summary;
  final int servings;
  final String steps;
  final List<RecipeIngredient> ingredients;
  final List<CatalogItem> equipment;

  /// The arithmetic behind the per-serving figure, one line per ingredient.
  final List<IngredientBreakdown> breakdown;

  /// Sum of every contribution, before dividing by servings.
  final NutritionDetail total;

  factory RecipeDetail.fromJson(Map<String, dynamic> json) => RecipeDetail(
        summary: RecipeSummary.fromJson(json),
        servings: json['servings'] as int,
        steps: json['steps'] as String,
        ingredients: (json['ingredients'] as List)
            .cast<Map<String, dynamic>>()
            .map(RecipeIngredient.fromJson)
            .toList(),
        equipment: (json['equipment'] as List)
            .cast<Map<String, dynamic>>()
            .map(CatalogItem.fromJson)
            .toList(),
        breakdown: ((json['breakdown'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(IngredientBreakdown.fromJson)
            .toList(),
        total: json['total'] == null
            ? NutritionDetail(
                calories: 0, proteinG: 0, carbsG: 0, fatG: 0)
            : NutritionDetail.fromJson(json['total'] as Map<String, dynamic>),
      );
}

/// Reads the Surprise me envelope.
///
/// A null dish means nothing is feasible, which the server reports as a normal
/// 200 rather than an error. Kept here rather than inline in the client so the
/// null case is covered by a test.
RecipeDetail? surpriseDishFromJson(Map<String, dynamic> json) {
  final dish = json['dish'];
  if (dish == null) return null;
  return RecipeDetail.fromJson(dish as Map<String, dynamic>);
}

/// How a course is written on screen.
///
/// Falls back to a prettified version of the wire value, so a course added on
/// the server before the app knows about it still reads as words.
String dishTypeLabel(String wire) => switch (wire) {
      'main_course' => 'Main course',
      'breakfast' => 'Breakfast',
      'salad' => 'Salad',
      'soup' => 'Soup',
      'snack' => 'Snack or starter',
      'side' => 'Bread and sides',
      'dessert' => 'Dessert',
      'beverage' => 'Beverage',
      _ => wire.replaceAll('_', ' ').replaceRange(0, 1, wire[0].toUpperCase()),
    };

/// The ranked list, split into one group per course.
///
/// Order is preserved twice over, which is the whole point. Within a group the
/// dishes keep the order the recommender ranked them in, and the groups
/// themselves come in the order their best dish appeared, so the screen still
/// opens on the top recommendation rather than on whichever course happens to
/// sort first alphabetically.
List<({String dishType, List<RecipeSummary> dishes})> groupByDishType(
  List<RecipeSummary> dishes,
) {
  final order = <String>[];
  final grouped = <String, List<RecipeSummary>>{};
  for (final dish in dishes) {
    final group = grouped.putIfAbsent(dish.dishType, () {
      order.add(dish.dishType);
      return [];
    });
    group.add(dish);
  }
  return [
    for (final type in order) (dishType: type, dishes: grouped[type]!),
  ];
}

class GapFiller {
  const GapFiller({
    required this.ingredientId,
    required this.ingredientName,
    required this.unlocks,
  });

  final int ingredientId;
  final String ingredientName;
  final int unlocks;

  factory GapFiller.fromJson(Map<String, dynamic> json) => GapFiller(
        ingredientId: json['ingredient_id'] as int,
        ingredientName: json['ingredient_name'] as String,
        unlocks: json['unlocks'] as int,
      );
}

class Recommendations {
  const Recommendations({required this.dishes, this.gapFiller});

  final List<RecipeSummary> dishes;
  final GapFiller? gapFiller;

  factory Recommendations.fromJson(Map<String, dynamic> json) => Recommendations(
        dishes: (json['dishes'] as List)
            .cast<Map<String, dynamic>>()
            .map(RecipeSummary.fromJson)
            .toList(),
        gapFiller: json['gap_filler'] == null
            ? null
            : GapFiller.fromJson(json['gap_filler'] as Map<String, dynamic>),
      );
}

/// The photo path result. [estimate] is always true and drives the estimate
/// labelling the spec requires wherever these numbers are shown.
/// One dish the classifier was weighing, resolved to a recipe.
class ClassifyCandidate {
  const ClassifyCandidate({
    required this.label,
    required this.recipeId,
    required this.recipeKey,
    required this.confidence,
    required this.perServing,
  });

  final String label;
  final int recipeId;
  final String recipeKey;
  final double confidence;

  /// Carried with the candidate so the choice can be made without a request
  /// per option. The calories are often what tells two candidates apart.
  final NutritionValue perServing;

  factory ClassifyCandidate.fromJson(Map<String, dynamic> json) => ClassifyCandidate(
        label: json['label'] as String,
        recipeId: json['recipe_id'] as int,
        recipeKey: json['recipe_key'] as String,
        confidence: (json['confidence'] as num).toDouble(),
        perServing:
            NutritionValue.fromJson(json['per_serving'] as Map<String, dynamic>),
      );
}

class ClassifyResult {
  const ClassifyResult({
    required this.label,
    required this.recipeId,
    required this.recipeKey,
    required this.confidence,
    required this.confident,
    required this.margin,
    required this.candidates,
    required this.perServing,
    required this.estimate,
  });

  final String label;

  /// The recipe the prediction resolved to. Returned by the backend so the app
  /// can log the scanned dish directly, rather than resolving recipeKey itself.
  final int? recipeId;
  final String? recipeKey;
  final double confidence;

  /// Whether the prediction is strong enough to name the dish.
  ///
  /// The backend owns the threshold, because it is a property of the model
  /// rather than of any one screen. False means the photo may not be one of
  /// the dishes the classifier knows, and the screen has to say so.
  final bool confident;

  /// How far ahead of the runner up the top prediction was. Part of the accept
  /// decision, returned so the decision can be read rather than inferred.
  final double margin;

  /// Every dish the model offered, highest first, the first being [label].
  /// Present whether or not the prediction was accepted, because a user looking
  /// at a confident but wrong answer needs somewhere to go too.
  final List<ClassifyCandidate> candidates;

  final NutritionValue perServing;
  final bool estimate;

  factory ClassifyResult.fromJson(Map<String, dynamic> json) => ClassifyResult(
        label: json['label'] as String,
        recipeId: json['recipe_id'] as int?,
        recipeKey: json['recipe_key'] as String?,
        confidence: (json['confidence'] as num).toDouble(),
        // Tolerate the field being absent so an older backend still renders,
        // erring towards unsure rather than towards a false identification.
        confident: json['confident'] as bool? ?? false,
        margin: (json['margin'] as num?)?.toDouble() ?? 0,
        candidates: ((json['candidates'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(ClassifyCandidate.fromJson)
            .toList(),
        perServing: NutritionValue.fromJson(json['per_serving'] as Map<String, dynamic>),
        estimate: json['estimate'] as bool? ?? true,
      );
}

/// A dish the user can name themselves when the classifier is unsure.
class RecipeOption {
  const RecipeOption({
    required this.id,
    required this.key,
    required this.name,
    required this.dietaryCategory,
    required this.perServing,
  });

  final int id;
  final String key;
  final String name;
  final String dietaryCategory;
  final NutritionValue perServing;

  factory RecipeOption.fromJson(Map<String, dynamic> json) => RecipeOption(
        id: json['id'] as int,
        key: json['key'] as String,
        name: json['name'] as String,
        dietaryCategory: json['dietary_category'] as String,
        perServing: NutritionValue.fromJson(json['per_serving'] as Map<String, dynamic>),
      );
}

enum SavedMealKind { own, recommended }

String savedMealKindTo(SavedMealKind kind) =>
    kind == SavedMealKind.own ? 'own' : 'recommended';

class SavedMeal {
  const SavedMeal({
    required this.id,
    required this.kind,
    required this.title,
    required this.createdAt,
    this.recipeId,
    this.steps,
  });

  final int id;
  final SavedMealKind kind;
  final String title;
  final DateTime createdAt;
  final int? recipeId;
  final String? steps;

  factory SavedMeal.fromJson(Map<String, dynamic> json) => SavedMeal(
        id: json['id'] as int,
        kind: json['kind'] == 'own' ? SavedMealKind.own : SavedMealKind.recommended,
        title: json['title'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        recipeId: json['recipe_id'] as int?,
        steps: json['steps'] as String?,
      );
}

class DayIntake {
  const DayIntake({required this.date, required this.intake});

  final DateTime date;
  final NutritionValue intake;

  factory DayIntake.fromJson(Map<String, dynamic> json) => DayIntake(
        date: DateTime.parse(json['date'] as String),
        intake: NutritionValue.fromJson(json['intake'] as Map<String, dynamic>),
      );
}

class Adherence {
  const Adherence({
    required this.caloriesPct,
    required this.proteinPct,
    required this.carbsPct,
    required this.fatPct,
  });

  final double caloriesPct;
  final double proteinPct;
  final double carbsPct;
  final double fatPct;

  factory Adherence.fromJson(Map<String, dynamic> json) => Adherence(
        caloriesPct: (json['calories_pct'] as num).toDouble(),
        proteinPct: (json['protein_pct'] as num).toDouble(),
        carbsPct: (json['carbs_pct'] as num).toDouble(),
        fatPct: (json['fat_pct'] as num).toDouble(),
      );
}

class Stats {
  const Stats({required this.period, required this.days, this.targets, this.adherence});

  final String period;
  final List<DayIntake> days;
  final Targets? targets;
  final Adherence? adherence;

  bool get hasAnyIntake => days.any((d) => d.intake.calories > 0);

  factory Stats.fromJson(Map<String, dynamic> json) => Stats(
        period: json['period'] as String,
        days: (json['days'] as List)
            .cast<Map<String, dynamic>>()
            .map(DayIntake.fromJson)
            .toList(),
        targets: json['targets'] == null
            ? null
            : Targets.fromJson(json['targets'] as Map<String, dynamic>),
        adherence: json['adherence'] == null
            ? null
            : Adherence.fromJson(json['adherence'] as Map<String, dynamic>),
      );
}

/// One meal the user recorded.
///
/// The nutrition is a snapshot taken when it was logged, not a live read of the
/// recipe, so editing a recipe later cannot rewrite what someone already ate.
class MealLogEntry {
  const MealLogEntry({
    required this.id,
    required this.label,
    required this.snapshot,
    required this.loggedAt,
  });

  final int id;
  final String label;
  final NutritionValue snapshot;
  final DateTime loggedAt;

  factory MealLogEntry.fromJson(Map<String, dynamic> json) => MealLogEntry(
        id: json['id'] as int,
        label: json['label'] as String,
        snapshot: NutritionValue.fromJson(json['snapshot'] as Map<String, dynamic>),
        // Sent as UTC; shown in local time, since "when did I eat" is a
        // question about the user's day, not the server's.
        loggedAt: DateTime.parse(json['logged_at'] as String).toLocal(),
      );
}
