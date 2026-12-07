import 'package:flutter/material.dart';
import '../../widgets/ui/app_components.dart';
import 'package:flutter/services.dart';

import '../../models/land_lead.dart';
import '../../models/land_lead_meeting.dart';
import '../../services/land_lead_service.dart';
import '../../services/meeting_flags_index.dart';
import '../../models/owner_profile.dart';
import '../../utils/phone_validation.dart';
import '../../widgets/owner_profile_widgets.dart';
import '../../services/app_store.dart';
import '../../services/auth_service.dart';
import '../../services/land_lead_meeting_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_theme_context.dart';
import '../../widgets/log_dialog_tabs.dart';
import '../../widgets/separate_date_time_fields.dart';
import '../../widgets/ui/app_feedback.dart';
import '../../widgets/ui/dialog_error_banner.dart';
import '../../widgets/dictation_bar.dart';
import '../../services/offline_queue_store.dart';
import '../../services/offline_sync_service.dart';
import '../../utils/uuid.dart';

/// "★ Top priority site" tick in the owner meeting update.
class TopPriorityTick extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const TopPriorityTick(
      {super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.gold;
    // Material (not a coloured box) so the tile's tap ripple shows.
    return Material(
      color: color.withValues(alpha: value ? 0.14 : 0.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: color.withValues(alpha: value ? 0.7 : 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: CheckboxListTile(
        value: value,
        onChanged: (v) => onChanged(v ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        title: Row(children: [
          Icon(Icons.star_rounded, size: 18, color: color),
          const SizedBox(width: 4),
          Text('Top priority site',
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: context.fomraTextPrimary)),
        ]),
        subtitle: Text(
          'Shows under Needs attention and the Top priority filter; '
          'management is told. Leave unticked to decide at a later meeting.',
          style: TextStyle(fontSize: 11.5, color: context.fomraTextSecondary),
        ),
      ),
    );
  }
}

class MeetingLogDialog extends StatefulWidget {
  final String leadId;
  final String ownerName;
  /// Called after saving, with whether management was present.
  final ValueChanged<bool>? onMeetingSaved;
  final bool readOnly;

  /// When given, meeting the Land Owner also asks for the owner profile
  /// (type required; where they live and who decides optional), prefilled
  /// from this lead.
  final LandLead? lead;

  /// Called with the lead (owners and owner profile) after the meeting
  /// changed them.
  final ValueChanged<LandLead>? onOwnerProfileSaved;

  const MeetingLogDialog({
    super.key,
    required this.leadId,
    this.ownerName = '',
    this.onMeetingSaved,
    this.readOnly = false,
    this.lead,
    this.onOwnerProfileSaved,
  });

  @override
  State<MeetingLogDialog> createState() => _MeetingLogDialogState();
}

class _MeetingLogDialogState extends State<MeetingLogDialog> {
  int _tabIndex = 0;
  late DateTime _metAt = DateTime.now();
  final _durationCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final Set<String> _attendeeTypes = {};

  /// People met, each a name + relation to the owner. Starts with one row.
  final List<_PersonRow> _people = [_PersonRow()];
  static const _maxPeople = 6;
  bool _managementPresent = false;
  late OwnerProfileValues _profile = widget.lead == null
      ? const OwnerProfileValues()
      : OwnerProfileValues.of(widget.lead!);
  String? _ownerTypeError;

  /// Index in [_people] of the owner marked ★ point of contact (null = the
  /// first Land Owner row).
  int? _pocIndex;
  bool _saving = false;
  String? _formError;
  bool _loading = true;
  List<LandLeadMeeting> _meetings = [];

  @override
  void initState() {
    super.initState();
    if (widget.readOnly) _tabIndex = 1;
    _loadMeetings();
  }

  @override
  void dispose() {
    _durationCtrl.dispose();
    _notesCtrl.dispose();
    for (final p in _people) {
      p.nameCtrl.dispose();
      p.mobileCtrl.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMeetings() async {
    try {
      final meetings = await LandLeadMeetingService.getForLead(widget.leadId);
      if (mounted) setState(() => _meetings = meetings);
    } catch (_) {
      // Table may not exist yet.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editDate() async {
    final updated = await pickLogDate(context, _metAt);
    if (updated == null || !mounted) return;
    setState(() => _metAt = updated);
  }

  Future<void> _editTime() async {
    final updated = await pickLogTime(context, _metAt);
    if (updated == null || !mounted) return;
    setState(() => _metAt = updated);
  }

  InputDecoration _fieldDecoration(BuildContext context, String label,
      {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: context.fomraSurfaceVar.withValues(alpha: 0.55),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: context.fomraBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: context.fomraBorder),
      ),
    );
  }

  /// Whether the form currently says the Land Owner was met (ticked, or a
  /// person whose relation is the owner).
  bool get _ownerMet =>
      _attendeeTypes.contains(MeetingAttendeeTypes.landOwner) ||
      _people.any((p) =>
          (p.relation ?? '').isNotEmpty &&
          PersonMet.attendeeTypeFor(p.relation!) ==
              MeetingAttendeeTypes.landOwner);

  bool get _asksOwnerProfile => widget.lead != null && _ownerMet;

  /// The Land Owner or the Agreement Holder / PoA was met.
  bool get _ownerOrPoaMet =>
      _ownerMet ||
      _attendeeTypes.contains(MeetingAttendeeTypes.agreementHolder) ||
      _people.any((p) =>
          (p.relation ?? '').isNotEmpty &&
          PersonMet.attendeeTypeFor(p.relation!) ==
              MeetingAttendeeTypes.agreementHolder);

  /// Ticked "★ Top priority site" in this meeting.
  bool _topPriority = false;

  bool get _alreadyTopPriority {
    // The stored copy first: it changes when management marks the site.
    final stored = AppStore.instance.leads
        .where((l) => l.leadId == widget.leadId)
        .firstOrNull;
    return (stored ?? widget.lead)?.topPriority ?? false;
  }

  /// Offered at an owner / PoA meeting until the site is ticked once.
  bool get _offersTopPriority =>
      !widget.readOnly && _ownerOrPoaMet && !_alreadyTopPriority;

  static bool _isOwnerRow(_PersonRow p) =>
      (p.relation ?? '').isNotEmpty &&
      PersonMet.attendeeTypeFor(p.relation!) == MeetingAttendeeTypes.landOwner;

  /// Land Owner rows with a name, point of contact first.
  List<_PersonRow> get _ownerRows {
    final rows = [
      for (var i = 0; i < _people.length; i++)
        if (_isOwnerRow(_people[i]) &&
            _people[i].nameCtrl.text.trim().isNotEmpty)
          (i, _people[i]),
    ];
    final poc = _effectivePoc;
    rows.sort((a, b) =>
        (a.$1 == poc ? 0 : 1).compareTo(b.$1 == poc ? 0 : 1));
    return [for (final r in rows) r.$2];
  }

  /// The owners met as the lead's owners: the ★ one becomes the main owner,
  /// the rest (and owners already on the lead) additional owners. Null when
  /// nothing changes.
  ({OwnerContact primary, List<OwnerContact> others})? _ownersChange(
      LandLead lead) {
    final rows = _ownerRows;
    if (rows.isEmpty) return null;
    OwnerContact contactOf(_PersonRow p) => OwnerContact(
        name: p.nameCtrl.text.trim(), contact: p.mobileCtrl.text.trim());
    final primary = contactOf(rows.first);
    final others = [for (final r in rows.skip(1)) contactOf(r)];
    String key(OwnerContact o) => o.contact.isNotEmpty
        ? o.contact
        : o.name.trim().toLowerCase();
    final seen = {key(primary), for (final o in others) key(o)};
    for (final o in [
      OwnerContact(name: lead.ownerName, contact: lead.contactDetails),
      ...lead.additionalOwners,
    ]) {
      if (o.name.trim().isEmpty && o.contact.trim().isEmpty) continue;
      if (seen.add(key(o))) others.add(o);
    }
    final unchanged = primary.name == lead.ownerName.trim() &&
        primary.contact == lead.contactDetails.trim() &&
        others.length == lead.additionalOwners.length;
    return unchanged ? null : (primary: primary, others: others);
  }

  LandLead _withOwners(LandLead lead,
          ({OwnerContact primary, List<OwnerContact> others}) o) =>
      lead.copyWith(
        ownerName: o.primary.name,
        contactDetails: o.primary.contact,
        contactType: LeadContactTypes.landOwner,
        additionalOwners: o.others,
      );

  /// Saves the owners met (see [_ownersChange]).
  Future<LandLead> _saveOwners(LandLead lead) async {
    final change = _ownersChange(lead);
    if (change == null) return lead;
    await LandLeadService.updateOwners(lead.leadId,
        primary: change.primary, others: change.others);
    AppStore.instance.patchOwners(lead.leadId,
        primary: change.primary, others: change.others);
    return _withOwners(lead, change);
  }

  Future<LandLead> _saveOwnerProfile(LandLead lead) async {
    if (_profile == OwnerProfileValues.of(lead)) return lead;
    return saveOwnerProfile(lead, _profile);
  }

  /// Fixed before the first try, so a save repeated after a dropped signal
  /// is not logged twice.
  late final String _meetingId = newUuid();

  Future<void> _save() async {
    final duration = _durationCtrl.text.trim();
    if (duration.isEmpty) {
      setState(() => _formError = 'Enter meeting duration');
      return;
    }
    final people = [
      for (final p in _people)
        PersonMet(name: p.nameCtrl.text.trim(), relation: p.relation ?? ''),
    ].where((p) => !p.isEmpty).toList();
    if (people.isEmpty) {
      setState(() => _formError =
          'Add the person met — their name and relation to the owner');
      return;
    }
    for (final p in _people) {
      final mobile = p.mobileCtrl.text.trim();
      if (_isOwnerRow(p) && mobile.isNotEmpty && !PhoneValidation.isValid(mobile)) {
        setState(() => _formError =
            'Owner mobile must be 10 digits starting with 6, 7, 8 or 9');
        return;
      }
    }
    if (people.any((p) => p.relation.isEmpty)) {
      setState(() => _formError = 'Select the relation for each person met');
      return;
    }
    // Ticked chips plus whatever the people's relations imply, so the two
    // can never disagree (e.g. a "Son" row always counts as a Relative).
    final attendeeTypes = {
      ..._attendeeTypes,
      for (final p in people) PersonMet.attendeeTypeFor(p.relation),
    };
    if (_asksOwnerProfile && _profile.type.isEmpty) {
      setState(() {
        _ownerTypeError = 'Select what the land owner does';
        _formError = 'Fill the owner profile — what the owner does';
      });
      return;
    }
    if (_saving) return;

    setState(() {
      _formError = null;
      _ownerTypeError = null;
      _saving = true;
    });
    final base = widget.lead;
    final owners =
        _asksOwnerProfile && base != null ? _ownersChange(base) : null;
    final profile = _asksOwnerProfile &&
            base != null &&
            _profile != OwnerProfileValues.of(base)
        ? _profile
        : null;
    Object? ownerError;
    final markTop = _offersTopPriority && _topPriority;
    try {
      final savedNow = await OfflineSyncService.instance.runOrQueue(
        type: OfflineOpType.meeting,
        label: '${_managementPresent ? 'Management meeting' : 'Meeting'} · '
            '${AppStore.instance.displayNameForLeadId(widget.leadId)}',
        payload: {
          'lead_id': widget.leadId,
          'id': _meetingId,
          'met_at': _metAt.toUtc().toIso8601String(),
          'duration': duration,
          'notes': _notesCtrl.text.trim(),
          'attendee_types': attendeeTypes.toList(),
          'management_present': _managementPresent,
          'people_met': [for (final p in people) p.toJson()],
          if (markTop) 'top_priority': true,
          if (owners != null)
            'owners': {
              'primary': owners.primary.toJson(),
              'others': [for (final o in owners.others) o.toJson()],
            },
          if (profile != null)
            'profile': {
              'type': profile.type,
              'profession': profile.profession,
              'lives': profile.lives,
              'town': profile.town,
              'decision': profile.decision,
            },
        },
        online: () async {
          await LandLeadMeetingService.create(
            leadId: widget.leadId,
            metAt: _metAt,
            duration: duration,
            notes: _notesCtrl.text.trim(),
            attendeeTypes: attendeeTypes.toList(),
            managementPresent: _managementPresent,
            peopleMet: people,
            id: _meetingId,
            markTopPriority: markTop,
          );
          if (base != null && (owners != null || profile != null)) {
            try {
              var updated = await _saveOwners(base);
              updated = await _saveOwnerProfile(updated);
              if (!identical(updated, base)) {
                widget.onOwnerProfileSaved?.call(updated);
              }
            } catch (e) {
              // No signal: the whole meeting goes to the phone's queue (the
              // meeting itself is not saved twice). Anything else is shown.
              if (OfflineSyncService.isNetworkError(e)) rethrow;
              ownerError = e;
            }
          }
        },
      );
      if (!mounted) return;
      if (!savedNow && base != null && (owners != null || profile != null)) {
        // Show the owners / profile now; they upload with the meeting.
        var updated = owners == null ? base : _withOwners(base, owners);
        if (profile != null) updated = profile.applyTo(updated);
        AppStore.instance.replaceLead(updated);
        widget.onOwnerProfileSaved?.call(updated);
      }
      if (ownerError != null) {
        AppFeedback.error(context,
            'Meeting saved, but the owner profile was not: $ownerError');
      }
      if (_managementPresent) {
        MeetingFlagsIndex.instance.markManagementMeeting(widget.leadId);
      }
      if (markTop) {
        // Shown at once; the database marks it when the meeting is saved
        // (now, or when the phone is back online).
        AppStore.instance.setTopPriority(widget.leadId, true,
            by: AuthService.instance.currentUser?.fullName ?? '');
      }
      widget.onMeetingSaved?.call(_managementPresent);
      if (savedNow) {
        AppFeedback.success(context, 'Meeting logged');
      } else {
        AppFeedback.warning(context,
            'No signal — meeting saved on this phone. It will upload automatically.');
      }
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() =>
            _formError = 'Could not save meeting: ${OfflineSyncService.reasonOf(e)}');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final withLabel = widget.ownerName.trim().isNotEmpty
        ? 'with ${widget.ownerName.trim()}'
        : 'with landowner';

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
                      Icons.groups_outlined,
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
                          'Meeting',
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
              const SizedBox(height: 4),
              if (!widget.readOnly)
                Text(
                  'Log your meeting $withLabel',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.fomraTextSecondary,
                  ),
                )
              else
                Text(
                  'Meeting history for this lead',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.fomraTextSecondary,
                  ),
                ),
              const SizedBox(height: 14),
              if (!widget.readOnly)
                LogDialogTabBar(
                  selectedIndex: _tabIndex,
                  onChanged: (index) => setState(() => _tabIndex = index),
                  historyCount: _meetings.length,
                ),
              if (!widget.readOnly) const SizedBox(height: 14),
              Flexible(
                child: widget.readOnly || _tabIndex == 1
                    ? _buildHistory(context)
                    : SingleChildScrollView(child: _buildNewForm(context)),
              ),
              if (!widget.readOnly && _tabIndex == 0) ...[
                const SizedBox(height: 14),
                DialogErrorBanner(message: _formError),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.purple,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Save Meeting'),
                    ),
                  ],
                ),
              ] else ...[
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNewForm(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SeparateDateTimeFields(
          value: _metAt,
          onEditDate: _editDate,
          onEditTime: _editTime,
        ),
        const SizedBox(height: 12),
        _buildPeopleMet(context),
        const SizedBox(height: 12),
        Text(
          'Also present (optional)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: context.fomraTextSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final type in MeetingAttendeeTypes.all)
              FilterChip(
                label: Text(MeetingAttendeeTypes.short(type),
                    style: const TextStyle(fontSize: 12)),
                selected: _attendeeTypes.contains(type),
                selectedColor: AppColors.purple.withValues(alpha: 0.18),
                checkmarkColor: AppColors.purple,
                onSelected: (selected) => setState(() {
                  if (selected) {
                    _attendeeTypes.add(type);
                  } else {
                    _attendeeTypes.remove(type);
                  }
                }),
              ),
          ],
        ),
        if (_asksOwnerProfile) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(8),
              border:
                  Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Owner profile',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: context.fomraTextPrimary,
                    )),
                const SizedBox(height: 8),
                OwnerProfileFields(
                  initial: _profile,
                  typeError: _ownerTypeError,
                  onChanged: (v) => setState(() {
                    _profile = v;
                    if (v.type.isNotEmpty) _ownerTypeError = null;
                  }),
                ),
              ],
            ),
          ),
        ],
        if (_offersTopPriority) ...[
          const SizedBox(height: 12),
          TopPriorityTick(
            value: _topPriority,
            onChanged: (v) => setState(() => _topPriority = v),
          ),
        ],
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _managementPresent,
          onChanged: (v) => setState(() => _managementPresent = v ?? false),
          title: const Text('Management was present',
              style: TextStyle(fontSize: 13)),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _durationCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ],
          decoration: _fieldDecoration(
            context,
            'Meeting duration (minutes)',
            hint: 'e.g. 30',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notesCtrl,
          minLines: 3,
          maxLines: 10,
          maxLength: kNotesMaxLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: _fieldDecoration(
            context,
            'Meeting notes (optional)',
            hint: 'What was discussed? Type or tap the mic and speak',
          ).copyWith(alignLabelWithHint: true),
        ),
        DictationBar(controller: _notesCtrl),
      ],
    );
  }

  /// The point-of-contact owner row: the ★ one, else the first owner.
  int? get _effectivePoc {
    if (_pocIndex != null &&
        _pocIndex! < _people.length &&
        _isOwnerRow(_people[_pocIndex!])) {
      return _pocIndex;
    }
    for (var i = 0; i < _people.length; i++) {
      if (_isOwnerRow(_people[i])) return i;
    }
    return null;
  }

  /// One person met; Land Owner rows also take the owner's mobile and,
  /// with several owners, the ★ point of contact.
  Widget _personCard(BuildContext context, int i, Widget nameAndRelation) {
    final p = _people[i];
    if (widget.lead == null || !_isOwnerRow(p)) return nameAndRelation;
    final owners = _people.where(_isOwnerRow).length;
    final poc = _effectivePoc == i;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: poc && owners > 1
            ? AppColors.gold.withValues(alpha: 0.06)
            : null,
        border: Border.all(
          color: poc && owners > 1 ? AppColors.gold : context.fomraBorder,
          width: poc && owners > 1 ? 1.6 : 1,
        ),
      ),
      child: Column(children: [
        nameAndRelation,
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              key: ValueKey('person-mobile-$i'),
              controller: p.mobileCtrl,
              keyboardType: TextInputType.phone,
              inputFormatters: PhoneValidation.inputFormatters,
              decoration: _fieldDecoration(context, 'Owner mobile')
                  .copyWith(isDense: true),
            ),
          ),
          if (owners > 1) ...[
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => setState(() => _pocIndex = i),
              style: OutlinedButton.styleFrom(
                backgroundColor:
                    poc ? AppColors.gold.withValues(alpha: 0.18) : null,
                side: BorderSide(
                    color: poc ? AppColors.gold : context.fomraBorder),
              ),
              icon: Icon(poc ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 18, color: AppColors.gold),
              label: Text(poc ? 'Point of contact' : 'Make contact',
                  style: const TextStyle(fontSize: 12)),
            ),
          ],
        ]),
      ]),
    );
  }

  Widget _buildPeopleMet(BuildContext context) {
    final label = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: context.fomraTextSecondary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Who was met — name and relation to the owner', style: label),
        const SizedBox(height: 6),
        for (var i = 0; i < _people.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _personCard(context, i, Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: TextField(
                  key: ValueKey('person-name-$i'),
                  controller: _people[i].nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: _fieldDecoration(context, 'Name',
                          hint: 'e.g. Ravi')
                      .copyWith(isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('person-relation-$i'),
                  isExpanded: true,
                  initialValue: _people[i].relation,
                  menuMaxHeight: 320,
                  decoration: _fieldDecoration(context, 'Relation')
                      .copyWith(isDense: true),
                  items: [
                    for (final r in PersonMet.relations)
                      DropdownMenuItem(
                        value: r,
                        child: Text(r,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13)),
                      ),
                  ],
                  onChanged: (v) => setState(() => _people[i].relation = v),
                ),
              ),
              if (_people.length > 1)
                IconButton(
                  tooltip: 'Remove',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    final removed = _people.removeAt(i);
                    removed.nameCtrl.dispose();
                    removed.mobileCtrl.dispose();
                    if (_pocIndex == i) _pocIndex = null;
                    if (_pocIndex != null && _pocIndex! > i) {
                      _pocIndex = _pocIndex! - 1;
                    }
                  }),
                  icon: Icon(Icons.close_rounded,
                      size: 18, color: AppColors.error),
                ),
            ],
          )),
        ],
        if (widget.lead != null &&
            _people.where(_isOwnerRow).length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '★ marks the point of contact — saved as the main owner; '
              'the other owners are saved as additional owners.',
              style: TextStyle(
                  fontSize: 11.5, color: context.fomraTextSecondary),
            ),
          ),
        if (_people.length < _maxPeople)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _people.add(_PersonRow())),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
              label: const Text('Add person'),
              style: TextButton.styleFrom(foregroundColor: AppColors.purple),
            ),
          ),
      ],
    );
  }

  Widget _buildHistory(BuildContext context) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_meetings.isEmpty) {
      return const LogDialogHistoryEmpty(message: 'No previous meetings yet.');
    }
    return ListView.separated(
      itemCount: _meetings.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, index) =>
          _PreviousMeetingTile(meeting: _meetings[index]),
    );
  }
}

