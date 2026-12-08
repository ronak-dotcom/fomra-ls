import 'package:flutter/material.dart';

/// What can sit too close to a land: the four map checks plus the manual
/// revenue-records check.
enum RedFlagKind { burial, wine, waste, ht, revenue }

extension RedFlagKindX on RedFlagKind {
  String get label => switch (this) {
        RedFlagKind.burial => 'Burial / cremation ground',
        RedFlagKind.wine => 'Wine shop / bar',
        RedFlagKind.waste => 'Garbage dump / sewage',
        RedFlagKind.ht => 'HT line / tower',
        RedFlagKind.revenue => 'Revenue records',
      };

  /// Short form for badges and banners.
  String get shortLabel => switch (this) {
        RedFlagKind.burial => 'Burial ground',
        RedFlagKind.wine => 'Wine shop',
        RedFlagKind.waste => 'Garbage / sewage',
        RedFlagKind.ht => 'HT line',
        RedFlagKind.revenue => 'Revenue records',
      };

  IconData get icon => switch (this) {
        RedFlagKind.burial => Icons.church_outlined,
        RedFlagKind.wine => Icons.local_bar_outlined,
        RedFlagKind.waste => Icons.delete_outline,
        RedFlagKind.ht => Icons.bolt_outlined,
        RedFlagKind.revenue => Icons.description_outlined,
      };

  /// The four checked on the map and asked on a site visit.
  static const mapKinds = [
    RedFlagKind.burial,
    RedFlagKind.wine,
    RedFlagKind.waste,
    RedFlagKind.ht,
  ];

  static RedFlagKind? parse(String? s) {
    for (final k in RedFlagKind.values) {
      if (k.name == s) return k;
    }
    return null;
  }
}

enum RedFlagLevel { red, amber, clear, unchecked }

extension RedFlagLevelX on RedFlagLevel {
  int get rank => switch (this) {
        RedFlagLevel.red => 3,
        RedFlagLevel.amber => 2,
        RedFlagLevel.clear => 1,
        RedFlagLevel.unchecked => 0,
      };

  static RedFlagLevel parse(String? s) => switch (s) {
        'red' => RedFlagLevel.red,
        'amber' => RedFlagLevel.amber,
        'clear' => RedFlagLevel.clear,
        _ => RedFlagLevel.unchecked,
      };
}

/// One place or line found on the map near the pin.
class RedFlagItem {
  final RedFlagKind kind;

  /// "Burial ground", "TASMAC liquor shop", "33 kV line" …
  final String what;
  final String name;

  /// "33 kV", "110/33 kV" …
  final String detail;

  /// Metres from the pin to the nearest edge.
  final int distanceM;

  /// 'red', 'amber' or 'info' (11 kV road-side lines: listed, not flagged).
  final String level;
  final String source;

  /// The revenue plot it is in ("203", "275/2"): of the plots it touches,
  /// the one nearest the land. '' when not known (off the revenue map read,
  /// or a check from before this was recorded).
  final String survey;

  /// [survey] is one of the lead's own plots — it is on the land itself.
  final bool surveyOnLand;

  const RedFlagItem({
    required this.kind,
    required this.what,
    this.name = '',
    this.detail = '',
    required this.distanceM,
    required this.level,
    this.source = '',
    this.survey = '',
    this.surveyOnLand = false,
  });

  bool get isInfo => level == 'info';

  /// "No digitised record" for plots near the land: not a red flag — listed
  /// so someone checks the records by hand. The name lists the plots:
  /// "200 (2 m), 207/4 (21 m)".
  bool get isNoRecord =>
      kind == RedFlagKind.revenue && what.startsWith('No digitised record');

  /// "S.No. 203", "on this land (S.No. 201/1A)", or '' when not known.
  /// Left out for revenue finds, whose name already is the survey.
  String get surveyText {
    final s = survey.trim();
    if (s.isEmpty || name.trim().startsWith('Survey ')) return '';
    return surveyOnLand ? 'on this land (S.No. $s)' : 'S.No. $s';
  }

  static RedFlagItem? fromJson(Map<String, dynamic> j) {
    final kind = RedFlagKindX.parse(j['kind'] as String?);
    if (kind == null) return null;
    return RedFlagItem(
      kind: kind,
      what: j['what'] as String? ?? '',
      name: j['name'] as String? ?? '',
      detail: j['detail'] as String? ?? '',
      distanceM: (j['distanceM'] as num?)?.round() ?? 0,
      level: j['level'] as String? ?? 'info',
      source: j['source'] as String? ?? '',
      survey: '${j['survey'] ?? ''}',
      surveyOnLand: j['surveyOnLand'] as bool? ?? false,
    );
  }
}

