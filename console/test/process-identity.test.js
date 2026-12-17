'use strict';
// Who a process is, on Linux: its start ticks and the boot they were counted in, never its name or its path. A program may
// rename itself while it runs (Node does, just after it starts), and a name read before never matches one read after.
const { test } = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const { spawn } = require('child_process');
const { read, readLinux, same, endIfOurs, LINUX_FORM } = require('../../scripts/drive/process-identity.js');

const BOOT = '3f2b9c1e-5a77-4c0e-9d52-1a2b3c4d5e6f';
// A /proc/PID/stat line: the name may hold spaces and brackets, and field 22 (the start ticks) comes after the last ")".
const statOf = (name, ticks) => `4242 (${name}) S 1 4242 4242 0 -1 4194560 100 0 0 0 1 1 0 0 20 0 1 0 ${ticks} 12345678 2000 18446744073709551615 1 1 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n`;
const fakeProc = (stat, over = {}) => ({
  readFileSync: (f) => {
    if (f === '/proc/sys/kernel/random/boot_id') { if (over.boot === null) throw Object.assign(new Error('no'), { code: 'ENOENT' }); return (over.boot || BOOT) + '\n'; }
    if (/^\/proc\/\d+\/stat$/.test(f)) { if (over.statError) throw Object.assign(new Error('x'), { code: over.statError }); return stat; }
    throw Object.assign(new Error('no'), { code: 'ENOENT' });
  },
  readlinkSync: () => { if (over.noExe) throw Object.assign(new Error('no'), { code: 'EACCES' }); return over.exe || '/usr/bin/node'; },
});
const linuxRead = (stat, over) => read(4242, undefined, { platform: 'linux', files: fakeProc(stat, over) });

test('on Linux the identity is the start ticks and the boot id, counted after the last ")" of the stat line', () => {
  const plain = linuxRead(statOf('node', 987654));
  assert.deepStrictEqual(plain, { start: `${LINUX_FORM}${BOOT}:987654`, program: '/usr/bin/node' });
  // A name with spaces and brackets must not shift the fields.
  const odd = linuxRead(statOf('a b) (c d', 987654));
  assert.strictEqual(odd.start, plain.start);
  assert.strictEqual(linuxRead(statOf('node', 987655)).start === plain.start, false, 'another start is another process');
  assert.strictEqual(linuxRead(statOf('node', 987654), { boot: 'aaaaaaaa-5a77-4c0e-9d52-1a2b3c4d5e6f' }).start === plain.start, false, 'the same ticks in another boot are not the same process');
});

test('on Linux the path is only shown: a path that cannot be read, or a changed name, leaves the identity as it was', () => {
  const a = linuxRead(statOf('node', 55), { noExe: true });
  assert.strictEqual(a.program, '(unknown)');
  assert.ok(same(a, linuxRead(statOf('MainThread', 55), { exe: '/somewhere/else' })), 'the identity is the start alone');
});

test('on Linux a process nothing runs under is gone, and anything unclear is unreadable, never a guess', () => {
  assert.deepStrictEqual(linuxRead('', { statError: 'ENOENT' }), { gone: true });
  assert.deepStrictEqual(linuxRead('', { statError: 'ESRCH' }), { gone: true });
  assert.deepStrictEqual(linuxRead('', { statError: 'EACCES' }), { unreadable: true });
  assert.deepStrictEqual(linuxRead(statOf('node', 5), { boot: null }), { unreadable: true });
  assert.deepStrictEqual(linuxRead(statOf('node', 5), { boot: 'not a boot id' }), { unreadable: true });
  assert.deepStrictEqual(linuxRead('4242 node S 1 2 3'), { unreadable: true });
  assert.deepStrictEqual(linuxRead('4242 (node) S 1 2'), { unreadable: true });
  assert.deepStrictEqual(read('12; rm', undefined, { platform: 'linux', files: fakeProc('') }), { unreadable: true });
  assert.deepStrictEqual(readLinux(4242, { readFileSync: () => { throw new Error('boom'); } }), { unreadable: true });
});

