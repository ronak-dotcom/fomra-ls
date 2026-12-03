// Red flags near a lead's land: burial / cremation grounds, liquor shops and
// bars, garbage dumps / sewage plants / slaughter houses, and high-tension
// power (tower lines, 33 kV lines, sub-stations).
//
// Two sources, both measured from the lead's pin to the NEAREST EDGE of each
// place or line (not its centre, so a large burial ground next to the land
// counts as next to it):
//   • the official TNGIS (Tamil Nadu GIS) layers — TASMAC shops, TNEB HT
//     feeder lines and sub-stations, Government burial-ground lists;
//   • OpenStreetMap (Overpass) — cemeteries, crematoriums, bars, landfills,
//     sewage plants, slaughter houses, transmission lines and towers.
//
// Within 100 m is red, within 500 m amber. 11 kV road-side lines are listed
// (within 100 m) for information only; they do not flag the lead.

const RED_FLAG_VERSION = 1;
const RED_M = 100;
const AMBER_M = 500;
const INFO_M = 100;
const SURVEY_M = 100;
const MAX_PER_KIND = 5;

const KINDS = ['burial', 'wine', 'waste', 'ht'];

const TNGIS_WFS = 'https://tngis.tn.gov.in/tngismaps/wfs';
const TNGIS_TIMEOUT_MS = 15000;

// ── Geometry (metres, flat-earth around the pin: fine within a few km) ──────

function projector(lat0, lon0) {
  const k = 111320;
  const cos = Math.cos((lat0 * Math.PI) / 180);
  return (lon, lat) => [(lon - lon0) * k * cos, (lat - lat0) * k];
}

function segmentDistance(a, b) {
  // Distance from the origin (the pin) to segment a–b.
  const dx = b[0] - a[0];
  const dy = b[1] - a[1];
  const len = dx * dx + dy * dy;
  let t = len ? -(a[0] * dx + a[1] * dy) / len : 0;
  t = Math.max(0, Math.min(1, t));
  return Math.hypot(a[0] + t * dx, a[1] + t * dy);
}

function pathDistance(points) {
  if (points.length === 1) return Math.hypot(points[0][0], points[0][1]);
  let min = Infinity;
  for (let i = 1; i < points.length; i++) {
    min = Math.min(min, segmentDistance(points[i - 1], points[i]));
  }
  return min;
}

/** Whether the origin (the pin) is inside [ring] (closed or not). */
function originInRing(ring) {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i];
    const [xj, yj] = ring[j];
    if ((yi > 0) !== (yj > 0) && 0 < ((xj - xi) * (0 - yi)) / (yj - yi) + xi) {
      inside = !inside;
    }
  }
  return inside;
}

/**
 * Metres from (lat, lon) to a GeoJSON geometry ([lon, lat] coordinates);
 * 0 when the pin is inside a polygon. Null for an empty / unknown geometry.
 */
function distanceToGeometry(lat, lon, geometry) {
  if (!geometry || !geometry.type) return null;
  const p = projector(lat, lon);
  const pts = (coords) => coords.map(([x, y]) => p(x, y));
  const c = geometry.coordinates;
  let min = Infinity;
  const polygon = (rings) => {
    if (!rings || !rings.length) return;
    const outer = pts(rings[0]);
    if (outer.length >= 3 && originInRing(outer)) {
      // Inside the outer ring and not inside a hole.
      const inHole = rings.slice(1).some((h) => originInRing(pts(h)));
      if (!inHole) { min = 0; return; }
    }
    for (const r of rings) min = Math.min(min, pathDistance(pts(r)));
  };
  switch (geometry.type) {
    case 'Point':
      min = pathDistance([p(c[0], c[1])]);
      break;
    case 'MultiPoint':
      for (const q of c) min = Math.min(min, pathDistance([p(q[0], q[1])]));
      break;
    case 'LineString':
      min = pathDistance(pts(c));
      break;
    case 'MultiLineString':
      for (const l of c) min = Math.min(min, pathDistance(pts(l)));
      break;
    case 'Polygon':
      polygon(c);
      break;
    case 'MultiPolygon':
      for (const poly of c) polygon(poly);
      break;
    default:
      return null;
  }
  return Number.isFinite(min) ? min : null;
}

// ── OpenStreetMap ──────────────────────────────────────────────────────────

