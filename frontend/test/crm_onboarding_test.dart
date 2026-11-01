import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class SaveAdapter implements HttpClientAdapter {
  final writes = <RequestOptions>[];
  bool fail = true;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? s,
    Future<void>? c,
  ) async {
    if (o.path.contains('/onboarding/drafts/')) {
      return ResponseBody.fromString(
        jsonEncode({'draft': null, 'record_version': 1}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    writes.add(o);
    final rejected = fail && (o.data['contacts'] as List).length == 2;
    return ResponseBody.fromString(
      jsonEncode(
        rejected
            ? {
                'detail': {'message': 'Invalid phone', 'contact_index': 1},
              }
            : {'id': 'company-id'},
      ),
      rejected ? 422 : 201,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  for (final editing in [false, true]) {
    testWidgets(
      'combined flow retains drafts and retries atomic onboarding on mobile editing=$editing',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        app.api = SessionController();
        app.api.dio.interceptors.clear();
        final adapter = SaveAdapter();
        app.api.dio.httpClientAdapter = adapter;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (c) => TextButton(
                  onPressed: () => showDialog<bool>(
                    context: c,
                    builder: (_) => app.CRMCompanyOnboarding(
                      initial: editing
                          ? {
                              'id': 'company-id',
                              'name': '',
                              'record_version': 7,
                            }
                          : null,
                      fields: [
                        app.FieldSpec('name', 'Company name', required: true),
                      ],
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(String text) async {
          await t.tap(find.text(text));
          await t.pumpAndSettle();
        }

        await tap('Open');
        await tap('Enter company details');
        await tap('Save changes');
        expect(find.text('Required'), findsOneWidget);
        expect(adapter.writes, isEmpty);
        await t.enterText(find.byType(TextFormField).first, 'Example company');
        await tap('Save changes');
        for (final name in ['First HR', 'Second HR']) {
          await tap('Add HR contact');
          await t.enterText(find.byType(TextFormField).first, name);
          await t.enterText(
            find.byType(TextFormField).at(1),
            'Campus Recruiter',
          );
          while (find.textContaining('Next:').evaluate().isNotEmpty) {
            await t.ensureVisible(find.textContaining('Next:'));
            await tap(t.widget<Text>(find.textContaining('Next:')).data!);
          }
          await t.ensureVisible(find.text('Save changes'));
          await tap('Save changes');
        }
        await tap('Save company & contacts');
        expect(adapter.writes.length, 1);
        expect(adapter.writes.first.path, '/v1/crm/onboarding');
        expect(adapter.writes.first.method, 'POST');
        expect(
          adapter.writes.first.data['company_id'],
          editing ? 'company-id' : null,
        );
        expect((adapter.writes.first.data['contacts'] as List).length, 2);
        expect(find.textContaining('Invalid phone'), findsOneWidget);
        adapter.fail = false;
        await tap('Save company & contacts');
        expect(adapter.writes.length, 2);
        expect(
          adapter.writes.last.data['contacts'][1]['full_name'],
          'Second HR',
        );
        expect(find.byType(app.CRMCompanyOnboarding), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }
}
