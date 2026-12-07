import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/land_lead.dart';
import '../models/land_lead_rename_request.dart';
import '../models/lead_change_request.dart';
import '../models/lead_reopen_request.dart';
import '../models/lead_review.dart';
import '../models/land_lead_signed_request.dart';
import '../models/land_lead_site_visit.dart';
import '../models/lead_list_filter.dart';
import '../models/monthly_target_submission.dart';
import '../services/lead_drop_approval_service.dart';
import '../services/app_store.dart';
import '../services/profile_photo_service.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_layout.dart';
import '../theme/fomra_theme_context.dart';
import 'ui/app_components.dart';
import 'ui/profile_avatar.dart';

/// Full date for the home hero — e.g. Monday, 6 July 2026.
String portalHomeDateLabel(DateTime date) {
  const weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${weekdays[date.weekday - 1]}, ${date.day} ${months[date.month - 1]} ${date.year}';
}

bool portalIsSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Display name for greeting — management portal uses "Management".
String portalHomeDisplayName({
  required String fullName,
  required bool isManagement,
}) {
  if (isManagement) return 'Management';
  final first = fullName.trim().split(RegExp(r'\s+')).firstWhere(
        (s) => s.isNotEmpty,
        orElse: () => '',
      );
  return first.isEmpty ? 'User' : first;
}

/// Time-of-day greeting per product brief.
String portalTimeGreeting(DateTime now, String displayName) {
  final hour = now.hour;
  final salutation = switch (hour) {
    >= 5 && < 12 => 'Happy Morning',
    >= 12 && < 17 => 'Happy Afternoon',
    _ => 'Happy Evening',
  };
  return '$salutation, $displayName!👋';
}

/// Staggered fade-in for home sections (150–250ms).
class PortalFadeSection extends StatefulWidget {
  final Widget child;
  final int index;

  const PortalFadeSection({
    super.key,
    required this.child,
    this.index = 0,
  });

  @override
  State<PortalFadeSection> createState() => _PortalFadeSectionState();
}

class _PortalFadeSectionState extends State<PortalFadeSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: AppMotion.slow,
  );
  late final Animation<double> _opacity =
      CurvedAnimation(parent: _c, curve: AppMotion.curve);
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.04),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _c, curve: AppMotion.curve));

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: 40 * widget.index), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

class PortalWelcomeHeader extends StatelessWidget {
  final String greeting;
  final String dateLabel;
  final int totalLeads;
  final int activeLeads;
  final ValueChanged<LeadListFilter>? onSummaryTap;

  /// Configurable third KPI tile. Management uses "Approval pending" (opening
  /// the approvals list); employees use "Owner meeting pending".
  final String thirdLabel;
  final int thirdValue;
  final IconData thirdIcon;
  final VoidCallback? onThirdTap;

  /// Optional fourth KPI tile (management: Closed, with acres in the label).
  final String? fourthLabel;
  final int? fourthValue;
  final IconData? fourthIcon;
  final VoidCallback? onFourthTap;

  /// Optional shortcut buttons under the tiles.
  final List<PortalHeroAction> actions;

  /// Reloads the dashboard's data in place (the round arrow, top right).
  final Future<void> Function()? onRefresh;
  final bool refreshing;

  const PortalWelcomeHeader({
    super.key,
    required this.greeting,
    required this.dateLabel,
    required this.totalLeads,
    required this.activeLeads,
    required this.thirdLabel,
    required this.thirdValue,
    required this.thirdIcon,
    this.onThirdTap,
    this.onSummaryTap,
    this.fourthLabel,
    this.fourthValue,
    this.fourthIcon,
    this.onFourthTap,
    this.actions = const [],
    this.onRefresh,
    this.refreshing = false,
  });

  @override
  Widget build(BuildContext context) {
    final phone = FomraLayout.isMobile(context);
    // Share of all sites, drawn as the ring around each tile (Total is a
    // full ring); guards an empty portfolio.
    double share(int v) => totalLeads == 0 ? 0 : (v / totalLeads).clamp(0, 1);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(AppColors.radiusXl),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.all(phone ? 20 : 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(
                      dateLabel.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.6,
                        color: AppColors.goldLight,
                      ),
                    ),
                  ),
                  if (onRefresh != null)
                    refreshing
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.goldLight,
                              ),
                            ),
                          )
                        : IconButton(
                            key: const ValueKey('home-refresh'),
                            tooltip: 'Refresh',
                            onPressed: onRefresh,
                            icon: const Icon(Icons.refresh_rounded,
                                color: AppColors.goldLight),
                          ),
                ]),
                const SizedBox(height: 8),
                AnimatedSwitcher(
                  duration: AppMotion.slow,
                  switchInCurve: AppMotion.curve,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: Text(
                    greeting,
                    key: ValueKey(greeting),
                    style: TextStyle(
                      fontSize: phone ? 24 : 28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: phone ? -0.4 : -0.5,
                      height: 1.15,
                      color: Colors.white,
                    ),
                  ),
                ),
                SizedBox(height: phone ? 18 : 24),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final square = constraints.maxWidth < 640;
                    final tiles = [
                      _HeroRingTile(
                        label: 'Total sites',
                        value: totalLeads,
                        progress: totalLeads == 0 ? 0 : 1,
                        icon: Icons.location_on_rounded,
                        color: _HeroColors.blue,
                        compact: square,
                        onTap: onSummaryTap == null
                            ? null
                            : () => onSummaryTap!(LeadListFilter.totalLeads),
                      ),
                      _HeroRingTile(
                        label: 'Active sites',
                        value: activeLeads,
                        progress: share(activeLeads),
                        icon: Icons.trending_up_rounded,
                        color: _HeroColors.green,
                        compact: square,
                        onTap: onSummaryTap == null
                            ? null
                            : () => onSummaryTap!(LeadListFilter.activeLeads),
                      ),
                      _HeroRingTile(
                        label: thirdLabel,
                        value: thirdValue,
                        progress: share(thirdValue),
                        icon: thirdIcon,
                        color: _HeroColors.amber,
                        compact: square,
                        onTap: onThirdTap,
                      ),
                      if (fourthLabel != null)
                        _HeroRingTile(
                          label: fourthLabel!,
                          value: fourthValue ?? 0,
                          progress: share(fourthValue ?? 0),
                          icon: fourthIcon ?? Icons.verified_outlined,
                          color: AppColors.goldLight,
                          compact: square,
                          onTap: onFourthTap,
                        ),
                    ];
                    final gap = square ? 8.0 : AppSpacing.sm;
                    Widget row(List<Widget> ts) => IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < ts.length; i++) ...[
                                Expanded(child: ts[i]),
                                if (i < ts.length - 1) SizedBox(width: gap),
                              ],
                            ],
                          ),
                        );
                    // Four tiles on a narrow screen: two rows of two.
                    if (tiles.length == 4 && square) {
                      return Column(children: [
                        row(tiles.sublist(0, 2)),
                        SizedBox(height: gap),
                        row(tiles.sublist(2)),
                      ]);
                    }
                    return row(tiles);
                  },
                ),
                if (actions.isNotEmpty) ...[
                  SizedBox(height: phone ? 14 : 18),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final a in actions) _HeroActionPill(a)],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A shortcut button on the welcome header.
class PortalHeroAction {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const PortalHeroAction(
      {required this.label, required this.icon, required this.onTap});
}

class _HeroActionPill extends StatelessWidget {
  final PortalHeroAction action;
  const _HeroActionPill(this.action);

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: action.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(action.icon, size: 16, color: AppColors.goldLight),
              const SizedBox(width: 6),
              Text(action.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  )),
            ]),
          ),
        ),
      );
}

/// Vivid ring colours that glow on the ink hero (Apple Fitness-style).
abstract final class _HeroColors {
  static const blue = Color(0xFF4DA3FF);
  static const green = Color(0xFF3DDC84);
  static const amber = Color(0xFFFFB547);
}

