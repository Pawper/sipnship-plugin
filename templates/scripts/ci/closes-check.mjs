// The closes check as one Node program: the same verdicts and words as
// closes-check-shell.sh (the shell it replaces, kept beside it, where the rules
// are written out), without the small processes the shell starts to read a
// pull request's body and each issue's.
// Usage: PR_BODY="..." node scripts/ci/closes-check.mjs
// Run through closes-check.sh, which keeps the rule switch and the fallback.
// The *_CMD variables the tests set are read as the shell reads them.
import { spawnSync } from 'node:child_process';
import { writeSync } from 'node:fs';

const env = process.env;
const out = (s) => writeSync(1, `${s}\n`);
const err = (s) => writeSync(2, `${s}\n`);
const clean = (s) => String(s ?? '').replace(/\r/g, '').replace(/\n+$/, '');
const noCredential = () => !env.GH_TOKEN && !env.GITHUB_TOKEN;
const repo = () => env.GITHUB_REPOSITORY || '{owner}/{repo}';

// What a command printed, whether or not it succeeded: the shell reads it the same way.
function printed(command, args) {
  const r = spawnSync(command, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 26 });
  return clean(r.stdout);
}
// A stand-in command a test names, split into words by the shell as the shell check splits it.
const standIn = (name, ...args) => printed('sh', ['-c', `$${name} "$@"`, 'sh', ...args]);
const api = (path, jq) => (noCredential() ? '' : printed('gh', ['api', `repos/${repo()}/${path}`, '--jq', jq]));

const issueState = (n) => {
  if (env.ISSUE_STATE_CMD) return standIn('ISSUE_STATE_CMD', n);
  // No credential (the local pre-push run unsets it on purpose): cannot verify.
  return noCredential() ? 'unverified' : api(`issues/${n}`, '.state');
};
// A user's report is closed by a change only on a line saying it answered it (spec 035).
// A test that names other stand-ins and no ISSUE_LABELS_CMD reads no labels, so it never reaches GitHub.
const issueLabels = (n) => (env.ISSUE_LABELS_CMD ? standIn('ISSUE_LABELS_CMD', n)
  : env.ISSUE_STATE_CMD ? '' : api(`issues/${n}`, '[.labels[].name] | join(",")'));
const issueTitle = (n) => (env.ISSUE_TITLE_CMD ? standIn('ISSUE_TITLE_CMD', n) : api(`issues/${n}`, '.title'));
const issueBody = (n) => (env.ISSUE_BODY_CMD ? standIn('ISSUE_BODY_CMD', n) : api(`issues/${n}`, '.body'));
const closedInfo = (n) => (env.ISSUE_CLOSED_CMD ? standIn('ISSUE_CLOSED_CMD', n)
  : api(`issues/${n}`, '"\\(.closed_at) \\(.state_reason) \\(if .pull_request then "pr" else "issue" end)"'));