function buildRedFlagQuery(lat, lon, radiusM = AMBER_M) {
  const a = `(around:${radiusM},${lat},${lon})`;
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

function parseOsmElements(elements, lat, lon) {
  const out = [];
  for (const el of elements || []) {
    const c = classifyOsm(el.tags);
    if (!c) continue;
    const d = distanceToGeometry(lat, lon, osmGeometry(el));
    if (d == null) continue;
    out.push({ ...c, name: osmName(el.tags), distanceM: d, source: 'OpenStreetMap' });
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
function tngisBoxUrl(layer, lat, lon, radiusM = AMBER_M) {
  const dLat = (radiusM * 1.05) / 111320;
  const dLon = dLat / Math.cos((lat * Math.PI) / 180);
  return wfsUrl({
    typeName: layer,
    maxFeatures: '200',
    bbox: `${lon - dLon},${lat - dLat},${lon + dLon},${lat + dLat},EPSG:4326`,
  });
}

/** Revenue survey parcels within [radiusM] (CQL axis order is lat lon). */
function tngisParcelsUrl(lat, lon, radiusM = SURVEY_M) {
  return wfsUrl({
    typeName: 'cadastral_analysis:view_cadastral',
    maxFeatures: '80',
    cql_filter: `DWITHIN(the_geom, POINT(${lat} ${lon}), ${radiusM}, meters)`,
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

function parseTngisFeatures(read, features, lat, lon) {
  const out = [];
  for (const f of features || []) {
    const c = read(f.properties || {});
    if (!c) continue;
    const d = distanceToGeometry(lat, lon, f.geometry);
    if (d == null) continue;
    out.push({ ...c, distanceM: d, source: 'TNGIS' });
  }
  return out;
}

/** Survey numbers within [SURVEY_M] of the pin, nearest first. */
function parseSurveys(features, lat, lon) {
  const best = new Map();
  for (const f of features || []) {
    const p = f.properties || {};
    const survey = String(p.kide || p.survey_number || '').trim();
    if (!survey || survey === '0') continue;
    const d = distanceToGeometry(lat, lon, f.geometry);
    if (d == null || d > SURVEY_M) continue;
    const key = `${p.district_code}|${p.taluk_code}|${p.village_code}|${survey}`;
    const prev = best.get(key);
    if (prev && prev.distanceM <= d) continue;
    best.set(key, {
      survey,
      distanceM: Math.round(d),
      districtCode: p.district_code ?? null,
      talukCode: p.taluk_code ?? null,
      villageCode: p.village_code ?? null,
    });
  }
  return [...best.values()].sort((a, b) => a.distanceM - b.distanceM).slice(0, 30);
}

// ── Putting it together ─────────────────────────────────────────────────────

function levelFor(candidate) {
  const d = candidate.distanceM;
  if (candidate.infoOnly) return d <= INFO_M ? 'info' : null;
  if (d <= RED_M) return 'red';
  if (d <= AMBER_M) return 'amber';
  return null;
}

const LEVEL_RANK = { clear: 0, info: 0, amber: 1, red: 2 };

/**
 * Candidates (from either source) → the saved list: levelled, nearest first,
 * at most [MAX_PER_KIND] per kind (red/amber kept before info), and the
 * level per kind.
 */
function summarise(candidates) {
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
    });
  }
  const order = (i) => KINDS.indexOf(i.kind);
  items.sort((a, b) => order(a) - order(b)
    || (a.level === 'info') - (b.level === 'info')
    || a.distanceM - b.distanceM);
  const kept = [];
  const perKind = {};
  for (const i of items) {
    perKind[i.kind] = (perKind[i.kind] || 0) + 1;
    if (perKind[i.kind] <= MAX_PER_KIND) kept.push(i);
  }
  const kinds = {};
  for (const k of KINDS) kinds[k] = 'clear';
  for (const i of kept) {
    if (i.level === 'info') continue;
    if (LEVEL_RANK[i.level] > LEVEL_RANK[kinds[i.kind]]) kinds[i.kind] = i.level;
  }
  return { items: kept, kinds };
}

/**
 * The red-flag check for a pin. [overpass] runs an Overpass query (the POI
 * route's mirror runner); [getJson] fetches a URL as JSON. Throws only when
 * BOTH sources fail; with one, the answer says which (complete: false).
 */
async function fetchRedFlags(lat, lon, { overpass, getJson = fetchJson, now = () => new Date() } = {}) {
  const osmTask = overpass
    ? overpass(buildRedFlagQuery(lat, lon)).then((d) => {
      if (d?.remark && !(d.elements || []).length) throw new Error(String(d.remark));
      return parseOsmElements(d?.elements, lat, lon);
    })
    : Promise.reject(new Error('no map server'));
  const layerTasks = TNGIS_LAYERS.map((l) => getJson(tngisBoxUrl(l.layer, lat, lon))
    .then((j) => parseTngisFeatures(l.read, j.features, lat, lon)));
  const surveysTask = getJson(tngisParcelsUrl(lat, lon)).then((j) => parseSurveys(j.features, lat, lon));

  const [osm, surveys, ...layers] = await Promise.allSettled([osmTask, surveysTask, ...layerTasks]);
  const layerOk = layers.filter((r) => r.status === 'fulfilled');
  if (osm.status === 'rejected' && layerOk.length === 0) {
    const err = new Error(`Map servers did not answer (${osm.reason?.message || 'OpenStreetMap failed'}; TNGIS failed)`);
    err.status = 502;
    throw err;
  }
  const candidates = [
    ...(osm.status === 'fulfilled' ? osm.value : []),
    ...layerOk.flatMap((r) => r.value),
  ];
  const { items, kinds } = summarise(candidates);
  const tngis = layerOk.length === layers.length ? 'ok' : layerOk.length ? 'partial' : 'failed';
  return {
    v: RED_FLAG_VERSION,
    lat,
    lon,
    checkedAt: now().toISOString(),
    redM: RED_M,
    amberM: AMBER_M,
    items,
    kinds,
    surveysNear: surveys.status === 'fulfilled' ? surveys.value : [],
    sources: {
      osm: osm.status === 'fulfilled' ? 'ok' : 'failed',
      tngis,
      surveys: surveys.status === 'fulfilled' ? 'ok' : 'failed',
    },
    complete: osm.status === 'fulfilled' && tngis === 'ok',
  };
}

module.exports = {
  RED_FLAG_VERSION,
  RED_M,
  AMBER_M,
  KINDS,
  TNGIS_LAYERS,
  distanceToGeometry,
  buildRedFlagQuery,
  classifyOsm,
  osmGeometry,
  parseOsmElements,
  parseTngisFeatures,
  parseSurveys,
  summarise,
  fetchRedFlags,
  tngisBoxUrl,
  tngisParcelsUrl,
};
