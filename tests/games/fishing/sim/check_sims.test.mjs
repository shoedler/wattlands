// node --test tests/games/fishing/sim/check_sims.test.mjs: check_sims.mjs and fishing_sim_lib.mjs
// on small in-memory reports in the GAME_SDK 19.1 layout. Independent of build/.
import test from 'node:test';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';

import * as cs from './check_sims.mjs';
import { SP, SPECIES, clampProblems, eventErrors, expectedLaps, gradeOf, median, requestShapeProblems } from './fishing_sim_lib.mjs';

const erg = (target, reason = 'pull', duration = 0) => ({ mode: 'ERG', target_pct: target, duration_s: duration, reason, source: 'fishing' });
const fight = { kind: 'WORK', mode: 'ERG', label: 'FISHING_SPECIES_MACKEREL', lap: true, open_ended: true, min_s: 48, max_s: 120, target_pct: 63, range_pct: [60, 66] };
const plan = {
  phases: [
    { kind: 'WARMUP', mode: 'SIM', label: 'FISHING_PHASE_DRIVE_OUT', lap: true, duration_s: 300, grade_source: 'game' },
    { kind: 'FREE', mode: 'SIM', label: 'FISHING_PHASE_ROAM', lap: true, open_ended: true, min_s: 5, max_s: 1860, grade_source: 'game' },
    fight,
    { kind: 'WORK', mode: 'SIM', label: 'FISHING_PHASE_LANDING', lap: false, duration_s: 30, grade_source: 'flat' },
    { kind: 'FREE', mode: 'SIM', label: 'FISHING_PHASE_ROAM', lap: true, open_ended: true, min_s: 5, max_s: 1500, grade_source: 'game' },
    { kind: 'COOLDOWN', mode: 'ERG', label: 'Cool-down', lap: true, duration_s: 180, target_pct: 50 },
  ],
  cooldown_appended: true,
};
const spans = [
  { index: 0, kind: 'WARMUP', mode: 'SIM', label: 'FISHING_PHASE_DRIVE_OUT', start: 0, end: 300, ended_by: 'duration' },
  { index: 1, kind: 'FREE', mode: 'SIM', label: 'FISHING_PHASE_ROAM', start: 300, end: 320, ended_by: 'end_phase' },
  { index: 2, kind: 'WORK', mode: 'ERG', label: 'FISHING_SPECIES_MACKEREL', start: 320, end: 400, ended_by: 'end_phase' },
  { index: 3, kind: 'WORK', mode: 'SIM', label: 'FISHING_PHASE_LANDING', start: 400, end: 430, ended_by: 'duration' },
  { index: 4, kind: 'FREE', mode: 'SIM', label: 'FISHING_PHASE_ROAM', start: 430, end: 1800, ended_by: 'finished' },
  { index: 5, kind: 'COOLDOWN', mode: 'ERG', label: 'Cool-down', start: 1800, end: 1980, ended_by: 'duration' },
];
const ev = (t, event) => ({ t, pt: t, type: 'game_event', event });

