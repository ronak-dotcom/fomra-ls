import 'package:flutter/material.dart';

import '../models/land_lead.dart';
import '../models/land_lead_meeting.dart';
import '../theme/app_theme.dart';

/// Whether the lead page offers "Mark as top priority" / "Remove".
/// Management: on any active site, either way. An executive who can edit
/// the lead: only to mark it, once the Land Owner or the Agreement Holder /
/// PoA has been met (as the meeting update's tick). Never on a dropped or
/// signed site.
bool canToggleTopPriority({
  required LandLead lead,
  required bool management,
  required bool canEdit,
  required Iterable<LandLeadMeeting> meetings,
}) {
  if (lead.status.isTerminal) return false;
  if (management) return true;
  if (!canEdit || lead.topPriority) return false;
  final met = LandMeetingStatusX.of(meetings);
  return met == LandMeetingStatus.ownerMet ||
      met == LandMeetingStatus.agreementHolderMet;
}

/// "★ Top priority" on a site the team ticked as a top priority.
class TopPriorityBadge extends StatelessWidget {
  /// Smaller, for list rows.
  final bool compact;
  const TopPriorityBadge({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    const color = Color(0xFFB7791F); // deep gold, readable on white and dark
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 8, vertical: compact ? 2 : 3),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: compact ? 11 : 14, color: color),
          const SizedBox(width: 2),
          Text(
            'Top priority',
            style: TextStyle(
              fontSize: compact ? 9.5 : 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
