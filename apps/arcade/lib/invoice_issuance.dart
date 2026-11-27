import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';

import 'invoice_index.dart';

enum IssuanceOutcome {
  published,
  pendingPublication,
  numberUnavailable,
  uncertain,
}

abstract interface class InvoiceRegistry {
  Future<void> append(IssuedInvoice invoice);
  Future<List<IssuedInvoice>> read();
}

final class DemoInvoiceRegistry implements InvoiceRegistry {
  final _invoices = <String, IssuedInvoice>{};

  @override
  Future<void> append(IssuedInvoice invoice) async {
    _invoices.putIfAbsent(invoice.key, () => invoice);
  }

  @override
  Future<List<IssuedInvoice>> read() async => _invoices.values.toList();
}

/// Coordinates authorization and publication independently of platform or UI.
final class InvoiceIssuance {
  InvoiceIssuance({
    required this.fiscal,
    required this.registry,
    required this.series,
    this.retryDelay = const Duration(seconds: 2),
  });

  final FiscalAuthorizationService fiscal;
  final InvoiceRegistry registry;
  final FiscalSeries series;
  final Duration retryDelay;

  final _sending = <InvoiceDraft, Future<IssuanceOutcome>>{};
  final _attempts = <InvoiceDraft, FiscalRequestId>{};
  final _confirmed = <InvoiceDraft, IssuedInvoice>{};
  final _pending = <String, IssuedInvoice>{};
  final _publishing = <String, Future<bool>>{};

  bool isAuthorized(InvoiceDraft draft) => _confirmed.containsKey(draft);

  Future<IssuanceOutcome> issue(InvoiceDraft draft) =>
      _sending[draft] ??= _issue(draft).whenComplete(() {
        _sending.remove(draft);
      });

  Future<IssuanceOutcome> _issue(InvoiceDraft draft) async {
    if (_confirmed[draft] case final invoice?) {
      return _pending.containsKey(invoice.key)
          ? IssuanceOutcome.pendingPublication
          : IssuanceOutcome.published;
    }

    if (_attempts[draft] case final id?) {
      final recovered = await fiscal.recoverAuthorization(id, draft);
      return recovered == null
          ? IssuanceOutcome.uncertain
          : _confirm(draft, recovered);
    }

    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt != 0) await Future<void>.delayed(retryDelay);
      final number = await fiscal.lastAuthorized(series) + 1;
      final id = FiscalRequestId(
        issuer: series.issuer,
        pointOfSale: series.pointOfSale,
        documentType: series.documentType,
        number: number,
      );
      _attempts[draft] = id;
      final response = await fiscal.authorize(id, draft);
      switch (response.result) {
        case AuthorizationResult.authorized:
          return _confirm(draft, response.invoice!);
        case AuthorizationResult.outOfSequence:
          _attempts.remove(draft);
        case AuthorizationResult.uncertain:
          final recovered = await fiscal.recoverAuthorization(id, draft);
          return recovered == null
              ? IssuanceOutcome.uncertain
              : _confirm(draft, recovered);
      }
    }
    return IssuanceOutcome.numberUnavailable;
  }

  Future<IssuanceOutcome> _confirm(
    InvoiceDraft draft,
    IssuedInvoice invoice,
  ) async {
    _attempts.remove(draft);
    _confirmed[draft] = invoice;
    _pending[invoice.key] = invoice;
    return await _publish(invoice)
        ? IssuanceOutcome.published
        : IssuanceOutcome.pendingPublication;
  }

  Future<bool> _publish(IssuedInvoice invoice) =>
      _publishing[invoice.key] ??= _append(invoice).whenComplete(() {
        _publishing.remove(invoice.key);
      });

  Future<bool> _append(IssuedInvoice invoice) async {
    try {
      await registry.append(invoice);
    } on Exception {
      return false;
    }
    _pending.remove(invoice.key);
    return true;
  }

  Future<List<IssuedInvoice>> refresh() async {
    final remote = {
      for (final invoice in await registry.read()) invoice.key: invoice,
    };
    for (final invoice in _pending.values.toList()) {
      if (remote.containsKey(invoice.key)) {
        _pending.remove(invoice.key);
      } else if (await _publish(invoice)) {
        remote[invoice.key] = invoice;
      }
    }
    return remote.values.toList()..sort(compareIssuedInvoices);
  }
}
