import 'dart:convert';
import 'dart:typed_data';

// A field of a document knows more than JSON: numbers that add up what several people count, texts
// that merge, words that do not, dates and bytes. [DateTime], [Uint8List] and, for
// vectors, [Float32List] go in as they are.

Map<String, Object?> _tagged(String kind, Object value) => {r'$mindoo': kind, 'value': value};

/// A word that is replaced as a whole, such as a status or an id. Other strings are texts, in which
/// the changes of several people come together letter by letter.
Object atomic(String value) => _tagged('atomic', value);

/// A number that several people count up and down at the same time; see [Edits.add].
Object counter([int value = 0]) => _tagged('counter', value);

/// Reads values of documents, which come as JSON.
extension Values on Map<String, dynamic> {
  /// Null if the field is missing.
  DateTime? date(String field) => switch (this[field]) {
    final String s => DateTime.parse(s),
    _ => null,
  };
  Uint8List? bytes(String field) => switch (this[field]) {
    final List<dynamic> l => Uint8List.fromList(l.cast<int>()),
    _ => null,
  };
}

Uint8List _littleEndian(Float32List vector) {
  final out = ByteData(vector.length * 4);
  for (var i = 0; i < vector.length; i++) {
    out.setFloat32(i * 4, vector[i], Endian.little);
  }
  return out.buffer.asUint8List();
}

Object? _plain(Object? value) => switch (value) {
  DateTime() => _tagged('timestamp', value.millisecondsSinceEpoch),
  Uint8List() => _tagged('bytes', base64Encode(value)),
  // What a model made of a text or a picture, for `Near` in a query.
  Float32List() => _tagged('bytes', base64Encode(_littleEndian(value))),
  Enum() => atomic(value.name),
  Map() => {for (final e in value.entries) e.key as String: _plain(e.value)},
  Iterable() => [for (final v in value) _plain(v)],
  _ => value,
};

/// JSON of fields. Objects of your own need `toJson`.
String encodeValues(Object? value) => jsonEncode(_plain(value), toEncodable: (o) => _plain((o as dynamic).toJson()));

/// A run of [text], or a [block]: the beginning of a paragraph, heading, list item and so on, as
/// Automerge has them.
class Span {
  const Span(String this.text, [this.marks = const {}]) : block = null;
  const Span.block(Map<String, dynamic> this.block) : text = null, marks = const {};
  Span._(Map<String, dynamic> r)
    : text = r['type'] == 'block' ? null : r['value'] as String,
      block = r['type'] == 'block' ? r['value'] as Map<String, dynamic> : null,
      marks = r['marks'] as Map<String, dynamic>? ?? const {};
  final String? text;
  final Map<String, dynamic>? block;

  /// Such as `{'bold': true}`.
  final Map<String, dynamic> marks;
  Map<String, dynamic> toJson() =>
      block == null ? {'type': 'text', 'value': text, 'marks': marks} : {'type': 'block', 'value': block};
}

/// A text with its formatting, for an editor.
class EditableText {
  EditableText.fromJson(Map<String, dynamic> r)
    : text = r['text'] as String,
      spans = [for (final s in r['spans'] as List) Span._(s as Map<String, dynamic>)],
      version = r['version'] as String;

  /// Without formatting.
  final String text;
  final List<Span> spans;
  final String version;
}

/// What `Database.edit` does to a document, one step after the other. A field is its name, or a list
/// such as `['rows', 0, 'name']` for a place inside. Places in texts count as in [String].
class Edits {
  final _steps = <Map<String, Object?>>[];
  void _step(String what, Object field, [Map<String, Object?> more = const {}]) => _steps.add({'do': what, 'field': field, ...more});
  String encode() => encodeValues(_steps);

  void set(Object field, Object? value) => _step('set', field, {'value': value});
  void remove(Object field) => _step('remove', field);

  /// Counts up, or down with a negative [amount]. Makes the counter if there is none.
  void add(Object field, [int amount = 1]) => _step('add', field, {'amount': amount});

  /// At the end of a list. Makes the list if there is none.
  void append(Object field, List<Object?> values) => _step('insert', field, {'values': values});
  void insert(Object field, int index, List<Object?> values) => _step('insert', field, {'at': index, 'values': values});
  void removeItems(Object field, int index, [int count = 1]) => _step('take', field, {'at': index, 'count': count});

  /// The text reads like this afterwards. Only what differs is stored, so it merges with what others
  /// write.
  void write(Object field, String text) => _step('write', field, {'text': text});
  void writeSpans(Object field, List<Span> spans) => _step('writeSpans', field, {'spans': [for (final s in spans) s.toJson()]});

  /// For an editor that knows what was typed where.
  void replaceText(Object field, int index, int count, String text) =>
      _step('splice', field, {'at': index, 'delete': count, 'insert': text});

  /// Such as `{'bold': true}`; `null` takes a mark away.
  void format(Object field, int index, int count, Map<String, Object?> marks) =>
      _step('format', field, {'at': index, 'length': count, 'marks': marks});
}
