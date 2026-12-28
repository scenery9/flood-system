import 'package:flood_core/flood_core.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter, TextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../theme/app_theme.dart';
import 'result_dialog.dart';

const double kGap = 12;

/// Space between separate groups; rows inside a group use 8
const double kGroupGap = 24;
const double kMargin = 16;

/// Hidden control marks, text-direction tricks and < >. The database refuses the same set.
final RegExp kUnsafeText = RegExp(r'[\u0000-\u001F\u007F-\u009F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF<>]');

/// For names and notes: drops unsafe characters as they are typed or pasted
List<TextInputFormatter> safeText(int max) =>
    [FilteringTextInputFormatter.deny(kUnsafeText), LengthLimitingTextInputFormatter(max)];

/// For phone numbers: digits, +, space and dash only
final List<TextInputFormatter> phoneText = [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\- ]')), LengthLimitingTextInputFormatter(20)];

/// For amounts: digits and a dot
final List<TextInputFormatter> amountText = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')), LengthLimitingTextInputFormatter(9)];


/// Opening eases in slower than closing, so it feels responsive both ways
const Duration kOpenTime = Duration(milliseconds: 240);
const Duration kCloseTime = Duration(milliseconds: 180);
const Curve kEase = Curves.easeOutCubic;

/// No animation when the phone asks for less motion
Duration motion(BuildContext context, Duration d) => MediaQuery.disableAnimationsOf(context) ? Duration.zero : d;

/// Eases [child] to its new height, or jumps there when motion is off or the widget is hidden (paused tickers)
Widget easeSize(BuildContext context, Widget child, {Duration time = kOpenTime}) {
  final d = motion(context, time);
  return d == Duration.zero || !TickerMode.valuesOf(context).enabled ? child : AnimatedSize(duration: d, curve: kEase, alignment: Alignment.topCenter, child: child);
}

/// [header] always shows. [details] open on the arrow button or a long press.
class Expandable extends StatefulWidget {
  const Expandable({super.key, required this.header, required this.details, this.color, this.resetKey});
  final Widget header;
  final Widget details;
  final Color? color;

  /// A new value closes it again, for example a new alert
  final Object? resetKey;

  @override
  State<Expandable> createState() => _ExpandableState();
}

class _ExpandableState extends State<Expandable> {
  bool _open = false;

  @override
  void didUpdateWidget(Expandable old) {
    super.didUpdateWidget(old);
    if (old.resetKey != widget.resetKey) _open = false;
  }

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final time = _open ? kOpenTime : kCloseTime;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () {
        Feedback.forLongPress(context);
        _toggle();
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: widget.header),
          // One node carries both the button label and its open state
          MergeSemantics(
            child: Semantics(
              expanded: _open,
              child: IconButton(
                key: const ValueKey('expand-toggle'),
                tooltip: _open ? context.tr('Hide details', 'Sembunyi butiran', '隐藏详情') : context.tr('Show details', 'Tunjuk butiran', '显示详情'),
                color: widget.color ?? context.colors.primary,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _toggle,
                icon: AnimatedRotation(
                    turns: _open ? 0.5 : 0, duration: motion(context, time), curve: kEase, child: const Icon(Icons.expand_more)),
              ),
            ),
          ),
        ]),
        ClipRect(child: easeSize(context, _open ? widget.details : const SizedBox(width: double.infinity), time: time)),
      ]),
    );
  }
}

/// Fades and slides a card in or out instead of popping
class AppearSwitcher extends StatelessWidget {
  const AppearSwitcher({super.key, required this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: motion(context, kOpenTime),
        reverseDuration: motion(context, kCloseTime),
        switchInCurve: kEase,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: SizeTransition(sizeFactor: a, alignment: Alignment.topCenter, child: c),
        ),
        child: child ?? const SizedBox(width: double.infinity),
      );
}

