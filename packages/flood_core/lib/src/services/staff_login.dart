import 'dart:convert';

import '../data/supabase_api.dart';
import '../errors.dart';
import '../models/staff.dart';
import 'staff_account_service.dart';

/// At least 8 characters with upper, lower, number and symbol. Set the same rule in Supabase Auth.
String? staffPasswordProblem(String password) {
  if (password.length < 8) return 'Use at least 8 characters';
  if (!password.contains(RegExp('[A-Z]'))) return 'Add a capital letter';
  if (!password.contains(RegExp('[a-z]'))) return 'Add a small letter';
  if (!password.contains(RegExp('[0-9]'))) return 'Add a number';
  if (!password.contains(RegExp('[^A-Za-z0-9]'))) return 'Add a symbol, such as @ or #';
  return null;
}

typedef StaffSignIn = Future<String> Function(String username, String password);

class StaffLoginService {
  StaffLoginService({required this.signIn, required this.accounts});
  final StaffSignIn signIn;
  final StaffAccountService accounts;

  Future<StaffSession> login(String username, String password) async {
    final user = username.trim().toLowerCase();
    if (user.isEmpty || password.isEmpty) throw ValidationException('Enter your username and password');
    return accounts.sessionFor(await signIn(user, password));
  }
}

// shortcut: made-up email domain per username; switch to real staff emails if password reset by email is needed.
String staffLoginEmail(String username) => '${username.trim().toLowerCase()}@staff.floodready.invalid';

/// Wrong details and unknown users give the same error, so usernames cannot be guessed.
StaffSignIn supabaseStaffSignIn(SupabaseConfig config, HttpSend send) => (username, password) async {
      final HttpReply r;
      try {
        r = await send('POST', config.uri('/auth/v1/token', {'grant_type': 'password'}),
            headers: {'apikey': config.publishableKey, 'Content-Type': 'application/json'},
            body: jsonEncode({'email': staffLoginEmail(username), 'password': password}));
      } catch (_) {
        throw SupabaseException('Could not reach the server');
      }
      if (r.status == 400 || r.status == 401) throw PermissionDeniedException('Wrong username or password');
      if (!r.ok) throw SupabaseException('Sign-in failed', status: r.status);
      final Object? j;
      try {
        j = jsonDecode(r.body);
      } on FormatException {
        throw SupabaseException('Unexpected sign-in reply');
      }
      final id = j is Map && j['user'] is Map ? j['user']['id'] : null;
      if (id is! String || id.isEmpty) throw SupabaseException('Unexpected sign-in reply');
      return id;
    };
