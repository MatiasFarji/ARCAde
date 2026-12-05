import 'dart:typed_data';

import 'package:arca_client/arca_client.dart';
import 'package:flutter/foundation.dart';

import 'package:billing_domain/billing_domain.dart';

import 'invoice_index.dart';
import 'email_templates.dart';
import 'invoice_pdf.dart';

enum ConnectionStatus { unlinked, linked, offline, blocked }

final class WorkspaceConnection {
  const WorkspaceConnection(
    this.status, {
    this.account,
    this.message,
    this.canDisconnect = false,
  });

  final ConnectionStatus status;
  final String? account;
  final String? message;
  final bool canDisconnect;

  bool get allowsEdits =>
      status == ConnectionStatus.linked || status == ConnectionStatus.offline;
}

enum SyncUnit {
  seconds('Segundos', 1),
  minutes('Minutos', 60),
  hours('Horas', 3600),
  days('Días', 86400);

  const SyncUnit(this.label, this.secondsPerUnit);
  final String label;
  final int secondsPerUnit;
}

typedef SyncInterval = ({int amount, SyncUnit unit});
const defaultSyncInterval = (amount: 30, unit: SyncUnit.seconds);

abstract interface class DriveDiagnosticsWorkspace {
  Future<List<({String path, bool folder})>> driveInventory();
}

const unidentifiedFinalConsumer = Client(
  id: 'unidentified-final-consumer',
  name: 'Consumidor final',
);

const finalConsumerIdentificationMessage =
    r'Para un total de $10.000.000 o más, identificá al consumidor final antes de emitir.';

typedef InvoiceIssueResult = ({String message, IssuedInvoice? invoice});

abstract interface class TemplateWorkspace {
  Future<List<DocumentTemplate>> templates();
  Future<void> saveTemplate(DocumentTemplate template);
  Future<void> deleteTemplate(String id);
}

abstract interface class GoogleBrowserAuthorization {
  ValueListenable<Uri?> get pendingGoogleAuthorization;
}

abstract interface class GmailWorkspace {
  Future<String?> gmailSender();
  Future<void> configureGmail(String sender);
  Future<void> disconnectGmail();
  Future<Client?> invoiceEmailClient(IssuedInvoice invoice);
  Future<void> sendInvoiceEmail(
    IssuedInvoice invoice, {
    required String address,
    String subject = '',
    String body = '',
    DocumentTemplate? template,
  });
}

abstract interface class AuthorizationBackupWorkspace {
  Future<({bool arca, bool whatsapp})> authorizationBackups();
  Future<void> deleteArcaAuthorizationBackup();
  Future<void> deleteWhatsAppAuthorizationBackup();
}

abstract interface class WhatsAppPairingWorkspace {
  Future<String?> pairedWhatsAppAddress();
  Future<void> saveWhatsAppPairing(String address, String credentials, {bool backupToDrive = true});
  Future<void> unlinkWhatsApp();
  Future<void> clearLocalWhatsAppPairing();
}

abstract interface class InvoiceContactWorkspace {
  Future<Client?> invoiceContact(IssuedInvoice invoice);
}

String? normalizeWhatsAppPhone(String? input) {
  final phone = input?.trim().replaceAll(RegExp(r'[\s()-]'), '') ?? '';
  final international = phone.startsWith('00')
      ? '+${phone.substring(2)}'
      : phone;
  return RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(international)
      ? international
      : null;
}

abstract interface class WhatsAppWorkspace implements InvoiceContactWorkspace {
  bool get whatsappConfigured;
  Future<void> sendInvoiceWhatsApp(
    IssuedInvoice invoice, {
    required String phone,
    String markdown = '',
    DocumentTemplate? template,
  });
}

abstract interface class WorkspaceModeTransition {
  Future<void> finishBackgroundWork();
}