/// A KPI on the hero: a progress ring (with the icon inside), a big number
/// and its label, on a frosted tile.
class _HeroRingTile extends StatefulWidget {
  final String label;
  final int value;
  final double progress;
  final IconData icon;
  final Color color;
  final bool compact;
  final VoidCallback? onTap;

  const _HeroRingTile({
    required this.label,
    required this.value,
    required this.progress,
    required this.icon,
    required this.color,
    required this.compact,
    this.onTap,
  });

  @override
  State<_HeroRingTile> createState() => _HeroRingTileState();
}

class _HeroRingTileState extends State<_HeroRingTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final ringSize = compact ? 40.0 : 52.0;
    final ring = SizedBox(
      width: ringSize,
      height: ringSize,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: widget.progress),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, p, child) => CustomPaint(
          painter: ActivityRingPainter(
            progress: p,
            color: widget.color,
            stroke: compact ? 4.5 : 5.5,
          ),
          child: child,
        ),
        child: Center(
          child: Icon(widget.icon,
              size: compact ? 16 : 20, color: widget.color),
        ),
      ),
    );
    final number = AnimatedCounter(
      value: widget.value,
      style: TextStyle(
        fontSize: compact ? 26 : 30,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        height: 1.0,
        color: Colors.white,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final label = Text(
      widget.label,
      maxLines: compact ? 3 : 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: compact ? 10.5 : 12.5,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: Colors.white.withValues(alpha: 0.68),
      ),
    );

    final body = compact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ring,
              const SizedBox(height: 12),
              number,
              const SizedBox(height: 4),
              label,
            ],
          )
        : Row(
            children: [
              ring,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [number, const SizedBox(height: 4), label],
                ),
              ),
            ],
          );

    final tile = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: AppMotion.normal,
        curve: AppMotion.curve,
        padding: EdgeInsets.all(compact ? 12 : 16),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: _hovered ? 0.10 : 0.06),
          borderRadius: BorderRadius.circular(AppColors.radiusMd),
          border: Border.all(
            color: Colors.white.withValues(alpha: _hovered ? 0.18 : 0.09),
          ),
        ),
        child: body,
      ),
    );
    if (widget.onTap == null) return tile;
    return GestureDetector(onTap: widget.onTap, child: tile);
  }
}

/// An Apple Fitness-style activity ring: a dim track and a bright arc from
/// 12 o'clock, round-capped.
class ActivityRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double stroke;

  const ActivityRingPainter({
    required this.progress,
    required this.color,
    this.stroke = 5,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: 0.18);
    canvas.drawOval(r, track);
    if (progress <= 0) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(r, -1.5707963, 6.2831853 * progress.clamp(0, 1), false, arc);
  }

  @override
  bool shouldRepaint(ActivityRingPainter old) =>
      old.progress != progress || old.color != color || old.stroke != stroke;
}

class PortalSummaryTile extends StatefulWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color accent;
  final VoidCallback? onTap;

  /// Compact square layout (icon stacked over value + label) for the mobile
  /// three-in-a-row summary. Default false = the roomy horizontal tile.
  final bool compact;

  const PortalSummaryTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.onTap,
    this.compact = false,
  });

  @override
  State<PortalSummaryTile> createState() => _PortalSummaryTileState();
}

class _PortalSummaryTileState extends State<PortalSummaryTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tile = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: AppMotion.normal,
        curve: AppMotion.curve,
        transform: _hovered
            ? Matrix4.translationValues(0, -2, 0)
            : Matrix4.identity(),
        decoration: BoxDecoration(
          color: widget.accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppColors.radiusSm),
          border: Border.all(
            color: widget.accent.withValues(alpha: _hovered ? 0.28 : 0.14),
          ),
          boxShadow: _hovered ? context.fomraCardShadow : null,
        ),
        padding: widget.compact
            ? const EdgeInsets.all(9)
            : const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
        child: widget.compact ? _compactBody(context) : _wideBody(context),
      ),
    );

    if (widget.onTap == null) return tile;
    return GestureDetector(onTap: widget.onTap, child: tile);
  }

  Widget _iconChip({double box = 40, double glyph = AppIconSize.small}) {
    return Container(
      width: box,
      height: box,
      decoration: BoxDecoration(
        color: context.fomraSurface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Icon(widget.icon, color: widget.accent, size: glyph),
    );
  }

  /// Roomy horizontal tile — icon beside the value + label.
  Widget _wideBody(BuildContext context) {
    return Row(
      children: [
        _iconChip(),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedCounter(
                value: widget.value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: context.fomraTextPrimary,
                  height: 1.1,
                ),
              ),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: context.fomraTextSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Compact square tile — icon on top, value + label stacked below.
  Widget _compactBody(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _iconChip(box: 30, glyph: 16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedCounter(
              value: widget.value,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                color: context.fomraTextPrimary,
                height: 1.0,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              widget.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.12,
                fontWeight: FontWeight.w500,
                color: context.fomraTextSecondary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class PortalQuickAction {
  final String label;
  final String? subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  const PortalQuickAction({
    required this.label,
    this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
  });
}

/// A floating "Quick actions" button for the mobile home — tapping it opens a
/// bottom sheet listing the same actions the desktop Quick actions card shows,
/// so the card itself can be dropped on phones to reclaim the space.
class PortalQuickActionsFab extends StatelessWidget {
  final List<PortalQuickAction> actions;

  const PortalQuickActionsFab({super.key, required this.actions});

  void _open(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.fomraSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: ctx.fomraBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Quick actions',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ctx.fomraTextPrimary,
                  ),
                ),
              ),
            ),
            for (final a in actions)
              ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: a.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(a.icon, color: a.accent, size: 20),
                ),
                title: Text(
                  a.label,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: ctx.fomraTextPrimary,
                  ),
                ),
                subtitle: a.subtitle == null ? null : Text(a.subtitle!),
                onTap: () {
                  Navigator.pop(ctx);
                  a.onTap();
                },
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton.extended(
      onPressed: () => _open(context),
      // Ink with gold, matching the header — clearly apart from the blue
      // primary buttons (Add Lead FAB, lead action FAB).
      backgroundColor: AppColors.ink,
      foregroundColor: AppColors.goldLight,
      shape: StadiumBorder(
        side: BorderSide(color: AppColors.gold.withValues(alpha: 0.45)),
      ),
      icon: const Icon(Icons.flash_on_rounded),
      label: const Text(
        'Quick actions',
        style: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.2),
      ),
    );
  }
}

class PortalQuickActionsGrid extends StatelessWidget {
  final List<PortalQuickAction> actions;

  /// When set, forces this many cards per row (e.g. `2` for a 2×2 panel).
  /// When null, desktop packs as many as fit; mobile stays 2-up.
  final int? columns;

  const PortalQuickActionsGrid({
    super.key,
    required this.actions,
    this.columns,
  });

  static const _cardWidth = 272.0;
  static const _cardHeight = 92.0;
  static const _gridGap = 16.0;

  @override
  Widget build(BuildContext context) {
    final forcedCols = columns;
    // Mobile web, or an explicit column count (side-by-side home panel): a
    // fixed N-per-row grid instead of a horizontally packing strip.
    if (forcedCols != null || FomraLayout.isMobile(context)) {
      const gap = 12.0;
      final perRow = forcedCols ?? 2;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: LayoutBuilder(
          builder: (context, c) {
            final cardW = c.maxWidth.isFinite
                ? (c.maxWidth - gap * (perRow - 1)) / perRow
                : _cardWidth;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final action in actions)
                  SizedBox(
                    width: cardW,
                    // Stacked icon + label needs a bit more height in a grid.
                    height: forcedCols != null ? 110 : 112,
                    child: _QuickActionCard(data: action),
                  ),
              ],
            );
          },
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Fit as many cards per row as the min card width allows, then widen
          // each computed card so the row fills the full width (no trailing gap).
          // Uses a Wrap with explicit widths — never Expanded — so an unbounded
          // width constraint can't crash the layout (which blanked the page).
          final maxW = constraints.maxWidth;
          if (!maxW.isFinite || maxW <= 0) {
            return Wrap(
              spacing: _gridGap,
              runSpacing: _gridGap,
              children: [
                for (final action in actions)
                  SizedBox(
                    width: _cardWidth,
                    height: _cardHeight,
                    child: _QuickActionCard(data: action),
                  ),
              ],
            );
          }
          var perRow = ((maxW + _gridGap) / (_cardWidth + _gridGap)).floor();
          if (perRow < 1) perRow = 1;
          if (perRow > actions.length) perRow = actions.length;
          final cardW = (maxW - _gridGap * (perRow - 1)) / perRow;

