#!/usr/bin/env python3
import ctypes
import json
import os
from pathlib import Path
import re
import sys
import textwrap

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from control import keyboard, layouts, run
from kdl import atomic_write, insert_child, nodes, tokens

BINDS = Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config')) / 'niri/cfg/keybinds.kdl'
SHELL = BINDS.parent.parent / 'shell/config.kdl'
DEFAULTS = Path('/etc/skel/.config/niri/cfg/keybinds.kdl')
NAVIGATION = {'focus-column-left', 'focus-column-right', 'focus-window-or-workspace-up', 'focus-window-or-workspace-down',
              'move-column-left', 'move-column-right', 'move-window-up-or-to-workspace-up', 'move-window-down-or-to-workspace-down',
              'move-column-to-monitor-left', 'move-column-to-monitor-right', 'move-column-to-monitor-up', 'move-column-to-monitor-down',
              'focus-monitor-left', 'focus-monitor-right', 'focus-monitor-up', 'focus-monitor-down',
              'focus-workspace', 'move-column-to-workspace'}
MODIFIERS = {'mod': 'Mod', 'super': 'Mod', 'win': 'Mod', 'ctrl': 'Ctrl', 'control': 'Ctrl', 'shift': 'Shift', 'alt': 'Alt'}


class RuleNames(ctypes.Structure):
    _fields_ = [(name, ctypes.c_char_p) for name in ('rules', 'model', 'layout', 'variant', 'options')]


def key_names():
    ids = {item['label']: item['id'] for item in layouts()}
    state = keyboard()
    chosen = [ids.get(name, 'us') for name in state['names']]
    layout, variant = zip(*(value.rstrip(')').partition('(')[::2] for value in chosen))
    xkb = ctypes.CDLL('libxkbcommon.so.0')
    xkb.xkb_context_new.restype = xkb.xkb_keymap_new_from_names.restype = ctypes.c_void_p
    xkb.xkb_keymap_new_from_names.argtypes = [ctypes.c_void_p, ctypes.POINTER(RuleNames), ctypes.c_int]
    symbols = ctypes.POINTER(ctypes.c_uint32)
    xkb.xkb_keymap_key_get_syms_by_level.argtypes = [ctypes.c_void_p] + [ctypes.c_uint32] * 3 + [ctypes.POINTER(symbols)]
    rules = RuleNames(layout=','.join(layout).encode(), variant=','.join(variant).encode())
    keymap = xkb.xkb_keymap_new_from_names(xkb.xkb_context_new(0), ctypes.byref(rules), 0)
    if not keymap: raise RuntimeError('Could not read the keyboard layout')
    current = state['current_idx']
    result = {}
    for code in range(8, 256):
        found = []
        for index in [current] + [i for i in range(len(chosen)) if i != current]:
            pointer = symbols()
            if xkb.xkb_keymap_key_get_syms_by_level(keymap, code, index, 0, ctypes.byref(pointer)) == 1: found.append(pointer[0])
        if not found: continue
        buffer = ctypes.create_string_buffer(64)
        xkb.xkb_keysym_get_name(next((s for s in found if 0x20 < s < 0x7f), found[0]), buffer, 64)
        name = buffer.value.decode()
        side = name[:-2].lower() if name.endswith(('_L', '_R')) else ''
        result[code] = MODIFIERS.get(side, name.upper() if len(name) == 1 else name)
    return result


def parse(text):
    ts = tokens(text)
    block = next((n for n in nodes(ts) if ts[n[0]][0] == 'binds' and n[2] is not None), None)
    if block is None: return ts, None, []
    headings = [(m.start(), m.group(1)) for m in re.finditer(r'^[ \t]*// ─{3} (.+?) ─{3}[ \t]*$', text, re.M)]
    result = []
    for first, last, opening, closing in nodes(ts, block[2] + 1, block[3], skipped=True):
        if opening is None: continue
        *modifiers, trigger = ts[first][0].split('+')
        if re.match('wheel|mouse|touchpad', trigger, re.I): continue
        title = next((json.loads(ts[i + 1][0]) for i in range(first, opening) if ts[i][0] == 'hotkey-overlay-title='), None)
        action = [t[0].strip('"') for t in ts[opening + 1:closing] if t[0] not in (';', '\n')]
        if not action: continue
        section = next((name for start, name in reversed(headings) if start < ts[first][1]), None)
        bound = ts[first - 1][0] != '/-'
        result.append({'first': first, 'last': last, 'section': section, 'title': title, 'action': action,
                       'listed': section is not None and action[0] not in NAVIGATION,
                       'label': title or ' '.join([action[0].replace('-', ' ').capitalize()] + action[1:]),
                       'keys': [MODIFIERS.get(m.lower(), m) for m in modifiers] + [trigger] if bound else []})
    return ts, block, result


