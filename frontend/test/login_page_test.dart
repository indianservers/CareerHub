import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class LoginAdapter implements HttpClientAdapter {
  Map<String, dynamic>? submitted;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (options.path == '/auth/login') {
      submitted = Map<String, dynamic>.from(options.data);
    }
    final data = options.path == '/auth/login'
        ? {'access_token': 'test-token'}
        : {'id': 'test-user', 'permissions': <String>[]};
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

void main() {
  for (final size in [const Size(390, 720), const Size(500, 396)]) {
    testWidgets('Compact login keeps sign-in visible at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = LoginAdapter();
      await tester.pumpWidget(const MaterialApp(home: app.LoginPage()));
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(FilledButton, 'Sign in to CampusHub');
      expect(tester.getRect(submit).bottom, lessThanOrEqualTo(size.height));
      expect(
        tester.getRect(find.byKey(const ValueKey('login-email'))).top,
        lessThan(180),
      );
      expect(find.text('Institution workspace'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'Phone login respects system bars and remains usable with keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 44, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 24);
      addTearDown(tester.view.reset);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      final adapter = LoginAdapter();
      app.api.dio.httpClientAdapter = adapter;
      await tester.pumpWidget(const MaterialApp(home: app.LoginPage()));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(SingleChildScrollView)).top,
        greaterThanOrEqualTo(44),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('login-email')),
        'qa@college.test',
      );
      await tester.enterText(
        find.byKey(const ValueKey('login-password')),
        'SyntheticPass123!',
      );
      final signIn = find.widgetWithText(FilledButton, 'Sign in to CampusHub');
      await tester.ensureVisible(signIn);
      await tester.pumpAndSettle();
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(adapter.submitted?['email'], 'qa@college.test');
      expect(tester.takeException(), isNull);
    },
  );
  setUpAll(() async {
    if (Platform.environment['LOGIN_PREVIEW_PATH'] != null &&
        Platform.isWindows) {
      final fonts = FontLoader('Segoe UI');
      for (final name in ['segoeui.ttf', 'segoeuib.ttf']) {
        fonts.addFont(
          Future.value(
            ByteData.sublistView(
              await File('C:/Windows/Fonts/$name').readAsBytes(),
            ),
          ),
        );
      }
      await fonts.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                'C:/tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytes(),
            ),
          ),
        );
      await icons.load();
    }
  });
  for (final width in [320.0, 390.0, 849.0, 1280.0, 1586.0]) {
    testWidgets('Reference login fits $width', (tester) async {
      tester.view.physicalSize = Size(width, 992);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = LoginAdapter();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Segoe UI'),
          home: RepaintBoundary(
            key: const ValueKey('login-proof'),
            child: const app.LoginPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (width >= 1100) {
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/images/login-reference.png'),
            tester.element(find.byType(app.LoginPage)),
          ),
        );
        await tester.pumpAndSettle();
      }
      expect(find.text('Welcome back'), findsOneWidget);
      expect(
        find.byType(app.LoginReferenceArtwork),
        width >= 1100 ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
      if ((width == 1586 || width == 390) &&
          Platform.environment['LOGIN_PREVIEW_PATH'] != null) {
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('login-proof')),
          );
          final snapshot = await boundary.toImage();
          final bytes = await snapshot.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final path = Platform.environment['LOGIN_PREVIEW_PATH']!;
          await File(
            width == 390 ? path.replaceAll('.png', '-mobile.png') : path,
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
    });
  }
  testWidgets('Login controls preserve visibility and remember choice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(849, 992);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final adapter = LoginAdapter();
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    await tester.pumpWidget(MaterialApp(home: const app.LoginPage()));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('login-email')),
      'qa@college.test',
    );
    await tester.enterText(
      find.byKey(const ValueKey('login-password')),
      'SyntheticPass123!',
    );
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide password'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in to CampusHub'));
    await tester.pumpAndSettle();
    expect(adapter.submitted?['remember'], false);
    expect(app.api.user?['id'], 'test-user');
    expect(tester.takeException(), isNull);
  });
}
