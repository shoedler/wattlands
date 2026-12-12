#!/usr/bin/env node
// tests/games/siege/sim/check_sims.mjs: asserts brief section 4's simulation matrix (S1-S7, S9,
// S10; S8 is the rules-level GUT sim) over the reports tools/run_game_sim wrote.
//
//   node tests/games/siege/sim/check_sims.mjs build/siege/sims [--only=S3,S9] [--seeds=1,2,3] [--fit]
//
// One PASS / FAIL / SKIP line per scenario (details of a failure indented below it), exit 1 when
// any scenario failed, 2 on usage or I/O errors. A scenario whose reports are all missing is
// SKIP (a subset run); one that has some but not all is FAIL. Zero dependencies, so
// `node --test` in tests/games/siege runs its unit tests (check_sims.test.mjs) anywhere.
//
// Report names (written by run_sims.sh; the scenario is read from the name, the content,
// player counts and seed are cross-checked against the report's own `args`):
//   s9_<content>_seed<n>        4 compliant Autopilot riders, content short|vo2|sweetspot|endurance
//   s2_short_<1h|2h|1h3b>_seed<n>   1 human, 2 humans, 1 human + 3 bots
//   s3_<content>_weak           a team that barely pedals: slot 0 at ERG compliance 0.3, slots
//                               1-3 at 0 W (AFK) (HOST)
//   s4_short_c<90|80>_seed<n>   4 riders at compliance 0.9 / 0.8 (100% is s9_short_seed<n>)
//   s5_drill, s10_vo2_offsets   offset 0 on the drill, and vo2 at offsets +5, -10, 0, +5
//   s6_sweetspot_cadence_drop   cadence collapse to 40 rpm at 20 min
//   s7_vo2_seed1                vo2 seed 1 again, compared with s9_vo2_seed1
//   s10_vo2, s10_endurance      4 surgers
//
// Definitions (the numbers are brief 2.4 and 4):
//   Breach        a game event of type "breach" (host event log).
//   score         report.results.score.
//   T1            mean score of seeds 1-3 is in 64..89 (S1 = s9 short; S2 per variant).
//   T3            leak rate = distinct enemy ids in `leak` events that fall inside a wave phase
//                 (role "wave", the warm-up excluded) / total wave minutes of that content
//                 (sum of the wave phases' duration_s / 60) on the one road. A ram that batters
//                 emits one leak per HP; it counts once. Per content: the mean over its seeds. T3
//                 holds when every content's rate is within +-30% of the mean of the four
//                 contents' rates (all rates 0 holds).
//   T4            siege engines (rams, et 4, and siege towers, et 5) stopped = `kill` events of
//                 an engine whose id never appears in a `reach` event (a ram at the gate), a
//                 `dock` event (a tower that docks counts as reaching it) or an engine's `leak`;
//                 engines spawned = `push` events; pooled over all S9 runs, stopped / spawned >= 0.7.
//                 This is the rules' own state.engines_stopped.
//   Overdrive     the directive {mode SIM, duration_s 30, reason overdrive, source siege}.
//   Return (S10)  GAME_SDK 21: SIM -> ERG sets grade 0, then ERG at min(3 s power, the planned
//                 target), never below the 50 W floor, then the planned target in the next write
//                 slot, never above it. A rider whose 3 s power is above the plan (a surger at 130 %
//                 FTP) is therefore put straight on the plan, "exactly at a cap is neither clamped nor
//                 counted" (GAME_SDK 8.2): the trace rows carry clamped_by [] and no switch_ramp,
//                 which is correct. S10 checks the applied_target_w of the rows instead
//                 (returnProblems): never above the plan, and the plan reached within 2 s.

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { pick, result } from '../../../../tools/lib/sim_report.mjs';

export const CONTENTS = ['short', 'vo2', 'sweetspot', 'endurance'];
/** The seeds of the matrix (run_sims.sh SIEGE_SEEDS; `--seeds=1,2,3`). */
export const DEFAULT_SEEDS = [1, 2, 3];
/** FIT laps: lap-true phases + the cool-down (GAME_SDK 13, ADR G0.2). */
export const EXPECTED_LAPS = { short: 8, vo2: 14, sweetspot: 6, endurance: 4, drill: 3 };
export const T1_RANGE = [64, 89];
export const T3_SPREAD = 0.3;
export const T4_MIN = 0.7;
export const ENEMY_RAM = 4;
export const ENEMY_TOWER = 5;
export const OD_DIRECTIVE = { mode: 'SIM', duration_s: 30, reason: 'overdrive', source: 'siege' };
export const OD_SPAN_S = 30;
export const OD_SPAN_TOL_S = 2;
export const MIN_OVERDRIVES = 3;
export const SWITCH_SPACING_S = 30;
/** The return to ERG: slack on "at or below the plan" and on "back at the plan" (one whole watt). */
export const RETURN_TOL_W = 1;
/** The return to ERG: seconds to reach the plan (the entry's write slot, 1 Hz rows). */
export const RETURN_PAD_S = 2;
/** The governor's ERG floor (BRIEF 4.6): 50 W, whatever the FTP. */
export const FLOOR_W = 50;
/** S6: the cadence collapse of s6_sweetspot_cadence_drop (game seconds) and how long it is watched. */
export const S6_DROP_S = 1200;
export const S6_WATCH_S = 60;
export const MAX_SNAPSHOT_BYTES = 8192;
const EPS = 1e-6;

const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const sum = (a) => a.reduce((x, y) => x + y, 0);
const mean = (a) => (a.length ? sum(a) / a.length : 0);
const fmt = (n) => (Number.isFinite(n) ? String(Math.round(n * 100) / 100) : String(n));

// --- reading reports --------------------------------------------------------------------------------

