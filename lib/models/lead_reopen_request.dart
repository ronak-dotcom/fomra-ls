import 'land_lead.dart';
import 'lead_follow_up.dart';

/// An executive's request to reopen a dropped lead, decided by their RM,
/// their Head or Management.
class LeadReopenRequest {
  final String id;
  final String leadId;
  final LeadStatus targetStatus;
  final String reason;
  final String requestedByName;
  final String requestedByEmail;
  final DateTime requestedAt;

  /// pending | approved | rejected
  final String status;
  final String decidedBy;
  final DateTime? decidedAt;
  final String rejectReason;

  const LeadReopenRequest({
    required this.id,
    required this.leadId,
    required this.targetStatus,
    required this.reason,
    required this.requestedByName,
    required this.requestedByEmail,
    required this.requestedAt,
    this.status = 'pending',
    this.decidedBy = '',
    this.decidedAt,
    this.rejectReason = '',
  });

  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';

  String get requestedLabel => LeadFollowUp.formatDateTime(requestedAt);

  static LeadStatus _status(String? name) => LeadStatus.values.firstWhere(
        (s) => s.name == name,
        orElse: () => LeadStatus.prospectMeetingPending,
      );

  factory LeadReopenRequest.fromJson(Map<String, dynamic> j) =>
      LeadReopenRequest(
        id: j['id'].toString(),
        leadId: (j['lead_id'] as String? ?? '').trim(),
        targetStatus: _status(j['target_status'] as String?),
        reason: j['reason'] as String? ?? '',
        requestedByName: j['requested_by_name'] as String? ?? '',
        requestedByEmail:
            (j['requested_by_email'] as String? ?? '').trim().toLowerCase(),
        requestedAt:
            DateTime.tryParse(j['requested_at'] as String? ?? '')?.toLocal() ??
                DateTime.now(),
        status: j['status'] as String? ?? 'pending',
        decidedBy: j['decided_by'] as String? ?? '',
        decidedAt: DateTime.tryParse(j['decided_at'] as String? ?? '')?.toLocal(),
        rejectReason: j['reject_reason'] as String? ?? '',
      );
}
