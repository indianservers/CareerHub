import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class StorageAdapter implements HttpClientAdapter {
  bool configured = false;
  bool connected = false;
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
    final dynamic result = options.path.endsWith('/files')
        ? []
        : {
            'providers': [
              for (final p in ['google_drive', 'onedrive', 'box', 'dropbox'])
                {
                  'id': p,
                  'name': {
                    'google_drive': 'Google Drive',
                    'onedrive': 'OneDrive',
                    'box': 'Box',
                    'dropbox': 'Dropbox',
                  }[p],
                  'configured': configured,
                },
            ],
            'connections': connected
                ? [
                    {
                      'id': 'disposable-connection',
                      'provider': 'google_drive',
                      'label': 'Disposable college account',
                      'root_id': 'college-root',
                      'root_name': 'College attachments',
                      'state': 'connected',
                      'last_error': null,
                    },
                  ]
                : [],
            'default': {
              'module': '*',
              'provider': 'google_drive',
              'folder_name': null,
            },
            'overrides': [],
            'modules': ['documents', 'offers'],
          };
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late StorageAdapter adapter;
  setUp(() {
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    adapter = StorageAdapter();
    app.api.dio.httpClientAdapter = adapter;
  });
  Future<void> render(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: app.FilesStoragePanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'all provider cards explain setup and keep unconfigured connections disabled',
    (tester) async {
      await render(tester);
      for (final name in ['Google Drive', 'OneDrive', 'Box', 'Dropbox']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(
        find.text('Server OAuth application setup required'),
        findsNWidgets(4),
      );
      final buttons = tester.widgetList<FilledButton>(
        find.widgetWithText(FilledButton, 'Connect / reconnect'),
      );
      expect(buttons.length, 4);
      expect(buttons.every((b) => b.onPressed == null), isTrue);
      expect(find.textContaining('Only this college'), findsOneWidget);
      expect(find.text('Finish connection'), findsNothing);
    },
  );
  testWidgets(
    'disconnect targets one account and refreshes connection status',
    (tester) async {
      adapter.configured = true;
      adapter.connected = true;
      await render(tester);
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      expect(
        adapter.calls.where((c) => c.path.endsWith('/disconnect')).single.path,
        '/v1/storage/connections/disposable-connection/disconnect',
      );
      expect(find.text('Disconnect'), findsNothing);
    },
  );
}
