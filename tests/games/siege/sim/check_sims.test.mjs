// node --test tests/games/siege/sim/check_sims.test.mjs: check_sims.mjs on small synthetic
// reports (a passing and a failing case per scenario), plus the CLI.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

import * as cs from './check_sims.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));

// --- synthetic reports -----------------------------------------------------------------------------

const W = (d, n) => ({ role: 'wave', kind: 'WORK', d, n });
const BR = (d, n) => ({ role: 'break', kind: 'RECOVERY', d, n });
const WARM = { role: 'warmup_wave', kind: 'WARMUP', d: 300, n: 0 };
const BUILD = { role: 'build_break', kind: 'RECOVERY', d: 120, n: 0 };
const COOL = { role: 'cooldown', kind: 'COOLDOWN', d: 180, n: 0 };

const SHAPES = {
  short: [WARM, BUILD, W(300, 1), BR(180, 1), W(300, 2), BR(180, 2), W(300, 3), COOL],
  vo2: [
    WARM, BUILD,
    ...[1, 2, 3, 4, 5, 6].flatMap((n) => (n < 6 ? [W(120, n), BR(180, n)] : [W(120, n)])),
    COOL,
  ],
  sweetspot: [WARM, BUILD, W(900, 1), BR(300, 1), W(900, 2), COOL],
  endurance: [WARM, BUILD, W(2700, 1), COOL],
  drill: [
    { role: 'build_break', kind: 'WARMUP', d: 20, n: 0 },
    { role: 'wave', kind: 'WARMUP', d: 100, n: 1 },
    COOL,
  ],
};
const BASE_PCT = { short: 95, vo2: 112, sweetspot: 90, endurance: 70, drill: 60 };

function planOf(content, offset = 0) {
  return {
    cooldown_appended: true,
    phases: SHAPES[content].map((p) => {
      let target = 50;
      if (p.role === 'wave') {
        target = BASE_PCT[content];
        if (p.kind === 'WORK') target = Math.max(target + offset, 50);
      }
      const ph = { kind: p.kind, mode: 'ERG', target_pct: target, duration_s: p.d, lap: true, label: `${p.role} ${p.n}` };
      if (p.role !== 'cooldown') ph.meta = { role: p.role, number: p.n };
      return ph;
    }),
  };
}

function spansOf(content) {
  let t = 0;
  return SHAPES[content].map((p, i) => {
    const s = { index: i, kind: p.kind, mode: 'ERG', label: `${p.role} ${p.n}`, start: t, end: t + p.d, ended_by: 'duration' };
    t += p.d;
    return s;
  });
}

const ge = (t, event) => ({ type: 'game_event', t, pt: t, event });

function report(o = {}) {
  const content = o.content ?? 'short';
  const players = o.players ?? 4;
  const bots = o.bots ?? 0;
  const slots = [];
  for (let i = 0; i < players + bots; i++) {
    slots.push({ slot: i, peer: i < players ? i + 1 : -(i - players + 1), is_bot: i >= players, ftp: 200, ftp_verified: true });
  }
  const plans = {};
  const phases = {};
  const offsets = o.offsets ?? [];
  for (const s of slots) {
    plans[String(s.peer)] = planOf(content, s.is_bot ? 0 : offsets[s.slot] ?? 0);
    phases[String(s.peer)] = spansOf(content);
  }
  return {
    schema: 1,
    game_id: 'siege',
    content_id: content,
    role: o.role ?? (players > 1 ? 'HOST' : 'SOLO'),
    seed: o.seed ?? 1,
    args: { game: 'siege', content, players, bots, seed: o.seed ?? 1, player_options: o.playerOptions ?? [] },
    slots,
    plans,
    plan_warnings: Object.fromEntries(slots.map((s) => [String(s.peer), []])),
    end_reason: o.end ?? 'complete',
    finished_reason: o.finished ?? 'complete',
    events: o.events ?? [],
    phases,
    directives: o.directives ?? [],
    directives_unmatched: [],
    trace: o.trace ?? {},
    snapshots: [],
    max_snapshot_bytes: o.maxBytes ?? 1200,
    oversize_snapshots: 0,
    results: { score: o.score ?? 75, grade: 'B' },
    fit_paths: slots.filter((s) => !s.is_bot).map((s) => `/x/fit/${s.peer}.fit`),
    deterministic_hash: o.hash ?? 'abc',
  };
}

const named = (entries) => Object.fromEntries(entries);
const by = (rs, id) => rs.find((r) => r.id === id);

function s9set(over = {}) {
  const set = {};
  for (const c of cs.CONTENTS) {
    for (const n of [1, 2, 3]) {
      set[`s9_${c}_seed${n}`] = report({ content: c, seed: n, score: 75, ...(over[c] ?? {}) });
    }
  }
  return set;
}

// --- loading ---------------------------------------------------------------------------------------

test('loadReports reads Siege reports only', () => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'cs-'));
  fs.writeFileSync(path.join(d, 'a.json'), JSON.stringify(report()));
  fs.writeFileSync(path.join(d, 'b.json'), JSON.stringify({ schema: 1, game_id: 'workout' }));
  fs.writeFileSync(path.join(d, 'c.txt'), 'x');
  assert.deepEqual(Object.keys(cs.loadReports(d)), ['a']);
  fs.writeFileSync(path.join(d, 'bad.json'), '{');
  assert.throws(() => cs.loadReports(d), /bad.json/);
});

// --- S1, S2 ------------------------------------------------------------------------------------------

