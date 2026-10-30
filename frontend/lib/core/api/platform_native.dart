import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_picker/file_picker.dart';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

void configurePlatform(Dio dio) {
  const storage = FlutterSecureStorage();
  String? sessionCookie;
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        final cookie =
            sessionCookie ?? await storage.read(key: 'placement_refresh');
        if (cookie != null) {
          options.headers['Cookie'] =
              'placement_refresh=$cookie; placement_remember=${sessionCookie == null ? '1' : '0'}';
        }
        handler.next(options);
      },
      onResponse: (response, handler) async {
        for (final cookie in response.headers['set-cookie'] ?? <String>[]) {
          if (cookie.startsWith('placement_refresh=')) {
            final value = cookie
                .split(';')
                .first
                .substring('placement_refresh='.length);
            if (value.isEmpty || value == '""') {
              sessionCookie = null;
              await storage.delete(key: 'placement_refresh');
            } else if (!cookie.toLowerCase().contains('max-age=')) {
              sessionCookie = value;
              await storage.delete(key: 'placement_refresh');
            } else {
              sessionCookie = null;
              await storage.write(key: 'placement_refresh', value: value);
            }
          }
        }
        handler.next(response);
      },
    ),
  );
}

Future<void> saveDownload(List<int> bytes, String name) async {
  await FilePicker.saveFile(fileName: name, bytes: Uint8List.fromList(bytes));
}

Future<void> openCrmLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !['https', 'http', 'tel', 'mailto'].contains(uri.scheme)) {
    throw ArgumentError('Unsupported contact link');
  }
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    throw StateError('No application is available to open this link.');
  }
}
