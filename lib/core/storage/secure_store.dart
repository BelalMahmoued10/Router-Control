import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Router passwords live only here (Android Keystore-backed), never in SQLite.
class SecureStore {
  const SecureStore();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static String _key(int profileId) => 'router_pwd_$profileId';

  Future<void> savePassword(int profileId, String password) =>
      _storage.write(key: _key(profileId), value: password);

  Future<String?> readPassword(int profileId) => _storage.read(key: _key(profileId));

  Future<void> deletePassword(int profileId) => _storage.delete(key: _key(profileId));
}
