import 'dart:convert';

import '../services/settings_service.dart';

class HttpReply {
  const HttpReply(this.status, this.body);
  final int status;
  final String body;
  bool get ok => status >= 200 && status < 300;
}

typedef HttpSend = Future<HttpReply> Function(String method, Uri uri,
    {Map<String, String> headers, String? body});

/// Shows the phone's passkey prompt for the server's options and returns the signed answer.
typedef PasskeyPrompt = Future<Map<String, dynamic>> Function(Map<String, dynamic> options);

/// Publishable key only, never a secret key.
class SupabaseConfig {
  const SupabaseConfig({required this.url, required this.publishableKey});
  final String url;
  final String publishableKey;

  bool get isSet => url.trim().isNotEmpty && publishableKey.trim().isNotEmpty;

  Uri uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(url.trim().replaceFirst(RegExp(r'/+$'), ''));
    return base.replace(path: '${base.path}$path', queryParameters: query);
  }
}

class SupabaseException implements Exception {
  SupabaseException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => 'SupabaseException${status == null ? '' : ' ($status)'}: $message';
}

/// Anonymous sign-in, so each phone has its own id. Staff use [signIn] instead. The session is kept in [store].
class SupabaseAuth {
  SupabaseAuth({required this.config, required this.send, required this.store, DateTime Function()? clock, this.anonymous = true})
      : _clock = clock ?? DateTime.now;
  final SupabaseConfig config;
  final HttpSend send;
  final SettingsStore store;
  final DateTime Function() _clock;

  /// False for staff, who must type their password when the session ends
  final bool anonymous;

  _Session? _session;
  Future<String>? _pending;

  String? get userId => _session?.userId;

  /// Concurrent calls share one request
  Future<String> accessToken() => _pending ??= _token().whenComplete(() => _pending = null);

  Future<String> _token() async {
    _session ??= _Session.fromMap(await store.load());
    final s = _session;
    final now = _clock();
    if (s != null && s.expiresAt.isAfter(now.add(const Duration(seconds: 60)))) return s.accessToken;
    if (s != null) {
      final refreshed = await _call('/auth/v1/token', {'refresh_token': s.refreshToken},
          query: {'grant_type': 'refresh_token'}, allowFail: true);
      if (refreshed != null) return _keep(refreshed, now);
    }
    if (!anonymous) throw SupabaseException('Please sign in again.', status: 401);
      // No session or the refresh token expired, so sign in again
    final fresh = await _call('/auth/v1/signup', {'data': <String, Object?>{}});
    return _keep(fresh!, now);
  }

  /// Returns the user id
  Future<String> signIn(String email, String password) async {
    final j = await _call('/auth/v1/token', {'email': email, 'password': password}, query: {'grant_type': 'password'});
    await _keep(j!, _clock());
    return userId!;
  }

  /// [ask] shows the phone's fingerprint prompt. Returns the user id.
  Future<String> signInWithPasskey(PasskeyPrompt ask) async {
    final o = _passkey(await _call('/auth/v1/passkeys/authentication/options', {}));
    final j = await _call('/auth/v1/passkeys/authentication/verify', {'challenge_id': o.id, 'credential': await ask(o.options)});
    await _keep(j!, _clock());
    return userId!;
  }

  /// Saves a passkey on this phone for the signed-in user
  Future<void> addPasskey(PasskeyPrompt ask, {required String name}) async {
    final o = _passkey(await _call('/auth/v1/passkeys/registration/options', {}, token: await accessToken()));
    if (o.options['user'] case final Map user) {
      if ('${user['name'] ?? ''}'.isEmpty) user['name'] = name;
      if ('${user['displayName'] ?? ''}'.isEmpty) user['displayName'] = name;
    }
    await _call('/auth/v1/passkeys/registration/verify', {'challenge_id': o.id, 'credential': await ask(o.options)},
        token: await accessToken());
  }

  static ({String id, Map<String, dynamic> options}) _passkey(Map<String, dynamic>? j) {
    final id = j?['challenge_id'], options = j?['options'];
    if (id is! String || options is! Map<String, dynamic>) throw SupabaseException('Unexpected sign-in reply');
    return (id: id, options: options);
  }

  Future<String> _keep(Map<String, dynamic> j, DateTime now) async {
    final token = j['access_token'], refresh = j['refresh_token'], user = j['user'];
    final expiresIn = j['expires_in'];
    if (token is! String || refresh is! String || user is! Map || expiresIn is! num) {
      throw SupabaseException('Unexpected sign-in reply');
    }
    final s = _Session('${user['id']}', token, refresh, now.add(Duration(seconds: expiresIn.toInt())));
    _session = s;
    try {
      await store.save(s.toMap());
    } catch (_) {
        // A full phone must not stop the request
    }
    return token;
  }

