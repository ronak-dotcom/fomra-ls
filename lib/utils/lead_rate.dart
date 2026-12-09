import '../models/land_lead.dart';
import '../widgets/terms_deal_selector.dart';
import 'lead_location_parser.dart';

const double _crore = 10000000;
const double _lakh = 100000;
const double _sqftPerAcre = 43560;

/// What a lead's deal terms say about money: the rate per acre, the total
/// for its extent and the term itself. Read from the Terms text the team
/// typed, which comes in many shapes ("₹3.75 Cr", "5 cr per acre", "5",
/// "Rs. 3500 psf", "10 Lakhs per cent", "30 cr total extent" …).
class LeadRate {
  /// Outright Purchase, Joint Venture, Marketing, Deferred Payment, or ''.
  final String term;

  /// Rupees per acre, when the terms give a rate (or a total and the extent
  /// is known).
  final double? perAcre;

  /// Rupees per sq ft, when that is how the rate was typed.
  final double? perSqft;

  /// Rupees for the whole extent.
  final double? total;

  /// The extent in acres (0 when unknown).
  final double acres;

  /// The rate exactly as typed ('' when none).
  final String typed;

  /// Joint Venture: sharing ratio; Marketing: number of plots.
  final String sharingRatio;
  final String plots;

  /// Joint Venture / Marketing advance as typed.
  final String advance;

  /// Marketing: the plot sale rate in rupees per sq ft (not the land's
  /// purchase rate, so it never feeds [perAcre] or [total]).
  final double? plotRatePerSqft;

  /// Marketing: the plot sale rate exactly as typed ('' when none).
  final String plotRateTyped;

  const LeadRate({
    this.term = '',
    this.perAcre,
    this.perSqft,
    this.total,
    this.acres = 0,
    this.typed = '',
    this.sharingRatio = '',
    this.plots = '',
    this.advance = '',
    this.plotRatePerSqft,
    this.plotRateTyped = '',
  });

  bool get isJointVenture => term == 'Joint Venture';
  bool get isMarketing => term == 'Marketing';

  /// Outright Purchase / Deferred Payment / no term: the deal is priced by
  /// a rate.
  bool get isRated => !isJointVenture && !isMarketing;

  /// "Outright", "Joint Venture", "Marketing", "Deferred".
  String get shortTerm => switch (term) {
        'Outright Purchase' => 'Outright',
        'Deferred Payment' => 'Deferred',
        _ => term,
      };

  static LeadRate of(LandLead lead) {
    final sqft = parseLandExtentSqft(lead.landExtent);
    final acres = sqft == null || sqft <= 0 ? 0.0 : sqft / _sqftPerAcre;
    final parsed = parseTermsDeal(lead.accessDetails);
    final term = parsed.primary?.trim() ?? '';
    final config = term.isEmpty ? null : dealConfigByTitle(term);
    final values =
        config == null ? const <String, String>{} : parsed.fields[config.id]!;

    final perSqftTyped = (values['rate_per_sqft'] ?? '').trim();
    final perAcreTyped = (values['rate_per_acre'] ?? '').trim();
    final typed = perAcreTyped.isNotEmpty ? perAcreTyped : perSqftTyped;

    RateReading? reading;
    if (perAcreTyped.isNotEmpty) {
      reading = readRatePerAcre(perAcreTyped);
    } else if (perSqftTyped.isNotEmpty) {
      final psf = _number(perSqftTyped);
      if (psf != null && psf > 0) {
        reading = RateReading(perAcre: psf * _sqftPerAcre, perSqft: psf);
      }
    }

    final plotRateTyped = (values['plot_rate_per_sqft'] ?? '').trim();
    final plotRate = _number(plotRateTyped);

    double? perAcre = reading?.perAcre;
    double? total = reading?.total;
    if (perAcre == null && total != null && acres > 0) perAcre = total / acres;
    if (total == null && perAcre != null && acres > 0) total = perAcre * acres;

    return LeadRate(
      term: term,
      perAcre: perAcre,
      perSqft: reading?.perSqft,
      total: total,
      acres: acres,
      typed: typed,
      sharingRatio: (values['sharing_ratio'] ?? '').trim(),
      plots: (values['number_of_plots'] ?? '').trim(),
      advance: (values['advance_amount'] ?? '').trim(),
      plotRatePerSqft: plotRate != null && plotRate > 0 ? plotRate : null,
      plotRateTyped: plotRateTyped,
    );
  }
}

/// One rate as read from text: per acre, or a total for the extent.
class RateReading {
  final double? perAcre;
  final double? perSqft;
  final double? total;
  const RateReading({this.perAcre, this.perSqft, this.total});
}

