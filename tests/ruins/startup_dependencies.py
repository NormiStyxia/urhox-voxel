"""Profile entry evaluation in fresh Lua 5.4 VMs. Pass an older scripts/ for an A/B."""
import argparse
import os
from pathlib import Path
from statistics import median
from time import process_time_ns

from lupa.lua54 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
DEFERRED = {
    'ruins.TreeIsland', 'ruins.TreeMeadow', 'ui.ForgeLayout', 'ui.ForgePreview',
    'debug.DebugPanel', 'debug.EnemyArena', 'debug.SceneCommands',
    'ui.BagPanel', 'combat.ForgeShowroomScene', 'game.NomiVoxelDataElbow', 'game.NomiYSMData',
}


def sample(folder):
    vm = LuaRuntime(unpack_returned_tuples=True)
    vm.globals().scripts = str(folder)
    vm.execute("""
        package.path = scripts .. '/?.lua;tests/combat/?.lua;' .. package.path
        require('weapon_mock')
        package.preload['urhox-libs/UI'] = function()
            return {Panel = {Extend = function() return {} end}}
        end
        package.preload['urhox-libs/UI/Core/ImageCache'] = function() return {} end
        package.preload['urhox-libs.Platform.PlatformUtils'] = function()
            local function no() return false end
            return {IsWebPlatform = no, IsMobilePlatform = no}
        end
        -- The camera library registers engine bindings. No instances are created at import.
        package.preload['urhox-libs.Camera.ThirdPersonCamera'] = function() end
    """)
    start = process_time_ns()
    vm.execute("require('ruins_main')")
    load_ms = (process_time_ns() - start) / 1e6
    loaded = {key for key in vm.globals().package.loaded
              if (folder / (key.replace('.', '/') + '.lua')).is_file()}
    vm.execute("""
        local camera = require('combat.CombatCamera').New()
        local moves = {clip = 'sword_light_1', whooshTime = .3}
        function update(n)
            for _ = 1, n do camera:Update(.016, moves, true, true, true) end
        end
        update(3000)
    """)
    start = process_time_ns()
    vm.globals().update(100000)
    update_ms = (process_time_ns() - start) / 1e6
    calls = vm.execute("""
        local calls, original = 0, require
        require = function(...) calls = calls + 1; return original(...) end
        update(600)
        return calls
    """)
    return loaded, load_ms, update_ms, calls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--before', type=Path, help='baseline scripts directory')
    parser.add_argument('--rounds', type=int, default=9)
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error('--rounds must be positive')
    folders = ([args.before.resolve()] if args.before else []) + [ROOT / 'scripts']
    os.chdir(ROOT)
    samples = {folder: [] for folder in folders}
    for i in range(args.rounds):
        for folder in (folders if i % 2 == 0 else reversed(folders)):
            samples[folder].append(sample(folder))
    for folder, runs in samples.items():
        modules, _, _, calls = runs[0]
        assert all(row[0] == modules and row[3] == calls for row in runs)
        size = sum((folder / (m.replace('.', '/') + '.lua')).stat().st_size for m in modules)
        print(f'{folder}: {len(modules)} modules, {size} bytes, '
              f'entry CPU {median(r[1] for r in runs):.2f} ms, '
              f'100k camera updates {median(r[2] for r in runs):.2f} ms, '
              f'{calls} require calls / 600 sword-camera updates')
    current = samples[folders[-1]][0]
    assert not DEFERRED.intersection(current[0]), sorted(DEFERRED.intersection(current[0]))
    assert current[3] == 0


if __name__ == '__main__':
    main()