  Future<Map<String, dynamic>?> _call(String path, Map<String, Object?> body,
      {Map<String, String>? query, bool allowFail = false, String? token}) async {
    final HttpReply r;
    try {
      r = await send('POST', config.uri(path, query),
          headers: {
            'apikey': config.publishableKey,
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body));
    } catch (_) {
      throw SupabaseException('Could not reach the server');
    }
    if (!r.ok) {
      if (allowFail && r.status >= 400 && r.status < 500) return null;
      throw SupabaseException(_message(r.body, 'Sign-in failed'), status: r.status);
    }
    final j = _decode(r.body);
    if (j is! Map<String, dynamic>) throw SupabaseException('Unexpected sign-in reply');
    return j;
  }

  Future<void> forget() async {
    _session = null;
    try {
      await store.save({});
    } catch (_) {}
  }
}

class _Session {
  _Session(this.userId, this.accessToken, this.refreshToken, this.expiresAt);
  final String userId;
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  Map<String, String> toMap() => {
        'user': userId,
        'access': accessToken,
        'refresh': refreshToken,
        'expires': expiresAt.toUtc().toIso8601String(),
      };

  static _Session? fromMap(Map<String, String> m) {
    final u = m['user'], a = m['access'], r = m['refresh'], e = DateTime.tryParse(m['expires'] ?? '');
    if (u == null || a == null || r == null || e == null) return null;
    return _Session(u, a, r, e);
  }
}

/// Small client for reads, RPC and Edge Functions, with no extra packages.
class SupabaseApi {
  SupabaseApi({required this.config, required this.send, this.auth});
  final SupabaseConfig config;
  final HttpSend send;

  final SupabaseAuth? auth;

  Map<String, String> get _publicHeaders => {
        'apikey': config.publishableKey,
        'Accept': 'application/json',
      };

  Future<Map<String, String>> _userHeaders() async {
    final a = auth;
    if (a == null) throw SupabaseException('Not signed in');
    return {..._publicHeaders, 'Authorization': 'Bearer ${await a.accessToken()}', 'Content-Type': 'application/json'};
  }

  /// [asUser] reads rows only the signed-in phone may see
  Future<List<Map<String, dynamic>>> select(String table, Map<String, String> query, {bool asUser = false}) async {
    final uri = config.uri('/rest/v1/$table', query);
    final r = asUser
        ? await _withUser((h) => _send('GET', uri, h, null))
        : await _send('GET', uri, _publicHeaders, null);
    final j = _decode(r.body);
    if (j is! List) throw SupabaseException('Unexpected reply from $table');
    return [for (final row in j) if (row is Map<String, dynamic>) row];
  }

  /// Returns the rows that were really changed, none when the access rules hide them
  Future<List<Map<String, dynamic>>> write(String method, String table,
      {Map<String, String>? query, Map<String, Object?>? row}) async {
    final r = await _withUser((h) => _send(method, config.uri('/rest/v1/$table', query),
        {...h, 'Prefer': 'return=representation'}, row == null ? null : jsonEncode(row)));
    final j = _decode(r.body);
    if (j is! List) throw SupabaseException('Unexpected reply from $table');
    return [for (final x in j) if (x is Map<String, dynamic>) x];
  }

  Future<Object?> rpc(String name, Map<String, Object?> args) async {
    final r = await _withUser((h) => _send('POST', config.uri('/rest/v1/rpc/$name'), h, jsonEncode(args)));
    return r.body.trim().isEmpty ? null : _decode(r.body);
  }

  Future<HttpReply> function(String name, Map<String, Object?> body) async {
    final h = await _userHeaders();
    try {
      final r = await send('POST', config.uri('/functions/v1/$name'), headers: h, body: jsonEncode(body));
      if (r.status == 401) await auth!.forget();
      return r;
    } catch (_) {
      throw SupabaseException('Could not reach the server');
    }
  }

  /// Signs in again once and retries if the token is rejected
  Future<HttpReply> _withUser(Future<HttpReply> Function(Map<String, String>) call) async {
    try {
      return await call(await _userHeaders());
    } on SupabaseException catch (e) {
      if (e.status != 401) rethrow;
      await auth!.forget();
      return call(await _userHeaders());
    }
  }

  Future<HttpReply> _send(String method, Uri uri, Map<String, String> headers, String? body) async {
    final HttpReply r;
    try {
      r = await send(method, uri, headers: headers, body: body);
    } catch (_) {
      throw SupabaseException('Could not reach the server');
    }
    if (!r.ok) throw SupabaseException(_message(r.body, 'Server error'), status: r.status);
    return r;
  }
}

Object? _decode(String body) {
  try {
    return jsonDecode(body);
  } catch (_) {
    throw SupabaseException('Unexpected reply');
  }
}

String _message(String body, String fallback) {
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      for (final k in ['message', 'msg', 'error_description', 'error']) {
        final v = j[k];
        if (v is String && v.isNotEmpty) return v;
        if (v is Map && v['message'] is String) return v['message'] as String;
      }
    }
  } catch (_) {}
  return fallback;
}
