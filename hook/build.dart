import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

/// Puts the library that `build.sh` made for the platform into the app.
void main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return;
  final code = input.config.code;
  final simulator = code.targetOS == OS.iOS && code.iOS.targetSdk == IOSSdk.iPhoneSimulator;
  final platform = '${code.targetOS}${simulator ? '_simulator' : ''}_${code.targetArchitecture}';
  final file = input.packageRoot.resolve('native/$platform/${code.targetOS.dylibFileName('mindoodb_dart')}');
  output.assets.code.add(
    CodeAsset(package: input.packageName, name: 'mindoodb.dart', linkMode: DynamicLoadingBundled(), file: file),
  );
  output.dependencies.add(file);
});
