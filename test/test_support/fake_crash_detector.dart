import 'package:novel_writer/app/state/crash_detector.dart';

/// Crash detector test double that never touches the shared app-data marker.
class FakeCrashDetector implements CrashDetector {
  FakeCrashDetector({this.dirtyShutdown = false});

  final bool dirtyShutdown;
  var cleanShutdownMarks = 0;

  @override
  bool wasDirtyShutdown() => dirtyShutdown;

  @override
  void markCleanShutdown() {
    cleanShutdownMarks++;
  }
}
