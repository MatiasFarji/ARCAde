import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

/// Persistent documents belonging exclusively to the simulator.
final class DemoDocument {
  DemoDocument(this.root, this.name);

  final Future<Directory> Function() root;
  final String name;
  Future<void> _tail = Future.value();

  Future<T> access<T>(
    T Function(Map<String, dynamic> values) action, {
    bool write = false,
  }) {
    final job = _tail.then((_) async {
      final directory = await root();
      final file = File(p.join(directory.path, name));
      final lockFile = File('${file.path}.lock');
      await directory.create(recursive: true);
      final lock = await lockFile.open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        final values = await file.exists()
            ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
            : <String, dynamic>{};
        final result = action(values);
        if (write) {
          final temporary = File('${file.path}.${const Uuid().v4()}.tmp');
          try {
            await temporary.writeAsString(jsonEncode(values), flush: true);
            await temporary.rename(file.path);
          } finally {
            if (await temporary.exists()) await temporary.delete();
          }
        }
        return result;
      } finally {
        await lock.close();
      }
    });
    _tail = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }
}

final class DemoStorage extends FlutterSecureStorage {
  DemoStorage(this.document);

  final DemoDocument document;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => document.access((values) => values[key] as String?);

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => document.access((values) => Map<String, String>.from(values));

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
  }) => document.access((values) {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }, write: true);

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
}
