import 'package:intl/intl.dart';

import '../utils/request_status.dart';

/// What an executive asked Management (or their RM / Head) to approve.
enum MyRequestKind {
  drop,
  infoChange,
  rename,
  signed,
  reopen,
  review,
  managementVisit;

  String get label => switch (this) {
        MyRequestKind.drop => 'Drop',
        MyRequestKind.infoChange => 'Info change',
        MyRequestKind.rename => 'Rename',
        MyRequestKind.signed => 'Project signed',
        MyRequestKind.reopen => 'Reopen',
        MyRequestKind.review => 'Property review',
        MyRequestKind.managementVisit => 'Management visit',
      };
}

/// One request the signed-in person sent, and where it stands.
class MyRequest {
  final MyRequestKind kind;
  final String leadId;

  /// What was asked: "Broker Name: Rajesh → Sathiya", "→ "Nemam 6.2 Acre…"".
  final String summary;
  final DateTime sentAt;
  final RequestState state;

  /// Who it is waiting with ("Management", an RM's name…) while waiting.
  final String waitingWith;
  final String decidedBy;
  final DateTime? decidedAt;

  /// Why it was rejected, when given.
  final String reason;

  const MyRequest({
    required this.kind,
    required this.leadId,
    required this.summary,
    required this.sentAt,
    required this.state,
    this.waitingWith = '',
    this.decidedBy = '',
    this.decidedAt,
    this.reason = '',
  });

  bool get isWaiting => state == RequestState.waiting;

  static final _day = DateFormat('d MMM');

  /// "Waiting for Management", "Approved by Management · 7 Dec",
  /// "Rejected by Management · 6 Dec", "Closed".
  String get statusLabel {
    final on = decidedAt == null ? '' : ' · ${_day.format(decidedAt!.toLocal())}';
    final by = decidedBy.trim().isEmpty ? '' : ' by ${decidedBy.trim()}';
    return switch (state) {
      RequestState.waiting =>
        'Waiting for ${waitingWith.trim().isEmpty ? 'approval' : waitingWith.trim()}',
      RequestState.approved => 'Approved$by$on',
      RequestState.rejected => 'Rejected$by$on',
      RequestState.closed => 'Closed$on',
    };
  }

  /// "Sent 5 Dec" / "Sent today".
  String sentLabel(DateTime now) {
    final d = DateTime(now.year, now.month, now.day)
        .difference(DateTime(sentAt.toLocal().year, sentAt.toLocal().month,
            sentAt.toLocal().day))
        .inDays;
    if (d <= 0) return 'Sent today';
    if (d == 1) return 'Sent yesterday';
    return 'Sent ${_day.format(sentAt.toLocal())}';
  }

  /// Waiting first (oldest waiting first — the longest wait on top), then
  /// decided, newest decision first.
  static int compare(MyRequest a, MyRequest b) {
    if (a.isWaiting != b.isWaiting) return a.isWaiting ? -1 : 1;
    if (a.isWaiting) return a.sentAt.compareTo(b.sentAt);
    return (b.decidedAt ?? b.sentAt).compareTo(a.decidedAt ?? a.sentAt);
  }
}
