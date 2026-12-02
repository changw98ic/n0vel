import 'dart:convert';
import 'dart:io';

import '../../../app/state/settings_json_cipher.dart';
import '../../../app/state/settings_key_manager.dart';
import '../../../app/state/storage_lock.dart';
import 'account_token_storage.dart';

String? get runtimeAccountGatewayBaseUrl =>
    Platform.environment['NOVEL_ACCOUNT_GATEWAY_URL'];

AccountTokenStorage createAccountTokenStorage() => FileAccountTokenStorage();

class FileAccountTokenStorage implements AccountTokenStorage {
  FileAccountTokenStorage({File? file}) : this._(file ?? _defaultFile());

  FileAccountTokenStorage._(this._file)
    : _keyFile = File.fromUri(
        _file.absolute.uri.resolve('.account_session.key'),
      );

  final File _file;
  final File _keyFile;

  late final SettingsJsonCipher _cipher = SettingsJsonCipher(
    keyFile: _keyFile,
    keyManager: SettingsKeyManager(keyFilePath: _keyFile.path),
  );

  @override
  Future<Map<String, Object?>?> load() => StorageLock().synchronized(
    _file.absolute.path,
    () async {
      if (!await _file.exists()) return null;
      final json = jsonDecode(await _file.readAsString());
      final cipher = _cipher;
      if (json is! Map<String, Object?> || !cipher.isEncryptedEnvelope(json)) {
        throw const SettingsJsonCipherException('账号凭证文件必须使用加密格式。');
      }
      return cipher.decryptEnvelope(json);
    },
  );

  @override
  Future<void> save(Map<String, Object?> data) =>
      StorageLock().synchronized(_file.absolute.path, () async {
        await _file.parent.create(recursive: true);
        final envelope = await _cipher.encryptMap(data);
        final temporary = File('${_file.path}.tmp');
        try {
          await temporary.writeAsString(jsonEncode(envelope), flush: true);
          await temporary.rename(_file.path);
        } finally {
          if (await temporary.exists()) await temporary.delete();
        }
      });

  @override
  Future<void> clear() =>
      StorageLock().synchronized(_file.absolute.path, () async {
        if (await _file.exists()) await _file.delete();
      });

  static File _defaultFile() {
    const filename = 'account_session.enc.json';
    final env = Platform.environment;
    if (Platform.isWindows) {
      final local = env['LOCALAPPDATA'];
      if (local != null && local.isNotEmpty) {
        return File('$local\\NovelWriter\\$filename');
      }
      final profile = env['USERPROFILE'];
      if (profile != null && profile.isNotEmpty) {
        return File('$profile\\AppData\\Local\\NovelWriter\\$filename');
      }
    } else {
      final home = env['HOME'];
      if (home != null && home.isNotEmpty) {
        final folder = Platform.isMacOS
            ? 'Library/Application Support/NovelWriter'
            : '.novel_writer';
        return File('$home/$folder/$filename');
      }
    }
    return File(filename);
  }
}
