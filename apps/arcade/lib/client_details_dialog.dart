import 'dart:convert';

import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';

import 'client_time_zone.dart';
import 'ui_words.dart';

Future<Client?> showClientDetails(
  BuildContext context,
  Client client,
  List<List<String>> groups, {
  bool editing = false,
  Client? padronIdentity,
}) {
  final form = GlobalKey<FormState>();
  final personType = padronIdentity?.personType ?? client.personType;
  final individual = personType == ClientPersonType.individual;
  final company = personType == ClientPersonType.company;
  var name = client.name;
  var firstName = client.firstName ?? padronIdentity?.firstName;
  var lastName = client.lastName ?? padronIdentity?.lastName;
  var address = client.address;
  var email = client.email;
  var mobile = client.mobile;
  var gender = client.gender;
  var title = client.title;
  var timeZone = client.timeZone;
  var group = client.group;
  return showDialog<Client>(
    context: context,
    builder: (context) => AlertDialog(
      title: UiText(editing ? 'Editar cliente' : 'Datos del nuevo cliente'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CopyableText(child: UiText('CUIT/CUIL ${client.taxId ?? ''}')),
              InputDecorator(
                decoration: const InputDecoration(
                  label: UiText('Tipo de persona'),
                ),
                child: UiText(switch (personType) {
                  ClientPersonType.individual => 'Persona física',
                  ClientPersonType.company => 'Persona jurídica',
                  null => 'Sin consultar',
                }),
              ),
              if (individual) ...[
                TextFormField(
                  initialValue: firstName ?? (lastName == null ? name : ''),
                  decoration: const InputDecoration(label: UiText('Nombres')),
                  onChanged: (value) => firstName = _optionalClientField(value),
                  validator: (value) =>
                      _optionalClientField(value) == null && lastName == null
                      ? uiWords(context, 'Ingresá el nombre.')
                      : null,
                  onSaved: (value) => firstName = _optionalClientField(value),
                ),
                TextFormField(
                  initialValue: lastName,
                  decoration: const InputDecoration(label: UiText('Apellidos')),
                  onChanged: (value) => lastName = _optionalClientField(value),
                  onSaved: (value) => lastName = _optionalClientField(value),
                ),
              ] else
                TextFormField(
                  initialValue: name,
                  decoration: InputDecoration(
                    label: UiText(
                      company ? 'Razón social' : 'Nombre o razón social',
                    ),
                  ),
                  validator: (value) => value!.trim().isEmpty
                      ? uiWords(context, 'Ingresá el nombre.')
                      : null,
                  onSaved: (value) => name = value!.trim(),
                ),
              TextFormField(
                initialValue: address,
                decoration: const InputDecoration(label: UiText('Domicilio')),
                onSaved: (value) => address = value?.trim(),
              ),
              TextFormField(
                initialValue: email,
                decoration: const InputDecoration(
                  label: UiText('Email (opcional)'),
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  final text = value!.trim();
                  return text.isEmpty ||
                          RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)
                      ? null
                      : uiWords(context, 'Ingresá un email válido.');
                },
                onSaved: (value) => email = value?.trim(),
              ),
              TextFormField(
                initialValue: mobile,
                decoration: const InputDecoration(
                  label: UiText('Celular (opcional)'),
                ),
                keyboardType: TextInputType.phone,
                onSaved: (value) => mobile = value?.trim(),
              ),
              if (!company) ...[
                DropdownButtonFormField<String>(
                  initialValue: gender?.name ?? '',
                  decoration: const InputDecoration(
                    label: UiText('Género (opcional)'),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: '',
                      child: UiText('Sin especificar'),
                    ),
                    DropdownMenuItem(
                      value: 'masculine',
                      child: UiText('Masculino'),
                    ),
                    DropdownMenuItem(
                      value: 'feminine',
                      child: UiText('Femenino'),
                    ),
                  ],
                  onChanged: (value) => gender = ClientGender.values
                      .where((entry) => entry.name == value)
                      .firstOrNull,
                ),
                TextFormField(
                  initialValue: title,
                  decoration: const InputDecoration(
                    label: UiText('Titulación (opcional)'),
                    hintText: 'Dr., Dra., Lic.',
                  ),
                  maxLength: 80,
                  onSaved: (value) => title = _optionalClientField(value),
                ),
              ],
              TextFormField(
                initialValue: timeZone,
                decoration: const InputDecoration(
                  label: UiText('Zona horaria (opcional)'),
                  hintText: 'America/Argentina/Buenos_Aires',
                ),
                autocorrect: false,
                validator: (value) {
                  final zone = _optionalClientField(value);
                  return zone == null || isClientTimeZone(zone)
                      ? null
                      : uiWords(
                          context,
                          'Ingresá una zona horaria IANA válida.',
                        );
                },
                onSaved: (value) => timeZone = _optionalClientField(value),
              ),
              const SizedBox(height: 12),
              ClientGroupField(
                groups: groups,
                initialPath: group,
                emptyLabel: 'Sin grupo',
                label: 'Grupo',
                onChanged: (value) => group = value,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final state = form.currentState!;
            if (!state.validate()) return;
            state.save();
            Navigator.pop(
              context,
              Client(
                id: client.id,
                taxId: client.taxId,
                name: individual
                    ? [firstName, lastName].nonNulls.join(' ')
                    : name,
                firstName: company ? null : firstName,
                lastName: company ? null : lastName,
                personType: personType,
                address: address,
                email: email,
                mobile: mobile,
                gender: gender,
                title: title,
                timeZone: timeZone,
                group: group,
              ),
            );
          },
          child: const UiText('Guardar cliente'),
        ),
      ],
    ),
  );
}

String? _optionalClientField(String? value) {
  final text = value?.trim();
  return text == null || text.isEmpty ? null : text;
}

class ClientGroupField extends StatelessWidget {
  const ClientGroupField({
    super.key,
    required this.groups,
    required this.emptyLabel,
    required this.label,
    required this.onChanged,
    this.initialPath = const [],
  });

  final List<List<String>> groups;
  final List<String> initialPath;
  final String emptyLabel;
  final String label;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final paths = {for (final group in groups) jsonEncode(group): group};
    final initial = jsonEncode(initialPath);
    return DropdownButtonFormField<String>(
      initialValue: paths.containsKey(initial) ? initial : '',
      isExpanded: true,
      decoration: InputDecoration(label: UiText(label)),
      items: [
        DropdownMenuItem(value: '', child: UiText(emptyLabel)),
        for (final path in paths.entries)
          DropdownMenuItem(
            value: path.key,
            child: Text(
              path.value.join(' / '),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) => onChanged(paths[value] ?? const []),
    );
  }
}
