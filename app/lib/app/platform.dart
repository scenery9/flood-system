import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:realtime_client/realtime_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens calls, SMS and map links in other apps. Tests use a fake.
abstract class UrlOpener {
  Future<bool> open(Uri uri);
}

class DeviceUrlOpener implements UrlOpener {
  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}

Uri phoneUri(String number) => Uri(scheme: 'tel', path: number);

/// Built by hand because some SMS apps show "+" for form-encoded spaces.
Uri smsUri(String number, String body) => Uri.parse('sms:$number?body=${Uri.encodeComponent(body)}');

Uri smsShareUri(String body) => Uri.parse('sms:?body=${Uri.encodeComponent(body)}');

Uri whatsAppUri(String body) => Uri.parse('https://wa.me/?text=${Uri.encodeComponent(body)}');

abstract class ContactPicker {
  /// Null when cancelled or no number could be read
  Future<String?> pickPhone();
}

/// Needs no contacts permission, because the phone hands over only the tapped number.
class DeviceContactPicker implements ContactPicker {
  final FlutterNativeContactPicker _picker = FlutterNativeContactPicker();

  @override
  Future<String?> pickPhone() async {
    try {
      final c = await _picker.selectPhoneNumber();
      final n = c?.selectedPhoneNumber ?? ((c?.phoneNumbers?.isNotEmpty ?? false) ? c!.phoneNumbers!.first : null);
      final v = n?.trim();
      return (v == null || v.isEmpty) ? null : v;
    } catch (_) {
      return null;
    }
  }
}

/// Returns [defaults] before the first save, so new users see some areas.
class PhoneFollowedStore implements FollowedStore {
  PhoneFollowedStore(this.key, {this.defaults = const [], SharedPreferencesAsync? prefs})
      : _prefs = prefs ?? SharedPreferencesAsync();
  final String key;
  final List<String> defaults;
  final SharedPreferencesAsync _prefs;

  @override
  Future<List<String>> load() async => await _prefs.getStringList(key) ?? [...defaults];

  @override
  Future<void> save(List<String> stationIds) => _prefs.setStringList(key, stationIds);
}

enum SpeakResult { spoken, stopped, noVoice, failed }

abstract class Speaker {
  Future<SpeakResult> speak(String text, AppLanguage language, {bool slow = false});
  Future<void> stop();
}

class DeviceSpeaker implements Speaker {
  final FlutterTts _tts = FlutterTts();
  bool _stopped = false;

  static String _code(AppLanguage l) => switch (l) {
        AppLanguage.en => 'en-GB',
        AppLanguage.ms => 'ms-MY',
        AppLanguage.zh => 'zh-CN',
      };

