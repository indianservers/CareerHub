import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_picker/file_picker.dart';

import 'dart:typed_data';

void configurePlatform(Dio dio) {
  const storage = FlutterSecureStorage();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        final cookie = await storage.read(key: 'placement_refresh');
        if (cookie != null) {
          options.headers['Cookie'] = 'placement_refresh=$cookie';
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
              await storage.delete(key: 'placement_refresh');
            } else {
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
