import 'dart:convert';
import 'dart:typed_data';

import 'administration.dart';
import 'history.dart';
import 'live.dart';
import 'query.dart';
import 'rust/api.dart' as rust;
import 'tenant.dart';
import 'values.dart';

part 'navigator.dart';

typedef Json = Map<String, dynamic>;

/// A document in the result of a query.
class Doc {
  Doc._(Json r)
    : id = r['docId'] as String,
      fields = r['fields'] as Json,
      nearness = (r['nearness'] as num?)?.toDouble(),
      distance = (r['distance'] as num?)?.toDouble(),
      includes = r['includes'] as Json?,
      related = r['related'] as Json?;
  final String id;
  final Json fields;

  /// For [Near]: 1 has the same direction, 0 has nothing to do with it.
  final double? nearness;

  /// For [Geo.around]: meters to the point.
  final double? distance;

  /// The documents of `include`, by the names there: a row, `null` or a list of rows, each with `docId` and `fields`.
  final Json? includes;

  /// The numbers of `related`, by the names there.
  final Json? related;
  dynamic operator [](String field) => fields[field];
}

/// Somebody who can read a document that not everybody can read.
class Reader {
  Reader._(Json r) : id = r['id'] as String, label = r['label'] as String?, isDevice = r['isDevice'] as bool;

  /// The name of a person, such as `cn=Anna Smith/o=Acme`, or the key of a device.
  final String id;
  final String? label;
  final bool isDevice;
}

/// Two people set the same field without knowing of each other.
class Conflict {
  Conflict._(Json r)
    : field = r['field'] as String,
      date = DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
      values = r['values'] as List;

  /// Such as `rows[0].name`
  final String field;
  final DateTime date;

  /// The one that the document shows comes first.
  final List<Object?> values;
}

/// A file whose words only the app can read; see [Database.readFiles].
class UnreadFile {
  UnreadFile._(Json r)
    : docId = r['docId'] as String,
      id = r['attachmentId'] as String,
      fileName = r['fileName'] as String,
      mimeType = r['mimeType'] as String,
      size = r['size'] as int;
  final String docId, id, fileName, mimeType;
  final int size;
}

class Hit {
  Hit._(Json r) : id = r['docId'] as String, score = (r['score'] as num).toDouble();
  final String id;
  final double score;
}

/// A document that changed; see [Database.changedDocuments].
class ChangedDocument {
  ChangedDocument._(Json r)
    : id = r['docId'] as String,
      deleted = r['deleted'] as bool,
      date = DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
      fields = r['fields'] as Json?;
  final String id;
  final bool deleted;
  final DateTime date;

  /// Null if it was deleted, or if its key is not here.
  final Json? fields;
}

/// [next] is for `since` in the next call; with [more] there are more right now.
typedef ChangedDocuments = ({List<ChangedDocument> docs, String next, bool more});

/// What [Database.changeAll] did, by id. [skipped] are those that are missing, deleted, or encrypted with a key that is not here.
typedef BulkChange = ({List<String> changed, List<String> skipped});

/// A file of a document.
class Attachment {
  Attachment._(Json r)
    : id = r['attachmentId'] as String,
      fileName = r['fileName'] as String,
      mimeType = r['mimeType'] as String,
      size = r['size'] as int;
  final String id, fileName, mimeType;
  final int size;
}

/// A change of a document.
class Change {
  Change._(Json r)
    : id = r['id'] as String,
      kind = r['kind'] as String,
      date = DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
      by = r['by'] as String,
      deleted = r['deleted'] as bool,
      agent = agentOf(r['attribution']);
  final String id, kind;
  final DateTime date;

  /// Who wrote it for them, see [Database.asAgent].
  final Agent? agent;

  /// Empty if the device is not known here.
  final String by;
  final bool deleted;
}

/// [next] is where the next page starts.
typedef History = ({List<Change> changes, int? next});

/// Which rows of a view.
class ViewPage {
  const ViewPage({
    this.toggled = const {},
    this.allOpen = false,
    this.openLevels = 0,
    this.category,
    this.key,
    this.from,
    this.to,
    this.startsWith,
    this.ids,
    this.after,
    this.count = 50,
  });

