import '../../../app/state/app_storage_clone.dart';
import 'account_token_storage_stub.dart'
    if (dart.library.io) 'account_token_storage_io.dart'
    as platform;

abstract interface class AccountTokenStorage {
  Future<Map<String, Object?>?> load();
  Future<void> save(Map<String, Object?> data);
  Future<void> clear();
}

class InMemoryAccountTokenStorage implements AccountTokenStorage {
  Map<String, Object?>? _data;

  @override
  Future<Map<String, Object?>?> load() async {
    final data = _data;
    return data == null ? null : cloneStorageMap(data);
  }

  @override
  Future<void> save(Map<String, Object?> data) async {
    _data = cloneStorageMap(data);
  }

  @override
  Future<void> clear() async {
    _data = null;
  }
}

AccountTokenStorage createDefaultAccountTokenStorage() =>
    platform.createAccountTokenStorage();

String? get runtimeAccountGatewayBaseUrl =>
    platform.runtimeAccountGatewayBaseUrl;
