import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../security/staff_passkeys.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Shown by the staff dashboard until someone signs in
class StaffSignInScreen extends StatefulWidget {
  const StaffSignInScreen({super.key, required this.staff, required this.onDone});
  final LiveStaff staff;

  /// True when the password was used, so the fingerprint can be offered for next time
  final void Function({required bool byPassword}) onDone;

  /// Set once this phone has a staff passkey
  static const passkeyFlag = 'staffPasskey';

  @override
  State<StaffSignInScreen> createState() => _StaffSignInScreenState();
}

class _StaffSignInScreenState extends State<StaffSignInScreen> {
  final _user = TextEditingController(), _password = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _problem;

  /// This phone has a passkey for a staff account
  bool _fingerprint = false;

  @override
  void initState() {
    super.initState();
    final d = AppScope.read(context).deps;
    () async {
      final on = d.passkeys != null && (await d.flagsStore.load())[StaffSignInScreen.passkeyFlag] == 'true' && await d.passkeys!.available();
      if (on && mounted) setState(() => _fingerprint = true);
    }();
  }

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _useFingerprint() async {
    if (_busy) return;
    final failed = context.tr('The fingerprint did not work. Use your password.', 'Cap jari tidak berjaya. Guna kata laluan anda.');
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    var cancelled = false;
    try {
      await widget.staff.signInWithPasskey(AppScope.read(context).deps.passkeys!.use);
    } on PasskeyCancelled {
      cancelled = true;
    } catch (_) {
      problem = failed;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
    if (problem == null && !cancelled) widget.onDone(byPassword: false);
  }

  Future<void> _signIn() async {
    if (_busy) return;
    final blank = context.tr('Type your username and password.', 'Taip nama pengguna dan kata laluan anda.');
    final wrong = context.tr('Wrong username or password, or this account is switched off.',
        'Nama pengguna atau kata laluan salah, atau akaun ini telah dimatikan.');
    final offline = context.tr('Could not sign in. Check your internet and try again.', 'Tidak dapat log masuk. Semak internet dan cuba lagi.');
    final wait = context.tr('Too many tries. Wait a few minutes.', 'Terlalu banyak cubaan. Tunggu beberapa minit.');
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      await widget.staff.signIn(_user.text, _password.text);
    } catch (e) {
      problem = switch (e) {
        ValidationException() => blank,
        PermissionDeniedException() => wrong,
        SupabaseException(status: 429) => wait,
        _ => offline,
      };
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
    if (problem == null) widget.onDone(byPassword: true);
  }

  @override
  Widget build(BuildContext context) => SubPage(
        title: context.tr('Staff sign-in', 'Log masuk staf'),
        help: context.tr(
            'This page is for relief centre staff. Your Super Admin gives you a username and password. You are signed out when the app closes.',
            'Halaman ini untuk staf pusat pemindahan. Super Admin memberi anda nama pengguna dan kata laluan. Anda dilog keluar apabila aplikasi ditutup.'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
            child: AutofillGroup(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_fingerprint) ...[
                  FilledButton.icon(
                    key: const ValueKey('staff-fingerprint'),
                    onPressed: _busy ? null : _useFingerprint,
                    icon: const Icon(Icons.fingerprint),
                    label: Text(context.tr('Use fingerprint', 'Guna cap jari')),
                  ),
                  const SizedBox(height: 24),
                  Text(context.tr('Or use your password', 'Atau guna kata laluan anda'), textAlign: TextAlign.center, style: context.text.bodyMedium),
                  const SizedBox(height: 16),
                ],
                TextField(
                  key: const ValueKey('staff-username'),
                  controller: _user,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: safeText(30),
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: context.tr('Username', 'Nama pengguna')),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('staff-password'),
                  controller: _password,
                  enabled: !_busy,
                  obscureText: _hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _signIn(),
                  decoration: InputDecoration(
                    labelText: context.tr('Password', 'Kata laluan'),
                    suffixIcon: IconButton(
                      tooltip: _hidden ? context.tr('Show password', 'Tunjuk kata laluan') : context.tr('Hide password', 'Sembunyi kata laluan'),
                      icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _hidden = !_hidden),
                    ),
                  ),
                ),
                if (_problem != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(_problem!,
                          key: const ValueKey('staff-problem'),
                          style: context.text.bodyLarge!.copyWith(color: RiskStyle.of(RiskLevel.danger).onTint)),
                    ),
                  ),
                const SizedBox(height: 24),
                () {
                  final label = Text(_busy ? context.tr('Signing in…', 'Sedang log masuk…') : context.tr('Sign in', 'Log masuk'));
                  final onTap = _busy ? null : _signIn;
                  const key = ValueKey('staff-sign-in');
                  return _fingerprint
                      ? OutlinedButton(key: key, onPressed: onTap, child: label)
                      : FilledButton(key: key, onPressed: onTap, child: label);
                }(),
              ]),
            ),
          ),
        ],
      );
}