test('S1 passes with at most one Breach per run and a mean score in 64-89', () => {
  const set = {};
  for (const n of [1, 2, 3]) {
    set[`s9_short_seed${n}`] = report({ seed: n, score: 70 + n, events: n === 2 ? [ge(500, { type: 'breach', n: 1 })] : [] });
  }
  const r = cs.checkS1(set);
  assert.equal(r.status, 'PASS', r.details.join('\n'));
});

test('S1 fails on two Breaches, on a low mean score and on a missing seed', () => {
  const two = report({ seed: 1, events: [ge(500, { type: 'breach', n: 1 }), ge(700, { type: 'breach', n: 2 })] });
  let r = cs.checkS1({ s9_short_seed1: two, s9_short_seed2: report({ seed: 2 }), s9_short_seed3: report({ seed: 3 }) });
  assert.equal(r.status, 'FAIL');
  assert.match(r.details.join('\n'), /2 Breaches/);
  r = cs.checkS1(named([1, 2, 3].map((n) => [`s9_short_seed${n}`, report({ seed: n, score: 50 })])));
  assert.match(r.details.join('\n'), /T1: mean score 50 outside 64-89/);
  r = cs.checkS1(named([1, 2].map((n) => [`s9_short_seed${n}`, report({ seed: n })])));
  assert.match(r.details.join('\n'), /missing report s9_short_seed3/);
  r = cs.checkS1({});
  assert.equal(r.status, 'SKIP');
});

test('the seeds option narrows S1, S2, S4 and S9 to the seeds that were run', () => {
  const one = { s9_short_seed1: report({ seed: 1, score: 75 }) };
  assert.equal(cs.checkS1(one).status, 'FAIL', 'three seeds by default');
  assert.equal(cs.checkS1(one, { seeds: [1] }).status, 'PASS');
  const s2 = {};
  for (const [v, [p, b]] of Object.entries(cs.S2_VARIANTS)) s2[`s2_short_${v}_seed1`] = report({ players: p, bots: b, seed: 1, score: 80 });
  assert.equal(cs.checkS2(s2, { seeds: [1] }).status, 'PASS');
  const s4 = { s9_short_seed1: report({ score: 80 }), s4_short_c90_seed1: report({ score: 70 }), s4_short_c80_seed1: report({ score: 60 }) };
  assert.equal(cs.checkS4(s4, { seeds: [1] }).status, 'PASS');
  const s9 = {};
  for (const c of cs.CONTENTS) s9[`s9_${c}_seed1`] = report({ content: c, score: 75 });
  assert.match(cs.checkS9(s9, { seeds: [1] }).details.join(' '), /no siege engine was ever pushed/);
  assert.doesNotMatch(cs.checkS9(s9, { seeds: [1] }).details.join(' '), /missing report/);
});

test('S1 rejects a report that was not 4 riders or did not complete', () => {
  const set = named([1, 2, 3].map((n) => [`s9_short_seed${n}`, report({ seed: n, players: n === 1 ? 2 : 4, end: n === 3 ? 'paused' : 'complete' })]));
  const d = cs.checkS1(set).details.join('\n');
  assert.match(d, /players 2, wanted 4/);
  assert.match(d, /end_reason paused/);
});

test('S2 checks each variant for Breaches and T1', () => {
  const set = {};
  for (const [v, [p, b]] of Object.entries(cs.S2_VARIANTS)) {
    for (const n of [1, 2, 3]) set[`s2_short_${v}_seed${n}`] = report({ players: p, bots: b, seed: n, score: 80 });
  }
  assert.equal(cs.checkS2(set).status, 'PASS', cs.checkS2(set).details.join('\n'));
  set.s2_short_2h_seed2 = report({ players: 2, seed: 2, score: 20 });
  set.s2_short_2h_seed3 = report({ players: 2, seed: 3, score: 20 });
  const r = cs.checkS2(set);
  assert.equal(r.status, 'FAIL');
  assert.match(r.details.join('\n'), /2h: T1/);
});

// --- S3 ------------------------------------------------------------------------------------------------

test('S3 wants a Breach inside the first full wave of every barely-pedaling run', () => {
  const ok = named(cs.CONTENTS.map((c) => [`s3_${c}_weak`, report({ content: c, events: [ge(500, { type: 'breach', n: 1 })] })]));
  assert.equal(cs.checkS3(ok).status, 'PASS', cs.checkS3(ok).details.join('\n'));
  const early = { ...ok, s3_short_weak: report({ content: 'short', events: [ge(100, { type: 'breach', n: 1 })] }) };
  assert.match(cs.checkS3(early).details.join('\n'), /s3_short_weak: no Breach in wave 1/);
  const none = { ...ok, s3_vo2_weak: report({ content: 'vo2', events: [] }) };
  assert.equal(cs.checkS3(none).status, 'FAIL');
  const late = { ...ok, s3_vo2_weak: report({ content: 'vo2', events: [ge(700, { type: 'breach', n: 1 })] }) };
  assert.equal(cs.checkS3(late).status, 'FAIL', 'wave 1 of vo2 is 420-540 s');
  const wrong = { ...ok, s3_short_weak: { ...ok.s3_short_weak, args: { ...ok.s3_short_weak.args, riders: ['zero'] } } };
  assert.match(cs.checkS3(wrong).details.join(' '), /s3_short_weak: riders \["zero"\]/);
});

// --- S4 --------------------------------------------------------------------------------------------------

