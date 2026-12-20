#!/usr/bin/env python3
from functools import cache
import json
import os
from pathlib import Path
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from kdl import atomic_write, get_properties, set_properties

CONFIG_HOME = Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config'))
INPUT = CONFIG_HOME / 'niri/cfg/input.kdl'
HYPR_INPUT_LUA = CONFIG_HOME / 'hypr/pond-input.lua'
HYPR_INPUT_JSON = CONFIG_HOME / 'pond-interface/hypr-input.json'
HYPR_ZOOM_LUA = CONFIG_HOME / 'hypr/pond-zoom.lua'
ZOOM_DEFAULTS = {'enabled': True, 'sensitivity': 100, 'maximum': 8, 'tracking': 'follow'}
IS_HYPRLAND = bool(os.environ.get('HYPRLAND_INSTANCE_SIGNATURE'))


@cache
def _qt():
    from PyQt6.QtCore import QDateTime, QLocale, QTimeZone
    return QDateTime, QTimeZone, QLocale('en_US')


def run(*args, timeout=15):
    p = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if p.returncode: raise RuntimeError(p.stderr.strip() or 'Could not change system settings')
    return p.stdout


# Each helper invocation is a fresh process. Share one XKB catalog within it.
@cache
def layouts():
    import xml.etree.ElementTree as ET
    result = {}
    for rules in ('evdev.xml', 'evdev.extras.xml'):
        for layout in ET.parse(f'/usr/share/X11/xkb/rules/{rules}').iterfind('layoutList/layout'):
            name = layout.findtext('configItem/name')
            if name == 'custom': continue
            result.setdefault(name, {'id': name, 'label': layout.findtext('configItem/description'),
                                     'listed': rules == 'evdev.xml'})
            for variant in layout.iterfind('variantList/variant'):
                identifier = f"{name}({variant.findtext('configItem/name')})"
                result[identifier] = {'id': identifier, 'label': variant.findtext('configItem/description')}
    return list(result.values())


def languages(names=()):
    result = [item for item in layouts() if item.get('listed') or item['id'] == 'us(colemak_dh)' or item['label'] in names]
    return sorted(result, key=lambda item: item['label'].casefold())


def _hypr_input_state():
    defaults = {
        'kb_layout': 'us', 'kb_variant': '',
        'pointers': {
            'mouse': {'speed': 0.25, 'scroll': 1.0, 'acceleration': False, 'natural': False},
            'touchpad': {'speed': 0.5, 'scroll': 1.0, 'acceleration': True, 'natural': True},
        }
    }
    try:
        saved = json.loads(HYPR_INPUT_JSON.read_text())
        if isinstance(saved, dict):
            defaults.update({k: v for k, v in saved.items() if k in ('kb_layout', 'kb_variant', 'zoom')})
            if isinstance(saved.get('pointers'), dict):
                for dev in ('mouse', 'touchpad'):
                    if isinstance(saved['pointers'].get(dev), dict):
                        defaults['pointers'][dev].update(saved['pointers'][dev])
    except OSError:
        pass
    return defaults


def _hypr_touchpad_names():
    try:
        devices = json.loads(run('hyprctl', '-j', 'devices'))
        return [m['name'] for m in (devices.get('mice') or []) if 'touchpad' in str(m.get('name', '')).lower()]
    except Exception:
        return []


def _write_hypr_input(state):
    atomic_write(HYPR_INPUT_JSON, json.dumps(state, indent=2) + '\n')
    m = state['pointers']['mouse']
    tp = state['pointers']['touchpad']
    m_sens = round(float(m['speed']) * 2 - 1, 2)
    m_accel = 'adaptive' if m['acceleration'] else 'flat'
    m_scroll = round(max(float(m['scroll']), 0.1), 2)
    tp_sens = round(float(tp['speed']) * 2 - 1, 2)
    tp_accel = 'adaptive' if tp['acceleration'] else 'flat'
    tp_scroll = round(max(float(tp['scroll']), 0.1), 2)
    device_blocks = []
    for tp_name in _hypr_touchpad_names():
        device_blocks.append(
            'hl.device({\n'
            f'    name = {json.dumps(tp_name)},\n'
            f'    sensitivity = {tp_sens},\n'
            f'    accel_profile = {json.dumps(tp_accel)},\n'
            f'    scroll_factor = {tp_scroll},\n'
            f'    natural_scroll = {"true" if tp["natural"] else "false"},\n'
            '})\n'
        )
    lua = (
        '-- Managed by Pond System Settings\n'
        'hl.config({\n'
        '    input = {\n'
        f'        kb_layout = {json.dumps(state["kb_layout"])},\n'
        f'        kb_variant = {json.dumps(state["kb_variant"])},\n'
        f'        sensitivity = {m_sens},\n'
        f'        accel_profile = {json.dumps(m_accel)},\n'
        f'        scroll_factor = {m_scroll},\n'
        f'        natural_scroll = {"true" if m["natural"] else "false"},\n'
        '        touchpad = {\n'
        f'            natural_scroll = {"true" if tp["natural"] else "false"},\n'
        f'            scroll_factor = {tp_scroll},\n'
        '        },\n'
        '    },\n'
        '})\n'
        + ''.join(device_blocks)
    )
    atomic_write(HYPR_INPUT_LUA, lua)
    run('hyprctl', 'eval', f'dofile({json.dumps(str(HYPR_INPUT_LUA))})')


