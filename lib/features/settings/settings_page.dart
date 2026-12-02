import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/playback_providers.dart';
import '../../app/providers.dart';
import '../../ui/widgets/backdrop.dart';
import 'about_page.dart';
import '../cast/output_sheet.dart';
import '../../l10n/l10n.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credentials = ref.watch(credentialsProvider);
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(l10n.settings),
          actions: const [PageOutputButton()],
        ),
        body: ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(credentials?.baseUrl ?? ''),
              subtitle: Text(
                [
                  credentials?.username,
                  if (ref.watch(extensionsProvider).value?.isNotEmpty ?? false)
                    'OpenSubsonic',
                ].nonNulls.join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/server'),
            ),
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: Text(l10n.experience),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/experience'),
            ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: Text(l10n.playback),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/playback'),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.cloud_off),
              title: Text(l10n.offlineMode),
              subtitle: Text(l10n.showPlayOnlyDownloadedMusic),
              value: ref.watch(manualOfflineProvider),
              onChanged: (v) => ref.read(manualOfflineProvider.notifier).set(v),
            ),
            ListTile(
              leading: const Icon(Icons.speaker_group_outlined),
              title: const Text('Music Assistant'),
              subtitle: Text(
                ref.watch(maCredentialsProvider)?.baseUrl.host ??
                    l10n.playYourSpeakers,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/music-assistant'),
            ),
            ListTile(
              leading: const Icon(Icons.arrow_circle_down_outlined),
              title: Text(l10n.downloads),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/downloads'),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(l10n.aboutPuffer),
              subtitle: Text(
                [
                  if (ref.watch(packageInfoProvider).value case final info?)
                    l10n.version2(versionLabel(info)),
                  l10n.sourceCodeLicences,
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/about'),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.redAccent),
              title: Text(
                l10n.signOut,
                style: TextStyle(color: Colors.redAccent),
              ),
              subtitle: Text(l10n.removesAllDownloadsDevice),
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(l10n.signOut2),
                    content: Text(l10n.allDownloadsAreRemovedDevice),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(l10n.cancel),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(l10n.signOut),
                      ),
                    ],
                  ),
                );
                if (confirmed ?? false) {
                  await ref.read(playbackProvider).stop();
                  await ref.read(credentialsProvider.notifier).signOut();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
