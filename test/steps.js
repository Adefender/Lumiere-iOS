// Runs in the page during scripts/simulate.sh. The player's address is { url: 'http://127.0.0.1:8099/clip.mkv' } as the UI encodes it.
(async function () {
    const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
    const send = (...args) => window.chrome.webview.postMessage(JSON.stringify({ id: 0, type: 6, args }));
    const step = (text) => send('log', 'step ' + text);
    // Answered once the screenshot is taken, which can take long.
    const shot = (name) => fetch('http://127.0.0.1:8099/shot/' + name).catch((e) => step('no screenshot: ' + e));
    const seen = {};
    window.chrome.webview.addEventListener('message', (message) => {
        const event = JSON.parse(message.data);
        if (event.type === 1 && event.args[0] === 'mpv-prop-change' && event.args[1].data !== null) seen[event.args[1].name] = event.args[1].data;
    });
    const state = () => JSON.stringify({ time: seen['time-pos'], duration: seen.duration, aid: seen.aid, sid: seen.sid, pause: seen.pause, mpv: seen['mpv-version'],
        width: seen['video-params'] && seen['video-params'].w, tracks: (seen['track-list'] || []).map((t) => t.type + ':' + t.lang + ':' + t.codec), view: innerWidth + 'x' + innerHeight });
    const still = async (name) => {
        send('mpv-set-prop', ['pause', true]);
        await wait(700);
        step(name + ' ' + state());
        await shot(name);
        send('mpv-set-prop', ['pause', false]);
    };
    await wait(6000);
    step('home ' + document.querySelectorAll('[class*="meta-item"]').length + ' items, ' + innerWidth + 'x' + innerHeight);
    await shot('1-home');
    location.hash = '#/settings';
    await wait(2000);
    await shot('2-settings');
    location.hash = '#/player/eJyrViotylGyUsooKSmw0tc3NDLXM9Az0DO0sjCwtNRPzsks0MvNLlPSUcpLzE1VslIKSS0uUaoFAKalD7E%3D';
    for (let i = 0; i < 80 && !(seen['time-pos'] > 3); i++) await wait(500);
    await still('3-player');
    // As with Settings > Player > Style ASS subtitles.
    send('mpv-set-prop', ['sub-ass-override', 'no']);
    send('mpv-set-prop', ['sid', '1']);
    await wait(2000);
    await still('4-styled-subtitles');
    send('mpv-set-prop', ['aid', '2']);
    send('mpv-set-prop', ['time-pos', 35]);
    await wait(3000);
    await still('5-after-seek');
    location.hash = '#/';
    await wait(4000);
    await shot('6-back-home');
    step('done ' + innerWidth + 'x' + innerHeight);
})();
