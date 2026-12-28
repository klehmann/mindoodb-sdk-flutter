import 'administration.dart';
import 'rust/api.dart' as rust;
import 'database.dart' show Json;

class RecoveryContacts {
  RecoveryContacts._(Json r)
    : names = List.unmodifiable(r['names'] as List),
      date = DateTime.fromMillisecondsSinceEpoch(r['since'] as int),
      isActive = r['isActive'] as bool;
  final List<String> names;

  /// When they were named.
  final DateTime date;

  /// False if an administrator has withdrawn it: then name them again.
  final bool isActive;
}

/// What somebody hands to a person who has lost their devices, or a sheet with its password.
class Help {
  const Help({required this.text, required this.password});

  /// To send or to show as a QR code.
  final String text;

  /// To say in another way, such as on the phone.
  final String password;
  Json toJson() => {'text': text, 'password': password};
}

/// What would be left after this device was lost.
class RecoveryProtection {
  RecoveryProtection._(Json r)
    : devices = r['devices'] as int,
      hasContacts = r['hasContacts'] as bool,
      hasSheet = r['hasSheet'] as bool,
      isProtected = r['isProtected'] as bool;

  /// Of the person, with this one.
  final int devices;

  /// Two of them can still help.
  final bool hasContacts;
  final bool hasSheet;

  /// By any of them. Otherwise nobody can bring the person back.
  final bool isProtected;
}

/// Ways back for a person who has lost all devices. Without one, nobody can bring them back, not even an administrator:
/// what they had is encrypted with keys that only their devices have. See `Tenant.recover`.
///
/// ```dart
/// await anna.recovery.setContacts(['Ben Miller/Acme', 'Cleo Jones/Acme', 'Dora Lee/Acme']);
///
/// // Anna has lost her phone and calls two of them.
/// final help = [await ben.recovery.help('Anna Smith/Acme'), await cleo.recovery.help('Anna Smith/Acme')];
/// final back = await Tenant.recover(directory, password: newPassword, device: 'New phone', help: help);
/// ```
class Recovery {
  /// Use `Tenant.recovery`.
  const Recovery(this._core);
  final rust.Mindoo _core;

  /// Any two of these people can bring the person back from now on, and could also act as them if they agreed to.
  /// Replaces an earlier choice. It needs the server.
  Future<void> setContacts(List<String> names) => manage(_core, 'setRecoveryContacts', {'members': names});
  Future<RecoveryContacts?> contacts() async => switch (await manage(_core, 'recoveryContacts')) {
    final Json r => RecoveryContacts._(r),
    _ => null,
  };
  Future<void> removeContacts() => manage(_core, 'removeRecoveryContacts');

  /// Who has named the person at this device.
  Future<List<String>> peopleToHelp() async => List.from(await manage(_core, 'peopleToHelp') as List);

  /// For somebody who has lost their devices: a text to send and a password to say in another way. Only after talking to
  /// them, since others may pretend to have lost a device.
  Future<Help> help(String name) async {
    final r = await manage(_core, 'helpToRecover', {'name': name}) as Json;
    return Help(text: r['text'] as String, password: r['password'] as String);
  }

  /// A text to print, best as a QR code, that brings the person back together with this password of at least 8
  /// characters. It can be used more than once. Earlier ones are worthless then. It needs the server.
  Future<String> createSheet({required String password}) async =>
      await manage(_core, 'createRecoverySheet', {'password': password}) as String;

  /// No sheet works any more.
  Future<void> removeSheets() => manage(_core, 'removeRecoverySheets');

  /// Whether the person could come back after losing this device.
  Future<RecoveryProtection> protection() async => RecoveryProtection._(await manage(_core, 'recoveryProtection') as Json);
}
