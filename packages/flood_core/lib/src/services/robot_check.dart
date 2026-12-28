import 'package:altcha_lib/algorithms.dart' show adaptiveDeriveKey;
import 'package:altcha_lib/altcha_lib.dart' show Challenge, solveChallengeIsolates;

import '../data/supabase_api.dart';
import '../errors.dart';
import 'family_service.dart' show FamilyRpc;

/// Solves the ALTCHA puzzle from supabase/security_2.sql away from the screen thread, so mass fake sign-ups are slow.
/// Null on a server that does not ask for it yet.
Future<Map<String, String>?> solveRobotCheck(FamilyRpc rpc) async {
  final Object? j;
  try {
    j = await rpc('robot_puzzle', {});
  } on SupabaseException catch (e) {
    if (e.status == 404) return null;
    rethrow;
  }
  if (j is! Map<String, dynamic> || j['parameters'] is! Map) return null;
  final puzzle = Challenge.fromJson(j);
  final s = await solveChallengeIsolates(
      challenge: puzzle, deriveKey: adaptiveDeriveKey, concurrency: 4, timeout: const Duration(seconds: 60));
  if (s == null) throw ValidationException('The safety check took too long. Please try again');
  return {'nonce': puzzle.parameters.nonce, 'answer': s.derivedKey};
}
