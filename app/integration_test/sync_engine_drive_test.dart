// The sync engine against real Google Drive: two simulated devices sync
// through a `JournalPlan-test/` folder, using the Mac's saved sign-in.
//
//   ./scripts/test.sh --drive
//
// Uses one fixed day (2001-01-01) so repeated runs rewrite the same files
// instead of adding new ones.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:journalplan/auth/auth_service.dart';
import 'package:journalplan/auth/desktop_auth_service.dart';
import 'package:journalplan/auth/secure_token_store.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/core/oauth_config.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/repositories/journal_repository.dart';
import 'package:journalplan/data/repositories/todo_repository.dart';
import 'package:journalplan/sync/drive/google_drive_gateway.dart';
import 'package:journalplan/sync/engine/sync_engine.dart';

import '../test/support/test_db.dart';

const _day = '2001-01-01';

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final auth = DesktopAuthService(
    config: const OAuthConfig.fromEnvironment(),
    store: SecureTokenStore(),
    openBrowser: (_) async =>
        throw StateError('Not signed in: sign in in the Mac app first.'),
  );
  await auth.restore();

  test('signed in on this Mac', () {
    expect(auth.state, isA<SignedIn>());
  });

  if (auth.state is! SignedIn) return;

  test('two devices sync a to-do and a journal entry both ways', () async {
    final run = DateTime.now().millisecondsSinceEpoch;
    final a = testDatabase(), b = testDatabase();
    addTearDown(() async {
      await a.close();
      await b.close();
    });
    final hlcA = Hlc('mac-test-a'), hlcB = Hlc('mac-test-b');
    SyncEngine engine(AppDatabase db, Hlc hlc) => SyncEngine(
      db: db,
      drive: GoogleDriveGateway(auth.client(), rootName: 'JournalPlan-test'),
      hlc: hlc,
    );
    final syncA = engine(a, hlcA), syncB = engine(b, hlcB);

    final todo = (await TodoRepository(a, hlcA).add(_day, 'Run $run'))!;
    await JournalRepository(a, hlcA).save(_day, 'Journal $run');
    final upA = await syncA.sync();
    expect(upA.uploaded, greaterThanOrEqualTo(2));

    await syncB.sync();
    final todosB = TodoRepository(b, hlcB);
    expect((await todosB.byId(todo.id))!.body, 'Run $run');
    expect(await JournalRepository(b, hlcB).body(_day), 'Journal $run');

    await todosB.editText(todo.id, 'Run $run, edited on B');
    await syncB.sync();
    await syncA.sync();
    expect(
      (await TodoRepository(a, hlcA).byId(todo.id))!.body,
      'Run $run, edited on B',
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
