import 'dart:async';

import 'package:flood_core/flood_core.dart';
// Table also exists in Flutter; this app uses flood_core's.
import 'package:material_ui/material_ui.dart' hide Table;

import '../security/phone_lock.dart';
import '../security/staff_passkeys.dart';
import 'platform.dart';
import 'zh.dart';

/// Real phone versions from main.dart, in-memory ones in tests.
class AppDeps {
  AppDeps({
    required this.repository,
    required this.followedStore,
    required this.settingsStore,
    required this.profileStore,
    required this.progressStore,
    required this.contactStore,
    required this.centres,
    required this.forecastSource,
    required this.lock,
    required this.phone,
    required this.opener,
    required this.location,
    required this.speaker,
    required this.voiceStore,
    required this.routes,
    this.showMapTiles = true,
    this.push,
    this.pushTokens,
    HeightAlertStore? heights,
    this.liveData = false,
    SettingsStore? flagsStore,
    SettingsStore? routeStore,
    SettingsStore? reportsStore,
    SettingsStore? cardStore,
    this.cardKeys = trustedForecastKeys,
    this.passkeys,
    this.deleteAccount,
    this.reports,
    this.contacts,
    this.refreshEvery,
    this.centreChanges,
    this.staff,
    this.floodHistory,
    this.rainOutlook,
    this.rainHistory,
    this.readingHistory,
    this.floodEvents,
    this.newsReports,
    this.family,
    this.inviteTapToJoin = false,
  })  : heights = heights ?? HeightAlertStore(InMemorySettingsStore()),
        flagsStore = flagsStore ?? InMemorySettingsStore(),
        routeStore = routeStore ?? InMemorySettingsStore(),
        reportsStore = reportsStore ?? InMemorySettingsStore(),
        cardStore = cardStore ?? InMemorySettingsStore();

  final StationRepository repository;
  final FollowedStore followedStore;
  final SettingsStore settingsStore;
  final SettingsStore profileStore;
  final SettingsStore progressStore;
  final SettingsStore contactStore;
  final Table<EvacuationPoint> centres;
  final ForecastSource forecastSource;

  final RainOutlookSource? rainOutlook;

  final RainHistorySource? rainHistory;

  /// Null without Supabase, so reason pages skip the past-readings chart
  final ReadingHistorySource? readingHistory;

  final FloodEventSource? floodEvents;

  /// Null without Supabase, so no made-up news is ever shown
  final NewsReportSource? newsReports;
  final HouseholdLockService lock;
  final PhoneLockChecker phone;
  final UrlOpener opener;
  final LocationProvider location;
  final Speaker speaker;
  final SettingsStore voiceStore;

  /// Null without a key, so routes open in Google Maps
  final RouteProvider? routes;

  /// False in tests so no map tiles are downloaded
  final bool showMapTiles;

  final PushAlertService? push;

  final PushTokens? pushTokens;

  final HeightAlertStore heights;

  /// False for the built-in sample data
  final bool liveData;

  final SettingsStore flagsStore;

  final SettingsStore routeStore;

  final SettingsStore reportsStore;

  /// Signed warnings for this phone's areas, for when there is no internet
  final SettingsStore cardStore;
  final Map<String, String> cardKeys;

  /// Null until the invite website is online, so staff only see the password
  final StaffPasskeys? passkeys;

  /// Deletes this phone's account and everything under it on the server
  final Future<void> Function()? deleteAccount;

  /// Null keeps them on the phone, and the app says staff will not see them
  final PublicReportsBackend? reports;

  final ContactPicker? contacts;

  /// Null in tests, so no timer is left running
  final Duration? refreshEvery;

  /// Fires when staff or families change a relief centre. Null without Supabase.
  final Stream<void>? centreChanges;

  /// Null without Supabase, so the staff page is for practice
  final LiveStaff? staff;

  final Future<String> Function()? floodHistory;

  /// Null without Supabase, and the Family page says so
  final FamilyService? family;

  /// True once web_invite/ is on GitHub Pages. Until then the invite says to paste the link.
  final bool inviteTapToJoin;
}

enum PushStatus {
  notSetUp,

  /// Android 13+ and iPhone ask first
  needsPermission,

  /// Only the phone's settings can change it
  blocked,

  on,

  /// Retried on the next refresh
  failed,
}

enum HeightError { invalid, limit }

enum FollowError { limit, unknown }

enum RouteError {
  notSetUp,
  failed,

  unchecked,

  /// The route server refuses centres over [maxRouteKm] away
  tooFar,
}

/// Same limit as the route server.
const maxRouteKm = 150.0;

class RouteOutcome {
  const RouteOutcome({this.plan, this.error, this.savedAt, this.fromSaved = false});
  final RoutePlan? plan;
  final RouteError? error;

  final DateTime? savedAt;

  /// Live route failed, so [plan] is the saved copy and [error] says why
  final bool fromSaved;
}

enum AppTab { home, prepare, centres, more }

class AppController extends ChangeNotifier {
  AppController(this.deps)
      : monitoring = MonitoringService(repository: deps.repository),
        followed = FollowedAreasService(store: deps.followedStore, repository: deps.repository),
        evacuation = EvacuationService(points: deps.centres, newId: sequentialIds('pps')),
        settingsService = SettingsService(deps.settingsStore),
        household = HouseholdService(profileStore: deps.profileStore, progressStore: deps.progressStore),
        forecastService = ForecastService(source: deps.forecastSource),
        routeCache = RouteCache(deps.routeStore),
        locationConsent = LocationConsentService(deps.flagsStore) {
    home = HomeService(
        monitoring: monitoring,
        followed: followed,
        jointRisk: deps.rainOutlook == null ? null : JointRiskService(deps.rainOutlook!));
    reports = PublicReportsService(deps.reports ??
        LocalReportsBackend(deps.reportsStore, centreName: (id) {
          for (final c in centres) {
            if (c.point.id == id) return c.point.name;
          }
          return null;
        }));
  }

