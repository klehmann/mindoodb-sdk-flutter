import 'dart:convert';
import 'dart:typed_data';

import 'administration.dart';
import 'database.dart' show Json;
import 'errors.dart';
import 'rust/api.dart' as rust;

/// What links for guests may do at most.
class GuestAccess {
  const GuestAccess({this.maxDays = 90, this.maxBytes = 25 * 1024 * 1024});
  final int maxDays;

  /// Of all files and documents of one link.
  final int maxBytes;
}

class CreatedGuestLink {
  CreatedGuestLink._(Json r) : id = r['id'] as String, link = r['link'] as String;
  final String id;

  /// Put it after the `#` of the address of a page of yours, which never gets to a server. Nobody can show it again.
  final String link;
}

/// A link that this person made.
class GuestLink {
  GuestLink._(Json r)
    : id = r['id'] as String,
      name = r['name'] as String,
      isUpload = r['isUpload'] as bool,
      database = r['database'] as String,
      until = DateTime.fromMillisecondsSinceEpoch(r['until'] as int),
      isRevoked = r['isRevoked'] as bool;
  final String id;
  final String name;
  final bool isUpload;

  /// Where the copy is, or where documents get to: their ids start with `memo_t` and the id of the link.
  final String database;
  final DateTime until;
  final bool isRevoked;
}

/// What the server knows about a link.
class GuestLinkUsage {
  GuestLinkUsage._(Json r)
    : signIns = r['signIns'] as int,
      documents = r['documents'] as int,
      bytes = r['bytes'] as int,
      isLocked = r['isLocked'] as bool;

  /// How often a guest came in.
  final int signIns;

  /// What was handed in.
  final int documents;
  final int bytes;

  /// After too many wrong PINs, until there is a new one.
  final bool isLocked;
}

/// What a link says before the PIN.
class GuestLinkInfo {
  GuestLinkInfo._(Json r) : name = r['name'] as String, isUpload = r['isUpload'] as bool, server = r['server'] as String;
  final String name;
  final bool isUpload;
  final String server;
}

class GuestFile {
  const GuestFile(this.fileName, this.data, {this.mimeType = 'application/octet-stream'});
  final String fileName;
  final String mimeType;
  final Uint8List data;
}

class GuestContent {
  GuestContent._(Json r)
    : fields = r['fields'] as Json,
      files = [
        for (final f in (r['files'] as List).cast<Json>())
          GuestFile(f['fileName'] as String, base64Decode(f['data'] as String), mimeType: f['mimeType'] as String),
      ];
  final Json fields;
  final List<GuestFile> files;
}

/// The PIN was wrong, or the link does not work any more.
class GuestRefused implements Exception {
  GuestRefused._(Json r) : message = r['message'] as String, isLocked = r['isLocked'] as bool, attemptsLeft = r['attemptsLeft'] as int?;
  final String message;
  final bool isLocked;
  final int? attemptsLeft;
  ErrorKind get kind => ErrorKind.linkRefused;
  @override
  String toString() => message;
}

/// Links for people who are not in the tenant: to read one document, or to hand some in. Everything stays encrypted on the
/// server, for the key is in the link.
///
/// ```dart
/// await team.guests.setAccess(const GuestAccess());            // once, by an administrator
/// final made = await team.guests.createReadLink('reports', id, name: 'Anna Smith', pin: '4711', days: 14, limit: 5);
///
/// // The guest, who needs no tenant, only `Tenant.load()`.
/// final content = await Guests.open(made.link, pin: '4711');
/// ```
class Guests {
  /// Use `Tenant.guests`.
  const Guests(this._core);
  final rust.Mindoo _core;

  /// Null: there are no links for guests. A tenant begins like that.
  Future<GuestAccess?> access() async => switch (await manage(_core, 'guestAccess')) {
    final Json r => GuestAccess(maxDays: r['maxDays'] as int, maxBytes: r['maxBytes'] as int),
    _ => null,
  };

