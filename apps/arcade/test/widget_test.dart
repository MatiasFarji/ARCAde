import 'dart:async';

import 'package:arca_client/arca_client.dart';
import 'package:arcade/onboarding.dart';
import 'package:arcade/arca_certificate_dialog.dart';
import 'package:arcade/app_configuration.dart';
import 'package:arcade/billing_statistics.dart';
import 'package:arcade/bulk_billing.dart';
import 'package:arcade/draft_editor.dart';
import 'package:arcade/email_templates.dart';
import 'package:arcade/billing_period_fields.dart';
import 'package:arcade/main.dart';
import 'package:arcade/client_details_dialog.dart';
import 'package:arcade/client_lookup.dart';
import 'package:arcade/demo/demo_examples.dart';
import 'package:arcade/catalog_conflict_dialog.dart';
import 'package:arcade/storage/catalog_sync.dart';
import 'package:arcade/invoice_index.dart';
import 'package:arcade/invoice_search.dart';
import 'package:arcade/invoice_pdf.dart';
import 'package:arcade/release_manifest.dart';
import 'package:arcade/release_updates.dart';
import 'package:arcade/workspace.dart';
import 'package:arcade/whatsapp_guide_image.dart';
import 'package:arcade/whatsapp_pairing_dialog.dart';
import 'package:arcade/workspace_profiles.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