  final AppDeps deps;
  final MonitoringService monitoring;
  final FollowedAreasService followed;
  final EvacuationService evacuation;
  final SettingsService settingsService;
  final HouseholdService household;
  final ForecastService forecastService;
  late final HomeService home;
  final PreparednessService preparedness = const PreparednessService();
  final RouteCache routeCache;
  late final PublicReportsService reports;
  final LocationConsentService locationConsent;

  bool loading = true;
  String? loadError;
  AppSettings settings = const AppSettings();
  HomeData? homeData;
  List<StationStatus> statuses = const [];
  ForecastResult? forecast;
  List<NearbyEvacuation> centres = const [];
  HouseholdProfile? profile;
  bool setupSkipped = false;
  Set<String> done = {};
  bool householdVisible = false;
  String? emergencyContact;
  AppTab tab = AppTab.home;
  int areaIndex = 0;
  LocationFix? location;
  bool readAloud = true;
  bool slowSpeech = false;
  PushStatus pushStatus = PushStatus.notSetUp;

  Map<String, double> heights = const {};

  /// Only from the phone's real location
  StationStatus? nearest;

  LocationChoice locationChoice = const LocationChoice();

  bool askLocationNow = false;

  MyHeadcount? headcount;

  final Map<String, SavedRoute> savedRoutes = {};

  /// Checked warnings kept on this phone, filled only when new data cannot be loaded
  List<WarningCard> savedWarnings = const [];
  DateTime? _lastRefresh;
  Timer? _timer;
  StreamSubscription<void>? _live;
  Timer? _liveWait;

  String? speakingId;

  GeoPoint get userLocation => location!.point;
  LocationIssue? get locationIssue => location?.issue;

  /// Real phone position, as opposed to a chosen place or a stand-in
  bool get usingGps => location?.isGps ?? false;
  bool get usingChosenPlace => location?.chosen ?? false;
  AppLanguage get language => settings.language;

  bool get needsSetup => !loading && profile == null && !setupSkipped;

  Future<void> init() async {
    _watchResume();
    // Many changes at once cause one reload
    _live ??= deps.centreChanges?.listen((_) {
      if (_liveWait?.isActive ?? false) return;
      _liveWait = Timer(const Duration(milliseconds: 500), reloadCentres);
    });
    loading = true;
    notifyListeners();
    try {
      settings = await settingsService.load();
      profile = await household.loadProfile();
      setupSkipped = await household.setupSkipped();
      done = await household.doneItems();
      emergencyContact = (await deps.contactStore.load())['phone'];
      final voice = await deps.voiceStore.load();
      readAloud = voice['readAloud'] != 'false';
      slowSpeech = voice['slow'] == 'true';
      heights = await deps.heights.load();
      await _locate(launch: true);
      await _loadData();
      await refreshHouseholdVisibility(notify: false);
      loadError = null;
    } catch (e, st) {
      debugPrint('load failed: $e\n$st');
      await _openSavedWarnings();
      loadError = 'Could not load data. Pull down to try again.';
    }
    loading = false;
    notifyListeners();
    unawaited(_loadHeadcount());
    unawaited(loadFamily());
      // Alerts are on by default, so the first launch asks for notification permission once
    final flags = await deps.flagsStore.load();
    final askNow = flags['pushAsked'] != 'true' && deps.push != null && deps.pushTokens != null;
    if (askNow) await deps.flagsStore.save({...flags, 'pushAsked': 'true'});
    unawaited(syncPush(ask: askNow));
    _prefetchRoute();
    final every = deps.refreshEvery;
    if (every != null) _timer ??= Timer.periodic(every, (_) => refresh());
  }

  Future<void> refresh({bool askLocation = false}) async {
    _lastRefresh = DateTime.now();
    try {
      await _locate(ask: askLocation);
      await _loadData();
      loadError = null;
    } catch (e, st) {
      debugPrint('refresh failed: $e\n$st');
      await _openSavedWarnings();
      loadError = 'Could not load data. Pull down to try again.';
    }
    notifyListeners();
    if (pushStatus == PushStatus.failed) unawaited(syncPush());
    _prefetchRoute();
  }

  Future<void> _loadData() async {
    homeData = await home.load(userLocation: userLocation);
    statuses = await monitoring.loadStatuses(userLocation: userLocation);
    forecast = await forecastService.load(statuses);
    floodHistory ??= await _loadFloodHistory(deps.floodHistory);
    await _loadCentres();
      // Distances from the sample point would be wrong
    nearest = locationIssue == null ? nearestStation(statuses, riverOnly: true) : null;
    final flags = await deps.flagsStore.load();
    areasArranged = flags[_arrangedFlag] == 'true';
    _orderAreas();
    await _saveAlertPrefs(AlertListPrefs.fromFlags(flags));
    final n = homeData!.areaCards.length;
    if (areaIndex >= n) areaIndex = n == 0 ? 0 : n - 1;
    await _checkDangerRain();
    await _keepWarnings();
    _lastRefresh = DateTime.now();
  }

