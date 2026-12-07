import 'package:flutter/material.dart';

import '../models/my_request.dart';
import '../services/app_store.dart';
import '../services/my_requests_service.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';
import '../utils/request_status.dart';
import 'request_status_chip.dart';

IconData _iconOf(MyRequestKind k) => switch (k) {
      MyRequestKind.drop => Icons.do_not_disturb_on_outlined,
      MyRequestKind.infoChange => Icons.edit_note_rounded,
      MyRequestKind.rename => Icons.drive_file_rename_outline_rounded,
      MyRequestKind.signed => Icons.verified_outlined,
      MyRequestKind.reopen => Icons.replay_rounded,
      MyRequestKind.review => Icons.rate_review_outlined,
      MyRequestKind.managementVisit => Icons.directions_car_outlined,
    };

/// One request: what it is, for which lead, what was asked, when it was
/// sent, and where it stands.
class MyRequestTile extends StatelessWidget {
  final MyRequest request;

  /// Shows "Lead #126 · name" (off on the lead's own page).
  final bool showLead;
  final VoidCallback? onTap;

  const MyRequestTile(
      {super.key, required this.request, this.showLead = true, this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = request;
    final lead = AppStore.instance.displayNameForLeadId(r.leadId);
    final leadLabel = lead.startsWith('Lead #') ? lead : 'Lead #${r.leadId} · $lead';
    final reason = r.state == RequestState.rejected ? r.reason.trim() : '';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(_iconOf(r.kind), size: 18, color: AppColors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    showLead ? '${r.kind.label} · $leadLabel' : r.kind.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: context.fomraTextPrimary),
                  ),
                  if (r.summary.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      r.summary.trim(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12.5, color: context.fomraTextPrimary),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      RequestStateChip(state: r.state, label: r.statusLabel),
                      Text(
                        r.sentLabel(DateTime.now()),
                        style: TextStyle(
                            fontSize: 11.5, color: context.fomraTextSecondary),
                      ),
                    ],
                  ),
                  if (reason.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Reason: $reason',
                      style: TextStyle(fontSize: 12, color: AppColors.error),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Sent for approval": everything this person asked for — waiting on top,
/// then what was approved / rejected in the last 30 days.
Future<void> showMyRequestsSheet(
  BuildContext context, {
  List<MyRequest>? requests,
  void Function(String leadId)? onOpenLead,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.fomraSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (ctx, controller) => _MyRequestsList(
        controller: controller,
        initial: requests,
        onOpenLead: onOpenLead == null
            ? null
            : (id) {
                Navigator.of(ctx).pop();
                onOpenLead(id);
              },
      ),
    ),
  );
}

class _MyRequestsList extends StatefulWidget {
  final ScrollController controller;
  final List<MyRequest>? initial;
  final void Function(String leadId)? onOpenLead;

  const _MyRequestsList(
      {required this.controller, this.initial, this.onOpenLead});

  @override
  State<_MyRequestsList> createState() => _MyRequestsListState();
}

class _MyRequestsListState extends State<_MyRequestsList> {
  List<MyRequest>? _items;

  @override
  void initState() {
    super.initState();
    _items = widget.initial;
    _load();
  }

  Future<void> _load() async {
    final list = await MyRequestsService.load();
    if (mounted) setState(() => _items = list);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final waiting = items?.where((r) => r.isWaiting).toList() ?? const [];
    final decided = items?.where((r) => !r.isWaiting).toList() ?? const [];
    Widget header(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 2),
          child: Text(text,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                  color: context.fomraTextSecondary)),
        );
    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: context.fomraBorder,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('Sent for approval',
            style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: context.fomraTextPrimary)),
        const SizedBox(height: 2),
        Text(
          'What you asked Management to approve, and where it stands',
          style: TextStyle(fontSize: 12.5, color: context.fomraTextSecondary),
        ),
        if (items == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text('Nothing sent for approval in the last 30 days.',
                  style: TextStyle(color: context.fomraTextSecondary)),
            ),
          )
        else ...[
          header('WAITING (${waiting.length})'),
          if (waiting.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Nothing waiting — all your requests are decided.',
                  style: TextStyle(
                      fontSize: 12.5, color: context.fomraTextSecondary)),
            ),
          for (final r in waiting)
            MyRequestTile(
              request: r,
              onTap: widget.onOpenLead == null || r.leadId.isEmpty
                  ? null
                  : () => widget.onOpenLead!(r.leadId),
            ),
          if (decided.isNotEmpty) ...[
            header('DECIDED IN THE LAST 30 DAYS (${decided.length})'),
            for (final r in decided)
              MyRequestTile(
                request: r,
                onTap: widget.onOpenLead == null || r.leadId.isEmpty
                    ? null
                    : () => widget.onOpenLead!(r.leadId),
              ),
          ],
        ],
      ],
    );
  }
}

/// On a lead's page, for the person who asked: their requests on this lead
/// still waiting for a decision. Nothing when none are waiting.
class MyWaitingRequestsBanner extends StatefulWidget {
  final String leadId;

  /// Space above the banner, only when it shows.
  final double topGap;
  const MyWaitingRequestsBanner(
      {super.key, required this.leadId, this.topGap = 0});

  @override
  State<MyWaitingRequestsBanner> createState() =>
      _MyWaitingRequestsBannerState();
}

class _MyWaitingRequestsBannerState extends State<MyWaitingRequestsBanner> {
  List<MyRequest> _waiting = const [];

  @override
  void initState() {
    super.initState();
    MyRequestsService.changed.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    MyRequestsService.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final list = await MyRequestsService.load(leadId: widget.leadId);
    if (!mounted) return;
    setState(() => _waiting = [
          for (final r in list)
            if (r.isWaiting) r
        ]);
  }

  @override
  Widget build(BuildContext context) {
    if (_waiting.isEmpty) return const SizedBox.shrink();
    final color = AppColors.warning;
    final banner = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.hourglass_top_rounded, size: 16, color: color),
            const SizedBox(width: 6),
            Text(
              _waiting.length == 1
                  ? 'Sent for approval — waiting'
                  : 'Sent for approval — ${_waiting.length} waiting',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: context.fomraTextPrimary),
            ),
          ]),
          for (final r in _waiting) MyRequestTile(request: r, showLead: false),
        ],
      ),
    );
    return widget.topGap <= 0
        ? banner
        : Padding(padding: EdgeInsets.only(top: widget.topGap), child: banner);
  }
}