class _PersonRow {
  final nameCtrl = TextEditingController();
  final mobileCtrl = TextEditingController();
  String? relation;
}

class _MiniTag extends StatelessWidget {
  final String label;
  final Color color;

  const _MiniTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _PreviousMeetingTile extends StatelessWidget {
  final LandLeadMeeting meeting;

  const _PreviousMeetingTile({required this.meeting});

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
              Expanded(
                child: Text(
                  formatCallDateTime(meeting.metAt),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.fomraTextPrimary,
                  ),
                ),
              ),
              Text(
                '${meeting.duration} min',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.purple,
                ),
              ),
            ],
          ),
          if (meeting.loggedByName.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              meeting.loggedByName,
              style: TextStyle(
                fontSize: 11,
                color: context.fomraTextSecondary,
              ),
            ),
          ],
          if (meeting.attendeeTypes.isNotEmpty || meeting.managementPresent) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final type in meeting.attendeeTypes)
                  _MiniTag(
                    label: MeetingAttendeeTypes.short(type),
                    color: meetingAttendeeColor(type),
                  ),
                if (meeting.managementPresent)
                  _MiniTag(label: 'Management present', color: AppColors.info),
              ],
            ),
          ],
          if (meeting.peopleMet.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final p in meeting.peopleMet)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(children: [
                  Icon(Icons.person_outline_rounded,
                      size: 14, color: meetingAttendeeColor(
                          PersonMet.attendeeTypeFor(p.relation))),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      p.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.fomraTextPrimary,
                      ),
                    ),
                  ),
                ]),
              ),
          ],
          if (meeting.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              meeting.notes,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: context.fomraTextSecondary,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(
              'Logged ${formatCallDateTime(meeting.createdAt)}',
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

/// One colour per kind of person met, used wherever meetings are shown: the
/// owner green, agreement holder blue, relatives amber, others neutral.
Color meetingAttendeeColor(String type) => switch (type) {
      MeetingAttendeeTypes.landOwner => AppColors.success,
      MeetingAttendeeTypes.agreementHolder => AppColors.info,
      MeetingAttendeeTypes.relative ||
      MeetingAttendeeTypes.familyOrFriend =>
        AppColors.warning,
      MeetingAttendeeTypes.broker => AppColors.cyan,
      _ => AppColors.purple,
    };
