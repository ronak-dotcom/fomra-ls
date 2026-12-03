import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../widgets/ui/app_components.dart';

import '../../models/land_lead_site_visit.dart';
import '../../models/red_flags.dart';
import '../../services/app_store.dart';
import '../../services/auth_service.dart';
import '../../services/land_lead_service.dart';
import '../../services/land_lead_site_visit_service.dart';
import '../../services/offline_queue_store.dart';
import '../../services/offline_sync_service.dart';
import '../../services/red_flag_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_theme_context.dart';
import '../../utils/photo_shrink.dart';
import '../../utils/uuid.dart';
import '../../widgets/separate_date_time_fields.dart';
import '../../widgets/red_flags.dart';
import '../../widgets/site_photo_picker.dart';
import '../../widgets/ui/app_feedback.dart';
import '../../widgets/ui/dialog_error_banner.dart';

class SiteVisitDialog extends StatefulWidget {
  final String leadId;
  final LandLeadSiteVisitType visitType;
  final VoidCallback? onVisitDone;
  final bool readOnly;

  /// Site photos the lead already has (a lead holds [kMaxSitePhotos]).
  final int existingPhotos;

  /// The lead's photo list once photos taken on this visit are saved.
  final ValueChanged<List<String>>? onPhotosAdded;

  const SiteVisitDialog({
    super.key,
    required this.leadId,
    this.visitType = LandLeadSiteVisitType.employee,
    this.onVisitDone,
    this.readOnly = false,
    this.existingPhotos = 0,
    this.onPhotosAdded,
  });

  const SiteVisitDialog.management({
    super.key,
    required this.leadId,
    this.onVisitDone,
    this.readOnly = false,
    this.existingPhotos = 0,
    this.onPhotosAdded,
  }) : visitType = LandLeadSiteVisitType.management;

  @override
  State<SiteVisitDialog> createState() => _SiteVisitDialogState();
}

class _SiteVisitDialogState extends State<SiteVisitDialog> {
  late DateTime _visitedAt = DateTime.now();
  bool _saving = false;
  String? _formError;
  bool _loading = true;
  List<LandLeadSiteVisit> _visits = [];

  /// Photos taken on this visit, shrunk and ready to upload.
  final List<Uint8List> _photos = [];
  bool _preparingPhoto = false;

  /// The visit is saved; only the photos are left to upload (a retry after
  /// a weak signal must not log the visit twice).
  bool _visitSaved = false;
  bool _flagsSaved = false;
  String? _saveStatus;

  /// Burial ground / wine shop / garbage / HT line within 100 m: required.
  final RedFlagReplies _near = RedFlagReplies();

  int get _photoRoom =>
      (kMaxSitePhotos - widget.existingPhotos - _photos.length)
          .clamp(0, kMaxSitePhotos);

  bool get _isManagement =>
      widget.visitType == LandLeadSiteVisitType.management;

  String get _title =>
      _isManagement ? 'Management site visit' : 'Site visit';

  IconData get _headerIcon => _isManagement
      ? Icons.apartment_outlined
      : Icons.location_on_outlined;

  String get _doneLabel => _isManagement
      ? 'Management site visited'
      : 'Site visit done';

  String get _successMessage => _isManagement
      ? 'Management site visit recorded'
      : 'Site visit marked as done';

  String get _previousLabel => widget.readOnly
      ? 'Visit history'
      : _isManagement
          ? 'Previous management visits'
          : 'Previous site visits';

  @override
  void initState() {
    super.initState();
    _loadVisits();
  }

  @override
  void dispose() {
    _near.dispose();
    super.dispose();
  }

