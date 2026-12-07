import 'package:flutter/material.dart';

import '../../models/lead_follow_up.dart';
import '../../models/lead_review.dart';
import '../../services/app_store.dart';
import '../../services/auth_service.dart';
import '../../services/lead_review_service.dart';
import '../../services/review_note_catalog_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_theme_context.dart';
import '../../widgets/ui/app_components.dart';
import '../../widgets/ui/app_feedback.dart';
import '../../widgets/dictation_bar.dart';
import '../../services/offline_queue_store.dart';
import '../../services/offline_sync_service.dart';
import '../../utils/uuid.dart';

/// Opens the Property Review window for a lead: record a review (never on a
/// locked lead) and see the review history. An RM / Head / Management review
/// counts straight away; an executive's is sent to them for approval, and
/// they approve or reject it here. Resolves to true when anything changed.
Future<bool> showPropertyReviewDialog(
  BuildContext context,
  String leadId, {
  bool canRecord = true,
}) async {
  final saved = await showFomraDialog<bool>(
    context: context,
    builder: (_) => _PropertyReviewDialog(
      leadId: leadId,
      canRecord: canRecord,
    ),
  );
  return saved ?? false;
}

/// Asks why an executive's review is rejected (required). Null: cancelled.
Future<String?> askReviewRejectReason(BuildContext context,
    {String title = 'Reject this review?'}) async {
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        decoration: const InputDecoration(
          labelText: 'Reason (sent to the executive)',
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: () {
            if (ctrl.text.trim().isEmpty) return;
            Navigator.pop(ctx, true);
          },
          child: const Text('Reject'),
        ),
      ],
    ),
  );
  final reason = ctrl.text.trim();
  ctrl.dispose();
  return ok == true ? reason : null;
}

class _PropertyReviewDialog extends StatefulWidget {
  final String leadId;
  final bool canRecord;
  const _PropertyReviewDialog({required this.leadId, required this.canRecord});

  @override
  State<_PropertyReviewDialog> createState() => _PropertyReviewDialogState();
}

class _PropertyReviewDialogState extends State<_PropertyReviewDialog> {
  final _notesCtrl = TextEditingController();
  DateTime? _nextDate;

  /// The standard note picked (its id), [_other] to type one, or null.
  String? _choice;
  static const _other = '__other__';

  ReviewNoteCatalogService get _notes => ReviewNoteCatalogService.instance;

  void _rebuild() {
    if (mounted) setState(() {});
  }

