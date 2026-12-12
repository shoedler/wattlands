// tools/gate check: the Floor-Reset trailer starts the green floor's history anew, on temp git repos.
import { test, describe } from 'node:test';
import assert from 'node:assert/strict';
import { floorResetCommit, parseFloorReset } from '../lib/gate_core.mjs';
import { sh, write, repo, commit, assertCheck, NO_PINS_MANIFEST } from './gate_helpers.mjs';

const FLOOR = 'tests/green_count_floor.txt';
const RESET = (why) => `chore: the floor falls\n\nFloor-Reset: ${why}`;

describe('Floor-Reset trailer, pure', () => {
  test('parseFloorReset reads the reason, or null without the trailer', () => {
    assert.equal(parseFloorReset('chore: x\n\nFloor-Reset: the governor tests went\n'), 'the governor tests went');
    assert.equal(parseFloorReset('chore: x\n\nTest-Removal: tests/a gone\n'), null);
    assert.equal(parseFloorReset('chore: x\n\nFloor-Reset:\n'), null, 'a reason is required');
    assert.equal(parseFloorReset('chore: mentions Floor-Reset: inline\n'), null, 'a trailer starts its line');
  });

  test('floorResetCommit takes the newest commit that lowers the floor and carries the trailer', () => {
    const entries = [
      { sha: 'c', message: 'up', floor: 60, parentFloors: [50] },
      { sha: 'b', message: RESET('x'), floor: 50, parentFloors: [100] },
      { sha: 'a', message: RESET('y'), floor: 100, parentFloors: [200] },
    ];
    assert.equal(floorResetCommit(entries), 'b');
  });

  test('a trailer on a commit that keeps or raises the floor, or adds the file, is no reset', () => {
    assert.equal(floorResetCommit([{ sha: 'a', message: RESET('x'), floor: 100, parentFloors: [100] }]), null);
    assert.equal(floorResetCommit([{ sha: 'a', message: RESET('x'), floor: 120, parentFloors: [100] }]), null);
    assert.equal(floorResetCommit([{ sha: 'a', message: RESET('x'), floor: 10, parentFloors: [null] }]), null);
    assert.equal(floorResetCommit([{ sha: 'a', message: RESET('x'), floor: null, parentFloors: [100] }]), null, 'deleting the file is no reset');
    assert.equal(floorResetCommit([{ sha: 'a', message: 'chore: down', floor: 10, parentFloors: [100] }]), null);
  });

  test('a merge lowers the floor only below its highest parent', () => {
    assert.equal(floorResetCommit([{ sha: 'm', message: RESET('x'), floor: 50, parentFloors: [40, 60] }]), 'm');
    assert.equal(floorResetCommit([{ sha: 'm', message: RESET('x'), floor: 60, parentFloors: [40, 60] }]), null);
  });
});

describe('Floor-Reset trailer, through git', { concurrency: 4 }, () => {
  test('a fall with the trailer passes; a fall without it still fails', async () => {
    const dir = repo({ [FLOOR]: '100\n' }, NO_PINS_MANIFEST);
    sh(dir, 'checkout', '-q', '-b', 'queue');
    write(dir, { [FLOOR]: '50\n' });
    commit(dir, 'chore: down');
    await assertCheck(dir, [], 1, /green_count_floor\.txt fell 100 -> 50/);
    write(dir, { [FLOOR]: '40\n' });
    commit(dir, RESET('the removed rules took their tests along'));
    await assertCheck(dir, [], 0);
    write(dir, { [FLOOR]: '45\n' });
    commit(dir, 'chore: up');
    await assertCheck(dir, [], 0);
    write(dir, { [FLOOR]: '44\n' });
    commit(dir, 'chore: down again');
    await assertCheck(dir, [], 1, /green_count_floor\.txt fell 45 -> 44/);
  });

  test('a trailer on a commit that does not lower the floor starts nothing', async () => {
    const dir = repo({ [FLOOR]: '100\n' }, NO_PINS_MANIFEST);
    sh(dir, 'checkout', '-q', '-b', 'queue');
    write(dir, { [FLOOR]: '120\n' });
    commit(dir, RESET('not a fall'));
    write(dir, { [FLOOR]: '110\n' });
    commit(dir, 'chore: down');
    await assertCheck(dir, [], 1, /fell 120 -> 110/);
  });

  test('the GUT total may fall only through a reset commit that lowers the floor, and not below it', async () => {
    const t = (n) => 'extends GutTest\n' + 'func test_x():\n\tassert_true(true)\n'.repeat(n);
    const dir = repo({ [FLOOR]: '2\n', 'tests/a/test_a.gd': t(4) }, NO_PINS_MANIFEST);
    sh(dir, 'checkout', '-q', '-b', 'queue');
    write(dir, { 'tests/a/test_a.gd': t(2) });
    commit(dir, 'test: two go\n\nTest-Removal: tests/a the rules went\nFloor-Reset: a trailer on a commit that keeps the floor');
    await assertCheck(dir, [], 1, /the total fell 4 -> 2/);
    write(dir, { [FLOOR]: '1\n' });
    commit(dir, RESET('the rules went'));
    await assertCheck(dir, [], 0);
    write(dir, { [FLOOR]: '3\n' });
    commit(dir, 'chore: up');
    await assertCheck(dir, [], 1, /the total fell 4 -> 2/);
  });

  test('only the newest reset counts: a fall after it in two steps fails against its own highest', async () => {
    const dir = repo({ [FLOOR]: '100\n' }, NO_PINS_MANIFEST);
    sh(dir, 'checkout', '-q', '-b', 'queue');
    write(dir, { [FLOOR]: '50\n' });
    commit(dir, RESET('first'));
    write(dir, { [FLOOR]: '80\n' });
    commit(dir, 'chore: up');
    write(dir, { [FLOOR]: '30\n' });
    commit(dir, RESET('second'));
    write(dir, { [FLOOR]: '70\n' });
    commit(dir, 'chore: up');
    write(dir, { [FLOOR]: '60\n' });
    commit(dir, 'chore: down');
    await assertCheck(dir, [], 1, /fell 70 -> 60/);
  });

  test('a branch that never saw the reset still counts its own history', async () => {
    const dir = repo({ [FLOOR]: '100\n' }, NO_PINS_MANIFEST);
    sh(dir, 'branch', 'other');
    sh(dir, 'checkout', '-q', '-b', 'queue');
    write(dir, { [FLOOR]: '50\n' });
    commit(dir, RESET('the reset'));
    sh(dir, 'checkout', '-q', 'other');
    write(dir, { [FLOOR]: '90\n' });
    commit(dir, 'chore: down');
    await assertCheck(dir, [], 1, /fell 100 -> 90/);
  });
});
