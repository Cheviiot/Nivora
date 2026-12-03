"""Add a Darling action for local macOS application bundles in GNOME Files."""

from pathlib import Path
import sys

import gi

gi.require_version("Nautilus", "4.0")
from gi.repository import Gio, GLib, GObject, Nautilus


APP_BUNDLE_HANDLER = "/usr/share/applications/org.darlinghq.Darling.AppBundle.desktop"


class DarlingMenuProvider(GObject.GObject, Nautilus.MenuProvider):
    def get_file_items(self, files):
        if len(files) != 1 or not files[0].is_directory():
            return []

        location = files[0].get_location()
        path = location.get_path()
        if path is None or Path(path).suffix.lower() != ".app":
            return []
        info = location.resolve_relative_path("Contents/Info.plist")
        if info.query_file_type(Gio.FileQueryInfoFlags.NONE) != Gio.FileType.REGULAR:
            return []

        handler = Gio.DesktopAppInfo.new_from_filename(APP_BUNDLE_HANDLER)
        if handler is None:
            return []
        russian = GLib.get_language_names()[0].split("_", 1)[0] == "ru"
        item = Nautilus.MenuItem(
            name="DarlingMenuProvider::Open",
            label="Открыть через Darling" if russian else "Open with Darling",
        )
        item.connect("activate", self.open_bundle, handler, location)
        return [item]

    def open_bundle(self, _item, handler, location):
        try:
            handler.launch([location], None)
        except GLib.Error as error:
            print(f"Darling: {error.message}", file=sys.stderr)
