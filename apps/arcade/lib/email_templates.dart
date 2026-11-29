import 'package:billing_domain/billing_domain.dart';

enum TemplateKind { invoice, email, whatsapp }

const defaultEmailTemplateId = '00000000-0000-7000-8000-000000000001';

const defaultWhatsAppTemplateId = '00000000-0000-7000-8000-000000000002';

String? defaultTemplateId(TemplateKind kind) => switch (kind) {
  TemplateKind.email => defaultEmailTemplateId,
  TemplateKind.whatsapp => defaultWhatsAppTemplateId,
  TemplateKind.invoice => null,
};

bool isDefaultTemplate(String id) =>
    id == defaultEmailTemplateId || id == defaultWhatsAppTemplateId;

typedef DocumentTemplate = ({
  String id,
  TemplateKind kind,
  String label,
  String subject,
  String body,
});

DocumentTemplate defaultEmailTemplate(String language) => (
  id: defaultEmailTemplateId,
  kind: TemplateKind.email,
  label: 'Default',
  subject: language == 'en' ? 'Your invoice' : 'Tu comprobante',
  body: language == 'en'
      ? 'Hello {{first_name}} {{last_name}},\n\nYour document is attached.\n\nThank you.'
      : 'Hola {{nombre}} {{apellido}},\n\nTe enviamos el comprobante adjunto.\n\nGracias.',
);

DocumentTemplate defaultWhatsAppTemplate(String language) => (
  id: defaultWhatsAppTemplateId,
  kind: TemplateKind.whatsapp,
  label: 'Default',
  subject: '',
  body: language == 'en'
      ? 'Hello {{first_name}} {{last_name}},\n\nYour invoice is attached.\n\nThank you!'
      : 'Hola {{nombre}} {{apellido}},\n\nTe enviamos el comprobante adjunto.\n\n¡Gracias!',
);

List<DocumentTemplate> templatesForKind(
  TemplateKind kind,
  String language,
  Iterable<DocumentTemplate> saved,
) {
  final templates = saved.where((template) => template.kind == kind).toList()
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  final id = defaultTemplateId(kind);
  if (id == null) return templates;
  final preferred = templates.indexWhere((template) => template.id == id);
  return [
    preferred < 0
        ? (kind == TemplateKind.whatsapp
              ? defaultWhatsAppTemplate(language)
              : defaultEmailTemplate(language))
        : templates.removeAt(preferred),
    ...templates,
  ];
}

String renderInvoiceEmail(String template, Client client) {
  final name = client.name.trim();
  final comma = name.indexOf(',');
  final parts = name.split(RegExp(r'\s+'));
  final first = comma < 0 ? parts.first : name.substring(comma + 1).trim();
  final last = comma < 0
      ? parts.skip(1).join(' ')
      : name.substring(0, comma).trim();
  return template
      .replaceAllMapped(
        RegExp(r'\{\{(nombre|apellido|first_name|last_name)\}\}'),
        (match) => switch (match[1]) {
          'nombre' || 'first_name' => first,
          _ => last,
        },
      )
      .replaceAll(' ,', ',');
}

bool validInvoiceEmail(String value) =>
    RegExp(
      r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$",
    ).hasMatch(value) &&
    !value.contains(RegExp(r'[\r\n]'));
