import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class CalendarAdapter implements HttpClientAdapter {
  final String view;
  final calls = <RequestOptions>[];
  CalendarAdapter({this.view = 'day'});
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    final uri = Uri.parse(options.path);
    final dynamic data = switch (uri.path) {
      '/v1/operations/calendar-workspace/catalog' => {
        'companies': [
          {'id': 'company', 'name': 'Example company'},
        ],
        'resources': [
          {'id': 'room', 'name': 'Interview room'},
        ],
        'users': [],
      },
      '/v1/operations/calendar-workspace/state' => {
        'preference': {
          'record_version': 1,
          'data': {
            'date': '2030-01-07T00:00:00Z',
            'view': view,
            'timezone': 'UTC',
            'work_start': 9,
            'work_end': 18,
            'work_days': [1, 2, 3, 4, 5],
            'filters': {},
          },
        },
        'views': [],
        'blocks': [],
      },
      '/v1/operations/calendar' => {
        'items': [
          {
            'id': uri.queryParameters['page'] == '2' ? 'second' : 'first',
            'title': uri.queryParameters['page'] == '2'
                ? 'Second-page interview'
                : 'Overnight interview',
            'starts_at': '2030-01-06T23:30:00Z',
            'ends_at': '2030-01-07T10:00:00Z',
            'event_type': 'technical_interview',
            'status': 'scheduled',
            'resource_ids': ['room'],
            'planning': {},
          },
        ],
        'total': 2,
        'truncated': uri.queryParameters['page'] != '2',
      },
      '/v1/operations/calendar-workspace/preferences' => {'record_version': 2},
      '/v1/operations/drives' => {'items': [], 'total': 0},
      _ => {},
    };
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

Map<String, dynamic> event(String id, String starts, String ends) => {
  'id': id,
  'starts_at': starts,
  'ends_at': ends,
};

void main() {
  test('recruiter booking links use the app hash route on static hosting', () {
    final link = Uri.parse(
      app.calendarBookingUrl(
        Uri.parse('http://localhost:5188/#/calendar'),
        '/public/calendar/test-token',
      ),
    );
    expect(link.path, '/');
    expect(link.fragment, '/public/calendar/test-token');
    expect(link.host, 'localhost');
  });
  test('IANA display zones honor daylight saving and reject nonexistent local times', () {
    final summer = DateTime.parse('2030-07-07T12:00:00Z');
    final winter = DateTime.parse('2030-01-07T12:00:00Z');
    expect(app.calendarWall(summer, 'America/New_York').hour, 8);
    expect(app.calendarWall(winter, 'America/New_York').hour, 7);
    expect(
      app.calendarInstant(
        app.calendarWall(summer, 'America/New_York'),
        'America/New_York',
      ),
      summer,
    );
    expect(
      app.calendarValidWall(
        DateTime.utc(2030, 3, 10, 2, 30),
        'America/New_York',
      ),
      isFalse,
    );
  });
  test(
    'timezone conversion handles India midnight without device timezone',
    () {
      final instant = DateTime.parse('2030-01-06T20:00:00Z');
      final wall = app.calendarWall(instant, 'Asia/Kolkata');
      expect(wall.day, 7);
      expect(wall.hour, 1);
      expect(wall.minute, 30);
      expect(app.calendarInstant(wall, 'Asia/Kolkata'), instant);
    },
  );
  test(
    'half-open overlap includes overnight and excludes touching endpoints',
    () {
      final start = DateTime.parse('2030-01-06T23:30:00Z');
      final end = DateTime.parse('2030-01-07T01:30:00Z');
      expect(
        app.calendarOverlaps(
          start,
          end,
          DateTime.utc(2030, 1, 7),
          DateTime.utc(2030, 1, 8),
        ),
        isTrue,
      );
      expect(
        app.calendarOverlaps(
          start,
          end,
          end,
          end.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
    },
  );
  test('overlap layout reuses columns across transitive clusters', () {
    final rows = app.calendarColumns([
      event('a', '2030-01-07T09:00:00Z', '2030-01-07T10:00:00Z'),
      event('b', '2030-01-07T09:30:00Z', '2030-01-07T10:30:00Z'),
      event('c', '2030-01-07T10:00:00Z', '2030-01-07T11:00:00Z'),
      event('d', '2030-01-07T12:00:00Z', '2030-01-07T13:00:00Z'),
    ]);
    expect(rows.take(3).map((e) => e.columns), everyElement(2));
    expect(rows[0].column, rows[2].column);
    expect(rows.last.columns, 1);
  });
  test('ICS values escape punctuation and use UTC stamps', () {
    expect(
      app.calendarIcsEscape('HR, panel; discussion'),
      'HR\\, panel\\; discussion',
    );
    expect(
      app.calendarIcsStamp('2030-01-07T14:30:00+05:30'),
      '20300107T090000Z',
    );
  });
  Future<CalendarAdapter> mount(
    WidgetTester tester,
    Size size, {
    String view = 'day',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final adapter = CalendarAdapter(view: view);
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.user = {
      'id': 'officer',
      'permissions': ['companies.read', 'companies.write'],
    };
    app.api.dio.httpClientAdapter = adapter;
    app.api.dio.transformer = SyncTransformer();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.RecruitmentCalendar())),
    );
    await tester.pumpAndSettle();
    return adapter;
  }

  testWidgets('mobile retains selected day and reads every page', (
    tester,
  ) async {
    final adapter = await mount(tester, const Size(390, 844));
    final requests = adapter.calls
        .where((o) => Uri.parse(o.path).path == '/v1/operations/calendar')
        .toList();
    expect(requests.length, 2);
    final params = Uri.parse(requests.first.path).queryParameters;
    expect(
      DateTime.parse(params['date_to']!)
          .difference(DateTime.parse(params['date_from']!)),
      const Duration(days: 1),
    );
    expect(find.text('Overnight interview'), findsOneWidget);
    expect(find.text('Second-page interview'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('hourly week and resource lanes render without overflow', (
    tester,
  ) async {
    await mount(tester, const Size(1440, 1000), view: 'week');
    expect(find.text('09:00'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Resources'));
    await tester.pumpAndSettle();
    expect(find.text('Interview room'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('event editor offers date-time controls instead of ISO fields', (
    tester,
  ) async {
    await mount(tester, const Size(1000, 900));
    await tester.tap(find.text('Create activity'));
    await tester.pumpAndSettle();
    expect(find.text('Schedule recruitment activity'), findsOneWidget);
    expect(find.textContaining('Starts:'), findsOneWidget);
    expect(find.textContaining('Ends:'), findsOneWidget);
    expect(find.text('Starts (ISO date/time with timezone)'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