abstract interface class Workspace implements DraftRepository {
  bool get isConfigured;
  PadronService? get padron;
  Future<WorkspaceConnection> restore();
  Future<WorkspaceConnection> connect();
  Future<WorkspaceConnection> disconnect();
  Future<List<Client>> clients();
  Future<void> addClient(Client client);
  Future<void> updateClient(Client client);
  Future<void> deleteClient(String id);
  Future<List<List<String>>> clientGroups();
  Future<Map<String, String>> clientGroupNames();
  Future<void> addClientGroup(List<String> path);
  Future<List<Product>> products();
  Future<void> addProduct(
    String description,
    Money price,
    String? sku, {
    String? groupId,
  });
  Future<Map<String, String>> productGroups();
  Future<void> addProductGroup(String name);
  Future<void> updateProduct(Product product);
  Future<void> deleteProduct(String id);
  Future<InvoiceIndex> syncInvoices();
  Future<InvoiceIndex> cachedInvoices();
  Future<void> syncCatalogs();
  Future<SyncInterval> readSyncInterval();
  Future<void> saveSyncInterval(SyncInterval interval);
  Future<Uint8List> invoicePdf(IssuedInvoice invoice);
  Future<InvoiceLogo?> invoiceLogo();
  Future<void> setInvoiceLogo(InvoiceLogo? logo);
  Future<PreparedCreditNote> prepareCreditNote(IssuedInvoice invoice);
  Future<CreditBalanceSnapshot> creditBalances();
  Future<List<int>> billingPointsOfSale({bool monotributeOnly = false});
  Future<int> arcadeBillingPoint();
  Future<bool> invoicesRequireVat();
  Future<ReceiverVatSelection> invoiceCVat(
    String? taxId, {
    CreditNoteReference? creditNoteFor,
  });
  Future<({String address, String saleTerms})> invoiceReceiverDetails(
    Client client,
  );
  Future<bool> hasIssuerDetails();
  Future<InvoiceIssueResult> issueInvoiceC(
    InvoiceDraft draft,
    InvoiceCDetails details, {
    int? monthOffset,
  });
  Future<ArcaCertificateStatus?> checkArcaCertificate();
  Future<Uri> configureArcaCertificate(
    String cuit,
    String password, {
    bool backupToDrive = true,
    SelectArcaPointOfSale? selectPointOfSale,
    ConfirmIssuerDetails? confirmIssuerDetails,
  });
  Future<void> editIssuerDetails(
    ConfirmIssuerDetails confirm,
    RequestArcaPassword requestPassword,
  );
  Future<int?> configureArcaPointOfSale(
    String cuit,
    String password,
    SelectArcaPointOfSale select,
  );
  Future<Uint8List> exportDriveBackup();
  Future<void> importDriveBackup(Uint8List bytes);
  Future<void> clearLocalCsv();
  Future<Uint8List> exportArcaCertificate();
  Future<void> removeArcaCertificate();
  Future<int> pendingCount();
}

typedef RequestArcaPassword = Future<void> Function(
  String cuit,
  Future<void> Function(String password) signIn,
);

typedef IssuerDetails = ({String activityStart, String grossIncome});
typedef ConfirmIssuerDetails = Future<IssuerDetails?> Function(
  IssuerDetails suggestion,
);

typedef ArcaCertificateStatus = ({String cuit, DateTime expiresAt});
typedef CreditBalanceSnapshot = ({
  String issuer,
  Map<CreditNoteReference, BigInt?> totals,
  Set<int> invoiceTypes,
});
const invoiceSaleTerms = [
  'Contado',
  'Tarjeta de Débito',
  'Tarjeta de Crédito',
  'Cuenta Corriente',
  'Cheque',
  'Ticket',
  'Otra',
];

String invoiceSaleTermsOrDefault(String? value) =>
    invoiceSaleTerms.contains(value) ? value! : invoiceSaleTerms.first;

typedef InvoiceCDetails = ({
  int vatId,
  InvoiceVatRate? vatRate,
  int concept,
  String issuedOn,
  InvoiceCServicePeriod? period,
  String receiverAddress,
  String saleTerms,
});

typedef PreparedCreditNote = ({InvoiceDraft draft, InvoiceCDetails details});

final class WorkspaceFailure implements Exception {
  const WorkspaceFailure(this.message, {this.httpStatus});
  final String message;
  final int? httpStatus;
}

String invoiceIssueLabel(int documentType) => switch (documentType) {
  1 => 'Factura A',
  6 => 'Factura B',
  3 => 'Nota de crédito A',
  8 => 'Nota de crédito B',
  13 => 'Nota de crédito C',
  _ => 'Factura C',
};

BigInt invoiceFiscalLinePrice(
  BigInt cents,
  InvoiceVatRate? rate,
  int? documentType, {
  required bool inclusive,
}) {
  if (rate == null || !const {1, 3, 6, 8}.contains(documentType)) return cents;
  final split = rate.split(cents, inclusive: inclusive);
  return documentType == 1 || documentType == 3
      ? split.net
      : split.net + split.tax;
}
