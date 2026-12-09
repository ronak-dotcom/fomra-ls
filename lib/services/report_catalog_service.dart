import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../analytics/broker_energy.dart';
import '../analytics/management_bi_metrics.dart';
import '../models/land_lead.dart';
import '../models/land_lead_meeting.dart';
import '../models/land_lead_site_visit.dart';
import '../models/lead_review.dart';
import '../models/monthly_target_submission.dart';
import 'csv_saver_stub.dart'
    if (dart.library.html) 'csv_saver_web.dart'
    if (dart.library.io) 'csv_saver_io.dart';
import 'broker_directory.dart';
import 'insight_reports.dart';
import 'land_lead_meeting_service.dart';
import 'land_lead_signed_service.dart';
import 'lead_review_service.dart';
import 'management_bi_activity_service.dart';
import 'monthly_target_submission_service.dart';
import 'pdf_saver_stub.dart'
    if (dart.library.html) 'pdf_saver_web.dart'
    if (dart.library.io) 'pdf_saver_io.dart';
import 'stage_history_service.dart';

enum ReportFormat { pdf, excel, csv }

class ReportPreviewSection {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  final String emptyMessage;

  /// The lead(s) each row in [rows] represents, in the same order and same
  /// length — lets the UI make a row clickable without re-deriving which
  /// leads it summarizes. Empty (the default) for report kinds not yet
  /// wired for click-through; the UI falls back to a plain, non-clickable
  /// row when a given index has no entry here.
  final List<List<LandLead>> rowLeads;

  /// Something each row opens (e.g. a competitor project id), same order as
  /// [rows]; the viewer's onOpenRowKey decides what. Empty: not tappable.
  final List<String> rowKeys;

  /// The columns shown on screen (indexes into [headers]); null shows all.
  /// The PDF / Excel download always has every column.
  final List<int>? screenColumns;

  /// Only in the PDF / Excel download, not on screen.
  final bool fileOnly;

  /// A fixed list (e.g. measures): no search / sort on screen however long.
  final bool fixed;

  const ReportPreviewSection({
    required this.title,
    required this.headers,
    required this.rows,
    this.rowLeads = const [],
    this.rowKeys = const [],
    this.emptyMessage = 'No data.',
    this.screenColumns,
    this.fileOnly = false,
    this.fixed = false,
  });

  int get count => rows.length;

  /// Column indexes shown on screen.
  List<int> get shownColumns => [
        for (final c in screenColumns ?? List.generate(headers.length, (i) => i))
          if (c < headers.length) c,
      ];

  /// Column names left for the download only.
  List<String> get hiddenHeaders {
    final shown = shownColumns.toSet();
    return [
      for (var i = 0; i < headers.length; i++)
        if (!shown.contains(i)) headers[i],
    ];
  }
}

class ReportPreviewData {
  final DateTime generatedAt;
  final List<({String label, String value})> summary;
  final List<ReportPreviewSection> sections;

  const ReportPreviewData({
    required this.generatedAt,
    required this.summary,
    required this.sections,
  });
}

/// What the Reports screen looks at: today, this week (from Monday), this
/// month, last month, this year, all time or a custom range.
enum ReportPeriodKind { today, week, month, lastMonth, year, all, custom }

extension ReportPeriodKindX on ReportPeriodKind {
  String get label => switch (this) {
        ReportPeriodKind.today => 'Today',
        ReportPeriodKind.week => 'This week',
        ReportPeriodKind.month => 'This month',
        ReportPeriodKind.lastMonth => 'Last month',
        ReportPeriodKind.year => 'This year',
        ReportPeriodKind.all => 'All time',
        ReportPeriodKind.custom => 'Pick dates…',
      };
}

class ReportPeriod {
  final ReportPeriodKind kind;

  /// First moment inside the period (local), or null for all time.
  final DateTime? start;

  /// First moment after the period (local), or null for all time.
  final DateTime? end;

  const ReportPeriod._(this.kind, this.start, this.end);

  static const all = ReportPeriod._(ReportPeriodKind.all, null, null);

  factory ReportPeriod.of(ReportPeriodKind kind, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return switch (kind) {
      ReportPeriodKind.today =>
        ReportPeriod._(kind, today, today.add(const Duration(days: 1))),
      ReportPeriodKind.week => ReportPeriod._(
          kind,
          today.subtract(Duration(days: today.weekday - 1)),
          today.add(const Duration(days: 1))),
      ReportPeriodKind.month => ReportPeriod._(
          kind, DateTime(n.year, n.month), DateTime(n.year, n.month + 1)),
      ReportPeriodKind.lastMonth => ReportPeriod._(
          kind, DateTime(n.year, n.month - 1), DateTime(n.year, n.month)),
      ReportPeriodKind.year =>
        ReportPeriod._(kind, DateTime(n.year), DateTime(n.year + 1)),
      ReportPeriodKind.all || ReportPeriodKind.custom => all,
    };
  }

