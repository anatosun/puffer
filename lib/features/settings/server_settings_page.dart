import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../data/subsonic/subsonic_client.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/backdrop.dart';
import 'server_settings.dart';
import 'settings_section.dart';
import '../cast/output_sheet.dart';
import '../../l10n/l10n.dart';

class ServerSettingsPage extends ConsumerWidget {
  const ServerSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credentials = ref.watch(credentialsProvider);
    final offline = ref.watch(isOfflineProvider);
    final info = ref.watch(serverInfoProvider);
    final active = ref.watch(activeAddressProvider);
    final extensions = ref.watch(extensionsProvider).value ?? const {};
    final refresh = ref.watch(cacheRefreshProvider);
    if (credentials == null) return const SizedBox.shrink();

    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(l10n.server),
          actions: const [PageOutputButton()],
        ),
        body: ListView(
          children: [
            SettingsSection(l10n.connection),
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(credentials.baseUrl),
              subtitle: Text(
                [
                  credentials.username,
                  if (credentials.apiKey != null) l10n.apiKey,
                ].join(' · '),
              ),
            ),
            if (credentials.localUrl case final local?)
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: Text(local),
                subtitle: Text(
                  active == local
                      ? l10n.localAddressUse
                      : l10n.localAddressUsedHomeNetwork,
                ),
              ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.editConnection),
              subtitle: Text(l10n.addressLocalAddressSignWithout),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/server/connection'),
            ),
            ListTile(
              leading: const Icon(Icons.network_check),
              title: Text(l10n.testConnection),
              subtitle: Text(switch (info) {
                _ when offline => l10n.offline,
                AsyncData(value: final i?) => l10n.answeredMs(
                  i.responseTime.inMilliseconds,
                ),
                AsyncError(:final error) => _errorText(error),
                _ => l10n.testing,
              }),
              onTap: offline ? null : () => ref.invalidate(serverInfoProvider),
            ),
            SettingsSection(l10n.aboutServer),
            ListTile(
              title: Text(l10n.software),
              subtitle: Text(
                info.value?.server ??
                    (offline ? l10n.offline : l10n.notReported),
              ),
            ),
            ListTile(
              title: Text(l10n.subsonicApi),
              subtitle: Text(
                [
                  if (info.value case final i?) i.apiVersion,
                  if (info.value?.openSubsonic ?? false) 'OpenSubsonic',
                ].join(' · ').ifEmptyDash,
              ),
            ),
            if (extensions.isNotEmpty)
              ExpansionTile(
                title: Text(l10n.opensubsonicExtensions),
                subtitle: Text('${extensions.length}'),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in extensions.toList()..sort())
                        Chip(label: Text(e)),
                    ],
                  ),
                ],
              ),
            // A person who switched the setting on keeps the switch, even when the proxy stops reporting itself.
            if (reportsOctoFiesta(extensions) ||
                ref.watch(externalInBackgroundProvider)) ...[
              SettingsSection(l10n.externalSources),
              SwitchListTile(
                secondary: const Icon(Icons.cloud_download_outlined),
                title: Text(l10n.skipExternalSongsBackground),
                subtitle: Text(l10n.songsProxyLikeOctoFiesta),
                value: !ref.watch(externalInBackgroundProvider),
                onChanged: (skip) =>
                    ref.read(externalInBackgroundProvider.notifier).set(!skip),
              ),
            ],
            SettingsSection(l10n.keyActionLibrary),
            if (!offline && (ref.watch(isAdminProvider).value ?? false))
              const _ScanTile(),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: Text(l10n.refreshLibraryCache),
              subtitle: Text(
                refresh == null
                    ? l10n.reloadsArtistsAlbumsPlaylistsServer
                    : refresh.total == 0
                    ? l10n.clearing
                    : l10n.reloadingDownloadedItems(
                        refresh.done,
                        refresh.total,
                      ),
              ),
              trailing: refresh == null
                  ? null
                  : const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
              onTap: offline || refresh != null
                  ? null
                  : () => _confirmRefresh(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRefresh(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.refreshLibraryCache2),
        content: Text(l10n.savedCopyLibraryClearedLoads),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.refresh),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await ref.read(cacheRefreshProvider.notifier).run();
  }
}

class _ScanTile extends ConsumerWidget {
  const _ScanTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scan = ref.watch(scanProvider);
    final scanning = scan.value?.scanning ?? false;
    return ListTile(
      leading: const Icon(Icons.manage_search),
      title: Text(l10n.scanLibrary),
      subtitle: Text(switch (scan) {
        AsyncError(:final error) => _errorText(error),
        _ => scanStatusLabel(scan.value),
      }),
      trailing: scanning
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      onTap: scanning || scan.isLoading
          ? null
          : () => ref.read(scanProvider.notifier).start(),
    );
  }
}

String _errorText(Object error) => switch (error) {
  SubsonicException(code: 40) => l10n.wrongUsernamePassword,
  SubsonicException(code: 50) => l10n.notAllowedUser,
  SubsonicException(:final message) => message,
  _ => l10n.serverDoesNotAnswer,
};

extension on String {
  String get ifEmptyDash => isEmpty ? '–' : this;
}

/// Edits the address, the local address and the sign-in of the server. Saving checks them against the server first.
class ConnectionSettingsPage extends ConsumerStatefulWidget {
  const ConnectionSettingsPage({super.key});

  @override
  ConsumerState<ConnectionSettingsPage> createState() =>
      _ConnectionSettingsPageState();
}

class _ConnectionSettingsPageState
    extends ConsumerState<ConnectionSettingsPage> {
  late final ServerCredentials _current = ref.read(credentialsProvider)!;
  late final _url = TextEditingController(text: _current.baseUrl);
  late final _local = TextEditingController(text: _current.localUrl ?? '');
  late final _username = TextEditingController(text: _current.username);
  final _password = TextEditingController();
  final _apiKey = TextEditingController();
  late bool _useApiKey = _current.apiKey != null;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_url, _local, _username, _password, _apiKey]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final credentials = editedCredentials(
        _current,
        address: _url.text,
        localAddress: _local.text,
        username: _username.text,
        password: _password.text,
        apiKey: _apiKey.text,
        useApiKey: _useApiKey,
      );
      await ref
          .read(credentialsProvider.notifier)
          .updateConnection(credentials);
      if (mounted) Navigator.pop(context);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } on SubsonicException catch (e) {
      setState(() => _error = _errorText(e));
    } on Exception catch (e) {
      setState(() => _error = l10n.cannotReachServer(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keepHint = _current.apiKey == null ? l10n.leaveEmptyKeep : null;
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(l10n.editConnection),
          actions: const [PageOutputButton()],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.serverAddress,
                hintText: 'https://music.example.com',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _local,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.localAddressOptional,
                hintText: 'http://192.168.1.10:4533',
                helperText: l10n.usedWiFiWhenServer,
                helperMaxLines: 3,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _username,
              autocorrect: false,
              decoration: InputDecoration(labelText: l10n.username),
            ),
            const SizedBox(height: 12),
            if (_useApiKey)
              TextField(
                controller: _apiKey,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10n.apiKey,
                  helperText: _current.apiKey != null
                      ? l10n.leaveEmptyKeep
                      : null,
                ),
              )
            else
              TextField(
                controller: _password,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10n.password,
                  helperText: keepHint,
                ),
                onSubmitted: (_) => _save(),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.useApiKey),
              value: _useApiKey,
              onChanged: (v) => setState(() => _useApiKey = v),
            ),
            Text(
              l10n.downloadsLibraryCacheStayConnect,
              style: TextStyle(color: context.muted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ),
            FilledButton(
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }
}
