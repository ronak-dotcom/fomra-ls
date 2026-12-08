// Red flags near a lead's land: burial / cremation grounds, liquor shops and
// bars, garbage dumps / sewage plants / slaughter houses, high-tension power
// (tower lines, 33 kV lines, sub-stations) and, from the revenue records,
// Government land (burial ground, water body, village natham) next door.
//
// Distances are measured from the EDGE OF THE LAND — the lead's own survey /
// sub-division on the TNGIS revenue map — to the nearest edge of each place
// or line. Only when the land can't be found on the revenue map is the GPS
// pin used instead (a pin at one corner of a 1-acre plot is ~60–90 m from the
// far side, so measuring from it misses neighbours).
//
// Sources:
//   • TNGIS (official Tamil Nadu GIS): TASMAC shops, TNEB HT feeder lines and
//     sub-stations, Government burial-ground lists, and the revenue map
//     (view_fmb: each sub-division's classification — Wet / Dry / Poramboke —
//     and what Government land is: pond, channel, natham, burial ground …);
//   • OpenStreetMap (Overpass): cemeteries, crematoriums, bars, landfills,
//     sewage plants, slaughter houses, transmission lines and towers.
//
// Within 100 m is red, within 500 m amber. 11 kV road-side lines are listed
// (within 100 m) for information only. Revenue: burial ground / water body /
// natham within 100 m is red; a plot within 100 m whose record is not
// digitised is amber ("check records").

// 3: each map item says which revenue plot (survey number) it is in.
const RED_FLAG_VERSION = 4;
const RED_M = 100;
const AMBER_M = 500;
const INFO_M = 100;
const SURVEY_M = 100;
const NEARBY_RECORD_M = 300;
const LAND_SEARCH_M = 400;
const PIN_SLACK_M = 5;
const MAX_PER_KIND = 5;
const MAX_REVENUE_ITEMS = 14;

const KINDS = ['burial', 'wine', 'waste', 'ht', 'revenue'];

const TNGIS_WFS = 'https://tngis.tn.gov.in/tngismaps/wfs';
const TNGIS_TIMEOUT_MS = 15000;
const FMB_LAYER = 'cadastral_analysis:view_fmb';
const CADASTRAL_LAYER = 'cadastral_analysis:view_cadastral';

// ── Geometry (metres, flat-earth around the pin: fine within a few km) ──────

function projector(lat0, lon0) {
  const k = 111320;
  const cos = Math.cos((lat0 * Math.PI) / 180);
  return ([lon, lat]) => [(lon - lon0) * k * cos, (lat - lat0) * k];
}

/** A GeoJSON geometry as projected parts: polygons (outer ring first) and paths. */
function toParts(geometry, project) {
  const polys = [];
  const paths = [];
  if (!geometry || !geometry.type) return { polys, paths };
  const c = geometry.coordinates;
  const ring = (r) => (r || []).map(project);
  switch (geometry.type) {
    case 'Point':
      paths.push([project(c)]);
      break;
    case 'MultiPoint':
      for (const p of c) paths.push([project(p)]);
      break;
    case 'LineString':
      paths.push(ring(c));
      break;
    case 'MultiLineString':
      for (const l of c) paths.push(ring(l));
      break;
    case 'Polygon':
      polys.push(c.map(ring));
      break;
    case 'MultiPolygon':
      for (const p of c) polys.push(p.map(ring));
      break;
    default:
      break;
  }
  return { polys, paths };
}

function pointInRing([px, py], ring) {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i];
    const [xj, yj] = ring[j];
    if ((yi > py) !== (yj > py) && px < ((xj - xi) * (py - yi)) / (yj - yi) + xi) {
      inside = !inside;
    }
  }
  return inside;
}

function pointInPoly(p, rings) {
  if (!rings.length || rings[0].length < 3 || !pointInRing(p, rings[0])) return false;
  return !rings.slice(1).some((h) => h.length >= 3 && pointInRing(p, h));
}

function pointSegment([px, py], [ax, ay], [bx, by]) {
  const dx = bx - ax;
  const dy = by - ay;
  const len = dx * dx + dy * dy;
  let t = len ? ((px - ax) * dx + (py - ay) * dy) / len : 0;
  t = Math.max(0, Math.min(1, t));
  return Math.hypot(ax + t * dx - px, ay + t * dy - py);
}

function cross(o, a, b) {
  return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
}

function segmentsCross(a, b, c, d) {
  const d1 = cross(c, d, a);
  const d2 = cross(c, d, b);
  const d3 = cross(a, b, c);
  const d4 = cross(a, b, d);
  return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0))
    && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
}

function segmentSegment(a, b, c, d) {
  if (segmentsCross(a, b, c, d)) return 0;
  return Math.min(
    pointSegment(a, c, d), pointSegment(b, c, d),
    pointSegment(c, a, b), pointSegment(d, a, b),
  );
}

