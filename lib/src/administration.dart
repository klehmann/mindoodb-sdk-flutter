import 'dart:convert';

import 'database.dart';
import 'rust/api.dart' as rust;

List<String> _texts(Object? list) => (list as List? ?? const []).cast<String>();

/// Somebody who was let into the tenant, also after they were removed.
class Member {
  Member._(Json r)
    : name = r['name'] as String,
      isMe = r['isMe'] as bool,
      groups = _texts(r['groups']),
      devices = [for (final d in r['devices'] as List) MemberDevice._(d as Json)];
  final String name;

  /// The person at this device.
  final bool isMe;

  /// Those that name the person. A group can be in others.
  final List<String> groups;
  final List<MemberDevice> devices;
}

class MemberDevice {
  MemberDevice._(Json r)
    : id = r['id'] as String,
      label = r['label'] as String,
      isRemoved = r['isRemoved'] as bool,
      shallWipe = r['shallWipe'] as bool,
      isThis = r['isThis'] as bool;
  final String id;
  final String label;

  /// It gets nothing any more: an administrator removed it, or the person did.
  final bool isRemoved;

  /// It shall delete the tenant when it connects next.
  final bool shallWipe;
  final bool isThis;
}

class MemberGroup {
  MemberGroup._(Json r) : name = r['name'] as String, members = _texts(r['members']);
  final String name;
  final List<String> members;
}

/// What a rule is about.
enum AccessOperation {
  create,
  change,
  delete,
  undelete,

  /// Shortens what has to be read of a long history.
  snapshot,
  read,

  /// Documents of others, where people otherwise only see their own.
  readOthers,

  /// Leaving a document for people in a database that one cannot read.
  deposit,

  /// Language models, in apps that have some.
  useAi,
  useVoice,
}

/// What people may do where no rule says otherwise.
class Access {
  const Access({
    this.create = true,
    this.change = true,
    this.delete = true,
    this.undelete = true,
    this.read = true,
    this.readOthers = true,
  });
  Access._(Json r)
    : create = r['create'] as bool,
      change = r['change'] as bool,
      delete = r['delete'] as bool,
      undelete = r['undelete'] as bool,
      read = r['read'] as bool,
      readOthers = r['readOthers'] as bool;
  final bool create, change, delete, undelete, read;

  /// False: people only see the documents that they created.
  final bool readOthers;
  Json _json() => {
    'create': create,
    'change': change,
    'delete': delete,
    'undelete': undelete,
    'read': read,
    'readOthers': readOthers,
  };
}

/// Allows or forbids something to some people. Whatever forbids wins.
class AccessRule {
  const AccessRule(
    this.operation, {
    this.database = '*',
    this.allow = true,
    this.people = const [],
    this.groups = const [],
    this.everyone = false,
    this.admins = false,
    this.author = false,
    this.conditions,
    this.description,
    this.maxRecipients,
    this.idPrefixes,
    this.id = '',
  });
  AccessRule._(Json r)
    : operation = AccessOperation.values.byName(r['operation'] as String),
      database = r['database'] as String,
      allow = r['allow'] as bool,
      people = _texts(r['people']),
      groups = _texts(r['groups']),
      everyone = r['everyone'] as bool,
      admins = r['admins'] as bool,
      author = r['author'] as bool,
      conditions = (r['conditions'] as List?)?.cast<Json>(),
      description = r['description'] as String?,
      maxRecipients = r['maxRecipients'] as int?,
      idPrefixes = (r['idPrefixes'] as List?)?.cast<String>(),
      id = r['id'] as String;
  final AccessOperation operation;

  /// `*` for all. To read and to leave documents also the start of a name with a `*`.
  final String database;
  final bool allow;

  /// Names, or `*/Acme` for all of Acme.
  final List<String> people;
  final List<String> groups;
  final bool everyone;
  final bool admins;

  /// Whoever created the document.
  final bool author;

  /// Only for documents that meet all of them, `{'key': 'status', 'op': 'equals', 'value': 'open'}`. The server cannot
  /// read documents, so the devices of the others check it.
  final List<Json>? conditions;
  final String? description;

