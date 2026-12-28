// Checks main.js's answer to iOS taking the listening sockets away: node test/revive.js
// The socket's handle is closed behind the server's back, then the clock jumps as after a suspension.
'use strict';
const fs = require('fs'), os = require('os'), path = require('path'), http = require('http');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'lumiere-'));
const server = path.join(dir, 'server.js');
fs.writeFileSync(server, 'require("http").createServer((q,s)=>s.end("ok")).listen(11470,()=>{});');
process.argv = [process.argv[0], 'main.js', dir, dir, server];
const net = require('net'), listen = net.Server.prototype.listen, all = [];
net.Server.prototype.listen = function () { all.push(this); return listen.apply(this, arguments); };
require('../nodejs-project/main.js');
const get = (port, p) => new Promise((r) => http.get({ port, path: p, agent: false }, (s) => { s.resume(); r(s.statusCode); }).on('error', (e) => r(e.code)));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
    await wait(1500);
    const before = [await get(11480, '/ios-shell.js'), await get(11470, '/')];
    for (const s of new Set(all)) s._handle.close();
    await wait(200);
    const gone = [await get(11480, '/ios-shell.js'), await get(11470, '/')];
    const now = Date.now; Date.now = () => now() + 60000;
    await wait(4500);
    const after = [await get(11480, '/ios-shell.js'), await get(11470, '/')];
    console.log(JSON.stringify({ before, gone, after }));
    const ok = before.join() === '200,200' && gone.join() === 'ECONNREFUSED,ECONNREFUSED' && after.join() === '200,200';
    console.log(ok ? 'PASS' : 'FAIL');
    process.exit(ok ? 0 : 1);
})();