          return Wrap(
            spacing: _gridGap,
            runSpacing: _gridGap,
            children: [
              for (final action in actions)
                SizedBox(
                  width: cardW,
                  height: _cardHeight,
                  child: _QuickActionCard(data: action),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _QuickActionCard extends StatefulWidget {
  final PortalQuickAction data;

  const _QuickActionCard({required this.data});

  @override
  State<_QuickActionCard> createState() => _QuickActionCardState();
}

class _QuickActionCardState extends State<_QuickActionCard> {
  bool _hovered = false;

  static const _motion = Duration(milliseconds: 190);
  static const _curve = Curves.easeInOut;

  PortalQuickAction get data => widget.data;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final cardColor = isDark
        ? context.fomraSurface.withValues(alpha: 0.88)
        : context.fomraSurface;
    final borderColor = _hovered && isDark
        ? AppColors.primary.withValues(alpha: 0.55)
        : context.fomraBorder;
    final iconTint = data.accent.withValues(alpha: _hovered ? 0.18 : 0.12);
    final shadowAlpha = isDark
        ? (_hovered ? 0.42 : 0.28)
        : (_hovered ? 0.12 : 0.08);
    final shadowBlur = _hovered ? 28.0 : 20.0;
    final shadowOffset = _hovered ? 10.0 : 6.0;

    final mobile = FomraLayout.isMobile(context);

    final iconBox = AnimatedScale(
      scale: _hovered ? 1.05 : 1,
      duration: _motion,
      curve: _curve,
      child: AnimatedContainer(
        duration: _motion,
        curve: _curve,
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: iconTint,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Icon(data.icon, size: 21, color: data.accent),
      ),
    );

    // Mobile: icon on top, wrapping label beneath — so the full label shows
    // instead of truncating ("Sho…"). Tablet/desktop keep the icon + label row.
    final Widget content = mobile
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              iconBox,
              const SizedBox(height: 8),
              Text(
                data.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: context.fomraTextPrimary,
                ),
              ),
            ],
          )
        : Row(
            children: [
              iconBox,
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  data.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    height: 1.2,
                    color: context.fomraTextPrimary,
                  ),
                ),
              ),
              AnimatedOpacity(
                opacity: _hovered ? 1 : 0,
                duration: _motion,
                curve: _curve,
                child: AnimatedSlide(
                  duration: _motion,
                  curve: _curve,
                  offset: _hovered ? Offset.zero : const Offset(-0.2, 0),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: _hovered && isDark
                        ? AppColors.primary
                        : context.fomraTextSecondary.withValues(
                            alpha: _hovered ? 0.9 : 0,
                          ),
                  ),
                ),
              ),
            ],
          );

    final card = AnimatedContainer(
      duration: _motion,
      curve: _curve,
      transform: Matrix4.translationValues(0, _hovered ? -3 : 0, 0),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor,
          width: _hovered && isDark ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: (_hovered && isDark
                    ? AppColors.primary
                    : const Color(0xFF0F172A))
                .withValues(alpha: shadowAlpha),
            blurRadius: shadowBlur,
            offset: Offset(0, shadowOffset),
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(horizontal: mobile ? 12 : 20, vertical: 10),
      child: content,
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: data.onTap,
        behavior: HitTestBehavior.opaque,
        child: isDark
            ? ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: card,
                ),
              )
            : card,
      ),
    );
  }
}

String _portalFormatVisitDateTime(DateTime d) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  final ampm = d.hour >= 12 ? 'PM' : 'AM';
  return '${months[d.month - 1]} ${d.day}, ${d.year} · $hour:$minute $ampm';
}

class PortalApprovalsSection extends StatelessWidget {
  final List<LandLeadSiteVisit> visits;
  final List<LandLeadSignedRequest> signedRequests;
  final List<LeadDropApprovalRequest> dropRequests;
  final List<MonthlyTargetSubmission> monthlyTargets;

  /// Executives' property reviews waiting on this approver.
  final List<LeadReview> reviews;

  /// Executives' requests to reopen a dropped lead.
  final List<LeadReopenRequest> reopenRequests;

  /// Changes to a lead's filled-in details (broker, owner, survey, map…)
  /// and lead renames, waiting on Management.
  final List<LeadChangeRequest> changeRequests;
  final List<LandLeadRenameRequest> renameRequests;
  final Future<void> Function(LeadChangeRequest request)? onApproveChange;
  final Future<void> Function(LeadChangeRequest request)? onRejectChange;
  final Future<void> Function(LandLeadRenameRequest request)? onApproveRename;
  final Future<void> Function(LandLeadRenameRequest request)? onRejectRename;
  final List<LandLead> leads;
  final bool loading;
  final Future<void> Function(LandLeadSiteVisit visit) onReview;
  final Future<void> Function(LandLeadSiteVisit visit) onApprove;
  final Future<void> Function(LandLeadSiteVisit visit) onReject;
  final Future<void> Function(LandLeadSignedRequest request)? onApproveSigned;
  final Future<void> Function(LandLeadSignedRequest request)? onRejectSigned;
  final Future<void> Function(LeadDropApprovalRequest request)? onApproveDrop;
  final Future<void> Function(LeadDropApprovalRequest request)? onRejectDrop;
  final Future<void> Function(MonthlyTargetSubmission submission)?
      onApproveMonthlyTarget;
  final Future<void> Function(MonthlyTargetSubmission submission)?
      onRejectMonthlyTarget;
  final Future<void> Function(MonthlyTargetSubmission submission)?
      onEditMonthlyTarget;
  final Future<void> Function(LeadReview review)? onApproveReview;
  final Future<void> Function(LeadReview review)? onRejectReview;
  final Future<void> Function(LeadReview review)? onOpenReview;

  /// Opens the lead a request is about (to refer to it before deciding).
  final void Function(String leadId)? onOpenLead;
  final Future<void> Function(LeadReopenRequest request)? onApproveReopen;
  final Future<void> Function(LeadReopenRequest request)? onRejectReopen;

  const PortalApprovalsSection({
    super.key,
    required this.visits,
    this.signedRequests = const [],
    this.dropRequests = const [],
    this.monthlyTargets = const [],
    this.reviews = const [],
    this.reopenRequests = const [],
    this.changeRequests = const [],
    this.renameRequests = const [],
    this.onApproveChange,
    this.onRejectChange,
    this.onApproveRename,
    this.onRejectRename,
    required this.leads,
    required this.loading,
    required this.onReview,
    required this.onApprove,
    required this.onReject,
    this.onApproveSigned,
    this.onRejectSigned,
    this.onApproveDrop,
    this.onRejectDrop,
    this.onApproveMonthlyTarget,
    this.onRejectMonthlyTarget,
    this.onEditMonthlyTarget,
    this.onApproveReview,
    this.onRejectReview,
    this.onOpenReview,
    this.onOpenLead,
    this.onApproveReopen,
    this.onRejectReopen,
  });

  VoidCallback? _open(String leadId) =>
      onOpenLead == null ? null : () => onOpenLead!(leadId);

