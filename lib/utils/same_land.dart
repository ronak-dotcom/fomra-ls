import '../models/land_lead.dart';

/// Two leads are the same land (a duplicate) only when the village, survey
/// number and sub-division all match — on any of either lead's survey
/// entries. A survey number without a sub-division never matches; owner
/// name, mobile and location are not compared.

/// "village|survey|sub-division" → "123/2A", for each survey entry on [lead]
/// that has both a survey number and a sub-division, in a named village.
Map<String, String> sameLandKeys(LandLead lead) {
  final village = _norm(lead.village);
  if (village.length < 3) return const {};
  final entries = [
    (lead.surveyNumber, lead.subDivision),
    for (final e in lead.additionalSurveyNumbers) (e.surveyNumber, e.subDivision),
  ];
  return {
    for (final (survey, sub) in entries)
      if (_code(survey).isNotEmpty && _code(sub).isNotEmpty)
        '$village|${_code(survey)}|${_code(sub)}': '${survey.trim()}/${sub.trim()}',
  };
}

/// Whether [a] and [b] share a village + survey number + sub-division.
bool isSameLand(LandLead a, LandLead b) {
  final ka = sameLandKeys(a);
  if (ka.isEmpty) return false;
  return sameLandKeys(b).keys.any(ka.containsKey);
}

String _norm(String raw) =>
    raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Survey / sub-division numbers compare without spaces or case: "2 A" = "2a".
String _code(String raw) => raw.toLowerCase().replaceAll(RegExp(r'\s+'), '');
