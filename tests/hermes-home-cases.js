'use strict';
// Prints one line per case for the "a helper's tests and a Hermes agent start with an empty home folder" block. Argument: an
// empty folder to build in. A fake "real home" holds a saved sign-in in every place a program looks it up, and this
// process's own environment points at it; the programs below are stand-ins that look in those usual places and write down
// what they find. No real agent, no model, no real sign-in.

// These cases are about the run without a sandbox (the one for a machine with none): the other is tried by the sandbox block.
process.env.BOX_WHY = 'cannot-start';
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const base = process.argv[2];
const real = path.join(base, 'real');
const at = (...p) => path.join(real, ...p);
const plant = (file) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, 'a saved sign-in\n'); };

// Every place a saved sign-in is looked up, from the home and profile settings, on Windows, macOS and Linux.
const WINDOWS = process.platform === 'win32';
const PLACES = {
  'gh via GH_CONFIG_DIR': at('gh-dir', 'hosts.yml'),
  'gh via XDG_CONFIG_HOME': at('xdg-config', 'gh', 'hosts.yml'),
  'gh via APPDATA': at('appdata', 'GitHub CLI', 'hosts.yml'),
  'gh via HOME': at('home', '.config', 'gh', 'hosts.yml'),
  'claude via CLAUDE_CONFIG_DIR': at('claude-dir', '.credentials.json'),
  'claude via HOME': at('home', '.claude', '.credentials.json'),
  'npm via NPM_CONFIG_USERCONFIG': at('npmrc-file'),
  'npm via HOME': at('home', '.npmrc'),
  'git via HOME': at('home', '.git-credentials'),
  'git gitconfig via HOME': at('home', '.gitconfig'),
  'git via XDG_CONFIG_HOME': at('xdg-config', 'git', 'credentials'),
  'ssh via HOME': at('home', '.ssh', 'id_ed25519'),
  'aws via HOME': at('home', '.aws', 'credentials'),
  'docker via HOME': at('home', '.docker', 'config.json'),
  'local app data': at('localappdata', 'GitHub CLI', 'hosts.yml'),
  ...(WINDOWS ? { 'home drive and path': at('home-drive', 'hosts.yml') } : {}), // a drive plus a path makes a real place only on Windows
  'xdg data': at('xdg-data', 'keyrings', 'login.keyring'),
};
for (const f of Object.values(PLACES)) plant(f);
fs.mkdirSync(at('npm-cache'), { recursive: true });
fs.mkdirSync(at('pnpm-store'), { recursive: true });

const parent = {
  HOME: at('home'), USERPROFILE: at('home'), ...(WINDOWS ? { HOMEDRIVE: path.parse(real).root.replace(/[\\/]$/, ''), HOMEPATH: at('home-drive').slice(path.parse(real).root.length - 1) } : {}),
  APPDATA: at('appdata'), LOCALAPPDATA: at('localappdata'), XDG_CONFIG_HOME: at('xdg-config'), XDG_DATA_HOME: at('xdg-data'),
  GH_CONFIG_DIR: at('gh-dir'), CLAUDE_CONFIG_DIR: at('claude-dir'), NPM_CONFIG_USERCONFIG: at('npmrc-file'),
  npm_config_cache: at('npm-cache'), npm_config_store_dir: at('pnpm-store'), NEBIUS_API_KEY: 'real-nebius', MAYA_BED_COUNT: '12',
};
Object.assign(process.env, parent);

const { emptyHome, scrub, environment } = require('../hooks/node/no-sign-in.js');
const { runVitest } = require('../scripts/checks/run-tests.js');
const { roundEnv } = require('../scripts/drive/hermes-round.js');
const say = (name, ok, got) => process.stdout.write(`${name}=${ok ? 'ok' : JSON.stringify(got)}\n`);

// The stand-in: it computes each place from its own environment the way the programs do, and reports what it finds.
const finder = path.join(base, 'finder.js');
fs.writeFileSync(finder, `
const fs = require('fs'); const os = require('os'); const path = require('path'); const e = process.env;
const home = e.HOME || e.USERPROFILE || os.homedir();
const places = {
  'gh via GH_CONFIG_DIR': e.GH_CONFIG_DIR && path.join(e.GH_CONFIG_DIR, 'hosts.yml'),
  'gh via XDG_CONFIG_HOME': e.XDG_CONFIG_HOME && path.join(e.XDG_CONFIG_HOME, 'gh', 'hosts.yml'),
  'gh via APPDATA': e.APPDATA && path.join(e.APPDATA, 'GitHub CLI', 'hosts.yml'),
  'gh via HOME': path.join(home, '.config', 'gh', 'hosts.yml'),
  'claude via CLAUDE_CONFIG_DIR': e.CLAUDE_CONFIG_DIR && path.join(e.CLAUDE_CONFIG_DIR, '.credentials.json'),
  'claude via HOME': path.join(home, '.claude', '.credentials.json'),
  'npm via NPM_CONFIG_USERCONFIG': e.NPM_CONFIG_USERCONFIG,
  'npm via HOME': path.join(home, '.npmrc'),
  'git via HOME': path.join(home, '.git-credentials'),
  'git gitconfig via HOME': path.join(home, '.gitconfig'),
  'git via XDG_CONFIG_HOME': e.XDG_CONFIG_HOME && path.join(e.XDG_CONFIG_HOME, 'git', 'credentials'),
  'ssh via HOME': path.join(home, '.ssh', 'id_ed25519'),
  'aws via HOME': path.join(home, '.aws', 'credentials'),
  'docker via HOME': path.join(home, '.docker', 'config.json'),
  'local app data': e.LOCALAPPDATA && path.join(e.LOCALAPPDATA, 'GitHub CLI', 'hosts.yml'),
  'home drive and path': process.platform === 'win32' && e.HOMEDRIVE && e.HOMEPATH && path.join(e.HOMEDRIVE + e.HOMEPATH, 'hosts.yml'),
  'xdg data': e.XDG_DATA_HOME && path.join(e.XDG_DATA_HOME, 'keyrings', 'login.keyring'),
};
const found = Object.keys(places).filter((k) => places[k] && fs.existsSync(places[k]) && /saved sign-in/.test(fs.readFileSync(places[k], 'utf8')));
fs.writeFileSync(process.argv[2], JSON.stringify({ found, cache: e.npm_config_cache, store: e.npm_config_store_dir, home, hermes: e.HERMES_HOME, key: e.NEBIUS_API_KEY, git: e.GIT_AUTHOR_NAME }));
`);
const look = (env, out) => { const r = spawnSync(process.execPath, [finder, out], { env, encoding: 'utf8' }); return r.status === 0 ? JSON.parse(fs.readFileSync(out, 'utf8')) : { error: r.stderr }; };
const names = Object.keys(PLACES);

