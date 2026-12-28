import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';

Map<String, dynamic> row([Map<String, dynamic> change = const {}]) => {
      'url': 'https://www.kosmo.com.my/2026/12/01/a/',
      'title': 'Banjir di Meru',
      'published_at': '2026-12-01T10:00:00+00:00',
      'place': 'Meru',
      'state': 'Selangor',
      ...change,
    };

void main() {
  test('a good row keeps its headline and gets the site name', () {
    final r = NewsReport.fromRow(row())!;
    expect((r.title, r.site, r.place), ('Banjir di Meru', 'Kosmo!', 'Meru'));
    expect(r.publishedAt, DateTime.utc(2026, 12, 1, 10));
  });

  test('links outside the known news sites, other states and broken rows are dropped', () {
    for (final bad in [
      {'url': 'http://www.kosmo.com.my/a'},
      {'url': 'https://kosmo.com.my.evil.example/a'},
      {'url': 'javascript:alert(1)'},
      {'url': null},
      {'state': 'Kelantan'},
      {'published_at': 'yesterday'},
      {'title': ' '},
      {'place': null},
    ]) {
      expect(NewsReport.fromRow(row(bad)), isNull, reason: '$bad');
    }
  });
}
