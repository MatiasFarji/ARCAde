import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import 'name_search_provider.dart';

final class DateasProvider implements ClientNameProvider {
  const DateasProvider({this.client});

  final http.Client? client;
  static final _endpoint = Uri.https(
    'www.dateas.com',
    '/es/consulta_cuit_cuil',
  );

  @override
  String get name => 'Dateas';

  @override
  Future<ClientNamePage> search(String query, {String? cursor}) async {
    final terms = _words(query);
    if (terms.isEmpty) {
      return (matches: const <ClientNameMatch>[], nextCursor: null);
    }

    final fields = {
      'name': query.trim(),
      'cuit': '',
      'provincia': '',
      'actividad': '',
      'actividad_denominacion': '',
      'edad_desde': '',
      'edad_hasta': '',
      'tipo': 'fisicas-juridicas',
    };
    final transport = client ?? http.Client();
    try {
      final request = http.Request(
        cursor == null ? 'POST' : 'GET',
        cursor == null
            ? _endpoint
            : _endpoint.replace(queryParameters: {'page': cursor, ...fields}),
      )..followRedirects = false;
      request.headers['accept'] = 'text/html';
      request.headers['referer'] = _endpoint.toString();
      if (cursor == null) {
        request.headers['origin'] = _endpoint.origin;
        request.bodyFields = fields;
      }
      final response = await transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw const FormatException('Unexpected Dateas HTTP status');
      }
      final document = html.parse(response.bodyBytes);
      final table = document.querySelector('table.data-table-no-row-click');
      if (table == null) {
        final message = document.querySelector('.search-form-errors')?.text;
        if (message?.contains('No encontramos coincidencias exactas') == true) {
          return (matches: const <ClientNameMatch>[], nextCursor: null);
        }
        throw const FormatException('Missing Dateas search results');
      }

      final matches = <ClientNameMatch>[];
      for (final row in table.querySelectorAll('tr')) {
        final cells = {
          for (final cell in row.querySelectorAll('td[data-label]'))
            cell.attributes['data-label']: cell.text.trim(),
        };
        final name = cells['Nombre/Razón Social'];
        if (name == null || name.isEmpty) continue;
        final words = _words(name);
        if (!words.containsAll(terms)) {
          return (matches: matches, nextCursor: null);
        }
        final taxId = cells['CUIT / CUIL / CDI']?.replaceAll('-', '');
        if (taxId == null || !RegExp(r'^\d{11}$').hasMatch(taxId)) continue;
        final ageText = cells['Edad'] ?? '';
        final birthYear = RegExp(
          r'^Nac\.\s*(\d{4})$',
          caseSensitive: false,
        ).firstMatch(ageText)?.group(1);
        final age = birthYear == null
            ? int.tryParse(RegExp(r'^\d{1,3}').stringMatch(ageText) ?? '')
            : DateTime.now().year - int.parse(birthYear);
        matches.add(
          ClientNameMatch(
            name: name,
            taxId: taxId,
            age: age != null && age >= 0 && age <= 130 ? age : null,
            approximateAge: birthYear != null,
            province: cells['Provincia'] ?? '',
            locality: cells['Localidad'] ?? '',
          ),
        );
      }
      final next = Uri.tryParse(
        document.querySelector('.pager-next.active')?.attributes['href'] ?? '',
      )?.queryParameters['page'];
      final nextPage = int.tryParse(next ?? '');
      return (
        matches: matches,
        nextCursor:
            nextPage != null && nextPage > (int.tryParse(cursor ?? '') ?? 0)
            ? next
            : null,
      );
    } finally {
      if (client == null) transport.close();
    }
  }

  static Set<String> _words(String value) {
    var normalized = value.toLowerCase();
    for (final (pattern, letter) in [
      (RegExp('[áàäâ]'), 'a'),
      (RegExp('[éèëê]'), 'e'),
      (RegExp('[íìïî]'), 'i'),
      (RegExp('[óòöô]'), 'o'),
      (RegExp('[úùüû]'), 'u'),
    ]) {
      normalized = normalized.replaceAll(pattern, letter);
    }
    return RegExp(r'[a-zñ0-9]+')
        .allMatches(normalized.replaceAll(RegExp(r'[\u0300-\u036f]'), ''))
        .map((word) => word.group(0)!)
        .toSet();
  }
}