  /// The [ViewRow.entry] of the categories somebody opened, or with [allOpen] those they closed.
  final Set<EntryId> toggled;
  final bool allOpen;

  /// Also open are the categories of so many levels.
  final int openLevels;

  /// Only what is below this category, such as `Spain\\Madrid`. No rows if there is none.
  final String? category;

  /// Of what is directly below [category], or at the top, only those with this value: that of a category,
  /// or of a document in the first sorted column. Texts compare without case and accents, dates are texts
  /// such as `2026-01-31T00:00:00.000Z`.
  final Object? key;

  /// The same with all values from [from] to [to].
  final Object? from, to;

  /// The same with all that start so.
  final String? startsWith;

  /// Only these documents and the categories they are in, whose totals stay those of all.
  final List<String>? ids;

  /// `next` of the page before.
  final String? after;
  final int count;

  Json _json() => {
    'toggled': [for (final e in toggled) {'origin': e.origin, 'id': e.id}],
    'allOpen': allOpen,
    'openLevels': openLevels,
    'category': category,
    'key': key,
    'from': from,
    'to': to,
    'startsWith': startsWith,
    'ids': ids,
    'after': after,
    'count': count,
  };
}

typedef EntryId = ({String origin, String id});

class ViewRow {
  ViewRow._(Json r)
    : entry = (origin: r['origin'] as String, id: r['id'] as String),
      isCategory = r['isCategory'] as bool,
      isOpen = r['isOpen'] as bool,
      level = r['level'] as int,
      place = r['place'] as String,
      value = r['value'],
      values = r['values'] as Json,
      totals = {for (final t in (r['totals'] as Json? ?? {}).entries) t.key: (t.value as num).toDouble()},
      children = r['children'] as int,
      descendants = r['descendants'] as int,
      siblings = r['siblings'] as int,
      path = r['path'] as List<Object?>,
      isSelected = r['isSelected'] as bool?,
      cursor = r['cursor'] as String?;

  /// For [ViewPage.toggled].
  final EntryId entry;

  /// The database of a document, unless the design has another name for it.
  String get origin => entry.origin;

  /// Of the document, or of the category.
  String get id => entry.id;
  final bool isCategory, isOpen;
  final int level;

  /// Such as `2.1.4`
  final String place;

  /// Of a category.
  final Object? value;
  final Json values;
  final Map<String, double> totals;
  final int children, descendants;

  /// How many rows are on its level, with itself.
  final int siblings;

  /// The values of the categories around it, and its own.
  final List<Object?> path;

  /// From a [ViewNavigator].
  final bool? isSelected;

  /// From a [MergedList], for [MergedList.goToCursor].
  final String? cursor;
}

typedef ViewRows = ({List<ViewRow> rows, String? next});

/// A file that is open. It stays as it is now, whatever happens to its document.
class ReadableFile {
  ReadableFile._(this._core);
  final rust.FileReader _core;
  late final int size = _core.size();

  /// At most [count] bytes from [start] on: fewer at the end of the file, none behind it.
  Future<Uint8List> read(int start, int count) => _core.read(start: start, length: count);

  /// The rest of the file from [start] on, read as fast as somebody takes the pieces.
  Stream<Uint8List> pieces([int start = 0]) async* {
    for (var at = start; at < size;) {
      final piece = await read(at, 256 * 1024);
      at += piece.length;
      yield piece;
    }
  }

  void close() => _core.dispose();
}

/// One database of a tenant.
class Database {
  Database(this._core, this.name);
  final rust.Mindoo _core;
  final String name;

  static List<T> _list<T>(Object? list, T Function(Json) of) => [for (final r in list as List) of(r as Json)];
  static Json? _object(String? json) => json == null ? null : jsonDecode(json) as Json;

