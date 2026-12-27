import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import St from 'gi://St';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

const FILE = '/run/lumen/indicator';
const MAX_AGE = 20; // seconds; older means the watcher stopped
const ON = 'network-vpn-symbolic';
const OFF = 'network-vpn-disabled-symbolic';
const STATES = {
    'vpn': ['VPN on', ON, 'lumen-ok', 'Connected through ProtonVPN.'],
    'tor': ['Tor on', ON, 'lumen-tor', 'Connected through Tor. ProtonVPN is off.'],
    'locked': ['VPN off', OFF, 'lumen-locked',
        'The network is locked, so nothing can leave.'],
    'vpn-down': ['VPN down', OFF, 'lumen-bad',
        'ProtonVPN stopped responding. Nothing can leave.'],
    'tor-down': ['Tor down', OFF, 'lumen-bad',
        'Tor is not connected. Nothing can leave.'],
    'to-vpn': ['VPN …', OFF, 'lumen-locked', 'Connecting to ProtonVPN. Nothing can leave yet.'],
    'to-tor': ['Tor …', OFF, 'lumen-locked',
        'Connecting to Tor. Nothing can leave yet.\nThis can take up to 3 minutes.'],
    'unknown': ['VPN ?', OFF, 'lumen-bad',
        'The status could not be read.\nCheck with: lumen status'],
};

function firstWords(path) {
    const [, bytes] = GLib.file_get_contents(path);
    return new TextDecoder().decode(bytes).trim().split(/\s+/);
}

function readState() {
    try {
        const [state, written] = firstWords(FILE);
        const age = Number(firstWords('/proc/uptime')[0]) - Number(written);
        return Object.hasOwn(STATES, state) && age < MAX_AGE ? state : 'unknown';
    } catch {
        return 'unknown';
    }
}

export default class LumenStatus extends Extension {
    enable() {
        this._button = new PanelMenu.Button(0.5, 'Lumen network status');
        const box = new St.BoxLayout({style_class: 'panel-status-menu-box'});
        this._icon = new St.Icon({style_class: 'system-status-icon'});
        this._label = new St.Label({y_align: Clutter.ActorAlign.CENTER});
        box.add_child(this._icon);
        box.add_child(this._label);
        this._button.add_child(box);
        this._info = new PopupMenu.PopupMenuItem('', {reactive: false});
        this._button.menu.addMenuItem(this._info);
        this._button.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        this._items = {};
        for (const [mode, name] of [['vpn', 'ProtonVPN'], ['tor', 'Tor']]) {
            this._items[mode] = new PopupMenu.PopupMenuItem(name);
            this._items[mode].connect('activate', () => this._switch(mode, name));
            this._button.menu.addMenuItem(this._items[mode]);
        }
        this._button.menu.addMenuItem(new PopupMenu.PopupMenuItem(
            'Switching closes your browsers and OSINT tools.', {reactive: false}));

        // Directly left of the system menu that holds the sound icon.
        const right = Main.panel._rightBox.get_children();
        const at = right.indexOf(Main.panel.statusArea.quickSettings?.container);
        Main.panel.addToStatusArea(this.uuid, this._button, at < 0 ? 0 : at, 'right');

        this._state = null;
        this._update();
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 2, () => {
            this._update();
            return GLib.SOURCE_CONTINUE;
        });
    }

    _update() {
        const state = readState();
        if (state === this._state)
            return;
        this._state = state;
        const [text, icon, style, info] = STATES[state];
        this._label.text = text;
        this._icon.icon_name = icon;
        this._icon.style_class = `system-status-icon ${style}`;
        this._label.style_class = style;
        this._info.label.text = info;
        this._button.accessible_name = text;
        for (const [mode, item] of Object.entries(this._items)) {
            item.setOrnament(state === mode ? PopupMenu.Ornament.CHECK : PopupMenu.Ornament.NONE);
            item.setSensitive(state !== mode && !state.startsWith('to-'));
        }
    }

    // systemd asks for the password through GNOME's own dialog (see 50-lumen-mode.rules).
    _switch(mode, name) {
        const proc = Gio.Subprocess.new(
            ['/usr/bin/systemctl', 'start', `lumen-mode@${mode}.service`],
            Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_PIPE);
        proc.communicate_utf8_async(null, null, (_, result) => {
            const [, , err] = proc.communicate_utf8_finish(result);
            // "Job for ..." means the switch ran and failed; anything else is a cancelled password.
            if (!proc.get_successful() && err?.includes('Job for')) {
                Main.notifyError(`Could not switch to ${name}`,
                    `For the reason, run in a terminal: lumen mode ${mode}`);
            }
        });
    }

    disable() {
        GLib.source_remove(this._timer);
        this._button.destroy();
        this._timer = this._button = this._icon = this._label = this._info = this._items = this._state = null;
    }
}
