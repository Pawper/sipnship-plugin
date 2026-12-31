'use strict';
// The one way the plugin's Node programs start another program (#7033). The listener and the runs it starts have
// no console, so on Windows every console program they start without `windowsHide` opens a new, visible window
// that takes the screen from whatever the person is doing. These are child_process's own six calls with
// `windowsHide: true` added; nothing else about a call changes. A caller that means to show something says
// `windowsHide: false`, and tests/windows-hidden.js names each one allowed to.
//
// child_process is looked up at each call, so a test that stands in for one of its functions still does.

const cp = require('child_process');

/** `args` as given, with `windowsHide: true` in its options unless the caller said otherwise. */
function hide(args) {
  const list = [...args];
  const callback = typeof list[list.length - 1] === 'function' ? list.pop() : undefined;
  while (list.length > 1 && list[list.length - 1] === undefined) list.pop();
  const last = list[list.length - 1];
  if (list.length > 1 && last && typeof last === 'object' && !Array.isArray(last)) list[list.length - 1] = { windowsHide: true, ...last };
  else list.push({ windowsHide: true });
  if (callback) list.push(callback);
  return list;
}

const hidden = (name) => (...args) => cp[name](...hide(args));

module.exports = {
  spawn: hidden('spawn'),
  spawnSync: hidden('spawnSync'),
  execFile: hidden('execFile'),
  execFileSync: hidden('execFileSync'),
  exec: hidden('exec'),
  execSync: hidden('execSync'),
};
