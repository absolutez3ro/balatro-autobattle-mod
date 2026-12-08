import argparse
import ctypes
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run(library_path, script):
    runtime = ctypes.CDLL(str(library_path))
    runtime.luaL_newstate.restype = ctypes.c_void_p
    runtime.luaL_openlibs.argtypes = [ctypes.c_void_p]
    runtime.luaL_loadbuffer.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p]
    runtime.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
    runtime.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_size_t)]
    runtime.lua_tolstring.restype = ctypes.c_char_p
    runtime.lua_close.argtypes = [ctypes.c_void_p]
    state = runtime.luaL_newstate()
    if not state:
        raise RuntimeError("Cannot create Lua state")
    try:
        runtime.luaL_openlibs(state)
        data = script.read_bytes()
        status = runtime.luaL_loadbuffer(state, data, len(data), script.name.encode())
        if status == 0:
            status = runtime.lua_pcall(state, 0, 0, 0)
        if status:
            message = runtime.lua_tolstring(state, -1, None)
            raise RuntimeError(message.decode("utf-8", errors="replace") if message else "Lua failed")
    finally:
        runtime.lua_close(state)


def main():
    parser = argparse.ArgumentParser(description="Run Lua tests with the LuaJIT library shipped with LÖVE")
    parser.add_argument("lua_library", type=Path, help="path to lua51.dll from the LÖVE folder")
    parser.add_argument("--script", type=Path, default=ROOT / "tests" / "run.lua")
    parser.add_argument("--game-dir", type=Path, help="unpacked game sources for tests/compare_game.lua")
    args = parser.parse_args()
    library = args.lua_library.resolve()
    script = args.script.resolve()
    if args.game_dir:
        os.environ["BALATRO_SOURCE"] = str(args.game_dir.resolve())
    os.chdir(ROOT)
    run(library, script)


if __name__ == "__main__":
    main()
