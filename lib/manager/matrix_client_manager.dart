import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite/sqflite.dart' as sqlite;
import 'package:flutter_vodozemac/flutter_vodozemac.dart' as vod;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';

class MatrixClientManager {
  static final MatrixClientManager _instance = MatrixClientManager._internal();
  factory MatrixClientManager() => _instance;
  MatrixClientManager._internal();

  Client? _client;
  final _storage = const FlutterSecureStorage();

  Future<void> init() async {
    await client;
  }

  Future<Client> get client async {
    if (_client != null) return _client!;

    await vod.init();

    final directory = await getApplicationSupportDirectory();
    final dbPath = '${directory.path}/matrix_db.sqlite';
    final database = await sqlite.openDatabase(dbPath);

    final matrixDb = await MatrixSdkDatabase.init(
      'MatrixChatApp',
      database: database,
    );

    _client = Client(
      'MatrixChatApp',
      database: matrixDb,
      nativeImplementations: NativeImplementationsIsolate(
        compute,
        vodozemacInit: () async {
          await vod.init();
        },
      ),
    );

    await _client!.init();

    debugPrint('Matrix client initialized');
    debugPrint('Encryption enabled: ${_client!.encryptionEnabled}');

    return _client!;
  }

  Future<bool> restoreCredentials() async {
    try {
      final dump = await _storage.read(key: 'matrix_credentials');
      if (dump == null) return false;

      final c = await client;

      await c.importDump(dump);

      if (c.isLogged()) {
        await c.sync();
        return true;
      }

      if (c.encryptionEnabled) {
        await c.oneShotSync();
        debugPrint('Encryption restored and ready');
      }

      return true;
    } catch (e, st) {
      debugPrint('Error restoring credentials: $e\n$st');
      return false;
    }
  }

  Future<void> login(
    String homeserver,
    String username,
    String password,
  ) async {
    final c = await client;

    await c.checkHomeserver(Uri.parse(homeserver));

    await c.login(
      LoginType.mLoginPassword,
      identifier: AuthenticationUserIdentifier(user: username),
      password: password,
    );

    if (c.encryptionEnabled) {
      await c.oneShotSync();

      try {
        if (c.encryption?.crossSigning.enabled == false) {
          debugPrint('Cross-signing not enabled, consider setting up');
        }
      } catch (e) {
        debugPrint('Cross-signing check error: $e');
      }

      debugPrint('Encryption initialized and ready');
    }

    final dump = await c.exportDump();
    await _storage.write(key: 'matrix_credentials', value: dump);

    debugPrint('Matrix login + encryption initialized');
  }

  Future<void> logout() async {
    final c = await client;
    await c.logout();
    await _storage.delete(key: 'matrix_credentials');
    _client = null;
  }

  Future<bool> isEncryptionEnabled() async {
    final c = await client;
    return c.encryptionEnabled;
  }

  Future<void> clearEncryptionCache() async {
    final c = await client;
    if (!c.encryptionEnabled) return;

    try {
      c.userDeviceKeys.clear();
      await c.oneShotSync();
      debugPrint('Encryption cache cleared and re-synced');
    } catch (e) {
      debugPrint('Error clearing encryption cache: $e');
    }
  }
}