/** {name: report} for every *.json directly in `dir` that looks like a run_game_sim report. */
export function loadReports(dir) {
  const out = {};
  for (const f of fs.readdirSync(dir).sort()) {
    if (!f.endsWith('.json')) continue;
    let r;
    try {
      r = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));
    } catch (err) {
      throw new Error(`cannot read ${path.join(dir, f)}: ${err.message}`);
    }
    if (isObj(r) && r.schema === 1 && r.game_id === 'siege') out[f.slice(0, -5)] = r;
  }
  return out;
}

/** The host's Siege game events (the `event` of each game_event), in order, with the report time. */
export function gameEvents(report) {
  const out = [];
  for (const e of report.events ?? []) {
    if (e && e.type === 'game_event' && isObj(e.event)) out.push({ ...e.event, _t: Number(e.t) });
  }
  return out;
}

export const eventsOf = (report, type) => gameEvents(report).filter((e) => e.type === type);
export const breaches = (report) => eventsOf(report, 'breach').length;
export const scoreOf = (report) => Number(report.results?.score ?? NaN);

/** The slot peers of a report in slot order (as strings, the keys of trace and phases). */
export function peersOf(report) {
  return (report.slots ?? []).map((s) => String(s.peer));
}

/** The first human peer (the host's own rider). */
export function hostPeer(report) {
  const humans = (report.slots ?? []).filter((s) => !s.is_bot);
  return String((humans[0] ?? report.slots?.[0])?.peer ?? '1');
}

/** Wave phases of the host's plan: [{index, number, duration_s, start, end}] (role "wave" only). */
export function wavePhases(report) {
  const peer = hostPeer(report);
  const plan = report.plans?.[peer]?.phases ?? [];
  const spans = report.phases?.[peer] ?? [];
  const out = [];
  let start = 0;
  plan.forEach((ph, i) => {
    const dur = Number(ph.duration_s);
    if (ph.meta?.role === 'wave') {
      const sp = spans.find((s) => s.index === i);
      out.push({
        index: i,
        number: Number(ph.meta.number ?? 0),
        duration_s: dur,
        start: sp ? Number(sp.start) : start,
        end: sp && sp.end >= 0 ? Number(sp.end) : start + dur,
      });
    }
    start += dur;
  });
  return out;
}

const inWave = (waves, t) => waves.some((w) => t >= w.start - EPS && t < w.end + EPS);

/** The distinct enemy ids that leaked inside a wave phase, and the wave minutes. */
export function leakStats(report) {
  const waves = wavePhases(report);
  const ids = new Set();
  for (const e of eventsOf(report, 'leak')) {
    if (inWave(waves, e._t)) ids.add(e.id);
  }
  const minutes = sum(waves.map((w) => w.duration_s)) / 60;
  return { leaks: ids.size, minutes, rate: minutes > 0 ? ids.size / minutes : 0 };
}

const isEngine = (e) => e.et === ENEMY_RAM || e.et === ENEMY_TOWER;

/** {spawned, stopped, reached}: siege engines pushed (`push` events), engines killed before they
 *  reached the gate or docked, and engines that reached it (a ram's `reach`, a tower's `dock`; an
 *  engine's `leak` too, for reports from before the reach event). */
export function engineStats(report) {
  const reached = new Set([
    ...eventsOf(report, 'reach').map((e) => e.id),
    ...eventsOf(report, 'leak').filter(isEngine).map((e) => e.id),
    ...eventsOf(report, 'dock').map((e) => e.id),
  ]);
  const spawned = eventsOf(report, 'push').filter(isEngine).length;
  const killed = new Set(eventsOf(report, 'kill').filter(isEngine).map((e) => e.id));
  let stopped = 0;
  for (const id of killed) if (!reached.has(id)) stopped += 1;
  return { spawned, stopped, reached: reached.size };
}

// --- result helpers -----------------------------------------------------------------------------------

const skip = (id, title, why) => ({ id, status: 'SKIP', summary: `${title}: ${why}`, details: [] });

/** Common sanity of one report against its name: a game id, content, player counts, seed. */
function argsProblems(name, r, want) {
  const probs = [];
  const a = r.args ?? {};
  if (want.content && r.content_id !== want.content) probs.push(`${name}: content ${r.content_id}, wanted ${want.content}`);
  if (want.players !== undefined && Number(a.players) !== want.players) probs.push(`${name}: players ${a.players}, wanted ${want.players}`);
  if (want.bots !== undefined && Number(a.bots ?? 0) !== want.bots) probs.push(`${name}: bots ${a.bots}, wanted ${want.bots}`);
  if (want.seed !== undefined && Number(r.seed) !== want.seed) probs.push(`${name}: seed ${r.seed}, wanted ${want.seed}`);
  if (want.role && r.role !== want.role) probs.push(`${name}: role ${r.role}, wanted ${want.role}`);
  return probs;
}

function completeProblems(name, r) {
  const probs = [];
  if (r.end_reason !== 'complete') probs.push(`${name}: end_reason ${r.end_reason}`);
  if (r.finished_reason !== 'complete') probs.push(`${name}: finished_reason "${r.finished_reason}"`);
  return probs;
}

// --- S1, S2: Breaches and T1 ------------------------------------------------------------------------------

function breachAndT1(id, title, entries, missing, expect) {
  const probs = missing.map((m) => `missing report ${m}`);
  const scores = [];
  for (const [name, r] of entries) {
    probs.push(...argsProblems(name, r, expect(name)));
    probs.push(...completeProblems(name, r));
    const b = breaches(r);
    if (b > 1) probs.push(`${name}: ${b} Breaches (at most 1)`);
    const s = scoreOf(r);
    if (!Number.isFinite(s)) probs.push(`${name}: no score`);
    else scores.push(s);
  }
  const m = mean(scores);
  if (scores.length && (m < T1_RANGE[0] || m > T1_RANGE[1])) probs.push(`T1: mean score ${fmt(m)} outside ${T1_RANGE[0]}-${T1_RANGE[1]}`);
  return result(id, title, probs, `${entries.length} runs, mean score ${fmt(m)}, Breaches ${entries.map(([, r]) => breaches(r)).join('/')}`);
}

