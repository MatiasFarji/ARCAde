import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final class AndroidDocuments {
  static const _channel = MethodChannel('arcade/android_documents');

  static bool get isAvailable =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> save(String name, String mime, Uint8List bytes) =>
      _send('save', name, mime, bytes);

  static Future<bool> saveFile(String name, String mime, String path) async =>
      await _channel.invokeMethod<bool>('saveFile', {
        'name': name,
        'mime': mime,
        'path': path,
      }) ??
      false;

  static Future<bool> openPdf(String name, Uint8List bytes) =>
      _send('open', name, 'application/pdf', bytes);

  static Future<bool> _send(
    String action,
    String name,
    String mime,
    Uint8List bytes,
  ) async =>
      await _channel.invokeMethod<bool>(action, {
        'name': name,
        'mime': mime,
        'bytes': bytes,
      }) ??
      false;
}
