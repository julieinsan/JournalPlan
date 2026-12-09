import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../auth/auth_providers.dart';
import '../../auth/auth_service.dart';
import '../../sync/drive/drive_gateway.dart';
import '../habits/habit_library.dart';
import '../sync/sync_status.dart';

/// Settings: the habit library and week chime, the Google account and the
/// Drive check, which writes
/// `devices/<this device>.json` and lists what the other devices wrote
/// (spike S1: do all three clients see one shared folder?).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authStateProvider);
    final text = Theme.of(context).textTheme;
    final c = context.jp;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: BackButton(onPressed: () => context.go(Routes.today)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const HabitLibrarySection(),
          const SizedBox(height: 24),
          Text(
            'Google Drive',
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: switch (auth) {
                SignedIn(:final email) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Signed in${email == null ? '' : ' as $email'}',
                      key: const Key('account'),
                    ),
                    const SizedBox(height: 4),
                    const SyncStatusButton(),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => ref.read(authServiceProvider).signOut(),
                      child: const Text('Sign out on this device'),
                    ),
                  ],
                ),
                _ => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Not signed in. Edits stay on this device.',
                      style: TextStyle(color: c.inkMuted),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () =>
                          ref.read(offlineModeProvider.notifier).set(false),
                      child: const Text('Sign in'),
                    ),
                  ],
                ),
              },
            ),
          ),
          if (auth is SignedIn) ...[
            const SizedBox(height: 24),
            Text(
              'Drive check',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const _DriveCheck(),
          ],
        ],
      ),
    );
  }
}

class _DriveCheck extends ConsumerStatefulWidget {
  const _DriveCheck();
  @override
  ConsumerState<_DriveCheck> createState() => _DriveCheckState();
}

class _DriveCheckState extends ConsumerState<_DriveCheck> {
  bool _running = false;
  String? _error;
  String? _deviceId;
  List<_DeviceNote>? _devices;

  Future<void> _run() async {
    final drive = ref.read(driveGatewayProvider);
    if (drive == null) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final deviceId = await ref.read(deviceIdProvider.future);
      final folder = await drive.ensureFolder('devices');
      final name = '$deviceId.json';
      final existing = await drive.find(folder, name);
      final note = {
        'format': 'journalplan.device',
        'version': 1,
        'deviceId': deviceId,
        'platform': Platform.operatingSystem,
        'writtenAt': DateTime.now().toUtc().toIso8601String(),
      };
      await drive.upload(
        fileId: existing?.id,
        folderId: folder,
        name: name,
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(note))),
      );
      final entries = await drive.list(folder);
      final notes = <_DeviceNote>[];
      for (final e in entries.where(
        (e) => !e.isFolder && e.name.endsWith('.json'),
      )) {
        final d = await drive.download(e.id);
        final json = jsonDecode(utf8.decode(d.bytes)) as Map<String, dynamic>;
        notes.add(
          _DeviceNote(
            json['deviceId'] as String? ?? e.name,
            json['platform'] as String? ?? '?',
            DateTime.tryParse(json['writtenAt'] as String? ?? '')?.toLocal(),
          ),
        );
      }
      notes.sort((a, b) => a.id.compareTo(b.id));
      setState(() {
        _deviceId = deviceId;
        _devices = notes;
      });
    } on DriveAuthException {
      await ref.read(authServiceProvider).handleRejectedTokens();
    } on Object catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final fmt = DateFormat.MMMd().add_jm();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Writes a small file for this device into JournalPlan/devices '
              'and lists the files every signed-in device has written.',
              style: TextStyle(color: c.inkMuted),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('run-drive-check'),
              onPressed: _running ? null : _run,
              child: Text(_running ? 'Checking…' : 'Run Drive check'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: c.coral)),
            ],
            if (_devices != null) ...[
              const SizedBox(height: 12),
              for (final d in _devices!)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    d.id == _deviceId ? Icons.check_circle : Icons.devices,
                    color: c.teal,
                  ),
                  title: Text(
                    d.id == _deviceId ? '${d.id} (this device)' : d.id,
                  ),
                  subtitle: Text(
                    '${d.platform} · ${d.writtenAt == null ? '?' : fmt.format(d.writtenAt!)}',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeviceNote {
  _DeviceNote(this.id, this.platform, this.writtenAt);
  final String id;
  final String platform;
  final DateTime? writtenAt;
}
