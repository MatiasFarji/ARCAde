import 'package:billing_domain/billing_domain.dart';

import 'src/soap_client.dart' show ArcaEnvironment;

export 'src/soap_client.dart'
    show ArcaEnvironment, ArcaProtocolException, ArcaSoapClient, ArcaXmlElement;
export 'src/soap_contract.dart';
export 'src/wsaa.dart';
export 'src/fiscal_services.dart';
export 'src/padron.dart';
export 'src/point_of_sale.dart';

abstract interface class CertificateStore {
  /// Reference to credentials managed by a platform secure store or gateway.
  Future<String?> credentialReference(ArcaEnvironment environment);
}

final class FiscalRequestId {
  const FiscalRequestId({
    required this.issuer,
    required this.pointOfSale,
    required this.documentType,
    required this.number,
  });

  final String issuer;
  final int pointOfSale;
  final int documentType;
  final int number;

  FiscalSeries get series =>
      (issuer: issuer, pointOfSale: pointOfSale, documentType: documentType);
}

typedef FiscalSeries = ({String issuer, int pointOfSale, int documentType});

final class IssuedInvoice {
  const IssuedInvoice({
    required this.id,
    required this.cae,
    required this.customer,
    required this.total,
    this.simulated = false,
    this.issuedAt,
    this.receiverTaxId,
  });

  final FiscalRequestId id;
  final String cae;
  final String customer;
  final Money total;
  final bool simulated;
  final DateTime? issuedAt;
  final String? receiverTaxId;

  String get key =>
      '${id.issuer}/${id.pointOfSale}/${id.documentType}/${id.number}';

  String get formattedNumber =>
      '${id.pointOfSale.toString().padLeft(5, '0')}-'
      '${id.number.toString().padLeft(8, '0')}';
}

enum AuthorizationResult { authorized, outOfSequence, uncertain }

abstract interface class FiscalAuthorizationService {
  Future<int> lastAuthorized(FiscalSeries series);
  Future<({AuthorizationResult result, IssuedInvoice? invoice})> authorize(
    FiscalRequestId id,
    InvoiceDraft draft,
  );
  Future<IssuedInvoice?> recoverAuthorization(
    FiscalRequestId id,
    InvoiceDraft draft,
  );
}

final class SimulatedFiscalAuthorization implements FiscalAuthorizationService {
  final _last = <FiscalSeries, int>{};
  final _issued = <(FiscalSeries, int), (InvoiceDraft, IssuedInvoice)>{};

  @override
  Future<int> lastAuthorized(FiscalSeries series) async => _last[series] ?? 0;

  @override
  Future<({AuthorizationResult result, IssuedInvoice? invoice})> authorize(
    FiscalRequestId id,
    InvoiceDraft draft,
  ) async {
    final previous = _issued[(id.series, id.number)];
    if (previous != null && identical(previous.$1, draft)) {
      return (result: AuthorizationResult.authorized, invoice: previous.$2);
    }
    if (id.number != (_last[id.series] ?? 0) + 1) {
      return (result: AuthorizationResult.outOfSequence, invoice: null);
    }
    final invoice = IssuedInvoice(
      id: id,
      cae: 'SIM-${id.number}',
      customer: draft.client.name,
      total: draft.subtotal,
      simulated: true,
    );
    _last[id.series] = id.number;
    _issued[(id.series, id.number)] = (draft, invoice);
    return (result: AuthorizationResult.authorized, invoice: invoice);
  }

  @override
  Future<IssuedInvoice?> recoverAuthorization(
    FiscalRequestId id,
    InvoiceDraft draft,
  ) async {
    final issued = _issued[(id.series, id.number)];
    return issued != null && identical(issued.$1, draft) ? issued.$2 : null;
  }
}

abstract interface class BillingService {
  bool get simulated;
  Future<InvoiceStatus> submit(FiscalRequestId id, InvoiceDraft draft);
  Future<InvoiceStatus> recover(FiscalRequestId id);
}

/// A submitted request appears to time out. Recovery resolves it in memory.
/// This adapter never makes network calls or generates fiscal credentials.
final class DemoBillingService implements BillingService {
  final Set<(String, int, int, int)> _received = {};

  @override
  bool get simulated => true;

  @override
  Future<InvoiceStatus> submit(FiscalRequestId id, InvoiceDraft draft) async {
    _received.add(_key(id));
    return InvoiceStatus.uncertain;
  }

  @override
  Future<InvoiceStatus> recover(FiscalRequestId id) async =>
      _received.contains(_key(id))
      ? InvoiceStatus.authorized
      : InvoiceStatus.uncertain;

  (String, int, int, int) _key(FiscalRequestId id) =>
      (id.issuer, id.pointOfSale, id.documentType, id.number);
}
