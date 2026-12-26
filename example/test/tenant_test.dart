import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindoodb/mindoodb.dart';

/// `flutter test` runs on the Mac, with the library for the Mac.
void main() {
  test('a note', () async {
    await Tenant.load();
    final directory = await Directory.systemTemp.createTemp();
    final team = await Tenant.create('${directory.path}/team', label: 'Our team', name: 'Anna Smith/Acme', password: 'secret');
    final notes = team['notes'];
    final id = await notes.create({'title': 'Milk'});
    expect((await notes.query()).single.id, id);
    await directory.delete(recursive: true);
  });
}