export function checkS1(reports, opts = {}) {
  const seeds = opts.seeds ?? DEFAULT_SEEDS;
  const title = 'short, 4 compliant Autopilot riders';
  const { found, missing } = pick(reports, seeds.map((n) => `s9_short_seed${n}`));
  if (found.length === 0) return skip('S1', title, 'no s9_short_seed* reports');
  return breachAndT1('S1', title, found, missing, (name) => ({
    content: 'short',
    players: 4,
    bots: 0,
    seed: Number(name.match(/seed(\d+)/)[1]),
  }));
}

export const S2_VARIANTS = { '1h': [1, 0], '2h': [2, 0], '1h3b': [1, 3] };

export function checkS2(reports, opts = {}) {
  const seeds = opts.seeds ?? DEFAULT_SEEDS;
  const title = 'short with 1 human, 2 humans, 1 human + 3 bots';
  const names = [];
  for (const v of Object.keys(S2_VARIANTS)) for (const n of seeds) names.push(`s2_short_${v}_seed${n}`);
  const { found, missing } = pick(reports, names);
  if (found.length === 0) return skip('S2', title, 'no s2_short_* reports');
  const probs = missing.map((m) => `missing report ${m}`);
  const parts = [];
  for (const [v, [players, bots]] of Object.entries(S2_VARIANTS)) {
    const mine = found.filter(([n]) => n.startsWith(`s2_short_${v}_`));
    if (mine.length === 0) continue;
    const r = breachAndT1(`S2 ${v}`, v, mine, [], (name) => ({
      content: 'short',
      players,
      bots,
      seed: Number(name.match(/seed(\d+)/)[1]),
      role: players >= 2 ? 'HOST' : 'SOLO',
    }));
    probs.push(...r.details.map((d) => `${v}: ${d}`));
    parts.push(`${v} mean ${r.summary.match(/mean score ([\d.]+)/)?.[1]}`);
  }
  return result('S2', title, probs, parts.join(', '));
}

// --- S3: a team that barely pedals is breached in the first full wave -----------------------------------------------

/** The first full wave (role wave, number 1) of the host's plan: {index, start, end} or null. */
export function firstFullWave(report) {
  return wavePhases(report).find((w) => w.number === 1) ?? null;
}

/** S3's riders: the platform pauses a session once every rider stops ("all_stopped"), so one
 *  rider keeps pedaling at a tenth of the effort it would take to hold the gate. */
export const S3_RIDERS = ['erg:compliance=0.3', 'zero', 'zero', 'zero'];

export function checkS3(reports) {
  const title = 'a team that barely pedals (one rider at 30% compliance, three at 0 W), a Breach in the first full wave';
  const names = CONTENTS.map((c) => `s3_${c}_weak`);
  const { found, missing } = pick(reports, names);
  if (found.length === 0) return skip('S3', title, 'no s3_*_weak reports');
  const probs = missing.map((m) => `missing report ${m}`);
  const when = [];
  for (const [name, r] of found) {
    const content = name.slice(3, -5);
    probs.push(...argsProblems(name, r, { content, players: 4, role: 'HOST' }));
    const riders = r.args?.riders;
    if (riders !== undefined && JSON.stringify(riders) !== JSON.stringify(S3_RIDERS)) probs.push(`${name}: riders ${JSON.stringify(riders)}, wanted ${JSON.stringify(S3_RIDERS)}`);
    probs.push(...completeProblems(name, r));
    const w = firstFullWave(r);
    if (!w) {
      probs.push(`${name}: no wave 1 in the plan`);
      continue;
    }
    const inside = eventsOf(r, 'breach').filter((e) => e._t >= w.start - EPS && e._t <= w.end + EPS);
    if (inside.length === 0) probs.push(`${name}: no Breach in wave 1 (${fmt(w.start)}-${fmt(w.end)} s); Breaches at ${eventsOf(r, 'breach').map((e) => fmt(e._t)).join(', ') || 'none'}`);
    else when.push(`${content} at ${fmt(inside[0]._t - w.start)} s`);
  }
  return result('S3', title, probs, when.join(', '));
}

// --- S4: compliance lowers the score -----------------------------------------------------------------------

export function checkS4(reports, opts = {}) {
  const seeds = opts.seeds ?? DEFAULT_SEEDS;
  const title = 'short at 100%, 90%, 80% compliance: the mean score falls strictly';
  const groups = {
    100: seeds.map((n) => `s9_short_seed${n}`),
    90: seeds.map((n) => `s4_short_c90_seed${n}`),
    80: seeds.map((n) => `s4_short_c80_seed${n}`),
  };
  const all = Object.values(groups).flat();
  const { found } = pick(reports, all);
  if (found.length === 0) return skip('S4', title, 'no s4_short_* reports');
  const probs = [];
  const means = {};
  for (const [c, names] of Object.entries(groups)) {
    const { found: f, missing } = pick(reports, names);
    probs.push(...missing.map((m) => `missing report ${m}`));
    for (const [name, r] of f) {
      probs.push(...argsProblems(name, r, { content: 'short', players: 4 }));
      probs.push(...completeProblems(name, r));
    }
    means[c] = mean(f.map(([, r]) => scoreOf(r)).filter(Number.isFinite));
  }
  if (!(means[100] > means[90])) probs.push(`mean score 100% (${fmt(means[100])}) is not above 90% (${fmt(means[90])})`);
  if (!(means[90] > means[80])) probs.push(`mean score 90% (${fmt(means[90])}) is not above 80% (${fmt(means[80])})`);
  return result('S4', title, probs, `100% ${fmt(means[100])}, 90% ${fmt(means[90])}, 80% ${fmt(means[80])}`);
}

// --- S5: directives, the floor, plans, laps, snapshots in every run ------------------------------------------

/** The plan's laps: the phases with lap true (the cool-down is one of them). */
export function planLaps(report, peer = hostPeer(report)) {
  return (report.plans?.[peer]?.phases ?? []).filter((p) => p.lap).length;
}

