// node --test backend/test/*.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const {
  distanceToGeometry,
  measurer,
  findLand,
  readRevenue,
  readRevenueAround,
  classifyOsm,
  osmGeometry,
  parseOsmElements,
  parseTngisFeatures,
  summarise,
  surveyLocator,
  fetchRedFlags,
  TNGIS_LAYERS,
  tngisBoxUrl,
  tngisParcelsUrl,
} = require('../src/lib/redFlags');
const { fillNextRedFlags, surveysOf } = require('../src/lib/redFlagFill');

const LAT = 12.8;
const LON = 80.1;
// Metres east / north of the pin → [lon, lat].
const at = (e, n) => [LON + e / (111320 * Math.cos((LAT * Math.PI) / 180)), LAT + n / 111320];
// A square plot from (e, n) of [w] × [h] metres.
const square = (e, n, w, h = w) => ({
  type: 'Polygon',
  coordinates: [[at(e, n), at(e + w, n), at(e + w, n + h), at(e, n + h), at(e, n)]],
});
const plot = (kide, geometry, extra = {}) => {
  const [survey, sub] = kide.split('/');
  return {
    type: 'Feature',
    geometry,
    properties: { kide, survey_number: survey, sub_division: sub || null, village_code: '208', ...extra },
  };
};

test('distance is to the nearest edge, 0 inside a polygon', () => {
  const pt = { type: 'Point', coordinates: at(80, 0) };
  assert.ok(Math.abs(distanceToGeometry(LAT, LON, pt) - 80) < 1);
  assert.ok(Math.abs(distanceToGeometry(LAT, LON, square(40, -500, 1000)) - 40) < 1);
  assert.equal(distanceToGeometry(LAT, LON, square(-50, -50, 100)), 0);
  const line = { type: 'MultiLineString', coordinates: [[at(-300, 30), at(300, 30)]] };
  assert.ok(Math.abs(distanceToGeometry(LAT, LON, line) - 30) < 1);
  assert.equal(distanceToGeometry(LAT, LON, null), null);
});

test('measured from the land, not the pin', () => {
  // The pin at the south-west corner of a 70 m plot; a plot 22 m beyond its
  // north-east corner is ~120 m from the pin but 22 m from the land.
  const land = square(0, 0, 70);
  const far = square(92, 0, 30);
  assert.ok(distanceToGeometry(LAT, LON, far) > 90);
  const m = measurer(LAT, LON, [land]);
  assert.ok(Math.abs(m(far) - 22) < 1);
  // A line crossing the land (no point of it inside) touches it.
  assert.equal(m({ type: 'LineString', coordinates: [at(-50, 35), at(150, 35)] }), 0);
  // Without land, the pin is used.
  assert.ok(Math.abs(measurer(LAT, LON, [])(far) - 92) < 1);
});

test('the land is the lead\'s own survey / sub-division, in the village by the pin', () => {
  const fmb = [
    plot('201/1A', square(1, 0, 70)),
    plot('201/2A', square(-80, 0, 75)),
    plot('201/1A', square(2000, 0, 50), { village_code: '187' }), // same number, far village
    plot('203', square(92, 0, 30)),
  ];
  const land = findLand(fmb, [], [{ survey: '201', sub: '1A' }], LAT, LON);
  assert.equal(land.source, 'records');
  assert.equal(land.label, '201/1A');
  assert.equal(land.features.length, 1);
  assert.equal(land.features[0].properties.village_code, '208');

  // No sub-division given: the whole survey.
  const whole = findLand(fmb, [], [{ survey: '201', sub: '' }], LAT, LON);
  assert.equal(whole.label, '201');
  assert.equal(whole.features.length, 2);

  // "1" means 1A / 1B …, never 10.
  const split = [plot('9/1A', square(0, 0, 20)), plot('9/1B', square(20, 0, 20)), plot('9/10', square(40, 0, 20))];
  assert.deepEqual(findLand(split, [], [{ survey: '9', sub: '1' }], LAT, LON).features.map((f) => f.properties.kide), ['9/1A', '9/1B']);

  // Unknown survey: the plot holding the pin; nothing at all: null (pin).
  assert.equal(findLand(fmb, [], [{ survey: '999' }], LAT, LON).source, 'pin_plot');
  assert.equal(findLand([], [], [], LAT, LON), null);
});

