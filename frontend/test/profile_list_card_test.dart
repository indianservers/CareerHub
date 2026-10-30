import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

void main() {
  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'profile cards wrap names and tags at $width without losing actions',
      (t) async {
        t.view.physicalSize = Size(width, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        var opened = 0, linked = 0;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 1000),
                  textScaler: const TextScaler.linear(1.5),
                ),
                child: SingleChildScrollView(
                  child: app.ProfileListCard(
                    title: 'Synthetic professional with a deliberately long profile name',
                    location: 'Hyderabad, Telangana',
                    subtitle: 'Talent Acquisition Lead · Synthetic robotics and infrastructure company',
                    avatar: const CircleAvatar(child: Text('SP')),
                    selection: Checkbox(value: false, onChanged: (_) {}),
                    onTap: () => opened++,
                    tags: [
                      app.ProfileTag('Open profile', onTap: () => opened++),
                      app.ProfileTag('LinkedIn', onTap: () => linked++),
                      const app.ProfileTag('Humanoid robotics'),
                      const app.ProfileTag('Campus recruitment'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.tap(find.text('LinkedIn'));
        await t.pumpAndSettle();
        expect(linked, 1);
        expect(opened, 0);
        await t.tap(find.text('Open profile'));
        await t.pumpAndSettle();
        expect(opened, 1);
      },
    );
  }
}
