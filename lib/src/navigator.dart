part of 'database.dart';

enum Only { categories, documents }

/// What is open or selected: all rows, or none, but for these exceptions.
class RowMarks {
  const RowMarks({this.all = false, this.others = const {}});
  final bool all;
  final Set<EntryId> others;
  bool has(EntryId entry) => all != others.contains(entry);
}

/// How many documents are different after an update.
typedef ViewUpdate = ({int added, int removed});

List<Json> _entries(Iterable<EntryId> entries) => [for (final e in entries) {'origin': e.origin, 'id': e.id}];
EntryId _entry(Json e) => (origin: e['origin'] as String, id: e['id'] as String);
Json? _below(ViewRow? row) => row == null ? null : {'origin': row.origin, 'path': row.path};

abstract class _Walk {
  _Walk(this._core);
  final rust.ViewWalk _core;

  Future<Object?> _ask(String op, [Json what = const {}]) async => jsonDecode(await _core.ask(request: jsonEncode({'op': op, ...what})));
  Future<ViewRow?> _row(String op, [Json what = const {}]) async {
    final row = await _ask(op, what);
    return row == null ? null : ViewRow._(row as Json);
  }

  Future<List<ViewRow>> _rows(String op, [Json what = const {}]) async => Database._list(await _ask(op, what), ViewRow._);

  /// Brings the rows up to date. Until then everything stays as it was, unless somebody else looks at the same
  /// view. It stays at its row, also if others came before it.
  Future<ViewUpdate> update() async {
    final r = await _ask('update') as Json;
    return (added: r['added'] as int, removed: r['removed'] as int);
  }

  /// When nobody needs it any more.
  void close() => _core.dispose();

  /// The row it is at. Null at the beginning, before the first step.
  Future<ViewRow?> current() => _row('current');
  Future<ViewRow?> first() => _row('first');
  Future<ViewRow?> last() => _row('last');
  Future<ViewRow?> next() => _row('next');
  Future<ViewRow?> previous() => _row('prev');

  /// To a [ViewRow.place] such as `2.1.4`, also below closed categories.
  Future<ViewRow?> goTo(String place) => _row('goTo', {'place': place});

  /// The row there, without going to it.
  Future<ViewRow?> rowAt(String place) => _row('at', {'place': place});
}

/// Goes through a view step by step, up and down, and remembers where it is, which categories are open and
/// what is selected. Make one with [Database.navigate].
///
/// Steps go to rows that are open, as somebody sees them on the screen. They return the row it is at then, or null
/// if there is none: in that case it stays where it was.
class ViewNavigator extends _Walk {
  ViewNavigator._(super._core);

  // ---- steps

  /// On the same level, also if the category is open.
  Future<ViewRow?> nextSibling() => _row('nextSibling');
  Future<ViewRow?> previousSibling() => _row('prevSibling');
  Future<ViewRow?> parent() => _row('parent');

  /// Also if the category is closed.
  Future<ViewRow?> firstChild() => _row('firstChild');
  Future<ViewRow?> lastChild() => _row('lastChild');
  Future<ViewRow?> nextSelected() => _row('nextSelected');
  Future<ViewRow?> previousSelected() => _row('prevSelected');

  // ---- rows, without going there

  /// By the values on the way to it, such as `['Spain', 'Madrid']`, or `[2026, 1]`.
  Future<ViewRow?> category(List<Object?> path) => _row('findCategory', {'path': path});

  /// What all rows together are: its [ViewRow.totals] and [ViewRow.descendants] are those of the view.
  Future<ViewRow> root() async => (await _row('root'))!;

  /// What is directly below a category, or at the top, whether it is open or not. All at once: for very many
  /// use [read].
  Future<List<ViewRow>> children([ViewRow? of]) => _rows('children', {'of': _below(of)});

  /// Those of the categories directly below [of], or at the top, that have the value [key], one [from] .. [to],
  /// where null is an open end, or a text that [startsWith] this.
  Future<List<ViewRow>> categories({ViewRow? of, Object? key, Object? from, Object? to, String? startsWith}) =>
      _children(of, true, key, from, to, startsWith);

  /// The same for documents, by the first sorted column.
  Future<List<ViewRow>> documents({ViewRow? of, Object? key, Object? from, Object? to, String? startsWith}) =>
      _children(of, false, key, from, to, startsWith);
  Future<List<ViewRow>> _children(ViewRow? of, bool categories, Object? key, Object? from, Object? to, String? startsWith) {
    final where = {'of': _below(of), 'categories': categories};
    return startsWith != null
        ? _rows('childrenStarting', {...where, 'text': startsWith})
        : _rows('childrenBetween', {...where, 'from': key ?? from, 'to': key ?? to});
  }