  /// Messages to whoever uses this database right now, such as "is typing" or who looks at what. The server passes them on
  /// encrypted, and nobody keeps them: what has to last belongs in a document. With [key], one of `Tenant.keys`, only
  /// those get them who listen with the same one.
  ///
  /// ```dart
  /// final live = team['chat'].live();
  /// final listening = live.messages.listen((m) => print('${m.from} ${m.kind} ${m.data}'));
  /// await live.send('typing', {'room': 'lobby'});
  /// ```
  LiveChannel live({String? key}) => LiveChannel(_core, name, key);

  // ---- documents

  /// Returns the id of the new document. With [readers] only they and the person at this device can read it, not even
  /// the administrator. They are people of the tenant, by their names. Or with a [key], all who have that one: see
  /// `Tenant.keys`. With [idPrefix] the id starts with it and `_`: small letters and digits, a letter first, at most ten.
  /// For databases with several kinds of documents, see [query].
  Future<String> create(Json fields, {List<String>? readers, String? key, String? idPrefix}) async =>
      readers == null && key == null && idPrefix == null
      ? await _core.createDoc(db: name, fields: encodeValues(fields))
      : await _ask('create', {'fields': jsonDecode(encodeValues(fields)), 'readers': readers, 'key': key, 'idPrefix': idPrefix}) as String;

  /// Null if there is no such document.
  Future<Json?> document(String id) async => _object(await _core.doc(db: name, id: id));

  /// Sets these fields and leaves the others alone. `null` takes one away.
  Future<void> update(String id, Json fields) => _core.updateDoc(db: name, id: id, fields: encodeValues(fields));

  /// Several changes as one, all or nothing:
  ///
  /// ```dart
  /// await films.edit(id, (film) => film
  ///   ..set('title', 'The Sea')
  ///   ..add('likes')
  ///   ..append('tags', ['blue']));
  /// ```
  /// [since] is the text that was on the screen: what others wrote in the meantime stays.
  Future<void> edit(String id, void Function(Edits) change, {EditableText? since}) {
    final edits = Edits();
    change(edits);
    return _core.editDoc(db: name, id: id, steps: edits.encode(), since: since?.version);
  }

  /// A text to be edited. Null if there is no such document.
  Future<EditableText?> text(String id, Object field) async => switch (_object(await _core.text(db: name, id: id, field: jsonEncode(field)))) {
    final text? => EditableText.fromJson(text),
    null => null,
  };

  /// Changes in the format of `applyDocumentUpdate` of the TypeScript variant. [edit] is easier.
  Future<void> change(String id, Json update) => _core.changeDoc(db: name, id: id, update: jsonEncode(update));

  /// The same for many documents, by id, much faster than one by one. They are written in parts, in this order; of a part
  /// where one fails nothing is written.
  Future<BulkChange> changeAll(List<(String, Json)> updates) async {
    final all = jsonEncode([for (final (id, update) in updates) {'id': id, 'update': update}]);
    return _bulk(await _core.changeDocs(db: name, updates: all));
  }

  BulkChange _bulk(String result) {
    final done = jsonDecode(result) as Json;
    return (changed: (done['changed'] as List).cast<String>(), skipped: (done['skipped'] as List).cast<String>());
  }

  Future<void> delete(String id) => _core.deleteDoc(db: name, id: id);
  Future<void> undelete(String id) => _core.undeleteDoc(db: name, id: id);

  /// The same for many documents, written like in [changeAll]. Skipped are also those that are not deleted.
  Future<BulkChange> undeleteAll(List<String> ids) async => _bulk(await _core.undeleteDocs(db: name, ids: jsonEncode(ids)));

  /// Whether the person at this device may do it, without doing it: for a button that is missing otherwise.
  /// [AccessOperation.create] with the fields, others with the id of the document, [AccessOperation.change] also with the
  /// fields that change. Without them it is about any document, and rules with conditions are left out.
  Future<bool> can(AccessOperation what, {String? id, Json? fields}) async =>
      await manage(_core, 'can', {
            'operation': what.name,
            'database': name,
            'id': id,
            'fields': fields == null ? null : jsonDecode(encodeValues(fields)),
          })
          as bool;

  Future<Object?> _ask(String what, Json more) async =>
      jsonDecode(await _core.documents(db: name, request: jsonEncode({'do': what, ...more})));

