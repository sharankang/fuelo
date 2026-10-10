import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import 'session_marker.dart';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final secureStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(),
);

/// Where the app is in the sign-in and onboarding flow.
enum AuthStage { loading, signedOut, needsProfile, ready }

class AuthState {
  const AuthState({required this.stage, this.error});

  final AuthStage stage;
  final String? error;
}

/// Owns the token, decides which shell the app shows, and calls
/// POST /me/session/start exactly once per run of the app.
class AuthController extends Notifier<AuthState> {
  static const _tokenKey = 'fuelo_token';

  ApiClient get _api => ref.read(apiClientProvider);
  FlutterSecureStorage get _storage => ref.read(secureStorageProvider);

  @override
  AuthState build() {
    Future.microtask(_restore);
    return const AuthState(stage: AuthStage.loading);
  }

  Future<void> _restore() async {
    String? token;
    try {
      token = await _storage.read(key: _tokenKey);
    } catch (_) {
      token = null;
    }
    if (token == null) {
      state = const AuthState(stage: AuthStage.signedOut);
      return;
    }
    _api.setToken(token);
    // Restoring a stored token is not an authentication. Whether it also starts
    // a session depends on whether this run already has one, which is what the
    // marker answers.
    await _afterAuthenticated(isNewLogin: false);
  }

  /// Clears ticks and keeps crosses when, and only when, a new session begins
  /// (FR-7, A3, A4, docs/data-model.md).
  ///
  /// A new login always begins one. A run that has not started a session yet
  /// does too, which covers a cold start. Everything else, and that includes
  /// switching tabs, pulling to refresh, a provider rebuilding and a page
  /// reload on web, leaves the ticks alone.
  Future<void> _startSessionIfNeeded({required bool isNewLogin}) async {
    if (!isNewLogin && SessionMarker.hasStarted()) return;
    await _api.startSession();
    SessionMarker.markStarted();
  }

  Future<void> _afterAuthenticated({required bool isNewLogin}) async {
    try {
      await _startSessionIfNeeded(isNewLogin: isNewLogin);
      final envelope = await _api.profile();
      ref.invalidate(pantryProvider);
      state = AuthState(
        stage: envelope.isComplete ? AuthStage.ready : AuthStage.needsProfile,
      );
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await signOut();
      } else {
        state = AuthState(stage: AuthStage.signedOut, error: error.message);
      }
    }
  }

  Future<void> _authenticate(Future<String> Function() call) async {
    final token = await call();
    await _storage.write(key: _tokenKey, value: token);
    _api.setToken(token);
    await _afterAuthenticated(isNewLogin: true);
  }

  Future<void> signUp(String email, String password) =>
      _authenticate(() => _api.signUp(email, password));

  Future<void> logIn(String email, String password) =>
      _authenticate(() => _api.logIn(email, password));

  /// Called once the profile is saved, so the shell can move off onboarding.
  void markProfileComplete() => state = const AuthState(stage: AuthStage.ready);

  Future<void> signOut() async {
    await _storage.delete(key: _tokenKey);
    _api.setToken(null);
    // The next login is a new session by definition, and clearing the marker
    // means a cold start after signing out is one too.
    SessionMarker.clear();
    ref.invalidate(profileProvider);
    ref.invalidate(pantryProvider);
    ref.invalidate(recommendationsProvider);
    ref.invalidate(ownMealsProvider);
    ref.invalidate(savedRecommendationsProvider);
    ref.invalidate(statsProvider);
    state = const AuthState(stage: AuthStage.signedOut);
  }
}

final authProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

final profileProvider = FutureProvider<ProfileEnvelope>(
  (ref) => ref.watch(apiClientProvider).profile(),
);

final ingredientCatalogProvider = FutureProvider<List<CatalogItem>>(
  (ref) => ref.watch(apiClientProvider).ingredients(),
);

final equipmentCatalogProvider = FutureProvider<List<CatalogItem>>(
  (ref) => ref.watch(apiClientProvider).equipment(),
);

/// Pantry state is held locally so tapping a chip repaints immediately, with the
/// write sent in the background and rolled back if it fails.
class PantryController extends AsyncNotifier<Pantry> {
  ApiClient get _api => ref.read(apiClientProvider);

  @override
  Future<Pantry> build() => _api.pantry();

  Future<void> reload() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_api.pantry);
  }

  Future<void> _apply(
    Pantry optimistic,
    Pantry previous,
    Future<void> Function() write,
  ) async {
    state = AsyncValue.data(optimistic);
    try {
      await write();
      ref.invalidate(recommendationsProvider);
    } on ApiException {
      state = AsyncValue.data(previous);
      rethrow;
    }
  }

  Future<void> setIngredient(int id, PantryState next) async {
    final current = state.value;
    if (current == null) return;
    await _apply(
      current.withIngredient(id, next),
      current,
      () => _api.setIngredientState(id, next),
    );
  }

  Future<void> setEquipment(int id, PantryState next) async {
    final current = state.value;
    if (current == null) return;
    await _apply(
      current.withEquipment(id, next),
      current,
      () => _api.setEquipmentState(id, next),
    );
  }
}

final pantryProvider =
    AsyncNotifierProvider<PantryController, Pantry>(PantryController.new);

