import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/platform.dart';
import '../theme/app_theme.dart';
import 'result_dialog.dart';

/// Hidden when Read aloud is off in More.
class ReadAloudButton extends StatelessWidget {
  const ReadAloudButton({super.key, required this.id, required this.text, this.iconOnly = false});

  /// Only the speaker, where the words beside it already say what is read
  final bool iconOnly;
  final String id;
  final String Function() text;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (!app.readAloud) return const SizedBox.shrink();
    final speaking = app.speakingId == id;
    final words = speaking ? context.tr('Stop', 'Henti', '停止') : context.tr('Read aloud', 'Baca kuat', '朗读');
    Future<void> read() async {
        final host = dialogHost(context);
        final noVoice = context.tr(
            'No voice for this language on your phone. Add one in Settings › Text-to-speech.',
            'Tiada suara untuk bahasa ini dalam telefon anda. Tambah di Tetapan › Teks-ke-pertuturan.',
            '您的手机没有这种语言的语音。请在“设置 › 文字转语音”中添加。');
        final failed = context.tr('Could not read aloud.', 'Tidak dapat membaca dengan kuat.', '无法朗读。');
        final r = await app.speak(id, text());
        if (!host.mounted) return;
        if (r == SpeakResult.noVoice) {
          await showProblem(host, noVoice);
        } else if (r == SpeakResult.failed) {
          await showProblem(host, failed);
        }
    }

    final icon = Icon(speaking ? Icons.stop : Icons.volume_up);
    if (iconOnly) {
      return IconButton(
          key: ValueKey('read-$id'),
          tooltip: words,
          color: context.colors.primary,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: read,
          icon: icon);
    }
    return FilledButton.tonalIcon(
        key: ValueKey('read-$id'),
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 16)),
        onPressed: read,
        icon: icon,
        label: Text(words));
  }
}
