import 'dart:async';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show ExternalLibrary;

import 'database.dart';
import 'draft.dart';
import 'library.dart';
import 'rust/api.dart' as rust;
import 'rust/frb_generated.dart';

int _names = 0;

/// Changes that [start] tells about, as long as somebody listens. With [andNow] also one at the
/// beginning, after which none is missed.
Stream<void> follow(rust.Mindoo core, Stream<bool> Function(String name) start, {bool andNow = false}) {
  late final StreamController<void> out;
  StreamSubscription<bool>? changes;
  final name = '${_names++}';
  out = StreamController<void>(
    onListen: () => changes = start(name).listen((changed) => changed || andNow ? out.add(null) : null, onError: out.addError),
    onCancel: () {
      core.unfollow(name: name);
      return changes?.cancel();
    },
  );
  return out.stream;
}

/// A tenant on this device: the databases that some people share, with the keys of one of them.
/// Everything is in one directory.
///
/// ```dart
/// await Tenant.load();
/// final team = await Tenant.create('$directory/team', label: 'Our team', name: 'Anna Smith/Acme', password: password);
/// final notes = team['notes'];
/// final id = await notes.create({'title': 'Milk'});
/// ```
class Tenant {
  Tenant._(this._core);
  final rust.Mindoo _core;

  static Future<void>? _loaded;

  /// Before anything else; more than once does no harm. [library] is only for programs that keep
  /// the library elsewhere.
  static Future<void> load({String? library}) {
    final path = library ?? libraryOutsideOfApps();
    return _loaded ??= RustLib.init(externalLibrary: path == null ? null : ExternalLibrary.open(path));
  }

  static bool exists(String directory) => rust.hasTenant(dir: directory);

  /// Founds a tenant, of which this device is the administrator. People read its [label]; its [id]
  /// is made here and is unique. [name] is the person with their organization, `Anna Smith/Acme` or
  /// `cn=Anna Smith/o=Acme`: rules can then apply to all of Acme. [storage] cannot be changed later.
  static Future<Tenant> create(
    String directory, {
    required String label,
    required String name,
    required String password,
    rust.Storage storage = rust.Storage.encrypted,
  }) async {
    await rust.setStorage(dir: directory, storage: storage);
    return Tenant._(await rust.Mindoo.create(dir: directory, label: label, name: name, password: password));
  }

  static Future<Tenant> open(String directory, {required String password}) async =>
      Tenant._(await rust.Mindoo.open(dir: directory, password: password));

  /// Asks to be let into a tenant. Returns a code to compare with the administrator. Then [enter]
  /// until it returns something. [name] as in [create].
  static Future<String> askToJoin(
    String directory, {
    required String link,
    required String name,
    required String password,
    required String device,
    rust.Storage storage = rust.Storage.encrypted,
  }) async {
    await rust.setStorage(dir: directory, storage: storage);
    return rust.askToJoin(dir: directory, link: link, name: name, password: password, device: device);
  }

  /// The code of a request that is still waiting.
  static Future<String?> waitingCode(String directory) => rust.waitingCode(dir: directory);

  /// Null as long as nobody let this device in.
  static Future<Tenant?> enter(String directory, {required String password}) async {
    final core = await rust.enter(dir: directory, password: password);
    return core == null ? null : Tenant._(core);
  }

  String get id => _core.tenantId();

  /// What people call the tenant. Only members can read it.
  Future<String> label() => _core.label();
  Database operator [](String database) => Database(_core, database);

  /// When the app goes to the background: the next start is quicker.
  Future<void> pause() => _core.pause();

  /// Lets go of the files. Nothing of this tenant can be used afterwards.
  void close() => _core.dispose();

  // ---- the server

  String? get server => _core.server();
  bool get isAdmin => _core.isAdmin();

  /// Only on this device, and nobody else learns of it. The data stays as it is: the password protects the keys to it.
  /// If the app is ended meanwhile, either the old or the new one is right.
  Future<void> changePassword({required String from, required String to}) => _core.changePassword(old: from, new_: to);

  /// Puts the tenant on a server. [user] is the identity file of somebody who may create tenants
  /// there.
  Future<void> publish(String url, {String? user, String? password}) => _core.publish(url: url, user: user, password: password);

  /// With the server: the databases that are here, and [databases]. [onProgress] is told after each
  /// batch how far it is.
  Future<rust.SyncResult> sync([List<String> databases = const [], void Function(rust.SyncProgress)? onProgress]) =>
      _sync(null, databases, onProgress);

  Future<rust.SyncResult> _sync(rust.Device? device, List<String> databases, void Function(rust.SyncProgress)? onProgress) async {
    await for (final event in _core.syncNow(device: device?.id, dbs: databases)) {
      if (event.progress case final progress?) onProgress?.call(progress);
      if (event.done case final result?) return result;
    }
    throw StateError('the sync broke off');
  }

  /// Ends the [sync] that is running soon. The next one goes on from there.
  void cancelSync() => _core.cancelSync();

  /// Something is new on the server, or the connection is back: time for [sync].
  Stream<void> get serverChanges => follow(_core, (name) => _core.followServer(name: name));

  // ---- drafts

  /// See [Draft].
  Future<Draft> createDraft([String? label]) async {
    final id = await _core.createDraft(label: label);
    return (await drafts()).firstWhere((d) => d.id == id);
  }

  /// The oldest first. They are still there after the app was closed.
  Future<List<Draft>> drafts() => draftsOf(_core);

  // ---- directly between devices

  /// From now on other devices of the tenant can sync with this one, without the server. They learn
  /// about it by the next [sync]. [label] is what people call this device. An app for iOS names
  /// `_mindoodb._udp` below `NSBonjourServices` in its Info.plist, and says why in
  /// `NSLocalNetworkUsageDescription`.
  Future<void> startDirect({required String label, rust.Reach reach = rust.Reach.everywhere}) =>
      _core.startDirect(reach: reach, label: label);
  Future<void> stopDirect() => _core.stopDirect();
  bool get isDirect => _core.isDirect();

  /// The others that can be reached, as far as this device knows by its last sync.
  Future<List<rust.Device>> devices() => _core.devices();

  /// As [sync], but with one of the [devices].
  Future<rust.SyncResult> syncWith(
    rust.Device device, [
    List<String> databases = const [],
    void Function(rust.SyncProgress)? onProgress,
  ]) => _sync(device, databases, onProgress);

  // ---- people and devices

  /// A link with which people can ask to join. [label] is a note for administrators.
  Future<String> invite({String? label, int days = 7}) => _core.invite(label: label, days: days);
  Future<List<rust.JoinRequest>> joinRequests() => _core.joinRequests();
  Future<void> decideRequest(rust.JoinRequest request, {required bool accept}) =>
      _core.decideJoinRequest(id: request.id, accept: accept);

  /// Whether this device has the keys of its person. A second device gets them from the first.
  Future<bool> isApproved() => _core.isApproved();

  /// For comparing before another device approves this one.
  String get deviceCode => _core.deviceCode();
  Future<List<rust.OwnDevice>> waitingDevices() => _core.waitingDevices();
  Future<void> decideDevice(rust.OwnDevice device, {required bool approve}) => _core.decideDevice(id: device.id, approve: approve);
}