/** Problems with one directive entry of a Siege run (brief 2.3: only Overdrive's block). */
export function directiveProblems(name, d) {
  const probs = [];
  const at = `${name}: directive ${d?.id}`;
  if (d.kind === 'cadence_band') {
    const r = d.requested ?? {};
    return Number(r.lo_rpm) === 80 && Number(r.hi_rpm) === 100 ? [] : [`${at}: kind cadence_band ${JSON.stringify(r)}, wanted 80-100 rpm`];
  }
  if (d.kind !== 'request') return [`${at}: kind ${d.kind} (Siege only requests)`];
  const req = isObj(d.requested) ? { ...d.requested } : {};
  delete req.id;
  const keys = Object.keys(req).sort();
  const want = Object.keys(OD_DIRECTIVE).sort();
  if (JSON.stringify(keys) !== JSON.stringify(want)) probs.push(`${at}: keys ${keys.join(',')}, wanted ${want.join(',')}`);
  for (const k of want) if (req[k] !== OD_DIRECTIVE[k]) probs.push(`${at}: ${k} ${JSON.stringify(req[k])}, wanted ${JSON.stringify(OD_DIRECTIVE[k])}`);
  if (d.accepted !== true) probs.push(`${at}: not accepted (${d.reason})`);
  const rec = d.applied;
  if (!isObj(rec)) probs.push(`${at}: no applied record`);
  else {
    if (!Array.isArray(rec.clamped_by)) probs.push(`${at}: the applied record has no clamped_by list`);
    if (rec.refused === true) probs.push(`${at}: refused by the governor (${rec.reason})`);
    if (Array.isArray(rec.dropped) && rec.dropped.length) probs.push(`${at}: dropped channels ${JSON.stringify(rec.dropped)}`);
    if (!isObj(rec.applied)) probs.push(`${at}: the applied record carries no applied values`);
  }
  return probs;
}

/** Floor, range and haptics problems of one rider's 1 Hz trace (at most 3 messages). */
export function traceProblems(name, peer, rows, ftp) {
  const probs = [];
  const oneWatt = 100 / Math.max(ftp, 1) + EPS;
  const add = (msg) => {
    if (probs.length < 3) probs.push(`${name}: peer ${peer} ${msg}`);
  };
  for (const row of rows) {
    const gt = Number(row.game_t ?? row.t);
    const pct = Number(row.applied_pct);
    const w = row.applied_target_w === undefined ? NaN : Number(row.applied_target_w);
    if (row.mode === 'ERG' && w < FLOOR_W - EPS) add(`ERG at ${fmt(w)} W at ${fmt(gt)} s (below the ${FLOOR_W} W floor)`);
    if (row.mode === 'ERG' && pct > 117 + oneWatt) add(`ERG at ${fmt(pct)}% FTP at ${fmt(gt)} s (max 117)`);
    if (Number(row.haptic ?? 0) !== 0) add(`haptics at ${fmt(gt)} s (Siege sends none)`);
  }
  return probs;
}

/** The peak planned watts of phase `index` of `phases` at `ftp` (a ramp's higher end), or NaN. */
export function plannedPeakW(phases, index, ftp) {
  const ph = (phases ?? [])[index];
  if (!isObj(ph)) return NaN;
  const pct = Math.max(Number(ph.target_pct), Number(ph.ramp_to_pct ?? ph.target_pct));
  return (pct * ftp) / 100;
}

/** Plan problems of one rider's 1 Hz trace (at most 3 messages): every ERG row at or below its
 *  phase's planned watts, or the 50 W floor where the plan asks for less (Siege never raises the
 *  load: no directive of its own sets an ERG target, and the return from Overdrive comes back under
 *  the plan). `phases`: the rider's plan phases (report.plans[peer].phases); `spans`: the rider's
 *  phase spans (report.phases[peer]). In the first RETURN_PAD_S of a phase a row may still carry
 *  the phase before's target (a client's row can name the new phase a write slot before its target
 *  lands). */
export function planTraceProblems(name, peer, rows, ftp, phases = [], spans = []) {
  const probs = [];
  for (const row of rows) {
    if (row.mode !== 'ERG' || probs.length >= 3) continue;
    const gt = Number(row.game_t ?? row.t);
    const w = row.applied_target_w === undefined ? NaN : Number(row.applied_target_w);
    const idx = Number(row.phase);
    let plan = plannedPeakW(phases, idx, ftp);
    const span = (spans ?? []).find((sp) => sp.index === idx);
    if (span && gt - Number(span.start) < RETURN_PAD_S - EPS && idx > 0) plan = Math.max(plan, plannedPeakW(phases, idx - 1, ftp));
    const cap = Math.max(plan, FLOOR_W) + RETURN_TOL_W;
    if (Number.isFinite(plan) && w > cap + EPS) probs.push(`${name}: peer ${peer} ERG at ${fmt(w)} W at ${fmt(gt)} s (above the plan's ${fmt(plan)} W)`);
  }
  return probs;
}

/** A shift's wave target at offset 0 (shifts.json), for waveTargetProblems. */
export const BASE_WAVE_PCT = { vo2: 112, short: 95, sweetspot: 90, endurance: 70 };

/** Every WORK wave of every plan is exactly the shift's target plus the rider's offset (0 for bots
 *  and without `--player-options`), never below 50%. The plan builder caps nothing from above. */
export function waveTargetProblems(name, report) {
  const probs = [];
  const base = BASE_WAVE_PCT[report.content_id];
  if (base === undefined) return probs;
  const opts = Array.isArray(report.args?.player_options) ? report.args.player_options : [];
  for (const [peer, plan] of Object.entries(report.plans ?? {})) {
    const i = (report.slots ?? []).findIndex((s) => String(s.peer) === peer);
    const slot = (report.slots ?? [])[i];
    const off = slot && !slot.is_bot ? Number(opts[i]?.wave_offset ?? 0) : 0;
    const want = Math.max(base + off, 50);
    for (const ph of plan.phases ?? []) {
      if (ph.kind === 'WORK' && Math.abs(ph.target_pct - want) > EPS) probs.push(`${name}: peer ${peer} ${ph.label} at ${ph.target_pct}%, wanted ${want}%`);
    }
  }
  return probs;
}

