import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/playback_providers.dart';
import '../../data/music_assistant/ma_client.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/backdrop.dart';
import 'speaker_settings.dart';
import 'output_sheet.dart';
import '../../l10n/l10n.dart';

class MusicAssistantPage extends ConsumerWidget {
  const MusicAssistantPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credentials = ref.watch(maCredentialsProvider);
    // A rejected token ends the connection for good, so the form comes back with the server filled in.
    final rejected =
        ref.watch(maStatusProvider).value == MaConnectionStatus.unauthorized;
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Music Assistant'),
          actions: const [PageOutputButton()],
        ),
        body: credentials == null || rejected
            ? MusicAssistantSignIn(rejected: credentials)
            : _Connected(credentials),
      ),
    );
  }
}

/// The form that signs in to Music Assistant, in Settings and in the first setup.
class MusicAssistantSignIn extends ConsumerStatefulWidget {
  const MusicAssistantSignIn({
    super.key,
    this.rejected,
    this.onSignedIn,
    this.speakerSettings = true,
  });

  /// The sign-in Music Assistant turned down, when there is one.
  final MaCredentials? rejected;

  /// Called once the sign-in is stored.
  final VoidCallback? onSignedIn;

  /// Whether the form ends with the settings of this device as a speaker, which work without signing in.
  final bool speakerSettings;

  @override
  ConsumerState<MusicAssistantSignIn> createState() => _SignInState();
}

class _SignInState extends ConsumerState<MusicAssistantSignIn> {
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _token = TextEditingController();
  bool _useToken = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _url.text = widget.rejected?.baseUrl.toString() ?? '';
  }

  @override
  void dispose() {
    for (final c in [_url, _username, _password, _token]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final notifier = ref.read(maCredentialsProvider.notifier);
    try {
      _useToken
          ? await notifier.signInWithToken(url: _url.text, token: _token.text)
          : await notifier.signIn(
              url: _url.text,
              username: _username.text.trim(),
              password: _password.text,
            );
      widget.onSignedIn?.call();
    } on Object catch (e) {
      // Nothing is stored until Music Assistant answered, so the form stays until it is reached.
      if (mounted) setState(() => _error = maSignInError(e, _url.text.trim()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      if (widget.rejected != null) ...[
        Text(
          l10n.musicAssistantRejectedAccessToken,
          style: TextStyle(color: Colors.orangeAccent),
        ),
        const SizedBox(height: 16),
      ],
      Text(
        l10n.musicAssistantPlaysYourMusic,
        style: TextStyle(
          color: context.colors.onSurface.withValues(alpha: 0.7),
        ),
      ),
      const SizedBox(height: 24),
      TextField(
        controller: _url,
        keyboardType: TextInputType.url,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: l10n.serverUrl,
          hintText: 'http://192.168.1.20:8095',
        ),
      ),
      const SizedBox(height: 12),
      if (_useToken)
        TextField(
          controller: _token,
          obscureText: true,
          decoration: InputDecoration(labelText: l10n.longLivedAccessToken),
        )
      else ...[
        TextField(
          controller: _username,
          autocorrect: false,
          decoration: InputDecoration(labelText: l10n.username),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: InputDecoration(labelText: l10n.password),
          onSubmitted: (_) => _submit(),
        ),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.useAccessToken),
        subtitle: Text(l10n.createOneMusicAssistantUnder),
        value: _useToken,
        onChanged: (v) => setState(() => _useToken = v),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        ),
      FilledButton(
        onPressed: _busy ? null : _submit,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        child: _busy
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(l10n.connect),
      ),
      if (widget.rejected != null)
        TextButton(
          onPressed: _busy
              ? null
              : () => ref.read(maCredentialsProvider.notifier).signOut(),
          child: Text(l10n.disconnect),
        ),
      if (widget.speakerSettings) ...[
        const Divider(height: 48),
        // Playing as a speaker works without signing in.
        const SpeakerSettings(),
      ],
    ],
  );
}

class _Connected extends ConsumerWidget {
  const _Connected(this.credentials);

  final MaCredentials credentials;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status =
        ref.watch(maStatusProvider).value ?? MaConnectionStatus.disconnected;
    final client = ref.watch(maClientProvider);
    final providers = ref.watch(maSubsonicProvidersProvider);
    final choice = ref.watch(maProviderChoiceProvider);
    final instance = ref.watch(maSubsonicInstanceProvider);
    final version = client?.serverInfo?['server_version'] as String?;

    return ListView(
      children: [
        ListTile(
          leading: Icon(
            switch (status) {
              MaConnectionStatus.connected => Icons.check_circle,
              MaConnectionStatus.connecting => Icons.sync,
              _ => Icons.error_outline,
            },
            color: status == MaConnectionStatus.connected
                ? Colors.greenAccent
                : Colors.orangeAccent,
          ),
          title: Text(credentials.baseUrl.toString()),
          subtitle: Text(switch (status) {
            MaConnectionStatus.connected =>
              version == null ? l10n.connected : l10n.connectedVersion(version),
            MaConnectionStatus.connecting => l10n.connecting,
            MaConnectionStatus.unauthorized =>
              l10n.accessTokenInvalidExpiredSign,
            MaConnectionStatus.disconnected =>
              l10n.notReachablePufferRetriesBackground,
          }),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Text(
            l10n.howTracksAreSent,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            instance == null
                ? l10n.streamUrlsYourSubsonicServer
                : l10n.throughOpensubsonicProviderMusicAssistant,
            style: TextStyle(color: context.muted, fontSize: 13),
          ),
        ),
        RadioGroup<String>(
          groupValue: choice ?? instance ?? 'url',
          onChanged: (v) => ref.read(maProviderChoiceProvider.notifier).set(v),
          child: Column(
            children: [
              for (final p in providers.value ?? const [])
                RadioListTile<String>(
                  value: p.instanceId,
                  title: Text(p.name),
                  subtitle: Text(p.instanceId),
                ),
              RadioListTile<String>(value: 'url', title: Text(l10n.streamUrls)),
            ],
          ),
        ),
        const Divider(height: 32),
        const SpeakerSettings(),
        const Divider(height: 32),
        SwitchListTile(
          title: Text(l10n.takePausedMusicAlong),
          subtitle: Text(l10n.whenYouSwitchSpeakersPaused),
          value: ref.watch(movePausedQueueProvider),
          onChanged: (v) => ref.read(movePausedQueueProvider.notifier).set(v),
        ),
        SwitchListTile(
          title: Text(l10n.staySpeaker),
          subtitle: Text(l10n.pufferStartsSpeakerLastPlayed),
          value: ref.watch(stayOnSpeakerProvider),
          onChanged: (v) => ref.read(stayOnSpeakerProvider.notifier).set(v),
        ),
        SwitchListTile(
          title: Text(l10n.leaveSpeakerAway),
          subtitle: Text(l10n.whenPhoneLeavesLocalNetwork),
          value: ref.watch(leaveSpeakerAwayProvider),
          onChanged: (v) => ref.read(leaveSpeakerAwayProvider.notifier).set(v),
        ),
        const Divider(height: 32),
        ListTile(
          leading: const Icon(Icons.logout, color: Colors.redAccent),
          title: Text(
            l10n.disconnect,
            style: TextStyle(color: Colors.redAccent),
          ),
          onTap: () => ref.read(maCredentialsProvider.notifier).signOut(),
        ),
      ],
    );
  }
}
