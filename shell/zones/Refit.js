// Pure geometry helpers for zone snapping and refitting floating windows
// when a monitor's logical work area changes (scale, resolution, rotation).

function pixelRect(area, rect, gap) {
    const innerX = area.x + gap;
    const innerY = area.y + gap;
    const innerW = Math.max(100, area.width - gap * 2);
    const innerH = Math.max(100, area.height - gap * 2);

    const x1 = rect.x;
    const y1 = rect.y;
    const x2 = Math.min(1, rect.x + rect.w);
    const y2 = Math.min(1, rect.y + rect.h);

    const leftPad = x1 > 0.001 ? Math.floor(gap / 2) : 0;
    const topPad = y1 > 0.001 ? Math.floor(gap / 2) : 0;
    const rightPad = x2 < 0.999 ? Math.ceil(gap / 2) : 0;
    const bottomPad = y2 < 0.999 ? Math.ceil(gap / 2) : 0;

    const px = Math.round(innerX + x1 * innerW) + leftPad;
    const py = Math.round(innerY + y1 * innerH) + topPad;
    const pr = Math.round(innerX + x2 * innerW) - rightPad;
    const pb = Math.round(innerY + y2 * innerH) - bottomPad;

    return {
        x: px,
        y: py,
        width: Math.max(100, pr - px),
        height: Math.max(100, pb - py)
    };
}

function rectMatches(a, b, tolerance) {
    const tol = tolerance === undefined ? 8 : tolerance;
    return Math.abs(a.x - b.x) <= tol
        && Math.abs(a.y - b.y) <= tol
        && Math.abs(a.width - b.width) <= tol
        && Math.abs(a.height - b.height) <= tol;
}

function candidateNorms(zones) {
    const list = [
        { x: 0, y: 0, w: 1, h: 1 },
        { x: 0, y: 0, w: 0.5, h: 1 },
        { x: 0.5, y: 0, w: 0.5, h: 1 },
        { x: 0, y: 0, w: 1, h: 0.5 },
        { x: 0, y: 0.5, w: 1, h: 0.5 }
    ];
    if (!zones || !zones.length) return list;
    for (let i = 0; i < zones.length; i++) {
        const a = zones[i];
        list.push({ x: a.x, y: a.y, w: a.w, h: a.h });
        for (let j = i + 1; j < zones.length; j++) {
            const b = zones[j];
            const minX = Math.min(a.x, b.x);
            const minY = Math.min(a.y, b.y);
            const maxX = Math.max(a.x + a.w, b.x + b.w);
            const maxY = Math.max(a.y + a.h, b.y + b.h);
            list.push({ x: minX, y: minY, w: maxX - minX, h: maxY - minY });
        }
    }
    return list;
}

function inferZone(localWin, oldArea, zones, gap) {
    const candidates = candidateNorms(zones);
    for (let i = 0; i < candidates.length; i++) {
        const norm = candidates[i];
        if (rectMatches(localWin, pixelRect(oldArea, norm, gap), 8))
            return norm;
    }
    return null;
}

function clampWindow(localWin, newArea, gap) {
    const workLeft = newArea.x;
    const workTop = newArea.y;
    const workRight = newArea.x + newArea.width;
    const workBottom = newArea.y + newArea.height;
    const innerLeft = workLeft + gap;
    const innerTop = workTop + gap;
    const maxW = Math.max(100, newArea.width - gap * 2);
    const maxH = Math.max(100, newArea.height - gap * 2);
    const innerRight = innerLeft + maxW;
    const innerBottom = innerTop + maxH;

    const overflowsX = localWin.width > maxW || localWin.x < workLeft || localWin.x + localWin.width > workRight;
    const overflowsY = localWin.height > maxH || localWin.y < workTop || localWin.y + localWin.height > workBottom;
    if (!overflowsX && !overflowsY) return null;

    const width = Math.round(Math.min(localWin.width, maxW));
    const height = Math.round(Math.min(localWin.height, maxH));
    const x = Math.round(overflowsX ? Math.max(innerLeft, Math.min(localWin.x, innerRight - width)) : localWin.x);
    const y = Math.round(overflowsY ? Math.max(innerTop, Math.min(localWin.y, innerBottom - height)) : localWin.y);
    if (x === localWin.x && y === localWin.y && width === localWin.width && height === localWin.height)
        return null;
    return { x: x, y: y, width: width, height: height };
}

function planRefit(outputName, windows, oldArea, newArea, trackedMap, zones, gap) {
    const moves = [];
    const trackedUpdates = {};
    const trackedRemovals = [];

    for (let i = 0; i < windows.length; i++) {
        const win = windows[i];
        if (!win || !win.address || !win.isFloating || win.isFullscreen || win.isPinned)
            continue;
        if (win.width <= 0 || win.height <= 0)
            continue;

        const localWin = {
            x: win.x - newArea.monX,
            y: win.y - newArea.monY,
            width: win.width,
            height: win.height
        };

        let norm = null;
        let detached = false;
        const tracked = trackedMap ? trackedMap[win.address] : null;
        if (tracked) {
            if (tracked.output === outputName && rectMatches(localWin, tracked.rect, 8)) {
                norm = tracked.norm;
            } else {
                // User manually moved/resized the window or moved it to another monitor.
                trackedRemovals.push(win.address);
                detached = tracked.output === outputName;
            }
        }
        if (!norm && !detached) {
            norm = inferZone(localWin, oldArea, zones, gap);
        }

        let target = null;
        if (norm) {
            target = pixelRect(newArea, norm, gap);
            trackedUpdates[win.address] = {
                output: outputName,
                norm: { x: norm.x, y: norm.y, w: norm.w, h: norm.h },
                rect: target
            };
        } else {
            target = clampWindow(localWin, newArea, gap);
        }

        if (target && (target.x !== localWin.x || target.y !== localWin.y
                || target.width !== localWin.width || target.height !== localWin.height)) {
            moves.push({
                address: win.address,
                x: Math.round(newArea.monX + target.x),
                y: Math.round(newArea.monY + target.y),
                width: Math.round(target.width),
                height: Math.round(target.height)
            });
        }
    }

    return {
        moves: moves,
        trackedUpdates: trackedUpdates,
        trackedRemovals: trackedRemovals
    };
}