test('a state file kept by an earlier version, with the old form of identity, never ends anything on Linux', () => {
  const ended = [];
  const now = (pid) => read(pid, undefined, { platform: 'linux', files: fakeProc(statOf('node', 77)) });
  const old = { pid: 4242, identity: { start: 'Thu Dec 17 01:35:59 2026', program: 'node' } };
  assert.strictEqual(endIfOurs(old, (p) => ended.push(p), now), 'not-ours');
  assert.strictEqual(endIfOurs({ pid: 4242, identity: { start: '2026-12-17T01:35:59.0000000Z', program: '/usr/bin/node' } }, (p) => ended.push(p), now), 'not-ours');
  assert.strictEqual(endIfOurs({ pid: 4242 }, (p) => ended.push(p), now), 'unknown');
  assert.deepStrictEqual(ended, []);
  // The same ticks in the new form are ours, whatever the name or the path says now.
  const kept = { pid: 4242, identity: { start: `${LINUX_FORM}${BOOT}:77`, program: 'node' } };
  assert.strictEqual(endIfOurs(kept, (p) => ended.push(p), now), 'ended');
  assert.deepStrictEqual(ended, [4242]);
  // An identity of the new form never matches a reading in the old form (a state file carried to another system).
  assert.strictEqual(same({ start: 'Thu Dec 17 01:35:59 2026', program: 'node' }, kept.identity), false);
});

test('macOS and Windows readings are compared as before: the start and the program', () => {
  assert.strictEqual(same({ start: 'Thu Dec 17 01:35:59 2026', program: 'Node' }, { start: 'Thu Dec 17 01:35:59 2026', program: 'node' }), true);
  assert.strictEqual(same({ start: 'Thu Dec 17 01:35:59 2026', program: 'node' }, { start: 'Thu Dec 17 01:36:00 2026', program: 'node' }), false);
  assert.strictEqual(same({ start: '2026-12-17T09:35:59.0000000Z', program: 'C:\\a\\node.exe' }, { start: '2026-12-17T09:35:59.0000000Z', program: 'C:\\b\\node.exe' }), false);
  const calls = [];
  const run = (cmd, args) => { calls.push([cmd, ...args]); return { status: 0, stdout: args.includes('lstart=') ? 'Thu Dec 17 01:35:59 2026\n' : 'node\n' }; };
  assert.deepStrictEqual(read(4242, run, { platform: 'darwin' }), { start: 'Thu Dec 17 01:35:59 2026', program: 'node' });
  assert.strictEqual(calls.length, 2);
});

const onLinux = { skip: process.platform !== 'linux' ? 'this check reads the real /proc' : false };
const ended = (child) => new Promise((resolve) => { if (child.exitCode !== null || child.signalCode) resolve(); else child.once('exit', resolve); });
const comm = (pid) => { try { return fs.readFileSync(`/proc/${pid}/comm`, 'utf8').trim(); } catch { return ''; } };

test('a program that renames itself after its identity was read is still known as ours, and a different program under that number is not', onLinux, async () => {
  const kid = spawn(process.execPath, ['-e', "process.stdin.once('data', () => { process.title = 'renamed-by-itself'; }); setInterval(() => {}, 1000)"], { stdio: ['pipe', 'ignore', 'ignore'] });
  let other = null;
  try {
    await new Promise((r) => setTimeout(r, 300));
    // Started later: two programs inside one 10 ms clock tick share their ticks, which a number handed on after a crash never does.
    other = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
    await new Promise((r) => setTimeout(r, 100));
    const who = read(kid.pid);
    assert.ok(who.start && who.program && who.start.startsWith(LINUX_FORM), JSON.stringify(who));
    const before = comm(kid.pid);
    kid.stdin.write('rename\n');
    let after = before;
    for (let i = 0; i < 100 && after === before; i++) { await new Promise((r) => setTimeout(r, 50)); after = comm(kid.pid); }
    assert.notStrictEqual(after, before, 'the program changed its own name: ' + before + ' -> ' + after);
    const killed = [];
    assert.strictEqual(endIfOurs({ pid: kid.pid, identity: { start: who.start, program: who.program } }, (p) => killed.push(p)), 'ended');
    assert.deepStrictEqual(killed, [kid.pid]);
    // Another program's number with this program's identity is left alone.
    const wrong = [];
    assert.strictEqual(endIfOurs({ pid: other.pid, identity: { start: who.start, program: who.program } }, (p) => wrong.push(p)), 'not-ours');
    assert.deepStrictEqual(wrong, []);
    process.kill(other.pid, 0);
  } finally { kid.kill(); if (other) other.kill(); await Promise.all([ended(kid), other ? ended(other) : null]); }
});
