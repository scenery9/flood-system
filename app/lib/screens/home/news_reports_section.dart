import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';
import '../../widgets/skeleton.dart';

const _shortList = 4;

/// Read every 3 hours, so a day without a read means checks were missed
const _outOfDateAfter = Duration(hours: 24);

/// News headlines under the JKR floods. A failed load never hides the JKR list above it.
class NewsReportsSection extends StatefulWidget {
  const NewsReportsSection({super.key, required this.news});
  final Future<NewsList> news;

  @override
  State<NewsReportsSection> createState() => _NewsReportsSectionState();
}

class _NewsReportsSectionState extends State<NewsReportsSection> {
  bool _all = false;

  @override
  Widget build(BuildContext context) => FutureBuilder<NewsList>(
        future: widget.news,
        builder: (context, snap) {
          final loading = snap.connectionState == ConnectionState.waiting && snap.data == null;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionHeader(context.tr('News reports', 'Laporan berita', '新闻报道')),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin + 16, 0, kMargin + 16, 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.info_outline, size: 20, color: context.colors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      context.tr('Not confirmed. Follow JPS and NADMA for official warnings.',
                          'Belum disahkan. Ikut JPS dan NADMA untuk amaran rasmi.', '未经证实。官方警报请以 JPS 和 NADMA 为准。'),
                      key: const ValueKey('news-not-confirmed'),
                      style: context.text.bodyMedium),
                ),
              ]),
            ),
            LoadingFade(
              loading: loading,
              child: loading ? const SkeletonList(rows: 2, dot: true) : _list(context, snap),
            ),
          ]);
        },
      );

  Widget _list(BuildContext context, AsyncSnapshot<NewsList> snap) {
    Widget message(String text) => GroupCard(children: [
          Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(text, style: context.text.bodyLarge)),
        ]);
    final data = snap.data;
    if (snap.hasError || data == null) {
      return message(context.tr('Could not load news reports. Pull down to try again.',
          'Laporan berita tidak dapat dimuatkan. Tarik ke bawah untuk cuba lagi.', '无法载入新闻报道。下拉重试。'));
    }
    final checked = data.checked, items = data.items;
    final outOfDate = checked == null || DateTime.now().difference(checked) > _outOfDateAfter;
    if (items.isEmpty) {
      return message(outOfDate
          ? context.tr('News has not been checked in the last day.', 'Berita belum disemak dalam sehari yang lalu.', '过去一天未检查新闻。')
          : context.tr('No news of floods near a river station in the last 3 days.',
              'Tiada berita banjir berhampiran stesen sungai dalam 3 hari lalu.', '过去 3 天没有河流站附近的水灾新闻。'));
    }
    final shown = _all ? items : items.take(_shortList).toList();
    return GroupCard(children: [
      for (var i = 0; i < shown.length; i++) _NewsRow(shown[i], last: i == shown.length - 1 && shown.length == items.length),
      if (shown.length < items.length)
        SizedBox(
          width: double.infinity,
          child: TextButton(
            key: const ValueKey('news-show-all'),
            onPressed: () => setState(() => _all = true),
            child: Text(context.tr('Show all (${items.length})', 'Tunjuk semua (${items.length})', '显示全部（${items.length}）')),
          ),
        ),
    ]);
  }
}

class _NewsRow extends StatelessWidget {
  const _NewsRow(this.item, {required this.last});
  final NewsReport item;
  final bool last;

  Future<void> _open(BuildContext context) async {
    final ok = await AppScope.of(context).deps.opener.open(item.url);
    if (!ok && context.mounted) {
      await showProblem(context, context.tr('The news page could not be opened.', 'Halaman berita tidak dapat dibuka.', '无法打开新闻页面。'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final age = formatAge(context, DateTime.now().difference(item.publishedAt));
    return Semantics(
      button: true,
      link: true,
      child: InkWell(
        key: ValueKey('news-${item.url}'),
        onTap: () => _open(context),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.divider))),
          child: Row(children: [
            CircleAvatar(radius: 20, backgroundColor: c.primaryTint, child: Icon(Icons.newspaper_outlined, size: 22, color: c.primary)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(
                    context.tr('Near ${item.place}, ${item.site}, $age', 'Berhampiran ${item.place}, ${item.site}, $age',
                        '${item.place} 附近，${item.site}，$age'),
                    style: context.text.bodyMedium),
              ]),
            ),
            const SizedBox(width: 8),
            Icon(Icons.open_in_new, size: 20, color: c.textMuted),
          ]),
        ),
      ),
    );
  }
}
