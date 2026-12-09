/// Captures the URL the app was first opened with.
///
/// On web the app uses hash-based routing, so Flutter rewrites the URL `#`
/// fragment on startup — the same place Supabase puts invite / password-recovery
/// tokens. We snapshot [Uri.base] at the very first line of `main()` (before the
/// router runs) so those tokens survive for the set-password flow.
class AuthLink {
  static Uri initialUri = Uri.base;

  /// Records the launch URL. Call this first thing in `main()`.
  static void capture() {
    initialUri = Uri.base;
  }

  /// A set-password link that carries a one-time token hash
  /// (`/set-password?token_hash=…&type=invite|recovery`): the app exchanges
  /// it only when the person presses "Set password", so a mail app or chat
  /// preview opening the link first can't use it up. Null for other links.
  static ({String tokenHash, String type})? get setPasswordToken =>
      setPasswordTokenIn(initialUri);

  static ({String tokenHash, String type})? setPasswordTokenIn(Uri uri) {
    final params = <String, String>{...uri.queryParameters};
    // Also accept it after a hash route: "#/set-password?token_hash=…".
    final frag = uri.fragment;
    final q = frag.indexOf('?');
    if (q >= 0) {
      try {
        params.addAll(Uri.splitQueryString(frag.substring(q + 1)));
      } catch (_) {}
    }
    final hash = (params['token_hash'] ?? '').trim();
    if (hash.isEmpty) return null;
    final type = params['type'] == 'recovery' ? 'recovery' : 'invite';
    return (tokenHash: hash, type: type);
  }

  /// Whether the launch URL carries Supabase auth tokens from an email link.
  static bool get isAuthCallback {
    final blob = '${initialUri.query}&${initialUri.fragment}';
    return blob.contains('token_hash=') ||
        blob.contains('type=invite') ||
        blob.contains('type=recovery') ||
        blob.contains('access_token=') ||
        blob.contains('error_code=') ||
        blob.contains('code=');
  }
}