test('S4 wants the mean score to fall strictly with compliance', () => {
  const mk = (a, b, c) => {
    const set = {};
    for (const n of [1, 2, 3]) {
      set[`s9_short_seed${n}`] = report({ seed: n, score: a });
      set[`s4_short_c90_seed${n}`] = report({ seed: n, score: b });
      set[`s4_short_c80_seed${n}`] = report({ seed: n, score: c });
    }
    return set;
  };
  assert.equal(cs.checkS4(mk(80, 70, 60)).status, 'PASS');
  const eq = cs.checkS4(mk(80, 80, 60));
  assert.equal(eq.status, 'FAIL');
  assert.match(eq.details.join('\n'), /100% \(80\) is not above 90% \(80\)/);
  assert.equal(cs.checkS4(mk(80, 70, 70)).status, 'FAIL');
  assert.equal(cs.checkS4({}).status, 'SKIP');
});

// --- S5 --------------------------------------------------------------------------------------------------

const OD = { mode: 'SIM', duration_s: 30, reason: 'overdrive', source: 'siege' };
function odDirective(id, peer, t, phase, over = {}) {
  return {
    id, peer, t, kind: 'request', requested: { ...OD, id }, accepted: true, reason: '',
    applied: { id, kind: 'request', refused: false, reason: '', clamped_by: [], t, game_t: t, phase_index: phase, applied: { sim_block: true, duration_s: 30, grade_pct: 0 }, ...over },
  };
}

test('S5 passes a clean run and checks every part', () => {
  const r = report({ content: 'drill', players: 1, directives: [] });
  assert.equal(cs.checkS5({ s5_drill: r }).status, 'PASS');
  assert.equal(cs.planLaps(r), 3);
  assert.equal(cs.planLaps(report({ content: 'vo2' })), 14);
  assert.equal(cs.planLaps(report({ content: 'short' })), 8);
  assert.equal(cs.planLaps(report({ content: 'sweetspot' })), 6);
  assert.equal(cs.planLaps(report({ content: 'endurance' })), 4);
});

test('S5 fails directives that are not exactly the Overdrive block', () => {
  const extra = odDirective(1, 1, 500, 2);
  extra.requested.mode_grade = 2;
  let d = cs.checkS5({ r: report({ directives: [extra] }) }).details.join('\n');
  assert.match(d, /keys duration_s,mode,mode_grade,reason,source/);
  const wrong = odDirective(2, 1, 500, 2);
  wrong.requested.duration_s = 20;
  d = cs.checkS5({ r: report({ directives: [wrong] }) }).details.join('\n');
  assert.match(d, /duration_s 20, wanted 30/);
  const other = { id: 3, peer: 1, t: 1, kind: 'cadence_band', requested: {}, accepted: true, applied: null };
  assert.match(cs.checkS5({ r: report({ directives: [other] }) }).details.join('\n'), /kind cadence_band/);
  const refused = odDirective(4, 1, 500, 2, { refused: true, reason: 'switch_spacing' });
  assert.match(cs.checkS5({ r: report({ directives: [refused] }) }).details.join('\n'), /refused by the governor/);
  const unclamped = odDirective(5, 1, 500, 2);
  delete unclamped.applied.clamped_by;
  assert.match(cs.checkS5({ r: report({ directives: [unclamped] }) }).details.join('\n'), /no clamped_by/);
  const dropped = odDirective(6, 1, 500, 2, { dropped: [{ channel: 'haptic' }] });
  assert.match(cs.checkS5({ r: report({ directives: [dropped] }) }).details.join('\n'), /dropped channels/);
});

