import CommonCrypto
import CryptoKit
import Foundation
import Security

// Native, in-memory operations on ARCA certificate material.
enum ArcaCms {
  enum Failure: Error {
    case format, cryptography, certificate, key, sign
  }

  static func sign(key pem: String, certificate: String, passphrase: String, content: Data)
    throws -> Data
  {
    let cert = try decodePem(certificate, label: "CERTIFICATE")
    let key = try privateKey(pem, passphrase: passphrase)
    guard let certificate = SecCertificateCreateWithData(nil, cert as CFData),
          let certificateKey = SecCertificateCopyKey(certificate),
          let publicKey = SecKeyCopyPublicKey(key),
          let expected = SecKeyCopyExternalRepresentation(certificateKey, nil),
          let actual = SecKeyCopyExternalRepresentation(publicKey, nil),
          expected as Data == actual as Data else { throw Failure.key }

    var tbs = try certificateFields(cert)
    let serial = try tbs.read(0x02).encoded
    _ = try tbs.read(0x30) // Certificate signature algorithm.
    let issuer = try tbs.read(0x30).encoded

    let dataOID = oid([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 7, 1])
    let signedOID = oid([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 7, 2])
    let sha256 = algorithm([0x60, 0x86, 0x48, 1, 0x65, 3, 4, 2, 1])
    let rsa = algorithm(rsaOID)
    let contentType = oid([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 9, 3])
    let messageDigest = oid([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 9, 4])
    let attributes = [
      field(0x30, contentType + field(0x31, dataOID)),
      field(0x30, messageDigest + field(0x31, field(0x04, Data(SHA256.hash(data: content)))))
    ].sorted { $0.lexicographicallyPrecedes($1) }.reduce(Data(), +)
    guard let signature = SecKeyCreateSignature(
      key, .rsaSignatureMessagePKCS1v15SHA256, field(0x31, attributes) as CFData, nil
    ) else { throw Failure.sign }

    let version = field(0x02, Data([1]))
    let signer = field(0x30, version + field(0x30, issuer + serial) + sha256
      + field(0xa0, attributes) + rsa + field(0x04, signature as Data))
    let signed = field(0x30, version + field(0x31, sha256)
      + field(0x30, dataOID + field(0xa0, field(0x04, content)))
      + field(0xa0, cert) + field(0x31, signer))
    return field(0x30, signedOID + field(0xa0, signed))
  }

