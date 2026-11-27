#include "arca_crypto.h"

#include <windows.h>
#include <bcrypt.h>
#include <wincrypt.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <condition_variable>
#include <deque>
#include <limits>
#include <mutex>
#include <string>
#include <thread>
#include <cstdint>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <utility>
#include <vector>

namespace {

using Bytes = std::vector<uint8_t>;
using flutter::EncodableMap;
using flutter::EncodableValue;

const Bytes kRsa{0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1, 1};
const Bytes kRsaSha256{0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1, 11};
const Bytes kSha256{0x60, 0x86, 0x48, 1, 0x65, 3, 4, 2, 1};
const Bytes kPbes2{0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 5, 13};
const Bytes kPbkdf2{0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 5, 12};
const Bytes kHmacSha1{0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 2, 7};
const Bytes kHmacSha256{0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 2, 9};
const Bytes kAes256{0x60, 0x86, 0x48, 1, 0x65, 3, 4, 1, 42};
constexpr DWORD kEncoding = X509_ASN_ENCODING | PKCS_7_ASN_ENCODING;

void Require(bool condition) {
  if (!condition) throw std::runtime_error("ARCA certificate operation failed");
}

void Check(NTSTATUS status) { Require(status >= 0); }

ULONG Size(const Bytes& bytes) {
  Require(bytes.size() <= std::numeric_limits<ULONG>::max());
  return static_cast<ULONG>(bytes.size());
}

PUCHAR Input(const Bytes& bytes) {
  return const_cast<PUCHAR>(bytes.data());
}

struct Wipe {
  explicit Wipe(Bytes& bytes) : bytes(bytes) {}
  ~Wipe() {
    if (!bytes.empty()) SecureZeroMemory(bytes.data(), bytes.size());
  }
  Bytes& bytes;
};

struct Algorithm {
  explicit Algorithm(LPCWSTR type, ULONG flags = 0) {
    Check(BCryptOpenAlgorithmProvider(&handle, type, nullptr, flags));
  }
  ~Algorithm() { BCryptCloseAlgorithmProvider(handle, 0); }
  Algorithm(const Algorithm&) = delete;
  Algorithm& operator=(const Algorithm&) = delete;
  BCRYPT_ALG_HANDLE handle = nullptr;
};

struct DestroyKey {
  void operator()(void* key) const { BCryptDestroyKey(key); }
};
using Key = std::unique_ptr<void, DestroyKey>;

struct DestroyCert {
  void operator()(PCCERT_CONTEXT cert) const { CertFreeCertificateContext(cert); }
};
using Certificate = std::unique_ptr<const CERT_CONTEXT, DestroyCert>;

Bytes Join(std::initializer_list<Bytes> fields) {
  Bytes result;
  for (const auto& field : fields) result.insert(result.end(), field.begin(), field.end());
  return result;
}

Bytes Field(uint8_t tag, const Bytes& value) {
  Bytes prefix{tag};
  if (value.size() < 128) {
    prefix.push_back(static_cast<uint8_t>(value.size()));
  } else {
    Bytes length;
    for (size_t size = value.size(); size != 0; size >>= 8) {
      length.push_back(static_cast<uint8_t>(size & 0xff));
    }
    prefix.push_back(static_cast<uint8_t>(0x80 | length.size()));
    prefix.insert(prefix.end(), length.rbegin(), length.rend());
  }
  prefix.insert(prefix.end(), value.begin(), value.end());
  return prefix;
}

Bytes Oid(const Bytes& value) { return Field(0x06, value); }
Bytes Sequence(const Bytes& value) { return Field(0x30, value); }
Bytes Identifier(const Bytes& oid) { return Sequence(Join({Oid(oid), {0x05, 0}})); }

Bytes Integer(const Bytes& unsigned_value) {
  const auto first = std::find_if(unsigned_value.begin(), unsigned_value.end(),
                                  [](uint8_t byte) { return byte != 0; });
  Bytes value(first, unsigned_value.end());
  Wipe wipe(value);
  if (value.empty() || (value.front() & 0x80) != 0) value.insert(value.begin(), 0);
  return Field(0x02, value);
}

struct Element {
  Bytes encoded;
  Bytes value;
};

class Der {
 public:
  explicit Der(Bytes value, bool sensitive = false)
      : value_(std::move(value)), sensitive_(sensitive) {}
  ~Der() {
    if (sensitive_ && !value_.empty()) SecureZeroMemory(value_.data(), value_.size());
  }