def signature(keys):
    return frozenset(key.lower() for key in keys[:-1]), keys[-1].lower()


def save(text):
    previous = BINDS.read_text()
    atomic_write(BINDS, text)
    try: run('niri', 'validate')
    except Exception:
        atomic_write(BINDS, previous)
        raise RuntimeError('Niri rejected the keybinds')
    run('niri', 'msg', 'action', 'load-config-file')


def merged(text):
    ts, block, own = parse(text)
    shell_text = SHELL.read_text() if SHELL.exists() else ''
    shell_ts, _, shell = parse(shell_text)
    taken = {signature(b['keys']) for b in own if b['keys']}
    items = []
    for bind in shell:
        if not bind['keys']: continue
        first = bind['first']
        node = bind['title'] and next((b for b in sorted(own, key=lambda b: not b['keys']) if b['action'] == bind['action']), None)
        items.append({'section': 'Shell', 'label': bind['label'], 'listed': bool(bind['title']), 'node': node or None,
                      'default': bind['keys'], 'token': shell_ts[first][0], 'width': shell_ts[first + 1][1] - shell_ts[first][1] - 1,
                      'rest': shell_text[shell_ts[first + 1][1]:shell_ts[bind['last'] - 1][2]],
                      'keys': node['keys'] if node and node['keys'] else [] if signature(bind['keys']) in taken else bind['keys']})
    used = [item['node'] for item in items]
    items += [dict(b, node=b) for b in own if b['action'] != ['spawn'] and b not in used]
    return ts, block, own, items


IS_HYPRLAND = bool(os.environ.get('HYPRLAND_INSTANCE_SIGNATURE'))
HYPR_MODMASK = ((64, 'Mod'), (4, 'Ctrl'), (1, 'Shift'), (8, 'Alt'))


HYPR_KNOWN_BINDS = {
    (('Mod',), 'Return'): ('Applications', 'Open Terminal (Kitty)'),
    (('Mod',), 'E'): ('Applications', 'Open File Manager (Nautilus)'),
    (('Mod',), 'I'): ('Applications', 'Open Default Web Browser'),
    (('Mod',), 'Space'): ('Shell', 'Open Launcher (Vicinae)'),
    (('Mod',), 'V'): ('Shell', 'Open Clipboard History'),
    (('Mod',), 'B'): ('Shell', 'Toggle Floating Sidebar'),
    (('Mod', 'Shift'), 'B'): ('Shell', 'Expand / Collapse Sidebar'),
    (('Mod', 'Alt'), 'B'): ('Shell', 'Toggle Sidebar Edge Auto-Reveal'),
    (('Mod',), 'comma'): ('Shell', 'Toggle Pond Settings'),
    (('Mod',), 'L'): ('Shell', 'Lock Screen'),
    (('Mod',), 'K'): ('Shell', 'Switch Keyboard Language'),
    ((), 'XF86AudioRaiseVolume'): ('Media & Brightness', 'Increase Volume'),
    ((), 'XF86AudioLowerVolume'): ('Media & Brightness', 'Decrease Volume'),
    ((), 'XF86AudioMute'): ('Media & Brightness', 'Toggle Audio Mute'),
    ((), 'XF86AudioMicMute'): ('Media & Brightness', 'Toggle Microphone Mute'),
    ((), 'XF86AudioNext'): ('Media & Brightness', 'Next Track'),
    ((), 'XF86AudioPrev'): ('Media & Brightness', 'Previous Track'),
    ((), 'XF86AudioPlay'): ('Media & Brightness', 'Play / Pause'),
    ((), 'XF86AudioPause'): ('Media & Brightness', 'Play / Pause'),
    ((), 'XF86MonBrightnessUp'): ('Media & Brightness', 'Increase Brightness'),
    ((), 'XF86MonBrightnessDown'): ('Media & Brightness', 'Decrease Brightness'),
    (('Mod',), 'O'): ('Overview', 'Spatial Workspace Overview'),
    (('Mod', 'Shift'), 'O'): ('Overview', 'Classic Window Overview'),
    (('Alt',), 'Tab'): ('Overview', 'Switch Window (Next)'),
    (('Shift', 'Alt'), 'Tab'): ('Overview', 'Switch Window (Previous)'),
    (('Mod',), 'Z'): ('Zones', 'Open Zone Picker / Visual Editor'),
    (('Mod', 'Shift'), 'Z'): ('Zones', 'Cycle Zone Layout'),
    (('Mod', 'Alt'), 'F'): ('Zones', 'Snap Window Full Work Area'),
    (('Mod', 'Alt'), 'Left'): ('Zones', 'Snap Window Left Half'),
    (('Mod', 'Alt'), 'Right'): ('Zones', 'Snap Window Right Half'),
    (('Mod', 'Alt'), 'Up'): ('Zones', 'Snap Window Top Half'),
    (('Mod', 'Alt'), 'Down'): ('Zones', 'Snap Window Bottom Half'),
    (('Mod',), 'Q'): ('Windows', 'Close Window'),
    (('Mod',), 'T'): ('Windows', 'Toggle Floating'),
    (('Mod',), 'F'): ('Windows', 'Toggle Fullscreen'),
    (('Mod',), 'C'): ('Windows', 'Center Window'),
    (('Mod',), 'Left'): ('Windows', 'Focus Window Left'),
    (('Mod',), 'Right'): ('Windows', 'Focus Window Right'),
    (('Mod',), 'Up'): ('Windows', 'Focus Window Up'),
    (('Mod',), 'Down'): ('Windows', 'Focus Window Down'),
    (('Mod',), 'mouse:272'): ('Windows', 'Move Window (Drag)'),
    (('Mod',), 'mouse:273'): ('Windows', 'Resize Window (Drag)'),
    (('Mod', 'Ctrl'), 'Left'): ('Workspaces', 'Switch to Workspace on the Left'),
    (('Mod', 'Ctrl'), 'Right'): ('Workspaces', 'Switch to Workspace on the Right'),
    (('Mod', 'Ctrl'), 'Up'): ('Workspaces', 'Switch to Workspace Above'),
    (('Mod', 'Ctrl'), 'Down'): ('Workspaces', 'Switch to Workspace Below'),
    (('Mod',), 'Tab'): ('Workspaces', 'Previous Workspace'),
    (('Mod',), 'mouse_down'): ('Workspaces', 'Next Workspace (Scroll Down)'),
    (('Mod',), 'mouse_up'): ('Workspaces', 'Previous Workspace (Scroll Up)'),
    (('Mod',), 'S'): ('Capture', 'Open Pond Capture Bar'),
    (('Mod', 'Shift'), 'S'): ('Capture', 'Quick Region Screenshot'),
    (('Mod', 'Alt'), 'S'): ('Capture', 'Screenshot & Annotate Active Monitor'),
    (('Mod', 'Shift'), 'R'): ('Capture', 'Record Screen Region (Toggle)'),
    (('Mod', 'Alt'), 'R'): ('Capture', 'Record Active Monitor (Toggle)'),
    (('Mod', 'Shift'), 'C'): ('Capture', 'Pick Color to Clipboard'),
    (('Mod',), 'X'): ('Session', 'Toggle Power Menu'),
    (('Ctrl', 'Alt'), 'Delete'): ('Session', 'Exit Hyprland'),
    (('Mod', 'Shift'), 'P'): ('Session', 'Power Off Monitors'),
}

