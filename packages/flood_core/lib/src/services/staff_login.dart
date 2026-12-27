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
StaffSignIn supabaseStaffSignIn(SupabaseAuth auth) => (username, password) async {
      try {
        return await auth.signIn(staffLoginEmail(username), password);
      } on SupabaseException catch (e) {
        if (e.status == 400 || e.status == 401) throw PermissionDeniedException('Wrong username or password');
        rethrow;
      }
    };
