import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';
import 'billing_period_fields.dart';

import 'workspace.dart';

typedef InvoiceBillingSetup = ({
  BillingPeriodSelection dates,
  String saleTerms,
});
typedef InvoiceReceiverData = ({
  ReceiverVatSelection vat,
  String address,
  bool requiresVat,
});
typedef InvoiceReceiverInput = ({
  int? vatId,
  InvoiceVatRate? vatRate,
  String address,
  bool requiresVat,
});

class InvoiceBillingDialog extends StatefulWidget {
  const InvoiceBillingDialog({super.key, required this.initial});

  final InvoiceBillingSetup initial;

  @override
  State<InvoiceBillingDialog> createState() => _InvoiceBillingDialogState();
}

class _InvoiceBillingDialogState extends State<InvoiceBillingDialog> {
  late BillingPeriodSelection _dates = widget.initial.dates;
  late String _terms = widget.initial.saleTerms;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const UiText('Datos de emisión'),
    scrollable: true,
    content: SizedBox(
      width: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          BillingPeriodFields(
            initial: _dates,
            onChanged: (value) => setState(() => _dates = value),
          ),
          DropdownButtonFormField<String>(
            initialValue: _terms,
            isExpanded: true,
            decoration: const InputDecoration(
              label: UiText('Condición de venta'),
            ),
            items: [
              for (final term in invoiceSaleTerms)
                DropdownMenuItem(value: term, child: UiText(term)),
            ],
            onChanged: (value) => setState(() => _terms = value!),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const UiText('Cancelar'),
      ),
      FilledButton(
        onPressed: !_dates.valid
            ? null
            : () => Navigator.pop(context, (dates: _dates, saleTerms: _terms)),
        child: const UiText('Continuar'),
      ),
    ],
  );
}

class InvoiceReceiverEditor extends StatefulWidget {
  const InvoiceReceiverEditor({
    super.key,
    required this.load,
    required this.onChanged,
  });

  final Future<InvoiceReceiverData> Function() load;
  final ValueChanged<InvoiceReceiverInput> onChanged;

  @override
  State<InvoiceReceiverEditor> createState() => _InvoiceReceiverEditorState();
}

class _InvoiceReceiverEditorState extends State<InvoiceReceiverEditor> {
  late Future<InvoiceReceiverData> _data = _load();
  final _address = TextEditingController();
  int? _vatId;
  InvoiceVatRate? _vatRate;

  Future<InvoiceReceiverData> _load() async {
    final data = await widget.load();
    if (mounted) {
      _vatId = (data.vat.detected ?? data.vat.suggested)?.id;
      _vatRate = data.vat.originalRate;
      _address.text = data.address;
      _report(data);
    }
    return data;
  }

  void _report(InvoiceReceiverData data) => widget.onChanged((
    vatId: _vatId,
    vatRate: _vatRate,
    address: _address.text.trim(),
    requiresVat: data.requiresVat,
  ));

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<InvoiceReceiverData>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() => _data = _load()),
          child: UiText(switch (snapshot.error) {
            WorkspaceFailure(:final message) => message,
            _ => 'Reintentar',
          }),
        );
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final data = snapshot.requireData;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          TextField(
            controller: _address,
            decoration: const InputDecoration(
              label: UiText('Domicilio del receptor'),
            ),
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => _report(data),
          ),
          if (data.vat.manualSelectionReason case final reason?) UiText(reason),
          const UiText('IVA del receptor'),
          DropdownButtonFormField<int>(
            initialValue: _vatId,
            isExpanded: true,
            isDense: false,
            itemHeight: null,
            hint: const UiText('Seleccioná una condición'),
            items: [
              for (final option in data.vat.options)
                DropdownMenuItem(
                  value: option.id,
                  child: UiText(option.label, softWrap: true),
                ),
            ],
            onChanged: (value) {
              _vatId = value;
              _report(data);
            },
          ),
          if (data.requiresVat)
            InvoiceVatRateField(
              onChanged: (value) {
                _vatRate = value;
                _report(data);
              },
            ),
        ],
      );
    },
  );
}

class InvoiceCDialog extends StatefulWidget {
  const InvoiceCDialog({
    super.key,
    required this.draft,
    required this.point,
    required this.vat,
    required this.receiverDetails,
    this.billingDates,
    this.billingSetup,
    this.guided = false,
    this.rehearsal = false,
    this.demo = false,
    this.requiresVat = false,
    this.priceIncludesVat = false,
  });

  final InvoiceDraft draft;
  final int point;
  final bool requiresVat;
  final bool guided;
  final bool rehearsal;
  final bool demo;
  final bool priceIncludesVat;
  final ReceiverVatSelection vat;
  final BillingPeriodSelection? billingDates;
  final InvoiceBillingSetup? billingSetup;
  final ({String address, String saleTerms}) receiverDetails;

  @override
  State<InvoiceCDialog> createState() => _InvoiceCDialogState();
}

