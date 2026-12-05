import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/google_satellite_tiles.dart';
import '../../models/map_usage.dart';
import '../../services/auth_service.dart';
import '../../services/map_tile_usage.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_theme_context.dart';
import '../../widgets/fomra_app_shell.dart';
import '../../widgets/fomra_breadcrumb.dart';
import '../../widgets/portal_page_layout.dart';
import '../../widgets/ui/app_components.dart';
import '../../widgets/ui/app_feedback.dart';

/// Settings › Map usage: map tiles loaded per day (street, free satellite,
/// Google satellite), this month's Google count against its limit, and the
/// limit itself — past it, maps go back to the free satellite.
class MapUsagePage extends StatefulWidget {
  /// Tests: data instead of loading.
  final List<MapTileUsageRow>? rows;
  final DateTime? today;
  final bool? googleConfigured;

  const MapUsagePage({
    super.key,
    this.rows,
    this.today,
    this.googleConfigured,
  });

  @override
  State<MapUsagePage> createState() => _MapUsagePageState();
}

class _MapUsagePageState extends State<MapUsagePage> {
  static const _limitKey = 'google_tiles_monthly_limit';
  static final _n = NumberFormat.decimalPattern('en_IN');

  List<MapTileUsageRow> _rows = const [];
  bool _loading = true;
  String? _error;
  bool _saving = false;
  final _limit = TextEditingController();

  final _usage = MapTileUsage.instance;

  DateTime get _today => widget.today ?? DateTime.now();
  bool get _googleOn =>
      widget.googleConfigured ?? GoogleSatelliteTiles.isConfigured;

