import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/browser.dart';
import 'package:web/web.dart' as web;

void configurePlatform(Dio dio) {
  dio.httpClientAdapter = BrowserHttpClientAdapter(withCredentials: true);
}

Future<void> saveDownload(List<int> bytes, String name) async {
  final blob = web.Blob([Uint8List.fromList(bytes).toJS].toJS);
  final url = web.URL.createObjectURL(blob);
  (web.HTMLAnchorElement()
        ..href = url
        ..download = name)
      .click();
  web.URL.revokeObjectURL(url);
}

Future<void> openCrmLink(String url) async {
  if (!['https', 'http', 'tel', 'mailto'].contains(Uri.parse(url).scheme)) {
    return;
  }
  (web.HTMLAnchorElement()
        ..href = url
        ..target = '_blank'
        ..rel = 'noopener noreferrer')
      .click();
}