/** Segments of a part list (a single point counts as a zero-length segment). */
function segmentsOf({ polys, paths }) {
  const out = [];
  const add = (pts, closed) => {
    if (pts.length === 1) out.push([pts[0], pts[0]]);
    for (let i = 1; i < pts.length; i++) out.push([pts[i - 1], pts[i]]);
    if (closed && pts.length > 2) {
      const a = pts[pts.length - 1];
      const b = pts[0];
      if (a[0] !== b[0] || a[1] !== b[1]) out.push([a, b]);
    }
  };
  for (const p of polys) for (const r of p) add(r, true);
  for (const p of paths) add(p, false);
  return out;
}

function verticesOf({ polys, paths }) {
  const out = [];
  for (const p of polys) for (const r of p) out.push(...r);
  for (const p of paths) out.push(...p);
  return out;
}

function boxOf(parts) {
  const v = verticesOf(parts);
  if (!v.length) return null;
  let x0 = Infinity; let y0 = Infinity; let x1 = -Infinity; let y1 = -Infinity;
  for (const [x, y] of v) {
    if (x < x0) x0 = x; if (x > x1) x1 = x;
    if (y < y0) y0 = y; if (y > y1) y1 = y;
  }
  return [x0, y0, x1, y1];
}

function boxGap(a, b) {
  const dx = Math.max(0, a[0] - b[2], b[0] - a[2]);
  const dy = Math.max(0, a[1] - b[3], b[1] - a[3]);
  return Math.hypot(dx, dy);
}

/** Metres between two part lists: 0 when they touch, overlap or one is inside. */
function partsDistance(a, b, cutoff = Infinity) {
  const ba = boxOf(a);
  const bb = boxOf(b);
  if (!ba || !bb) return null;
  if (boxGap(ba, bb) > cutoff) return boxGap(ba, bb);
  for (const p of verticesOf(b)) if (a.polys.some((poly) => pointInPoly(p, poly))) return 0;
  for (const p of verticesOf(a)) if (b.polys.some((poly) => pointInPoly(p, poly))) return 0;
  const sa = segmentsOf(a);
  const sb = segmentsOf(b);
  let min = Infinity;
  for (const [p, q] of sa) {
    for (const [r, s] of sb) {
      const d = segmentSegment(p, q, r, s);
      if (d < min) {
        min = d;
        if (min === 0) return 0;
      }
    }
  }
  return min;
}

/**
 * Metres from (lat, lon) to a GeoJSON geometry ([lon, lat] coordinates);
 * 0 when the pin is inside a polygon. Null for an empty / unknown geometry.
 */
function distanceToGeometry(lat, lon, geometry) {
  const project = projector(lat, lon);
  const d = partsDistance({ polys: [], paths: [[[0, 0]]] }, toParts(geometry, project));
  return d == null || !Number.isFinite(d) ? null : d;
}

/**
 * A distance function from the land (GeoJSON geometries of its plots) — or
 * from the pin when there is no land — to any geometry.
 */
function measurer(lat, lon, landGeometries) {
  const project = projector(lat, lon);
  const land = { polys: [], paths: [] };
  for (const g of landGeometries || []) {
    const p = toParts(g, project);
    land.polys.push(...p.polys);
    land.paths.push(...p.paths);
  }
  if (!land.polys.length && !land.paths.length) land.paths.push([[0, 0]]);
  return (geometry, cutoff = 2000) => {
    const d = partsDistance(land, toParts(geometry, project), cutoff);
    return d == null || !Number.isFinite(d) ? null : d;
  };
}

function areaAcres(geometries, lat, lon) {
  const project = projector(lat, lon);
  let m2 = 0;
  for (const g of geometries) {
    for (const poly of toParts(g, project).polys) {
      const r = poly[0] || [];
      let s = 0;
      for (let i = 0; i < r.length; i++) {
        const [x1, y1] = r[i];
        const [x2, y2] = r[(i + 1) % r.length];
        s += x1 * y2 - x2 * y1;
      }
      m2 += Math.abs(s / 2);
    }
  }
  return m2 / 4046.86;
}

/** Furthest point of the land from the pin, in metres. */
function reachOf(geometries, lat, lon) {
  const project = projector(lat, lon);
  let max = 0;
  for (const g of geometries) {
    for (const [x, y] of verticesOf(toParts(g, project))) max = Math.max(max, Math.hypot(x, y));
  }
  return max;
}

// ── The land on the revenue map ─────────────────────────────────────────────

function normSurvey(s) {
  return String(s ?? '').trim().toUpperCase().replace(/\s+/g, '');
}

function normSub(s) {
  const t = String(s ?? '').trim().toUpperCase().replace(/[\s/\\-]+/g, '');
  return t === '0' ? '' : t;
}

/** "201/1A" → sub "1A"; "207 4" → "4". */
function subOf(props = {}) {
  const sub = normSub(props.sub_division);
  if (sub) return sub;
  const kide = String(props.kide || '').trim();
  const m = kide.match(/^[^/\s]+[/\s]+(.+)$/);
  return m ? normSub(m[1]) : '';
}

