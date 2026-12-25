'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const claudeCode = require('../claude-code');
const sessions = require('../sessions');
const permissions = require('../permissions');

const plugin = path.join(__dirname, '..', '..');

test('the sessions read are named by the adapter and found where it says', () => {
  const s = sessions.readSession(JSON.stringify({ type: 'user', timestamp: '2026-12-25T10:00:00Z', message: { content: 'Water the roof beds' } }), 'maya-1');
  assert.strictEqual(s.runtime, claudeCode.NAME);
  assert.strictEqual(sessions.logFolder, claudeCode.logFolder);
  assert.strictEqual(claudeCode.logFolder('C:\\maya\\rooftop.garden'), 'C--maya-rooftop-garden');
  assert.strictEqual(claudeCode.logsDir('home'), path.join('home', '.claude', 'projects'));
});

test('the settings written are the adapter’s file, in the adapter’s shape', () => {
  assert.strictEqual(permissions.mergeSettings, claudeCode.mergeSettings);
  assert.strictEqual(claudeCode.settingsPath('maya'), path.join('maya', ...claudeCode.SETTINGS_FILE.split('/')));
});

test('its rules are the hooks the plugin registers, a refusal before a command among them', () => {
  const hooks = JSON.parse(fs.readFileSync(path.join(plugin, claudeCode.HOOKS_FILE), 'utf8')).hooks;
  assert.ok(hooks.PreToolUse.length > 0);
});