  /// Everywhere a document is in the view.
  Future<List<ViewRow>> rowsOf(EntryId document) => _rows('places', {'document': _entries([document]).single});

  // ---- many rows

  /// Goes on by so many rows, 1,000 at most, and returns them. Fewer: that was the end.
  Future<List<ViewRow>> read(int count, {bool backwards = false, bool selectedOnly = false, bool withCurrent = false}) =>
      _rows('read', {'count': count, 'backwards': backwards, 'selectedOnly': selectedOnly, 'withCurrent': withCurrent});

  /// All open rows from the first one down, or from the last one up. It moves along, a page ahead.
  Stream<ViewRow> rows({bool backwards = false, bool selectedOnly = false}) async* {
    if (await (backwards ? last() : first()) == null) return;
    for (var isFirst = true, more = true; more; isFirst = false) {
      final page = await read(200, backwards: backwards, selectedOnly: selectedOnly, withCurrent: isFirst);
      yield* Stream.fromIterable(page);
      more = page.length == 200;
    }
  }

  // ---- ids

  /// These documents in the order of the view, each once. Those that are not in it are left out.
  Future<List<EntryId>> sorted(Iterable<EntryId> documents) async =>
      Database._list(await _ask('sorted', {'documents': _entries(documents)}), _entry);

  /// Of all documents that the view has from there.
  Future<List<String>> documentIds(String origin) async => (await _ask('docIds', {'origin': origin}) as List).cast();
  Future<List<String>> origins() async => (await _ask('origins') as List).cast();

  // ---- open categories

  Future<void> expand(Iterable<EntryId> entries) => _ask('expand', {'entries': _entries(entries), 'on': true});
  Future<void> collapse(Iterable<EntryId> entries) => _ask('expand', {'entries': _entries(entries), 'on': false});
  Future<void> expandAll() => _ask('expandAll', {'on': true});
  Future<void> collapseAll() => _ask('expandAll', {'on': false});

  /// So many levels are open, whatever else is closed. 0 is none.
  Future<void> expandLevels(int levels) => _ask('expandToLevel', {'level': levels});
  Future<RowMarks> expansion() => _marks('expansion');
  Future<void> setExpansion(RowMarks marks) => _setMarks('setExpansion', marks);

  // ---- selected rows

  /// [withCategories] also selects those the documents are in.
  Future<void> select(Iterable<EntryId> entries, {bool withCategories = false}) =>
      _ask('select', {'entries': _entries(entries), 'on': true, 'withCategories': withCategories});
  Future<void> deselect(Iterable<EntryId> entries) => _ask('select', {'entries': _entries(entries), 'on': false});
  Future<void> selectAll() => _ask('selectAll', {'on': true});
  Future<void> deselectAll() => _ask('selectAll', {'on': false});
  Future<RowMarks> selection() => _marks('selection');
  Future<void> setSelection(RowMarks marks) => _setMarks('setSelection', marks);

  Future<RowMarks> _marks(String op) async {
    final r = await _ask(op) as Json;
    return RowMarks(all: r['all'] as bool, others: Database._list(r['others'], _entry).toSet());
  }

  Future<void> _setMarks(String op, RowMarks marks) => _ask(op, {
    'marks': {'all': marks.all, 'others': _entries(marks.others)},
  });
}

/// The documents of several categories of a view as one sorted list. A document that is in more than one comes
/// once. Make one with [Database.merge].
class MergedList extends _Walk {
  MergedList._(super._core);

  /// To the [ViewRow.cursor] of a row, or the next one if that is gone.
  Future<ViewRow?> goToCursor(String cursor) => _row('goToCursor', {'cursor': cursor});

  /// A page, wherever the list is. [after] is `next` of the one before.
  Future<ViewRows> page({String? after, int count = 50, bool backwards = false}) async {
    final r = await _ask('page', {'after': after, 'count': count, 'backwards': backwards}) as Json;
    return (rows: Database._list(r['rows'], ViewRow._), next: r['next'] as String?);
  }

  /// The categories that are there.
  Future<List<ViewRow>> categories() => _rows('roots');

  /// Has to go through the list. [atMost] is quick, but counts documents that are in several categories several
  /// times.
  Future<int> count({bool atMost = false}) async => await _ask('count', {'atMost': atMost}) as int;
}