test('revenue records: what Government land is', () => {
  assert.equal(readRevenue({ type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'மயானம்' }).cls, 'burial');
  assert.equal(readRevenue({ type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'சுடுகாடு' }).what, 'Cremation ground (Sudukadu)');
  assert.equal(readRevenue({ type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'குளம்' }).what, 'Pond (Kulam)');
  assert.equal(readRevenue({ type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'வாய்க்கால்' }).cls, 'water');
  assert.equal(readRevenue({ type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'கிராம நத்தம்' }).cls, 'natham');
  assert.equal(readRevenue({ type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'வண்டிப்பாதை' }).cls, 'other');
  const priv = readRevenue({ type_cate: 'Wet', govt_pri: '2' });
  assert.equal(priv.recorded, true);
  assert.equal(priv.government, false);
  assert.equal(priv.cls, null);
  assert.equal(readRevenue({ type_cate: null }).recorded, false);
});

test('revenue around the land: burial / water / natham red within 100 m, no record listed', () => {
  const F = (kide, extra) => plot(kide, square(0, 0, 1), extra);
  const plots = [
    { f: F('201/1A', { type_cate: 'Wet', govt_pri: '2' }), d: 0 },
    { f: F('201/2A', { type_cate: 'Wet', govt_pri: '2' }), d: 0 },
    { f: F('203', {}), d: 22 }, // not digitised
    { f: F('204/1', { type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'வாய்க்கால்' }), d: 40 },
    { f: F('183/4', { type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'கிராம நத்தம்' }), d: 142 },
    { f: F('190/2', { type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'மயானம்' }), d: 260 },
  ];
  const { candidates, surveysNear } = readRevenueAround(plots, new Set(['208|201/1A']));
  const { items, kinds } = summarise(candidates);
  assert.equal(kinds.revenue, 'red');
  assert.equal(kinds.burial, 'amber'); // Mayanam 260 m away
  const rev = items.filter((i) => i.kind === 'revenue');
  assert.deepEqual(rev.map((i) => [i.what, i.level, i.distanceM]), [
    ['Channel (Vaikkal)', 'red', 40],
    ['No digitised record — check', 'info', 22],
    ['Village natham', 'info', 142],
    ['Burial ground (Mayanam)', 'info', 260],
  ]);
  assert.equal(rev[1].name, '203 (22 m)');
  assert.equal(rev[1].check, true);
  // Survey list within 100 m: the land first, with each plot's record.
  assert.deepEqual(surveysNear.map((s) => [s.survey, s.distanceM, s.isLand]), [
    ['201/1A', 0, true], ['201/2A', 0, false], ['203', 22, false], ['204/1', 40, false],
  ]);
  assert.equal(surveysNear[2].recorded, false);
  assert.equal(surveysNear[3].what, 'Channel (Vaikkal)');
});

test('only blank plots near the land: clear, listed in one line to check', () => {
  const plots = [
    { f: plot('203', square(0, 0, 1), {}), d: 22 },
    // "207 4" on the revenue map is plot 207/4.
    { f: { geometry: square(0, 0, 1), properties: { kide: '207 4', survey_number: '207 4', village_code: '208' } }, d: 21 },
    // A sub-division with no record, though its siblings have one.
    { f: plot('185/1A1B', square(0, 0, 1), {}), d: 11 },
    { f: plot('185/2A1A', square(0, 0, 1), { type_cate: 'Wet', govt_pri: '2' }), d: 16 },
    { f: plot('9', square(0, 0, 1), {}), d: 140 }, // too far
  ];
  const { items, kinds } = summarise(readRevenueAround(plots, new Set()).candidates);
  // Not a red flag: the revenue line stays clear; the plots are listed.
  assert.equal(kinds.revenue, 'clear');
  assert.deepEqual(items.map((i) => [i.name, i.level, i.check]),
    [['185/1A1B (11 m), 207/4 (21 m), 203 (22 m)', 'info', true]]);
  const { kinds: k2 } = summarise([], { revenueChecked: false });
  assert.equal(k2.revenue, 'unchecked');
});

test('one plot with two records is listed once', () => {
  const channel = { type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'வாய்க்கால்' };
  const plots = [
    { f: plot('410/2', square(0, 0, 1), { ...channel, english_derived_govt_remarks1_unicode: 'Road Govt - Transport Infra' }), d: 16 },
    { f: plot('410/2', square(0, 0, 1), { ...channel, english_derived_govt_remarks1_unicode: 'Drainage Govt - Water Bodies' }), d: 16 },
  ];
  const { items } = summarise(readRevenueAround(plots, new Set()).candidates);
  assert.deepEqual(items.map((i) => [i.name, i.level]), [['Survey 410/2', 'red']]);
});

