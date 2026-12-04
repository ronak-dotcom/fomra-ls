import '../models/land_lead.dart';
import '../services/broker_directory.dart';
import 'monthly_target_progress.dart';

/// How someone is pacing against a target for today's date.
enum TargetPace { none, onPace, behind, farBehind }

TargetPace paceOf(MonthlyTargetProgress p) {
  if (!p.hasTarget) return TargetPace.none;
  if (p.isOnTrack) return TargetPace.onPace;
  // At least 60% of where an even run-rate would have them today.
  return p.achieved >= p.expectedToday * 0.6
      ? TargetPace.behind
      : TargetPace.farBehind;
}

/// Overall productivity for a month, from the targets a person set for it
/// (once approved): the average share of each target done, each capped at
/// 100% so beating one target cannot hide a missed one. Measured against how
/// much of the month has gone (all of it for a past month).
class TargetProductivity {
  /// The targets counted, as (label, progress): only those set above 0.
  final List<(String, MonthlyTargetProgress)> parts;

  /// 0–100.
  final double percent;

  /// Share of the month gone by the end of today, 0–100.
  final double expectedPercent;

  /// People behind the number: 1 for a person, the count for a team, 0 when
  /// nobody had a target.
  final int people;

  const TargetProductivity._(
      this.parts, this.percent, this.expectedPercent, this.people);

  static const none = TargetProductivity._([], 0, 0, 0);

  /// One person's productivity from their target lines (lines without a
  /// target are left out).
  factory TargetProductivity.of(
      Iterable<(String, MonthlyTargetProgress)> lines) {
    final parts = [
      for (final l in lines)
        if (l.$2.hasTarget) l,
    ];
    if (parts.isEmpty) return none;
    final p = parts.first.$2;
    return TargetProductivity._(
      parts,
      parts.fold<double>(0, (s, l) => s + l.$2.completionPercent) /
          parts.length,
      p.daysInMonth <= 0 ? 0 : p.dayOfMonth / p.daysInMonth * 100,
      1,
    );
  }

  /// A team: the average of each person's productivity (everyone counts the
  /// same, whatever the size of their targets). People without a target are
  /// left out.
  factory TargetProductivity.team(Iterable<TargetProductivity> each) {
    final withTarget = [
      for (final p in each)
        if (p.hasTarget) p,
    ];
    if (withTarget.isEmpty) return none;
    return TargetProductivity._(
      const [],
      withTarget.fold<double>(0, (s, p) => s + p.percent) / withTarget.length,
      withTarget.first.expectedPercent,
      withTarget.length,
    );
  }

  bool get hasTarget => people > 0;

  /// "64%"; "—" without a target.
  String get label => hasTarget ? '${percent.round()}%' : '—';

  /// Green at or ahead of the share of the month gone, amber at 60% of it or
  /// more, red below — the same rule as each target's bar.
  TargetPace get pace {
    if (!hasTarget) return TargetPace.none;
    // A hair of slack so 1 of 30 on day 1 of 30 is not "behind" by rounding.
    if (percent + 1e-9 >= expectedPercent) return TargetPace.onPace;
    return percent >= expectedPercent * 0.6
        ? TargetPace.behind
        : TargetPace.farBehind;
  }
}

/// "New brokers" target: a broker counts the first time they appear on any
/// of the executive's leads (by mobile number, so one broker typed two ways
/// is one broker), dated when that lead was added.
abstract final class NewBrokers {
  /// (date first seen, lead) per broker across [leads].
  static List<(DateTime, String)> firstSeen(Iterable<LandLead> leads) {
    final first = <String, LandLead>{};
    for (final l in leads) {
      if (l.brokerName.trim().isEmpty) continue;
      final k = BrokerDirectory.keyFor(l);
      final cur = first[k];
      if (cur == null || l.addedOn.isBefore(cur.addedOn)) first[k] = l;
    }
    return [for (final l in first.values) (l.addedOn, l.leadId)];
  }
}
