import importlib.util
from pathlib import Path
import sys
from types import ModuleType, SimpleNamespace
import unittest
from unittest.mock import Mock, patch


EXTENSION = Path(__file__).resolve().parents[2] / "darling" / "nautilus-darling.py"


class DarlingMenuTest(unittest.TestCase):
    def setUp(self):
        self.desktop = Mock()
        self.desktop.new_from_filename.return_value = self.handler = Mock()
        self.menu_item = Mock()
        self.language_names = Mock(return_value=["ru_RU", "ru", "C"])
        self.location = Mock()
        self.location.get_path.return_value = "/Applications/Пример App.APP"
        self.info = self.location.resolve_relative_path.return_value
        self.info.query_file_type.return_value = "regular"
        self.file = Mock()
        self.file.is_directory.return_value = True
        self.file.get_location.return_value = self.location

        gi = ModuleType("gi")
        gi.require_version = Mock()
        repository = ModuleType("gi.repository")
        repository.Gio = SimpleNamespace(
            DesktopAppInfo=self.desktop,
            FileType=SimpleNamespace(REGULAR="regular"),
            FileQueryInfoFlags=SimpleNamespace(NONE=0),
        )
        repository.GLib = SimpleNamespace(get_language_names=self.language_names)
        repository.GObject = SimpleNamespace(GObject=type("GObject", (), {}))
        repository.Nautilus = SimpleNamespace(
            MenuItem=Mock(return_value=self.menu_item),
            MenuProvider=type("MenuProvider", (), {}),
        )
        spec = importlib.util.spec_from_file_location("nivora_darling", EXTENSION)
        module = importlib.util.module_from_spec(spec)
        with patch.dict(sys.modules, {"gi": gi, "gi.repository": repository}):
            spec.loader.exec_module(module)
        self.module = module
        self.provider = module.DarlingMenuProvider()

    def test_menu_launches_the_registered_handler_with_the_selected_file(self):
        menu = self.provider.get_file_items([self.file])

        self.assertEqual(menu, [self.menu_item])
        self.module.Nautilus.MenuItem.assert_called_once_with(
            name="DarlingMenuProvider::Open", label="Открыть через Darling"
        )
        self.location.resolve_relative_path.assert_called_once_with("Contents/Info.plist")
        self.desktop.new_from_filename.assert_called_once_with(
            "/usr/share/applications/org.darlinghq.Darling.AppBundle.desktop"
        )
        signal, activate, handler, location = self.menu_item.connect.call_args.args
        self.assertEqual(signal, "activate")
        activate(self.menu_item, handler, location)
        self.handler.launch.assert_called_once_with([self.location], None)

    def test_missing_or_unusable_bundles_have_no_menu_action(self):
        self.assertEqual(self.provider.get_file_items([self.file, self.file]), [])

        self.location.get_path.return_value = None
        self.assertEqual(self.provider.get_file_items([self.file]), [])
        self.location.resolve_relative_path.assert_not_called()

        self.location.get_path.return_value = "/Applications/Пример App.APP"
        self.info.query_file_type.return_value = "unknown"
        self.assertEqual(self.provider.get_file_items([self.file]), [])
        self.desktop.new_from_filename.assert_not_called()

        self.info.query_file_type.return_value = "regular"
        self.desktop.new_from_filename.return_value = None
        self.assertEqual(self.provider.get_file_items([self.file]), [])
