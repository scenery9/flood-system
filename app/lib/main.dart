import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'app/app_controller.dart';
import 'app/platform.dart';
import 'app/sample_data.dart';
import 'screens/app_shell.dart';
import 'screens/family/join_family_screen.dart';
import 'screens/home/warning_card_screen.dart';
import 'security/phone_lock.dart';
import 'security/phone_settings_store.dart';
import 'security/staff_passkeys.dart';
import 'theme/app_theme.dart';

/// Shows alerts that arrive while the app is open.
final messengerKey = GlobalKey<ScaffoldMessengerState>();

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Without Supabase settings the app uses sample data only
  final live = supabaseConfig.isSet;
  final api = live
      ? SupabaseApi(
          config: supabaseConfig,
          send: deviceHttp,
          auth: SupabaseAuth(config: supabaseConfig, send: deviceHttp, store: SecureSettingsStore('supabase_session')))
      : null;

  late final AppController controller;
  // Needs android/app/google-services.json, else push stays off
  final pushTokens = live
      // With the app open, the alert only shows on the Alerts page, so reload it
      ? await FirebasePushTokens.start(onMessage: (title, body) => controller.refresh())
      : null;

  controller = AppController(AppDeps(
    repository: api == null ? SampleStationRepository() : LiveStationRepository(api),
    // Live and sample ids differ, so each keeps its own saved areas
    followedStore: live
        ? PhoneFollowedStore('followed_areas_live', defaults: LiveDefaults.followed)
        : PhoneFollowedStore('followed_areas', defaults: SampleData.defaultFollowed),
    // A store's save replaces everything in it, so each has its own key
    settingsStore: PhoneSettingsStore('app_settings'),
    profileStore: SecureSettingsStore('household_profile'),
    progressStore: PhoneSettingsStore('checklist_progress'),
    contactStore: SecureSettingsStore('emergency_contact'),
    // Last list is kept on the phone for offline use
    centres: api == null ? SampleData.centres() : LiveCentreTable(api, store: PhoneSettingsStore('centres_live')),
    // Live forecast only when its Ed25519 signature checks out, else a labelled practice forecast
    forecastSource: !live
        ? SampleForecastSource()
        : FallbackForecastSource(
            RecentForecastSource(SignedForecastSource(
              RemoteForecastSource(Uri.parse('${supabaseConfig.url}/storage/v1/object/public/forecasts/forecast.json'), deviceHttp),
              RemoteForecastSource(Uri.parse('${supabaseConfig.url}/storage/v1/object/public/forecasts/forecast.json.sig'), deviceHttp),
            )),
            PracticeForecastSource(() => controller.statuses)),
    rainOutlook: api == null ? null : LiveRainOutlookSource(api),
    rainHistory: api == null ? null : LiveRainHistorySource(api),
    readingHistory: api == null ? null : LiveReadingHistory(api),
    floodEvents: api == null ? SampleFloodEventSource() : LiveFloodEventSource(api),
    newsReports: api == null ? null : LiveNewsReportSource(api),
    // Created once per start, so an unlock lasts until the app closes
    lock: HouseholdLockService(PhoneSettingsStore('household_lock')),
    phone: DevicePhoneLockChecker(),
    opener: DeviceUrlOpener(),
    location: DeviceLocationProvider(fallback: live ? LiveDefaults.userLocation : SampleData.userLocation),
    speaker: DeviceSpeaker(),
    voiceStore: PhoneSettingsStore('read_aloud'),
    // The openrouteservice key is never in the app
    routes: api == null ? null : EdgeRouteProvider(api),
    push: api == null ? null : PushAlertService(api),
    pushTokens: pushTokens,
    heights: HeightAlertStore(PhoneSettingsStore(live ? 'height_alerts_live' : 'height_alerts')),
    liveData: live,
    flagsStore: PhoneSettingsStore('app_flags'),
    cardStore: PhoneSettingsStore('warning_cards'),
    routeStore: PhoneSettingsStore(live ? 'saved_routes_live' : 'saved_routes'),
    reports: api == null ? null : SupabaseReportsBackend(api),
    reportsStore: PhoneSettingsStore('reports_on_phone'),
    family: api == null
        ? null
        : FamilyService(
            rpc: api.rpc,
            readLocations: () => api.select('family_locations',
                {'select': 'member_id,ciphertext,iv,key_version,updated_at'}, asUser: true),
            keyStore: SecureSettingsStore('family_key'),
            web: inviteWebPage),
    inviteTapToJoin: inviteSiteLive,
    contacts: kIsWeb ? null : DeviceContactPicker(),
    // JPS logs every 15 minutes
    refreshEvery: const Duration(minutes: 15),
    centreChanges: live ? centreChanges(supabaseConfig) : null,
    staff: live ? LiveStaff(supabaseConfig, deviceHttp) : null,
    // The phone only offers passkeys once the website confirms this app
    passkeys: live && inviteSiteLive && !kIsWeb ? DeviceStaffPasskeys() : null,
    deleteAccount: api == null
        ? null
        : () async {
            await api.rpc('delete_my_data', {});
            await api.auth!.forget();
          },
    floodHistory: () => rootBundle.loadString('assets/flood_history.json'),
  ));
  runApp(FloodApp(controller: controller));
}

class FloodApp extends StatefulWidget {
  const FloodApp({super.key, required this.controller});
  final AppController controller;

  @override
  State<FloodApp> createState() => _FloodAppState();
}

class _FloodAppState extends State<FloodApp> {
  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    widget.controller.init();
    // Tapped invite and warning links, at launch and while open
    _links = AppLinks().uriLinkStream.listen(_openLink, onError: (_) {});
  }

  void _openLink(Uri uri) {
    if (WarningCard.inLink(uri) case final card?) {
      navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => WarningCardScreen(card: card)));
      return;
    }
    final family = widget.controller.deps.family;
    if (family == null) return;
    try {
      family.readInvite('$uri');
    } on ValidationException {
      return;
    }
    navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => JoinFamilyScreen(link: '$uri')));
  }

  @override
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  static double _scale(TextSize s) => switch (s) {
        TextSize.small => 0.95,
        TextSize.medium => 1.0,
        TextSize.large => 1.3,
      };

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: widget.controller,
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final s = widget.controller.settings;
          return MaterialApp(
            title: 'FloodReady',
            scaffoldMessengerKey: messengerKey,
            navigatorKey: navigatorKey,
            debugShowCheckedModeBanner: false,
            theme: buildTheme(highContrast: s.highContrast, large: s.textSize == TextSize.large),
            builder: (context, child) {
              final mq = MediaQuery.of(context);
              // Phone text size multiplied by the app setting
              final phone = mq.textScaler.scale(1);
              return MediaQuery(
                data: mq.copyWith(textScaler: TextScaler.linear((phone * _scale(s.textSize)).clamp(0.9, 2.0))),
                child: child!,
              );
            },
            home: const AppShell(),
          );
        },
      ),
    );
  }
}
