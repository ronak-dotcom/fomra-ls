import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/offline_queue_store.dart';
import '../services/offline_sync_service.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';

/// What is kept on this phone: waiting for signal, or refused when it
/// uploaded (with the reason, to try again or discard).
Future<void> showOfflineOutbox(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.fomraSurface,
      builder: (_) => const _OutboxSheet(),
    );

class _OutboxSheet extends StatefulWidget {
  const _OutboxSheet();

  @override
  State<_OutboxSheet> createState() => _OutboxSheetState();
}

class _OutboxSheetState extends State<_OutboxSheet> {
  List<OfflineOp> _ops = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    OfflineSyncService.instance.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    OfflineSyncService.instance.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final ops = await OfflineSyncService.instance.queued();
    if (!mounted) return;
    setState(() {
      _ops = ops;
      _loading = false;
    });
  }

  Future<void> _discard(OfflineOp op) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this entry?'),
        content: Text('"${op.label}" will not be saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard')),
        ],
      ),
    );
    if (ok == true) await OfflineSyncService.instance.discard(op.id);
  }

  @override
  Widget build(BuildContext context) {
    final sync = OfflineSyncService.instance;
    final refused = [for (final o in _ops) if (o.refused) o];
    final waiting = [for (final o in _ops) if (!o.refused) o];
    final when = DateFormat('d MMM, h:mm a');
    Widget row(OfflineOp op) => Container(
          key: ValueKey('outbox-${op.id}'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          decoration: BoxDecoration(
            border: Border.all(
                color: op.refused
                    ? AppColors.error.withValues(alpha: 0.4)
                    : context.fomraBorder),
            borderRadius: BorderRadius.circular(AppColors.radiusSm),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(op.label,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextPrimary)),
              const SizedBox(height: 2),
              Text(
                'Saved ${when.format(op.createdAt.toLocal())}'
                '${op.blobIds.isEmpty ? '' : ' · ${op.blobIds.length} file${op.blobIds.length == 1 ? '' : 's'}'}',
                style: TextStyle(fontSize: 12, color: context.fomraTextSecondary),
              ),
              if (op.refused) ...[
                const SizedBox(height: 6),
                Text("Couldn't be saved: ${op.lastError ?? 'unknown reason'}",
                    style: TextStyle(fontSize: 12.5, color: AppColors.error)),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => _discard(op),
                      child: const Text('Discard'),
                    ),
                    const SizedBox(width: 4),
                    OutlinedButton(
                      onPressed: () => sync.retry(op.id),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );

    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Icon(Icons.cloud_queue_rounded, color: context.fomraTextSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Saved on this phone',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: context.fomraTextPrimary)),
                ),
                if (sync.isOnline && waiting.isNotEmpty)
                  FilledButton.icon(
                    onPressed: sync.isSyncing ? null : sync.syncNow,
                    icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text(sync.isSyncing ? 'Uploading…' : 'Upload now'),
                  ),
              ]),
              const SizedBox(height: 4),
              Text(
                sync.isOnline
                    ? 'Entries made with no signal upload by themselves, oldest first.'
                    : 'No signal. These upload by themselves when signal returns.',
                style: TextStyle(fontSize: 12.5, color: context.fomraTextSecondary),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _ops.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Text('Everything is uploaded.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: context.fomraTextSecondary)),
                          )
                        : ListView(
                            shrinkWrap: true,
                            children: [
                              if (refused.isNotEmpty) ...[
                                Text("COULDN'T BE SAVED · ${refused.length}",
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.5,
                                        color: AppColors.error)),
                                const SizedBox(height: 4),
                                Text(
                                  'Management has been told. Fix the cause and '
                                  'try again, or discard.',
                                  style: TextStyle(
                                      fontSize: 12, color: context.fomraTextSecondary),
                                ),
                                const SizedBox(height: 8),
                                for (final o in refused) row(o),
                                const SizedBox(height: 10),
                              ],
                              if (waiting.isNotEmpty) ...[
                                Text('WAITING TO UPLOAD · ${waiting.length}',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.5,
                                        color: context.fomraTextSecondary)),
                                const SizedBox(height: 8),
                                for (final o in waiting) row(o),
                              ],
                            ],
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
