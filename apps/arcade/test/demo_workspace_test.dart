@TestOn('linux')
library;

import 'dart:io';

import 'package:arca_client/arca_client.dart';
import 'package:arcade/demo/demo_identity.dart';
import 'package:arcade/demo/demo_examples.dart';
import 'package:arcade/google/google_workspace.dart';
import 'package:arcade/invoice_export.dart';
import 'package:arcade/invoice_index.dart';
import 'package:arcade/platforms/linux/certificate_crypto.dart';
import 'package:arcade/storage/json_backup.dart';
import 'package:arcade/workspace.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'demo persists fiscal and Drive simulations and isolates profiles',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-demo-test-');
      addTearDown(() => root.delete(recursive: true));
      final normal = File(p.join(root.path, 'workspace', 'data.json'));
      await normal.create(recursive: true);
      await normal.writeAsString('production sentinel');
      final demo = Directory(p.join(root.path, 'demo'));
      final drive = Directory(p.join(demo.path, 'drive', 'demo'));
      final httpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final browser = http.Client();
      HttpOverrides.global = httpOverrides;
      addTearDown(browser.close);
      const cuit = '20100000017';
      const another = '30100000012';
      final messages = <String>[];
      final consentPages = <String>[];

      GoogleWorkspace workspace() => GoogleWorkspace.demo(
        demoDirectory: () async => demo,
        certificateCrypto: const LinuxCertificateCrypto(),
        trace: messages.add,
        launchBrowser: (url) async {
          expect(url.host, '127.0.0.1');
          final accountPage = await browser.get(url);
          final language = accountPage.headers['content-language'];
          expect(language, anyOf('es', 'en'));
          final english = language == 'en';
          expect(
            accountPage.body,
            contains(
              english
                  ? 'Choose the demo account'
                  : 'Elegí la cuenta de demostración',
            ),
          );
          expect(accountPage.body, contains('<html lang="$language">'));
          final consent = await browser.get(
            url.replace(queryParameters: {'step': 'permissions'}),
          );
          expect(consent.body, contains('ARCAde Demo'));
          expect(consent.body, isNot(contains('type="password"')));
          consentPages.add(consent.body);
          final post = http.Request('POST', url)
            ..followRedirects = false
            ..bodyFields = {'decision': 'allow'};
          final redirect = await browser.send(post);
          await redirect.stream.drain<void>();
          expect(redirect.statusCode, 303);
          final complete = await browser.get(
            Uri.parse(redirect.headers['location']!),
          );
          expect(complete.statusCode, 200);
          expect(complete.headers['content-language'], language);
          expect(
            complete.body,
            contains(
              english
                  ? 'Simulated authorization complete'
                  : 'Autorización simulada completada',
            ),
          );
          return true;
        },
      );

      var app = workspace();
      await app.saveLanguage('es');
      expect((await app.restore()).status, ConnectionStatus.unlinked);
      final linked = await app.connect().timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw StateError(messages.join('\n')),
      );
      expect(linked.status, ConnectionStatus.linked);
      expect(consentPages.single, contains('Autorizar Google Drive simulado'));
      await app.saveLanguage('en');
      await app
          .configureGmail('demo@example.invalid')
          .timeout(const Duration(seconds: 12));
      expect(consentPages.last, contains('Authorize simulated Gmail'));
      expect(await workspace().gmailSender(), 'demo@example.invalid');
      await app.disconnectGmail();
      expect(await app.gmailSender(), isNull);

      await expectLater(
        app.createProfile('20100000018', ''),
        throwsA(isA<WorkspaceFailure>()),
      );
      expect(
        (await app.createProfile(cuit, '')).status,
        ConnectionStatus.linked,
      );
      expect(await app.checkArcaCertificate(), isNull);
      await app.configureArcaCertificate(
        cuit,
        'demo',
        selectPointOfSale: (addresses, activities) async =>
            (address: addresses.single.id, activity: activities.single.id),
        confirmIssuerDetails: (suggestion) async => suggestion,
      );
      expect(
        (await app.checkArcaCertificate())?.cuit,
        cuit,
        reason: messages.join('\n'),
      );
      expect(await app.arcadeBillingPoint(), 1);
      expect(await app.invoicesRequireVat(), false);
      final receiver = (await app.padron!.findByTaxId(another)).single;
      expect(receiver.name, demoName(another));
      expect(
        (await app.padron!.findByDni('10000001')).single.name,
        demoName(cuit),
      );
      final client = Client(
        id: receiver.id,
        taxId: receiver.taxId,
        name: receiver.name,
        address: receiver.address,
        email: 'client@example.invalid',
      );
      await app.addClient(client);
      await app.addProduct('Servicio provisional', Money.tryParse('100')!, 'P1');
      final originalProduct = (await app.products()).single;
      await app.updateProduct(
        Product(
          id: originalProduct.id,
          description: 'Servicio de prueba',
          unitPrice: Money.tryParse('125')!,
          sku: originalProduct.sku,
        ),
      );
      final product = (await app.products()).single;
      expect(product.description, 'Servicio de prueba');
      expect(product.unitPrice.cents, BigInt.from(12500));
      final draft = InvoiceDraft(
        client: client,
        description: product.description,
        quantity: Quantity.tryParse('1')!,
        unitPrice: product.unitPrice,
        productId: product.id,
        sku: product.sku,
      );
      await app.save(draft);
      final saved = (await app.list()).single;
      await app.replace(
        saved,
        InvoiceDraft(
          client: client,
          description: product.description,
          quantity: Quantity.tryParse('2')!,
          unitPrice: product.unitPrice,
          productId: product.id,
          sku: product.sku,
        ),
      );
      final edited = (await app.list()).single;
      expect(edited.subtotal.cents, BigInt.from(25000));
      final details = (
        vatId: 1,
        vatRate: null,
        concept: 2,
        issuedOn: DateTime.now()
            .toIso8601String()
            .substring(0, 10)
            .replaceAll('-', ''),
        period: (
          start: '20250801',
          end: '20250831',
          paymentDue: DateTime.now()
              .toIso8601String()
              .substring(0, 10)
              .replaceAll('-', ''),
        ),
        receiverAddress: receiver.address ?? '',
        saleTerms: 'Contado',
      );
      final invoice = (await app.issueInvoiceC(edited, details)).invoice!;
      expect(invoice.id.number, 1);
      expect(invoice.id.documentType, 11);
      expect((await app.invoicePdf(invoice)).length, greaterThan(100));
      final csv = invoiceExportText(
        InvoiceExportFormat.csv,
        const InvoiceExportTemplate(),
        [invoice],
      ).join();
      expect(csv, contains(receiver.name));
      expect(csv, contains('250.00'));
      await expectLater(
        app.sendInvoiceEmail(invoice, address: client.email!),
        throwsA(isA<WorkspaceFailure>()),
      );
      final prepared = await app.prepareCreditNote(invoice);
      expect(prepared.details.concept, 2);
      expect(prepared.details.period?.start, '20250801');
      expect(prepared.details.period?.end, '20250831');
      final credit = (await app.issueInvoiceC(
        prepared.draft,
        prepared.details,
      )).invoice!;
      expect(credit.id.documentType, 13);
      expect(
        (await app.creditBalances()).totals.values,
        contains(invoice.total.cents),
      );
      const updatedEmail = 'updated@example.invalid';
      const updatedMobile = '+5491112345678';
      expect((await app.invoiceContact(invoice))?.mobile, isNull);
      await app.updateClient(
        Client(
          id: client.id,
          taxId: client.taxId,
          name: client.name,
          address: client.address,
          email: updatedEmail,
          mobile: updatedMobile,
        ),
      );
      final currentContact = await app.invoiceContact(invoice);
      expect(currentContact?.email, updatedEmail);
      expect(currentContact?.mobile, updatedMobile);
      await app.configureGmail('sender@example.invalid');
      await app.sendInvoiceEmail(
        invoice,
        address: updatedEmail,
        subject: 'Demo',
        body: 'Demo',
      );
      final backup = await app.exportDriveBackup();
      expect(
        () => readJsonBackup(backup, expectedCuit: cuit),
        throwsA(isA<WorkspaceFailure>()),
      );
      expect(
        readJsonBackup(backup, expectedCuit: cuit, demo: true)['invoices'],
        hasLength(2),
      );
      await app.importDriveBackup(backup);
      await app.createProfile(another, '');
      expect(app.profiles, containsAll([cuit, another]));
      expect(await app.clients(), isEmpty);
      expect(await app.checkArcaCertificate(), isNull);
      await app.finishBackgroundWork();
      final backupsBefore = messages.where((message) =>
          message == 'Drive: respaldo del certificado confirmado.').length;
      final localAuthorization = await app.configureArcaCertificate(
        another,
        'demo',
        backupToDrive: false,
        selectPointOfSale: (addresses, activities) async =>
            (address: addresses.single.id, activity: activities.single.id),
      );
      expect(localAuthorization.scheme, 'arcade-local');
      expect((await app.checkArcaCertificate())?.cuit, another);
      await app.finishBackgroundWork();
      expect(
        messages.where((message) =>
            message == 'Drive: respaldo del certificado confirmado.').length,
        backupsBefore,
      );
      expect(await app.arcadeBillingPoint(), 2);
      expect(await app.invoicesRequireVat(), true);
      final generalClient = Client(
        id: 'general-client',
        name: 'Cliente de prueba de régimen general',
        taxId: cuit,
      );
      await app.addClient(generalClient);
      for (final (vatId, documentType) in [(1, 1), (5, 6)]) {
        final invoice = (await app.issueInvoiceC(
          InvoiceDraft(
            client: generalClient,
            description: 'Producto de prueba',
            quantity: Quantity.tryParse('1')!,
            unitPrice: Money.tryParse('100')!,
          ),
          (
            vatId: vatId,
            vatRate: InvoiceVatRate.standard,
            concept: 1,
            issuedOn: details.issuedOn,
            period: null,
            receiverAddress: '',
            saleTerms: 'Contado',
          ),
        )).invoice!;
        expect(invoice.id.documentType, documentType);
        expect(invoice.total.cents, BigInt.from(12100));
        expect((await app.invoicePdf(invoice)).length, greaterThan(100));
      }
      expect(
        await app.driveInventory(),
        contains((path: '/demo', folder: true)),
      );
      await app.changeProfilePassword(cuit, '', 'clave-demo');
      expect(app.activeProfile, another);
      await expectLater(
        app.saveDefaultProfile(cuit, password: 'incorrecta'),
        throwsA(isA<WorkspaceFailure>()),
      );
      await app.saveDefaultProfile(cuit, password: 'clave-demo');
      expect(app.defaultProfile, cuit);
      expect(app.activeProfile, another);
      await app.changeProfilePassword(cuit, 'clave-demo', '');
      expect(app.activeProfile, another);
      await app.switchProfile(cuit, '');
      expect((await app.clients()).single.name, receiver.name);
      await app.saveDefaultProfile(cuit);
      await app.finishBackgroundWork();

      app = workspace();
      expect((await app.restore()).status, ConnectionStatus.linked);
      await app.switchProfile(cuit, '');
      expect((await app.checkArcaCertificate())?.cuit, cuit);
      final page = await (await app.syncInvoices()).page(InvoiceFilter());
      expect(page.invoices, hasLength(2));
      expect(isDemoCuit(demoProfileCuit), isTrue);
      final originalProducts = (await app.products()).length;
      await seedDemoExamples(app);
      await seedDemoExamples(app);
      expect(await app.clients(), hasLength(3));
      expect(await app.products(), hasLength(originalProducts + 2));
      expect(
        (await (await app.cachedInvoices()).page(InvoiceFilter())).invoices,
        hasLength(4),
      );
      final hits = await const DemoClientNameProvider().search('bbva');
      expect(
        (await app.padron!.findByTaxId(hits.matches.single.taxId)).single.name,
        'BBVA (demo)',
      );
      expect(await normal.readAsString(), 'production sentinel');
      expect(await File(p.join(drive.path, 'files.json')).exists(), isTrue);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