/// Shrinks its child slightly while pressed. Pass the callback to InkWell.onHighlightChanged.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.builder, this.scale = 0.995});
  final Widget Function(ValueChanged<bool> onPress) builder;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _press(bool v) {
    if (mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: motion(context, const Duration(milliseconds: 120)),
        curve: kEase,
        child: widget.builder(_press),
      );
}

/// Fades in once. The child is painted a single time, then only its opacity changes.
class FadeInOnce extends StatelessWidget {
  const FadeInOnce({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion(context, kOpenTime),
        curve: kEase,
        builder: (_, v, c) => Opacity(opacity: v, child: c),
        child: RepaintBoundary(child: child),
      );
}

/// Fades from the loading shapes to the content in the same place
class LoadingFade extends StatelessWidget {
  const LoadingFade({super.key, required this.loading, required this.child});
  final bool loading;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: motion(context, const Duration(milliseconds: 200)),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          fit: StackFit.passthrough,
          children: [...previous.map((p) => ExcludeSemantics(child: IgnorePointer(child: p))), ?current],
        ),
        child: KeyedSubtree(key: ValueKey(loading), child: child),
      );
}

/// "↑ rising" beside a river level, from measured readings only
class RiverTrend extends StatelessWidget {
  const RiverTrend(this.change, {super.key, this.small = false});

  /// Small and grey for Home
  final bool small;
  final double change;

  static String word(BuildContext context, double change) =>
      change > 0 ? context.tr('rising', 'meningkat', '上涨中') : context.tr('falling', 'menurun', '下降中');

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(change > 0 ? Icons.arrow_upward : Icons.arrow_downward, size: small ? 14 : 18, color: small ? context.colors.textMuted : context.colors.text),
        const SizedBox(width: 2),
        Flexible(
          child: Text(word(context, change),
              style: small
                  ? TextStyle(fontSize: 12, height: 1.3, color: context.colors.textMuted)
                  : context.text.bodyMedium!.copyWith(color: context.colors.text, fontWeight: FontWeight.w600)),
        ),
      ]);
}

/// Gets a border in high contrast. [onTap] makes the whole card a button.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (onTap != null) {
      return PressScale(
        builder: (onPress) => Material(
          color: c.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kCardRadius),
            side: c.cardBorder == null ? BorderSide.none : BorderSide(color: c.cardBorder!, width: 1.5),
          ),
          child: InkWell(
            onTap: onTap,
            onHighlightChanged: onPress,
            child: Container(width: double.infinity, padding: padding, child: child),
          ),
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: c.cardBorder == null ? null : Border.all(color: c.cardBorder!, width: 1.5),
      ),
      child: child,
    );
  }
}

class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, {super.key, this.subtitle, this.trailing, this.small = false});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// 28 instead of 34, for Home where the area card needs the room
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: small ? context.text.headlineSmall : context.text.headlineLarge)),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: context.text.bodyLarge!.copyWith(color: context.colors.textMuted)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(kMargin + 16, 24, kMargin + 16, 8),
        child: Semantics(header: true, child: Text(text, style: context.text.labelMedium)),
      );
}

class CardLabel extends StatelessWidget {
  const CardLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(text, style: context.text.labelMedium);
}

class Chevron extends StatelessWidget {
  const Chevron({super.key});
  @override
  Widget build(BuildContext context) =>
      const ExcludeSemantics(child: Icon(Icons.chevron_right, color: AppColors.chevron, size: 28));
}

/// At least 56 high.
class LinkRow extends StatelessWidget {
  const LinkRow({super.key, required this.label, this.value, this.subtitle, required this.onTap, this.last = false, this.icon});
  final String label;
  final String? value;
  final String? subtitle;
  final VoidCallback onTap;
  final bool last;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.divider))),
          child: Row(
            children: [
              if (icon != null) ...[Icon(icon, color: c.primary, size: 24), const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: context.text.bodyLarge),
                    if (subtitle != null) Text(subtitle!, style: context.text.bodyMedium),
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 8),
                Text(value!, style: context.text.bodyLarge!.copyWith(color: c.textMuted, fontFeatures: AppText.tabular)),
              ],
              const SizedBox(width: 4),
              const Chevron(),
            ],
          ),
        ),
      ),
    );
  }
}

