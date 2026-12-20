'use strict';
// A stand-in for a model server, on this computer only, that plays a scripted turn: each request to /v1/chat/completions gets the
// next step of the script. Not a model; it decides nothing. Used by the cases that run the real Hermes code with no real model.
//   { call: [{ name, args }] }   the agent is told to call tools        { text: 'words' }   the agent is told the job is done
//   { hang: true }               no answer is ever sent                 { slow: ms, text }  an answer after a wait
//   { status: 500 }              an error answer                        { drop: true }      the connection is cut with no answer
const http = require('http');

/** Starts the server; returns { url, seen, close() }. `seen` lists every request's method and path, so a case can show nothing else was asked. */
function start(script) {
  const seen = [];
  const bodies = [];
  const raw = []; // every request whole: method, path, the authorization header and the body as sent
  const sockets = new Set();
  let n = 0;
  const server = http.createServer((req, res) => {
    let body = '';
    req.on('data', (c) => { body += c; });
    req.on('end', () => {
      seen.push(`${req.method} ${req.url}`);
      raw.push({ method: req.method, url: req.url, authorization: req.headers.authorization || '', body });
      try { const b = JSON.parse(body || '{}'); if (b.messages) bodies.push({ stream: Boolean(b.stream), tools: (b.tools || []).map((t) => t.function.name), roles: b.messages.map((m) => m.role), toolSaid: b.messages.filter((m) => m.role === 'tool').map((m) => String(m.content || '').slice(0, 300)), last: String((b.messages[b.messages.length - 1] || {}).content || '').slice(0, 80), keys: Object.keys(b).filter((k) => !['messages', 'tools'].includes(k)).sort(), extra: Object.fromEntries(Object.entries(b).filter(([k]) => !['messages', 'tools', 'model', 'stream', 'stream_options'].includes(k))) }); } catch { /* not json */ }
      // Hermes asks an Ollama-style address about the model (how much room it has) before the first turn; only the chat turn plays the script.
      if (!/^\/v1\/chat\/completions/.test(req.url)) { if (req.method === 'POST') { res.statusCode = 404; res.setHeader('content-type', 'application/json'); res.end('{}'); return; } }
      if (req.method === 'GET') { res.setHeader('content-type', 'application/json'); res.end(JSON.stringify({ object: 'list', data: [{ id: 'stand-in', object: 'model' }] })); return; }
      let asked = {};
      try { asked = JSON.parse(body || '{}'); } catch { /* not json */ }
      // A request with no tools is not the agent's turn (a title, a summary Hermes asks for on the side): it gets a plain answer and does not use up a step.
      const aside = !(Array.isArray(asked.tools) && asked.tools.length);
      const step = aside ? { text: 'ok' } : script[Math.min(n++, script.length - 1)] || { text: 'done' };
      const send = () => {
        const calls = (typeof step.call === 'function' ? step.call() : step.call || []).map((c, i) => ({ id: `call_${n}_${i}`, type: 'function', function: { name: c.name, arguments: JSON.stringify(c.args || {}) } }));
        const finish = calls.length ? 'tool_calls' : 'stop';
        const usage = { prompt_tokens: 10, completion_tokens: 5, total_tokens: 15 };
        if (asked.stream) {
          res.writeHead(200, { 'content-type': 'text/event-stream' });
          const chunk = (delta, reason) => `data: ${JSON.stringify({ id: 'x', object: 'chat.completion.chunk', created: 1, model: 'stand-in', choices: [{ index: 0, delta, finish_reason: reason }] })}\n\n`;
          res.write(chunk({ role: 'assistant', content: calls.length ? null : step.text || '' }, null));
          if (calls.length) res.write(chunk({ tool_calls: calls.map((c, i) => ({ index: i, ...c })) }, null));
          res.write(chunk({}, finish));
          res.write(`data: ${JSON.stringify({ id: 'x', object: 'chat.completion.chunk', created: 1, model: 'stand-in', choices: [], usage })}\n\n`);
          res.end('data: [DONE]\n\n');
        } else {
          res.setHeader('content-type', 'application/json');
          res.end(JSON.stringify({ id: 'x', object: 'chat.completion', created: 1, model: 'stand-in', choices: [{ index: 0, message: { role: 'assistant', content: calls.length ? null : step.text || '', ...(calls.length ? { tool_calls: calls } : {}) }, finish_reason: finish }], usage }));
        }
      };
      if (step.hang) return;
      if (step.status) { res.statusCode = step.status; res.setHeader('content-type', 'application/json'); res.end(JSON.stringify({ error: { message: 'the stand-in model answers with an error', type: 'server_error' } })); return; }
      if (step.drop) { req.socket.destroy(); return; }
      if (step.slow) setTimeout(send, step.slow); else send();
    });
  });
  server.on('connection', (s) => { sockets.add(s); s.on('close', () => sockets.delete(s)); });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve({
    url: `http://127.0.0.1:${server.address().port}/v1`,
    port: server.address().port,
    seen,
    bodies,
    raw,
    close: () => new Promise((done) => { for (const s of sockets) s.destroy(); server.close(done); }),
  })));
}

module.exports = { start };
