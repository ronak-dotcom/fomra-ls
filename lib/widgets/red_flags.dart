import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/land_lead.dart';
import '../models/red_flags.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/offline_sync_service.dart';
import '../services/red_flag_service.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';
import '../utils/lead_location_parser.dart';
import '../utils/uuid.dart';
import 'ui/app_feedback.dart';

Color redFlagColor(BuildContext context, RedFlagLevel level) => switch (level) {
      RedFlagLevel.red => AppColors.error,
      RedFlagLevel.amber => AppColors.warning,
      RedFlagLevel.clear => AppColors.success,
      RedFlagLevel.unchecked => context.fomraTextTertiary,
    };

String redFlagLevelText(RedFlagLevel level) => switch (level) {
      RedFlagLevel.red => 'Within 100 m',
      RedFlagLevel.amber => 'Within 500 m',
      RedFlagLevel.clear => 'Clear',
      RedFlagLevel.unchecked => 'Not checked',
    };

String _kindList(List<RedFlagKind> kinds) =>
    kinds.map((k) => k.label).join(', ');

/// "Wine shop within 500 m, revenue records to check".
String _amberList(List<RedFlagKind> kinds) => kinds
    .map((k) => k == RedFlagKind.revenue
        ? 'revenue records of nearby plots'
        : '${k.shortLabel} within 500 m')
    .join(', ');

