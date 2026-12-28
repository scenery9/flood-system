import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../models/risk_level.dart';
import 'forecast_signature.dart' show trustedForecastKeys;

/// Not the forecast.json prefix, so one signature can never pass as the other. Same bytes as ml/flood_ml/sign.py.
const warningCardPrefix = 'FloodReady warning card v1\n';

enum WarningCardProblem { notReal, tooOld, wrongTime }

class WarningCardException implements Exception {
  WarningCardException(this.problem, {this.measuredAt});
  final WarningCardProblem problem;
  final DateTime? measuredAt;
  @override
  String toString() => 'WarningCardException: ${problem.name}';
}

/// One station's signed warning, small enough for a QR code. Any phone can check it without internet.
class WarningCard {
  const WarningCard._(this.text, this.stationId, this.stationName, this.measuredAt, this.levelM, this.level, this.nextLevelM, this.next);

  /// The signed text itself, to pass on
  final String text;
  final String stationId;
  final String stationName;
  final DateTime measuredAt;
  final double levelM;
  final RiskLevel level;

  /// Forecast for 3 hours after [measuredAt]
  final double nextLevelM;
  final RiskLevel next;

  static const maxAge = Duration(hours: 3);

  RiskLevel get worst => next.index > level.index ? next : level;

  /// After # the browser keeps it on the phone, as with family invites
  Uri toUri(Uri web) => web.replace(path: '/warning/', fragment: 'c=$text');

  /// The card in a warning link, or null for any other link
  static String? inLink(Uri uri) {
    final ours = uri.scheme == 'floodready' ? uri.host == 'warning' : uri.path.startsWith('/warning');
    if (!ours || !uri.fragment.startsWith('c=')) return null;
    return uri.fragment.substring(2);
  }

  /// Throws [WarningCardException] unless it is signed by a trusted key and at most 3 hours old
  static Future<WarningCard> open(String text, {required DateTime now, Map<String, String> trustedKeys = trustedForecastKeys}) async {
    final WarningCard card;
    try {
      final parts = text.split('.');
      final body = _bytes(parts[0]);
      final m = jsonDecode(utf8.decode(body)) as Map;
      final key = trustedKeys[m['k']]!;
      final ok = parts.length == 2 &&
          await Ed25519().verify([...utf8.encode(warningCardPrefix), ...body],
              signature: Signature(_bytes(parts[1]),
                  publicKey: SimplePublicKey(base64.decode(key), type: KeyPairType.ed25519)));
      if (!ok) throw const FormatException('bad signature');
      card = WarningCard._(
          text, m['s'] as String, m['n'] as String,
          DateTime.fromMillisecondsSinceEpoch((m['t'] as int) * 1000, isUtc: true),
          (m['m'] as num).toDouble(), RiskLevel.values[m['r'] as int],
          (m['p'] as num).toDouble(), RiskLevel.values[m['f'] as int]);
    } catch (_) {
      // Anything unreadable is treated as fake
      throw WarningCardException(WarningCardProblem.notReal);
    }
    final age = now.difference(card.measuredAt);
    if (age > maxAge) throw WarningCardException(WarningCardProblem.tooOld, measuredAt: card.measuredAt);
    if (age < const Duration(minutes: -10)) throw WarningCardException(WarningCardProblem.wrongTime);
    return card;
  }

  static List<int> _bytes(String s) => base64Url.decode(base64Url.normalize(s));
}