/// The whole feasible set, not a page of it.
///
/// The screen groups by course and filters by course on the client, which the
/// dish_type on every summary is there to allow. Both need every feasible dish
/// in hand: at a limit of 30 the quieter courses would be cut off the end and a
/// filter would show an empty group for a course the user can actually cook.
final recommendationsProvider = FutureProvider<Recommendations>(
  (ref) => ref.watch(apiClientProvider).recommendations(limit: 500),
);

/// One recipe in full, including its ingredient list.
///
/// Shared between the recipe screen and the scan result, which both need to
/// show what a dish is made of. Keyed by id, so the two screens reuse one fetch.
final recipeDetailProvider = FutureProvider.family<RecipeDetail, int>(
  (ref, id) => ref.watch(apiClientProvider).recipe(id),
);

/// Every dish, for the manual picker on the scan screen. Loaded on demand
/// rather than at launch, since most scans never need it.
final recipeOptionsProvider = FutureProvider<List<RecipeOption>>(
  (ref) => ref.watch(apiClientProvider).recipeOptions(),
);

final ownMealsProvider = FutureProvider<List<SavedMeal>>(
  (ref) => ref.watch(apiClientProvider).meals(SavedMealKind.own),
);

final savedRecommendationsProvider = FutureProvider<List<SavedMeal>>(
  (ref) => ref.watch(apiClientProvider).meals(SavedMealKind.recommended),
);

/// What the Stats screen is showing: a span, and for a single day, which one.
class StatsView {
  const StatsView({required this.period, required this.day});

  /// 'day', 'week' or 'month'.
  final String period;

  /// Only meaningful when period is 'day'. Kept even while week or month is
  /// selected, so switching back returns to the day the user was looking at
  /// rather than jumping to today.
  final DateTime day;

  StatsView copyWith({String? period, DateTime? day}) =>
      StatsView(period: period ?? this.period, day: day ?? this.day);
}

class StatsPeriod extends Notifier<StatsView> {
  static DateTime today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  StatsView build() => StatsView(period: 'week', day: today());

  void set(String period) => state = state.copyWith(period: period);

  /// Move the selected day. Refuses to go past today, which would only ever
  /// show an empty chart for a day that has not happened.
  void shiftDay(int days) {
    final next = state.day.add(Duration(days: days));
    if (next.isAfter(today())) return;
    state = state.copyWith(day: next);
  }

  void setDay(DateTime day) =>
      state = state.copyWith(day: DateTime(day.year, day.month, day.day));
}

/// Courses the user has narrowed the Recommend list to. Empty means "All",
/// which is the default the screen opens on.
///
/// Filtering happens on the client, over the list already fetched, so a chip
/// tap is instant and costs no request. The server takes the same filter, but
/// only Surprise me needs it there, because the draw happens on the server.
class SelectedDishTypes extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void toggle(String dishType) {
    final next = {...state};
    next.contains(dishType) ? next.remove(dishType) : next.add(dishType);
    state = next;
  }

  void clear() => state = const {};
}

final selectedDishTypesProvider =
    NotifierProvider<SelectedDishTypes, Set<String>>(SelectedDishTypes.new);

final statsPeriodProvider =
    NotifierProvider<StatsPeriod, StatsView>(StatsPeriod.new);

/// Which nutrient the progress chart plots. Independent of the period, so
/// switching between day, week and month keeps the nutrient the user chose.
class StatsNutrient extends Notifier<Nutrient> {
  @override
  Nutrient build() => Nutrient.calories;

  void set(Nutrient nutrient) => state = nutrient;
}

final statsNutrientProvider =
    NotifierProvider<StatsNutrient, Nutrient>(StatsNutrient.new);

final statsProvider = FutureProvider<Stats>((ref) {
  final view = ref.watch(statsPeriodProvider);
  final api = ref.watch(apiClientProvider);
  // A single day is the existing custom range with both ends on the same date,
  // so the endpoint, the totals and the adherence maths are all unchanged.
  if (view.period == 'day') {
    return api.stats('custom', from: view.day, to: view.day);
  }
  return api.stats(view.period);
});

/// Home reads the same weekly window as Stats and picks today out of it, so the
/// two screens can never disagree about today's intake.
final todayStatsProvider = FutureProvider<Stats>(
  (ref) => ref.watch(apiClientProvider).stats('week'),
);

/// Today's logged meals, newest first.
///
/// Separate from todayStatsProvider deliberately. Stats answers "how much", in
/// day totals the charts can draw; this answers "what", which is the question
/// a user asks when they want to check or undo something. Both read the same
/// rows, so invalidating them together keeps the number on Home and the list
/// beneath it in agreement.
final todayLogProvider = FutureProvider<List<MealLogEntry>>((ref) {
  final now = DateTime.now();
  final startOfDay = DateTime(now.year, now.month, now.day);
  return ref.watch(apiClientProvider).logs(
        from: startOfDay,
        to: startOfDay.add(const Duration(days: 1)),
      );
});

/// Which shell tab is showing. Lives here rather than in HomeShell's State so a
/// screen can send the user to another tab, which is what Home's "Recommend a
/// meal" button needs to do.
class SelectedTab extends Notifier<int> {
  static const home = 0;
  static const pantry = 1;
  static const recommend = 2;
  static const meals = 3;
  static const stats = 4;

  @override
  int build() => home;

  void go(int index) => state = index;
}

final selectedTabProvider = NotifierProvider<SelectedTab, int>(SelectedTab.new);