/** A minimal passing roam_30 solo report (r1_roam30_solo). */
function roamReport() {
  return {
    schema: 1,
    game_id: 'fishing',
    content_id: 'roam_30',
    end_reason: 'complete',
    finished_reason: 'trip_over',
    slots: [{ slot: 0, peer: 1, ftp: 200, is_bot: false }],
    plans: { 1: plan },
    plan_warnings: { 1: [] },
    phases: { 1: spans },
    directives: [
      { id: 1, peer: 1, t: 10, kind: 'course_grade', requested: { grade_pct: 2.1 }, accepted: true, applied: null },
      { id: 2, peer: 1, t: 318, kind: 'replan', requested: { plan: {} }, accepted: true, applied: null },
      { id: 3, peer: 1, t: 330, kind: 'request', requested: { ...erg(64), id: 3 }, accepted: true, applied: { clamped_by: [], refused: false, phase_index: 2, applied: { target_w: 128 } } },
      { id: 4, peer: 1, t: 500, kind: 'course_grade', requested: { grade_pct: 0 }, accepted: true, applied: null },
      { id: 5, peer: 1, t: 318, kind: 'request', requested: { mode: 'SIM', haptic: 6, duration_s: 1, reason: 'strike', source: 'fishing', id: 5 }, accepted: true, applied: { clamped_by: ['haptic_intensity'], refused: false, phase_index: 1, applied: { haptic_pct: 4.2 } } },
    ],
    directives_unmatched: [],
    trace: { 1: [{ t: 1, game_t: 1, clamped_by: [] }] },
    events: [
      ev(310, { type: 'cast', l: 0, sp: 0, dx: 120, z: 40 }),
      ev(318, { type: 'bite', l: 0, sp: 0 }),
      ev(320, { type: 'hookup', l: 0, sp: 0, n: 1, sch: 0 }),
      ev(400, { type: 'landing', l: 0, sp: 0 }),
      ev(415, { type: 'landed', l: 0, sp: 0, grade: 0, kg: 12, points: 28, hk: 10 }),
      ev(450, { type: 'cast', l: 0, sp: 1, dx: -90, z: 60 }),
      ev(600, { type: 'landed', l: 0, sp: 1, grade: 1, kg: 30, points: 50, hk: 10 }),
      ev(1800, { type: 'time_up' }),
      ev(1800, { type: 'trip_over' }),
    ],
    max_snapshot_bytes: 600,
    fit_paths: ['a.fit'],
  };
}

test('the library knows every v2 species and event', () => {
  assert.equal(SPECIES.length, 10);
  assert.equal(SP.grouper, 8);
  assert.deepEqual(eventErrors({ type: 'turn', l: 1, h: -1 }), []);
  assert.deepEqual(eventErrors({ type: 'cast', l: 0, sp: 3, dx: -120, z: 55 }), []);
  assert.match(eventErrors({ type: 'strike_ok', l: 0, sp: 0 })[0], /unknown event type/);
  assert.match(eventErrors({ type: 'landed', l: 0, sp: 12, grade: 0, kg: 1, points: 1, hk: 10 })[0], /species 12/);
  assert.match(eventErrors({ type: 'turn', l: 0, h: 2 })[0], /heading/);
  assert.match(eventErrors({ type: 'bite', l: 7, sp: 0 })[0], /slot 7/);
});

test('request shapes, clamps and grades', () => {
  assert.deepEqual(requestShapeProblems(erg(105.5, 'run', 20)), []);
  assert.deepEqual(requestShapeProblems({ ...erg(104, 'jump', 25), haptic_pull: 50 }), [], 'a run carries its pull');
  assert.ok(requestShapeProblems({ ...erg(104, 'run', 25), haptic_pull: 60 }).some((p) => /run haptic_pull 60/.test(p)));
  assert.ok(requestShapeProblems({ ...erg(90), haptic_pull: 30 }).some((p) => /keys/.test(p)), 'a pull change carries none');
  assert.ok(requestShapeProblems(erg(104, 'run', 31)).some((p) => /a run of 31 s/.test(p)));
  assert.ok(requestShapeProblems(erg(111)).some((p) => /target_pct/.test(p)));
  assert.ok(requestShapeProblems({ ...erg(80), extra: 1 }).some((p) => /keys/.test(p)));
  assert.deepEqual(requestShapeProblems({ mode: 'SIM', haptic: 3, duration_s: 5, reason: 'last_run', source: 'fishing' }), []);
  assert.deepEqual(requestShapeProblems({ mode: 'SIM', haptic: 7, duration_s: 5, reason: 'last_run', source: 'fishing' }), []);
  assert.ok(requestShapeProblems({ mode: 'SIM', haptic: 8, duration_s: 5, reason: 'last_run', source: 'fishing' }).some((p) => /haptic 8/.test(p)));
  assert.deepEqual(requestShapeProblems({ mode: 'SIM', haptic: 14, duration_s: 1.5, reason: 'strike', source: 'fishing' }), []);
  assert.ok(requestShapeProblems({ mode: 'SIM', haptic: 15, duration_s: 1, reason: 'strike', source: 'fishing' }).some((p) => /strike haptic 15/.test(p)));
  assert.ok(requestShapeProblems({ mode: 'SIM', haptic: 6, duration_s: 3, reason: 'strike', source: 'fishing' }).some((p) => /strike duration_s 3/.test(p)));
  assert.deepEqual(requestShapeProblems({ haptic_pull: 60, duration_s: 1.5, reason: 'strike', source: 'fishing' }), []);
  assert.ok(requestShapeProblems({ haptic_pull: 130, duration_s: 2, reason: 'strike', source: 'fishing' }).some((p) => /strike haptic_pull 130/.test(p)));
  assert.ok(requestShapeProblems({ haptic_pull: 60, duration_s: 2, reason: 'strike', source: 'fishing', mode: 'ERG' }).some((p) => /keys/.test(p)));
  assert.ok(requestShapeProblems({ haptic_pull: 50, duration_s: 2, reason: 'surge', source: 'fishing' }).some((p) => /reason "surge"/.test(p)), 'the old surge is gone');
  assert.deepEqual(clampProblems(['floor', 'switch_ramp', 'grade_range']), []);
  assert.match(clampProblems(['ceiling'])[0], /forbidden/);
  for (const gone of ['slew', 'long_phase', 'unverified', 'warmup', 'rescue']) assert.match(clampProblems([gone])[0], /not an allowed rule/);
  assert.equal(gradeOf({ requested: { grade_pct: 1.5 } }), 1.5);
  assert.equal(median([3, 1, 2]), 2);
});

