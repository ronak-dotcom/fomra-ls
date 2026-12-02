import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'auth_service.dart';
import 'offline_blob_store.dart';

/// The last lead list loaded, kept on the phone, so with no signal the team
/// can still open Workspace and each lead. Kept per signed-in person and
/// cleared on sign-out (owners' and brokers' numbers are in it).
class OfflineLeadCache extends ChangeNotifier {
  OfflineLeadCache._();
  static final instance = OfflineLeadCache._();

  /// Tests: an in-memory stand-in for the phone's storage.
  @visibleForTesting
  static Map<String, Uint8List>? debugStore;

  static Future<void> _put(String key, Uint8List bytes) async =>
      debugStore != null ? debugStore![key] = bytes : OfflineBlobStore.putNamed(key, bytes);

  static Future<Uint8List?> _get(String key) async =>
      debugStore != null ? debugStore![key] : OfflineBlobStore.get(key);

  static Future<void> _delete(String key) async =>
      debugStore != null ? debugStore!.remove(key) : OfflineBlobStore.delete(key);

  /// When the leads on screen were saved; null while they are live.
  DateTime? _showingSavedFrom;
  DateTime? get showingSavedFrom => _showingSavedFrom;

  static String? get _key {
    String who;
    try {
      who = (AuthService.instance.currentUser?.email ?? '').trim().toLowerCase();
    } catch (_) {
      return null; // Not signed in / sign-in not started yet.
    }
    if (who.isEmpty) return null;
    // A key, not the address itself, in the storage name.
    return 'leads_${base64Url.encode(utf8.encode(who)).replaceAll('=', '')}.json';
  }

  /// Keeps [rows] (as loaded from the server) on the phone.
  Future<void> save(List<dynamic> rows) async {
    final key = _key;
    if (key == null) return;
    try {
      final bytes = utf8.encode(jsonEncode({
        'saved_at': DateTime.now().toUtc().toIso8601String(),
        'rows': rows,
      }));
      await _put(key, Uint8List.fromList(bytes));
    } catch (e) {
      debugPrint('[lead-cache] save: $e');
    }
  }

  /// The saved rows and when they were saved, or null when none.
  Future<({DateTime savedAt, List<Map<String, dynamic>> rows})?> load() async {
    final key = _key;
    if (key == null) return null;
    try {
      final bytes = await _get(key);
      if (bytes == null) return null;
      final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      return (
        savedAt: DateTime.parse(j['saved_at'] as String).toLocal(),
        rows: [
          for (final r in (j['rows'] as List? ?? const []))
            Map<String, dynamic>.from(r as Map),
        ],
      );
    } catch (e) {
      debugPrint('[lead-cache] load: $e');
      return null;
    }
  }

  void showingLive() {
    if (_showingSavedFrom == null) return;
    _showingSavedFrom = null;
    notifyListeners();
  }

  void showingSaved(DateTime at) {
    _showingSavedFrom = at;
    notifyListeners();
  }

  Future<void> clear() async {
    final key = _key;
    _showingSavedFrom = null;
    if (key != null) {
      try {
        await _delete(key);
      } catch (_) {}
    }
  }
}
