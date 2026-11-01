import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'connected_outreach_test.dart' show OutreachAdapter;

class AuditSession extends SessionController {
  @override
  Future<void> restore() async {}
}

class DetailAdapter implements HttpClientAdapter {
  final delegate = OutreachAdapter();
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final second = options.path.endsWith('/opportunities/op-2');
    final response = await delegate.fetch(
      second
          ? RequestOptions(
              path: '/v1/outreach/opportunities/op-1',
              method: options.method,
            )
          : options,
      stream,
      cancel,
    );
    if (!second) return response;
    final bytes = await response.stream.fold<List<int>>(
      [],
      (a, b) => a..addAll(b),
    );
    final body = jsonDecode(utf8.decode(bytes));
    body['id'] = 'op-2';
    body['title'] = 'Second synthetic opportunity';
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  testWidgets(
    'Real app routing replaces detail state when the record ID changes',
    (t) async {
      t.view.physicalSize = const Size(1920, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final session = AuditSession()
        ..ready = true
        ..user = {
          'id': 'officer',
          'name': 'Audit Officer',
          'permissions': ['companies.read'],
        };
      session.dio.interceptors.clear();
      session.dio.httpClientAdapter = DetailAdapter();
      await t.pumpWidget(
        ProviderScope(
          overrides: [app.sessionProvider.overrideWithValue(session)],
          child: const app.PlacementApp(),
        ),
      );
      await t.pumpAndSettle();
      final router =
          t.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig
              as GoRouter;
      router.go('/placement/outreach/op-1');
      await t.pumpAndSettle();
      expect(find.text('Synthetic opportunity'), findsOneWidget);
      router.go('/placement/outreach/op-2');
      await t.pumpAndSettle();
      expect(find.text('Second synthetic opportunity'), findsOneWidget);
      expect(find.text('Synthetic opportunity'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