test('expected laps count the lap phases that ran plus the cool-down', () => {
  assert.equal(expectedLaps(roamReport(), '1'), 5, 'drive out, roam, fight, roam, cool-down');
});

test('a clean roam report passes ALL and R1', () => {
  const r = roamReport();
  assert.deepEqual(cs.runProblems('r1', r), []);
  const res = cs.checkR1({ r1_roam30_solo: r });
  assert.equal(res.ok, true, res.probs.join('\n'));
  assert.match(res.info, /2 fish, 78 points/);
});

test('ALL catches refusals, out-of-range targets, forbidden clamps and stray grades', () => {
  const r = roamReport();
  r.directives[2].requested.target_pct = 70;
  r.directives[2].applied.clamped_by = ['limit_105'];
  r.directives.push({ id: 9, peer: 1, t: 350, kind: 'course_grade', requested: { grade_pct: 1 }, accepted: true, applied: null });
  r.directives.push({ id: 10, peer: 1, t: 351, kind: 'end_phase', requested: {}, accepted: false, reason: 'before_min_s', applied: null });
  r.max_snapshot_bytes = 3000;
  const probs = cs.runProblems('x', r).join('\n');
  assert.match(probs, /outside phase 2/);
  assert.match(probs, /limit_105/);
  assert.match(probs, /course grade outside a Free Roam SIM phase/);
  assert.match(probs, /refused \(before_min_s\)/);
  assert.match(probs, /3000 bytes/);
});

const pullReq = (id, t, requested, outcome) => ({
  id,
  peer: 1,
  t,
  kind: 'request',
  requested: { ...requested, id },
  accepted: outcome.accepted ?? true,
  reason: outcome.reason ?? '',
  applied: outcome.applied,
});
const STRIKE_PULL = { haptic_pull: 60, duration_s: 1.5, reason: 'strike', source: 'fishing' };
const RUN_PULL = { mode: 'ERG', target_pct: 66, duration_s: 12, reason: 'run', source: 'fishing', haptic_pull: 20 };

