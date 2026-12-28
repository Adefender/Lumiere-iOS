// Runs in the page during scripts/simulate.sh. The player's address is { url: 'http://127.0.0.1:8099/clip.mkv' } as the UI encodes it.
(async function () {
    const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
    const send = (...args) => window.chrome.webview.postMessage(JSON.stringify({ id: 0, type: 6, args }));
    const step = (text) => send('log', 'step ' + text);
    const seen = {};
    window.chrome.webview.addEventListener('message', (message) => {
        const event = JSON.parse(message.data);
        if (event.type === 1 && event.args[0] === 'mpv-prop-change' && event.args[1].data !== null) seen[event.args[1].name] = event.args[1].data;
    });
    await wait(8000);
    step('home ' + document.querySelectorAll('[class*="meta-item"]').length + ' items, ' + innerWidth + 'x' + innerHeight + ', secure ' + isSecureContext);
    await wait(5000);
    location.hash = '#/settings';
    await wait(2000);
    step('settings');
    await wait(5000);
    location.hash = '#/player/eJyrViotylGyUsooKSmw0tc3NDLXM9Az0DO0sjCwtNRPzsks0MvNLlPSUcpLzE1VslIKSS0uUaoFAKalD7E%3D';
    for (let i = 0; i < 60 && !(seen['time-pos'] > 6); i++) await wait(500);
    // As with Settings > Player > Style ASS subtitles.
    send('mpv-set-prop', ['sub-ass-override', 'no']);
    send('mpv-set-prop', ['sid', '1']);
    await wait(1500);
    step('styled');
    await wait(5000);
    send('mpv-set-prop', ['time-pos', 45]);
    send('mpv-set-prop', ['aid', '2']);
    await wait(3000);
    step('result ' + JSON.stringify({ time: seen['time-pos'], duration: seen.duration, aid: seen.aid, sid: seen.sid, pause: seen.pause, mpv: seen['mpv-version'],
        size: seen['video-params'] && seen['video-params'].w, tracks: (seen['track-list'] || []).map((t) => t.type + ':' + t.lang + ':' + t.codec), view: innerWidth + 'x' + innerHeight }));
    location.hash = '#/';
    await wait(3000);
    step('after-player ' + innerWidth + 'x' + innerHeight);
})();
