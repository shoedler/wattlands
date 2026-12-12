// tests/games/fishing/sim/fishing_sim_lib.mjs: shared pieces of Turbo Reel's report checkers
// (check_sims.mjs over tools/run_game_sim reports, ../e2e_check.mjs over tools/e2e reports).
// Zero dependencies, so `node --test` in tests/games/fishing runs anywhere.
//
// Sources: the event schema is src/games/fishing/contracts/fishing_events.gd (FishingEvents),
// species indexes FishingConst.SPECIES, the clamp rule names addons/wattlands/contracts/wl.gd
// (CLAMP_*), the report layout docs/GAME_SDK.md 19.1 and 19.4.

/** FishingConst.SPECIES, in index order (`sp` in events). */
export const SPECIES = ['mackerel', 'sea_bream', 'snapper', 'mahi', 'tuna', 'wahoo', 'swordfish', 'marlin', 'grouper', 'oarfish'];
export const SP = Object.freeze(Object.fromEntries(SPECIES.map((id, i) => [id, i])));
/** FishingConst.GRADE_TROPHY / GRADE_LANDED (`grade` in landed). */
export const GRADE_TROPHY = 1;
export const GRADE_LANDED = 0;
/** At most this many slots (game.json max_players). */
export const MAX_SLOTS = 4;

/** FishingEvents.INT_FIELDS ("name[]" is an array of ints). */
export const INT_FIELDS = Object.freeze({
  cast: ['l', 'sp', 'dx', 'z'],
  bite: ['l', 'sp'],
  hookup: ['l', 'sp', 'n', 'sch'],
  run: ['l', 'k', 'n', 'ms'],
  jump: ['l', 'k', 'n', 'ms', 'leaps'],
  snap: ['l'],
  thrown: ['l'],
  replacement: ['l', 'sp'],
  landing: ['l', 'sp'],
  landed: ['l', 'sp', 'grade', 'kg', 'points', 'hk'],
  double_hookup: ['lanes[]', 'lvl'],
  turn: ['l', 'h'],
  time_up: [],
  trip_over: [],
});
export const EVENT_TYPES = Object.keys(INT_FIELDS);

/**
 * Governor clamp rules a Fishing directive or trace row may show: the 50 W floor and haptic
 * intensity. switch_ramp (the ramped ERG<->SIM entry, BRIEF 4.5), paused, the SIM grade bounds and
 * haptic_pull (a strike's or a run's ERG pull) are allowed and noted. The trainer maximum
 * (ceiling) fails: the plans must never need it. Any other name is not a rule the governor has.
 */
export const ALLOWED_CLAMPS = new Set(['floor', 'haptic_intensity']);
export const NOTED_CLAMPS = new Set(['switch_ramp', 'paused', 'grade_range', 'grade_limit', 'haptic_pull']);
export const FORBIDDEN_CLAMPS = new Set(['ceiling']);

/** Every ERG directive is {mode: ERG, target_pct, duration_s, reason, source: "fishing"}; a run's
 *  or a jump's may add haptic_pull (the run's surge). */
export const ERG_KEYS = ['duration_s', 'mode', 'reason', 'source', 'target_pct'];
export const ERG_REASONS = new Set(['pull', 'run', 'jump']);
const RUN_REASONS = new Set(['run', 'jump']);
const SIM_HAPTIC_KEYS = ['duration_s', 'haptic', 'mode', 'reason', 'source'];
const STRIKE_PULL_KEYS = ['duration_s', 'haptic_pull', 'reason', 'source'];
/**
 * The feel's bounds before the rider's intensity (FishingConst, FishingFight): the strike (a SIM
 * haptic grade in a Free Roam wait, an ERG haptic pull in a workout Troll), a run's haptic pull for
 * the run's length, and the Landing's last lunge.
 */