class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          // Transparent Material so ripples show inside
          child: Material(type: MaterialType.transparency, child: Column(children: children)),
        ),
      );
}

/// 1.3x text or more, where side-by-side pairs stack instead.
bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(1) >= 1.3;

/// Icon plus word, never colour alone.
class RiskBadge extends StatelessWidget {
  const RiskBadge(this.level, {super.key, this.label});
  final RiskLevel? level;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final s = RiskStyle.of(level);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: s.tint, borderRadius: BorderRadius.circular(kCardRadius)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(s.icon, size: 18, color: s.onTint),
          const SizedBox(width: 6),
          // Wraps instead of overflowing at large text
          Flexible(
            child: Text(label ?? context.levelName(level),
                style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: s.onTint)),
          ),
        ],
      ),
    );
  }
}

/// Level shown by colour and icon only. [label] is read out instead, so colour is never the only sign.
class RiskDot extends StatelessWidget {
  const RiskDot(this.level, {super.key, required this.label, this.size = 40});
  final RiskLevel? level;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = RiskStyle.of(level);
    return Semantics(
      label: label,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: s.tint, shape: BoxShape.circle),
        child: Icon(s.icon, size: size * 0.55, color: s.onTint),
      ),
    );
  }
}

/// Key for [RiskDot]: Danger, Warning, Alert and Normal with their icons
class RiskLegend extends StatelessWidget {
  const RiskLegend({super.key});

  @override
  Widget build(BuildContext context) {
    // One row always: on narrow phones or big text it shrinks a little instead of wrapping
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(children: [
        for (final (i, l) in [RiskLevel.danger, RiskLevel.warning, RiskLevel.alert, RiskLevel.normal].indexed) ...[
          if (i > 0) const SizedBox(width: 14),
          ExcludeSemantics(child: RiskDot(l, label: '', size: 20)),
          const SizedBox(width: 5),
          Text(context.levelName(l), style: context.text.bodyMedium!.copyWith(color: RiskStyle.of(l).onTint, fontWeight: FontWeight.w600)),
        ],
      ]),
    );
  }
}

class TagBadge extends StatelessWidget {
  const TagBadge({super.key, required this.text, required this.color, required this.tint, required this.icon});
  final String text;
  final Color color;
  final Color tint;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(kCardRadius)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: color))),
        ]),
      );
}

/// Icon plus word on a tint, never colour alone.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.text, required this.color, required this.tint, this.icon, this.iconColor, this.fontSize = 12});
  final String text;
  final Color color;
  final Color tint;
  final IconData? icon;
  final Color? iconColor;
  final double fontSize;

  factory StatusPill.risk(BuildContext context, RiskLevel? level, {double fontSize = 12}) {
    final st = RiskStyle.of(level);
    return StatusPill(text: context.levelName(level), color: st.onTint, tint: st.tint, icon: st.icon, fontSize: fontSize);
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(kCardRadius)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: fontSize + 2, color: iconColor ?? color), const SizedBox(width: 4)],
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: fontSize, height: 1.2, fontWeight: FontWeight.w600, color: color)),
          ),
        ]),
      );
}

