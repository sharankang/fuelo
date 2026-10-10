import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../config.dart';
import 'models.dart';

/// Thrown for any failed request. [message] is already user-presentable, since
/// the backend returns {"detail": "..."} with a readable sentence.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// The single place that talks to the backend.
///
/// The base URL comes from ApiConfig, so moving between an emulator and a
/// physical phone stays a one-line change (docs/conventions.md).
class ApiClient {
  ApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;
  String? _token;

  static const _timeout = Duration(seconds: 15);

  static String get _unreachableMessage =>
      'Cannot reach the Fuelo server at ${ApiConfig.baseUrl}. '
      'Check that the backend is running${kIsWeb ? '.' : ' and that this device is on the same Wi-Fi.'}';

  void setToken(String? token) => _token = token;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: query);

  Future<dynamic> _send(Future<http.Response> Function() request) async {
    late http.Response response;
    try {
      response = await request().timeout(_timeout);
    } on http.ClientException {
      // Covers a refused connection and a dropped one. Deliberately not caught
      // as SocketException: that type lives in dart:io, which does not exist on
      // web, so importing it here would break the web build.
      throw ApiException(_unreachableMessage);
    } catch (_) {
      throw ApiException(
        'The server did not respond in time. Check that the backend is running.',
      );
    }

    if (response.statusCode == 204 || response.body.isEmpty) {
      return null;
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw ApiException('The server sent a response Fuelo could not read.',
          statusCode: response.statusCode);
    }

    if (response.statusCode >= 400) {
      final detail = decoded is Map<String, dynamic> ? decoded['detail'] : null;
      throw ApiException(
        detail is String ? detail : 'Request failed (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  Future<dynamic> _get(String path, [Map<String, String>? query]) =>
      _send(() => _http.get(_uri(path, query), headers: _headers));

  Future<dynamic> _post(String path, [Object? body]) => _send(
        () => _http.post(_uri(path), headers: _headers, body: jsonEncode(body ?? {})),
      );

  Future<dynamic> _put(String path, Object body) => _send(
        () => _http.put(_uri(path), headers: _headers, body: jsonEncode(body)),
      );

  Future<dynamic> _delete(String path) =>
      _send(() => _http.delete(_uri(path), headers: _headers));

  // ------------------------------- health -------------------------------

  Future<bool> health() async {
    final body = await _get('/');
    return body is Map && body['status'] == 'ok';
  }

  // -------------------------------- auth --------------------------------

  Future<String> signUp(String email, String password) async {
    final body = await _post('/auth/signup', {'email': email, 'password': password});
    return (body as Map<String, dynamic>)['token'] as String;
  }

  Future<String> logIn(String email, String password) async {
    final body = await _post('/auth/login', {'email': email, 'password': password});
    return (body as Map<String, dynamic>)['token'] as String;
  }

  // ------------------------------- profile ------------------------------

  Future<ProfileEnvelope> profile() async =>
      ProfileEnvelope.fromJson(await _get('/me/profile') as Map<String, dynamic>);

  Future<ProfileEnvelope> saveProfile(Profile profile) async =>
      ProfileEnvelope.fromJson(await _put('/me/profile', profile.toJson()) as Map<String, dynamic>);

  // ------------------------------ catalogs ------------------------------

  Future<List<CatalogItem>> ingredients() async =>
      (await _get('/catalog/ingredients') as List)
          .cast<Map<String, dynamic>>()
          .map(CatalogItem.fromJson)
          .toList();

  Future<List<CatalogItem>> equipment() async => (await _get('/catalog/equipment') as List)
      .cast<Map<String, dynamic>>()
      .map(CatalogItem.fromJson)
      .toList();

  // ------------------------------- pantry -------------------------------

  Future<Pantry> pantry() async =>
      Pantry.fromJson(await _get('/me/pantry') as Map<String, dynamic>);

  Future<void> setIngredientState(int id, PantryState state) =>
      _put('/me/pantry/ingredient/$id', {'state': pantryStateTo(state)});

  Future<void> setEquipmentState(int id, PantryState state) =>
      _put('/me/pantry/equipment/$id', {'state': pantryStateTo(state)});

  /// Called once on app launch. Drops ticks, keeps crosses (docs/data-model.md).
  Future<void> startSession() => _post('/me/session/start');

  // --------------------------- recommendations --------------------------

  Future<Recommendations> recommendations({int limit = 20}) async =>
      Recommendations.fromJson(
        await _post('/recommendations', {'limit': limit}) as Map<String, dynamic>,
      );

  Future<RecipeDetail> recipe(int id) async =>
      RecipeDetail.fromJson(await _get('/recipes/$id') as Map<String, dynamic>);

  /// One dish picked at random from the feasible set, with its full recipe.
  ///
  /// Null means nothing is feasible, which is an ordinary answer rather than an
  /// error, so the caller shows the same empty state the recommendation list
  /// shows instead of an error.
  Future<RecipeDetail?> surpriseMe({Set<String> dishTypes = const {}}) async =>
      surpriseDishFromJson(
        await _post('/recommendations/surprise', {
          if (dishTypes.isNotEmpty) 'dish_types': dishTypes.toList(),
        }) as Map<String, dynamic>,
      );

  /// Every dish in the database, for naming one by hand when the classifier
  /// is unsure. Not pantry filtered: a dish you already ate has nothing to do
  /// with what you can cook right now.
  Future<List<RecipeOption>> recipeOptions() async => (await _get('/recipes') as List)
      .cast<Map<String, dynamic>>()
      .map(RecipeOption.fromJson)
      .toList();

  // ------------------------------ classify ------------------------------

  /// Upload an image for classification.
  ///
  /// Takes bytes rather than a path because a browser never gives one:
  /// image_picker returns an in-memory blob on web. Reading bytes is the one
  /// form that works on both platforms, so there is no branch here at all.
  Future<ClassifyResult> classify(Uint8List bytes, {required String filename}) async {
    final request = http.MultipartRequest('POST', _uri('/classify'));
    if (_token != null) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    request.files.add(
      http.MultipartFile.fromBytes('image', bytes, filename: filename),
    );

    final http.Response response;
    try {
      final streamed = await request.send().timeout(const Duration(seconds: 30));
      response = await http.Response.fromStream(streamed);
    } catch (_) {
      throw ApiException(
        'Could not send the photo to the server. Check that the backend is running.',
      );
    }

    final dynamic decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode >= 400) {
      final detail = decoded is Map<String, dynamic> ? decoded['detail'] : null;
      throw ApiException(
        detail is String ? detail : 'Could not identify the dish.',
        statusCode: response.statusCode,
      );
    }
    return ClassifyResult.fromJson(decoded as Map<String, dynamic>);
  }

  // ------------------------------- meals --------------------------------

  Future<List<SavedMeal>> meals(SavedMealKind kind) async =>
      (await _get('/me/meals', {'kind': savedMealKindTo(kind)}) as List)
          .cast<Map<String, dynamic>>()
          .map(SavedMeal.fromJson)
          .toList();

  Future<SavedMeal> saveOwnMeal(String title, String steps) async => SavedMeal.fromJson(
        await _post('/me/meals', {'kind': 'own', 'title': title, 'steps': steps})
            as Map<String, dynamic>,
      );

  Future<SavedMeal> saveRecommendation(int recipeId) async => SavedMeal.fromJson(
        await _post('/me/meals', {'kind': 'recommended', 'recipe_id': recipeId})
            as Map<String, dynamic>,
      );

  Future<void> deleteMeal(int id) => _delete('/me/meals/$id');

  // -------------------------- logs and stats ----------------------------

  Future<void> logRecipe(int recipeId) => _post('/me/logs', {'recipe_id': recipeId});

  /// Meals logged between two instants. Sent as UTC, because the backend
  /// compares against stored UTC timestamps.
  Future<List<MealLogEntry>> logs({DateTime? from, DateTime? to}) async {
    final query = <String, String>{
      if (from != null) 'from': from.toUtc().toIso8601String(),
      if (to != null) 'to': to.toUtc().toIso8601String(),
    };
    final path = query.isEmpty
        ? '/me/logs'
        : '/me/logs?${query.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
    return (await _get(path) as List)
        .cast<Map<String, dynamic>>()
        .map(MealLogEntry.fromJson)
        .toList();
  }

  Future<void> deleteLog(int logId) => _delete('/me/logs/$logId');

  Future<void> logSavedMeal(int savedMealId) =>
      _post('/me/logs', {'saved_meal_id': savedMealId});

  /// Intake by day. A 'custom' period needs both ends; the dates are sent as
  /// plain calendar days, since the backend treats them as whole days in UTC.
  Future<Stats> stats(String period, {DateTime? from, DateTime? to}) async {
    final query = {
      'period': period,
      if (from != null) 'from': _day(from),
      if (to != null) 'to': _day(to),
    };
    return Stats.fromJson(await _get('/me/stats', query) as Map<String, dynamic>);
  }

  static String _day(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