void main() {
  testWidgets('la guía bloquea clics y foco fuera del área resaltada', (
    tester,
  ) async {
    final target = GlobalKey();
    final outsideFocus = FocusNode();
    addTearDown(outsideFocus.dispose);
    var outsideClicks = 0;
    var insideClicks = 0;
    var paused = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => Stack(
              fit: StackFit.expand,
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: TextButton(
                    focusNode: outsideFocus,
                    onPressed: () => outsideClicks++,
                    child: const Text('Fuera de la guía'),
                  ),
                ),
                Center(
                  child: TextButton(
                    key: target,
                    onPressed: () => insideClicks++,
                    child: const Text('Paso activo'),
                  ),
                ),
                if (!paused)
                  GuideOverlay(
                    target: target,
                    step: GuideStep.drive,
                    onPause: () => update(() => paused = true),
                    onContinue: null,
                    continueLabel: 'Continuar',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final outside = find.text('Fuera de la guía');
    await tester.tapAt(tester.getCenter(outside));
    expect(outsideClicks, 0);
    outsideFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(outsideFocus.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(outsideFocus.hasFocus, isFalse);
    await tester.tap(find.text('Paso activo'));
    expect(insideClicks, 1);
    await tester.tap(find.text('Pausar la guía'));
    await tester.pumpAndSettle();
    await tester.tap(outside);
    expect(outsideClicks, 1);
  });

  testWidgets('la guía arranca, se pausa y retoma desde Configuración', (
    tester,
  ) async {
    final workspace = _TestWorkspace();
    final states = <String>[];
    await tester.pumpWidget(
      ArcadeApp(
        repository: workspace,
        workspace: workspace,
        onDemoModeChanged: (_) async {},
        onGuideChanged: states.add,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('¿Cómo querés empezar?'), findsOneWidget);
    await tester.tap(find.text('Modo real'));
    await tester.pumpAndSettle();
    expect(states.last, 'drive');
    expect(
      find.text('Vinculá Google Drive para guardar y sincronizar tus datos.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Pausar la guía'));
    await tester.pumpAndSettle();
    expect(states.last, 'paused:drive');
    expect(
      find.text('Tocá ? en Configuración para reanudar la guía.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(
      find.text('Tocá ? en Configuración para reanudar la guía.'),
      findsNothing,
    );
    await tester.tap(find.byTooltip('Guía de inicio'));
    await tester.pumpAndSettle();
    expect(states.last, 'drive');
    expect(find.text('Pausar la guía'), findsOneWidget);
  });

  testWidgets(
    'la práctica real omite la configuración lista y no solicita CAE',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final workspace = _TestWorkspace(
        initialStatus: ConnectionStatus.linked,
        certificate: (cuit: '20100000017', expiresAt: DateTime(2035)),
      );
      await tester.pumpWidget(
        ArcadeApp(
          repository: workspace,
          workspace: workspace,
          initialGuide: 'drive',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Vinculá Google Drive para guardar y sincronizar tus datos.'),
        findsNothing,
      );
      await tester.tap(find.text('Practicar sin emitir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nuevo comprobante'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Continuar'));
      await tester.pumpAndSettle();
      final customer = find.widgetWithText(TextFormField, 'Cliente');
      await tester.enterText(customer, 'Consumidor final');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Consumidor final sin identificar').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Concepto'),
        'Práctica',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Cantidad'),
        '1',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Precio unitario (ARS)'),
        '100',
      );
      await tester.pumpAndSettle();
      final vat = find.byType(DropdownButtonFormField<int>);
      await tester.ensureVisible(vat);
      await tester.tap(vat);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Consumidor Final').last);
      await tester.pumpAndSettle();
      final review = find.text('Revisar emisión');
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text('Revisar comprobante de práctica'), findsOneWidget);
      expect(find.text('Confirmar y solicitar CAE'), findsNothing);
      await tester.tap(find.text('Terminar práctica'));
      await tester.pumpAndSettle();
      expect(workspace.lastIssuedDraft, isNull);
      expect(await workspace.list(), isEmpty);
      expect(
        find.text('Agregar consumidor final sin identificar'),
        findsOneWidget,
      );
    },
  );

  testWidgets('el CUIT de práctica es seleccionable', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: DraftEditor(clients: [], demo: true, guided: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SelectableText && widget.data == '30900000002',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'the client editor only shows name fields for its registered type',
    (tester) async {
      var client = const Client(
        id: '1',
        name: 'Estudio García SRL',
        personType: ClientPersonType.company,
      );
      Client? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => saved = await showClientDetails(
                  context,
                  client,
                  [],
                  editing: true,
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      final legalName = find.widgetWithText(TextFormField, 'Razón social');
      expect(legalName, findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Nombres'), findsNothing);
      expect(find.widgetWithText(TextFormField, 'Apellidos'), findsNothing);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      await tester.enterText(legalName, 'Estudio García y Asociados SRL');
      await tester.tap(find.text('Guardar cliente'));
      await tester.pumpAndSettle();
      expect(saved?.name, 'Estudio García y Asociados SRL');
      expect(saved?.personType, ClientPersonType.company);

      client = const Client(
        id: '2',
        name: 'Ana María García López',
        firstName: 'Ana María',
        lastName: 'García López',
        personType: ClientPersonType.individual,
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(legalName, findsNothing);
      expect(find.widgetWithText(TextFormField, 'Nombres'), findsOneWidget);
      final lastName = find.widgetWithText(TextFormField, 'Apellidos');
      expect(lastName, findsOneWidget);
      final gender = find.byType(DropdownButtonFormField<String>).first;
      await tester.ensureVisible(gender);
      expect(find.text('Género'), findsOneWidget);
      expect(find.text('Sin especificar'), findsNothing);
      await tester.tap(gender);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Femenino').last);
      await tester.pumpAndSettle();
      expect(find.text('Femenino'), findsOneWidget);
      await tester.tap(gender);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Género').last);
      await tester.pumpAndSettle();
      await tester.enterText(lastName, 'De la Cruz');
      await tester.tap(find.text('Guardar cliente'));
      await tester.pumpAndSettle();
      expect(saved?.name, 'Ana María De la Cruz');
      expect(saved?.personType, ClientPersonType.individual);
      expect(saved?.gender, isNull);
    },
  );

  testWidgets('filtra códigos de país y guarda el teléfono internacional', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Client? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => saved = await showClientDetails(
                context,
                const Client(id: '1', name: 'Ana'),
                [],
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    final country = find.byTooltip('Country code');
    await tester.ensureVisible(country);
    expect(find.text('+54'), findsOneWidget);
    expect(find.text('Teléfono (opcional)'), findsOneWidget);
    expect(
      tester.getTopLeft(country).dy,
      tester.getTopLeft(find.byKey(const ValueKey('client-phone-number'))).dy,
    );
    expect(find.byTooltip('Area code'), findsOneWidget);
    expect(find.text('Zona horaria (opcional)'), findsNothing);
    expect(find.text('Grupo'), findsNothing);
    final area = find.byTooltip('Area code');
    expect(find.text('9'), findsOneWidget);
    await tester.ensureVisible(area);
    await tester.tap(area);
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Buscar por nombre o código');
    await tester.enterText(search, '2966');
    await tester.pumpAndSettle();
    await tester.tap(find.text('2966 · Rio Gallegos'));
    await tester.pumpAndSettle();
    final phone = find.byKey(const ValueKey('client-phone-number'));
    await tester.ensureVisible(phone);
    await tester.enterText(phone, '234567');
    await tester.tap(find.text('Guardar cliente'));
    await tester.pumpAndSettle();
    expect(saved?.mobile, '+5492966234567');
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(country);
    await tester.tap(country);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Buscar por nombre o código'),
      '+598',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('+598 · Uruguay'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Area code'), findsNothing);
    await tester.ensureVisible(phone);
    await tester.enterText(phone, '99123456');
    await tester.tap(find.text('Guardar cliente'));
    await tester.pumpAndSettle();
    expect(saved?.mobile, '+59899123456');
  });

  testWidgets('WhatsApp settings expose direct unlink and diagnostic reset', (
    tester,
  ) async {
    final workspace = _PairingWorkspace()..address = 'stored';
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();
    final force = find.text('Forzar desvinculación de WhatsApp');
    final unlink = find.text('Desvincular WhatsApp');
    final configure = find.text('Configurar WhatsApp');
    expect(force, findsNothing);
    expect(configure, findsNothing);
    expect(unlink, findsOneWidget);
    for (final key in [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit7,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pumpAndSettle();
    await tester.ensureVisible(force);
    await tester.tap(force);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar autorización'));
    await tester.pumpAndSettle();
    expect(workspace.address, isNull);
    expect(unlink, findsNothing);
    expect(configure, findsOneWidget);
  });

  testWidgets('WhatsApp clears local pairing when remote unlink fails', (
    tester,
  ) async {
    final workspace = _PairingWorkspace()..address = 'stored';
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();
    final unlink = find.text('Desvincular WhatsApp');
    await tester.ensureVisible(unlink);
    await tester.tap(unlink);
    await tester.pumpAndSettle();
    expect(workspace.address, isNull);
    expect(unlink, findsNothing);
    expect(find.text('Configurar WhatsApp'), findsOneWidget);
    expect(
      find.textContaining(
        'Se borró la autorización del dispositivo y de Drive.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'Android defaults to phone pairing and shows one screenshot per step',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const assets = [
        'open-linked-devices.svg',
        'link-by-phone.svg',
        'enter-link-code.svg',
      ];
      final pairingTrace = <String>[];
      final artwork = await tester.runAsync(() async => {
        for (final asset in assets)
          'assets/whatsapp/$asset': await rootBundle.loadString(
            'assets/whatsapp/$asset',
          ),
      });
      final illustration = find.byType(WhatsAppGuideImage);
      final vectorPaint = find.descendant(
        of: illustration,
        matching: find.byType(CustomPaint),
      );
      void expectStep(int index) {
        expect(illustration, findsOneWidget);
        expect(vectorPaint, findsOneWidget);
        expect(
          tester.widget<WhatsAppGuideImage>(illustration).asset,
          'assets/whatsapp/${assets[index]}',
        );
      }

      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _GuideTestAssetBundle(artwork!),
          child: MaterialApp(
            home: WhatsAppPairingDialog(
              workspace: _PairingWorkspace(),
              trace: pairingTrace.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tu número de WhatsApp'), findsOneWidget);
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      expect(find.text('+54'), findsOneWidget);
      expect(find.byTooltip('Area code'), findsOneWidget);
      await tester.tap(find.text('Generar código'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid phone number.'), findsOneWidget);
      expect(pairingTrace, isEmpty);
      await tester.tap(find.text('Instrucciones'));
      await tester.pumpAndSettle();
      expectStep(0);
      expect(find.text('1 / 3'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      expectStep(1);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      expectStep(2);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      await tester.tap(find.text('QR'));
      expect(pairingTrace, contains('Vinculación por QR iniciada.'));
      await tester.pumpAndSettle();
      expect(find.text('Generar QR'), findsNothing);
      await tester.tap(find.text('Instrucciones'));
      await tester.pumpAndSettle();
      expectStep(0);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
    },
  );

  testWidgets(
    'muestra la guía de iPhone en iOS y permite elegirla en escritorio',
    (tester) async {
      const androidAsset = 'assets/whatsapp/open-linked-devices.svg';
      const iphoneAsset = 'assets/whatsapp/open-linked-devices-iphone.svg';
      final assets = await tester.runAsync(() async => {
        androidAsset: await rootBundle.loadString(androidAsset),
        iphoneAsset: await rootBundle.loadString(iphoneAsset),
      });
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _GuideTestAssetBundle(assets!),
          child: MaterialApp(
            home: WhatsAppPairingDialog(workspace: _PairingWorkspace()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Instrucciones'));
      await tester.pumpAndSettle();

      final illustration = find.byType(WhatsAppGuideImage);
      if (defaultTargetPlatform != TargetPlatform.iOS) {
        expect(
          tester.widget<WhatsAppGuideImage>(illustration).asset,
          androidAsset,
        );
        await tester.tap(find.text('iPhone'));
        await tester.pumpAndSettle();
      }
      expect(tester.widget<WhatsAppGuideImage>(illustration).asset, iphoneAsset);
      expect(
        find.descendant(of: illustration, matching: find.byType(CustomPaint)),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.linux}),
  );

  testWidgets('ofrece consumidor final sin un catálogo de clientes', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: DraftEditor(clients: [], demo: false)),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Cliente'),
      'final consumer',
    );
    await tester.pumpAndSettle();
    final consumer = find.text('Unidentified final consumer');
    await tester.tap(consumer.last);
    await tester.pumpAndSettle();
    expect(consumer, findsOneWidget);
  });

  testWidgets('el botón junto al cliente abre la búsqueda unificada', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: DraftEditor(
          clients: [
            Client(id: 'alex', name: 'Alex Ejemplo', taxId: '20100000017'),
          ],
          demo: false,
          padron: DemoPadronService(),
        ),
      ),
    );
    final field = find.widgetWithText(TextFormField, 'Cliente');
    final add = find.byTooltip('New customer');
    expect(tester.getRect(add).left, greaterThan(tester.getRect(field).right));
    expect(find.text('Buscar cliente por DNI o CUIT/CUIL'), findsNothing);
    expect(
      find.text('Buscar cliente por Nombre / Razón social (Beta)'),
      findsNothing,
    );

    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'DNI, CUIT, CUIL o nombre y apellido'),
      '10000001',
    );
    await tester.tap(find.widgetWithText(TextButton, 'Buscar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Usar cliente'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Alex Ejemplo'), findsOneWidget);
  });

  testWidgets('agrega y quita filas de consumidor final en un lote', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BulkBilling(
            workspace: _TestBulkWorkspace(),
            statisticsEnabled: false,
            onIssue: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final add = find.text('Agregar consumidor final sin identificar');
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Consumidor final sin identificar'), findsNWidgets(2));
    await tester.tap(find.widgetWithIcon(IconButton, Icons.close).first);
    await tester.pumpAndSettle();
    expect(find.text('Consumidor final sin identificar'), findsOneWidget);
  });

  testWidgets('combina campos elegidos de dos versiones de un cliente', (
    tester,
  ) async {
    const id = '20100000017';
    const conflict = CatalogConflict(
      table: 'clients',
      local: [id, 'Nombre local', id, '', 'local@example.com', '', ''],
      localDeleted: false,
      remote: [
        [id, 'Nombre en Drive', id, '', 'drive@example.com', '', ''],
      ],
      base: 'revision',
      modifiedAt: [],
    );
    CatalogConflictChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await showCatalogConflict(context, conflict),
              child: const Text('Abrir revisión'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir revisión'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Guardar versión elegida'),
          )
          .onPressed,
      isNull,
    );
    final table = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(Table),
    );
    expect(table, findsOneWidget);
    Finder value(String text) =>
        find.descendant(of: table, matching: find.text(text));
    expect(value('On this device'), findsOneWidget);
    expect(value('In Drive'), findsOneWidget);
    expect(value('Nombre en Drive'), findsOneWidget);
    expect(value('local@example.com'), findsOneWidget);
    await tester.tap(value('Nombre local'));
    await tester.tap(value('drive@example.com'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar versión elegida'));
    await tester.pumpAndSettle();
    expect(result?.row, [
      id,
      'Nombre local',
      id,
      '',
      'drive@example.com',
      '',
      '',
    ]);
  });

  testWidgets(
    'compara una baja con los datos que siguen en Drive en pantalla chica',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const row = [
        '00000000-0000-7000-8000-000000000003',
        'Producto de prueba',
        '25.00',
        'SKU-123',
        '',
      ];
      const conflict = CatalogConflict(
        table: 'products',
        local: row,
        localDeleted: true,
        remote: [row],
        base: 'revision',
        modifiedAt: [],
      );
      CatalogConflictChoice? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await showCatalogConflict(context, conflict),
                child: const Text('Abrir revisión'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir revisión'));
      await tester.pumpAndSettle();
      final table = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Table),
      );
      Finder value(String text) =>
          find.descendant(of: table, matching: find.text(text));
      expect(value('Registro eliminado'), findsOneWidget);
      expect(value('Producto de prueba'), findsOneWidget);
      expect(value('25.00 ARS'), findsOneWidget);
      expect(value('SKU-123'), findsOneWidget);
      final keepDrive = find.byKey(const ValueKey(('keep', 1)));
      await tester.ensureVisible(keepDrive);
      await tester.pumpAndSettle();
      await tester.tap(keepDrive);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Guardar versión elegida'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Guardar versión elegida'));
      await tester.pumpAndSettle();
      expect(result?.row, row);
    },
  );

  testWidgets(
    'shows WhatsApp invoice selection only when a sender is available',
    (tester) async {
      IssuedInvoice invoice(int number, String customer) => IssuedInvoice(
        id: FiscalRequestId(
          issuer: '20100000017',
          pointOfSale: 6,
          documentType: 11,
          number: number,
        ),
        cae: '12345678901234',
        customer: customer,
        total: Money.tryParse('12')!,
        issuedAt: DateTime(2026, 11, 29),
      );
      final matches = [
        for (var number = invoicePageSize + 1; number > 0; number--)
          invoice(number, 'Cliente'),
      ];
      final withoutPhone = matches.first;
      final withoutPhoneOnNextPage = matches.last;
      final index = Future<InvoiceIndex>.value(
        DemoInvoiceIndex([invoice(99, 'Otro receptor'), ...matches]),
      );
      List<IssuedInvoice>? selected;
      final selectionTarget = GlobalKey();
      final selectionModes = <InvoiceSelection?>[];
      final confirmTarget = GlobalKey();
      Widget app({required bool configured}) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InvoiceSearch(
              invoices: index,
              onRefresh: null,
              selectionKey: selectionTarget,
              confirmationKey: confirmTarget,
              onSelectionChanged: selectionModes.add,
              onWhatsApp: configured
                  ? (invoices) async {
                      selected = invoices;
                    }
                  : null,
              canSendWhatsApp: (invoice) async =>
                  invoice.key != withoutPhone.key &&
                  invoice.key != withoutPhoneOnNextPage.key,
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(configured: false));
      await tester.pumpAndSettle();
      final send = find.byTooltip('Send invoices via WhatsApp');
      expect(send, findsNothing);
      await tester.pumpWidget(app(configured: true));
      await tester.pumpAndSettle();
      expect(send, findsOneWidget);
      expect(find.byKey(selectionTarget), findsNothing);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.byKey(selectionTarget), findsOneWidget);
      expect(selectionModes, [(exporting: false, ready: false)]);
      await tester.enterText(find.byType(TextField), 'Cliente');
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      final unavailable = find.byKey(ValueKey(withoutPhone.key));
      expect(
        find.descendant(of: unavailable, matching: find.byIcon(Icons.remove)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: unavailable, matching: find.byType(Checkbox)),
        findsNothing,
      );
      final selectPage = find.text('Seleccionar todos los de esta página');
      final selectAll = find.text(
        '¿Seleccionar todos los comprobantes que coinciden con el filtro?',
      );
      final confirm = find.widgetWithText(FilledButton, 'Confirmar');
      await tester.tap(selectPage);
      await tester.pumpAndSettle();
      expect(
        find.text('Selected invoices: ${invoicePageSize - 1}'),
        findsOneWidget,
      );
      expect(find.byKey(confirmTarget), findsOneWidget);
      expect(find.byType(Checkbox), findsNWidgets(invoicePageSize));
      await tester.tap(selectPage);
      await tester.pumpAndSettle();
      expect(selectAll, findsNothing);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(selectPage);
      await tester.pumpAndSettle();
      await tester.tap(selectAll);
      await tester.pumpAndSettle();
      expect(
        find.text('Selected invoices: ${matches.length - 2}'),
        findsOneWidget,
      );
      expect(find.text(matches.last.formattedNumber), findsNothing);
      expect(selected, isNull);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(selected, matches.sublist(1, matches.length - 1));
      expect(find.byKey(selectionTarget), findsNothing);
      expect(selectionModes, [
        (exporting: false, ready: false),
        (exporting: false, ready: true),
        (exporting: false, ready: false),
        (exporting: false, ready: true),
        null,
      ]);
    },
  );

  testWidgets(
    'shows PDFs for credit notes A and B and hides fully credited invoices',
    (tester) async {
      IssuedInvoice? source;
      final documents = [
        for (final type in [1, 3, 6, 8])
          IssuedInvoice(
            id: FiscalRequestId(
              issuer: '20100000017',
              pointOfSale: 6,
              documentType: type,
              number: 1,
            ),
            cae: '12345678901234',
            customer: 'Cliente de prueba',
            total: Money.tryParse('10.00')!,
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InvoiceSearch(
              invoices: Future.value(DemoInvoiceIndex(documents)),
              onRefresh: null,
              onPdf: (_) {},
              onCreditNote: (invoice) => source = invoice,
              credits: Future.value((
                issuer: '20100000017',
                invoiceTypes: {1, 6},
                totals: {
                  (documentType: 1, pointOfSale: 6, number: 1): BigInt.from(
                    1000,
                  ),
                },
              )),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('View or download PDF'), findsNWidgets(4));
      final eligible = find.byTooltip('Create credit note');
      expect(eligible, findsOneWidget);
      await tester.ensureVisible(eligible);
      await tester.tap(eligible);
      expect(source?.id.documentType, 6);
    },
  );

  testWidgets(
    'selecciona clientes y copia celdas por grupo o a todo el lote',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final workspace = _TestBulkWorkspace()
        ..sender = 'sender@example.com'
        ..missingVatTaxId = '20100000017'
        ..billingHints = const BillingStatistics(
          customers: {'20100000017': 5, 'b': 4, 'c': 3, 'd': 1},
          products: {
            '20100000017': {'id:1': 5},
          },
        );
      for (final client in [
        const Client(
          id: 'a',
          name: 'Alicia',
          taxId: '20100000017',
          email: 'alicia@example.com',
          address: 'Calle Uno 123',
          group: ['Grupo A'],
        ),
        const Client(
          id: 'b',
          name: 'Bruno',
          email: 'bruno@example.com',
          group: ['Grupo A'],
        ),
        const Client(id: 'c', name: 'Carla', group: ['Grupo B']),
        const Client(id: 'd', name: 'Damián', group: ['Grupo B']),
      ]) {
        await workspace.addClient(client);
      }
      await workspace.addProduct(
        'Producto preferido',
        Money.tryParse('100')!,
        'P1',
      );
      await tester.pumpWidget(
        ArcadeApp(repository: workspace, workspace: workspace),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Más opciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Facturación masiva'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seleccionar clientes'));
      await tester.pumpAndSettle();
      bool checked(String name) => tester
          .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, name))
          .value!;
      for (final name in ['Alicia', 'Bruno', 'Carla', 'Damián']) {
        expect(checked(name), isFalse);
      }
      for (final name in ['Alicia', 'Bruno', 'Carla']) {
        await tester.tap(find.widgetWithText(CheckboxListTile, name));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('Grupo A'), findsOneWidget);
      expect(find.text('Grupo B'), findsOneWidget);
      expect(find.text('Producto preferido'), findsOneWidget);
      final source = find.text('Producto preferido').first;
      await tester.tap(source);
      await tester.tap(source);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Producto preferido'), findsNWidgets(2));
      await tester.tap(source);
      await tester.tap(source);
      await tester.tap(source);
      await tester.pumpAndSettle();
      expect(find.text('Producto preferido'), findsNWidgets(3));
      expect(find.text('Damián'), findsNothing);

      Finder cell(String client, String name) =>
          find.byKey(ValueKey((client, name)));
      Future<void> tapCell(String client, String name, int count) async {
        final target = cell(client, name);
        await tester.ensureVisible(target);
        for (var tap = 0; tap < count; tap++) {
          await tester.tap(target);
          if ((name.endsWith('Period') || name == 'saleTerms') &&
              tap + 1 < count) {
            await tester.pump(const Duration(milliseconds: 400));
          }
        }
        await tester.pump(const Duration(milliseconds: 510));
        await tester.pumpAndSettle();
      }

      expect(find.text('Períodos facturados'), findsNothing);
      await tapCell('a', 'concept', 1);
      await tester.tap(find.widgetWithText(SimpleDialogOption, 'Servicios'));
      await tester.pumpAndSettle();
      expect(find.text('Períodos facturados'), findsOneWidget);
      final table = find.byKey(const ValueKey('bulk-billing-table'));
      final controller = tester
          .widget<SingleChildScrollView>(table)
          .controller!;
      final left = find.byKey(const ValueKey('bulk-table-left'));
      final right = find.byKey(const ValueKey('bulk-table-right'));
      final desktop = defaultTargetPlatform == TargetPlatform.linux;
      if (desktop) {
        await tester.tap(right);
        await tester.pumpAndSettle();
        expect(controller.offset, greaterThan(0));
        await tester.tap(left);
        await tester.pumpAndSettle();
        expect(controller.offset, 0);
      } else {
        expect(right, findsNothing);
      }
      await tester.drag(
        table,
        const Offset(-300, 0),
        kind: desktop ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(0));

      await tapCell('a', 'concept', 2);
      expect(
        find.descendant(
          of: cell('b', 'concept'),
          matching: find.text('Servicios'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: cell('c', 'concept'),
          matching: find.text('Productos'),
        ),
        findsOneWidget,
      );
      await tapCell('c', 'concept', 1);
      await tester.tap(
        find.widgetWithText(SimpleDialogOption, 'Productos y servicios'),
      );
      await tester.pumpAndSettle();

      final issue = find.text('Previsualizar');
      bool hasPeriod(String client, String selector, String label) => find
          .descendant(of: cell(client, selector), matching: find.text(label))
          .evaluate()
          .isNotEmpty;
      Future<void> selectPeriod(
        String client,
        String selector,
        String label,
        int taps,
      ) async {
        await tapCell(client, selector, taps);
        await tester.tap(
          find.widgetWithText(PopupMenuItem<(int, String)>, label),
        );
        await tester.pumpAndSettle();
      }

      for (final client in ['a', 'b', 'c']) {
        expect(hasPeriod(client, 'servicePeriod', 'Mes anterior'), isTrue);
        expect(hasPeriod(client, 'duePeriod', 'Hoy'), isTrue);
      }
      await selectPeriod('c', 'servicePeriod', 'Mes siguiente', 1);
      await selectPeriod('a', 'duePeriod', 'Fin del próximo mes', 1);
      await tapCell('a', 'duePeriod', 2);
      expect(find.byType(PopupMenuItem<(int, String)>), findsNothing);
      expect(hasPeriod('a', 'duePeriod', 'Fin del próximo mes'), isTrue);
      expect(hasPeriod('b', 'duePeriod', 'Fin del próximo mes'), isTrue);
      expect(hasPeriod('c', 'duePeriod', 'Hoy'), isTrue);
      await tapCell('a', 'duePeriod', 3);
      expect(find.byType(PopupMenuItem<(int, String)>), findsNothing);
      expect(hasPeriod('c', 'duePeriod', 'Fin del próximo mes'), isTrue);
      expect(hasPeriod('c', 'servicePeriod', 'Mes siguiente'), isTrue);
      await tapCell('a', 'servicePeriod', 3);
      expect(find.byType(PopupMenuItem<(int, String)>), findsNothing);
      expect(hasPeriod('c', 'servicePeriod', 'Mes anterior'), isTrue);
      await selectPeriod('a', 'duePeriod', 'Hoy', 1);
      await tapCell('a', 'duePeriod', 3);

      await tapCell('a', 'saleTerms', 1);
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Cheque'));
      await tester.pumpAndSettle();
      await tapCell('a', 'saleTerms', 2);
      expect(hasPeriod('b', 'saleTerms', 'Cheque'), isTrue);
      expect(hasPeriod('c', 'saleTerms', 'Contado'), isTrue);
      await tapCell('a', 'saleTerms', 3);
      expect(hasPeriod('c', 'saleTerms', 'Cheque'), isTrue);
      expect(find.byType(PopupMenuItem<String>), findsNothing);

      Future<void> reviewBatch() async {
        await tester.ensureVisible(issue);
        await tester.tap(issue);
        await tester.pumpAndSettle();
        expect(find.text('Revisar IVA del lote'), findsOneWidget);
        expect(
          find.text('No se pudo determinar el IVA de prueba.'),
          findsOneWidget,
        );
        await tester.tap(find.byType(DropdownButtonFormField<int>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Monotributo de prueba').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continuar'));
        await tester.pumpAndSettle();
      }

      await reviewBatch();
      final dialog = find.byType(AlertDialog);
      Finder inPreview(String label) =>
          find.descendant(of: dialog, matching: find.text(label));
      for (final name in ['Alicia', 'Bruno', 'Carla']) {
        expect(inPreview(name), findsOneWidget);
      }
      for (final label in [
        'Cantidad',
        'Descripción',
        'Precio unitario',
        'Subtotal',
        'Total',
      ]) {
        expect(inPreview(label), findsNWidgets(3));
      }
      for (final label in [
        'Calle Uno 123',
        '20100000017',
        'Cheque',
        'Servicios',
        'Fecha de emisión',
        'Consumidor Final',
        'No se pudo determinar el IVA de prueba.',
      ]) {
        expect(inPreview(label), findsNothing);
      }
      expect(find.textContaining('Punto de venta ARCAde ·'), findsNothing);
      expect(find.text('Confirmar lote en producción'), findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        findsNothing,
      );
      expect(
        find.descendant(of: dialog, matching: find.byType(BillingPeriodFields)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.byType(DropdownButtonFormField<int>),
        ),
        findsNothing,
      );
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      expect(workspace.batchDetails, isEmpty);

      await reviewBatch();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();
      expect(find.text('Enviar comprobantes por email'), findsOneWidget);
      expect(find.text('alicia@example.com'), findsOneWidget);
      expect(find.text('bruno@example.com'), findsOneWidget);
      expect(find.text('Cliente sin correo válido'), findsOneWidget);
      await tester.tap(find.text('Enviar por Gmail'));
      await tester.pumpAndSettle();
      expect(workspace.sentEmails.map((entry) => entry.address), [
        'alicia@example.com',
        'bruno@example.com',
      ]);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(BulkBilling), findsNothing);
      expect(find.byType(InvoiceSearch), findsOneWidget);
      final issueDate = billingIssueDate();
      expect(workspace.batchDetails.map((details) => details.concept), [
        2,
        2,
        3,
      ]);
      expect(workspace.batchDetails.first.receiverAddress, 'Calle Uno 123');
      expect(workspace.batchDetails.map((details) => details.vatId), [6, 5, 5]);
      for (final details in workspace.batchDetails) {
        expect(details.saleTerms, 'Cheque');
        expect(details.period, (
          start: BillingPeriodSelection.format(
            DateTime(issueDate.year, issueDate.month - 1),
          ),
          end: BillingPeriodSelection.format(
            DateTime(issueDate.year, issueDate.month, 0),
          ),
          paymentDue: BillingPeriodSelection.format(issueDate),
        ));
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  for (final (demo, pendingPublication) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      'reintenta el lote sin duplicar (demo: $demo, guardado pendiente: $pendingPublication)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final workspace = _TestBulkWorkspace();
        await workspace.addClient(const Client(id: 'a', name: 'Alicia'));
        await workspace.addClient(const Client(id: 'b', name: 'Bruno'));
        await workspace.addProduct(
          'Producto de prueba',
          Money.tryParse('100')!,
          'P1',
        );

        await tester.pumpWidget(
          ArcadeApp(
            repository: workspace,
            workspace: workspace,
            demoMode: demo,
          ),
        );
        await tester.pumpAndSettle();
        final previouslyIssued = workspace.batchDetails.length;
        await tester.tap(find.byTooltip('Más opciones'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Facturación masiva'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Seleccionar clientes'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(CheckboxListTile, 'Alicia'));
        await tester.tap(find.widgetWithText(CheckboxListTile, 'Bruno'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continuar'));
        await tester.pumpAndSettle();
        final item = find.text('Producto de prueba').first;
        await tester.tap(item);
        await tester.tap(item);
        await tester.pumpAndSettle(const Duration(milliseconds: 350));

        final review = find.text('Previsualizar');
        final confirm = find.widgetWithText(
          FilledButton,
          demo ? 'Simular emisión' : 'Confirmar',
        );
        Future<void> openReview() async {
          await tester.ensureVisible(review);
          await tester.tap(review);
          await tester.pumpAndSettle();
          expect(
            find.text(
              demo
                  ? 'Confirmar lote de demostración'
                  : 'Confirmar lote en producción',
            ),
            findsOneWidget,
          );
        }

        await openReview();
        await tester.tap(find.text('Volver'));
        await tester.pumpAndSettle();
        expect(workspace.batchDetails, hasLength(previouslyIssued));

        if (pendingPublication) {
          workspace.pendingNextCustomer = 'Alicia';
        } else {
          workspace.failNextCustomer = 'Bruno';
        }
        await openReview();
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(workspace.batchCustomers.skip(previouslyIssued), ['Alicia']);
        expect(find.byType(BulkBilling), findsOneWidget);
        expect(
          find.text(pendingPublication ? 'Guardado pendiente' : 'Autorizado'),
          findsOneWidget,
        );
        expect(
          find.text(
            pendingPublication
                ? 'Guardado de prueba pendiente.'
                : 'Emisión de prueba interrumpida.',
          ),
          findsOneWidget,
        );

        await openReview();
        final preview = find.byType(AlertDialog);
        expect(
          find.descendant(of: preview, matching: find.text('Alicia')),
          findsNothing,
        );
        expect(
          find.descendant(of: preview, matching: find.text('Bruno')),
          findsOneWidget,
        );
        await tester.tap(confirm);
        await tester.pumpAndSettle();

        expect(workspace.batchCustomers.skip(previouslyIssued), [
          'Alicia',
          'Bruno',
        ]);
        expect(find.byType(BulkBilling), findsNothing);
        expect(find.textContaining('Alicia · Factura C'), findsOneWidget);
        expect(find.textContaining('Bruno · Factura C'), findsOneWidget);
        expect(
          find.text(demo ? 'Lote de demostración emitido.' : 'Lote emitido.'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('usa el idioma guardado y confirma la preferencia de precios', (
    tester,
  ) async {
    final workspace = _TestConfigurationWorkspace();
    await workspace.addClient(
      const Client(id: 'test-client', name: 'Cliente de prueba'),
    );
    await tester.pumpWidget(
      ArcadeApp(
        repository: workspace,
        workspace: workspace,
        systemLanguage: 'es',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New invoice', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Settings', findRichText: true));
    await tester.pumpAndSettle();
    final vat = find.widgetWithText(SwitchListTile, 'Precio c/IVA');
    expect(tester.widget<SwitchListTile>(vat).value, isFalse);
    await tester.ensureVisible(vat);
    await tester.tap(vat);
    await tester.pumpAndSettle();
    expect(workspace.priceIncludesVat, isTrue);
    expect(tester.widget<SwitchListTile>(vat).value, isTrue);
    final sku = find.ancestor(
      of: find.text('Show SKU as item code on invoices', findRichText: true),
      matching: find.byType(SwitchListTile),
    );
    expect(tester.widget<SwitchListTile>(sku).value, isFalse);
    await tester.ensureVisible(sku);
    await tester.tap(sku);
    await tester.pumpAndSettle();
    expect(workspace.includeSkuOnInvoice, isTrue);
    expect(tester.widget<SwitchListTile>(sku).value, isTrue);
    await tester.tap(find.text('Invoices', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New invoice', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue', findRichText: true));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(TextFormField, 'Precio unitario (ARS)'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(TextFormField, 'Precio unitario con IVA (ARS)'),
      findsNothing,
    );
  });

  testWidgets('permite activar y desactivar la demo desde Configuración', (
    tester,
  ) async {
    final normal = _TestWorkspace();
    final demo = _TestWorkspace();
    var enabled = false;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, update) => ArcadeApp(
          key: ValueKey(enabled),
          repository: enabled ? demo : normal,
          workspace: enabled ? demo : normal,
          demoMode: enabled,
          onDemoModeChanged: (value) async => update(() => enabled = value),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final enable = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Activar modo demo',
    );
    final disable = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && widget.tooltip == 'Desactivar modo demo',
    );

    expect(tester.widget<IconButton>(enable).isSelected, isFalse);
    await tester.tap(enable);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(disable).isSelected, isTrue);
    await tester.tap(disable);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(enable).isSelected, isFalse);
  });

  testWidgets('la interfaz usa el idioma inicial y permite cambiarlo', (
    tester,
  ) async {
    await tester.pumpWidget(
      ArcadeApp(repository: DemoDraftRepository(), systemLanguage: 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.text('New invoice', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Settings', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ES').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comprobantes'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo comprobante'), findsOneWidget);
  });

  testWidgets(
    'el diálogo de certificado devuelve la carpeta después del alta',
    (tester) async {
      Uri? opened;
      final folder = Uri.https('drive.google.com', '/drive/folders/fixture');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () async {
                    opened = await showDialog<Uri>(
                      context: context,
                      builder: (_) => ArcaCertificateDialog(
                        configure: (cuit, password, backupToDrive) async {
                          expect(cuit, '23100000016');
                          expect(password, 'fixture-password');
                          expect(backupToDrive, isFalse);
                          return folder;
                        },
                      ),
                    );
                  },
                  child: const Text('Abrir certificado'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir certificado'));
      await tester.pumpAndSettle();
      expect(find.text('Configurar ARCA'), findsOneWidget);
      expect(find.text('Configurar ARCA en producción'), findsNothing);
      expect(
        find.text('Padrón A5 (Constancia de Inscripción)'),
        findsOneWidget,
      );
      expect(find.text('Padrón A13'), findsOneWidget);
      expect(find.text('Facturación Electrónica (WSFE)'), findsOneWidget);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '23100000016');
      await tester.enterText(fields.at(1), 'fixture-password');
      await tester.tap(find.widgetWithText(FilledButton, 'Continuar'));
      await tester.pumpAndSettle();
      expect(opened, folder);
    },
  );

  testWidgets(
    'el padrón pide elegir entre coincidencias y bloquea un DNI sin resultados',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ClientLookup(
              padron: DemoPadronService(),
              offerNameLookup: false,
            ),
          ),
        ),
      );
      final search = find.text('Buscar en padrón');
      final useClient = find.widgetWithText(FilledButton, 'Usar cliente');

      await tester.enterText(find.byType(TextField), '10000003');
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(find.text('El padrón no encontró ese DNI.'), findsOneWidget);
      expect(tester.widget<FilledButton>(useClient).onPressed, isNull);
      await tester.enterText(find.byType(TextField), '20-10000001-7');
      await tester.tap(find.text('Buscar en padrón'));
      await tester.pumpAndSettle();
      expect(find.text('Alex Ejemplo'), findsOneWidget);
      expect(tester.widget<FilledButton>(useClient).onPressed, isNotNull);

      await tester.enterText(find.byType(TextField), '10000002');
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(find.text('Elegí el CUIT/CUIL del cliente.'), findsOneWidget);
      expect(tester.widget<FilledButton>(useClient).onPressed, isNull);
      await tester.tap(find.text('Dani Ejemplo'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(useClient).onPressed, isNotNull);
    },
  );

  testWidgets('la búsqueda unificada acepta DNI o nombre sin mezclarlos', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClientLookup(
            padron: DemoPadronService(),
            nameProviders: [DemoClientNameProvider()],
          ),
        ),
      ),
    );
    final input = find.byType(TextField);
    final search = find.widgetWithText(TextButton, 'Buscar');
    final controller = tester.widget<TextField>(input).controller!;

    await tester.enterText(input, '10000001');
    await tester.enterText(input, '10000001a');
    expect(controller.text, '10000001');
    await tester.tap(search);
    await tester.pumpAndSettle();
    final numericResult = find.text('Alex Ejemplo');
    expect(tester.widget<Text>(numericResult).textAlign, TextAlign.center);
    final numericRow = tester.widget<Material>(
      find.ancestor(of: numericResult, matching: find.byType(Material)).first,
    );

    await tester.enterText(input, 'Mercado Libre');
    await tester.enterText(input, 'Mercado Libre1');
    expect(controller.text, 'Mercado Libre');
    await tester.tap(search);
    await tester.pumpAndSettle();
    final results = find.byType(AlertDialog).last;
    final nameResult = find.descendant(
      of: results,
      matching: find.text('Mercado Libre (demo)'),
    );
    final nameRow = tester.widget<Material>(
      find.ancestor(of: nameResult, matching: find.byType(Material)).first,
    );
    expect(numericRow.color, nameRow.color);
    expect(numericRow.borderRadius, nameRow.borderRadius);
    expect(
      find.descendant(of: results, matching: find.byType(TextField)),
      findsNothing,
    );
  });

  testWidgets('restaura el perfil predeterminado y respeta su contraseña', (
    tester,
  ) async {
    final workspace = _TestStartupProfileWorkspace();
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, '20100000025');

    final selector = find.byTooltip('Cambiar perfil de ARCA');
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await _openProfileSubmenu(tester, '20100000017');
    await tester.tap(
      find.widgetWithText(MenuItemButton, 'Usar este perfil al abrir'),
    );
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Confirmar');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(workspace.defaultProfile, '20100000025');
    await tester.enterText(
      find.widgetWithText(TextField, 'Contraseña del perfil'),
      'clave',
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(workspace.defaultProfile, '20100000017');
    expect(workspace.activeProfile, '20100000025');

    await tester.tap(selector);
    await tester.pumpAndSettle();
    final defaultRow = find.widgetWithText(SubmenuButton, '20100000017');
    expect(
      find.descendant(of: defaultRow, matching: find.byIcon(Icons.star_rounded)),
      findsOneWidget,
    );
    final add = find.byTooltip('Nuevo perfil');
    final addIcon = find.descendant(of: add, matching: find.byIcon(Icons.add));
    expect(tester.getCenter(addIcon).dx, closeTo(tester.getCenter(add).dx, 1));

    await tester.pumpWidget(const SizedBox.shrink());
    workspace.activeProfile = null;
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, isNull);
    expect(find.widgetWithText(FilledButton, 'Abrir perfil'), findsOneWidget);
  });

  testWidgets('muestra comprobantes locales sin esperar a Drive al abrir', (
    tester,
  ) async {
    final gate = Completer<void>();
    final workspace = _TestStartupProfileWorkspace()..restoreGate = gate.future;
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();

    expect(workspace.activeProfile, isNull);
    expect(find.text('Buscar por número, cliente o CUIT/CUIL'), findsOneWidget);
    expect(find.text('Nuevo comprobante'), findsNothing);
    expect(find.text('Clientes'), findsOneWidget);
    expect(find.byTooltip('Más opciones'), findsOneWidget);
    await tester.tap(find.text('Clientes'));
    await tester.pumpAndSettle();
    expect(find.text('Cliente disponible en caché'), findsOneWidget);
    await tester.tap(find.text('Configuración').last);
    await tester.pump();
    expect(find.text('Google Drive'), findsOneWidget);
    await tester.tap(find.text('Comprobantes').last);
    await tester.pumpAndSettle();
    expect(find.text('Buscar por número, cliente o CUIT/CUIL'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, '20100000025');
    expect(find.text('Nuevo comprobante'), findsOneWidget);
    await tester.tap(find.text('Clientes').last);
    await tester.pumpAndSettle();
    expect(find.text('Nuevo cliente'), findsOneWidget);
  });

  testWidgets('pide contraseña al cambiar perfiles desde el selector', (
    tester,
  ) async {
    final workspace = _TestProfileWorkspace();
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    final selector = find.byTooltip('Cambiar perfil de ARCA');
    expect(find.text('Google Drive'), findsOneWidget);
    expect(find.text('Exportar respaldo ZIP'), findsNothing);
    expect(workspace.certificateChecks, 0);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await _openProfileSubmenu(tester, '20100000017');
    await tester.tap(find.widgetWithText(MenuItemButton, 'Abrir perfil'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Abrir perfil'));
    await tester.pumpAndSettle();
    expect(find.text('Contraseña incorrecta.'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Contraseña del perfil'),
      'clave',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Abrir perfil'));
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, '20100000017');
    expect(workspace.certificateChecks, 1);
    await tester.tap(find.text('Clientes'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo cliente'), findsOneWidget);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    final selected = tester.widget<SubmenuButton>(
      find.widgetWithText(SubmenuButton, '20100000017'),
    );
    final inactive = tester.widget<SubmenuButton>(
      find.widgetWithText(SubmenuButton, '20100000025'),
    );
    expect(
      selected.style?.backgroundColor?.resolve({}),
      const Color(0xffe2e2e2),
    );
    expect(
      inactive.style?.backgroundColor?.resolve({}),
      const Color(0xfff2f2f2),
    );
    await _openProfileSubmenu(tester, '20100000025');
    await tester.tap(find.widgetWithText(MenuItemButton, 'Abrir perfil'));
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, '20100000025');
    expect(workspace.certificateChecks, 2);
    expect(find.text('Nuevo comprobante'), findsOneWidget);
    expect(find.text('...025'), findsOneWidget);
    expect(find.text('ARCAde'), findsNothing);

    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(find.text('20100000025'), findsOneWidget);
    final change = find.text('Cambiar contraseña');
    expect(change, findsNothing);
    final arrow = find.descendant(
      of: find.widgetWithText(SubmenuButton, '20100000025'),
      matching: find.byIcon(Icons.chevron_right),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(arrow));
    await tester.pumpAndSettle();
    await tester.tap(change);
    await mouse.removePointer();
    await tester.pumpAndSettle();
    expect(find.text('Contraseña actual'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextField, 'Nueva contraseña'),
      'nueva',
    );
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(await workspace.requiresProfilePassword('20100000025'), isTrue);

    await tester.tap(selector);
    await tester.pumpAndSettle();
    await _openProfileSubmenu(tester, '20100000025');
    await tester.tap(find.widgetWithText(MenuItemButton, 'Eliminar perfil'));
    await tester.pumpAndSettle();
    final remove = find.widgetWithText(FilledButton, 'Eliminar perfil');
    final password = find.widgetWithText(TextField, 'Contraseña del perfil');
    await tester.enterText(password, 'incorrecta');
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('Contraseña incorrecta.'), findsOneWidget);
    await tester.enterText(password, 'nueva');
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, isNull);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await _openProfileSubmenu(tester, '20100000017');
    expect(find.widgetWithText(MenuItemButton, 'Eliminar perfil'), findsNothing);
  });

  testWidgets('cambia de perfil aunque Drive todavía sincronice el anterior', (
    tester,
  ) async {
    final workspace = _TestProfileWorkspace();
    final waitForDrive = Completer<void>();
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    final selector = find.byTooltip('Cambiar perfil de ARCA');
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await _openProfileSubmenu(tester, '20100000025');
    await tester.tap(find.widgetWithText(MenuItemButton, 'Abrir perfil'));
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, '20100000025');

    workspace.catalogSyncGate = waitForDrive.future;
    await tester.tap(find.text('Actualizar facturas'));
    await tester.pumpAndSettle();
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await _openProfileSubmenu(tester, '20100000017');
    await tester.tap(find.widgetWithText(MenuItemButton, 'Abrir perfil'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Contraseña del perfil'),
      'clave',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Abrir perfil'));
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, '20100000017');
    expect(waitForDrive.isCompleted, isFalse);
    workspace.catalogSyncGate = null;
    waitForDrive.complete();
    await tester.pumpAndSettle();
    expect(workspace.activeProfile, '20100000017');
  });

  testWidgets(
    'permite copiar el correo de soporte con pulsación larga en Android',
    (tester) async {
      final workspace = _TestWorkspace(
        initialStatus: ConnectionStatus.linked,
        certificate: (cuit: '20000000000', expiresAt: DateTime.utc(2030)),
      );
      await tester.pumpWidget(
        ArcadeApp(repository: workspace, workspace: workspace),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Configuración').last);
      await tester.pumpAndSettle();
      final guide = find.text('Cómo dar de baja un certificado');
      await tester.ensureVisible(guide);
      await tester.tap(guide);
      await tester.pumpAndSettle();

      final support = find.textContaining('sri@arca.gob.ar');
      await tester.longPress(support);
      await tester.pumpAndSettle();

      final editable = tester.widget<EditableText>(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(EditableText),
        ),
      );
      expect(editable.controller.selection.isCollapsed, isFalse);
      expect(find.text('Copiar'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  for (final hasProfiles in [false, true]) {
    final profiles = hasProfiles ? 'con perfiles' : 'sin perfiles';
    testWidgets('al vincular Drive $profiles', (
      tester,
    ) async {
      final workspace = _TestProfileWorkspace(
        initialStatus: ConnectionStatus.unlinked,
      );
      if (!hasProfiles) workspace.profiles.clear();
      await tester.pumpWidget(
        ArcadeApp(
          repository: workspace,
          workspace: workspace,
          padron: const DemoPadronService(),
        ),
      );
      await tester.pumpAndSettle();
      final createButton = find.widgetWithText(FilledButton, 'Crear perfil');
      expect(createButton, findsNothing);

      await tester.tap(find.text('Vincular cuenta de Google'));
      await tester.pumpAndSettle();

      expect(createButton, hasProfiles ? findsNothing : findsOneWidget);
      if (hasProfiles) return;

      final toggle = find.widgetWithText(
        SwitchListTile,
        'Asignar una contraseña',
      );
      final password = find.widgetWithText(TextField, 'Contraseña del perfil');
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(password, findsNothing);

      await tester.enterText(
        find.widgetWithText(TextField, 'CUIT/CUIL'),
        '20100000017',
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(createButton);
      await tester.pumpAndSettle();
      expect(find.text('Ingresá una contraseña.'), findsOneWidget);
      await tester.enterText(password, 'clave');
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(password, findsNothing);

      await tester.tap(createButton);
      await tester.pumpAndSettle();
      expect(workspace.passwords['20100000017'], isEmpty);
      expect(createButton, findsNothing);
    });
  }

  testWidgets('al reiniciar con Drive vacío vuelve a ofrecer el primer perfil', (
    tester,
  ) async {
    final workspace = _TestProfileMessagingWorkspace()..profiles.clear();
    Widget app() => ArcadeApp(repository: workspace, workspace: workspace);
    final createButton = find.widgetWithText(FilledButton, 'Crear perfil');
    final gmail = find.text('Configurar Gmail');
    final whatsApp = find.text('Configurar WhatsApp');

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(createButton, findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    final drive = find.text('Google Drive');
    expect(drive, findsOneWidget);
    expect(find.text('Elegí o creá un perfil'), findsNothing);
    final settingsCards = find.ancestor(of: drive, matching: find.byType(Card));
    final settingsCard = settingsCards.last;
    final settingsScroll = find.ancestor(
      of: settingsCard,
      matching: find.byType(SingleChildScrollView),
    );
    expect(
      tester.getBottomLeft(settingsCard).dy,
      closeTo(tester.getBottomLeft(settingsScroll).dy - 5, 0.1),
    );
    final dataRemovalCard = find
        .ancestor(
          of: find.text('Cómo eliminar mis datos'),
          matching: find.byType(Card),
        )
        .first;
    final settingsContentCenter =
        (tester.getTopLeft(settingsCards.first).dy +
            tester.getBottomLeft(dataRemovalCard).dy) /
        2;
    expect(settingsContentCenter, closeTo(tester.getCenter(settingsCard).dy, 1));
    expect(createButton, findsNothing);
    expect(gmail, findsNothing);
    expect(whatsApp, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(createButton, findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'CUIT/CUIL'),
      '20100000017',
    );
    await tester.tap(createButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(settingsCards.first).dy,
      tester.getTopLeft(settingsCard).dy,
    );
    expect(gmail, findsOneWidget);
    expect(whatsApp, findsOneWidget);
  });

  testWidgets('bloquea las altas hasta que se vincula el espacio de Google', (
    tester,
  ) async {
    final workspace = _TestWorkspace(
      certificate: (cuit: '20000000000', expiresAt: DateTime.utc(2030)),
    );
    await tester.pumpWidget(
      ArcadeApp(
        repository: workspace,
        workspace: workspace,
        padron: const DemoPadronService(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nuevo borrador'), findsNothing);

    expect(find.text('Vincular cuenta de Google'), findsOneWidget);
    expect(workspace.certificateChecks, 0);
    await tester.tap(find.text('Vincular cuenta de Google'));
    await tester.pumpAndSettle();
    expect(workspace.certificateChecks, 1);
    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Disponible para 20000000000'), findsOneWidget);
    expect(find.textContaining(RegExp(r'Vence el .*2030')), findsOneWidget);
    expect(find.text('Vinculada · Usuario de ejemplo'), findsOneWidget);
    expect(find.text('Verificar acceso'), findsNothing);
    expect(
      find.text(
        'Cuenta vinculada. Si la pestaña de Google sigue abierta, ya podés cerrarla.',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.textContaining('Disponible para 20000000000'),
    );
    await tester.tap(find.textContaining('Disponible para 20000000000'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Computador Fiscal'), findsNothing);
    final guide = find.text('Cómo dar de baja un certificado');
    await tester.ensureVisible(guide);
    await tester.tap(guide);
    await tester.pumpAndSettle();
    expect(find.textContaining('sri@arca.gob.ar'), findsOneWidget);
    expect(find.text('Guía de permisos de ARCA'), findsNothing);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clientes').last);
    await tester.pumpAndSettle();
    expect(find.text('Nuevo cliente'), findsOneWidget);
    expect(find.text('Clientes'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Nuevo cliente')).dy,
      tester.getCenter(find.text('Nuevo grupo')).dy,
    );
    expect(find.text('Filtros'), findsNothing);

    await tester.tap(find.text('Nuevo cliente'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '10000001',
    );
    await tester.tap(find.widgetWithText(TextButton, 'Buscar'));
    await tester.pumpAndSettle();
    expect(find.text('Alex Ejemplo'), findsOneWidget);
    await tester.tap(find.text('Usar cliente'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email (opcional)'),
      'alex@example.com',
    );
    await tester.ensureVisible(find.text('Guardar cliente'));
    await tester.tap(find.text('Guardar cliente'));
    await tester.pumpAndSettle();
    expect(find.text('Alex Ejemplo'), findsOneWidget);
    expect(find.textContaining('alex@example.com'), findsOneWidget);

    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Desvincular de este dispositivo'));
    await tester.tap(find.text('Desvincular de este dispositivo'));
    await tester.pumpAndSettle();
    expect(find.text('Reconectar cuenta'), findsOneWidget);
    expect(find.text('Desvincular de este dispositivo'), findsNothing);
    expect(find.text('Clientes'), findsNothing);
    expect(find.text('Reconectar cuenta'), findsOneWidget);
  });
  for (final guiding in [false, true]) {
    testWidgets(
      guiding
          ? 'vuelve a Configuración después de validar ARCA con la guía activa'
          : 'abre Comprobantes después de validar ARCA sin la guía',
      (tester) async {
        final workspace = _TestWorkspace();
        await tester.pumpWidget(
          ArcadeApp(
            repository: workspace,
            workspace: workspace,
            initialGuide: guiding ? 'drive' : null,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vincular cuenta de Google'));
        await tester.pumpAndSettle();

        expect(find.text('Certificado de ARCA'), findsOneWidget);
        expect(find.text('Clientes'), findsNothing);
        expect(find.text('Exportar respaldo ZIP'), findsOneWidget);
        await tester.ensureVisible(find.text('Certificado de ARCA'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Certificado de ARCA'));
        await tester.pumpAndSettle();
        expect(find.text('Clave fiscal'), findsOneWidget);

        workspace.certificate = (
          cuit: '20000000000',
          expiresAt: DateTime.utc(2030),
        );
        final fields = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );
        await tester.enterText(fields.at(0), '20000000000');
        await tester.enterText(fields.at(1), 'fixture');
        await tester.ensureVisible(
          find.widgetWithText(FilledButton, 'Continuar'),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Continuar'));
        await tester.pumpAndSettle();
        expect(find.text('Clientes'), findsOneWidget);
        if (guiding) {
          expect(find.text('Nuevo comprobante'), findsNothing);
          expect(find.text('Exportar respaldo ZIP'), findsOneWidget);
          expect(find.text('Pausar la guía'), findsOneWidget);
        } else {
          expect(find.text('Nuevo comprobante'), findsOneWidget);
        }
      },
    );
  }

  testWidgets(
    'permite trabajar sin conexión con Google ya vinculado y un certificado válido',
    (tester) async {
      final workspace =
          _TestWorkspace(
              initialStatus: ConnectionStatus.offline,
              certificate: (cuit: '20000000000', expiresAt: DateTime.utc(2030)),
            )
            .._issuedInvoices.add(
              IssuedInvoice(
                id: const FiscalRequestId(
                  issuer: '20000000000',
                  pointOfSale: 6,
                  documentType: 11,
                  number: 9,
                ),
                cae: '12345678901234',
                customer: 'Cliente de prueba',
                total: Money.fromCents(BigInt.from(12100)),
              ),
            );
      await tester.pumpWidget(
        ArcadeApp(repository: workspace, workspace: workspace),
      );
      await tester.pumpAndSettle();
      expect(workspace.certificateChecks, 1);
      expect(find.text('Clientes'), findsOneWidget);
      expect(find.text('Exportar respaldo ZIP'), findsNothing);
      final pdf = find.byTooltip('Ver o descargar PDF');
      await tester.ensureVisible(pdf);
      await tester.tap(pdf);
      await tester.pumpAndSettle();
      expect(find.text('Descargar PDF'), findsOneWidget);
    },
  );

  testWidgets('los códigos de diagnóstico solo funcionan en Configuración', (
    tester,
  ) async {
    await tester.pumpWidget(ArcadeApp(repository: DemoDraftRepository()));
    await tester.pumpAndSettle();
    const on = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit7,
    ];
    const off = [
      LogicalKeyboardKey.numpad7,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpad1,
    ];
    Future<void> send(List<LogicalKeyboardKey> keys) async {
      for (final key in keys) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
    }

    await send(on);
    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();
    final copy = find.text('Copiar registro de diagnóstico');
    expect(copy, findsNothing);
    await send(on);
    expect(copy, findsOneWidget);
    await send(off);
    expect(copy, findsNothing);
  });

  testWidgets(
    'solo permite exportar el certificado si diagnóstico estaba activo al vincular',
    (tester) async {
      final workspace = _TestWorkspace(
        certificate: (cuit: '20000000000', expiresAt: DateTime.utc(2030)),
      );
      await tester.pumpWidget(
        ArcadeApp(repository: workspace, workspace: workspace),
      );
      await tester.pumpAndSettle();
      final button = find.text('Descargar certificado y clave');
      final remove = find.text('Eliminar certificado de ARCA');
      const keys = [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit7,
      ];
      for (final key in keys) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      expect(remove, findsNothing);
      await tester.tap(find.text('Vincular cuenta de Google'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Configuración').last);
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(workspace.certificate, isNotNull);
      for (final key in keys.reversed) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      expect(remove, findsNothing);
      for (final key in keys) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar certificado'));
      await tester.pumpAndSettle();
      expect(workspace.certificate, isNull);
      expect(find.textContaining('Disponible para 20000000000'), findsNothing);
      expect(find.text('Certificado de ARCA'), findsOneWidget);
    },
  );

  testWidgets('confirma la emisión C desde un comprobante nuevo', (
    tester,
  ) async {
    final workspace = _TestMailWorkspace()
      ..certificate = (cuit: '20100000017', expiresAt: DateTime(2035))
      ..issuerDetailsConfigured = true
      ..whatsappConfigured = true;
    await workspace.addClient(
      const Client(
        id: 'one',
        name: 'Receptor de prueba',
        email: 'receptor@example.com',
        taxId: '20100000017',
        address: 'Avenida de Prueba 123',
      ),
    );
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();
    final gmailSetup = find.widgetWithText(OutlinedButton, 'Configurar Gmail');
    await tester.ensureVisible(gmailSetup);
    await tester.tap(gmailSetup);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Correo Gmail remitente'),
      'sender@example.com',
    );
    await tester.tap(find.text('Autorizar Gmail'));
    await tester.pumpAndSettle();
    expect(workspace.sender, 'sender@example.com');
    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plantillas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Emails'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Eliminar plantilla'), findsNothing);
    await tester.tap(find.byTooltip('Editar plantilla'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Alias'),
      'Aviso principal',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Asunto'),
      'Tu factura',
    );
    final preview = find.widgetWithText(FilledButton, 'Vista previa');
    final save = find.widgetWithText(FilledButton, 'Guardar');
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('Vista previa de plantilla'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Aviso principal'), findsOneWidget);
    expect(find.byTooltip('Eliminar plantilla'), findsNothing);

    await tester.tap(find.text('Nueva plantilla'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Alias'),
      'Recordatorio',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Asunto'),
      'Recordatorio',
    );
    final body = find.widgetWithText(TextFormField, 'Texto de la plantilla');
    await tester.ensureVisible(body);
    await tester.enterText(
      body,
      r'Hola $(capitalize({{nombre}} {{apellido}})), va tu PDF.',
    );
    await tester.pump();
    final editable = find.descendant(
      of: body,
      matching: find.byType(EditableText),
    );
    final spans = tester
        .widget<EditableText>(editable)
        .controller
        .buildTextSpan(context: tester.element(editable), withComposing: false)
        .children!
        .whereType<TextSpan>()
        .where((span) => span.style != null);
    expect(spans.map((span) => span.text), [
      r'$(capitalize(',
      '{{nombre}}',
      '{{apellido}}',
    ]);
    expect(spans.first.style!.color, isNot(spans.last.style!.color));
    final subject = find.widgetWithText(TextFormField, 'Asunto');
    await tester.ensureVisible(subject);
    await tester.enterText(
      subject,
      r'Factura $(genderize($(titulacion)) $(capitalize({{apellido}}))',
    );
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('Vista previa de plantilla'), findsNothing);
    expect(
      find.text('Revisá la sintaxis de las funciones y sus paréntesis.'),
      findsOneWidget,
    );
    await tester.enterText(subject, 'Recordatorio');
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('Vista previa de plantilla'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Recordatorio'), findsNWidgets(2));
    expect(find.byTooltip('Eliminar plantilla'), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comprobantes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo comprobante'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Cliente'), findsNothing);
    expect(find.text('Contado'), findsOneWidget);
    final saleTerms = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(saleTerms);
    await tester.tap(saleTerms);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cuenta Corriente').last);
    await tester.pumpAndSettle();
    final concept = find.byType(DropdownButtonFormField<int>).last;
    await tester.ensureVisible(concept);
    await tester.tap(concept);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Servicios').last);
    await tester.pumpAndSettle();
    final proceed = find.widgetWithText(FilledButton, 'Continuar');
    expect(tester.widget<FilledButton>(proceed).onPressed, isNull);

    final reference = find.byType(DropdownButton<int>).last;
    await tester.ensureVisible(reference);
    await tester.tap(reference);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Actual').last);
    await tester.pumpAndSettle();
    final unit = find.descendant(
      of: find.byType(BillingPeriodFields),
      matching: find.byType(DropdownButton<String>),
    );
    await tester.ensureVisible(unit);
    await tester.tap(unit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Semana').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Inicio del período ·'), findsOneWidget);
    expect(find.textContaining('Fin del período ·'), findsOneWidget);
    final start = find.ancestor(
      of: find.textContaining('Inicio del período ·'),
      matching: find.byType(OutlinedButton),
    );
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    final picker = find.byType(DatePickerDialog);
    final accept = MaterialLocalizations.of(tester.element(picker))
        .okButtonLabel;
    await tester.tap(find.widgetWithText(TextButton, accept));
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<int>>(reference).value, isNull);
    expect(tester.widget<DropdownButton<String>>(unit).value, isNull);
    expect(tester.takeException(), isNull);

    expect(tester.widget<FilledButton>(proceed).onPressed, isNull);

    final due = find.widgetWithText(OutlinedButton, 'Vencimiento de pago');
    await tester.ensureVisible(due);
    await tester.tap(due);
    await tester.pumpAndSettle();
    final datePicker = find.byType(DatePickerDialog);
    final okLabel = MaterialLocalizations.of(tester.element(datePicker))
        .okButtonLabel;
    await tester.tap(find.widgetWithText(TextButton, okLabel));
    await tester.pumpAndSettle();
    await tester.ensureVisible(proceed);
    await tester.tap(proceed);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Cliente'),
      'receptor',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receptor de prueba').last);
    await tester.pumpAndSettle();
    expect(find.text('Elegí la condición del receptor.'), findsOneWidget);
    final vat = find.byType(DropdownButtonFormField<int>);
    await tester.ensureVisible(vat);
    await tester.tap(vat);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Consumidor Final').last);
    await tester.pumpAndSettle();
    final address = find.widgetWithText(TextField, 'Domicilio del receptor');
    expect(
      tester.widget<TextField>(address).controller!.text,
      'Avenida de Prueba 123',
    );
    await tester.enterText(address, 'Avenida de Prueba 456');

    for (final (label, value) in [
      ('Concepto', 'Servicio de prueba'),
      ('Precio unitario (ARS)', '12,35'),
    ]) {
      final field = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }
    final issue = find.widgetWithText(FilledButton, 'Previsualizar');
    await tester.pumpAndSettle();
    await tester.ensureVisible(issue);
    expect(tester.widget<FilledButton>(issue).onPressed, isNotNull);
    await tester.tap(issue);
    await tester.pumpAndSettle();
    final confirmationDialog = find.byType(AlertDialog);
    for (final text in [
      'Factura C',
      'Receptor de prueba',
      'Servicio de prueba',
      'Total',
    ]) {
      expect(
        find.descendant(of: confirmationDialog, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: confirmationDialog, matching: find.byType(Table)),
      findsOneWidget,
    );
    expect(find.textContaining('Punto de venta ARCAde ·'), findsNothing);
    final confirm = find.widgetWithText(FilledButton, 'Confirmar');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    final emailDialog = find.byType(AlertDialog);
    expect(find.text('Enviar por WhatsApp'), findsNothing);
    expect(find.text('receptor@example.com'), findsOneWidget);
    expect(find.text('Aviso principal'), findsOneWidget);
    expect(
      find.descendant(of: emailDialog, matching: find.byType(TextField)),
      findsNothing,
    );
    await tester.tap(find.text('Omitir'));
    await tester.pumpAndSettle();
    expect(workspace.sentEmails, isEmpty);
    expect(workspace.lastIssueDetails!.saleTerms, 'Cuenta Corriente');
    expect(
      workspace.lastIssueDetails!.receiverAddress,
      'Avenida de Prueba 456',
    );
    expect(workspace.lastIssueDetails!.concept, 2);
    expect(workspace.lastIssueDetails!.period, isNotNull);
    expect(await workspace.list(), isEmpty);
    expect(find.text('Filtros'), findsNothing);
    final search = find.widgetWithText(
      TextField,
      'Buscar por número, cliente o CUIT/CUIL',
    );
    await tester.ensureVisible(search);
    final result = find.widgetWithText(ListTile, '00006-00000001');
    for (final query in [
      '20-10000001-7',
      'Receptor de prueba',
      '00006-00000001',
    ]) {
      await tester.enterText(search, query);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(result, findsOneWidget);
    }
    await tester.enterText(search, 'sin coincidencias');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(result, findsNothing);
    await tester.enterText(search, '20100000017');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(result, findsOneWidget);
    final sort = find.byTooltip('Ordenar comprobantes');
    final mail = find.byTooltip('Enviar comprobantes por email');
    expect(
      tester.getRect(mail).top,
      greaterThanOrEqualTo(tester.getRect(search).bottom),
    );
    expect(find.byKey(const ValueKey('invoice-sort')), findsNothing);
    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(find.text('Ordenar por'), findsOneWidget);
    expect(find.text('Z → A'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('invoice-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monto').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invoice-sort-direction')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A → Z').last);
    await tester.pumpAndSettle();
    expect(find.text('Monto'), findsOneWidget);
    expect(find.text('A → Z'), findsOneWidget);
    expect(result, findsOneWidget);
    final refresh = find.text('Actualizar facturas');
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, '20100000017');
    expect(find.text('Monto'), findsOneWidget);
    expect(find.text('A → Z'), findsOneWidget);
    expect(result, findsOneWidget);

    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('invoice-sort')), findsNothing);
    await tester.ensureVisible(mail);
    await tester.tap(mail);
    await tester.pumpAndSettle();
    final confirmSend = find.widgetWithText(FilledButton, 'Confirmar');
    expect(tester.widget<FilledButton>(confirmSend).onPressed, isNull);
    final cancel = find.widgetWithText(FilledButton, 'Cancelar');
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(confirmSend, findsNothing);
    await tester.tap(mail);
    await tester.pumpAndSettle();
    final selection = find.descendant(
      of: result,
      matching: find.byType(Checkbox),
    );
    await tester.ensureVisible(selection);
    await tester.tap(selection);
    await tester.pumpAndSettle();
    await tester.ensureVisible(confirmSend);
    await tester.tap(confirmSend);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recordatorio').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar por Gmail'));
    await tester.pumpAndSettle();
    expect(workspace.sentEmails.single.address, 'receptor@example.com');
    expect(workspace.sentEmails.single.subject, 'Recordatorio');
    expect(
      workspace.sentEmails.single.body,
      contains('Hola Receptor De Prueba,'),
    );

    expect(tester.takeException(), isNull);
    final pdf = find.byTooltip('Ver o descargar PDF');
    await tester.ensureVisible(pdf);
    await tester.tap(pdf);
    await tester.pumpAndSettle();
    expect(find.text('Descargar PDF'), findsOneWidget);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const androidDocuments = MethodChannel('arcade/android_documents');
    MethodCall? document;
    messenger.setMockMethodCallHandler(androidDocuments, (call) async {
      document = call;
      return true;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(androidDocuments, null),
    );
    await tester.tap(find.text('Abrir PDF'));
    await tester.pumpAndSettle();
    expect(document?.method, 'open');
    expect(document?.arguments['mime'], 'application/pdf');

    final notices = tester.state<ScaffoldMessengerState>(
      find.byType(ScaffoldMessenger).first,
    );
    notices.clearSnackBars();
    await tester.pumpAndSettle();
    workspace.pdfError = const FormatException();
    document = null;
    await tester.tap(pdf);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Descargar PDF'));
    await tester.pumpAndSettle();
    expect(document, isNull);
    expect(
      find.text(
        'No se pudo generar el PDF. Revisá el registro de diagnóstico.',
      ),
      findsOneWidget,
    );
    workspace.pdfError = null;
    notices.clearSnackBars();
    await tester.pumpAndSettle();
    messenger.setMockMethodCallHandler(androidDocuments, (call) async {
      throw PlatformException(
        code: 'DOCUMENT',
        message: 'No se pudo guardar el documento.',
      );
    });
    await tester.tap(pdf);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Descargar PDF'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo guardar el documento.'), findsOneWidget);

    await tester.enterText(search, '');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('ARCAde 00006'), findsOneWidget);
    expect(find.text('Configurar ARCA'), findsNothing);
    expect(find.text('Datos del emisor'), findsNothing);
    final disconnectGmail = find.text('Desvincular Gmail');
    await tester.ensureVisible(disconnectGmail);
    await tester.tap(disconnectGmail);
    await tester.pumpAndSettle();
    expect(workspace.sender, isNull);
    expect(find.text('Configurar Gmail'), findsOneWidget);

    await tester.tap(find.text('Comprobantes').last);
    await tester.pumpAndSettle();
    final credit = find.byTooltip('Generar nota de crédito');
    await tester.ensureVisible(credit);
    await tester.tap(credit);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Cliente'), findsNothing);
    expect(find.text('Punto de venta de la factura original'), findsNothing);
    expect(find.text('Número de la factura original'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Precio unitario (ARS)'),
      '4,00',
    );
    final creditButton = find.text('Previsualizar');
    await tester.ensureVisible(creditButton);
    await tester.tap(creditButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('Factura asociada'), findsNothing);
    expect(find.text('IVA del receptor'), findsNothing);
    expect(find.text('Condición de venta'), findsNothing);
    final source = workspace.lastIssueDetails!;
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();
    expect(
      find.text('Nota de crédito C de prueba autorizada.'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(workspace.lastIssuedDraft?.creditNoteFor, (
      documentType: 11,
      pointOfSale: 6,
      number: 1,
    ));
    expect(workspace.lastIssuedDraft?.subtotal.cents, BigInt.from(400));
    expect(workspace.lastIssueDetails!.concept, source.concept);
    expect(workspace.lastIssueDetails!.period, source.period);
    expect(find.byTooltip('Generar nota de crédito'), findsOneWidget);
    workspace.credited[(documentType: 11, pointOfSale: 6, number: 1)] =
        BigInt.from(1235);
    await tester.tap(find.text('Actualizar facturas'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Generar nota de crédito'), findsNothing);
    expect(find.byTooltip('Ver o descargar PDF'), findsNWidgets(2));
  });

  testWidgets('sugiere el concepto y el mes antes de elegir cliente', (
    tester,
  ) async {
    final workspace = _TestBulkWorkspace()
      ..billingHints = const BillingStatistics(
        preferredConcept: 3,
        monthOffsets: {3: 1},
      );
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo comprobante'));
    await tester.pumpAndSettle();

    expect(find.text('Productos y servicios'), findsOneWidget);
    final periods = find.byType(BillingPeriodFields);
    final offset = find
        .descendant(of: periods, matching: find.byType(DropdownButton<int>))
        .last;
    final unit = find.descendant(
      of: periods,
      matching: find.byType(DropdownButton<String>),
    );
    expect(tester.widget<DropdownButton<int>>(offset).value, 1);
    expect(tester.widget<DropdownButton<String>>(unit).value, 'Mes');
    expect(find.widgetWithText(TextFormField, 'Cliente'), findsNothing);
  });

  testWidgets('crea, edita, busca y elimina productos desde su pestaña', (
    tester,
  ) async {
    final workspace = _TestWorkspace(
      initialStatus: ConnectionStatus.linked,
      certificate: (cuit: '20000000000', expiresAt: DateTime.utc(2030)),
    );
    await tester.pumpWidget(
      ArcadeApp(repository: workspace, workspace: workspace),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Productos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo grupo de productos'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Nombre del grupo'),
      'Textiles',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo producto'));
    await tester.pumpAndSettle();
    final description = find.widgetWithText(TextFormField, 'Descripción');
    await tester.enterText(description, 'Almohadón');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'SKU (opcional)'),
      'HOGAR',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Precio unitario (ARS)'),
      '500,50',
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Textiles').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar producto'));
    await tester.pumpAndSettle();
    expect(find.text('Almohadón'), findsOneWidget);
    await tester.tap(find.byTooltip('Opciones del producto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    await tester.enterText(description, 'Almohadón rojo');
    await tester.tap(find.text('Guardar producto'));
    await tester.pumpAndSettle();
    final search = find.widgetWithText(
      TextFormField,
      'Buscar por descripción o SKU',
    );
    await tester.enterText(search, 'Textiles');
    await tester.pumpAndSettle();
    expect(find.text('Almohadón rojo'), findsOneWidget);
    expect((await workspace.products()).single.groupName, 'Textiles');
    await tester.tap(find.byTooltip('Opciones del producto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
    await tester.pumpAndSettle();
    expect(await workspace.products(), isEmpty);
    expect(find.text('Almohadón rojo'), findsNothing);
  });

  testWidgets(
    'sincroniza manualmente y por intervalo sin consultar Drive al navegar',
    (tester) async {
      final workspace = _TestWorkspace(
        initialStatus: ConnectionStatus.linked,
        certificate: (cuit: '20000000000', expiresAt: DateTime.utc(2030)),
      );
      await tester.pumpWidget(
        ArcadeApp(repository: workspace, workspace: workspace),
      );
      await tester.pumpAndSettle();
      expect(workspace.catalogSyncs, 1);
      await tester.tap(find.text('Clientes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comprobantes'));
      await tester.pumpAndSettle();
      expect(workspace.catalogSyncs, 1);
      await tester.tap(find.text('Configuración'));
      await tester.pumpAndSettle();
      expect(find.text('Configuración'), findsOneWidget);
      expect(find.text('Limpiar datos locales'), findsNothing);
      for (final key in [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit7,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      expect(find.text('Limpiar datos locales'), findsOneWidget);
      final sync = find.byTooltip('Sincronizar ahora');
      await tester.ensureVisible(sync);
      await tester.tap(sync);
      await tester.pumpAndSettle();
      expect(workspace.catalogSyncs, 2);
      final success = find.text('Sincronización completada.');
      expect(success, findsNothing);
      final amount = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.hintText == '30',
      );
      await tester.ensureVisible(amount);
      expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
      expect(find.text('s'), findsOneWidget);
      await tester.enterText(amount, '10');
      final unit = find.byType(DropdownButton<SyncUnit>);
      await tester.ensureVisible(unit);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: unit, matching: find.byIcon(Icons.arrow_drop_down)),
      );
      await tester.pumpAndSettle();
      expect(find.text('m'), findsOneWidget);
      await tester.tap(find.text('s').last);
      await tester.pumpAndSettle();
      expect(workspace.syncInterval, (amount: 10, unit: SyncUnit.seconds));
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(workspace.catalogSyncs, 3);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('mantiene visible el final del CUIT en Configuración móvil', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workspace = _TestProfileWorkspace()
      ..activeProfile = '20100000025'
      ..certificate = (cuit: '20100000025', expiresAt: DateTime(2035));
    final updates = ReleaseUpdates(version: '0.1.9')
      ..latest = PublishedRelease(ReleaseVersion.parse('0.1.10')!, null);
    addTearDown(updates.dispose);
    await updates.dismiss(updates.latest!);

    await tester.pumpWidget(
      ArcadeApp(
        repository: workspace,
        workspace: workspace,
        releaseUpdates: updates,
        onDemoModeChanged: (_) async {},
        initialGuide: 'done',
      ),
    );
    await tester.pumpAndSettle();
    final mark = find.byWidgetPredicate(
      (widget) => widget is Image && widget.semanticLabel == 'ARCAde',
    );
    final label = find.text('...025');
    final profileOffset = tester.getTopLeft(label);
    expect(tester.getCenter(mark).dx, closeTo(160, 1));
    await tester.tap(find.text('Configuración').last);
    await tester.pumpAndSettle();

    expect(find.byTooltip('Actualización disponible'), findsOneWidget);
    expect(tester.getTopLeft(label), profileOffset);
    expect(tester.getCenter(mark).dx, closeTo(160, 1));
    expect(tester.getSize(label).width, greaterThan(0));
    expect(tester.getRect(label).width, greaterThan(30));
    expect(tester.widget<Text>(label).style?.fontSize, 15);
    expect(tester.widget<Text>(label).style?.fontWeight, FontWeight.w700);
    expect(tester.widget<Text>(label).overflow, isNot(TextOverflow.ellipsis));
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('ajusta los tres rótulos inferiores a una sola línea', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(ArcadeApp(repository: DemoDraftRepository()));
    await tester.pumpAndSettle();

    final labelHeight = tester.getRect(find.text('Clientes')).height;
    for (final name in ['Clientes', 'Comprobantes', 'Configuración']) {
      final label = find.text(name);
      final bounds = find.ancestor(of: label, matching: find.byType(FittedBox));
      expect(tester.widget<Text>(label).maxLines, 1);
      expect(tester.widget<Text>(label).softWrap, isFalse);
      expect(tester.getRect(label).height, closeTo(labelHeight, 0.001));
      expect(
        tester.getRect(label).width,
        lessThanOrEqualTo(tester.getRect(bounds).width + 0.001),
      );
    }
  });

  testWidgets('prepara y agrega un borrador en una pantalla móvil', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ArcadeApp(repository: DemoDraftRepository()));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo comprobante'), findsOneWidget);
    expect(find.text('Comprobantes'), findsOneWidget);
    expect(find.text('Comprobantes autorizados'), findsNothing);
    expect(find.text('Inicio'), findsNothing);
    expect(find.text('Borradores'), findsNothing);
    expect(find.text('Plantillas'), findsNothing);
    expect(find.text('Demostración'), findsOneWidget);

    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    expect(find.text('Plantillas'), findsOneWidget);
    await tester.tap(find.text('Borradores'));
    await tester.pumpAndSettle();
    expect(find.text('Borradores'), findsNothing);
    await tester.tap(find.text('Nuevo borrador'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Cliente'),
      'jacar',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Estudio Jacarandá').last);
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'Diseño y revisión');
    await tester.enterText(fields.at(2), '1,5');
    await tester.enterText(fields.at(3), '12,35');
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Agregar borrador'));
    expect(find.text(r'$ 18,53'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('¿Guardar como borrador?'), findsOneWidget);
    await tester.tap(find.text('Guardar borrador'));
    await tester.pumpAndSettle();
    expect(find.text('Diseño y revisión'), findsOneWidget);
    expect(find.text(r'$ 18,53'), findsOneWidget);
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(1), 'Diseño actualizado');
    await tester.ensureVisible(find.text('Guardar cambios'));
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(find.text('Diseño actualizado'), findsOneWidget);
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminar borrador'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    final simulate = find.text('Simular emisión');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(simulate);
    await tester.tap(simulate);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comprobantes'));
    await tester.pumpAndSettle();
    expect(find.text('00001-00000001'), findsOneWidget);
    expect(find.text('Diseño actualizado'), findsNothing);
  });

  testWidgets('muestra opciones secundarias y configuración en escritorio', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ArcadeApp(repository: DemoDraftRepository()));
    await tester.pumpAndSettle();
    expect(find.text('Plantillas'), findsNothing);
    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plantillas'));
    await tester.pumpAndSettle();
    expect(find.text('Facturas'), findsOneWidget);
    expect(find.text('Emails'), findsOneWidget);
    expect(find.text('WhatsApps'), findsOneWidget);
    await tester.tap(find.text('Emails'));
    await tester.pumpAndSettle();
    expect(find.text('Default'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    await tester.tap(find.byTooltip('Ayuda de plantillas'));
    await tester.pumpAndSettle();
    expect(find.text(r'$SALUDO'), findsOneWidget);
    expect(find.byType(Table), findsNWidgets(2));
    expect(
      find.text('Factura para Dra. Ana María García López.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cerrar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cerrar'));

    await tester.pumpAndSettle();
    expect(find.byTooltip('Más opciones'), findsOneWidget);
    await tester.tap(find.text('Configuración'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cómo eliminar mis datos'));
    await tester.pumpAndSettle();
    expect(find.text('Peligro: eliminación manual de datos'), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}

Future<void> _openProfileSubmenu(WidgetTester tester, String cuit) async {
  await tester.tap(find.widgetWithText(SubmenuButton, cuit));
  await tester.pumpAndSettle();
}

final class _TestWorkspace implements Workspace {
  _TestWorkspace({
    this.certificate,
    this.initialStatus = ConnectionStatus.unlinked,
  });

  final ConnectionStatus initialStatus;

  ArcaCertificateStatus? certificate;
  int certificateChecks = 0;
  final _drafts = DemoDraftRepository();
  final _issuedInvoices = <IssuedInvoice>[];
  InvoiceDraft? lastIssuedDraft;
  final credited = <CreditNoteReference, BigInt?>{};
  final _clients = <Client>[];
  @override
  bool get isConfigured => true;

  @override
  PadronService? get padron => null;

  @override
  Future<CreditBalanceSnapshot> creditBalances() async =>
      (issuer: '20100000017', totals: Map.of(credited), invoiceTypes: {11});

  @override
  Future<PreparedCreditNote> prepareCreditNote(IssuedInvoice invoice) async => (
    details: lastIssueDetails!,
    draft: InvoiceDraft.withItems(
      client: lastIssuedDraft!.client,
      items: lastIssuedDraft!.items,
      creditNoteFor: (
        documentType: invoice.id.documentType,
        pointOfSale: invoice.id.pointOfSale,
        number: invoice.id.number,
      ),
    ),
  );

  @override
  Future<InvoiceLogo?> invoiceLogo() async => null;

  @override
  Future<void> setInvoiceLogo(InvoiceLogo? logo) async {}

  @override
  Future<Uint8List> invoicePdf(IssuedInvoice invoice) async {
    if (pdfError case final error?) throw error;
    return Uint8List(0);
  }

  Exception? pdfError;

  @override
  Future<List<int>> billingPointsOfSale({bool monotributeOnly = false}) async =>
      [1];

  @override
  Future<int> arcadeBillingPoint() async => 6;

  @override
  Future<bool> invoicesRequireVat() async => false;

  @override
  Future<ReceiverVatSelection> invoiceCVat(
    String? taxId, {
    CreditNoteReference? creditNoteFor,
  }) async => (
    options: [(id: 5, label: 'Consumidor Final')],
    detected: null,
    suggested: null,
    manualSelectionReason: 'Elegí la condición del receptor.',
    originalRate: null,
  );

  @override
  Future<void> updateClient(Client client) async {}

  @override
  Future<void> deleteClient(String id) async {}

  @override
  Future<List<List<String>>> clientGroups() async => [];

  @override
  Future<Map<String, String>> clientGroupNames() async => {};

  @override
  Future<void> addClientGroup(List<String> path) async {}

  @override
  Future<bool> hasIssuerDetails() async => issuerDetailsConfigured;

  bool issuerDetailsConfigured = false;
  InvoiceCDetails? lastIssueDetails;

  @override
  Future<({String address, String saleTerms})> invoiceReceiverDetails(
    Client client,
  ) async => (address: client.address ?? '', saleTerms: 'Contado');

  @override
  Future<InvoiceIssueResult> issueInvoiceC(
    InvoiceDraft draft,
    InvoiceCDetails details, {
    int? monthOffset,
  }) async {
    lastIssuedDraft = draft;
    lastIssueDetails = details;
    if (draft.creditNoteFor case final reference?) {
      credited[reference] =
          (credited[reference] ?? BigInt.zero) + draft.subtotal.cents;
    }
    final documentType = draft.creditNoteFor == null ? 11 : 13;
    final number = _issuedInvoices
        .where((invoice) => invoice.id.documentType == documentType)
        .length + 1;
    _issuedInvoices.add(
      IssuedInvoice(
        id: FiscalRequestId(
          issuer: '20100000017',
          pointOfSale: 6,
          documentType: documentType,
          number: number,
        ),
        cae: '12345678901234',
        customer: draft.client.name,
        receiverTaxId: draft.client.taxId,
        total: draft.subtotal,
      ),
    );
    return (
      message: draft.creditNoteFor == null
          ? 'Factura C de prueba autorizada.'
          : 'Nota de crédito C de prueba autorizada.',
      invoice: _issuedInvoices.last,
    );
  }

  @override
  Future<WorkspaceConnection> restore() async =>
      WorkspaceConnection(initialStatus);

  @override
  Future<WorkspaceConnection> connect() async => const WorkspaceConnection(
    ConnectionStatus.linked,
    account: 'Usuario de ejemplo',
    canDisconnect: true,
  );

  @override
  Future<WorkspaceConnection> disconnect() async => const WorkspaceConnection(
    ConnectionStatus.unlinked,
    account: 'Usuario de ejemplo',
  );

  @override
  Future<List<InvoiceDraft>> list() => _drafts.list();

  @override
  Future<void> save(InvoiceDraft draft) => _drafts.save(draft);

  @override
  Future<void> replace(InvoiceDraft original, InvoiceDraft replacement) =>
      _drafts.replace(original, replacement);

  @override
  Future<void> delete(InvoiceDraft draft) => _drafts.delete(draft);

  @override
  Future<List<Client>> clients() async => List.unmodifiable(_clients);

  @override
  Future<void> addClient(Client client) async => _clients.add(client);

  @override
  Future<List<Product>> products() async => [..._products];
  final _products = <Product>[];

  @override
  Future<Map<String, String>> productGroups() async => {..._productGroups};
  final _productGroups = <String, String>{};

  @override
  Future<void> addProductGroup(String name) async {
    _productGroups['00000000-0000-7000-8000-000000000010'] = name;
  }

  @override
  Future<void> addProduct(
    String description,
    Money price,
    String? sku, {
    String? groupId,
  }) async => _products.add(
    Product(
      id: '${_products.length + 1}',
      description: description,
      unitPrice: price,
      sku: sku,
      groupId: groupId,
      groupName: _productGroups[groupId],
    ),
  );

  @override
  Future<void> updateProduct(Product product) async {
    _products[_products.indexWhere((item) => item.id == product.id)] = Product(
      id: product.id,
      description: product.description,
      unitPrice: product.unitPrice,
      sku: product.sku,
      groupId: product.groupId,
      groupName: _productGroups[product.groupId],
    );
  }

  @override
  Future<void> deleteProduct(String id) async =>
      _products.removeWhere((item) => item.id == id);

  @override
  Future<ArcaCertificateStatus?> checkArcaCertificate() async {
    certificateChecks++;
    return certificate;
  }

  @override
  Future<Uri> configureArcaCertificate(
    String cuit,
    String password, {
    bool backupToDrive = true,
    SelectArcaPointOfSale? selectPointOfSale,
    ConfirmIssuerDetails? confirmIssuerDetails,
  }) async => Uri.https('drive.google.com', '/drive/folders/test');

  @override
  Future<void> editIssuerDetails(
    ConfirmIssuerDetails confirm,
    RequestArcaPassword requestPassword,
  ) async {}

  @override
  Future<int?> configureArcaPointOfSale(
    String cuit,
    String password,
    SelectArcaPointOfSale select,
  ) async => 1;

  @override
  Future<Uint8List> exportDriveBackup() async => Uint8List(0);

  @override
  Future<void> importDriveBackup(Uint8List bytes) async {}

  @override
  Future<void> clearLocalCsv() async => _clients.clear();

  @override
  Future<Uint8List> exportArcaCertificate() async => Uint8List(0);

  @override
  Future<void> removeArcaCertificate() async {
    certificate = null;
  }

  SyncInterval syncInterval = defaultSyncInterval;
  int catalogSyncs = 0;
  Future<void>? catalogSyncGate;
  @override
  Future<SyncInterval> readSyncInterval() async => syncInterval;

  @override
  Future<void> saveSyncInterval(SyncInterval interval) async {
    syncInterval = interval;
  }

  @override
  Future<void> syncCatalogs() async {
    catalogSyncs++;
    await catalogSyncGate;
  }

  @override
  Future<InvoiceIndex> cachedInvoices() => syncInvoices();

  @override
  Future<InvoiceIndex> syncInvoices() async =>
      DemoInvoiceIndex(_issuedInvoices);

  @override
  Future<int> pendingCount() async => _clients.length;
}

final class _TestConfigurationWorkspace extends _TestWorkspace
    implements ConfigurableWorkspace {
  _TestConfigurationWorkspace()
    : super(
        initialStatus: ConnectionStatus.linked,
        certificate: (cuit: '20000000000', expiresAt: DateTime.utc(2030)),
      );

  var language = 'en';

  @override
  bool includeSkuOnInvoice = false;

  @override
  Future<void> saveIncludeSkuOnInvoice(bool value) async {
    includeSkuOnInvoice = value;
  }

  @override
  bool priceIncludesVat = false;

  @override
  Future<String> loadLanguage(String systemLanguage) async => language;

  @override
  Future<void> saveLanguage(String value) async {
    language = value;
  }

  @override
  Future<void> savePriceIncludesVat(bool value) async {
    priceIncludesVat = value;
  }
}

base mixin _TestGmailState on _TestWorkspace implements GmailWorkspace {
  String? sender;
  final sentEmails = <({String address, String subject, String body})>[];

  @override
  Future<String?> gmailSender() async => sender;

  @override
  Future<void> configureGmail(String address) async {
    sender = address;
  }

  @override
  Future<void> disconnectGmail() async {
    sender = null;
  }

  @override
  Future<Client?> invoiceEmailClient(IssuedInvoice invoice) async =>
      _clients.where((client) => client.name == invoice.customer).singleOrNull;

  @override
  Future<void> sendInvoiceEmail(
    IssuedInvoice invoice, {
    required String address,
    String subject = '',
    String body = '',
    DocumentTemplate? template,
  }) async {
    final client = (await invoiceEmailClient(invoice))!;
    sentEmails.add((
      address: address,
      subject: template == null
          ? subject
          : renderInvoiceEmail(template.subject, client),
      body: template == null ? body : renderInvoiceEmail(template.body, client),
    ));
  }
}

final class _TestMailWorkspace extends _TestWorkspace
    with _TestGmailState
    implements TemplateWorkspace, WhatsAppWorkspace {
  _TestMailWorkspace() : super(initialStatus: ConnectionStatus.linked);

  final _templates = <String, DocumentTemplate>{};

  @override
  bool whatsappConfigured = false;

  @override
  Future<Client?> invoiceContact(IssuedInvoice invoice) =>
      invoiceEmailClient(invoice);

  @override
  Future<void> sendInvoiceWhatsApp(
    IssuedInvoice invoice, {
    required String phone,
    String markdown = '',
    DocumentTemplate? template,
  }) async {
    throw UnsupportedError('WhatsApp sending is absent in this fixture.');
  }

  @override
  Future<List<DocumentTemplate>> templates() async =>
      _templates.values.toList();

  @override
  Future<void> saveTemplate(DocumentTemplate template) async {
    final id = template.id.isNotEmpty ? template.id : '${_templates.length}';
    _templates[id] = (
      id: id,
      kind: template.kind,
      label: template.label,
      subject: template.subject,
      body: template.body,
    );
  }

  @override
  Future<void> deleteTemplate(String id) async {
    _templates.remove(id);
  }
}

final class _TestBulkWorkspace extends _TestConfigurationWorkspace
    with _TestGmailState
    implements BillingStatisticsWorkspace {
  _TestBulkWorkspace() {
    language = 'es';
  }

  final batchDetails = <InvoiceCDetails>[];
  final batchCustomers = <String>[];
  String? failNextCustomer;
  String? pendingNextCustomer;
  String? missingVatTaxId;

  @override
  Future<ReceiverVatSelection> invoiceCVat(
    String? taxId, {
    CreditNoteReference? creditNoteFor,
  }) async {
    if (missingVatTaxId != null && taxId == missingVatTaxId) {
      return (
        options: [
          (id: 5, label: 'Consumidor Final'),
          (id: 6, label: 'Monotributo de prueba'),
        ],
        detected: null,
        suggested: (id: 5, label: 'Consumidor Final'),
        manualSelectionReason: 'No se pudo determinar el IVA de prueba.',
        originalRate: null,
      );
    }
    return super.invoiceCVat(taxId, creditNoteFor: creditNoteFor);
  }

  @override
  Future<InvoiceIssueResult> issueInvoiceC(
    InvoiceDraft draft,
    InvoiceCDetails details, {
    int? monthOffset,
  }) async {
    if (draft.client.name == failNextCustomer) {
      failNextCustomer = null;
      throw const WorkspaceFailure('Emisión de prueba interrumpida.');
    }
    final result = await super.issueInvoiceC(
      draft,
      details,
      monthOffset: monthOffset,
    );
    batchDetails.add(details);
    batchCustomers.add(draft.client.name);
    if (draft.client.name == pendingNextCustomer) {
      pendingNextCustomer = null;
      return (message: 'Guardado de prueba pendiente.', invoice: null);
    }
    return result;
  }

  @override
  bool useBillingStatistics = true;
  BillingStatistics? billingHints;

  @override
  Future<void> saveUseBillingStatistics(bool value) async {
    useBillingStatistics = value;
  }

  @override
  Future<BillingStatistics> billingStatistics() async =>
      billingHints ??
      const BillingStatistics(
        customers: {'a': 5, 'b': 4, 'c': 3, 'd': 1},
        products: {
          'a': {'id:1': 5},
        },
      );
}

final class _TestStartupProfileWorkspace extends _TestProfileWorkspace
    implements StartupProfilePreferences, StartupProfileCache {
  Future<void>? restoreGate;

  @override
  Future<WorkspaceConnection> restore() async {
    await restoreGate;
    return super.restore();
  }

  @override
  Future<LocalStartupProfile?> readStartupProfile() async =>
      defaultProfile == '20100000025'
      ? LocalStartupProfile(
          cuit: '20100000025',
          index: DemoInvoiceIndex(const []),
          loadClients: () async => const [
            Client(id: 'cached', name: 'Cliente disponible en caché'),
          ],
          loadGroups: () async => const [],
          loadProducts: () async => const [],
          loadDrafts: () async => const [],
          loadTemplates: () async => const [],
        )
      : null;

  @override
  String? defaultProfile = '20100000025';

  @override
  Future<String?> loadDefaultProfile() async => defaultProfile;

  @override
  Future<void> saveDefaultProfile(String cuit, {String? password}) async {
    if (password != null && passwords[cuit] != password) {
      throw const WorkspaceFailure('Contraseña incorrecta.');
    }
    defaultProfile = cuit;
  }
}

final class _TestProfileWorkspace extends _TestWorkspace
    implements WorkspaceProfiles {
  _TestProfileWorkspace({super.initialStatus = ConnectionStatus.linked});
  @override
  String? activeProfile;
  @override
  final profiles = ['20100000017', '20100000025'];

  final passwords = {'20100000017': 'clave', '20100000025': ''};

  @override
  Future<bool> requiresProfilePassword(String cuit) async =>
      passwords[cuit] != '';

  @override
  Future<WorkspaceConnection> changeProfilePassword(
    String cuit,
    String current,
    String replacement,
  ) async {
    if (passwords[cuit] != current)
      throw const WorkspaceFailure('Contraseña incorrecta.');
    passwords[cuit] = replacement;
    return restore();
  }

  @override
  Future<WorkspaceConnection> switchProfile(
    String cuit,
    String password,
  ) async {
    if (password != passwords[cuit]) {
      throw const WorkspaceFailure('Contraseña incorrecta.');
    }
    activeProfile = cuit;
    certificate = (cuit: cuit, expiresAt: DateTime(2035));
    return restore();
  }

  @override
  Future<WorkspaceConnection> deleteProfile(
    String cuit,
    String password,
  ) async {
    if (password != passwords[cuit])
      throw const WorkspaceFailure('Contraseña incorrecta.');
    profiles.remove(cuit);
    if (activeProfile == cuit) activeProfile = null;
    return restore();
  }

  @override
  Future<WorkspaceConnection> createProfile(String cuit, String password) {
    profiles.add(cuit);
    passwords[cuit] = password;
    return switchProfile(cuit, password);
  }
}

final class _TestProfileMessagingWorkspace extends _TestProfileWorkspace
    with _TestGmailState, _TestWhatsAppPairing {}

final class _GuideTestAssetBundle extends CachingAssetBundle {
  _GuideTestAssetBundle(this.artwork);

  final Map<String, String> artwork;

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    final source = artwork[key];
    return source == null
        ? super.loadString(key, cache: cache)
        : SynchronousFuture(source);
  }

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);
}

final class _PairingWorkspace extends _TestWorkspace
    with _TestWhatsAppPairing {
  _PairingWorkspace()
    : super(
        initialStatus: ConnectionStatus.linked,
        certificate: (cuit: '20000000000', expiresAt: DateTime.utc(2030)),
      );
}

mixin _TestWhatsAppPairing implements WhatsAppPairingWorkspace {
  String? address;

  @override
  Future<String?> pairedWhatsAppAddress() async => address;

  @override
  Future<void> saveWhatsAppPairing(String address, String credentials, {bool backupToDrive = true}) async {}

  @override
  Future<void> unlinkWhatsApp() async {
    throw const WorkspaceFailure('WhatsApp no confirmó la desvinculación.');
  }

  @override
  Future<void> clearLocalWhatsAppPairing() async => address = null;
}
