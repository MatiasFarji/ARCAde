import 'package:arca_client/arca_client.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';

DateTime billingIssueDate() {
  final now = DateTime.now().toUtc().subtract(const Duration(hours: 3));
  return DateTime(now.year, now.month, now.day);
}

class BillingPeriodSelection {
  const BillingPeriodSelection({
    required this.issuedOn,
    this.concept = 1,
    this.start,
    this.end,
    this.due,
    this.offset,
    this.unit,
  });

  final DateTime issuedOn;
  final int concept;
  final DateTime? start, end, due;
  final int? offset;
  final String? unit;

  bool get includesServices => concept != 1;
  int? get monthlyOffset => includesServices && unit == 'Mes' ? offset : null;

  BillingPeriodSelection copyWith({
    int? concept,
    DateTime? start,
    DateTime? end,
    DateTime? due,
    int? offset,
    String? unit,
    bool clearPreset = false,
  }) => BillingPeriodSelection(
    issuedOn: issuedOn,
    concept: concept ?? this.concept,
    start: start ?? this.start,
    end: end ?? this.end,
    due: due ?? this.due,
    offset: clearPreset ? null : offset ?? this.offset,
    unit: clearPreset ? null : unit ?? this.unit,
  );

  BillingPeriodSelection withPreset(int offset, String unit) {
    final year = issuedOn.year;
    final month = issuedOn.month;
    final day = issuedOn.day;
    final monday = day - issuedOn.weekday + 1 + offset * 7;
    final (from, to) = switch (unit) {
      'Mes' => (
        DateTime(year, month + offset),
        DateTime(year, month + offset + 1, 0),
      ),
      'Semana' => (
        DateTime(year, month, monday),
        DateTime(year, month, monday + 6),
      ),
      'Día' => (
        DateTime(year, month, day + offset),
        DateTime(year, month, day + offset),
      ),
      _ => throw ArgumentError.value(unit, 'unit'),
    };
    return copyWith(start: from, end: to, offset: offset, unit: unit);
  }

  bool get valid =>
      concept == 1 ||
      (start != null &&
          end != null &&
          due != null &&
          !start!.isAfter(end!) &&
          !due!.isBefore(issuedOn));

  static String format(DateTime value) =>
      '${value.year}${value.month.toString().padLeft(2, '0')}${value.day.toString().padLeft(2, '0')}';

  InvoiceCServicePeriod? get period => concept == 1 || !valid
      ? null
      : (start: format(start!), end: format(end!), paymentDue: format(due!));
}

class BillingPeriodFields extends StatefulWidget {
  const BillingPeriodFields({
    super.key,
    required this.initial,
    required this.onChanged,
    this.enabled = true,
  });

  final BillingPeriodSelection initial;
  final ValueChanged<BillingPeriodSelection> onChanged;
  final bool enabled;

  @override
  State<BillingPeriodFields> createState() => _BillingPeriodFieldsState();
}

class _BillingPeriodFieldsState extends State<BillingPeriodFields> {
  late int _concept = widget.initial.concept;
  late int? _offset = widget.initial.offset;
  late String? _unit = widget.initial.unit;
  DateTime get _issuedOn => widget.initial.issuedOn;
  late DateTime? _start = widget.initial.start;
  late DateTime? _end = widget.initial.end;
  late DateTime? _due = widget.initial.due;

  void _update(VoidCallback change) {
    setState(change);
    widget.onChanged(
      BillingPeriodSelection(
        issuedOn: _issuedOn,
        concept: _concept,
        start: _start,
        end: _end,
        due: _due,
        offset: _offset,
        unit: _unit,
      ),
    );
  }

  void _applyPreset() {
    final offset = _offset;
    if (offset == null || _unit == null) return;
    final dates = BillingPeriodSelection(issuedOn: _issuedOn)
        .withPreset(offset, _unit!);
    _start = dates.start;
    _end = dates.end;
  }

  void _clearPreset() {
    _offset = null;
    _unit = null;
  }

  Widget _dateButton(
    String label,
    DateTime? value,
    ValueChanged<DateTime> set,
  ) => OutlinedButton(
    onPressed: !widget.enabled
        ? null
        : () async {
            final selected = await showDatePicker(
              context: context,
              initialDate: value ?? _issuedOn,
              firstDate: DateTime(_issuedOn.year - 1),
              lastDate: DateTime(_issuedOn.year + 2),
            );
            if (mounted && selected != null) _update(() => set(selected));
          },
    child: UiText(
      value == null
          ? label
          : '$label · ${value.day}/${value.month}/${value.year}',
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const UiText('Concepto'),
      const SizedBox(height: 6),
      DropdownButtonFormField<int>(
        initialValue: _concept,
        isExpanded: true,
        decoration: const InputDecoration(border: OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: 1, child: UiText('Productos')),
          DropdownMenuItem(value: 2, child: UiText('Servicios')),
          DropdownMenuItem(value: 3, child: UiText('Productos y servicios')),
        ],
        onChanged: !widget.enabled
            ? null
            : (value) => _update(() => _concept = value!),
      ),
      if (_concept != 1) ...[
        const SizedBox(height: 16),
        const UiText('Período facturado'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: InputDecorator(
                decoration: const InputDecoration(
                  label: UiText('Referencia'),
                  border: OutlineInputBorder(),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: _offset,
                    isExpanded: true,
                    isDense: true,
                    items: const [
                      DropdownMenuItem(value: -1, child: UiText('Último')),
                      DropdownMenuItem(value: 0, child: UiText('Actual')),
                      DropdownMenuItem(value: 1, child: UiText('Próximo')),
                    ],
                    onChanged: !widget.enabled
                        ? null
                        : (value) => _update(() {
                            _offset = value;
                            _applyPreset();
                          }),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InputDecorator(
                decoration: const InputDecoration(
                  label: UiText('Unidad'),
                  border: OutlineInputBorder(),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _unit,
                    isExpanded: true,
                    isDense: true,
                    items: const [
                      DropdownMenuItem(value: 'Mes', child: UiText('Mes')),
                      DropdownMenuItem(
                        value: 'Semana',
                        child: UiText('Semana'),
                      ),
                      DropdownMenuItem(value: 'Día', child: UiText('Día')),
                    ],
                    onChanged: !widget.enabled
                        ? null
                        : (value) => _update(() {
                            _unit = value;
                            _applyPreset();
                          }),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _dateButton('Inicio del período', _start, (value) {
          _start = value;
          _clearPreset();
        }),
        const SizedBox(height: 6),
        _dateButton('Fin del período', _end, (value) {
          _end = value;
          _clearPreset();
        }),
        const SizedBox(height: 6),
        _dateButton('Vencimiento de pago', _due, (value) => _due = value),
        if (_start != null && _end != null && _start!.isAfter(_end!))
          const UiText(
            'El fin del período debe ser igual o posterior al inicio.',
          ),
        if (_due != null && _due!.isBefore(_issuedOn))
          const UiText(
            'El vencimiento debe ser igual o posterior a la emisión.',
          ),
      ],
    ],
  );
}
