import 'package:flutter/services.dart';

import 'certificate_crypto.dart';
import '../workspace.dart';

final class NativeCertificateCrypto implements CertificateCrypto {
  const NativeCertificateCrypto(this._channel, this._platform, {this.trace});

  final MethodChannel _channel;
  final String _platform;
  final void Function(String)? trace;

  @override
  Future<({String key, String csr})> generate(
    String cuit,
    String passphrase,
  ) async {
    try {
      final result = await _channel.invokeMapMethod<String, String>(
        'generate',
        {'cuit': cuit, 'passphrase': passphrase},
      );
      if (result?['key'] case final key?) {
        if (result?['csr'] case final csr?) return (key: key, csr: csr);
      }
    } on PlatformException {
      // Native errors carry no key or passphrase details.
    }
    throw WorkspaceFailure(
      '$_platform no pudo generar la clave y la solicitud de certificado de ARCA.',
    );
  }

  @override
  Future<bool> matches(String csr, String pem) async =>
      await _channel.invokeMethod<bool>('matches', {'csr': csr, 'pem': pem}) ??
      false;

  @override
  Future<ArcaCertificateStatus?> validate({
    required String key,
    required String csr,
    required String pem,
    required String authority,
    required String? expectedCuit,
    required String passphrase,
  }) async {
    final result = await _channel.invokeMapMethod<String, Object?>('validate', {
      'key': key,
      'csr': csr,
      'pem': pem,
      'authority': authority,
      'cuit': expectedCuit,
      'passphrase': passphrase,
    });
    if (result == null) return null;
    if (result['validation_stage'] case final String stage) {
      trace?.call(
        'ARCA $_platform: validación del certificado falló en $stage.',
      );
      return null;
    }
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
  ) async {
    try {
      final cms = await _channel.invokeMethod<Uint8List>('sign', {
        'key': key,
        'pem': pem,
        'passphrase': passphrase,
        'content': Uint8List.fromList(content),
      });
      if (cms != null && cms.isNotEmpty) return cms;
    } on PlatformException {
      // Native errors carry no key or passphrase details.
    }
    throw WorkspaceFailure('$_platform no pudo firmar el ticket de ARCA.');
  }
}