test('S5 holds the floor, never goes above the plan and wants no haptics against the trace', () => {
  // Phase 2 of short is wave 1 at 95% of 200 W: 190 W planned.
  const rows = (mutate) => ({
    1: Array.from({ length: 400 }, (_, i) => mutate({ t: i, game_t: i, mode: 'ERG', applied_pct: 60, applied_target_w: 120, haptic: 0, phase: 2, clamped_by: [] }, i)),
  });
  assert.equal(cs.checkS5({ r: report({ players: 1, trace: rows((x) => x) }) }).status, 'PASS');
  let d = cs.checkS5({ r: report({ players: 1, trace: rows((x, i) => (i === 100 ? { ...x, applied_target_w: 40 } : x)) }) }).details.join('\n');
  assert.match(d, /ERG at 40 W at 100 s \(below the 50 W floor\)/);
  assert.equal(cs.checkS5({ r: report({ players: 1, trace: rows((x) => ({ ...x, applied_target_w: 190, applied_pct: 95 })) }) }).status, 'PASS', 'exactly the plan');
  d = cs.checkS5({ r: report({ players: 1, trace: rows((x, i) => (i === 350 ? { ...x, applied_target_w: 236, applied_pct: 118 } : x)) }) }).details.join('\n');
  assert.match(d, /ERG at 236 W at 350 s \(above the plan's 190 W\)/);
  // A break (phase 1, 50% = 100 W) at a wave's watts is above its plan too.
  d = cs.checkS5({ r: report({ players: 1, trace: rows((x, i) => (i === 20 ? { ...x, phase: 1, applied_target_w: 190 } : x)) }) }).details.join('\n');
  assert.match(d, /ERG at 190 W at 20 s \(above the plan's 100 W\)/);
  // The floor is never "above the plan", even where the plan asks for less.
  const low = report({ players: 1, trace: rows((x) => ({ ...x, phase: 1, applied_target_w: 50 })) });
  low.slots[0].ftp = 80;
  assert.equal(cs.checkS5({ r: low }).status, 'PASS');
  // A client's row may name the new phase a write slot before the break's target lands: the first
  // 2 s of a phase allow the phase before's target, never later.
  const edge = (t) => {
    const trace = { 1: Array.from({ length: 300 }, (_, k) => ({ t: 500 + k, game_t: 500 + k, mode: 'ERG', applied_pct: 95, applied_target_w: 190, haptic: 0, phase: 500 + k < 720 ? 2 : 3, clamped_by: [] })) };
    for (const row of trace[1]) if (row.phase === 3 && row.game_t !== t) row.applied_target_w = 100;
    return report({ players: 1, trace });
  };
  assert.equal(cs.checkS5({ r: edge(720) }).status, 'PASS', 'at the break\'s first second');
  assert.match(cs.checkS5({ r: edge(722) }).details.join('\n'), /ERG at 190 W at 722 s \(above the plan's 100 W\)/);
  d = cs.checkS5({ r: report({ players: 1, trace: rows((x, i) => (i === 350 ? { ...x, haptic: 0.5 } : x)) }) }).details.join('\n');
  assert.match(d, /haptics/);
  // No warm-up any more: 70% (or SIM) in the first 300 s is fine.
  assert.equal(cs.checkS5({ r: report({ players: 1, trace: rows((x, i) => (i === 100 ? { ...x, applied_pct: 70 } : x)) }) }).status, 'PASS');
  assert.equal(cs.checkS5({ r: report({ players: 1, trace: rows((x, i) => (i === 10 ? { ...x, mode: 'SIM' } : x)) }) }).status, 'PASS');
});

test('S5 fails plan warnings, wrong laps, wrong offsets, big snapshots and runs that did not complete', () => {
  const warn = report({ players: 1 });
  warn.plan_warnings['1'] = ['a warning'];
  assert.match(cs.checkS5({ r: warn }).details.join('\n'), /plan warnings/);
  const laps = report({ content: 'vo2', players: 1 });
  laps.plans['1'].phases.pop();
  assert.match(cs.checkS5({ r: laps }).details.join('\n'), /plan has 13 laps, wanted 14/);
  const big = report({ players: 1, maxBytes: 9000 });
  assert.match(cs.checkS5({ r: big }).details.join('\n'), /largest snapshot 9000 B/);
  assert.match(cs.checkS5({ r: report({ players: 1, end: 'timeout' }) }).details.join('\n'), /end_reason timeout/);
  const offs = report({ content: 'vo2', offsets: [5, -10, 0, 5], playerOptions: [{ wave_offset: 5 }, { wave_offset: -10 }, { wave_offset: 0 }, { wave_offset: 5 }] });
  assert.equal(cs.checkS5({ r: offs }).status, 'PASS');
  assert.deepEqual(offs.plans['1'].phases.filter((p) => p.kind === 'WORK').map((p) => p.target_pct), [117, 117, 117, 117, 117, 117]);
  assert.deepEqual(offs.plans['2'].phases.filter((p) => p.kind === 'WORK').map((p) => p.target_pct), [102, 102, 102, 102, 102, 102]);
  offs.plans['2'].phases.find((p) => p.kind === 'WORK').target_pct = 112;
  assert.match(cs.checkS5({ r: offs }).details.join('\n'), /peer 2 wave target 112%, wanted 102% \(offset -10\)/);
  const over = report({ content: 'short', players: 1 });
  over.plans['1'].phases[2].target_pct = 110;
  assert.match(cs.checkS5({ r: over }).details.join('\n'), /wave 1 at 110%, wanted 95%/);
  const under = report({ content: 'short', players: 1 });
  under.plans['1'].phases[2].target_pct = 45;
  assert.match(cs.checkS5({ r: under }).details.join('\n'), /wave 1 at 45% \(50\.\.105\)/);
  // No cap: a long wave at +5 builds at base + 5 (sweetspot 95% over 900 s), and that passes.
  const long = report({ content: 'sweetspot', offsets: [5], players: 1, playerOptions: [{ wave_offset: 5 }] });
  assert.deepEqual(long.plans['1'].phases.filter((p) => p.kind === 'WORK').map((p) => p.target_pct), [95, 95]);
  assert.equal(cs.checkS5({ r: long }).status, 'PASS');
});

// --- S6 --------------------------------------------------------------------------------------------------

test('S6 wants no rescue, the load on the plan and every phase to run on', () => {
  const ok = report({ content: 'sweetspot' });
  assert.equal(cs.checkS6({ s6_sweetspot_cadence_drop: ok }).status, 'PASS');
  assert.equal(cs.checkS6({}).status, 'SKIP');
  const rescue = report({ content: 'sweetspot', events: [{ type: 'rescue', t: 1230, pt: 1230, peer: 1, active: true }] });
  assert.match(cs.checkS6({ s6_sweetspot_cadence_drop: rescue }).details.join('\n'), /a rescue event/);
  const skipped = report({ content: 'sweetspot' });
  skipped.phases['1'][2].ended_by = 'end_phase';
  assert.match(cs.checkS6({ s6_sweetspot_cadence_drop: skipped }).details.join('\n'), /ended by "end_phase"/);
  const fewer = report({ content: 'sweetspot' });
  fewer.phases['1'].splice(3, 1);
  assert.match(cs.checkS6({ s6_sweetspot_cadence_drop: fewer }).details.join('\n'), /phases ran/);
  const traceRescue = report({ content: 'sweetspot', trace: { 1: [{ game_t: 1300, t: 1300, rescue: true, mode: 'ERG' }] } });
  assert.match(cs.checkS6({ s6_sweetspot_cadence_drop: traceRescue }).details.join('\n'), /a rescue row at 1300 s/);
  const drop = report({ content: 'sweetspot' });
  const ph = drop.plans['1'].phases.findIndex((p) => p.kind === 'WORK');
  const want = drop.plans['1'].phases[ph].target_pct;
  drop.trace = { 1: [{ game_t: 1210, t: 1210, mode: 'ERG', phase: ph, applied_pct: want / 2 }] };
  assert.match(cs.checkS6({ s6_sweetspot_cadence_drop: drop }).details.join('\n'), /the load dropped/);
  drop.trace['1'][0].applied_pct = want;
  assert.equal(cs.checkS6({ s6_sweetspot_cadence_drop: drop }).status, 'PASS');
});

// --- S7 --------------------------------------------------------------------------------------------------

test('S7 wants the same hash and the same game events', () => {
  const ev = [ge(430, { type: 'wave_start', n: 1 }), ge(540, { type: 'wave_end', n: 1 })];
  const a = report({ content: 'vo2', events: ev, hash: 'h1' });
  const b = report({ content: 'vo2', events: ev, hash: 'h1' });
  assert.equal(cs.checkS7({ s7_vo2_seed1: a, s9_vo2_seed1: b }).status, 'PASS');
  const c = report({ content: 'vo2', events: ev, hash: 'h2' });
  assert.match(cs.checkS7({ s7_vo2_seed1: a, s9_vo2_seed1: c }).details.join('\n'), /deterministic_hash differs/);
  const d = report({ content: 'vo2', events: ev.slice(0, 1), hash: 'h1' });
  assert.match(cs.checkS7({ s7_vo2_seed1: a, s9_vo2_seed1: d }).details.join('\n'), /game events differ/);
  assert.equal(cs.checkS7({ s7_vo2_seed1: a }).status, 'FAIL');
  assert.equal(cs.checkS7({}).status, 'SKIP');
  const none = report({ content: 'vo2' });
  assert.match(cs.checkS7({ s7_vo2_seed1: none, s9_vo2_seed1: none }).details.join('\n'), /no game events/);
});

// --- S9: T3, T4 ---------------------------------------------------------------------------------------------

/** Events: `leaks` distinct leaking spearmen inside wave 1 plus rams pushed / killed / leaked,
 *  and optionally siege towers pushed / killed / docked. */
function s9events(content, leaks, rams = { push: 3, killed: 3, leaked: 0 }, towers = { push: 0, killed: 0, docked: 0 }) {
  const w1 = { short: 430, vo2: 430, sweetspot: 430, endurance: 430 }[content];
  const evs = [];
  for (let i = 0; i < leaks; i++) evs.push(ge(w1 + 10 + i, { type: 'leak', id: 1000 + i, et: 1, dmg: 2 }));
  for (let i = 0; i < rams.push; i++) evs.push(ge(w1 + 20, { type: 'push', id: 50 + i, et: 4, prog_dm: 1834 }));
  for (let i = 0; i < rams.killed; i++) evs.push(ge(w1 + 30 + i, { type: 'kill', id: 50 + i, et: 4, src: 2, x2: 0 }));
  for (let i = 0; i < rams.leaked; i++) {
    evs.push(ge(w1 + 40 + i, { type: 'leak', id: 70 + i, et: 4, dmg: 1 }));
    evs.push(ge(w1 + 41 + i, { type: 'leak', id: 70 + i, et: 4, dmg: 1 }));
  }
  for (let i = 0; i < towers.push; i++) evs.push(ge(w1 + 21, { type: 'push', id: 90 + i, et: 5, prog_dm: 2554 }));
  for (let i = 0; i < towers.killed; i++) evs.push(ge(w1 + 50 + i, { type: 'kill', id: 90 + i, et: 5, src: 1, x2: 0 }));
  for (let i = 0; i < towers.docked; i++) evs.push(ge(w1 + 60 + i, { type: 'dock', id: 90 + towers.killed + i }));
  return evs;
}

test('leakStats counts distinct enemies inside waves per wave-minute', () => {
  const r = report({ content: 'short', events: [...s9events('short', 3, { push: 0, killed: 0, leaked: 1 }), ge(10, { type: 'leak', id: 9, et: 1, dmg: 2 })] });
  const s = cs.leakStats(r);
  assert.equal(s.minutes, 15, '3 waves of 5 min');
  assert.equal(s.leaks, 4, '3 spearmen + 1 ram that battered twice; the warm-up leak at 10 s is outside a wave');
  assert.equal(s.rate, 4 / 15);
});

test('engineStats: stopped = killed rams that never leaked', () => {
  const r = report({ events: s9events('short', 0, { push: 4, killed: 3, leaked: 1 }) });
  assert.deepEqual(cs.engineStats(r), { spawned: 4, stopped: 3, reached: 1 });
});

test('engineStats: a ram that reached the gate and died before its first leak is not stopped', () => {
  const r = report({
    events: [
      ge(500, { type: 'push', id: 7, et: 4, prog_dm: 1834 }),
      ge(800, { type: 'reach', id: 7, et: 4 }),
      ge(800.1, { type: 'kill', id: 7, et: 4, src: 2, x2: 0 }),
      ge(510, { type: 'push', id: 8, et: 4, prog_dm: 1584 }),
      ge(700, { type: 'kill', id: 8, et: 4, src: 1, x2: 0 }),
    ],
  });
  assert.deepEqual(cs.engineStats(r), { spawned: 2, stopped: 1, reached: 1 });
});

test('engineStats: a siege tower that docks counts as reaching the gate', () => {
  const r = report({ events: s9events('short', 0, { push: 0, killed: 0, leaked: 0 }, { push: 3, killed: 1, docked: 2 }) });
  assert.deepEqual(cs.engineStats(r), { spawned: 3, stopped: 1, reached: 2 });
  const late = report({
    events: [
      ge(500, { type: 'push', id: 7, et: 5, prog_dm: 2554 }),
      ge(700, { type: 'dock', id: 7 }),
      ge(710, { type: 'kill', id: 7, et: 5, src: 2, x2: 0 }),
    ],
  });
  assert.deepEqual(cs.engineStats(late), { spawned: 1, stopped: 0, reached: 1 }, 'killed after docking: not stopped');
});

test('S9 passes when leak rates are within +-30% and 70% of rams are stopped', () => {
  const set = s9set({
    short: { events: s9events('short', 3) },
    vo2: { events: s9events('vo2', 1) },
    sweetspot: { events: s9events('sweetspot', 9) },
    endurance: { events: s9events('endurance', 20) },
  });
  // rates: short 3/15=.2, vo2 1/12=.083, sweetspot 9/30=.3, endurance 20/45=.44: too spread.
  assert.equal(cs.checkS9(set).status, 'FAIL');
  const flat = s9set({
    short: { events: s9events('short', 3) },
    vo2: { events: s9events('vo2', 2) },
    sweetspot: { events: s9events('sweetspot', 6) },
    endurance: { events: s9events('endurance', 9) },
  });
  // .2, .167, .2, .2
  const r = cs.checkS9(flat);
  assert.equal(r.status, 'PASS', r.details.join('\n'));
});

test('S9 fails a spread over 30%, too few rams stopped and no rams at all', () => {
  const spread = s9set({
    short: { events: s9events('short', 3) },
    vo2: { events: s9events('vo2', 2) },
    sweetspot: { events: s9events('sweetspot', 6) },
    endurance: { events: s9events('endurance', 18) },
  });
  assert.match(cs.checkS9(spread).details.join('\n'), /T3: endurance/);
  const weak = s9set({
    short: { events: s9events('short', 3, { push: 4, killed: 2, leaked: 2 }) },
    vo2: { events: s9events('vo2', 2, { push: 4, killed: 2, leaked: 2 }) },
    sweetspot: { events: s9events('sweetspot', 6, { push: 4, killed: 2, leaked: 2 }) },
    endurance: { events: s9events('endurance', 9, { push: 4, killed: 2, leaked: 2 }) },
  });
  assert.match(cs.checkS9(weak).details.join('\n'), /T4: 24\/48 siege engines stopped/);
  assert.match(cs.checkS9(s9set()).details.join('\n'), /no siege engine was ever pushed/);
  assert.equal(cs.checkS9({}).status, 'SKIP');
  // all zero leaks is within any spread.
  const zero = s9set({
    short: { events: s9events('short', 0) },
    vo2: { events: s9events('vo2', 0) },
    sweetspot: { events: s9events('sweetspot', 0) },
    endurance: { events: s9events('endurance', 0) },
  });
  assert.equal(cs.checkS9(zero).status, 'PASS');
});

// --- S10 -------------------------------------------------------------------------------------------------------

/** A vo2 trace for peer 1 (FTP 200): ERG rows with `spans` ([from, to]) in SIM. The rider is a
 *  surger: `opts.simPower` W (default 260, above the plan) while in SIM, so the governor puts the
 *  return exactly on the plan (min(3 s power, plan)) and the rows carry clamped_by [] and no
 *  switch_ramp (GAME_SDK 8.2). `opts.ret(planned, k)` gives the applied_target_w k seconds after
 *  the return (default: the plan). */
function odTrace(spans, over = {}, opts = {}) {
  const rows = [];
  const simPower = opts.simPower ?? 260;
  for (let t = 0; t < 2220; t++) {
    const sp = spans.find(([a, b]) => t >= a && t < b);
    const ret = spans.find(([, b]) => t >= b && t < b + 60);
    const phase = spansOf('vo2').find((s) => t >= s.start && t < s.end)?.index ?? 13;
    const plan = planOf('vo2').phases[phase];
    const planned = plan.target_pct * 2;
    const w = sp ? 0 : ret && opts.ret ? opts.ret(planned, t - ret[1]) : planned;
    rows.push({
      t, game_t: t, phase, kind: plan.kind, mode: sp ? 'SIM' : 'ERG',
      applied_pct: w / 2, applied_target_w: w, power_w: sp ? simPower : planned,
      clamped_by: [], haptic: 0, ...(over[t] ?? {}),
    });
  }
  return rows;
}

function s10report(o = {}) {
  // vo2 waves start at 420, 720, 1020, 1320, 1620, 1920 (120 s each).
  const starts = o.starts ?? [430, 730, 1030, 1330, 1630];
  const spans = starts.map((t) => [t, t + 30]);
  const directives = starts.map((t, i) => odDirective(i + 1, 1, t, spansOf('vo2').find((s) => t >= s.start && t < s.end).index));
  return report({
    content: 'vo2',
    directives: o.directives ?? directives,
    events: starts.map((t) => ge(t, { type: 'overdrive', slot: 0, st: 1, scored: 0, why: '' })),
    trace: { 1: odTrace(o.spans ?? spans, o.over ?? {}, o.opts ?? {}), ...(o.trace ?? {}) },
  });
}

test('modeSpans and switches read the trace', () => {
  const rows = odTrace([[100, 130], [300, 331]]);
  const sims = cs.modeSpans(rows, 'SIM');
  assert.deepEqual(sims.map((s) => [s.from, s.to]), [[100, 130], [300, 331]]);
  assert.deepEqual(cs.switches(rows).map((s) => [s.t, s.to]), [[100, 'SIM'], [130, 'ERG'], [300, 'SIM'], [331, 'ERG']]);
});

test('S10 passes a run with Overdrives that follow every rule', () => {
  const set = { s10_vo2: s10report(), s10_vo2_offsets: s10report() };
  const r = cs.checkS10(set);
  assert.equal(r.status, 'FAIL', 'the endurance report is missing');
  assert.deepEqual(r.details, ['missing report s10_endurance']);
  assert.deepEqual(cs.overdriveProblems('x', set.s10_vo2), []);
});

test('S10 needs at least 3 Overdrives per run', () => {
  const r = s10report({ starts: [450, 750] });
  const d = cs.overdriveProblems('x', r).join('\n');
  assert.match(d, /2 Overdrive directives \(need 3\+\)/);
  assert.match(d, /2 Overdrive start events/);
});

test('S10 fails a directive with the wrong keys, a refusal or a dropped channel', () => {
  const r = s10report();
  r.directives[0].requested.haptic = 0.3;
  r.directives[1].applied.refused = true;
  r.directives[2].applied.dropped = [{ channel: 'haptic', reason: 'x' }];
  const d = cs.overdriveProblems('x', r).join('\n');
  assert.match(d, /keys duration_s,haptic,mode,reason,source/);
  assert.match(d, /refused by the governor/);
  assert.match(d, /dropped channels/);
});

test('S10 fails an Overdrive outside a WORK phase or with under 30 s left', () => {
  const inBreak = s10report({ starts: [430, 590, 730, 1030, 1330] });
  // 590 s is the first break (540-720): rewrite the directive's phase index to that break.
  inBreak.directives[1].applied.phase_index = 3;
  inBreak.directives[1].applied.game_t = 590;
  assert.match(cs.overdriveProblems('x', inBreak).join('\n'), /in a RECOVERY phase/);
  const late = s10report();
  late.directives[0].applied.game_t = 525;
  assert.match(cs.overdriveProblems('x', late).join('\n'), /with 15 s of .* left \(need 30\)/);
});

test('S10 fails a SIM span that is not 30 s and a bot', () => {
  const long = s10report({ spans: [[450, 485], [560, 590], [750, 780], [1050, 1080], [1350, 1380]] });
  assert.match(cs.overdriveProblems('x', long).join('\n'), /SIM span from 450 s lasted 35 s/);
  const short = s10report({ spans: [[430, 455], [730, 760], [1030, 1060], [1330, 1360], [1630, 1660]] });
  assert.match(cs.overdriveProblems('x', short).join('\n'), /lasted 25 s/);
  const edge = s10report({ spans: [[430, 461], [730, 759], [1030, 1060], [1330, 1360], [1630, 1660]] });
  assert.deepEqual(cs.overdriveProblems('x', edge), [], '30 +- 2 s is fine');
  const bot = s10report();
  bot.directives[0].peer = -1;
  assert.match(cs.overdriveProblems('x', bot).join('\n'), /a bot \(peer -1\) sent an Overdrive/);
  const missing = s10report({ spans: [[430, 460], [1030, 1060], [1330, 1360], [1630, 1660]] });
  assert.match(cs.overdriveProblems('x', missing).join('\n'), /5 Overdrive directives but 4 SIM spans/);
});

test('S10 accepts a surger put straight on the plan with clamped_by [] (GAME_SDK 21, 8.2)', () => {
  // 3 s power 260 W > the 224 W plan: min(3 s power, plan) is the plan, "exactly at a cap is neither
  // clamped nor counted", so no switch_ramp on the rows. That is the platform working.
  const r = s10report();
  assert.deepEqual(r.trace[1][460].clamped_by, []);
  assert.equal(r.trace[1][460].applied_target_w, 224);
  assert.deepEqual(cs.overdriveProblems('x', r), []);
});

test('S10 accepts a slower rider entered at the 3 s power, then on the plan', () => {
  // 3 s power 150 W: ERG at 150 W for one write slot, then the 224 W plan.
  const r = s10report({ opts: { simPower: 150, ret: (planned, k) => (k === 0 ? 150 : planned) } });
  assert.deepEqual(cs.overdriveProblems('x', r), []);
  // The first row may already be on the plan (a row is up to 1 s after the write).
  const direct = s10report({ opts: { simPower: 150 } });
  assert.deepEqual(cs.overdriveProblems('x', direct), []);
});

test('S10 fails a return to ERG that spikes above the plan', () => {
  // The first row, and a later row of the phase, above the 224 W plan (+ 1 W).
  const spike = s10report({ opts: { ret: (planned, k) => (k === 0 ? planned + 20 : planned) } });
  const d = cs.overdriveProblems('x', spike).join('\n');
  assert.match(d, /returned to ERG at 460 s: 244 W at 460 s is above the planned 224 W/);
  const later = s10report({ over: { 475: { applied_target_w: 250 } } });
  assert.match(cs.overdriveProblems('x', later).join('\n'), /250 W at 475 s is above the planned 224 W/);
  // +1 W is the tolerance.
  const edge = s10report({ opts: { ret: (planned, k) => (k < 5 ? planned + 1 : planned) } });
  assert.deepEqual(cs.overdriveProblems('x', edge), []);
  const over = s10report({ opts: { ret: (planned, k) => (k < 5 ? planned + 2 : planned) } });
  assert.match(cs.overdriveProblems('x', over).join('\n'), /is above the planned 224 W/);
  // The limit is the plan of the row's own phase: an Overdrive that ends with its wave (510-540 s)
  // returns into the break (50 % = 100 W), so 150 W there is above the plan.
  const brk = s10report({ starts: [510, 730, 1030, 1330, 1630], over: { 545: { applied_target_w: 150 } } });
  assert.match(cs.overdriveProblems('x', brk).join('\n'), /150 W at 545 s is above the planned 100 W/);
});

test('S10 accepts the floor as the lowest entry', () => {
  // A 20 W 3 s power returns at the 50 W floor, then the plan.
  const floor = s10report({ opts: { simPower: 20, ret: (planned, k) => (k === 0 ? 50 : planned) } });
  assert.deepEqual(cs.overdriveProblems('x', floor), []);
});

test('S10 wants the plan reached within 2 s', () => {
  const slow = s10report({ opts: { simPower: 150, ret: (planned, k) => Math.min(150 + 10 * k, planned) } });
  const d = cs.overdriveProblems('x', slow).join('\n');
  assert.match(d, /never got back to the planned ERG target \(224 W\) within 2 s/);
  const ok = s10report({ opts: { simPower: 150, ret: (planned, k) => (k < 2 ? 150 : planned) } });
  assert.deepEqual(cs.overdriveProblems('x', ok), []);
  const late = s10report({ opts: { simPower: 150, ret: (planned, k) => (k < 3 ? 150 : planned) } });
  assert.match(cs.overdriveProblems('x', late).join('\n'), /never got back to the planned ERG target/);
  const stuck = s10report();
  for (let t = 460; t < 520; t++) stuck.trace[1][t] = { ...stuck.trace[1][t], applied_target_w: 140, applied_pct: 70 };
  assert.match(cs.overdriveProblems('x', stuck).join('\n'), /never got back to the planned ERG target/);
  // An unverified FTP plans the target as given: 224 W is on the plan.
  const unv = s10report();
  unv.slots[0].ftp_verified = false;
  assert.deepEqual(cs.overdriveProblems('x', unv), []);
});

test('S10 reads the return from the trace: a trace without applied_target_w is a problem, not a pass', () => {
  const r = s10report();
  for (const row of r.trace[1]) delete row.applied_target_w;
  assert.match(cs.overdriveProblems('x', r).join('\n'), /no applied_target_w/);
  const mode = s10report();
  mode.trace[1][460] = { ...mode.trace[1][460], mode: 'OFF' };
  assert.match(cs.overdriveProblems('x', mode).join('\n'), /left SIM at 460 s into OFF, not ERG/);
});

test('S10 wants 30 s between the return to ERG and the next switch to SIM', () => {
  const close = s10report({ starts: [430, 490, 730, 1030, 1330] });
  // SIM 430-460 and 490-520: the return at 460 and the next start at 490 are exactly 30 s apart: fine.
  assert.deepEqual(cs.overdriveProblems('x', close).filter((p) => /apart/.test(p)), []);
  const tight = s10report({ starts: [450, 500, 750, 1050, 1350] });
  assert.match(cs.overdriveProblems('x', tight).join('\n'), /switched ERG -> SIM only 20 s apart at 480 s/);
});

test('S10 across the three runs', () => {
  const set = { s10_vo2: s10report(), s10_endurance: s10report(), s10_vo2_offsets: s10report() };
  set.s10_endurance.content_id = 'endurance';
  set.s10_endurance.args.content = 'endurance';
  const r = cs.checkS10(set);
  assert.equal(r.status, 'PASS', r.details.join('\n'));
  assert.equal(cs.checkS10({}).status, 'SKIP');
});

// --- FIT laps and the driver ------------------------------------------------------------------------------------

test('checkFit compares the lap count in fit_check --json with the content', () => {
  const rs = { s5_drill: report({ content: 'drill', players: 1 }) };
  const good = () => ({ status: 0, stdout: JSON.stringify({ ok: true, files: [{ laps: [{}, {}, {}] }] }) });
  assert.equal(cs.checkFit(rs, good).status, 'PASS');
  const bad = () => ({ status: 0, stdout: JSON.stringify({ ok: true, files: [{ laps: [{}, {}] }] }) });
  assert.match(cs.checkFit(rs, bad).details.join('\n'), /2 laps .* wanted 3/);
  assert.match(cs.checkFit(rs, () => ({ status: 1, stdout: '' })).details.join('\n'), /fit_check exit 1/);
  assert.match(cs.checkFit(rs, () => ({ status: 0, stdout: 'x' })).details.join('\n'), /no JSON/);
});

test('format prints one line per scenario and indents the details', () => {
  const out = cs.format([
    { id: 'S1', status: 'PASS', summary: 'ok', details: [] },
    { id: 'S3', status: 'FAIL', summary: 'bad', details: ['one', 'two'] },
    { id: 'S4', status: 'SKIP', summary: 'none', details: [] },
  ]);
  assert.deepEqual(out.split('\n'), ['PASS S1  ok', 'FAIL S3  bad', '    - one', '    - two', 'SKIP S4  none']);
});

test('the CLI exits 0 on pass, 1 on a failed scenario, 2 on usage errors, and --only selects', () => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'cs-cli-'));
  for (const n of [1, 2, 3]) fs.writeFileSync(path.join(d, `s9_short_seed${n}.json`), JSON.stringify(report({ seed: n, score: 80 })));
  const script = path.join(here, 'check_sims.mjs');
  const run = (...a) => spawnSync(process.execPath, [script, ...a], { encoding: 'utf8' });
  let r = run(d, '--only=S1');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /^PASS S1 /m);
  r = run(d, '--only=S1,S3');
  assert.match(r.stdout, /SKIP S3/);
  fs.writeFileSync(path.join(d, 's9_short_seed1.json'), JSON.stringify(report({ seed: 1, score: 10 })));
  r = run(d, '--only=S1');
  assert.equal(r.status, 1);
  assert.match(r.stdout, /^FAIL S1 /m);
  assert.equal(run().status, 2);
  assert.equal(run(path.join(d, 'nope')).status, 2);
  const empty = fs.mkdtempSync(path.join(os.tmpdir(), 'cs-empty-'));
  assert.equal(run(empty).status, 2);
});