export const FEEL = Object.freeze({
  strikeGrade: [6, 14],
  strikeSimS: [1, 1.5],
  strikePull: [60, 120],
  strikeErgS: [1.5, 2],
  runPull: [20, 50],
  runMaxS: 30,
  lastRunGrade: [3, 7],
  lastRunS: 5,
});
/** True for a request that carries a haptic pull (an ERG strike, or a run with its surge). */
export const isSurge = (req) => isObj(req) && 'haptic_pull' in req;
/** True for a strike (the bite's hit). */
export const isStrike = (req) => isObj(req) && req.reason === 'strike';
/** Why the governor may drop a haptic pull (Wl.REFUSE_*): the rider's haptics are off, or the
 *  rider is unsafe (AFK, pause, panic). Any other refusal (in SIM, bad fields) fails. */
export const PULL_REFUSALS = new Set(['haptics_off', 'haptic_pull_unsafe']);
export const SELF_CAP_PCT = 110;
/** The driving load: FishingConst.GRADE_MAX_PCT. */
export const GRADE_MAX_PCT = 3;
export const MAX_SNAPSHOT_BYTES = 2048;
export const EPS = 1e-6;

export const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
export const isInt = (v) => typeof v === 'number' && Number.isInteger(v);
export const sum = (a) => a.reduce((x, y) => x + y, 0);
export const fmt = (n) => (Number.isFinite(n) ? String(Math.round(n * 100) / 100) : String(n));

