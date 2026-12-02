import 'package:flutter/material.dart';

import 'package:intl/intl.dart';

import '../services/offline_lead_cache.dart';
import '../services/offline_sync_service.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';
import 'offline_outbox_sheet.dart';

/// Compact banner showing offline / pending-sync status.
class OfflineStatusBanner extends StatelessWidget {
  const OfflineStatusBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(
          [OfflineSyncService.instance, OfflineLeadCache.instance]),
      builder: (context, _) {
        final sync = OfflineSyncService.instance;
        final savedFrom = OfflineLeadCache.instance.showingSavedFrom;
        if (sync.isOnline &&
            sync.pendingCount == 0 &&
            sync.failedCount == 0 &&
            !sync.isSyncing &&
            savedFrom == null) {
          return const SizedBox.shrink();
        }
        final leadsNote = savedFrom == null
            ? ''
            : ' · leads as saved ${DateFormat('d MMM, h:mm a').format(savedFrom)}';

        final offline = !sync.isOnline;
        // Something keeps failing (not just waiting for signal): say so,
        // plainly, so it isn't left unseen. It keeps retrying, and the
        // reason is in the error log.
        final failed = sync.failedCount > 0 && !sync.isSyncing;
        final color = failed
            ? AppColors.error
            : offline
                ? AppColors.warning
                : (sync.isSyncing ? AppColors.info : AppColors.primary);
        final n = sync.pendingCount;
        final text = failed
            ? "${sync.failedCount} entr${sync.failedCount == 1 ? 'y' : 'ies'} "
                "made offline couldn't be saved — tap to see why"
            : offline
                ? (n == 0
                    ? 'No signal$leadsNote'
                    : 'No signal · $n saved on this phone, will upload '
                        'automatically$leadsNote')
                : sync.isSyncing
                    ? 'Uploading saved field data…'
                    : n > 0
                        ? '$n saved on this phone, uploading…'
                        : 'Weak signal$leadsNote';

        return Material(
          color: color.withValues(alpha: 0.12),
          child: InkWell(
            // The list of what is kept on the phone, and why anything
            // couldn't be saved.
            onTap: () => showOfflineOutbox(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    failed
                        ? Icons.error_outline_rounded
                        : offline
                            ? Icons.cloud_off_rounded
                            : Icons.cloud_sync_rounded,
                    size: 18,
                    color: color,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.fomraTextPrimary,
                      ),
                    ),
                  ),
                  if (n > 0 || failed)
                    Text(
                      'See list',
                      style: TextStyle(fontSize: 11, color: color),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
