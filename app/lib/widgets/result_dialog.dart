import 'package:flood_core/flood_core.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../theme/app_theme.dart';

const Color _good = Color(0xFF1E7B34);
const Color _bad = Color(0xFFA8221A);

/// Turns a failure into short words a child can follow
String problemText(BuildContext context, Object e) => switch (e) {
      ValidationException(:final message) || ConflictException(:final message) => message,
      PermissionDeniedException() => context.tr('You are not allowed to do this here.', 'Anda tidak dibenarkan buat ini di sini.', '您无权在此进行此操作。'),
      SupabaseException(:final message) when message.contains('violates') =>
        context.tr('Please use only letters, numbers and simple marks.', 'Sila guna huruf, nombor dan tanda biasa sahaja.', '请只使用文字、数字和简单符号。'),
      SupabaseException(status: final s?, :final message) when s < 500 => message,
      _ => context.tr('Not saved. Check your internet and try again.', 'Tidak disimpan. Semak internet dan cuba lagi.', '未保存，请检查网络后重试。'),
    };

/// The app's top screen context, still there after the calling page closes. Take it before any await.
BuildContext dialogHost(BuildContext c) => Navigator.of(c, rootNavigator: true).context;

/// Only network and unknown failures are worth trying again unchanged
bool _canRetry(Object e) => e is! ValidationException && e is! ConflictException && e is! PermissionDeniedException;

/// Runs [action], then shows the centre pop-up. With no [done] text, success shows nothing (the button shows it).
/// Returns true when the change was kept (saved and not undone).
Future<bool> saveAndShow(
  BuildContext context, {
  required Future<void> Function() action,
  String? done,
  String? detail,
  Future<void> Function()? undo,
  String Function(Object e)? problem,
}) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final text = _Words.of(context);
  final say = problem ?? (Object e) => problemText(context, e);
  try {
    await action();
  } catch (e) {
    final msg = say(e);
    if (!nav.mounted) return false;
    final again = await _open(nav, _Result(words: text, error: true, title: msg, retry: _canRetry(e)));
    if (again == _Close.retry && nav.mounted) {
      // ignore: use_build_context_synchronously
      return saveAndShow(nav.context, action: action, done: done, detail: detail, undo: undo, problem: problem);
    }
    return false;
  }
  if (done == null || !nav.mounted) return true;
  return await _open(nav, _Result(words: text, title: done, detail: detail, undo: undo)) != _Close.undone;
}

/// For changes that cannot be taken back once sent. Nothing is sent until the pop-up closes, so Undo just cancels.
/// Returns true when the change was sent.
Future<bool> holdAndShow(
  BuildContext context, {
  required Future<void> Function() send,
  required String done,
  String? detail,
  String Function(Object e)? problem,
}) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final text = _Words.of(context);
  final r = await _open(nav, _Result(words: text, title: done, detail: detail, undo: () async {}, held: true));
  if (r == _Close.undone || !nav.mounted) return false;
  // ignore: use_build_context_synchronously
  return saveAndShow(nav.context, action: send, problem: problem);
}

/// A problem with nothing to save, such as maps not opening
Future<void> showProblem(BuildContext context, String message) async {
  final nav = Navigator.of(context, rootNavigator: true);
  await _open(nav, _Result(words: _Words.of(context), error: true, title: message));
}

enum _Close { ok, undone, retry }

Future<_Close> _open(NavigatorState nav, _Result body) async {
  HapticFeedback.lightImpact();
  // Closes only on its own buttons, so a stray tap outside never sends or cancels anything
  return await showDialog<_Close>(context: nav.context, barrierDismissible: false, builder: (_) => body) ?? _Close.ok;
}

class _Words {
  const _Words(this.undo, this.ok, this.retry, this.close, this.changedBack, this.cancelled, this.undoFailed);
  final String undo, ok, retry, close, changedBack, cancelled, undoFailed;

  factory _Words.of(BuildContext c) => _Words(
        c.tr('Undo', 'Batal semula', '撤销'),
        c.tr('OK', 'OK', '好'),
        c.tr('Try again', 'Cuba lagi', '再试一次'),
        c.tr('Close', 'Tutup', '关闭'),
        c.tr('Changed back.', 'Sudah ditukar balik.', '已改回。'),
        c.tr('Cancelled. Nothing was changed.', 'Dibatalkan. Tiada yang berubah.', '已取消，没有任何改变。'),
        c.tr('Could not change it back. Try again.', 'Tidak dapat ditukar balik. Cuba lagi.', '无法改回，请再试一次。'),
      );
}

class _Result extends StatefulWidget {
  const _Result({required this.words, required this.title, this.detail, this.undo, this.error = false, this.retry = false, this.held = false});
  final _Words words;
  final String title;
  final String? detail;
  final Future<void> Function()? undo;
  final bool error;
  final bool retry;
  final bool held;

  @override
  State<_Result> createState() => _ResultState();
}

class _ResultState extends State<_Result> {
  bool _busy = false;
  bool _undone = false;
  bool _undoFailed = false;

