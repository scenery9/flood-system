import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart';

/// The person closed the phone's fingerprint prompt
class PasskeyCancelled implements Exception {}

/// Tests use a fake, so they never need a real phone.
abstract class StaffPasskeys {
  Future<bool> available();

  /// Both take the server's options and return the answer to send back
  Future<Map<String, dynamic>> create(Map<String, dynamic> options);
  Future<Map<String, dynamic>> use(Map<String, dynamic> options);
}

class DeviceStaffPasskeys implements StaffPasskeys {
  final _phone = PasskeyAuthenticator();

  @override
  Future<bool> available() async {
    try {
      return (await _phone.getAvailability().android()).hasPasskeySupport;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Map<String, dynamic>> create(Map<String, dynamic> options) =>
      _ask(() async => (await _phone.register(RegisterRequestType.fromJson(options))).toJson());

  @override
  Future<Map<String, dynamic>> use(Map<String, dynamic> options) => _ask(() async => (await _phone.authenticate(
          AuthenticateRequestType.fromJson(options, preferImmediatelyAvailableCredentials: false)))
      .toJson());

  Future<Map<String, dynamic>> _ask(Future<Map<String, dynamic>> Function() prompt) async {
    try {
      return await prompt();
    } on PasskeyAuthCancelledException {
      throw PasskeyCancelled();
    }
  }
}
