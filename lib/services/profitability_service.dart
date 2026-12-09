import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../analytics/profitability.dart';
import 'auth_service.dart';

/// One saved profitability sheet: what management changed by hand on a
/// lead's stage 1 (site visit terms) or stage 2 (owner confirmed) sheet.
class ProfitSheetRecord {
  final String leadId;
  final int stage;
  final Map<ProfitField, double> overrides;
  final List<ExtraCost> extras;
  final String note;
  final String updatedBy;
  final DateTime? updatedAt;

  const ProfitSheetRecord({
    required this.leadId,
    required this.stage,
    this.overrides = const {},
    this.extras = const [],
    this.note = '',
    this.updatedBy = '',
    this.updatedAt,
  });

  factory ProfitSheetRecord.fromRow(Map<String, dynamic> r) {
    final raw = r['overrides'];
    final overrides = <ProfitField, double>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        final f = ProfitFieldX.fromKey(k.toString());
        if (f != null && v is num) overrides[f] = v.toDouble();
      });
    }
    final extrasRaw = r['extra_costs'];
    return ProfitSheetRecord(
      leadId: r['lead_id'].toString(),
      stage: (r['stage'] as num).toInt(),
      overrides: overrides,
      extras: extrasRaw is List
          ? [
              for (final e in extrasRaw)
                if (e is Map) ExtraCost.fromJson(Map<String, dynamic>.from(e)),
            ]
          : const [],
      note: (r['note'] ?? '').toString(),
      updatedBy: (r['updated_by'] ?? '').toString(),
      updatedAt: DateTime.tryParse((r['updated_at'] ?? '').toString())?.toLocal(),
    );
  }
}

abstract final class ProfitabilityService {
  static SupabaseClient get _db => Supabase.instance.client;

  /// Tests: answer without a database.
  @visibleForTesting
  static Map<int, ProfitSheetRecord>? debugSheets;

  /// The lead's saved sheets by stage (1 and/or 2; empty when none saved).
  static Future<Map<int, ProfitSheetRecord>> load(String leadId) async {
    if (debugSheets case final s?) return {...s};
    final rows = await _db
        .from('lead_profitability')
        .select()
        .eq('lead_id', leadId);
    return {
      for (final r in rows as List)
        (r['stage'] as num).toInt():
            ProfitSheetRecord.fromRow(Map<String, dynamic>.from(r as Map)),
    };
  }

  /// Saves a stage's hand-changed figures, extra costs and the verdict.
  static Future<ProfitSheetRecord> save({
    required String leadId,
    required int stage,
    required Map<ProfitField, double> overrides,
    required List<ExtraCost> extras,
    required ProfitResult result,
    String note = '',
  }) async {
    final by = AuthService.instance.currentUser?.fullName ?? 'Management';
    final row = {
      'lead_id': leadId,
      'stage': stage,
      'overrides': {for (final e in overrides.entries) e.key.key: e.value},
      'extra_costs': [for (final e in extras) e.toJson()],
      'note': note.trim(),
      'verdict': result.verdict.name,
      'return_min': result.returnMin,
      'updated_by': by,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (debugSheets != null) {
      final rec = ProfitSheetRecord.fromRow(row);
      debugSheets![stage] = rec;
      return rec;
    }
    final saved = await _db
        .from('lead_profitability')
        .upsert(row, onConflict: 'lead_id,stage')
        .select()
        .single();
    return ProfitSheetRecord.fromRow(saved);
  }

  /// Removes a stage's saved sheet (back to the automatic figures).
  static Future<void> clear(String leadId, int stage) async {
    if (debugSheets != null) {
      debugSheets!.remove(stage);
      return;
    }
    await _db
        .from('lead_profitability')
        .delete()
        .eq('lead_id', leadId)
        .eq('stage', stage);
  }
}
