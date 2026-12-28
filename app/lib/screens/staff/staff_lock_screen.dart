import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../security/phone_lock.dart';
import '../../theme/app_theme.dart';

/// Covers the staff pages after 15 minutes without a touch. Closes with true when unlocked, false to sign out.
class StaffLockScreen extends StatefulWidget {
  const StaffLockScreen({super.key, required this.phone});
  final PhoneLockChecker phone;

  @override
  State<StaffLockScreen> createState() => _StaffLockScreenState();
}

class _StaffLockScreenState extends State<StaffLockScreen> {
  bool _busy = false;

  Future<void> _unlock() async {
    final reason = context.tr('Unlock the staff pages', 'Buka kunci halaman staf');
    setState(() => _busy = true);
    // Without a phone lock nothing can prove who this is, so sign in again
    final ready = await widget.phone.status() == PhoneLock.ready;
    final open = ready && await widget.phone.confirm(reason);
    if (!mounted) return;
    if (open || !ready) return Navigator.of(context).pop(open);
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Scaffold(
          body: SafeArea(
            child: Center(
              // Scrolls when large text does not fit
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Icon(Icons.lock_outline, size: 56, color: context.colors.primary),
                  const SizedBox(height: 16),
                  Text(context.tr('Staff pages are locked', 'Halaman staf dikunci'), textAlign: TextAlign.center, style: context.text.headlineSmall),
                  const SizedBox(height: 8),
                  Text(context.tr('Nobody used them for 15 minutes.', 'Tiada sesiapa menggunakannya selama 15 minit.'),
                      textAlign: TextAlign.center, style: context.text.bodyLarge),
                  const SizedBox(height: 32),
                  FilledButton.icon(
                    key: const ValueKey('staff-unlock'),
                    onPressed: _busy ? null : _unlock,
                    icon: const Icon(Icons.fingerprint),
                    label: Text(context.tr('Unlock', 'Buka kunci')),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    key: const ValueKey('staff-lock-sign-out'),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(context.tr('Sign out', 'Log keluar')),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}
