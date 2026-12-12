// node:test for tools/e2e/lib/checks.mjs: event sequences, final state, warm-up limits, directive
// records, log scanning, port and upload parsing, durations.
import test from 'node:test';
import assert from 'node:assert/strict';
import * as C from '../lib/checks.mjs';

const ps = (peer, index, t = 0) => ({ t, type: 'phase_started', peer, index });
const ge = (n, t = 0) => ({ t, type: 'fish_hooked', n, w: 0.5 });
const results = (t = 0) => ({ t, type: 'results', grade: 'A', rows: [{ peer_id: 1, kj: 12.3 }] });

const HOST = [
  { t: 0, type: 'session_state', state: 'running' },
  ps(1, 0), ps(2, 0), ps(3, 0), ge(1), ps(1, 1), ps(2, 1), ps(3, 1), ge(2), results(),
];

test('comparableEvents drops per-peer types and volatile keys', () => {
  const c = C.comparableEvents([{ t: 1, type: 'session_state' }, { t: 2.5, wall_t: 9, type: 'phase_started', peer: 1, index: 0 }, { no: 'type' }, 'x']);
  assert.deepEqual(c, [{ type: 'phase_started', peer: 1, index: 0 }]);
  assert.deepEqual(C.comparableEvents(null), []);
});

test('the results event may carry the recording peer', () => {
  const host = C.comparableEvents([{ t: 1, type: 'results', peer: 1, grade: 'A', session_id: 's1' }]);
  const client = C.comparableEvents([{ t: 1.2, type: 'results', peer: 3, grade: 'A', session_id: 's1' }]);
  assert.equal(C.compareSequences(host, client).ok, true);
  const other = C.comparableEvents([{ t: 1.2, type: 'results', peer: 3, grade: 'B', session_id: 's1' }]);
  assert.equal(C.compareSequences(host, other).ok, false);
  // phase_started keeps its rider.
  assert.equal(C.compareSequences(C.comparableEvents([ps(1, 0)]), C.comparableEvents([ps(2, 0)])).ok, false);
});

test('identical sequences with different arrival times match', () => {
  const client = HOST.map((e) => ({ ...e, t: e.t + 0.37 }));
  assert.equal(C.compareSequences(C.comparableEvents(HOST), C.comparableEvents(client)).ok, true);
});

test('a reordered, missing or changed event is reported with its index', () => {
  const ref = C.comparableEvents(HOST);
  const swapped = [...ref];
  [swapped[1], swapped[2]] = [swapped[2], swapped[1]];
  const r1 = C.compareSequences(ref, swapped);
  assert.equal(r1.ok, false);
  assert.equal(r1.index, 1);
  const r2 = C.compareSequences(ref, ref.slice(0, -1));
  assert.equal(r2.ok, false);
  assert.match(r2.detail, /missing/);
  const changed = ref.map((e) => (e.type === 'fish_hooked' && e.n === 2 ? { ...e, n: 3 } : e));
  assert.equal(C.compareSequences(ref, changed).ok, false);
  assert.equal(C.compareSequences(ref, [...ref, results()]).ok, false);
});

test('numbers compare with a tiny tolerance and int vs float never matters', () => {
  assert.equal(C.eventsEqual({ a: 1 }, { a: 1.0 }), true);
  assert.equal(C.eventsEqual({ a: 0.1 + 0.2 }, { a: 0.3 }), true);
  assert.equal(C.eventsEqual({ a: 1 }, { a: 1.01 }), false);
});

test('a rejoined client must hold a tail of the host sequence', () => {
  const ref = C.comparableEvents(HOST);
  const tail = ref.slice(5);
  assert.equal(C.matchTail(ref, tail).ok, true);
  // A rejoin after the last game event replays the rider's current phase first.
  const replay = [{ type: 'phase_started', peer: 3, index: 1 }, ...ref.slice(8)];
  const r = C.matchTail(ref, replay);
  assert.equal(r.ok, true);
  assert.equal(r.skipped, 1);
  assert.equal(C.matchTail(ref, replay, { replayPeer: 3 }).ok, true);
  assert.equal(C.matchTail(ref, replay, { replayPeer: 2 }).ok, false, "only the rejoined rider's own phase is replayed");
  // A gap after the rejoin is not a tail, even when it starts with phase events.
  const gap = [...ref.slice(5, 7), ...ref.slice(8)];
  assert.equal(C.matchTail(ref, gap).ok, false);
  assert.equal(C.matchTail(ref, []).ok, false);
});