const pullNumber = () => {
  const n = String(env.GITHUB_REF ?? '').replace(/^refs\/pull\//, '').split('/')[0];
  return /^[0-9]+$/.test(n) ? n : '';
};
const openedAt = () => env.PR_OPENED_AT || (pullNumber() ? api(`pulls/${pullNumber()}`, '.created_at') : '');
function commitMessages() {
  if (env.COMMIT_MESSAGES_CMD) return standIn('COMMIT_MESSAGES_CMD');
  if (noCredential() || !pullNumber()) return '';
  return api(`pulls/${pullNumber()}/commits?per_page=100`, '.[] | .commit.message | gsub("\\n"; " / ")');
}

// Succeeds when the leftover was closed as completed after this change opened.
function builtSinceOpened(n) {
  const info = closedInfo(n);
  const opened = openedAt();
  if (!info || !opened) return false;
  const [closed, reason, kind] = info.split(/\s+/).filter(Boolean);
  return kind === 'issue' && reason === 'completed' && closed > opened;
}

// The lines of a "What done looks like" section, to the next heading.
export function whatDoneLines(text) {
  const got = [];
  let grab = false;
  for (const line of clean(text).split('\n')) {
    if (/^(#+[ \t]*)?What done/.test(line)) { grab = true; continue; }
    if (grab && /^#+[ \t]/.test(line)) grab = false;
    if (grab) got.push(line);
  }
  return got.join('\n').replace(/\n+$/, '');
}
const whatDoneBullets = (text) => whatDoneLines(text).split('\n').flatMap((l) => {
  const m = /^\s*-\s+(.*)$/.exec(l);
  return m ? [m[1]] : [];
});
const leftoverOf = (line) => /^\s*Leftover: *#([0-9]+)/.exec(line)?.[1];

function main() {
  const body = clean(env.PR_BODY).split('\n');
  let failed = false;
  const fail = (s) => { err(s); failed = true; };

  const closes = body.flatMap((l) => /^\s*(?:closes|fixes|resolves)\s+#([0-9]+)/i.exec(l)?.[1] ?? []);
  // "Part of #N: <what is still to build>": only a first piece is built, so #N stays open (#6088).
  const parts = body.flatMap((l) => /^\s*part of #([0-9]+):\s*\S/i.exec(l)?.[1] ?? []);

  // The update the queue opens for a newer release has no issue behind it (spec 048): its branch and its line say so.
  const update = /^template-sync(-[0-9.]+)?$/.test(env.GITHUB_HEAD_REF ?? '') && body.some((l) => /^\s*Plugin update: *[0-9]+\.[0-9]+\.[0-9]+\s*$/.test(l));
  // The queue's own batch is known by its marker and its branch together (#5616); a batch of only first pieces may carry
  // no closing line, so it is not failed for that (#7073).
  const batch = /^(batch-[0-9]{4}-|rush-[0-9]+-on-)/.test(env.GITHUB_HEAD_REF ?? '') && body.some((l) => l.includes('<!-- merge-queue:batch -->') || l.includes('<!-- merge-queue:rush -->') || l.startsWith('One integration run for the pull requests below'));
  if (!closes.length && !parts.length && !update && !batch) {
    fail('This pull request closes no issue. One change closes its issue: add a line to the body, written exactly so: Closes #N. If only a first piece of the ask is built, leave the issue open and write this line instead: Part of #N: what is still to build. If the main ask is built and something small is left, file a new issue for it and add the line Leftover: #M. A Refs line, or a Part of line that does not say what is still to build, does not count.');
  } else {
    // A commit with a closing word for an issue the description does not close would close it on landing (#4118).
    const said = commitMessages().match(/\b(close[sd]?|fix(es|ed)?|resolve[sd]?)[: ]+#[0-9]+/gi) ?? [];
    const numbers = [...new Set(said.map((s) => /[0-9]+$/.exec(s)[0]))].sort((a, b) => a - b);
    for (const n of numbers.filter((x) => !closes.includes(x))) {
      fail(`A commit of this pull request carries a closing word for #${n}, which the description does not close, so landing it would close #${n}. Reword that commit to say Refs #${n} or nothing, or add the line Closes #${n} to the description if this change builds all of it.`);
    }
  }

  if (!body.some((l) => /^\s*Feedback:\s*answered,\s*\S/i.test(l))) {
    for (const c of closes) {
      if (issueLabels(c).toLowerCase().split(',').includes('state:from-users')) fail(`#${c} is a report from a user of your app, which is never work by itself. If this change answers it, add a line to the body, written exactly so: Feedback: answered, <why>. If it does not, take the closing line out.`);
    }
  }

  // A batch carries its members' lines, so one change's Part of may sit beside another's Closes: Closes wins.
  for (const n of parts.filter((x) => !closes.includes(x))) {
    const state = issueState(n);
    if (state === 'unverified') { out(`Part of #${n} not checked here (no credential for a network call); CI checks it on the pull request.`); continue; }
    if (state !== 'open' && !(state === 'closed' && builtSinceOpened(n))) fail(`Part of #${n}: #${n} is not an open issue (${state || 'not found'}). The line names the issue this change leaves open; name an open one, or write Closes #N for the issue this change builds.`);
  }

  for (const n of body.flatMap((l) => leftoverOf(l) ?? [])) {
    const state = issueState(n);
    if (state === 'unverified') { out(`Leftover: #${n} not checked here (no credential for a network call); CI checks it on the pull request.`); continue; }
    if (state === 'closed' && builtSinceOpened(n)) { out(`Leftover: #${n} has been built since this change opened, so what it left undone is done.`); continue; }
    if (state !== 'open') {
      fail(`Leftover: #${n} is not an open issue (${state || 'not found'}). File the issue for what this change leaves undone before the pull request lands, then name it on the line Leftover: #M.`);
      continue;
    }
    const own = issueBody(n);
    const chain = own.split('\n').map(leftoverOf).find(Boolean);
    if (chain) {
      fail(`Leftover: #${n} is itself a leftover (its own body names Leftover: #${chain}), so it is not the original ask. Reopen the issue it traces back to, or keep building #${n} directly; a leftover of a leftover compounds the chain without building anything.`);
      continue;
    }
    const title = issueTitle(n);
    const section = whatDoneLines(own);
    for (const c of closes) {
      const theirs = issueTitle(c);
      if (title && theirs && title === theirs) {
        fail(`Leftover: #${n} repeats the exact title of #${c}, which this pull request closes. A change may close an issue only when it builds what the issue's "What done looks like" asks; the real ask stays undone until it is built. Build it, or leave #${c} open instead of filing the same ask again.`);
        continue;
      }
      const other = whatDoneLines(issueBody(c));
      if (section && other && section === other) {
        fail(`Leftover: #${n} repeats #${c}'s own "What done looks like" lines word for word. A change may close an issue only when it builds what those lines ask; build the real ask, or leave #${c} open instead of filing the same ask again.`);
      }
    }
  }

  // "Built #N: <the line>": a part built without closing names which line, word for word (#2453, D7).
  for (const line of body) {
    const m = /^\s*Built #([0-9]+):\s*(.*)$/.exec(line);
    if (!m) continue;
    const n = m[1];
    const text = m[2].replace(/\t+$/, '');
    if (!text) { fail(`Built #${n}: names no line; say exactly which line of its "What done looks like" this change built, word for word.`); continue; }
    if (issueState(n) === 'unverified') { err(`Built #${n} not checked here (no credential for a network call); CI checks it on the pull request.`); continue; }
    if (!whatDoneBullets(issueBody(n)).includes(text)) fail(`Built #${n}: "${text}" matches none of #${n}'s own "What done looks like" lines; quote the line word for word.`);
  }

  if (!failed) out('Closes check passed.');
  return failed ? 1 : 0;
}

process.exitCode = main();