  List<LeadReview> _history = const [];
  bool _loading = true;
  bool _saving = false;
  bool _savedAny = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _notes.addListener(_rebuild);
    _notes.load();
    _load();
  }

  @override
  void dispose() {
    _notes.removeListener(_rebuild);
    _notesCtrl.dispose();
    super.dispose();
  }

  void _pick(String? id) {
    setState(() {
      _choice = id;
      _error = null;
      if (id == null || id == _other) {
        _notesCtrl.clear();
      } else {
        _notesCtrl.text =
            _notes.all.where((o) => o.id == id).firstOrNull?.label ?? '';
      }
    });
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await LeadReviewService.getForLead(widget.leadId);
    if (!mounted) return;
    setState(() {
      _history = list;
      _loading = false;
    });
  }

  Future<void> _pickNextDate() async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextDate ?? DateTime(now.year, now.month, now.day + 7),
      firstDate: tomorrow,
      lastDate: DateTime(now.year + 2),
      helpText: 'Next review date',
    );
    if (picked != null) {
      setState(() {
        _nextDate = picked;
        _error = null;
      });
    }
  }

  void _quickPick(int days) {
    final now = DateTime.now();
    setState(() {
      _nextDate = DateTime(now.year, now.month, now.day + days);
      _error = null;
    });
  }

  /// Fixed before the first try, so a save repeated after a dropped signal
  /// is not recorded twice.
  late final String _reviewId = newUuid();

  Future<void> _save() async {
    if (_notesCtrl.text.trim().isEmpty) {
      setState(() => _error = _choice == _other
          ? 'Type the review note.'
          : 'Pick a review note.');
      return;
    }
    // Every review sets the next one; only dropping the lead ends the
    // review cycle (the database enforces this too).
    if (_nextDate == null) {
      setState(() => _error = 'Pick the next review date.');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final reviewedAt = DateTime.now();
      LeadReview? saved;
      final savedNow = await OfflineSyncService.instance.runOrQueue(
        type: OfflineOpType.review,
        label: 'Property review · '
            '${AppStore.instance.displayNameForLeadId(widget.leadId)}',
        payload: {
          'lead_id': widget.leadId,
          'id': _reviewId,
          'notes': _notesCtrl.text,
          'next_review_date': _nextDate!.toIso8601String(),
          'reviewed_at': reviewedAt.toUtc().toIso8601String(),
        },
        online: () async {
          saved = await LeadReviewService.create(
            leadId: widget.leadId,
            notes: _notesCtrl.text,
            nextReviewDate: _nextDate,
            id: _reviewId,
            reviewedAt: reviewedAt,
          );
        },
      );
      if (!mounted) return;
      _savedAny = true;
      if (!savedNow) {
        AppFeedback.warning(context,
            'No signal — review saved on this phone. It will upload automatically.');
      } else {
        AppFeedback.success(
          context,
          saved?.isPending ?? false
              ? 'Sent for approval to your RM / Head / Management.'
              : 'Reviewed. Next review on ${LeadFollowUp.formatDate(_nextDate!)}.',
        );
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not save: ${OfflineSyncService.reasonOf(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: fomraDialogInset(context),
      backgroundColor: context.fomraSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: ConstrainedBox(
        constraints:
            fomraDialogConstraints(context, maxWidth: 480, maxHeight: 740),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.canRecord && _myPending != null) ...[
                        _waitingNote(context, _myPending!),
                        const SizedBox(height: 14),
                      ] else if (widget.canRecord) ...[
                        _form(context),
                        const SizedBox(height: 18),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                      ],
                      _historySection(context),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// My own review on this lead that is still waiting (executives).
  LeadReview? get _myPending {
    if (LeadReviewService.canReview) return null;
    final me = (AuthService.instance.currentUser?.email ?? '').trim().toLowerCase();
    for (final r in _history) {
      if (r.isPending && r.reviewedByEmail == me) return r;
    }
    return null;
  }

  Widget _waitingNote(BuildContext context, LeadReview r) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Icon(Icons.hourglass_top_rounded,
              size: 18, color: AppColors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Your review from ${r.reviewedLabel} is waiting for approval. '
              'You can send another once it is approved or rejected.',
              style: TextStyle(fontSize: 12.5, color: context.fomraTextPrimary),
            ),
          ),
        ]),
      );

  Future<void> _decide(LeadReview r, bool approve) async {
    String reason = '';
    if (!approve) {
      final why = await askReviewRejectReason(context);
      if (why == null) return;
      reason = why;
    }
    try {
      await LeadReviewService.decide(r, approve: approve, reason: reason);
      if (!mounted) return;
      _savedAny = true;
      AppFeedback.success(context,
          approve ? 'Review approved.' : 'Review rejected; ${r.reviewedBy} is told why.');
      await _load();
    } catch (e) {
      if (mounted) AppFeedback.error(context, '$e'.replaceFirst('Exception: ', ''));
    }
  }

  Widget _header(BuildContext context) => Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.purple.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.fact_check_outlined,
                color: AppColors.purple, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Property Review',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.fomraTextPrimary)),
                Text(AppStore.instance.displayNameForLeadId(widget.leadId),
                    style: TextStyle(
                        fontSize: 12, color: context.fomraTextSecondary)),
              ],
            ),
          ),
          IconButton(
            onPressed:
                _saving ? null : () => Navigator.pop(context, _savedAny),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      );

  Widget _form(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: context.fomraBorder),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Reviewing as ${LeadReviewService.currentReviewerRole} · '
          '${LeadFollowUp.formatDateTime(DateTime.now())}',
          style: TextStyle(fontSize: 11.5, color: context.fomraTextSecondary),
        ),
        if (!LeadReviewService.canReview) ...[
          const SizedBox(height: 4),
          Text(
            'Your review goes to your RM / Head / Management for approval.',
            style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.warning),
          ),
        ],
        const SizedBox(height: 10),
        // Pick a standard note (kept by management in Settings), or Other
        // to type one.
        DropdownButtonFormField<String>(
          key: const ValueKey('review-note-choice'),
          initialValue: _choice,
          isExpanded: true,
          hint: const Text('Pick a review note'),
          decoration: InputDecoration(
            labelText: 'Review note',
            isDense: true,
            filled: true,
            fillColor: context.fomraSurfaceVar.withValues(alpha: 0.5),
            border: border,
            enabledBorder: border,
          ),
          items: [
            for (final o in _notes.current)
              DropdownMenuItem(
                value: o.id,
                child: Text(o.label, overflow: TextOverflow.ellipsis),
              ),
            const DropdownMenuItem(
              value: _other,
              child: Text('Other — type a note'),
            ),
          ],
          onChanged: _pick,
        ),
        if (_choice == _other) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _notesCtrl,
            autofocus: true,
            minLines: 2,
            maxLines: 10,
            maxLength: kNotesMaxLength,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: 'Your note',
              hintText: 'e.g. Checked documents and pricing; push for owner '
                  'meeting this week',
              alignLabelWithHint: true,
              isDense: true,
              filled: true,
              fillColor: context.fomraSurfaceVar.withValues(alpha: 0.5),
              border: border,
              enabledBorder: border,
            ),
          ),
          DictationBar(controller: _notesCtrl),
        ],
        const SizedBox(height: 12),
        InkWell(
          onTap: _pickNextDate,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: context.fomraSurfaceVar.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.fomraBorder),
            ),
            child: Row(children: [
              Icon(Icons.event_repeat_outlined,
                  size: 16, color: AppColors.purple),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Next Review Date *',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: context.fomraTextSecondary)),
                    const SizedBox(height: 3),
                    Text(
                      _nextDate == null
                          ? 'Select date'
                          : LeadFollowUp.formatDate(_nextDate!),
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _nextDate == null
                              ? context.fomraTextSecondary
                              : context.fomraTextPrimary),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (label, days) in const [
              ('1 week', 7),
              ('2 weeks', 14),
              ('1 month', 30),
            ])
              ActionChip(
                label: Text(label, style: const TextStyle(fontSize: 11.5)),
                visualDensity: VisualDensity.compact,
                onPressed: () => _quickPick(days),
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!,
              style: TextStyle(fontSize: 12, color: AppColors.error)),
        ] else if (_nextDate == null) ...[
          const SizedBox(height: 8),
          Text(
            'Pick when this property should be reviewed next. The review '
            'cycle only ends when the property is dropped.',
            style: TextStyle(fontSize: 11.5, color: context.fomraTextSecondary),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed:
                  _saving ? null : () => Navigator.pop(context, _savedAny),
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              key: const ValueKey('review-save'),
              onPressed: _saving || _nextDate == null ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Icon(
                      LeadReviewService.canReview
                          ? Icons.task_alt_rounded
                          : Icons.send_rounded,
                      size: 18),
              label: Text(_saving
                  ? 'Saving…'
                  : LeadReviewService.canReview
                      ? 'Mark Reviewed'
                      : 'Send for approval'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.purple),
            ),
          ],
        ),
      ],
    );
  }

  Widget _historySection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Review history',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: context.fomraTextPrimary)),
        const SizedBox(height: 8),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_history.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('This property has not been reviewed yet.',
                style: TextStyle(
                    fontSize: 12.5, color: context.fomraTextSecondary)),
          )
        else
          for (final r in _history) ...[
            _historyRow(context, r),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _historyRow(BuildContext context, LeadReview r) {
    final who = [
      if (r.reviewedBy.trim().isNotEmpty) r.reviewedBy.trim(),
      if (r.reviewerRole.trim().isNotEmpty) r.reviewerRole.trim(),
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.fomraSurfaceVar.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.fomraBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(r.reviewedLabel,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextPrimary)),
            ),
            if (!r.isApproved) _statusChip(r.status),
          ]),
          if (who.isNotEmpty)
            Text(who,
                style: TextStyle(
                    fontSize: 11.5, color: context.fomraTextSecondary)),
          if (r.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(r.notes.trim(),
                style: TextStyle(
                    fontSize: 12.5, color: context.fomraTextPrimary)),
          ],
          if (r.nextReviewLabel != null) ...[
            const SizedBox(height: 6),
            Row(children: [
              Icon(Icons.event_repeat_outlined,
                  size: 13, color: AppColors.purple),
              const SizedBox(width: 4),
              Text('Next review: ${r.nextReviewLabel}',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextSecondary)),
            ]),
          ],
          if (r.wasApprovedByOther) ...[
            const SizedBox(height: 6),
            Text('Approved by ${r.decidedBy} · ${r.decidedLabel ?? ''}',
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.success)),
          ],
          if (r.isRejected) ...[
            const SizedBox(height: 6),
            Text(
              'Rejected by ${r.decidedBy}'
              '${r.rejectReason.trim().isEmpty ? '' : ': ${r.rejectReason.trim()}'}',
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.error),
            ),
          ],
          if (LeadReviewService.canDecide(r)) ...[
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              OutlinedButton(
                onPressed: () => _decide(r, false),
                style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    visualDensity: VisualDensity.compact),
                child: const Text('Reject'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _decide(r, true),
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.success,
                    visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Approve'),
              ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(ReviewStatus s) {
    final color = s == ReviewStatus.pending ? AppColors.warning : AppColors.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(s.label,
          style: TextStyle(
              fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

/// Compact card on Lead Detail showing the latest property review — when it
/// was reviewed, by whom, the note, and when the next review is due (with an
/// Overdue / Due today flag). Tapping opens the review dialog.
class PropertyReviewCard extends StatefulWidget {
  /// The latest approved review.
  final LeadReview? latest;

  /// An executive's review waiting for approval, if any.
  final LeadReview? pending;
  final int reviewCount;

  /// Whether the current user may record a review here (RM / Head /
  /// Management on an unlocked lead).
  final bool canRecord;
  final VoidCallback onOpen;

  /// Phones: start as one line (last / next review); tap for the details.
  final bool collapsible;

  const PropertyReviewCard({
    super.key,
    required this.latest,
    this.pending,
    required this.reviewCount,
    required this.canRecord,
    required this.onOpen,
    this.collapsible = false,
  });

  @override
  State<PropertyReviewCard> createState() => _PropertyReviewCardState();
}

class _PropertyReviewCardState extends State<PropertyReviewCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.latest;
    final canRecord = widget.canRecord;
    final reviewCount = widget.reviewCount;
    final onOpen = widget.onOpen;
    final collapsed = widget.collapsible && !_expanded;
    final card = Container(
      decoration: BoxDecoration(
        color: context.fomraSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.fomraBorder),
        boxShadow: context.fomraCardShadow,
      ),
      padding: const EdgeInsets.fromLTRB(14, 11, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.fact_check_outlined,
                  size: 15, color: AppColors.purple),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Property Review',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary,
                  ),
                ),
              ),
              if (r != null) _dueBadge(r),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: onOpen,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: AppColors.purple,
                  // From the theme so it keeps the app font (Inter).
                  textStyle: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                icon: Icon(
                    canRecord ? Icons.task_alt_rounded : Icons.history_rounded,
                    size: 16),
                label: Text(canRecord
                    ? 'Review'
                    : (reviewCount > 0 ? 'History ($reviewCount)' : 'History')),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (widget.pending != null) ...[
            Row(children: [
              Icon(Icons.hourglass_top_rounded,
                  size: 14, color: AppColors.warning),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  LeadReviewService.canDecide(widget.pending!)
                      ? 'Review by ${widget.pending!.reviewedBy} waiting for '
                          'your approval · tap Review'
                      : 'Review by ${widget.pending!.reviewedBy} waiting for '
                          'approval',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.warning),
                ),
              ),
            ]),
            const SizedBox(height: 6),
          ],
          if (collapsed)
            Row(children: [
              Expanded(
                child: Text(
                  r == null
                      ? 'Not reviewed yet'
                      : 'Last ${r.reviewedLabel} · Next '
                          '${r.nextReviewLabel ?? 'not scheduled'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.fomraTextSecondary,
                  ),
                ),
              ),
              if (r != null)
                Icon(Icons.expand_more_rounded,
                    size: 20, color: context.fomraTextTertiary),
            ])
          else if (r == null)
            Text(
              !canRecord
                  ? 'Not reviewed yet by the Reporting Manager / Management.'
                  : LeadReviewService.canReview
                      ? 'Not reviewed yet. Tap Review to record your review and '
                          'set the next review date.'
                      : 'Not reviewed yet. Tap Review to send your review to '
                          'your RM / Head / Management for approval.',
              style:
                  TextStyle(fontSize: 12, color: context.fomraTextSecondary),
            )
          else ...[
            _row(
              context,
              'Last reviewed',
              [
                r.reviewedLabel,
                if (r.reviewedBy.trim().isNotEmpty) 'by ${r.reviewedBy.trim()}',
                if (r.reviewerRole.trim().isNotEmpty)
                  '(${r.reviewerRole.trim()})',
              ].join(' '),
            ),
            const SizedBox(height: 6),
            _row(context, 'Next review', r.nextReviewLabel ?? 'Not scheduled'),
            if (r.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              _row(context, 'Note', r.notes.trim()),
            ],
            if (canRecord && reviewCount > 1) ...[
              const SizedBox(height: 4),
              Text('$reviewCount reviews in history',
                  style: TextStyle(
                      fontSize: 10.5, color: context.fomraTextSecondary)),
            ],
          ],
        ],
      ),
    );
    if (!widget.collapsible || r == null) return card;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _expanded = !_expanded),
      child: card,
    );
  }

  Widget _row(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: context.fomraTextSecondary)),
        const SizedBox(height: 2),
        Text(value,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.fomraTextPrimary)),
      ],
    );
  }

  Widget _dueBadge(LeadReview r) {
    final days = r.daysUntilNext;
    if (days == null) return const SizedBox.shrink();
    final (String text, Color color) = r.isOverdue
        ? ('Overdue ${-days}d', AppColors.error)
        : r.isDueToday
            ? ('Due today', AppColors.warning)
            : ('In ${days}d', AppColors.success);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
    );
  }
}