test('the replayed phase may arrive after the first live events of a rejoin', () => {
  const ref = C.comparableEvents(HOST);
  // Live ge(2) reached the client before the host handled the rejoin and replayed phase 1.
  const late = [ref[7], { type: 'phase_started', peer: 3, index: 1 }, ref[8]];
  const r = C.matchTail(ref, late, { replayPeer: 3 });
  assert.equal(r.ok, true, r.detail);
  assert.equal(r.skipped, 1);
  assert.equal(r.replayAt, 1);
  // Only a phase the host really started counts as a replay.
  assert.equal(C.matchTail(ref, [ref[7], { type: 'phase_started', peer: 3, index: 5 }, ref[8]], { replayPeer: 3 }).ok, false);
  // Never more than one replayed event, and never outside the first REPLAY_WINDOW events.
  assert.equal(C.matchTail(ref, [ref[7], ps(3, 1), ps(3, 0), ref[8]], { replayPeer: 3 }).ok, false);
  const long = [...ref, ...ref].map((e, i) => ({ ...e, i }));
  const refLong = [ps(3, 1), ...long];
  const at = (k) => [...long.slice(5, 5 + k), ps(3, 1), ...long.slice(5 + k)];
  assert.equal(C.matchTail(refLong, at(C.REPLAY_WINDOW - 1), { replayPeer: 3 }).ok, true);
  assert.equal(C.matchTail(refLong, at(C.REPLAY_WINDOW), { replayPeer: 3 }).ok, false);
  // maxReplay 0 allows no replay at all.
  assert.equal(C.matchTail(ref, late, { replayPeer: 3, maxReplay: 0 }).ok, false);
});

test('checkSameEvents: host, a full client and a rejoined client', () => {
  const client1 = HOST.map((e) => ({ ...e, t: e.t + 1 }));
  const client2 = [{ type: 'session_state', state: 'running' }, ps(3, 1), ge(2), results()];
  const ok = C.checkSameEvents({ host: HOST, client1, client2 }, { partial: ['client2'] });
  assert.equal(ok.ok, true, ok.details.join('\n'));
  const bad = C.checkSameEvents({ host: HOST, client1: client1.slice(0, -2), client2 }, { partial: ['client2'] });
  assert.equal(bad.ok, false);
  assert.match(bad.details.join('\n'), /client1/);
  const noResults = C.checkSameEvents({ host: HOST.slice(0, -1), client1: HOST.slice(0, -1) });
  assert.equal(noResults.ok, false);
  assert.match(noResults.details.join('\n'), /no "results"/);
  const empty = C.checkSameEvents({ host: [], client1: [] });
  assert.equal(empty.ok, false);
});

test('checkFinalState: tolerance, per-peer keys, missing state', () => {
  const host = { score: 100, snapshot: { x: 1000 }, local_peer: 1, fish: [{ hp: 10 }], local_cam: 3, fit_path: 'a.fit', distance_m: 900, phase_index: 3 };
  const near = { score: 100, snapshot: { x: 1010 }, local_peer: 2, fish: [{ hp: 10.05 }], local_cam: 9, fit_path: 'b.fit', distance_m: 950, phase_index: 4 };
  assert.equal(C.checkFinalState({ host, client1: near }).ok, true);
  const far = { ...near, snapshot: { x: 1100 } };
  const r = C.checkFinalState({ host, client1: far });
  assert.equal(r.ok, false);
  assert.match(r.details[0], /snapshot.x/);
  assert.equal(C.checkFinalState({ host, client1: { ...near, fish: [] } }).ok, false);
  assert.equal(C.checkFinalState({ host, client1: null }).ok, false);
  assert.equal(C.checkFinalState({ host: null }).ok, false);
});

test('checkTrainerLimits: ERG whole watts at or above 50 W, SIM grade inside the FTMS range', () => {
  const good = [
    { t: 0, mode: 'ERG', applied_target_w: 50 },
    { t: 1, mode: 'ERG', applied_target_w: 1200 },
    { t: 2, mode: 'SIM', applied_grade_pct: -12 },
    { t: 3, mode: 'SIM', applied_grade_pct: 25 },
    { t: 4, mode: 'OFF' },
  ];
  const r = C.checkTrainerLimits(good, [], 1800);
  assert.equal(r.ok, true, r.violations.join('\n'));
  assert.equal(r.erg, 2);
  assert.equal(r.sim, 2);
  assert.equal(C.checkTrainerLimits([{ t: 0, mode: 'ERG', applied_target_w: 49 }], [], 1800).ok, false);
  assert.equal(C.checkTrainerLimits([{ t: 0, mode: 'ERG', applied_target_w: 120.5 }], [], 1800).ok, false);
  assert.equal(C.checkTrainerLimits([{ t: 0, mode: 'SIM', applied_grade_pct: 400 }], [], 1800).ok, false);
  assert.match(C.checkTrainerLimits([{ t: 0, mode: 'ERG' }], [], 1800).violations[0], /without applied_target_w/);
  assert.match(C.checkTrainerLimits([], [], 1800).violations[0], /no trace/);
  const dir = [{ id: 4, applied: { target_w: 30 }, clamped_by: [] }, { id: 5, refused: true, reason: 'x', applied: { target_w: 10 } }];
  const d = C.checkTrainerLimits(good, dir, 1800);
  assert.equal(d.ok, false);
  assert.equal(d.violations.length, 1);
  assert.match(d.violations[0], /id=4/);
  assert.equal(C.checkTrainerLimits(good, [{ id: 6, applied: { grade_pct: -400 }, clamped_by: [] }], 1800).ok, false);
});