  LandLead? _leadFor(String leadId) {
    for (final l in leads) {
      if (l.leadId == leadId) return l;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final empty = visits.isEmpty &&
        signedRequests.isEmpty &&
        dropRequests.isEmpty &&
        monthlyTargets.isEmpty &&
        reviews.isEmpty &&
        reopenRequests.isEmpty &&
        changeRequests.isEmpty &&
        renameRequests.isEmpty;
    final beforeEdits = visits.length +
        signedRequests.length +
        dropRequests.length +
        reopenRequests.length +
        reviews.length +
        monthlyTargets.length;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      radius: AppColors.radiusLg,
      interactive: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Approvals',
            subtitle:
                'Pending site visit, signed, drop, reopen, info change, rename, target and property review requests',
            icon: Icons.verified_outlined,
            padding: EdgeInsets.only(bottom: AppSpacing.sm),
          ),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (empty)
            const PortalEmptyHint(
              hint: 'No pending approvals — new requests will appear here.',
            )
          else
            // Shown in the Approvals sheet, which scrolls: every request in
            // one list, none hidden behind a short inner scroll.
            Column(
                    children: [
                      for (var i = 0; i < visits.length; i++) ...[
                        if (i > 0) const SizedBox(height: 6),
                        _ApprovalVisitRow(
                          onOpenLead: _open(visits[i].leadId),
                          visit: visits[i],
                          lead: _leadFor(visits[i].leadId),
                          onReview: () => onReview(visits[i]),
                          onApprove: () => onApprove(visits[i]),
                          onReject: () => onReject(visits[i]),
                        ),
                      ],
                      for (var i = 0; i < signedRequests.length; i++) ...[
                        if (i > 0 || visits.isNotEmpty)
                          const SizedBox(height: 6),
                        _ApprovalSignedRow(
                          onOpenLead: _open(signedRequests[i].leadId),
                          request: signedRequests[i],
                          lead: _leadFor(signedRequests[i].leadId),
                          onApprove: onApproveSigned == null
                              ? null
                              : () => onApproveSigned!(signedRequests[i]),
                          onReject: onRejectSigned == null
                              ? null
                              : () => onRejectSigned!(signedRequests[i]),
                        ),
                      ],
                      for (var i = 0; i < dropRequests.length; i++) ...[
                        if (i > 0 ||
                            visits.isNotEmpty ||
                            signedRequests.isNotEmpty)
                          const SizedBox(height: 6),
                        _ApprovalDropRow(
                          onOpenLead: _open(dropRequests[i].leadId),
                          request: dropRequests[i],
                          lead: _leadFor(dropRequests[i].leadId),
                          onApprove: onApproveDrop == null
                              ? null
                              : () => onApproveDrop!(dropRequests[i]),
                          onReject: onRejectDrop == null
                              ? null
                              : () => onRejectDrop!(dropRequests[i]),
                        ),
                      ],
                      for (var i = 0; i < reopenRequests.length; i++) ...[
                        if (i > 0 ||
                            visits.isNotEmpty ||
                            signedRequests.isNotEmpty ||
                            dropRequests.isNotEmpty)
                          const SizedBox(height: 6),
                        _ApprovalReopenRow(
                          request: reopenRequests[i],
                          lead: _leadFor(reopenRequests[i].leadId),
                          onOpenLead: _open(reopenRequests[i].leadId),
                          onApprove: onApproveReopen == null
                              ? null
                              : () => onApproveReopen!(reopenRequests[i]),
                          onReject: onRejectReopen == null
                              ? null
                              : () => onRejectReopen!(reopenRequests[i]),
                        ),
                      ],
                      for (var i = 0; i < reviews.length; i++) ...[
                        if (i > 0 ||
                            visits.isNotEmpty ||
                            signedRequests.isNotEmpty ||
                            dropRequests.isNotEmpty ||
                            reopenRequests.isNotEmpty)
                          const SizedBox(height: 6),
                        _ApprovalReviewRow(
                          onOpenLead: _open(reviews[i].leadId),
                          review: reviews[i],
                          lead: _leadFor(reviews[i].leadId),
                          onOpen: onOpenReview == null
                              ? null
                              : () => onOpenReview!(reviews[i]),
                          onApprove: onApproveReview == null
                              ? null
                              : () => onApproveReview!(reviews[i]),
                          onReject: onRejectReview == null
                              ? null
                              : () => onRejectReview!(reviews[i]),
                        ),
                      ],
                      for (var i = 0; i < monthlyTargets.length; i++) ...[
                        if (i > 0 ||
                            visits.isNotEmpty ||
                            signedRequests.isNotEmpty ||
                            dropRequests.isNotEmpty ||
                            reopenRequests.isNotEmpty ||
                            reviews.isNotEmpty)
                          const SizedBox(height: 6),
                        _ApprovalMonthlyTargetRow(
                          submission: monthlyTargets[i],
                          onApprove: onApproveMonthlyTarget == null
                              ? null
                              : () =>
                                  onApproveMonthlyTarget!(monthlyTargets[i]),
                          onReject: onRejectMonthlyTarget == null
                              ? null
                              : () =>
                                  onRejectMonthlyTarget!(monthlyTargets[i]),
                          onEdit: onEditMonthlyTarget == null
                              ? null
                              : () => onEditMonthlyTarget!(monthlyTargets[i]),
                        ),
                      ],
                      for (var i = 0; i < changeRequests.length; i++) ...[
                        if (i > 0 || beforeEdits > 0)
                          const SizedBox(height: 6),
                        _ApprovalLeadEditRow(
                          icon: Icons.edit_note_rounded,
                          heading: 'Info change',
                          leadId: changeRequests[i].leadId,
                          lead: _leadFor(changeRequests[i].leadId),
                          by: changeRequests[i].requestedByName,
                          at: changeRequests[i].createdAt,
                          lines: [
                            for (final c in changeRequests[i].changes)
                              '${c.label}: ${c.oldValue.trim().isEmpty ? '(blank)' : c.oldValue.trim()} → ${c.newValue.trim().isEmpty ? '(blank)' : c.newValue.trim()}',
                          ],
                          onOpenLead: _open(changeRequests[i].leadId),
                          onApprove: onApproveChange == null
                              ? null
                              : () => onApproveChange!(changeRequests[i]),
                          onReject: onRejectChange == null
                              ? null
                              : () => onRejectChange!(changeRequests[i]),
                        ),
                      ],
                      for (var i = 0; i < renameRequests.length; i++) ...[
                        if (i > 0 || beforeEdits + changeRequests.length > 0)
                          const SizedBox(height: 6),
                        _ApprovalLeadEditRow(
                          icon: Icons.drive_file_rename_outline_rounded,
                          heading: 'Rename',
                          leadId: renameRequests[i].leadId,
                          lead: _leadFor(renameRequests[i].leadId),
                          by: renameRequests[i].requestedByName,
                          at: renameRequests[i].createdAt,
                          lines: [
                            '"${renameRequests[i].previousName}" → "${renameRequests[i].requestedName}"',
                          ],
                          onOpenLead: _open(renameRequests[i].leadId),
                          onApprove: onApproveRename == null
                              ? null
                              : () => onApproveRename!(renameRequests[i]),
                          onReject: onRejectRename == null
                              ? null
                              : () => onRejectRename!(renameRequests[i]),
                        ),
                      ],
                    ],
                  ),
        ],
      ),
    );
  }
}

/// A change to a lead's details (or its name) waiting on Management.
class _ApprovalLeadEditRow extends StatefulWidget {
  final IconData icon;
  final String heading;
  final String leadId;
  final LandLead? lead;
  final String by;
  final DateTime at;
  final List<String> lines;
  final VoidCallback? onOpenLead;
  final Future<void> Function()? onApprove;
  final Future<void> Function()? onReject;