  Future<void> _undo() async {
    setState(() => _busy = true);
    try {
      await widget.undo!();
      if (mounted) setState(() => (_undone = true, _busy = false, _undoFailed = false));
    } catch (_) {
      if (mounted) setState(() => (_busy = false, _undoFailed = true));
    }
  }

  void _close(_Close how) => Navigator.of(context).pop(_undone ? _Close.undone : how);

  @override
  Widget build(BuildContext context) {
    final w = widget.words;
    final color = widget.error || _undoFailed ? _bad : _good;
    final title = _undone ? (widget.held ? w.cancelled : w.changedBack) : widget.title;
    final detail = _undone ? null : (_undoFailed ? w.undoFailed : widget.detail);
    final icon = widget.error ? Icons.error_outline : (_undone ? Icons.undo : Icons.check_circle_outline);
    final text = Theme.of(context).textTheme;
    const tall = Size.fromHeight(52);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy) _close(_Close.ok);
      },
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kCardRadius)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 4, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(
              alignment: Alignment.topRight,
              child: IconButton(
                key: const ValueKey('result-close'),
                tooltip: w.close,
                iconSize: 28,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _busy ? null : () => _close(_Close.ok),
                icon: const Icon(Icons.close),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Icon(icon, size: 52, color: color),
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(title, key: const ValueKey('result-title'), textAlign: TextAlign.center, style: text.titleLarge),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 8),
                  Text(detail, textAlign: TextAlign.center, style: text.bodyLarge!.copyWith(color: _undoFailed ? _bad : null)),
                ],
                const SizedBox(height: 24),
                if (widget.undo != null && !_undone) ...[
                  OutlinedButton.icon(
                    key: const ValueKey('result-undo'),
                    style: OutlinedButton.styleFrom(minimumSize: tall),
                    onPressed: _busy ? null : _undo,
                    icon: _busy
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : const Icon(Icons.undo),
                    label: Text(w.undo),
                  ),
                  const SizedBox(height: 12),
                ],
                if (widget.retry) ...[
                  FilledButton.icon(
                    key: const ValueKey('result-retry'),
                    style: FilledButton.styleFrom(minimumSize: tall, backgroundColor: _bad),
                    onPressed: () => _close(_Close.retry),
                    icon: const Icon(Icons.refresh),
                    label: Text(w.retry),
                  ),
                  const SizedBox(height: 12),
                ],
                if (widget.retry)
                  TextButton(
                    key: const ValueKey('result-ok'),
                    style: TextButton.styleFrom(minimumSize: tall),
                    onPressed: () => _close(_Close.ok),
                    child: Text(w.ok),
                  )
                else
                  FilledButton(
                    key: const ValueKey('result-ok'),
                    style: FilledButton.styleFrom(minimumSize: tall),
                    onPressed: _busy ? null : () => _close(_Close.ok),
                    child: Text(w.ok),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A small link in place of a long note: the note opens in the centre pop-up only when the user asks
class MoreInfo extends StatelessWidget {
  const MoreInfo(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final label = context.tr('More about this', 'Lagi tentang ini', '了解更多');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('more-info'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => showHelp(context, text, title: context.tr('About this', 'Tentang ini', '关于此内容')),
          icon: const Icon(Icons.info_outline, size: 20),
          label: Text(label),
        ),
      ),
    );
  }
}


/// App bar help icon: the page's how-to text opens in a centre pop-up instead of filling the top of the page
class HelpButton extends StatelessWidget {
  const HelpButton(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => IconButton(
        key: const ValueKey('page-help'),
        tooltip: context.tr('How this page works', 'Cara halaman ini berfungsi', '此页面的用法'),
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: const Icon(Icons.help_outline, size: 26),
        onPressed: () => showHelp(context, text),
      );
}

Future<void> showHelp(BuildContext context, String text, {String? title}) {
  final heading = title ?? context.tr('How this page works', 'Cara halaman ini berfungsi', '此页面的用法');
  final ok = context.tr('OK', 'OK', '好');
  final close = context.tr('Close', 'Tutup', '关闭');
  return showDialog<void>(
    context: context,
    builder: (d) {
      final t = Theme.of(d).textTheme;
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kCardRadius)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 4, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(
              alignment: Alignment.topRight,
              child: IconButton(
                key: const ValueKey('help-close'),
                tooltip: close,
                iconSize: 28,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => Navigator.of(d).pop(),
                icon: const Icon(Icons.close),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Icon(Icons.help_outline, size: 44, color: Theme.of(d).colorScheme.primary),
                const SizedBox(height: 12),
                Text(heading, textAlign: TextAlign.center, style: t.titleLarge),
                const SizedBox(height: 12),
                // Long text scrolls inside the pop-up on small phones or large text sizes
                Flexible(child: SingleChildScrollView(child: Text(text, key: const ValueKey('help-text'), style: t.bodyLarge))),
                const SizedBox(height: 24),
                FilledButton(
                  key: const ValueKey('help-ok'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: () => Navigator.of(d).pop(),
                  child: Text(ok),
                ),
              ]),
            ),
          ]),
        ),
      );
    },
  );
}
