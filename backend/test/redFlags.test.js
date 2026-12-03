// node --test backend/test
const test = require('node:test');
const assert = require('node:assert/strict');
const {
  distanceToGeometry,
  classifyOsm,
  osmGeometry,
  parseOsmElements,
  parseTngisFeatures,
  parseSurveys,
  summarise,
  fetchRedFlags,
  TNGIS_LAYERS,
  tngisBoxUrl,
  tngisParcelsUrl,
} = require('../src/lib/redFlags');
const { fillNextRedFlags } = require('../src/lib/redFlagFill');

const LAT = 12.8;
const LON = 80.1;
// Metres → degrees near the pin.
const dLat = (m) => m / 111320;
const dLon = (m) => m / (111320 * Math.cos((LAT * Math.PI) / 180));

test('distance is to the nearest edge, 0 inside a polygon', () => {
  const pt = { type: 'Point', coordinates: [LON + dLon(80), LAT] };
  assert.ok(Math.abs(distanceToGeometry(LAT, LON, pt) - 80) < 1);

  // A big square whose west edge is 40 m east of the pin, centre ~540 m away.
  const sq = {
    type: 'Polygon',
    coordinates: [[
      [LON + dLon(40), LAT - dLat(500)], [LON + dLon(1040), LAT - dLat(500)],
      [LON + dLon(1040), LAT + dLat(500)], [LON + dLon(40), LAT + dLat(500)],
      [LON + dLon(40), LAT - dLat(500)],
    ]],
  };
  assert.ok(Math.abs(distanceToGeometry(LAT, LON, sq) - 40) < 1);

  const around = {
    type: 'Polygon',
    coordinates: [[
      [LON - dLon(50), LAT - dLat(50)], [LON + dLon(50), LAT - dLat(50)],
      [LON + dLon(50), LAT + dLat(50)], [LON - dLon(50), LAT + dLat(50)],
      [LON - dLon(50), LAT - dLat(50)],
    ]],
  };
  assert.equal(distanceToGeometry(LAT, LON, around), 0);

  // A line passing 30 m north of the pin.
  const line = {
    type: 'MultiLineString',
    coordinates: [[[LON - dLon(300), LAT + dLat(30)], [LON + dLon(300), LAT + dLat(30)]]],
  };
  assert.ok(Math.abs(distanceToGeometry(LAT, LON, line) - 30) < 1);
  assert.equal(distanceToGeometry(LAT, LON, null), null);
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
  assert.equal(classifyOsm({ power: 'tower' }).kind, 'ht');
  assert.equal(classifyOsm({ amenity: 'school' }), null);
});

test('closed OSM areas are polygons, power lines stay lines', () => {
  const g = [{ lat: 1, lon: 1 }, { lat: 1, lon: 2 }, { lat: 2, lon: 2 }, { lat: 1, lon: 1 }];
  assert.equal(osmGeometry({ type: 'way', tags: { landuse: 'cemetery' }, geometry: g }).type, 'Polygon');
  assert.equal(osmGeometry({ type: 'way', tags: { power: 'line' }, geometry: g }).type, 'LineString');
  assert.equal(osmGeometry({ type: 'node', lat: 1, lon: 2 }).type, 'Point');
});

test('within 100 m is red, within 500 m amber; 11 kV is info within 100 m only', () => {
  const { items, kinds } = summarise([
    { kind: 'burial', what: 'Burial ground', distanceM: 60, source: 'OpenStreetMap' },
    { kind: 'wine', what: 'TASMAC liquor shop', distanceM: 320, source: 'TNGIS' },
    { kind: 'waste', what: 'Garbage dump', distanceM: 900, source: 'OpenStreetMap' },
    { kind: 'ht', what: '11 kV line', distanceM: 20, infoOnly: true, source: 'TNGIS' },
    { kind: 'ht', what: '11 kV line', distanceM: 150, infoOnly: true, source: 'TNGIS' },
  ]);
  assert.deepEqual(kinds, { burial: 'red', wine: 'amber', waste: 'clear', ht: 'clear' });
  assert.deepEqual(items.map((i) => [i.kind, i.level, i.distanceM]), [
    ['burial', 'red', 60],
    ['wine', 'amber', 320],
    ['ht', 'info', 20],
  ]);
});

test('33 kV and tower lines flag; red sorts before info', () => {
  const { items, kinds } = summarise([
    { kind: 'ht', what: '11 kV line', distanceM: 10, infoOnly: true, source: 'TNGIS' },
    { kind: 'ht', what: '33 kV line', distanceM: 90, source: 'TNGIS' },
  ]);
  assert.equal(kinds.ht, 'red');
  assert.deepEqual(items.map((i) => i.level), ['red', 'info']);
});

