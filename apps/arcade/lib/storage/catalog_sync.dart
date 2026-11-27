import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'catalog_record.dart';

String catalogChecksum(String table, List<String> row) =>
    md5.convert(utf8.encode(encodeCatalogRecord(table, row))).toString();

typedef CatalogChange = ({
  List<String>? row,
  List<String> local,
  String? base,
  bool insert,
});

final class CatalogConflict {
  const CatalogConflict({
    required this.table,
    required this.local,
    required this.localDeleted,
    required this.remote,
    required this.base,
    required this.modifiedAt,
  });

  factory CatalogConflict.fromJson(Map<String, dynamic> data) =>
      CatalogConflict(
        table: data['table'] as String,
        local: (data['local'] as List).cast<String>(),
        localDeleted: data['localDeleted'] as bool,
        remote: [
          for (final row in data['remote'] as List)
            (row as List).cast<String>(),
        ],
        base: data['base'] as String,
        modifiedAt: (data['modifiedAt'] as List).cast<String>(),
      );

  final String table;
  final List<String> local;
  final bool localDeleted;
  final List<List<String>> remote;
  final String base;
  final List<String> modifiedAt;

  String get id => local.first;
  String get name => local[1];

  Map<String, Object> toJson() => {
    'table': table,
    'local': local,
    'localDeleted': localDeleted,
    'remote': remote,
    'base': base,
    'modifiedAt': modifiedAt,
  };
}

typedef CatalogSyncResult = ({
  List<List<String>> rows,
  Map<String, String> accepted,
  List<CatalogConflict> conflicts,
});

abstract interface class CatalogConflictWorkspace {
  Future<List<CatalogConflict>> catalogConflicts();
  Future<void> resolveCatalogConflict(
    CatalogConflict conflict,
    List<String>? row,
  );
}