/** "1A1" / "1A2" are parts of "1A"; "1A" / "1B" of "1"; "10" is not part of "1". */
function subExtends(sub, of) {
  if (!of || !sub.startsWith(of) || sub.length === of.length) return false;
  const last = of.slice(-1);
  const next = sub.charAt(of.length);
  return /\d/.test(last) ? /[A-Z]/.test(next) : /\d/.test(next);
}

function labelOf(props = {}) {
  const kide = String(props.kide || '').trim().replace(/\s+/, '/');
  return kide || String(props.survey_number || '').trim();
}

/**
 * The lead's own plots: for each of its survey numbers, the matching revenue
 * sub-division (or the whole survey when no sub-division is given or found),
 * in the village nearest the pin. Then the plot holding the pin. Null when
 * nothing fits — the pin is used instead.
 */
function findLand(fmb, cadastral, surveys, lat, lon) {
  const dist = (f) => distanceToGeometry(lat, lon, f.geometry) ?? Infinity;
  const nearestVillage = (cands) => {
    let best = null;
    for (const f of cands) {
      const d = dist(f);
      if (!best || d < best.d) best = { d, v: String(f.properties?.village_code ?? '') };
    }
    if (!best || best.d > LAND_SEARCH_M) return [];
    return cands.filter((f) => String(f.properties?.village_code ?? '') === best.v);
  };

  const picked = [];
  const labels = [];
  for (const s of surveys || []) {
    const survey = normSurvey(s?.survey);
    if (!survey) continue;
    const sub = normSub(s?.sub);
    const sameSurvey = (f) => normSurvey(f.properties?.survey_number) === survey;
    let parts = [];
    if (sub) {
      parts = nearestVillage(fmb.filter((f) => sameSurvey(f) && subOf(f.properties) === sub));
      // "1A" written for a plot split further ("1A1", "1A2"): take them all.
      if (!parts.length) {
        parts = nearestVillage(fmb.filter((f) => sameSurvey(f) && subExtends(subOf(f.properties), sub)));
      }
    }
    if (!parts.length) parts = nearestVillage(fmb.filter(sameSurvey));
    if (!parts.length) parts = nearestVillage(cadastral.filter(sameSurvey));
    if (!parts.length) continue;
    picked.push(...parts);
    labels.push(sub && parts.every((f) => {
      const s2 = subOf(f.properties);
      return s2 === sub || subExtends(s2, sub);
    })
      ? `${survey}/${sub}`
      : survey);
  }
  if (picked.length) {
    return { features: picked, source: 'records', label: [...new Set(labels)].join(', ') };
  }
  // The plot under the pin (GPS is a few metres off at best: up to 5 m).
  let holder = null;
  for (const list of [fmb, cadastral]) {
    for (const f of list) {
      const d = dist(f);
      if (d <= PIN_SLACK_M && (!holder || d < holder.d)) holder = { f, d };
    }
    if (holder) break;
  }
  if (holder) {
    return { features: [holder.f], source: 'pin_plot', label: labelOf(holder.f.properties) };
  }
  return null;
}

// ── OpenStreetMap ──────────────────────────────────────────────────────────

function buildRedFlagQuery(lat, lon, radiusM = AMBER_M) {
  const a = `(around:${Math.round(radiusM)},${lat},${lon})`;
  const parts = [
    `nwr["landuse"="cemetery"]${a};`,
    `nwr["amenity"~"^(grave_yard|crematorium)$"]${a};`,
    `nwr["shop"~"^(alcohol|wine)$"]${a};`,
    `nwr["amenity"~"^(bar|pub|biergarten)$"]${a};`,
    `nwr["landuse"="landfill"]${a};`,
    `nwr["amenity"="waste_transfer_station"]${a};`,
    `nwr["man_made"="wastewater_plant"]${a};`,
    `nwr["industrial"="slaughterhouse"]${a};`,
    `nwr["building"="slaughterhouse"]${a};`,
    `way["power"~"^(line|minor_line)$"]${a};`,
    `node["power"="tower"]${a};`,
    `nwr["power"="substation"]${a};`,
  ];
  return `[out:json][timeout:40];\n(\n${parts.join('\n')}\n);\nout tags geom;`;
}

/** Highest voltage on an OSM power line, in volts ("110000;33000" → 110000). */
function osmVoltage(tags) {
  const vs = String(tags.voltage || '')
    .split(/[;,]/)
    .map((v) => Number(String(v).trim()))
    .filter((v) => Number.isFinite(v) && v > 0);
  return vs.length ? Math.max(...vs) : null;
}

function kvText(volts) {
  return `${Math.round(volts / 1000)} kV`;
}

/**
 * What an OSM element is, as a red flag: { kind, what, detail, infoOnly }
 * or null when it is not one.
 */