class ProgressSegments extends StatelessWidget {
  const ProgressSegments({super.key, required this.done, required this.total});
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Container(
                height: 8,
                decoration: BoxDecoration(
                  color: i < done ? c.primary : c.divider,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class PillSegments<T> extends StatelessWidget {
  const PillSegments({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
    this.colorFor,
    this.semanticsLabel,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  final Color Function(T)? colorFor;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: semanticsLabel,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: c.background == Colors.white ? c.primaryTint : const Color(0xFFDCE4EC), borderRadius: BorderRadius.circular(kCardRadius)),
        child: Row(
          children: [
            for (final v in values)
              Expanded(
                child: Semantics(
                  selected: v == selected,
                  button: true,
                  inMutuallyExclusiveGroup: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(v),
                    child: AnimatedContainer(
                      duration: motion(context, const Duration(milliseconds: 200)),
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                      decoration: BoxDecoration(
                        color: v == selected ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: v == selected
                            ? const [BoxShadow(color: Color(0x24111418), blurRadius: 3, offset: Offset(0, 1))]
                            : null,
                      ),
                      child: Text(
                        label(v),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1,
                          fontWeight: v == selected ? FontWeight.w700 : FontWeight.w500,
                          color: v == selected ? (colorFor?.call(v) ?? c.primary) : c.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class NoteText extends StatelessWidget {
  const NoteText(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(kMargin + 16, 16, kMargin + 16, 0),
        child: Text(text, style: context.text.bodyMedium),
      );
}

class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, required this.children, this.help, this.actions = const []});

  /// Icon buttons at the top right, before the help icon
  final List<Widget> actions;
  final String title;
  final List<Widget> children;

  /// How-to text, shown from a help icon beside the title
  final String? help;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title), actions: [...actions, if (help != null) HelpButton(help!), const SizedBox(width: 4)]),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: children,
          ),
        ),
      );
}

/// Shown with a check-in when more people are on the way than the centre can promise places to
String crowdedText(BuildContext context) => context.tr('Many people are coming here. Your place is confirmed when staff check you in.',
    'Ramai orang akan datang ke sini. Tempat anda disahkan apabila petugas mendaftar masuk anda.', '很多人正前往这里。工作人员为您登记后，您的位置才算确定。');

String formatAge(BuildContext context, Duration? d) {
  if (d == null) return context.tr('no readings', 'tiada bacaan');
  if (d.inMinutes < 1) return context.tr('just now', 'sebentar tadi');
  if (d.inHours < 1) return context.tr('${d.inMinutes} min ago', '${d.inMinutes} min lalu', '${d.inMinutes} 分钟前');
  if (d.inDays < 1) return context.tr('${d.inHours} h ago', '${d.inHours} jam lalu', '${d.inHours} 小时前');
  return context.tr(d.inDays == 1 ? '1 day ago' : '${d.inDays} days ago', '${d.inDays} hari lalu', '${d.inDays} 天前');
}

/// "5 hours", "at least 3 days": under 2 days in hours, then in days.
String spellLength(BuildContext context, Duration d, {bool atLeast = false}) {
  final String n;
  if (d.inHours < 1) {
    final m = d.inMinutes < 1 ? 1 : d.inMinutes;
    n = context.tr('$m min', '$m min', '$m 分钟');
  } else if (d.inHours < 48) {
    n = context.tr(d.inHours == 1 ? '1 hour' : '${d.inHours} hours', '${d.inHours} jam', '${d.inHours} 小时');
  } else {
    n = context.tr('${d.inDays} days', '${d.inDays} hari', '${d.inDays} 天');
  }
  return atLeast ? context.tr('at least $n', 'sekurang-kurangnya $n', '至少$n') : n;
}

/// "Danger for 5 hours", null below Alert or without a time
String? levelSpellText(BuildContext context, StationStatus s, DateTime now) {
  final sp = s.levelSpell;
  if (sp == null) return null;
  final d = spellLength(context, now.difference(sp.since), atLeast: sp.atLeast);
  final lv = context.levelName(s.level);
  return context.tr('$lv for $d', '$lv selama $d', '已处于“$lv”$d');
}

/// "Raining for 3 hours, about 42 mm" or "No rain for 6 hours", null when not known
String? rainSpellText(BuildContext context, StationStatus gauge, DateTime now, {bool short = false}) {
  if (gauge.rainSpell case final sp?) {
    final d = spellLength(context, now.difference(sp.since), atLeast: sp.atLeast);
    final mm = sp.mm == null || sp.mm! < 1 ? null : sp.mm!.round();
    return mm == null
        ? context.tr('Raining for $d', 'Hujan selama $d', '已下雨$d')
        : short
        ? context.tr('Rain for $d, ~$mm mm', 'Hujan $d, ~$mm mm', '已下雨$d，约 $mm 毫米')
        : context.tr('Raining for $d, about $mm mm', 'Hujan selama $d, kira-kira $mm mm', '已下雨$d，约 $mm 毫米');
  }
  if (gauge.lastRainAt case final t?) {
    final d = spellLength(context, now.difference(t));
    return context.tr('No rain for $d', 'Tiada hujan selama $d', '已$d没有下雨');
  }
  return null;
}

/// 5.0:1 contrast on white.
const Color kStaleText = Color(0xFFB45309);

/// Pure Dart, no intl.
String clock24(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// "27 Nov 00:00", in the app's language
String dayClock(BuildContext context, DateTime t) {
  final l = t.toLocal();
  const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const ms = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ogo', 'Sep', 'Okt', 'Nov', 'Dis'];
  final m = l.month - 1;
  return context.tr('${l.day} ${en[m]} ${clock24(l)}', '${l.day} ${ms[m]} ${clock24(l)}', '${l.month}月${l.day}日 ${clock24(l)}');
}

String updatedSince(BuildContext context, StationStatus s) {
  final r = s.reading;
  if (r == null) return context.tr('No readings yet', 'Belum ada bacaan', '尚无读数');
  final l = r.time.toLocal(), now = DateTime.now();
  final today = l.year == now.year && l.month == now.month && l.day == now.day;
  final when = today ? clock24(l) : '${MaterialLocalizations.of(context).formatShortMonthDay(l)} ${clock24(l)}';
  final ago = formatAge(context, s.age);
  return context.tr('Updated since $when ($ago)', 'Dikemas kini sejak $when ($ago)', '更新于 $when（$ago）');
}

class UpdatedLine extends StatelessWidget {
  const UpdatedLine(this.status, {super.key, this.maxLines = 1});
  final StationStatus status;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final stale = status.freshness == Freshness.stale;
    return Text(
      updatedSince(context, status),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: context.text.bodyMedium!.copyWith(
        fontSize: 12,
        fontFeatures: AppText.tabular,
        color: stale ? kStaleText : context.colors.textMuted,
        fontWeight: stale ? FontWeight.w600 : null,
      ),
    );
  }
}

/// Reading time on the left, data source on the right. Always the last line of a card.
class SourceLine extends StatelessWidget {
  const SourceLine(this.status, {super.key, this.maxLines = 2, this.oneLine = false});

  /// Shrinks to one line of fixed height instead of wrapping
  final bool oneLine;
  final StationStatus status;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final source = AppScope.of(context).deps.liveData
        ? context.tr('JPS data', 'Data JPS', 'JPS数据')
        : context.tr('Sample data', 'Data contoh', '示例数据');
    return Row(children: [
      Expanded(
        child: oneLine
            ? SizedBox(
                height: MediaQuery.textScalerOf(context).scale(12) * 1.5,
                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: UpdatedLine(status)),
              )
            : UpdatedLine(status, maxLines: maxLines),
      ),
      const SizedBox(width: 8),
      Text(source, key: const ValueKey('data-source'), style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
    ]);
  }
}

String? freshnessNotice(BuildContext context, StationStatus s) {
  final r = s.reading;
  switch (s.freshness) {
    case Freshness.live:
      return null;
    case Freshness.delayed:
      // JPS often posts an hour late, so warn only past 2 hours
      if (s.age! < const Duration(hours: 2)) return null;
      final t = clock24(r!.time);
      return context.tr('JPS portal has not updated since $t. Showing the latest available reading.',
          'Portal JPS tidak dikemas kini sejak $t. Bacaan terkini yang ada dipaparkan.', 'JPS 网站自 $t 起未更新，显示最新可用读数。');
    case Freshness.stale:
      if (r == null) return null;
      return context.tr('Outdated reading (>3h) — paused for alerts', 'Bacaan lama (>3j) — amaran dihentikan', '读数过时（超过3小时）— 已暂停警报');
  }
}

class DangerRainCard extends StatelessWidget {
  const DangerRainCard(this.spell, {super.key});
  final RainSpell spell;

  @override
  Widget build(BuildContext context) {
    final s = RiskStyle.of(RiskLevel.danger);
    final mm = spell.mm.toStringAsFixed(0);
    final why = switch (spell.kind) {
      RainSpellKind.severalDays => context.tr('It has rained on each of the last 3 days ($mm mm)', 'Hujan setiap hari dalam 3 hari lepas ($mm mm)',
          '过去3天每天都下雨（$mm 毫米）'),
      RainSpellKind.heavyHalfDay => context.tr('Heavy rain for half a day ($mm mm in 12 hours)', 'Hujan lebat selama setengah hari ($mm mm dalam 12 jam)',
          '大雨持续半天（12小时内 $mm 毫米）'),
      RainSpellKind.steadyDay => context.tr('Rain for most of a day ($mm mm in 24 hours)', 'Hujan hampir sepanjang hari ($mm mm dalam 24 jam)',
          '几乎下了一整天雨（24小时内 $mm 毫米）'),
    };
    return Container(
      key: const ValueKey('danger-rain'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      decoration: BoxDecoration(color: s.tint, borderRadius: BorderRadius.circular(kCardRadius)),
      child: Expandable(
        color: s.onTint,
        resetKey: spell.kind,
        header: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ExcludeSemantics(child: Icon(Icons.directions_run, color: s.onTint, size: 28)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(context.tr('Leave now, do not wait 30 minutes', 'Keluar sekarang, jangan tunggu 30 minit', '立即撤离，不要等30分钟'),
                  style: context.text.titleMedium!.copyWith(color: s.onTint)),
            ),
          ]),
        ),
        details: Padding(
          padding: const EdgeInsets.fromLTRB(40, 0, 12, 8),
          child: Text(
              context.tr('$why and more rain is forecast. The river is at Danger and the ground cannot take more water.',
                  '$why dan hujan dijangka berterusan. Sungai di paras Bahaya dan tanah sudah tepu.',
                  '$why，且预报还会下雨。河水处于危险级别，地面已无法吸收更多雨水。'),
              style: context.text.bodyLarge!.copyWith(color: s.onTint)),
        ),
      ),
    );
  }
}

