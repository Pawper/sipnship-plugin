'use strict';
// The build runners installed on this computer for one repository, by name,
// read where they live: Windows services, systemd units, launchd agents, and
// the .runner file GitHub's runner writes in its own folder, in the home folder
// or in a WSL distribution already running (none is started). Only this
// repository's (or its organisation's) runner names leave this file, so the
// dashboard can say which computer each runner is on.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const NAME = /^[A-Za-z0-9._-]{1,64}$/;
const MOST = 30;
const EACH_MS = 1000;

/** The runner names among service, unit or agent names that serve this repository or its owner. */
function namesIn(lines, fullName) {
  const [owner, repo] = String(fullName).split('/');
  if (!owner || !repo) return [];
  const prefixes = [`actions.runner.${owner}-${repo}.`, `actions.runner.${owner}.`].map((p) => p.toLowerCase());
  const out = [];
  for (const raw of lines) {
    const line = String(raw).trim();
    const at = line.toLowerCase().indexOf('actions.runner.');
    if (at < 0) continue;
    const id = line.slice(at).replace(/\.(service|plist)$/i, '');
    const prefix = prefixes.find((p) => id.toLowerCase().startsWith(p));
    const name = prefix ? id.slice(prefix.length) : '';
    if (NAME.test(name)) out.push(name);
  }
  return out;
}

/** The names in the text of one or more .runner files, for those registered to this repository or its owner. */
function namesInFiles(text, fullName) {
  const [owner] = String(fullName).split('/');
  const wanted = [`/${fullName}`, `/${owner}`].map((u) => u.toLowerCase());
  const out = [];
  for (const one of String(text).split('}')) {
    const name = /"agentName"\s*:\s*"([^"]+)"/.exec(one);
    const url = /"gitHubUrl"\s*:\s*"https:\/\/[^/"]+([^"]*?)\/?"/.exec(one);
    if (name && url && wanted.includes(url[1].toLowerCase()) && NAME.test(name[1])) out.push(name[1]);
  }
  return out;
}

/** The .runner files of the runner folders in a home folder (actions-runner*, or one folder a runner inside it). */
function homeFiles(home, readdir, read) {
  const out = [];
  const under = (dir) => { try { return readdir(dir).map(String); } catch { return []; } };
  for (const top of under(home).filter((n) => n.startsWith('actions-runner'))) {
    const dir = path.join(home, top);
    for (const at of [dir, ...under(dir).map((n) => path.join(dir, n))]) {
      try { out.push(String(read(path.join(at, '.runner'), 'utf8'))); } catch { /* not a runner folder */ }
    }
  }
  return out;
}

function exec(cmd, args, encoding = 'utf8') {
  const r = spawnSync(cmd, args, { encoding, timeout: EACH_MS, windowsHide: true });
  return { status: r.error ? null : r.status, out: String(r.stdout || '') };
}

function list(dir, readdir) {
  try { return readdir(dir); } catch (e) { return e && e.code === 'ENOENT' ? [] : undefined; }
}

/**
 * The names, sorted and each once; undefined when this computer could not be
 * read, which is not the same as an empty list (no runner installed here).
 */
function installed(fullName, { platform = process.platform, run = exec, readdir = fs.readdirSync, read = fs.readFileSync, home = os.homedir() } = {}) {
  let lines;
  const files = homeFiles(home, readdir, read);
  if (platform === 'win32') {
    // reg answers 1 when nothing matches.
    const reg = run('reg', ['query', 'HKLM\\SYSTEM\\CurrentControlSet\\Services', '/k', '/f', 'actions.runner.']);
    if (reg.status !== 0 && reg.status !== 1) return undefined;
    lines = reg.out.split(/\r?\n/);
    const running = run('wsl.exe', ['-l', '--running', '-q'], 'utf16le');
    if (running.status === 0) {
      const distros = running.out.replace(/[\u0000\ufeff]/g, '').split(/\r?\n/).map((s) => s.trim()).filter((s) => s && !/^docker-/i.test(s));
      for (const distro of distros.slice(0, 2)) {
        const units = run('wsl.exe', ['-d', distro, '--exec', 'ls', '/etc/systemd/system']);
        if (units.status === 0) lines.push(...units.out.split(/\r?\n/));
        // find answers 1 when a folder is closed to it; what it did read still counts.
        // Everything in a home folder but the runner folders is pruned, so this stays quick.
        files.push(run('wsl.exe', ['-d', distro, '--exec', 'find', '/home', '-mindepth', '2', '-maxdepth', '4', '!', '-path', '/home/*/actions-runner*', '-prune', '-o', '-name', '.runner', '-exec', 'cat', '{}', '+']).out);
      }
    }
  } else {
    lines = list(platform === 'darwin' ? path.join(home, 'Library', 'LaunchAgents') : '/etc/systemd/system', readdir);
    if (!lines) return undefined;
  }
  return [...new Set([...namesIn(lines, fullName), ...namesInFiles(files.join('\n'), fullName)])].sort().slice(0, MOST);
}

module.exports = { installed, namesIn, namesInFiles };