export function median(values) {
  if (values.length === 0) return NaN;
  const s = [...values].sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

/** The Fishing event in a report entry (a game_event wrapper or a raw event), else null. */
export function asFishingEvent(x) {
  if (!isObj(x)) return null;
  if (x.type === 'game_event' && isObj(x.event)) return EVENT_TYPES.includes(x.event.type) ? x.event : null;
  if (EVENT_TYPES.includes(x.type) && !('event' in x)) return x;
  return null;
}

/** The Fishing game events of an event list in order, each with `_t` (the wrapper's time). */
export function fishingEvents(list) {
  const out = [];
  for (const x of Array.isArray(list) ? list : []) {
    const e = asFishingEvent(x);
    if (e) out.push({ ...e, _t: Number(x.t ?? NaN) });
  }
  return out;
}

/** Problems with one Fishing event: a known type, every declared int field present and an int. */
export function eventErrors(e) {
  const type = String(e?.type);
  if (!EVENT_TYPES.includes(type)) return [`unknown event type ${JSON.stringify(e?.type)}`];
  const errs = [];
  for (const f of INT_FIELDS[type]) {
    const key = f.replace('[]', '');
    if (!(key in e)) errs.push(`${type}: missing ${key}`);
    else if (f.endsWith('[]')) {
      if (!Array.isArray(e[key]) || !e[key].every(isInt)) errs.push(`${type}: ${key} is not an array of ints`);
    } else if (!isInt(e[key])) errs.push(`${type}: ${key} is not an int (${JSON.stringify(e[key])})`);
  }
  if (errs.length) return errs;
  if ('l' in e && (e.l < 0 || e.l >= MAX_SLOTS)) errs.push(`${type}: slot ${e.l} outside 0..${MAX_SLOTS - 1}`);
  if ('sp' in e && (e.sp < 0 || e.sp >= SPECIES.length)) errs.push(`${type}: species ${e.sp} outside 0..${SPECIES.length - 1}`);
  if (type === 'landed' && e.grade !== GRADE_TROPHY && e.grade !== GRADE_LANDED) errs.push(`landed: grade ${e.grade}`);
  if (type === 'landed' && ![10, 15, 20, 25].includes(e.hk)) errs.push(`landed: hk ${e.hk} (10, 15, 20 or 25)`);
  if (type === 'turn' && e.h !== 1 && e.h !== -1) errs.push(`turn: heading ${e.h}`);
  if (type === 'double_hookup' && (e.lvl < 2 || e.lvl > 4 || e.lanes.length < e.lvl || e.lanes.length > 4)) errs.push(`double_hookup: lvl ${e.lvl} with lanes ${JSON.stringify(e.lanes)}`);
  return errs;
}

/** Clamp problems of one clamped_by list: `allowed` (default ALLOWED_CLAMPS) plus the noted ones. */
export function clampProblems(list, allowed = ALLOWED_CLAMPS) {
  const out = [];
  for (const c of Array.isArray(list) ? list : []) {
    if (allowed.has(c) || NOTED_CLAMPS.has(c)) continue;
    out.push(FORBIDDEN_CLAMPS.has(c) ? `clamped_by ${c} (forbidden)` : `clamped_by ${c} (not an allowed rule)`);
  }
  return out;
}

const inRange = (x, [lo, hi]) => typeof x === 'number' && x >= lo - EPS && x <= hi + EPS;

function keyProblems(r, want, what) {
  const keys = Object.keys(r).sort();
  return JSON.stringify(keys) === JSON.stringify([...want].sort()) ? [] : [`${what} keys ${keys.join(',')}, wanted ${want.join(',')}`];
}

/** Problems with the requested side of one Fishing request: an ERG pull, run or jump (a run's may
 *  carry its haptic pull), a strike (SIM haptic or ERG pull) or the Landing's last lunge. */
export function requestShapeProblems(req) {
  if (!isObj(req)) return ['no requested directive'];
  const r = { ...req };
  delete r.id;
  const probs = [];
  if (r.source !== 'fishing') probs.push(`source ${JSON.stringify(r.source)}`);
  if (r.reason === 'strike') {
    if ('haptic_pull' in r) {
      probs.push(...keyProblems(r, STRIKE_PULL_KEYS, 'strike'));
      if (!inRange(r.haptic_pull, FEEL.strikePull)) probs.push(`strike haptic_pull ${r.haptic_pull} outside ${FEEL.strikePull.join('..')}`);
      if (!inRange(r.duration_s, FEEL.strikeErgS)) probs.push(`strike duration_s ${r.duration_s} outside ${FEEL.strikeErgS.join('..')}`);
    } else {
      probs.push(...keyProblems(r, SIM_HAPTIC_KEYS, 'strike'));
      if (r.mode !== 'SIM') probs.push(`strike mode ${JSON.stringify(r.mode)}`);
      if (!inRange(r.haptic, FEEL.strikeGrade)) probs.push(`strike haptic ${r.haptic} outside ${FEEL.strikeGrade.join('..')}`);
      if (!inRange(r.duration_s, FEEL.strikeSimS)) probs.push(`strike duration_s ${r.duration_s} outside ${FEEL.strikeSimS.join('..')}`);
    }
    return probs;
  }
  if (r.mode === 'SIM') {
    probs.push(...keyProblems(r, SIM_HAPTIC_KEYS, 'haptic'));
    if (r.reason !== 'last_run') probs.push(`haptic reason ${JSON.stringify(r.reason)} (last_run)`);
    if (!inRange(r.haptic, FEEL.lastRunGrade)) probs.push(`haptic directive haptic ${r.haptic} outside ${FEEL.lastRunGrade.join('..')}`);
    if (r.duration_s !== FEEL.lastRunS) probs.push(`haptic directive duration_s ${r.duration_s}, wanted ${FEEL.lastRunS}`);
    return probs;
  }
  const run = RUN_REASONS.has(r.reason);
  probs.push(...keyProblems(r, run && 'haptic_pull' in r ? [...ERG_KEYS, 'haptic_pull'] : ERG_KEYS, 'ERG'));
  if (r.mode !== 'ERG') probs.push(`mode ${JSON.stringify(r.mode)}`);
  if (!ERG_REASONS.has(r.reason)) probs.push(`reason ${JSON.stringify(r.reason)} (pull, run or jump)`);
  if (typeof r.target_pct !== 'number' || r.target_pct < 50 - EPS || r.target_pct > SELF_CAP_PCT + EPS) probs.push(`target_pct ${r.target_pct} outside 50..${SELF_CAP_PCT}`);
  if (typeof r.duration_s !== 'number' || r.duration_s < 0) probs.push(`duration_s ${r.duration_s}`);
  if (run && r.duration_s > FEEL.runMaxS + EPS) probs.push(`a ${r.reason} of ${r.duration_s} s (<= ${FEEL.runMaxS})`);
  if (run && 'haptic_pull' in r && !inRange(r.haptic_pull, FEEL.runPull)) probs.push(`${r.reason} haptic_pull ${r.haptic_pull} outside ${FEEL.runPull.join('..')}`);
  return probs;
}

/** Problems with the applied record of a request (null when it never arrived). */
export function appliedProblems(rec, allowed = ALLOWED_CLAMPS) {
  if (!isObj(rec)) return ['no applied record'];
  const probs = [];
  if (rec.refused === true) probs.push(`refused by the governor (${rec.reason})`);
  if (!Array.isArray(rec.clamped_by)) probs.push('the applied record has no clamped_by list');
  probs.push(...clampProblems(rec.clamped_by, allowed));
  return probs;
}

/** Problems with a request that carries a haptic pull: the pull applied (haptic_pull_s up to the
 *  strike's or the run's length, haptic_pull_pct at most what was asked, only allowed clamps), or
 *  dropped for one of PULL_REFUSALS. A pull-only request (an ERG strike) may be refused for one of
 *  them; a run's target must still apply. Returns {probs, applied}. */
export function surgeProblems(d) {
  const rec = d?.applied;
  const req = isObj(d?.requested) ? d.requested : {};
  const what = `${req.reason ?? '?'} pull`;
  const pullOnly = !('target_pct' in req);
  if (d?.accepted !== true || rec?.refused === true) {
    const why = (isObj(rec) && rec.reason) || d?.reason || '';
    return { probs: pullOnly && PULL_REFUSALS.has(why) ? [] : [`${what} refused (${why})`], applied: false };
  }
  const probs = appliedProblems(rec);
  const dropped = (isObj(rec) && Array.isArray(rec.dropped) ? rec.dropped : []).find((x) => isObj(x) && x.channel === 'haptic_pull');
  if (dropped) {
    if (!PULL_REFUSALS.has(dropped.reason)) probs.push(`${what} dropped (${dropped.reason})`);
    return { probs, applied: false };
  }
  const a = isObj(rec) && isObj(rec.applied) ? rec.applied : {};
  const s = Number(a.haptic_pull_s ?? NaN);
  const pct = Number(a.haptic_pull_pct ?? NaN);
  const maxS = req.reason === 'strike' ? FEEL.strikeErgS[1] : FEEL.runMaxS;
  // A whole watt of rounding on a low FTP is up to about 1 % FTP.
  const maxPct = Number(req.haptic_pull ?? 0) + 1;
  if (!(s > 0 && s <= maxS + EPS)) probs.push(`${what} haptic_pull_s ${a.haptic_pull_s} (0..${maxS} s)`);
  if (!(pct >= 0 && pct <= maxPct + EPS)) probs.push(`${what} haptic_pull_pct ${a.haptic_pull_pct} (0..${maxPct})`);
  return { probs, applied: true };
}

/** The grade a course_grade entry requested, else NaN. */
export function gradeOf(d) {
  const r = d?.requested;
  if (typeof r === 'number') return r;
  if (isObj(r)) return Number(r.grade_pct ?? r.grade ?? NaN);
  return NaN;
}

/** Expected FIT laps of one rider's run: lap-true phases that started (the cool-down's lap
 *  counted only when the run completed; the platform always adds it). */
export function expectedLaps(report, peer, plan = null) {
  const phases = plan ?? report.plans?.[String(peer)]?.phases ?? [];
  const spans = report.phases?.[String(peer)] ?? [];
  let n = 0;
  for (const s of spans) {
    const ph = phases[s.index];
    if (!ph || !ph.lap) continue;
    if (ph.kind === 'COOLDOWN') continue;
    n += 1;
  }
  if (report.end_reason === 'complete') n += 1;
  return n;
}
