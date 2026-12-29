import 'administration.dart';
import 'database.dart' show Json;
import 'rust/api.dart' as rust;

List<String> _texts(Object? list) => List.unmodifiable(list as List);

/// Who something is for. `*/Acme` is no person here: use a group.
class Audience {
  const Audience({this.people = const [], this.groups = const [], this.exceptPeople = const [], this.exceptGroups = const []});
  Audience._(Json r)
    : people = _texts(r['people']),
      groups = _texts(r['groups']),
      exceptPeople = _texts(r['exceptPeople']),
      exceptGroups = _texts(r['exceptGroups']);
  final List<String> people, groups;
  final List<String> exceptPeople, exceptGroups;
  Json _json() => {'people': people, 'groups': groups, 'exceptPeople': exceptPeople, 'exceptGroups': exceptGroups};
}

/// An app that people get.
class PublishedApp {
  const PublishedApp(this.id, {this.version = '', this.title = '', this.comment, this.data, required this.audience});
  PublishedApp._(Json r)
    : id = r['id'] as String,
      version = r['version'] as String,
      title = r['title'] as String,
      comment = r['comment'] as String?,
      data = r['data'],
      audience = Audience._(r['audience'] as Json);
  final String id;
  final String version;
  final String title;
  final String? comment;

  /// How the program registers it, as JSON. In MindooDB Haven, what it exports for an app.
  final Object? data;
  final Audience audience;
}

/// Databases that people have on their devices.
class SyncSetup {
  const SyncSetup(this.id, {this.title = '', this.comment, required this.databases, this.isRequired = false, required this.audience});
  SyncSetup._(Json r)
    : id = r['id'] as String,
      title = r['title'] as String,
      comment = r['comment'] as String?,
      databases = _texts(r['databases']),
      isRequired = r['isRequired'] as bool,
      audience = Audience._(r['audience'] as Json);
  final String id;
  final String title;
  final String? comment;
  final List<String> databases;

  /// People cannot change it. Otherwise it is what they start with.
  final bool isRequired;
  final Audience audience;
}

class SyncedDatabase {
  SyncedDatabase._(Json r) : database = r['database'] as String, isRequired = r['isRequired'] as bool;
  final String database;
  final bool isRequired;
}

/// What programs work with outside of the tenant.
enum Service {
  /// Language models: `allowedEndpoints`, `defaultEndpoint`, `denyUse`, `voice`.
  llm,

  /// Calls: `gatewayUrl`, `mediaUrls`.
  media,

  /// Websites for events and bookings: `gatewayUrl`, `eventsUrl`, `bookingUrl`.
  events,
}

/// What administrators decide for the programs of the people: which apps they get, which databases they have on their devices,
/// and which services programs may use. MindooDB Haven follows it, and so can yours. No server enforces it.
///
/// ```dart
/// const sales = Audience(groups: ['Sales']);
/// await team.provisioning.publishSyncSetup(const SyncSetup('sales', databases: ['customers'], audience: sales));
///
/// // On the devices of the others.
/// await team.sync([for (final d in await team.provisioning.myDatabases()) d.database]);
/// ```
class Provisioning {
  /// Use `Tenant.provisioning`.
  const Provisioning(this._core);
  final rust.Mindoo _core;

  /// All that administrators hand out.
  Future<List<PublishedApp>> apps() async => [for (final r in await manage(_core, 'apps') as List) PublishedApp._(r as Json)];

  /// Those for the person at this device.
  Future<List<PublishedApp>> myApps() async => [for (final r in await manage(_core, 'myApps') as List) PublishedApp._(r as Json)];

  /// Takes the place of one with this id.
  Future<void> publishApp(PublishedApp app) => manage(_core, 'publishApp', {
    'app': {
      'id': app.id,
      'version': app.version,
      'title': app.title,
      'comment': app.comment,
      'data': app.data,
      'audience': app.audience._json(),
    },
  });
  Future<void> withdrawApp(String id) => manage(_core, 'withdrawApp', {'id': id});
  Future<List<SyncSetup>> syncSetups() async => [for (final r in await manage(_core, 'syncSetups') as List) SyncSetup._(r as Json)];

  /// What the person at this device shall have, for `sync`.
  Future<List<SyncedDatabase>> myDatabases() async => [
    for (final r in await manage(_core, 'myDatabases') as List) SyncedDatabase._(r as Json),
  ];

  /// Takes the place of one with this id.
  Future<void> publishSyncSetup(SyncSetup setup) => manage(_core, 'publishSyncSetup', {
    'setup': {
      'id': setup.id,
      'title': setup.title,
      'comment': setup.comment,
      'databases': setup.databases,
      'isRequired': setup.isRequired,
      'audience': setup.audience._json(),
    },
  });
  Future<void> withdrawSyncSetup(String id) => manage(_core, 'withdrawSyncSetup', {'id': id});

  /// The settings of a service, see [Service]. Null if administrators have not set any.
  Future<Json?> service(Service service) async => await manage(_core, 'service', {'service': service.name}) as Json?;

  /// Null takes them away.
  Future<void> setService(Service service, Json? settings) =>
      manage(_core, 'setService', {'service': service.name, 'settings': settings});
}
