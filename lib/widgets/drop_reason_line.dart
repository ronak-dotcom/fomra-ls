import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// "Dropped: Price / Budget Mismatch" under a dropped lead in a list, so the
/// reason is seen without opening it.
class DropReasonLine extends StatelessWidget {
  final String reason;

  /// Smaller, for the lead list cards.
  final bool compact;

  const DropReasonLine({super.key, required this.reason, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final size = compact ? 12.0 : 12.5;
    return Row(
      key: const ValueKey('drop-reason'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(Icons.block_rounded,
              size: size + 1, color: AppColors.error),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              const TextSpan(
                  text: 'Dropped: ',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: reason),
            ]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w500,
              color: AppColors.error,
            ),
          ),
        ),
      ],
    );
  }
}
