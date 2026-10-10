// Client-side logic the backend suite cannot reach.
//
// The Python tests prove the API behaves. These prove the app reads it
// correctly, which is a separate failure mode: a parsing slip would show wrong
// numbers or log the wrong meal while every backend test stayed green.

import 'package:flutter_test/flutter_test.dart';
import 'package:fuelo/api/models.dart';

void main() {
  group('Pantry three-state mapping', () {
    // The wire has three states but the database has two: "unset" means no row.
    // The client has to mirror that, because a lingering key would render an
    // item as still ticked or still crossed.
    test('tick and cross are stored, unset removes the entry', () {
      var pantry = Pantry.empty;
      expect(pantry.ingredientState(7), PantryState.unset);

      pantry = pantry.withIngredient(7, PantryState.tick);
      expect(pantry.ingredientState(7), PantryState.tick);

      pantry = pantry.withIngredient(7, PantryState.cross);
      expect(pantry.ingredientState(7), PantryState.cross);

      pantry = pantry.withIngredient(7, PantryState.unset);
      expect(pantry.ingredientState(7), PantryState.unset);
      expect(pantry.ingredients.containsKey(7), isFalse,
          reason: 'unset must drop the key, not store a third value');
    });

    test('equipment is tracked separately from ingredients', () {
      final pantry = Pantry.empty
          .withIngredient(1, PantryState.tick)
          .withEquipment(1, PantryState.cross);
      expect(pantry.ingredientState(1), PantryState.tick);
      expect(pantry.equipmentState(1), PantryState.cross);
    });

    test('parses the server shape', () {
      final pantry = Pantry.fromJson({
        'ingredients': [
          {'ingredient_id': 3, 'state': 'tick'},
          {'ingredient_id': 4, 'state': 'cross'},
        ],
        'equipment': [
          {'equipment_id': 11, 'state': 'cross'},
        ],
      });
      expect(pantry.ingredientState(3), PantryState.tick);
      expect(pantry.ingredientState(4), PantryState.cross);
      expect(pantry.equipmentState(11), PantryState.cross);
      expect(pantry.ingredientState(999), PantryState.unset);
    });
  });

  group('ClassifyResult', () {
    // recipe_id is what the scan screen logs by. If it stopped parsing, logging
    // would silently fail or record the wrong meal.
    test('parses recipe_id and flags the result as an estimate', () {
      final result = ClassifyResult.fromJson({
        'label': 'Dal makhani',
        'recipe_id': 64,
        'recipe_key': 'dal_makhani',
        'confidence': 0.9699,
        'confident': true,
        'per_serving': {
          'calories': 311,
          'protein_g': 12.2,
          'carbs_g': 35.3,
          'fat_g': 14.5,
        },
        'estimate': true,
      });

      expect(result.recipeId, 64);
      expect(result.confident, isTrue);
      expect(result.recipeKey, 'dal_makhani');
      expect(result.label, 'Dal makhani');
      expect(result.confidence, closeTo(0.97, 0.01));
      expect(result.estimate, isTrue);
      expect(result.perServing.calories, 311);
    });

    test('tolerates a null recipe_id rather than throwing', () {
      final result = ClassifyResult.fromJson({
        'label': 'Something',
        'recipe_id': null,
        'recipe_key': null,
        'confidence': 0.2,
        'per_serving': {'calories': 0, 'protein_g': 0, 'carbs_g': 0, 'fat_g': 0},
        'estimate': true,
      });
      expect(result.recipeId, isNull);
    });

    // A backend that predates the confident flag must not have its weak
    // predictions rendered as identifications. Absent means unsure.
    test('a missing confident flag reads as unsure, never as sure', () {
      final result = ClassifyResult.fromJson({
        'label': 'Samosa',
        'recipe_id': 7,
        'recipe_key': 'samosa',
        'confidence': 0.69,
        'per_serving': {'calories': 262, 'protein_g': 4.0, 'carbs_g': 30.0, 'fat_g': 14.0},
        'estimate': true,
      });
      expect(result.confident, isFalse);
    });

    test('an unsure result carries its confidence through unchanged', () {
      final result = ClassifyResult.fromJson({
        'label': 'Samosa',
        'recipe_id': 7,
        'recipe_key': 'samosa',
        'confidence': 0.69,
        'confident': false,
        'per_serving': {'calories': 262, 'protein_g': 4.0, 'carbs_g': 30.0, 'fat_g': 14.0},
        'estimate': true,
      });
      expect(result.confident, isFalse);
      expect(result.confidence, closeTo(0.69, 0.0001));
    });
  });

  group('RecipeOption', () {
    test('parses the fields the dish picker lists', () {
      final option = RecipeOption.fromJson({
        'id': 12,
        'key': 'poha',
        'name': 'Poha',
        'dietary_category': 'vegetarian',
        'per_serving': {'calories': 270, 'protein_g': 5.1, 'carbs_g': 44.0, 'fat_g': 8.2},
      });
      expect(option.name, 'Poha');
      expect(option.perServing.calories, 270);
    });
  });

  group('NutritionValue', () {
    test('accepts integer and fractional macros from JSON', () {
      final value = NutritionValue.fromJson({
        'calories': 238,
        'protein_g': 13,
        'carbs_g': 36.2,
        'fat_g': 5.4,
      });
      expect(value.calories, 238);
      expect(value.proteinG, 13.0);
      expect(value.carbsG, closeTo(36.2, 0.001));
    });
  });

  group('Stats', () {
    // Drives the empty state, which the spec requires instead of an error.
    test('a period with only zero days reports no intake', () {
      final stats = Stats.fromJson({
        'period': 'week',
        'days': [
          {
            'date': '2026-10-01',
            'intake': {'calories': 0, 'protein_g': 0, 'carbs_g': 0, 'fat_g': 0},
          },
        ],
        'targets': null,
        'adherence': null,
      });
      expect(stats.days, hasLength(1));
      expect(stats.hasAnyIntake, isFalse);
    });

    test('a single logged day counts as intake', () {
      final stats = Stats.fromJson({
        'period': 'week',
        'days': [
          {
            'date': '2026-10-01',
            'intake': {'calories': 0, 'protein_g': 0, 'carbs_g': 0, 'fat_g': 0},
          },
          {
            'date': '2026-10-02',
            'intake': {'calories': 238, 'protein_g': 13.1, 'carbs_g': 36.2, 'fat_g': 5.4},
          },
        ],
        'targets': {'calories': 2085, 'protein_g': 96, 'carbs_g': 285, 'fat_g': 63},
        'adherence': {
          'calories_pct': 11.4,
          'protein_pct': 13.6,
          'carbs_pct': 6.3,
          'fat_pct': 4.3,
        },
      });
      expect(stats.hasAnyIntake, isTrue);
      expect(stats.targets!.calories, 2085);
      expect(stats.adherence!.caloriesPct, closeTo(11.4, 0.01));
    });
  });

  group('ProfileEnvelope', () {
    test('a user with no profile yet parses as incomplete', () {
      final envelope = ProfileEnvelope.fromJson({'profile': null, 'targets': null});
      expect(envelope.isComplete, isFalse);
      expect(envelope.targets, isNull);
    });

    test('a saved profile round trips through toJson', () {
      final envelope = ProfileEnvelope.fromJson({
        'profile': {
          'age': 25,
          'sex': 'female',
          'height_cm': 165,
          'weight_kg': 60,
          'activity_level': 'moderate',
          'goal': 'lose',
          'dietary_preference': 'veg',
        },
        'targets': {'calories': 1720, 'protein_g': 120, 'carbs_g': 194, 'fat_g': 52},
      });
      expect(envelope.isComplete, isTrue);
      expect(envelope.targets!.calories, 1720);

      final json = envelope.profile!.toJson();
      expect(json['height_cm'], 165.0);
      expect(json['dietary_preference'], 'veg');
    });
  });

  group('RecipeDetail', () {
    test('carries ingredients, equipment and per-serving nutrition', () {
      final detail = RecipeDetail.fromJson({
        'id': 23,
        'key': 'masoor_dal',
        'name': 'Red lentil dal',
        'dietary_category': 'vegan',
        'match_ratio': 1.0,
        'per_serving': {
          'calories': 238,
          'protein_g': 13.1,
          'carbs_g': 36.2,
          'fat_g': 5.4,
        },
        'servings': 4,
        'steps': 'Simmer the lentils.',
        'ingredients': [
          {'id': 1, 'name': 'Red lentils', 'quantity': 200, 'unit': 'g'},
        ],
        'equipment': [
          {'id': 10, 'name': 'induction'},
        ],
      });
      expect(detail.summary.key, 'masoor_dal');
      expect(detail.servings, 4);
      expect(detail.ingredients.single.name, 'Red lentils');
      expect(detail.equipment.single.name, 'induction');
      expect(detail.summary.perServing.calories, 238);
    });
  });

  group('Surprise me', () {
    // The server answers "nothing feasible" with a 200 and a null dish, so the
    // app can show its ordinary empty state instead of an error.
    test('a null dish means nothing is feasible, not a failure', () {
      expect(surpriseDishFromJson({'dish': null}), isNull);
    });

    test('a picked dish parses as a full recipe', () {
      final dish = surpriseDishFromJson({
        'dish': {
          'id': 23,
          'key': 'masoor_dal',
          'name': 'Red lentil dal',
          'dietary_category': 'vegan',
          'match_ratio': 1.0,
          'per_serving': {
            'calories': 238,
            'protein_g': 13.1,
            'carbs_g': 36.2,
            'fat_g': 5.4,
          },
          'servings': 4,
          'steps': '1. Rinse the lentils.\n2. Simmer until soft.',
          'ingredients': [
            {'id': 1, 'name': 'Red lentils', 'quantity': 200, 'unit': 'g'},
          ],
          'equipment': [
            {'id': 10, 'name': 'induction'},
          ],
        },
      });
      expect(dish, isNotNull);
      expect(dish!.summary.name, 'Red lentil dal');
      expect(dish.ingredients.single.name, 'Red lentils');
      expect(dish.steps, contains('Simmer'));
    });
  });

  group('dietAllows', () {
    // The same rule the recommender applies to dishes: a preference admits its
    // own category and every stricter one. If these two ever disagree, the
    // pantry starts offering ingredients that no recommendable dish can use.
    test('a vegan can eat only vegan ingredients', () {
      expect(dietAllows('vegan', 'vegan'), isTrue);
      expect(dietAllows('vegan', 'veg'), isFalse);
      expect(dietAllows('vegan', 'egg'), isFalse);
      expect(dietAllows('vegan', 'non_veg'), isFalse);
    });

    test('a vegetarian can eat vegan and vegetarian, nothing further', () {
      expect(dietAllows('veg', 'vegan'), isTrue);
      expect(dietAllows('veg', 'veg'), isTrue);
      expect(dietAllows('veg', 'egg'), isFalse);
      expect(dietAllows('veg', 'non_veg'), isFalse);
    });

    test('eggetarian adds egg but still not meat', () {
      expect(dietAllows('egg', 'egg'), isTrue);
      expect(dietAllows('egg', 'non_veg'), isFalse);
    });

    test('non_veg admits everything', () {
      for (final category in ['vegan', 'veg', 'egg', 'non_veg']) {
        expect(dietAllows('non_veg', category), isTrue);
      }
    });

    // Failing open matters here. A user who has not set a preference, or an
    // ingredient the backend has not categorised, must still be usable rather
    // than silently disappearing from the pantry.
    test('an unset preference or an uncategorised ingredient allows it', () {
      expect(dietAllows(null, 'non_veg'), isTrue);
      expect(dietAllows('vegan', null), isTrue);
      expect(dietAllows('something_new', 'non_veg'), isTrue);
    });
  });

  group('MealLogEntry', () {
    test('parses the fields the day list shows', () {
      final entry = MealLogEntry.fromJson({
        'id': 41,
        'label': 'Dal makhani',
        'snapshot': {'calories': 311, 'protein_g': 12.2, 'carbs_g': 35.3, 'fat_g': 14.5},
        'logged_at': '2026-10-10T13:30:00+00:00',
      });
      expect(entry.id, 41);
      expect(entry.label, 'Dal makhani');
      expect(entry.snapshot.calories, 311);
    });

    // "When did I eat" is a question about the user's day. A UTC timestamp
    // rendered as-is would put a late dinner on the wrong date for anyone east
    // of London.
    test('converts the logged time to local', () {
      final entry = MealLogEntry.fromJson({
        'id': 1,
        'label': 'Poha',
        'snapshot': {'calories': 270, 'protein_g': 5.1, 'carbs_g': 44.0, 'fat_g': 8.2},
        'logged_at': '2026-10-10T13:30:00Z',
      });
      expect(entry.loggedAt.isUtc, isFalse);
      expect(
        entry.loggedAt.toUtc(),
        DateTime.utc(2026, 10, 10, 13, 30),
      );
    });
  });

  group('Nutrient, the progress chart selector', () {
    const intake = NutritionValue(calories: 1800, proteinG: 95.5, carbsG: 210.0, fatG: 62.4);
    const targets = Targets(calories: 2100, proteinG: 120, carbsG: 250, fatG: 70);

    test('each nutrient reads its own value, not calories', () {
      expect(Nutrient.calories.intakeFrom(intake), 1800);
      expect(Nutrient.protein.intakeFrom(intake), 95.5);
      expect(Nutrient.carbs.intakeFrom(intake), 210.0);
      expect(Nutrient.fat.intakeFrom(intake), 62.4);
    });

    test('each nutrient reads its own target, so the line matches the bars', () {
      expect(Nutrient.calories.targetFrom(targets), 2100);
      expect(Nutrient.protein.targetFrom(targets), 120);
      expect(Nutrient.carbs.targetFrom(targets), 250);
      expect(Nutrient.fat.targetFrom(targets), 70);
    });

    test('units are kcal for calories and grams for the macros', () {
      expect(Nutrient.calories.unit, 'kcal');
      for (final macro in [Nutrient.protein, Nutrient.carbs, Nutrient.fat]) {
        expect(macro.unit, 'g');
      }
    });

    test('calories are whole, macros keep a decimal where it matters', () {
      expect(Nutrient.calories.format(1800.4), '1800 kcal');
      expect(Nutrient.fat.format(62.4), '62.4 g');
      // Past 100 g the decimal is noise.
      expect(Nutrient.carbs.format(210.0), '210 g');
    });

    test('all four are offered', () {
      expect(Nutrient.values.map((n) => n.label).toList(),
          ['Calories', 'Protein', 'Carbs', 'Fat']);
    });
  });

  group('niceAxisStep', () {
    // The chart used a fixed step of 500. Correct for calories, and it would
    // have crushed every fat bar into the bottom of the plot.
    test('a calorie-sized range gets a calorie-sized step', () {
      expect(niceAxisStep(2100), 500);
    });

    test('a fat-sized range gets a much smaller step', () {
      expect(niceAxisStep(70), 20);
    });

    test('whatever the scale, it leaves at most five gridlines', () {
      for (final highest in [5.0, 48.0, 70.0, 120.0, 250.0, 900.0, 2400.0, 4000.0]) {
        expect(highest / niceAxisStep(highest), lessThanOrEqualTo(5.0),
            reason: 'highest $highest');
      }
    });

    test('a zero range still returns a usable step', () {
      expect(niceAxisStep(0), greaterThan(0));
    });
  });

  group('splitBySelection, the pantry summary', () {
    const catalog = [
      CatalogItem(id: 1, name: 'Onion'),
      CatalogItem(id: 2, name: 'Peanuts'),
      CatalogItem(id: 3, name: 'Apple'),
      CatalogItem(id: 4, name: 'Tomato'),
      CatalogItem(id: 5, name: 'Garlic'),
    ];

    test('ticked, staples and crossed are separated, never merged', () {
      final split = splitBySelection(catalog, {
        1: PantryState.tick,
        4: PantryState.tick,
        5: PantryState.staple,
        2: PantryState.cross,
      });
      expect(split.ticked.map((i) => i.name), ['Onion', 'Tomato']);
      expect(split.staples.map((i) => i.name), ['Garlic']);
      expect(split.crossed.map((i) => i.name), ['Peanuts']);
    });

    test('a staple is not counted as an ordinary tick', () {
      final split = splitBySelection(catalog, {1: PantryState.staple});
      expect(split.ticked, isEmpty);
      expect(split.staples.single.name, 'Onion');
    });

    test('untouched items appear in no list', () {
      final split = splitBySelection(catalog, {1: PantryState.tick});
      final named =
          [...split.ticked, ...split.staples, ...split.crossed].map((i) => i.name);
      expect(named, isNot(contains('Apple')));
      expect(named, isNot(contains('Garlic')));
      expect(named.length, 1);
    });

    test('an explicit unset counts as untouched, same as an absent key', () {
      final split = splitBySelection(catalog, {
        1: PantryState.unset,
        2: PantryState.tick,
      });
      expect(split.ticked.map((i) => i.name), ['Peanuts']);
      expect(split.crossed, isEmpty);
    });

    test('each group is alphabetical, since the summary has no category headings', () {
      final split = splitBySelection(catalog, {
        4: PantryState.tick,
        1: PantryState.tick,
        3: PantryState.tick,
        5: PantryState.cross,
        2: PantryState.cross,
      });
      expect(split.ticked.map((i) => i.name), ['Apple', 'Onion', 'Tomato']);
      expect(split.crossed.map((i) => i.name), ['Garlic', 'Peanuts']);
    });

    test('an empty pantry gives three empty groups, not an error', () {
      final split = splitBySelection(catalog, const {});
      expect(split.ticked, isEmpty);
      expect(split.staples, isEmpty);
      expect(split.crossed, isEmpty);
    });

    test('it is a view: the pantry state it reads is not modified', () {
      final states = {1: PantryState.tick, 2: PantryState.cross};
      final before = Map<int, PantryState>.from(states);
      splitBySelection(catalog, states);
      expect(states, before);
    });

    test('staples sort alphabetically within their own group', () {
      final split = splitBySelection(catalog, {
        4: PantryState.staple,
        1: PantryState.staple,
        3: PantryState.staple,
      });
      expect(split.staples.map((i) => i.name), ['Apple', 'Onion', 'Tomato']);
    });

    test('an empty catalog is handled, not assumed away', () {
      final split = splitBySelection(const [], {1: PantryState.tick});
      expect(split.ticked, isEmpty);
      expect(split.staples, isEmpty);
      expect(split.crossed, isEmpty);
    });
  });

  group('PantryState staple', () {
    test('staple round trips over the wire', () {
      expect(pantryStateFrom('staple'), PantryState.staple);
      expect(pantryStateTo(PantryState.staple), 'staple');
    });

    test('an unknown state from the server reads as unset, never as available', () {
      expect(pantryStateFrom('stapel'), PantryState.unset);
      expect(isAvailable(pantryStateFrom('stapel')), isFalse);
    });

    test('tick and staple both mean the user has the item', () {
      expect(isAvailable(PantryState.tick), isTrue);
      expect(isAvailable(PantryState.staple), isTrue);
    });

    test('cross and unset never mean available', () {
      expect(isAvailable(PantryState.cross), isFalse);
      expect(isAvailable(PantryState.unset), isFalse);
    });

    test('a pantry carries a staple through parsing', () {
      final pantry = Pantry.fromJson({
        'ingredients': [
          {'ingredient_id': 7, 'state': 'staple'},
          {'ingredient_id': 8, 'state': 'tick'},
        ],
        'equipment': [],
      });
      expect(pantry.ingredientState(7), PantryState.staple);
      expect(pantry.ingredientState(8), PantryState.tick);
      expect(pantry.ingredientState(9), PantryState.unset);
    });

    test('setting a staple keeps the row, setting unset drops it', () {
      final pantry = Pantry.empty.withIngredient(3, PantryState.staple);
      expect(pantry.ingredientState(3), PantryState.staple);
      expect(pantry.withIngredient(3, PantryState.unset).ingredientState(3),
          PantryState.unset);
    });
  });

  group('groupByDishType, the Recommend screen grouping', () {
    RecipeSummary dish(String key, String type, {double ratio = 1.0}) =>
        RecipeSummary(
          id: key.hashCode,
          key: key,
          name: key,
          dietaryCategory: 'vegan',
          dishType: type,
          matchRatio: ratio,
          perServing: NutritionValue.zero,
        );

    test('dishes keep their ranked order inside a group', () {
      final groups = groupByDishType([
        dish('curry', 'main_course'),
        dish('dal', 'main_course'),
        dish('pulao', 'main_course'),
      ]);
      expect(groups.single.dishes.map((d) => d.key), ['curry', 'dal', 'pulao']);
    });

    test('groups come in the order their best dish appeared', () {
      // The top recommendation is a snack, so snacks head the screen even
      // though mains are the bigger group.
      final groups = groupByDishType([
        dish('pakode', 'snack'),
        dish('curry', 'main_course'),
        dish('chai', 'beverage'),
        dish('dal', 'main_course'),
      ]);
      expect(groups.map((g) => g.dishType), ['snack', 'main_course', 'beverage']);
      expect(groups[1].dishes.map((d) => d.key), ['curry', 'dal']);
    });

    test('every dish lands in exactly one group, none dropped', () {
      final dishes = [
        dish('a', 'main_course'),
        dish('b', 'salad'),
        dish('c', 'main_course'),
        dish('d', 'dessert'),
      ];
      final groups = groupByDishType(dishes);
      final flattened = groups.expand((g) => g.dishes).map((d) => d.key).toList();
      expect(flattened.length, dishes.length);
      expect(flattened.toSet(), dishes.map((d) => d.key).toSet());
    });

    test('an empty list gives no groups rather than one empty one', () {
      expect(groupByDishType(const []), isEmpty);
    });

    test('a course the app does not know still gets its own group', () {
      final groups = groupByDishType([dish('x', 'amuse_bouche')]);
      expect(groups.single.dishType, 'amuse_bouche');
    });
  });

  group('dishTypeLabel', () {
    test('every stored course reads as words', () {
      const expected = {
        'main_course': 'Main course',
        'breakfast': 'Breakfast',
        'salad': 'Salad',
        'soup': 'Soup',
        'snack': 'Snack or starter',
        'side': 'Bread and sides',
        'dessert': 'Dessert',
        'beverage': 'Beverage',
      };
      expected.forEach((wire, label) => expect(dishTypeLabel(wire), label));
    });

    test('an unknown course degrades to readable text, never to a raw key', () {
      expect(dishTypeLabel('amuse_bouche'), 'Amuse bouche');
      expect(dishTypeLabel('amuse_bouche').contains('_'), isFalse);
    });
  });

  group('RecipeSummary dish type', () {
    test('the course is parsed from the recommendation response', () {
      final summary = RecipeSummary.fromJson({
        'id': 1,
        'key': 'kulfi',
        'name': 'Kulfi',
        'dietary_category': 'veg',
        'dish_type': 'dessert',
        'match_ratio': 0.8,
        'per_serving': {
          'calories': 210,
          'protein_g': 5.0,
          'carbs_g': 28.0,
          'fat_g': 9.0,
        },
      });
      expect(summary.dishType, 'dessert');
    });

    test('a response without the field still parses, it does not crash', () {
      final summary = RecipeSummary.fromJson({
        'id': 1,
        'key': 'x',
        'name': 'X',
        'dietary_category': 'vegan',
        'match_ratio': 1.0,
        'per_serving': {
          'calories': 1,
          'protein_g': 0.0,
          'carbs_g': 0.0,
          'fat_g': 0.0,
        },
      });
      expect(summary.dishType, isNotEmpty);
    });
  });

  group('IngredientBreakdown, the verifiable sum', () {
    Map<String, dynamic> line(
      String name,
      double grams,
      double per100,
      double contribution, {
      String ref = 'USDA:168409',
      String? proxy,
    }) =>
        {
          'id': name.hashCode,
          'name': name,
          'quantity': grams,
          'unit': 'g',
          'grams': grams,
          'food_composition_ref': ref,
          'source': 'USDA SR Legacy 2018-04',
          'proxy_note': proxy,
          'per_100g': {
            'calories': per100,
            'protein_g': 1.0,
            'carbs_g': 2.0,
            'fat_g': 0.5,
          },
          'contribution': {
            'calories': contribution,
            'protein_g': 1.0,
            'carbs_g': 2.0,
            'fat_g': 0.5,
          },
        };

    test('a line carries its source row and its arithmetic', () {
      final parsed = IngredientBreakdown.fromJson(line('Cucumber', 200, 15, 30));
      expect(parsed.name, 'Cucumber');
      expect(parsed.grams, 200);
      expect(parsed.per100g.calories, 15);
      expect(parsed.contribution.calories, 30);
      expect(parsed.foodCompositionRef, 'USDA:168409');
    });

    test('the USDA id is offered without its prefix, for showing', () {
      final parsed = IngredientBreakdown.fromJson(line('Cucumber', 200, 15, 30));
      expect(parsed.usdaId, '168409');
    });

    test('a reference that is not a USDA row yields no id rather than a wrong one', () {
      final parsed = IngredientBreakdown.fromJson(
          line('Something', 100, 10, 10, ref: 'IFCT:A001'));
      expect(parsed.usdaId, isNull);
    });

    test('a borrowed figure keeps its explanation on the line', () {
      final parsed = IngredientBreakdown.fromJson(
          line('Paneer', 150, 174, 261, proxy: 'Paneer has no USDA entry.'));
      expect(parsed.proxyNote, isNotNull);
    });

    test('an ordinary line carries no note', () {
      expect(IngredientBreakdown.fromJson(line('Cucumber', 200, 15, 30)).proxyNote,
          isNull);
    });

    test('a detail parses its lines and its total, and they agree', () {
      final detail = RecipeDetail.fromJson({
        'id': 1,
        'key': 'x',
        'name': 'X',
        'dietary_category': 'vegan',
        'dish_type': 'salad',
        'match_ratio': 1.0,
        // 48 kcal over 2 servings is 24. The fixture has to obey the same
        // arithmetic the assertion checks, or it proves nothing.
        'per_serving': {
          'calories': 24,
          'protein_g': 1.0,
          'carbs_g': 2.0,
          'fat_g': 0.5,
        },
        'servings': 2,
        'steps': '1. Mix.\n2. Serve.',
        'ingredients': [
          {'id': 1, 'name': 'Cucumber', 'quantity': 200, 'unit': 'g'},
          {'id': 2, 'name': 'Tomato', 'quantity': 100, 'unit': 'g'},
        ],
        'equipment': [
          {'id': 10, 'name': 'no_cook'}
        ],
        'breakdown': [
          line('Cucumber', 200, 15, 30),
          line('Tomato', 100, 18, 18),
        ],
        'total': {
          'calories': 48.0,
          'protein_g': 2.0,
          'carbs_g': 4.0,
          'fat_g': 1.0,
        },
      });

      expect(detail.breakdown.length, 2);
      final summed =
          detail.breakdown.fold<double>(0, (a, l) => a + l.contribution.calories);
      expect(summed, detail.total.calories);
      // And the headline figure is that total over the servings.
      expect(detail.total.calories / detail.servings,
          closeTo(detail.summary.perServing.calories.toDouble(), 0.5));
    });

    test('a response without a breakdown still parses, it does not crash', () {
      final detail = RecipeDetail.fromJson({
        'id': 1,
        'key': 'x',
        'name': 'X',
        'dietary_category': 'vegan',
        'dish_type': 'salad',
        'match_ratio': 1.0,
        'per_serving': {
          'calories': 40,
          'protein_g': 1.0,
          'carbs_g': 2.0,
          'fat_g': 0.5,
        },
        'servings': 2,
        'steps': '1. Mix.',
        'ingredients': const [],
        'equipment': const [],
      });
      expect(detail.breakdown, isEmpty);
      expect(detail.total.calories, 0);
    });
  });

  group('ClassifyResult candidates', () {
    Map<String, dynamic> candidate(String label, int id, double confidence) => {
          'label': label,
          'recipe_id': id,
          'recipe_key': label.toLowerCase().replaceAll(' ', '_'),
          'confidence': confidence,
          'per_serving': {
            'calories': 300,
            'protein_g': 10.0,
            'carbs_g': 40.0,
            'fat_g': 8.0,
          },
        };

    Map<String, dynamic> body({
      required bool confident,
      required double confidence,
      required double margin,
      List<Map<String, dynamic>>? candidates,
    }) =>
        {
          'label': 'Vegetable fried rice',
          'recipe_id': 40,
          'recipe_key': 'veg_fried_rice',
          'confidence': confidence,
          'confident': confident,
          'margin': margin,
          'candidates': candidates ??
              [
                candidate('Vegetable fried rice', 40, confidence),
                candidate('Margherita pizza', 79, 0.09),
                candidate('Kadai paneer', 73, 0.06),
              ],
          'per_serving': {
            'calories': 342,
            'protein_g': 7.0,
            'carbs_g': 55.0,
            'fat_g': 9.0,
          },
          'estimate': true,
        };

    test('all three candidates are parsed, with their own nutrition', () {
      final result = ClassifyResult.fromJson(
          body(confident: false, confidence: 0.68, margin: 0.59));
      expect(result.candidates.length, 3);
      expect(result.candidates.first.label, 'Vegetable fried rice');
      expect(result.candidates.last.label, 'Kadai paneer');
      expect(result.candidates.first.perServing.calories, 300);
      expect(result.candidates.first.recipeId, 40);
    });

    test('an unsure result still carries candidates, so it is never a dead end', () {
      final result = ClassifyResult.fromJson(
          body(confident: false, confidence: 0.68, margin: 0.59));
      expect(result.confident, isFalse);
      expect(result.candidates, isNotEmpty);
    });

    test('a confident result carries them too, for a wrong confident answer', () {
      final result = ClassifyResult.fromJson(
          body(confident: true, confidence: 0.99, margin: 0.98));
      expect(result.confident, isTrue);
      expect(result.candidates.length, 3);
    });

    test('the margin is read from the response, not recomputed', () {
      final result = ClassifyResult.fromJson(
          body(confident: false, confidence: 0.68, margin: 0.59));
      expect(result.margin, 0.59);
    });

    test('an older backend without the fields still parses as unsure', () {
      final result = ClassifyResult.fromJson({
        'label': 'Samosa',
        'recipe_id': 1,
        'recipe_key': 'samosa',
        'confidence': 0.9,
        'per_serving': {
          'calories': 430,
          'protein_g': 8.0,
          'carbs_g': 50.0,
          'fat_g': 20.0,
        },
        'estimate': true,
      });
      // Erring towards asking rather than towards a false identification.
      expect(result.confident, isFalse);
      expect(result.candidates, isEmpty);
      expect(result.margin, 0);
    });
  });
}
