import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Presents ARCAde's logical keys as one item in the macOS login keychain.
final class MacKeychainVault extends FlutterSecureStorage {
  MacKeychainVault({required FlutterSecureStorage storage}) : _storage = storage;

  static const item = 'ARCAde';
  final FlutterSecureStorage _storage;

  late final Future<Map<String, String>> _initial = _load();
  Future<void> _writes = Future.value();

  Future<Map<String, String>> _load() async {
    final raw = await _storage.read(key: item);
    return raw == null
        ? <String, String>{}
        : Map<String, String>.from(jsonDecode(raw) as Map);
  }

  Future<void> _modify(void Function(Map<String, String>) change) {
    final operation = _writes.then((_) async {
      final values = await _initial;
      final updated = Map<String, String>.of(values);
      change(updated);
      if (updated.length == values.length &&
          updated.entries.every((entry) => values[entry.key] == entry.value)) {
        return;
      }
      await _storage.write(key: item, value: jsonEncode(updated));
      values
        ..clear()
        ..addAll(updated);
    });
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await _writes;
    return (await _initial)[key];
  }

  @override
  Future<bool> containsKey({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => (await readAll()).containsKey(key);

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await _writes;
    return Map.of(await _initial);
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _modify((values) {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  });

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => write(key: key, value: null);

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _modify((values) => values.clear());
}
