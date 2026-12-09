import 'package:flutter/material.dart';

import '../models/land_lead.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';
import '../utils/lead_rate.dart';

/// The lead's key numbers in one strip under its name: Rate per acre,
/// Extent, Total value and Term. Joint Venture leads show their sharing
/// ratio and advance instead; Marketing leads the plot rate per sq ft
/// (with the number of plots) and advance.
/// Four tiles in a row when there is room, two by two on a phone.
class LeadKeyFacts extends StatelessWidget {
  final LandLead lead;
  const LeadKeyFacts({super.key, required this.lead});

  static List<({String label, String value, String note, bool strong})> factsOf(
      LandLead lead) {
    final r = LeadRate.of(lead);
    final extent = lead.landExtent.trim();
    final inAcres = extent.toLowerCase().contains('acre');
    final extentFact = (
      label: 'Extent',
      value: extent.isEmpty ? '—' : extent,
      note: !inAcres && r.acres > 0 ? '≈ ${formatAcres(r.acres)} acres' : '',
      strong: false,
    );
    final termFact = (
      label: 'Term',
      value: r.term.isEmpty ? '—' : r.shortTerm,
      note: '',
      strong: false,
    );
    if (r.isJointVenture) {
      return [
        (
          label: 'Sharing ratio',
          value: r.sharingRatio.isEmpty ? '—' : r.sharingRatio,
          note: '',
          strong: true,
        ),
        extentFact,
        (
          label: 'Advance',
          value: r.advance.isEmpty ? '—' : r.advance,
          note: '',
          strong: false,
        ),
        termFact,
      ];
    }
    if (r.isMarketing) {
      // The plot sale rate leads; the number of plots sits under it.
      final plots = r.plots.isEmpty
          ? ''
          : int.tryParse(r.plots) != null
              ? '${r.plots} plots'
              : r.plots;
      return [
        (
          label: 'Rate / sq ft',
          value: r.plotRatePerSqft != null
              ? formatRupees(r.plotRatePerSqft!)
              : r.plotRateTyped.isEmpty
                  ? 'Not given'
                  : r.plotRateTyped,
          note: plots,
          strong: true,
        ),
        extentFact,
        (
          label: 'Advance',
          value: r.advance.isEmpty ? '—' : r.advance,
          note: '',
          strong: false,
        ),
        termFact,
      ];
    }
    final rateFact = r.perAcre != null
        ? (
            label: 'Rate / acre',
            value: formatRupees(r.perAcre!),
            note: r.perSqft != null ? '${formatRupees(r.perSqft!)} / sq ft' : '',
            strong: true,
          )
        : (
            label: 'Rate / acre',
            value: r.typed.isEmpty ? 'Not given' : '—',
            // Shown as typed when it holds no figure ("Discuss with …").
            note: r.typed,
            strong: true,
          );
    return [
      rateFact,
      extentFact,
      (
        label: 'Total value',
        value: r.total != null ? '≈ ${formatRupees(r.total!)}' : '—',
        note: '',
        strong: false,
      ),
      termFact,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final facts = factsOf(lead);
    return LayoutBuilder(builder: (context, c) {
      final perRow = c.maxWidth >= 560 ? 4 : 2;
      final rows = <List<Widget>>[];
      for (var i = 0; i < facts.length; i += perRow) {
        rows.add([
          for (final f in facts.skip(i).take(perRow))
            Expanded(
              child: _Tile(
                key: ValueKey('key-fact-${f.label}'),
                label: f.label,
                value: f.value,
                note: f.note,
                strong: f.strong,
              ),
            ),
        ]);
      }
      return Container(
        decoration: BoxDecoration(
          color: context.fomraSurfaceVar.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(AppColors.radiusSm),
          border: Border.all(color: context.fomraBorder),
        ),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, color: context.fomraBorder),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var j = 0; j < rows[i].length; j++) ...[
                      if (j > 0)
                        VerticalDivider(
                            width: 1, thickness: 1, color: context.fomraBorder),
                      rows[i][j],
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    });
  }
}

class _Tile extends StatelessWidget {
  final String label;
  final String value;
  final String note;
  final bool strong;
  const _Tile({
    super.key,
    required this.label,
    required this.value,
    required this.note,
    required this.strong,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: context.fomraTextSecondary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: strong ? 17 : 15,
              fontWeight: FontWeight.w600,
              color: strong ? AppColors.primary : context.fomraTextPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 1),
            Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: context.fomraTextTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

/// "₹3.75 Cr/acre · ≈ ₹15.75 Cr" for list cards; Marketing: "Plots at
/// ₹2,000/sq ft" ('' when no rate).
String leadRateLine(LandLead lead) {
  final r = LeadRate.of(lead);
  if (r.isMarketing && r.plotRatePerSqft != null) {
    return 'Plots at ${formatRupees(r.plotRatePerSqft!)}/sq ft';
  }
  if (!r.isRated || r.perAcre == null) return '';
  final rate = '${formatRupees(r.perAcre!)}/acre';
  return r.total == null ? rate : '$rate · ≈ ${formatRupees(r.total!)}';
}