  Future<void> _loadVisits() async {
    try {
      final visits = await LandLeadSiteVisitService.getForLead(
        widget.leadId,
        visitType: widget.visitType,
      );
      if (mounted) setState(() => _visits = visits);
    } catch (_) {
      // Table may not exist yet.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editDate() async {
    final updated = await pickLogDate(context, _visitedAt);
    if (updated == null || !mounted) return;
    setState(() => _visitedAt = updated);
  }

  Future<void> _editTime() async {
    final updated = await pickLogTime(context, _visitedAt);
    if (updated == null || !mounted) return;
    setState(() => _visitedAt = updated);
  }

  Future<void> _addPhoto() async {
    if (_photoRoom == 0 || _preparingPhoto) return;
    try {
      final picked = await pickSitePhoto(context);
      if (picked == null || !mounted) return;
      setState(() => _preparingPhoto = true);
      final shrunk = await shrinkPhoto(picked.bytes);
      if (!mounted) return;
      setState(() => _photos.add(shrunk));
    } catch (e) {
      if (mounted) {
        setState(() => _formError =
            'Could not add the photo: ${e.toString().replaceFirst('Exception: ', '')}');
      }
    } finally {
      if (mounted) setState(() => _preparingPhoto = false);
    }
  }

  /// The visit's id, fixed before the first try, so a save repeated after
  /// a dropped signal (now or from the phone's queue) is not made twice.
  late final String _visitId = newUuid();

  Future<void> _markDone() async {
    if (_saving || _preparingPhoto) return;
    if (!_visitSaved && !_near.complete) {
      _near.flagMissing();
      setState(() => _formError =
          'Answer what is near the land (Yes or No for each of the four).');
      return;
    }

    setState(() {
      _formError = null;
      _saving = true;
      _saveStatus = null;
    });
    final photos = List.of(_photos);
    final flags = _near.toAnswers(leadId: widget.leadId, at: _visitedAt);
    try {
      final savedNow = await OfflineSyncService.instance.runOrQueue(
        type: OfflineOpType.siteVisit,
        label: '$_title · ${AppStore.instance.displayNameForLeadId(widget.leadId)}'
            '${photos.isEmpty ? '' : ' · ${photos.length} photo${photos.length == 1 ? '' : 's'}'}',
        payload: {
          'lead_id': widget.leadId,
          'id': _visitId,
          'visited_at': _visitedAt.toUtc().toIso8601String(),
          'visit_type': widget.visitType.name,
          'photo_tag': _visitId,
          'red_flags': [for (final a in flags) a.toRow()],
        },
        photos: photos,
        timeout: const Duration(seconds: 90),
        online: () async {
          if (!_visitSaved) {
            await LandLeadSiteVisitService.markDone(
              leadId: widget.leadId,
              visitedAt: _visitedAt,
              visitType: widget.visitType,
              id: _visitId,
            );
            _visitSaved = true;
            widget.onVisitDone?.call();
          }
          if (!_flagsSaved) {
            await RedFlagService.saveAnswers(flags);
            _flagsSaved = true;
          }
          if (photos.isNotEmpty) {
            final urls = await LandLeadService.addSitePhotos(
              widget.leadId,
              photos,
              maxPhotos: kMaxSitePhotos,
              nameTag: _visitId,
              onProgress: (s) {
                if (mounted) setState(() => _saveStatus = s);
              },
            );
            _photos.clear();
            widget.onPhotosAdded?.call(urls);
          }
        },
      );
      if (!mounted) return;
      final redNow = flags.where((a) => a.present).toList();
      if (!savedNow) {
        // Kept on the phone; it uploads by itself when signal returns.
        if (!_visitSaved) widget.onVisitDone?.call();
        AppFeedback.warning(
          context,
          'No signal — ${_title.toLowerCase()} saved on this phone'
          '${photos.isEmpty ? '' : ' with the photos'}. '
          'It will upload automatically.',
        );
        Navigator.pop(context);
        return;
      }
      AppFeedback.success(
        context,
        (_isManagement && !AuthService.instance.isManagement
                ? 'Management site visit sent for approval'
                : _successMessage) +
            (redNow.isEmpty
                ? ''
                : ' · Red flag noted: '
                    '${redNow.map((a) => a.kind.label).join(', ')}'),
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _formError = _visitSaved
            ? 'The visit is saved, but the photos were not: '
                '${OfflineSyncService.reasonOf(e)}. Tap "Upload photos" to try again.'
            : 'Could not save site visit: ${OfflineSyncService.reasonOf(e)}');
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveStatus = null;
        });
      }
    }
  }

  Widget _photoRow(BuildContext context) {
    final full = widget.existingPhotos >= kMaxSitePhotos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Photos (optional)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: context.fomraTextSecondary,
          ),
        ),
        const SizedBox(height: 8),
        if (full)
          Text(
            'This lead already has $kMaxSitePhotos photos, the most it can '
            'hold. Remove one in Edit to add a new one.',
            style: TextStyle(fontSize: 12.5, color: context.fomraTextSecondary),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < _photos.length; i++)
                Stack(
                  key: ValueKey('visit-photo-$i'),
                  clipBehavior: Clip.none,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppColors.radiusXs),
                      child: Image.memory(_photos[i],
                          width: 64, height: 64, fit: BoxFit.cover),
                    ),
                    if (!_saving)
                      Positioned(
                        top: -6,
                        right: -6,
                        child: InkWell(
                          onTap: () => setState(() => _photos.removeAt(i)),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: context.fomraTextPrimary,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.close,
                                size: 12, color: context.fomraSurface),
                          ),
                        ),
                      ),
                  ],
                ),
              if (_photoRoom > 0)
                OutlinedButton.icon(
                  key: const ValueKey('visit-add-photo'),
                  onPressed: _saving || _preparingPhoto ? null : _addPhoto,
                  icon: _preparingPhoto
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_a_photo_outlined, size: 17),
                  label: Text(_preparingPhoto ? 'Preparing…' : 'Add photo'),
                ),
            ],
          ),
        if (!full && widget.existingPhotos > 0) ...[
          const SizedBox(height: 6),
          Text(
            'The lead has ${widget.existingPhotos} of $kMaxSitePhotos photos; '
            'room for $_photoRoom more.',
            style: TextStyle(fontSize: 11.5, color: context.fomraTextTertiary),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: fomraDialogInset(context),
      backgroundColor: context.fomraSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: ConstrainedBox(
        constraints: fomraDialogConstraints(context, maxWidth: 440, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.purple.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _headerIcon,
                      color: AppColors.purple,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: context.fomraTextPrimary,
                          ),
                        ),
                        Text(
                          AppStore.instance.displayNameForLeadId(widget.leadId),
                          style: TextStyle(
                            fontSize: 12,
                            color: context.fomraTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!widget.readOnly && !_visitSaved)
                        SeparateDateTimeFields(
                          value: _visitedAt,
                          onEditDate: _editDate,
                          onEditTime: _editTime,
                        ),
                      if (!widget.readOnly && !_visitSaved) ...[
                        const SizedBox(height: 16),
                        RedFlagQuestions(replies: _near, enabled: !_saving),
                      ],
                      if (!widget.readOnly) ...[
                        const SizedBox(height: 16),
                        _photoRow(context),
                      ],
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      else if (_visits.isNotEmpty) ...[
                        if (!widget.readOnly) const SizedBox(height: 18),
                        Text(
                          _previousLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: context.fomraTextSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final visit in _visits)
                          _PreviousVisitTile(visit: visit),
                      ] else if (widget.readOnly) ...[
                        const SizedBox(height: 8),
                        Text(
                          'No visits logged yet.',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.fomraTextSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              DialogErrorBanner(message: _formError),
              // Wraps onto two lines on a narrow phone.
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 6,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                  if (!widget.readOnly) ...[
                    FilledButton.icon(
                      onPressed: _saving ? null : _markDone,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_circle_outline, size: 18),
                      label: Text(_saving
                          ? (_saveStatus ?? 'Saving…')
                          : _visitSaved
                              ? 'Upload photos'
                              : _doneLabel),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.purple,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviousVisitTile extends StatelessWidget {
  final LandLeadSiteVisit visit;

  const _PreviousVisitTile({required this.visit});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: context.fomraBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle, size: 16, color: AppColors.purple),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formatCallDateTime(visit.visitedAt),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.fomraTextPrimary,
                      ),
                    ),
                    if (visit.visitType == LandLeadSiteVisitType.management &&
                        visit.approvalStatus != SiteVisitApprovalStatus.approved)
                      Text(
                        visit.approvalStatus.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: visit.approvalStatus ==
                                  SiteVisitApprovalStatus.rejected
                              ? AppColors.error
                              : AppColors.warning,
                        ),
                      ),
                    if (visit.loggedByName.isNotEmpty)
                      Text(
                        visit.loggedByName,
                        style: TextStyle(
                          fontSize: 11,
                          color: context.fomraTextSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(
              'Logged ${formatCallDateTime(visit.createdAt)}',
              style: TextStyle(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
                color: context.fomraTextSecondary.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
