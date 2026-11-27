// Keep the native function names for comparison with libcrypto's headers.
// ignore_for_file: non_constant_identifier_names

import 'dart:ffi';

final class OpenSslBindings {
  OpenSslBindings(this.library);

  final DynamicLibrary library;

  late final BIO_new_mem_buf = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Int),
        Pointer<Void> Function(Pointer<Void>, int)
      >('BIO_new_mem_buf');
  late final BIO_s_mem = library
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'BIO_s_mem',
      );
  late final BIO_new = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('BIO_new');
  late final BIO_free = library
      .lookupFunction<Int Function(Pointer<Void>), int Function(Pointer<Void>)>(
        'BIO_free',
      );
  late final BIO_read = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>, Int),
        int Function(Pointer<Void>, Pointer<Void>, int)
      >('BIO_read');
  late final BIO_ctrl_pending = library
      .lookupFunction<
        Size Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('BIO_ctrl_pending');
  late final PEM_read_bio_X509 = library
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
        ),
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
        )
      >('PEM_read_bio_X509');
  late final PEM_read_bio_X509_REQ = library
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
        ),
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
        )
      >('PEM_read_bio_X509_REQ');
  late final PEM_read_bio_PrivateKey = library
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
        ),
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
        )
      >('PEM_read_bio_PrivateKey');
  late final X509_free = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('X509_free');
  late final X509_REQ_free = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('X509_REQ_free');
  late final EVP_PKEY_free = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('EVP_PKEY_free');
  late final EVP_PKEY_eq = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)
      >('EVP_PKEY_eq');
  late final X509_get0_pubkey = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('X509_get0_pubkey');
  late final X509_REQ_get0_pubkey = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('X509_REQ_get0_pubkey');
  late final X509_STORE_new = library
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'X509_STORE_new',
      );
  late final X509_STORE_free = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('X509_STORE_free');
  late final X509_STORE_add_cert = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)
      >('X509_STORE_add_cert');
  late final X509_STORE_CTX_new = library
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'X509_STORE_CTX_new',
      );
  late final X509_STORE_CTX_free = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('X509_STORE_CTX_free');
  late final X509_STORE_CTX_init = library
      .lookupFunction<
        Int Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
        ),
        int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>)
      >('X509_STORE_CTX_init');
  late final X509_verify_cert = library
      .lookupFunction<Int Function(Pointer<Void>), int Function(Pointer<Void>)>(
        'X509_verify_cert',
      );
  late final X509_REQ_verify = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)
      >('X509_REQ_verify');
  late final X509_get_subject_name = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('X509_get_subject_name');
  late final X509_NAME_get_text_by_NID = library
      .lookupFunction<
        Int Function(Pointer<Void>, Int, Pointer<Void>, Int),
        int Function(Pointer<Void>, int, Pointer<Void>, int)
      >('X509_NAME_get_text_by_NID');
  late final X509_NAME_get_index_by_NID = library
      .lookupFunction<
        Int Function(Pointer<Void>, Int, Int),
        int Function(Pointer<Void>, int, int)
      >('X509_NAME_get_index_by_NID');
  late final X509_get0_notAfter = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('X509_get0_notAfter');
  late final ASN1_TIME_print = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)
      >('ASN1_TIME_print');
  late final CMS_sign = library
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          UnsignedInt,
        ),
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          int,
        )
      >('CMS_sign');
  late final CMS_ContentInfo_free = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('CMS_ContentInfo_free');
  late final i2d_CMS_bio = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)
      >('i2d_CMS_bio');
  late final EVP_PKEY_CTX_new_id = library
      .lookupFunction<
        Pointer<Void> Function(Int, Pointer<Void>),
        Pointer<Void> Function(int, Pointer<Void>)
      >('EVP_PKEY_CTX_new_id');
  late final EVP_PKEY_CTX_free = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('EVP_PKEY_CTX_free');
  late final EVP_PKEY_keygen_init = library
      .lookupFunction<Int Function(Pointer<Void>), int Function(Pointer<Void>)>(
        'EVP_PKEY_keygen_init',
      );
  late final EVP_PKEY_CTX_set_rsa_keygen_bits = library
      .lookupFunction<
        Int Function(Pointer<Void>, Int),
        int Function(Pointer<Void>, int)
      >('EVP_PKEY_CTX_set_rsa_keygen_bits');
  late final EVP_PKEY_keygen = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Pointer<Void>>),
        int Function(Pointer<Void>, Pointer<Pointer<Void>>)
      >('EVP_PKEY_keygen');
  late final EVP_aes_256_cbc = library
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'EVP_aes_256_cbc',
      );
  late final EVP_sha256 = library
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'EVP_sha256',
      );
  late final PEM_write_bio_PKCS8PrivateKey = library
      .lookupFunction<
        Int Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Int,
          Pointer<Void>,
          Pointer<Void>,
        ),
        int Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          int,
          Pointer<Void>,
          Pointer<Void>,
        )
      >('PEM_write_bio_PKCS8PrivateKey');
  late final X509_REQ_new = library
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'X509_REQ_new',
      );
  late final X509_REQ_set_version = library
      .lookupFunction<
        Int Function(Pointer<Void>, Long),
        int Function(Pointer<Void>, int)
      >('X509_REQ_set_version');
  late final X509_REQ_set_pubkey = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)
      >('X509_REQ_set_pubkey');
  late final X509_REQ_get_subject_name = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('X509_REQ_get_subject_name');
  late final X509_NAME_add_entry_by_txt = library
      .lookupFunction<
        Int Function(
          Pointer<Void>,
          Pointer<Void>,
          Int,
          Pointer<Void>,
          Int,
          Int,
          Int,
        ),
        int Function(
          Pointer<Void>,
          Pointer<Void>,
          int,
          Pointer<Void>,
          int,
          int,
          int,
        )
      >('X509_NAME_add_entry_by_txt');
  late final X509_REQ_sign = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
      >('X509_REQ_sign');
  late final PEM_write_bio_X509_REQ = library
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)
      >('PEM_write_bio_X509_REQ');
  late final ERR_clear_error = library
      .lookupFunction<Void Function(), void Function()>('ERR_clear_error');
}
