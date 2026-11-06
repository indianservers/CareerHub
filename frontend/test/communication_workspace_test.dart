import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class ChatAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final messages = <Map<String, dynamic>>[];
  bool broadcast = false;
  bool fail = false;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(o);
    dynamic result = {};
    if (fail) {
      return ResponseBody.fromString(
        '{"detail":"Conversation unavailable"}',
        404,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    if (o.path == '/auth/messaging/conversations' && o.method == 'POST') {
      result = {'id': 'thread-1'};
    } else if (o.path == '/auth/messaging/conversations') {
      result = {
        'items': [
          {
            'id': 'thread-1',
            'title': 'Infosys campus drive',
            'kind': broadcast ? 'broadcast' : 'student',
            'unread': 2,
            'preview': 'Please bring two resumes',
            'member_count': 2,
          },
        ],
      };
    } else if (o.path.endsWith('/messages')) {
      final body = o.data as Map;
      messages.add({
        'id': 'message-${messages.length}',
        'sender_id': 'tpo-1',
        'sender_name': 'Placement Officer',
        'body': body['body'],
        'status': body['scheduled_at'] == null ? 'available' : 'scheduled',
        'created_at': '2026-11-06T10:00:00Z',
        'published_at': '2026-11-06T10:00:00Z',
        'scheduled_at': body['scheduled_at'],
        'read_count': 0,
        'attachments': [],
      });
      result = {'id': 'saved', 'status': 'available'};
    } else if (o.path == '/auth/messaging/conversations/thread-1') {
      result = {
        'id': 'thread-1',
        'title': 'Infosys campus drive',
        'kind': broadcast ? 'broadcast' : 'student',
        'can_send': !broadcast || app.api.can('companies.write'),
        'contact': null,
        'members': [
          {'id': 'tpo-1', 'name': 'Placement Officer'},
          {'id': 'student-1', 'name': 'Ananya Rao'},
        ],
        'messages': messages,
        'next_before': null,
      };
    } else if (o.path.endsWith('/directory')) {
      result = {
        'users': [
          {'id': 'student-1', 'name': 'Ananya Rao', 'kind': 'student'},
          {'id': 'tpo-2', 'name': 'Placement colleague', 'kind': 'tpo'},
        ],
        'contacts': [],
      };
    }
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

Future<ChatAdapter> open(
  WidgetTester tester, {
  Size size = const Size(1600, 1000),
  bool student = false,
  bool broadcast = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  app.api = SessionController();
  app.api.dio.interceptors.clear();
  app.api.user = {
    'id': student ? 'student-1' : 'tpo-1',
    'permissions': student
        ? ['self.read', 'self.write']
        : ['companies.read', 'companies.write'],
  };
  final adapter = ChatAdapter()..broadcast = broadcast;
  app.api.dio.httpClientAdapter = adapter;
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: app.CommunicationWorkspace())),
  );
  await tester.pumpAndSettle();
  return adapter;
}

Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  testWidgets('reminder studio reviews and queues a future UTC schedule', (
    tester,
  ) async {
    final adapter = await open(tester);
    await tester.tap(find.text('Infosys campus drive'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Message'),
      'Interview reminder for the placement team',
    );
    final schedule = find.widgetWithText(OutlinedButton, 'Schedule reminder');
    await tester.ensureVisible(schedule);
    await tester.tap(schedule);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final review = find.widgetWithText(FilledButton, 'Review & Send');
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Review scheduled reminder'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Schedule reminder'));
    await tester.pumpAndSettle();
    final request = adapter.requests.firstWhere(
      (r) => r.path.endsWith('/messages'),
    );
    expect(request.data['scheduled_at'], endsWith('Z'));
    expect(
      DateTime.parse(request.data['scheduled_at']).isAfter(DateTime.now()),
      isTrue,
    );
    expect(adapter.messages.single['status'], 'scheduled');
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets(
    'desktop chat persists text and marks only loaded messages read',
    (tester) async {
      final adapter = await open(tester);
      expect(find.text('Reminder studio'), findsOneWidget);
      await tester.tap(find.text('Infosys campus drive'));
      await tester.pumpAndSettle();
      final composer = find.widgetWithText(TextField, 'Type a message…');
      await tester.enterText(
        composer,
        'Please confirm your interview attendance',
      );
      await tester.tap(find.byTooltip('Send portal message'));
      await tester.pumpAndSettle();
      expect(
        adapter.messages.single['body'],
        'Please confirm your interview attendance',
      );
      expect(
        adapter.requests.any(
          (r) =>
              r.path.endsWith('/read') && r.data['message_id'] == 'message-0',
        ),
        isTrue,
      );
      expect(
        find.text('Please confirm your interview attendance'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await close(tester);
    },
  );

  testWidgets('mobile inbox, conversation and studio fit without overflow', (
    tester,
  ) async {
    await open(tester, size: const Size(390, 844));
    await tester.tap(find.text('Infosys campus drive'));
    await tester.pumpAndSettle();
    expect(find.text('Type a message…'), findsOneWidget);
    await tester.tap(find.text('Studio'));
    await tester.pumpAndSettle();
    expect(find.text('Reminder studio'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('students cannot reply to portal broadcasts', (tester) async {
    await open(tester, student: true, broadcast: true);
    await tester.tap(find.text('Broadcasts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Infosys campus drive'));
    await tester.pumpAndSettle();
    expect(
      find.text('Broadcast updates are posted by the placement team.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Send portal message'), findsNothing);
    expect(find.text('WhatsApp / email broadcast'), findsNothing);
    await close(tester);
  });

  testWidgets(
    'conversation picker searches people and creates real membership',
    (tester) async {
      final adapter = await open(tester);
      await tester.tap(find.text('New conversation'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Conversation title'),
        'Interview coordination',
      );
      await tester.tap(find.text('Ananya Rao'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Create conversation'),
      );
      await tester.pumpAndSettle();
      final request = adapter.requests.firstWhere(
        (r) => r.path == '/auth/messaging/conversations' && r.method == 'POST',
      );
      expect(request.data['user_ids'], ['student-1']);
      expect(request.data['title'], 'Interview coordination');
      await close(tester);
    },
  );
}
