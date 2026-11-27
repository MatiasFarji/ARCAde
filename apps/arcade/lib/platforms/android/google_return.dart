import 'package:flutter/services.dart';

import '../../workspace.dart';

Future<void> openAndroidGoogleSession(Uri authorization, Uri completion) async {
  try {
    await const MethodChannel('arcade/android_auth')
        .invokeMethod<void>('openAuthTab', {
          'authorization': authorization.toString(),
          'completion': completion.toString(),
        });
  } on PlatformException catch (error) {
    throw WorkspaceFailure(
      error.message ?? 'No se pudo iniciar la autorización de Google.',
    );
  } on MissingPluginException {
    throw const WorkspaceFailure(
      'La sesión de autorización de Google no está disponible en Android.',
    );
  }
}
