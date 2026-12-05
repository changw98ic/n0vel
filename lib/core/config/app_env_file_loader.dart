import 'app_env_file_loader_stub.dart'
    if (dart.library.io) 'app_env_file_loader_io.dart'
    as loader;

Future<String?> loadAppEnvFile(String fileName) =>
    loader.loadAppEnvFile(fileName);

String? loadAppEnvFileSync(String fileName) =>
    loader.loadAppEnvFileSync(fileName);