  // ---- who may read

  /// Null if everybody can read it who can read the database.
  Future<List<Reader>?> readers(String id) async => switch (await _ask('readers', {'id': id})) {
    null => null,
    final all => _list(all, Reader._),
  };

  /// They can read all of it from now on, with its history and files. Only for documents that have readers.
  Future<void> addReaders(String id, List<String> names) => _ask('addReaders', {'id': id, 'readers': names});

  /// They keep what they have, but cannot read what is written from now on.
  Future<void> removeReaders(String id, List<String> names) => _ask('removeReaders', {'id': id, 'readers': names});

  // ---- copies

  /// Copies a document into this or another database, also one of another tenant that is open. Returns the id of the
  /// copy. [keepId]: if it is there already, both are merged. [history]: with all changes, and not only as it is now.
  /// [readers]: as in [create].
  Future<String> copy(String id, Database to, {bool keepId = false, bool history = false, List<String>? readers}) async =>
      await _ask('copy', {
            'id': id,
            'to': to.name,
            'tenant': to._core.tenantId(),
            'sameId': keepId,
            'history': history,
            'readers': readers,
          })
          as String;

  /// Documents with their history and files, for a file of your own. It is not encrypted: whoever has it can read them.
  Future<Uint8List> exportDocuments(List<String> ids) => _core.exportDocs(db: name, docs: ids);

  /// Takes in what [exportDocuments] returned and returns the ids. What is there already is merged with it.
  Future<List<String>> importDocuments(Uint8List archive) => _core.importDocs(db: name, archive: archive);

  // ---- earlier, and at the same time

  /// The database as it was, only for reading. Dates are what the devices said when they wrote; with [confirmed] only
  /// what a server had received by then counts.
  Database asOf(DateTime date, {bool confirmed = false}) =>
      Database(_core, 'past${confirmed ? '.trusted' : ''}:${date.millisecondsSinceEpoch}/$name');

  /// Fields that nobody has decided about yet. Setting such a field decides. Texts and counters merge and have none.
  Future<List<Conflict>> conflicts(String id) async => _list(await _ask('conflicts', {'id': id}), Conflict._);

  // ---- words in files

  /// Asks the app for the words in files it has not read yet, such as PDFs, so that [search] finds them. For databases
  /// with `enableSearch([], files: true)`, before searching or after a sync. [text] returns null if there is nothing to
  /// read. If it fails, the file comes again the next time; returns how many those are.
  Future<int> readFiles(Future<String?> Function(UnreadFile file) text) async {
    var (after, left) = ('', 0);
    while (true) {
      final files = _list(await _ask('unreadFiles', {'after': after, 'limit': 50}), UnreadFile._);
      if (files.isEmpty) return left;
      after = files.last.id;
      for (final file in files) {
        try {
          await _ask('takeFileText', {'file': file.id, 'text': await text(file)});
        } catch (_) {
          left++;
        }
      }
    }
  }

  // ---- queries

  /// ```dart
  /// final films = await db.query(where: field('likes') > 10, sortBy: [Sort.descending('likes')], limit: 20);
  /// ```
  /// [text] searches for words, [near] for vectors; see [enableSearch]. [geo] finds places. [more] is for the
  /// rest that queries of MindooDB can do, such as `include` and `related`.
  Future<List<Doc>> query({
    Filter? where,
    List<Sort> sortBy = const [],
    String? text,
    Near? near,
    Geo? geo,
    int? limit,
    int offset = 0,
    String? idPrefix,
    Json more = const {},
  }) => _query(_json(where, sortBy, text, near, geo, limit, offset, idPrefix, more));
  static String _json(Filter? where, List<Sort> sortBy, String? text, Near? near, Geo? geo, int? limit, int offset, String? idPrefix, Json more) => jsonEncode({
    if (where != null) 'filter': where.json,
    if (sortBy.isNotEmpty) 'sortBy': sortBy,
    if (text != null) 'text': {'query': text},
    'near': ?near,
    'geo': ?geo,
    'limit': ?limit,
    'offset': offset,
    'idPrefix': ?idPrefix,
    ...more,
  });
  Future<List<Doc>> _query(String query) async =>
      _list((jsonDecode(await _core.query(db: name, query: query)) as Json)['rows'], Doc._);

