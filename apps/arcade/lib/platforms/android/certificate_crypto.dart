import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../arca/certificate_crypto.dart';
import '../../workspace.dart';

final class AndroidCertificateCrypto implements CertificateCrypto {
  const AndroidCertificateCrypto();
  static const _channel = MethodChannel('arcade/android_crypto');

  Future<T?> _call<T>(String method, Map<String, Object?> data) async {
    try {
      return await _channel.invokeMethod<T>(method, data);
    } on PlatformException {
      throw const WorkspaceFailure(
        'Android no pudo procesar el certificado de ARCA.',
      );
    }
  }

  @override
  Future<({String key, String csr})> generate(
    String cuit,
    String passphrase,
  ) async {
    final generated = (await _call<Map>('generate', {
      'cuit': cuit,
      'passphrase': passphrase,
    }))!;
    return (key: generated['key'] as String, csr: generated['csr'] as String);
  }

  @override
  Future<bool> matches(String csr, String pem) async =>
      await _call<bool>('matches', {'csr': csr, 'pem': pem}) ?? false;

  @override
  Future<ArcaCertificateStatus?> validate({
    required String key,
    required String csr,
    required String pem,
    required String authority,
    required String? expectedCuit,
    required String passphrase,
  }) async {
    final result = await _call<Map>('validate', {
      'key': key,
      'csr': csr,
      'pem': pem,
      'authority': authority,
      'cuit': expectedCuit,
      'passphrase': passphrase,
    });
    if (result == null) return null;
    return (
      cuit: result['cuit'] as String,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        result['expires'] as int,
        isUtc: true,
      ),
    );
  }

  @override
  Future<List<int>> sign(
    String key,
    String pem,
    String passphrase,
    List<int> content,
  ) async => (await _call<Uint8List>('sign', {
    'pem': pem,
    'key': key,
    'passphrase': passphrase,
    'content': Uint8List.fromList(content),
  }))!;
}