  private static let rsaOID: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1, 1]
  private static let rsaSHA256OID: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1, 11]
  private static let pbes2OID: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 5, 13]
  private static let pbkdf2OID: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 5, 12]
  private static let hmacSHA256OID: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 2, 9]
  private static let aes256CBCOID: [UInt8] = [0x60, 0x86, 0x48, 1, 0x65, 3, 4, 1, 42]

  static func generate(cuit: String, passphrase: String) throws -> [String: String] {
    guard isCuit(cuit), !passphrase.isEmpty else { throw Failure.format }
    let attributes: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
      kSecAttrKeySizeInBits as String: 2048,
      kSecPrivateKeyAttrs as String: [kSecAttrIsPermanent as String: false]
    ]
    guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, nil),
          let publicKey = SecKeyCopyPublicKey(key),
          let publicBytes = SecKeyCopyExternalRepresentation(publicKey, nil),
          let privateBytes = SecKeyCopyExternalRepresentation(key, nil) else { throw Failure.key }

    func rdn(_ id: UInt8, _ tag: UInt8, _ value: String) -> Data {
      field(0x31, field(0x30, oid([0x55, 4, id]) + field(tag, Data(value.utf8))))
    }
    let subject = field(0x30,
      rdn(6, 0x13, "AR") + rdn(10, 0x0c, "ARCAde") + rdn(3, 0x0c, "arcade")
      + rdn(5, 0x13, "CUIT \(cuit)"))
    let spki = field(0x30, algorithm(rsaOID) + field(0x03, Data([0]) + (publicBytes as Data)))
    let info = field(0x30, field(0x02, Data([0])) + subject + spki + field(0xa0, Data()))
    guard let signature = SecKeyCreateSignature(
      key, .rsaSignatureMessagePKCS1v15SHA256, info as CFData, nil
    ) else { throw Failure.sign }
    let csr = field(0x30, info + algorithm(rsaSHA256OID) + field(0x03, Data([0]) + (signature as Data)))

    let salt = try randomBytes(16)
    let iv = try randomBytes(kCCBlockSizeAES128)
    let rounds = 100_000
    let roundsBytes = Data([UInt8(rounds >> 16), UInt8((rounds >> 8) & 0xff), UInt8(rounds & 0xff)])
    var privateInfo = field(0x30,
      field(0x02, Data([0])) + algorithm(rsaOID) + field(0x04, privateBytes as Data))
    defer { privateInfo.resetBytes(in: 0..<privateInfo.count) }
    let encrypted = try crypt(
      CCOperation(kCCEncrypt), privateInfo, passphrase: passphrase, salt: salt, iv: iv,
      rounds: rounds, hash: CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256)
    )
    let params = field(0x30, field(0x04, salt) + field(0x02, roundsBytes)
      + algorithm(hmacSHA256OID))
    let kdf = field(0x30, oid(pbkdf2OID) + params)
    let cipher = field(0x30, oid(aes256CBCOID) + field(0x04, iv))
    let scheme = field(0x30, oid(pbes2OID) + field(0x30, kdf + cipher))
    let envelope = field(0x30, scheme + field(0x04, encrypted))
    return [
      "key": encodePem(envelope, label: "ENCRYPTED PRIVATE KEY"),
      "csr": encodePem(csr, label: "CERTIFICATE REQUEST")
    ]
  }

  static func matches(csr: String, pem: String) throws -> Bool {
    let cert = try certificate(pem)
    return try publicBytes(SecCertificateCopyKey(cert)) == requestPublicKey(csr)
  }

  static func validate(
    key pemKey: String, csr: String, pem: String, authority: String,
    expectedCuit: String?, passphrase: String
  ) throws -> (cuit: String, expires: Int64) {
    let bytes = try decodePem(pem, label: "CERTIFICATE")
    let leaf = try certificate(pem)
    let endMarker = "-----END CERTIFICATE-----"
    let parts = authority.components(separatedBy: endMarker)
    guard parts.count > 1, parts.last?.trimmingCharacters(in: .whitespacesAndNewlines) == "" else {
      throw Failure.format
    }
    let authorities = try parts.dropLast().map {
      try certificate($0.trimmingCharacters(in: .whitespacesAndNewlines) + "\n" + endMarker)
    }
    let anchors = authorities.filter { ca in
      guard let issuer = SecCertificateCopyNormalizedIssuerSequence(ca),
            let subject = SecCertificateCopyNormalizedSubjectSequence(ca) else { return false }
      return issuer as Data == subject as Data
    }
    var trust: SecTrust?
    guard !anchors.isEmpty,
          SecTrustCreateWithCertificates(
            ([leaf] + authorities) as CFArray, SecPolicyCreateBasicX509(), &trust
          ) == errSecSuccess,
          let trust = trust,
          SecTrustSetAnchorCertificates(trust, anchors as CFArray) == errSecSuccess,
          SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
          SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess,
          SecTrustEvaluateWithError(trust, nil) else { throw Failure.certificate }

    var fields = try certificateFields(bytes)
    _ = try fields.read(0x02) // Serial number.
    _ = try fields.read(0x30) // Signature algorithm.
    _ = try fields.read(0x30) // Issuer.
    var validity = try fields.read(0x30).reader()
    _ = try readDate(&validity)
    let expires = try readDate(&validity)
    try validity.finish()
    let cuit = try subjectCuit(fields.read(0x30).reader())
    guard expectedCuit == nil || expectedCuit == cuit else { throw Failure.certificate }

    let key = try privateKey(pemKey, passphrase: passphrase)
    let publicKey = try publicBytes(SecCertificateCopyKey(leaf))
    guard try publicKey == publicBytes(SecKeyCopyPublicKey(key)),
          try publicKey == requestPublicKey(csr) else { throw Failure.key }
    return (cuit, Int64(expires.timeIntervalSince1970 * 1000))
  }

  private static func certificate(_ pem: String) throws -> SecCertificate {
    let bytes = try decodePem(pem, label: "CERTIFICATE")
    guard let cert = SecCertificateCreateWithData(nil, bytes as CFData) else {
      throw Failure.certificate
    }
    return cert
  }

  private static func certificateFields(_ bytes: Data) throws -> DER {
    var certificate = DER(bytes)
    var fields = try certificate.read(0x30).reader()
    try certificate.finish()
    var tbs = try fields.read(0x30).reader()
    if tbs.tag == 0xa0 { _ = try tbs.read(0xa0) }
    return tbs
  }

  private static func publicBytes(_ key: SecKey?) throws -> Data {
    guard let key = key, let bytes = SecKeyCopyExternalRepresentation(key, nil) else {
      throw Failure.key
    }
    return bytes as Data
  }

  private static func requestPublicKey(_ csr: String) throws -> Data {
    var pem = DER(try decodePem(csr, label: "CERTIFICATE REQUEST"))
    var request = try pem.read(0x30).reader()
    try pem.finish()
    let signed = try request.read(0x30)
    var info = signed.reader()
    guard try info.integer() == 0 else { throw Failure.format }
    _ = try info.read(0x30) // Subject.
    var spki = try info.read(0x30).reader()
    try readAlgorithm(&spki, expected: rsaOID)
    let publicKey = try readBits(&spki)
    try spki.finish()
    try readAlgorithm(&request, expected: rsaSHA256OID)
    let signature = try readBits(&request)
    try request.finish()
    let attributes = [
      kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
      kSecAttrKeyClass as String: kSecAttrKeyClassPublic
    ]
    guard let key = SecKeyCreateWithData(publicKey as CFData, attributes as CFDictionary, nil),
          SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256,
            signed.encoded as CFData, signature as CFData, nil) else { throw Failure.key }
    return publicKey
  }

  private static func readAlgorithm(_ input: inout DER, expected: [UInt8]) throws {
    var identifier = try input.read(0x30).reader()
    try identifier.expectOID(expected)
    if identifier.tag == 0x05 { try identifier.null() }
    try identifier.finish()
  }

  private static func readBits(_ input: inout DER) throws -> Data {
    let value = try input.read(0x03).value
    guard value.first == 0, value.count > 1 else { throw Failure.format }
    return value.dropFirst()
  }

  private static func subjectCuit(_ input: DER) throws -> String {
    var subject = input
    var alias: String?
    var serial: String?
    while subject.tag != nil {
      var set = try subject.read(0x31).reader()
      while set.tag != nil {
        var name = try set.read(0x30).reader()
        let oid = try name.read(0x06).value
        guard oid == Data([0x55, 4, 3]) || oid == Data([0x55, 4, 5]) else { continue }
        guard let tag = name.tag, tag == 0x0c || tag == 0x13 || tag == 0x16,
              let value = String(data: try name.read(tag).value, encoding: .utf8) else {
          throw Failure.format
        }
        try name.finish()
        if oid == Data([0x55, 4, 3]) {
          guard alias == nil else { throw Failure.certificate }
          alias = value
        } else {
          guard serial == nil else { throw Failure.certificate }
          serial = value
        }
      }
    }
    guard alias?.lowercased() == "arcade",
          let parts = serial?.split(whereSeparator: \.isWhitespace), parts.count == 2,
          parts[0].uppercased() == "CUIT", isCuit(String(parts[1])) else {
      throw Failure.certificate
    }
    return String(parts[1])
  }

  private static func isCuit(_ value: String) -> Bool {
    value.utf8.count == 11 && value.utf8.allSatisfy { (48...57).contains($0) }
  }

  private static func readDate(_ input: inout DER) throws -> Date {
    guard let tag = input.tag, tag == 0x17 || tag == 0x18,
          var text = String(data: try input.read(tag).value, encoding: .ascii),
          text.last == "Z", text.count == (tag == 0x17 ? 13 : 15) else { throw Failure.format }
    if tag == 0x17 {
      guard let year = Int(text.prefix(2)) else { throw Failure.format }
      text = (year >= 50 ? "19" : "20") + text
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMddHHmmss'Z'"
    guard let date = formatter.date(from: text) else { throw Failure.format }
    return date
  }

  private static func randomBytes(_ count: Int) throws -> Data {
    var bytes = Data(count: count)
    guard bytes.withUnsafeMutableBytes({
      SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!)
    }) == errSecSuccess else { throw Failure.key }
    return bytes
  }

  private static func encodePem(_ data: Data, label: String) -> String {
    let base64 = data.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
    return "-----BEGIN \(label)-----\n\(base64)\n-----END \(label)-----\n"
  }

  private static func privateKey(_ pem: String, passphrase: String) throws -> SecKey {
    // Both existing ARCAde backends export PBES2/PBKDF2 with AES-256-CBC.
    var file = DER(try decodePem(pem, label: "ENCRYPTED PRIVATE KEY"))
    var envelope = try file.read(0x30).reader()
    try file.finish()
    var scheme = try envelope.read(0x30).reader()
    try scheme.expectOID(pbes2OID)
    var parameters = try scheme.read(0x30).reader()
    try scheme.finish()
    var derivation = try parameters.read(0x30).reader()
    try derivation.expectOID(pbkdf2OID)
    var kdf = try derivation.read(0x30).reader()
    try derivation.finish()
    let salt = try kdf.read(0x04).value
    let rounds = try kdf.integer()
    guard (1...2_000_000).contains(rounds), (8...64).contains(salt.count) else {
      throw Failure.format
    }
    if kdf.tag == 0x02 {
      guard try kdf.integer() == 32 else { throw Failure.format }
    }
    var hash = CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1)
    if kdf.tag != nil {
      var prf = try kdf.read(0x30).reader()
      switch Array(try prf.read(0x06).value) {
      case [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 2, 7]:
        break
      case [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 2, 9]:
        hash = CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256)
      default:
        throw Failure.format
      }
      if prf.tag == 0x05 { try prf.null() }
      try prf.finish()
    }
    try kdf.finish()
    var encryption = try parameters.read(0x30).reader()
    try encryption.expectOID(aes256CBCOID)
    let iv = try encryption.read(0x04).value
    try encryption.finish()
    try parameters.finish()
    let encrypted = try envelope.read(0x04).value
    try envelope.finish()
    guard iv.count == kCCBlockSizeAES128, !encrypted.isEmpty,
          encrypted.count.isMultiple(of: kCCBlockSizeAES128) else { throw Failure.format }

    var clear = try crypt(
      CCOperation(kCCDecrypt), encrypted, passphrase: passphrase, salt: salt, iv: iv,
      rounds: rounds, hash: hash
    )
    defer { clear.resetBytes(in: 0..<clear.count) }
    var decrypted = DER(clear)
    var info = try decrypted.read(0x30).reader()
    try decrypted.finish()
    guard try info.integer() == 0 else { throw Failure.format }
    var keyType = try info.read(0x30).reader()
    try keyType.expectOID(rsaOID)
    if keyType.tag == 0x05 { try keyType.null() }
    try keyType.finish()
    let rsa = try info.read(0x04).value
    try info.finish()
    let attributes = [
      kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
      kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
    ]
    guard let key = SecKeyCreateWithData(rsa as CFData, attributes as CFDictionary, nil) else {
      throw Failure.key
    }
    return key
  }

  private static func crypt(
    _ operation: CCOperation, _ inputBytes: Data, passphrase: String,
    salt: Data, iv: Data, rounds: Int, hash: CCPseudoRandomAlgorithm
  ) throws -> Data {
    var derived = Data(count: kCCKeySizeAES256)
    var clear = Data(count: inputBytes.count + kCCBlockSizeAES128)
    defer { derived.resetBytes(in: 0..<derived.count) }
    let derivedCount = derived.count
    let deriveStatus = passphrase.withCString { password in
      salt.withUnsafeBytes { saltBytes in
        derived.withUnsafeMutableBytes { output in
          CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), password, passphrase.utf8.count,
            saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
            hash, UInt32(rounds), output.bindMemory(to: UInt8.self).baseAddress, derivedCount
          )
        }
      }
    }
    guard deriveStatus == kCCSuccess else { throw Failure.cryptography }
    let capacity = clear.count
    var written = 0
    let status = clear.withUnsafeMutableBytes { output in
      derived.withUnsafeBytes { key in
        iv.withUnsafeBytes { vector in
          inputBytes.withUnsafeBytes { input in
            CCCrypt(
              operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
              key.baseAddress, derivedCount, vector.baseAddress, input.baseAddress, inputBytes.count,
              output.baseAddress, capacity, &written
            )
          }
        }
      }
    }
    guard status == kCCSuccess else {
      clear.resetBytes(in: 0..<clear.count)
      throw Failure.cryptography
    }
    clear.removeSubrange(written..<clear.count)
    return clear

  }

  private static func decodePem(_ pem: String, label: String) throws -> Data {
    var lines = pem.split(whereSeparator: \.isNewline).map {
      $0.trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }
    guard lines.count >= 3, lines.removeFirst() == "-----BEGIN \(label)-----",
          lines.removeLast() == "-----END \(label)-----",
          let data = Data(base64Encoded: lines.joined()), data.count <= 64 * 1024 else {
      throw Failure.format
    }
    return data
  }

  private static func oid(_ bytes: [UInt8]) -> Data { field(0x06, Data(bytes)) }
  private static func algorithm(_ bytes: [UInt8]) -> Data {
    field(0x30, oid(bytes) + field(0x05, Data()))
  }

  private static func field(_ tag: UInt8, _ value: Data) -> Data {
    var length = value.count
    if length < 128 { return Data([tag, UInt8(length)]) + value }
    var bytes = [UInt8]()
    while length > 0 {
      bytes.append(UInt8(length & 0xff))
      length >>= 8
    }
    return Data([tag, 0x80 | UInt8(bytes.count)]) + Data(bytes.reversed()) + value
  }

  private struct DER {
    let data: Data
    var offset: Int
    init(_ data: Data) { self.data = data; offset = data.startIndex }
    var tag: UInt8? { offset < data.endIndex ? data[offset] : nil }

    struct Element {
      let encoded: Data
      let value: Data
      func reader() -> DER { DER(value) }
    }

    mutating func read(_ expected: UInt8) throws -> Element {
      let start = offset
      guard tag == expected else { throw Failure.format }
      offset += 1
      guard let first = tag else { throw Failure.format }
      offset += 1
      var length = Int(first)
      if length >= 128 {
        let size = length & 0x7f
        guard (1...4).contains(size), size <= data.endIndex - offset,
              data[offset] != 0 else { throw Failure.format }
        length = 0
        for _ in 0..<size {
          length = length * 256 + Int(data[offset])
          offset += 1
        }
        guard length >= 128 else { throw Failure.format }
      }
      guard length <= data.endIndex - offset else { throw Failure.format }
      let value = data[offset..<(offset + length)]
      offset += length
      return Element(encoded: data[start..<offset], value: value)
    }

    mutating func expectOID(_ expected: [UInt8]) throws {
      guard try read(0x06).value == Data(expected) else { throw Failure.format }
    }

    mutating func integer() throws -> Int {
      let data = try read(0x02).value
      guard let first = data.first, first < 128, data.count <= 4 else { throw Failure.format }
      return data.reduce(0) { $0 * 256 + Int($1) }
    }

    mutating func null() throws {
      guard try read(0x05).value.isEmpty else { throw Failure.format }
    }

    func finish() throws {
      guard tag == nil else { throw Failure.format }
    }
  }
}
