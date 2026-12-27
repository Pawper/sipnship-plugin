'use strict';
// Local helpers at once (specs/045-local-models): a second job on this computer's model waits for the loaded models' room.
require('./own-temp');

const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { localBusy, localHelpers, cardWorkedByAnother } = require('../workflow-rules.js');
const { localWorking } = require('../../scripts/drive/hermes-turn.js');

const trial = (takesGb, over = {}) => ({ takesGb, onCardGb: takesGb, helperSystemGb: 2, jobs: [], ...over });
const loaded = (name, gb, over) => ({ name, takesGb: gb, onCardGb: gb, trial: trial(gb, over) });
const report = (models, usedGb) => ({ card: { name: 'Card', totalGb: 12, usedGb, busyPercent: 90 }, cores: 16, freeSystemGb: 30, models });

test('a loaded model that fits answers one helper, so a second local job waits', () => {
  const r = report([loaded('small', 9.4)], 9.5);
  assert.strictEqual(localHelpers(r, 0), 1);
  const busy = (working) => localBusy({ cores: r.cores, checksBuilding: 0, freeSystemGb: r.freeSystemGb, helpersAtOnce: localHelpers(r, 0), helpersWorking: working });
  assert.strictEqual(busy(0), '');
  assert.strictEqual(busy(1), 'Waiting for room: a local helper is already working.');
});

test('helpers at once is the smallest of the models, the build room and system memory', () => {
  const three = report([loaded('small', 4, { helpersMeasured: 3 })], 4);
  assert.strictEqual(localHelpers(three, 0), 3);
  assert.strictEqual(localHelpers(three, 7), 1);
  assert.strictEqual(localHelpers(three, 9), 0);
  assert.strictEqual(localHelpers({ ...three, freeSystemGb: 8 }, 0), 2);
});

test('a model that would spill or was not tried answers no helper; an unread card gives no number', () => {
  assert.strictEqual(localHelpers(report([loaded('spills', 9, { onCardGb: 6 })], 9), 0), 0);
  assert.strictEqual(localHelpers(report([{ name: 'untried', takesGb: 5, onCardGb: 5 }], 5), 0), 0);
  assert.strictEqual(localHelpers(report([loaded('big', 9.4)], 12), 0), 0);
  assert.strictEqual(localHelpers({ cores: 16, freeSystemGb: 30, models: [] }, 0), undefined);
});

test('the card working on a loaded local model is not taken for another program', () => {
  assert.strictEqual(cardWorkedByAnother(report([loaded('small', 9.4)], 9.5)), false);
  assert.strictEqual(cardWorkedByAnother(report([{ name: 'idle' }], 3)), true);
});

test('running local jobs are counted; ended, hosted, out of time and gone ones are not', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-working-'));
  const at = Date.parse('2026-12-08T20:00:00Z');
  const me = { start: 's', program: 'hermes' };
  const job = (name, over) => fs.writeFileSync(path.join(dir, `${name}.json`), JSON.stringify({ pid: 5, local: true, started: new Date(at - 60000).toISOString(), budget: 900, identity: me, ...over }));
  job('running', {});
  job('ended', { ended: true });
  job('hosted', { local: false });
  job('old', { started: new Date(at - 3600000).toISOString() });
  job('gone', { pid: 6 });
  job('reused', { pid: 7 });
  const who = (pid) => (pid === 6 ? { gone: true } : pid === 7 ? { start: 'other', program: 'editor' } : me);
  assert.strictEqual(localWorking(dir, at, who), 1);
  assert.strictEqual(localWorking(path.join(dir, 'none'), at, who), 0);
});
