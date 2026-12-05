import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:billing_domain/billing_domain.dart';
import 'package:crypto/crypto.dart';

import 'email_templates.dart';
import 'invoice_index.dart';
import 'workspace.dart';

abstract interface class WorkspaceProfiles {
  String? get activeProfile;
  List<String> get profiles;
  Future<bool> requiresProfilePassword(String cuit);
  Future<WorkspaceConnection> changeProfilePassword(
    String cuit,
    String current,
    String replacement,
  );
  Future<WorkspaceConnection> deleteProfile(String cuit, String password);
  Future<WorkspaceConnection> switchProfile(String cuit, String password);
  Future<WorkspaceConnection> createProfile(String cuit, String password);
}

abstract interface class StartupProfilePreferences {
  String? get defaultProfile;
  Future<String?> loadDefaultProfile();

  /// UI actions supply the password, including an empty one for open profiles.
  Future<void> saveDefaultProfile(String cuit, {String? password});
}

abstract interface class StartupProfileCache {
  Future<LocalStartupProfile?> readStartupProfile();
}

final class LocalStartupProfile {
  LocalStartupProfile({
    required this.cuit,
    required InvoiceIndex index,
    required Future<List<Client>> Function() loadClients,
    required Future<List<List<String>>> Function() loadGroups,
    required Future<List<Product>> Function() loadProducts,
    required Future<List<InvoiceDraft>> Function() loadDrafts,
    required Future<List<DocumentTemplate>> Function() loadTemplates,
  }) : invoices = Future.value(index),
       _loadClients = loadClients,
       _loadGroups = loadGroups,
       _loadProducts = loadProducts,
       _loadDrafts = loadDrafts,
       _loadTemplates = loadTemplates;

  final String cuit;
  final Future<InvoiceIndex> invoices;
  final Future<List<Client>> Function() _loadClients;
  final Future<List<List<String>>> Function() _loadGroups;
  final Future<List<Product>> Function() _loadProducts;
  final Future<List<InvoiceDraft>> Function() _loadDrafts;
  final Future<List<DocumentTemplate>> Function() _loadTemplates;

  late final clients = _loadClients();
  late final groups = _loadGroups();
  late final products = _loadProducts();
  late final drafts = _loadDrafts();
  late final templates = _loadTemplates();

  Future<(List<Client>, List<Product>)> loadBillingCatalog() async =>
      (await clients, await products);
}

bool isProfileCuit(String value) => RegExp(r'^[0-9]{11}$').hasMatch(value);

final class ProfilePassword {
  static const _rounds = 600000;

  static Future<String> create(String password) async {
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final digest = await Isolate.run(() => _derive(password, salt));
    return '1.${base64Url.encode(salt)}.${base64Url.encode(digest)}';
  }

  static Future<bool> matches(String password, String verifier) async {
    final fields = verifier.split('.');
    if (fields.length != 3 || fields.first != '1') return false;
    try {
      final salt = base64Url.decode(fields[1]);
      final expected = base64Url.decode(fields[2]);
      if (salt.length != 16 || expected.length != 32) return false;
      final actual = await Isolate.run(() => _derive(password, salt));
      var difference = 0;
      for (var i = 0; i < expected.length; i++) {
        difference |= actual[i] ^ expected[i];
      }
      return difference == 0;
    } on FormatException {
      return false;
    }
  }

  static Uint8List _derive(String password, List<int> salt) {
    final hmac = Hmac(sha256, utf8.encode(password));
    var block = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final derived = Uint8List.fromList(block);
    for (var round = 1; round < _rounds; round++) {
      block = hmac.convert(block).bytes;
      for (var i = 0; i < derived.length; i++) {
        derived[i] ^= block[i];
      }
    }
    return derived;
  }
}