/** Wave targets of every plan obey the offset clamps (<= 105 above 240 s, <= 117 otherwise, >= 50). */
export function planProblems(name, report) {
  const probs = [];
  for (const [peer, plan] of Object.entries(report.plans ?? {})) {
    for (const ph of plan.phases ?? []) {
      if (ph.kind !== 'WORK') continue;
      const cap = Number(ph.duration_s) > 240 ? 105 : 117;
      if (ph.target_pct > cap + EPS || ph.target_pct < 50 - EPS) probs.push(`${name}: peer ${peer} ${ph.label} at ${ph.target_pct}% (50..${cap})`);
    }
  }
  for (const [peer, w] of Object.entries(report.plan_warnings ?? {})) {
    if (Array.isArray(w) && w.length) probs.push(`${name}: peer ${peer} plan warnings ${JSON.stringify(w)}`);
  }
  probs.push(...waveTargetProblems(name, report));
  return probs;
}

/** The wave offsets in `--player-options` give exactly these WORK targets (base + offset, clamped). */
export function offsetProblems(name, report) {
  const probs = [];
  const opts = report.args?.player_options;
  if (!Array.isArray(opts) || opts.length === 0) return probs;
  const base = { vo2: 112, short: 95, sweetspot: 90, endurance: 70 }[report.content_id];
  if (base === undefined) return probs;
  (report.slots ?? []).forEach((s, i) => {
    if (s.is_bot) return;
    const off = Number(opts[i]?.wave_offset ?? 0);
    const dur = (report.plans?.[String(s.peer)]?.phases ?? []).find((p) => p.kind === 'WORK')?.duration_s ?? 0;
    const want = Math.min(Math.max(base + off, 50), dur > 240 ? 105 : 117);
    for (const ph of report.plans?.[String(s.peer)]?.phases ?? []) {
      if (ph.kind === 'WORK' && Math.abs(ph.target_pct - want) > 1e-6) probs.push(`${name}: peer ${s.peer} wave target ${ph.target_pct}%, wanted ${want}% (offset ${off})`);
    }
  });
  return probs;
}

export function runProblems(name, r) {
  const probs = [];
  probs.push(...completeProblems(name, r));
  probs.push(...planProblems(name, r));
  probs.push(...offsetProblems(name, r));
  const laps = EXPECTED_LAPS[r.content_id];
  if (laps !== undefined && planLaps(r) !== laps) probs.push(`${name}: plan has ${planLaps(r)} laps, wanted ${laps}`);
  for (const d of r.directives ?? []) probs.push(...directiveProblems(name, d));
  if ((r.directives_unmatched ?? []).length) probs.push(`${name}: ${r.directives_unmatched.length} applied records match no request`);
  for (const [peer, rows] of Object.entries(r.trace ?? {})) {
    const slot = (r.slots ?? []).find((s) => String(s.peer) === peer);
    probs.push(...traceProblems(name, peer, rows, Number(slot?.ftp ?? 200)));
    probs.push(...planTraceProblems(name, peer, rows, Number(slot?.ftp ?? 200), r.plans?.[peer]?.phases, r.phases?.[peer]));
  }
  if ((r.oversize_snapshots ?? 0) > 0) probs.push(`${name}: ${r.oversize_snapshots} snapshots over 16 KB`);
  if (Number(r.max_snapshot_bytes ?? 0) > MAX_SNAPSHOT_BYTES) probs.push(`${name}: largest snapshot ${r.max_snapshot_bytes} B (limit ${MAX_SNAPSHOT_BYTES})`);
  if (!Array.isArray(r.fit_paths) || r.fit_paths.length !== (r.slots ?? []).filter((s) => !s.is_bot).length) probs.push(`${name}: fit_paths ${JSON.stringify(r.fit_paths)} (one per human slot)`);
  return probs;
}

export function checkS5(reports) {
  const title = 'directives clamped and exact, the 50 W floor, plans, laps, snapshots, every run complete';
  const names = Object.keys(reports);
  if (names.length === 0) return skip('S5', title, 'no reports');
  const probs = [];
  for (const n of names) probs.push(...runProblems(n, reports[n]));
  const ctn = [...new Set(names.map((n) => reports[n].content_id))].sort();
  return result('S5', title, probs, `${names.length} runs (${ctn.join(', ')})`);
}

// --- S6: a cadence collapse changes no load ----------------------------------------------------------------