  /// Throws [WarningCardException] for a fake or old card
  Future<WarningCard> openCard(String text) => WarningCard.open(text, now: DateTime.now(), trustedKeys: deps.cardKeys);

  Future<void> _keepWarnings() async {
    savedWarnings = const [];
    final now = forecast?.forecasts.values ?? const <StationForecast>[];
    // A practice forecast stands in when the real one could not be loaded, so the saved cards stay
    if (now.isEmpty || now.first.isPracticeData) return;
    final mine = {?nearest?.station.id, for (final a in areas) riverStatusFor(a).station.id};
    await deps.cardStore.save({
      for (final f in now)
        if (mine.contains(f.stationId)) f.stationId: ?f.card,
    });
  }

  Future<void> _openSavedWarnings() async {
    final out = <WarningCard>[];
    for (final text in (await deps.cardStore.load()).values) {
      try {
        out.add(await openCard(text));
      } on WarningCardException {
        // Too old by now
      }
    }
    savedWarnings = out..sort((a, b) => b.worst.index - a.worst.index);
  }

  /// Removes this person from the server and the phone. Language and text size stay.
  Future<void> deleteMyData() async {
    await deps.deleteAccount?.call();
    for (final s in [
      deps.profileStore, deps.progressStore, deps.contactStore, deps.routeStore, deps.reportsStore,
      deps.flagsStore, deps.cardStore, deps.heights.store,
    ]) {
      await s.save({});
    }
    await deps.followedStore.save([]);
    await deps.family?.forgetKey();
    family = null;
    familyPins = const [];
    headcount = null;
    partyChosen = null;
    savedRoutes.clear();
    _syncSharing();
    await init();
  }

  /// At Danger, a long rain spell with more rain coming means leave now instead of waiting 30 minutes
  RainSpell? dangerRain;

  Future<void> _checkDangerRain() async {
    dangerRain = null;
    final a = currentArea, source = deps.rainHistory;
    if (a == null || source == null || checklistLevel != RiskLevel.danger) return;
    final gauge = rainFor(a)?.gauge.station.id ?? a.station.id;
    final outlook = jointFor(a.station.id)?.rainOutlook ?? jointFor(gauge)?.rainOutlook;
    if (!moreRainExpected(outlook)) return;
    try {
      dangerRain = detectRainSpell(await source.hourly(gauge), DateTime.now().toUtc());
    } catch (_) {
      dangerRain = null; // offline, so the 30-minute rule stands
    }
  }

  void selectTab(AppTab t) {
    if (tab == t) return;
    tab = t;
    notifyListeners();
  }

  void selectArea(int i) {
    final n = homeData?.areaCards.length ?? 0;
    if (n == 0) return;
    final next = i.clamp(0, n - 1);
    if (next == areaIndex) return;
    areaIndex = next;
    notifyListeners();
    final before = dangerRain;
    _checkDangerRain().then((_) {
      if (dangerRain != before) notifyListeners();
    });
  }

  static const _arrangedFlag = 'areasArranged';

  /// Until the user arranges them, the area nearest the phone comes first
  bool areasArranged = false;

  void _orderAreas() {
    final cards = homeData?.areaCards;
    if (cards == null || areasArranged || locationIssue != null) return;
    final saved = [for (final c in cards) c.station.id];
    double key(StationStatus s) => s.distanceKm ?? double.infinity;
      // Stable, so equal distances keep the saved order
    final sorted = [...cards]..sort((a, b) {
        final d = key(a).compareTo(key(b));
        return d != 0 ? d : saved.indexOf(a.station.id).compareTo(saved.indexOf(b.station.id));
      });
    cards
      ..clear()
      ..addAll(sorted);
  }

  Future<void> moveArea(int i, int delta) => reorderArea(i, i + delta);

  Future<void> reorderArea(int i, int j) async {
    final cards = homeData?.areaCards;
    if (cards == null || i == j) return;
    if (i < 0 || j < 0 || i >= cards.length || j >= cards.length) return;
    final selectedId = currentArea?.station.id;
    final moved = cards.removeAt(i);
    cards.insert(j, moved);
    await followed.reorder([for (final c in cards) c.station.id]);
    await _setArranged(true);
    areaIndex = selectedId == null ? 0 : cards.indexWhere((c) => c.station.id == selectedId);
    notifyListeners();
  }

  Future<void> sortAreasByNearest() async {
    await _setArranged(false);
    _orderAreas();
    areaIndex = 0;
    notifyListeners();
  }

  Future<void> _setArranged(bool on) async {
    areasArranged = on;
    final flags = await deps.flagsStore.load();
    await deps.flagsStore.save({...flags, _arrangedFlag: on ? 'true' : 'false'});
  }

  List<StationStatus> get areas => homeData?.areaCards ?? const [];
  StationStatus? get currentArea => areas.isEmpty ? null : areas[areaIndex];

  /// Alert when unknown or old, to stay on the safe side
  RiskLevel get checklistLevel {
    final a = currentArea;
    if (a == null) return RiskLevel.normal;
    final r = riverStatusFor(a);
    return r.isActionable ? r.level! : RiskLevel.alert;
  }

  /// Own gauge, or the nearest recent river gauge within 10 km
  RiverSource? riverFor(StationStatus s) => riverSourceFor(s, statuses.isEmpty ? [s] : statuses);

  StationStatus riverStatusFor(StationStatus s) => riverFor(s)?.gauge ?? s;

