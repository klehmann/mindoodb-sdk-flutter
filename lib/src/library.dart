import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

@Native<Int32 Function()>(assetId: 'package:mindoodb/mindoodb.dart', symbol: 'frb_get_rust_content_hash')
external int _contentHash();

final class _Info extends Struct {
  external Pointer<Utf8> file;
  external Pointer<Void> base;
  external Pointer<Utf8> symbol;
  external Pointer<Void> address;
}

/// Where Dart keeps the library in `dart run`, `dart test` and `flutter test`: there it is not in an app, where it is found by its
/// name. Null in an app.
String? libraryOutsideOfApps() {
  if (!Platform.isMacOS || Platform.resolvedExecutable.contains('.app/Contents/MacOS/')) return null;
  final dladdr = DynamicLibrary.process()
      .lookupFunction<Int32 Function(Pointer<Void>, Pointer<_Info>), int Function(Pointer<Void>, Pointer<_Info>)>('dladdr');
  final info = calloc<_Info>();
  try {
    final address = Native.addressOf<NativeFunction<Int32 Function()>>(_contentHash);
    return dladdr(address.cast(), info) == 0 ? null : info.ref.file.toDartString();
  } finally {
    calloc.free(info);
  }
}
