'use strict';
// The runners installed on a computer, read where they live: services, units and the runner's own .runner file.
const test = require('node:test');
const assert = require('node:assert');
const path = require('path');
const { installed, namesIn, namesInFiles } = require('../local-runners');

const REPO = 'maya/rooftop-garden';
const file = (agentName, gitHubUrl) => `﻿{\n  "agentId": 4,\n  "agentName": "${agentName}",\n  "gitHubUrl": "${gitHubUrl}"\n}`;
const denied = () => { const e = new Error('no'); e.code = 'ENOENT'; throw e; };

test('service names give this repository\'s runners and its owner\'s, never another project\'s', () => {
  const lines = [
    'HKEY_LOCAL_MACHINE\\SYSTEM\\CurrentControlSet\\Services\\actions.runner.maya-rooftop-garden.garden',
    'actions.runner.Maya-Rooftop-Garden.garden-2.service',
    'actions.runner.maya.shared.service',
    'actions.runner.maya-other.other-1',
    'End of search: 4 match(es) found.',
  ];
  assert.deepStrictEqual(namesIn(lines, REPO), ['garden', 'garden-2', 'shared']);
});

test('.runner files give the name where the address is this repository', () => {
  const text = file('garden-3', 'https://github.com/maya/rooftop-garden') + file('other-1', 'https://github.com/maya/other') + file('shared', 'https://github.com/maya/');
  assert.deepStrictEqual(namesInFiles(text, REPO), ['garden-3', 'shared']);
});

test('on Windows, services and a running Linux are read together, and no distribution is started', () => {
  const asked = [];
  const run = (cmd, args) => {
    asked.push([cmd, ...args].join(' '));
    if (cmd === 'reg') return { status: 0, out: 'x\\actions.runner.maya-rooftop-garden.garden\r\n' };
    if (args[0] === '-l') return { status: 0, out: 'U\u0000b\u0000\r\n'.replace(/\u0000/g, '') + 'docker-desktop\r\n' };
    if (args.includes('ls')) return { status: 0, out: '' };
    return { status: 1, out: file('garden-7', 'https://github.com/maya/rooftop-garden') };
  };
  assert.deepStrictEqual(installed(REPO, { platform: 'win32', run, readdir: denied, home: '/home/maya' }), ['garden', 'garden-7']);
  assert.ok(asked.includes('wsl.exe -l --running -q'));
  assert.ok(!asked.some((a) => a.includes('docker-desktop')));
});

test('a computer that cannot be read is not the same as one with no runner', () => {
  const run = () => ({ status: null, out: '' });
  assert.strictEqual(installed(REPO, { platform: 'win32', run, readdir: denied, home: '/h' }), undefined);
  assert.deepStrictEqual(installed(REPO, { platform: 'linux', readdir: denied, home: '/h' }), []);
});

test('a runner folder in the home folder is read by its own file', () => {
  const home = path.join('h');
  const readdir = (dir) => {
    if (dir === home) return ['actions-runner-rooftop-garden', 'notes'];
    if (dir === path.join(home, 'actions-runner-rooftop-garden')) return ['garden-4'];
    if (dir === '/etc/systemd/system') return [];
    return denied();
  };
  const read = (p) => (p === path.join(home, 'actions-runner-rooftop-garden', 'garden-4', '.runner') ? file('garden-4', 'https://github.com/maya/rooftop-garden') : denied());
  assert.deepStrictEqual(installed(REPO, { platform: 'linux', readdir, read, home }), ['garden-4']);
});