  RainSource? rainFor(StationStatus s) => rainSourceFor(s, statuses, now: DateTime.now());

  /// Home card and Why page only. May be the labelled practice forecast.
  StationForecast? cardForecastFor(String stationId) => forecast?.forecasts[stationId];

  /// Sends readings, but the AI's list leaves it out
  bool leftOutByAi(String stationId) =>
      forecast?.covered?.contains(stationId) == false && cardForecastFor(stationId) == null && (statusOf(stationId)?.isActionable ?? false);

  /// Counted past readings from history_chance.py, shipped with the app
  FloodHistoryTable? floodHistory;

  static Future<FloodHistoryTable?> _loadFloodHistory(Future<String> Function()? read) async {
    if (read == null) return null;
    try {
      return FloodHistoryTable.fromJson(await read());
    } catch (_) {
      return null;
    }
  }

  /// 24-hour history chance is hidden for now. Set true to bring it back.
  static const bool show24hChance = false;

  /// AI 3-hour Danger chance (real forecasts only), else the 24-hour history chance. [model] false uses history only.
  AreaFloodChance? areaChanceFor(StationStatus s, {bool model = true}) {
    final t = show24hChance ? floodHistory : null;
    RiverDangerChance? modelChance(StationStatus g) {
      final fc = forecastFor(g.station.id)?.floodChance3h;
      if (fc == null || fc.headlineLevel != RiskLevel.danger) return null;
      if (fc.already && (g.riverLevel ?? 0) < (g.station.thresholds?.danger ?? 0)) return null; // has dropped since
      if (fc.already) return RiverDangerChance(gauge: g, atDanger: true, hoursAhead: fc.horizonHours, fromModel: true);
      final p = fc.chance;
      return p == null ? null : RiverDangerChance(gauge: g, chance: p, hoursAhead: fc.horizonHours, fromModel: true);
    }

    if (t == null && !model) return null;
    final rain = rainFor(s);
    double? change3h(String id) {
      for (final f in forecastFor(id)?.factors ?? const <ForecastFactor>[]) {
        if (f.feature == 'level_change_3h') return f.value;
      }
      return null;
    }

    return areaFloodChance(s, statuses.isEmpty ? [s] : statuses, t,
        heavyRainNow: rain != null && rain.intensity.index >= RainIntensity.heavy.index, change3hM: change3h,
        modelChance: model ? modelChance : null);
  }

  JointAssessment? jointFor(String stationId) => homeData?.joint[stationId];

  /// With live data the practice forecast is left out, so made-up numbers never look real
  StationForecast? forecastFor(String stationId) {
    final f = cardForecastFor(stationId);
    return f != null && f.isPracticeData && deps.liveData ? null : f;
  }

  /// Measured rise (+) or fall (-) in metres over the last 3 hours, else the last hour. Null when unknown or under 5 cm.
  double? riverChangeFor(StationStatus s) {
    if (!s.isActionable || s.riverLevel == null) return null;
    final f = forecastFor(s.station.id);
    if (f == null) return null;
    for (final name in const ['level_change_3h', 'level_change_1h']) {
      final v = f.floodChance3h?.inputsNow[name] ??
          f.floodChance?.inputsNow[name] ??
          f.factors.where((x) => x.feature == name).firstOrNull?.value;
      if (v != null) return v.abs() < 0.05 ? null : v;
    }
    return null;
  }

  Map<String, StationForecast> get _trustedForecasts {
    final all = forecast?.forecasts ?? const <String, StationForecast>{};
    if (!deps.liveData) return all;
    return {for (final e in all.entries) if (!e.value.isPracticeData) e.key: e.value};
  }

  ActiveAlerts get alerts => activeAlerts(
        statuses: statuses,
        // A saved rain gauge is watched through its river gauge
        savedIds: {for (final a in areas) ...{a.station.id, riverStatusFor(a).station.id}},
        nearestId: nearest?.station.id,
        forecasts: _trustedForecasts,
        minLevel: settings.notificationThreshold,
        nearbyKm: locationIssue == null ? 10.0 : -1.0,
        heights: heights,
      );

  /// The user's order and removed alerts for the Alerts page
  AlertListPrefs alertPrefs = const AlertListPrefs();

  /// "Now" alerts in the user's order, without removed ones
  List<ActiveAlert> get alertsNow => arrangeAlerts(alerts.now, alertPrefs);

  /// Removed alerts that are still at the level they were removed at
  int get removedAlerts => alerts.now.where(alertPrefs.hides).length;

  Future<void> _saveAlertPrefs(AlertListPrefs next) async {
    next = next.prune(alerts.now);
    final flags = await deps.flagsStore.load();
    if (!AlertListPrefs.fromFlags(flags).sameAs(next)) await deps.flagsStore.save({...flags, ...next.toFlags()});
    alertPrefs = next;
  }

  /// Hides it on the Alerts page until it gets worse. Phone notifications are not changed.
  Future<void> removeAlert(ActiveAlert a) async {
    await _saveAlertPrefs(AlertListPrefs(order: alertPrefs.order, hidden: {...alertPrefs.hidden, a.status.station.id: a.level}));
    notifyListeners();
  }

  /// [ids] is the full list in its new order
  Future<void> reorderAlerts(List<String> ids) async {
    await _saveAlertPrefs(AlertListPrefs(order: ids, hidden: alertPrefs.hidden));
    notifyListeners();
  }

