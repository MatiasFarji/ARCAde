import 'package:arca_client/arca_client.dart';
import 'package:arcade/client_name_lookup.dart';
import 'package:arcade/client_search/name_search_provider.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'loads the next ten on scroll and gets fiscal details from ARCA',
    (tester) async {
      final provider = _Provider();
      final padron = _Padron();
      Client? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await showDialog<Client>(
                  context: context,
                  builder: (_) =>
                      ClientNameLookup(padron: padron, providers: [provider]),
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      final picker = find.byType(DropdownButtonFormField<ClientNameProvider>);
      expect(
        tester
            .widget<DropdownButtonFormField<ClientNameProvider>>(picker)
            .onChanged,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'Cliente');
      await tester.tap(find.text('Buscar'));
      await tester.pumpAndSettle();
      expect(provider.cursors, [null]);
      expect(padron.taxIds, isEmpty);

      final scroll = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<Color> rowColor(int index) async {
        final row = find.widgetWithText(ListTile, 'Cliente $index');
        await tester.scrollUntilVisible(row, 80, scrollable: scroll);
        final material = tester.widget<Material>(
          find.ancestor(of: row, matching: find.byType(Material)).first,
        );
        expect(material.borderRadius, isNot(BorderRadius.zero));
        expect(material.borderRadius, isNotNull);
        return material.color!;
      }

      final dialogBackground = tester
          .widget<Material>(
            find
                .ancestor(
                  of: find.byType(ListView),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color!;
      final oddRowColor = await rowColor(1);
      final evenRowColor = await rowColor(2);
      expect(oddRowColor, isNot(evenRowColor));
      expect(await rowColor(3), oddRowColor);
      expect(
        oddRowColor.computeLuminance(),
        lessThan(dialogBackground.computeLuminance()),
      );
      expect(
        evenRowColor.computeLuminance(),
        lessThan(dialogBackground.computeLuminance()),
      );

      await tester.scrollUntilVisible(
        find.text('Cliente 11'),
        120,
        scrollable: scroll,
      );
      await tester.pumpAndSettle();
      expect(provider.cursors, [null, 'next']);
      final row = find.widgetWithText(ListTile, 'Cliente 11');
      final details = find.descendant(
        of: row,
        matching: find.text('Ver más detalles'),
      );
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('Calle fiscal 100'), findsOneWidget);
      expect(padron.taxIds, ['20000000011']);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('Cliente 11')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cliente 11'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usar cliente'));
      await tester.pumpAndSettle();
      expect(selected?.address, 'Calle fiscal 100');
      expect(padron.taxIds, ['20000000011']);
    },
  );
}

final class _Provider implements ClientNameProvider {
  final cursors = <String?>[];

  @override
  String get name => 'Dateas';

  @override
  Future<ClientNamePage> search(String query, {String? cursor}) async {
    cursors.add(cursor);
    final start = cursor == null ? 1 : 11;
    return (
      matches: [
        for (var n = start; n < start + 10; n++)
          ClientNameMatch(
            name: '$query $n',
            taxId: '${20000000000 + n}',
            age: 40,
            province: 'Buenos Aires',
            locality: 'La Plata',
          ),
      ],
      nextCursor: cursor == null ? 'next' : null,
    );
  }
}

final class _Padron implements PadronService {
  final taxIds = <String>[];

  @override
  bool get simulated => false;

  @override
  Future<List<Client>> findByDni(String dni) async => [];

  @override
  Future<List<Client>> findByTaxId(String taxId) async {
    taxIds.add(taxId);
    return [
      Client(
        id: taxId,
        taxId: taxId,
        name: 'Cliente 11',
        address: 'Calle fiscal 100',
      ),
    ];
  }
}
