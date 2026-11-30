import 'dart:convert';
import 'dart:io';

import 'package:arcade/storage/csv_schema.dart';
import 'package:arcade/storage/catalog_sync.dart';
import 'package:arcade/email_templates.dart';
import 'package:arcade/storage/csv_workspace.dart';
import 'package:arcade/workspace.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('persists UUID group membership across restarts', () async {
    final root = await Directory.systemTemp.createTemp('arcade-catalog-v4-');
    addTearDown(() => root.delete(recursive: true));
    final workspace = CsvWorkspace(root);
    await workspace.initialize();
    await workspace.addClientGroup(['Grupo local']);
    await workspace.addClient(
      const Client(
        id: '20100000017',
        taxId: '20100000017',
        name: 'Cliente',
        group: ['Grupo local'],
      ),
    );
    expect((await workspace.clients()).single.group, ['Grupo local']);
    expect((await workspace.clientGroupNames()).values, ['Grupo local']);
    await workspace.addProduct('Producto', Money.tryParse('12')!, null);
    final previous = (await workspace.products()).single;
    await workspace.addProductGroup('Insumos');
    final productGroup = (await workspace.productGroups()).entries.single;
    expect(productGroup.value, 'Insumos');
    await workspace.updateProduct(
      Product(
        id: previous.id,
        description: previous.description,
        unitPrice: previous.unitPrice,
        groupId: productGroup.key,
      ),
    );
    final reopened = CsvWorkspace(root);
    await reopened.initialize();
    final product = (await reopened.products()).single;
    expect(product.id, previous.id);
    expect(product.groupId, productGroup.key);
    expect(product.groupName, 'Insumos');
  });

  test(
    'stores template aliases and keeps the edited default protected',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-templates-');
      addTearDown(() => root.delete(recursive: true));
      final workspace = CsvWorkspace(root);
      await workspace.initialize();
      const preferred = (
        id: defaultEmailTemplateId,
        kind: TemplateKind.email,
        label: 'Aviso principal',
        subject: 'Hola {{nombre}}',
        body: 'Para {{apellido}}',
      );
      await workspace.saveTemplate(preferred);
      const other = (
        id: '',
        kind: TemplateKind.email,
        label: 'Recordatorio',
        subject: 'Recordatorio',
        body: 'Hola {{nombre}} {{apellido}}',
      );
      await workspace.saveTemplate(other);
      final stored = templatesForKind(
        TemplateKind.email,
        'en',
        await workspace.templates(),
      );
      expect(stored.first, preferred);
      expect(stored.last.id, matches(r'^[0-9a-f-]{14}7[0-9a-f-]+$'));
      await expectLater(
        workspace.saveTemplate(other),
        throwsA(isA<WorkspaceFailure>()),
      );
      await expectLater(
        workspace.deleteTemplate(defaultEmailTemplateId),
        throwsA(isA<WorkspaceFailure>()),
      );
      await workspace.deleteTemplate(stored.last.id);
      expect(await workspace.templates(), [preferred]);
      final pending = await workspace.catalogSyncSnapshot('templates');
      expect(pending.changes[defaultEmailTemplateId]?[1], 'Aviso principal');
      expect(pending.changes.containsKey(stored.last.id), isTrue);
      expect(pending.changes[stored.last.id], isNull);
    },
  );

  test(
    'keeps WhatsApp Default separate and preserves template markdown',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-wa-template-');
      addTearDown(() => root.delete(recursive: true));
      final workspace = CsvWorkspace(root);
      await workspace.initialize();
      final initial = templatesForKind(
        TemplateKind.whatsapp,
        'es',
        const [],
      ).single;
      expect(initial.id, defaultWhatsAppTemplateId);
      expect(initial.subject, isEmpty);
      expect(initial.body, contains(r'$NOMBRE'));
      final edited = (
        id: initial.id,
        kind: initial.kind,
        label: initial.label,
        subject: initial.subject,
        body: '**Hola {{nombre}}**',
      );
      await workspace.saveTemplate(edited);
      expect(
        templatesForKind(
          TemplateKind.email,
          'es',
          await workspace.templates(),
        ).single.id,
        defaultEmailTemplateId,
      );
      expect(
        templatesForKind(
          TemplateKind.whatsapp,
          'es',
          await workspace.templates(),
        ).single,
        edited,
      );
      await expectLater(
        workspace.deleteTemplate(initial.id),
        throwsA(isA<WorkspaceFailure>()),
      );
      final sync = await workspace.catalogSyncSnapshot('templates');
      expect(sync.mutations[initial.id]?.insert, isFalse);
    },
  );

  test(
    'uses the captured SKU or the linked catalog SKU for the PDF code',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-line-code-');
      addTearDown(() => root.delete(recursive: true));
      final workspace = CsvWorkspace(root);
      await workspace.initialize();
      await workspace.addProduct(
        'Con código',
        Money.tryParse('35')!,
        'SKU-CAT',
      );
      final product = (await workspace.products()).single;
      final fields = [
        'item',
        'invoice',
        'Con código',
        '1.000',
        '35.00',
        '35.00',
      ];
      expect(
        await workspace.invoiceLineCodes([
          [...fields, '${product.id}', ' SKU-GUARDADO '],
          [...fields, '${product.id}', ''],
          [...fields, '', ''],
          [...fields, 'missing-product', ''],
        ]),
        ['SKU-GUARDADO', 'SKU-CAT', '', ''],
      );
    },
  );

  test('catalog merge preserves edits made while Drive was syncing', () async {
    final root = await Directory.systemTemp.createTemp('arcade-catalog-');
    addTearDown(() => root.delete(recursive: true));
    final workspace = CsvWorkspace(root);
    await workspace.initialize();
    await workspace.addProduct('Primera versión', Money.tryParse('10')!, 'P-1');
    final product = (await workspace.products()).single;
    final sent = await workspace.catalogSyncSnapshot('products');
    await workspace.updateProduct(
      Product(
        id: product.id,
        description: 'Segunda versión',
        unitPrice: product.unitPrice,
        sku: product.sku,
      ),
    );
    await workspace.mergeCatalog('products', [
      sent.changes['${product.id}']!,
    ], sent.operations);
    final pending = await workspace.catalogSyncSnapshot('products');
    expect(pending.operations, hasLength(1));
    expect((await workspace.products()).single.description, 'Segunda versión');
    await workspace.deleteProduct(product.id);
    expect((await workspace.catalogSyncSnapshot('products')).changes, {
      '${product.id}': null,
    });
  });

  test(
    'persists conflicts and uses the reviewed Drive copy as the next baseline',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-conflicts-');
      addTearDown(() => root.delete(recursive: true));
      final workspace = CsvWorkspace(root);
      await workspace.initialize();
      const id = '20100000017';
      final original = [id, 'Original', id, '', '', '', ''];
      await workspace.mergeCatalog('clients', [original], {});
      await workspace.updateClient(
        const Client(id: id, name: 'Local', taxId: id),
      );
      final sent = await workspace.catalogSyncSnapshot('clients');
      final local = sent.mutations[id]!.row!;
      expect(sent.mutations[id]!.base, catalogChecksum('clients', original));
      final remote = [...original]..[4] = 'drive@example.com';
      final conflict = CatalogConflict(
        table: 'clients',
        local: local,
        localDeleted: false,
        remote: [remote],
        base: catalogChecksum('clients', remote),
        modifiedAt: const [],
      );
      await workspace.mergeCatalog(
        'clients',
        [],
        {},
        result: (rows: [], accepted: {}, conflicts: [conflict]),
      );

      final reopened = CsvWorkspace(root);
      final saved = (await reopened.catalogConflicts()).single;
      expect(saved.remote.single, remote);
      final combined = [...saved.local]..[4] = saved.remote.single[4];
      await reopened.resolveCatalogConflict(saved, combined);
      expect(await reopened.catalogConflicts(), isEmpty);
      final pending = (await reopened.catalogSyncSnapshot('clients'))
          .mutations[id]!;
      expect(pending.row, combined);
      expect(pending.base, conflict.base);
      expect(pending.insert, isFalse);
    },
  );

  test('persists contact edits and three group levels without losing the draft on deletion', () async {
    final root = await Directory.systemTemp.createTemp('arcade-clients-');
    addTearDown(() => root.delete(recursive: true));
    final workspace = CsvWorkspace(root);
    await workspace.initialize();
    const path = ['Argentina', 'Buenos Aires', 'Comercios'];
    for (var depth = 1; depth <= path.length; depth++) {
      await workspace.addClientGroup(path.take(depth).toList());
    }
    await expectLater(
      workspace.addClientGroup([...path, 'Otro nivel']),
      throwsA(isA<WorkspaceFailure>()),
    );
    const id = '20100000017';
    await workspace.addClient(
      const Client(
        id: id,
        name: 'Cliente original',
        taxId: id,
        email: 'primero@example.com',
        group: path,
      ),
    );
    await workspace.save(
      InvoiceDraft(
        client: (await workspace.clients()).single,
        description: 'Servicio',
        quantity: Quantity.tryParse('1')!,
        unitPrice: Money.tryParse('10')!,
      ),
    );
    await workspace.updateClient(
      const Client(
        id: id,
        name: 'Cliente actualizado',
        taxId: id,
        mobile: '+54 9 11 1234 5678',
        group: ['Argentina'],
      ),
    );

    final reopened = CsvWorkspace(root);
    final updated = (await reopened.clients()).single;
    expect(updated.name, 'Cliente actualizado');
    expect(updated.email, isNull);
    expect(updated.mobile, '+54 9 11 1234 5678');
    expect(updated.group, ['Argentina']);
    expect((await reopened.clientGroups()).last, path);
    await reopened.deleteClient(id);
    final draft = (await reopened.list()).single;
    expect(draft.client.name, 'Cliente original');
    await reopened.replace(draft, draft);
    expect(await reopened.clients(), isEmpty);
    expect(await reopened.clientGroups(), hasLength(3));
  });

  test(
    'clears the local CSVs, earlier snapshots and the downloaded invoice index',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-reset-');
      addTearDown(() => root.delete(recursive: true));
      final workspace = CsvWorkspace(root);
      await workspace.initialize();
      await workspace.addClient(
        const Client(id: 'one', name: 'Cliente', taxId: '20100000017'),
      );
      final index = await File(p.join(root.path, 'issued_invoices.csv'))
          .writeAsString('old index');

      await workspace.clearCsvFiles();
      expect(await index.exists(), isFalse);
      expect(await workspace.clients(), isEmpty);
      expect(await workspace.list(), isEmpty);
      expect(await workspace.products(), isEmpty);
      expect(await workspace.pendingCount(), 0);
      final snapshots = await root
          .list()
          .where((entry) => entry is Directory)
          .toList();
      expect(snapshots, hasLength(1));
    },
  );

  test(
    'initializes catalogs and persists drafts and pending changes together',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-csv-');
      addTearDown(() => root.delete(recursive: true));
      final workspace = CsvWorkspace(root);
      await workspace.initialize();

      final initial = Directory(p.join(root.path, 'snapshot_000000000001'));
      for (final entry in {
        ...tableHeaders,
        'pending_changes': pendingHeader,
      }.entries) {
        if (catalogTables.contains(entry.key)) {
          expect(
            await File(p.join(initial.path, '${entry.key}.json'))
                .readAsString(),
            '[]',
          );
          continue;
        }
        final text = await File(p.join(initial.path, '${entry.key}.csv'))
            .readAsString();
        expect(csv.decode(text), [entry.value]);
      }

      await Future.wait([
        workspace.addClient(
          const Client(id: '1', name: 'Fábrica, SA', taxId: '20100000017'),
        ),
        workspace.addClient(
          const Client(id: '2', name: 'Taller "Sur"', taxId: '20100000025'),
        ),
      ]);
      final clients = await workspace.clients();
      await workspace.save(
        InvoiceDraft(
          client: clients.first,
          description: 'Trabajo con coma, acento y "comillas"',
          quantity: Quantity.tryParse('1,5')!,
          unitPrice: Money.tryParse('12,35')!,
        ),
      );
      // A process may have stopped before publishing a staging directory.
      await Directory(p.join(root.path, '.staging_interrupted')).create();
      final reopened = CsvWorkspace(root);
      await reopened.initialize();
      expect((await reopened.clients()).map((client) => client.name), [
        'Fábrica, SA',
        'Taller "Sur"',
      ]);
      final draft = (await reopened.list()).single;
      expect(draft.description, 'Trabajo con coma, acento y "comillas"');
      expect(draft.subtotal.display, r'$ 18,53');
      expect(await reopened.pendingCount(), 5);

      final pending = csv
          .decode(
            await File(
              p.join(root.path, 'snapshot_000000000004', 'pending_changes.csv'),
            ).readAsString(),
          )
          .skip(1)
          .toList();
      expect(pending.map((row) => row[0]).toSet().length, 5);
      expect(pending.map((row) => row[1]).toSet().length, 1);
      expect(pending.map((row) => row[8]), everyElement('pending'));
      expect(
        (jsonDecode(pending.last[6] as String) as Map)['subtotal'],
        '18.53',
      );
      await reopened.save(
        InvoiceDraft.withItems(
          client: clients.first,
          items: draft.items,
          creditNoteFor: (documentType: 11, pointOfSale: 6, number: 42),
        ),
      );
      final credit = (await CsvWorkspace(root).list()).first;
      expect(credit.creditNoteFor, (
        documentType: 11,
        pointOfSale: 6,
        number: 42,
      ));
    },
  );

  test('persists multiple items and changes catalog prices without rewriting drafts', () async {
    final root = await Directory.systemTemp.createTemp('arcade-csv-');
    addTearDown(() => root.delete(recursive: true));
    final workspace = CsvWorkspace(root);
    await workspace.initialize();
    const client = Client(
      id: '20100000017',
      name: 'Cliente simulado',
      taxId: '20100000017',
      address: 'Calle de Prueba 1',
    );
    InvoiceItem item(String price, {String? sku, String? productId}) =>
        InvoiceItem(
          description: 'Servicio',
          quantity: Quantity.tryParse('2')!,
          unitPrice: Money.tryParse(price)!,
          sku: sku,
          productId: productId,
        );
    await workspace.save(
      InvoiceDraft.withItems(
        client: client,
        templateId: 'estandar',
        templateVersion: '2',
        items: [
          item('100', sku: 'SERV'),
          item('50'),
        ],
      ),
    );
    final products = await workspace.products();
    expect(products.map((p) => p.id).toSet(), hasLength(2));

    await workspace.save(
      InvoiceDraft.withItems(
        client: client,
        items: [
          item('120', sku: 'serv'),
          item('60', productId: products.last.id),
        ],
      ),
    );
    expect((await workspace.clients()).single.taxId, client.taxId);
    expect((await workspace.products()).map((p) => p.unitPrice.display), [
      r'$ 120,00',
      r'$ 60,00',
    ]);
    final drafts = await workspace.list();
    expect(drafts.first.subtotal.display, r'$ 360,00');
    expect(drafts.last.templateId, 'estandar');
    expect(drafts.last.templateVersion, '2');
    expect(drafts.last.subtotal.display, r'$ 300,00');
    expect(
      drafts.last.items.map((item) => item.productId),
      products.map((product) => product.id),
    );
  });

  test(
    'stores an unidentified consumer draft outside the client catalog',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-draft-');
      addTearDown(() => root.delete(recursive: true));
      final workspace = CsvWorkspace(root);
      await workspace.initialize();
      await workspace.save(
        InvoiceDraft(
          client: unidentifiedFinalConsumer,
          description: 'Servicio',
          quantity: Quantity.tryParse('1')!,
          unitPrice: Money.tryParse('120')!,
        ),
      );

      final draft = (await CsvWorkspace(root).list()).single;
      expect(draft.client.id, unidentifiedFinalConsumer.id);
      expect(draft.client.taxId, isNull);
      expect(await workspace.clients(), isEmpty);
      expect(
        (await workspace.catalogSyncSnapshot('clients')).mutations,
        isEmpty,
      );
    },
  );

  test('migrates schema 1 through all four steps in one snapshot', () async {
    final root = await Directory.systemTemp.createTemp('arcade-migrate-');
    addTearDown(() => root.delete(recursive: true));
    final legacy = await _legacySnapshot(root, 1);
    await File(p.join(legacy.path, 'clients.csv'))
        .writeAsString('id,name\n20100000017,Cliente');
    await File(p.join(legacy.path, 'products.csv'))
        .writeAsString('id,name,unit_price_ars\n42,Producto,3.50');
    await _writeLegacyCsv(
      legacy,
      'invoices',
      tableHeaders['invoices']!.take(7).toList(),
      [
        [
          'draft-1',
          '20100000017',
          'Cliente',
          'draft',
          'ARS',
          '3.50',
          '2026-11-01',
        ],
      ],
    );
    await _writeLegacyCsv(
      legacy,
      'invoice_items',
      tableHeaders['invoice_items']!.take(6).toList(),
      [
        ['line-1', 'draft-1', 'Producto', '1.000', '3.50', '3.50'],
      ],
    );
    await _writeLegacyCsv(legacy, 'pending_changes', pendingHeader, [
      [
        'op',
        'device',
        'clients',
        '20100000017',
        'alta',
        '',
        '{"id":"20100000017","name":"Cliente"}',
        '2026-11-01',
        'pending',
        '0',
        '',
      ],
    ]);

    final workspace = CsvWorkspace(root);
    expect((await workspace.clients()).single.taxId, '20100000017');
    expect((await workspace.products()).single.id, '42');
    final draft = (await workspace.list()).single;
    expect(draft.client.id, '20100000017');
    expect(draft.items.single.description, 'Producto');
    expect(await workspace.pendingCount(), 1);
    expect(await _schemaAt(root, 1), 1);
    expect(await _schemaAt(root, 2), 7);
    expect((await CsvWorkspace(root).clients()).single.name, 'Cliente');
    expect(
      await Directory(p.join(root.path, 'snapshot_000000000003')).exists(),
      isFalse,
    );
  });

  test('keeps schema 1 unchanged when a client has no tax identity', () async {
    final root = await Directory.systemTemp.createTemp('arcade-migrate-');
    addTearDown(() => root.delete(recursive: true));
    final legacy = await _legacySnapshot(root, 1);
    final clients = File(p.join(legacy.path, 'clients.csv'));
    const contents = 'id,name\nb2843e56-b19a-4d60-86e5-45887036acd3,Cliente';
    await clients.writeAsString(contents);
    await expectLater(
      CsvWorkspace(root).initialize(),
      throwsA(
        isA<WorkspaceFailure>().having(
          (error) => error.message,
          'message',
          contains('carece de CUIT/CUIL'),
        ),
      ),
    );
    expect(await clients.readAsString(), contents);
    expect(await _schemaAt(root, 1), 1);
    expect(
      await Directory(p.join(root.path, 'snapshot_000000000002')).exists(),
      isFalse,
    );
  });

  for (final version in [2, 3, 4]) {
    test('migrates schema $version CSV catalogs', () async {
      final root = await Directory.systemTemp.createTemp('arcade-migrate-');
      addTearDown(() => root.delete(recursive: true));
      final legacy = await _legacySnapshot(root, version);
      final header = tableHeaders['clients']!
          .take(version == 4 ? 7 : 4)
          .toList();
      await _writeLegacyCsv(legacy, 'clients', header, [
        [
          '20100000017',
          'Cliente',
          '20100000017',
          '',
          if (version == 4) ...['', '', ''],
        ],
      ]);
      final workspace = CsvWorkspace(root);
      await workspace.initialize();
      expect((await workspace.clients()).single.name, 'Cliente');
      expect(await _schemaAt(root, 2), 7);
    });
  }

  test(
    'migrates schema 4 JSON client groups and stops on ambiguous paths',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-migrate-');
      addTearDown(() => root.delete(recursive: true));
      final legacy = await _legacySnapshot(root, 4);
      for (final table in catalogTables) {
        await File(p.join(legacy.path, '$table.csv')).delete();
        await File(p.join(legacy.path, '$table.json')).writeAsString('[]');
      }
      final clients = File(p.join(legacy.path, 'clients.json'));
      final records = [
        {
          'id': 'group-1',
          'group': ['Salud'],
        },
        {
          'tax_id': '20100000017',
          'name': 'Cliente',
          'group': ['Salud'],
        },
      ];
      final ambiguous = jsonEncode([
        ...records,
        {
          'id': 'group-2',
          'group': ['Salud'],
        },
      ]);
      await clients.writeAsString(ambiguous);
      final workspace = CsvWorkspace(root);
      await expectLater(
        workspace.initialize(),
        throwsA(
          isA<WorkspaceFailure>().having(
            (e) => e.message,
            'message',
            contains('misma ruta'),
          ),
        ),
      );
      expect(await clients.readAsString(), ambiguous);
      expect(await _schemaAt(root, 1), 4);
      expect(
        await Directory(p.join(root.path, 'snapshot_000000000002')).exists(),
        isFalse,
      );

      await clients.writeAsString(jsonEncode(records));
      await workspace.initialize();
      expect((await workspace.clients()).single.group, ['Salud']);
      expect(await _schemaAt(root, 2), 7);
    },
  );

  test('migrates v5 client JSON and preserves its Drive checksum', () async {
    final root = await Directory.systemTemp.createTemp('arcade-migrate-v5-');
    addTearDown(() => root.delete(recursive: true));
    final legacy = await _legacySnapshot(root, 5);
    const oldRecord =
        '{"tax_id":"20100000017","name":"Cliente","email":"cliente@example.com"}';
    for (final table in catalogTables) {
      await File(p.join(legacy.path, '$table.csv')).delete();
      await File(p.join(legacy.path, '$table.json'))
          .writeAsString(table == 'clients' ? '[$oldRecord]' : '[]');
    }
    final workspace = CsvWorkspace(root);
    final client = (await workspace.clients()).single;
    expect(client.email, 'cliente@example.com');
    expect(client.gender, isNull);
    expect(client.title, isNull);
    expect(client.firstName, isNull);
    expect(client.lastName, isNull);
    expect(client.personType, isNull);
    expect(await _schemaAt(root, 2), 7);
    final migrated = File(
      p.join(root.path, 'snapshot_000000000002', 'clients.json'),
    );
    expect(await migrated.readAsString(), '[$oldRecord]');

    await workspace.updateClient(
      Client(
        id: client.id,
        name: client.name,
        taxId: client.taxId,
        email: client.email,
        gender: ClientGender.feminine,
        title: 'Dra.',
        firstName: 'Ana María',
        lastName: 'De la Cruz',
        personType: ClientPersonType.individual,
      ),
    );
    final updated = (await CsvWorkspace(root).clients()).single;
    expect(updated.gender, ClientGender.feminine);
    expect(updated.title, 'Dra.');
    expect(updated.firstName, 'Ana María');
    expect(updated.lastName, 'De la Cruz');
    expect(updated.personType, ClientPersonType.individual);
    final changes = await root
        .list()
        .where((entity) => p.basename(entity.path) == 'snapshot_000000000003')
        .single;
    final saved = jsonDecode(
      await File(p.join(changes.path, 'clients.json')).readAsString(),
    ) as List;
    expect(saved.single, containsPair('gender', 'feminine'));
    expect(saved.single, containsPair('title', 'Dra.'));
    expect(saved.single, isNot(contains('time_zone')));
  });

  test('drops the legacy time zone while migrating a v6 client JSON', () async {
    final root = await Directory.systemTemp.createTemp('arcade-migrate-v6-');
    addTearDown(() => root.delete(recursive: true));
    final legacy = await _legacySnapshot(root, 6);
    for (final table in catalogTables) {
      await File(p.join(legacy.path, '$table.csv')).delete();
      await File(p.join(legacy.path, '$table.json')).writeAsString(
        table == 'clients'
            ? '[{"tax_id":"20100000017","name":"Ana Ruiz","time_zone":"Europe/Madrid","first_name":"Ana","last_name":"Ruiz","person_type":"individual"}]'
            : '[]',
      );
    }
    final client = (await CsvWorkspace(root).clients()).single;
    expect(client.firstName, 'Ana');
    expect(client.lastName, 'Ruiz');
    expect(client.personType, ClientPersonType.individual);
    expect(await _schemaAt(root, 2), 7);
    final clients = File(
      p.join(root.path, 'snapshot_000000000002', 'clients.json'),
    );
    expect(await clients.readAsString(), isNot(contains('time_zone')));
  });

  test('rejects a legacy snapshot without overwriting it', () async {
    final root = await Directory.systemTemp.createTemp('arcade-csv-');
    addTearDown(() => root.delete(recursive: true));
    final snapshot = await Directory(p.join(root.path, 'snapshot_000000000001'))
        .create();
    final metadata = File(p.join(snapshot.path, 'metadata.json'));
    final old = jsonEncode({'schema_version': 1, 'device_id': 'client-device'});
    await metadata.writeAsString(old);
    await expectLater(
      CsvWorkspace(root).initialize(),
      throwsA(isA<WorkspaceFailure>()),
    );
    expect(await metadata.readAsString(), old);
  });

  test('rejects a damaged committed snapshot without replacing it', () async {
    final root = await Directory.systemTemp.createTemp('arcade-csv-');
    addTearDown(() => root.delete(recursive: true));
    final workspace = CsvWorkspace(root);
    await workspace.initialize();
    final file = File(
      p.join(root.path, 'snapshot_000000000001', 'clients.json'),
    );
    await file.writeAsString('bad,header');
    await expectLater(CsvWorkspace(root).initialize(), throwsFormatException);
    expect(await file.readAsString(), 'bad,header');
    expect(
      await Directory(p.join(root.path, 'snapshot_000000000002')).exists(),
      isFalse,
    );
  });
}

