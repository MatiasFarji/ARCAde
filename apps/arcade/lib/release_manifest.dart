import 'dart:convert';

final class ReleaseVersion implements Comparable<ReleaseVersion> {
  const ReleaseVersion(this.major, this.minor, this.patch);

  static ReleaseVersion? parse(String value) {
    final match = RegExp(
      r'^(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})$',
    ).firstMatch(value);
    if (match == null) return null;
    return ReleaseVersion(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
  }

  static ReleaseVersion? fromPubspec(String source) {
    final value = RegExp(
      r'^version:[ \t]*([^\s]+)',
      multiLine: true,
    ).firstMatch(source)?[1];
    return value == null ? null : parse(value);
  }

  final int major;
  final int minor;
  final int patch;

  int get buildNumber => 1 + major * 1000000 + minor * 1000 + patch;

  @override
  int compareTo(ReleaseVersion other) =>
      buildNumber.compareTo(other.buildNumber);

  @override
  String toString() => '$major.$minor.$patch';
}

enum ReleaseChangeKind {
  security('Seguridad', true),
  integrity('Integridad de datos', true),
  feature('Funciones nuevas', false),
  fix('Correcciones', false),
  maintenance('Mantenimiento', false);

  const ReleaseChangeKind(this.label, this.requiredUpdate);
  final String label;
  final bool requiredUpdate;
}

final class ReleaseChange {
  const ReleaseChange(this.kind, this.summary);

  final ReleaseChangeKind kind;
  final String summary;

  Map<String, String> toJson() => {'kind': kind.name, 'summary': summary};
}

final class ReleaseManifest {
  const ReleaseManifest(this.version, this.changes);

  factory ReleaseManifest.fromJson(Object? json) {
    if (json is! Map ||
        json['schema'] != 1 ||
        json['version'] is! String ||
        json['changes'] is! List) {
      throw const FormatException('Metadatos de release inválidos.');
    }
    final version = ReleaseVersion.parse(json['version'] as String);
    final entries = json['changes'] as List;
    if (version == null || entries.isEmpty) {
      throw const FormatException('La release necesita versión y cambios.');
    }
    final changes = entries.map((entry) {
      if (entry is! Map ||
          entry['kind'] is! String ||
          entry['summary'] is! String) {
        throw const FormatException('Cambio de release inválido.');
      }
      final kind = ReleaseChangeKind.values.asNameMap()[entry['kind']];
      final summary = (entry['summary'] as String).trim();
      if (kind == null ||
          summary.isEmpty ||
          summary.contains(RegExp(r'[\r\n]'))) {
        throw const FormatException(
          'Categoría o descripción de cambio inválida.',
        );
      }
      return ReleaseChange(kind, summary);
    });
    return ReleaseManifest(version, List.unmodifiable(changes));
  }

  static ReleaseManifest? fromBody(String body) {
    final match = _marker.firstMatch(body);
    if (match == null) {
      if (body.contains('arcade-release:')) {
        throw const FormatException('Metadatos de release dañados.');
      }
      return null;
    }
    return ReleaseManifest.fromJson(
      jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(match[1]!)))),
    );
  }

  static final _marker = RegExp(
    r'^<!-- arcade-release:([A-Za-z0-9_-]+={0,2}) -->$',
    multiLine: true,
  );

  final ReleaseVersion version;
  final List<ReleaseChange> changes;

  bool get requiredUpdate =>
      changes.any((change) => change.kind.requiredUpdate);

  Map<String, Object> toJson() => {
    'schema': 1,
    'version': version.toString(),
    'changes': changes.map((change) => change.toJson()).toList(),
  };

  String get marker =>
      '<!-- arcade-release:${base64Url.encode(utf8.encode(jsonEncode(toJson())))} -->';
}
