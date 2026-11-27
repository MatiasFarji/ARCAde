import '../workspace.dart';

abstract interface class CertificateCrypto {
  Future<({String key, String csr})> generate(String cuit, String passphrase);
  Future<bool> matches(String csr, String pem);
  Future<ArcaCertificateStatus?> validate({
    required String key,
    required String csr,
    required String pem,
    required String authority,
    required String? expectedCuit,
    required String passphrase,
  });
  Future<List<int>> sign(
    String key,
    String pem,
    String passphrase,
    List<int> content,
  );
}