export function checkS6(reports) {
  const title = 'sweetspot with a cadence collapse: no rescue, the load stays on the plan, the plan runs on';
  const name = 's6_sweetspot_cadence_drop';
  const r = reports[name];
  if (!r) return skip('S6', title, `no ${name} report`);
  const probs = argsProblems(name, r, { content: 'sweetspot' });
  probs.push(...completeProblems(name, r));
  const peer = hostPeer(r);
  const rows = r.trace?.[peer] ?? [];
  const plan = r.plans?.[peer]?.phases ?? [];
  if ((r.events ?? []).some((e) => e.type === 'rescue')) probs.push('a rescue event (the governor has no rescue)');
  const rescued = rows.find((row) => row.rescue === true || (row.clamped_by ?? []).includes('rescue'));
  if (rescued) probs.push(`a rescue row at ${fmt(Number(rescued.game_t ?? rescued.t))} s (the governor has no rescue)`);
  const watched = rows.filter((row) => {
    const gt = Number(row.game_t ?? row.t);
    return gt >= S6_DROP_S - EPS && gt < S6_DROP_S + S6_WATCH_S && row.mode === 'ERG' && plan[row.phase]?.target_pct !== undefined;
  });
  for (const row of watched) {
    const want = Number(plan[row.phase].target_pct);
    if (plan[row.phase].ramp_to_pct !== undefined && plan[row.phase].ramp_to_pct !== null && plan[row.phase].ramp_to_pct >= 0) continue;
    if (Number(row.applied_pct) < want - 1 - EPS) {
      probs.push(`the load dropped to ${fmt(Number(row.applied_pct))}% FTP at ${fmt(Number(row.game_t ?? row.t))} s (plan ${fmt(want)}%)`);
      break;
    }
  }
  const spans = r.phases?.[peer] ?? [];
  if (spans.length !== plan.length) probs.push(`${spans.length} phases ran, the plan has ${plan.length}`);
  spans.forEach((s, i) => {
    if (s.index !== i) probs.push(`phase ${i} is missing or out of order (index ${s.index})`);
    if (s.ended_by !== 'duration') probs.push(`phase ${s.index} ${s.label} ended by "${s.ended_by}", not its duration`);
  });
  const odd = (r.directives ?? []).filter((d) => d.kind !== 'cadence_band' && (d.kind !== 'request' || d.requested?.reason !== 'overdrive'));
  if (odd.length) probs.push(`${odd.length} directives other than Overdrive's (a collapse never rewrites the plan)`);
  return result('S6', title, probs, `${watched.length} ERG rows after the collapse on the plan, ${spans.length}/${plan.length} phases ran`);
}

// --- S7: determinism ------------------------------------------------------------------------------------------

export function checkS7(reports) {
  const title = 'vo2 seed 1 twice: identical hash and game events';
  const a = reports.s7_vo2_seed1;
  const b = reports.s9_vo2_seed1;
  if (!a && !b) return skip('S7', title, 'no s7_vo2_seed1 / s9_vo2_seed1 reports');
  if (!a || !b) return result('S7', title, [`missing report ${a ? 's9_vo2_seed1' : 's7_vo2_seed1'}`]);
  const probs = [];
  if (a.deterministic_hash !== b.deterministic_hash) probs.push(`deterministic_hash differs: ${a.deterministic_hash} vs ${b.deterministic_hash}`);
  const ea = JSON.stringify(gameEvents(a));
  const eb = JSON.stringify(gameEvents(b));
  if (ea !== eb) probs.push(`game events differ (${gameEvents(a).length} vs ${gameEvents(b).length} events)`);
  if (gameEvents(a).length === 0) probs.push('no game events to compare');
  return result('S7', title, probs, `${gameEvents(a).length} events, hash ${String(a.deterministic_hash).slice(0, 12)}`);
}

// --- S9: T3, T4 -------------------------------------------------------------------------------------------------

export function checkS9(reports, opts = {}) {
  const seeds = opts.seeds ?? DEFAULT_SEEDS;
  const title = 'T3 leaks per wave-minute across the shifts, T4 siege engines stopped';
  const names = [];
  for (const c of CONTENTS) for (const n of seeds) names.push(`s9_${c}_seed${n}`);
  const { found, missing } = pick(reports, names);
  if (found.length === 0) return skip('S9', title, 'no s9_* reports');
  const probs = missing.map((m) => `missing report ${m}`);
  const rates = {};
  let spawned = 0;
  let stopped = 0;
  for (const [name, r] of found) {
    probs.push(...argsProblems(name, r, { players: 4, bots: 0 }));
    probs.push(...completeProblems(name, r));
    (rates[r.content_id] ??= []).push(leakStats(r).rate);
    const rs = engineStats(r);
    spawned += rs.spawned;
    stopped += rs.stopped;
  }
  const per = {};
  for (const c of CONTENTS) if (rates[c]) per[c] = mean(rates[c]);
  const ref = mean(Object.values(per));
  for (const [c, v] of Object.entries(per)) {
    if (Math.abs(v - ref) > T3_SPREAD * ref + EPS) probs.push(`T3: ${c} leaks ${fmt(v)}/wave-min, the mean of the shifts is ${fmt(ref)} (+-${T3_SPREAD * 100}% allowed)`);
  }
  if (Object.keys(per).length < CONTENTS.length) probs.push(`T3: only ${Object.keys(per).join(', ')} have reports`);
  if (spawned === 0) probs.push('T4: no siege engine was ever pushed (no push events)');
  else if (stopped / spawned < T4_MIN - EPS) probs.push(`T4: ${stopped}/${spawned} siege engines stopped before the gate (${fmt((100 * stopped) / spawned)}%, need ${T4_MIN * 100}%)`);
  const t3 = Object.entries(per).map(([c, v]) => `${c} ${fmt(v)}`).join(', ');
  return result('S9', title, probs, `leaks/wave-min ${t3}; siege engines stopped ${stopped}/${spawned}`);
}

// --- S10: Overdrive ----------------------------------------------------------------------------------------------

/** Runs of consecutive rows in `mode`: [{from, to, startIdx, endIdx}] (to = game time of the
 *  first row after the run; null when the trace ends inside it). */
export function modeSpans(rows, mode) {
  const spans = [];
  let cur = null;
  rows.forEach((row, i) => {
    const t = Number(row.game_t ?? row.t);
    if (row.mode === mode) {
      if (!cur) cur = { from: t, to: null, startIdx: i, endIdx: i };
      cur.endIdx = i;
    } else if (cur) {
      cur.to = t;
      cur.afterIdx = i;
      spans.push(cur);
      cur = null;
    }
  });
  if (cur) spans.push(cur);
  return spans;
}

/** Mode-change times of a trace: [{t, to}] for each row whose mode differs from the previous. */
export function switches(rows) {
  const out = [];
  for (let i = 1; i < rows.length; i++) {
    if (rows[i].mode !== rows[i - 1].mode) out.push({ t: Number(rows[i].game_t ?? rows[i].t), to: rows[i].mode });
  }
  return out;
}