  /// From the first day to the last day, both included.
  factory ReportPeriod.custom(DateTime first, DateTime last) => ReportPeriod._(
        ReportPeriodKind.custom,
        DateTime(first.year, first.month, first.day),
        DateTime(last.year, last.month, last.day + 1),
      );

  bool get isAll => start == null;

  bool contains(DateTime? d) {
    if (start == null) return true;
    if (d == null) return false;
    final l = d.toLocal();
    return !l.isBefore(start!) && l.isBefore(end!);
  }

  String get label {
    if (kind != ReportPeriodKind.custom) return kind.label;
    final f = DateFormat('d MMM');
    final last = end!.subtract(const Duration(days: 1));
    return start == last
        ? DateFormat('d MMM yyyy').format(start!)
        : '${f.format(start!)} – ${DateFormat('d MMM yyyy').format(last)}';
  }
}

/// The reports on the Reports screen: follow-up (for executives and their
/// managers), management, and the lead reports.
enum ReportKind {
  leadsAdded,
  pipeline,
  team,
  brokers,
  areas,
  lostDeals,
  followUps,
  stuck,
  activity,
  weekly,
  landBank,
  conversion,
  discipline,
}

/// Which group a report sits in on the Reports screen.
enum ReportGroup { followUp, management, leads }

extension ReportKindX on ReportKind {
  String get label => switch (this) {
        ReportKind.leadsAdded => 'Leads added',
        ReportKind.pipeline => 'Pipeline',
        ReportKind.team => 'Team',
        ReportKind.brokers => 'Brokers',
        ReportKind.areas => 'Areas',
        ReportKind.lostDeals => 'Lost deals',
        ReportKind.followUps => 'Follow-ups due',
        ReportKind.stuck => 'Stuck leads',
        ReportKind.activity => 'Activity vs target',
        ReportKind.weekly => 'Weekly summary',
        ReportKind.landBank => 'Land bank value',
        ReportKind.conversion => 'Conversion & speed',
        ReportKind.discipline => 'Review discipline',
      };

  ReportGroup get group => switch (this) {
        ReportKind.followUps ||
        ReportKind.stuck ||
        ReportKind.activity =>
          ReportGroup.followUp,
        ReportKind.weekly ||
        ReportKind.landBank ||
        ReportKind.conversion ||
        ReportKind.discipline =>
          ReportGroup.management,
        _ => ReportGroup.leads,
      };

  String get description => switch (this) {
        ReportKind.leadsAdded => 'Who added what, and where it stands',
        ReportKind.pipeline => 'Where every lead stands today',
        ReportKind.team => 'New leads, owner met and signed per person',
        ReportKind.brokers => 'Lands, owner met and signed per broker',
        ReportKind.areas => 'Leads by village and district',
        ReportKind.lostDeals => 'Why leads were dropped',
        ReportKind.followUps => 'Reviews overdue, due this week, never done',
        ReportKind.stuck => 'Days each lead has sat in its stage',
        ReportKind.activity =>
          'New leads, owner and mgmt meetings, reviews, against target',
        ReportKind.weekly =>
          'This week against last: new, met, visited, moved, dropped',
        ReportKind.landBank => 'Acres and rupee value at each stage',
        ReportKind.conversion =>
          'How many move to the next stage, and how fast',
        ReportKind.discipline =>
          'Overdue reviews and unvisited sites per executive',
      };

  String get fileStem => switch (this) {
        ReportKind.leadsAdded => 'Leads_Added',
        ReportKind.pipeline => 'Pipeline',
        ReportKind.team => 'Team',
        ReportKind.brokers => 'Brokers',
        ReportKind.areas => 'Areas',
        ReportKind.lostDeals => 'Lost_Deals',
        ReportKind.followUps => 'Follow_Ups_Due',
        ReportKind.stuck => 'Stuck_Leads',
        ReportKind.activity => 'Activity_vs_Target',
        ReportKind.weekly => 'Weekly_Summary',
        ReportKind.landBank => 'Land_Bank_Value',
        ReportKind.conversion => 'Conversion_and_Speed',
        ReportKind.discipline => 'Review_Discipline',
      };

  /// Follows the period picked on the Reports screen; the others always
  /// look at every lead (all time).
  bool get followsPeriod =>
      this == ReportKind.leadsAdded ||
      this == ReportKind.team ||
      this == ReportKind.areas ||
      this == ReportKind.activity ||
      this == ReportKind.conversion;

  /// What the report covers: the picked period, or its own fixed scope.
  String scopeFor(ReportPeriod period) {
    if (followsPeriod) return period.label;
    return switch (this) {
      ReportKind.followUps ||
      ReportKind.stuck ||
      ReportKind.landBank ||
      ReportKind.discipline =>
        'Today',
      ReportKind.weekly => 'This week',
      _ => 'All time',
    };
  }

  /// "Leads added · This month" / "Pipeline · All time".
  String titleFor(ReportPeriod period) => '$label · ${scopeFor(period)}';
}

/// The three numbers on top of the Reports screen, for one period.
typedef ReportHeadline = ({
  List<LandLead> added,
  List<LandLead> ownerMet,
  List<LandLead> signed,
});