  int tag() const { return offset_ == value_.size() ? -1 : value_[offset_]; }
  void Finish() const { Require(tag() == -1); }

  Element Read(uint8_t expected) {
    const size_t start = offset_;
    Require(tag() == expected && value_.size() - offset_ >= 2);
    ++offset_;
    size_t length = value_[offset_++];
    if (length >= 128) {
      const size_t bytes = length & 0x7f;
      Require(bytes >= 1 && bytes <= 4 && bytes <= value_.size() - offset_);
      Require(value_[offset_] != 0);
      length = 0;
      for (size_t i = 0; i < bytes; ++i) length = length * 256 + value_[offset_++];
      Require(length >= 128);
    }
    Require(length <= value_.size() - offset_);
    const size_t value_offset = offset_;
    offset_ += length;
    const auto begin = value_.data();
    return {sensitive_ ? Bytes{} : Bytes(begin + start, begin + offset_),
            Bytes(begin + value_offset, begin + offset_)};
  }

  unsigned SmallInteger() {
    auto value = Read(0x02).value;
    Require(!value.empty() && value.size() <= 4 && value.front() < 128);
    unsigned number = 0;
    for (uint8_t byte : value) number = number * 256 + byte;
    return number;
  }

  void ExpectOid(const Bytes& oid) { Require(Read(0x06).value == oid); }