export function overdriveDirectives(report) {
  return (report.directives ?? []).filter((d) => d.kind === 'request' && d.requested?.reason === 'overdrive');
}

/** The ERG target in watts the plan asks of a trace row (the plan's target_pct of the row's phase
 *  x the slot's FTP, verified or not; the per-rider wave offset is already in the plan). */
export function plannedW(plan, row, ftp) {
  const pct = plan[row.phase]?.target_pct;
  return pct === undefined ? NaN : (Number(pct) * ftp) / 100;
}

/** Problems with one return from an Overdrive's SIM span `span` (a modeSpans entry that ended) to
 *  ERG (S10). The governor puts the ERG target at min(3 s power, the planned target) (never below
 *  the floor) for one write slot, then on the plan, never above it; a target exactly at the plan is
 *  neither clamped nor counted (GAME_SDK 8.2), so clamped_by is [] for a surger and is not checked.
 *  Asserted on the 1 Hz rows' applied_target_w, with `plan` the rider's phases and `slot` its slot:
 *  1. no row of the phase after the SIM span, while it stays in ERG, is above the plan + 1 W;
 *  2. the plan (+- 1 W) is reached within 2 s of the first ERG row. */
export function returnProblems(name, peer, rows, span, slot, plan) {
  const probs = [];
  const time = (row) => Number(row.game_t ?? row.t);
  const back = rows[span.afterIdx];
  const at = `${name}: peer ${peer} returned to ERG at ${fmt(span.to)} s`;
  if (back.mode !== 'ERG') return [`${name}: peer ${peer} left SIM at ${fmt(span.to)} s into ${back.mode}, not ERG`];
  const ftp = Number(slot?.ftp ?? 200);
  const planned = plannedW(plan, back, ftp);
  const first = Number(back.applied_target_w);
  if (!Number.isFinite(first) || !Number.isFinite(planned)) return [`${at}: the trace row has no applied_target_w or its phase no target_pct`];
  // 1. never above the plan while the phase goes on in ERG.
  for (let i = span.afterIdx; i < rows.length && rows[i].mode === 'ERG' && rows[i].phase === back.phase; i++) {
    const w = Number(rows[i].applied_target_w);
    const limit = plannedW(plan, rows[i], ftp) + RETURN_TOL_W;
    if (w > limit + EPS) {
      probs.push(`${at}: ${fmt(w)} W at ${fmt(time(rows[i]))} s is above the planned ${fmt(limit - RETURN_TOL_W)} W (+ ${RETURN_TOL_W} W)`);
      break;
    }
  }
  // 2. the plan is reached within one write slot and a row.
  const deadline = time(back) + RETURN_PAD_S;
  let reached = false;
  for (let i = span.afterIdx; i < rows.length && time(rows[i]) <= deadline + EPS; i++) {
    if (rows[i].mode === 'ERG' && Math.abs(Number(rows[i].applied_target_w) - plannedW(plan, rows[i], ftp)) <= RETURN_TOL_W + EPS) {
      reached = true;
      break;
    }
  }
  if (!reached) probs.push(`${at}: never got back to the planned ERG target (${fmt(planned)} W) within ${fmt(deadline - time(back))} s`);
  return probs;
}

/** Problems with the Overdrive behaviour of one run (S10). */
export function overdriveProblems(name, r) {
  const probs = [];
  const ods = overdriveDirectives(r);
  const starts = eventsOf(r, 'overdrive').filter((e) => e.st === 1);
  if (ods.length < MIN_OVERDRIVES) probs.push(`${name}: ${ods.length} Overdrive directives (need ${MIN_OVERDRIVES}+)`);
  if (starts.length < MIN_OVERDRIVES) probs.push(`${name}: ${starts.length} Overdrive start events (need ${MIN_OVERDRIVES}+)`);
  const byPeer = {};
  for (const d of ods) {
    const peer = String(d.peer);
    (byPeer[peer] ??= []).push(d);
    probs.push(...directiveProblems(name, d));
    const rec = d.applied;
    if (!isObj(rec)) continue;
    if (Number(d.peer) < 0) probs.push(`${name}: a bot (peer ${d.peer}) sent an Overdrive`);
    const spans = r.phases?.[peer] ?? [];
    const ph = spans.find((s) => s.index === rec.phase_index);
    const t0 = Number(rec.game_t ?? d.t);
    if (!ph) probs.push(`${name}: directive ${d.id} names phase ${rec.phase_index}, which has no span`);
    else {
      if (ph.kind !== 'WORK') probs.push(`${name}: directive ${d.id} in a ${ph.kind} phase (${ph.label})`);
      const left = (ph.end < 0 ? Infinity : Number(ph.end)) - t0;
      if (left < OD_SPAN_S - 0.1) probs.push(`${name}: directive ${d.id} with ${fmt(left)} s of ${ph.label} left (need 30)`);
    }
    const dur = rec.applied?.duration_s;
    if (typeof dur === 'number' && Math.abs(dur - OD_SPAN_S) > 0.1) probs.push(`${name}: directive ${d.id} applied ${dur} s`);
    if (rec.applied?.sim_block !== true) probs.push(`${name}: directive ${d.id} did not open a SIM block (${JSON.stringify(rec.applied)})`);
  }
  for (const [peer, list] of Object.entries(byPeer)) {
    const rows = r.trace?.[peer] ?? [];
    const sims = modeSpans(rows, 'SIM');
    if (sims.length !== list.length) probs.push(`${name}: peer ${peer} has ${list.length} Overdrive directives but ${sims.length} SIM spans on the trace`);
    for (const s of sims) {
      if (s.to === null) {
        probs.push(`${name}: peer ${peer} still in SIM when the trace ends (from ${fmt(s.from)} s)`);
        continue;
      }
      const len = s.to - s.from;
      if (Math.abs(len - OD_SPAN_S) > OD_SPAN_TOL_S + EPS) probs.push(`${name}: peer ${peer} SIM span from ${fmt(s.from)} s lasted ${fmt(len)} s (30 +- ${OD_SPAN_TOL_S})`);
      const slot = (r.slots ?? []).find((x) => String(x.peer) === peer);
      probs.push(...returnProblems(name, peer, rows, s, slot, r.plans?.[peer]?.phases ?? []));
    }
    // Switch spacing: (ERG->SIM, SIM->ERG) is the exempt Overdrive bracket; every other pair >= 30 s.
    const sw = switches(rows);
    for (let i = 0; i + 1 < sw.length; i++) {
      const bracket = sw[i].to === 'SIM';
      if (!bracket && sw[i + 1].t - sw[i].t < SWITCH_SPACING_S - EPS) probs.push(`${name}: peer ${peer} switched ${sw[i].to} -> ${sw[i + 1].to} only ${fmt(sw[i + 1].t - sw[i].t)} s apart at ${fmt(sw[i].t)} s`);
    }
  }
  return probs;
}