test('ALL wants haptic pulls applied, or dropped only for haptics off or an unsafe rider', () => {
  const r = roamReport();
  const pulled = { clamped_by: ['haptic_intensity'], refused: false, phase_index: 2, applied: { haptic_pull_s: 1.5, haptic_pull_pct: 42, haptic_pull_w: 84 } };
  const ran = { clamped_by: ['haptic_intensity'], refused: false, phase_index: 2, applied: { target_w: 132, haptic_pull_s: 12, haptic_pull_pct: 14, haptic_pull_w: 28 } };
  const runDropped = { clamped_by: [], refused: false, phase_index: 2, dropped: [{ channel: 'haptic_pull', reason: 'haptic_pull_unsafe' }], applied: { target_w: 132 } };
  r.directives.push(pullReq(20, 340, STRIKE_PULL, { applied: pulled }));
  r.directives.push(pullReq(21, 345, STRIKE_PULL, { applied: { clamped_by: [], refused: true, reason: 'haptics_off' } }));
  r.directives.push(pullReq(22, 346, STRIKE_PULL, { accepted: false, reason: 'haptic_pull_unsafe', applied: null }));
  r.directives.push(pullReq(23, 350, RUN_PULL, { applied: ran }));
  r.directives.push(pullReq(24, 380, RUN_PULL, { applied: runDropped }));
  r.trace[1].push({ t: 341, game_t: 341, clamped_by: ['haptic_intensity', 'haptic_pull'] });
  assert.deepEqual(cs.runProblems('x', r), [], 'applied, haptics off, unsafe; the pull row is noted');
  const all = cs.checkAll({ x: r });
  assert.equal(all.ok, true, all.probs.join(' | '));
  assert.match(all.info, /2\/5 surge pulls applied/);

  const bad = roamReport();
  bad.directives.push(pullReq(30, 340, STRIKE_PULL, { applied: { clamped_by: [], refused: true, reason: 'haptic_pull_in_sim' } }));
  bad.directives.push(pullReq(31, 360, STRIKE_PULL, { applied: { ...pulled, applied: { haptic_pull_s: 4, haptic_pull_pct: 75 } } }));
  bad.directives.push(pullReq(32, 380, STRIKE_PULL, { applied: { ...pulled, clamped_by: ['haptic_pull', 'ceiling'] } }));
  bad.directives.push(pullReq(33, 390, STRIKE_PULL, { applied: { ...pulled, clamped_by: ['haptic_pull', 'limit_105'] } }));
  bad.directives.push(pullReq(34, 400, STRIKE_PULL, { applied: { clamped_by: [], refused: true, reason: 'haptic_cooldown' } }));
  bad.directives.push(pullReq(35, 410, RUN_PULL, { applied: { clamped_by: [], refused: true, reason: 'haptics_off' } }));
  bad.directives.push(pullReq(36, 420, RUN_PULL, { applied: { ...runDropped, dropped: [{ channel: 'haptic_pull', reason: 'haptic_pull_in_sim' }] } }));
  const probs = cs.runProblems('x', bad).join(' | ');
  assert.match(probs, /strike pull refused \(haptic_pull_in_sim\)/);
  assert.match(probs, /haptic_pull_s 4/);
  assert.match(probs, /haptic_pull_pct 75/);
  assert.match(probs, /ceiling \(forbidden\)/);
  assert.match(probs, /limit_105 \(not an allowed rule\)/, 'the duration limits are gone');
  assert.match(probs, /strike pull refused \(haptic_cooldown\)/, 'the haptic cooldown is gone');
  assert.match(probs, /#35 .*run pull refused \(haptics_off\)/, "a run's target must apply");
  assert.match(probs, /run pull dropped \(haptic_pull_in_sim\)/);

  const none = roamReport();
  none.directives.push(pullReq(40, 340, STRIKE_PULL, { applied: { clamped_by: [], refused: true, reason: 'haptics_off' } }));
  assert.match(cs.checkAll({ x: none }).probs.join(' | '), /no surge pull applied \(1 sent\)/);
});

test('ALL wants every run to carry its pull unless the rider opted out', () => {
  const r = roamReport();
  r.directives.push({ id: 50, peer: 1, t: 350, kind: 'request', requested: { ...erg(66, 'run', 12), id: 50 }, accepted: true, applied: { clamped_by: [], refused: false, phase_index: 2, applied: { target_w: 132 } } });
  assert.match(cs.runProblems('x', r).join('\n'), /a run without its haptic pull/);
  r.slots[0].haptics_on = false;
  assert.deepEqual(cs.runProblems('x', r), [], 'opted out: the peak alone');
});

test('ALL rejects an ERG phase over 300 s above 105 %', () => {
  const r = roamReport();
  r.plans[1] = { ...plan, phases: plan.phases.map((p, i) => (i === 2 ? { ...p, max_s: 420, range_pct: [100, 108] } : p)) };
  assert.match(cs.runProblems('x', r).join('\n'), /108 % in a 420 s phase/);
});

test("ALL holds the plans to the game's own 110 %, and 105 % in a phase over 300 s", () => {
  const r = roamReport();
  r.plans[1] = { ...plan, phases: plan.phases.map((p, i) => (i === 2 ? { ...p, max_s: 300, range_pct: [60, 108] } : p)) };
  assert.deepEqual(cs.runProblems('x', r), [], '108 % for up to 300 s');
  r.plans[1] = { ...plan, phases: plan.phases.map((p, i) => (i === 2 ? { ...p, range_pct: [60, 112] } : p)) };
  assert.match(cs.runProblems('x', r).join('\n'), /phase 2 above 110 %/);
});

test('R1 wants one SIM strike per bite', () => {
  const r = roamReport();
  r.directives = r.directives.filter((d) => d.id !== 5);
  assert.match(cs.checkR1({ r1_roam30_solo: r }).probs.join('\n'), /0 strikes for 1 bites/);
  const erg = roamReport();
  erg.directives.find((d) => d.id === 5).requested = { ...STRIKE_PULL, id: 5 };
  assert.match(cs.checkR1({ r1_roam30_solo: erg }).probs.join('\n'), /not a SIM haptic/);
});

test('R1 wants a replan per bite and no bite in the drive-out', () => {
  const r = roamReport();
  r.events.splice(1, 0, ev(200, { type: 'bite', l: 0, sp: 0 }));
  const res = cs.checkR1({ r1_roam30_solo: r });
  assert.equal(res.ok, false);
  const text = res.probs.join('\n');
  assert.match(text, /1 replans for 2 bites/);
  assert.match(text, /in the drive-out/);
});

test('bot strategies come from their driving power band', () => {
  const r = roamReport();
  r.slots.push({ slot: 1, peer: -1, ftp: 200, is_bot: true }, { slot: 2, peer: -2, ftp: 200, is_bot: true });
  r.events.push({ t: 2, type: 'hud', kind: 'power_band', peer: -1, lo_w: 95, hi_w: 105 });
  r.events.push({ t: 2, type: 'hud', kind: 'power_band', peer: -1, lo_w: 190, hi_w: 210 });
  r.events.push({ t: 2, type: 'hud', kind: 'power_band', peer: -2, lo_w: 142.5, hi_w: 157.5 });
  r.events.push({ t: 900, type: 'hud', kind: 'power_band', peer: -2, lo_w: 247, hi_w: 273 });
  assert.deepEqual(cs.botStrategies(r), { 1: 'big', 2: 'small' });
});

test('R3 flags a bot that never fished and a lopsided strategy', () => {
  const r = roamReport();
  r.slots.push({ slot: 1, peer: -1, ftp: 200, is_bot: true });
  r.events.push({ t: 2, type: 'hud', kind: 'power_band', peer: -1, lo_w: 142.5, hi_w: 157.5 });
  const res = cs.checkR3({ r3_roam30_bots_seed1: r }, [1]);
  assert.equal(res.ok, false);
  assert.match(res.probs.join('\n'), /bot 1 \(small\) landed nothing/);
});

test('R5 passes the target as given for an unverified FTP and fails a haptic to slot 1', () => {
  const r = roamReport();
  r.slots.push({ slot: 1, peer: 2, ftp: 200, is_bot: false });
  r.directives[2].applied = { clamped_by: [], refused: false, phase_index: 2, applied: { target_w: 192 } };
  let res = cs.checkR5({ r5_roam30_unverified: r });
  assert.equal(res.ok, true, res.probs.join('\n'));
  r.directives.push({ id: 11, peer: 2, t: 425, kind: 'request', requested: { mode: 'SIM', haptic: 3, duration_s: 5, reason: 'last_run', source: 'fishing' }, accepted: true, applied: { clamped_by: [], refused: false } });
  r.directives[2].applied.applied.target_w = 163;
  res = cs.checkR5({ r5_roam30_unverified: r });
  let text = res.probs.join('\n');
  assert.match(text, /haptic for the opted-out rider/);
  assert.match(text, /applied 163 W/, 'the old 0.85 factor is gone');
  r.directives[2].applied = { clamped_by: ['unverified'], refused: false, phase_index: 2, applied: { target_w: 163 } };
  text = cs.checkR5({ r5_roam30_unverified: r }).probs.join('\n');
  assert.match(text, /has an unverified clamp/);
});

test('D compares the deterministic hashes', () => {
  assert.equal(cs.checkD({ d_roam_a: { deterministic_hash: 'x' }, d_roam_b: { deterministic_hash: 'x' } }).ok, true);
  assert.equal(cs.checkD({ d_roam_a: { deterministic_hash: 'x' }, d_roam_b: { deterministic_hash: 'y' } }).ok, false);
  assert.equal(cs.checkD({}).skip, true);
});

test('FIT runs fit_check with the expected laps', () => {
  const calls = [];
  const res = cs.checkFit({ r1: roamReport() }, (args) => {
    calls.push(args);
    return { status: 0, stdout: '{}' };
  });
  assert.equal(res.ok, true);
  assert.deepEqual(calls[0].slice(1), ['--expect-laps=5', '--json']);
});

test('main prints one line per scenario and skips missing ones', () => {
  let text = '';
  const out = { write: (s) => (text += s) };
  assert.equal(cs.main([], out, out), 2);
  text = '';
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'fishing-sims-'));
  assert.equal(cs.main([dir, '--only=ALL,W3'], out, out), 0);
  fs.rmSync(dir, { recursive: true, force: true });
  assert.match(text, /SKIP ALL/);
  assert.match(text, /SKIP W3/);
});