 private:
  Bytes value_;
  size_t offset_ = 0;
  bool sensitive_;
};

void ReadIdentifier(Der& input, const Bytes& oid) {
  Der object(input.Read(0x30).value);
  object.ExpectOid(oid);
  if (object.tag() == 0x05) Require(object.Read(0x05).value.empty());
  object.Finish();
}

Bytes BitPayload(Der& input) {
  Bytes value = input.Read(0x03).value;
  Require(value.size() > 1 && value.front() == 0);
  return Bytes(value.begin() + 1, value.end());
}

Bytes FromPem(const std::string& pem, const std::string& label) {
  const auto start = "-----BEGIN " + label + "-----";
  const auto end = "-----END " + label + "-----";
  const auto start_at = pem.find(start);
  Require(start_at != std::string::npos && pem.size() <= 128 * 1024);
  const auto body_at = start_at + start.size();
  const auto end_at = pem.find(end, body_at);
  Require(end_at != std::string::npos);
  const auto body = pem.substr(body_at, end_at - body_at);
  DWORD size = 0;
  const auto length = static_cast<DWORD>(body.size());
  Require(CryptStringToBinaryA(body.data(), length, CRYPT_STRING_BASE64, nullptr,
                               &size, nullptr, nullptr) != FALSE);
  Require(size != 0 && size <= 64 * 1024);
  Bytes result(size);
  Require(CryptStringToBinaryA(body.data(), length, CRYPT_STRING_BASE64,
                               result.data(), &size, nullptr, nullptr) != FALSE);
  result.resize(size);
  return result;
}

std::string ToPem(const Bytes& bytes, const std::string& label) {
  DWORD size = 0;
  Require(CryptBinaryToStringA(bytes.data(), Size(bytes), CRYPT_STRING_BASE64,
                               nullptr, &size) != FALSE);
  std::string body(size, '\0');
  Require(CryptBinaryToStringA(bytes.data(), Size(bytes), CRYPT_STRING_BASE64,
                               body.data(), &size) != FALSE);
  body.resize(size);
  if (!body.empty() && body.back() == '\0') body.pop_back();
  body.erase(std::remove(body.begin(), body.end(), '\r'), body.end());
  return "-----BEGIN " + label + "-----\n" + body + "-----END " + label + "-----\n";
}

Bytes Random(ULONG size) {
  Bytes result(size);
  Check(BCryptGenRandom(nullptr, result.data(), size, BCRYPT_USE_SYSTEM_PREFERRED_RNG));
  return result;
}

Bytes Sha256(const Bytes& input) {
  Algorithm sha(BCRYPT_SHA256_ALGORITHM);
  Bytes result(32);
  Check(BCryptHash(sha.handle, nullptr, 0, Input(input), Size(input), result.data(), Size(result)));
  return result;
}

Bytes Crypt(bool encrypt, const Bytes& input, const std::string& password,
            const Bytes& salt, Bytes iv, unsigned rounds, LPCWSTR hash) {
  Require(iv.size() == 16 && salt.size() >= 8 && salt.size() <= 64 &&
          rounds > 0 && rounds <= 2000000 && password.size() <= 1024);
  Algorithm prf(hash, BCRYPT_ALG_HANDLE_HMAC_FLAG);
  Bytes secret(password.begin(), password.end());
  Wipe wipe_password(secret);
  Bytes derived(32);
  Wipe wipe_derived(derived);
  Check(BCryptDeriveKeyPBKDF2(prf.handle, secret.data(), Size(secret), Input(salt),
                            Size(salt), rounds, derived.data(), Size(derived), 0));
  Algorithm aes(BCRYPT_AES_ALGORITHM);
  auto mode = BCRYPT_CHAIN_MODE_CBC;
  Check(BCryptSetProperty(aes.handle, BCRYPT_CHAINING_MODE,
                          reinterpret_cast<PUCHAR>(const_cast<wchar_t*>(mode)),
                          sizeof(BCRYPT_CHAIN_MODE_CBC), 0));
  BCRYPT_KEY_HANDLE handle = nullptr;
  Check(BCryptGenerateSymmetricKey(aes.handle, &handle, nullptr, 0, derived.data(),
                                   Size(derived), 0));
  Key key(handle);
  Bytes result(input.size() + 16);
  ULONG written = 0;
  const auto crypt = encrypt ? BCryptEncrypt : BCryptDecrypt;
  const auto status = crypt(key.get(), Input(input), Size(input), nullptr,
                            iv.data(), Size(iv), result.data(), Size(result),
                            &written, BCRYPT_BLOCK_PADDING);
  if (status < 0) {
    SecureZeroMemory(result.data(), result.size());
    Check(status);
  }
  result.resize(written);
  return result;
}

Bytes PrivateInfo(const std::string& pem, const std::string& password,
                  std::string& stage) {
  stage = "private_key_encryption_parameters";
  Der top(FromPem(pem, "ENCRYPTED PRIVATE KEY"));
  Der envelope(top.Read(0x30).value);
  top.Finish();
  Der scheme(envelope.Read(0x30).value);
  scheme.ExpectOid(kPbes2);
  Der parameters(scheme.Read(0x30).value);
  scheme.Finish();
  Der derivation(parameters.Read(0x30).value);
  derivation.ExpectOid(kPbkdf2);
  Der kdf(derivation.Read(0x30).value);
  derivation.Finish();
  const auto salt = kdf.Read(0x04).value;
  const auto rounds = kdf.SmallInteger();
  if (kdf.tag() == 0x02) Require(kdf.SmallInteger() == 32);
  LPCWSTR hash = BCRYPT_SHA1_ALGORITHM;
  if (kdf.tag() == 0x30) {
    Der prf(kdf.Read(0x30).value);
    const auto oid = prf.Read(0x06).value;
    Require(oid == kHmacSha1 || oid == kHmacSha256);
    if (oid == kHmacSha256) hash = BCRYPT_SHA256_ALGORITHM;
    if (prf.tag() == 0x05) Require(prf.Read(0x05).value.empty());
    prf.Finish();
  }
  kdf.Finish();
  Der cipher(parameters.Read(0x30).value);
  cipher.ExpectOid(kAes256);
  const auto iv = cipher.Read(0x04).value;
  cipher.Finish();
  parameters.Finish();
  const auto encrypted = envelope.Read(0x04).value;
  envelope.Finish();
  Require(!encrypted.empty() && encrypted.size() % 16 == 0);
  stage = "private_key_decryption";
  return Crypt(false, encrypted, password, salt, iv, rounds, hash);
}

void CheckKeyDecode(BOOL result, std::string& stage) {
  if (!result) {
    const auto error = GetLastError();
    stage += "_" + std::to_string(error);
    Require(false);
  }
}

Key ImportPrivate(const Algorithm& rsa, const std::string& pem,
                  const std::string& password, std::string& stage) {
  auto clear = PrivateInfo(pem, password, stage);
  Wipe wipe_clear(clear);

  stage = "private_key_pkcs8";
  DWORD info_size = 0;
  CheckKeyDecode(CryptDecodeObjectEx(X509_ASN_ENCODING, PKCS_PRIVATE_KEY_INFO,
      clear.data(), Size(clear), 0, nullptr, nullptr, &info_size), stage);
  Require(info_size >= sizeof(CRYPT_PRIVATE_KEY_INFO));
  Bytes info_buffer(info_size);
  Wipe wipe_info(info_buffer);
  CheckKeyDecode(CryptDecodeObjectEx(X509_ASN_ENCODING, PKCS_PRIVATE_KEY_INFO,
      clear.data(), Size(clear), 0, nullptr, info_buffer.data(), &info_size), stage);
  CRYPT_PRIVATE_KEY_INFO info{};
  std::memcpy(&info, info_buffer.data(), sizeof(info));
  Require(info.Version == 0 && info.Algorithm.pszObjId != nullptr &&
          std::strcmp(info.Algorithm.pszObjId, szOID_RSA_RSA) == 0);

  stage = "private_key_pkcs1";
  DWORD blob_size = 0;
  CheckKeyDecode(CryptDecodeObjectEx(X509_ASN_ENCODING, PKCS_RSA_PRIVATE_KEY,
      info.PrivateKey.pbData, info.PrivateKey.cbData, 0, nullptr, nullptr,
      &blob_size), stage);
  Bytes blob(blob_size);
  Wipe wipe_blob(blob);
  CheckKeyDecode(CryptDecodeObjectEx(X509_ASN_ENCODING, PKCS_RSA_PRIVATE_KEY,
      info.PrivateKey.pbData, info.PrivateKey.cbData, 0, nullptr, blob.data(),
      &blob_size), stage);
  Require(blob_size >= sizeof(BLOBHEADER) + sizeof(RSAPUBKEY));
  RSAPUBKEY header{};
  std::memcpy(&header, blob.data() + sizeof(BLOBHEADER), sizeof(header));
  Require(header.bitlen == 2048);

  stage = "private_key_cng_import";
  BCRYPT_KEY_HANDLE handle = nullptr;
  const auto status = BCryptImportKeyPair(rsa.handle, nullptr, LEGACY_RSAPRIVATE_BLOB,
                                         &handle, blob.data(), blob_size, 0);
  if (status < 0) {
    stage += "_" + std::to_string(static_cast<uint32_t>(status));
    Check(status);
  }
  return Key(handle);
}

Bytes Export(const Key& key, LPCWSTR format) {
  ULONG size = 0;
  Check(BCryptExportKey(key.get(), nullptr, format, nullptr, 0, &size, 0));
  Bytes blob(size);
  Wipe wipe(blob);
  Check(BCryptExportKey(key.get(), nullptr, format, blob.data(), size, &size, 0));
  blob.resize(size);
  // Transfer ownership without clearing the returned bytes.
  return std::exchange(blob, {});
}

class RsaBlob {
 public:
  explicit RsaBlob(const Bytes& blob) : blob_(blob) {
    Require(blob.size() >= sizeof(header));
    std::memcpy(&header, blob.data(), sizeof(header));
  }
  Bytes Take(ULONG count) {
    Require(count <= blob_.size() - offset_);
    const auto first = blob_.data() + offset_;
    offset_ += count;
    return Bytes(first, first + count);
  }
  BCRYPT_RSAKEY_BLOB header{};

