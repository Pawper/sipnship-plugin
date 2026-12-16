'use strict';
// Prints one line that changes if anything in SipNShip's real Hermes root for rounds (the folder on this computer, not a test's)
// is created, changed or removed: every path with its size and modification time. A block takes it before and after its cases.
const fs = require('fs');
const os = require('os');
const path = require('path');

const real = path.join(process.platform === 'win32' ? (process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local')) : (process.env.XDG_DATA_HOME || path.join(os.homedir(), '.local', 'share')), 'sipnship', 'hermes-rounds');
const lines = [];
const walk = (dir) => {
  for (const name of fs.readdirSync(dir).sort()) {
    const p = path.join(dir, name);
    const st = fs.statSync(p);
    lines.push(`${path.relative(real, p)}|${st.size}|${st.mtimeMs}`);
    if (st.isDirectory()) walk(p);
  }
};
if (fs.existsSync(real)) walk(real);
console.log(require('crypto').createHash('sha1').update(lines.join('\n')).digest('hex').slice(0, 12), lines.length);