  const _ApprovalLeadEditRow({
    required this.icon,
    required this.heading,
    required this.leadId,
    required this.lead,
    required this.by,
    required this.at,
    required this.lines,
    this.onOpenLead,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<_ApprovalLeadEditRow> createState() => _ApprovalLeadEditRowState();
}

class _ApprovalLeadEditRowState extends State<_ApprovalLeadEditRow> {
  bool _busy = false;

  Future<void> _act(Future<void> Function()? fn) async {
    if (fn == null || _busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final title = w.lead == null
        ? 'Lead #${w.leadId}'
        : '#${w.leadId} ${w.lead!.displayName}';
    final color = AppColors.primary;
    final days = DateTime.now().difference(w.at).inDays;
    final when = days <= 0
        ? 'today'
        : days == 1
            ? 'yesterday'
            : '$days days ago';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(w.icon, size: 16, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${w.heading} · $title',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.fomraTextPrimary),
              ),
            ),
          ]),
          const SizedBox(height: 3),
          Text(
            '${w.by.trim().isEmpty ? 'Executive' : w.by.trim()} · $when',
            style: TextStyle(fontSize: 11.5, color: context.fomraTextSecondary),
          ),
          if (w.onOpenLead != null)
            _OpenLeadLink(leadId: w.leadId, onTap: w.onOpenLead!),
          for (final line in w.lines) ...[
            const SizedBox(height: 3),
            Text(line,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12.5, color: context.fomraTextPrimary)),
          ],
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            OutlinedButton(
              onPressed: _busy ? null : () => _act(w.onReject),
              style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  visualDensity: VisualDensity.compact),
              child: const Text('Reject'),
            ),
            const SizedBox(width: 6),
            FilledButton(
              onPressed: _busy ? null : () => _act(w.onApprove),
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.success,
                  visualDensity: VisualDensity.compact),
              child: const Text('Approve'),
            ),
          ]),
        ],
      ),
    );
  }
}

/// An executive's request to reopen a dropped lead.
class _ApprovalReopenRow extends StatefulWidget {
  final LeadReopenRequest request;
  final LandLead? lead;
  final VoidCallback? onOpenLead;
  final Future<void> Function()? onApprove;
  final Future<void> Function()? onReject;

  const _ApprovalReopenRow({
    required this.request,
    required this.lead,
    this.onOpenLead,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<_ApprovalReopenRow> createState() => _ApprovalReopenRowState();
}

class _ApprovalReopenRowState extends State<_ApprovalReopenRow> {
  bool _busy = false;

  Future<void> _act(Future<void> Function()? fn) async {
    if (fn == null || _busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final title = widget.lead == null
        ? 'Lead #${r.leadId}'
        : '#${r.leadId} ${widget.lead!.displayName}';
    const color = Color(0xFFB45309);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.replay_rounded, size: 16, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Reopen request · $title',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.fomraTextPrimary),
              ),
            ),
          ]),
          const SizedBox(height: 3),
          Text(
            '${r.requestedByName} · ${r.requestedLabel} · into ${r.targetStatus.label}',
            style: TextStyle(fontSize: 11.5, color: context.fomraTextSecondary),
          ),
          if (widget.onOpenLead != null)
            _OpenLeadLink(leadId: r.leadId, onTap: widget.onOpenLead!),
          if (r.reason.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('"${r.reason.trim()}"',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: context.fomraTextPrimary)),
          ],
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            OutlinedButton(
              onPressed: _busy ? null : () => _act(widget.onReject),
              style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  visualDensity: VisualDensity.compact),
              child: const Text('Reject'),
            ),
            const SizedBox(width: 6),
            FilledButton(
              onPressed: _busy ? null : () => _act(widget.onApprove),
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.success,
                  visualDensity: VisualDensity.compact),
              child: const Text('Approve & reopen'),
            ),
          ]),
        ],
      ),
    );
  }
}

/// An executive's property review waiting for approval.
class _ApprovalReviewRow extends StatefulWidget {
  final VoidCallback? onOpenLead;
  final LeadReview review;
  final LandLead? lead;
  final Future<void> Function()? onOpen;
  final Future<void> Function()? onApprove;
  final Future<void> Function()? onReject;

  const _ApprovalReviewRow({
    this.onOpenLead,
    required this.review,
    required this.lead,
    required this.onOpen,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<_ApprovalReviewRow> createState() => _ApprovalReviewRowState();
}

class _ApprovalReviewRowState extends State<_ApprovalReviewRow> {
  bool _busy = false;

  Future<void> _act(Future<void> Function()? fn) async {
    if (fn == null || _busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.review;
    final title = widget.lead == null
        ? 'Lead #${r.leadId}'
        : '#${r.leadId} ${widget.lead!.displayName}';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.purple.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.purple.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.fact_check_outlined,
                size: 16, color: AppColors.purple),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Property review · $title',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.fomraTextPrimary),
              ),
            ),
          ]),
          const SizedBox(height: 3),
          Text(
            '${r.reviewedBy} · ${r.reviewedLabel}'
            '${r.nextReviewLabel == null ? '' : ' · next ${r.nextReviewLabel}'}',
            style: TextStyle(fontSize: 11.5, color: context.fomraTextSecondary),
          ),
          if (widget.onOpenLead != null)
            _OpenLeadLink(leadId: r.leadId, onTap: widget.onOpenLead!),
          if (r.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(r.notes.trim(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: context.fomraTextPrimary)),
          ],
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (widget.onOpen != null)
              TextButton(
                onPressed: _busy ? null : () => _act(widget.onOpen),
                child: const Text('Review history'),
              ),
            OutlinedButton(
              onPressed: _busy ? null : () => _act(widget.onReject),
              style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  visualDensity: VisualDensity.compact),
              child: const Text('Reject'),
            ),
            const SizedBox(width: 6),
            FilledButton(
              onPressed: _busy ? null : () => _act(widget.onApprove),
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.success,
                  visualDensity: VisualDensity.compact),
              child: const Text('Approve'),
            ),
          ]),
        ],
      ),
    );
  }
}

class _ApprovalMonthlyTargetRow extends StatefulWidget {
  final MonthlyTargetSubmission submission;
  final Future<void> Function()? onApprove;
  final Future<void> Function()? onReject;
  final Future<void> Function()? onEdit;

  const _ApprovalMonthlyTargetRow({
    required this.submission,
    required this.onApprove,
    required this.onReject,
    required this.onEdit,
  });

  @override
  State<_ApprovalMonthlyTargetRow> createState() =>
      _ApprovalMonthlyTargetRowState();
}

class _ApprovalMonthlyTargetRowState extends State<_ApprovalMonthlyTargetRow> {
  bool _busy = false;

