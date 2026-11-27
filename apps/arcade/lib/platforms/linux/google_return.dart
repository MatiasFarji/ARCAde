import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

const _windowChannel = MethodChannel('arcade/window');

Future<bool> openLinuxGoogleBrowser(
  Uri url, {
  required void Function(String) trace,
}) async {
  final session = switch (Platform.environment['XDG_SESSION_TYPE']) {
    'wayland' => 'Wayland',
    'x11' => 'X11',
    _ => 'desconocida',
  };
  trace('Google OAuth Linux: inicio por GIO asíncrono; sesión $session.');
  try {
    final handler = await _windowChannel
        .invokeMethod<String>('browserHandler')
        .timeout(
          const Duration(seconds: 8),
          onTimeout: () {
            trace(
              'Google OAuth Linux: la consulta de aplicación HTTPS no respondió en 8 s.',
            );
            return null;
          },
        );
    trace(
      'Google OAuth Linux: aplicación HTTPS predeterminada: ${handler ?? 'sin identificar'}.',
    );
    final elapsed = Stopwatch()..start();
    final pending = Timer(const Duration(seconds: 8), () {
      trace(
        'Google OAuth Linux: GIO todavía no respondió al lanzamiento después de 8 s.',
      );
    });
    try {
      final result = await _windowChannel
          .invokeMapMethod<String, Object?>('openBrowser', url.toString())
          .timeout(const Duration(seconds: 30));
      final accepted = result?['accepted'] == true;
      if (session == 'Wayland') {
        final token = result?['activationToken'] == true;
        trace(
          'Google OAuth Linux: token de activación explícito ${token ? 'adjuntado' : 'no disponible'}.',
        );
      }
      final status = accepted
          ? 'aceptó la solicitud; la apertura sigue sin confirmar'
          : 'rechazó la solicitud (${result?['domain'] ?? 'sin dominio'}/${result?['code'] ?? 'sin código'})';
      trace(
        'Google OAuth Linux: GIO $status en ${elapsed.elapsedMilliseconds} ms.',
      );
      return accepted;
    } finally {
      pending.cancel();
    }
  } on MissingPluginException {
    trace('Google OAuth Linux: canal GIO no disponible.');
    return false;
  } on TimeoutException {
    trace('Google OAuth Linux: el canal nativo agotó el plazo de lanzamiento.');
    return false;
  } on PlatformException catch (error) {
    trace('Google OAuth Linux: error del canal nativo (${error.code}).');
    return false;
  }
}
