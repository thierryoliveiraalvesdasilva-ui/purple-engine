# Lua script support

This fork keeps V-Slice's native mod/script pipeline intact. In addition, four
Lua file extensions can be placed anywhere a mod's text assets are loaded:

| Extension | API | State |
| --- | --- | --- |
| `.lua` | Lua nativa V-Slice | isolated |
| `.luag` | Lua nativa V-Slice | shared with other `.luag` scripts |
| `.luap` | API estilo Psych Engine 1.0.4, somente scripts | isolated |
| `.luapg` | API estilo Psych Engine 1.0.4, somente scripts | shared with other `.luapg` scripts |

Isolated scripts each get their own Lua state. Shared scripts use one state per
API family, so native scripts and Psych-style scripts never share globals or
registered functions.

This is **not** Psych mod compatibility. Psych charts, stages, characters,
events, camera flags and mod discovery are not loaded. Only the familiar script
API is available to `.luap` and `.luapg` files.

## Common functions

All four extensions can use:

- `print(...)` / `luaPrint(...)` — write to the game log and HaxeFlixel log.
- `getData(key)`, `setData(key, value)`, `flushData()`, `clearData()` — persistent
  data stored in the normal V-Slice save file.
- `getRecentLuaErrors()` — recent script errors.
- `reloadScripts()` — recreate every Lua VM from the current assets.
- `registerSongEvent(id, title, fields)` — add a custom Chart Editor event.
  Each field is `{name = ..., title = ..., type = ..., defaultValue = ...}`.
  Numeric fields may also include `min`, `max`, `step` and `units`.
- `getSongId()`, `getDifficulty()`, `getStep()`, `getBeat()`, `getHealth()`,
  `getScore()` — read gameplay state safely.

## Native V-Slice API

`.lua` and `.luag` scripts get a small, engine-native API: sprite/text creation,
sound/music playback, tweens, timers and safe property access. They do not get
Psych globals such as `boyfriendName`, `gfSpeed` or `cameraSpeed`.

Available globals include `curStep`, `curBeat`, `songName`, `health`, `score`
and `difficulty`.

## Psych-style script API

`.luap` and `.luapg` scripts get the broad 1.0.4-style script surface: sprites,
text, animations, sounds, tweens, timers, shaders, reflection helpers, input and
gameplay callbacks. It is registered only in these two extensions.

## Callbacks and events

Lua scripts receive the same V-Slice events as native modules through
`onCreate`, `onUpdate`, `onBeatHit`, `onStepHit`, `goodNoteHit`, `onNoteMiss`,
`onEvent`, `onSongStart`, `onEndSong`, `onGameOver` and related callbacks.
Returning `Function_Stop`, `Function_StopLua` or `Function_StopAll` stops
propagation; `Function_StopAll` also cancels the event.

Errors are reported with the script path, API family and callback name, and do
not crash the game.

## Hot reload

F5 reloads native `.hx`/`.hxc` scripts as before. Lua VMs are rebuilt at the
same time, so edited `.lua`, `.luag`, `.luap` and `.luapg` files are picked up
without restarting.

## Android builds

`linc_luajit` is added only for C++ targets. If video playback is enabled,
hxvlc can export its own Lua symbols; use the portable linker wrapper when
building Android:

```bash
export CXX="$PWD/tools/android-link-luajit.sh"
lime build android -DandroidArm64
```

The wrapper resolves the real compiler from `LUAJIT_REAL_CXX`, `CXX`,
`ANDROID_NDK_ROOT`, `ANDROID_NDK_HOME` or the newest NDK under `ANDROID_SDK`.
It contains no machine-specific paths.
