import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'student_intake_test.dart' show IntakeAdapter;

final masters = {
  'lists': {
    'nationality': ['Indian', 'Canadian'],
    'blood_group': ['A+', 'O+'],
    'mother_tongue': ['Telugu', 'French'],
    'country': ['India', 'United States'],
  },
  'states_by_country': {
    'India': ['Andhra Pradesh', 'Telangana'],
    'United States': ['Texas', 'California'],
  },
};

class MasterAdapter extends IntakeAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (options.path == '/catalog') {
      return ResponseBody.fromString(
        jsonEncode({
          'departments': [],
          'courses': [],
          'batches': [],
          'entry_choices': masters,
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return super.fetch(options, stream, cancel);
  }
}

void main() {
  test(
    'Master choices preserve historical values without altering catalog',
    () {
      final options = app.studentMasterOptions(
        {'entry_choices': masters},
        'nationality',
        {'nationality': 'Legacy nationality'},
      );
      expect(options!['Legacy nationality'], contains('existing value'));
      expect((masters['lists'] as Map)['nationality'], ['Indian', 'Canadian']);
      expect(
        app.studentMasterOptions(
          {'entry_choices': masters},
          'state',
          {'country': 'Unconfigured'},
        ),
        isEmpty,
      );
    },
  );
  testWidgets(
    'Add Student uses shared choices and resets state on country change',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = MasterAdapter();
      app.api.user = {
        'permissions': ['students.read', 'students.write', 'admin.write'],
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.StudentIntakePage())),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Essential fields'));
      await tester.tap(find.text('Essential fields'));
      await tester.pumpAndSettle();
      final nationality = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Nationality',
      );
      await tester.ensureVisible(nationality);
      await tester.tap(nationality);
      await tester.pumpAndSettle();
      expect(find.text('Canadian'), findsOneWidget);
      await tester.tap(find.text('Canadian'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Nationality'), findsNothing);
      final tab = find.widgetWithText(TextButton, 'Contact & Address');
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      final state = find
          .widgetWithText(DropdownButtonFormField<String>, 'State')
          .first;
      await tester.ensureVisible(state);
      await tester.tap(state);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Telangana').last);
      await tester.pumpAndSettle();
      final country = find
          .widgetWithText(DropdownButtonFormField<String>, 'Country *')
          .first;
      await tester.ensureVisible(country);
      await tester.tap(country);
      await tester.pumpAndSettle();
      await tester.tap(find.text('United States').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(state);
      await tester.tap(state);
      await tester.pumpAndSettle();
      expect(find.text('Texas'), findsOneWidget);
      expect(find.text('Telangana'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Profile editor state options follow country and clear old state',
    (tester) async {
      Map? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.Editor(
              title: 'Address',
              fields: const [
                app.FieldSpec(
                  'country',
                  'Country',
                  options: {'India': 'India', 'United States': 'United States'},
                ),
                app.FieldSpec(
                  'state',
                  'State',
                  options: {'Telangana': 'Telangana'},
                  dependsOn: 'country',
                  optionGroups: {
                    'India': {'Telangana': 'Telangana'},
                    'United States': {'Texas': 'Texas'},
                  },
                ),
              ],
              initial: const {'country': 'India', 'state': 'Telangana'},
              save: (values) async {
                saved = values;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Country'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('United States').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'State'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Telangana'), findsNothing);
      await tester.tap(find.text('Texas').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(saved, {'country': 'United States', 'state': 'Texas'});
    },
  );
}
