"""Run the native Lua recipes against offline grid doubles with a real JSON codec."""
import json
from pathlib import Path
from lupa.lua54 import LuaRuntime, lua_type

lua = LuaRuntime(unpack_returned_tuples=True)
def unwrap(obj):
    if lua_type(obj) != 'table':
        return obj
    if all(isinstance(k, int) for k in obj.keys()):
        return [unwrap(obj[i]) for i in range(1, len(obj) + 1)]
    return {k: unwrap(v) for k, v in obj.items()}

def decode(raw):
    value = json.loads(raw)
    return lua.table_from(value, recursive=True) if isinstance(value, (list, dict)) else value

lua.globals().cjson = lua.table_from(dict(encode=lambda v: json.dumps(unwrap(v), sort_keys=True), decode=decode))
path = Path('tests/ruins/home_furniture.lua')
lua.execute(path.read_text(), name='@' + str(path))
