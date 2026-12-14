import 'debug_demo_persistence_stub.dart'
    if (dart.library.io) 'debug_demo_persistence_io.dart'
    as impl;

Future<bool> loadDebugDemoActive() => impl.loadDebugDemoActive();

Future<void> saveDebugDemoActive(bool active) =>
    impl.saveDebugDemoActive(active);
