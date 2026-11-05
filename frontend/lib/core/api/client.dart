import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'platform.dart';
import 'google_sign_in.dart';

class SessionController extends ChangeNotifier {
  final Dio dio = Dio(
    BaseOptions(
      baseUrl: const String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'http://localhost:8018/api',
      ),
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  Map<String, dynamic>? user;
  final studentEntryDefaults = <String, dynamic>{};
  String? token;
  Future<String>? _refreshing;
  final Map<String, (DateTime, Future<dynamic>)> _references = {};
  bool ready = false;
  SessionController() {
    configurePlatform(dio);
  }
  bool can(String permission) =>
      (user?['permissions'] as List? ?? []).contains(permission);
  Future<void> restore() async {
    try {
      _setToken((await dio.post('/auth/refresh')).data['access_token']);
      user = Map<String, dynamic>.from((await dio.get('/me')).data);
    } catch (_) {
      user = null;
      studentEntryDefaults.clear();
    }
    ready = true;
    notifyListeners();
  }

  void _setToken(String value) {
    token = value;
    dio.options.headers['Authorization'] = 'Bearer $value';
  }

  Future<String> refreshAccess() {
    if (_refreshing != null) {
      return _refreshing!;
    }
    final expectedUserId = user?['id'];
    final pending = dio.post('/auth/refresh').then((response) async {
      final value = response.data['access_token'] as String;
      _setToken(value);
      if (expectedUserId != null) {
        final refreshedUser = Map<String, dynamic>.from(
          (await dio.get('/me')).data,
        );
        if (refreshedUser['id'] != expectedUserId) {
          token = null;
          dio.options.headers.remove('Authorization');
          user = null;
          _references.clear();
          studentEntryDefaults.clear();
          notifyListeners();
          throw StateError('The signed-in account changed. Sign in again.');
        }
        user = refreshedUser;
        notifyListeners();
      }
      return value;
    });
    _refreshing = pending;
    return pending.whenComplete(() => _refreshing = null);
  }

  Future<void> login(
    String email,
    String password, {
    bool remember = true,
    Future<String?> Function(dynamic)? mfaCode,
    Future<void> Function(List<dynamic>)? recoveryCodes,
  }) async {
    _references.clear();
    studentEntryDefaults.clear();
    dynamic result = (await dio.post(
      '/auth/login',
      data: {'email': email, 'password': password, 'remember': remember},
    )).data;
    await _completeSignIn(
      result,
      mfaCode: mfaCode,
      recoveryCodes: recoveryCodes,
    );
  }

  Future<void> loginWithGoogle({
    bool remember = true,
    Future<String?> Function(dynamic)? mfaCode,
    Future<void> Function(List<dynamic>)? recoveryCodes,
  }) async {
    final idToken = await GoogleSignIn.token();
    _references.clear();
    studentEntryDefaults.clear();
    final result = (await dio.post(
      '/auth/google',
      data: {'id_token': idToken, 'remember': remember},
    )).data;
    await _completeSignIn(
      result,
      mfaCode: mfaCode,
      recoveryCodes: recoveryCodes,
    );
  }

  Future<void> _completeSignIn(
    dynamic result, {
    Future<String?> Function(dynamic)? mfaCode,
    Future<void> Function(List<dynamic>)? recoveryCodes,
  }) async {
    if (result['mfa_required'] == true) {
      final challenge = Map<String, dynamic>.from(result);
      for (int attempt = 0; attempt < 5; attempt++) {
        final code = await mfaCode?.call(challenge);
        if (code == null) throw Exception('Sign-in cancelled.');
        try {
          result = (await dio.post(
            '/auth/mfa/verify',
            data: {'challenge': challenge['challenge'], 'code': code},
          )).data;
          break;
        } on DioException catch (e) {
          if (e.response?.statusCode != 401 || attempt == 4) rethrow;
          challenge['verification_error'] =
              e.response?.data?['detail'] ?? 'Invalid authentication code';
        }
      }
      if (result['recovery_codes'] != null) {
        await recoveryCodes?.call(result['recovery_codes']);
      }
    }
    _setToken(result['access_token']);
    user = Map<String, dynamic>.from((await dio.get('/me')).data);
    notifyListeners();
  }

  Future<dynamic> finishMfa(String challenge, String code) async {
    final result = (await dio.post(
      '/auth/mfa/verify',
      data: {'challenge': challenge, 'code': code},
    )).data;
    _setToken(result['access_token']);
    user = Map<String, dynamic>.from((await dio.get('/me')).data);
    notifyListeners();
    return result;
  }

  Future<void> logout() async {
    _references.clear();
    try {
      await dio.post('/auth/logout');
    } finally {
      user = null;
      studentEntryDefaults.clear();
      token = null;
      dio.options.headers.remove('Authorization');
      notifyListeners();
    }
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    dynamic data,
    Map<String, dynamic>? query,
    ResponseType? responseType,
    CancelToken? cancelToken,
  }) async {
    if (method != 'GET') {
      _references.clear();
    }
    if (method == 'GET' &&
        {
          '/catalog',
          '/v1/student-schema',
          '/v1/operations/catalog',
          '/v1/document-types',
        }.contains(path)) {
      final cached = _references[path];
      if (cached != null && cached.$1.isAfter(DateTime.now())) {
        return cached.$2;
      }
      final pending = _networkRequest(
        path,
        method: method,
        data: data,
        query: query,
        responseType: responseType,
        cancelToken: cancelToken,
      );
      _references[path] = (
        DateTime.now().add(const Duration(seconds: 30)),
        pending,
      );
      try {
        return await pending;
      } catch (_) {
        _references.remove(path);
        rethrow;
      }
    }
    return _networkRequest(
      path,
      method: method,
      data: data,
      query: query,
      responseType: responseType,
      cancelToken: cancelToken,
    );
  }

