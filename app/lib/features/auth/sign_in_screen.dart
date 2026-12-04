import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../auth/auth_providers.dart';
import '../../auth/auth_service.dart';

/// Shown when signed out. Explains what Drive access means, then hands off to
/// the platform's sign-in.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  bool _busy = false;

  Future<void> _signIn() async {
    setState(() => _busy = true);
    try {
      await ref.read(authServiceProvider).signIn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final auth = ref.watch(authStateProvider);
    final error = auth is SignedOut ? auth.error : null;
    final configMissing = ref.watch(oauthConfigProvider).isMissing;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text('JournalPlan', style: text.displaySmall),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Your planner and journal are kept in a JournalPlan folder '
                    'in your Google Drive, so every device sees the same pages.',
                    style: text.bodyLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'JournalPlan can only see files it created. Nothing else in '
                    'your Drive is visible to it.',
                    style: text.bodyMedium?.copyWith(color: c.inkMuted),
                  ),
                  const SizedBox(height: 32),
                  if (configMissing)
                    _Notice(
                      'This build has no Google client IDs. Start it with '
                      'scripts/run-mac.sh, run-ipad.sh or run-android.sh.',
                      color: c.coral,
                    )
                  else
                    FilledButton(
                      onPressed: _busy ? null : _signIn,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          JpTokens.minTapTarget + 4,
                        ),
                        backgroundColor: c.ink,
                        foregroundColor: c.paper,
                      ),
                      child: Text(
                        _busy ? 'Waiting for Google…' : 'Sign in with Google',
                      ),
                    ),
                  if (error != null) ...[
                    const SizedBox(height: 16),
                    _Notice(error, color: c.coral),
                  ],
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () =>
                              ref.read(offlineModeProvider.notifier).set(true),
                    style: TextButton.styleFrom(foregroundColor: c.inkMuted),
                    child: const Text('Not now, use offline'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message, {required this.color});
  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(JpTokens.radius),
      border: Border.all(color: color),
    ),
    child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
  );
}
