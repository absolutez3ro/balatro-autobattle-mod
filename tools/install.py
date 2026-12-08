import argparse
import shutil
from pathlib import Path


def install(game_dir, source_dir):
    game_dir = game_dir.resolve()
    main = game_dir / "main.lua"
    if not main.is_file() or not (game_dir / "game.lua").is_file():
        raise ValueError("The game folder must contain main.lua and game.lua")
    source = source_dir / "autobattle"
    target = game_dir / "autobattle"
    if source.resolve() == target.resolve():
        raise ValueError("Install into the game folder, not the mod folder")
    original = main.read_bytes()
    loader = b'require("autobattle.init").install()'
    shutil.copytree(source, target, dirs_exist_ok=True)
    if loader not in original:
        backup = main.with_name("main.lua.before-autobattle")
        if not backup.exists():
            backup.write_bytes(original)
        newline = b"\r\n" if b"\r\n" in original else b"\n"
        updated = original.rstrip(b"\r\n") + newline + newline + loader + newline
        main.write_bytes(updated)
    return game_dir


def main():
    parser = argparse.ArgumentParser(description="Install Balatro Autobattle into unpacked game sources")
    parser.add_argument("game_dir", type=Path)
    args = parser.parse_args()
    result = install(args.game_dir, Path(__file__).resolve().parents[1])
    print(f"Installed: {result}")


if __name__ == "__main__":
    main()