 private:
  const Bytes& blob_;
  size_t offset_ = sizeof(BCRYPT_RSAKEY_BLOB);
};

Bytes PublicDer(const Key& key) {
  const auto blob = Export(key, BCRYPT_RSAPUBLIC_BLOB);
  RsaBlob parts(blob);
  Require(parts.header.Magic == BCRYPT_RSAPUBLIC_MAGIC);
  const auto e = parts.Take(parts.header.cbPublicExp);
  const auto n = parts.Take(parts.header.cbModulus);
  return Sequence(Join({Integer(n), Integer(e)}));
}

Bytes Signed(const Key& key, const Bytes& input) {
  auto digest = Sha256(input);
  BCRYPT_PKCS1_PADDING_INFO padding{BCRYPT_SHA256_ALGORITHM};
  ULONG size = 0;
  Check(BCryptSignHash(key.get(), &padding, digest.data(), Size(digest),
                       nullptr, 0, &size, BCRYPT_PAD_PKCS1));
  Bytes signature(size);
  Check(BCryptSignHash(key.get(), &padding, digest.data(), Size(digest),
                       signature.data(), size, &size, BCRYPT_PAD_PKCS1));
  signature.resize(size);
  return signature;
}

bool IsCuit(const std::string& value) {
  return value.size() == 11 && std::all_of(value.begin(), value.end(),
      [](char digit) { return digit >= '0' && digit <= '9'; });
}

EncodableMap Generate(const std::string& cuit, const std::string& password) {
  Require(IsCuit(cuit) && !password.empty());
  Algorithm rsa(BCRYPT_RSA_ALGORITHM);
  BCRYPT_KEY_HANDLE handle = nullptr;
  Check(BCryptGenerateKeyPair(rsa.handle, &handle, 2048, 0));
  Key key(handle);
  Check(BCryptFinalizeKeyPair(key.get(), 0));

  const auto rdn = [](uint8_t id, uint8_t type, const std::string& value) {
    return Field(0x31, Sequence(Join({Oid({0x55, 4, id}),
                                     Field(type, Bytes(value.begin(), value.end()))})));
  };
  const auto subject = Sequence(Join({rdn(6, 0x13, "AR"), rdn(10, 0x0c, "ARCAde"),
                                     rdn(3, 0x0c, "arcade"), rdn(5, 0x13, "CUIT " + cuit)}));
  const auto spki = Sequence(Join({Identifier(kRsa), Field(0x03, Join({{0}, PublicDer(key)}))}));
  const auto info = Sequence(Join({Integer({0}), subject, spki, {0xa0, 0}}));
  const auto request = Sequence(Join({info, Identifier(kRsaSha256),
                                      Field(0x03, Join({{0}, Signed(key, info)}))}));

  auto blob = Export(key, BCRYPT_RSAFULLPRIVATE_BLOB);
  Wipe wipe_blob(blob);
  RsaBlob parts(blob);
  Require(parts.header.Magic == BCRYPT_RSAFULLPRIVATE_MAGIC);
  const auto e = parts.Take(parts.header.cbPublicExp);
  const auto n = parts.Take(parts.header.cbModulus);
  // Build directly into wipeable buffers instead of an initializer list of private values.
  Bytes fields = Join({Integer({0}), Integer(n), Integer(e)});
  Wipe wipe_fields(fields);
  fields.reserve(blob.size() * 2);
  auto read_integer = [&parts](ULONG size) {
    auto value = parts.Take(size);
    Wipe wipe_value(value);
    return Integer(value);
  };
  auto p = read_integer(parts.header.cbPrime1);
  Wipe wipe_p(p);
  auto q = read_integer(parts.header.cbPrime2);
  Wipe wipe_q(q);
  auto dp = read_integer(parts.header.cbPrime1);
  Wipe wipe_dp(dp);
  auto dq = read_integer(parts.header.cbPrime2);
  Wipe wipe_dq(dq);
  auto coefficient = read_integer(parts.header.cbPrime1);
  Wipe wipe_coefficient(coefficient);
  auto d = read_integer(parts.header.cbModulus);
  Wipe wipe_d(d);
  for (const auto* value : {&d, &p, &q, &dp, &dq, &coefficient}) {
    fields.insert(fields.end(), value->begin(), value->end());
  }
  auto private_key = Sequence(fields);
  Wipe wipe_key(private_key);
  auto octets = Field(0x04, private_key);
  Wipe wipe_octets(octets);
  auto private_info_fields = Join({Integer({0}), Identifier(kRsa)});
  Wipe wipe_info_fields(private_info_fields);
  private_info_fields.insert(private_info_fields.end(), octets.begin(), octets.end());
  auto private_info = Sequence(private_info_fields);
  Wipe wipe_info(private_info);
  const auto salt = Random(16);
  const auto iv = Random(16);
  constexpr unsigned rounds = 100000;
  const auto cipher = Crypt(true, private_info, password, salt, iv, rounds,
                            BCRYPT_SHA256_ALGORITHM);
  const auto kdf = Sequence(Join({Oid(kPbkdf2), Sequence(Join({
    Field(0x04, salt), Integer({static_cast<uint8_t>(rounds >> 16),
                               static_cast<uint8_t>((rounds >> 8) & 0xff),
                               static_cast<uint8_t>(rounds & 0xff)}),
    Identifier(kHmacSha256)}))}));
  const auto mode = Sequence(Join({Oid(kAes256), Field(0x04, iv)}));
  const auto scheme = Sequence(Join({Oid(kPbes2), Sequence(Join({kdf, mode}))}));
  return {{EncodableValue("key"), EncodableValue(ToPem(
             Sequence(Join({scheme, Field(0x04, cipher)})), "ENCRYPTED PRIVATE KEY"))},
          {EncodableValue("csr"), EncodableValue(ToPem(request, "CERTIFICATE REQUEST"))}};
}

Certificate ParseCertificate(const std::string& pem) {
  const auto bytes = FromPem(pem, "CERTIFICATE");
  Certificate result(CertCreateCertificateContext(kEncoding, bytes.data(), Size(bytes)));
  Require(result != nullptr);
  return result;
}

Key CertificateKey(const Certificate& cert) {
  BCRYPT_KEY_HANDLE key = nullptr;
  Require(CryptImportPublicKeyInfoEx2(X509_ASN_ENCODING, &cert->pCertInfo->SubjectPublicKeyInfo,
                                      0, nullptr, &key) != FALSE);
  return Key(key);
}

Bytes RequestPublic(const std::string& csr, const Key& key) {
  Der root(FromPem(csr, "CERTIFICATE REQUEST"));
  Der request(root.Read(0x30).value);
  root.Finish();
  const auto signed_info = request.Read(0x30);
  Der info(signed_info.value);
  Require(info.SmallInteger() == 0);
  info.Read(0x30);  // Subject.
  Der spki(info.Read(0x30).value);
  ReadIdentifier(spki, kRsa);
  const auto public_key = BitPayload(spki);
  spki.Finish();
  ReadIdentifier(request, kRsaSha256);
  auto signature = BitPayload(request);
  request.Finish();
  Require(public_key == PublicDer(key));
  auto digest = Sha256(signed_info.encoded);
  BCRYPT_PKCS1_PADDING_INFO padding{BCRYPT_SHA256_ALGORITHM};
  Check(BCryptVerifySignature(key.get(), &padding, digest.data(), Size(digest),
                             signature.data(), Size(signature), BCRYPT_PAD_PKCS1));
  return public_key;
}

struct CloseStore {
  void operator()(void* store) const { CertCloseStore(store, 0); }
};
using Store = std::unique_ptr<void, CloseStore>;

struct CloseChainEngine {
  void operator()(void* engine) const { CertFreeCertificateChainEngine(engine); }
};
struct CloseChain {
  void operator()(PCCERT_CHAIN_CONTEXT chain) const { CertFreeCertificateChain(chain); }
};

void VerifyTrust(const Certificate& cert, const std::string& authority,
                 std::string& stage) {
  stage = "authority_bundle";
  Store authorities(CertOpenStore(CERT_STORE_PROV_MEMORY, 0, 0, 0, nullptr));
  Store roots(CertOpenStore(CERT_STORE_PROV_MEMORY, 0, 0, 0, nullptr));
  Require(authorities && roots);
  const std::string marker = "-----END CERTIFICATE-----";
  size_t start = 0;
  bool has_root = false;
  while (true) {
    const auto end = authority.find(marker, start);
    if (end == std::string::npos) break;
    const size_t next = end + marker.size();
    const auto ca = ParseCertificate(authority.substr(start, next - start));
    start = next;
    const bool root = CertCompareCertificateName(X509_ASN_ENCODING,
        &ca->pCertInfo->Issuer, &ca->pCertInfo->Subject) != FALSE;
    Require(CertAddCertificateContextToStore(root ? roots.get() : authorities.get(),
        ca.get(), CERT_STORE_ADD_USE_EXISTING, nullptr) != FALSE);
    has_root = has_root || root;
  }
  Require(has_root && authority.find_first_not_of(" \r\n\t", start) == std::string::npos);

  CERT_CHAIN_ENGINE_CONFIG configuration{};
  configuration.cbSize = sizeof(configuration);
  configuration.hExclusiveRoot = roots.get();
  configuration.dwFlags = CERT_CHAIN_CACHE_ONLY_URL_RETRIEVAL | CERT_CHAIN_DISABLE_AIA;
  stage = "chain_engine";
  HCERTCHAINENGINE engine_handle = nullptr;
  Require(CertCreateCertificateChainEngine(&configuration, &engine_handle) != FALSE);
  std::unique_ptr<void, CloseChainEngine> engine(engine_handle);

  CERT_CHAIN_PARA parameters{};
  parameters.cbSize = sizeof(parameters);
  stage = "build_chain";
  PCCERT_CHAIN_CONTEXT raw_chain = nullptr;
  Require(CertGetCertificateChain(engine.get(), cert.get(), nullptr, authorities.get(),
      &parameters, CERT_CHAIN_CACHE_ONLY_URL_RETRIEVAL | CERT_CHAIN_DISABLE_AIA |
                       CERT_CHAIN_DISABLE_AUTH_ROOT_AUTO_UPDATE,
      nullptr, &raw_chain) != FALSE);
  std::unique_ptr<const CERT_CHAIN_CONTEXT, CloseChain> chain(raw_chain);
  Require(chain != nullptr);
  const DWORD trust_error = chain->TrustStatus.dwErrorStatus;
  if (trust_error != CERT_TRUST_NO_ERROR) {
    stage = "chain_status_" + std::to_string(trust_error);
    Require(false);
  }
}

Bytes Blob(const CRYPT_DATA_BLOB& blob) {
  Require(blob.pbData != nullptr && blob.cbData > 0);
  return Bytes(blob.pbData, blob.pbData + blob.cbData);
}

std::string SubjectCuit(const Certificate& cert) {
  Der encoded(Blob(cert->pCertInfo->Subject));
  Der name(encoded.Read(0x30).value);
  encoded.Finish();
  std::string alias;
  std::string serial;
  while (name.tag() != -1) {
    Der set(name.Read(0x31).value);
    while (set.tag() != -1) {
      Der field(set.Read(0x30).value);
      const auto oid = field.Read(0x06).value;
      if (oid != Bytes{0x55, 4, 3} && oid != Bytes{0x55, 4, 5}) continue;
      const auto tag = field.tag();
      Require(tag == 0x0c || tag == 0x13 || tag == 0x16);
      const auto bytes = field.Read(static_cast<uint8_t>(tag)).value;
      field.Finish();
      auto& value = oid.back() == 3 ? alias : serial;
      Require(value.empty() && !bytes.empty());
      value.assign(bytes.begin(), bytes.end());
      std::transform(value.begin(), value.end(), value.begin(), [](char c) {
        return c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c;
      });
    }
  }
  Require(alias == "arcade" && serial.rfind("cuit", 0) == 0);
  const auto first = serial.find_first_not_of(" \t", 4);
  Require(first != std::string::npos && first > 4);
  const auto cuit = serial.substr(first);
  Require(IsCuit(cuit));
  return cuit;
}

int64_t Expires(const Certificate& cert) {
  const auto time = cert->pCertInfo->NotAfter;
  const uint64_t ticks = (static_cast<uint64_t>(time.dwHighDateTime) << 32) |
                       time.dwLowDateTime;
  return static_cast<int64_t>(ticks / 10000) - 11644473600000LL;
}

Bytes SignCms(const std::string& pem, const std::string& private_pem,
              const std::string& password, const Bytes& content) {
  const auto cert = ParseCertificate(pem);
  Algorithm rsa(BCRYPT_RSA_ALGORITHM);
  std::string stage;
  const auto key = ImportPrivate(rsa, private_pem, password, stage);
  Require(PublicDer(key) == PublicDer(CertificateKey(cert)));

  const auto data_oid = Oid({0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 7, 1});
  const auto signed_oid = Oid({0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 7, 2});
  const auto content_type = Oid({0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 9, 3});
  const auto digest_type = Oid({0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 9, 4});
  auto type_attribute = Sequence(Join({content_type, Field(0x31, data_oid)}));
  auto digest_attribute = Sequence(Join({digest_type, Field(0x31, Field(0x04, Sha256(content)))}));
  if (digest_attribute < type_attribute) std::swap(digest_attribute, type_attribute);
  const auto attributes = Join({type_attribute, digest_attribute});
  const auto version = Integer({1});
  const auto issuer = Blob(cert->pCertInfo->Issuer);
  auto serial = Blob(cert->pCertInfo->SerialNumber);
  std::reverse(serial.begin(), serial.end());
  const auto signer = Sequence(Join({version, Sequence(Join({issuer, Integer(serial)})),
      Identifier(kSha256), Field(0xa0, attributes), Identifier(kRsa),
      Field(0x04, Signed(key, Field(0x31, attributes)))}));
  const auto certificate_der = Bytes(cert->pbCertEncoded,
                                     cert->pbCertEncoded + cert->cbCertEncoded);
  const auto signed_data = Sequence(Join({version, Field(0x31, Identifier(kSha256)),
      Sequence(Join({data_oid, Field(0xa0, Field(0x04, content))})),
      Field(0xa0, certificate_der), Field(0x31, signer)}));
  return Sequence(Join({signed_oid, Field(0xa0, signed_data)}));
}

template <typename T>
const T* Arg(const EncodableMap& args, const char* name) {
  const auto it = args.find(EncodableValue(name));
  return it == args.end() ? nullptr : std::get_if<T>(&it->second);
}

const std::string& Text(const EncodableMap& args, const char* name) {
  const auto* value = Arg<std::string>(args, name);
  Require(value != nullptr);
  return *value;
}

EncodableValue RunArcaCrypto(const std::string& method, const EncodableMap& args,
                             std::string& stage) {
  if (method == "generate") {
    return EncodableValue(Generate(Text(args, "cuit"), Text(args, "passphrase")));
  }
  if (method == "sign") {
    const auto* content = Arg<Bytes>(args, "content");
    Require(content != nullptr);
    return EncodableValue(SignCms(Text(args, "pem"), Text(args, "key"),
                                  Text(args, "passphrase"), *content));
  }
  stage = "certificate_pem";
  const auto cert = ParseCertificate(Text(args, "pem"));
  stage = "certificate_public_key";
  const auto public_key = CertificateKey(cert);
  if (method == "matches") {
    RequestPublic(Text(args, "csr"), public_key);
    return EncodableValue(true);
  }

  VerifyTrust(cert, Text(args, "authority"), stage);
  stage = "certificate_subject";
  const auto cuit = SubjectCuit(cert);
  const auto* expected = Arg<std::string>(args, "cuit");
  Require(expected == nullptr || *expected == cuit);
  stage = "csr_signature_or_public_key";
  const auto expected_key = RequestPublic(Text(args, "csr"), public_key);
  stage = "private_key_import";
  Algorithm rsa(BCRYPT_RSA_ALGORITHM);
  const auto key = ImportPrivate(rsa, Text(args, "key"), Text(args, "passphrase"), stage);
  stage = "private_key_match";
  Require(PublicDer(key) == expected_key);
  return EncodableValue(EncodableMap{
      {EncodableValue("cuit"), EncodableValue(cuit)},
      {EncodableValue("expires"), EncodableValue(Expires(cert))}});
}

}  // namespace

