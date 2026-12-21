import '../errors.dart';
import 'settings_service.dart';

enum PhoneLock {
  ready,

  notSetUp,

  /// e.g. the web preview
  unsupported,
}

enum LockStep {
  open,

  askPermission,

  checkIdentity,

  /// The lock is on but the phone has no screen lock
  setUpPhoneLock,
}

enum _Choice { notAsked, on, declined, off }

/// Fingerprint or PIN lock on household details. One check unlocks until the app closes. Needs its own [SettingsStore].
class HouseholdLockService {
  HouseholdLockService(this.store);
  final SettingsStore store;

  static const _choiceKey = 'householdLock';
  static const _dontAskKey = 'householdLockDontAsk';

  bool _unlockedThisSession = false;

  bool get unlockedThisSession => _unlockedThisSession;

  Future<_Choice> _choice() async {
    final saved = (await store.load())[_choiceKey];
    for (final c in _Choice.values) {
      if (c.name == saved) return c;
    }
    return _Choice.notAsked;
  }

  Future<bool> _dontAsk() async => (await store.load())[_dontAskKey] == 'true';

  Future<void> _save(_Choice choice, {bool dontAsk = false}) =>
      store.save({_choiceKey: choice.name, if (dontAsk) _dontAskKey: 'true'});

  Future<LockStep> nextStep(PhoneLock phone) async {
    if (_unlockedThisSession) return LockStep.open;
    final choice = await _choice();
    final dontAsk = await _dontAsk();
    final canAsk = phone != PhoneLock.unsupported;
    return switch (choice) {
      _Choice.off => LockStep.open,
      _Choice.notAsked => canAsk ? LockStep.askPermission : LockStep.open,
      _Choice.declined => (canAsk && !dontAsk) ? LockStep.askPermission : LockStep.open,
      _Choice.on => switch (phone) {
          PhoneLock.ready => LockStep.checkIdentity,
          PhoneLock.notSetUp => LockStep.setUpPhoneLock,
          PhoneLock.unsupported => LockStep.open,
        },
    };
  }

  Future<void> answerPermission({required bool turnOn, bool dontAskAgain = false}) async {
    if (turnOn) {
      _unlockedThisSession = false;
      await _save(_Choice.on);
    } else {
      await _save(_Choice.declined, dontAsk: dontAskAgain);
    }
  }

  void identityChecked({required bool success}) {
    if (success) _unlockedThisSession = true;
  }

  /// Opens the details this time only
  void skipPhoneLockSetup() => _unlockedThisSession = true;

  Future<bool> isOn() async => await _choice() == _Choice.on;

  Future<void> turnOn() async {
    _unlockedThisSession = false;
    await _save(_Choice.on);
  }

  /// [identityConfirmed] must be true when the phone can check
  Future<void> turnOff({required PhoneLock phone, required bool identityConfirmed}) async {
    if (await _choice() == _Choice.on && phone == PhoneLock.ready && !identityConfirmed) {
      throw ValidationException('Confirm with your fingerprint or PIN to turn the lock off');
    }
    await _save(_Choice.off);
  }
}
