import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show PanicException;

import 'guests.dart';
import 'rust/api.dart';

/// What a program can react to. The text of an exception is for people and says more. There may be more of them later.
enum ErrorKind {
  /// It opens nothing: neither the tenant on this device, nor the key of an administrator, nor a sheet for recovery.
  wrongPassword,

  /// No server is set, or none was named.
  noServer,

  /// The server or the other device cannot be reached, or the connection broke. Trying again later may help.
  network,

  /// The server was reached, but failed or gave an answer that was not expected.
  server,

  /// The server wants to be left alone for a while, see [MindooExceptionKind.retryAfter].
  rateLimited,

  /// The rules of the tenant do not allow it.
  accessDenied,

  /// The server does not let this device in: it does not know it, or not any more. Best treated like [revoked].
  notMember,

  /// An administrator took the access away, and this device knows it from the directory.
  revoked,

  /// An administrator had the tenant deleted from this device, and that is done.
  wiped,

  /// Deleting would lose changes that are only on this device.
  onlyHere,

  /// There is no such document, or nothing in it counts.
  notFound,

  /// The document was deleted.
  deleted,

  /// Something it needs has not been synced to this device yet.
  notHereYet,

  /// Too large for this device or for the server.
  tooLarge,

  /// A newer version of the program wrote the data.
  updateNeeded,

  /// A file is damaged, or encrypted with another key.
  damaged,

  /// A file of this device cannot be read or written, for example because the disk is full.
  storage,

  /// An invitation or a guest's link is not good any more, or the PIN is wrong, see [MindooException.attemptsLeft].
  linkRefused,

  /// Coming back after the loss of all devices does not work like this.
  recoveryRefused,

  /// The call is wrong, for example a query or a formula. It is for whoever writes the program.
  invalid,

  /// A mistake in MindooDB.
  bug,

  /// Anything else.
  other;

  /// What kind of failure this is, whatever was thrown: [other] for what does not come from MindooDB.
  ///
  /// ```dart
  /// try {
  ///   await team.sync();
  /// } catch (e) {
  ///   if (ErrorKind.of(e) != ErrorKind.network) rethrow;
  /// }
  /// ```
  static ErrorKind of(Object e) => switch (e) {
    MindooException() => e.kind,
    GuestRefused() => linkRefused,
    PanicException() => bug,
    _ => other,
  };
}

extension MindooExceptionKind on MindooException {
  ErrorKind get kind => ErrorKind.values.asNameMap()[kindName] ?? ErrorKind.other;

  /// With [ErrorKind.rateLimited]: how long the server wants to be left alone, if it said so.
  Duration? get retryAfter => wait == null ? null : Duration(microseconds: (wait! * 1e6).round());
}
