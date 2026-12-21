"""Runs Tests/run.lua under Lua 5.1 via the 'lupa' Python package (pip install lupa)."""
import sys
from lupa import lua51

lua = lua51.LuaRuntime(unpack_returned_tuples=True)
try:
    lua.execute('dofile("Tests/run.lua")')
except Exception as exc:  # noqa: BLE001
    print(exc)
    sys.exit(1)