test('TNGIS features: TASMAC, 33 kV feeder, 11 kV feeder', () => {
  const read = (layer) => TNGIS_LAYERS.find((l) => l.layer === layer).read;
  const tasmac = parseTngisFeatures(read('generic_viewer:tasmac_location_gis'), [
    { properties: { tasmac_sho: 4016, full_addre: 'Radha Nagar' }, geometry: { type: 'Point', coordinates: [LON, LAT + dLat(70)] } },
  ], LAT, LON);
  assert.equal(tasmac[0].kind, 'wine');
  assert.equal(tasmac[0].name, 'Shop 4016 · Radha Nagar');
  assert.ok(Math.abs(tasmac[0].distanceM - 70) < 1);

  const lines = parseTngisFeatures(read('generic_viewer:ht_feeder_line'), [
    { properties: { volt_kv: 33, fdr_name: 'Kelambakkam' }, geometry: { type: 'LineString', coordinates: [[LON - dLon(100), LAT + dLat(50)], [LON + dLon(100), LAT + dLat(50)]] } },
    { properties: { volt_kv: 11 }, geometry: { type: 'LineString', coordinates: [[LON - dLon(100), LAT - dLat(10)], [LON + dLon(100), LAT - dLat(10)]] } },
  ], LAT, LON);
  assert.deepEqual(lines.map((l) => [l.what, !!l.infoOnly]), [['33 kV line', false], ['11 kV line', true]]);
});

test('survey numbers within 100 m, nearest first, one row each', () => {
  const sq = (m, size = 20) => ({
    type: 'Polygon',
    coordinates: [[
      [LON + dLon(m), LAT], [LON + dLon(m + size), LAT], [LON + dLon(m + size), LAT + dLat(size)],
      [LON + dLon(m), LAT + dLat(size)], [LON + dLon(m), LAT],
    ]],
  });
  const s = parseSurveys([
    { properties: { kide: '82', village_code: '075' }, geometry: sq(40) },
    { properties: { kide: '94', village_code: '075' }, geometry: sq(5) },
    { properties: { kide: '94', village_code: '075' }, geometry: sq(60) },
    { properties: { kide: '7', village_code: '075' }, geometry: sq(300) },
  ], LAT, LON);
  assert.deepEqual(s.map((x) => [x.survey, x.distanceM]), [['94', 5], ['82', 40]]);
});

test('the request URLs ask the right layers around the pin', () => {
  const box = new URL(tngisBoxUrl('generic_viewer:tasmac_location_gis', LAT, LON));
  assert.equal(box.searchParams.get('typeName'), 'generic_viewer:tasmac_location_gis');
  const [w, s, e, n] = box.searchParams.get('bbox').split(',').map(Number);
  assert.ok(w < LON && e > LON && s < LAT && n > LAT);
  const parcels = new URL(tngisParcelsUrl(LAT, LON));
  assert.match(parcels.searchParams.get('cql_filter'), /DWITHIN\(the_geom, POINT\(12\.8 80\.1\), 100, meters\)/);
});

test('one source failing still gives an answer, marked incomplete', async () => {
  const getJson = async (url) => {
    if (url.includes('tasmac')) {
      return { features: [{ properties: { tasmac_sho: 1 }, geometry: { type: 'Point', coordinates: [LON, LAT + dLat(40)] } }] };
    }
    return { features: [] };
  };
  const p = await fetchRedFlags(LAT, LON, {
    overpass: async () => { throw new Error('busy'); },
    getJson,
    now: () => new Date('2026-12-03T00:00:00Z'),
  });
  assert.equal(p.complete, false);
  assert.equal(p.sources.osm, 'failed');
  assert.equal(p.kinds.wine, 'red');
  assert.equal(p.checkedAt, '2026-12-03T00:00:00.000Z');
});

test('both sources failing is an error (the fill job retries later)', async () => {
  await assert.rejects(fetchRedFlags(LAT, LON, {
    overpass: async () => { throw new Error('busy'); },
    getJson: async () => { throw new Error('down'); },
  }), /Map servers did not answer/);
});

test('OSM answer is parsed and merged with TNGIS', async () => {
  const p = await fetchRedFlags(LAT, LON, {
    overpass: async () => ({
      elements: [
        { type: 'node', lat: LAT + dLat(200), lon: LON, tags: { amenity: 'crematorium', name: 'Mayanam' } },
        { type: 'way', tags: { power: 'line', voltage: '110000' }, geometry: [{ lat: LAT - dLat(30), lon: LON - dLon(200) }, { lat: LAT - dLat(30), lon: LON + dLon(200) }] },
      ],
    }),
    getJson: async () => ({ features: [] }),
  });
  assert.equal(p.complete, true);
  assert.deepEqual(p.kinds, { burial: 'amber', wine: 'clear', waste: 'clear', ht: 'red' });
  assert.equal(p.items.find((i) => i.kind === 'burial').name, 'Mayanam');
  assert.equal(parseOsmElements([{ type: 'node', lat: 1, lon: 1, tags: { amenity: 'school' } }], LAT, LON).length, 0);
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
  const { db, calls } = fakeDb([{ lead_id: '26', gps: '12.8, 80.1', failures: 0 }]);
  const r = await fillNextRedFlags({
    secret: 's',
    db,
    fetchRedFlags: async () => ({ complete: true, items: [] }),
  });
  assert.deepEqual(r.filled, [{ leadId: '26', complete: true }]);
  assert.equal(r.idle, true);
  const save = calls.find((c) => c.path.startsWith('lead_red_flags?'));
  assert.equal(save.body.lead_id, '26');
  assert.equal(save.body.lat, 12.8);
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
  // Stopped after the failure; lead 10 is left for the next call.
  assert.equal(calls.filter((c) => c.path === 'rpc/red_flag_claim').length, 1);
});

test('fill job refuses without the secret', async () => {
  await assert.rejects(fillNextRedFlags({ secret: '', db: async () => [], fetchRedFlags: async () => ({}) }), /not allowed/);
});
