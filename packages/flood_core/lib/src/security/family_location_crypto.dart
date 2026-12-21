import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';
import 'aes_gcm.dart';

/// AES-256 key made on the creating phone and shared only in the invite link's #fragment.
class FamilyKey {
  FamilyKey(List<int> bytes, this.version) : bytes = Uint8List.fromList(bytes) {
    if (bytes.length != AesGcmHelper.keyLength) throw ValidationException('Family key must be 32 bytes');
    if (version < 1) throw ValidationException('Key version must be 1 or more');
  }
  final Uint8List bytes;
  final int version;

  static Future<FamilyKey> generate({int version = 1}) async => FamilyKey(await AesGcmHelper.newKey(), version);

  String toBase64Url() => base64Url.encode(bytes).replaceAll('=', '');

  static FamilyKey fromBase64Url(String text, int version) {
    try {
      return FamilyKey(base64Url.decode(base64Url.normalize(text)), version);
    } on FormatException {
      throw ValidationException('The invite key is damaged');
    }
  }
}

/// The key is always after `#`, which is never sent to a server. The web form puts the code there too.
class FamilyInvite {
  FamilyInvite(this.code, this.key);
  final String code;
  final FamilyKey key;

  static final _code = RegExp(r'^[A-Za-z0-9_-]{8,32}$');

  Uri toUri({Uri? web}) => web == null
      ? Uri(
          scheme: 'floodready',
          host: 'family',
          path: '/join',
          queryParameters: {'code': code, 'v': '${key.version}'},
          fragment: 'key=${key.toBase64Url()}',
        )
      : Uri(
          scheme: web.scheme,
          host: web.host,
          port: web.hasPort ? web.port : null,
          path: _norm(web.path),
          fragment: 'code=$code&v=${key.version}&key=${key.toBase64Url()}',
        );

  static String _norm(String path) => path.endsWith('/') ? path : '$path/';

  /// Web links only from [web]. Throws if a part is missing or the key is in the query.
  static FamilyInvite parse(Uri uri, {Uri? web}) {
    if (uri.queryParameters.containsKey('key')) {
      throw ValidationException('Unsafe invite: the key must not be in the link query');
    }
    final Map<String, String> params;
    if (uri.scheme == 'floodready' && uri.host == 'family' && uri.path == '/join') {
      params = {...uri.queryParameters, ...Uri.splitQueryString(uri.fragment)};
    } else if (web != null && uri.scheme == 'https' && uri.host == web.host && _norm(uri.path) == _norm(web.path)) {
      params = Uri.splitQueryString(uri.fragment);
    } else {
      throw ValidationException('Not a FloodReady family invite');
    }
    final code = params['code'] ?? '';
    if (!_code.hasMatch(code)) throw ValidationException('The invite code is missing or damaged');
    final version = int.tryParse(params['v'] ?? '');
    if (version == null || version < 1) throw ValidationException('The invite version is missing');
    final key = params['key'];
    if (key == null || key.isEmpty) throw ValidationException('The invite key is missing');
    return FamilyInvite(code, FamilyKey.fromBase64Url(key, version));
  }
}

class SharedLocation {
  SharedLocation({required this.lat, required this.lon, required this.at, this.batteryPct}) {
    if (!(lat >= -90 && lat <= 90) || !(lon >= -180 && lon <= 180)) {
      throw ValidationException('Location out of range');
    }
    if (batteryPct != null && (batteryPct! < 0 || batteryPct! > 100)) {
      throw ValidationException('Battery must be 0 to 100');
    }
  }
  final double lat;
  final double lon;
  final int? batteryPct;
  final DateTime at;

  Map<String, Object?> toJson() =>
      {'lat': lat, 'lon': lon, 'battery_pct': batteryPct, 'at': at.toUtc().toIso8601String()};

  static SharedLocation fromJson(Map<String, Object?> j) {
    final lat = j['lat'], lon = j['lon'], bat = j['battery_pct'], at = j['at'];
    if (lat is! num || lon is! num || at is! String || (bat != null && bat is! int)) {
      throw ValidationException('Bad location data');
    }
    final when = DateTime.tryParse(at);
    if (when == null) throw ValidationException('Bad location time');
    return SharedLocation(lat: lat.toDouble(), lon: lon.toDouble(), at: when, batteryPct: bat as int?);
  }
}

class EncryptedLocation {
  const EncryptedLocation({required this.ciphertext, required this.iv, required this.keyVersion});
  final String ciphertext;
  final String iv;
  final int keyVersion;
}

/// AES-256-GCM. Associated data binds each row to its group, member and key version, so a copied row fails to decrypt.
class FamilyLocationCrypto {
  FamilyLocationCrypto._();

  static List<int> _aad(String groupId, String memberId, int keyVersion) =>
      utf8.encode('FloodReady family location v1|$groupId|$memberId|$keyVersion');

  static Future<EncryptedLocation> encrypt(SharedLocation fix, FamilyKey key,
      {required String groupId, required String memberId}) async {
    final sealed = await AesGcmHelper.encrypt(utf8.encode(jsonEncode(fix.toJson())), key.bytes,
        aad: _aad(groupId, memberId, key.version));
    return EncryptedLocation(
        ciphertext: sealed.ciphertextBase64, iv: sealed.ivBase64, keyVersion: key.version);
  }

  static Future<SharedLocation> decrypt(EncryptedLocation e, FamilyKey key,
      {required String groupId, required String memberId}) async {
    if (e.keyVersion != key.version) throw DecryptionException();
    final plain = await AesGcmHelper.decrypt(Sealed.fromBase64(e.iv, e.ciphertext), key.bytes,
        aad: _aad(groupId, memberId, e.keyVersion));
    try {
      return SharedLocation.fromJson((jsonDecode(utf8.decode(plain)) as Map).cast<String, Object?>());
    } on Object {
      throw DecryptionException();
    }
  }
}