def keyboard():
    if not IS_HYPRLAND:
        return json.loads(run('niri', 'msg', '-j', 'keyboard-layouts'))
    devices = json.loads(run('hyprctl', '-j', 'devices'))
    keyboards = devices.get('keyboards') or []
    main_kb = next((k for k in keyboards if k.get('main')), keyboards[0] if keyboards else None)
    if not main_kb:
        return {'names': ['English (US)'], 'current_idx': 0}
    labels = {item['id']: item['label'] for item in layouts()}
    codes = [c.strip() for c in str(main_kb.get('layout') or 'us').split(',') if c.strip()] or ['us']
    variants = [v.strip() for v in str(main_kb.get('variant') or '').split(',')]
    names = []
    for i, code in enumerate(codes):
        var = variants[i] if i < len(variants) else ''
        key = f'{code}({var})' if var else code
        names.append(labels.get(key) or labels.get(code) or main_kb.get('active_keymap') or code)
    idx = max(0, min(len(names) - 1, int(main_kb.get('active_layout_index') or 0)))
    return {'names': names, 'current_idx': idx}


def zone(identifier, now):
    _, QTimeZone, english = _qt()
    tz = QTimeZone(identifier.encode())
    offset = tz.offsetFromUtc(now)
    label = tz.displayName(now, QTimeZone.NameType.LongName, english)
    return {'id': identifier, 'label': label, 'minutes': offset // 60,
            'offset': f'GMT{"-" if offset < 0 else "+"}{abs(offset) // 3600:02}:{abs(offset) // 60 % 60:02}',
            'search': label + ' ' + tz.abbreviation(now)}


def timezones(current):
    QDateTime, QTimeZone, _ = _qt()
    with open('/usr/share/zoneinfo/zone.tab') as table:
        identifiers = sorted(line.split('\t')[2].strip() for line in table if not line.startswith('#'))
    now = QDateTime.currentDateTimeUtc()
    groups = {}
    for i in [current, 'UTC', *identifiers]:
        z = zone(i, now)
        groups.setdefault((z['label'], z['minutes'], QTimeZone(i.encode()).offsetFromUtc(now.addMonths(6))), z)
    labels = [z['label'] for z in groups.values()]
    for z in groups.values():
        if labels.count(z['label']) > 1: z['label'] += ' – ' + z['id'].rpartition('/')[2].replace('_', ' ')
    return sorted(groups.values(), key=lambda z: (z['minutes'], z['label']))


def pointer_settings(text, device):
    values = get_properties(text, ('input', device))
    return {'speed': (values.get('accel-speed', 0) + 1) / 2, 'scroll': values.get('scroll-factor', 1),
            'acceleration': values.get('accel-profile') != 'flat',
            'natural': 'natural-scroll' in values}


def status():
    QDateTime, QTimeZone, _ = _qt()
    ids = {item['label']: item['id'] for item in layouts()}
    names = keyboard()['names']
    timezone = bytes(QTimeZone.systemTimeZoneId()).decode()
    zoom = None
    if IS_HYPRLAND:
        state = _hypr_input_state()
        pointers = state['pointers']
        zoom = state.get('zoom', ZOOM_DEFAULTS)
    else:
        text = INPUT.read_text()
        pointers = {device: pointer_settings(text, device) for device in ('mouse', 'touchpad')}
    devices = subprocess.run(['udevadm', 'info', '--export-db', '--subsystem-match=input'], capture_output=True, text=True).stdout
    return {'selectedLanguages': [ids.get(name, name) for name in names], 'languageNames': names,
            'timezone': timezone, 'timezoneLabel': zone(timezone, QDateTime.currentDateTimeUtc())['label'],
            'pointers': pointers, 'zoom': zoom,
            'pointerDevice': 'touchpad' if 'ID_INPUT_TOUCHPAD=1' in devices else 'mouse'}