test('checkTrainerLimits: every applied ERG target and pull inside [50 W, the trainer maximum] (BRIEF 7.7)', () => {
  const ok = [{ t: 0, mode: 'ERG', applied_target_w: 600 }];
  assert.equal(C.checkTrainerLimits(ok, [], 600).ok, true, 'a target at the maximum is inside');
  const over = C.checkTrainerLimits([{ t: 3, mode: 'ERG', applied_target_w: 601 }], [], 600);
  assert.equal(over.ok, false);
  assert.match(over.violations[0], /trace\[0\] t=3: ERG target 601 W above the 600 W trainer maximum/);
  const rec = (applied) => [{ id: 7, applied, clamped_by: [] }];
  const target = C.checkTrainerLimits(ok, rec({ target_w: 650 }), 600);
  assert.equal(target.ok, false);
  assert.match(target.violations[0], /id=7: applied target_w 650 W above the 600 W trainer maximum/);
  const pull = C.checkTrainerLimits(ok, rec({ target_w: 580, target_with_pull_w: 640 }), 600);
  assert.equal(pull.ok, false, 'the with-pull total is checked even when target_w is inside');
  assert.equal(pull.violations.length, 1);
  assert.match(pull.violations[0], /id=7: applied target_with_pull_w 640 W above the 600 W trainer maximum/);
  const low = C.checkTrainerLimits(ok, rec({ target_w: 50, target_with_pull_w: 45 }), 600);
  assert.equal(low.ok, false);
  assert.match(low.violations[0], /id=7: applied target_with_pull_w 45 W below the 50 W floor/);
  const lowTarget = C.checkTrainerLimits(ok, rec({ target_w: 40, target_with_pull_w: 90 }), 600);
  assert.equal(lowTarget.ok, false);
  assert.match(lowTarget.violations[0], /id=7: applied target_w 40 W below the 50 W floor/);
  assert.equal(C.checkTrainerLimits(ok, rec({ target_w: 600, target_with_pull_w: 600 }), 600).ok, true);
  const noMax = C.checkTrainerLimits(ok, [], undefined);
  assert.equal(noMax.ok, false, 'a report without the trainer maximum fails');
  assert.match(noMax.violations[0], /no trainer_max_w/);
  assert.equal(C.checkTrainerLimits(ok, [], 0).ok, false, 'nor is 0 W a maximum');
});

test('checkDirectives: every record clamped or refused with a reason', () => {
  const host = { peer_id: 1, directives: [
    { id: 1, peer: 1, applied: { target_pct: 60 }, clamped_by: [] },
    { id: 2, peer: 2, applied: { target_pct: 60 }, clamped_by: ['ceiling'] },
    { id: 3, peer: -1, applied: {}, clamped_by: [] },
  ] };
  const client1 = { peer_id: 2, directives: [{ id: 2, applied: { target_pct: 60 }, clamped_by: ['ceiling'] }] };
  assert.equal(C.checkDirectives({ host, client1 }).ok, true);
  const missing = C.checkDirectives({ host, client1: { peer_id: 2, directives: [] } });
  assert.equal(missing.ok, false);
  assert.match(missing.problems[0], /directive 2 for peer 2/);
  const partial = C.checkDirectives({ host, client1: { peer_id: 2, directives: [] } }, { partial: ['client1'] });
  assert.equal(partial.ok, true);
  assert.equal(partial.warnings.length, 1);
  const bad = C.checkDirectives({ host: { peer_id: 1, directives: [{ id: 9, refused: true }, { id: 10, applied: {} }, 7] } });
  assert.equal(bad.ok, false);
  assert.equal(bad.problems.length, 3);
});

test('scanLog finds script errors, push_error output, desync warnings and rate limits', () => {
  const r = C.scanLog([
    'Godot Engine v4.7.2',
    'SCRIPT ERROR: Invalid call',
    'ERROR: push_error says hi',
    '   at: push_error (core/variant/variant_utility.cpp:1098)',
    'USER ERROR: older style',
    'WARNING: snapshot desync on peer 2',
    'WARNING: a harmless warning',
    'relay: rate_limited',
    'refused: session_in_progress',
    'Parse Error: Expected ...',
    'desync_warnings: 0',
  ]);
  assert.equal(r.errors.length, 4);
  assert.equal(r.desync.length, 1);
  assert.equal(r.rateLimited.length, 1);
  assert.equal(r.refused.length, 1);
  assert.deepEqual(C.scanLog(['all fine', 'WATTLANDS_DONE complete']).errors, []);
});