  Future<void> _act(Future<void> Function()? fn) async {
    if (fn == null || _busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _valuesSummary(Map<String, int> values) {
    final parts = [
      for (final c in TargetCategory.values)
        if (values.containsKey(c.key)) '${c.label} ${values[c.key]}',
    ];
    return parts.isEmpty ? '—' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.submission;
    final name =
        s.employeeName.isEmpty ? s.employeeEmail : s.employeeName;
    final meta = [
      if (s.employeeCode.isNotEmpty) 'ID ${s.employeeCode}',
      if (s.department.isNotEmpty) s.department,
      if (s.designation.isNotEmpty) s.designation,
      s.monthLabel,
      'Submitted ${s.submittedAt.day}/${s.submittedAt.month}/${s.submittedAt.year}',
    ].join(' · ');
    final values = s.approvedValues ?? s.submittedValues;
    final statusColor = s.status.color;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: statusColor.withValues(alpha: 0.24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.flag_outlined, color: statusColor, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.fomraTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      style: TextStyle(
                        fontSize: 11,
                        color: context.fomraTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  s.status.label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _valuesSummary(values),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: context.fomraTextSecondary,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, c) {
            final edit = OutlinedButton(
              onPressed: _busy ? null : () => _act(widget.onEdit),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 8),
              ),
              child: const Text('Edit Targets'),
            );
            final reject = OutlinedButton(
              onPressed: _busy ? null : () => _act(widget.onReject),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: BorderSide(
                    color: AppColors.error.withValues(alpha: 0.4)),
                padding: const EdgeInsets.symmetric(vertical: 8),
              ),
              child: const Text('Reject'),
            );
            final approve = FilledButton(
              onPressed: _busy ? null : () => _act(widget.onApprove),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.success,
                padding: const EdgeInsets.symmetric(vertical: 8),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Approve'),
            );
            if (c.maxWidth < 360) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  approve,
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: edit),
                    const SizedBox(width: 8),
                    Expanded(child: reject),
                  ]),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: edit),
                const SizedBox(width: 8),
                Expanded(child: reject),
                const SizedBox(width: 8),
                Expanded(child: approve),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _ApprovalSignedRow extends StatefulWidget {
  final VoidCallback? onOpenLead;
  final LandLeadSignedRequest request;
  final LandLead? lead;
  final Future<void> Function()? onApprove;
  final Future<void> Function()? onReject;

  const _ApprovalSignedRow({
    this.onOpenLead,
    required this.request,
    required this.lead,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<_ApprovalSignedRow> createState() => _ApprovalSignedRowState();
}

class _ApprovalSignedRowState extends State<_ApprovalSignedRow> {
  bool _busy = false;

  Future<void> _act(Future<void> Function()? fn) async {
    if (fn == null || _busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final req = widget.request;
    final lead = widget.lead;
    final ownerLabel = lead?.displayName ?? 'Lead #${req.leadId}';
    final attachments = req.photoUrls.length;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: LeadStatus.signed.color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: LeadStatus.signed.color.withValues(alpha: 0.24),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: LeadStatus.signed.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.check_circle,
                    color: LeadStatus.signed.color, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Project Signed · $ownerLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.fomraTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (req.requestedByName.isNotEmpty) req.requestedByName,
                        '$attachments file${attachments == 1 ? '' : 's'}',
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 11,
                        color: context.fomraTextSecondary,
                      ),
                    ),
                    if (widget.onOpenLead != null)
                      _OpenLeadLink(leadId: req.leadId, onTap: widget.onOpenLead!),
                  ],
                ),
              ),
            ],
          ),
          if (req.note.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              req.note.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: context.fomraTextSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _act(widget.onReject),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: BorderSide(
                        color: AppColors.error.withValues(alpha: 0.4)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  child: const Text('Reject'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : () => _act(widget.onApprove),
                  style: FilledButton.styleFrom(
                    backgroundColor: LeadStatus.signed.color,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Approve & Sign'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ApprovalDropRow extends StatefulWidget {
  final VoidCallback? onOpenLead;
  final LeadDropApprovalRequest request;
  final LandLead? lead;
  final Future<void> Function()? onApprove;
  final Future<void> Function()? onReject;

  const _ApprovalDropRow({
    this.onOpenLead,
    required this.request,
    required this.lead,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<_ApprovalDropRow> createState() => _ApprovalDropRowState();
}

class _ApprovalDropRowState extends State<_ApprovalDropRow> {
  bool _busy = false;

  Future<void> _act(Future<void> Function()? fn) async {
    if (fn == null || _busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final req = widget.request;
    final lead = widget.lead;
    final ownerLabel = lead?.displayName ?? 'Lead #${req.leadId}';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.cancel_schedule_send_outlined,
                    color: AppColors.error, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Drop request · $ownerLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.fomraTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (req.requestedByName.isNotEmpty) req.requestedByName,
                        req.reason.label,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 11,
                        color: context.fomraTextSecondary,
                      ),
                    ),
                    if (widget.onOpenLead != null)
                      _OpenLeadLink(leadId: req.leadId, onTap: widget.onOpenLead!),
                  ],
                ),
              ),
            ],
          ),
          if (req.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              req.notes.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: context.fomraTextSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _act(widget.onReject),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: BorderSide(
                        color: AppColors.error.withValues(alpha: 0.4)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  child: const Text('Reject'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : () => _act(widget.onApprove),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Approve & Drop'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ApprovalVisitRow extends StatefulWidget {
  final VoidCallback? onOpenLead;
  final LandLeadSiteVisit visit;
  final LandLead? lead;
  final Future<void> Function() onReview;
  final Future<void> Function() onApprove;
  final Future<void> Function() onReject;

  const _ApprovalVisitRow({
    this.onOpenLead,
    required this.visit,
    required this.lead,
    required this.onReview,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<_ApprovalVisitRow> createState() => _ApprovalVisitRowState();
}

class _ApprovalVisitRowState extends State<_ApprovalVisitRow> {
  bool _busy = false;

  Future<void> _act(Future<void> Function() fn) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visit = widget.visit;
    final lead = widget.lead;
    final displayName = lead?.displayName ?? 'Lead #${visit.leadId}';
    final showId = displayName != 'Lead #${visit.leadId}';
    final subtitleParts = <String>[
      displayName,
      if (showId) '#${visit.leadId}',
      if (visit.loggedByName.isNotEmpty) 'Requested by ${visit.loggedByName}',
      _portalFormatVisitDateTime(visit.visitedAt.toLocal()),
    ];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _busy ? null : () => _act(widget.onReview),
        borderRadius: BorderRadius.circular(8),
        child: Ink(
          decoration: BoxDecoration(
            color: context.fomraSurfaceVar.withValues(
              alpha: context.isDarkMode ? 0.55 : 0.65,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: context.fomraBorder),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 520;
              final info = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.apartment_outlined,
                      color: AppColors.warning,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Management site visit',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: context.fomraTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitleParts.join(' · '),
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.2,
                            color: context.fomraTextSecondary,
                          ),
                        ),
                        if (widget.onOpenLead != null)
                          _OpenLeadLink(
                              leadId: visit.leadId, onTap: widget.onOpenLead!),
                      ],
                    ),
                  ),
                ],
              );

              final actions = _busy
                  ? const Padding(
                      padding: EdgeInsets.all(6),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton(
                          onPressed: () => _act(widget.onReject),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.error,
                            side: BorderSide(
                              color: AppColors.error.withValues(alpha: 0.45),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('Reject'),
                        ),
                        const SizedBox(width: 6),
                        FilledButton(
                          onPressed: () => _act(widget.onApprove),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('Approve'),
                        ),
                      ],
                    );

              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    info,
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: actions),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: info),
                  const SizedBox(width: 12),
                  actions,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class PortalTeamPerf {
  final String name;
  final String designation;
  final int total;
  final int today;
  final double percent;
  final int rank;
  final String statusLabel;
  final StatusTone tone;

  const PortalTeamPerf({
    required this.name,
    required this.designation,
    required this.total,
    required this.today,
    required this.percent,
    required this.rank,
    required this.statusLabel,
    required this.tone,
  });

  PortalTeamPerf copyWith({int? rank}) => PortalTeamPerf(
        name: name,
        designation: designation,
        total: total,
        today: today,
        percent: percent,
        rank: rank ?? this.rank,
        statusLabel: statusLabel,
        tone: tone,
      );
}

int _leadStatusPerformanceWeight(LeadStatus status) {
  return switch (status) {
    LeadStatus.signed => 100,
    LeadStatus.legal => 80,
    LeadStatus.negotiation => 65,
    // Management meeting completed sits between the owner meeting and
    // negotiation in the pipeline.
    LeadStatus.managementMeetingCompleted => 55,
    LeadStatus.prospectMeetingCompleted => 45,
    LeadStatus.prospectMeetingPending => 25,
    LeadStatus.onHold => 20,
    LeadStatus.dropped => 0,
  };
}

double _conversionScore(List<LandLead> leads) {
  if (leads.isEmpty) return 0;
  final signed = leads.where((l) => l.status == LeadStatus.signed).length;
  return signed / leads.length;
}

double _statusScore(List<LandLead> leads) {
  if (leads.isEmpty) return 0;
  final sum = leads.fold<double>(
    0,
    (acc, lead) => acc + _leadStatusPerformanceWeight(lead.status),
  );
  return (sum / leads.length) / 100;
}

