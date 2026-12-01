import 'package:latlong2/latlong.dart';

import '../models/land_lead.dart';
import 'competitor_analysis.dart' show kmBetween;

/// Which due sites come first: the furthest along, with Signed and On Hold
/// last.
const _visitPriority = [
  LeadStatus.legal,
  LeadStatus.negotiation,
  LeadStatus.managementMeetingCompleted,
  LeadStatus.prospectMeetingCompleted,
  LeadStatus.prospectMeetingPending,
  LeadStatus.signed,
  LeadStatus.onHold,
];

/// Sites management still has to see: every lead that isn't dropped and has
/// no management site visit yet (a rejected one doesn't count). Furthest
/// along first, then the oldest.
List<LandLead> dueForManagementVisit(
  List<LandLead> leads,
  Set<String> visitedLeadIds,
) {
  final due = [
    for (final l in leads)
      if (l.status != LeadStatus.dropped && !visitedLeadIds.contains(l.leadId))
        l,
  ];
  int rank(LandLead l) {
    final i = _visitPriority.indexOf(l.status);
    return i < 0 ? _visitPriority.length : i;
  }

  due.sort((a, b) {
    final s = rank(a).compareTo(rank(b));
    return s != 0 ? s : a.addedOn.compareTo(b.addedOn);
  });
  return due;
}

/// A driving order for the stops: start at the stop furthest from the
/// middle (one end of the trip), then always go to the nearest one left.
/// Stops without a pin go last, in their original order.
List<T> routeOrder<T>(List<T> stops, LatLng? Function(T) pointOf) {
  final pinned = [
    for (final s in stops)
      if (pointOf(s) != null) s,
  ];
  final rest = [
    for (final s in stops)
      if (pointOf(s) == null) s,
  ];
  if (pinned.length < 3) return [...pinned, ...rest];

  final lat = pinned.fold<double>(0, (a, s) => a + pointOf(s)!.latitude) /
      pinned.length;
  final lng = pinned.fold<double>(0, (a, s) => a + pointOf(s)!.longitude) /
      pinned.length;
  final mid = LatLng(lat, lng);

  final left = [...pinned];
  left.sort((a, b) =>
      kmBetween(mid, pointOf(b)!).compareTo(kmBetween(mid, pointOf(a)!)));
  final out = <T>[left.removeAt(0)];
  while (left.isNotEmpty) {
    final at = pointOf(out.last)!;
    var best = 0;
    for (var i = 1; i < left.length; i++) {
      if (kmBetween(at, pointOf(left[i])!) <
          kmBetween(at, pointOf(left[best])!)) {
        best = i;
      }
    }
    out.add(left.removeAt(best));
  }
  return [...out, ...rest];
}

/// Straight-line km from stop to stop (roads are longer).
double routeKm(List<LatLng> points) {
  var km = 0.0;
  for (var i = 1; i < points.length; i++) {
    km += kmBetween(points[i - 1], points[i]);
  }
  return km;
}

/// Google Maps directions through [points] in order, split into links of
/// at most [perLink] stops (each part starts where the last one ended).
List<Uri> googleMapsRoutes(List<LatLng> points, {int perLink = 10}) {
  if (points.isEmpty) return const [];
  String pt(LatLng p) =>
      '${p.latitude.toStringAsFixed(6)},${p.longitude.toStringAsFixed(6)}';
  final links = <Uri>[];
  var start = 0;
  while (true) {
    final end = (start + perLink).clamp(0, points.length);
    final part = points.sublist(start, end);
    links.add(Uri.parse(
        'https://www.google.com/maps/dir/${part.map(pt).join('/')}'));
    if (end >= points.length) break;
    start = end - 1;
  }
  return links;
}
