// Runs in WebKit's isolated client world. The remote files are never rewritten.
(() => {
    const viewport = 'width=device-width, initial-scale=1, minimum-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover';
    const head = document.head || document.documentElement;
    if (!head) return;
    const metas = document.querySelectorAll('meta[name="viewport" i]');
    if (metas.length) {
        metas.forEach(meta => { meta.content = viewport; });
    } else {
        const meta = document.createElement('meta');
        meta.name = 'viewport';
        meta.content = viewport;
        head.appendChild(meta);
    }
    const style = document.createElement('style');
    style.textContent = [
        'html, body { overflow-x: hidden !important; max-width: 100% !important; overscroll-behavior-x: none !important; }',
        'html, body, * { -webkit-touch-callout: none !important; -webkit-user-select: none !important;',
        'user-select: none !important; -webkit-user-drag: none !important; touch-action: pan-y !important; }',
        'img, picture, video, canvas { max-width: 100% !important; }',
        'img { pointer-events: none !important; }'
    ].join('\n');
    head.appendChild(style);
    const cancel = event => event.preventDefault();
    const options = {capture: true, passive: false};
    for (const name of ['gesturestart', 'gesturechange', 'gestureend', 'dblclick',
                        'contextmenu', 'selectstart', 'copy', 'dragstart', 'drop']) {
        document.addEventListener(name, cancel, options);
    }
    document.addEventListener('touchmove', event => {
        if (event.touches.length > 1) cancel(event);
    }, options);
})();
