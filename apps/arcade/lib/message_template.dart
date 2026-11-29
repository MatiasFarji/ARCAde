import 'package:billing_domain/billing_domain.dart';

import 'client_time_zone.dart';

const messageTemplateFunctions = [
  'uppercase',
  'lowercase',
  'capitalize',
  'trim',
  'genderize',
  'if',
];
const _textConstants = [
  r'$NOMBRE',
  r'$APELLIDO',
  r'$TITULACION',
  r'$RAZONSOCIAL',
  r'$SALUDO',
];

const legacyMessagePlaceholders = [
  'nombre',
  'apellido',
  'first_name',
  'last_name',
  ...legacyDollarMessagePlaceholders,
];
const legacyDollarMessagePlaceholders = ['titulacion', 'saludo', 'razonsocial'];

String _legacyConstant(String name) => switch (name) {
  'first_name' => r'$NOMBRE',
  'last_name' => r'$APELLIDO',
  _ => '\$${name.toUpperCase()}',
};

final _messageConditions = <String, bool Function(Client)>{
  r'$FISICA': (client) => client.personType == ClientPersonType.individual,
  r'$JURIDICA': (client) => client.personType == ClientPersonType.company,
  r'$DESCONOCIDA': (client) => client.personType == null,
};

Iterable<String> get messageTemplateConstants sync* {
  yield* _textConstants;
  yield* _messageConditions.keys;
}

const _legacyConditions = {
  'fisica': r'$FISICA',
  'juridica': r'$JURIDICA',
  'desconocida': r'$DESCONOCIDA',
};

final _expression = RegExp(
  r'\{\{([a-z_]+)\}\}|\$\(([a-z_]+)([()])|(\$[A-Z_][A-Z_0-9]*)(?![A-Za-z_0-9])',
);
final _constantSuffix = RegExp(r'[A-Za-z_0-9]');

String normalizeMessageTemplateConstants(String source) =>
    source.replaceAllMapped(_expression, (match) {
      if (_constantSuffix.matchAsPrefix(source, match.end) != null) {
        return match[0]!;
      }
      final legacy = match[1];
      if (legacy != null && legacyMessagePlaceholders.contains(legacy)) {
        return _legacyConstant(legacy);
      }
      final name = match[2];
      if (name != null &&
          match[3] == ')' &&
          legacyDollarMessagePlaceholders.contains(name)) {
        return _legacyConstant(name);
      }
      return match[0]!;
    });

final _words = RegExp(r'\p{L}[\p{L}\p{M}]*', unicode: true);

String renderInvoiceEmail(String template, Client client, {DateTime? sentAt}) {
  final name = client.name.trim();
  final comma = name.indexOf(',');
  final parts = name.split(RegExp(r'\s+'));
  final first = comma < 0 ? parts.first : name.substring(comma + 1).trim();
  final last = comma < 0
      ? parts.skip(1).join(' ')
      : name.substring(0, comma).trim();
  final hasSeparateNames = client.firstName != null || client.lastName != null;
  final instant = sentAt ?? DateTime.now();
  final company = client.personType == ClientPersonType.company;
  return _render(
    template,
    (constant) => switch (constant) {
      r'$NOMBRE' =>
        company
            ? ''
            : hasSeparateNames
            ? client.firstName ?? ''
            : first,
      r'$APELLIDO' =>
        company
            ? ''
            : hasSeparateNames
            ? client.lastName ?? ''
            : last,
      r'$RAZONSOCIAL' => company ? name : '',
      r'$TITULACION' => client.title?.trim() ?? '',
      r'$SALUDO' => switch (clientLocalTime(instant, client.timeZone).hour) {
        >= 6 && < 12 => 'Buenos días',
        >= 12 && < 20 => 'Buenas tardes',
        _ => 'Buenas noches',
      },
      _ => null,
    },
    client,
  ).replaceAll(' ,', ',');
}

bool hasInvalidMessageFunction(String source, [int depth = 0]) {
  if (depth == 64) return true;
  var cursor = 0;
  for (final match in _expression.allMatches(source)) {
    if (match.start < cursor ||
        match[3] != '(' ||
        !messageTemplateFunctions.contains(match[2])) {
      continue;
    }
    final end = _closingParenthesis(source, match.end);
    if (end == null || end + 1 >= source.length || source[end + 1] != ')') {
      return true;
    }
    final argument = source.substring(match.end, end);
    if (match[2] == 'if' && _parseConditional(argument) == null) return true;
    if (hasInvalidMessageFunction(argument, depth + 1)) return true;
    cursor = end + 2;
  }
  return false;
}