export function checkS10(reports) {
  const title = 'surgers: 3+ Overdrives, exact directives, 30 s SIM spans, returns to ERG never above the plan, spacing';
  const names = ['s10_vo2', 's10_endurance', 's10_vo2_offsets'];
  const { found, missing } = pick(reports, names);
  if (found.length === 0) return skip('S10', title, 'no s10_* reports');
  const probs = missing.map((m) => `missing report ${m}`);
  const counts = [];
  for (const [name, r] of found) {
    const content = name === 's10_endurance' ? 'endurance' : 'vo2';
    probs.push(...argsProblems(name, r, { content, players: 4 }));
    probs.push(...completeProblems(name, r));
    probs.push(...overdriveProblems(name, r));
    counts.push(`${name} ${overdriveDirectives(r).length}`);
  }
  return result('S10', title, probs, `Overdrives: ${counts.join(', ')}`);
}

// --- FIT laps from fit_check (optional) ---------------------------------------------------------------------------

/** Runs tools/fit_check on every FIT of every report (`runner(args) -> {status, stdout}`). */
export function checkFit(reports, runner) {
  const title = 'FIT laps per content';
  const probs = [];
  let n = 0;
  for (const [name, r] of Object.entries(reports)) {
    const laps = EXPECTED_LAPS[r.content_id];
    for (const f of r.fit_paths ?? []) {
      n += 1;
      const res = runner([f, `--expect-laps=${laps}`, '--json']);
      if (res.status !== 0) probs.push(`${name}: fit_check exit ${res.status} for ${f}`);
      else {
        try {
          const j = JSON.parse(res.stdout);
          for (const file of j.files ?? []) if ((file.laps ?? []).length !== laps) probs.push(`${name}: ${file.laps?.length} laps in ${f}, wanted ${laps}`);
        } catch {
          probs.push(`${name}: fit_check printed no JSON for ${f}`);
        }
      }
    }
  }
  if (n === 0) return skip('FIT', title, 'no FIT files in the reports');
  return result('FIT', title, probs, `${n} files`);
}

function defaultFitRunner(args) {
  const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..', '..');
  const r = spawnSync(process.execPath, [path.join(root, 'tools', 'fit_check', 'check.mjs'), ...args], { encoding: 'utf8', cwd: root });
  return { status: r.status ?? 1, stdout: r.stdout ?? '' };
}

// --- driver ---------------------------------------------------------------------------------------------------------

export const SCENARIOS = [
  ['S1', checkS1],
  ['S2', checkS2],
  ['S3', checkS3],
  ['S4', checkS4],
  ['S5', checkS5],
  ['S6', checkS6],
  ['S7', checkS7],
  ['S9', checkS9],
  ['S10', checkS10],
];

/** Runs the scenarios (`only`: ids, or null for all); returns the result objects. */
export function checkAll(reports, only = null, opts = {}) {
  const out = [];
  for (const [id, fn] of SCENARIOS) {
    if (only && !only.includes(id)) continue;
    out.push(fn(reports, opts));
  }
  if (opts.fit) out.push(checkFit(reports, opts.fitRunner ?? defaultFitRunner));
  return out;
}

export function format(results) {
  const lines = [];
  for (const r of results) {
    lines.push(`${r.status} ${r.id}  ${r.summary}`);
    for (const d of r.details) lines.push(`    - ${d}`);
  }
  return lines.join('\n');
}

export function main(argv) {
  const args = argv.filter((a) => !a.startsWith('--'));
  const seedArg = argv.find((a) => a.startsWith('--seeds='));
  const seeds = seedArg ? seedArg.slice(8).split(',').map(Number).filter(Number.isInteger) : null;
  const only = argv.find((a) => a.startsWith('--only='))?.slice(7).split(',').map((s) => s.trim().toUpperCase()) ?? null;
  const dir = args[0];
  if (!dir) {
    process.stderr.write('usage: node tests/games/siege/sim/check_sims.mjs <reports dir> [--only=S3,S9] [--fit]\n');
    return 2;
  }
  let reports;
  try {
    reports = loadReports(dir);
  } catch (err) {
    process.stderr.write(`check_sims: ${err.message}\n`);
    return 2;
  }
  if (Object.keys(reports).length === 0) {
    process.stderr.write(`check_sims: no Siege reports in ${dir}\n`);
    return 2;
  }
  const results = checkAll(reports, only, { fit: argv.includes('--fit'), ...(seeds && seeds.length ? { seeds } : {}) });
  process.stdout.write(`${format(results)}\n`);
  const failed = results.filter((r) => r.status === 'FAIL').length;
  const passed = results.filter((r) => r.status === 'PASS').length;
  process.stdout.write(`check_sims: ${passed} passed, ${failed} failed, ${results.length - passed - failed} skipped (${Object.keys(reports).length} reports)\n`);
  return failed === 0 ? 0 : 1;
}

const self = fileURLToPath(import.meta.url);
if (process.argv[1] && path.resolve(process.argv[1]) === path.resolve(self)) {
  process.exitCode = main(process.argv.slice(2));
}
