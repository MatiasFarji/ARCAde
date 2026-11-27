import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../workspace.dart';
import 'keychain_vault.dart';

const _windowChannel = MethodChannel('arcade/window');

final macSecureStorage = MacKeychainVault(
  storage: const FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: 'com.mattkingst.arcade.keychain',
      usesDataProtectionKeychain: false,
    ),
  ),
);

Future<void> openMacOAuthSession(Uri url, Uri sessionEnd) async {
  String? status;
  try {
    status = await _windowChannel
        .invokeMethod<String>('startOAuth', {
          'url': url.toString(),
          'callbackScheme': sessionEnd.scheme,
        })
        .timeout(const Duration(minutes: 3));
  } on MissingPluginException {
    throw const WorkspaceFailure(
      'La sesión de autorización de Google no está disponible en macOS.',
    );
  } on TimeoutException {
    await _windowChannel.invokeMethod<void>('cancelOAuth');
    throw const WorkspaceFailure(
      'Se agotó el tiempo para autorizar Google. Volvé a intentar.',
    );
  }
  if (status == 'completed') return;
  throw switch (status) {
    'unavailable' => const WorkspaceFailure(
      'No se pudo iniciar la sesión de autorización de Google en macOS.',
    ),
    _ => const WorkspaceFailure(
      'Se cerró la sesión de autorización de Google. Volvé a intentar.',
    ),
  };
}

Future<void> activateMacWindow() async {
  try {
    await _windowChannel.invokeMethod<void>('activate');
  } on PlatformException {
    // Window activation is optional after the account is linked.
  } on MissingPluginException {
    // The native runner may not provide window activation.
  }
}