class AmberBanner extends StatelessWidget {
  const AmberBanner(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('amber-banner'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          border: Border.all(color: const Color(0xFFFDE68A)),
          borderRadius: BorderRadius.circular(kCardRadius),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const ExcludeSemantics(child: Icon(Icons.warning_amber_rounded, size: 18, color: kStaleText)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: context.text.bodyMedium!.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: kStaleText)),
          ),
        ]),
      );
}

String readingTime(BuildContext context, DateTime t) {
  final local = t.toLocal();
  final now = DateTime.now();
  final clock = MaterialLocalizations.of(context)
      .formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.of(context).alwaysUse24HourFormat);
  final today = local.year == now.year && local.month == now.month && local.day == now.day;
  return today ? clock : '${MaterialLocalizations.of(context).formatShortMonthDay(local)} $clock';
}

/// Null when the level is fine.
String? dataIssueLabel(BuildContext context, StationStatus s) => switch (s.dataIssue) {
      DataIssue.none || DataIssue.rainOnly => null,
      DataIssue.noReading => context.tr('No data yet', 'Belum ada data', '暂无数据'),
      DataIssue.stale => context.tr('Not updated', 'Tidak dikemas kini', '未更新'),
      DataIssue.jpsProblem => s.isActionable ? null : context.tr('Invalid reading', 'Bacaan tidak sah', '读数无效'),
      DataIssue.noRiverReading => context.tr('No river data', 'Tiada data sungai', '没有河流数据'),
      DataIssue.noThresholds => context.tr('No JPS levels', 'Tiada paras JPS', '无 JPS 警戒线'),
    };

