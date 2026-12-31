# MindooDB for Flutter

MindooDB is a database that people share: documents and files that are on the device, work without a connection, and sync with others
through a server that cannot read them. This package has all of it for Flutter and Dart, with its own small library inside. No other
program has to run on the device, and no account with anybody is needed.

> **Early version.** Version 0.0.9 is for trying it out. Names may still change.

MindooDB has the [Apache License 2.0](LICENSE): apps with it can be sold, and need not be open. `THIRD-PARTY.txt` has the licences of what is
built in, such as SQLCipher. Apps have to show these to people, usually on a page "Licences".

## Add it to an app

Flutter 3.38 (Dart 3.10) or later; iOS 17, Android 8 (API level 26), macOS 14. In the `pubspec.yaml`:

```yaml
dependencies:
  mindoodb:
    git:
      url: https://github.com/klehmann/mindoodb-sdk-flutter
      ref: 0.0.9
```

The library for each platform is in the package and gets into the app by
itself. In the Xcode project set the deployment target to iOS 17 or macOS 14, and in `android/app/build.gradle.kts` `minSdk = 26`.

## First steps

```dart
import 'package:mindoodb/mindoodb.dart';

await Tenant.load();
final directory = '${(await getApplicationSupportDirectory()).path}/team'; // of the package path_provider
final team = Tenant.exists(directory)
    ? await Tenant.open(directory, password: password)
    : await Tenant.create(directory, label: 'Our shopping', name: 'Anna Smith/Acme', password: password);

final list = team['shopping'];
await list.create({'title': 'Milk', 'done': false});
list.observe(sortBy: const [Sort.ascending('title')]).listen((items) => print(items.length)); // now and after every change
```

**[The guide](GUIDE.md)** goes on from here: a list of widgets, a second person, sync, search, views, files, drafts, history, agents.

## The example

`example` is a small notes app: it makes a tenant, or joins one with an invitation, syncs, and approves other devices of the same person.
The password is in the keychain or keystore.

```sh
cd example && flutter run
```

## When an app crashes

An error inside of the library names its place in the source and comes to the app as a `PanicException`. Something worse, such as too little memory, ends the
app, and the report of the phone has only addresses of this library. The files that turn them into functions and lines are at the
[release](https://github.com/klehmann/mindoodb-sdk-flutter/releases/tag/0.0.9):

- **iOS:** `mindoodb-flutter-0.0.9-dSYMs.zip`. Give them to Crashlytics, Sentry or whoever collects your reports. For Xcode, put those of the
  platform into the folder `dSYMs` of the archive before you upload the app.
- **Android:** `mindoodb-flutter-0.0.9-native-debug-symbols.zip`. Upload it for the version of your app in the Play Console (App bundle
  explorer › Downloads › Native debug symbols), or ask for
  one address: `llvm-symbolizer --obj=arm64-v8a/libmindoodb_dart.so 0x11c520c`, a tool of the NDK.

## Good to know

- The data is in the directory you name, as SQLite with SQLCipher. The password protects the private keys, from which the keys of
  the databases come. [Where it is, the format, another password, backups](GUIDE.md#your-data-on-the-device).
- The library adds about 26 MB to an app for a phone.
- Everything runs on other threads, so scrolling stays smooth. There are no isolates to manage.
- It works in `flutter test` and in programs in Dart without Flutter as well, on a Mac.
- There is no build for Windows, Linux and the web yet.