def load():
    result = status()
    return dict(result, languages=languages(result['languageNames']), timezones=timezones(result['timezone']))


def apply_languages(text, names):
    atomic_write(INPUT, text)
    run('niri', 'msg', 'action', 'load-config-file')
    for _ in range(30):
        if keyboard()['names'] == names: return
        time.sleep(.1)
    raise RuntimeError('Niri did not apply the keyboard languages')


def toggle_language(identifier):
    labels = {item['id']: item['label'] for item in layouts()}
    ids = {item['label']: item['id'] for item in layouts()}
    current = keyboard()
    unknown = [name for name in current['names'] if name not in ids]
    if unknown: raise ValueError('Unknown keyboard language: ' + unknown[0])
    if identifier not in labels: raise ValueError('Unknown keyboard language')
    chosen = [ids[name] for name in current['names']]
    if identifier in chosen: chosen.remove(identifier)
    else: chosen.append(identifier)
    if not chosen: raise ValueError('Keep at least one keyboard language')
    names = [labels[value] for value in chosen]
    layout, variant = zip(*(value.rstrip(')').partition('(')[::2] for value in chosen))
    if IS_HYPRLAND:
        state = _hypr_input_state()
        state['kb_layout'] = ','.join(layout)
        state['kb_variant'] = ','.join(variant)
        _write_hypr_input(state)
        active = current['names'][current['current_idx']]
        if active in names:
            run('hyprctl', 'switchxkblayout', 'all', str(names.index(active)))
        return status()
    previous = INPUT.read_text()
    try: apply_languages(set_properties(previous, ('input', 'keyboard', 'xkb'),
                                        {'layout': ','.join(layout), 'variant': ','.join(variant)}), names)
    except Exception:
        apply_languages(previous, current['names'])
        raise
    active = current['names'][current['current_idx']]
    if active in names: run('niri', 'msg', 'action', 'switch-layout', str(names.index(active)))
    return status()


def set_timezone(identifier):
    run('sudo', '-n', '/usr/bin/timedatectl', 'set-timezone', identifier)
    return status()


def set_zoom(key, value):
    if not IS_HYPRLAND:
        raise RuntimeError('Screen zoom requires Hyprland')
    state = _hypr_input_state()
    zoom = state.get('zoom', ZOOM_DEFAULTS).copy()
    if key not in ZOOM_DEFAULTS:
        raise ValueError('Unknown zoom option')
    zoom[key] = json.loads(value)
    if (type(zoom['enabled']) is not bool or zoom['sensitivity'] not in (25, 50, 75, 100, 150, 200)
            or zoom['maximum'] not in (2, 4, 8, 16, 40) or zoom['tracking'] not in ('follow', 'edge', 'center')):
        raise ValueError('Invalid zoom option')
    args = [zoom['enabled'], zoom['sensitivity'], zoom['maximum'], zoom['tracking']]
    call = 'pondConfigureZoom(' + ', '.join(map(json.dumps, args)) + ')'
    run('hyprctl', 'eval', call)
    # Keep zoom separate so changing it never reapplies keyboard or pointer settings.
    atomic_write(HYPR_ZOOM_LUA, '-- Managed by Pond System Settings\n' + call + '\n')
    HYPR_INPUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    atomic_write(HYPR_INPUT_JSON, json.dumps(dict(state, zoom=zoom), indent=2) + '\n')
    return {'zoom': zoom}


def set_mouse(pointers):
    pointers = json.loads(pointers)
    if IS_HYPRLAND:
        state = _hypr_input_state()
        for device in ('mouse', 'touchpad'):
            if device in pointers:
                state['pointers'][device].update(pointers[device])
        _write_hypr_input(state)
        return status()
    text = INPUT.read_text()
    for device in ('mouse', 'touchpad'):
        values = pointers[device]
        text = set_properties(text, ('input', device), {
            'accel-speed': round(values['speed'] * 2 - 1, 2), 'scroll-factor': round(max(values['scroll'], .1), 2),
            'accel-profile': 'adaptive' if values['acceleration'] else 'flat',
            'natural-scroll': values['natural']})
    atomic_write(INPUT, text)
    run('niri', 'msg', 'action', 'load-config-file')
    return status()


if __name__ == '__main__':
    try:
        action, *args = sys.argv[1:]
        print(json.dumps({'load': load, 'keyboard': toggle_language, 'timezone': set_timezone,
                          'mouse': set_mouse, 'zoom': set_zoom}[action](*args)))
    except Exception as error:
        print(json.dumps({'error': str(error)}))
        sys.exit(1)
