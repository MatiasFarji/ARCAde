import 'dart:typed_data';

final class Money {
  Money._(this.cents);
  final BigInt cents;

  factory Money.fromCents(BigInt cents) => Money._(cents);

  static Money? tryParse(String input) {
    final cents = _parseUnits(input, 2, 9);
    return cents == null ? null : Money._(cents);
  }

  Money times(Quantity quantity) {
    final product = cents * quantity.thousandths;
    final divisor = BigInt.from(1000);
    // Round each line to cents, with half cents rounding up.
    return Money._((product + BigInt.from(500)) ~/ divisor);
  }

  Money operator +(Money other) => Money._(cents + other.cents);

  String get display {
    final divisor = BigInt.from(100);
    final whole = (cents ~/ divisor).toString();
    final remainder = (cents % divisor).toString().padLeft(2, '0');
    return '\$ $whole,$remainder';
  }
}

final class Quantity {
  Quantity._(this.thousandths);
  final BigInt thousandths;

  static Quantity? tryParse(String input) {
    final units = _parseUnits(input, 3, 6);
    return units == null || units == BigInt.zero ? null : Quantity._(units);
  }
}

BigInt? _parseUnits(String input, int scale, int maxWholeDigits) {
  final value = input.trim();
  final pattern = RegExp(
    '^([0-9]{1,$maxWholeDigits})(?:[.,]([0-9]{1,$scale}))?\$',
  );
  final match = pattern.firstMatch(value);
  if (match == null) return null;
  final fractional = (match[2] ?? '').padRight(scale, '0');
  return BigInt.parse('${match[1]}$fractional');
}

enum ClientGender { masculine, feminine }

enum ClientPersonType { individual, company }

final class Client {
  const Client({
    required this.id,
    required this.name,
    this.firstName,
    this.lastName,
    this.personType,
    this.taxId,
    this.address,
    this.email,
    this.mobile,
    this.gender,
    this.title,
    this.timeZone,
    this.group = const [],
  });
  final String id;
  final String name;
  final String? firstName;
  final String? lastName;
  final ClientPersonType? personType;
  final String? taxId;
  final String? address;
  final String? email;
  final String? mobile;
  final ClientGender? gender;
  final String? title;
  final String? timeZone;
  final List<String> group;
}

final class Product {
  const Product({
    required this.id,
    required this.description,
    required this.unitPrice,
    this.sku,
    this.groupId,
    this.groupName,
  });

  final String id;
  final String description;
  final Money unitPrice;
  final String? sku;
  final String? groupId;
  final String? groupName;
}

final class InvoiceItem {
  const InvoiceItem({
    required this.description,
    required this.quantity,
    required this.unitPrice,
    this.productId,
    this.sku,
    this.updateCatalogPrice = true,
  });

  final String description;
  final Quantity quantity;
  final Money unitPrice;
  final String? productId;
  final String? sku;
  final bool updateCatalogPrice;

  Money get subtotal => unitPrice.times(quantity);
}

typedef CreditNoteReference = ({int documentType, int pointOfSale, int number});

const creditNoteTypes = {1: 3, 6: 8, 11: 13};
const creditSourceTypes = {3: 1, 8: 6, 13: 11};

String formattedCreditReference(int pointOfSale, int number) =>
    '${pointOfSale.toString().padLeft(6, '0')}-${number.toString().padLeft(8, '0')}';

final class InvoiceDraft {
  InvoiceDraft({
    required this.client,
    required String description,
    required Quantity quantity,
    required Money unitPrice,
    String? productId,
    String? sku,
    this.templateId,
    this.templateVersion,
    this.creditNoteFor,
  }) : localId = null,
       _firstItem = InvoiceItem(
         description: description,
         quantity: quantity,
         unitPrice: unitPrice,
         productId: productId,
         sku: sku,
       ),
       _otherItems = const [];

  InvoiceDraft.withItems({
    required this.client,
    required List<InvoiceItem> items,
    this.templateId,
    this.templateVersion,
    this.localId,
    this.creditNoteFor,
  }) : _firstItem = items.first,
       _otherItems = List.unmodifiable(items.skip(1));

  final String? localId;
  final CreditNoteReference? creditNoteFor;
  final Client client;
  final InvoiceItem _firstItem;
  final List<InvoiceItem> _otherItems;
  final String? templateId;
  final String? templateVersion;

  List<InvoiceItem> get items => [_firstItem, ..._otherItems];
  String get description => _firstItem.description;
  Quantity get quantity => _firstItem.quantity;
  Money get unitPrice => _firstItem.unitPrice;

  Money get subtotal => _otherItems.fold(
    _firstItem.subtotal,
    (total, item) => total + item.subtotal,
  );
}

abstract interface class DraftRepository {
  Future<List<InvoiceDraft>> list();
  Future<void> save(InvoiceDraft draft);
  Future<void> replace(InvoiceDraft original, InvoiceDraft replacement);
  Future<void> delete(InvoiceDraft draft);
}

abstract interface class InvoicePdfRenderer {
  Future<Uint8List> render(InvoiceDraft draft);
}

abstract interface class InvoicePrinter {
  Future<void> printPdf(Uint8List pdf);
}

enum InvoiceStatus {
  draft,
  sent,
  authorized,
  rejected,
  uncertain;

  InvoiceStatus transitionTo(InvoiceStatus next) {
    final allowed = switch (this) {
      draft => next == sent,
      sent => next == authorized || next == rejected || next == uncertain,
      uncertain => next == authorized || next == rejected,
      authorized || rejected => false,
    };
    if (!allowed) throw StateError('Transición fiscal inválida: $this → $next');
    return next;
  }
}

final class DemoDraftRepository implements DraftRepository {
  final List<InvoiceDraft> _drafts = [];

  @override
  Future<List<InvoiceDraft>> list() async =>
      List.unmodifiable(_drafts.reversed);

  @override
  Future<void> save(InvoiceDraft draft) async {
    _drafts.add(draft);
  }

  @override
  Future<void> replace(InvoiceDraft original, InvoiceDraft replacement) async {
    final index = _drafts.indexOf(original);
    if (index < 0) throw StateError('Borrador no encontrado.');
    _drafts[index] = replacement;
  }

  @override
  Future<void> delete(InvoiceDraft draft) async {
    _drafts.remove(draft);
  }
}