HYPR_WORKSPACE_BINDS = {
    ('Mod',): 'Switch to Workspace',
    ('Mod', 'Ctrl'): 'Move Window to Workspace and Follow',
    ('Mod', 'Shift'): 'Move Window to Workspace (Stay Here)',
}
WORKSPACE_DIGITS = set('123456789')
HYPR_SECTION_ORDER = ['Applications', 'Shell', 'Overview', 'Zones', 'Windows', 'Workspaces', 'Media & Brightness', 'Capture', 'Session', 'Hyprland']
GUIDE_BIND = 'Shell: Show System Shortcuts'


def guide_gesture(raw):
    """The guide handles the Ctrl sequence itself, outside Hyprland's bind list."""
    if (any(b.get('description') == GUIDE_BIND for b in raw)
            and any(b.get('non_consuming') and b.get('description') == 'pond-shortcut-guide: dismiss' for b in raw)):
        return {'label': 'Show Application Shortcuts', 'keys': ['Ctrl', 'Ctrl'], 'tapHold': True}


def _hypr_load():
    raw = json.loads(run('hyprctl', '-j', 'binds'))
    gesture = guide_gesture(raw)
    binds = []
    seen = set()
    workspace_keys = {mods: {} for mods in HYPR_WORKSPACE_BINDS}
    for idx, b in enumerate(raw):
        # Passive listeners must not appear as shortcuts or shadow real bindings.
        if b.get('non_consuming') and b.get('description') == 'pond-shortcut-guide: dismiss':
            continue
        key = str(b.get('key') or '')
        if not key:
            continue
        mask = int(b.get('modmask') or 0)
        mods = tuple(label for bit, label in HYPR_MODMASK if mask & bit)
        if (mods, key) in seen:
            continue
        seen.add((mods, key))

        desc = str(b.get('description') or '').strip()
        if desc == GUIDE_BIND and gesture:
            section, label = desc.split(': ', 1)
            binds.append({'id': len(raw), 'section': section, **gesture})
            gesture = None
        elif desc and not desc.startswith('HL.Dispatcher('):
            section, label = 'Hyprland', desc
        elif (mods, key) in HYPR_KNOWN_BINDS:
            section, label = HYPR_KNOWN_BINDS[(mods, key)]
        elif mods == ('Mod', 'Alt') and key.isdigit():
            section, label = 'Zones', f'Snap Window to Zone {key}'
        elif mods in workspace_keys and key in WORKSPACE_DIGITS:
            workspace_keys[mods][key] = idx
            continue
        else:
            section, label = 'Hyprland', 'Custom Shortcut'
        display_mods = [m for m in ('Mod', 'Ctrl', 'Alt', 'Shift') if m in mods]
        binds.append({'id': idx, 'section': section, 'label': label, 'keys': display_mods + [key]})

    for mods, digits in workspace_keys.items():
        # Show individual keys if any numbers are missing or reassigned.
        if digits.keys() == WORKSPACE_DIGITS:
            digits = {'1–9': min(digits.values())}
        for key, idx in digits.items():
            binds.append({'id': idx, 'section': 'Workspaces', 'label': HYPR_WORKSPACE_BINDS[mods], 'keys': [*mods, key]})
    binds.sort(key=lambda item: (HYPR_SECTION_ORDER.index(item['section']) if item['section'] in HYPR_SECTION_ORDER else 99, item['id']))
    return {'binds': binds, 'names': key_names()}