struct ArcaCryptoChannel::State {
  using Reply = std::unique_ptr<flutter::MethodResult<EncodableValue>>;

  struct Job {
    std::string method;
    EncodableMap arguments;
    Reply reply;
  };
  struct Completion {
    Reply reply;
    EncodableValue value;
    bool failed;
  };

  State(flutter::BinaryMessenger* messenger, HWND hwnd)
      : window(hwnd),
        channel(messenger, "arcade/windows_crypto", &flutter::StandardMethodCodec::GetInstance()),
        worker([this] { Work(); }) {
    channel.SetMethodCallHandler(
        [this](const flutter::MethodCall<EncodableValue>& call, Reply reply) {
          const auto& method = call.method_name();
          if (method != "generate" && method != "validate" && method != "matches" &&
              method != "sign") {
            reply->NotImplemented();
            return;
          }
          const auto* args = call.arguments() == nullptr
              ? nullptr : std::get_if<EncodableMap>(call.arguments());
          if (!args) {
            reply->Error("invalid_arguments");
            return;
          }
          {
            std::lock_guard guard(mutex);
            jobs.push_back({method, *args, std::move(reply)});
          }
          ready.notify_one();
        });
  }

  ~State() {
    channel.SetMethodCallHandler(nullptr);
    {
      std::lock_guard guard(mutex);
      stopping = true;
    }
    ready.notify_one();
    worker.join();
  }

