import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mindoodb/mindoodb.dart';
import 'package:notes_flutter/main.dart';
import 'package:notes_flutter/notes.dart';

/// `flutter test integration_test -d <device>`, with `--dart-define=LINK=<invitation>` also the
/// second test: `cargo run --release -p mdb-server --example team -- DIR` prints one.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const link = String.fromEnvironment('LINK');
  testWidgets('joining with an invitation', skip: link.isEmpty, (tester) async {
    await Tenant.load();
    final directory = Directory.systemTemp.createTempSync('notes');
    final store = NoteStore('${directory.path}/db', 'secret');
    await store.start();
    await tester.pumpWidget(NotesApp(store));
    // A name is taken after the first time.
    await store.join(link, 'Dora ${DateTime.now().millisecondsSinceEpoch}/Acme');
    expect(store.problem, isNull);
    expect(store.code, isNotEmpty);
    // The timer of the app does the rest.
    for (var i = 0; i < 300 && store.notes.length < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect([for (final n in store.notes) n.fields['title']], contains('Welcome to MindooDB'));
    await tester.pumpWidget(const SizedBox());
    store.dispose();
    directory.deleteSync(recursive: true);
  });
  testWidgets('notes with the library inside the app', (tester) async {
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue);
    }

    bool sees(String text) => find.text(text).evaluate().isNotEmpty;
    await Tenant.load();
    final directory = Directory.systemTemp.createTempSync('notes');
    var store = NoteStore('${directory.path}/db', 'secret');
    await store.start();
    await tester.pumpWidget(NotesApp(store));
    await tester.enterText(find.byType(TextField).first, 'Anna/Acme');
    await tester.pump();
    await tester.tap(find.text('Start on this device'));
    await until(() => sees('New note'));
    for (final title in ['Milk', 'Bread']) {
      await tester.enterText(find.byType(TextField).last, title);
      await tester.tap(find.byTooltip('Add'));
      await until(() => find.widgetWithText(CheckboxListTile, title).evaluate().isNotEmpty);
    }
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Bread'));
    await until(() => store.notes.last.fields['title'] == 'Bread' && store.notes.last.fields['done'] == true);
    await tester.enterText(find.byType(TextField).first, 'Mil');
    await until(() => store.notes.length == 1);
    expect(store.problem, isNull);

    // What was written is there at the next start.
    await tester.pumpWidget(const SizedBox());
    store.dispose();
    store = NoteStore('${directory.path}/db', 'secret');
    await store.start();
    await until(() => store.notes.length == 2);
    expect([for (final n in store.notes) n.fields['title']], ['Milk', 'Bread']);
    store.dispose();
    directory.deleteSync(recursive: true);
  });
}
