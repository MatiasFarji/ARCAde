import 'package:material_ui/material_ui.dart';

import 'argentine_area_codes.dart';
import 'phone_country_codes.dart';
import 'search_matching.dart';
import 'ui_words.dart';
import 'workspace.dart';

const _argentina = 'AR';
final _argentinePrefixes = <(String, String, String)>[
  ('9', '9 · Celular', ''),
  ('', 'Sin prefijo móvil', ''),
  for (final (code, city, province) in argentineAreaCodes) ...[
    ('9$code', '$code · $city', province),
    (code, '$code · $city (fijo)', province),
  ],
];

String _searchablePhoneText(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[áàä]'), 'a')
    .replaceAll(RegExp(r'[éèë]'), 'e')
    .replaceAll(RegExp(r'[íìï]'), 'i')
    .replaceAll(RegExp(r'[óòö]'), 'o')
    .replaceAll(RegExp(r'[úùü]'), 'u')
    .replaceAll('ñ', 'n');

class ClientPhoneField extends StatefulWidget {
  const ClientPhoneField({
    super.key,
    required this.initial,
    required this.onSaved,
    this.label = 'Teléfono (opcional)',
    this.isRequired = false,
    this.enabled = true,
  });

  final String? initial;
  final ValueChanged<String?> onSaved;
  final String label;
  final bool isRequired;
  final bool enabled;

  @override
  State<ClientPhoneField> createState() => _ClientPhoneFieldState();
}

class _ClientPhoneFieldState extends State<ClientPhoneField> {
  late final TextEditingController _number;
  late PhoneCountry _country;
  String _prefix = '9';
  bool _changed = false;

  bool get _isArgentine => _country.region == _argentina;
  String get _areaCode => _prefix.length > 1 && _prefix.startsWith('9')
      ? _prefix.substring(1)
      : _prefix;

  @override
  void initState() {
    super.initState();
    _country = phoneCountries.firstWhere(
      (country) => country.region == _argentina,
    );
    var number = widget.initial?.trim() ?? '';
    final international = normalizeWhatsAppPhone(number);
    if (international != null) {
      final country = phoneCountries
          .where((country) => international.startsWith('+${country.code}'))
          .firstOrNull;
      if (country != null) {
        _country = country;
        number = international.substring(1 + country.code.length);
        if (_isArgentine) {
          final mobile = number.length == 11 && number.startsWith('9');
          var area = '';
          final national = mobile ? number.substring(1) : number;
          if (national.length == 10) {
            for (final (code, _, _) in argentineAreaCodes) {
              if (code.length > area.length && national.startsWith(code)) {
                area = code;
              }
            }
          }
          _prefix = '${mobile ? '9' : ''}$area';
          number = number.substring(_prefix.length);
        }
      }
    }
    _number = TextEditingController(text: number);
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  String? _formatPhone(String text) {
    final phone = text.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (phone.startsWith('+') || phone.startsWith('00')) {
      return normalizeWhatsAppPhone(phone);
    }
    if (!RegExp(r'^\d+$').hasMatch(phone)) return null;
    final prefix = _isArgentine ? _prefix : '';
    if (_isArgentine &&
        (prefix + phone).length != (prefix.startsWith('9') ? 11 : 10)) {
      return null;
    }
    return normalizeWhatsAppPhone('+${_country.code}$prefix$phone');
  }

  String _countryLabel(PhoneCountry country) {
    final english = Localizations.localeOf(context).languageCode == 'en';
    return '+${country.code} · ${english ? country.en : country.es}';
  }

  Future<void> _chooseCountry() async {
    final options = [...phoneCountries]
      ..sort((a, b) {
        final english = Localizations.localeOf(context).languageCode == 'en';
        return (english ? a.en : a.es).compareTo(english ? b.en : b.es);
      });
    final selected = await _pick<PhoneCountry>(
      'Código de país',
      options,
      _countryLabel,
      (country) => [country.code, country.region, country.es, country.en],
    );
    if (selected == null ||
        !mounted ||
        !widget.enabled ||
        selected == _country) {
      return;
    }
    setState(() {
      if (!_isArgentine && selected.region == _argentina) _prefix = '9';
      _country = selected;
      _changed = true;
    });
  }

  Future<void> _choosePrefix() async {
    String label((String, String, String) option) => uiWords(
      context,
      option.$2,
    ).replaceFirst(RegExp(r'\(fijo\)$'), "(${uiWords(context, 'fijo')})");
    final selected = await _pick(
      'Código de área',
      _argentinePrefixes,
      label,
      (option) => [option.$1, option.$2, option.$3, label(option)],
    );
    if (selected == null ||
        !mounted ||
        !widget.enabled ||
        selected.$1 == _prefix) {
      return;
    }
    setState(() {
      _prefix = selected.$1;
      _changed = true;
    });
  }

  Future<T?> _pick<T>(
    String title,
    List<T> options,
    String Function(T) label,
    List<String> Function(T) searchValues,
  ) {
    var query = '';
    return showDialog<T>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, update) {
          final matches = options
              .where(
                (option) => matchesSearch(
                  _searchablePhoneText(query.replaceAll('+', '')),
                  searchValues(option).map(_searchablePhoneText),
                ),
              )
              .toList();
          return AlertDialog(
            title: UiText(title),
            content: SizedBox(
              width: 360,
              height: 300,
              child: Column(
                spacing: 8,
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      label: UiText('Buscar por nombre o código'),
                    ),
                    onChanged: (value) => update(() => query = value),
                  ),
                  Expanded(
                    child: ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final option = matches[index];
                        return ListTile(
                          title: UiText(label(option)),
                          onTap: () => Navigator.pop(context, option),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const UiText('Cancelar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _selector(String label, String value, VoidCallback open) => Tooltip(
    message: uiWords(context, label),
    child: OutlinedButton(
      onPressed: widget.enabled ? open : null,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 5),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const Icon(Icons.arrow_drop_down, size: 14),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      UiText(widget.label, style: Theme.of(context).textTheme.titleSmall),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          SizedBox(
            width: 64,
            child: _selector(
              'Código de país',
              '+${_country.code}',
              _chooseCountry,
            ),
          ),
          if (_isArgentine)
            SizedBox(
              width: 68,
              child: _selector(
                'Código de área',
                _areaCode.isEmpty ? '—' : _areaCode,
                _choosePrefix,
              ),
            ),
          Expanded(
            child: Semantics(
              label: uiWords(context, widget.label),
              child: TextFormField(
                key: const ValueKey('client-phone-number'),
                controller: _number,
                enabled: widget.enabled,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  hintText: _isArgentine && (_prefix == '9' || _prefix.isEmpty)
                      ? '11 2345 6789'
                      : null,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 14,
                  ),
                ),
                onChanged: (_) => _changed = true,
                validator: (value) {
                  final phone = value ?? '';
                  if (!widget.isRequired &&
                      (!_changed || phone.trim().isEmpty)) {
                    return null;
                  }
                  if (_formatPhone(phone) != null) {
                    return null;
                  }
                  return uiWords(context, 'Ingresá un teléfono válido.');
                },
                onSaved: (value) => widget.onSaved(
                  !_changed && !widget.isRequired
                      ? widget.initial
                      : _formatPhone(value ?? ''),
                ),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}
