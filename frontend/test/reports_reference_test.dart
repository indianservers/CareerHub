import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

import 'shared_navigation_test.dart' show signedIn;
import 'lifecycle_test.dart' show LifecycleAdapter;

class ReportAdapter implements HttpClientAdapter {
  final requests = <String>[];
  final delegate = LifecycleAdapter(true);
  @override
  void close({bool force = false}) => delegate.close(force: force);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final path = options.path.split('?').first;
    requests.add(options.path);
    dynamic value;
    final now = DateTime.now();
    final name =
        'SYNTHETIC Engineering and Technology Corporation with a long name';
    final rows = [
      {
        'id': 'one',
        'group': name,
        'industry': 'Information Technology',
        'company_id': 'company',
        'applicants': 1200,
        'placed_students': 600,
        'placement_rate': 50,
        'average_package': 840000,
        'currency': 'INR',
        'drive_date': now.toIso8601String(),
        'status': 'Completed',
      },
    ];
    if (path == '/v1/lifecycle/report-insights') {
      value = {
        'metrics': {
          'total_applicants': 1200,
          'placed_students': 600,
          'placement_rate': 50,
          'offers_released': 650,
          'in_progress': 400,
          'not_placed': 200,
        },
        'packages': [
          {
            'currency': 'INR',
            'average_package': '840000',
            'highest_package': '2600000',
          },
        ],
        'trend': [
          {
            'month': '${now.year}-${now.month.toString().padLeft(2, '0')}',
            'placed': 600,
            'applicants': 1200,
            'average_package': '840000',
          },
        ],
        'quick': {
          'top_company': {'company': name, 'placement_rate': 50},
          'highest_package': {
            'company': name,
            'package': '2600000',
            'currency': 'INR',
          },
          'most_offers': {'company': name, 'count': 650},
        },
      };
    }
    if (path == '/v1/lifecycle/reports/company') {
      value = {'items': rows, 'total': 1, 'columns': rows.first.keys.toList()};
    }
    if (path == '/v1/grids/report_company/query') {
      value = {
        'items': rows,
        'total': 1,
        'population_total': 1,
        'columns': [
          for (final entry in rows.first.entries)
            {
              'field': entry.key,
              'type': entry.value is num ? 'number' : 'text',
              'group': 'Report',
              'editable': false,
            },
        ],
        'groups': [],
        'title': 'Company-wise recruitment',
        'workflow': '',
        'export_allowed': true,
      };
    }
    if (path == '/v1/grids/report_company/views') {
      value = {'items': []};
    }
    if (value == null) return delegate.fetch(options, stream, cancel);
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
    testWidgets(
      'Reference reports with populated insights at $width and 150% text',
      (t) async {
        t.view.physicalSize = Size(width, 1200);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        signedIn('officer');
        final adapter = ReportAdapter();
        app.api.dio.httpClientAdapter = adapter;
        app.gridSessionViews.clear();
        await t.pumpWidget(
          MaterialApp(
            theme: app.productivityTheme(ThemeData(useMaterial3: true), width),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const Scaffold(body: app.OperationalReportsPage()),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Placement Reports'), findsOneWidget);
        expect(find.text('Report Insights'), findsOneWidget);
        expect(find.text('Offers Released'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.ensureVisible(find.text('Analytics'));
        await t.tap(find.text('Analytics'));
        await t.pumpAndSettle();
        expect(find.text('Summary of the current report page'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.ensureVisible(find.text('Table View'));
        await t.tap(find.text('Table View'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      },
    );
  }
}