double? _number(String t) {
  final m = RegExp(r'\d+(?:\.\d+)?').firstMatch(t.replaceAll(',', ''));
  return m == null ? null : double.tryParse(m.group(0)!);
}

/// An amount with its unit: "3.75 cr", "50 l", "10 lakhs", "₹2,500".
/// [bareAsCrore]: a plain small number means crores (how rates were typed
/// before the Crores / Lakhs boxes).
double? _amount(String t, {bool bareAsCrore = false}) {
  final s = t.toLowerCase().replaceAll(',', '');
  final cr = RegExp(r'(\d+(?:\.\d+)?)\s*(?:cr|crore)').firstMatch(s);
  final lk = RegExp(r'(\d+(?:\.\d+)?)\s*(?:l\b|lakh|lac)').firstMatch(s);
  if (cr != null || lk != null) {
    return (double.tryParse(cr?.group(1) ?? '') ?? 0) * _crore +
        (double.tryParse(lk?.group(1) ?? '') ?? 0) * _lakh;
  }
  final n = _number(s);
  if (n == null) return null;
  if (bareAsCrore && n < 100) return n * _crore;
  return n;
}

/// An amount as typed in the terms ("₹15 Cr", "2.5 cr", "60000000", "5"):
/// rupees, with a bare small number read as crores (how advances were typed
/// before the Crores / Lakhs boxes). Null when it holds no figure.
double? parseRupeeAmount(String raw) {
  final t = raw.trim();
  if (t.isEmpty || t.contains('%')) return null;
  final v = _amount(t, bareAsCrore: true);
  return v == null || v <= 0 ? null : v;
}

/// Reads a "Rate per Acre" as typed. Null when it holds no figure
/// ("Discuss with director").
RateReading? readRatePerAcre(String raw) {
  var t = raw.trim().toLowerCase().replaceAll(',', '');
  if (_number(t) == null) return null;

  // "1.16 acres @ 15 cr": the rate is after the @.
  final at = t.indexOf('@');
  if (at >= 0) t = t.substring(at + 1);

  // Per sq ft: "Rs. 3500 psf", "2500/- per sq ft".
  if (RegExp(r'psf|per\s*sq|/\s*sq|sq\.?\s*ft|sqft').hasMatch(t)) {
    final psf = _number(t);
    return psf == null ? null : RateReading(perAcre: psf * _sqftPerAcre, perSqft: psf);
  }
  // Per cent (1 acre = 100 cents): "Rs. 10 Lakhs per cent".
  if (RegExp(r'per\s*cent|/\s*cent').hasMatch(t)) {
    final perCent = _amount(t);
    return perCent == null ? null : RateReading(perAcre: perCent * 100);
  }
  // A total for the whole land: "30 cr total extent", "60 CR OVER ALL".
  if (RegExp(r'total|over\s*all|whole|entire').hasMatch(t)) {
    final total = _amount(t, bareAsCrore: true);
    return total == null ? null : RateReading(total: total);
  }

  final hasUnit =
      RegExp(r'\d+(?:\.\d+)?\s*(?:cr|crore|lakh|lac|l\b)').hasMatch(t);
  if (hasUnit) {
    final v = _amount(t);
    return v == null || v <= 0 ? null : RateReading(perAcre: v);
  }
  // A bare number: small = crores ("4.5"), mid = per sq ft ("2200"),
  // large = rupees ("40000000").
  final n = _number(t)!;
  if (n <= 0) return null;
  if (n < 100) return RateReading(perAcre: n * _crore);
  if (n < _lakh) return RateReading(perAcre: n * _sqftPerAcre, perSqft: n);
  return RateReading(perAcre: n);
}

/// "₹3.75 Cr", "₹15 Cr", "₹45 L", "₹2,500".
String formatRupees(double rupees) {
  if (rupees >= _crore) {
    final cr = rupees / _crore;
    final s = cr >= 100 ? cr.toStringAsFixed(0) : cr.toStringAsFixed(2);
    return '₹${_trim(s)} Cr';
  }
  if (rupees >= _lakh) {
    return '₹${_trim((rupees / _lakh).toStringAsFixed(1))} L';
  }
  return '₹${_grouped(rupees.round())}';
}

String _trim(String s) =>
    s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;

String _grouped(int n) {
  final s = n.toString();
  if (s.length <= 3) return s;
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// "4.2", "0.87", "12" acres.
String formatAcres(double acres) => _trim(acres.toStringAsFixed(2));
