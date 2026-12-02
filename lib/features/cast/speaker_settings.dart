import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/widgets/text_input_dialog.dart';
import '../../app/sendspin_providers.dart';
import '../../sendspin/session.dart';
import '../../ui/messages.dart';
import '../../l10n/l10n.dart';

/// The phone as a Sendspin speaker of Music Assistant. It needs no sign-in: Music Assistant finds the phone on the local network.
class SpeakerSettings extends ConsumerWidget {
  const SpeakerSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(sendspinEnabledProvider);
    final name = ref.watch(sendspinNameProvider);
    final status =
        ref.watch(sendspinStatusProvider).value ?? const SendspinStatus();
    final token = ref.watch(sendspinServiceProvider).value?.pairingToken;
    return Column(
      children: [
        SwitchListTile(
          title: Text(l10n.playSpeaker),
          subtitle: Text(l10n.musicAssistantCanPlayPhone),
          value: enabled,
          onChanged: (v) => ref.read(sendspinEnabledProvider.notifier).set(v),
        ),
        if (enabled) ...[
          ListTile(
            title: Text(l10n.speakerName),
            subtitle: Text(name),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () async {
              final value = await askText(
                context,
                title: l10n.speakerName,
                initial: name,
              );
              if (value != null) {
                await ref.read(sendspinNameProvider.notifier).set(value);
              }
            },
          ),
          ListTile(
            leading: Icon(
              status.connected ? Icons.check_circle : Icons.wifi_tethering,
              color: status.connected ? Colors.green : null,
            ),
            title: Text(
              status.connected
                  ? l10n.connectedTo(status.serverName ?? 'Music Assistant')
                  : l10n.waitingMusicAssistant,
            ),
            subtitle: Text(
              status.connected
                  ? [
                      status.paired ? l10n.paired : l10n.notPaired,
                      if (status.groupName case final group?) l10n.group(group),
                      if (status.playing) l10n.playingNow,
                    ].join(' · ')
                  : l10n.musicAssistantFindsPhoneLocal,
            ),
          ),
          if (token != null)
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: Text(l10n.pairingToken),
              subtitle: Text(l10n.pasteIntoSettingsNamePlayer(name)),
              trailing: IconButton(
                tooltip: l10n.copyPairingToken,
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: token));
                  showMessage(l10n.pairingTokenCopied);
                },
              ),
            ),
        ],
      ],
    );
  }
}
