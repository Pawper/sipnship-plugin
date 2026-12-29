#!/usr/bin/env node
// A small picture of every mock scripts/ci/mocks.txt names, light and dark,
// for the Design map's frames at rest. The workflow mock-pictures.yml runs it
// when the mocks change on the default branch and keeps OUT as one artifact,
// "mock-pictures":
//   OUT/manifest.json          { "version": 1, "mocks": { MOCK_PATH:
//                                { "hash", "light": FILE, "dark"?: FILE } },
//                                "failed": [MOCK_PATH] }
//   OUT/MOCK_PATH.light.png    480 pixels wide at most, the mock's own shape
//   OUT/MOCK_PATH.dark.png     only where the dark render differs
// A picture is copied from the last artifact, not drawn again, when its mock,
// the files under design/ a mock may load (styles, scripts, images, fonts) and
// this renderer are all unchanged.
// Usage: node scripts/design/pictures.mjs OUT [--prev DIR]
//    or: node scripts/design/pictures.mjs --list   (the mocks it would draw)
// Exit 0 when every mock has its picture, or there are no mocks; 2 when one
// could not be drawn (the others are kept) or no browser was found.
import fs from 'node:fs'; import path from 'node:path'; import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process'; import { fileURLToPath, pathToFileURL } from 'node:url';
import { findBrowser, mockViewport, render } from './screens-diff.mjs';

const CONFIG = 'scripts/ci/mocks.txt';
const WIDEST = 480;
// What a mock loads beside itself: a change to any of these may change any picture.
const BESIDE = /\.(css|js|svg|png|jpe?g|gif|webp|woff2?|ttf|otf)$/i;
// Renders in a row that failed before the rest are not tried: a browser that cannot start.
const GIVE_UP = 5;

// The size a mock is drawn at: the one it asks for (data-viewport, or a viewport
// meta's width), else a phone's for a file named for a phone and a window's for any other.
export function pictureViewport(mock, html) {
  if (/data-viewport\s*=|<meta[^>]+viewport[^>]+width\s*=\s*\d/i.test(html)) return mockViewport(html);
  return /phone/i.test(path.basename(mock)) ? [390, 844] : [1360, 850];
}

// A mocks.txt glob as a pattern: * and ? reach across folders, as in a case pattern.
export function globPattern(glob) {
  const body = glob.replace(/[.+^${}()|\\]/g, '\\$&').replace(/\*/g, '.*').replace(/\?/g, '.');
  return new RegExp(`^${body}$`);
}

// Every HTML mock the lines of mocks.txt name, among the tracked files.
export function listMocks(text, tracked) {
  const globs = [];
  for (const line of text.split('\n')) {
    const words = line.trim().split(/\s+/);
    if (words[0].startsWith('#') || words[0] === 'unmocked' || words[0] === 'generator') continue;
    globs.push(...words.slice(2).filter(w => !w.startsWith('@')));
  }
  const patterns = globs.map(globPattern);
  return tracked.filter(f => /\.html?$/i.test(f) && patterns.some(p => p.test(f))).sort();
}

const sha = (...parts) => parts.reduce((h, p) => h.update(p).update('\0'), createHash('sha256')).digest('hex');

