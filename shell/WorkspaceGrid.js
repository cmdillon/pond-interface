// Same signed coordinates as gridNeighbor in config/hypr/hyprland.lua.
// Row zero starts with the ordinary Super + number workspaces.
function column(id) {
    const n = (id - 1) % 1024
    return n >= 512 ? n - 1024 : n
}

function row(id) {
    const n = Math.floor((id - 1) / 1024)
    return n >= 512 ? n - 1024 : n
}

function cell(x, y) {
    if (x < -512 || x >= 512 || y < -512 || y >= 512) return 0
    return 1 + (x + 1024) % 1024 + ((y + 1024) % 1024) * 1024
}

function order(id) {
    return row(id) * 1024 + column(id)
}

function label(id) {
    if (!id) return ""
    const x = column(id), y = row(id)
    return y === 0 && x >= 0 ? String(id) : "(" + x + ", " + y + ")"
}

function trailingCell(active, workspaces, used) {
    const y = row(active.id)
    let x = column(active.id)
    for (const ws of workspaces)
        if (row(ws.id) === y) x = Math.max(x, column(ws.id))
    while (++x < 512) {
        const id = cell(x, y)
        if (!used[id]) return id
    }
    return 0
}
