import 'dart:async';
import 'dart:convert';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show ExternalLibrary;

import 'admin_key.dart';
import 'administration.dart';
import 'recovery.dart';
import 'guests.dart';
import 'keys.dart';
import 'provisioning.dart';
import 'database.dart';
import 'draft.dart';
import 'library.dart';
import 'rust/api.dart' as rust;
import 'rust/frb_generated.dart';

int _names = 0;

/// A new one for each.
String nameOfStream() => '${_names++}';

/// Changes that [start] tells about, as long as somebody listens. With [andNow] also one at the
/// beginning, after which none is missed.
Stream<void> follow(rust.Mindoo core, Stream<bool> Function(String name) start, {bool andNow = false}) {
  late final StreamController<void> out;
  StreamSubscription<bool>? changes;
  final name = nameOfStream();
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

  /// Deletes a tenant from this device without its password, such as when nobody knows it any more. What was not
  /// synced is lost. No object of it may be in use.
  static Future<void> delete(String directory) => rust.deleteAt(dir: directory);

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

  /// Asks to be let into a tenant without a link. Returns a text without secrets for a device that can let this one
  /// in, to show as QR code or to send: one of the same person (`addOwnDevice` there), or an administrator's
  /// (`readRequest` there). Then `enter` with the address of the server.
  static Future<String> requestToJoin(
    String directory, {
    required String name,
    required String password,
    required String device,
    rust.Storage storage = rust.Storage.encrypted,
  }) async {
    await rust.setStorage(dir: directory, storage: storage);
    return rust.requestToJoin(dir: directory, name: name, password: password, device: device);
  }

  /// What [requestToJoin] returned, as long as it is waiting.
  static Future<String?> waitingRequest(String directory) => rust.waitingRequest(dir: directory);

  /// The code of a request that is still waiting.
  static Future<String?> waitingCode(String directory) => rust.waitingCode(dir: directory);

  /// So many seconds the server wants to be left alone, if this device, or others with the same address on the
  /// internet, asked it too often. Until then [enter] returns null whether somebody let it in or not.
  static int? secondsToWait(String directory) => rust.secondsToWait(dir: directory);

  /// Null as long as nobody let this device in. Asking every 15 seconds is enough, servers limit it. After
  /// `requestToJoin` it needs the address of the `server` once, or what an administrator with another program
  /// answered, `mdb://join-response/…`.
  static Future<Tenant?> enter(String directory, {required String password, String? server}) async {
    final core = await rust.enter(dir: directory, password: password, server: server);
    return core == null ? null : Tenant._(core);
  }

  /// Makes this device one of somebody who has lost all of theirs, with the [help] of two contacts, see [Recovery.help],
  /// or with one sheet and its password. [password] is a new one for this device. Null if the server wants to be left
  /// alone: then call this again later. Contacts are renewed: what the two gave is worthless afterwards.
  static Future<Tenant?> recover(
    String directory, {
    required String password,
    required String device,
    required List<Help> help,
    String? server,
    rust.Storage storage = rust.Storage.encrypted,
  }) async {
    await rust.setStorage(dir: directory, storage: storage);
    final core = await rust.recover(dir: directory, password: password, device: device, help: jsonEncode(help), server: server);
    return core == null ? null : Tenant._(core);
  }

  String get id => _core.tenantId();

  /// What people call the tenant. Only members can read it.
  Future<String> label() => _core.label();
  Database database(String name) => Database(_core, name);

  /// `team['notes']` is short for `team.database('notes')`.
  Database operator [](String name) => database(name);

  /// When the app goes to the background: the next start is quicker.
  Future<void> pause() => _core.pause();

  /// Lets go of the files. Nothing of this tenant can be used afterwards.
  void close() => _core.dispose();

  // ---- the server

  String? get server => _core.server();

  /// Also while the key is locked, see [adminKey].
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
    throw const rust.MindooException(message: 'the sync broke off', kindName: 'other', isLocked: false);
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

  /// A link with which people can ask to join. `label` is a note for administrators. With a `person`, such as `Ben
  /// Miller/Acme`, it is only for them and needs no code: whoever has the link is taken for them.
  Future<String> invite({String? label, int days = 7, String? person}) => _core.invite(label: label, days: days, person: person);

  /// What `requestToJoin` returned on another device. Compare the `code`, then decide.
  Future<rust.JoinRequest> readRequest(String text) => _core.readRequest(text: text);
  Future<List<rust.JoinRequest>> joinRequests() => _core.joinRequests();
  Future<void> decideRequest(rust.JoinRequest request, {required bool accept}) =>
      _core.decideJoinRequest(id: request.id, accept: accept);

  /// The databases of the tenant that this device has something of, each with how many changes are not on the server yet.
  /// There may be more on the server.
  Future<List<rust.LocalDatabase>> databases() => _core.databases();

  /// Deletes a database from this device, with its files and what drafts changed in it. It stays on the server and with
  /// others, and comes back when `sync` gets its name. Fails if there are changes that are not on the server, unless
  /// `unsentToo`: they are lost then.
  Future<void> deleteDatabase(String name, {bool unsentToo = false}) => _core.deleteDatabase(db: name, unsentToo: unsentToo);

  /// Deletes all of the tenant from this device, also the keys. The server and others keep what they have, but this
  /// device has to join again. Fails if there are changes that are not on the server, or if this device founded the
  /// tenant and so has the only keys of its administrator, unless `anyway`. Then nothing can be done with this object.
  Future<void> deleteFromDevice({bool anyway = false}) => _core.deleteTenant(anyway: anyway);

  /// Whether this device may add others of the same person. Administrators can take that right.
  Future<bool> canAddDevices() => _core.canAddDevices();

  /// Lets another device of the same person in, without an administrator, and gives it the keys. `request` is what
  /// `requestToJoin` returned there. Whoever has that device can read all that this person can, so take the request
  /// from its screen, or compare the code of `readRequest` first.
  Future<void> addOwnDevice(String request) => _core.addOwnDevice(request: request);

  /// Those that were added with `addOwnDevice`.
  Future<List<rust.OwnDevice>> ownDevices() => _core.ownDevices();

  /// From the next `sync` on it gets nothing any more. If it was stolen, an administrator has to remove it: it can
  /// add devices itself.
  Future<void> removeOwnDevice(rust.OwnDevice device) => _core.removeOwnDevice(id: device.id);

  /// Whether this device has the keys of its person. If an administrator let it in, another one has to approve it.
  Future<bool> isApproved() => _core.isApproved();

  /// Members, groups and rights.
  Administration get administration => Administration(_core);
  AdminKey get adminKey => AdminKey(_core);
  Recovery get recovery => Recovery(_core);

  /// Keys for some people of the tenant.
  Keys get keys => Keys(_core);

  /// Links for people who are not in the tenant.
  Guests get guests => Guests(_core);

  /// Apps, databases and services that administrators set up for others.
  Provisioning get provisioning => Provisioning(_core);

  /// For comparing before another device approves this one.
  String get deviceCode => _core.deviceCode();
  Future<List<rust.OwnDevice>> waitingDevices() => _core.waitingDevices();
  Future<void> decideDevice(rust.OwnDevice device, {required bool approve}) => _core.decideDevice(id: device.id, approve: approve);
}