// "PATH" to "BLOB" for every tracked file.
function trackedFiles() {
  const out = execFileSync('git', ['ls-files', '-s', '-z'], { encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
  return new Map(out.split('\0').filter(Boolean).map(l => {
    const tab = l.indexOf('\t');
    return [l.slice(tab + 1), l.slice(0, tab).split(' ')[1]];
  }));
}

const readJson = file => { try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return null; } };

// Draw one mock into OUT; true when it has a dark picture of its own.
function draw(browser, mock, out) {
  const [w, h] = pictureViewport(mock, fs.readFileSync(mock, 'utf8'));
  const scale = Math.min(1, WIDEST / w), url = pathToFileURL(path.resolve(mock)).href;
  const work = path.join(out, '.render'), profile = path.resolve(work, 'profile');
  fs.mkdirSync(work, { recursive: true });
  const shots = [false, true].map(dark => {
    const file = path.resolve(work, `${dark ? 'dark' : 'light'}.png`);
    fs.rmSync(file, { force: true });
    return { file, image: render(browser, url, [w, h], dark, file, profile, [`--force-device-scale-factor=${scale}`]) };
  });
  fs.copyFileSync(shots[0].file, path.join(out, `${mock}.light.png`));
  if (shots[0].image.px.equals(shots[1].image.px)) return false;
  fs.copyFileSync(shots[1].file, path.join(out, `${mock}.dark.png`));
  return true;
}

function main(argv) {
  if (!fs.existsSync(CONFIG)) { console.log(`No ${CONFIG}; no mocks to draw.`); return 0; }
  const files = trackedFiles();
  const mocks = listMocks(fs.readFileSync(CONFIG, 'utf8'), [...files.keys()]);
  if (argv[0] === '--list') { for (const m of mocks) console.log(m); return 0; }
  const out = argv[0], prevAt = argv.indexOf('--prev'), prev = prevAt > 0 ? argv[prevAt + 1] : '';
  if (!out) { console.error('Usage: node scripts/design/pictures.mjs OUT [--prev DIR]'); return 2; }
  if (!mocks.length) { console.log(`${CONFIG} names no HTML mock; nothing to draw.`); return 0; }
  const before = (prev && readJson(path.join(prev, 'manifest.json'))?.mocks) || {};
  const beside = [...files].filter(([f]) => f.startsWith('design/') && BESIDE.test(f)).map(([f, blob]) => `${f} ${blob}`).join('\n');
  // The renderer itself: a change to how a picture is drawn draws every one again.
  const here = path.dirname(fileURLToPath(import.meta.url));
  const drawer = ['pictures.mjs', 'screens-diff.mjs'].map(f => fs.readFileSync(path.join(here, f), 'utf8').replace(/\r/g, '')).join('');
  const shared = sha(beside, drawer);
  const manifest = { version: 1, mocks: {}, failed: [] };
  let browser = '', drawn = 0, kept = 0, inARow = 0;
  fs.mkdirSync(out, { recursive: true });
  for (const mock of mocks) {
    const hash = sha(files.get(mock), shared), old = before[mock];
    fs.mkdirSync(path.dirname(path.join(out, mock)), { recursive: true });
    const names = { light: `${mock}.light.png`, dark: `${mock}.dark.png` };
    let dark = Boolean(old?.dark);
    const had = dark ? [names.light, names.dark] : [names.light];
    if (old?.hash === hash && had.every(n => fs.existsSync(path.join(prev, n)))) {
      for (const n of had) fs.copyFileSync(path.join(prev, n), path.join(out, n));
      kept++;
    } else {
      browser ||= findBrowser();
      if (!browser) { console.error('No browser found: set BROWSER_PATH to Chrome, Edge or Chromium.'); return 2; }
      if (inARow >= GIVE_UP) { manifest.failed.push(mock); continue; }
      try { dark = draw(browser, mock, out); drawn++; inARow = 0; }
      catch (e) { console.error(`${mock}: could not render: ${e.message.split('\n')[0]}`); manifest.failed.push(mock); inARow++; continue; }
    }
    manifest.mocks[mock] = { hash, light: names.light, ...(dark ? { dark: names.dark } : {}) };
  }
  fs.rmSync(path.join(out, '.render'), { recursive: true, force: true });
  fs.writeFileSync(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n');
  console.log(`Pictures of ${mocks.length} mocks: ${drawn} drawn, ${kept} unchanged, ${manifest.failed.length} could not be drawn.`);
  return manifest.failed.length ? 2 : 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) process.exitCode = main(process.argv.slice(2));