function classifyOsm(tags = {}) {
  if (tags.amenity === 'crematorium') return { kind: 'burial', what: 'Crematorium' };
  if (tags.landuse === 'cemetery' || tags.amenity === 'grave_yard') {
    return { kind: 'burial', what: 'Burial ground' };
  }
  if (tags.shop === 'alcohol' || tags.shop === 'wine') return { kind: 'wine', what: 'Liquor shop' };
  if (['bar', 'pub', 'biergarten'].includes(tags.amenity)) return { kind: 'wine', what: 'Bar' };
  if (tags.landuse === 'landfill') return { kind: 'waste', what: 'Garbage dump' };
  if (tags.amenity === 'waste_transfer_station') return { kind: 'waste', what: 'Garbage transfer yard' };
  if (tags.man_made === 'wastewater_plant') return { kind: 'waste', what: 'Sewage treatment plant' };
  if (tags.industrial === 'slaughterhouse' || tags.building === 'slaughterhouse') {
    return { kind: 'waste', what: 'Slaughter house' };
  }
  if (tags.power === 'substation') {
    const v = osmVoltage(tags);
    return { kind: 'ht', what: 'Electricity sub-station', detail: v ? kvText(v) : '' };
  }
  if (tags.power === 'tower') return { kind: 'ht', what: 'HT tower' };
  if (tags.power === 'line' || tags.power === 'minor_line') {
    const v = osmVoltage(tags);
    // An OSM "line" with no voltage is a transmission (tower) line; a
    // "minor_line" is local distribution.
    if (v == null) {
      return tags.power === 'line'
        ? { kind: 'ht', what: 'HT tower line' }
        : { kind: 'ht', what: 'Local power line', infoOnly: true };
    }
    if (v >= 66000) return { kind: 'ht', what: 'HT tower line', detail: kvText(v) };
    if (v >= 33000) return { kind: 'ht', what: '33 kV line', detail: kvText(v) };
    return { kind: 'ht', what: `${kvText(v)} line`, detail: kvText(v), infoOnly: true };
  }
  return null;
}

/** An Overpass element (out geom) as a GeoJSON geometry, or null. */
function osmGeometry(el) {
  if (el.type === 'node') {
    return Number.isFinite(el.lat) ? { type: 'Point', coordinates: [el.lon, el.lat] } : null;
  }
  const ring = (g) => (g || []).filter((q) => q && Number.isFinite(q.lat)).map((q) => [q.lon, q.lat]);
  const closed = (r) => r.length >= 4
    && r[0][0] === r[r.length - 1][0] && r[0][1] === r[r.length - 1][1];
  if (el.type === 'way') {
    const r = ring(el.geometry);
    if (!r.length) return null;
    const isLine = el.tags?.power === 'line' || el.tags?.power === 'minor_line';
    return !isLine && closed(r)
      ? { type: 'Polygon', coordinates: [r] }
      : { type: 'LineString', coordinates: r };
  }
  if (el.type === 'relation') {
    const polys = [];
    const lines = [];
    for (const m of el.members || []) {
      const r = ring(m.geometry);
      if (!r.length) continue;
      if (m.role !== 'inner' && closed(r)) polys.push([r]);
      else lines.push(r);
    }
    if (polys.length) return { type: 'MultiPolygon', coordinates: polys };
    if (lines.length) return { type: 'MultiLineString', coordinates: lines };
  }
  return null;
}

function osmName(tags = {}) {
  return String(tags.name || tags['name:en'] || tags.operator || '').trim();
}

function parseOsmElements(elements, measure) {
  const out = [];
  for (const el of elements || []) {
    const c = classifyOsm(el.tags);
    if (!c) continue;
    const d = measure(osmGeometry(el));
    if (d == null) continue;
    out.push({
      ...c, name: osmName(el.tags), distanceM: d, source: 'OpenStreetMap', geometry: osmGeometry(el),
    });
  }
  return out;
}

// ── TNGIS (official Tamil Nadu GIS) ────────────────────────────────────────

const TNGIS_LAYERS = [
  {
    layer: 'generic_viewer:tasmac_location_gis',
    read: (p) => ({
      kind: 'wine',
      what: 'TASMAC liquor shop',
      name: [p.tasmac_sho ? `Shop ${p.tasmac_sho}` : '', p.full_addre || '']
        .filter(Boolean).join(' · '),
    }),
  },
  {
    layer: 'generic_viewer:ht_feeder_line',
    read: (p) => {
      const kv = Number(p.volt_kv ?? p.voltageint ?? p.voltage);
      const name = String(p.fdr_name || p.ss_name || '').trim();
      if (Number.isFinite(kv) && kv >= 66) return { kind: 'ht', what: 'HT tower line', detail: `${kv} kV`, name };
      if (Number.isFinite(kv) && kv >= 33) return { kind: 'ht', what: '33 kV line', detail: `${kv} kV`, name };
      return {
        kind: 'ht',
        what: Number.isFinite(kv) ? `${kv} kV line` : 'HT line',
        detail: Number.isFinite(kv) ? `${kv} kV` : '',
        name,
        infoOnly: true,
      };
    },
  },
  {
    layer: 'generic_viewer:tn_substation',
    read: (p) => ({
      kind: 'ht',
      what: 'Electricity sub-station',
      detail: String(p.volt_ratio || '').trim(),
      name: String(p.sub_station || '').trim(),
    }),
  },
  {
    layer: 'generic_viewer:burial_ground',
    read: (p) => ({ kind: 'burial', what: 'Burial ground', name: tngisName(p) }),
  },
  {
    layer: 'tnsdma_data_sharing:tnsdma_burial_ground',
    read: (p) => ({ kind: 'burial', what: 'Burial ground', name: tngisName(p) }),
  },
];