/// "Red flag" / "Check nearby" pill for a lead card (nothing when clear).
class RedFlagBadge extends StatelessWidget {
  final String leadId;
  const RedFlagBadge({super.key, required this.leadId});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: RedFlagStore.instance,
      builder: (context, _) {
        final s = RedFlagStore.instance.of(leadId);
        if (s == null ||
            (s.level != RedFlagLevel.red && s.level != RedFlagLevel.amber)) {
          return const SizedBox.shrink();
        }
        final red = s.level == RedFlagLevel.red;
        final color = red ? AppColors.error : AppColors.warning;
        return Tooltip(
          message: red
              ? 'Within 100 m: ${_kindList(s.redKinds)}'
              : 'To check: ${_amberList(s.amberKinds)}',
          child: Container(
            key: ValueKey('red-flag-badge-$leadId'),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppColors.radiusXs),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(red ? Icons.flag : Icons.flag_outlined,
                    size: 12, color: color),
                const SizedBox(width: 3),
                Text(
                  red ? 'Red flag' : 'Check nearby',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "HT line / tower (S.No. 203), Burial / cremation ground (S.No. 275/2)":
/// each red kind with the survey its nearest red find is in, when the check
/// knows it (a person's Yes answer has no survey: the label alone).
String redKindsWithSurvey(List<RedFlagKind> kinds, LeadRedFlags? flags) {
  String one(RedFlagKind k) {
    final check = flags?.check;
    if (check == null || flags!.latestAnswer(k) != null) return k.label;
    final red = [
      for (final i in check.itemsOf(k))
        if (i.level == 'red') i,
    ]..sort((a, b) => a.distanceM.compareTo(b.distanceM));
    final surveys = <String>[];
    for (final i in red) {
      final t = i.survey.trim().isNotEmpty
          ? (i.surveyOnLand ? 'on this land, S.No. ${i.survey}' : 'S.No. ${i.survey}')
          : '';
      if (t.isNotEmpty && !surveys.contains(t)) surveys.add(t);
    }
    return surveys.isEmpty
        ? k.label
        : '${k.label} (${surveys.take(2).join('; ')})';
  }

  return kinds.map(one).join(', ');
}

/// A strip on the lead's summary card when something is too close. Names
/// the survey a red flag is in once the lead's check has loaded.
class LeadRedFlagBanner extends StatefulWidget {
  final String leadId;
  final VoidCallback? onOpen;
  const LeadRedFlagBanner({super.key, required this.leadId, this.onOpen});

  @override
  State<LeadRedFlagBanner> createState() => _LeadRedFlagBannerState();
}

class _LeadRedFlagBannerState extends State<LeadRedFlagBanner> {
  LeadRedFlags? _flags;
  DateTime? _loadedFor;

  String get leadId => widget.leadId;
  VoidCallback? get onOpen => widget.onOpen;

  /// The lead's check, loaded once per red flag seen (and again after a
  /// re-check); without it the banner names the kinds only.
  void _loadIfRed(RedFlagSummary? s) {
    if (s == null || s.level != RedFlagLevel.red) return;
    if (_loadedFor != null &&
        DateTime.now().difference(_loadedFor!) < const Duration(minutes: 2)) {
      return;
    }
    _loadedFor = DateTime.now();
    RedFlagService.load(leadId).then((f) {
      if (mounted) setState(() => _flags = f);
    }).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: RedFlagStore.instance,
      builder: (context, _) {
        final s = RedFlagStore.instance.of(leadId);
        if (s == null ||
            (s.level != RedFlagLevel.red && s.level != RedFlagLevel.amber)) {
          return const SizedBox.shrink();
        }
        final red = s.level == RedFlagLevel.red;
        final color = red ? AppColors.error : AppColors.warning;
        _loadIfRed(s);
        final text = red
            ? 'Red flag within 100 m: ${redKindsWithSurvey(s.redKinds, _flags)}'
            : 'To check: ${_amberList(s.amberKinds)}';
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Material(
            color: color.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(AppColors.radiusSm),
            child: InkWell(
              key: const ValueKey('lead-red-flag-banner'),
              onTap: onOpen,
              borderRadius: BorderRadius.circular(AppColors.radiusSm),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppColors.radiusSm),
                  border: Border.all(color: color.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.flag, size: 18, color: color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        text,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.fomraTextPrimary,
                        ),
                      ),
                    ),
                    if (onOpen != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        'Details',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 18, color: color),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Site visit questions ────────────────────────────────────────────────────

/// The four "within 100 m?" answers on a site visit.
class RedFlagReplies extends ChangeNotifier {
  final Map<RedFlagKind, bool?> _present = {
    for (final k in RedFlagKindX.mapKinds) k: null,
  };
  final Map<RedFlagKind, TextEditingController> distance = {
    for (final k in RedFlagKindX.mapKinds) k: TextEditingController(),
  };

  /// Fixed ids, so saving again after a dropped signal adds nothing twice.
  final Map<RedFlagKind, String> _ids = {
    for (final k in RedFlagKindX.mapKinds) k: newUuid(),
  };

  bool showMissing = false;

  bool? presentOf(RedFlagKind k) => _present[k];

  void answer(RedFlagKind k, bool present) {
    _present[k] = present;
    if (!present) distance[k]!.clear();
    notifyListeners();
  }

  bool get complete => _present.values.every((v) => v != null);

  void flagMissing() {
    showMissing = true;
    notifyListeners();
  }

  List<RedFlagAnswer> toAnswers({
    required String leadId,
    required DateTime at,
    String source = 'site_visit',
  }) {
    final by = AuthService.instance.currentUser?.fullName ?? '';
    return [
      for (final k in RedFlagKindX.mapKinds)
        if (_present[k] != null)
          RedFlagAnswer(
            id: _ids[k]!,
            leadId: leadId,
            kind: k,
            present: _present[k]!,
            distanceM:
                _present[k]! ? int.tryParse(distance[k]!.text.trim()) : null,
            source: source,
            answeredByName: by,
            answeredAt: at,
          ),
    ];
  }

  @override
  void dispose() {
    for (final c in distance.values) {
      c.dispose();
    }
    super.dispose();
  }
}

class RedFlagQuestions extends StatelessWidget {
  final RedFlagReplies replies;
  final bool enabled;
  const RedFlagQuestions(
      {super.key, required this.replies, this.enabled = true});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: replies,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Near the land (within 100 m)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.fomraTextSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Answer all four. What you see on site overrides the map.',
            style: TextStyle(fontSize: 11.5, color: context.fomraTextTertiary),
          ),
          const SizedBox(height: 6),
          for (final k in RedFlagKindX.mapKinds) _question(context, k),
          if (replies.showMissing && !replies.complete)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Answer Yes or No for each one.',
                style: TextStyle(fontSize: 12, color: AppColors.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _question(BuildContext context, RedFlagKind k) {
    final v = replies.presentOf(k);
    final missing = replies.showMissing && v == null;
    Widget chip(String label, bool value) => ChoiceChip(
          key: ValueKey('near-${k.name}-${value ? 'yes' : 'no'}'),
          label: Text(label),
          selected: v == value,
          onSelected: enabled ? (_) => replies.answer(k, value) : null,
          color: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? (value ? AppColors.error : AppColors.success)
                      .withValues(alpha: 0.14)
                  : context.fomraSurface),
          labelStyle: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: v == value
                ? (value ? AppColors.error : AppColors.success)
                : context.fomraTextPrimary,
          ),
          visualDensity: VisualDensity.compact,
          showCheckmark: false,
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(k.icon,
                  size: 17,
                  color:
                      missing ? AppColors.error : context.fomraTextSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  k.label,
                  style: TextStyle(
                    fontSize: 13,
                    color: missing ? AppColors.error : context.fomraTextPrimary,
                  ),
                ),
              ),
              chip('Yes', true),
              const SizedBox(width: 6),
              chip('No', false),
            ],
          ),
          if (v == true)
            Padding(
              padding: const EdgeInsets.only(left: 25, top: 4, bottom: 2),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 190,
                  child: TextField(
                    key: ValueKey('near-${k.name}-distance'),
                    controller: replies.distance[k],
                    enabled: enabled,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ],
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'How far, in metres?',
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Infrastructure tab card ─────────────────────────────────────────────────

/// Red flags near the land: the map check per kind (with what was found and
/// how far), people's answers, and the revenue-records check.
class LeadRedFlagCard extends StatefulWidget {
  final LandLead lead;
  final bool readOnly;

  /// Check the map by itself when the lead has never been checked.
  final bool autoCheck;

  const LeadRedFlagCard({
    super.key,
    required this.lead,
    this.readOnly = false,
    this.autoCheck = true,
  });

  @override
  State<LeadRedFlagCard> createState() => _LeadRedFlagCardState();
}

class _LeadRedFlagCardState extends State<LeadRedFlagCard> {
  LeadRedFlags? _data;
  bool _loading = true;
  bool _checking = false;
  String? _error;

  bool? _revenueYes;
  final _revenueNote = TextEditingController();
  bool _savingRevenue = false;

  bool get _hasGps => parseLeadGps(widget.lead.gpsCoordinates) != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _revenueNote.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await RedFlagService.load(widget.lead.leadId);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
        _error = null;
      });
      if (d.check == null && widget.autoCheck && _hasGps) _check();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = OfflineSyncService.isNetworkError(e)
            ? 'No signal — red flags will show when you are back online.'
            : 'Could not load red flags: ${OfflineSyncService.reasonOf(e)}';
      });
    }
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final check = await RedFlagService.checkNow(widget.lead);
      if (!mounted) return;
      setState(() => _data = LeadRedFlags(
            check: check,
            answers: _data?.answers ?? const [],
          ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = OfflineSyncService.isNetworkError(e)
          ? 'No signal — try the map check again when you are back online.'
          : 'The map check did not finish: ${OfflineSyncService.reasonOf(e)}');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _saveRevenue() async {
    final yes = _revenueYes;
    if (yes == null || _savingRevenue) return;
    setState(() => _savingRevenue = true);
    final answer = RedFlagAnswer(
      id: newUuid(),
      leadId: widget.lead.leadId,
      kind: RedFlagKind.revenue,
      present: yes,
      note: _revenueNote.text.trim(),
      source: 'lead_page',
      answeredByName: AuthService.instance.currentUser?.fullName ?? '',
      answeredAt: DateTime.now(),
    );
    try {
      await RedFlagService.saveAnswers([answer]);
      if (!mounted) return;
      setState(() {
        _data = LeadRedFlags(
          check: _data?.check,
          answers: [answer, ...?_data?.answers],
        );
        _revenueYes = null;
        _revenueNote.clear();
      });
      AppFeedback.success(
        context,
        yes
            ? 'Saved — management will be told about this red flag.'
            : 'Revenue records check saved.',
      );
    } catch (e) {
      if (mounted) {
        AppFeedback.error(
            context, 'Could not save: ${OfflineSyncService.reasonOf(e)}');
      }
    } finally {
      if (mounted) setState(() => _savingRevenue = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data ?? const LeadRedFlags();
    final overall = data.overall;
    return Container(
      key: const ValueKey('lead-red-flag-card'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: context.fomraSurface,
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        border: Border.all(
          color: overall == RedFlagLevel.red
              ? AppColors.error.withValues(alpha: 0.45)
              : context.fomraBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.flag_outlined,
                  size: 19, color: context.fomraTextPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Red flags near the land',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary,
                  ),
                ),
              ),
              if (!_loading) _OverallChip(level: overall),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            _measuredFrom(data.check?.land),
            key: const ValueKey('red-flag-measured-from'),
            style: TextStyle(fontSize: 11.5, color: context.fomraTextTertiary),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else ...[
            if (!_hasGps)
              _note(
                  context,
                  'This lead has no GPS location, so the map can\'t '
                  'be checked. Use the site visit questions.'),
            for (final k in RedFlagKindX.mapKinds) _kindRow(context, data, k),
            const SizedBox(height: 6),
            Divider(height: 16, color: context.fomraBorder),
            _revenue(context, data),
            const SizedBox(height: 8),
            if (_error != null) _note(context, _error!, color: AppColors.error),
            _footer(context, data),
          ],
        ],
      ),
    );
  }