test('parsePort reads URLs, "port N" and JSON', () => {
  assert.equal(C.parsePort('MOCK_STRAVA_PORT 53211'), 53211);
  assert.equal(C.parsePort('mock strava listening on http://127.0.0.1:53211'), 53211);
  assert.equal(C.parsePort('WATTLANDS_RELAY ws://127.0.0.1:8787/v1'), null, 'a ws URL is not an HTTP port line');
  assert.equal(C.parsePort('listening at http://localhost:8080/'), 8080);
  assert.equal(C.parsePort('{"port": 4321}'), 4321);
  assert.equal(C.parsePort('{"url": "http://127.0.0.1:999"}'), 999);
  assert.equal(C.parsePort('server port=5555 ready'), 5555);
  assert.equal(C.parsePort('Server listening on 0.0.0.0:7777'), 7777);
  assert.equal(C.parsePort('nothing here'), null);
  assert.equal(C.parsePort('port 99999'), null);
});

test('parseUploads accepts arrays, wrapped arrays and counts', () => {
  assert.deepEqual(C.parseUploads([{ id: 1 }]), [{ id: 1 }]);
  assert.deepEqual(C.parseUploads({ uploads: [{ id: 2 }] }), [{ id: 2 }]);
  assert.equal(C.parseUploads({ count: 2 }).length, 2);
  assert.equal(C.parseUploads({ other: 1 }), null);
  assert.equal(C.parseUploads('x'), null);
});

test('checkUploads: exactly one, from the auto-upload peer only', () => {
  const peers = { host: { uploads: [] }, client1: { uploads: [{ state: 'uploaded', activity_id: 5 }] }, client2: { uploads: [] } };
  assert.equal(C.checkUploads([{ id: 1 }], peers, 'client1').ok, true);
  assert.equal(C.checkUploads([], peers, 'client1').ok, false);
  assert.equal(C.checkUploads([{}, {}], peers, 'client1').ok, false);
  assert.equal(C.checkUploads(null, peers, 'client1').ok, false);
  assert.equal(C.checkUploads([{}], { ...peers, host: { uploads: [{ state: 'uploaded' }] } }, 'client1').ok, false);
  assert.equal(C.checkUploads([{}], { ...peers, client1: { uploads: [{ state: 'failed' }] } }, 'client1').ok, false);
});

test('checkUploads: the mock accepted the FIT and the activity ids agree', () => {
  const peers = { host: { uploads: [] }, client1: { uploads: [{ state: 'uploaded', activity_id: 5 }] } };
  const good = { external_id: 'r1', data_type: 'fit', trainer: '1', fit_valid: true, status: 'ready', activity_id: 5 };
  assert.equal(C.checkUploads([good], peers, 'client1').ok, true);
  const bad = C.checkUploads([{ ...good, fit_valid: false, fit_error: 'file CRC mismatch' }], peers, 'client1');
  assert.equal(bad.ok, false);
  assert.match(bad.details.join('\n'), /rejected the FIT file \(file CRC mismatch\)/);
  assert.equal(C.checkUploads([{ ...good, data_type: 'gpx' }], peers, 'client1').ok, false);
  assert.equal(C.checkUploads([{ ...good, trainer: 0 }], peers, 'client1').ok, false);
  assert.equal(C.checkUploads([{ ...good, error: 'duplicate of 4' }], peers, 'client1').ok, false);
  const other = C.checkUploads([{ ...good, activity_id: 6 }], peers, 'client1');
  assert.equal(other.ok, false);
  assert.match(other.details.join('\n'), /activity 5, but the mock's upload became activity 6/);
  // Keys the mock does not report are not checked.
  assert.deepEqual(C.uploadProblems({ id: 1 }), []);
});

test('durations exclude the cool-down', () => {
  assert.equal(C.durationExclCooldown(500, 181, 180), 319);
  assert.equal(C.durationExclCooldown(500, null, 180), 320);
  assert.equal(C.durationExclCooldown(100, null, 180), 0);
  const lines = [
    { t: 1, line: 'WATTLANDS_STATE running' },
    { t: 120, line: 'WATTLANDS_STATE cooldown' },
    { t: 300, line: 'WATTLANDS_STATE results' },
    { t: 305, line: 'WATTLANDS_DONE complete' },
  ];
  assert.equal(C.observedCooldownS(lines), 180);
  assert.equal(C.observedCooldownS(lines.slice(0, 2)), 0);
  assert.equal(C.observedCooldownS([{ t: 1, line: 'x' }]), null);
});
