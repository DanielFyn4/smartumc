import 'dart:js_interop';

// ignore: depend_on_referenced_packages
import 'package:web/web.dart' as web;

Future<bool> pingHealthUrl(String url) async {
  try {
    final response = await web.window.fetch(url.toJS).toDart;
    return response.ok;
  } catch (_) {
    return false;
  }
}
