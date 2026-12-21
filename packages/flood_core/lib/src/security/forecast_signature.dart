import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../services/forecast_service.dart' show ForecastSource;

/// Trusted Ed25519 public keys by key id. To rotate, add the new key, release, then switch the GitHub secret.
const Map<String, String> trustedForecastKeys = {
  'fr-2026-1': 'YteH9yPdcTWIfFI8QUDS235a8/l2FM+pdnX74EulP/Q=',
};

/// Prefix so the key cannot sign anything else. Same bytes as ml/flood_ml/sign.py.
const forecastSignaturePrefix = 'FloodReady forecast.json v1\n';

class ForecastSignatureException implements Exception {
  ForecastSignatureException(this.message);
  final String message;
  @override
  String toString() => 'ForecastSignatureException: $message';
}

/// Throws [ForecastSignatureException] unless the signature is valid and from a trusted key.
Future<void> verifyForecastSignature(String body, String signatureFile,
    {Map<String, String> trustedKeys = trustedForecastKeys}) async {
  final Object? j;
  try {
    j = jsonDecode(signatureFile);
  } on FormatException {
    throw ForecastSignatureException('Signature file is not JSON');
  }
  if (j is! Map) throw ForecastSignatureException('Signature file is not a JSON object');
  if (j['alg'] != 'Ed25519') throw ForecastSignatureException('Unsupported algorithm: ${j['alg']}');
  final keyId = j['key_id'];
  final key = keyId is String ? trustedKeys[keyId] : null;
  if (key == null) throw ForecastSignatureException('Untrusted key id: $keyId');
  final sig = _base64(j['signature'], 64, 'signature');
  final publicKey = _base64(key, 32, 'public key $keyId');

  final message = utf8.encode(forecastSignaturePrefix + body);
  final ok = await Ed25519().verify(
    message,
    signature: Signature(sig, publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519)),
  );
  if (!ok) throw ForecastSignatureException('Signature does not match forecast.json');
}

List<int> _base64(Object? v, int length, String what) {
  if (v is! String) throw ForecastSignatureException('Missing $what');
  final List<int> bytes;
  try {
    bytes = base64.decode(v);
  } on FormatException {
    throw ForecastSignatureException('Bad base64 in $what');
  }
  if (bytes.length != length) throw ForecastSignatureException('Wrong length for $what');
  return bytes;
}

/// Throws on a bad signature, so [FallbackForecastSource] shows the practice forecast instead.
class SignedForecastSource implements ForecastSource {
  SignedForecastSource(this.body, this.signature, {this.trustedKeys = trustedForecastKeys});
  final ForecastSource body;
  final ForecastSource signature;
  final Map<String, String> trustedKeys;

  @override
  Future<String> fetch() async {
    final results = await Future.wait([body.fetch(), signature.fetch()]);
    await verifyForecastSignature(results[0], results[1], trustedKeys: trustedKeys);
    return results[0];
  }
}