function tngisName(p = {}) {
  for (const k of ['name', 'Name', 'NAME', 'burial_name', 'location', 'village', 'vill_name']) {
    const v = String(p[k] ?? '').trim();
    if (v && v !== 'null') return v;
  }
  return '';
}

function wfsUrl(params) {
  return `${TNGIS_WFS}?${new URLSearchParams({
    service: 'WFS',
    version: '1.1.0',
    request: 'GetFeature',
    outputFormat: 'application/json',
    srsName: 'EPSG:4326',
    ...params,
  }).toString()}`;
}

/** Features of [layer] in a box ~[radiusM] around the pin. */
function tngisBoxUrl(layer, lat, lon, radiusM = AMBER_M, maxFeatures = 200) {
  const dLat = (radiusM * 1.05) / 111320;
  const dLon = dLat / Math.cos((lat * Math.PI) / 180);
  return wfsUrl({
    typeName: layer,
    maxFeatures: String(maxFeatures),
    bbox: `${lon - dLon},${lat - dLat},${lon + dLon},${lat + dLat},EPSG:4326`,
  });
}

/** Revenue-map plots within [radiusM] of the pin (CQL axis order is lat lon). */
function tngisParcelsUrl(lat, lon, radiusM = LAND_SEARCH_M, layer = CADASTRAL_LAYER) {
  return wfsUrl({
    typeName: layer,
    maxFeatures: '800',
    cql_filter: `DWITHIN(the_geom, POINT(${lat} ${lon}), ${Math.round(radiusM)}, meters)`,
  });
}

async function fetchJson(url, { timeoutMs = TNGIS_TIMEOUT_MS } = {}) {
  const r = await fetch(url, {
    headers: { Accept: 'application/json', Referer: 'https://tngis.tn.gov.in/' },
    signal: AbortSignal.timeout(timeoutMs),
  });
  const text = await r.text();
  if (!r.ok || !text.trim().startsWith('{')) {
    throw new Error(`TNGIS HTTP ${r.status}`);
  }
  return JSON.parse(text);
}

function parseTngisFeatures(read, features, measure) {
  const out = [];
  for (const f of features || []) {
    const c = read(f.properties || {});
    if (!c) continue;
    const d = measure(f.geometry);
    if (d == null) continue;
    out.push({ ...c, distanceM: d, source: 'TNGIS', geometry: f.geometry });
  }
  return out;
}

// ── Revenue records (view_fmb) ──────────────────────────────────────────────

// What a Government (Poramboke) plot is, from its remark (Tamil or English).
const REVENUE_RULES = [
  { re: /மயான/, cls: 'burial', what: 'Burial ground (Mayanam)' },
  { re: /சுடுகா/, cls: 'burial', what: 'Cremation ground (Sudukadu)' },
  { re: /இடுகா|கல்லறை|burial|cremat|mayan|sudu|cemeter|grave/i, cls: 'burial', what: 'Burial ground' },
  { re: /ஏரி|\beri\b|lake/i, cls: 'water', what: 'Lake (Eri)' },
  { re: /கண்மாய்|தாங்கல்|tank/i, cls: 'water', what: 'Tank' },
  { re: /ஊருணி|குளம்|குட்டை|kulam|pond/i, cls: 'water', what: 'Pond (Kulam)' },
  { re: /வாய்க்கால்|கால்வாய்|channel|canal|vaikkal/i, cls: 'water', what: 'Channel (Vaikkal)' },
  { re: /ஓடை|odai|stream/i, cls: 'water', what: 'Stream (Odai)' },
  { re: /ஆறு|river/i, cls: 'water', what: 'River' },
  { re: /நத்தம்|natham|nattam/i, cls: 'natham', what: 'Village natham' },
  { re: /பாதை|சாலை|வண்டி|road|path|cart/i, cls: 'other', what: 'Road / cart-track' },
  { re: /மேய்ச்சல்|grazing/i, cls: 'other', what: 'Grazing land' },
  { re: /தரிசு/, cls: 'other', what: 'Waste land (Tharisu)' },
];