/// Null when the level is fine.
String? dataIssueText(BuildContext context, StationStatus s) {
  final r = s.reading;
  String since() => r == null ? '' : '${readingTime(context, r.time)} (${formatAge(context, s.age)})';
  switch (s.dataIssue) {
    case DataIssue.none:
      return null;
    case DataIssue.noReading:
      return context.tr('No reading from JPS yet', 'Belum ada bacaan daripada JPS', '尚未收到 JPS 读数');
    case DataIssue.stale:
      return context.tr('JPS has not updated this station since ${since()}',
          'JPS tidak mengemas kini stesen ini sejak ${since()}', 'JPS 自 ${since()} 起未更新此站');
    case DataIssue.rainOnly:
      return context.tr('Rain gauge only, no river reading', 'Tolok hujan sahaja, tiada bacaan sungai', '仅雨量站，无河水位读数');
    case DataIssue.noRiverReading:
      return context.tr('No river level received, only rain', 'Tiada paras sungai diterima, hujan sahaja', '未收到河流水位，只有雨量');
    case DataIssue.noThresholds:
      return context.tr('JPS has not set warning levels for this station, so no risk level is given',
          'JPS belum menetapkan paras amaran untuk stesen ini, jadi tiada tahap risiko',
          'JPS 尚未为此站设定警戒水位，因此无法给出风险级别');
    case DataIssue.jpsProblem:
      final what = switch (s.problem!) {
        ReadingProblem.offline => context.tr('JPS shows the river sensor as offline',
            'JPS menunjukkan sensor sungai tidak aktif', 'JPS 显示河流传感器离线'),
        ReadingProblem.estimated => context.tr('JPS shows an estimated level, not a measured one',
            'JPS menunjukkan paras anggaran, bukan paras sebenar', 'JPS 显示的是估计水位，不是实测值'),
        ReadingProblem.noValue => context.tr('JPS shows no river level', 'JPS tidak menunjukkan paras sungai', 'JPS 未显示河流水位'),
        ReadingProblem.oldTime => context.tr('JPS is still showing a reading over a day old',
            'JPS masih menunjukkan bacaan lebih sehari lalu', 'JPS 仍显示一天多以前的读数'),
        ReadingProblem.badTime => context.tr('JPS shows a reading with a wrong time',
            'JPS menunjukkan bacaan dengan masa yang salah', 'JPS 显示的读数时间有误'),
        ReadingProblem.glitch => context.tr('JPS shows 0.00 m, which looks like an error',
            'JPS menunjukkan 0.00 m, kelihatan seperti ralat', 'JPS 显示 0.00 米，看起来是错误'),
      };
      if (r?.riverLevelM == null) return what;
      return context.tr('$what. Last good reading: ${since()}', '$what. Bacaan sah terakhir: ${since()}',
          '$what。最后有效读数：${since()}');
  }
}

