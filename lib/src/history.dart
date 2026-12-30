import 'query.dart';

DateTime _date(Object? ms) => DateTime.fromMillisecondsSinceEpoch((ms as num).toInt());
DateTime? _maybeDate(Object? ms) => ms == null ? null : _date(ms);
List<T> _list<T>(Object? list, T Function(Map<String, dynamic>) of) => [for (final r in list as List) of(r as Map<String, dynamic>)];
List<String> _strings(Object? list) => (list as List? ?? const []).cast();
HistoryCoverage _coverage(Map<String, dynamic> r) => HistoryCoverage.values.byName(r['coverage'] as String);

/// Acts for the person at this device, see `Database.asAgent`. Short labels, never prompts or contents.
class Agent {
  const Agent(this.via, {this.app, this.tool, this.model, this.runId, this.confirmed = false});
  Agent._(Map<String, dynamic> r)
    : via = r['via'] as String,
      app = r['app'] as String?,
      tool = r['tool'] as String?,
      model = r['model'] as String?,
      runId = r['runId'] as String?,
      confirmed = r['confirmed'] == true;

  /// Its way in, such as `mcp`, or the name of your program.
  final String via;

  /// The app whose [tool] it used.
  final String? app;
  final String? tool, model;

  /// The same for all changes of one request, for `Database.agentRuns`.
  final String? runId;

  /// The person agreed to this step before.
  final bool confirmed;

  Map<String, Object?> toJson() =>
      {'kind': 'agent', 'via': via, 'app': ?app, 'tool': ?tool, 'model': ?model, 'runId': ?runId, 'confirmed': confirmed};
  @override
  bool operator ==(Object other) =>
      other is Agent &&
      (other.via, other.app, other.tool, other.model, other.runId, other.confirmed) == (via, app, tool, model, runId, confirmed);
  @override
  int get hashCode => Object.hash(via, app, tool, model, runId, confirmed);
  @override
  String toString() => 'Agent${toJson()}';
}

Agent? agentOf(Object? r) => r == null ? null : Agent._(r as Map<String, dynamic>);

/// What the history index of a database knows, see `Database.setHistorySetup`.
class HistorySetup {
  const HistorySetup(
    this.fields, {
    this.confirmed = false,
    this.coalesceSeconds = 0,
    this.coalesceAgentRuns = false,
    this.retentionDays,
    this.idPrefixes = const [],
  });

  /// At most 32, such as `state` or `address.city`.
  final List<String> fields;

  /// Only what a server has received counts, at the time when it did. Otherwise it is what the devices said when they
  /// wrote.
  final bool confirmed;

  /// Changes of one person that are not further apart are one.
  final num coalesceSeconds;

  /// The changes of one run of an agent are one.
  final bool coalesceAgentRuns;

  /// What ended before is left out.
  final num? retentionDays;

  /// Only documents whose ids start so, see `Database.create`. None means all.
  final List<String> idPrefixes;

  Map<String, Object?> toJson() => {
    'fields': fields,
    'timeBasis': confirmed ? 'trusted' : 'author',
    'coalesceSeconds': coalesceSeconds,
    'coalesceAgentRuns': coalesceAgentRuns,
    'retentionDays': ?retentionDays,
    'idPrefixes': idPrefixes,
  };
}

HistorySetup setupOf(Map<String, dynamic> r) => HistorySetup(
  _strings(r['fields']),
  confirmed: r['timeBasis'] == 'trusted',
  coalesceSeconds: r['coalesceSeconds'] as num? ?? 0,
  coalesceAgentRuns: r['coalesceAgentRuns'] == true,
  retentionDays: r['retentionDays'] as num?,
  idPrefixes: _strings(r['idPrefixes']),
);

/// Whether the index knows the whole time that was asked for: not if it began later, see [HistorySetup.retentionDays], or
/// if a server has not received all yet.
enum HistoryCoverage { full, partial, building }

/// When a value has to have been there.
class HistoryTime {
  const HistoryTime._(this._json);
  static const all = HistoryTime._({'all': true});

  /// Right before.
  HistoryTime.asOf(DateTime date) : _json = {'asOf': date.millisecondsSinceEpoch};

