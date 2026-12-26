import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mindoodb/mindoodb.dart';

enum Stage { loading, setup, waiting, notes }

/// The notes on screen follow the database: whoever changes it, the query runs again.
class NoteStore extends ChangeNotifier {
  NoteStore(this.directory, this.password);
  final String directory, password;
  static const _db = 'notes';

  Stage stage = Stage.loading;
  List<Doc> notes = [];
  List<OwnDevice> devices = [];
  String status = '', search = '', author = '', code = '';

  /// The code to compare, as long as another device of this person has to approve this one.
  String? unapproved;
  String? problem;
  bool syncing = false;
  bool get hasServer => _tenant?.server != null;

  Tenant? _tenant;
  StreamSubscription<List<Doc>>? _list;

  Future<void> start() => _run(() async {
    if (Tenant.exists(directory)) return _show(await Tenant.open(directory, password: password));
    code = await Tenant.waitingCode(directory) ?? '';
    stage = code.isEmpty ? Stage.setup : Stage.waiting;
  });
  Future<void> create(String name) => _run(() async {
    author = name.split('/').first;
    _show(await Tenant.create(directory, label: 'Notes', name: name, password: password));
  });
  Future<void> join(String link, String name) => _run(() async {
    author = name.split('/').first;
    code = await Tenant.askToJoin(directory, link: link, name: name, password: password, device: defaultTargetPlatform.name);
    stage = Stage.waiting;
  });
  Future<void> enter() => _run(() async {
    final tenant = await Tenant.enter(directory, password: password);
    if (tenant != null && _tenant == null) _show(tenant);
  });
  void _show(Tenant tenant) {
    _tenant = tenant;
    stage = Stage.notes;
    find('');
    _checkDevices();
    // So that it also works in a network without internet.
    if (hasServer) _run(() => tenant.startDirect(label: defaultTargetPlatform.name, reach: Reach.network));
  }

  void find(String text) {
    search = text;
    _list?.cancel();
    _list = _tenant![_db]
        .observe(
          where: text.isEmpty ? null : field('title').contains(text),
          sortBy: const [Sort.ascending('done'), Sort.ascending('title')],
        )
        .listen((rows) {
          notes = rows;
          notifyListeners();
        }, onError: _report);
  }

  Future<void> add(String title) => _run(() => _tenant![_db].create({'title': title, 'done': false, 'author': author}));
  Future<void> toggle(Doc note) => _run(() => _tenant![_db].update(note.id, {'done': note.fields['done'] != true}));
  Future<void> delete(Doc note) => _run(() => _tenant![_db].delete(note.id));
  Future<void> _checkDevices() => _run(() async {
    unapproved = await _tenant!.isApproved() ? null : _tenant!.deviceCode;
    devices = await _tenant!.waitingDevices();
  });
  Future<void> decide(OwnDevice device, {required bool approve}) async {
    await _run(() => _tenant!.decideDevice(device, approve: approve));
    await _checkDevices();
  }

  Future<void> pause() async => _tenant?.pause();

  Future<void> sync() async {
    if (syncing || !hasServer) return;
    syncing = true;
    notifyListeners();
    try {
      final r = await _tenant!.sync([_db], (p) {
        status = '${p.isSending ? 'Sending' : 'Receiving'}, ${(p.fraction * 100).toInt()} %';
        notifyListeners();
      });
      status = r.received + r.sent > 0 ? 'Received ${r.received}, sent ${r.sent}' : '';
      // New keys may show notes that were there already.
      if (unapproved != null) find(search);
      await _checkDevices();
    } catch (e) {
      debugPrint('$e');
      await _syncNearby();
    }
    syncing = false;
    notifyListeners();
  }

  /// Without the server everything goes on, also with others who are here.
  Future<void> _syncNearby() async {
    status = 'Not synced';
    for (final device in (await _tenant!.devices()).where((d) => d.isNearby)) {
      try {
        await _tenant!.syncWith(device, [_db]);
        status = 'Synced with ${device.label}';
      } catch (e) {
        debugPrint('$e');
      }
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      _report(e);
    }
    notifyListeners();
  }

  void _report(Object e) {
    if (stage == Stage.loading) stage = Stage.setup;
    problem = '$e';
    notifyListeners();
  }

  @override
  void dispose() {
    _list?.cancel();
    _tenant?.close();
    super.dispose();
  }
}