double _compositePerformanceScore({
  required List<LandLead> leads,
  required int maxCount,
}) {
  final conversionScore = _conversionScore(leads);
  final statusScore = _statusScore(leads);
  final volumeScore = maxCount == 0 ? 0.0 : leads.length / maxCount;
  return (0.40 * conversionScore +
          0.35 * statusScore +
          0.25 * volumeScore)
      .clamp(0.0, 1.0);
}

(String, StatusTone) _performanceStatusFromScore(double score) {
  return switch (score) {
    >= 0.80 => ('Top performer', StatusTone.success),
    >= 0.55 => ('On track', StatusTone.primary),
    >= 0.30 => ('Needs boost', StatusTone.warning),
    _ => ('Low activity', StatusTone.danger),
  };
}

List<PortalTeamPerf> buildPortalTeamPerformance(List<LandLead> leads) {
  final employeeMap = <String, String>{};
  for (final employee in AppStore.instance.employees) {
    if (employee.fullName.trim().isEmpty) continue;
    employeeMap[employee.fullName.trim()] = employee.designation.trim();
  }

  final now = DateTime.now();
  final byUser = <String, List<LandLead>>{};
  for (final lead in leads) {
    final name = lead.createdByName.trim();
    if (name.isEmpty || name.toLowerCase() == 'management') continue;
    byUser.putIfAbsent(name, () => []).add(lead);
  }

  final maxCount = byUser.values.isEmpty
      ? 1
      : byUser.values.map((e) => e.length).reduce((a, b) => a > b ? a : b);

  final rows = byUser.entries.map((entry) {
    final personLeads = entry.value;
    final total = personLeads.length;
    final today =
        personLeads.where((l) => portalIsSameDay(l.addedOn, now)).length;
    final composite = _compositePerformanceScore(
      leads: personLeads,
      maxCount: maxCount,
    );
    final status = _performanceStatusFromScore(composite);
    return PortalTeamPerf(
      name: entry.key,
      designation: employeeMap[entry.key] ?? '',
      total: total,
      today: today,
      percent: composite,
      rank: 0,
      statusLabel: status.$1,
      tone: status.$2,
    );
  }).toList()
    ..sort((a, b) => b.percent.compareTo(a.percent));

  for (var i = 0; i < rows.length; i++) {
    rows[i] = rows[i].copyWith(rank: i + 1);
  }
  return rows;
}

class PortalPerformanceRow extends StatefulWidget {
  final PortalTeamPerf data;
  final List<LandLead> leads;
  final ValueChanged<LandLead>? onViewLead;

  const PortalPerformanceRow({
    super.key,
    required this.data,
    this.leads = const [],
    this.onViewLead,
  });

  @override
  State<PortalPerformanceRow> createState() => _PortalPerformanceRowState();
}

class _PortalPerformanceRowState extends State<PortalPerformanceRow> {
  static const _expandMs = Duration(milliseconds: 280);
  bool _expanded = false;
  bool _hovered = false;

  String _priorityLabel(LandLead lead) {
    return switch (lead.status) {
      LeadStatus.signed => 'Low',
      LeadStatus.dropped => 'Low',
      LeadStatus.onHold => 'Low',
      LeadStatus.prospectMeetingCompleted => 'Medium',
      LeadStatus.legal => 'Medium',
      _ => 'High',
    };
  }

  StatusTone _priorityTone(LandLead lead) {
    return switch (lead.status) {
      LeadStatus.signed => StatusTone.success,
      LeadStatus.dropped => StatusTone.neutral,
      LeadStatus.onHold => StatusTone.neutral,
      LeadStatus.prospectMeetingCompleted => StatusTone.warning,
      LeadStatus.legal => StatusTone.warning,
      _ => StatusTone.danger,
    };
  }

  String _fmtDate(DateTime dt) => '${dt.day}/${dt.month}/${dt.year}';

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final accent = data.rank == 1
        ? AppColors.warning
        : data.rank == 2
            ? AppColors.primary
            : AppColors.purple;
    final initials = data.name.trim().isEmpty
        ? '?'
        : data.name
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((e) => e[0])
            .join();

    final leads = widget.leads;
    final activeLeads = leads.where((l) => l.status.isActive).length;
    final closedLeads = leads.where((l) => l.status.isAcquired).length;
    final conversionRate = leads.isEmpty ? 0 : ((closedLeads / leads.length) * 100).round();

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: _expandMs,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: context.fomraSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: _expanded
                ? AppColors.primary.withValues(alpha: 0.26)
                : context.fomraBorder.withValues(alpha: _hovered ? 0.9 : 0.75),
          ),
          boxShadow: _hovered || _expanded ? context.fomraCardShadow : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 10),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          initials.toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    data.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: context.fomraTextPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  '#${data.rank}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: data.percent),
                              duration: AppMotion.slow,
                              curve: AppMotion.curve,
                              builder: (_, value, __) => Row(
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: LinearProgressIndicator(
                                        value: value,
                                        minHeight: 4.5,
                                        backgroundColor:
                                            accent.withValues(alpha: 0.12),
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(accent),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${(value * 100).round()}%',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: context.fomraTextPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                StatusChip(label: data.statusLabel, tone: data.tone),
                                _TinyStat(label: 'Leads', value: '${data.total}'),
                                _TinyStat(label: 'Today', value: '${data.today}'),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: _expanded ? 0.5 : 0,
                        duration: _expandMs,
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 22,
                          color: context.fomraTextSecondary,
                        ),
                      ),
                    ],
                  ),
                  AnimatedSize(
                    duration: _expandMs,
                    curve: Curves.easeOutCubic,
                    child: !_expanded
                        ? const SizedBox.shrink()
                        : Column(
                            children: [
                              const SizedBox(height: 12),
                              const Divider(height: 1),
                              const SizedBox(height: 12),
                              _PerformanceSummaryRow(
                                totalLeads: leads.length,
                                activeLeads: activeLeads,
                                closedDeals: closedLeads,
                                conversionRate: conversionRate,
                              ),
                              const SizedBox(height: 10),
                              if (leads.isEmpty)
                                _PerformanceEmptyState(name: data.name)
                              else
                                _PerformanceLeadList(
                                  leads: leads,
                                  fmtDate: _fmtDate,
                                  priorityLabel: _priorityLabel,
                                  priorityTone: _priorityTone,
                                  onViewLead: widget.onViewLead,
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PerformanceSummaryRow extends StatelessWidget {
  final int totalLeads;
  final int activeLeads;
  final int closedDeals;
  final int conversionRate;

  const _PerformanceSummaryRow({
    required this.totalLeads,
    required this.activeLeads,
    required this.closedDeals,
    required this.conversionRate,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _TinyStat(label: 'Total Sites', value: '$totalLeads'),
        _TinyStat(label: 'Active Sites', value: '$activeLeads'),
        _TinyStat(label: 'Closed Deals', value: '$closedDeals'),
        _TinyStat(label: 'Conversion Rate', value: '$conversionRate%'),
      ],
    );
  }
}

StatusTone _statusTone(LeadStatus status) {
  return switch (status) {
    LeadStatus.prospectMeetingPending => StatusTone.primary,
    LeadStatus.prospectMeetingCompleted => StatusTone.warning,
    LeadStatus.managementMeetingCompleted => StatusTone.primary,
    LeadStatus.negotiation => StatusTone.danger,
    LeadStatus.legal => StatusTone.warning,
    LeadStatus.signed => StatusTone.success,
    LeadStatus.dropped => StatusTone.neutral,
    LeadStatus.onHold => StatusTone.neutral,
  };
}

class _PerformanceLeadList extends StatelessWidget {
  final List<LandLead> leads;
  final String Function(DateTime) fmtDate;
  final String Function(LandLead) priorityLabel;
  final StatusTone Function(LandLead) priorityTone;
  final ValueChanged<LandLead>? onViewLead;

  const _PerformanceLeadList({
    required this.leads,
    required this.fmtDate,
    required this.priorityLabel,
    required this.priorityTone,
    required this.onViewLead,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _LeadHeaderRow(),
        const SizedBox(height: 8),
        for (final lead in leads) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: context.fomraSurfaceVar.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.fomraBorder.withValues(alpha: 0.5)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  flex: 18,
                  child: Text(
                    lead.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextPrimary,
                    ),
                  ),
                ),
                Expanded(
                  flex: 20,
                  child: Text(
                    '${lead.landType.label} • ${lead.village.isNotEmpty ? lead.village : lead.location}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.fomraTextSecondary,
                    ),
                  ),
                ),
                Expanded(
                  flex: 11,
                  child: StatusChip(label: lead.status.label, tone: _statusTone(lead.status)),
                ),
                Expanded(
                  flex: 9,
                  child: StatusChip(label: priorityLabel(lead), tone: priorityTone(lead)),
                ),
                Expanded(
                  flex: 10,
                  child: Text(
                    fmtDate(lead.addedOn.toLocal()),
                    style: TextStyle(fontSize: 11, color: context.fomraTextSecondary),
                  ),
                ),
                Expanded(
                  flex: 10,
                  child: Text(
                    fmtDate(lead.addedOn.toLocal()),
                    style: TextStyle(fontSize: 11, color: context.fomraTextSecondary),
                  ),
                ),
                Expanded(
                  flex: 7,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: onViewLead == null ? null : () => onViewLead!(lead),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('View'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (lead != leads.last) const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _LeadHeaderRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    TextStyle style = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: context.fomraTextSecondary,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(flex: 18, child: Text('Lead Name', style: style)),
          Expanded(flex: 20, child: Text('Property / Location', style: style)),
          Expanded(flex: 11, child: Text('Current Stage', style: style)),
          Expanded(flex: 9, child: Text('Priority', style: style)),
          Expanded(flex: 10, child: Text('Last Activity', style: style)),
          Expanded(flex: 10, child: Text('Assigned Date', style: style)),
          Expanded(flex: 7, child: Text('Action', style: style)),
        ],
      ),
    );
  }
}