/// Levels below 0 are real at tidal gates. Never shows "-0.00 m".
String metres(double v) {
  final r = (v * 100).round() / 100;
  return '${(r == 0 ? 0.0 : r).toStringAsFixed(2)} m';
}

String? lineHeight(StationStatus s, RiskLevel? level) {
  final t = s.station.thresholds;
  if (t == null || level == null) return null;
  return metres(switch (level) {
    RiskLevel.normal => t.normal,
    RiskLevel.alert => t.alert,
    RiskLevel.warning => t.warning,
    RiskLevel.danger => t.danger,
  });
}

String? towardsText(BuildContext context, StationStatus s) {
  final p = s.percentToTarget, l = s.targetLevel;
  if (s.level == RiskLevel.danger) {
    final h = lineHeight(s, RiskLevel.danger);
    return context.tr('Above the Danger line${h == null ? '' : ' ($h)'}', 'Di atas garis Bahaya${h == null ? '' : ' ($h)'}',
        '高于危险线${h == null ? '' : '（$h）'}');
  }
  if (p == null || l == null) return null;
  final h = lineHeight(s, l);
  final at = h == null ? '' : ' ($h)';
  return context.tr('${p.round()}% to ${context.levelName(l)}$at', '${p.round()}% ke ${context.levelName(l)}$at', '距${context.levelName(l)} ${p.round()}%${h == null ? '' : '（$h）'}');
}
