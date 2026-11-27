import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../arca/certificate_crypto.dart';
import '../../workspace.dart';
import 'openssl_bindings.dart';

final class LinuxCertificateCrypto implements CertificateCrypto {
  const LinuxCertificateCrypto();

  @override
  Future<({String key, String csr})> generate(
    String cuit,
    String passphrase,
  ) => _run(
    (crypto, arena) => crypto.generate(arena, cuit, passphrase),
    onInvalid: () => throw const WorkspaceFailure(
      'OpenSSL no pudo generar la clave y la solicitud de certificado de ARCA.',
    ),
  );

  @override
  Future<bool> matches(String csr, String pem) => _run(
    (crypto, arena) => crypto.matches(arena, csr, pem),
    onInvalid: () => false,
  );

  @override
  Future<ArcaCertificateStatus?> validate({
    required String key,
    required String csr,
    required String pem,
    required String authority,
    required String? expectedCuit,
    required String passphrase,
  }) => _run(
    (crypto, arena) => crypto.validate(
      arena,
      key,
      csr,
      pem,
      authority,
      expectedCuit,
      passphrase,
    ),
    onInvalid: () => null,
  );

  @override
  Future<List<int>> sign(
    String key,
    String pem,
    String passphrase,
    List<int> content,
  ) => _run(
    (crypto, arena) => crypto.sign(arena, key, pem, passphrase, content),
    onInvalid: () => throw const WorkspaceFailure(
      'OpenSSL no pudo firmar el ticket de ARCA.',
    ),
  );

  static Future<T> _run<T>(
    T Function(_OpenSsl, Arena) operation, {
    required T Function() onInvalid,
  }) => Isolate.run(() {
    final DynamicLibrary library;
    try {
      library = DynamicLibrary.open('libcrypto.so.3');
    } on ArgumentError {
      throw const WorkspaceFailure(
        'No se encontró libcrypto.so.3. Instalá OpenSSL 3 desde el gestor de paquetes de tu distribución.',
      );
    }
    try {
      final crypto = _OpenSsl(OpenSslBindings(library));
      return using((arena) {
        try {
          return operation(crypto, arena);
        } on FormatException {
          return onInvalid();
        }
      });
    } finally {
      library.close();
    }
  });
}

typedef _Ptr = Pointer<Void>;
typedef _PemReader = _Ptr Function(_Ptr, _Ptr, _Ptr, _Ptr);

final class _OpenSsl {
  _OpenSsl(this._lib);

  final OpenSslBindings _lib;

  static void _require(bool success) {
    if (!success) throw const FormatException('OpenSSL rechazó la operación.');
  }

  _Ptr _own(Arena arena, _Ptr value, void Function(_Ptr) free) {
    _require(value != nullptr);
    arena.onReleaseAll(() => free(value));
    return value;
  }

  Pointer<Uint8> _buffer(Arena arena, List<int> bytes, {bool clear = false}) {
    final buffer = arena<Uint8>(bytes.length + 1);
    final data = buffer.asTypedList(bytes.length + 1)..setAll(0, bytes);
    if (clear) arena.onReleaseAll(() => data.fillRange(0, data.length, 0));
    return buffer;
  }

  _Ptr _input(Arena arena, List<int> bytes) => _own(
    arena,
    _lib.BIO_new_mem_buf(_buffer(arena, bytes).cast(), bytes.length),
    _lib.BIO_free,
  );

  _Ptr _output(Arena arena) =>
      _own(arena, _lib.BIO_new(_lib.BIO_s_mem()), _lib.BIO_free);

  Uint8List _read(Arena arena, _Ptr bio) {
    final size = _lib.BIO_ctrl_pending(bio);
    _require(size > 0 && size <= 0x7fffffff);
    final buffer = arena<Uint8>(size);
    _require(_lib.BIO_read(bio, buffer.cast(), size) == size);
    return Uint8List.fromList(buffer.asTypedList(size));
  }

