import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

import 'shared_navigation_test.dart' show signedIn;

class ApplicationsAdapter implements HttpClientAdapter {
  final bool empty;
  final requests = <Map<String, dynamic>>[];
  ApplicationsAdapter(this.empty);
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add({'path': o.path, ...o.queryParameters});
    final value = o.path.endsWith('/catalog')
        ? {'companies': [], 'colleges': []}
        : {
            'items': empty
                ? []
                : [
                    for (var n = 0; n < 3; n++)
                      {
                        'id': 'application-$n',
                        'full_name': 'Synthetic Candidate $n with a long name',
                        'college_name':
                            'Synthetic Engineering College with a long name',
                        'drive_title': 'Synthetic Graduate Recruitment Drive',
                        'company_name': 'Synthetic Technologies',
                        'source': 'external',
                        'stage': [
                          'verification_pending',
                          'shortlisted',
                          'selected',
                        ][n],
                        'record_version': 1,
                      },
                  ],
            'total': empty ? 0 : 3,
            'summary': {
              'total': empty ? 0 : 3,
              'pending': empty ? 0 : 1,
              'shortlisted': empty ? 0 : 1,
              'selected': empty ? 0 : 1,
              'colleges': empty ? 0 : 1,
            },
            'application_stages': empty
                ? {}
                : {'verification_pending': 1, 'shortlisted': 1, 'selected': 1},
            'sources': {'external': empty ? 0 : 3, 'internal': 0},
            'trend': empty
                ? []
                : [
                    {
                      'date': DateTime.now().toIso8601String().substring(0, 10),
                      'count': 3,
                    },
                  ],
            'options': {'drives': [], 'departments': [], 'batches': []},
          };
    return ResponseBody.fromString(
      jsonEncode(value),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  for (final width in [390.0, 900.0, 1280.0, 1672.0]) {
    for (final empty in [true, false]) {
      testWidgets('Application reference at $width, empty=$empty, large text', (
        t,
      ) async {
        t.view.physicalSize = Size(width, 1100);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        signedIn('officer');
        final adapter = ApplicationsAdapter(empty);
        app.api.dio.httpClientAdapter = adapter;
        await t.pumpWidget(
          MaterialApp(
            theme: app.productivityTheme(ThemeData(useMaterial3: true), width),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const Scaffold(body: app.PoolWorkspace(mode: 'applications')),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Drive Applications'), findsOneWidget);
        expect(find.text('Application Funnel'), findsOneWidget);
        if (empty) {
          expect(
            find.text('Ready to start receiving applications?'),
            findsOneWidget,
          );
        } else {
          expect(find.text('3 applications'), findsOneWidget);
        }
        expect(t.takeException(), isNull);
        await t.ensureVisible(find.byType(TextField).first);
        await t.enterText(find.byType(TextField).first, 'Candidate');
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        expect(adapter.requests.any((r) => r['q'] == 'Candidate'), isTrue);
        expect(t.takeException(), isNull);
        if (!empty) {
          await t.ensureVisible(find.text('Table'));
          await t.tap(find.text('Table'));
          await t.pumpAndSettle();
          expect(find.byType(DataTable), findsOneWidget);
          expect(t.takeException(), isNull);
          await t.ensureVisible(find.text('Kanban'));
          await t.tap(find.text('Kanban'));
          await t.pumpAndSettle();
          expect(find.text('Selected (1)'), findsOneWidget);
          expect(t.takeException(), isNull);
        }
      });
    }
  }
}
