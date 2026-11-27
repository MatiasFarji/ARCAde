import 'dart:convert';

import 'package:arcade/platforms/macos/keychain_vault.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const storage = FlutterSecureStorage(
    mOptions: MacOsOptions(accountName: 'vault-test'),
  );

  test(
    'stores logical keys in one keychain item and serializes writes',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const token = 'arcade.google.desktop.v1';
      const profile = 'arcade.profile.default.owner';
      final vault = <String, String>{};
      final reads = <String>[];

      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map;
        final key = args['key'] as String;
        expect((args['options'] as Map)['accountName'], 'vault-test');
        expect(key, MacKeychainVault.item);
        if (call.method == 'read') {
          reads.add(key);
          return vault[key];
        }
        expect(call.method, 'write');
        vault[key] = args['value'] as String;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      });

      MacKeychainVault open() => MacKeychainVault(storage: storage);

      final first = open();
      expect(await first.readAll(), isEmpty);
      expect(vault, isEmpty);
      await first.write(key: token, value: 'sesión de prueba');
      await first.write(key: profile, value: 'perfil');
      expect(reads, [MacKeychainVault.item]);
      final persisted = jsonDecode(vault.values.single) as Map;
      expect(persisted, {token: 'sesión de prueba', profile: 'perfil'});

      reads.clear();
      final second = open();
      await Future.wait([
        second.write(key: 'arcade.one', value: '1'),
        second.write(key: 'arcade.two', value: '2'),
        second.delete(key: token),
      ]);
      expect(await second.readAll(), {
        profile: 'perfil',
        'arcade.one': '1',
        'arcade.two': '2',
      });
      expect(reads, [MacKeychainVault.item]);
      expect(await open().read(key: token), isNull);
    },
  );
}