test('OSM tags are read as the right red flag', () => {
  assert.equal(classifyOsm({ landuse: 'cemetery' }).kind, 'burial');
  assert.equal(classifyOsm({ amenity: 'crematorium' }).what, 'Crematorium');
  assert.equal(classifyOsm({ shop: 'alcohol' }).kind, 'wine');
  assert.equal(classifyOsm({ amenity: 'bar' }).what, 'Bar');
  assert.equal(classifyOsm({ landuse: 'landfill' }).kind, 'waste');
  assert.equal(classifyOsm({ man_made: 'wastewater_plant' }).what, 'Sewage treatment plant');
  assert.equal(classifyOsm({ power: 'line', voltage: '230000;110000' }).what, 'HT tower line');
  assert.equal(classifyOsm({ power: 'line' }).what, 'HT tower line');
  assert.equal(classifyOsm({ power: 'line', voltage: '33000' }).what, '33 kV line');
  assert.equal(classifyOsm({ power: 'minor_line', voltage: '11000' }).infoOnly, true);
  assert.equal(classifyOsm({ amenity: 'school' }), null);
  const g = [{ lat: 1, lon: 1 }, { lat: 1, lon: 2 }, { lat: 2, lon: 2 }, { lat: 1, lon: 1 }];
  assert.equal(osmGeometry({ type: 'way', tags: { landuse: 'cemetery' }, geometry: g }).type, 'Polygon');
  assert.equal(osmGeometry({ type: 'way', tags: { power: 'line' }, geometry: g }).type, 'LineString');
});

test('within 100 m is red, within 500 m amber; 11 kV is info within 100 m only', () => {
  const { items, kinds } = summarise([
    { kind: 'burial', what: 'Burial ground', distanceM: 60, source: 'OpenStreetMap' },
    { kind: 'wine', what: 'TASMAC liquor shop', distanceM: 320, source: 'TNGIS' },
    { kind: 'waste', what: 'Garbage dump', distanceM: 900, source: 'OpenStreetMap' },
    { kind: 'ht', what: '11 kV line', distanceM: 20, infoOnly: true, source: 'TNGIS' },
    { kind: 'ht', what: '11 kV line', distanceM: 150, infoOnly: true, source: 'TNGIS' },
    { kind: 'ht', what: '33 kV line', distanceM: 90, source: 'TNGIS' },
  ]);
  assert.deepEqual(kinds, { burial: 'red', wine: 'amber', waste: 'clear', ht: 'red', revenue: 'clear' });
  assert.deepEqual(items.map((i) => [i.kind, i.level, i.distanceM]), [
    ['burial', 'red', 60], ['wine', 'amber', 320], ['ht', 'red', 90], ['ht', 'info', 20],
  ]);
});

test('TNGIS layers are measured from the land', () => {
  const read = (layer) => TNGIS_LAYERS.find((l) => l.layer === layer).read;
  const m = measurer(LAT, LON, [square(0, 0, 70)]);
  const tasmac = parseTngisFeatures(read('generic_viewer:tasmac_location_gis'), [
    { properties: { tasmac_sho: 4016, full_addre: 'Radha Nagar' }, geometry: { type: 'Point', coordinates: at(35, 150) } },
  ], m);
  assert.equal(tasmac[0].name, 'Shop 4016 · Radha Nagar');
  assert.ok(Math.abs(tasmac[0].distanceM - 80) < 1);
  const els = parseOsmElements([{ type: 'node', lat: at(0, 170)[1], lon: at(0, 170)[0], tags: { amenity: 'crematorium' } }], m);
  assert.ok(Math.abs(els[0].distanceM - 100) < 1);
});

test('request URLs: revenue plots around the pin, layers in a box', () => {
  const box = new URL(tngisBoxUrl('generic_viewer:tasmac_location_gis', LAT, LON, 600));
  const [w, s, e, n] = box.searchParams.get('bbox').split(',').map(Number);
  assert.ok(w < LON && e > LON && s < LAT && n > LAT);
  const fmb = new URL(tngisParcelsUrl(LAT, LON, 400, 'cadastral_analysis:view_fmb'));
  assert.equal(fmb.searchParams.get('typeName'), 'cadastral_analysis:view_fmb');
  assert.match(fmb.searchParams.get('cql_filter'), /DWITHIN\(the_geom, POINT\(12\.8 80\.1\), 400, meters\)/);
});