  _Ptr _pem(
    Arena arena,
    String pem,
    _PemReader read,
    void Function(_Ptr) free,
  ) => _own(
    arena,
    read(_input(arena, utf8.encode(pem)), nullptr, nullptr, nullptr),
    free,
  );

  _Ptr _certificate(Arena arena, String pem) =>
      _pem(arena, pem, _lib.PEM_read_bio_X509, _lib.X509_free);

  ({_Ptr pointer, int size}) _password(Arena arena, String passphrase) {
    final bytes = utf8.encode(passphrase);
    try {
      return (
        pointer: _buffer(arena, bytes, clear: true).cast(),
        size: bytes.length,
      );
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  _Ptr _key(Arena arena, String key, String passphrase) => _own(
    arena,
    _lib.PEM_read_bio_PrivateKey(
      _input(arena, utf8.encode(key)),
      nullptr,
      nullptr,
      _password(arena, passphrase).pointer,
    ),
    _lib.EVP_PKEY_free,
  );

  ({String key, String csr}) generate(
    Arena arena,
    String cuit,
    String passphrase,
  ) {
    _require(RegExp(r'^[0-9]{11}$').hasMatch(cuit) && passphrase.isNotEmpty);
    const evpPkeyRsa = 6;
    final context = _own(
      arena,
      _lib.EVP_PKEY_CTX_new_id(evpPkeyRsa, nullptr),
      _lib.EVP_PKEY_CTX_free,
    );
    _require(_lib.EVP_PKEY_keygen_init(context) == 1);
    _require(_lib.EVP_PKEY_CTX_set_rsa_keygen_bits(context, 2048) == 1);
    final result = arena<Pointer<Void>>();
    _require(_lib.EVP_PKEY_keygen(context, result) == 1);
    final key = _own(arena, result.value, _lib.EVP_PKEY_free);

    final keyOutput = _output(arena);
    final password = _password(arena, passphrase);
    _require(
      _lib.PEM_write_bio_PKCS8PrivateKey(
            keyOutput,
            key,
            _lib.EVP_aes_256_cbc(),
            password.pointer,
            password.size,
            nullptr,
            nullptr,
          ) ==
          1,
    );

    final req = _own(arena, _lib.X509_REQ_new(), _lib.X509_REQ_free);
    _require(_lib.X509_REQ_set_version(req, 0) == 1);
    _require(_lib.X509_REQ_set_pubkey(req, key) == 1);
    final subject = _lib.X509_REQ_get_subject_name(req);
    _require(subject != nullptr);
    const mbstringAscii = 0x1001;
    for (final (name, value) in [
      ('C', 'AR'),
      ('O', 'ARCAde'),
      ('CN', 'arcade'),
      ('serialNumber', 'CUIT $cuit'),
    ]) {
      _require(
        _lib.X509_NAME_add_entry_by_txt(
              subject,
              name.toNativeUtf8(allocator: arena).cast(),
              mbstringAscii,
              value.toNativeUtf8(allocator: arena).cast(),
              -1,
              -1,
              0,
            ) ==
            1,
      );
    }
    _require(_lib.X509_REQ_sign(req, key, _lib.EVP_sha256()) > 0);
    final csrOutput = _output(arena);
    _require(_lib.PEM_write_bio_X509_REQ(csrOutput, req) == 1);
    return (
      key: utf8.decode(_read(arena, keyOutput)),
      csr: utf8.decode(_read(arena, csrOutput)),
    );
  }

  _Ptr _csrKey(Arena arena, String csr) {
    final req = _pem(
      arena,
      csr,
      _lib.PEM_read_bio_X509_REQ,
      _lib.X509_REQ_free,
    );
    final key = _lib.X509_REQ_get0_pubkey(req);
    _require(key != nullptr && _lib.X509_REQ_verify(req, key) == 1);
    return key;
  }

  bool matches(Arena arena, String csr, String pem) {
    final cert = _certificate(arena, pem);
    final key = _lib.X509_get0_pubkey(cert);
    return key != nullptr && _lib.EVP_PKEY_eq(key, _csrKey(arena, csr)) == 1;
  }

  ArcaCertificateStatus validate(
    Arena arena,
    String key,
    String csr,
    String pem,
    String authority,
    String? expectedCuit,
    String passphrase,
  ) {
    _lib.ERR_clear_error();
    final cert = _certificate(arena, pem);
    final store = _own(arena, _lib.X509_STORE_new(), _lib.X509_STORE_free);
    final authorities = RegExp(
      r'-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----',
    ).allMatches(authority);
    _require(authorities.isNotEmpty);
    for (final part in authorities) {
      final ca = _certificate(arena, part[0]!);
      _require(_lib.X509_STORE_add_cert(store, ca) == 1);
    }
    final context = _own(
      arena,
      _lib.X509_STORE_CTX_new(),
      _lib.X509_STORE_CTX_free,
    );
    _require(_lib.X509_STORE_CTX_init(context, store, cert, nullptr) == 1);
    _require(_lib.X509_verify_cert(context) == 1);
    final subject = _lib.X509_get_subject_name(cert);
    _require(subject != nullptr);
    const commonName = 13;
    const serialNumber = 105;
    final alias = _subjectField(arena, subject, commonName);
    final serial = _subjectField(arena, subject, serialNumber);
    final identity = RegExp(
      r'^CUIT\s+([0-9]{11})$',
      caseSensitive: false,
    ).firstMatch(serial)?[1];
    _require(
      alias.toLowerCase() == 'arcade' &&
          identity != null &&
          (expectedCuit == null || identity == expectedCuit),
    );
    final publicKey = _lib.X509_get0_pubkey(cert);
    _require(
      publicKey != nullptr &&
          _lib.EVP_PKEY_eq(publicKey, _csrKey(arena, csr)) == 1 &&
          _lib.EVP_PKEY_eq(publicKey, _key(arena, key, passphrase)) == 1,
    );
    final expiration = _output(arena);
    _require(
      _lib.ASN1_TIME_print(expiration, _lib.X509_get0_notAfter(cert)) == 1,
    );
    return (
      cuit: identity!,
      expiresAt: _parseExpiry(ascii.decode(_read(arena, expiration))),
    );
  }

  String _subjectField(Arena arena, _Ptr subject, int nid) {
    final index = _lib.X509_NAME_get_index_by_NID(subject, nid, -1);
    _require(
      index >= 0 && _lib.X509_NAME_get_index_by_NID(subject, nid, index) < 0,
    );
    final buffer = arena<Uint8>(128);
    final length = _lib.X509_NAME_get_text_by_NID(
      subject,
      nid,
      buffer.cast(),
      128,
    );
    _require(length > 0 && length < 127);
    return ascii.decode(buffer.asTypedList(length));
  }

  static DateTime _parseExpiry(String value) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final match = RegExp(
      r'^([A-Z][a-z]{2})\s+(\d+) (\d+):(\d+):(\d+) (\d{4}) GMT$',
    ).firstMatch(value);
    final month = months.indexOf(match?[1] ?? '');
    _require(month >= 0);
    int at(int group) => int.parse(match![group]!);
    return DateTime.utc(at(6), month + 1, at(2), at(3), at(4), at(5));
  }

  Uint8List sign(
    Arena arena,
    String key,
    String pem,
    String passphrase,
    List<int> content,
  ) {
    const cmsBinary = 0x80;
    final cert = _certificate(arena, pem);
    final privateKey = _key(arena, key, passphrase);
    final cms = _own(
      arena,
      _lib.CMS_sign(
        cert,
        privateKey,
        nullptr,
        _input(arena, content),
        cmsBinary,
      ),
      _lib.CMS_ContentInfo_free,
    );
    final output = _output(arena);
    _require(_lib.i2d_CMS_bio(output, cms) == 1);
    return _read(arena, output);
  }
}