  Future<dynamic> _networkRequest(
    String path, {
    String method = 'GET',
    dynamic data,
    Map<String, dynamic>? query,
    ResponseType? responseType,
    CancelToken? cancelToken,
  }) async {
    try {
      return (await dio.request(
        path,
        data: data,
        queryParameters: query,
        cancelToken: cancelToken,
        options: Options(
          method: method,
          responseType: responseType,
          receiveTimeout: path.endsWith('/billable/execute')
              ? const Duration(seconds: 90)
              : null,
        ),
      )).data;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        try {
          await refreshAccess();
        } catch (_) {
          user = null;
          studentEntryDefaults.clear();
          notifyListeners();
          rethrow;
        }
        return (await dio.request(
          path,
          data: data is FormData ? data.clone() : data,
          queryParameters: query,
          cancelToken: cancelToken,
          options: Options(
            method: method,
            responseType: responseType,
            receiveTimeout: path.endsWith('/billable/execute')
                ? const Duration(seconds: 90)
                : null,
          ),
        )).data;
      }
      rethrow;
    }
  }
}

String errorText(Object error) {
  if (error is DioException) {
    final detail = error.response?.data;
    if (detail is Map && detail['detail'] is String) {
      return detail['detail'];
    }
    if (detail is Map && detail['detail'] is Map) {
      final value = detail['detail'];
      return '${value['message'] ?? 'The action could not be completed.'}${value['reasons'] is List ? '\n${(value['reasons'] as List).map((r) => r['explanation']).join('\n')}' : ''}';
    }
    if (detail is Map && detail['detail'] is List) {
      return (detail['detail'] as List)
          .map(
            (r) =>
                '${r['field'] ?? r['loc'] ?? ''}: ${r['message'] ?? r['msg'] ?? ''}',
          )
          .join('\n');
    }
    if (error.response?.statusCode == 422) {
      return 'Check the required fields and their values.';
    }
    if (error.response == null) {
      return 'The server could not be reached. Check that the API is running.';
    }
  }
  return 'The action could not be completed. Please try again.';
}
