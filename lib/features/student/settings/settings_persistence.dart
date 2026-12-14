import 'settings_persistence_stub.dart'
    if (dart.library.io) 'settings_persistence_io.dart'
    as impl;

Future<Map<String, dynamic>?> loadSettingsMap() => impl.loadSettingsMap();

Future<void> saveSettingsMap(Map<String, dynamic> data) =>
    impl.saveSettingsMap(data);