function remarkOf(p = {}) {
  return [p.remarks_unicode, p.remarks1_unicode, p.english_derived_govt_remarks1_unicode,
    p.derived_from_english_govt_remarks1_unicode]
    .map((v) => String(v ?? '').trim())
    .filter((v) => v && v !== 'null')
    .join(' ');
}

/**
 * A revenue plot's record: { recorded, government, cls, what, remark }.
 * recorded = the plot has a digitised classification.
 */
function readRevenue(p = {}) {
  const typeCate = String(p.type_cate ?? '').trim();
  const remark = remarkOf(p);
  const recorded = Boolean(typeCate && typeCate !== 'null');
  const government = String(p.govt_pri ?? '') === '1' || /poramboke/i.test(typeCate);
  let rule = null;
  if (government || remark) rule = REVENUE_RULES.find((r) => r.re.test(remark)) || null;
  return {
    recorded,
    government,
    typeCate: recorded ? typeCate : '',
    cls: rule ? rule.cls : (government ? 'other' : null),
    what: rule ? rule.what : (government ? 'Government land (Poramboke)' : ''),
    remark,
  };
}

/**
 * Revenue findings around the land. [plots] are revenue-map features (FMB
 * sub-divisions and whole surveys) with their distance from the land.
 * Returns { candidates, surveysNear }.
 */
function readRevenueAround(plots, landKeys) {
  const candidates = [];
  const blank = new Map(); // village|plot → { label, d } — no digitised record
  const surveysNear = new Map();

  for (const { f, d } of plots) {
    const p = f.properties || {};
    const survey = normSurvey(p.survey_number);
    if (!survey) continue;
    const village = String(p.village_code ?? '');
    const key = `${village}|${labelOf(p)}`;
    const rec = readRevenue(p);
    const isLand = landKeys.has(key);

    if (d <= SURVEY_M) {
      const prev = surveysNear.get(key);
      if (!prev || d < prev.distanceM) {
        surveysNear.set(key, {
          survey: labelOf(p),
          distanceM: Math.round(d),
          isLand,
          classification: rec.typeCate,
          government: rec.government,
          what: rec.what,
          recorded: rec.recorded,
          districtCode: p.district_code ?? null,
          talukCode: p.taluk_code ?? null,
          villageCode: p.village_code ?? null,
        });
      }
    }

    // Government land that matters.
    if (!isLand && rec.government && ['burial', 'water', 'natham'].includes(rec.cls)) {
      const red = d <= RED_M;
      if (red || d <= NEARBY_RECORD_M) {
        candidates.push({
          kind: 'revenue',
          what: rec.what,
          name: `Survey ${labelOf(p)}`,
          detail: rec.remark,
          distanceM: d,
          infoOnly: !red,
          source: 'Revenue records',
          survey: labelOf(p),
        });
      }
      if (rec.cls === 'burial') {
        candidates.push({
          kind: 'burial',
          what: rec.what,
          name: `Survey ${labelOf(p)}`,
          distanceM: d,
          source: 'Revenue records',
          survey: labelOf(p),
        });
      }
    } else if (!isLand && rec.government && d <= RED_M) {
      candidates.push({
        kind: 'revenue',
        what: rec.what,
        name: `Survey ${labelOf(p)}`,
        detail: rec.remark,
        distanceM: d,
        infoOnly: true,
        source: 'Revenue records',
        survey: labelOf(p),
      });
    }

    // Plots near the land whose record is not digitised.
    if (!isLand && !rec.recorded && d <= SURVEY_M) {
      const prev = blank.get(key);
      if (!prev || d < prev.d) blank.set(key, { label: labelOf(p), d });
    }
  }

  // One line for all of them, nearest first: "200 (2 m), 207/4 (21 m) …".
  if (blank.size) {
    const list = [...blank.values()].sort((a, b) => a.d - b.d);
    const shown = list.slice(0, 8).map((b) => `${b.label} (${Math.round(b.d)} m)`);
    candidates.push({
      kind: 'revenue',
      what: 'No digitised record — check',
      name: shown.join(', ') + (list.length > 8 ? ` +${list.length - 8} more` : ''),
      distanceM: list[0].d,
      check: true,
      source: 'Revenue records',
    });
  }

  return {
    candidates,
    surveysNear: [...surveysNear.values()]
      .sort((a, b) => (b.isLand - a.isLand) || a.distanceM - b.distanceM)
      .slice(0, 40),
  };
}

// ── Which survey a red flag is in ───────────────────────────────────────────

/**
 * A function from a red flag's geometry (an HT line, a shop's point, a
 * burial ground's outline) to the revenue plot it is in: of the plots it
 * touches, the one nearest the land — where it matters to this lead.
 * Returns { survey, onLand } or null when it is off the revenue map we read
 * (beyond about 400 m of the pin).
 * [plots] are revenue-map features; [landKeys] their village|label keys that
 * are the lead's own.
 */
