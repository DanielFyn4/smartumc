import 'dart:io';

File get _markerFile =>
    File('${Directory.systemTemp.path}${Platform.pathSeparator}smartumc_debug_demo.flag');

Future<bool> loadDebugDemoActive() async {
  try {
    return await _markerFile.exists();
  } catch (_) {
    return false;
  }
}

Future<void> saveDebugDemoActive(bool active) async {
  try {
    final file = _markerFile;
    if (active) {
      await file.writeAsString('1', flush: true);
    } else if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {
    // Ignore cache write errors in debug demo mode.
  }
}