/// A revenue plot (survey / sub-division) within 100 m of the land.
class SurveyNear {
  final String survey;
  final int distanceM;

  /// One of the lead's own plots.
  final bool isLand;

  /// Wet / Dry / Poramboke ('' when the record is not digitised).
  final String classification;
  final bool government;

  /// What Government land is: "Channel (Vaikkal)", "Village natham" …
  final String what;

  /// False when the revenue map has no record for the plot.
  final bool recorded;
  final String districtCode;
  final String talukCode;
  final String villageCode;

  const SurveyNear({
    required this.survey,
    required this.distanceM,
    this.isLand = false,
    this.classification = '',
    this.government = false,
    this.what = '',
    this.recorded = true,
    this.districtCode = '',
    this.talukCode = '',
    this.villageCode = '',
  });

  factory SurveyNear.fromJson(Map<String, dynamic> j) => SurveyNear(
        survey: '${j['survey'] ?? ''}',
        distanceM: (j['distanceM'] as num?)?.round() ?? 0,
        isLand: j['isLand'] as bool? ?? false,
        classification: '${j['classification'] ?? ''}',
        government: j['government'] as bool? ?? false,
        what: '${j['what'] ?? ''}',
        // Checks from before records were read carry no flag: assume read.
        recorded: j['recorded'] as bool? ?? true,
        districtCode: '${j['districtCode'] ?? ''}',
        talukCode: '${j['talukCode'] ?? ''}',
        villageCode: '${j['villageCode'] ?? ''}',
      );

  /// "201/1A" → "201" (the FMB sketch is per survey number).
  String get surveyNumber => survey.split('/').first.trim();
}

/// What the distances were measured from.
class RedFlagLand {
  /// 'records' (the lead's survey on the revenue map), 'pin_plot' (the plot
  /// under the pin) or 'pin'.
  final String source;

  /// "201/1A", "201, 86" …
  final String label;
  final double? acres;

  const RedFlagLand({this.source = 'pin', this.label = '', this.acres});

  bool get isPin => source == 'pin' || label.isEmpty;

  factory RedFlagLand.fromJson(Map<String, dynamic>? j) => j == null
      ? const RedFlagLand()
      : RedFlagLand(
          source: '${j['source'] ?? 'pin'}',
          label: '${j['label'] ?? ''}',
          acres: (j['acres'] as num?)?.toDouble(),
        );
}

/// The saved map check of a lead (lead_red_flags).
class RedFlagCheck {
  final DateTime checkedAt;
  final Map<RedFlagKind, RedFlagLevel> kinds;
  final List<RedFlagItem> items;
  final List<SurveyNear> surveysNear;

  /// False when one of the map sources did not answer.
  final bool complete;
  final Map<String, String> sources;

  /// What distances were measured from.
  final RedFlagLand land;

  const RedFlagCheck({
    required this.checkedAt,
    required this.kinds,
    this.items = const [],
    this.surveysNear = const [],
    this.complete = true,
    this.sources = const {},
    this.land = const RedFlagLand(),
  });