function surveyLocator(plots, lat, lon, measure, landKeys = new Set()) {
  const project = projector(lat, lon);
  const prepared = [];
  for (const f of plots) {
    const parts = toParts(f.geometry, project);
    if (!parts.polys.length) continue;
    const p = f.properties || {};
    const key = `${String(p.village_code ?? '')}|${labelOf(p)}`;
    const onLand = landKeys.has(key);
    prepared.push({
      label: labelOf(p),
      parts,
      // The land's own plots come first; a neighbour sharing its boundary
      // is also 0 m away and must not win the tie.
      rank: onLand ? -1 : measure(f.geometry) ?? Infinity,
      onLand,
    });
  }
  return (geometry) => {
    if (!geometry) return null;
    const g = toParts(geometry, project);
    if (!g.polys.length && !g.paths.length) return null;
    let best = null;
    for (const p of prepared) {
      if (!p.label) continue;
      if (best && p.rank >= best.rank) continue;
      const d = partsDistance(p.parts, g, 0.5);
      if (d == null || d > 0.5) continue;
      best = p;
    }
    return best ? { survey: best.label, onLand: best.onLand } : null;
  };
}

// ── Putting it together ─────────────────────────────────────────────────────

function levelFor(candidate) {
  const d = candidate.distanceM;
  // Plots with no digitised record are not a red flag: listed (and shown as
  // "check manually"), the revenue line stays clear.
  if (candidate.check) return d <= SURVEY_M ? 'info' : null;
  if (candidate.infoOnly) {
    const limit = candidate.kind === 'revenue' ? NEARBY_RECORD_M : INFO_M;
    return d <= limit ? 'info' : null;
  }
  if (d <= RED_M) return 'red';
  if (candidate.kind === 'revenue') return null;
  if (d <= AMBER_M) return 'amber';
  return null;
}

const LEVEL_RANK = { clear: 0, info: 0, amber: 1, red: 2 };

/**
 * Candidates (from any source) → the saved list: levelled, nearest first,
 * a few per kind (red / amber kept before info), and the level per kind.
 */
function summarise(candidates, { revenueChecked = true } = {}) {
  const items = [];
  for (const c of candidates) {
    const level = levelFor(c);
    if (!level) continue;
    items.push({
      kind: c.kind,
      what: c.what,
      name: c.name || '',
      detail: c.detail || '',
      distanceM: Math.round(c.distanceM),
      level,
      source: c.source,
      survey: c.survey || '',
      ...(c.surveyOnLand ? { surveyOnLand: true } : {}),
      ...(c.check ? { check: true } : {}),
    });
  }
  const order = (i) => KINDS.indexOf(i.kind);
  const rank = { red: 0, amber: 1, info: 2 };
  items.sort((a, b) => order(a) - order(b)
    || rank[a.level] - rank[b.level]
    // The "no digitised record" line first among the info ones, so it is
    // never cut off.
    || (b.check ? 1 : 0) - (a.check ? 1 : 0)
    || a.distanceM - b.distanceM);
  const kept = [];
  const perKind = {};
  const seen = new Set();
  for (const i of items) {
    // The same plot / place can come twice (two records for one survey
    // number, or both map sources): keep the nearest, at the highest level.
    const key = `${i.kind}|${i.what}|${i.name}`;
    if (i.name && seen.has(key)) continue;
    seen.add(key);
    perKind[i.kind] = (perKind[i.kind] || 0) + 1;
    const cap = i.kind === 'revenue' ? MAX_REVENUE_ITEMS : MAX_PER_KIND;
    if (perKind[i.kind] <= cap) kept.push(i);
  }
  const kinds = {};
  for (const k of KINDS) kinds[k] = 'clear';
  if (!revenueChecked) kinds.revenue = 'unchecked';
  for (const i of kept) {
    if (i.level === 'info') continue;
    if (LEVEL_RANK[i.level] > LEVEL_RANK[kinds[i.kind]] || kinds[i.kind] === 'unchecked') {
      kinds[i.kind] = i.level;
    }
  }
  return { items: kept, kinds };
}

/**
 * The red-flag check for a lead. [surveys] are its survey numbers
 * ([{ survey, sub }]), used to find the land on the revenue map. [overpass]
 * runs an Overpass query (the POI route's mirror runner); [getJson] fetches
 * a URL as JSON. Throws only when every source fails; with some, the
 * answer says which (complete: false).
 */
