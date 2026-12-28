'use strict';
/**
 * The listener's own check before it starts (spec 012, "Is the plugin on this
 * machine the one that was published"): the files of this copy are compared
 * with the signed manifest of the release it says it is. A copy that is not
 * that release does not start, so it cannot act on a request even when the
 * service is unreachable; it starts only when the service says the person's
 * exemption for this machine stands. This is the part a rewritten plugin can rewrite, so
 * it catches accidents and stray edits and is not a defence; the service's own
 * pause is the one the machine cannot edit. With no public key to check the
 * signature against, or no manifest kept for this release, nothing is known
 * and the listener starts: it never refuses on a guess.
 */
const fs = require('fs');
const path = require('path');
const tokens = require('./tokens');
const { verifyManifest, compareToManifest } = require('./plugin-manifest');

// The public half of the release key, written in once the service holds it (SETUP.md). Empty until then.
const RELEASE_PUBLIC_KEY = '';

const REFUSAL = 'This copy of the plugin is not the one that was published, so the listener did not start. Put the published copy back from the app, or install the plugin again.';

/**
 * When the standing exemption for this machine ends, as the service says it on the open-requests read; undefined
 * when none stands or the service cannot be reached, so a changed copy never starts on a guess. `roots` names the
 * repositories the listener serves.
 */
async function standingExemption({ env = process.env, roots = {}, now = Date.now() } = {}) {
  const url = require('./brief-send').base(env);
  const ends = [];
  for (const [id, e] of Object.entries(tokens.read(env).repos).filter(([id]) => roots[id])) {
    try {
      const res = await fetch(`${url}/v1/repos/${id}/machine/requests/open`, { headers: { authorization: `Bearer ${e.token}` }, signal: AbortSignal.timeout(15000) });
      const until = res.headers.get('x-sipnship-exemption-until');
      await res.text();
      if (res.status === 200 && Date.parse(until) > now) ends.push(until);
    } catch { /* not reached: nothing is allowed */ }
  }
  return ends.sort((a, b) => Date.parse(a) - Date.parse(b)).pop();
}

/** The listener's first line when a changed copy starts because the person allowed it for a while. */
function underExemption(until) {
  const when = new Date(until).toLocaleString('en-US', { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
  return `You allowed this copy of the plugin until ${when}, so the listener started, though the copy is not the one that was published.`;
}

/** The verdict for the files under `root` against one manifest text: ok, changed or unchecked. */
function check({ root, manifestText, publicKeyPem }) {
  if (!publicKeyPem || !manifestText) return { state: 'unchecked' };
  let manifest;
  try { manifest = JSON.parse(manifestText); } catch { return { state: 'changed', line: REFUSAL }; }
  if (!verifyManifest(manifest, publicKeyPem)) return { state: 'changed', line: REFUSAL };
  return compareToManifest(root, manifest).same ? { state: 'ok' } : { state: 'changed', line: REFUSAL };
}

/** The manifest kept for a release, or undefined when none is kept here. */
function keptManifest(env, version) {
  try { return fs.readFileSync(path.join(tokens.home(env), 'plugin-manifest', `${version}.json`), 'utf8'); } catch { return undefined; }
}

/** The check as the listener runs it: this copy's own folder and release. */
function run({ env = process.env, root = path.join(__dirname, '..'), publicKeyPem = RELEASE_PUBLIC_KEY, version } = {}) {
  const v = version || require('./plugin-versions').versionOf(path.join(root, '.claude-plugin', 'plugin.json'));
  if (!v) return { state: 'unchecked' };
  return check({ root, manifestText: keptManifest(env, v), publicKeyPem });
}

module.exports = { check, run, keptManifest, standingExemption, underExemption, REFUSAL, RELEASE_PUBLIC_KEY };