  /// Undo for [removeAlert]
  Future<void> unhideAlert(String stationId) async {
    await _saveAlertPrefs(AlertListPrefs(order: alertPrefs.order, hidden: {...alertPrefs.hidden}..remove(stationId)));
    notifyListeners();
  }

  Future<void> restoreAlerts() async {
    await _saveAlertPrefs(AlertListPrefs(order: alertPrefs.order));
    notifyListeners();
  }

  bool isSaved(String stationId) => areas.any((a) => a.station.id == stationId);

  StationStatus? statusOf(String stationId) {
    for (final s in statuses) {
      if (s.station.id == stationId) return s;
    }
    return null;
  }

  Future<bool> isFollowed(String id) => followed.isFollowed(id);

  /// Null when it worked
  Future<FollowError?> follow(String id) async {
    try {
      await followed.follow(id);
    } on FollowLimitReachedException {
      return FollowError.limit;
    } on UnknownStationException {
      return FollowError.unknown;
    }
    await refresh();
    unawaited(syncPush());
    return null;
  }

  Future<void> unfollow(String id) async {
    await followed.unfollow(id);
    await refresh();
    unawaited(syncPush());
  }

  Future<void> updateSettings(AppSettings s) async {
    final before = settings;
    settings = await settingsService.save(s);
    notifyListeners();
    if (before.notificationThreshold != settings.notificationThreshold || before.language != settings.language) {
      unawaited(syncPush());
    }
  }

  Future<void> _pushQueue = Future.value();

  /// One sync at a time. [ask] shows the permission prompt. Failures only change [pushStatus].
  Future<void> syncPush({bool ask = false}) =>
      _pushQueue = _pushQueue.then((_) => _syncPush(ask)).catchError((Object _) {});

  Future<void> _syncPush(bool ask) async {
    final service = deps.push, tokens = deps.pushTokens;
    if (service == null || tokens == null) {
      _setPush(PushStatus.notSetUp);
      return;
    }
    try {
      var p = await tokens.permission();
      if (p != PushPermission.granted && ask) p = await tokens.ask();
      if (p != PushPermission.granted) {
        _setPush(p == PushPermission.denied ? PushStatus.blocked : PushStatus.needsPermission);
        return;
      }
      final token = await tokens.token();
      if (token == null) {
        _setPush(PushStatus.failed);
        return;
      }
      await service.register(token: token, platform: tokens.platform, language: language);
      await service.syncRules(pushRulesFor(
          followedStationIds: await followed.list(),
          threshold: settings.notificationThreshold,
          heights: heights,
          nearestStationId: nearest?.station.id));
      _setPush(PushStatus.on);
    } catch (_) {
      _setPush(PushStatus.failed);
    }
  }

  void _setPush(PushStatus s) {
    if (pushStatus == s) return;
    pushStatus = s;
    notifyListeners();
  }

  Future<HeightError?> setHeightAlert(String stationId, double levelM) async {
    try {
      heights = await deps.heights.set(stationId, levelM);
    } on ValidationException {
      return HeightError.invalid;
    } on ConflictException {
      return HeightError.limit;
    }
    notifyListeners();
    unawaited(syncPush());
    return null;
  }

  Future<HeightError?> setLevelAlert(String stationId, RiskLevel level) async {
    final t = statusOf(stationId)?.station.thresholds;
    for (final c in levelChoicesFor(t)) {
      if (c.level == level) return setHeightAlert(stationId, c.metres);
    }
    return HeightError.invalid;
  }

  Future<void> removeHeightAlert(String stationId) async {
    heights = await deps.heights.remove(stationId);
    notifyListeners();
    unawaited(syncPush());
  }

  Future<void> setEmergencyContact(String? phone) async {
    final v = phone?.trim();
    emergencyContact = (v == null || v.isEmpty) ? null : v;
    await deps.contactStore.save(emergencyContact == null ? {} : {'phone': emergencyContact!});
    notifyListeners();
  }

  Future<void> saveProfile(HouseholdProfile p) async {
    profile = await household.saveProfile(p);
    setupSkipped = false;
    notifyListeners();
  }

  Future<void> skipSetup() async {
    await household.skipSetup();
    setupSkipped = await household.setupSkipped();
    notifyListeners();
  }

  List<PrepItem> checklist(RiskLevel level) => preparedness.checklist(level, profile, language: language);

  List<PrepItem> advice(RiskLevel level) => preparedness.advice(level, profile, language: language);

  Future<void> setDone(String id, bool value) async {
    done = await household.setDone(id, value);
    notifyListeners();
  }

  /// Undo for [resetLevel]: ticks [ids] again
  Future<void> restoreDone(Set<String> ids) async {
    for (final id in ids.difference(done)) {
      done = await household.setDone(id, true);
    }
    notifyListeners();
  }

  Future<void> resetLevel(RiskLevel level) async {
    done = await household.resetLevel(level);
    notifyListeners();
  }

  /// Shown on Prepare only when the lock allows it without asking
  Future<void> refreshHouseholdVisibility({bool notify = true}) async {
    try {
      householdVisible = await deps.lock.nextStep(await deps.phone.status()) == LockStep.open;
    } catch (_) {
      householdVisible = false;
    }
    if (notify) notifyListeners();
  }

  /// Open, with space and a checked position
  NearbyEvacuation? get nearestAvailable {
    for (final c in centres) {
      if (c.point.isAvailable && c.point.locationChecked) return c;
    }
    return null;
  }

  /// Chosen number, else family members at home, else household profile, else 1
  int? partyChosen;
  int get partySize => partyChosen ?? family?.atHome.length ?? profile?.people ?? 1;

