"""Add a Darling action for local macOS application bundles in GNOME Files."""

from pathlib import Path
import sys

import gi

gi.require_version("Nautilus", "4.0")
from gi.repository import Gio, GLib, GObject, Nautilus


class DarlingMenuProvider(GObject.GObject, Nautilus.MenuProvider):
    def get_file_items(self, files):
        if len(files) != 1 or not files[0].is_directory():
            return []

        location = files[0].get_location().get_path()
        if location is None:
            return []
        bundle = Path(location)
        if bundle.suffix.lower() != ".app" or not (bundle / "Contents/Info.plist").is_file():
            return []

        russian = GLib.get_language_names()[0].split("_", 1)[0] == "ru"
        item = Nautilus.MenuItem(
            name="DarlingMenuProvider::Open",
            label="Открыть через Darling" if russian else "Open with Darling",
        )
        item.connect("activate", self.open_bundle, bundle)
        return [item]

    def open_bundle(self, _item, bundle):
        try:
            Gio.Subprocess.new(["/usr/bin/darling", "open", str(bundle)], Gio.SubprocessFlags.NONE)
        except GLib.Error as error:
            print(f"Darling: {error.message}", file=sys.stderr)
