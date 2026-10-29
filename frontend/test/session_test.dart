import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/core/api/client.dart';

class ExpiredAdapter implements HttpClientAdapter {
  int refreshes = 0;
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
    return ResponseBody.fromString(
      jsonEncode(refresh ? {'access_token': 'fresh'} : {'ok': authenticated}),
      refresh || authenticated ? 200 : 401,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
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