// Lead #38's layout: the pin at the corner of 201/1A, survey 203 (no
// digitised record) 22 m beyond the far side, a Mayanam 60 m off the land.
function fakeTngis({ failLayers = false, failRevenue = false } = {}) {
  const fmb = [
    plot('201/1A', square(1, 0, 70), { type_cate: 'Wet', govt_pri: '2' }),
    plot('201/2A', square(-80, 0, 75), { type_cate: 'Wet', govt_pri: '2' }),
    plot('203', square(93, 0, 30), {}),
    plot('205/2', square(0, 130, 30), { type_cate: 'Poramboke', govt_pri: '1', remarks_unicode: 'மயானம்' }),
  ];
  return async (url) => {
    if (url.includes('view_fmb') || url.includes('view_cadastral')) {
      if (failRevenue) throw new Error('down');
      return { features: url.includes('view_fmb') ? fmb : [] };
    }
    if (failLayers) throw new Error('down');
    if (url.includes('tasmac')) {
      return { features: [{ properties: { tasmac_sho: 1 }, geometry: { type: 'Point', coordinates: at(140, 35) } }] };
    }
    return { features: [] };
  };
}

test('lead #38 layout: 203 is 22 m from the land and needs a records check', async () => {
  const p = await fetchRedFlags(LAT, LON, {
    surveys: [{ survey: '201', sub: '1A' }],
    overpass: async () => ({ elements: [] }),
    getJson: fakeTngis(),
    now: () => new Date('2026-12-03T00:00:00Z'),
  });
  assert.equal(p.v, 4);
  assert.equal(p.land.source, 'records');
  assert.equal(p.land.label, '201/1A');
  assert.ok(Math.abs(p.land.acres - 1.21) < 0.05);
  const s203 = p.surveysNear.find((s) => s.survey === '203');
  assert.ok(Math.abs(s203.distanceM - 22) <= 1, `203 at ${s203.distanceM} m`);
  assert.equal(s203.recorded, false);
  assert.equal(p.surveysNear[0].survey, '201/1A');
  assert.equal(p.surveysNear[0].isLand, true);
  // Mayanam 60 m off the land: red (revenue and burial). TASMAC 69 m: red.
  assert.equal(p.kinds.revenue, 'red');
  assert.equal(p.kinds.burial, 'red');
  assert.equal(p.kinds.wine, 'red');
  assert.ok(p.items.some((i) => i.kind === 'revenue' && i.level === 'info'
    && i.check && /\b203 \(22 m\)/.test(i.name)), JSON.stringify(p.items));
  assert.equal(p.complete, true);
});

test('each red flag says which survey it is in', async () => {
  const p = await fetchRedFlags(LAT, LON, {
    surveys: [{ survey: '201', sub: '1A' }],
    // A 33 kV line running north through 203, 29 m east of the land.
    overpass: async () => ({
      elements: [{
        type: 'way',
        tags: { power: 'line', voltage: '33000', name: 'NAVALUR' },
        geometry: [at(100, -60), at(100, 100)].map(([lon, lat]) => ({ lat, lon })),
      }],
    }),
    getJson: fakeTngis(),
  });
  const ht = p.items.find((i) => i.kind === 'ht');
  assert.equal(ht.level, 'red');
  assert.equal(ht.survey, '203', JSON.stringify(ht));
  assert.equal(ht.surveyOnLand, undefined);
  // Revenue finds carry their own plot.
  const mayanam = p.items.find((i) => i.kind === 'burial');
  assert.equal(mayanam.survey, '205/2');
  // The TASMAC point is off every plot we read: no survey to name.
  const shop = p.items.find((i) => i.kind === 'wine');
  assert.equal(shop.survey, '');
});

test('a red flag on the land itself is marked as on the land', () => {
  const plots = [
    plot('201/1A', square(1, 0, 70)),
    plot('203', square(93, 0, 30)),
  ];
  const measure = measurer(LAT, LON, [plots[0].geometry]);
  const locate = surveyLocator(plots, LAT, LON, measure, new Set(['208|201/1A']));
  // A line crossing both: the land's own plot is the one that matters.
  const line = { type: 'LineString', coordinates: [at(-10, 20), at(130, 20)] };
  assert.deepEqual(locate(line), { survey: '201/1A', onLand: true });
  // A point inside 203.
  assert.deepEqual(locate({ type: 'Point', coordinates: at(110, 10) }),
    { survey: '203', onLand: false });
  // Off the map we read.
  assert.equal(locate({ type: 'Point', coordinates: at(500, 500) }), null);
});

