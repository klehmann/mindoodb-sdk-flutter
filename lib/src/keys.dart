import 'administration.dart';
import 'database.dart' show Json;
import 'rust/api.dart' as rust;

/// Documents that are created with it can only be read by these people.
class NamedKey {
  NamedKey._(Json r)
    : id = r['id'] as String,
      title = r['title'] as String,
      comment = r['comment'] as String?,
      people = List.unmodifiable(r['people'] as List),
      isHere = r['isHere'] as bool;
  final String id;
  final String title;
  final String? comment;

  /// Who has it.
  final List<String> people;

  /// Whether this device has it.
  final bool isHere;
}

/// Keys for some people of the tenant. What is written with one, only they can read, not even the administrator. For a whole
/// database, or for single documents. Only administrators can make them.
///
/// ```dart
/// await team.keys.create('board', title: 'The board', people: ['Ben Miller/Acme']);
/// await team['decisions'].create({'title': 'New office'}, key: 'board');
/// await team.sync(['decisions']);
/// ```
class Keys {
  /// Use `Tenant.keys`.
  const Keys(this._core);
  final rust.Mindoo _core;

  /// Also those that this device does not have.
  Future<List<NamedKey>> all() async => [for (final r in await manage(_core, 'keys') as List) NamedKey._(r as Json)];

  /// Makes a key for these people and the one at this device. The others get it with the next `sync` on both sides.
  Future<void> create(String id, {String? title, String? comment, List<String> people = const []}) =>
      manage(_core, 'createKey', {'id': id, 'title': title, 'comment': comment, 'members': people});

  /// They can read all that was written with it, also before.
  Future<void> share(String id, List<String> people) => manage(_core, 'shareKey', {'id': id, 'members': people});

  /// Their devices delete the key, and the others get a new one: what is written from then on stays closed even to somebody
  /// who kept a copy of the old one.
  Future<void> unshare(String id, List<String> people) => manage(_core, 'unshareKey', {'id': id, 'members': people});

  /// Nobody gets it any more. Whoever has it keeps it, and with it the documents.
  Future<void> delete(String id) => manage(_core, 'deleteKey', {'id': id});

  /// The key of new documents in a database. Null: everybody in the tenant can read them.
  Future<String?> ofDatabase(String database) async => await manage(_core, 'databaseKey', {'database': database}) as String?;

  /// From the next `sync` on, all devices create documents in this database with the key, unless they name another one or
  /// readers. Those that are there stay as they are. It needs limits, see [Administration.setAccess].
  Future<void> setForDatabase(String database, String? id) => manage(_core, 'setDatabaseKey', {'database': database, 'id': id});
}
