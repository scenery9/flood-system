import '../data/supabase_api.dart';

/// A news headline about a flood near a river station. Found by a script (logger/jps_logger/news.py), so not confirmed.
class NewsReport {
  NewsReport({required this.url, required this.title, required this.site, required this.publishedAt, required this.place});

  final Uri url;
  final String title;

  /// Name of the news site, e.g. "Astro Awani"
  final String site;
  final DateTime publishedAt;
  final String place;

  /// Only these sites are opened from the app
  static const sites = {
    'kosmo.com.my': 'Kosmo!',
    'berita.rtm.gov.my': 'RTM',
    'malaysiagazette.com': 'MalaysiaGazette',
    'melakahariini.my': 'Melaka Hari Ini',
    'therakyatpost.com': 'The Rakyat Post',
    'thesun.my': 'The Sun',
    'scoop.my': 'Scoop',
    'astroawani.com': 'Astro Awani',
    'malaysiakini.com': 'Malaysiakini',
    'getaran.my': 'Getaran',
    'mediaselangor.com': 'Media Selangor',
  };

  /// Null when the link, the date or the text cannot be trusted
  static NewsReport? fromRow(Map<String, dynamic> r) {
    final url = Uri.tryParse('${r['url']}');
    final at = DateTime.tryParse('${r['published_at']}');
    final title = '${r['title'] ?? ''}'.trim(), place = '${r['place'] ?? ''}'.trim();
    if (url == null || url.scheme != 'https' || at == null || title.isEmpty || place.isEmpty) return null;
    final site = sites[url.host.replaceFirst('www.', '')];
    if (site == null || !const {'Selangor', 'Melaka'}.contains(r['state'])) return null;
    return NewsReport(url: url, title: title, site: site, publishedAt: at.toUtc(), place: place);
  }
}

typedef NewsList = ({List<NewsReport> items, DateTime? checked});

abstract class NewsReportSource {
  Future<NewsList> latest();
}

class LiveNewsReportSource implements NewsReportSource {
  LiveNewsReportSource(this.api, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final SupabaseApi api;
  final DateTime Function() _clock;

  static const showFor = Duration(days: 3);

  @override
  Future<NewsList> latest() async {
    final since = _clock().toUtc().subtract(showFor).toIso8601String();
    final (rows, runs) = await (
      api.select('news_reports', {
        'select': 'url,title,published_at,place,state',
        'published_at': 'gte.$since',
        'order': 'published_at.desc',
        'limit': '50',
      }),
      api.select('news_run', {'select': 'ran_at', 'limit': '1'}),
    ).wait;
    return (
      items: rows.map(NewsReport.fromRow).nonNulls.toList(),
      checked: runs.isEmpty ? null : DateTime.tryParse('${runs.first['ran_at']}')?.toUtc(),
    );
  }
}
