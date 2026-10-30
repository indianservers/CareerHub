import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/core/api/platform_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  test(
    'Native CRM links open an external composer, dialer or browser',
    () async {
      for (final url in [
        'tel:+919000000001',
        'mailto:synthetic@example.com',
        'https://example.com',
      ]) {
        await openCrmLink(url);
        expect(calls.last.arguments['url'], url);
        expect(calls.last.arguments['useWebView'], false);
        expect(calls.last.arguments['useSafariVC'], false);
      }
    },
  );
  test('Unsupported links never invoke a native app', () async {
    await expectLater(openCrmLink('javascript:alert(1)'), throwsArgumentError);
    expect(calls, isEmpty);
  });
  test('Missing native handler produces a visible-action error', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => false);
    await expectLater(
      openCrmLink('mailto:synthetic@example.com'),
      throwsStateError,
    );
  });
}