  /// At some time from the first on, before the second.
  HistoryTime.fromTo(DateTime from, DateTime to) : _json = {'fromTo': span(from, to)};

  /// The same with the second.
  HistoryTime.between(DateTime from, DateTime to) : _json = {'between': span(from, to)};

  /// From beginning to end.
  HistoryTime.containedIn(DateTime from, DateTime to) : _json = {'containedIn': span(from, to)};
  final Map<String, Object?> _json;
  Map<String, Object?> toJson() => _json;
}

List<int> span(DateTime from, DateTime to) => [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch];

/// From the first moment on, before the second.
Map<String, Object?> within(DateTime from, DateTime to, Filter? where, String? idPrefix) =>
    {'range': span(from, to), 'filter': ?where?.json, 'idPrefix': ?idPrefix};

/// A value of a field, and how long it was there.
class HistoryRow {
  HistoryRow._(Map<String, dynamic> r)
    : docId = r['docId'] as String,
      field = r['field'] as String,
      value = r['value'],
      validFrom = _date(r['validFrom']),
      validTo = _maybeDate(r['validTo']),
      by = r['by'] as String,
      author = r['author'] as String,
      agent = agentOf(r['agent']);
  final String docId, field;
  final Object? value;
  final DateTime validFrom;

  /// Null: it is still there.
  final DateTime? validTo;

  /// Who set it. Empty if the device is not known here.
  final String by;

  /// The key that the device signs with.
  final String author;
  final Agent? agent;
}

/// [total]: on all pages.
typedef HistoryRows = ({List<HistoryRow> rows, int total, HistoryCoverage coverage});
HistoryRows historyRowsOf(Map<String, dynamic> r) =>
    (rows: _list(r['rows'], HistoryRow._), total: r['total'] as int, coverage: _coverage(r));

/// For how long a field had a value, over all documents.
class ValueDuration {
  ValueDuration._(Map<String, dynamic> r)
    : value = r['value'],
      count = r['count'] as int,
      docs = r['docs'] as int,
      totalMs = r['totalMs'] as num,
      avgMs = r['avgMs'] as num,
      minMs = r['minMs'] as num,
      maxMs = r['maxMs'] as num,
      medianMs = r['medianMs'] as num,
      p90Ms = r['p90Ms'] as num;
  final Object? value;

  /// How often.
  final int count;

  /// In how many documents.
  final int docs;
  final num totalMs, avgMs, minMs, maxMs, medianMs;

  /// Nine of ten were not longer.
  final num p90Ms;
}

typedef Durations = ({List<ValueDuration> values, HistoryCoverage coverage});
Durations durationsOf(Map<String, dynamic> r) => (values: _list(r['values'], ValueDuration._), coverage: _coverage(r));

/// How often a field went from one value to another.
class Transition {
  Transition._(Map<String, dynamic> r)
    : from = r['from'],
      to = r['to'],
      count = r['count'] as int,
      avgAfterMs = r['avgAfterMs'] as num?;

  /// Null: it had no value before.
  final Object? from;
  final Object? to;
  final int count;

  /// How long the value before had been there.
  final num? avgAfterMs;
}

typedef Transitions = ({List<Transition> transitions, HistoryCoverage coverage});
Transitions transitionsOf(Map<String, dynamic> r) => (transitions: _list(r['transitions'], Transition._), coverage: _coverage(r));

/// Weeks begin on Monday.
class Bucket {
  const Bucket._(this._json);
  const Bucket.milliseconds(int this._json);
  static const day = Bucket._('day');
  static const week = Bucket._('week');
  static const month = Bucket._('month');
  static const quarter = Bucket._('quarter');
  static const year = Bucket._('year');
  final Object _json;
  Object toJson() => _json;
}

class TrendPoint {
  TrendPoint._(Map<String, dynamic> r)
    : start = _date(r['start']),
      end = _date(r['end']),
      label = r['label'] as String,
      key = r['key'],
      count = r['count'] as int,
      totals = r['totals'] as Map<String, dynamic>;
  final DateTime start, end;

  /// Such as `2026-01`.
  final String label;

  /// The value of `groupBy`.
  final Object? key;

  /// How many documents there were at the end.
  final int count;
  final Map<String, dynamic> totals;
}