  /// The result now and after every change, for a list on the screen.
  Stream<List<Doc>> observe({
    Filter? where,
    List<Sort> sortBy = const [],
    String? text,
    Near? near,
    Geo? geo,
    int? limit,
    int offset = 0,
    String? idPrefix,
    Json more = const {},
  }) {
    final query = _json(where, sortBy, text, near, geo, limit, offset, idPrefix, more);
    // Not `async*`: there, `cancel` would wait for the next change.
    return follow(_core, (id) => _core.watchQuery(name: id, db: name, query: query), andNow: true).asyncMap((_) => _query(query));
  }

  /// Something changed, here or by a sync.
  Stream<void> get changes => follow(_core, (id) => _core.watch(name: id, db: name));

  /// The documents that changed since the last time, each once and as it is now, to keep something else up
  /// to date, such as a search index of the system or a server of your own. Keep `next` for the next time;
  /// it is only good for the database on this device. Without [since] all documents come.
  Future<ChangedDocuments> changedDocuments({String? since, int limit = 200}) async {
    final r = jsonDecode(await _core.changesSince(db: name, after: since, limit: limit)) as Json;
    return (docs: _list(r['docs'], ChangedDocument._), next: r['next'] as String, more: r['more'] as bool);
  }

  /// Totals by groups.
  Future<Json> aggregate(Json query) async => jsonDecode(await _core.aggregate(db: name, query: jsonEncode(query))) as Json;

  /// A page of documents below categories. [design] is as in `queryView` of the TypeScript variant.
  /// The rows stay on this device, so the next time only reads what changed. Views that nobody asks for
  /// any more go by themselves.
  Future<ViewRows> view(Json design, {ViewPage page = const ViewPage()}) async {
    final r = jsonDecode(await _core.view(db: name, design: jsonEncode(design), page: jsonEncode(page._json()))) as Json;
    return (rows: _list(r['rows'], ViewRow._), next: r['next'] as String?);
  }

  /// The page now and after every change, for a list on the screen.
  Stream<ViewRows> observeView(Json design, {ViewPage page = const ViewPage()}) =>
      follow(_core, (id) => _core.watchView(name: id, db: name, design: jsonEncode(design)), andNow: true)
          .asyncMap((_) => view(design, page: page));

  /// To go through a view step by step. [category]: only what is below it; it may also come later. [ids]: only
  /// these documents and the categories they are in.
  Future<ViewNavigator> navigate(Json design, {String? category, Only? only, List<String>? ids}) async =>
      ViewNavigator._(await _walk(design, {'category': category, 'only': only?.name, 'ids': ids}));

  /// The documents of several categories as one list, sorted as in the view: `[['Spain'], ['France', 'Paris']]`.
  Future<MergedList> merge(Json design, List<List<Object?>> categories, {List<String>? ids}) async =>
      MergedList._(await _walk(design, {'merge': categories, 'ids': ids}));
  Future<rust.ViewWalk> _walk(Json design, Json options) =>
      _core.walk(db: name, design: jsonEncode(design), options: jsonEncode(options));

  /// Fields inside of others that queries can ask for on this device, such as `address.city`; the others are
  /// always there. [indexes] make queries fast in databases with very many documents, each for an order or
  /// for places: `[['state', 'date'], ['lat', 'lng']]`. To be said at each start.
  Future<void> enableQueries([List<String> fields = const [], List<List<String>> indexes = const []]) =>
      _core.setFields(db: name, config: jsonEncode({'include': fields, 'indexes': indexes}));

  /// Which fields can be searched on this device; none stands for all. To be said at each start.
  /// [vectors] are fields for [Near]. Without others only these are searched. [files]: also the words in files,
  /// which the app reads with [readFiles].
  Future<void> enableSearch(List<String> fields, {List<String> vectors = const [], bool files = false}) => _core.setSearch(
    db: name,
    config: jsonEncode({'include': fields, 'vectors': vectors, 'attachments': files, 'enabled': files}),
  );

