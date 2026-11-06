import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/core/api/client.dart';
import 'package:placement_officer/main.dart';

class PendingSession extends SessionController {
  final requests = <Completer<dynamic>>[];
  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    dynamic data,
    Map<String, dynamic>? query,
    ResponseType? responseType,
    CancelToken? cancelToken,
  }) {
    final request = Completer<dynamic>();
    requests.add(request);
    return request.future;
  }

  void complete(int index, String value, {int status = 200}) {
    if (status != 200) {
      requests[index].completeError(StateError(value));
    } else {
      requests[index].complete({'label': value});
    }
  }
}

void main() {
  late PendingSession adapter;
  setUp(() {
    adapter = PendingSession();
    api = adapter;
  });

  Widget page({String path = '/test'}) => MaterialApp(
    home: Scaffold(
      body: Remote(
        path: path,
        builder: (data, reload) => ListView(
          children: [
            Text(data['label']),
            const TextField(),
            TextButton(onPressed: reload, child: const Text('Refresh')),
          ],
        ),
      ),
    ),
  );

  testWidgets('Refresh preserves content and input, then updates in place', (
    tester,
  ) async {
    await tester.pumpWidget(page());
    await tester.pump();
    expect(find.byType(ContentSkeleton), findsOneWidget);
    adapter.complete(0, 'Original');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Unsaved input');
    await tester.tap(find.text('Refresh'));
    await tester.pump();
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('Unsaved input'), findsOneWidget);
    expect(find.byType(ContentSkeleton), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    adapter.complete(1, 'Updated');
    await tester.pumpAndSettle();
    expect(find.text('Updated'), findsOneWidget);
    expect(find.text('Unsaved input'), findsOneWidget);
  });

  testWidgets('Failed refresh keeps content visible and supports retry', (
    tester,
  ) async {
    await tester.pumpWidget(page());
    await tester.pump();
    adapter.complete(0, 'Original');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh'));
    await tester.pump();
    adapter.complete(1, 'Unavailable', status: 500);
    await tester.pumpAndSettle();
    expect(find.text('Original'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    adapter.complete(2, 'Recovered');
    await tester.pumpAndSettle();
    expect(find.text('Recovered'), findsOneWidget);
  });

  testWidgets('New resource hides old data and ignores late responses', (
    tester,
  ) async {
    await tester.pumpWidget(page());
    await tester.pump();
    adapter.complete(0, 'Original');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh'));
    await tester.pump();
    await tester.pumpWidget(page(path: '/other'));
    await tester.pump();
    expect(find.text('Original'), findsNothing);
    adapter.complete(2, 'Other resource');
    await tester.pumpAndSettle();
    adapter.complete(1, 'Late stale response');
    await tester.pumpAndSettle();
    expect(find.text('Other resource'), findsOneWidget);
    expect(find.text('Late stale response'), findsNothing);
  });
}
