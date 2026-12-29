import 'dart:convert';

import 'database.dart';
import 'rust/api.dart' as rust;

/// Changes that stay on this device until somebody has looked at them. Its databases show the live
/// documents with those changes, and work like any other one.
///
/// ```dart
/// final draft = await team.createDraft('New prices');
/// await draft['products'].update(id, {'price': 12});
/// for (final db in await draft.changes()) print('${db.name} ${db.changed}');
/// await draft.commit(); // or discard()
/// ```
class Draft {
  Draft._(this._core, Json r)
    : id = r['id'] as String,
      label = r['label'] as String?,
      created = DateTime.fromMillisecondsSinceEpoch(r['createdAt'] as int);
  final rust.Mindoo _core;
  final String id;
  final String? label;
  final DateTime created;

  Database database(String name) => Database(_core, 'draft:$id/$name');

  /// `draft['notes']` is short for `draft.database('notes')`.
  Database operator [](String name) => database(name);

  /// What it changed, by database.
  Future<List<DraftChanges>> changes([String? database]) async => [
    for (final r in jsonDecode(await _core.draftChanges(draft: id, db: database)) as List) DraftChanges._(r as Json),
  ];

  /// The fields of a document that differ from the live one.
  Future<DraftDifference> difference(String database, String document) async =>
      DraftDifference._(jsonDecode(await _core.draftDiff(draft: id, db: database, id: document)) as Json);

  /// Moves the changes into the live databases: all, those of a database or of some documents in it. The
  /// next sync sends them. Returns whether nothing is left, and with that the draft has ended.
  Future<bool> commit([String? database, List<String>? documents]) async =>
      (jsonDecode(await _core.commitDraft(draft: id, db: database, docs: documents)) as Json)['finished'] as bool;

  /// Drops the changes. Without a database the draft ends.
  Future<void> discard([String? database, List<String>? documents]) =>
      _core.discardDraft(draft: id, db: database, docs: documents);
}

Future<List<Draft>> draftsOf(rust.Mindoo core) async => [
  for (final r in jsonDecode(await core.drafts()) as List) Draft._(core, r as Json),
];

enum DraftKind { created, changed, deleted, unchanged }

class DraftChanges {
  DraftChanges._(Json r)
    : name = r['dbId'] as String,
      docs = [
        for (final d in r['docs'] as List) (id: (d as Json)['docId'] as String, kind: DraftKind.values.byName(d['kind'] as String)),
      ],
      created = r['created'] as int,
      changed = r['changed'] as int,
      deleted = r['deleted'] as int;
  final String name;
  final List<({String id, DraftKind kind})> docs;
  final int created, changed, deleted;
}

class DraftDifference {
  DraftDifference._(Json r)
    : kind = DraftKind.values.byName(r['kind'] as String),
      fields = [
        for (final f in r['fields'] as List) (field: (f as Json)['field'] as String, before: f['before'], after: f['after']),
      ];
  final DraftKind kind;

  /// `before` and `after` are null where there is no such field.
  final List<({String field, Object? before, Object? after})> fields;
}