  void Work() {
    while (true) {
      Job job;
      {
        std::unique_lock lock(mutex);
        ready.wait(lock, [this] { return stopping || !jobs.empty(); });
        if (stopping) return;
        job = std::move(jobs.front());
        jobs.pop_front();
      }
      Completion completed{std::move(job.reply), EncodableValue(), false};
      std::string stage;
      try {
        completed.value = RunArcaCrypto(job.method, job.arguments, stage);
      } catch (...) {
        if (job.method == "matches") {
          completed.value = EncodableValue(false);
        } else if (job.method == "validate") {
          completed.value = EncodableValue(EncodableMap{
              {EncodableValue("validation_stage"), EncodableValue(stage)}});
        } else {
          completed.failed = true;
        }
      }
      // Flutter results are sent on the window thread.
      {
        std::lock_guard guard(mutex);
        completions.push_back(std::move(completed));
      }
      PostMessageW(window, ArcaCryptoChannel::kCompletionMessage, 0, 0);
    }
  }

  void Drain() {
    std::deque<Completion> completed;
    {
      std::lock_guard guard(mutex);
      completed.swap(completions);
    }
    for (auto& item : completed) {
      if (item.failed) {
        item.reply->Error("arca_crypto_failed");
      } else {
        item.reply->Success(item.value);
      }
    }
  }

  HWND window;
  flutter::MethodChannel<EncodableValue> channel;
  std::mutex mutex;
  std::condition_variable ready;
  bool stopping = false;
  std::deque<Job> jobs;
  std::deque<Completion> completions;
  std::thread worker;
};

ArcaCryptoChannel::ArcaCryptoChannel(flutter::BinaryMessenger* messenger, HWND window)
    : state_(std::make_unique<State>(messenger, window)) {}
ArcaCryptoChannel::~ArcaCryptoChannel() = default;
void ArcaCryptoChannel::Drain() { state_->Drain(); }