  void setPartySize(int n) {
    partyChosen = n.clamp(1, PublicReportsService.maxPeople);
    notifyListeners();
  }

  ({NearbyEvacuation? best, NearbyEvacuation? safer, List<NearbyEvacuation> others}) recommendFor(int people) =>
      EvacuationService.recommend(centres,
          people: people, hazard: (p) => EvacuationService.riverHazard(p.location, statuses));

  ({NearbyEvacuation? best, NearbyEvacuation? safer, List<NearbyEvacuation> others}) get recommendation =>
      recommendFor(partySize);

  List<(NearbyEvacuation, CentrePick)> get centreShortlist => EvacuationService.shortlist(centres,
      people: partySize, hazard: (p) => EvacuationService.riverHazard(p.location, statuses));

  List<NearbyEvacuation> get centresInReach => [for (final c in centres) if (c.distanceKm <= EvacuationService.farKm) c];

  /// Unchecked centres are searched by name, so a wrong pin never misleads
  Uri directionsTo(EvacuationPoint p) => p.locationChecked
      ? Uri.parse(evacuation.directionsUrl(p.location, from: userLocation))
      : Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': p.name});

  /// Every route is saved. Offline, a saved one is used if it started nearby.
  Future<RouteOutcome> routeTo(EvacuationPoint p, {bool fresh = false}) async {
    if (!p.locationChecked) return const RouteOutcome(error: RouteError.unchecked);
    // The server would refuse it anyway
    if (distanceKm(userLocation, p.location) > maxRouteKm) return const RouteOutcome(error: RouteError.tooFar);
    final provider = deps.routes;
    final saved = await savedRouteFor(p);
    if (provider == null) {
      return saved == null
          ? const RouteOutcome(error: RouteError.notSetUp)
          : RouteOutcome(plan: saved.plan, savedAt: saved.savedAt, fromSaved: true, error: RouteError.notSetUp);
    }
    final key = _routeKey(p);
    final known = _routes[key];
    if (known != null && !fresh) return RouteOutcome(plan: known.plan, savedAt: known.savedAt);
    try {
      final plan = await provider.route(userLocation, p.location);
      final kept = await routeCache.save(p.id, plan, DateTime.now());
      _routes[key] = kept;
      savedRoutes[p.id] = kept;
      return RouteOutcome(plan: plan, savedAt: kept.savedAt);
    } catch (_) {
      if (saved != null) {
        return RouteOutcome(plan: saved.plan, savedAt: saved.savedAt, fromSaved: true, error: RouteError.failed);
      }
      return const RouteOutcome(error: RouteError.failed);
    }
  }

  Future<SavedRoute?> savedRouteFor(EvacuationPoint p) async {
    final r = savedRoutes[p.id] ?? await routeCache.load(p.id);
    if (r == null) return null;
    savedRoutes[p.id] = r;
    // Staff may have moved the centre's map pin since
    return r.startsNear(userLocation) && distanceKm(r.plan.to, p.location) < 0.02 ? r : null;
  }

  /// Saves a route to the nearest centre in the background in case the internet goes down
  bool _prefetching = false;
  void _prefetchRoute() {
    final c = recommendation.best ?? nearestAvailable;
    if (c == null || deps.routes == null || _prefetching) return;
    _prefetching = true;
    unawaited(() async {
      try {
        final saved = await savedRouteFor(c.point);
        final stale = saved == null || DateTime.now().difference(saved.savedAt) > const Duration(minutes: 30);
        if (stale) await routeTo(c.point, fresh: true);
      } catch (_) {
        // Never disturbs the screens
      } finally {
        _prefetching = false;
      }
    }());
  }

  /// Only [launch] or [ask] may show a pop-up. Refresh, timer and resume never do.
  Future<void> _locate({bool launch = false, bool ask = false}) async {
    final c = locationChoice = await locationConsent.load();
    if (c.usesChosen && !ask) {
      location = LocationFix(c.chosen!, chosen: true);
      return;
    }
    if (c.automatic == false && !ask) {
      location = LocationFix(await _standIn(), issue: LocationIssue.off);
      return;
    }
    final allowed = await deps.location.allowed();
    final start = ask
        ? LocationStart.askPhone
        : launch
            ? LocationConsentService.atLaunch(c, allowed: allowed)
            : (allowed ? LocationStart.useGps : LocationStart.dontUse);
    if (start == LocationStart.explainFirst) askLocationNow = true;
    var fix = await deps.location.current(ask: start == LocationStart.askPhone);
    if (fix.issue == null) {
      if (c.automatic != true || c.blocked) await locationConsent.phoneAnswered(allowed: true, blocked: false);
    } else if (fix.issue == LocationIssue.deniedForever) {
      if (!c.blocked) await locationConsent.phoneAnswered(allowed: false, blocked: true);
    } else if (fix.issue == LocationIssue.denied && c.blocked) {
        // Android's plain check says "denied" even when blocked for good
      fix = LocationFix(fix.point, issue: LocationIssue.deniedForever);
    }
    if (fix.issue != null) fix = LocationFix(await _standIn(), issue: fix.issue);
    location = fix;
    locationChoice = await locationConsent.load();
  }

  Future<void> answerLocationQuestion({required bool allow, bool dontAskAgain = false}) async {
    askLocationNow = false;
    if (allow) {
      await refresh(askLocation: true);
    } else {
      await locationConsent.notNow(dontAskAgain: dontAskAgain);
      locationChoice = await locationConsent.load();
      notifyListeners();
    }
    unawaited(syncPush());
  }