async function fetchRedFlags(lat, lon, {
  surveys = [],
  overpass,
  getJson = fetchJson,
  now = () => new Date(),
} = {}) {
  // 1. The revenue map around the pin: find the land, read its neighbours.
  const [fmbRes, cadRes] = await Promise.allSettled([
    getJson(tngisParcelsUrl(lat, lon, LAND_SEARCH_M, FMB_LAYER)),
    getJson(tngisParcelsUrl(lat, lon, LAND_SEARCH_M, CADASTRAL_LAYER)),
  ]);
  const fmb = fmbRes.status === 'fulfilled' ? fmbRes.value.features || [] : [];
  const cadastral = cadRes.status === 'fulfilled' ? cadRes.value.features || [] : [];
  const revenueOk = fmbRes.status === 'fulfilled' || cadRes.status === 'fulfilled';

  const land = findLand(fmb, cadastral, surveys, lat, lon);
  const landGeoms = land ? land.features.map((f) => f.geometry) : [];
  const measure = measurer(lat, lon, landGeoms);
  const reach = land ? reachOf(landGeoms, lat, lon) : 0;
  const radius = Math.min(AMBER_M + reach, 1500);

  // 2. Everything else, around the land.
  const osmTask = overpass
    ? overpass(buildRedFlagQuery(lat, lon, radius)).then((d) => {
      if (d?.remark && !(d.elements || []).length) throw new Error(String(d.remark));
      return parseOsmElements(d?.elements, measure);
    })
    : Promise.reject(new Error('no map server'));
  const layerTasks = TNGIS_LAYERS.map((l) => getJson(tngisBoxUrl(l.layer, lat, lon, radius))
    .then((j) => parseTngisFeatures(l.read, j.features, measure)));
  const [osm, ...layers] = await Promise.allSettled([osmTask, ...layerTasks]);
  const layerOk = layers.filter((r) => r.status === 'fulfilled');

  if (osm.status === 'rejected' && layerOk.length === 0 && !revenueOk) {
    const err = new Error(`Map servers did not answer (${osm.reason?.message || 'OpenStreetMap failed'}; TNGIS failed)`);
    err.status = 502;
    throw err;
  }

  // 3. Revenue records around the land (FMB sub-divisions, plus whole
  //    surveys that have none).
  const landKeys = new Set((land?.features || []).map((f) =>
    `${String(f.properties?.village_code ?? '')}|${labelOf(f.properties)}`));
  const fmbSurveys = new Set(fmb.map((f) =>
    `${String(f.properties?.village_code ?? '')}|${normSurvey(f.properties?.survey_number)}`));
  const plots = [];
  for (const f of fmb) plots.push(f);
  for (const f of cadastral) {
    const k = `${String(f.properties?.village_code ?? '')}|${normSurvey(f.properties?.survey_number)}`;
    if (!fmbSurveys.has(k)) plots.push(f);
  }
  const measured = [];
  for (const f of plots) {
    const d = measure(f.geometry, NEARBY_RECORD_M + 50);
    if (d != null && d <= NEARBY_RECORD_M) measured.push({ f, d });
  }
  const revenue = readRevenueAround(measured, landKeys);

  // Which survey each map find is in (revenue finds already know theirs).
  const mapFinds = [
    ...(osm.status === 'fulfilled' ? osm.value : []),
    ...layerOk.flatMap((r) => r.value),
  ];
  if (mapFinds.length && plots.length) {
    const locate = surveyLocator(plots, lat, lon, measure, landKeys);
    for (const c of mapFinds) {
      if (c.distanceM > AMBER_M) continue;
      const at = locate(c.geometry);
      if (at) {
        c.survey = at.survey;
        c.surveyOnLand = at.onLand;
      }
    }
  }

  const candidates = [
    ...(osm.status === 'fulfilled' ? osm.value : []),
    ...layerOk.flatMap((r) => r.value),
    ...revenue.candidates,
  ];
  const { items, kinds } = summarise(candidates, { revenueChecked: revenueOk });
  const tngis = layerOk.length === layers.length ? 'ok' : layerOk.length ? 'partial' : 'failed';
  return {
    v: RED_FLAG_VERSION,
    lat,
    lon,
    checkedAt: now().toISOString(),
    redM: RED_M,
    amberM: AMBER_M,
    land: land
      ? {
        source: land.source,
        label: land.label,
        acres: Math.round(areaAcres(landGeoms, lat, lon) * 100) / 100,
      }
      : { source: 'pin', label: '', acres: null },
    items,
    kinds,
    surveysNear: revenue.surveysNear,
    ...(osm.status === 'rejected'
      ? { osmError: String(osm.reason?.message || osm.reason || '').slice(0, 300) }
      : {}),
    sources: {
      osm: osm.status === 'fulfilled' ? 'ok' : 'failed',
      tngis,
      revenue: fmbRes.status === 'fulfilled' ? 'ok' : (revenueOk ? 'partial' : 'failed'),
    },
    complete: osm.status === 'fulfilled' && tngis === 'ok' && fmbRes.status === 'fulfilled',
  };
}

module.exports = {
  RED_FLAG_VERSION,
  RED_M,
  AMBER_M,
  KINDS,
  TNGIS_LAYERS,
  distanceToGeometry,
  measurer,
  findLand,
  readRevenue,
  readRevenueAround,
  buildRedFlagQuery,
  classifyOsm,
  osmGeometry,
  parseOsmElements,
  parseTngisFeatures,
  summarise,
  surveyLocator,
  fetchRedFlags,
  tngisBoxUrl,
  tngisParcelsUrl,
};
