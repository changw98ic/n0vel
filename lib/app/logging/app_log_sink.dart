import 'app_log_sink_stub.dart'
    if (dart.library.ui) 'app_log_sink_flutter.dart'
    as sink;

void writeAppLogMessage(String message) => sink.writeDebugLog(message);
