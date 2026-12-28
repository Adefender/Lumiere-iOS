// Injected into the Lumière web UI before the app bundle (see main.js).
//
// The UI's useShell() looks for `window.chrome.webview`, the WebView2 IPC that stremio-shell-ng offers on Windows.
// This is the same shape on top of WebKit's message handler, so the UI switches to ShellVideo and drives the native
// mpv, without any change to the UI. phone() is the same as in the Android app's android-shell.js.
(function () {
    'use strict';
    var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.shell;
    if (!handler) return;
    var native = { postMessage: function (message) { handler.postMessage(message); } };

    var listeners = [];
    window.chrome = window.chrome || {};
    window.chrome.webview = {
        postMessage: function (message) {
            native.postMessage(typeof message === 'string' ? message : JSON.stringify(message));
        },
        addEventListener: function (type, listener) {
            if (type === 'message' && typeof listener === 'function') listeners.push(listener);
        },
        removeEventListener: function (type, listener) {
            listeners = listeners.filter(function (l) { return l !== listener; });
        },
    };

    // Called by the app with a JSON string.
    window.__shellDispatch = function (data) {
        listeners.slice().forEach(function (listener) {
            try { listener({ data: data }); } catch (e) { console.error('Shell listener', e); }
        });
    };

    function describe(value) {
        if (value instanceof Error) return value.message + ' ' + value.stack;
        try { return typeof value === 'object' ? JSON.stringify(value) : value; } catch (e) { return value; }
    }

    // Errors of the page belong in the log a tester shares.
    function log(text) {
        native.postMessage(JSON.stringify({ id: 0, type: 6, args: ['log', String(text).slice(0, 1000)] }));
    }
    var consoleError = console.error;
    console.error = function () {
        log('error: ' + Array.prototype.map.call(arguments, describe).join(' '));
        consoleError.apply(console, arguments);
    };
    window.addEventListener('error', function (event) { log('uncaught: ' + (event.message || 'failed to load ' + (event.target && event.target.src))); }, true);
    window.addEventListener('unhandledrejection', function (event) { log('unhandled: ' + (event.reason && event.reason.stack || event.reason)); });

    phone();

    // ---- Touch in the player ----------------------------------------------------------
    // The page's player is made for a mouse: a click pauses. On the phone a tap shows or hides the
    // controls, a double tap seeks (pauses in the middle), sliding up or down changes brightness (left)
    // or volume (right), and holding plays at 2x, which is the page's own.
    function phone() {
        var TAP_MS = 300, DOUBLE_MS = 280, SLOP = 12, EDGE = 0.1;
        var touch = null, lastTap = null, tapTimer = null;

        function invoke() {
            native.postMessage(JSON.stringify({ id: 0, type: 6, args: Array.prototype.slice.call(arguments) }));
        }
        function onVideo(target) {
            return location.hash.indexOf('#/player') === 0 && target.closest &&
                target.closest('[class*="player-container"]') !== null &&
                target.closest('[class*="video-layer"], [class*="buffering-layer"], [class*="background-layer"]') !== null;
        }
        function mouse(target, type, extra) {
            var options = { bubbles: true, cancelable: true, view: window, button: 0 };
            for (var key in extra) options[key] = extra[key];
            target.dispatchEvent(new MouseEvent(type, options));
        }
        function release() {
            if (touch && touch.pressed) mouse(touch.target, 'mouseup');
            if (touch) touch.pressed = false;
        }
        function toggleControls(target, wereHidden) {
            if (!target.isConnected) return;
            if (wereHidden) mouse(target, 'mousemove');
            // React turns this into the player's mouse leave, which hides them.
            else mouse(target, 'mouseout', { relatedTarget: null });
        }

        window.addEventListener('touchstart', function (event) {
            if (event.touches.length !== 1) { release(); touch = null; return; }
            if (!onVideo(event.target)) { touch = null; return; }
            var point = event.touches[0];
            var player = event.target.closest('[class*="player-container"]');
            touch = {
                target: event.target, x: point.clientX, y: point.clientY, at: Date.now(), moved: false, slide: null, pressed: true,
                hidden: /overlayHidden/.test(player.className),
            };
            // Closes open menus and starts the hold for 2x.
            mouse(event.target, 'mousedown');
        }, { capture: true, passive: true });

        window.addEventListener('touchmove', function (event) {
            if (!touch) return;
            event.preventDefault();
            var point = event.touches[0];
            var dx = point.clientX - touch.x, dy = point.clientY - touch.y;
            if (!touch.moved && Math.max(Math.abs(dx), Math.abs(dy)) > SLOP) {
                touch.moved = true;
                var held = Date.now() - touch.at > 400;
                if (!held) release();
                // Slides from the very top or bottom are iOS's own.
                var inside = touch.y > innerHeight * EDGE && touch.y < innerHeight * (1 - EDGE);
                if (!held && inside && Math.abs(dy) > Math.abs(dx)) {
                    touch.slide = touch.x < innerWidth / 2 ? 'brightness' : 'volume';
                    touch.y = point.clientY;
                    dy = 0;
                    invoke('phone-slide', touch.slide, 'start');
                }
            }
            // A slide over 70% of the height covers the whole range.
            if (touch.slide) invoke('phone-slide', touch.slide, 'move', -dy / (innerHeight * 0.7));
        }, { capture: true, passive: false });

        window.addEventListener('touchend', function (event) {
            if (!touch) return;
            // No click follows, so the page doesn't pause.
            event.preventDefault();
            var ended = touch;
            release();
            touch = null;
            if (ended.slide) return invoke('phone-slide', ended.slide, 'end');
            if (ended.moved || Date.now() - ended.at > TAP_MS) return;
            var part = ended.x / innerWidth;
            var side = part < 0.35 ? 'back' : part > 0.65 ? 'forward' : 'middle';
            if (lastTap && Date.now() - lastTap.at < DOUBLE_MS && lastTap.side === side) {
                clearTimeout(tapTimer);
                // Further taps at the sides keep seeking.
                lastTap = side === 'middle' ? null : { at: Date.now() + 250, side: side };
                return invoke('phone-double-tap', side);
            }
            lastTap = { at: Date.now(), side: side };
            clearTimeout(tapTimer);
            tapTimer = setTimeout(function () { toggleControls(ended.target, ended.hidden); }, DOUBLE_MS);
        }, { capture: true, passive: false });

        window.addEventListener('touchcancel', function () {
            if (touch && touch.slide) invoke('phone-slide', touch.slide, 'end');
            release();
            touch = null;
        }, true);
        // Holding would open the desktop's right-click menu.
        window.addEventListener('contextmenu', function (event) {
            if (onVideo(event.target)) { event.preventDefault(); event.stopPropagation(); }
        }, true);
    }
})();
