'use strict';
require('./own-temp');
// An approved request to add machines also adds the machines in the Linux this computer already has (spec 047).
// Nothing is installed and no command runs: gh and PowerShell are stand-ins.

const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { perform } = require('../listen-kinds');

test('an approved add also adds the Linux machines where this computer already has what they need', async () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'linux-machines-'));
  fs.mkdirSync(path.join(root, 'scripts', 'ci'), { recursive: true });
  fs.mkdirSync(path.join(root, '.github', 'workflows'), { recursive: true });
  fs.writeFileSync(path.join(root, 'scripts', 'ci', 'add-linux-runner.ps1'), '');
  const drain = path.join(root, '.github', 'workflows', 'queue-drain.yml');
  fs.writeFileSync(drain, "runs-on: ${{ vars.CI_LINUX_LANDING == 'on' }}\n");
  const ran = async (marks, check = 0) => {
    const linux = [];
    const ctx = {
      root,
      fullName: 'maya/rooftop-garden',
      step: async () => {},
      elevated: async () => 0,
      sleep: async () => {},
      now: () => 0,
      exec: (cmd, args) => {
        if (cmd === 'powershell') {
          const rest = args.slice(args.indexOf('-File') + 2);
          linux.push(rest.join(' '));
          return { status: rest[0] === '-Check' ? check : 1, stdout: '' };
        }
        const asked = args.join(' ');
        return { status: 0, stdout: asked.includes('labels[]') ? marks : asked.includes('/actions/runners') ? 'garden-4\tonline\n' : 'true\n' };
      },
    };
    // A Linux step that fails never changes the answer for the machines asked for.
    assert.deepStrictEqual(await perform('add-runner', 'garden-4', ctx), { outcome: 'done', facts: { runner: 'garden-4' } });
    return linux;
  };
  assert.deepStrictEqual(await ran('windows\n'), ['-Check', '']);
  assert.deepStrictEqual(await ran('windows\nlinux-build\n'), ['-Check', '-Landing']);
  assert.deepStrictEqual(await ran('windows\n', 1), ['-Check']);
  assert.deepStrictEqual(await ran('linux-landing\n'), []);
  fs.writeFileSync(drain, 'jobs: {}\n');
  assert.deepStrictEqual(await ran('windows\n'), []);
});
