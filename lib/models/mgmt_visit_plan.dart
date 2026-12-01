import 'package:latlong2/latlong.dart';

/// The management visit shortlist: a draft anyone adds sites to, confirmed
/// by management, done once the visit day is over.
enum MgmtVisitPlanStatus {
  draft,
  confirmed,
  done;

  static MgmtVisitPlanStatus parse(String? raw) => values.firstWhere(
        (s) => s.name == raw,
        orElse: () => MgmtVisitPlanStatus.draft,
      );

  String get label => switch (this) {
        MgmtVisitPlanStatus.draft => 'Draft',
        MgmtVisitPlanStatus.confirmed => 'Confirmed',
        MgmtVisitPlanStatus.done => 'Done',
      };
}

/// One site on the shortlist. Its label, village, executive and pin are
/// copied when it is added, so everyone can read the plan.
class MgmtVisitStop {
  final String planId;
  final String leadId;
  final String leadLabel;
  final String village;
  final String executiveName;
  final double? lat;
  final double? lng;
  final String addedByName;

  /// null (not yet), 'visited' or 'skipped'.
  final String? outcome;
  final String skipReason;
  final String? siteVisitId;
  final String decidedByName;
  final DateTime? decidedAt;

  const MgmtVisitStop({
    required this.planId,
    required this.leadId,
    this.leadLabel = '',
    this.village = '',
    this.executiveName = '',
    this.lat,
    this.lng,
    this.addedByName = '',
    this.outcome,
    this.skipReason = '',
    this.siteVisitId,
    this.decidedByName = '',
    this.decidedAt,
  });

  bool get isVisited => outcome == 'visited';
  bool get isSkipped => outcome == 'skipped';
  bool get isOpen => outcome == null;

  LatLng? get point => lat == null || lng == null ? null : LatLng(lat!, lng!);

  factory MgmtVisitStop.fromJson(Map<String, dynamic> j) => MgmtVisitStop(
        planId: j['plan_id'] as String,
        leadId: j['lead_id'] as String,
        leadLabel: j['lead_label'] as String? ?? '',
        village: j['village'] as String? ?? '',
        executiveName: j['executive_name'] as String? ?? '',
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        addedByName: j['added_by_name'] as String? ?? '',
        outcome: j['outcome'] as String?,
        skipReason: j['skip_reason'] as String? ?? '',
        siteVisitId: j['site_visit_id'] as String?,
        decidedByName: j['decided_by_name'] as String? ?? '',
        decidedAt: DateTime.tryParse(j['decided_at'] as String? ?? '')?.toLocal(),
      );
}

class MgmtVisitPlan {
  final String id;
  final DateTime? visitDate;
  final MgmtVisitPlanStatus status;
  final String proposedByName;
  final String proposedByEmail;
  final String confirmedByName;
  final DateTime? confirmedAt;
  final DateTime? closedAt;
  final List<MgmtVisitStop> stops;

  const MgmtVisitPlan({
    required this.id,
    this.visitDate,
    this.status = MgmtVisitPlanStatus.draft,
    this.proposedByName = '',
    this.proposedByEmail = '',
    this.confirmedByName = '',
    this.confirmedAt,
    this.closedAt,
    this.stops = const [],
  });

  bool get isDraft => status == MgmtVisitPlanStatus.draft;
  bool get isConfirmed => status == MgmtVisitPlanStatus.confirmed;

  int get visited => stops.where((s) => s.isVisited).length;
  int get skipped => stops.where((s) => s.isSkipped).length;
  int get left => stops.where((s) => s.isOpen).length;

  bool has(String leadId) => stops.any((s) => s.leadId == leadId);

  factory MgmtVisitPlan.fromJson(Map<String, dynamic> j) => MgmtVisitPlan(
        id: j['id'] as String,
        visitDate: DateTime.tryParse(j['visit_date'] as String? ?? ''),
        status: MgmtVisitPlanStatus.parse(j['status'] as String?),
        proposedByName: j['proposed_by_name'] as String? ?? '',
        proposedByEmail: j['proposed_by_email'] as String? ?? '',
        confirmedByName: j['confirmed_by_name'] as String? ?? '',
        confirmedAt:
            DateTime.tryParse(j['confirmed_at'] as String? ?? '')?.toLocal(),
        closedAt: DateTime.tryParse(j['closed_at'] as String? ?? '')?.toLocal(),
        stops: [
          for (final s in (j['mgmt_visit_stops'] as List? ?? const []))
            MgmtVisitStop.fromJson(Map<String, dynamic>.from(s as Map)),
        ],
      );
}