  /// Only for [AccessOperation.deposit]: for how many people one document may be.
  final int? maxRecipients;

  /// Only for [AccessOperation.deposit]: how the ids of the documents may start.
  final List<String>? idPrefixes;

  /// Empty for a new one.
  final String id;
  Json _json() => {
    'operation': operation.name,
    'database': database,
    'allow': allow,
    'people': people,
    'groups': groups,
    'everyone': everyone,
    'admins': admins,
    'author': author,
    'conditions': conditions,
    'description': description,
    'maxRecipients': maxRecipients,
    'idPrefixes': idPrefixes,
    'id': id,
  };
}

Future<Object?> manage(rust.Mindoo core, String what, [Json more = const {}]) async =>
    jsonDecode(await core.manage(request: jsonEncode({'do': what, ...more})));

/// Who is in the tenant, in which groups, and what they may do. Members can read all of it, only administrators can
/// change it, and others get it with the next `sync` on both sides.
///
/// ```dart
/// await team.administration.addToGroup('Editors', ['Ben Miller/Acme']);
/// await team.administration.setAccess(const Access(change: false, delete: false));
/// await team.administration.setRule(const AccessRule(AccessOperation.change, database: 'notes', groups: ['Editors']));
/// await team.sync();
/// ```
class Administration {
  /// Use `Tenant.administration`.
  const Administration(this._core);
  final rust.Mindoo _core;

  /// Everybody who was let in, also those who were removed.
  Future<List<Member>> members() async => [for (final r in await manage(_core, 'members') as List) Member._(r as Json)];

  /// Takes one device away from somebody, or all. It gets nothing any more, and nothing new from it counts. It keeps what
  /// it has, unless you [wipe] it: then it deletes the tenant when it connects next. Also for a device that is out already.
  Future<void> removeMember(String name, {MemberDevice? device, bool wipe = false}) =>
      manage(_core, 'removeMember', {'name': name, 'device': device?.id, 'wipe': wipe});

  /// As long as the device has not connected. It stays removed.
  Future<void> cancelWipe(String name, {MemberDevice? device}) => manage(_core, 'cancelWipe', {'name': name, 'device': device?.id});

  Future<List<MemberGroup>> groups() async => [for (final r in await manage(_core, 'groups') as List) MemberGroup._(r as Json)];

  /// Makes the group if there is none. Members are people, other groups, or all below a level such as `*/Acme`.
  Future<void> addToGroup(String group, List<String> members) => manage(_core, 'addToGroup', {'group': group, 'members': members});
  Future<void> removeFromGroup(String group, List<String> members) =>
      manage(_core, 'removeFromGroup', {'group': group, 'members': members});

  /// Rules that name it stay.
  Future<void> deleteGroup(String group) => manage(_core, 'deleteGroup', {'group': group});

  /// Null: there are no limits, everybody may do everything, and no rule counts. A new tenant begins like that. For a
  /// database with what counts for all, where it has nothing of its own.
  Future<Access?> access([String? database]) async => switch (await manage(_core, 'access', {'database': database})) {
    final Json r => Access._(r),
    _ => null,
  };

  /// What people may do where no rule says otherwise. Without a database it is for all of them, and switches limits on:
  /// only then those of a database and rules count.
  Future<void> setAccess(Access access, {String? database}) =>
      manage(_core, 'setAccess', {'database': database, 'access': access._json()});

  /// Switches all limits off, also rules. With a database: it is like the others again.
  Future<void> clearAccess({String? database}) => manage(_core, 'setAccess', {'database': database, 'access': null});
  Future<List<AccessRule>> rules() async => [for (final r in await manage(_core, 'rules') as List) AccessRule._(r as Json)];

  /// Adds a rule, or replaces the one with this id. Returns the id.
  Future<String> setRule(AccessRule rule) async => await manage(_core, 'setRule', {'rule': rule._json()}) as String;
  Future<void> deleteRule(String id) => manage(_core, 'deleteRule', {'id': id});
}