String _render(
  String source,
  String? Function(String name) constant,
  Client client, [
  int depth = 0,
]) {
  if (depth == 64) return source;
  final output = StringBuffer();
  var cursor = 0;
  for (final match in _expression.allMatches(source)) {
    if (match.start < cursor) continue;
    output.write(source.substring(cursor, match.start));
    cursor = match.end;
    if (match[1] case final legacy?) {
      output.write(
        legacyMessagePlaceholders.contains(legacy)
            ? constant(_legacyConstant(legacy))
            : match[0],
      );
      continue;
    }
    if (match[4] case final name?) {
      output.write(constant(name) ?? match[0]);
      continue;
    }
    final name = match[2]!;
    if (match[3] == ')') {
      output.write(
        legacyDollarMessagePlaceholders.contains(name)
            ? constant(_legacyConstant(name))
            : match[0],
      );
      continue;
    }
    final end = _closingParenthesis(source, cursor);
    if (end == null || end + 1 >= source.length || source[end + 1] != ')') {
      output.write(source.substring(match.start));
      return output.toString();
    }
    if (name == 'if') {
      final conditional = _parseConditional(source.substring(cursor, end));
      if (conditional == null) {
        output.write(source.substring(match.start, end + 2));
      } else {
        final matches = conditional.test(client);
        output.write(
          _render(
            matches ? conditional.yes : conditional.no,
            constant,
            client,
            depth + 1,
          ),
        );
      }
    } else if (messageTemplateFunctions.contains(name)) {
      final value = _render(
        source.substring(cursor, end),
        constant,
        client,
        depth + 1,
      );
      output.write(switch (name) {
        'uppercase' => value.toUpperCase(),
        'lowercase' => value.toLowerCase(),
        'trim' => value.trim(),
        'capitalize' => value.toLowerCase().replaceAllMapped(_words, (match) {
          final word = match[0]!;
          final first = String.fromCharCode(word.runes.first);
          return first.toUpperCase() + word.substring(first.length);
        }),
        _ => _genderize(
          value,
          client.personType == ClientPersonType.company ? null : client.gender,
        ),
      });
    } else {
      output.write(source.substring(match.start, end + 2));
    }
    cursor = end + 2;
  }
  output.write(source.substring(cursor));
  return output.toString();
}

({bool Function(Client) test, String yes, String no})? _parseConditional(
  String source,
) {
  final parts = <String>[];
  var start = 0;
  var depth = 0;
  for (var index = 0; index < source.length; index++) {
    switch (source.codeUnitAt(index)) {
      case 40:
        depth++;
      case 41:
        depth--;
      case 124 when depth == 0:
        parts.add(source.substring(start, index).trim());
        start = index + 1;
    }
  }
  parts.add(source.substring(start).trim());
  if (parts.length != 3) return null;
  final condition = parts.first;
  final test = _messageConditions[_legacyConditions[condition] ?? condition];
  if (test == null) return null;
  return (test: test, yes: parts[1], no: parts[2]);
}

int? _closingParenthesis(String source, int start) {
  var open = 1;
  for (var index = start; index < source.length; index++) {
    if (source.codeUnitAt(index) == 40) open++;
    if (source.codeUnitAt(index) == 41 && --open == 0) return index;
  }
  return null;
}

const _genderPairs = [
  ('estimado', 'estimada'),
  ('querido', 'querida'),
  ('apreciado', 'apreciada'),
  ('distinguido', 'distinguida'),
  ('bienvenido', 'bienvenida'),
  ('amigo', 'amiga'),
  ('señor', 'señora'),
  ('sr', 'sra'),
  ('doctor', 'doctora'),
  ('dr', 'dra'),
  ('licenciado', 'licenciada'),
  ('profesor', 'profesora'),
  ('abogado', 'abogada'),
  ('contador', 'contadora'),
  ('ingeniero', 'ingeniera'),
  ('arquitecto', 'arquitecta'),
  ('director', 'directora'),
  ('administrador', 'administradora'),
  ('socio', 'socia'),
  ('usuario', 'usuaria'),
  ('alumno', 'alumna'),
  ('vecino', 'vecina'),
  ('colaborador', 'colaboradora'),
  ('trabajador', 'trabajadora'),
  ('empleado', 'empleada'),
];

final _genderForms = {
  for (final pair in _genderPairs) pair.$1: pair,
  for (final pair in _genderPairs) pair.$2: pair,
};

String _genderize(String text, ClientGender? gender) {
  final alternatives = text.split('|');
  if (alternatives.length == 2) {
    return alternatives[gender == ClientGender.feminine ? 1 : 0].trim();
  }
  if (gender == null) return text;
  return text.replaceAllMapped(_words, (match) {
    final original = match[0]!;
    final pair = _genderForms[original.toLowerCase()];
    if (pair == null) return original;
    final form = gender == ClientGender.masculine ? pair.$1 : pair.$2;
    if (original == original.toUpperCase()) return form.toUpperCase();
    return original[0] == original[0].toUpperCase()
        ? form[0].toUpperCase() + form.substring(1)
        : form;
  });
}
