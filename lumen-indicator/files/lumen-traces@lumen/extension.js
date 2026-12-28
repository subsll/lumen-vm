import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import St from 'gi://St';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Dialog from 'resource:///org/gnome/shell/ui/dialog.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as ModalDialog from 'resource:///org/gnome/shell/ui/modalDialog.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

const FAILED = '/run/lumen/wipe-failed'; // left by lumen-wipe when the user folder is not clean

export default class LumenTraces extends Extension {
    enable() {
        this._button = new PanelMenu.Button(0.5, 'Traces');
        const box = new St.BoxLayout({style_class: 'panel-status-menu-box'});
        box.add_child(new St.Icon({
            icon_name: 'edit-clear-all-symbolic', style_class: 'system-status-icon'}));
        const label = new St.Label({text: 'Traces', y_align: Clutter.ActorAlign.CENTER});
        box.add_child(label);
        this._button.add_child(box);
        if (GLib.file_test(FAILED, GLib.FileTest.EXISTS)) {
            label.style_class = 'lumen-traces-failed';
            this._button.menu.addMenuItem(new PopupMenu.PopupMenuItem(
                'The user folder was not fully wiped.\nFor the reason, run as root:\n' +
                'journalctl -u lumen-wipe-home', {reactive: false}));
            this._button.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        }

        this._browsers = this._button.menu.addAction('Wipe browsers', () => this._confirm(
            'Wipe browsers?',
            'LibreWolf closes. Its cookies, logins, history, bookmarks and add-on settings are ' +
            'deleted for good, for both ProtonVPN and Tor.\n\n' +
            'Downloaded files stay. The add-ons come back at the next start.',
            'Wipe Browsers', () => this._wipeBrowsers()));
        this._home = this._button.menu.addAction('Wipe user folder', () => this._confirm(
            'Wipe user folder?',
            `Everything in ${GLib.get_home_dir()} is deleted for good: downloads, reports, stratum cases, ` +
            'exported cases, saved logins and API keys, browsers and settings.\n\n' +
            'Cases inside the Lumen app and the ProtonVPN connection stay.\n\n' +
            'You are asked for your password. Then all programs close and you return to the login screen.',
            'Wipe User Folder', () => this._wipeHome()));

        // Left of the network status, or else of the system menu.
        const right = Main.panel._rightBox.get_children();
        const area = Main.panel.statusArea;
        const at = right.indexOf((area['lumen-status@lumen'] ?? area.quickSettings)?.container);
        Main.panel.addToStatusArea(this.uuid, this._button, at < 0 ? 0 : at, 'right');
    }

    _confirm(title, description, label, action) {
        this._dialog?.destroy();
        const dialog = new ModalDialog.ModalDialog({destroyOnClose: true});
        this._dialog = dialog;
        dialog.connect('destroy', () => {
            if (this._dialog === dialog)
                this._dialog = null;
        });
        dialog.contentLayout.add_child(new Dialog.MessageDialogContent({title, description}));
        dialog.addButton({
            label: 'Cancel', action: () => dialog.close(), key: Clutter.KEY_Escape, default: true});
        dialog.addButton({
            label,
            action: () => {
                dialog.close();
                action();
            },
        });
        dialog.open();
    }

    _run(argv, item, done) {
        item.setSensitive(false);
        const proc = Gio.Subprocess.new(argv,
            Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_PIPE);
        proc.communicate_utf8_async(null, null, (_, result) => {
            const [, , err] = proc.communicate_utf8_finish(result);
            if (this._button)
                item.setSensitive(true);
            done(proc.get_successful(), err?.trim() ?? '');
        });
    }

    _wipeBrowsers() {
        this._run(['/usr/local/sbin/lumen-wipe', 'browsers'], this._browsers, (ok, err) => {
            if (ok)
                Main.notify('Browsers wiped', 'LibreWolf starts clean the next time you open it.');
            else
                Main.notifyError('The browsers were not fully wiped', err);
        });
    }

    // systemd asks for the password through GNOME's own dialog (see 50-lumen-traces.rules).
    // When it works, this session ends, so only a failure is reported here.
    _wipeHome() {
        this._run(['/usr/bin/systemctl', 'start', 'lumen-wipe-home.service'], this._home, (ok, err) => {
            if (!ok && err.includes('Job for')) {
                Main.notifyError('The user folder was not wiped',
                    'For the reason, run as root: journalctl -u lumen-wipe-home');
            }
        });
    }

    disable() {
        this._dialog?.destroy();
        this._button.destroy();
        this._dialog = this._button = this._browsers = this._home = null;
    }
}
