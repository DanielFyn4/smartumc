import 'dart:convert';
import 'dart:io';

File get _settingsFile => File(
  '${Directory.systemTemp.path}${Platform.pathSeparator}smartumc_settings.json',
);

Future<Map<String, dynamic>?> loadSettingsMap() async {
  try {
    final file = _settingsFile;
    if (!await file.exists()) return null;
    final decoded = jsonDecode(await file.readAsString());
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

Future<void> saveSettingsMap(Map<String, dynamic> data) async {
  try {
    await _settingsFile.writeAsString(jsonEncode(data), flush: true);
  } catch (_) {
    // Ignore local preference write failures.
  }
}
