#!/usr/bin/env python3
"""Choose the c1s desktop (Plasma Mobile, Phosh, VibeOS) without a terminal.

A front end to c1s-switch-de: it lists what that script offers and runs it,
which closes the current session and opens the chosen one.
"""

import subprocess
import sys

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, GLib, Gtk

SWITCH = "c1s-switch-de"

# c1s-switch-de target -> (title, description, icon)
KNOWN = {
    "plasma": ("Plasma Mobile", "Bureau KDE pour téléphone", "kde-symbolic"),
    "phosh": ("Phosh", "Shell GNOME mobile de Purism", "phone-symbolic"),
    "vibeos": ("VibeOS", "GNOME avec le lanceur et l'extension VibeOS", "video-display-symbolic"),
    "gnome-mobile": ("GNOME Shell mobile", "Branche mobile de GNOME Shell", "video-display-symbolic"),
    "lomiri": ("Lomiri", "Shell d'Ubuntu Touch", "phone-symbolic"),
    "sxmo": ("Sxmo", "Simple X Mobile : sway, menus et boutons", "utilities-terminal-symbolic"),
    "cutie": ("Cutie Shell", "Shell Qt de Droidian", "phone-symbolic"),
    "glacier": ("Glacier", "Nemo Mobile, l'équivalent libre de Sailfish", "phone-symbolic"),
}


def target_name(name):
    return "plasma" if name == "plasma-mobile" else name


def read_desktops():
    """Return (active targets, [targets]) from `c1s-switch-de list`."""
    out = subprocess.run([SWITCH, "list"], capture_output=True, text=True, check=True).stdout
    active, targets = set(), []
    for line in out.splitlines():
        line = line.strip()
        if line.startswith("DE actif"):
            active = {target_name(line.split(":", 1)[1].strip())}
        elif line.startswith("- "):
            name = target_name(line[2:].split()[0])
            if name not in targets:
                targets.append(name)
    return active, targets


class SwitcherWindow(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Bureau")
        self.set_default_size(360, 560)
        self.set_size_request(300, 360)

        self._toast = Adw.ToastOverlay()
        toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()
        refresh = Gtk.Button(icon_name="view-refresh-symbolic", tooltip_text="Actualiser")
        refresh.connect("clicked", lambda *_: self._reload())
        header.pack_start(refresh)
        toolbar.add_top_bar(header)
        self._toast.set_child(toolbar)
        self.set_content(self._toast)

        page = Adw.PreferencesPage()
        toolbar.set_content(page)

        self._group = Adw.PreferencesGroup(
            title="Environnement de bureau",
            description="La session en cours se ferme et le bureau choisi s'ouvre "
            "à sa place. Les applications ouvertes seront quittées.",
        )
        page.add(self._group)
        self._rows = []
        self._reload()

    def _reload(self):
        for row in self._rows:
            self._group.remove(row)
        self._rows = []
        try:
            active, targets = read_desktops()
        except (OSError, subprocess.CalledProcessError) as err:
            self._toast.add_toast(Adw.Toast(title=f"c1s-switch-de indisponible : {err}"))
            return

        for target in targets:
            title, desc, icon = KNOWN.get(target, (target, "", "video-display-symbolic"))
            row = Adw.ActionRow(title=title, subtitle=desc)
            row.add_prefix(Gtk.Image(icon_name=icon, pixel_size=32))
            if target in active:
                badge = Gtk.Label(label="Actif", valign=Gtk.Align.CENTER)
                badge.add_css_class("success")
                badge.add_css_class("heading")
                row.add_suffix(badge)
            else:
                button = Gtk.Button(label="Ouvrir", valign=Gtk.Align.CENTER)
                button.add_css_class("suggested-action")
                button.add_css_class("pill")
                button.connect("clicked", self._on_switch, target, title)
                row.add_suffix(button)
                row.set_activatable_widget(button)
            self._group.add(row)
            self._rows.append(row)

    def _on_switch(self, _button, target, title):
        dialog = Adw.AlertDialog(
            heading=f"Ouvrir {title} ?",
            body="La session actuelle va se fermer. Enregistre ton travail avant.",
        )
        dialog.add_response("cancel", "Annuler")
        dialog.add_response("switch", "Basculer")
        dialog.set_response_appearance("switch", Adw.ResponseAppearance.SUGGESTED)
        dialog.set_default_response("cancel")
        dialog.connect("response", self._on_response, target)
        dialog.present(self)

    def _on_response(self, _dialog, response, target):
        if response != "switch":
            return
        try:
            # c1s-switch-de re-runs itself through sudo (NOPASSWD rule) and hands
            # the switch to a transient unit, so it survives this session ending.
            proc = subprocess.run([SWITCH, target], capture_output=True, text=True, timeout=60)
        except (OSError, subprocess.TimeoutExpired) as err:
            self._toast.add_toast(Adw.Toast(title=f"Échec : {err}"))
            return
        if proc.returncode != 0:
            msg = (proc.stderr or proc.stdout).strip().splitlines()
            self._toast.add_toast(Adw.Toast(title=msg[-1] if msg else "Échec de la bascule", timeout=8))
        else:
            self._toast.add_toast(Adw.Toast(title="Bascule en cours…"))


class SwitcherApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id="org.mobile_nixos.c1s.DesktopSwitcher",
                         flags=Gio.ApplicationFlags.DEFAULT_FLAGS)

    def do_activate(self):
        win = self.props.active_window or SwitcherWindow(self)
        win.present()


if __name__ == "__main__":
    sys.exit(SwitcherApp().run(sys.argv))
