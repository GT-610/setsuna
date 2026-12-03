import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../utils/logging.dart';

abstract interface class CredentialStore {
  Future<String?> read(String key);
  Future<void> writeVerified(String key, String value);
  Future<void> delete(String key);
}

class SecureCredentialStore implements CredentialStore {
  SecureCredentialStore({CredentialStore? backend})
    : _backend = backend ?? _defaultBackend;

  /// macOS uses a small native bridge instead of `flutter_secure_storage`.
  ///
  /// The plugin's macOS backend talks to the data-protection keychain, which
  /// only answers when the app is signed with a team identity and the
  /// `keychain-access-groups` entitlement. Ad-hoc signed builds - the default
  /// for local and CI packaging - have neither, so every call fails with
  /// `errSecMissingEntitlement` (-34018). The legacy login keychain needs no
  /// entitlement and works for both distribution styles; the native side
  /// talks to it with plain `SecItem` calls.
  static final CredentialStore _defaultBackend = Platform.isMacOS
      ? _MacOsKeychainStore()
      : _PluginKeychainStore();

  static final SecureCredentialStore instance = SecureCredentialStore();

  final CredentialStore _backend;

  static String instanceSecretKey(String instanceId) =>
      'setsuna.instance.$instanceId.rpc_secret';
  static String instanceHeadersKey(String instanceId) =>
      'setsuna.instance.$instanceId.rpc_headers';
  static const String builtinSecretKey = 'setsuna.builtin.rpc_secret';

  @override
  Future<String?> read(String key) => _backend.read(key);

  @override
  Future<void> writeVerified(String key, String value) async {
    if (value.isEmpty) {
      await delete(key);
      return;
    }
    await _backend.writeVerified(key, value);
    final verified = await _backend.read(key);
    if (verified != value) {
      throw StateError('Secure credential verification failed for $key');
    }
  }

  @override
  Future<void> delete(String key) => _backend.delete(key);
}

class _PluginKeychainStore implements CredentialStore {
  const _PluginKeychainStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> writeVerified(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class _MacOsKeychainStore implements CredentialStore {
  _MacOsKeychainStore();

  static const MethodChannel _channel = MethodChannel(
    'setsuna/credential_store',
  );

  @override
  Future<String?> read(String key) async {
    try {
      return await _channel.invokeMethod<String>('read', <String, Object>{
        'key': key,
      });
    } on PlatformException catch (error, stackTrace) {
      taggedLogger(
        'CredentialStore',
      ).e('macOS keychain read failed', error: error, stackTrace: stackTrace);
      rethrow;
    }
  }

  @override
  Future<void> writeVerified(String key, String value) async {
    await _channel.invokeMethod<void>('write', <String, Object>{
      'key': key,
      'value': value,
    });
  }

  @override
  Future<void> delete(String key) async {
    await _channel.invokeMethod<void>('delete', <String, Object>{'key': key});
  }
}
