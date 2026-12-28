// Serves test/clip.mkv on :8099, with ranges as streams have them, and takes screenshots for test/steps.js:
// node test/serve.js <simulator id> <folder>
'use strict';
const fs = require('fs'), path = require('path'), { execFile } = require('child_process');
const file = path.join(__dirname, 'clip.mkv'), size = fs.statSync(file).size;
require('http').createServer((req, res) => {
    const shot = /^\/shot\/([\w-]+)$/.exec(req.url);
    if (shot) {
        return execFile('xcrun', ['simctl', 'io', process.argv[2], 'screenshot', path.join(process.argv[3], shot[1] + '.png')], (error) => {
            res.writeHead(error ? 500 : 200, { 'Access-Control-Allow-Origin': '*' });
            res.end();
        });
    }
    const range = /bytes=(\d+)-(\d*)/.exec(req.headers.range || '');
    const start = range ? +range[1] : 0, end = range && range[2] ? +range[2] : size - 1;
    if (start >= size) { res.writeHead(416, { 'Content-Range': `bytes */${size}` }); return res.end(); }
    res.writeHead(range ? 206 : 200, { 'Content-Type': 'video/x-matroska', 'Accept-Ranges': 'bytes', 'Content-Length': end - start + 1, ...(range && { 'Content-Range': `bytes ${start}-${end}/${size}` }) });
    fs.createReadStream(file, { start, end }).pipe(res);
}).listen(8099);