/// Has no points for times and groups without documents.
typedef Trend = ({List<TrendPoint> points, HistoryCoverage coverage});
Trend trendOf(Map<String, dynamic> r) => (points: _list(r['points'], TrendPoint._), coverage: _coverage(r));

/// What `Database.changeStats` counts by. [author] has the names of people, [agent] is `agent` or `user`.
enum ChangesBy {
  author('_author'),
  document('docId'),
  field('field'),
  agent('_agent'),
  app('_app'),
  tool('_tool'),
  run('_runId');

  const ChangesBy(this._json);
  final String _json;
  String toJson() => _json;
}

class ChangeStat {
  ChangeStat._(Map<String, dynamic> r) : key = r['key'] as String, changes = r['changes'] as int, sets = r['sets'] as int;
  final String key;

  /// How often a field got another value.
  final int changes;

  /// The same with the first value of a field.
  final int sets;
}

/// The most changed first.
typedef ChangeStats = ({List<ChangeStat> stats, HistoryCoverage coverage});
ChangeStats changeStatsOf(Map<String, dynamic> r) => (stats: _list(r['stats'], ChangeStat._), coverage: _coverage(r));

class AgentRunDocument {
  AgentRunDocument._(Map<String, dynamic> r)
    : docId = r['docId'] as String,
      from = _date(r['from']),
      to = _date(r['to']),
      fields = _strings(r['fields']),
      tools = _strings(r['tools']),
      entries = r['entries'] as int;
  final String docId;
  final DateTime from, to;

  /// All that it changed, also those that are not in the setup.
  final List<String> fields;
  final List<String> tools;
  final int entries;
}

/// What an agent did on one request.
class AgentRun {
  AgentRun._(Map<String, dynamic> r)
    : runId = r['runId'] as String?,
      from = _date(r['from']),
      to = _date(r['to']),
      by = r['by'] as String,
      author = r['author'] as String,
      via = r['via'] as String,
      app = r['app'] as String?,
      model = r['model'] as String?,
      tools = _strings(r['tools']),
      entries = r['entries'] as int,
      confirmed = r['confirmed'] as bool,
      docs = _list(r['docs'], AgentRunDocument._);

  /// Null for a change without one, which is a run of its own.
  final String? runId;
  final DateTime from, to;

  /// For whom it did it.
  final String by;

  /// The key that the device signs with.
  final String author;
  final String via;
  final String? app, model;
  final List<String> tools;

  /// How many changes.
  final int entries;

  /// The person agreed to each of them.
  final bool confirmed;
  final List<AgentRunDocument> docs;
}

/// The last one first. [next] is for `after`, if there are more.
typedef AgentRuns = ({List<AgentRun> runs, String? next, HistoryCoverage coverage});
AgentRuns agentRunsOf(Map<String, dynamic> r) =>
    (runs: _list(r['runs'], AgentRun._), next: r['nextCursor'] as String?, coverage: _coverage(r));

/// A signed change as it is kept, without its content.
class Entry {
  Entry._(Map<String, dynamic> r)
    : id = r['id'] as String,
      docId = r['docId'] as String,
      kind = r['kind'] as String,
      date = _date(r['at']),
      receivedAt = _maybeDate(r['receivedAt']),
      by = r['by'] as String,
      author = r['author'] as String,
      dependsOn = _strings(r['dependsOn']),
      size = r['size'] as int;
  final String id, docId;

  /// Such as `doc_create`, `doc_change` or `doc_delete`.
  final String kind;

  /// What the device said when it wrote.
  final DateTime date;

  /// When a server received it, with its signature. Null: no server has it yet, as far as is known here.
  final DateTime? receivedAt;

  /// Empty if the device is not known here.
  final String by;

  /// The key that the device signed with.
  final String author;

  /// The entries it builds on.
  final List<String> dependsOn;

  /// Bytes of the content.
  final int size;
}

/// [next] is for `since` in the next call; with [more] there are more right now.
typedef Entries = ({List<Entry> entries, String next, bool more});
Entries entriesOf(Map<String, dynamic> r) =>
    (entries: _list(r['entries'], Entry._), next: r['next'] as String, more: r['more'] as bool);
