import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/core/api/client.dart';

class ExpiredAdapter implements HttpClientAdapter {
  int refreshes = 0;
  String refreshedUserId = 'student';
  int protectedReads = 0;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final refresh = options.path == '/auth/refresh';
    if (refresh) {
      refreshes++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final authenticated = options.headers['Authorization'] == 'Bearer fresh';
    if (authenticated && options.path != '/me' && !refresh) protectedReads++;
    return ResponseBody.fromString(
      jsonEncode(
        refresh
            ? {'access_token': 'fresh'}
            : options.path == '/me'
            ? {
                'id': refreshedUserId,
                'permissions': ['self.read'],
              }
            : {'ok': authenticated},
      ),
      refresh || authenticated ? 200 : 401,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  test(
    'A refresh for another account never retries the old account request',
    () async {
      final client = SessionController();
      client.dio.interceptors.clear();
      final adapter = ExpiredAdapter()..refreshedUserId = 'officer';
      client.dio.httpClientAdapter = adapter;
      client.user = {
        'id': 'student',
        'permissions': ['self.read'],
      };
      await expectLater(
        client.request('/private-student-view'),
        throwsStateError,
      );
      expect(adapter.protectedReads, 0);
      expect(client.user, isNull);
      expect(client.token, isNull);
      expect(client.dio.options.headers.containsKey('Authorization'), isFalse);
    },
  );
  test(
    'Same-account refresh preserves the session and updates permissions',
    () async {
      final client = SessionController();
      client.dio.interceptors.clear();
      final adapter = ExpiredAdapter();
      client.dio.httpClientAdapter = adapter;
      client.user = {'id': 'student', 'permissions': []};
      expect((await client.request('/private-student-view'))['ok'], isTrue);
      expect(client.can('self.read'), isTrue);
      expect(adapter.protectedReads, 1);
    },
  );
  test('Concurrent expired requests share one refresh rotation', () async {
    final client = SessionController();
    client.dio.interceptors.clear();
    final adapter = ExpiredAdapter();
    client.dio.httpClientAdapter = adapter;
    final result = await Future.wait([
      client.request('/first'),
      client.request('/second'),
    ]);
    expect(adapter.refreshes, 1);
    expect(result.every((r) => r['ok'] == true), isTrue);
  });
}
