import 'dart:async';
import 'dart:convert';

import 'database.dart' show Json;
import 'rust/api.dart' as rust;
import 'tenant.dart' show nameOfStream;
import 'values.dart';

/// What [LiveChannel.messages] brings.
class LiveMessage {
  LiveMessage._(Json r)
    : from = r['from'] as String,
      kind = r['kind'] as String,
      data = r['data'],
      date = DateTime.fromMillisecondsSinceEpoch(r['at'] as int);

  /// The name of the person, whose device signed it.
  final String from;
  final String kind;

  /// What JSON can have.
  final dynamic data;

  /// By the clock of the sender.
  final DateTime date;
}

/// Messages to whoever uses a database right now, such as "is typing": see `Database.live`.
class LiveChannel {
  const LiveChannel(this._core, this._database, this._key);
  final rust.Mindoo _core;
  final String _database;
  final String? _key;

  /// Sends it to everyone who listens right now, also on other devices of the same person, but not to this app. [data] can
  /// have about 8000 bytes as JSON, and a device can send 40 messages in ten seconds. Fails without a connection.
  Future<void> send(String kind, [Object? data]) =>
      _core.documents(db: _database, request: encodeValues({'do': 'sendLive', 'kind': kind, 'data': data, 'key': _key}));

  /// Every message, as long as somebody listens. It connects again by itself, but what was sent in between does not come any
  /// more.
  Stream<LiveMessage> get messages {
    late final StreamController<LiveMessage> out;
    StreamSubscription<String>? messages;
    final name = nameOfStream();
    out = StreamController<LiveMessage>(
      onListen: () => messages = _core
          .followLive(name: name, db: _database, key: _key)
          .listen((m) => out.add(LiveMessage._(jsonDecode(m) as Json)), onError: out.addError),
      onCancel: () {
        _core.unfollow(name: name);
        return messages?.cancel();
      },
    );
    return out.stream;
  }
}
