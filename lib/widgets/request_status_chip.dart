import 'package:flutter/material.dart';

import '../models/app_notification.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';
import '../utils/request_status.dart';

/// "Waiting for approval" / "Approved by Management · 7 Dec, 2:05 pm" /
/// "Rejected by …" / "Closed" under a request notice. Nothing for other
/// notices.
class RequestStatusChip extends StatelessWidget {
  final AppNotification notification;
  const RequestStatusChip(this.notification, {super.key});

  @override
  Widget build(BuildContext context) {
    final state = RequestStatus.of(notification);
    if (state == null) return const SizedBox.shrink();
    return RequestStateChip(
        state: state, label: RequestStatus.label(notification));
  }
}

/// The coloured tag for a request's [state], with [label] as its text.
class RequestStateChip extends StatelessWidget {
  final RequestState state;
  final String label;
  const RequestStateChip({super.key, required this.state, required this.label});

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (state) {
      RequestState.waiting => (AppColors.warning, Icons.hourglass_top_rounded),
      RequestState.approved => (AppColors.success, Icons.check_circle_rounded),
      RequestState.rejected => (AppColors.error, Icons.cancel_rounded),
      RequestState.closed => (context.fomraTextSecondary, Icons.block_rounded),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 11.5, fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