def load():
    if IS_HYPRLAND:
        return _hypr_load()
    items = merged(BINDS.read_text())[3]
    order = {}
    for item in items: order.setdefault(item['section'], len(order))
    listed = sorted((pair for pair in enumerate(items) if pair[1]['listed']), key=lambda pair: order[pair[1]['section']])
    return {'binds': [{'id': index, **{key: item[key] for key in ('section', 'label', 'keys')}} for index, item in listed], 'names': key_names()}


def bind(identifier, combo, force=''):
    if IS_HYPRLAND:
        raise RuntimeError('Edit Hyprland keybinds in ~/.config/hypr/hyprland.lua')
    if not re.fullmatch(r'(\w+\+)*\w+', combo): raise ValueError('Invalid shortcut')
    text = BINDS.read_text()
    ts, block, own, items = merged(text)
    target = items[int(identifier)]
    wanted = signature(combo.split('+'))
    other = next((b for b in items if b is not target and b['keys'] and signature(b['keys']) == wanted), None)
    if other and not force: return {'conflict': other['label']}
    edits, added = [], []

    def rekey(node, value):
        first = node['first']
        start = ts[first - 1][1] if ts[first - 1][0] == '/-' else ts[first][1]
        end = ts[first + 1][1]
        edits.append((start, end, value.ljust(end - start - 1) + ' '))

    moved = [target['node']]
    if target['node']: rekey(target['node'], combo)
    elif signature(target['default']) != wanted: added.append(combo.ljust(target['width']) + ' ' + target['rest'])
    if other and other['node'] and other['node']['keys']:
        moved.append(other['node'])
        rekey(other['node'], '/- ' + ts[other['node']['first']][0])
    before = {signature(b['keys']) for b in own if b['keys']}
    after = {signature(b['keys']) for b in own if b['keys'] and b not in moved} | {wanted}
    for item in items:
        if 'default' not in item or not item['listed']: continue
        default = signature(item['default'])
        if default not in after and (item is target or default in before):
            added.append(item['token'].ljust(item['width']) + ' hotkey-overlay-title=null { spawn; }')
    for node in own:
        if node['action'] == ['spawn'] and node['keys'] and signature(node['keys']) == wanted:
            first, last = node['first'], node['last']
            whole = ts[first - 1][0] == ts[last][0] == '\n'
            edits.append((ts[first - 1][1], ts[last][1], '') if whole else (ts[first][1], ts[last - 1][2], ''))
    body = ''.join(line + '\n' for line in added)
    if body and block: text = insert_child(text, ts[block[3]][1], body)
    elif body: text = insert_child(text, None, 'binds {\n' + textwrap.indent(body, '    ') + '}\n')
    for start, end, value in sorted(edits, reverse=True):
        text = text[:start] + value + text[end:]
    save(text)
    return load()


def reset():
    if IS_HYPRLAND:
        raise RuntimeError('Reset Hyprland keybinds in ~/.config/hypr/hyprland.lua')
    save(DEFAULTS.read_text())
    return load()


if __name__ == '__main__':
    try:
        action, *args = sys.argv[1:]
        print(json.dumps({'load': load, 'bind': bind, 'reset': reset}[action](*args)))
    except Exception as error:
        print(json.dumps({'error': str(error)}))
        sys.exit(1)