  /// From the endpoint's answer (also what lead_red_flags.payload holds).
  factory RedFlagCheck.fromPayload(Map<String, dynamic> p,
      {DateTime? checkedAt}) {
    final kinds = <RedFlagKind, RedFlagLevel>{};
    final rawKinds = (p['kinds'] as Map?) ?? const {};
    for (final k in RedFlagKind.values) {
      kinds[k] = RedFlagLevelX.parse(rawKinds[k.name] as String?);
    }
    return RedFlagCheck(
      checkedAt: checkedAt ??
          DateTime.tryParse(p['checkedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      kinds: kinds,
      items: [
        for (final i in (p['items'] as List? ?? const []))
          if (i is Map)
            if (RedFlagItem.fromJson(Map<String, dynamic>.from(i))
                case final item?)
              item,
      ],
      surveysNear: [
        for (final s in (p['surveysNear'] as List? ?? const []))
          if (s is Map) SurveyNear.fromJson(Map<String, dynamic>.from(s)),
      ],
      complete: p['complete'] as bool? ?? true,
      sources: {
        for (final e in ((p['sources'] as Map?) ?? const {}).entries)
          '${e.key}': '${e.value}',
      },
      land: RedFlagLand.fromJson(p['land'] is Map
          ? Map<String, dynamic>.from(p['land'] as Map)
          : null),
    );
  }

  /// The items of [kind], each place once (a plot can have two records).
  List<RedFlagItem> itemsOf(RedFlagKind kind) {
    final seen = <String>{};
    return [
      for (final i in items)
        if (i.kind == kind &&
            (i.name.isEmpty || seen.add('${i.what}|${i.name}')))
          i,
    ];
  }
}

/// What a person said about one kind (lead_red_flag_answers).
class RedFlagAnswer {
  final String id;
  final String leadId;
  final RedFlagKind kind;
  final bool present;
  final int? distanceM;
  final String note;

  /// 'site_visit' or 'lead_page'.
  final String source;
  final String answeredByName;
  final DateTime answeredAt;

  const RedFlagAnswer({
    required this.id,
    required this.leadId,
    required this.kind,
    required this.present,
    this.distanceM,
    this.note = '',
    this.source = 'lead_page',
    this.answeredByName = '',
    required this.answeredAt,
  });

  static RedFlagAnswer? fromRow(Map<String, dynamic> r) {
    final kind = RedFlagKindX.parse(r['kind'] as String?);
    if (kind == null) return null;
    return RedFlagAnswer(
      id: '${r['id']}',
      leadId: '${r['lead_id']}',
      kind: kind,
      present: r['present'] as bool? ?? false,
      distanceM: (r['distance_m'] as num?)?.round(),
      note: r['note'] as String? ?? '',
      source: r['source'] as String? ?? 'lead_page',
      answeredByName: r['answered_by_name'] as String? ?? '',
      answeredAt:
          DateTime.tryParse(r['answered_at'] as String? ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }

  Map<String, dynamic> toRow() => {
        'id': id,
        'lead_id': leadId,
        'kind': kind.name,
        'present': present,
        if (distanceM != null) 'distance_m': distanceM,
        'note': note,
        'source': source,
        'answered_by_name': answeredByName,
        'answered_at': answeredAt.toUtc().toIso8601String(),
      };
}

/// A lead's map check and answers together. The latest answer for a kind
/// overrides the map for that kind (Yes = red, No = clear) — the same rule
/// as the database's lead_red_flag_summary.
class LeadRedFlags {
  final RedFlagCheck? check;

  /// Newest first.
  final List<RedFlagAnswer> answers;

  const LeadRedFlags({this.check, this.answers = const []});

  RedFlagAnswer? latestAnswer(RedFlagKind kind) {
    RedFlagAnswer? best;
    for (final a in answers) {
      if (a.kind != kind) continue;
      if (best == null || a.answeredAt.isAfter(best.answeredAt)) best = a;
    }
    return best;
  }

  RedFlagLevel levelOf(RedFlagKind kind) {
    final a = latestAnswer(kind);
    if (a != null) return a.present ? RedFlagLevel.red : RedFlagLevel.clear;
    return check?.kinds[kind] ?? RedFlagLevel.unchecked;
  }

  RedFlagLevel get overall {
    var best = RedFlagLevel.unchecked;
    for (final k in RedFlagKind.values) {
      final l = levelOf(k);
      if (l.rank > best.rank) best = l;
    }
    return best;
  }

  List<RedFlagKind> kindsAt(RedFlagLevel level) => [
        for (final k in RedFlagKind.values)
          if (levelOf(k) == level) k
      ];
}

/// Red / amber / clear per lead, from lead_red_flag_summary (list badges).
class RedFlagSummary {
  final RedFlagLevel level;
  final List<RedFlagKind> redKinds;
  final List<RedFlagKind> amberKinds;

  const RedFlagSummary({
    required this.level,
    this.redKinds = const [],
    this.amberKinds = const [],
  });

  factory RedFlagSummary.fromRow(Map<String, dynamic> r) => RedFlagSummary(
        level: RedFlagLevelX.parse(r['level'] as String?),
        redKinds: [
          for (final k in (r['red_kinds'] as List? ?? const []))
            if (RedFlagKindX.parse('$k') case final kind?) kind,
        ],
        amberKinds: [
          for (final k in (r['amber_kinds'] as List? ?? const []))
            if (RedFlagKindX.parse('$k') case final kind?) kind,
        ],
      );
}
