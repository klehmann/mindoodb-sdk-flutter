import 'dart:async';

import 'administration.dart';
import 'rust/api.dart' as rust;
import 'database.dart' show Json;
import 'tenant.dart' show follow;

/// What a device can do as administrator.
enum AdminAccess {
  /// The person is no administrator.
  none,

  /// Everything: only this device has the key.
  whole,

  /// Another device of the person, or the sheet, has to open the key.
  locked,

  /// Another device was asked and has not answered yet.
  asked,

  /// The person said no there.
  refused,

  /// Everything, for a few minutes.
  open,
}

class AdminKeyState {
  AdminKeyState._(Json r)
    : access = AdminAccess.values.byName(r['access'] as String),
      openUntil = r['until'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['until'] as int),
      isFounder = r['isFounder'] as bool,
      devices = List.unmodifiable(r['devices'] as List);
  final AdminAccess access;

  /// It is the key of whoever founded the tenant, which can make others administrators, and not one of this device alone.
  final bool isFounder;

  /// If it is open.
  final DateTime? openUntil;

  /// The labels of the devices with a part.
  final List<String> devices;
}

class AdminKeySheet {
  AdminKeySheet._(Json r) : code = r['code'] as String, devices = List.unmodifiable(r['devices'] as List);

  /// To print, best as a QR code: nobody can show it again.
  final String code;

  /// The labels of the devices with a part.
  final List<String> devices;
}

/// Another device of the person wants to act as administrator.
class AdminKeyRequest {
  AdminKeyRequest._(Json r) : id = r['id'] as String, device = r['device'] as String, reason = r['reason'] as String;
  final String id;

  /// The label of that device.
  final String device;

  /// What for, as that device says.
  final String reason;
}

/// The key that makes a person administrator. At first it is whole on the device that founded the tenant, and is lost
/// with it. Once it is shared, each device of the person has a part, and any two open it together, or one with the sheet.
///
/// ```dart
/// final sheet = await phone.adminKey.share(); // after a second device was added: print sheet.code
///
/// await tablet.adminKey.ask('Let Ben in'); // later, to be administrator for five minutes
/// await phone.sync();
/// for (final request in await phone.adminKey.requests()) {
///   await phone.adminKey.answer(request, allow: true); // only if the person agrees
/// }
/// await tablet.sync(); // now adminKey.state() is open there
/// ```
class AdminKey {
  /// Use `Tenant.adminKey`.
  const AdminKey(this._core);
  final rust.Mindoo _core;

  Future<AdminKeyState> state() async => AdminKeyState._(await manage(_core, 'adminKey') as Json);

  /// Gives each device of the person a part, and returns a sheet to print: with it, one device alone can open the key,
  /// also a new one after all others were lost. Nobody can show it again. It needs the server, a second device, and the
  /// whole or an open key. Do it again after a device was lost, once that one is removed, and destroy the earlier sheet:
  /// the key stays the same, so a lost device and that sheet still open it. A device that is added while the key is open gets a part too.
  ///
  /// Without `devices`, all of the person's devices get a part. That fails if a device that has been removed had added some
  /// of them, since a thief may have done it: look at `addedBy` of your own `devices` in `members`, remove those you do not
  /// know, and pass the others.
  Future<AdminKeySheet> share({List<MemberDevice>? devices}) async =>
      AdminKeySheet._(await manage(_core, 'shareAdminKey', {'devices': devices?.map((d) => d.id).toList()}) as Json);

  /// Asks the other devices of the person to open the key here. They show the [reason]. After a `sync` there and one
  /// here, [state] has the answer. Nobody answers after ten minutes.
  Future<void> ask(String reason) => manage(_core, 'askForAdminKey', {'reason': reason});

  /// The same, and waits for the answer, for at most [timeout]: after ten minutes nobody can answer any more. No `sync` is
  /// needed here. `access` is `open` if the person agreed, `refused` if not, and `asked` if nobody has answered. The other
  /// device has to learn of it, see [requests].
  Future<AdminKeyState> askAndWait(String reason, {Duration timeout = const Duration(minutes: 10)}) async {
    final end = DateTime.now().add(timeout);
    await manage(_core, 'askForAdminKey', {'reason': reason, 'waits': true});
    var isNew = Completer<void>();
    // Without a server the answer comes directly from the other device.
    final news = follow(_core, (name) => _core.followServer(name: name)).listen((_) {
      if (!isNew.isCompleted) isNew.complete();
    }, onError: (_) {});
    try {
      while (true) {
        isNew = Completer<void>();
        final state = AdminKeyState._(await manage(_core, 'adminAnswer') as Json);
        final left = end.difference(DateTime.now());
        if (state.access != AdminAccess.asked || left <= Duration.zero) return state;
        const check = Duration(seconds: 10);
        await isNew.future.timeout(left < check ? left : check, onTimeout: () {});
      }
    } finally {
      await news.cancel();
    }
  }

  /// Opens the key with the code of the sheet.
  Future<void> open(String code) => manage(_core, 'openAdminKey', {'code': code});

  /// Before the five minutes are over.
  Future<void> lock() => manage(_core, 'lockAdminKey');

  /// What the other devices of the person ask this one, after a `sync`.
  Future<List<AdminKeyRequest>> requests() async => [
    for (final r in await manage(_core, 'adminKeyRequests') as List) AdminKeyRequest._(r as Json),
  ];

  /// Let the person decide: whoever has the other device in hand is administrator then.
  Future<void> answer(AdminKeyRequest request, {required bool allow}) =>
      manage(_core, 'answerAdminKey', {'id': request.id, 'allow': allow});
}