  /// Whether members of the tenant can make links for guests, and with which limits. Null ends all links that there are. For
  /// administrators.
  Future<void> setAccess(GuestAccess? access) => manage(_core, 'setGuestAccess', {
    'access': access == null ? null : {'maxDays': access.maxDays, 'maxBytes': access.maxBytes},
  });

  /// To read one document as it is now, with its files. Later changes do not get into the copy. This syncs, so the guest can
  /// use the link at once. [name] is what the guest sees before the PIN, such as who sent the link. The [pin] has at least 4
  /// characters: send it another way than the link. [limit]: how often a guest can open it.
  Future<CreatedGuestLink> createReadLink(
    String database,
    String id, {
    required String name,
    required String pin,
    required int days,
    int limit = 1,
  }) => _create({'kind': 'read', 'database': database, 'id': id}, name, pin, days, limit);

  /// To hand in documents with files, [limit] of them, which get into this database. Its name starts with `gfolders_`. Besides
  /// the person at this device, [readers] can read them.
  Future<CreatedGuestLink> createUploadLink(
    String database, {
    List<String> readers = const [],
    required String name,
    required String pin,
    required int days,
    int limit = 1,
  }) => _create({'kind': 'upload', 'database': database, 'readers': readers}, name, pin, days, limit);
  Future<CreatedGuestLink> _create(Json about, String name, String pin, int days, int limit) async => CreatedGuestLink._(
    await manage(_core, 'createGuestLink', {
          'new': {'about': about, 'name': name, 'pin': pin, 'days': days, 'limit': limit},
        })
        as Json,
  );

  /// Those that this person made, the latest first.
  Future<List<GuestLink>> links() async => [for (final r in await manage(_core, 'guestLinks') as List) GuestLink._(r as Json)];

  /// Asks the server. Null if it does not know the link.
  Future<GuestLinkUsage?> usage(GuestLink link) async => switch (await manage(_core, 'guestLinkUse', {'id': link.id})) {
    final Json r => GuestLinkUsage._(r),
    _ => null,
  };

  /// The link does not work any more, also for somebody who has it open. What was handed in stays. This syncs.
  Future<void> revoke(GuestLink link) => manage(_core, 'revokeGuestLink', {'id': link.id});

  /// Also opens a link again that is locked after wrong ones. This syncs.
  Future<void> setPin(GuestLink link, String pin) => manage(_core, 'setGuestLinkPin', {'id': link.id, 'pin': pin});

  // ---- for a guest

  /// What a link says before the PIN. [link] is what [createReadLink] returned, or a whole address with it after the `#`.
  static Future<GuestLinkInfo> read(String link) async => GuestLinkInfo._(await _ask('read', {'link': link}) as Json);

  /// The document with its files. Each time counts. Throws [GuestRefused] if the PIN is wrong.
  static Future<GuestContent> open(String link, {required String pin}) async =>
      GuestContent._(await _ask('open', {'link': link, 'pin': pin}) as Json);

  /// Hands in a document, which only the readers of the link can open, and returns its id. It has [type] in the field of this
  /// name, and in `delivery` which link it came by.
  static Future<String> send(
    String link, {
    required String pin,
    required String type,
    required Json fields,
    List<GuestFile> files = const [],
  }) async =>
      await _ask('send', {
            'link': link,
            'pin': pin,
            'kind': type,
            'fields': fields,
            'files': [
              for (final f in files) {'fileName': f.fileName, 'mimeType': f.mimeType, 'data': base64Encode(f.data)},
            ],
          })
          as String;
  static Future<Object?> _ask(String what, Json more) async {
    final answer = jsonDecode(await rust.guest(request: jsonEncode({'do': what, ...more})));
    if (answer case {'refused': final Json r} when answer.length == 1) throw GuestRefused._(r);
    return answer;
  }
}
