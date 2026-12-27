import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Shown by the staff dashboard until someone signs in
class StaffSignInScreen extends StatefulWidget {
  const StaffSignInScreen({super.key, required this.staff, required this.onDone});
  final LiveStaff staff;
  final VoidCallback onDone;

  @override
  State<StaffSignInScreen> createState() => _StaffSignInScreenState();
}

class _StaffSignInScreenState extends State<StaffSignInScreen> {
  final _user = TextEditingController(), _password = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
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
    if (problem == null) widget.onDone();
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
                FilledButton(
                  key: const ValueKey('staff-sign-in'),
                  onPressed: _busy ? null : _signIn,
                  child: Text(_busy ? context.tr('Signing in…', 'Sedang log masuk…') : context.tr('Sign in', 'Log masuk')),
                ),
              ]),
            ),
          ),
        ],
      );
}