/// Caps PDF table rows to keep generation responsive on large datasets.
const int kReportPdfRowCap = 1500;

class ReportCatalogService {
  static final _date = DateFormat('dd MMM yyyy');
  static final _stamp = DateFormat('dd MMM yyyy, h:mm a');

  static const _brand = PdfColor.fromInt(0xFF1D4ED8);
  static const _ink = PdfColor.fromInt(0xFF1A1A1A);
  static const _muted = PdfColor.fromInt(0xFF6B7280);
  static const _border = PdfColor.fromInt(0xFFE5E7EB);
  static const _zebra = PdfColor.fromInt(0xFFF3F4F6);
  static const _tileBg = PdfColor.fromInt(0xFFF8FAFC);

  /// Downloads report data as PDF or Excel. The file has every column and
  /// table, including the ones the screen leaves out.
  static Future<void> exportData({
    required ReportPreviewData data,
    required String title,
    required String fileStem,
    required ReportFormat format,
  }) async {
    final fileName =
        'FomraLandIQ_${fileStem}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}'
        '.${format == ReportFormat.pdf ? 'pdf' : 'csv'}';
    if (format == ReportFormat.excel || format == ReportFormat.csv) {
      await saveCsv(_excelFromPreview(data), fileName);
      return;
    }
    final capped = ReportPreviewData(
      generatedAt: data.generatedAt,
      summary: data.summary,
      sections: [
        for (final sec in data.sections)
          ReportPreviewSection(
            title: sec.title,
            headers: sec.headers,
            rows: _maybeCap(sec.rows, true),
            emptyMessage: sec.emptyMessage,
          ),
      ],
    );
    await savePdf(await _buildPdf(capped, title), fileName);
  }

  // ── Signed dates ─────────────────────────────────────────────────────────

  /// When each signed lead was signed: the day management gave the final
  /// approval on its Signed request (lead id → date).
  static Future<Map<String, DateTime>> loadSignedDates() async {
    final approved = await LandLeadSignedService.getApprovedBetween(
      from: DateTime(2000),
      to: DateTime.now().add(const Duration(days: 1)),
    );
    return {
      for (final r in approved)
        if (r.reviewedAt != null) r.leadId: r.reviewedAt!,
    };
  }

  /// The day a lead was signed (null when it isn't signed). Leads signed
  /// without a request fall back to the agreement / token advance date.
  static DateTime? signedOn(LandLead l, Map<String, DateTime> signedDates) {
    if (l.status != LeadStatus.signed) return null;
    return signedDates[l.leadId] ?? l.agreementDate ?? l.tokenAdvanceDate;
  }

  static bool _signedIn(
    LandLead l,
    ReportPeriod period,
    Map<String, DateTime> signedDates,
  ) =>
      l.status == LeadStatus.signed &&
      (period.isAll || period.contains(signedOn(l, signedDates)));

  /// New leads (added), owner meetings done and leads signed in [period].
  static ReportHeadline headline(
    List<LandLead> leads,
    ReportPeriod period, {
    Map<String, DateTime> signedDates = const {},
  }) =>
      (
        added: [
          for (final l in leads)
            if (period.contains(l.addedOn)) l,
        ],
        ownerMet: [
          for (final l in leads)
            if (l.landownerMeetingCompletedAt != null &&
                period.contains(l.landownerMeetingCompletedAt))
              l,
        ],
        signed: [
          for (final l in leads)
            if (_signedIn(l, period, signedDates)) l,
        ],
      );

  // ── Building ─────────────────────────────────────────────────────────────

  /// Builds a report, loading what it needs (signed dates and site visits
  /// for Team, owner meetings for Brokers).
  static Future<ReportPreviewData> buildLivePreview({
    required ReportKind kind,
    required List<LandLead> leads,
    ReportPeriod period = ReportPeriod.all,
    bool capForPdf = true,
  }) async {
    var signedDates = const <String, DateTime>{};
    var siteVisits = const <LandLeadSiteVisit>[];
    var ownerMet = const <String>{};
    if (kind == ReportKind.team) {
      signedDates = await loadSignedDates();
      siteVisits = (await ManagementBiActivityService.loadAll()).siteVisits;
    }
    if (kind == ReportKind.brokers) {
      await BrokerDirectory.instance.ensureLoaded();
      try {
        ownerMet = await LandLeadMeetingService.leadIdsWithLandOwnerMeeting();
      } catch (_) {}
    }
    final insight = kind.group == ReportGroup.leads
        ? null
        : await loadInsightInputs(kind, leads, period);
    return buildPreview(
      kind: kind,
      leads: leads,
      period: period,
      signedDates: signedDates,
      siteVisits: siteVisits,
      ownerMetLeadIds: ownerMet,
      insight: insight,
      capForPdf: capForPdf,
    );
  }