class _InvoiceCDialogState extends State<InvoiceCDialog> {
  late InvoiceVatRate? _rate = widget.vat.originalRate;
  late int? _vat = (widget.vat.detected ?? widget.vat.suggested)?.id;
  late BillingPeriodSelection _billingDates =
      widget.billingSetup?.dates ??
      widget.billingDates ??
      BillingPeriodSelection(issuedOn: billingIssueDate());
  late String _saleTerms = invoiceSaleTermsOrDefault(
    widget.billingSetup?.saleTerms ?? widget.receiverDetails.saleTerms,
  );
  late final _address = TextEditingController(
    text: widget.receiverDetails.address,
  );
  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final letter = !widget.requiresVat
        ? 'C'
        : _vat == null
        ? null
        : regularInvoiceClass(_vat!);
    final fiscalTotal = _rate
        ?.amounts(widget.draft, inclusive: widget.priceIncludesVat)
        .total;
    final total = fiscalTotal ?? widget.draft.subtotal;
    final requiresDocument =
        (widget.draft.client.taxId?.trim().isNotEmpty != true) &&
        (!widget.requiresVat || fiscalTotal != null) &&
        consumerFinalRequiresIdentification(total);
    return AlertDialog(
      title: UiText(
        widget.rehearsal
            ? 'Revisar comprobante de práctica'
            : widget.demo
            ? 'Emitir comprobante de demostración'
            : widget.draft.creditNoteFor == null
            ? switch (letter) {
                'A' => 'Emitir Factura A en producción',
                'B' => 'Emitir Factura B en producción',
                'C' => 'Emitir Factura C en producción',
                _ => 'Confirmar factura en producción',
              }
            : switch (widget.draft.creditNoteFor!.documentType) {
                1 => 'Emitir Nota de crédito A en producción',
                6 => 'Emitir Nota de crédito B en producción',
                _ => 'Emitir Nota de crédito C en producción',
              },
      ),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.guided)
              const UiText(
                'Elegí Servicios para ver las fechas y los períodos de facturación.',
              ),

            CopyableText(
              child: Text('${widget.draft.client.name} · ${total.display}'),
            ),
            const SizedBox(height: 12),
            CopyableText(
              child: UiText(
                'Punto de venta ARCAde · ${widget.point.toString().padLeft(5, '0')}',
              ),
            ),
            if (widget.draft.creditNoteFor case final invoice?)
              CopyableText(
                child: UiText(
                  'Factura asociada · ${formattedCreditReference(invoice.pointOfSale, invoice.number)}',
                ),
              ),
            if (requiresDocument) ...[
              const SizedBox(height: 12),
              const UiText(finalConsumerIdentificationMessage),
            ],
            if (widget.vat.manualSelectionReason case final reason?) ...[
              const SizedBox(height: 12),
              CopyableText(child: UiText(reason)),
            ],
            const SizedBox(height: 16),
            const UiText('IVA del receptor'),
            const SizedBox(height: 6),
            DropdownButtonFormField<int>(
              initialValue: _vat,
              isExpanded: true,
              isDense: false,
              itemHeight: null,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
              hint: const UiText('Seleccioná una condición'),
              items: [
                for (final option in widget.vat.options)
                  DropdownMenuItem(
                    value: option.id,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: UiText(option.label, softWrap: true),
                    ),
                  ),
              ],
              onChanged:
                  widget.draft.creditNoteFor != null &&
                      widget.vat.detected != null
                  ? null
                  : (value) => setState(() => _vat = value),
            ),
            if (widget.requiresVat) ...[
              const SizedBox(height: 16),
              if (widget.vat.originalRate case final rate?)
                UiText('Alícuota de IVA: ${rate.label}')
              else
                InvoiceVatRateField(
                  onChanged: (value) => setState(() => _rate = value),
                ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _address,
              decoration: const InputDecoration(
                label: UiText('Domicilio del receptor'),
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            if (widget.billingSetup == null) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _saleTerms,
                isExpanded: true,
                decoration: const InputDecoration(
                  label: UiText('Condición de venta'),
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final term in invoiceSaleTerms)
                    DropdownMenuItem(value: term, child: UiText(term)),
                ],
                onChanged: (value) => setState(() => _saleTerms = value!),
              ),
              const SizedBox(height: 16),
              BillingPeriodFields(
                initial: _billingDates,
                onChanged: (value) => setState(() => _billingDates = value),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('Volver'),
        ),
        FilledButton(
          onPressed:
              _vat == null ||
                  requiresDocument ||
                  !_billingDates.valid ||
                  (widget.requiresVat && _rate == null)
              ? null
              : () => Navigator.pop<InvoiceCDetails>(context, (
                  vatId: _vat!,
                  vatRate: _rate,
                  concept: _billingDates.concept,
                  issuedOn: BillingPeriodSelection.format(
                    _billingDates.issuedOn,
                  ),
                  receiverAddress: _address.text.trim(),
                  saleTerms: _saleTerms,
                  period: _billingDates.period,
                )),
          child: UiText(
            widget.rehearsal
                ? 'Terminar práctica'
                : widget.demo
                ? 'Simular emisión'
                : 'Confirmar y solicitar CAE',
          ),
        ),
      ],
    );
  }
}

class InvoiceVatRateField extends StatelessWidget {
  const InvoiceVatRateField({super.key, required this.onChanged});

  final ValueChanged<InvoiceVatRate?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<InvoiceVatRate>(
    isExpanded: true,
    decoration: const InputDecoration(
      label: UiText('Alícuota de IVA'),
      border: OutlineInputBorder(),
    ),
    items: [
      for (final rate in InvoiceVatRate.values)
        DropdownMenuItem(value: rate, child: Text(rate.label)),
    ],
    onChanged: onChanged,
  );
}
