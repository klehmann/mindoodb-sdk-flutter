import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mindoodb/mindoodb.dart' show Tenant;
import 'package:path_provider/path_provider.dart';

import 'notes.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Tenant.load();
  final directory = await getApplicationSupportDirectory();
  final store = NoteStore('${directory.path}/mindoodb', await _password());
  unawaited(store.start());
  runApp(NotesApp(store));
}

/// Nobody types it: it is made at the first start and stays in the keychain of the device.
Future<String> _password() async {
  const storage = FlutterSecureStorage();
  final known = await storage.read(key: 'mindoodb');
  if (known != null) return known;
  final random = Random.secure();
  final made = base64Encode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
  await storage.write(key: 'mindoodb', value: made);
  return made;
}

class NotesApp extends StatefulWidget {
  const NotesApp(this.store, {super.key});
  final NoteStore store;
  @override
  State<NotesApp> createState() => _NotesAppState();
}

class _NotesAppState extends State<NotesApp> with WidgetsBindingObserver {
  NoteStore get store => widget.store;
  final _name = TextEditingController(), _link = TextEditingController(), _new = TextEditingController();
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 5), (timer) {
      // Servers answer only a few times in a minute.
      if (store.stage == Stage.waiting && timer.tick % 3 == 0) store.enter();
      if (store.stage == Stage.notes) store.sync();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) store.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  void _add() {
    if (_new.text.trim().isEmpty) return;
    store.add(_new.text.trim());
    _new.clear();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'MindooDB Notes',
    theme: ThemeData(colorSchemeSeed: Colors.indigo),
    darkTheme: ThemeData(colorSchemeSeed: Colors.indigo, brightness: Brightness.dark),
    home: ListenableBuilder(
      listenable: store,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Notes'),
          actions: [if (store.hasServer) IconButton(onPressed: store.syncing ? null : store.sync, icon: const Icon(Icons.sync), tooltip: 'Sync')],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (store.problem case final problem?)
                MaterialBanner(
                  content: Text(problem),
                  actions: [TextButton(onPressed: () => setState(() => store.problem = null), child: const Text('OK'))],
                ),
              Expanded(
                child: switch (store.stage) {
                  Stage.loading => const Center(child: CircularProgressIndicator()),
                  Stage.setup => _setup(),
                  Stage.waiting => Center(child: Text('Waiting for the administrator.\nCompare this code: ${store.code}', textAlign: TextAlign.center)),
                  Stage.notes => _notes(),
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _setup() => ListenableBuilder(
    listenable: Listenable.merge([_name, _link]),
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Your name and organization', hintText: 'Anna Smith/Acme')),
        const SizedBox(height: 16),
        FilledButton(onPressed: _name.text.isEmpty ? null : () => store.create(_name.text), child: const Text('Start on this device')),
        const SizedBox(height: 32),
        TextField(controller: _link, decoration: const InputDecoration(labelText: 'Invitation link')),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _name.text.isEmpty || _link.text.isEmpty ? null : () => store.join(_link.text.trim(), _name.text),
          child: const Text('Ask to join'),
        ),
      ],
    ),
  );

  Widget _notes() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TextField(onChanged: store.find, decoration: const InputDecoration(labelText: 'Search', prefixIcon: Icon(Icons.search))),
      ),
      if (store.unapproved case final code?) ListTile(title: const Text('Approve this device on your other one'), subtitle: Text(code)),
      for (final d in store.devices)
        ListTile(
          title: Text('Is ${d.label} yours?'),
          subtitle: Text(d.code),
          trailing: Wrap(
            children: [
              TextButton(onPressed: () => store.decide(d, approve: true), child: const Text('Approve')),
              TextButton(onPressed: () => store.decide(d, approve: false), child: const Text('No')),
            ],
          ),
        ),
      Expanded(
        child: ListView(
          children: [
            for (final n in store.notes)
              CheckboxListTile(
                key: ValueKey(n.id),
                controlAffinity: ListTileControlAffinity.leading,
                value: n.fields['done'] == true,
                onChanged: (_) => store.toggle(n),
                title: Text('${n.fields['title']}'),
                subtitle: Text('${n.fields['author']}'),
                secondary: IconButton(onPressed: () => store.delete(n), icon: const Icon(Icons.delete_outline), tooltip: 'Delete'),
              ),
          ],
        ),
      ),
      if (store.status.isNotEmpty) Text(store.status),
      Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          controller: _new,
          enabled: store.unapproved == null,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            labelText: 'New note',
            suffixIcon: IconButton(onPressed: _add, icon: const Icon(Icons.add), tooltip: 'Add'),
          ),
        ),
      ),
    ],
  );
}
