import 'dart:convert';
import 'dart:io';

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
    } on SocketException {
      throw ApiException(
        'Cannot reach the Fuelo server at ${ApiConfig.baseUrl}. '
        'Check that the backend is running and that this phone is on the same Wi-Fi.',
      );
    } on HttpException {
      throw ApiException('The connection to the server was interrupted.');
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

  // ------------------------------ classify ------------------------------

  Future<ClassifyResult> classify(File image) async {
    final request = http.MultipartRequest('POST', _uri('/classify'));
    if (_token != null) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    request.files.add(await http.MultipartFile.fromPath('image', image.path));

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

  Future<void> logSavedMeal(int savedMealId) =>
      _post('/me/logs', {'saved_meal_id': savedMealId});

  Future<Stats> stats(String period) async =>
      Stats.fromJson(await _get('/me/stats', {'period': period}) as Map<String, dynamic>);
}