  /// The best documents first.
  Future<List<Hit>> search(String words, {int limit = 50}) async =>
      _list(jsonDecode(await _core.search(db: name, words: words, limit: limit)), Hit._);

  // ---- history

  /// Changes of a document, the oldest first.
  Future<History> history(String id, {int from = 0, int limit = 50}) async {
    final r = jsonDecode(await _core.history(db: name, id: id, from: from, limit: limit)) as Json;
    return (changes: _list(r['changes'], Change._), next: r['next'] as int?);
  }

  /// The document as it was after a change.
  Future<Json?> documentAfter(String id, Change change) async => _object(await _core.docAfter(db: name, id: id, change: change.id));

  /// The document reads as it did after a change. What came in between stays in its history.
  Future<void> restore(String id, Change change) => _core.restoreDoc(db: name, id: id, change: change.id);

  /// The same database for an agent that acts for the person at this device: all that is written with it says so, also
  /// files and what is deleted. Others see it in the [history]. Works with a database of a draft, too. It says what your
  /// program claims; the signature is still that of this device.
  ///
  /// ```dart
  /// await deals.asAgent(Agent('mcp', model: 'large-1', runId: run)).update(id, {'state': 'won'});
  /// ```
  Database asAgent(Agent agent) => Database(_core, 'agent:${jsonEncode(agent)}/$name');

  // ---- history of all documents

  /// Null if there is no history index.
  Future<HistorySetup?> historySetup() async => switch (await _ask('historySetup', {})) {
    null => null,
    final setup => setupOf(setup as Json),
  };

  /// Says which fields have a history index, for everybody and also for what was written before: each device builds its
  /// own when somebody asks. What follows here needs it. Null removes it.
  Future<void> setHistorySetup(HistorySetup? setup) => _ask('setHistorySetup', {'setup': setup});
  Future<Json> _about(String what, Map<String, Object?> query) async => await _ask(what, {'query': query}) as Json;

  /// The values that fields had, with who set them and how long they were there. Without [fields] all of the setup.
  /// [where] is about the document when the value was set, and knows only the fields of the setup. [byAgent]: only what an
  /// agent set, or only the rest.
  Future<HistoryRows> queryHistory({
    HistoryTime time = HistoryTime.all,
    String? docId,
    List<String>? fields,
    Filter? where,
    String? idPrefix,
    bool? byAgent,
    bool newestFirst = false,
    int? limit,
    int offset = 0,
  }) async => historyRowsOf(
    await _about('queryHistory', {
      'time': time,
      'docId': ?docId,
      'fields': ?fields,
      'filter': ?where?.json,
      'idPrefix': ?idPrefix,
      'agent': ?byAgent,
      'direction': newestFirst ? 'descending' : 'ascending',
      'limit': ?limit,
      'offset': offset,
    }),
  );

  /// What agents did, one entry for each request. Finds those that were marked with [asAgent]. [from] counts, [to] not
  /// any more. [limit] is at most 1000, and [after] the `next` of the page before.
  Future<AgentRuns> agentRuns({
    DateTime? from,
    DateTime? to,
    String? docId,
    String? idPrefix,
    String? via,
    String? app,
    int limit = 100,
    String? after,
  }) async {
    // The first and the last moment that dates have.
    const end = 8640000000000000;
    return agentRunsOf(
      await _about('agentRuns', {
        if (from != null || to != null) 'range': [from?.millisecondsSinceEpoch ?? -end, to?.millisecondsSinceEpoch ?? end],
        'docId': ?docId,
        'idPrefix': ?idPrefix,
        'via': ?via,
        'app': ?app,
        'limit': limit,
        'after': ?after,
      }),
    );
  }

  /// For how long the field had each of its values.
  Future<Durations> durations(String field, {required DateTime from, required DateTime to, Filter? where, String? idPrefix}) async =>
      durationsOf(await _about('durations', {...within(from, to, where, idPrefix), 'field': field}));

