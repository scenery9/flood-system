/// Spelt exactly as the JPS Selangor feed, so the database and the app agree.
const List<String> selangorDistricts = [
  'GOMBAK',
  'HULU LANGAT',
  'HULU SELANGOR',
  'KLANG',
  'KUALA LANGAT',
  'KUALA SELANGOR',
  'PETALING',
  'SABAK BERNAM',
  'SEPANG',
];

const List<String> melakaDistricts = [
  'ALOR GAJAH',
  'JASIN',
  'MELAKA TENGAH',
];

const List<String> allDistricts = [...selangorDistricts, ...melakaDistricts];

String? stateOfDistrict(String? district) {
  final d = normaliseDistrict(district);
  if (d == null) return null;
  return selangorDistricts.contains(d) ? 'Selangor' : 'Melaka';
}

/// Official spelling, accepting any case and extra spaces. Null if unknown.
String? normaliseDistrict(String? name) {
  if (name == null) return null;
  final n = name.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
  return allDistricts.contains(n) ? n : null;
}
