import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs before every test file: loads the bundled fonts so golden images
/// show real Inter / Source Serif text instead of the test font's boxes.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await _loadFamily('Inter', [
    'Inter-Regular.ttf',
    'Inter-Medium.ttf',
    'Inter-SemiBold.ttf',
    'Inter-Bold.ttf',
  ]);
  await _loadFamily('SourceSerif4', [
    'SourceSerif4-Regular.ttf',
    'SourceSerif4-Italic.ttf',
    'SourceSerif4-SemiBold.ttf',
  ]);
  // Icons, from the Flutter SDK that runs the tests.
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
  final icons = File(
    '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    await _loadFamily('MaterialIcons', [icons.path], dir: '');
  }
  await testMain();
}

Future<void> _loadFamily(
  String family,
  List<String> files, {
  String dir = 'assets/fonts/',
}) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File('$dir$f').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}
