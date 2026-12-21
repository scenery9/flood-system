import 'risk_level.dart';

enum AppLanguage { en, ms, zh }

enum TextSize { small, medium, large }

class AppSettings {
  const AppSettings({
    this.language = AppLanguage.en,
    this.textSize = TextSize.medium,
    this.highContrast = false,
    this.glassNav = false,
    this.region,
    this.notificationThreshold = RiskLevel.warning,
  });
  final AppLanguage language;
  final TextSize textSize;
  final bool highContrast;

  /// Frosted see-through bottom menu instead of solid white
  final bool glassNav;

  /// Null for all states
  final String? region;

  /// Warning by default, early enough without alerting on every small rise
  final RiskLevel notificationThreshold;

  AppSettings copyWith({
    AppLanguage? language,
    TextSize? textSize,
    bool? highContrast,
    bool? glassNav,
    String? region,
    bool clearRegion = false,
    RiskLevel? notificationThreshold,
  }) =>
      AppSettings(
          language: language ?? this.language,
          textSize: textSize ?? this.textSize,
          highContrast: highContrast ?? this.highContrast,
          glassNav: glassNav ?? this.glassNav,
          region: clearRegion ? null : (region ?? this.region),
          notificationThreshold: notificationThreshold ?? this.notificationThreshold);

  Map<String, String> toMap() => {
        'language': language.name,
        'textSize': textSize.name,
        'highContrast': '$highContrast',
        'glassNav': '$glassNav',
        if (region != null) 'region': region!,
        'notificationThreshold': notificationThreshold.name,
      };

  /// Missing or unreadable values fall back to defaults
  factory AppSettings.fromMap(Map<String, String> m) {
    T pick<T extends Enum>(List<T> values, String? name, T fallback) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return fallback;
    }

    const d = AppSettings();
    final threshold = pick(RiskLevel.values, m['notificationThreshold'], d.notificationThreshold);
    final region = m['region']?.trim();
    return AppSettings(
        language: pick(AppLanguage.values, m['language'], d.language),
        textSize: pick(TextSize.values, m['textSize'], d.textSize),
        highContrast: m['highContrast'] == 'true',
        glassNav: m['glassNav'] == 'true',
        region: (region == null || region.isEmpty) ? null : region,
        notificationThreshold:
            threshold == RiskLevel.normal ? d.notificationThreshold : threshold);
  }
}
