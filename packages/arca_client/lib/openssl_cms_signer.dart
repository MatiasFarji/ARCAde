import 'dart:async';
import 'dart:io';

import 'src/soap_client.dart';
import 'src/wsaa.dart';

/// Native signer for certificates and PEM keys stored outside the project.
final class OpenSslCmsSigner implements CmsSigner {
  const OpenSslCmsSigner({
    required this.certificatePath,
    required this.keyPath,
    this.passphrase,
    this.executable = 'openssl',
  });

  final String certificatePath;
  final String keyPath;
  final String? passphrase;
  final String executable;
  static const _passwordVariable = 'ARCADE_OPENSSL_PRIVATE_KEY_PASSWORD';

  @override
  Future<List<int>> sign(List<int> content) async {
    final password = passphrase;
    final Process process;
    try {
      process = await Process.start(
        executable,
        [
          'cms',
          '-sign',
          '-binary',
          '-nodetach',
          '-outform',
          'DER',
          '-signer',
          certificatePath,
          '-inkey',
          keyPath,
          '-passin',
          password == null ? 'pass:' : 'env:$_passwordVariable',
        ],
        environment: {if (password != null) _passwordVariable: password},
      );
    } on ProcessException {
      throw const ArcaProtocolException(
        'No se pudo iniciar OpenSSL para firmar el ticket.',
      );
    }

    final result = <int>[];
    var code = -1;
    try {
      await Future.wait<void>([
        process.stdout.forEach(result.addAll),
        process.stderr.drain<void>(),
        process.exitCode.then<void>((value) => code = value),
        process.stdin
            .addStream(Stream.value(content))
            .whenComplete(process.stdin.close),
      ]).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      process.kill();
      throw const ArcaProtocolException(
        'Se agotó el tiempo al firmar el ticket.',
      );
    } on IOException {
      process.kill();
      throw const ArcaProtocolException('Falló la comunicación con OpenSSL.');
    }
    if (code != 0 || result.isEmpty) {
      throw const ArcaProtocolException(
        'OpenSSL no pudo firmar el ticket. Revisá el certificado y la clave.',
      );
    }
    return result;
  }
}