  /// Loads what a follow-up / management report reads: reviews, stage
  /// history, meetings, site visits and targets — only what [kind] needs.
  static Future<InsightInputs> loadInsightInputs(
    ReportKind kind,
    List<LandLead> leads,
    ReportPeriod period,
  ) async {
    const reviewKinds = {
      ReportKind.followUps,
      ReportKind.activity,
      ReportKind.weekly,
      ReportKind.discipline,
    };
    const historyKinds = {
      ReportKind.stuck,
      ReportKind.activity,
      ReportKind.weekly,
      ReportKind.conversion,
    };
    const meetingKinds = {ReportKind.activity, ReportKind.weekly};
    const visitKinds = {ReportKind.weekly, ReportKind.discipline};
    final month = InsightReports.monthOf(period);

    final latest = <String, LeadReview>{};
    var reviews = const <LeadReview>[];
    if (reviewKinds.contains(kind)) {
      await LeadReviewIndex.instance.ensureLoaded();
      for (final l in leads) {
        final r = LeadReviewIndex.instance.latestFor(l.leadId);
        if (r != null) latest[l.leadId] = r;
      }
      if (kind != ReportKind.followUps && kind != ReportKind.discipline) {
        reviews = await LeadReviewService.allLogged();
      }
    }
    final results = await Future.wait<Object>([
      historyKinds.contains(kind)
          ? StageHistoryService.load()
          : Future.value(const <StageChange>[]),
      meetingKinds.contains(kind)
          ? ManagementBiActivityService.loadMeetings()
          : Future.value(const <LandLeadMeeting>[]),
      visitKinds.contains(kind)
          ? ManagementBiActivityService.loadSiteVisits()
          : Future.value(const <LandLeadSiteVisit>[]),
      kind == ReportKind.activity && month != null
          ? MonthlyTargetSubmissionService.allForPeriod(
                  MonthlyTargetSubmission.periodOf(month.year, month.month))
              .catchError((_) => <MonthlyTargetSubmission>[])
          : Future.value(const <MonthlyTargetSubmission>[]),
    ]);
    return InsightInputs(
      latestReviews: latest,
      reviews: reviews,
      timeline: LeadStageTimeline(results[0] as List<StageChange>),
      meetings: results[1] as List<LandLeadMeeting>,
      siteVisits: results[2] as List<LandLeadSiteVisit>,
      targets: results[3] as List<MonthlyTargetSubmission>,
    );
  }

  static ReportPreviewData buildPreview({
    required ReportKind kind,
    required List<LandLead> leads,
    ReportPeriod period = ReportPeriod.all,
    Map<String, DateTime> signedDates = const {},
    List<LandLeadSiteVisit> siteVisits = const [],
    Set<String> ownerMetLeadIds = const {},
    InsightInputs? insight,
    bool capForPdf = true,
    DateTime? now,
  }) {
    final cap = capForPdf;
    final ins = insight ?? InsightInputs(now: now);
    return switch (kind) {
      ReportKind.leadsAdded => _leadsAdded(leads, period, cap: cap),
      ReportKind.pipeline => _pipeline(leads, now ?? DateTime.now(), cap: cap),
      ReportKind.team =>
        _team(leads, period, signedDates, siteVisits, cap: cap),
      ReportKind.brokers => _brokers(leads, ownerMetLeadIds, cap: cap),
      ReportKind.areas => _areas(leads, period, cap: cap),
      ReportKind.lostDeals => _lostDeals(leads, cap: cap),
      ReportKind.followUps => InsightReports.followUps(leads, ins),
      ReportKind.stuck => InsightReports.stuck(leads, ins),
      ReportKind.activity => InsightReports.activity(leads, period, ins),
      ReportKind.weekly => InsightReports.weekly(leads, ins),
      ReportKind.landBank => InsightReports.landBank(leads, ins),
      ReportKind.conversion => InsightReports.conversion(leads, period, ins),
      ReportKind.discipline => InsightReports.discipline(leads, ins),
    };
  }

  static String _or(String s) => s.trim().isEmpty ? '-' : s.trim();

  static String _pct(int part, int whole) =>
      whole == 0 ? '0%' : '${(part / whole * 100).round()}%';

  static String _acres(Iterable<LandLead> leads) =>
      leads.fold<double>(0, (s, l) => s + biLeadAcres(l)).toStringAsFixed(1);