class _PerformanceEmptyState extends StatelessWidget {
  final String name;
  const _PerformanceEmptyState({required this.name});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.fomraSurfaceVar.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.fomraBorder.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          Icon(Icons.inbox_outlined, color: context.fomraTextSecondary),
          const SizedBox(height: 8),
          Text(
            'No leads assigned to $name',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: context.fomraTextPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Leads assigned to this employee will appear here.',
            style: TextStyle(fontSize: 12, color: context.fomraTextSecondary),
          ),
        ],
      ),
    );
  }
}

class _TinyStat extends StatelessWidget {
  final String label;
  final String value;

  const _TinyStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.fomraSurfaceVar,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: context.fomraTextSecondary,
        ),
      ),
    );
  }
}

class PortalSectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget child;

  const PortalSectionCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      radius: AppColors.radiusLg,
      interactive: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: title,
            subtitle: subtitle,
            icon: icon,
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
          ),
          child,
        ],
      ),
    );
  }
}

/// Wider home content — ~94% of viewport on desktop.
Widget portalHomeWidthConstraint(BuildContext context, Widget child) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final isWide = FomraLayout.isDesktop(context);
      final maxW = isWide ? constraints.maxWidth * 0.94 : constraints.maxWidth;
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: child,
        ),
      );
    },
  );
}

class PortalEmptyHint extends StatelessWidget {
  final String hint;

  const PortalEmptyHint({super.key, required this.hint});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Text(
        hint,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          color: context.fomraTextTertiary,
        ),
      ),
    );
  }
}

/// Premium profile dropdown anchored to a tap on the home header chip.
Future<String?> showPortalProfileMenu({
  required BuildContext context,
  required Offset anchor,
  required String name,
  required String role,
  required String initial,
  String? email,
}) {
  final media = MediaQuery.of(context);
  const menuWidth = 252.0;
  var left = anchor.dx - menuWidth + 48;
  left = left.clamp(12.0, media.size.width - menuWidth - 12.0);
  final top = (anchor.dy + 10).clamp(
    media.padding.top + 8,
    media.size.height - 280,
  );

  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss profile menu',
    barrierColor: Colors.black.withValues(alpha: 0.08),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, animation, secondaryAnimation) {
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
          Positioned(
            left: left,
            top: top,
            width: menuWidth,
            child: _PortalProfileMenuPanel(
              name: name,
              role: role,
              email: email,
              onSelect: (value) => Navigator.of(context).pop(value),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
          alignment: Alignment.topCenter,
          child: child,
        ),
      );
    },
  );
}

class _PortalProfileMenuPanel extends StatelessWidget {
  final String name;
  final String role;
  final String? email;
  final ValueChanged<String> onSelect;

  const _PortalProfileMenuPanel({
    required this.name,
    required this.role,
    this.email,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: context.fomraSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.fomraBorder),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F0F172A),
              blurRadius: 32,
              offset: Offset(0, 12),
            ),
            BoxShadow(
              color: Color(0x0A0F172A),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Row(
                  children: [
                    ProfileAvatar(
                      email: email,
                      name: name,
                      radius: 20,
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: context.fomraTextPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            role,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.fomraTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: context.fomraBorder),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Builder(
                  builder: (context) {
                    final hasPhoto =
                        ProfilePhotoService.instance.hasPhotoFor(email);
                    return _PortalProfileMenuItem(
                      icon: hasPhoto
                          ? Icons.edit_outlined
                          : Icons.add_a_photo_outlined,
                      label: hasPhoto
                          ? 'Edit Profile Photo'
                          : 'Upload Profile Photo',
                      subtitle: hasPhoto
                          ? 'Re-crop or replace it'
                          : 'Set your account picture',
                      onTap: () => onSelect('upload_photo'),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                child: _PortalProfileMenuItem(
                  icon: Icons.lock_outline_rounded,
                  label: 'Change Password',
                  subtitle: 'Update your password',
                  onTap: () => onSelect('change_password'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Divider(height: 1, color: context.fomraBorder),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: _PortalProfileMenuItem(
                  icon: Icons.logout_rounded,
                  label: 'Sign Out',
                  destructive: true,
                  onTap: () => onSelect('sign_out'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PortalProfileMenuItem extends StatefulWidget {
  final IconData icon;
  final String label;
  final String? subtitle;
  final bool destructive;
  final VoidCallback onTap;

  const _PortalProfileMenuItem({
    required this.icon,
    required this.label,
    this.subtitle,
    this.destructive = false,
    required this.onTap,
  });

  @override
  State<_PortalProfileMenuItem> createState() => _PortalProfileMenuItemState();
}

class _PortalProfileMenuItemState extends State<_PortalProfileMenuItem> {
  bool _hovered = false;

  static const _destructive = Color(0xFFDC2626);

  @override
  Widget build(BuildContext context) {
    final accent =
        widget.destructive ? _destructive : context.fomraTextPrimary;
    final iconColor = widget.destructive ? _destructive : AppColors.primary;
    final hoverBg = context.fomraHoverBg;
    final iconBg = context.fomraIconChipBg;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            height: widget.subtitle == null ? 50 : 52,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _hovered ? hoverBg : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                AnimatedScale(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  scale: _hovered ? 1.06 : 1,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: widget.destructive
                          ? _destructive.withValues(alpha: 0.08)
                          : iconBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      widget.icon,
                      size: 20,
                      color: iconColor,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                      if (widget.subtitle != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: context.fomraTextSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Open lead #135 ›" — opens the lead a request is about.
class _OpenLeadLink extends StatelessWidget {
  final String leadId;
  final VoidCallback onTap;

  const _OpenLeadLink({required this.leadId, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.open_in_new_rounded,
                size: 13, color: AppColors.primary),
            const SizedBox(width: 4),
            Text(
              'Open lead #$leadId',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
                decoration: TextDecoration.underline,
                decorationColor: AppColors.primary,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
