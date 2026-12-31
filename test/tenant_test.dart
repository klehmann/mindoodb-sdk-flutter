import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mindoodb/mindoodb.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUpAll(() => Tenant.load(library: Platform.environment['MINDOODB_LIBRARY']));
  setUp(() => dir = Directory.systemTemp.createTempSync('mindoodb'));
  tearDown(() => dir.deleteSync(recursive: true));
  final fails = throwsA(anything);

  test('everything on one device', () async {
    final at = '${dir.path}/t';
    expect(Tenant.exists(at), isFalse);
    final team = await Tenant.create(at, label: 'Our team', name: 'anna/team', password: 'secret');
    expect((Tenant.exists(at), team.id.length, team.isAdmin, team.server), (true, 24, true, null));
    expect(await team.label(), 'Our team');
    await expectLater(Tenant.create('$at-x', label: 'x', name: 'cn=anna', password: 'secret'), fails);
    final people = team['people'];
    final ada = await people.create({'name': 'Ada', 'country': 'Spain', 'age': 36});
    await people.create({'name': 'Ben', 'country': 'Spain', 'age': 40});
    await people.create({'name': 'Cleo', 'country': 'France', 'age': 39});
    expect((await people.document(ada))!['name'], 'Ada');
    expect(await people.document('nobody'), isNull);
    const byName = [Sort.ascending('name')];
    List<Object?> names(List<Doc> rows) => [for (final r in rows) r.fields['name']];
    expect(names(await people.query(sortBy: byName)), ['Ada', 'Ben', 'Cleo']);
    await expectLater(people.query(more: {'filter': {'no': 'expression'}}), fails);

    final grown = (field('age') > 36) & (field('country').eq('Spain') | field('name').contains('cl'));
    expect(names(await people.query(where: grown, sortBy: const [Sort.descending('age')], limit: 5)), ['Ben', 'Cleo']);
    expect(names(await people.query(where: ~grown)), ['Ada']);
    expect(names(await people.query(where: field('name').isOneOf(['Ada', 'Eve']))), ['Ada']);

    // A list on the screen.
    final seen = Completer<void>();
    final list = people.observe(sortBy: byName).listen((rows) {
      if (names(rows).last == 'Zoe' && !seen.isCompleted) seen.complete();
    });
    await people.update(ada, {'name': 'Zoe'});
    await seen.future.timeout(const Duration(seconds: 10));
    await list.cancel();
    // Ends at once, also when nothing changes any more.
    final once = Completer<void>();
    final quiet = people.observe().listen((_) => once.complete());
    await once.future.timeout(const Duration(seconds: 10));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await quiet.cancel().timeout(const Duration(seconds: 5));

    final design = {
      'columns': [
        {'name': 'country', 'isCategory': true, 'sorting': 'ascending'},
        {'name': 'name', 'sorting': 'ascending'},
        {'name': 'age', 'totalMode': 'sum'},
      ],
    };
    final closed = await people.view(design);
    expect([for (final r in closed.rows) r.value], ['France', 'Spain']);
    expect(closed.rows[1].totals['age'], 76);
    final open = await people.view(design, page: ViewPage(toggled: {closed.rows[1].entry}));
    expect([for (final r in open.rows) r.place], ['1', '2', '2.1', '2.2']);
    expect((open.rows[1].isOpen, open.next), (true, null));

    Future<List<Object?>> shown(ViewPage page) async => [
      for (final r in (await people.view(design, page: page)).rows) r.value ?? r.values['name'],
    ];
    expect(await shown(const ViewPage(openLevels: 1, count: 2)), ['France', 'Cleo']);
    expect(await shown(const ViewPage(key: 'spain')), ['Spain']);
    expect(await shown(const ViewPage(category: 'Spain', startsWith: 'b')), ['Ben']);
    expect(await shown(const ViewPage(from: 'G', to: 'T')), ['Spain']);
    expect(await shown(ViewPage(ids: [ada], allOpen: true)), ['Spain', 'Zoe']);

    // Step by step.
    String? label(ViewRow? r) => (r?.value ?? r?.values['name']) as String?;
    final nav = await people.navigate(design);
    expect([label(await nav.next()), label(await nav.next()), label(await nav.next()), label(await nav.current())], [
      'France',
      'Spain',
      null,
      'Spain',
    ]);
    expect([label(await nav.lastChild()), label(await nav.previousSibling()), label(await nav.parent())], ['Zoe', 'Ben', 'Spain']);
    await nav.expandAll();
    expect(await nav.rows(backwards: true).map(label).toList(), ['Zoe', 'Ben', 'Spain', 'Cleo', 'France']);
    final inSpain = (await nav.category(['Spain']))!;
    expect([...(await nav.children(inSpain)).map(label)], ['Ben', 'Zoe']);
    expect([...(await nav.categories(from: 'G')).map(label)], ['Spain']);
    final ben = (await nav.documents(of: inSpain, startsWith: 'b')).single;
    expect([ben.path, ben.siblings, ben.isSelected], [['Spain'], 2, false]);
    await nav.select([ben.entry], withCategories: true);
    expect((await nav.selection()).others, {ben.entry, inSpain.entry});
    expect(await nav.rows(selectedOnly: true).map(label).toList(), ['Spain', 'Ben']);
    await nav.setExpansion(await nav.expansion());
    expect(label(await nav.goTo(ben.place)), 'Ben');
    final abe = await people.create({'name': 'Abe', 'country': 'Spain', 'age': 5});
    expect(await nav.update(), (added: 1, removed: 0));
    expect((await nav.current())?.place, '2.2');
    expect((await nav.documentIds('people')).length, 4);
    final inOrder = await nav.sorted([ben.entry, (origin: 'people', id: abe)]);
    expect([for (final e in inOrder) e.id], [abe, ben.id]);
    expect([for (final r in await nav.rowsOf(ben.entry)) r.place], ['2.2']);
    expect((await nav.root()).totals['age'], 120);
    nav.close();
    final list2 = await people.merge(design, [
      ['Spain'],
      ['France'],
    ]);
    final top = await list2.page(count: 3);
    expect([...top.rows.map(label)], ['Abe', 'Ben', 'Cleo']);
    expect([...(await list2.page(after: top.next)).rows.map(label)], ['Zoe']);
    expect(await list2.count(), 4);
    expect(label(await list2.goToCursor(top.rows[1].cursor!)), 'Ben');
    await people.delete(abe);

    await team['guests'].create({'name': 'Gil', 'country': 'Spain', 'age': 1});
    final both = {
      ...design,
      'sources': [
        {'db': 'people'},
        {'db': 'guests'},
      ],
    };
    final spain = await people.view(both, page: const ViewPage(category: 'Spain'));
    expect([for (final r in spain.rows) r.origin], ['people', 'guests', 'people']);

    // Also from another tenant.
    final south = await Tenant.create('${dir.path}/south', label: 'South', name: 'anna/south', password: 'secret');
    await south['people'].create({'name': 'Sam', 'country': 'Spain', 'age': 4});
    final across = {
      ...design,
      'sources': [
        {'db': 'people'},
        {'db': 'people', 'tenant': south.id, 'origin': 'south'},
      ],
    };
    final sum = await people.view(across, page: const ViewPage(key: 'Spain', allOpen: true));
    expect(sum.rows.first.totals['age'], 80);
    expect([for (final r in sum.rows.skip(1)) r.origin], ['people', 'south', 'people']);

    // The same for a view.
    final page = people.observeView(design).firstWhere((p) => p.rows.length == 3);
    final dora = await people.create({'name': 'Dora', 'country': 'Peru', 'age': 1});
    await page.timeout(const Duration(seconds: 10));
    await people.delete(dora);

    await people.enableSearch(['name']);
    expect([for (final h in await people.search('zo')) h.id], [ada]);
    final changes = (await people.history(ada)).changes;
    final first = changes[changes.length - 2];
    expect((first.by, (await people.documentAfter(ada, first))!['name']), ('cn=anna/o=team', 'Ada'));
    await people.restore(ada, first);
    expect((await people.document(ada))!['name'], 'Ada');

    final file = await people.addFile(ada, utf8.encode('hello'), fileName: 'a.txt', mimeType: 'text/plain');
    expect([for (final f in await people.files(ada)) (f.fileName, f.size)], [('a.txt', 5)]);
    expect(await people.readFileRange(ada, file, 1, 3), Uint8List.fromList(utf8.encode('el')));
    await people.saveFile(ada, file, '${dir.path}/copy');
    expect(File('${dir.path}/copy').readAsStringSync(), 'hello');
    await team.pause();
    team.close();
  });

  test('another password', () async {
    final at = '${dir.path}/t';
    final team = await Tenant.create(at, label: 'Our team', name: 'anna/team', password: 'old');
    final id = await team['notes'].create({'title': 'Milk'});
    await expectLater(team.changePassword(from: 'wrong', to: 'new'), fails);
    await team.changePassword(from: 'old', to: 'new');
    team.close();
    await expectLater(Tenant.open(at, password: 'old'), fails);
    final again = await Tenant.open(at, password: 'new');
    expect((await again['notes'].document(id))?['title'], 'Milk');
    again.close();
  });

  test('wrong password', () async {
    final at = '${dir.path}/t';
    (await Tenant.create(at, label: 'Our team', name: 'anna/team', password: 'secret', storage: Storage.files)).close();
    await expectLater(Tenant.open(at, password: 'wrong'), fails);
    (await Tenant.open(at, password: 'secret')).close();
    await expectLater(Tenant.askToJoin('${dir.path}/u', link: 'nonsense', name: 'x', password: 'y', device: 'z'), fails);
  });

  test('kinds of errors', () async {
    final team = await Tenant.create('${dir.path}/t', label: 'Our team', name: 'anna/team', password: 'secret');
    Future<ErrorKind?> kind(Future<void> Function() work) => work().then((_) => null, onError: (Object e) => ErrorKind.of(e));
    expect(await kind(() => Tenant.open('${dir.path}/t', password: 'wrong')), ErrorKind.wrongPassword);
    expect(await kind(team.sync), ErrorKind.noServer);
    expect(await kind(() => team.publish('http://127.0.0.1:9')), ErrorKind.network);
    expect(await kind(() async => team['notes'].query(more: {'filter': {'no': 'expression'}})), ErrorKind.invalid);
    expect(await kind(() async => throw StateError('')), ErrorKind.other);
    const e = MindooException(message: 'slow down', kindName: 'rateLimited', wait: 1.5, isLocked: false);
    expect((e.kind, e.retryAfter, '$e'), (ErrorKind.rateLimited, const Duration(milliseconds: 1500), 'slow down'));
    expect(const MindooException(message: '', kindName: 'later', isLocked: false).kind, ErrorKind.other);
    team.close();
  });

  test('files in pieces', () async {
    final team = await Tenant.create('${dir.path}/t', label: 'Films', name: 'Anna Smith/Acme', password: 'secret');
    final films = team['films'];
    final film = await films.create({'title': 'Sea'});
    final all = Uint8List.fromList([for (var i = 0; i < 900000; i++) i * 7 ~/ 5 % 256]);
    Stream<List<int>> camera(int from, int to) async* {
      for (var at = from; at < to; at += 50000) {
        yield all.sublist(at, at + 50000);
      }
    }

    final id = await films.addFileStream(film, camera(0, 700000), fileName: 'sea.mp4', mimeType: 'video/mp4');
    await films.appendToFile(film, id, camera(700000, 900000));
    Stream<List<int>> broken() async* {
      yield* camera(0, 700000);
      throw StateError('no camera');
    }

    await expectLater(films.addFileStream(film, broken(), fileName: 'half.mp4', mimeType: 'video/mp4'), throwsStateError);
    expect([for (final f in await films.files(film)) f.fileName], ['sea.mp4']);

    final file = await films.openFile(film, id);
    expect(file.size, 900000);
    expect(await file.read(262100, 100), all.sublist(262100, 262200));
    expect(((await file.read(899990, 100)).length, (await file.read(900000, 1)).length), (10, 0));
    expect([await for (final piece in file.pieces(100000)) ...piece], all.sublist(100000));
    file.close();
    team.close();
  });

  test('kinds of values', () async {
    final team = await Tenant.create('${dir.path}/t', label: 'Films', name: 'Anna Smith/Acme', password: 'secret');
    final films = team['films'];
    final day = DateTime.fromMillisecondsSinceEpoch(1800000000123, isUtc: true);
    final cover = Uint8List.fromList([1, 255]);
    final id = await films.create({'title': 'Sea', 'state': atomic('open'), 'likes': counter(2), 'released': day, 'cover': cover});
    final film = (await films.document(id))!;
    expect((film['state'], film['likes'], film.date('released'), film.date('none')), ('open', 2, day, null));
    expect(film.bytes('cover'), cover);

    expect(await films.query(where: field('released').eq(day) & (field('released') < DateTime.now().add(const Duration(days: 365)))), hasLength(1));
    final seen = await films.text(id, 'title');
    await films.edit(
      id,
      (film) => film
        ..set(['cast', 'lead'], 'Eva')
        ..set('released', DateTime.utc(1970))
        ..add('likes', 3)
        ..append('tags', ['blue', 'green'])
        ..insert('tags', 0, ['red'])
        ..removeItems('tags', 1)
        ..write('title', 'The Sea')
        ..writeSpans('review', const [Span('A '), Span('great', {'bold': true}), Span(' film')])
        ..remove('cover'),
    );
    await films.edit(id, (film) => film.write('title', 'Sea and Sky'), since: seen);
    await films.edit(id, (film) => film
      ..replaceText('review', 0, 1, 'One')
      ..format('review', 0, 3, {'em': true}));
    expect((await films.document(id))!..removeWhere((name, _) => name.startsWith('_')), {
      'title': 'The Sea and Sky', 'state': 'open', 'likes': 5, 'tags': ['red', 'green'], 'cast': {'lead': 'Eva'},
      'released': '1970-01-01T00:00:00.000Z', 'review': 'One great film',
    });
    final review = (await films.text(id, 'review'))!;
    expect([for (final s in review.spans) (s.text, s.marks.keys.join())], [('One', 'em'), (' ', ''), ('great', 'bold'), (' film', '')]);
    expect(await films.text('nobody', 'title'), isNull);
    team.close();
  });

  test('databases on this device', () async {
    final at = '${dir.path}/local';
    final team = await Tenant.create(at, label: 'Our team', name: 'anna/team', password: 'secret');
    Future<List<(String, int)>> here() async => [for (final d in await team.databases()) (d.name, d.unsent)];
    for (final db in ['notes', 'films']) {
      await team[db].create({'title': db});
    }
    expect(await here(), [('films', 1), ('notes', 1)]);
    await expectLater(team.deleteDatabase('notes'), throwsA(anything));
    await team.deleteDatabase('notes', unsentToo: true);
    expect(await here(), [('films', 1)]);
    await expectLater(team.deleteFromDevice(), throwsA(anything));
    await team.deleteFromDevice(anyway: true);
    expect(Tenant.exists(at), false);
  });

  // At a server that runs already: see interop/joining.sh.
  final server = Platform.environment['MINDOODB_SERVER_URL'];
  test('all ways into a tenant', skip: server == null ? 'no MINDOODB_SERVER_URL' : null, timeout: const Timeout(Duration(minutes: 3)), () async {
    Future<Tenant> enter(String name, {String? server}) async {
      for (var i = 0; i < 30; i++) {
        if (await Tenant.enter('${dir.path}/$name', password: 'secret', server: server) case final team?) return team;
        await Future<void>.delayed(const Duration(seconds: 3));
      }
      throw StateError('nobody let $name in');
    }

    Future<String> ask(String at, String name, String device) =>
        Tenant.requestToJoin('${dir.path}/$at', name: name, password: 'secret', device: device);
    Future<List<Object?>> titles(Tenant team) async {
      expect((await team.sync(['notes'])).refused, 0);
      return [for (final row in await team['notes'].query(sortBy: const [Sort.ascending('title')])) row['title']];
    }

    Future<void> add(Tenant team, String title) async {
      await team['notes'].create({'title': title});
      expect((await team.sync(['notes'])).refused, 0);
    }

    final environment = Platform.environment;
    final anna = await Tenant.create('${dir.path}/anna', label: 'Our team', name: 'Anna Smith/Acme', password: 'secret');
    final user = await File(environment['MINDOODB_SERVER_USER']!).readAsString();
    await anna.publish(server!, user: user, password: environment['MINDOODB_SERVER_PASSWORD']!);
    await add(anna, 'A');

    // A device of her own, without an administrator.
    final request = await ask('tablet', 'Anna Smith/Acme', 'Tablet');
    expect(await Tenant.waitingRequest('${dir.path}/tablet'), request);
    final seen = await anna.readRequest(request);
    expect((seen.device, seen.isOwnName, seen.code), ('Tablet', true, await Tenant.waitingCode('${dir.path}/tablet')));
    expect(await anna.canAddDevices(), isTrue);
    await anna.addOwnDevice(request);
    final tablet = await enter('tablet', server: server);
    expect((await tablet.isApproved(), tablet.isAdmin), (true, false));
    expect(await titles(tablet), ['A']);
    await add(tablet, 'B');
    expect([for (final d in await anna.ownDevices()) (d.label, d.code)], [('Tablet', tablet.deviceCode)]);

    // Somebody else: the administrator lets them in, and they add a device themselves.
    final from = await ask('ben', 'Ben Miller/Acme', 'Phone');
    await expectLater(anna.addOwnDevice(from), fails);
    await anna.decideRequest(await anna.readRequest(from), accept: true);
    final ben = await enter('ben', server: server);
    expect(await titles(ben), ['A', 'B']);
    await ben.addOwnDevice(await ask('ben-2', 'Ben Miller/Acme', 'Tablet'));
    final second = await enter('ben-2', server: server);
    expect(await titles(second), ['A', 'B']);
    await add(second, 'C');

    // With a link for one person.
    final link = await anna.invite(person: 'Cleo Jones/Acme');
    await Tenant.askToJoin('${dir.path}/cleo', link: link, name: 'Cleo Jones/Acme', password: 'secret', device: 'Phone');
    final waiting = (await anna.joinRequests()).single;
    expect((waiting.name, waiting.isProven, waiting.problems.length), ('cn=Cleo Jones/o=Acme', true, 0));
    await anna.decideRequest(waiting, accept: true);
    final cleo = await enter('cleo');
    await add(cleo, 'D');
    for (final team in [cleo, ben, anna, tablet]) {
      expect(await titles(team), ['A', 'B', 'C', 'D']);
    }

    // What nobody keeps. Whoever does not listen yet hears nothing, so it is said until somebody does.
    final live = anna['notes'].live();
    final heard = <LiveMessage>[], echoes = <LiveMessage>[];
    final listening = [ben['notes'].live().messages.listen(heard.add), live.messages.listen(echoes.add)];
    for (var i = 0; i < 100 && heard.isEmpty; i++) {
      await live.send('typing', {'room': 'lobby'});
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    expect((heard.first.from, heard.first.kind), ('cn=Anna Smith/o=Acme', 'typing'));
    expect(heard.first.data, {'room': 'lobby'});
    expect(heard.first.date.difference(DateTime.now()).abs() < const Duration(minutes: 1) && echoes.isEmpty, true);
    await live.send('done');
    for (var i = 0; i < 100 && heard.last.kind != 'done'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect((heard.last.kind, heard.last.data), ('done', null));
    for (final l in listening) {
      await l.cancel();
    }
    await expectLater(live.send(''), throwsA(anything));

    // The administrator's key in parts.
    expect((await anna.adminKey.state()).access, AdminAccess.whole);
    final own = (await anna.administration.members()).singleWhere((m) => m.isMe).devices;
    final phone = own.singleWhere((d) => d.isThis);
    expect((own.singleWhere((d) => !d.isThis).addedBy, phone.addedBy), (phone.id, null));
    await expectLater(anna.adminKey.share(devices: []), throwsA(anything));
    final sheet = await anna.adminKey.share(devices: own);
    expect((sheet.devices.length, sheet.devices.contains('Tablet')), (2, true));
    await anna.adminKey.lock();
    expect(((await anna.adminKey.state()).access, anna.isAdmin), (AdminAccess.locked, true));
    await tablet.sync();
    await tablet.adminKey.ask('Let Dora in');
    await anna.sync();
    final asked = (await anna.adminKey.requests()).single;
    expect((asked.device, asked.reason), ('Tablet', 'Let Dora in'));
    await anna.adminKey.answer(asked, allow: true);
    await tablet.sync();
    final open = await tablet.adminKey.state();
    expect((open.access, open.openUntil!.isAfter(DateTime.now())), (AdminAccess.open, true));
    expect(open.devices, sheet.devices);
    await tablet.adminKey.lock();
    expect((await tablet.adminKey.askAndWait('Nobody looks', timeout: const Duration(milliseconds: 200))).access, AdminAccess.asked);
    final answer = tablet.adminKey.askAndWait('Once more');
    for (var isThere = false; !isThere;) {
      await anna.sync();
      for (final r in (await anna.adminKey.requests()).where((r) => r.reason == 'Once more')) {
        await anna.adminKey.answer(r, allow: false);
        isThere = true;
      }
    }
    expect((await answer).access, AdminAccess.refused);
    await anna.adminKey.open(sheet.code);
    expect((await anna.adminKey.state()).access, AdminAccess.open);
    // All devices are lost, and two people help.
    expect(await anna.recovery.contacts(), isNull);
    await anna.recovery.setContacts(['Ben Miller/Acme', 'Cleo Jones/Acme']);
    final protection = await anna.recovery.protection();
    expect((protection.hasContacts, protection.hasSheet, protection.isProtected), (true, false, true));
    for (final team in [ben, cleo]) {
      await team.sync();
    }
    expect(await ben.recovery.peopleToHelp(), ['cn=Anna Smith/o=Acme']);
    final help = [for (final team in [ben, cleo]) await team.recovery.help('Anna Smith/Acme')];
    final back =
        await Tenant.recover('${dir.path}/back', password: 'secret', device: 'New phone', help: help) ?? await enter('back');
    expect(await titles(back), ['A', 'B', 'C', 'D']);
    final contacts = (await back.recovery.contacts())!;
    expect((contacts.names.length, contacts.isActive), (2, true));
    expect(DateTime.now().difference(contacts.date).inMinutes, lessThan(10));
    await back.recovery.removeContacts();
    expect(await back.recovery.createSheet(password: 'my first school'), isNotEmpty);
    expect((await back.recovery.protection()).hasSheet, isTrue);
    await back.recovery.removeSheets();
    back.close();

    // Groups and rights.
    final administration = anna.administration;
    await administration.addToGroup('Editors', ['Ben Miller/Acme']);
    final group = (await administration.groups()).single;
    expect((group.name, group.members.single), ('editors', 'cn=Ben Miller/o=Acme'));
    expect(await administration.access(), isNull);
    await administration.setAccess(const Access(change: false, delete: false, undelete: false));
    expect((await administration.access('notes'))!.change, isFalse);
    const conditions = [
      {'key': 'title', 'op': 'equals', 'value': 'A'},
    ];
    final rule = await administration.setRule(
      const AccessRule(AccessOperation.change, database: 'notes', groups: ['Editors'], conditions: conditions),
    );
    final stored = (await administration.rules()).single;
    expect((stored.id, stored.groups.single, stored.allow), (rule, 'Editors', true));
    expect(stored.conditions, conditions);
    expect(await administration.setRule(stored), rule);
    await expectLater(cleo.administration.deleteRule(rule), fails);
    for (final team in [anna, ben, cleo]) {
      await team.sync(['notes']);
    }
    final first = (await anna['notes'].query(sortBy: const [Sort.ascending('title')])).first.id;
    Future<bool> may(Tenant team) => team['notes'].can(AccessOperation.change, id: first, fields: {'title': 'A'});
    expect((await may(ben), await may(cleo), await cleo['notes'].can(AccessOperation.create)), (true, false, true));
    await expectLater(cleo['notes'].update(first, {'title': 'Z'}), fails);
    await administration.clearAccess();
    // Somebody leaves.
    await administration.removeMember('Cleo Jones/Acme', wipe: true);
    final left = (await administration.members()).singleWhere((m) => m.name == 'cn=Cleo Jones/o=Acme');
    expect((left.isMe, left.devices.single.isRemoved, left.devices.single.shallWipe), (false, true, true));
    await anna.sync();
    await expectLater(cleo.sync(), fails);

    // A device is taken back.
    await ben.removeOwnDevice((await ben.ownDevices()).single);
    await ben.sync();
    expect(await ben.ownDevices(), isEmpty);
    await expectLater(second.sync(['notes']), fails);
    for (final team in [anna, tablet, ben, second, cleo]) {
      team.close();
    }
  });

  test('more for administrators', skip: server == null ? 'no MINDOODB_SERVER_URL' : null, timeout: const Timeout(Duration(minutes: 3)), () async {
    final environment = Platform.environment;
    final anna = await Tenant.create('${dir.path}/anna', label: 'Our team', name: 'Anna Smith/Acme', password: 'secret');
    final user = await File(environment['MINDOODB_SERVER_USER']!).readAsString();
    await anna.publish(server!, user: user, password: environment['MINDOODB_SERVER_PASSWORD']!);
    Future<Tenant> join(String at, String name) async {
      final request = await Tenant.requestToJoin('${dir.path}/$at', name: name, password: 'secret', device: 'Laptop');
      await anna.decideRequest(await anna.readRequest(request), accept: true);
      await anna.sync();
      for (var i = 0; i < 30; i++) {
        if (await Tenant.enter('${dir.path}/$at', password: 'secret', server: server) case final team?) return team;
        await Future<void>.delayed(const Duration(seconds: 3));
      }
      throw StateError('nobody let $name in');
    }

    final ben = await join('ben', 'Ben Miller/Acme'), cleo = await join('cleo', 'Cleo Jones/Acme');
    Future<void> sync([List<String> databases = const []]) async {
      for (final team in [anna, ben, cleo, anna]) {
        await team.sync(databases);
      }
    }

    final Tenant(:administration, :keys, :provisioning, :guests) = anna;

    // Another administrator.
    final request = await ben.administration.requestToBeAdmin(device: 'Laptop', password: 'secret');
    final asked = await administration.readAdminRequest(request);
    expect((asked.name, asked.label, asked.code.isEmpty), ('cn=Ben Miller/o=Acme', 'Laptop', false));
    await administration.addAdmin(request);
    await sync();
    expect(((await ben.adminKey.state()).isFounder, (await anna.adminKey.state()).isFounder, ben.isAdmin), (false, true, true));
    await ben.administration.addToGroup('Sales', ['Cleo Jones/Acme']);
    final admin = (await administration.admins()).single;
    expect((admin.name, admin.status, admin.until, admin.from.year > 2000), ('cn=Ben Miller/o=Acme', AdminStatus.active, null, true));
    await administration.endAdmin(admin);
    expect((await administration.admins()).single.status, AdminStatus.ended);
    await administration.resumeAdmin(admin);

    // A key for some.
    await keys.create('board', title: 'The board', people: ['Ben Miller/Acme']);
    final secret = await anna['notes'].create({'title': 'Secret'}, key: 'board');
    await anna['notes'].create({'title': 'Open'});
    await sync(['notes']);
    Future<int> count(Tenant team) async => (await team['notes'].query()).length;
    expect((await count(ben), await count(cleo)), (2, 1));
    final key = (await keys.all()).single;
    expect((key.id, key.title, key.comment, key.people.length, key.isHere), ('board', 'The board', null, 2, true));
    await keys.share('board', ['Cleo Jones/Acme']);
    await keys.unshare('board', ['Ben Miller/Acme']);
    await sync(['notes']);
    expect(await count(cleo), 2);
    await administration.setAccess(const Access());
    await keys.setForDatabase('minutes', 'board');
    expect(await keys.ofDatabase('minutes'), 'board');
    await keys.setForDatabase('minutes', null);
    await keys.delete('board');
    expect((await keys.all()).length, 0);

    // Erased everywhere.
    await administration.purge('notes', [secret], reason: 'By mistake');
    final purge = (await administration.purges()).single;
    expect((purge.documents.single, purge.reason, purge.date.year > 2000), (secret, 'By mistake', true));
    await sync(['notes']);
    expect((await count(anna), await count(cleo)), (1, 1));

    // Links for guests.
    expect(await guests.access(), null);
    await guests.setAccess(const GuestAccess());
    expect((await guests.access())!.maxDays, 90);
    final report = await anna['notes'].create({'title': 'Report'});
    await anna['notes'].addFile(report, Uint8List.fromList([72, 105]), fileName: 'a.txt', mimeType: 'text/plain');
    final read = await guests.createReadLink('notes', report, name: 'Anna', pin: '4711', days: 14, limit: 5);
    final info = await Guests.read('https://example.org/guest#${read.link}');
    expect((info.name, info.isUpload), ('Anna', false));
    await expectLater(
      Guests.open(read.link, pin: '0000'),
      throwsA(isA<GuestRefused>().having((e) => (e.isLocked, e.attemptsLeft! > 0), 'refusal', (false, true))),
    );
    final content = await Guests.open(read.link, pin: '4711');
    expect((content.fields['title'], content.files.single.fileName), ('Report', 'a.txt'));
    expect(content.files.single.data, [72, 105]);
    final upload = await guests.createUploadLink('gfolders_in', readers: ['Ben Miller/Acme'], name: 'Anna', pin: '4711', days: 14, limit: 5);
    final sent = await Guests.send(
      upload.link,
      pin: '4711',
      type: 'application',
      fields: {'title': 'From outside'},
      files: [GuestFile('b.bin', Uint8List(100000))],
    );
    await sync(['gfolders_in']);
    final got = (await ben['gfolders_in'].document(sent))!;
    expect((got['title'], got['type'], (await ben['gfolders_in'].files(sent)).single.size), ('From outside', 'application', 100000));
    final mine = (await guests.links()).firstWhere((l) => l.isUpload);
    expect((mine.id, mine.isRevoked, mine.until.isAfter(DateTime.now())), (upload.id, false, true));
    expect((await guests.usage(mine))!.documents, 1);
    await guests.setPin(mine, '0815');
    await expectLater(Guests.send(upload.link, pin: '4711', type: 'application', fields: {}), fails);
    await guests.revoke(mine);
    expect((await guests.links()).any((l) => l.isUpload && l.isRevoked), true);

    // What programs do.
    const audience = Audience(groups: ['Sales']);
    await provisioning.publishApp(const PublishedApp('crm', title: 'Customers', data: {'url': 'https://example.org'}, audience: audience));
    await provisioning.publishSyncSetup(const SyncSetup('sales', databases: ['customers'], isRequired: true, audience: audience));
    await provisioning.setService(Service.llm, {'denyUse': true});
    await administration.setGroupMail('Sales', 'sales@example.org');
    final mailbox = await administration.createTeamMailbox('Sales');
    await sync();
    expect((await provisioning.apps()).single.data, {'url': 'https://example.org'});
    expect(((await provisioning.myApps()).length, (await cleo.provisioning.myApps()).single.title), (0, 'Customers'));
    final database = (await cleo.provisioning.myDatabases()).single;
    expect((database.database, database.isRequired), ('customers', true));
    expect((await cleo.provisioning.service(Service.llm))!['denyUse'], true);
    expect((await cleo.administration.groupMails()).single.address, 'sales@example.org');
    expect((await cleo.administration.teamMailboxes()).single.id, mailbox);
    await provisioning.publishSyncSetup((await provisioning.syncSetups()).single);
    await provisioning.withdrawSyncSetup('sales');
    await provisioning.withdrawApp('crm');
    await provisioning.setService(Service.llm, null);
    await administration.setGroupMail('Sales', null);
    await administration.removeTeamMailbox('Sales');
    expect(((await provisioning.apps()).length, (await provisioning.syncSetups()).length, await provisioning.service(Service.llm)), (0, 0, null));

    // Servers and databases.
    await administration.distrustServer((await administration.trustedServers()).single);
    expect((await administration.trustedServers()).length, 0);
    await administration.trustServer(server);
    await administration.setAllowedDatabases(['notes']);
    expect(await administration.allowedDatabases(), ['notes']);
    await expectLater(anna['other'].create({}), fails);
    await administration.setAllowedDatabases(null);
    expect(await administration.allowedDatabases(), null);
    for (final team in [anna, ben, cleo]) {
      team.close();
    }
  });

  // With a server: `cargo run --release -p mdb-server --example team -- DIR` prints a link and lets everyone in.
  final link = Platform.environment['MINDOODB_LINK'];
  test('joining and syncing', skip: link == null ? 'no MINDOODB_LINK' : null, timeout: const Timeout(Duration(minutes: 2)), () async {
    Future<Tenant> join(String name) async {
      final at = '${dir.path}/$name';
      await Tenant.askToJoin(at, link: link!, name: '$name ${DateTime.now().microsecondsSinceEpoch}/Acme', password: 'secret', device: 'Mac');
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (await Tenant.enter(at, password: 'secret') case final team?) return team;
      }
      throw StateError('nobody let $name in');
    }

    final eva = await join('Eva');
    final steps = <double>[];
    final result = await eva.sync(['notes'], (p) => steps.add(p.fraction));
    expect((result.received > 0, result.cancelled, steps.last), (true, false, 1));
    expect(steps, [...steps]..sort());
    expect(await eva['notes'].query(), isNotEmpty);
    final stopped = eva.sync([], (_) => eva.cancelSync());
    expect((await stopped).cancelled, isTrue);
    expect((await eva.sync()).cancelled, isFalse);

    // Without the server.
    final ben = await join('Ben');
    await eva.startDirect(label: "Eva's Mac", reach: Reach.machine);
    await ben.startDirect(label: "Ben's Mac", reach: Reach.machine);
    expect(eva.isDirect, isTrue);
    for (final team in [eva, ben, eva]) {
      await team.sync(['notes']);
    }
    final id = await eva['notes'].create({'title': 'Directly'});
    Device? device;
    for (var i = 0; i < 100 && device == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      device = (await ben.devices()).where((d) => d.label == "Eva's Mac" && d.isNearby).firstOrNull;
    }
    expect((device!.name.startsWith('cn=Eva'), device.isMine), (true, false));
    expect((await ben.syncWith(device, ['notes'])).received, 1);
    expect((await ben['notes'].document(id))!['title'], 'Directly');
    await eva.stopDirect();
    await expectLater(ben.syncWith(device), throwsA(anything));
    await ben.stopDirect();
    ben.close();
    eva.close();
  });

  test('drafts', () async {
    final dir = await Directory.systemTemp.createTemp('mindoodb');
    addTearDown(() => dir.delete(recursive: true));
    final team = await Tenant.create('${dir.path}/t', label: 'Our team', name: 'anna/team', password: 'secret');
    final films = team['films'];
    final alien = await films.create({'title': 'Alien', 'year': 1979});
    final cats = await films.create({'title': 'Cats'});
    final many = await films.changeAll([
      (alien, {'set': {'seen': true}}),
      ('none', {'set': {'seen': true}}),
      (cats, {'set': {'seen': false}}),
    ]);
    expect(many.changed, [alien, cats]);
    expect(many.skipped, ['none']);
    await films.delete(cats);
    final back = await films.undeleteAll([alien, cats]);
    expect((back.changed.single, back.skipped.single), (cats, alien));
    final draft = await team.createDraft('Clean up');
    expect(draft.label, 'Clean up');
    final changed = draft['films'];
    await changed.update(alien, {'title': 'Aliens'});
    await changed.delete(cats);
    await changed.create({'title': 'Dune'});
    Future<List<Object?>> titles(Database db) async => [for (final d in await db.query(sortBy: const [Sort.ascending('title')])) d['title']];
    expect(await titles(changed), ['Aliens', 'Dune']);
    expect(await titles(films), ['Alien', 'Cats']);
    final before = await films.changedDocuments(limit: 1);
    expect((before.docs.length, before.more), (1, true));
    final rest = await films.changedDocuments(since: before.next);
    expect((rest.docs.single.id, rest.docs.single.fields!['title'], rest.more), (cats, 'Cats', false));
    final all = (await draft.changes()).single;
    expect((all.name, all.created, all.changed, all.deleted), ('films', 1, 1, 1));
    expect(all.docs.first, (id: alien, kind: DraftKind.changed));
    final difference = await draft.difference('films', alien);
    expect(difference.fields, [(field: 'title', before: 'Alien', after: 'Aliens')]);
    expect(await draft.commit('films', [alien]), isFalse);
    await draft.discard('films', [cats]);
    expect([for (final d in await team.drafts()) d.id], [draft.id]);
    expect(await draft.commit(), isTrue);
    expect(await titles(films), ['Aliens', 'Cats', 'Dune']);
    expect(await team.drafts(), isEmpty);
    expect((await films.changedDocuments(since: rest.next)).docs.length, 2);
    await expectLater(changed.query(), fails);
  });

  test('agents and history', () async {
    final dir = await Directory.systemTemp.createTemp('mindoodb');
    addTearDown(() => dir.delete(recursive: true));
    final team = await Tenant.create('${dir.path}/t', label: 'Our team', name: 'anna/team', password: 'secret');
    final deals = team['deals'];
    expect(await deals.historySetup(), isNull);
    await expectLater(deals.agentRuns(), throwsA(anything));
    await deals.setHistorySetup(const HistorySetup(['state', 'amount'], coalesceAgentRuns: true, retentionDays: 30));
    final setup = (await deals.historySetup())!;
    expect(setup.fields, ['state', 'amount']);
    expect((setup.confirmed, setup.coalesceAgentRuns, setup.retentionDays), (false, true, 30));

    Future<void> pause() => Future.delayed(const Duration(milliseconds: 5));
    final from = DateTime.now();
    final id = await deals.create({'state': atomic('open'), 'amount': 5}, idPrefix: 'deal');
    await deals.create({'state': atomic('open')});
    expect(id, startsWith('deal_'));
    await expectLater(deals.create({}, idPrefix: 'Deal!'), throwsA(anything));
    expect([for (final d in await deals.query(idPrefix: 'deal')) d.id], [id]);
    await pause();
    const agent = Agent('mcp', tool: 'deals/close', model: 'large', runId: 'r1');
    final draft = await team.createDraft();
    await draft['deals'].asAgent(agent).edit(id, (d) => d.set('state', atomic('won')));
    expect(await draft.commit(), isTrue);
    await pause();
    const confirmed = Agent('mcp', confirmed: true);
    await deals.asAgent(confirmed).update(id, {'amount': 7});
    await expectLater(deals.asAgent(const Agent('')).create({}), throwsA(anything));
    expect([for (final c in (await deals.history(id)).changes) c.agent], [null, agent, confirmed]);

    final to = DateTime.now().add(const Duration(milliseconds: 2));
    List<Object?> values(HistoryRows found) => [for (final r in found.rows) r.value];
    final found = await deals.queryHistory(docId: id, fields: ['state']);
    expect(values(found), ['open', 'won']);
    expect((found.total, found.coverage), (2, HistoryCoverage.partial));
    final won = found.rows.last;
    expect((found.rows.first.validTo, won.validTo, won.agent, won.by), (won.validFrom, null, agent, 'cn=anna/o=team'));
    expect(values(await deals.queryHistory(time: HistoryTime.asOf(won.validFrom), docId: id, fields: ['state'])), ['open']);
    expect(values(await deals.queryHistory(byAgent: true, newestFirst: true)), [7, 'won']);

    final last = await deals.agentRuns(limit: 1);
    expect((last.runs.single.confirmed, last.runs.single.runId), (true, null));
    final before = await deals.agentRuns(from: from, after: last.next);
    expect((before.runs.single.runId, before.runs.single.docs.single.docId, before.next), ('r1', id, null));

    final times = (await deals.durations('state', from: from, to: to, idPrefix: 'deal')).values;
    expect([for (final t in times) t.value], unorderedEquals(['open', 'won']));
    expect(times.every((t) => t.count == 1 && t.docs == 1 && t.totalMs > 0), isTrue);
    final ways = (await deals.transitions('state', from: from, to: to)).transitions;
    expect(ways.any((t) => t.from == 'open' && t.to == 'won' && t.avgAfterMs! > 0), isTrue);
    final trend = await deals.trend(
      Bucket.day,
      from: from,
      to: to,
      where: field('state').eq('won'),
      groupBy: 'state',
      totals: {
        'sum': {'op': 'sum', 'field': 'amount'},
      },
    );
    expect((trend.points.last.key, trend.points.last.count, trend.points.last.totals['sum']), ('won', 1, 7));
    final stats = (await deals.changeStats(ChangesBy.agent, from: from, to: to, idPrefix: 'deal')).stats;
    expect((stats.first.key, stats.first.changes), ('agent', 2));

    final first = await deals.scanEntries(limit: 1);
    expect((first.more, first.entries.single.by, first.entries.single.receivedAt), (true, 'cn=anna/o=team', null));
    final rest = await deals.scanEntries(since: first.next);
    expect((rest.more, [...first.entries, ...rest.entries].where((e) => e.docId == id).length), (false, 3));
    expect((await deals.scanEntries(since: rest.next)).entries, isEmpty);
    await deals.setHistorySetup(null);
    expect(await deals.historySetup(), isNull);
  });

  test('more with documents', () async {
    final dir = await Directory.systemTemp.createTemp('mindoodb');
    addTearDown(() => dir.delete(recursive: true));
    final team = await Tenant.create('${dir.path}/t', label: 'Our team', name: 'anna/team', password: 'secret');
    final (notes, others, again) = (team['notes'], team['others'], team['again']);
    final mine = await notes.create({'title': 'Mine'}, readers: []);
    expect([for (final r in (await notes.readers(mine))!) r.isDevice], [false]);
    await expectLater(notes.addReaders(mine, ['nobody/team']), throwsA(anything));
    final id = await notes.create({'title': 'One', 'state': atomic('new')});
    expect(await notes.readers(id), isNull);

    Future<void> pause() => Future.delayed(const Duration(milliseconds: 5));
    await pause();
    final before = DateTime.now();
    await pause();
    final seen = await notes.text(id, 'title');
    for (final state in ['done', 'late']) {
      await notes.edit(id, (n) => n.set('state', atomic(state)), since: seen);
    }
    final conflict = (await notes.conflicts(id)).single;
    expect((conflict.field, conflict.values.toSet().containsAll(['done', 'late'])), ('state', true));
    await notes.update(id, {'state': atomic('done')});
    expect(await notes.conflicts(id), isEmpty);
    expect((await notes.asOf(before).document(id))!['state'], 'new');
    expect(await notes.asOf(before, confirmed: true).document(id), isNull);
    await expectLater(notes.asOf(before).create({}), throwsA(anything));

    final copy = await notes.copy(id, others);
    expect((copy == id, (await others.document(copy))!['title']), (false, 'One'));
    expect(await notes.copy(id, others, keepId: true, history: true), id);
    await notes.addFile(id, Uint8List.fromList([1, 2, 3]), fileName: 'a.pdf', mimeType: 'application/pdf');
    expect(await again.importDocuments(await notes.exportDocuments([id])), [id]);
    expect((await again.files(id)).single.size, 3);

    await notes.enableSearch([], files: true);
    expect(await notes.readFiles((_) => throw StateError('broken')), 1);
    expect(await notes.readFiles((f) async => 'cucumber ${(await notes.readFile(f.docId, f.id)).length} ${f.fileName}'), 0);
    expect([for (final h in await notes.search('cucumber')) h.id], [id]);
    team.close();
    await Tenant.delete('${dir.path}/t');
    expect(Tenant.exists('${dir.path}/t'), isFalse);
  });

  test('vectors', () async {
    final dir = await Directory.systemTemp.createTemp('mindoodb');
    addTearDown(() => dir.delete(recursive: true));
    final films = (await Tenant.create('${dir.path}/t', label: 'Our team', name: 'anna/team', password: 'secret'))['films'];
    Future<void> add(String title, int year, List<double> meaning) =>
        films.create({'title': title, 'year': year, 'meaning': Float32List.fromList(meaning)});
    await add('Cat', 1990, [1, 0, 0.1]);
    await add('Dog', 2000, [1, 0.8, 0]);
    await add('Car', 2010, [0, 1, 0]);
    await films.enableSearch([], vectors: ['meaning']);
    const near = Near('meaning', [1, 0, 0], limit: 2);
    final found = await films.query(near: near);
    expect([for (final d in found) d['title']], ['Cat', 'Dog']);
    expect(found.first.nearness, closeTo(0.995, 0.01));
    expect([for (final d in await films.query(near: near, where: field('year') > 1995)) d['title']], ['Dog', 'Car']);
    expect([for (final d in await films.query(near: near, sortBy: const [Sort.nearness])) d['title']], ['Cat', 'Dog']);
  });

  test('places', () async {
    final dir = await Directory.systemTemp.createTemp('mindoodb');
    addTearDown(() => dir.delete(recursive: true));
    final sites = (await Tenant.create('${dir.path}/t', label: 'Our team', name: 'anna/team', password: 'secret'))['sites'];
    await sites.create({'title': 'Tower', 'lat': 52.5208, 'lng': 13.4094});
    await sites.create({'title': 'Gate', 'lat': 52.5163, 'lng': 13.3777, 'year': 1791});
    await sites.create({
      'title': 'Lagoon',
      'at': {'y': -17.8, 'x': 179.9},
    });
    List<Object?> titles(List<Doc> docs) => [for (final d in docs) d['title']];
    final near = await sites.query(geo: Geo.around(52.52, 13.405, radius: 1000));
    expect(titles(near), ['Tower']);
    expect(near.first.distance, closeTo(311, 5));
    final here = Geo.around(52.52, 13.405);
    expect(titles(await sites.query(geo: here)), ['Tower', 'Gate']);
    expect(titles(await sites.query(geo: here, where: field('year').exists, sortBy: const [Sort.distance])), ['Gate']);
    await sites.enableQueries(['at.y', 'at.x'], [['lat', 'lng']]);
    expect(titles(await sites.query(geo: Geo.around(52.52, 13.405, radius: 1000))), ['Tower']);
    final map = Geo.within(south: -20, west: 170, north: 0, east: -170).fields('at.y', 'at.x');
    expect(titles(await sites.query(geo: map)), ['Lagoon']);
  });

  test('documents that belong together', () async {
    final dir = await Directory.systemTemp.createTemp('mindoodb');
    addTearDown(() => dir.delete(recursive: true));
    final team = await Tenant.create('${dir.path}/t', label: 'Our team', name: 'anna/team', password: 'secret');
    final invoices = team['invoices'];
    final acme = await team['customers'].create({'name': 'Acme'});
    final invoice = await invoices.create({'total': 120, 'customer': acme});
    await invoices.create({'invoice': invoice, 'amount': 80});
    const lines = "v.eq(v.field('invoice'), v.parentDocId())";
    final found = await invoices.query(
      where: field('total') > 100,
      more: {
        'include': {
          'customer': {'db': 'customers', 'cardinality': 'one', 'localKey': 'customer'},
          'lines': {'cardinality': 'many', 'filter': lines},
        },
        'related': {
          'sum': {
            'filter': lines,
            'totals': {
              'open': {'op': 'sum', 'field': 'amount'},
            },
          },
        },
      },
    );
    expect(found.single.includes!['customer']['fields']['name'], 'Acme');
    expect(found.single.includes!['lines'][0]['fields']['amount'], 80);
    expect(found.single.related!['sum']['totals']['open'], 80);
  });
}
