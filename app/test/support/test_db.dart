import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:material_ui/material_ui.dart';

/// An in-memory database for tests.
///
/// Query streams close synchronously: by default drift closes them on a
/// zero-length timer, which a widget test's fake clock never fires once
/// the test body ends, so `db.close()` would wait forever.
AppDatabase testDatabase() => AppDatabase(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
);

/// [testDatabase] for a widget test, closed at the end of the test. The
/// widget tree is unmounted first, so no screen is still listening;
/// otherwise a failing test hangs in teardown instead of reporting.
AppDatabase widgetTestDatabase(WidgetTester tester) {
  final db = testDatabase();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
  return db;
}
