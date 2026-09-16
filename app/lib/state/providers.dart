import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../api/models.dart';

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
/// POST /me/session/start exactly once per launch.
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
    await _afterAuthenticated();
  }

  /// A launch is a new session, so ticks are cleared here and crosses survive.
  /// Deliberately not called on resume: coming back from the background is the
  /// same session and must keep its ticks (docs/data-model.md).
  Future<void> _afterAuthenticated() async {
    try {
      await _api.startSession();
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
    await _afterAuthenticated();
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

final recommendationsProvider = FutureProvider<Recommendations>(
  (ref) => ref.watch(apiClientProvider).recommendations(limit: 30),
);

final ownMealsProvider = FutureProvider<List<SavedMeal>>(
  (ref) => ref.watch(apiClientProvider).meals(SavedMealKind.own),
);

final savedRecommendationsProvider = FutureProvider<List<SavedMeal>>(
  (ref) => ref.watch(apiClientProvider).meals(SavedMealKind.recommended),
);

final statsPeriodProvider = NotifierProvider<StatsPeriod, String>(StatsPeriod.new);

class StatsPeriod extends Notifier<String> {
  @override
  String build() => 'week';

  void set(String period) => state = period;
}

final statsProvider = FutureProvider<Stats>(
  (ref) => ref.watch(apiClientProvider).stats(ref.watch(statsPeriodProvider)),
);

/// Home reads the same weekly window as Stats and picks today out of it, so the
/// two screens can never disagree about today's intake.
final todayStatsProvider = FutureProvider<Stats>(
  (ref) => ref.watch(apiClientProvider).stats('week'),
);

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

/// Map of recipe_key to recipe id, built once per session and cached.
///
/// The classifier returns a recipe_key, but logging needs an id, and the API has
/// no key lookup. The scan screen used to walk ids one request at a time with a
/// hardcoded upper bound, which meant up to 80 sequential round trips on every
/// scan whose dish was not in the current recommendation list. That is the
/// common case: a new user with nothing ticked has an empty list.
///
/// This walks ids in parallel batches, stops after a run of consecutive misses,
/// and is cached, so the cost is paid once and later scans are free.
final recipeIndexProvider = FutureProvider<Map<String, int>>((ref) async {
  final api = ref.watch(apiClientProvider);
  final index = <String, int>{};
  const batchSize = 20;
  const missesBeforeStop = 20;

  var id = 1;
  var consecutiveMisses = 0;
  while (consecutiveMisses < missesBeforeStop) {
    final batch = [for (var i = 0; i < batchSize; i++) id + i];
    id += batchSize;
    final results = await Future.wait(
      batch.map((candidate) async {
        try {
          final detail = await api.recipe(candidate);
          return MapEntry(detail.summary.key, detail.summary.id);
        } on ApiException {
          return null;
        }
      }),
    );
    final found = results.whereType<MapEntry<String, int>>();
    for (final entry in found) {
      index[entry.key] = entry.value;
    }
    consecutiveMisses = found.isEmpty
        ? consecutiveMisses + batchSize
        : 0;
  }
  return index;
});
