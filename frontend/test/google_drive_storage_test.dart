import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class DriveAdapter implements HttpClientAdapter {
  bool configured = false;
  bool connected = false;
  bool existed = false;
  final calls = <RequestOptions>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    if (options.path.endsWith('/disconnect')) {
      connected = false;
    }
    return ResponseBody.fromString(
      jsonEncode({
        'configured': configured,
        'connected': connected,
        'provider': existed ? 'google_drive' : 'local',
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late DriveAdapter adapter;
  setUp(() {
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    adapter = DriveAdapter();
    app.api.dio.httpClientAdapter = adapter;
  });
  Future<void> render(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: app.GoogleDriveStoragePanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'connection stays disabled until server configuration is present',
    (tester) async {
      await render(tester);
      expect(find.textContaining('Server setup required'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Connect Google Drive'),
      );
      expect(button.onPressed, isNull);
      expect(find.text('Finish connection'), findsNothing);
    },
  );

  testWidgets(
    'disconnect refreshes the storage state and explains reconnection',
    (tester) async {
      adapter.configured = true;
      adapter.connected = true;
      adapter.existed = true;
      await render(tester);
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      expect(
        adapter.calls
            .where((call) => call.path.endsWith('/disconnect'))
            .single
            .method,
        'POST',
      );
      expect(
        find.textContaining('Google Drive is disconnected'),
        findsOneWidget,
      );
      expect(find.text('Disconnect'), findsNothing);
    },
  );
}
