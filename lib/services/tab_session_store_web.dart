import 'dart:html' as html;

// Web implementation. Uses window.sessionStorage, which is scoped to a single
// browser tab: each tab keeps its own login, a reload preserves it, and closing
// the tab ends that tab's session. This is what lets Management and Employee be
// signed in side-by-side in different tabs.

// All three calls are wrapped: sessionStorage access throws in some real
// mobile situations (notably Safari Private Browsing, which sets storage
// quota to 0, and some locked-down mobile browsers). Before this guard, a
// throw here during signInWithPassword's internal session-save step was
// caught by the generic error handling in auth_service.dart and reported
// as "Invalid email or password" — even when Supabase had already accepted
// the correct credentials (confirmed via auth.users.last_sign_in_at
// updating on the exact failed attempt). Persistence is best-effort: if it
// fails, the user is still correctly logged in for this page load, they
// just won't survive a manual reload — a much better failure mode than a
// false "wrong password".
// "Stay signed in" (the login page box): the login is kept in localStorage
// instead, so it survives closing the tab, the browser or the home-screen
// app, until Sign out. All tabs then share that one login (to use two
// accounts side by side, sign in with the box unticked).
const _rememberKey = 'fomrals-stay-signed-in';

bool _remember() {
  try {
    return html.window.localStorage[_rememberKey] == '1';
  } catch (_) {
    return false;
  }
}

html.Storage get _store =>
    _remember() ? html.window.localStorage : html.window.sessionStorage;

/// Whether the last sign-in chose "Stay signed in" (the box's default).
Future<bool> tabGetRemember() async {
  try {
    final v = html.window.localStorage[_rememberKey];
    return v == null || v == '1';
  } catch (_) {
    return true;
  }
}

/// Login keys a remembered sign-in leaves in localStorage (kept in step
/// with AuthService's keys and the Supabase session key).
const _loginKeys = [
  'fomrals-supabase-session',
  'login_portal',
  'local_auth_session',
  'login_email',
  'login_display_name',
  'login_at',
];

/// Called just before signing in. Unticked: nothing of the login is kept
/// after the tab closes, and any earlier remembered login is cleared.
Future<void> tabSetRemember(bool on) async {
  try {
    html.window.localStorage[_rememberKey] = on ? '1' : '0';
    if (!on) {
      for (final k in _loginKeys) {
        html.window.localStorage.remove(k);
      }
    }
  } catch (_) {
    // Best-effort, like the rest of this file.
  }
}

Future<String?> tabGetString(String key) async {
  try {
    return _store[key];
  } catch (_) {
    return null;
  }
}

Future<void> tabSetString(String key, String value) async {
  try {
    _store[key] = value;
  } catch (_) {
    // Best-effort only — see note above.
  }
}

/// Removes the key from both stores, so a sign-out also clears a
/// remembered login.
Future<void> tabRemove(String key) async {
  try {
    html.window.sessionStorage.remove(key);
  } catch (_) {}
  try {
    html.window.localStorage.remove(key);
  } catch (_) {}
}
