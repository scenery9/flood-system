import 'dart:convert';

import 'package:flood_core/flood_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Use a different [key] for each store so they never overwrite each other.
class PhoneSettingsStore implements SettingsStore {
  PhoneSettingsStore(this.key, [SharedPreferencesAsync? prefs])
      : _prefs = prefs ?? SharedPreferencesAsync();
  final String key;
  final SharedPreferencesAsync _prefs;

  @override
  Future<Map<String, String>> load() async {
    final saved = await _prefs.getString(key);
    if (saved == null) return {};
    try {
      final decoded = jsonDecode(saved);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.value is String) '${e.key}': e.value as String,
      };
    } on FormatException {
      return {}; // damaged save, so start from defaults
    }
  }

  @override
  Future<void> save(Map<String, String> values) => _prefs.setString(key, jsonEncode(values));
}

/// Encrypted with a key in the phone's own key store. Moves the older plain copy over once.
class SecureSettingsStore implements SettingsStore {
  SecureSettingsStore(this.key, {this.secure = const FlutterSecureStorage(), SettingsStore? plain}) : _plain = plain ?? PhoneSettingsStore(key);
  final String key;
  final FlutterSecureStorage secure;
  final SettingsStore _plain;

  @override
  Future<Map<String, String>> load() async {
    // Only holds data when it was not moved yet or the encrypted store failed, so it is always the newest
    final old = await _plain.load();
    if (old.isNotEmpty) {
      await save(old);
      return old;
    }
    for (var tries = 0; tries < 2; tries++) {
      try {
        return _read(await secure.read(key: key));
      } catch (_) {
        // A broken key store must never stop the app from opening
      }
    }
    return {};
  }

  @override
  Future<void> save(Map<String, String> values) async {
    try {
      final text = jsonEncode(values);
      await secure.write(key: key, value: text);
      if (await secure.read(key: key) != text) throw StateError('not saved');
    } catch (_) {
      return _plain.save(values);
    }
    await _plain.save({});
  }

  static Map<String, String> _read(String? text) =>
      text == null ? {} : (jsonDecode(text) as Map).map((k, v) => MapEntry('$k', '$v'));
}