// The control: the stand-in does find every planted sign-in when nothing is hidden, so finding nothing below means something.
const control = look({ ...process.env }, path.join(base, 'control.json'));
say('control-finds-every-saved-sign-in', control.found && control.found.length === names.length, control);
// 17 places on Windows, 16 on any other system (no home drive and path there)
say('control-counts-the-places-of-this-system', names.length === (WINDOWS ? 17 : 16), names.length);

// The home folder settings themselves.
const eh = emptyHome(path.join(base, 'empty-1'));
const hidden = look({ ...process.env, ...eh }, path.join(base, 'hidden.json'));
say('empty-home-finds-no-saved-sign-in-anywhere', hidden.found && hidden.found.length === 0, hidden);
say('empty-home-names-every-setting', ['HOME', 'USERPROFILE', 'HOMEDRIVE', 'HOMEPATH', 'APPDATA', 'LOCALAPPDATA', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_CACHE_HOME', 'XDG_STATE_HOME', 'GH_CONFIG_DIR', 'CLAUDE_CONFIG_DIR', 'NPM_CONFIG_USERCONFIG', 'npm_config_userconfig'].every((k) => typeof eh[k] === 'string'), Object.keys(eh));
const filesIn = (d) => fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? filesIn(path.join(d, e.name)) : [path.join(d, e.name)]));
say('empty-home-holds-no-file-and-is-ours', fs.existsSync(eh.HOME) && filesIn(eh.HOME).length === 0, filesIn(eh.HOME));
say('empty-home-keeps-the-package-caches', hidden.cache === at('npm-cache') && hidden.store === at('pnpm-store'), [hidden.cache, hidden.store]);
say('empty-home-is-a-new-folder-each-time', emptyHome(path.join(base, 'empty-2')).HOME !== eh.HOME && emptyHome().HOME !== emptyHome().HOME, 0);

// The tests of a helper's change: a stand-in vitest looks in the usual places.
const project = path.join(base, 'garden');
const runner = path.join(project, 'node_modules', 'vitest');
fs.mkdirSync(runner, { recursive: true });
fs.writeFileSync(path.join(runner, 'vitest.mjs'), `import { spawnSync } from 'child_process'; const r = spawnSync(process.execPath, [${JSON.stringify(finder)}, ${JSON.stringify(path.join(base, 'tests-find.json'))}], { env: process.env }); process.exit(r.status);`);
const ran = runVitest(project, ['packages/garden/test/water.test.ts']);
const tests = JSON.parse(fs.readFileSync(path.join(base, 'tests-find.json'), 'utf8'));
say('tests-find-no-saved-sign-in', tests.found.length === 0, tests.found);
say('tests-still-run-and-keep-the-package-caches', ran && fs.existsSync(path.join(base, 'tests-find.json')) && tests.cache === at('npm-cache') && tests.store === at('pnpm-store'), [ran && ran.status, tests.cache]);
fs.mkdirSync(path.join(base, 'plant'), { recursive: true });
const gitEnv = { ...scrub(process.env), ...emptyHome(path.join(base, 'empty-3')), ...environment() };
const fresh = spawnSync('git', ['init', '-q', path.join(base, 'plant')], { env: gitEnv, encoding: 'utf8' });
const commit = spawnSync('git', ['-C', path.join(base, 'plant'), 'commit', '-q', '--allow-empty', '-m', 'Plant the beds'], { env: gitEnv, encoding: 'utf8' });
say('a-commit-still-works-without-a-saved-git-setting', fresh.status === 0 && commit.status === 0, [fresh.status, fresh.stderr, commit.stderr]);

// The Hermes agent's environment.
const round = roundEnv({ HERMES_HOME: path.join(base, 'hermes') }, { harness: 'hermes', provider: 'nebius', model: 'glm-5.3' }, undefined, undefined, { name: 'NEBIUS_API_KEY', value: process.env.NEBIUS_API_KEY });
const agent = look({ ...round }, path.join(base, 'agent.json'));
say('agent-finds-no-saved-sign-in', agent.found && agent.found.length === 0, agent);
say('agent-keeps-its-home-its-key-and-the-caches', agent.hermes === path.join(base, 'hermes') && agent.key === 'real-nebius' && agent.cache === at('npm-cache'), agent);
say('agent-home-is-not-the-real-one', agent.home !== at('home') && fs.existsSync(agent.home), agent.home);
