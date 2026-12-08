import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("installer", Path(__file__).resolve().parents[1] / "tools/install.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.source = self.root / "mod"
        self.game = self.root / "game"
        (self.source / "autobattle").mkdir(parents=True)
        (self.source / "autobattle/init.lua").write_text("return {}\n")
        self.game.mkdir()
        (self.game / "game.lua").write_text("Game = {}\n")
        self.original = b"print('game')\r\n"
        (self.game / "main.lua").write_bytes(self.original)

    def test_installs_loader_and_modules(self):
        installer.install(self.game, self.source)
        self.assertTrue((self.game / "autobattle/init.lua").is_file())
        self.assertIn(b'require("autobattle.init").install()\r\n', (self.game / "main.lua").read_bytes())
        self.assertEqual((self.game / "main.lua.before-autobattle").read_bytes(), self.original)

    def test_repeat_install_preserves_changes_and_single_loader(self):
        installer.install(self.game, self.source)
        main = self.game / "main.lua"
        main.write_bytes(main.read_bytes() + b"print('custom change')\r\n")
        installer.install(self.game, self.source)
        self.assertEqual(main.read_bytes().count(b'require("autobattle.init").install()'), 1)
        self.assertIn(b"custom change", main.read_bytes())
        self.assertEqual((self.game / "main.lua.before-autobattle").read_bytes(), self.original)

    def test_invalid_game_is_rejected(self):
        with self.assertRaises(ValueError):
            installer.install(self.source, self.source)

    def test_failed_copy_does_not_change_main(self):
        with patch.object(installer.shutil, "copytree", side_effect=OSError("Copy failed")):
            with self.assertRaises(OSError):
                installer.install(self.game, self.source)
        self.assertEqual((self.game / "main.lua").read_bytes(), self.original)


if __name__ == "__main__":
    unittest.main()
