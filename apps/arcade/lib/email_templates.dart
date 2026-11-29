export 'message_template.dart' show renderInvoiceEmail;

enum TemplateKind { invoice, email, whatsapp, exportCsv, exportXml, exportJson }

const defaultEmailTemplateId = '00000000-0000-7000-8000-000000000001';

const defaultWhatsAppTemplateId = '00000000-0000-7000-8000-000000000002';

String? defaultTemplateId(TemplateKind kind) => switch (kind) {
  TemplateKind.email => defaultEmailTemplateId,
  TemplateKind.whatsapp => defaultWhatsAppTemplateId,
  TemplateKind.exportCsv => '00000000-0000-7000-8000-000000000003',
  TemplateKind.exportXml => '00000000-0000-7000-8000-000000000004',
  TemplateKind.exportJson => '00000000-0000-7000-8000-000000000005',
  TemplateKind.invoice => null,
};

bool isDefaultTemplate(String id) =>
    TemplateKind.values.any((kind) => defaultTemplateId(kind) == id);

typedef DocumentTemplate = ({
  String id,
  TemplateKind kind,
  String label,
  String subject,
  String body,
});

const _recipient = r'$(if($JURIDICA | $RAZONSOCIAL | $NOMBRE $APELLIDO))';

DocumentTemplate defaultEmailTemplate(String language) => (
  id: defaultEmailTemplateId,
  kind: TemplateKind.email,
  label: 'Default',
  subject: language == 'en' ? 'Your invoice' : 'Tu comprobante',
  body: language == 'en'
      ? 'Hello $_recipient,\n\nYour document is attached.\n\nThank you.'
      : 'Hola $_recipient,\n\nTe enviamos el comprobante adjunto.\n\nGracias.',
);

DocumentTemplate defaultWhatsAppTemplate(String language) => (
  id: defaultWhatsAppTemplateId,
  kind: TemplateKind.whatsapp,
  label: 'Default',
  subject: '',
  body: language == 'en'
      ? 'Hello $_recipient,\n\nYour invoice is attached.\n\nThank you!'
      : 'Hola $_recipient,\n\nTe enviamos el comprobante adjunto.\n\n¡Gracias!',
);

List<DocumentTemplate> templatesForKind(
  TemplateKind kind,
  String language,
  Iterable<DocumentTemplate> saved,
) {
  final templates = saved.where((template) => template.kind == kind).toList()
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  final id = defaultTemplateId(kind);
  if (id == null ||
      (kind != TemplateKind.email && kind != TemplateKind.whatsapp)) {
    return templates;
  }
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

bool validInvoiceEmail(String value) =>
    RegExp(
      r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$",
    ).hasMatch(value) &&
    !value.contains(RegExp(r'[\r\n]'));
