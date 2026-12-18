'use strict';
// Prints one line per case for the "a helper's tests and a Hermes round start with no sign-in" block. Argument: an empty
// folder to build in. The test program and the Hermes agent are stand-ins that write down what their environment holds,
// so no model runs and no real agent starts. The environment of this process is given every kind of sign-in first.

// These cases are about the run without a sandbox (the one for a machine with none): the other is tried by the sandbox block.
process.env.BOX_WHY = 'cannot-start';
const fs = require('fs');
const path = require('path');

const SIGN_INS = {
  GH_TOKEN: 'real-gh', GITHUB_TOKEN: 'real-github', DRIVE_GH_TOKEN: 'real-drive', SIPNSHIP_DRIVE_TOKEN: 'real-sipnship-drive',
  QUEUE_MERGE_TOKEN: 'real-queue', QUEUE_TOKEN: 'real-queue-2', CLAUDE_CODE_OAUTH_TOKEN: 'real-claude', ANTHROPIC_API_KEY: 'real-anthropic',
  CLOUDFLARE_API_TOKEN: 'real-cloudflare', NPM_TOKEN: 'real-npm', SSH_AUTH_SOCK: '/tmp/agent.sock', AWS_SECRET_ACCESS_KEY: 'real-aws',
  STRIPE_SECRET_KEY: 'real-stripe', PLUGIN_RELEASE_KEY: 'real-release', STRIPE_KEY: 'real-stripe-2', OTHER_API_KEY: 'real-other', DATABASE_URL: 'postgres://maya:garden-pass@db.example/beds', REDIS_URL: 'rediss://:only-pass@cache.example:6380', DB_PASSWORD: 'real-db', GITHUB_APP_PRIVATE_KEY: 'real-app',
};
Object.assign(process.env, SIGN_INS, { NEBIUS_API_KEY: 'real-nebius', MAYA_BED_COUNT: '12' });

const { scrub, environment } = require('../hooks/node/no-sign-in.js');
const { runVitest } = require('../scripts/checks/run-tests.js');
const { roundEnv } = require('../scripts/drive/hermes-round.js');

const say = (name, ok, got) => process.stdout.write(`${name}=${ok ? 'ok' : JSON.stringify(got)}\n`);
const base = process.argv[2];
fs.mkdirSync(base, { recursive: true });
const left = (env) => Object.keys(SIGN_INS).filter((k) => env[k] !== undefined && !/^blocked-by-sipnship$/.test(env[k]));

const plain = scrub(process.env);
say('scrub-removes-every-sign-in', left(plain).length === 0 && plain.NEBIUS_API_KEY === undefined, left(plain));
say('scrub-keeps-the-rest', plain.PATH === process.env.PATH && plain.MAYA_BED_COUNT === '12', Object.keys(plain).length);
const hosted = scrub(process.env, { providerKeys: ['NEBIUS_API_KEY'] });
say('scrub-keeps-the-hosted-models-own-key', hosted.NEBIUS_API_KEY === 'real-nebius' && left(hosted).length === 0, left(hosted));
say('scrub-is-a-copy', process.env.GH_TOKEN === 'real-gh' && plain !== process.env, 0);

// The program the test runner starts: a stand-in for the project's own vitest that writes down its environment.
const project = path.join(base, 'garden');
const runner = path.join(project, 'node_modules', 'vitest');
fs.mkdirSync(runner, { recursive: true });
fs.writeFileSync(path.join(runner, 'vitest.mjs'), `import fs from 'fs'; fs.writeFileSync(${JSON.stringify(path.join(base, 'tests-env.json'))}, JSON.stringify(process.env));`);
runVitest(project, ['packages/garden/test/water.test.ts']);
const seen = JSON.parse(fs.readFileSync(path.join(base, 'tests-env.json'), 'utf8'));
say('tests-see-no-sign-in', left(seen).length === 0 && seen.NEBIUS_API_KEY === undefined, left(seen));
say('tests-see-the-blocked-settings', seen.GH_TOKEN === 'blocked-by-sipnship' && seen.GITHUB_TOKEN === 'blocked-by-sipnship' && seen.CI === '1', seen.GH_TOKEN);
say('tests-keep-the-rest', seen.MAYA_BED_COUNT === '12' && seen.PATH === process.env.PATH, 0);

// The environment the Hermes agent of a round is started with.
const round = roundEnv({ HERMES_HOME: path.join(base, 'hermes') }, { harness: 'hermes', provider: 'nebius', model: 'glm-5.3' }, undefined, undefined, { name: 'NEBIUS_API_KEY', value: process.env.NEBIUS_API_KEY });
say('round-keeps-only-the-key-its-choice-names', round.NEBIUS_API_KEY === 'real-nebius' && round.OTHER_API_KEY === undefined && round.ANTHROPIC_API_KEY === undefined, Object.keys(round).filter((k) => /KEY/.test(k)));
say('address-with-a-password-is-taken-out-whatever-its-name', plain.DATABASE_URL === undefined && plain.REDIS_URL === undefined && round.DATABASE_URL === undefined, 0);
const noChoice = roundEnv({});
say('round-with-no-named-provider-keeps-no-key', noChoice.NEBIUS_API_KEY === undefined, 0);
say('round-sees-no-sign-in', left(round).length === 0, left(round));
say('round-keeps-its-model-key', round.NEBIUS_API_KEY === 'real-nebius', 0);
say('round-says-no-sign-in', round.SIPNSHIP_NO_SIGN_IN === '1' && round.GH_TOKEN === 'blocked-by-sipnship' && round.HERMES_HOME === path.join(base, 'hermes') && round.GIT_CONFIG_COUNT === environment().GIT_CONFIG_COUNT, 0);