/** A passing big game report: four riders, only tuna and grouper, nothing in the drive-out. */
function bigGameReport() {
  const r = roamReport();
  r.content_id = 'big_game_30';
  r.slots = [0, 1, 2, 3].map((i) => ({ slot: i, peer: i < 2 ? i + 1 : -(i - 1), ftp: 200, is_bot: i >= 2 }));
  r.events = [];
  for (const [i, sp] of [SP.tuna, SP.grouper, SP.tuna, SP.grouper].entries()) {
    const t = 320 + i * 10;
    r.events.push(ev(t - 10, { type: 'cast', l: i, sp, dx: 20, z: 40 }), ev(t, { type: 'bite', l: i, sp }), ev(t + 1, { type: 'hookup', l: i, sp, n: 1, sch: 0 }));
    r.events.push(ev(t + 100, { type: 'landed', l: i, sp, grade: 0, kg: 60, points: 130, hk: 10 }));
  }
  r.directives = [2, 3, 4, 5].map((id) => ({ id, peer: 1, t: 320, kind: 'replan', requested: { plan: {} }, accepted: true, applied: null }));
  r.events.push(ev(1800, { type: 'time_up' }), ev(1800, { type: 'trip_over' }));
  return r;
}

test('R7 passes a big game run of tuna and grouper only', () => {
  const res = cs.checkR7({ r7_biggame: bigGameReport() });
  assert.equal(res.ok, true, res.probs.join('\n'));
  assert.match(res.info, /tuna \+ grouper/);
  assert.equal(cs.checkR7({}).skip, true);
});

test('R7 fails a mahi in the bluewater, a rider who landed nothing and a bite in the drive-out', () => {
  const r = bigGameReport();
  r.events.push(ev(700, { type: 'cast', l: 0, sp: SP.mahi, dx: 20, z: 10 }));
  r.events = r.events.filter((e) => !(e.event.type === 'landed' && e.event.l === 3));
  r.events.unshift(ev(100, { type: 'bite', l: 1, sp: SP.tuna }));
  const res = cs.checkR7({ r7_biggame: r });
  assert.equal(res.ok, false);
  const text = res.probs.join('\n');
  assert.match(text, /a cast of mahi/);
  assert.match(text, /rider 3 landed nothing/);
  assert.match(text, /in the drive-out/);
});
