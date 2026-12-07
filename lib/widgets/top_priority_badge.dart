import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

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
