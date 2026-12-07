import 'package:intl/intl.dart';

import '../models/app_notification.dart';

/// Where a request notice stands.
enum RequestState { waiting, approved, rejected, closed }

/// Request notices (someone is asked to approve / reject) and the notices
/// that tell people the result.
abstract final class RequestStatus {
  /// Titles of the notices that ask for a decision.
  static const requestPrefixes = [
    'Drop request · ',
    'Lead info change request',
    'Lead rename request',
    'Project Signed approval requested',
    'Request to reopen a dropped lead',
    'Property review to approve',
    'Management site visit requested',
    'Pending Approval · Management visit',
    'Monthly target · ',
  ];

  static bool isRequest(AppNotification n) {
    final t = n.title.trim();
    return requestPrefixes.any(t.startsWith);
  }

  static final _result = RegExp(r'\b(approved|rejected)\b|^lead reopened',
      caseSensitive: false);

  /// "Lead info change approved", "Drop request rejected", "Lead reopened"…
  static bool isResult(AppNotification n) =>
      !isRequest(n) && _result.hasMatch(n.title.trim());

  /// Requests and their results — the Approvals filter.
  static bool isApproval(AppNotification n) => isRequest(n) || isResult(n);

  /// Null for anything that is not a request.
  static RequestState? of(AppNotification n) {
    if (!isRequest(n)) return null;
    switch (n.outcome) {
      case 'approved':
        return RequestState.approved;
      case 'rejected':
        return RequestState.rejected;
      case 'closed':
        return RequestState.closed;
    }
    return n.resolvedAt == null ? RequestState.waiting : RequestState.closed;
  }

  static final _stamp = DateFormat('d MMM, h:mm a');

  /// "Waiting for approval", "Approved by Management · 7 Dec, 2:05 pm",
  /// "Rejected by Ravi · …", "Closed"; '' for anything that is not a request.
  static String label(AppNotification n) {
    final state = of(n);
    if (state == null) return '';
    final by = (n.resolvedBy ?? '').trim();
    final at = n.resolvedAt == null ? '' : ' · ${_stamp.format(n.resolvedAt!)}';
    return switch (state) {
      RequestState.waiting => 'Waiting for approval',
      RequestState.approved => 'Approved${by.isEmpty ? '' : ' by $by'}$at',
      RequestState.rejected => 'Rejected${by.isEmpty ? '' : ' by $by'}$at',
      RequestState.closed => 'Closed$at',
    };
  }
}