test('a line crossing the land and the plot next door names the land', () => {
  const plots = [
    // Shares the land's east edge, so it is 0 m from the land too.
    plot('202', square(71, 0, 22)),
    plot('201/1A', square(1, 0, 70)),
  ];
  const measure = measurer(LAT, LON, [plots[1].geometry]);
  const locate = surveyLocator(plots, LAT, LON, measure, new Set(['208|201/1A']));
  const line = { type: 'LineString', coordinates: [at(-10, 20), at(130, 20)] };
  assert.deepEqual(locate(line), { survey: '201/1A', onLand: true });
  // Only next door: named as next door.
  assert.deepEqual(locate({ type: 'Point', coordinates: at(80, 10) }),
    { survey: '202', onLand: false });
});

test('one source failing still gives an answer, marked incomplete', async () => {
  const p = await fetchRedFlags(LAT, LON, {
    surveys: [{ survey: '201', sub: '1A' }],
    overpass: async () => { throw new Error('busy'); },
    getJson: fakeTngis({ failLayers: true }),
  });
  assert.equal(p.complete, false);
  assert.equal(p.sources.osm, 'failed');
  assert.equal(p.sources.tngis, 'failed');
  assert.equal(p.kinds.revenue, 'red');
});

test('no revenue map: measured from the pin, revenue unchecked', async () => {
  const p = await fetchRedFlags(LAT, LON, {
    surveys: [{ survey: '201', sub: '1A' }],
    overpass: async () => ({ elements: [] }),
    getJson: fakeTngis({ failRevenue: true }),
  });
  assert.equal(p.land.source, 'pin');
  assert.equal(p.kinds.revenue, 'unchecked');
  assert.equal(p.complete, false);
});

test('every source failing is an error (the fill job retries later)', async () => {
  await assert.rejects(fetchRedFlags(LAT, LON, {
    overpass: async () => { throw new Error('busy'); },
    getJson: async () => { throw new Error('down'); },
  }), /Map servers did not answer/);
});

test('the fill job passes the lead\'s survey numbers', () => {
  assert.deepEqual(surveysOf({
    survey_number: '201',
    sub_division: '1A',
    additional_survey_numbers: [{ survey_number: '86', sub_division: '' }, { survey_number: '' }],
  }), [{ survey: '201', sub: '1A' }, { survey: '86', sub: '' }]);
  assert.deepEqual(surveysOf({ survey_number: null }), []);
});

function fakeDb(jobs) {
  const calls = [];
  const db = async (path, opts = {}) => {
    calls.push({ path, ...opts });
    if (path === 'rpc/red_flag_claim') return jobs.length ? [jobs.shift()] : [];
    return null;
  };
  return { db, calls };
}

test('fill job saves a check and clears the retry row', async () => {
  const { db, calls } = fakeDb([{ lead_id: '26', gps: '12.8, 80.1', survey_number: '201', sub_division: '1A', failures: 0 }]);
  let asked;
  const r = await fillNextRedFlags({
    secret: 's',
    db,
    fetchRedFlags: async (lat, lon, surveys) => { asked = surveys; return { complete: true, items: [] }; },
  });
  assert.deepEqual(asked, [{ survey: '201', sub: '1A' }]);
  assert.deepEqual(r.filled, [{ leadId: '26', complete: true }]);
  const save = calls.find((c) => c.path.startsWith('lead_red_flags?'));
  assert.equal(save.body.lead_id, '26');
  assert.ok(calls.some((c) => c.method === 'DELETE' && c.path.startsWith('lead_red_flag_attempts?')));
});

test('fill job backs off when the map servers are busy', async () => {
  const { db, calls } = fakeDb([{ lead_id: '9', gps: '12.8, 80.1', failures: 1 }, { lead_id: '10', gps: '12.8, 80.1' }]);
  const r = await fillNextRedFlags({
    secret: 's',
    db,
    now: () => Date.parse('2026-12-03T00:00:00Z'),
    fetchRedFlags: async () => { throw new Error('busy'); },
  });
  assert.equal(r.failed.length, 1);
  const attempt = calls.find((c) => c.path.startsWith('lead_red_flag_attempts?on_conflict'));
  assert.equal(attempt.body.failures, 2);
  assert.equal(attempt.body.next_try_at, '2026-12-03T00:30:00.000Z');
  assert.equal(calls.filter((c) => c.path === 'rpc/red_flag_claim').length, 1);
});

test('fill job refuses without the secret', async () => {
  await assert.rejects(fillNextRedFlags({ secret: '', db: async () => [], fetchRedFlags: async () => ({}) }), /not allowed/);
});
