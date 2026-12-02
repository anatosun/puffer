import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/widgets/brand_mark.dart';
import '../../app/providers.dart';
import '../../data/subsonic/subsonic_client.dart';
import '../../ui/theme.dart';
import '../../l10n/l10n.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _apiKey = TextEditingController();
  bool _useApiKey = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_url, _username, _password, _apiKey]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final credentials = _useApiKey
        ? ServerCredentials(
            baseUrl: normaliseBaseUrl(_url.text),
            username: _username.text.trim(),
            apiKey: _apiKey.text.trim(),
          )
        : ServerCredentials.fromPassword(
            baseUrl: _url.text,
            username: _username.text.trim(),
            password: _password.text,
          );
    try {
      await ref.read(credentialsProvider.notifier).signIn(credentials);
    } on SubsonicException catch (e) {
      setState(
        () => _error = e.code == 40 ? l10n.wrongUsernamePassword2 : e.message,
      );
    } on Exception catch (e) {
      setState(() => _error = l10n.cannotReachServer(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AutofillGroup(
              child: ListView(
                padding: const EdgeInsets.all(24),
                shrinkWrap: true,
                children: [
                  const Center(child: BrandMark(size: 140)),
                  const SizedBox(height: 16),
                  Text(
                    l10n.connectYourServer,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.subsonicOpensubsonicNavidromeGonic,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.muted),
                  ),
                  const SizedBox(height: 32),
                  TextField(
                    controller: _url,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.url],
                    decoration: InputDecoration(
                      labelText: l10n.serverAddress,
                      hintText: 'https://music.example.com',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _username,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.username],
                    decoration: InputDecoration(labelText: l10n.username),
                  ),
                  const SizedBox(height: 12),
                  if (_useApiKey)
                    TextField(
                      controller: _apiKey,
                      obscureText: true,
                      decoration: InputDecoration(labelText: l10n.apiKey),
                    )
                  else
                    TextField(
                      controller: _password,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(labelText: l10n.password),
                      onSubmitted: (_) => _submit(),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.useApiKey),
                    value: _useApiKey,
                    onChanged: (v) => setState(() => _useApiKey = v),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.connect),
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
