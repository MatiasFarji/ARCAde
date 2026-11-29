import 'package:arcade/client_search/dateas_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _row(String name, String taxId, String age) =>
    '''
<tr>
  <td data-label="Nombre/Razón Social"><a>$name</a></td>
  <td data-label="CUIT / CUIL / CDI">$taxId</td>
  <td data-label="Edad">$age</td>
  <td data-label="Provincia">Buenos Aires</td>
  <td data-label="Localidad">La Plata</td>
</tr>
''';

String _results(String rows, int nextPage) =>
    '''
<meta charset="utf-8">
<table class="data-table data-table-no-row-click">$rows</table>
<a href="/es/consulta_cuit_cuil?page=$nextPage&amp;name=Sol+Luz+Martín"
  class="pager-next active">Siguiente</a>
''';

void main() {
  test('posts the first search and stops at the first partial match', () async {
    final provider = DateasProvider(
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/es/consulta_cuit_cuil');
        expect(request.bodyFields['name'], 'Sol Luz Martín');
        expect(request.bodyFields['tipo'], 'fisicas-juridicas');
        return http.Response(
          _results(
            _row('Martín, Luz Sol', '20100000017', 'Nac. 1990') +
                _row('Marisol Luz Martin', '20100000025', '40 años') +
                _row('Sol Luz Martin', '23100000024', '40 años'),
            1,
          ),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }),
    );
    final result = await provider.search('Sol Luz Martín');
    final match = result.matches.single;
    expect(match.taxId, '20100000017');
    expect(match.age, DateTime.now().year - 1990);
    expect(match.approximateAge, isTrue);
    expect(match.locality, 'La Plata');
    expect(match.province, 'Buenos Aires');
    expect(result.nextCursor, isNull);
  });

  test(
    'reads pagination links and treats the no-results page as empty',
    () async {
      final provider = DateasProvider(
        client: MockClient((request) async {
          if (request.method == 'POST') {
            return http.Response(
              _results(_row('Luz Sol', '20100000017', '40 años'), 1),
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            );
          }
          expect(request.url.queryParameters['page'], '1');
          expect(request.url.queryParameters['name'], 'Sol Luz');
          return http.Response(
            '<div class="search-form-errors"><ul><li>'
            'No encontramos coincidencias exactas... Te sugerimos probar de otras maneras.'
            '</li></ul></div>',
            200,
          );
        }),
      );
      final first = await provider.search('Sol Luz');
      expect(first.matches.single.age, 40);
      expect(first.nextCursor, '1');
      final second = await provider.search('Sol Luz', cursor: first.nextCursor);
      expect(second.matches, isEmpty);
      expect(second.nextCursor, isNull);
    },
  );
}