  /// Rows grouped by a key, biggest group first.
  static List<MapEntry<String, List<LandLead>>> _groups(
    Iterable<LandLead> leads,
    String Function(LandLead l) keyOf,
  ) {
    final map = <String, List<LandLead>>{};
    for (final l in leads) {
      (map[keyOf(l)] ??= []).add(l);
    }
    return map.entries.toList()
      ..sort((a, b) {
        final c = b.value.length.compareTo(a.value.length);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
  }

  // Leads added ─────────────────────────────────────────────────────────────

  static ReportPreviewData _leadsAdded(
    List<LandLead> leads,
    ReportPeriod period, {
    required bool cap,
  }) {
    final added = [
      for (final l in leads)
        if (period.contains(l.addedOn)) l,
    ]..sort((a, b) => b.addedOn.compareTo(a.addedOn));
    return ReportPreviewData(
      generatedAt: DateTime.now(),
      summary: [
        (label: 'New leads', value: '${added.length}'),
        (
          label: 'Active now',
          value: '${added.where((l) => l.status.isActive).length}'
        ),
        (
          label: 'Dropped',
          value: '${added.where((l) => l.status.isDropped).length}'
        ),
      ],
      sections: [
        ReportPreviewSection(
          title: 'Leads added',
          headers: const [
            'Lead ID',
            'Owner',
            'Location',
            'Village',
            'Type',
            'Source',
            'Status',
            'Added by',
            'Date',
          ],
          rows: _maybeCap([
            for (final l in added)
              [
                l.leadId,
                _or(l.ownerName),
                _or(l.location),
                _or(l.village),
                l.landType.label,
                l.inputSource.label,
                l.stageWithReason,
                _or(l.createdByName),
                _date.format(l.addedOn),
              ],
          ], cap),
          rowLeads: _maybeCapLeads([for (final l in added) [l]], cap),
          screenColumns: const [0, 1, 3, 6, 7],
          emptyMessage: 'No leads added in this period.',
        ),
      ],
    );
  }

  // Pipeline ────────────────────────────────────────────────────────────────

  static ReportPreviewData _pipeline(
    List<LandLead> leads,
    DateTime now, {
    required bool cap,
  }) {
    final active = leads.where((l) => l.status.isActive).toList()
      ..sort((a, b) => leadStatusPipelineOrder
          .indexOf(a.status)
          .compareTo(leadStatusPipelineOrder.indexOf(b.status)));
    final signed = leads.where((l) => l.status == LeadStatus.signed).length;

    final stages = [
      for (final s in leadStatusPipelineOrder)
        (status: s, leads: leads.where((l) => l.status == s).toList()),
    ].where((e) => e.leads.isNotEmpty).toList();

    final met = leads.where((l) => l.landownerMeetingCompletedAt != null);
    final afterMeeting = _groups(met, (l) => l.status.label);
    final metCount = met.length;

    final buckets = {for (final b in BiAgeBucket.values) b: <LandLead>[]};
    for (final l in active) {
      buckets[BiAgeBucketX.forAgeDays(biLeadAgeDays(l, now))]!.add(l);
    }

    final bySource = _groups(leads, (l) => l.inputSource.label);

    return ReportPreviewData(
      generatedAt: DateTime.now(),
      summary: [
        (label: 'Active leads', value: '${active.length}'),
        (label: 'Active acres', value: _acres(active)),
        (label: 'Signed', value: '$signed'),
        (label: 'All leads', value: '${leads.length}'),
        (
          label: 'Dropped',
          value: '${leads.where((l) => l.status.isDropped).length}'
        ),
      ],
      sections: [
        ReportPreviewSection(
          title: 'By stage',
          headers: const ['Stage', 'Leads', 'Acres'],
          rows: [
            for (final e in stages)
              [e.status.label, '${e.leads.length}', _acres(e.leads)],
          ],
          rowLeads: [for (final e in stages) e.leads],
          emptyMessage: 'No leads yet.',
        ),
        ReportPreviewSection(
          title: 'After the owner meeting',
          headers: const ['Stage now', 'Leads', 'Share'],
          rows: [
            for (final e in afterMeeting)
              [e.key, '${e.value.length}', _pct(e.value.length, metCount)],
          ],
          rowLeads: [for (final e in afterMeeting) e.value],
          emptyMessage: 'No owner meetings yet.',
        ),
        ReportPreviewSection(
          title: 'Active leads by age',
          headers: const ['Age', 'Leads'],
          rows: [
            for (final b in BiAgeBucket.values)
              [b.label, '${buckets[b]!.length}'],
          ],
          rowLeads: [for (final b in BiAgeBucket.values) buckets[b]!],
        ),
        ReportPreviewSection(
          title: 'Signed by source',
          headers: const ['Source', 'Leads', 'Signed', 'Rate'],
          rows: [
            for (final e in bySource)
              () {
                final s = e.value
                    .where((l) => l.status == LeadStatus.signed)
                    .length;
                return [e.key, '${e.value.length}', '$s', _pct(s, e.value.length)];
              }(),
          ],
          fileOnly: true,
        ),
        ReportPreviewSection(
          title: 'Active leads',
          headers: const [
            'Lead ID',
            'Owner',
            'Stage',
            'Acres',
            'Age (days)',
            'Executive',
          ],
          rows: _maybeCap([
            for (final l in active)
              [
                l.leadId,
                _or(l.ownerName),
                l.status.label,
                biLeadAcres(l).toStringAsFixed(1),
                '${biLeadAgeDays(l, now)}',
                _or(l.createdByName),
              ],
          ], cap),
          fileOnly: true,
          emptyMessage: 'No active leads.',
        ),
      ],
    );
  }

  // Team ────────────────────────────────────────────────────────────────────

  /// Per person, in the period: new leads they added (= site visits under
  /// the new-Lead-ID rule), owner meetings done and leads signed on their
  /// leads. Revisits and management visits go in the download.
  static ReportPreviewData _team(
    List<LandLead> leads,
    ReportPeriod period,
    Map<String, DateTime> signedDates,
    List<LandLeadSiteVisit> siteVisits, {
    required bool cap,
  }) {
    final byId = {for (final l in leads) l.leadId: l};
    final visits = [
      for (final v in siteVisits)
        if (byId.containsKey(v.leadId) && period.contains(v.visitedAt)) v,
    ]..sort((a, b) => b.visitedAt.compareTo(a.visitedAt));

    final names = <String>{
      for (final l in leads) _or(l.createdByName),
    };
    final rows = [
      for (final name in names)
        () {
          final mine = [
            for (final l in leads)
              if (_or(l.createdByName) == name) l,
          ];
          final added = [
            for (final l in mine)
              if (period.contains(l.addedOn)) l,
          ];
          final met = [
            for (final l in mine)
              if (l.landownerMeetingCompletedAt != null &&
                  period.contains(l.landownerMeetingCompletedAt))
                l,
          ];
          final signed = [
            for (final l in mine)
              if (_signedIn(l, period, signedDates)) l,
          ];
          final revisits =
              visits.where((v) => _or(v.loggedByName) == name).length;
          return (
            name: name,
            added: added,
            met: met,
            signed: signed,
            revisits: revisits,
            active: mine.where((l) => l.status.isActive).length,
            touched: {...added, ...met, ...signed}.toList(),
          );
        }(),
    ]..sort((a, b) {
        final c = b.added.length.compareTo(a.added.length);
        if (c != 0) return c;
        final m = b.met.length.compareTo(a.met.length);
        return m != 0 ? m : a.name.compareTo(b.name);
      });

    final h = headline(leads, period, signedDates: signedDates);
    return ReportPreviewData(
      generatedAt: DateTime.now(),
      summary: [
        (label: 'New leads', value: '${h.added.length}'),
        (label: 'Owner met', value: '${h.ownerMet.length}'),
        (label: 'Signed', value: '${h.signed.length}'),
        (label: 'Revisits & mgmt visits', value: '${visits.length}'),
      ],
      sections: [
        ReportPreviewSection(
          title: 'By person',
          headers: const [
            'Name',
            'New leads',
            'Owner met',
            'Signed',
            'Revisits',
            'Active now',
          ],
          rows: [
            for (final r in rows)
              [
                r.name,
                '${r.added.length}',
                '${r.met.length}',
                '${r.signed.length}',
                '${r.revisits}',
                '${r.active}',
              ],
          ],
          rowLeads: [for (final r in rows) r.touched],
          screenColumns: const [0, 1, 2, 3],
          emptyMessage: 'No one has leads yet.',
        ),
        ReportPreviewSection(
          title: 'Revisits & management visits',
          headers: const [
            'Lead ID',
            'Property',
            'Type',
            'Approval',
            'Logged by',
            'Date',
          ],
          rows: _maybeCap([
            for (final v in visits)
              [
                v.leadId,
                byId[v.leadId]?.displayName ?? '-',
                v.visitType.label,
                v.approvalStatus.label,
                _or(v.loggedByName),
                _date.format(v.visitedAt),
              ],
          ], cap),
          fileOnly: true,
          emptyMessage: 'No revisits in this period.',
        ),
      ],
    );
  }

  // Brokers ─────────────────────────────────────────────────────────────────

  /// Lifetime broker performance, one row per broker (by mobile number, so
  /// one broker typed two ways is one row), best owner-meeting share first.
  /// Each row opens that broker's lands.
  static ReportPreviewData _brokers(
    List<LandLead> leads,
    Set<String> ownerMet, {
    required bool cap,
  }) {
    final rows = BrokerEnergyAnalytics.compute(leads, ownerMet);
    final byKey = <String, List<LandLead>>{};
    for (final l in leads) {
      if (l.brokerName.trim().isEmpty) continue;
      (byKey[BrokerDirectory.keyFor(l)] ??= []).add(l);
    }
    String phoneOf(String key) =>
        key.startsWith('name:') ? '-' : BrokerDirectory.formatPhone(key);
    final lands = rows.fold<int>(0, (s, r) => s + r.lands);
    final met = rows.fold<int>(0, (s, r) => s + r.ownerMeetings);
    final live = rows.fold<int>(0, (s, r) => s + r.liveOwnerMeetings);
    int count(BrokerEnergy e) => rows.where((r) => r.energy == e).length;
    // Broker chain: of the lands where it was recorded, how many came from
    // a broker who knows the owner directly.
    ({int direct, int recorded}) chainOf(Iterable<LandLead> ls) {
      final rec = ls.where((l) => l.brokerChain != null).toList();
      return (
        direct: rec.where((l) => l.brokerChain == BrokerChain.direct).length,
        recorded: rec.length,
      );
    }

    final allChain = chainOf(byKey.values.expand((l) => l));
    return ReportPreviewData(
      generatedAt: DateTime.now(),
      summary: [
        (label: 'Brokers', value: '${rows.length}'),
        (label: 'Lands given', value: '$lands'),
        (
          label: 'Owner met',
          value: lands == 0 ? '0' : '$met (${(met / lands * 100).round()}%)',
        ),
        (
          label: 'Owner met, still live',
          value: lands == 0 ? '0' : '$live (${(live / lands * 100).round()}%)',
        ),
        (label: 'Energisers', value: '${count(BrokerEnergy.giver)}'),
        (label: 'Average', value: '${count(BrokerEnergy.average)}'),
        (label: 'Low Yield', value: '${count(BrokerEnergy.drainer)}'),
        (
          label: 'Direct to owner',
          value: '${allChain.direct} of ${allChain.recorded} recorded',
        ),
      ],
      sections: [
        ReportPreviewSection(
          title: 'Brokers',
          headers: const [
            'Broker',
            'Mobile',
            'Lands',
            'Owner met',
            'Still live',
            'Live %',
            'Rating',
            'Signed',
            'Dropped',
            'Last land',
            'Direct lands',
            'Chain recorded',
            'Direct share',
          ],
          rows: _maybeCap([
            for (final r in rows)
              [
                r.name,
                phoneOf(r.key),
                '${r.lands}',
                '${r.ownerMeetings}',
                '${r.liveOwnerMeetings}',
                '${r.meetingRate.round()}%',
                r.energy.label,
                '${r.converted}',
                '${r.dropped}',
                r.lastLandOn == null ? '-' : _date.format(r.lastLandOn!),
                ...() {
                  final c = chainOf(byKey[r.key] ?? const <LandLead>[]);
                  return [
                    '${c.direct}',
                    '${c.recorded}',
                    c.recorded == 0 ? '-' : _pct(c.direct, c.recorded),
                  ];
                }(),
              ],
          ], cap),
          rowLeads: _maybeCapLeads(
              [for (final r in rows) byKey[r.key] ?? const <LandLead>[]], cap),
          screenColumns: const [0, 2, 4, 12, 7],
          emptyMessage: 'No broker lands.',
        ),
      ],
    );
  }

  // Areas ───────────────────────────────────────────────────────────────────

  static ReportPreviewData _areas(
    List<LandLead> leads,
    ReportPeriod period, {
    required bool cap,
  }) {
    final added = [
      for (final l in leads)
        if (period.contains(l.addedOn)) l,
    ];
    final villages =
        _groups(added, (l) => '${_or(l.village)}\u0000${_or(l.district)}');
    final districts = _groups(added, (l) => _or(l.district));
    int signed(List<LandLead> ls) =>
        ls.where((l) => l.status == LeadStatus.signed).length;

    return ReportPreviewData(
      generatedAt: DateTime.now(),
      summary: [
        (label: 'Villages', value: '${villages.length}'),
        (label: 'Districts', value: '${districts.length}'),
        (label: 'Leads', value: '${added.length}'),
      ],
      sections: [
        ReportPreviewSection(
          title: 'By village',
          headers: const [
            'Village',
            'District',
            'Leads',
            'Active',
            'Signed',
            'Acres',
          ],
          rows: _maybeCap([
            for (final e in villages)
              [
                ...e.key.split('\u0000'),
                '${e.value.length}',
                '${e.value.where((l) => l.status.isActive).length}',
                '${signed(e.value)}',
                _acres(e.value),
              ],
          ], cap),
          rowLeads: _maybeCapLeads([for (final e in villages) e.value], cap),
          screenColumns: const [0, 1, 2, 3],
          emptyMessage: 'No leads added in this period.',
        ),
        ReportPreviewSection(
          title: 'By district',
          headers: const ['District', 'Villages', 'Leads', 'Signed', 'Acres'],
          rows: [
            for (final e in districts)
              [
                e.key,
                '${e.value.map((l) => _or(l.village)).toSet().length}',
                '${e.value.length}',
                '${signed(e.value)}',
                _acres(e.value),
              ],
          ],
          fileOnly: true,
        ),
      ],
    );
  }

  // Lost deals ──────────────────────────────────────────────────────────────

  static ReportPreviewData _lostDeals(
    List<LandLead> leads, {
    required bool cap,
  }) {
    final dropped = leads.where((l) => l.status.isDropped).toList()
      ..sort((a, b) => b.addedOn.compareTo(a.addedOn));
    String reasonOf(LandLead l) =>
        l.dropReason.trim().isEmpty ? 'Not given' : l.dropReason.trim();
    final reasons = _groups(dropped, reasonOf);

    return ReportPreviewData(
      generatedAt: DateTime.now(),
      summary: [
        (label: 'Dropped', value: '${dropped.length}'),
        (label: 'Of all leads', value: _pct(dropped.length, leads.length)),
        (
          label: 'Top reason',
          value: reasons.isEmpty ? '-' : reasons.first.key,
        ),
      ],
      sections: [
        ReportPreviewSection(
          title: 'By reason',
          headers: const ['Reason', 'Leads', 'Share'],
          rows: [
            for (final e in reasons)
              [e.key, '${e.value.length}', _pct(e.value.length, dropped.length)],
          ],
          rowLeads: [for (final e in reasons) e.value],
          emptyMessage: 'No dropped leads.',
        ),
        ReportPreviewSection(
          title: 'Dropped leads',
          headers: const [
            'Lead ID',
            'Owner',
            'Village',
            'Reason',
            'Added by',
            'Added on',
          ],
          rows: _maybeCap([
            for (final l in dropped)
              [
                l.leadId,
                _or(l.ownerName),
                _or(l.village),
                reasonOf(l),
                _or(l.createdByName),
                _date.format(l.addedOn),
              ],
          ], cap),
          fileOnly: true,
          emptyMessage: 'No dropped leads.',
        ),
      ],
    );
  }

  static List<List<String>> _maybeCap(List<List<String>> rows, bool cap) {
    if (!cap || rows.length <= kReportPdfRowCap) return rows;
    return [
      ...rows.take(kReportPdfRowCap),
      List.filled(
        rows.first.length,
        '… truncated ${rows.length - kReportPdfRowCap} more rows (export Excel for full set)',
      ),
    ];
  }

  /// Caps [rowLeads] to the same length _maybeCap would produce for the
  /// parallel string rows, so the two stay index-aligned. The synthetic
  /// "truncated" row (if any) gets an empty lead list — nothing to click.
  static List<List<LandLead>> _maybeCapLeads(
      List<List<LandLead>> rowLeads, bool cap) {
    if (!cap || rowLeads.length <= kReportPdfRowCap) return rowLeads;
    return [...rowLeads.take(kReportPdfRowCap), const []];
  }

  // ── Excel ────────────────────────────────────────────────────────────────

  static Uint8List _excelFromPreview(ReportPreviewData preview) {
    final buffer = StringBuffer();
    buffer.writeln('Fomra Housing & Infrastructure Pvt. Ltd.');
    buffer.writeln('Generated,${_csv(_stamp.format(preview.generatedAt))}');
    buffer.writeln();
    buffer.writeln(
      preview.summary.map((s) => '${_csv(s.label)},${_csv(s.value)}').join(','),
    );
    buffer.writeln();
    for (final section in preview.sections) {
      buffer.writeln('${_csv(section.title)} (${section.count})');
      buffer.writeln(section.headers.map(_csv).join(','));
      if (section.rows.isEmpty) {
        buffer.writeln(_csv(section.emptyMessage));
      } else {
        for (final row in section.rows) {
          buffer.writeln(row.map(_csv).join(','));
        }
      }
      buffer.writeln();
    }
    final body = utf8.encode(buffer.toString());
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...body]);
  }