Future<Directory> _legacySnapshot(Directory root, int version) async {
  final directory = await Directory(p.join(root.path, 'snapshot_000000000001'))
      .create();
  await File(p.join(directory.path, 'metadata.json')).writeAsString(
    jsonEncode({'schema_version': version, 'device_id': 'device'}),
  );
  final headers = {
    'clients': version == 1
        ? ['id', 'name']
        : version == 6
        ? workspaceHeadersV6['clients']!
        : tableHeaders['clients']!.take(version >= 4 ? 7 : 4).toList(),
    'products': version == 1
        ? ['id', 'name', 'unit_price_ars']
        : tableHeaders['products']!.take(version >= 5 ? 5 : 4).toList(),
    'templates': tableHeaders['templates']!.take(version == 1 ? 4 : 6).toList(),
    'invoices': tableHeaders['invoices']!
        .take([7, 17, 18, 19, 19, 19][version - 1])
        .toList(),
    'invoice_items': tableHeaders['invoice_items']!
        .take(version == 1 ? 6 : 8)
        .toList(),
    'pending_changes': pendingHeader,
  };
  for (final entry in headers.entries) {
    await _writeLegacyCsv(directory, entry.key, entry.value, []);
  }
  return directory;
}

Future<void> _writeLegacyCsv(
  Directory directory,
  String table,
  List<String> header,
  List<List<String>> rows,
) =>
    File(p.join(directory.path, '$table.csv'))
        .writeAsString(Csv().encode([header, ...rows]));

Future<Object?> _schemaAt(Directory root, int generation) async {
  final suffix = generation.toString().padLeft(12, '0');
  final metadata = File(p.join(root.path, 'snapshot_$suffix', 'metadata.json'));
  return (jsonDecode(await metadata.readAsString()) as Map)['schema_version'];
}