  Widget _note(BuildContext context, String text, {Color? color}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            color: color ?? context.fomraTextSecondary,
          ),
        ),
      );

  Widget _kindRow(BuildContext context, LeadRedFlags data, RedFlagKind k) {
    final level = data.levelOf(k);
    final answer = data.latestAnswer(k);
    final mapLevel = data.check?.kinds[k] ?? RedFlagLevel.unchecked;
    final items = data.check?.itemsOf(k) ?? const <RedFlagItem>[];
    final color = redFlagColor(context, level);
    return Padding(
      key: ValueKey('red-flag-row-${k.name}'),
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        k.label,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: context.fomraTextPrimary,
                        ),
                      ),
                    ),
                    Text(
                      _checking && data.check == null
                          ? 'Checking…'
                          : redFlagLevelText(level),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ],
                ),
                for (final i in items.take(3))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _itemLine(i),
                      style: TextStyle(
                        fontSize: 12,
                        color: i.isInfo
                            ? context.fomraTextTertiary
                            : context.fomraTextSecondary,
                      ),
                    ),
                  ),
                if (answer != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _answerLine(answer, mapLevel),
                      style: TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: context.fomraTextSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _itemLine(RedFlagItem i) {
    final parts = <String>[
      i.what,
      if (i.name.trim().isNotEmpty) '"${i.name.trim()}"',
    ];
    final tail = [
      if (i.surveyText.isNotEmpty) i.surveyText,
      '${i.distanceM} m',
      if (i.source.isNotEmpty) i.source,
      if (i.isInfo) 'not a red flag',
    ].join(' · ');
    return '${parts.join(' ')} · $tail';
  }

  static String _answerLine(RedFlagAnswer a, RedFlagLevel mapLevel) {
    final where = a.source == 'site_visit' ? 'Site visit' : 'Marked';
    final what = a.present
        ? 'Yes${a.distanceM != null ? ', about ${a.distanceM} m' : ''}'
        : 'No';
    final who =
        a.answeredByName.trim().isEmpty ? '' : ' by ${a.answeredByName.trim()}';
    final when = DateFormat('d MMM').format(a.answeredAt);
    final overrides = !a.present &&
            (mapLevel == RedFlagLevel.red || mapLevel == RedFlagLevel.amber)
        ? ' — overrides the map'
        : '';
    return '$where: $what$who, $when$overrides';
  }

  static String _measuredFrom(RedFlagLand? land) {
    const rule = 'Within 100 m is red, within 500 m amber';
    if (land == null) return '$rule — measured from the edge of the land.';
    if (land.source == 'records' && land.label.isNotEmpty) {
      final acres = land.acres == null ? '' : ', ${land.acres} acre';
      return '$rule — measured from the edge of the land: survey '
          '${land.label} on the revenue map$acres.';
    }
    if (land.source == 'pin_plot' && land.label.isNotEmpty) {
      return '$rule — measured from survey ${land.label}, the plot under the '
          'map pin (the lead\'s survey number was not found on the revenue map).';
    }
    return '$rule — measured from the map pin (the land was not found on the '
        'revenue map, so plots on its far side may be missed).';
  }

  static String _surveyChip(SurveyNear s, bool own) {
    if (own) return '${s.survey} (this land)';
    final what = !s.recorded
        ? ' · no record'
        : s.government && s.what.isNotEmpty
            ? ' · ${s.what}'
            : s.classification.isNotEmpty
                ? ' · ${s.classification}'
                : '';
    return '${s.survey} · ${s.distanceM} m$what';
  }

  Widget _revenue(BuildContext context, LeadRedFlags data) {
    final surveys = data.check?.surveysNear ?? const <SurveyNear>[];
    final landIsPin = data.check?.land.isPin ?? true;
    final found =
        data.check?.itemsOf(RedFlagKind.revenue) ?? const <RedFlagItem>[];
    final last = data.latestAnswer(RedFlagKind.revenue);
    final level = data.levelOf(RedFlagKind.revenue);
    final pin = parseLeadGps(widget.lead.gpsCoordinates);
    return Column(
      key: const ValueKey('red-flag-revenue'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Revenue records (within 100 m)',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: context.fomraTextPrimary,
                ),
              ),
            ),
            Text(
              switch (level) {
                RedFlagLevel.red => 'Within 100 m',
                RedFlagLevel.amber => 'Check records',
                RedFlagLevel.clear => 'Clear',
                RedFlagLevel.unchecked => 'Not checked',
              },
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: redFlagColor(context, level),
              ),
            ),
          ],
        ),
        for (final i in found)
          if (i.isNoRecord)
            _NoRecordNote(plots: i.name)
          else
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              '${i.what} · ${i.name} · ${i.distanceM} m'
                  '${i.isInfo ? ' (not a red flag)' : ''}',
              key: ValueKey('revenue-item-${i.name}'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: i.isInfo ? FontWeight.w400 : FontWeight.w600,
                color: switch (i.level) {
                  'red' => AppColors.error,
                  'amber' => AppColors.warning,
                  _ => context.fomraTextTertiary,
                },
              ),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          surveys.isEmpty
              ? (data.check == null
                  ? 'Plots near the land show once the map is checked.'
                  : 'No plots found within 100 m on the revenue map.')
              : 'Plots within 100 m of the land — tap one for its FMB sketch:',
          style: TextStyle(fontSize: 12, color: context.fomraTextSecondary),
        ),
        if (surveys.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in surveys)
                ActionChip(
                  key: ValueKey('survey-near-${s.survey}'),
                  label: Text(_surveyChip(
                      s, s.isLand || (landIsPin && s.distanceM == 0))),
                  labelStyle: const TextStyle(fontSize: 12),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _openFmb(s, pin?.latitude, pin?.longitude),
                ),
            ],
          ),
        ],
        if (pin != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _open(Uri.parse(
                  'https://tngis.tn.gov.in/apps/gi_viewer/map-viewer/index.html'
                  '?lat=${pin.latitude}&lon=${pin.longitude}')),
              icon: const Icon(Icons.open_in_new, size: 15),
              label: const Text('Open the TNGIS revenue map'),
            ),
          ),
        if (last != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Last check: ${last.present ? 'Yes — burial ground / water body / natham nearby' : 'No — none of these nearby'}'
              '${last.answeredByName.trim().isEmpty ? '' : ' · ${last.answeredByName.trim()}'}'
              ' · ${DateFormat('d MMM').format(last.answeredAt)}'
              '${last.note.trim().isEmpty ? '' : ' — ${last.note.trim()}'}',
              style: TextStyle(fontSize: 12, color: context.fomraTextSecondary),
            ),
          ),
        if (!widget.readOnly) ...[
          const SizedBox(height: 4),
          Text(
            'After checking the records (A-register / Adangal / VAO): burial '
            'ground, water body or natham within 100 m of the land?',
            style: TextStyle(fontSize: 12.5, color: context.fomraTextPrimary),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                key: const ValueKey('revenue-yes'),
                label: const Text('Yes'),
                selected: _revenueYes == true,
                onSelected: (_) => setState(() => _revenueYes = true),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
              ChoiceChip(
                key: const ValueKey('revenue-no'),
                label: const Text('No'),
                selected: _revenueYes == false,
                onSelected: (_) => setState(() => _revenueYes = false),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (_revenueYes != null) ...[
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('revenue-note'),
              controller: _revenueNote,
              maxLength: 300,
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Note (survey no., what the record says)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const ValueKey('revenue-save'),
                onPressed: _savingRevenue ? null : _saveRevenue,
                child: Text(_savingRevenue ? 'Saving…' : 'Save check'),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _footer(BuildContext context, LeadRedFlags data) {
    final c = data.check;
    final when = c == null
        ? (_checking
            ? 'Checking the map…'
            : 'The map has not been checked yet.')
        : 'Map checked ${DateFormat('d MMM, h:mm a').format(c.checkedAt)}'
            '${c.complete ? '' : ' (one map source did not answer)'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                when,
                style:
                    TextStyle(fontSize: 11.5, color: context.fomraTextTertiary),
              ),
            ),
            if (_hasGps && !widget.readOnly)
              TextButton.icon(
                key: const ValueKey('red-flag-check-again'),
                onPressed: _checking ? null : _check,
                icon: _checking
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 16),
                label: Text(c == null ? 'Check the map' : 'Check again'),
              ),
          ],
        ),
        Text(
          'Sources: TNGIS (revenue map, TASMAC, TNEB lines) and OpenStreetMap. '
          'Maps can miss places — the site visit answer is final.',
          style: TextStyle(fontSize: 11, color: context.fomraTextTertiary),
        ),
      ],
    );
  }

  void _openFmb(SurveyNear s, double? lat, double? lon) {
    final q = Uri(queryParameters: {
      if (s.districtCode.isNotEmpty) 'dc': s.districtCode,
      if (s.talukCode.isNotEmpty) 'tc': s.talukCode,
      if (s.villageCode.isNotEmpty) 'vc': s.villageCode,
      'surveyNo': s.surveyNumber,
      if (s.survey.contains('/'))
        'subDiv': s.survey.substring(s.survey.indexOf('/') + 1),
      if (lat != null) 'lat': '$lat',
      if (lon != null) 'lon': '$lon',
    }).query;
    _open(Uri.parse('${ApiClient.baseUrl}/api/tnlands/fmb?$q'));
  }

  Future<void> _open(Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      AppFeedback.error(context, 'Could not open the link.');
    }
  }
}

class _OverallChip extends StatelessWidget {
  final RedFlagLevel level;
  const _OverallChip({required this.level});

  @override
  Widget build(BuildContext context) {
    final color = redFlagColor(context, level);
    final text = switch (level) {
      RedFlagLevel.red => 'Red flag',
      RedFlagLevel.amber => 'Check nearby',
      RedFlagLevel.clear => 'Clear',
      RedFlagLevel.unchecked => 'Not checked',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppColors.radiusXs),
      ),
      child: Text(
        text,
        style:
            TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}

/// Plots near the land with no digitised revenue record: not a red flag (the
/// revenue line stays clear), highlighted so someone checks the records by
/// hand.
class _NoRecordNote extends StatelessWidget {
  /// "200 (2 m), 207/4 (21 m)".
  final String plots;
  const _NoRecordNote({required this.plots});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.info;
    return Container(
      key: const ValueKey('revenue-no-record'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: 'No digitised record — check manually. ',
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
                TextSpan(
                  text: 'Not a red flag. Confirm these plots in the A-register '
                      '/ Adangal with the VAO: $plots',
                ),
              ]),
              style: TextStyle(fontSize: 12, color: context.fomraTextPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
