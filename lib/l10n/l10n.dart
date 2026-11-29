import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

/// The strings of the interface, in the language the app shows. The app sets it from the language of the device ([LocalizedApp]); it is English until then, as in tests, so code without a [BuildContext] (Android Auto, messages of the client, the names of filters) reads it as widgets do.
AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));

/// Sets [l10n] for the language [MaterialApp] resolved, and builds [child] anew when it changes, so no screen keeps the strings of the language before.
class LocalizedApp extends StatelessWidget {
  const LocalizedApp({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    l10n = AppLocalizations.of(context);
    return KeyedSubtree(
      key: ValueKey(Localizations.localeOf(context)),
      child: child,
    );
  }
}
