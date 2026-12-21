import 'package:flood_core/flood_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:local_auth/local_auth.dart';

/// Tests use a fake, so they never need a real phone.
abstract class PhoneLockChecker {
  Future<PhoneLock> status();

  /// True only if the user passed it
  Future<bool> confirm(String reason);
}

class DevicePhoneLockChecker implements PhoneLockChecker {
  DevicePhoneLockChecker([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;

  @override
  Future<PhoneLock> status() async {
    if (kIsWeb) return PhoneLock.unsupported;
    try {
      return await _auth.isDeviceSupported() ? PhoneLock.ready : PhoneLock.notSetUp;
    } catch (_) {
      // No plugin for this platform, or the phone refused
      return PhoneLock.unsupported;
    }
  }

  @override
  Future<bool> confirm(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        // Also offers PIN or pattern, not only fingerprint
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      // Cancelled, too many tries or no screen lock, so stay locked
      return false;
    }
  }
}