  @override
  Future<SpeakResult> speak(String text, AppLanguage language, {bool slow = false}) async {
    try {
      final code = _code(language);
      if (await _tts.isLanguageAvailable(code) != true) return SpeakResult.noVoice;
      await _tts.awaitSpeakCompletion(true);
      await _tts.setLanguage(code);
      // Android 0.5 is normal speed
      await _tts.setSpeechRate(slow ? 0.35 : 0.5);
      _stopped = false;
      await _tts.speak(text);
      return _stopped ? SpeakResult.stopped : SpeakResult.spoken;
    } catch (_) {
      return SpeakResult.failed;
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}

/// [off] means the user switched location off in More.
enum LocationIssue { serviceOff, denied, deniedForever, failed, off }

class LocationFix {
  const LocationFix(this.point, {this.issue, this.chosen = false});
  final GeoPoint point;

  /// Null when [point] is the real position or a place the user chose
  final LocationIssue? issue;

  /// Picked on the map, so GPS is not used
  final bool chosen;
  bool get isSample => issue != null;
  bool get isGps => issue == null && !chosen;
}

abstract class LocationProvider {
  GeoPoint get fallback;

  /// Never shows a pop-up
  Future<bool> allowed();

  /// Shows the permission pop-up only when [ask] is true
  Future<LocationFix> current({bool ask = false});

  Future<void> openSettings();
}

class DeviceLocationProvider implements LocationProvider {
  DeviceLocationProvider({
    required this.fallback,
    Future<LocationPermission> Function()? checkPermission,
    Future<LocationPermission> Function()? requestPermission,
    Future<bool> Function()? serviceEnabled,
  })  : _check = checkPermission ?? Geolocator.checkPermission,
        _request = requestPermission ?? Geolocator.requestPermission,
        _serviceOn = serviceEnabled ?? Geolocator.isLocationServiceEnabled;
  @override
  final GeoPoint fallback;
  final Future<LocationPermission> Function() _check;
  final Future<LocationPermission> Function() _request;
  final Future<bool> Function() _serviceOn;

  /// Android still says "denied" when blocked, so remember it here
  bool _blocked = false;

  @override
  Future<bool> allowed() async {
    try {
      final p = await _check();
      return p == LocationPermission.whileInUse || p == LocationPermission.always;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<LocationFix> current({bool ask = false}) async {
    try {
      // Check the permission first, because the pop-up shows even with Location switched off
      var p = await _check();
      if (p == LocationPermission.denied && _blocked) p = LocationPermission.deniedForever;
      if (p == LocationPermission.denied && ask) p = await _request();
      _blocked = p == LocationPermission.deniedForever;
      if (p == LocationPermission.denied) return LocationFix(fallback, issue: LocationIssue.denied);
      if (p == LocationPermission.deniedForever) return LocationFix(fallback, issue: LocationIssue.deniedForever);
      if (!await _serviceOn()) {
        return LocationFix(fallback, issue: LocationIssue.serviceOff);
      }
      // With "Approximate" chosen in Android's pop-up this returns a rough point, which is enough here
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      ).catchError((Object _) async => await Geolocator.getLastKnownPosition() ?? (throw StateError('no fix')));
      return LocationFix(GeoPoint(pos.latitude, pos.longitude));
    } catch (_) {
      return LocationFix(fallback, issue: LocationIssue.failed);
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {}
  }
}

/// Pass with --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_PUBLISHABLE_KEY=... (publishable key only).
const supabaseConfig = SupabaseConfig(
  url: String.fromEnvironment('SUPABASE_URL'),
  publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
);

/// Invite page on GitHub Pages. Change with --dart-define=INVITE_WEB=... and the manifest host too.
final inviteWebPage = Uri.parse(const String.fromEnvironment('INVITE_WEB', defaultValue: 'https://scenery9.github.io/join/'));

/// Set INVITE_SITE_LIVE=true once web_invite/ is online (docs/family-invite-link.md).
const inviteSiteLive = bool.fromEnvironment('INVITE_SITE_LIVE');

final http.Client _client = http.Client();

Future<HttpReply> deviceHttp(String method, Uri uri, {Map<String, String> headers = const {}, String? body}) async {
  final req = http.Request(method, uri)..headers.addAll(headers);
  if (body != null) req.body = body;
  final res = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 20)));
    // Station names can contain any character, so always read UTF-8
  return HttpReply(res.statusCode, utf8.decode(res.bodyBytes, allowMalformed: true));
}

/// Says "centres changed" with no details, from supabase/live_updates.sql. Also fires on every (re)connect, for changes missed while offline.
Stream<void> centreChanges(SupabaseConfig config) {
  final out = StreamController<void>.broadcast();
  RealtimeClient('${config.uri('/realtime/v1')}'.replaceFirst('http', 'ws'), params: {'apikey': config.publishableKey})
      .channel('centre-changes')
      .onPostgresChanges(
          event: PostgresChangeEvent.insert, schema: 'public', table: 'centre_changes', callback: (_) => out.add(null))
      .subscribe((status, _) {
    if (status == RealtimeSubscribeStatus.subscribed) out.add(null);
  });
  return out.stream;
}

class LiveDefaults {
  /// Taman Sri Muda, Puchong Drop and USJ 1
  static const followed = ['BKLG0002L', 'BPTL0004L', 'BPTL0061L'];

  /// Taman Sri Muda, used when location is off or refused
  static final GeoPoint userLocation = GeoPoint(3.0185, 101.5310);
}

enum PushPermission { granted, denied, notAsked }

abstract class PushTokens {
  String get platform;
  Future<PushPermission> permission();

  Future<PushPermission> ask();

  /// Null without internet or Play services
  Future<String?> token();
}

class FirebasePushTokens implements PushTokens {
  FirebasePushTokens._();

  /// Null when built without google-services.json. [onMessage] gets alerts while the app is open.
  static Future<FirebasePushTokens?> start({void Function(String title, String body)? onMessage}) async {
    try {
      await Firebase.initializeApp().timeout(const Duration(seconds: 10));
      if (onMessage != null) {
        FirebaseMessaging.onMessage.listen((m) {
          final n = m.notification;
          if (n != null) onMessage(n.title ?? '', n.body ?? '');
        });
      }
      return FirebasePushTokens._();
    } catch (_) {
      return null;
    }
  }

  @override
  String get platform => defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  static PushPermission _map(AuthorizationStatus s) {
    if (s == AuthorizationStatus.authorized || s == AuthorizationStatus.provisional) return PushPermission.granted;
    if (s == AuthorizationStatus.notDetermined) return PushPermission.notAsked;
    return PushPermission.denied;
  }

  @override
  Future<PushPermission> permission() async {
    try {
      return _map((await FirebaseMessaging.instance.getNotificationSettings()).authorizationStatus);
    } catch (_) {
      return PushPermission.denied;
    }
  }

  @override
  Future<PushPermission> ask() async {
    try {
      return _map((await FirebaseMessaging.instance.requestPermission()).authorizationStatus);
    } catch (_) {
      return PushPermission.denied;
    }
  }

  /// Firebase Installation ID. Listens before registering, so the id cannot be missed.
  @override
  Future<String?> token() async {
    try {
      final fid = FirebaseMessaging.instance.onRegistered.first.timeout(const Duration(seconds: 20));
      await FirebaseMessaging.instance.register();
      return await fid;
    } catch (_) {
      return null;
    }
  }
}
