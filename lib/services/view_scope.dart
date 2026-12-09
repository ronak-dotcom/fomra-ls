import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';
import 'team_hierarchy.dart';

enum TeamViewScope { team, individual }

extension TeamViewScopeX on TeamViewScope {
  String get label => switch (this) {
        TeamViewScope.team => 'Team',
        TeamViewScope.individual => 'Individual',
      };

  String get storageValue => switch (this) {
        TeamViewScope.team => 'team',
        TeamViewScope.individual => 'individual',
      };
}

/// Whether a Reporting Manager / Head is looking at their whole team's data or
/// only their own.
///
/// Read by [LeadVisibility], which every lead list, count, chart and map goes
/// through — so flipping this re-scopes the whole app at once. Every session
/// starts on Individual (your own sites); Team is a switch away when needed
/// and lasts until the app is closed.
class ViewScope extends ChangeNotifier {
  static final ViewScope instance = ViewScope._();
  ViewScope._();

  /// The old stored choice (Team was the default then); cleared on load.
  static const _legacyKey = 'team_view_scope_v1';

  TeamViewScope _scope = TeamViewScope.individual;
  TeamViewScope get scope => _scope;

  bool get isTeam => _scope == TeamViewScope.team;

  /// Only Reporting Managers and Heads have a team to switch between. Everyone
  /// else (Executives, Management) has a single view, so the toggle is hidden
  /// and this scope is ignored.
  ///
  /// Returns false until the employee roster loads — [TeamHierarchy] reads it to
  /// find the signed-in user's designation. Callers should rebuild on
  /// [AppStore] so the toggle appears once the roster arrives.
  bool get canToggle {
    if (AuthService.instance.isManagement) return false;
    try {
      final profile = TeamHierarchy.currentProfile;
      if (profile == null) return false;
      return profile.isReportingManager || profile.isHead;
    } catch (_) {
      // Reads the signed-in user, so it throws before Supabase is initialized.
      // This renders in the shared header on every page — never let it take the
      // app bar down; just hide the toggle.
      return false;
    }
  }

  /// Starts every session on Individual: drops the choice older versions
  /// stored (which opened managers on Team). Safe to call more than once.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyKey);
    } catch (_) {/* nothing stored */}
  }

  /// Switches the view for this session.
  Future<void> set(TeamViewScope next) async {
    if (_scope == next) return;
    _scope = next;
    notifyListeners();
  }

  /// Drops back to the default — call on sign-out so the next user doesn't
  /// inherit the previous one's view.
  void reset() {
    if (_scope == TeamViewScope.individual) return;
    _scope = TeamViewScope.individual;
    notifyListeners();
  }
}