  @override
  void initState() {
    super.initState();
    _limit.text = '${_usage.googleLimit}';
    if (widget.rows != null) {
      _rows = widget.rows!;
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Include this device's tiles not yet saved.
      await _usage.flush();
      await _usage.refreshStatus();
      final since = DateTime(_today.year, _today.month, _today.day - 40);
      final rows = await Supabase.instance.client
          .from('map_tile_usage')
          .select('day, provider, layer, tiles')
          .gte('day', DateFormat('yyyy-MM-dd').format(since));
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final r in rows as List)
            if (MapTileUsageRow.fromRow(Map<String, dynamic>.from(r as Map))
                case final row?)
              row,
        ];
        _limit.text = '${_usage.googleLimit}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _saveLimit() async {
    final value = int.tryParse(_limit.text.replaceAll(',', '').trim());
    if (value == null || value < 0) {
      AppFeedback.warning(context, 'Enter the number of tiles, e.g. 63000.');
      return;
    }
    setState(() => _saving = true);
    try {
      await Supabase.instance.client.from('app_settings').upsert(
        {
          'key': _limitKey,
          'value': value,
          'updated_by': AuthService.instance.currentUser?.email ?? '',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'key',
      );
      await _usage.refreshStatus();
      if (!mounted) return;
      AppFeedback.success(context,
          'Google satellite limit set to ${_n.format(value)} a month.');
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      AppFeedback.error(context, 'Could not save the limit: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = MapUsageSummary.of(_rows, today: _today);
    return FomraAppShell(
      currentRoute: '/settings',
      appBar: FomraSubPageAppBar(
        title: 'Map usage',
        breadcrumbs: FomraBreadcrumbs.forSettingsChild('Map usage'),
      ),
      backgroundColor: context.fomraPageBg,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _narrow(ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  const SectionHeader(
                    title: 'Map usage',
                    subtitle: 'Map tiles loaded by everyone, per day. Google '
                        'satellite is used only while it is inside its '
                        'monthly limit; past it, maps go back to the free '
                        'satellite.',
                    icon: Icons.map_outlined,
                  ),
                  if (_error != null) ...[
                    AppCard(
                      interactive: false,
                      child: Text(
                        'Could not load map usage: $_error',
                        style: TextStyle(
                            fontSize: 12.5, color: context.fomraTextSecondary),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _googleCard(summary),
                  const SizedBox(height: 12),
                  _monthCard(summary),
                  const SizedBox(height: 12),
                  _daysCard(summary),
                  const SizedBox(height: 10),
                  Text(
                    'Counts every tile the app loads. A tile the app already '
                    'has is not counted again, but the browser may still serve '
                    'some from its own cache, so these numbers are a little '
                    "above what a map service bills — on the safe side.",
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: context.fomraTextSecondary,
                    ),
                  ),
                ],
              )),
            ),
    );
  }

  /// Readable width on a desktop: the day table stays compact.
  Widget _narrow(Widget child) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: child,
        ),
      );

  TextStyle get _label => TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
        color: context.fomraTextTertiary,
      );

  Widget _googleCard(MapUsageSummary s) {
    final limit = _usage.googleLimit;
    // The saved count plus this device's tiles not yet saved.
    final used = s.month.google > _usage.googleThisMonth
        ? s.month.google
        : _usage.googleThisMonth;
    final share = limit <= 0 ? 1.0 : (used / limit).clamp(0.0, 1.0);
    final over = used >= limit;
    final color = over
        ? AppColors.error
        : share >= 0.8
            ? AppColors.warning
            : AppColors.success;
    final String status;
    if (!_googleOn) {
      status = 'Not switched on yet (no Google key). The satellite view uses '
          'the free MapTiler / Esri imagery.';
    } else if (over) {
      final next = DateTime(_today.year, _today.month + 1);
      status = 'Limit reached — maps use the free satellite until '
          '${DateFormat('d MMM').format(next)}.';
    } else {
      status = 'In use for the satellite view.';
    }
    return AppCard(
      interactive: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.satellite_alt_outlined, size: 20, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Google satellite · ${DateFormat('MMMM').format(_today)}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.fomraTextPrimary,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(children: [
              TextSpan(
                text: _n.format(used),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              TextSpan(
                text: ' of ${_n.format(limit)} tiles',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: context.fomraTextSecondary,
                ),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 7,
              backgroundColor: color.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          const SizedBox(height: 8),
          Text(status,
              style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: context.fomraTextSecondary)),
          const SizedBox(height: 14),
          Text('MONTHLY LIMIT', style: _label),
          const SizedBox(height: 6),
          Row(children: [
            SizedBox(
              width: 150,
              child: TextField(
                controller: _limit,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  isDense: true,
                  suffixText: 'tiles',
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: _saving ? null : _saveLimit,
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            'On India pricing Google gives 70,000 free calls a month per '
            'product; Map Tiles may get more (up to 700,000). Check Google '
            'Maps Platform › Quotas, and keep this limit about 10% under the '
            'free amount — 63,000 for 70,000.',
            style: TextStyle(
                fontSize: 12, height: 1.35, color: context.fomraTextTertiary),
          ),
        ],
      ),
    );
  }

  Widget _monthCard(MapUsageSummary s) {
    Widget stat(String label, int n, Color color) => Expanded(
          child: Column(children: [
            Text(_n.format(n),
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: color)),
            const SizedBox(height: 2),
            Text(label, textAlign: TextAlign.center, style: _label),
          ]),
        );
    return AppCard(
      interactive: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('All maps · ${DateFormat('MMMM y').format(_today)}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: context.fomraTextPrimary,
              )),
          const SizedBox(height: 12),
          Row(children: [
            stat('STREET', s.month.street, AppColors.info),
            stat('SATELLITE (FREE)', s.month.satellite, AppColors.purple),
            stat('GOOGLE', s.month.google, AppColors.warning),
          ]),
        ],
      ),
    );
  }

  Widget _daysCard(MapUsageSummary s) {
    final rowStyle = TextStyle(
      fontSize: 13,
      color: context.fomraTextPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget cell(String text, {bool first = false, TextStyle? style}) =>
        Expanded(
          flex: first ? 3 : 2,
          child: Text(text,
              textAlign: first ? TextAlign.left : TextAlign.right,
              style: style ?? rowStyle),
        );
    return AppCard(
      interactive: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Last 14 days',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: context.fomraTextPrimary,
              )),
          const SizedBox(height: 10),
          Row(children: [
            cell('DAY', first: true, style: _label),
            cell('STREET', style: _label),
            cell('SATELLITE', style: _label),
            cell('GOOGLE', style: _label),
          ]),
          const SizedBox(height: 4),
          for (final d in s.days)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: context.fomraDivider)),
              ),
              child: Row(children: [
                cell(DateFormat('EEE d MMM').format(d.day), first: true),
                cell(d.street == 0 ? '—' : _n.format(d.street)),
                cell(d.satellite == 0 ? '—' : _n.format(d.satellite)),
                cell(d.google == 0 ? '—' : _n.format(d.google)),
              ]),
            ),
        ],
      ),
    );
  }
}