  /// From which value to which others the field went.
  Future<Transitions> transitions(String field, {required DateTime from, required DateTime to, Filter? where, String? idPrefix}) async =>
      transitionsOf(await _about('transitions', {...within(from, to, where, idPrefix), 'field': field}));

  /// How many documents there were at the end of each day, week or longer. [utcOffsetMinutes] says where days begin: 60 for
  /// one hour ahead of UTC. [totals] by name, as in [aggregate]: `{'sum': {'op': 'sum', 'field': 'amount'}}`.
  Future<Trend> trend(
    Bucket bucket, {
    required DateTime from,
    required DateTime to,
    Filter? where,
    String? idPrefix,
    String? groupBy,
    Json totals = const {},
    int utcOffsetMinutes = 0,
  }) async => trendOf(
    await _about('trend', {
      ...within(from, to, where, idPrefix),
      'bucket': bucket,
      'groupBy': ?groupBy,
      'totals': totals,
      'utcOffsetMinutes': utcOffsetMinutes,
    }),
  );

  /// How often fields were changed. Without [fields] all of the setup.
  Future<ChangeStats> changeStats(
    ChangesBy by, {
    required DateTime from,
    required DateTime to,
    List<String>? fields,
    Filter? where,
    String? idPrefix,
    int? limit,
  }) async => changeStatsOf(
    await _about('changeStats', {...within(from, to, where, idPrefix), 'groupBy': by, 'fields': ?fields, 'limit': ?limit}),
  );

  /// The signed changes that came to this device since the last time, in the order they came, for a log or a check of your
  /// own. Keep `next` for the next time; it is only good for the database on this device. One comes again when a server has
  /// confirmed it, now with [Entry.receivedAt].
  Future<Entries> scanEntries({String? since, int limit = 200}) async =>
      entriesOf(await _ask('scanEntries', {'since': since, 'limit': limit < 1 ? 1 : limit}) as Json);

  // ---- files

  Future<List<Attachment>> files(String id) async => _list(jsonDecode(await _core.files(db: name, id: id)), Attachment._);

  /// Of any size. Returns the id of the file.
  Future<String> addFileFrom(String id, String path, {required String fileName, required String mimeType}) =>
      _core.addFileFrom(db: name, id: id, name: fileName, mimeType: mimeType, path: path);
  Future<String> addFile(String id, Uint8List bytes, {required String fileName, required String mimeType}) =>
      _core.addFile(db: name, id: id, name: fileName, mimeType: mimeType, bytes: bytes);
  Future<Uint8List> readFile(String id, String file) => _core.file(db: name, id: id, file: file);

  /// Bytes [start] until [end].
  Future<Uint8List> readFileRange(String id, String file, int start, int end) =>
      _core.fileRange(db: name, id: id, file: file, start: start, end: end);

  /// For reading here and there, or piece by piece.
  Future<ReadableFile> openFile(String id, String file) async => ReadableFile._(await _core.openFile(db: name, id: id, file: file));

  /// Adds a file that comes piece by piece, from a camera or the network. If [pieces] breaks off,
  /// nothing of it stays.
  Future<String> addFileStream(String id, Stream<List<int>> pieces, {required String fileName, required String mimeType}) async =>
      _upload(pieces, await _core.writeFile(db: name, id: id, name: fileName, mimeType: mimeType));

  /// More at the end of a file. There is no other way to change one: add the new version and remove
  /// the old.
  Future<void> appendToFile(String id, String file, Stream<List<int>> pieces) async =>
      _upload(pieces, await _core.appendFile(db: name, id: id, file: file));

  static Future<String> _upload(Stream<List<int>> pieces, rust.FileWriter writer) async {
    try {
      // Waits for the disk, so nothing piles up.
      await for (final piece in pieces) {
        await writer.write(bytes: piece);
      }
      return await writer.finish();
    } catch (_) {
      await writer.cancel();
      rethrow;
    } finally {
      writer.dispose();
    }
  }

  Future<void> saveFile(String id, String file, String path) => _core.saveFile(db: name, id: id, file: file, path: path);
  Future<void> removeFile(String id, String file) => _core.removeFile(db: name, id: id, file: file);
}