  /// First saved area in Home's order, else the fixed default point
  Future<GeoPoint> _standIn() async {
    try {
      final ids = await followed.list();
      if (ids.isNotEmpty) {
        for (final s in await followed.repository.getStations()) {
          if (s.id == ids.first && s.location != null) return s.location!;
        }
      }
    } catch (_) {}
    return deps.location.fallback;
  }

  /// Used instead of GPS until the user switches GPS back on
  Future<void> choosePlace(GeoPoint p) async {
    await locationConsent.choosePlace(p);
    await refresh();
    unawaited(syncPush());
  }

  /// A fresh phone position for things sent to other people, never a chosen place
  Future<GeoPoint?> gpsPoint() async {
    if (usingGps) return userLocation;
    try {
      final fix = await deps.location.current(ask: false);
      return fix.isGps ? fix.point : null;
    } catch (_) {
      return null;
    }
  }

  /// Opens phone settings when location is blocked there
  Future<void> setLocationAutomatic(bool on) async {
    await locationConsent.setAutomatic(on);
    // Flip the switch now; the GPS fix and reload can take seconds
    locationChoice = await locationConsent.load();
    notifyListeners();
    await refresh(askLocation: on);
    if (on && (locationIssue == LocationIssue.deniedForever || locationIssue == LocationIssue.serviceOff)) {
      await deps.location.openSettings();
    }
    unawaited(syncPush());
  }

  Future<void> retryLocation() async {
    await locationConsent.setAutomatic(true);
    await refresh(askLocation: true);
    unawaited(syncPush());
  }

  /// On resume, reload when data is over 2 minutes old or location was off
  AppLifecycleListener? _life;
  void _watchResume() {
    _life ??= AppLifecycleListener(onResume: () {
      final last = _lastRefresh;
      if (locationIssue != null || last == null || DateTime.now().difference(last) > const Duration(minutes: 2)) {
        refresh();
      } else {
        reloadCentres();
      }
    });
  }

  @override
  void dispose() {
    _life?.dispose();
    _timer?.cancel();
    _live?.cancel();
    _liveWait?.cancel();
    _shareTimer?.cancel();
    super.dispose();
  }

  Family? family;

  /// Decrypted on this phone
  List<FamilyPin> familyPins = const [];

  String? familyError;
  Timer? _shareTimer;

  /// Sent every 5 minutes while the app is open, never in the background
  static const shareEvery = Duration(minutes: 5);

  Future<void> loadFamily() async {
    final s = deps.family;
    if (s == null) return;
    try {
      family = await s.load();
      familyError = null;
    } catch (e) {
      familyError = _familyMessage(e);
    }
    _syncSharing();
    notifyListeners();
  }

  static String _familyMessage(Object e) => switch (e) {
        ValidationException(:final message) => message,
        SupabaseException(status: null) => 'No internet. Try again.',
        SupabaseException(:final message) when message.contains('violates') => 'Please use only letters, numbers and simple marks.',
        SupabaseException(:final message) => message,
        _ => 'Something went wrong. Try again.',
      };

  /// Keeps the failure message in [familyError] and rethrows
  Future<T> familyDo<T>(Future<T> Function(FamilyService s) action) async {
    final s = deps.family ?? (throw ValidationException('Family needs the live server'));
    try {
      final r = await action(s);
      if (r is Family) family = r;
      familyError = null;
      return r;
    } catch (e) {
      familyError = _familyMessage(e);
      rethrow;
    } finally {
      _syncSharing();
      notifyListeners();
    }
  }

  Future<void> leaveFamily() async {
    await familyDo((s) => s.leave());
    family = null;
    familyPins = const [];
    _syncSharing();
    notifyListeners();
  }

  Future<void> loadFamilyPins() async {
    final f = family, s = deps.family;
    if (f == null || s == null) return;
    try {
      familyPins = await s.pins(f);
    } catch (_) {
    }
    notifyListeners();
  }

  /// Uses the phone's real position, never a chosen place or the stand-in point
  Future<FamilyRegistration> registerFamily(
      {required List<String> memberIds, int extraPeople = 0, int pets = 0, String? centreId, bool replaceOther = false}) async {
    final from = await gpsPoint();
    final r = await familyDo((s) => s.register(
        memberIds: memberIds,
        extraPeople: extraPeople,
        pets: pets,
        centreId: centreId,
        from: from,
        replaceOther: replaceOther));
    await loadFamily();
    await reloadCentres();
    return r;
  }

  Future<void> reassignFamily() async {
    final from = await gpsPoint() ?? userLocation;
    await familyDo((s) => s.reassign(from));
    await loadFamily();
    await reloadCentres();
  }

  Future<void> cancelFamilyCheckIn() async {
    await familyDo((s) => s.cancel());
    await loadFamily();
    await reloadCentres();
  }

  void _syncSharing() {
    final on = family?.me.sharing ?? false;
    if (!on) {
      _shareTimer?.cancel();
      _shareTimer = null;
      return;
    }
    if (_shareTimer != null) return;
    unawaited(sendFamilyLocation());
    _shareTimer = Timer.periodic(shareEvery, (_) => sendFamilyLocation());
  }