  static String _csv(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    final escaped = value.replaceAll('"', '""');
    return needsQuotes ? '"$escaped"' : escaped;
  }

  // ── PDF ──────────────────────────────────────────────────────────────────

  static Future<Uint8List> _buildPdf(
    ReportPreviewData preview,
    String title,
  ) async {
    final doc = pw.Document(
      title: 'Fomra LandIQ $title',
      author: 'Fomra Housing & Infrastructure Pvt. Ltd.',
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        maxPages: 80,
        footer: (ctx) => pw.Text(
          'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 8, color: _muted),
          textAlign: pw.TextAlign.right,
        ),
        build: (ctx) => [
          pw.Text(
            'Fomra Housing & Infrastructure Pvt. Ltd.',
            style: const pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: _brand,
            ),
          ),
          pw.Text(title,
              style: const pw.TextStyle(fontSize: 12, color: _ink)),
          pw.Text(
            'Generated ${_stamp.format(preview.generatedAt)}',
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          ),
          pw.SizedBox(height: 10),
          pw.Wrap(
            spacing: 8,
            runSpacing: 8,
            children: preview.summary
                .map(
                  (s) => pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: pw.BoxDecoration(
                      color: _tileBg,
                      borderRadius: pw.BorderRadius.circular(6),
                      border: pw.Border.all(color: _border),
                    ),
                    child: pw.Text(
                      '${s.label}: ${s.value}',
                      style: const pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: _ink,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          pw.SizedBox(height: 16),
          for (final section in preview.sections) ...[
            pw.Text(
              '${section.title} (${section.count})',
              style: const pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: _ink,
              ),
            ),
            pw.SizedBox(height: 6),
            if (section.rows.isEmpty)
              pw.Text(
                section.emptyMessage,
                style: const pw.TextStyle(fontSize: 10, color: _muted),
              )
            else
              _table(section),
            pw.SizedBox(height: 16),
          ],
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _table(ReportPreviewSection section) {
    return pw.TableHelper.fromTextArray(
      headers: section.headers,
      data: section.rows,
      headerStyle: const pw.TextStyle(
        fontSize: 8,
        fontWeight: pw.FontWeight.bold,
        color: _ink,
      ),
      cellStyle: const pw.TextStyle(fontSize: 7.5, color: _ink),
      headerDecoration: const pw.BoxDecoration(color: _tileBg),
      oddRowDecoration: const pw.BoxDecoration(color: _zebra),
      border: pw.TableBorder.all(color: _border, width: 0.4),
      cellAlignment: pw.Alignment.centerLeft,
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    );
  }
}
