import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/land_lead.dart';
import '../models/red_flags.dart';
import '../utils/lead_location_parser.dart';
import 'api_client.dart';

/// Red flags near a lead's land (burial ground, wine shop, garbage / sewage,
/// HT line within 100 m red / 500 m amber, and the revenue-records check).
///
/// The map check runs on the server (/api/poi/red-flags, and a background
/// job for every lead); answers come from site visits and the lead page.
/// The database tells management about a new red flag.
class RedFlagService {
  static SupabaseClient get _db => Supabase.instance.client;

  /// The lead's saved map check and answers (newest first).
  static Future<LeadRedFlags> load(String leadId) async {
    final results = await Future.wait([
      _db
          .from('lead_red_flags')
          .select('payload, checked_at')
          .eq('lead_id', leadId)
          .maybeSingle(),
      _db
          .from('lead_red_flag_answers')
          .select()
          .eq('lead_id', leadId)
          .order('answered_at', ascending: false),
    ]);
    final row = results[0] as Map<String, dynamic>?;
    final answers = [
      for (final r in results[1] as List)
        if (RedFlagAnswer.fromRow(Map<String, dynamic>.from(r as Map))
            case final a?)
          a,
    ];
    return LeadRedFlags(
      check: row == null
          ? null
          : RedFlagCheck.fromPayload(
              Map<String, dynamic>.from(row['payload'] as Map),
              checkedAt: DateTime.tryParse(row['checked_at'] as String? ?? '')
                  ?.toLocal(),
            ),
      answers: answers,
    );
  }

  /// The lead's survey numbers, as the check takes them (it finds the land
  /// on the revenue map with these).
  static List<Map<String, String>> surveysOf(LandLead lead) => [
        if (lead.surveyNumber.trim().isNotEmpty)
          {'survey': lead.surveyNumber.trim(), 'sub': lead.subDivision.trim()},
        for (final s in lead.additionalSurveyNumbers)
          if (s.surveyNumber.trim().isNotEmpty)
            {'survey': s.surveyNumber.trim(), 'sub': s.subDivision.trim()},
      ];

  /// Checks the map around the lead's land now and saves the answer.
  /// Throws [StateError] when the lead has no readable GPS.
  static Future<RedFlagCheck> checkNow(LandLead lead) async {
    final leadId = lead.leadId;
    final pin = parseLeadGps(lead.gpsCoordinates);
    if (pin == null) {
      throw StateError('This lead has no GPS location to check around.');
    }
    final payload = await ApiClient.post(
      '/api/poi/red-flags',
      {
        'lat': pin.latitude,
        'lon': pin.longitude,
        'surveys': surveysOf(lead),
      },
      auth: false,
    ).timeout(const Duration(seconds: 70));
    final checkedAt = DateTime.now();
    await _db.from('lead_red_flags').upsert({
      'lead_id': leadId,
      'lat': pin.latitude,
      'lon': pin.longitude,
      'payload': payload,
      'checked_at': checkedAt.toUtc().toIso8601String(),
    }, onConflict: 'lead_id');
    RedFlagStore.instance.refresh();
    return RedFlagCheck.fromPayload(payload, checkedAt: checkedAt);
  }

  /// Saves answers (each with its own id, so saving again after a dropped
  /// signal does not add them twice).
  static Future<void> saveAnswers(List<RedFlagAnswer> answers) async {
    if (answers.isEmpty) return;
    try {
      await _db
          .from('lead_red_flag_answers')
          .insert([for (final a in answers) a.toRow()]);
    } on PostgrestException catch (e) {
      // Already saved by an earlier try (the insert is all or nothing).
      if (e.code != '23505') rethrow;
    }
    RedFlagStore.instance.refresh();
  }
}

/// Red / amber / clear per lead, for the badges on lead cards and pages.
class RedFlagStore extends ChangeNotifier {
  RedFlagStore._();
  static final RedFlagStore instance = RedFlagStore._();

  Map<String, RedFlagSummary> _byLead = const {};
  bool _loading = false;

  RedFlagSummary? of(String leadId) => _byLead[leadId];

  @visibleForTesting
  void debugSet(Map<String, RedFlagSummary> byLead) {
    _byLead = byLead;
    notifyListeners();
  }

  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final rows = await Supabase.instance.client
          .from('lead_red_flag_summary')
          .select('lead_id, level, red_kinds, amber_kinds');
      _byLead = {
        for (final r in rows as List)
          '${(r as Map)['lead_id']}':
              RedFlagSummary.fromRow(Map<String, dynamic>.from(r)),
      };
      notifyListeners();
    } catch (e) {
      // Badges are extra; a failed load leaves the last ones in place.
      debugPrint('[red-flags] $e');
    } finally {
      _loading = false;
    }
  }
}