  Future<void> sendFamilyLocation() async {
    final f = family, s = deps.family;
    if (f == null || s == null || !f.me.sharing) return;
    if (f.me.sharingUntil != null && DateTime.now().isAfter(f.me.sharingUntil!)) {
      await loadFamily();
      return;
    }
    try {
      final fix = await deps.location.current(ask: false);
      if (fix.issue != null) return;
      await s.sendLocation(f, fix.point, DateTime.now());
    } catch (_) {
      // Next try in 5 minutes, the old pin expires on its own
    }
  }

  Future<void> _loadHeadcount() async {
    try {
      headcount = await reports.myHeadcount();
      await reloadCentres();
    } catch (_) {
    }
  }

  Future<MyHeadcount> sendHeadcount(HeadcountDraft d) async {
    headcount = await reports.submitHeadcount(d);
    await reloadCentres();
    return headcount!;
  }

  /// Staff check families in and out, the server ignores "arrived" from a phone
  Future<void> setHeadcountStatus(HeadcountStatus s) async {
    headcount = await reports.setHeadcountStatus(s);
    await reloadCentres();
  }

  Future<void> removeHeadcount() async {
    await reports.removeHeadcount();
    headcount = null;
    await reloadCentres();
  }

  Future<void> reloadCentres() async {
    try {
      await _loadCentres();
    } catch (_) {
      // Keeps the last list
    }
    if (hasListeners) notifyListeners();
  }

  /// The newest copy of [p], for pages opened before staff changed it
  EvacuationPoint centreNow(EvacuationPoint p) => centres.where((c) => c.point.id == p.id).firstOrNull?.point ?? p;

  /// This phone's family is checked in or holds places at [centreId]
  bool hasPlaceAt(String centreId) =>
      (headcount?.centreId == centreId && headcount!.isCurrent(DateTime.now())) || family?.checkIn?.centreId == centreId;

  int _centreLoad = 0;

  /// Without a server, this phone's own headcount holds places here as it would live
  Future<void> _loadCentres() async {
    final turn = ++_centreLoad;
    final list = await evacuation.nearest(userLocation, limit: 20, includeUnavailable: true);
    // A newer load has started, so this answer may be old
    if (turn != _centreLoad && centres.isNotEmpty) return;
    final h = headcount, now = DateTime.now();
    final mine = !reports.reachesStaff && h != null && h.status == HeadcountStatus.onTheWay && now.isBefore(h.expiresAt)
        ? h
        : null;
    centres = [
      for (final n in list)
        n.point.id == mine?.centreId ? NearbyEvacuation(n.point.copyWith(expected: n.point.expected + mine!.total), n.distanceKm) : n,
    ];
  }

  /// From the nearest station within 25 km
  String? placeNear(GeoPoint p) {
    Station? best;
    var bestKm = double.infinity;
    for (final s in statuses) {
      final at = s.station.location;
      if (at == null) continue;
      final d = distanceKm(p, at);
      if (d < bestKm) {
        bestKm = d;
        best = s.station;
      }
    }
    if (best == null || bestKm > 25) return null;
    final short = best.name.contains(' di ') ? best.name.split(' di ').last : best.name;
    return '$short, ${best.district}';
  }

  /// Found routes, so openrouteservice is not asked twice. Failures are not kept.
  final Map<String, SavedRoute> _routes = {};
  String _routeKey(EvacuationPoint p) =>
      '${p.id}:${p.location.lat},${p.location.lon}@${userLocation.lat.toStringAsFixed(3)},${userLocation.lon.toStringAsFixed(3)}';

  RoutePlan? knownRoute(EvacuationPoint p) => _routes[_routeKey(p)]?.plan;

  Future<void> _saveVoice() =>
      deps.voiceStore.save({'readAloud': '$readAloud', 'slow': '$slowSpeech'});

  Future<void> setReadAloud(bool on) async {
    readAloud = on;
    if (!on) await stopSpeaking();
    await _saveVoice();
    notifyListeners();
  }

  Future<void> setSlowSpeech(bool on) async {
    slowSpeech = on;
    await _saveVoice();
    notifyListeners();
  }

  /// Pressing again for the same [id] stops it
  Future<SpeakResult> speak(String id, String text) async {
    if (speakingId == id) {
      await stopSpeaking();
      return SpeakResult.stopped;
    }
    if (speakingId != null) await deps.speaker.stop();
    speakingId = id;
    notifyListeners();
    final r = await deps.speaker.speak(text, language, slow: slowSpeech);
    if (speakingId == id) {
      speakingId = null;
      notifyListeners();
    }
    return r;
  }

  Future<void> stopSpeaking() async {
    await deps.speaker.stop();
    speakingId = null;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppController> {
  const AppScope({super.key, required AppController controller, required super.child})
      : super(notifier: controller);

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Read without rebuilding, for button handlers
  static AppController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Chinese comes from [zh], else the zhText table, else English.
extension Tr on BuildContext {
  String tr(String en, String ms, [String? zh]) => switch (AppScope.of(this).language) {
        AppLanguage.en => en,
        AppLanguage.ms => ms,
        AppLanguage.zh => zh ?? zhText[en] ?? en,
      };

  String levelName(RiskLevel? l) {
    if (l == null) return tr('Unknown', 'Tidak diketahui');
    return switch (AppScope.of(this).language) {
      AppLanguage.en => l.labelEn,
      AppLanguage.ms => l.labelBm,
      AppLanguage.zh => const {
          RiskLevel.normal: '正常',
          RiskLevel.alert: '警戒',
          RiskLevel.warning: '警告',
          RiskLevel.danger: '危险',
        }[l]!,
    };
  }
}
