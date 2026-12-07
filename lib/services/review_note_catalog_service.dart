import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One standard property review note ("Waiting for land owner meeting").
class ReviewNoteOption {
  final String id;
  final String label;
  final bool active;

  const ReviewNoteOption(
      {required this.id, required this.label, this.active = true});

  ReviewNoteOption copyWith({String? label, bool? active}) => ReviewNoteOption(
      id: id, label: label ?? this.label, active: active ?? this.active);

  factory ReviewNoteOption.fromJson(Map<String, dynamic> j) => ReviewNoteOption(
        id: (j['id'] ?? '').toString(),
        label: (j['label'] ?? '').toString(),
        active: j['active'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {'id': id, 'label': label, 'active': active};
}

/// Used until the shared list loads (and offline with no saved copy) — the
/// notes the team wrote most.
const defaultReviewNotes = [
  ReviewNoteOption(id: 'waiting_owner_meeting', label: 'Waiting for land owner meeting'),
  ReviewNoteOption(id: 'to_meet_land_owner', label: 'To meet land owner'),
  ReviewNoteOption(id: 'to_fix_owner_meeting', label: 'To fix land owner meeting'),
  ReviewNoteOption(id: 'broker_arranging_meeting', label: 'Broker trying for land owner meeting'),
  ReviewNoteOption(id: 'follow_up_meeting', label: 'Follow up for meeting'),
  ReviewNoteOption(id: 'site_visit', label: 'Site visit'),
  ReviewNoteOption(id: 'mgmt_site_visit', label: 'Management site visit'),
  ReviewNoteOption(id: 'mgmt_meeting', label: 'Management meeting'),
];

/// The standard review notes everyone picks from (review_note_options),
/// kept by management in Settings. A copy stays on the phone so the review
/// form works offline.
class ReviewNoteCatalogService extends ChangeNotifier {
  ReviewNoteCatalogService._();
  static final instance = ReviewNoteCatalogService._();

  static const _prefsKey = 'review_note_catalog_v1';

  List<ReviewNoteOption> _items = List.of(defaultReviewNotes);
  bool _loaded = false;
  DateTime? _loadedAt;

  /// Offered when reviewing (hidden ones left out).
  List<ReviewNoteOption> get current =>
      List.unmodifiable(_items.where((r) => r.active));

  /// Every note, hidden ones included (Settings).
  List<ReviewNoteOption> get all => List.unmodifiable(_items);

  SupabaseClient? get _db {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null; // Not initialised (tests).
    }
  }

  Future<void> load({bool force = false}) async {
    final fresh = _loadedAt != null &&
        DateTime.now().difference(_loadedAt!) < const Duration(minutes: 1);
    if (_loaded && fresh && !force) return;
    final db = _db;
    if (db != null) {
      try {
        final rows = await db
            .from('review_note_options')
            .select()
            // Ascending: the client's default is descending.
            .order('sort_order', ascending: true)
            .order('created_at', ascending: true);
        final parsed = [
          for (final r in rows as List)
            ReviewNoteOption.fromJson(Map<String, dynamic>.from(r as Map)),
        ].where((r) => r.id.isNotEmpty && r.label.trim().isNotEmpty).toList();
        if (parsed.isNotEmpty) {
          _items = parsed;
          _loaded = true;
          _loadedAt = DateTime.now();
          notifyListeners();
          await _saveLocal();
          return;
        }
      } catch (e) {
        debugPrint('[review notes] could not load shared list: $e');
      }
    }
    if (!_loaded) {
      _items = await _readLocal() ?? List.of(defaultReviewNotes);
      _loaded = true;
      notifyListeners();
    }
  }

  Future<List<ReviewNoteOption>?> _readLocal() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final list = [
        for (final e in (jsonDecode(raw) as List).whereType<Map>())
          ReviewNoteOption.fromJson(Map<String, dynamic>.from(e)),
      ].where((r) => r.id.isNotEmpty && r.label.trim().isNotEmpty).toList();
      return list.isEmpty ? null : list;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _prefsKey, jsonEncode([for (final i in _items) i.toJson()]));
    } catch (_) {}
  }

  /// Replaces the list (management). Throws if the database refuses.
  Future<void> setItems(List<ReviewNoteOption> items) async {
    final before = _items;
    _items = List.of(items);
    _loaded = true;
    notifyListeners();
    try {
      final db = _db;
      if (db != null) {
        final now = DateTime.now().toUtc().toIso8601String();
        await db.from('review_note_options').upsert([
          for (var i = 0; i < _items.length; i++)
            {
              'id': _items[i].id,
              'label': _items[i].label,
              'active': _items[i].active,
              'sort_order': i + 1,
              'updated_at': now,
            },
        ]);
      }
      await _saveLocal();
    } catch (e) {
      _items = before;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> add(String label) async {
    final clean = label.trim();
    if (clean.isEmpty) return;
    if (_items.any((r) => r.label.toLowerCase() == clean.toLowerCase())) {
      throw StateError('"$clean" is already in the list');
    }
    await setItems([..._items, ReviewNoteOption(id: _idFor(clean), label: clean)]);
  }

  Future<void> rename(String id, String label) async {
    final clean = label.trim();
    if (clean.isEmpty) return;
    await setItems([
      for (final r in _items) r.id == id ? r.copyWith(label: clean) : r,
    ]);
  }

  Future<void> setActive(String id, bool active) => setItems([
        for (final r in _items) r.id == id ? r.copyWith(active: active) : r,
      ]);

  /// Reorders among the offered notes ([ReorderableListView] indexes).
  Future<void> reorder(int oldIndex, int newIndex) async {
    final active = _items.where((r) => r.active).toList();
    final hidden = _items.where((r) => !r.active).toList();
    if (newIndex > oldIndex) newIndex -= 1;
    active.insert(newIndex, active.removeAt(oldIndex));
    await setItems([...active, ...hidden]);
  }

  String _idFor(String label) {
    final slug = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final base = slug.isEmpty ? 'note' : slug;
    var id = base;
    var n = 2;
    while (_items.any((i) => i.id == id)) {
      id = '${base}_${n++}';
    }
    return id;
  }
}
