package funkin.backend;

import flixel.FlxG;
import funkin.data.song.SongData.SongEventData;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventType;
import funkin.play.PlayState;
import funkin.play.event.LuaSongEvent;
import funkin.save.Save;
import openfl.utils.AssetType;
import openfl.utils.Assets;

#if cpp
import llua.Convert;
import llua.Lua;
import llua.LuaL;
import llua.State;
import llua.State.Lua_State;
#end

/**
 * A single Lua source file discovered by the engine.
 */
typedef LuaScriptSource =
{
  path:String,
  source:String,
  kind:LuaScriptKind
}

/**
 * Owns every Lua VM, loads the four script extensions, dispatches engine
 * events, routes errors and keeps persistent script data.
 *
 * Nothing in this class imports charts, characters or stages from Psych
 * Engine. The `.luap` / `.luapg` family only provides the familiar script API.
 */
@:nullSafety
class LuaScriptManager
{
  #if cpp
  static var vms:Map<String, LuaVm> = new Map();
  static var scripts:Array<PsychLuaScript> = [];
  static var eventDefinitions:Map<String, LuaEventDefinition> = new Map();
  static var initialized:Bool = false;
  static var nextScriptId:Int = 1;
  static var trampoline:Null<cpp.Callable<cpp.RawPointer<Lua_State>->Int>> = null;
  static var luaCallDepth:Int = 0;
  static var reloadPending:Bool = false;
  #end

  /**
   * Called after Polymod finishes loading mods. Safe to call repeatedly.
   */
  public static function initialize():Void
  {
    #if cpp
    if (initialized) return;
    initialized = true;

    LuaErrorReporter.clear();

    trace('[Lua] Discovering scripts...');
    var sources:Array<LuaScriptSource> = discoverScriptSources();
    for (source in sources) loadSource(source);

    trace('[Lua] Loaded ${scripts.length} scripts from ${sources.length} sources.');
    #end
  }

  /**
   * F5 hot reload: throw away every VM and rebuild them from disk/assets.
   */
  public static function reload():Void
  {
    #if cpp
    // Closing a Lua state from inside one of its own C callbacks is unsafe.
    // Scripts can still request a reload; it runs on the next engine update.
    if (luaCallDepth > 0)
    {
      reloadPending = true;
      return;
    }

    for (script in scripts) script.destroy();
    scripts.resize(0);

    for (vm in vms)
    {
      if (vm.closed) continue;
      vm.closed = true;
      Lua.close(vm.lua);
    }
    vms = new Map();
    eventDefinitions = new Map();
    LuaSongEvent.clearDefinitions();
    initialized = false;
    nextScriptId = 1;

    initialize();
    #end
  }

  public static function getScripts():Array<PsychLuaScript>
  {
    #if cpp
    return scripts.copy();
    #else
    return [];
    #end
  }

  public static function getEventDefinitions():Array<LuaEventDefinition>
  {
    #if cpp
    return [for (def in eventDefinitions) def];
    #else
    return [];
    #end
  }

  /**
   * Register a Chart Editor event from a Lua script.
   */
  public static function registerSongEvent(id:String, title:String, ?schema:funkin.data.event.SongEventSchema, ?icon:String, ?scriptPath:String, ?family:LuaApiFamily):Void
  {
    #if cpp
    if (id == null || id == '') return;

    var definition:LuaEventDefinition = {
      id: id,
      title: title == null ? id : title,
      schema: schema,
      icon: icon,
      scriptPath: scriptPath,
      family: family
    };
    eventDefinitions.set(id, definition);
    LuaSongEvent.registerDefinition(definition);
    #end
  }

  /**
   * Called by `MusicBeatState.dispatchEvent()` and therefore by every
   * gameplay state, menu and substate.
   */
  public static function dispatchEvent(event:ScriptEvent):Void
  {
    #if cpp
    if (event == null) return;

    var callback:Null<String> = callbackName(event.type);
    if (callback == null) return;

    var args:Array<Dynamic> = eventArgs(event);
    for (script in scripts.copy())
    {
      var result:String = script.call(callback, args);
      if (result == null) continue;

      if (result == 'stop' || result == 'stopLua' || result == 'stopAll') event.stopPropagation();
      if (result == 'cancel' || result == 'stopAll') event.cancelEvent();
    }
    #end
  }

  public static function callAll(callback:String, ?args:Array<Dynamic>):Void
  {
    #if cpp
    if (callback == null) return;
    for (script in scripts.copy()) script.call(callback, args ?? []);
    #end
  }

  /**
   * Psych-style cross-script call (`callOnLuas` / `callScript`).
   */
  public static function callByName(callback:String, ?args:Array<Dynamic>, ?scriptPath:Null<String>):Void
  {
    #if cpp
    if (callback == null) return;
    for (script in scripts.copy())
    {
      if (scriptPath != null && script.scriptPath != scriptPath) continue;
      script.call(callback, args == null ? [] : args);
    }
    #end
  }

  /**
   * Called from `MusicBeatState.update()`. Keeps tweens, timers and gameplay
   * globals alive even when no explicit event is dispatched.
   */
  public static function update(elapsed:Float):Void
  {
    #if cpp
    if (reloadPending)
    {
      reloadPending = false;
      reload();
    }

    var playState:Null<PlayState> = null;
    if (Std.isOfType(FlxG.state, PlayState)) playState = cast FlxG.state;

    for (script in scripts.copy()) script.tick(elapsed, playState);
    #end
  }

  public static function onOptionsCreated():Void
  {
    callAll('onOptionsCreated', []);
  }

  public static function dispatchSongEvent(id:String, data:Null<SongEventData>):Void
  {
    #if cpp
    var value:Dynamic = data == null ? null : data.value;
    var time:Float = data == null ? 0 : data.time;

    var value1:String = '';
    var value2:String = '';
    if (value != null)
    {
      if (Std.isOfType(value, Array))
      {
        var values:Array<Dynamic> = cast value;
        value1 = values.length > 0 ? Std.string(values[0]) : '';
        value2 = values.length > 1 ? Std.string(values[1]) : '';
      }
      else
      {
        value1 = Std.string(value);
      }
    }

    callAll('onEvent', [id, value1, value2, time]);
    callAll('onSongEvent', [{
      id: id,
      value: value,
      time: time
    }]);
    #end
  }

  /**
   * Persistent save data. Stored inside the normal V-Slice save file so it
   * works on Android, where writing loose files next to mods is not allowed.
   */
  public static function getData(key:String):Dynamic
  {
    #if cpp
    var all:Dynamic = Save.instance.getModOptions('lua');
    if (all == null) return null;
    return Reflect.field(all, key);
    #else
    return null;
    #end
  }

  public static function setData(key:String, value:Dynamic):Void
  {
    #if cpp
    var all:Dynamic = Save.instance.getModOptions('lua');
    if (all == null) all = {};
    Reflect.setField(all, key, value);
    Save.instance.setModOptions('lua', all);
    #end
  }

  public static function flushData():Void
  {
    #if cpp
    Save.instance.flush();
    #end
  }

  public static function clearData():Void
  {
    #if cpp
    Save.instance.setModOptions('lua', {});
    #end
  }

  #if cpp
  /**
   * Used by the Lua C closure trampoline. Do not call directly.
   */
  public static function registerFunction(vm:LuaVm, scriptId:Int, name:String, callback:State->Int):Void
  {
    if (vm == null || vm.closed || name == null) return;

    var perScript:Null<haxe.ds.StringMap<State->Int>> = vm.callbacks.get(scriptId);
    if (perScript == null)
    {
      perScript = new haxe.ds.StringMap();
      vm.callbacks.set(scriptId, perScript);
    }
    perScript.set(name, callback);
    ensureLuaClosure(vm, name);
  }

  /**
   * Functions available in both API families (save data, logging, metadata).
   */
  public static function registerUniversal(vm:LuaVm, name:String, callback:State->Int):Void
  {
    if (vm == null || vm.closed || name == null) return;
    vm.universalCallbacks.set(name, callback);
    ensureLuaClosure(vm, name);
  }

  static function ensureLuaClosure(vm:LuaVm, name:String):Void
  {
    if (vm.registeredGlobals.exists(name)) return;
    vm.registeredGlobals.set(name, true);

    Lua.pushstring(vm.lua, name);
    Lua.pushstring(vm.lua, vm.key);
    if (trampoline == null) trampoline = cpp.Callable.fromStaticFunction(luaTrampoline);
    LuaNative.pushcclosure(vm.lua, trampoline, 2);
    Lua.setglobal(vm.lua, name);
  }

  public static function findScript(vm:LuaVm, scriptId:Int):Null<PsychLuaScript>
  {
    if (vm == null) return null;
    return vm.scripts.get(scriptId);
  }

  public static function getVm(key:String):Null<LuaVm>
  {
    return vms.get(key);
  }

  public static function setGlobalNumber(vm:LuaVm, name:String, value:Float):Void
  {
    if (vm == null || vm.closed) return;
    Lua.pushnumber(vm.lua, value);
    Lua.setglobal(vm.lua, name);
  }

  public static function setGlobalString(vm:LuaVm, name:String, value:String):Void
  {
    if (vm == null || vm.closed) return;
    Lua.pushstring(vm.lua, value);
    Lua.setglobal(vm.lua, name);
  }

  public static function setGlobalBool(vm:LuaVm, name:String, value:Bool):Void
  {
    if (vm == null || vm.closed) return;
    Lua.pushboolean(vm.lua, value);
    Lua.setglobal(vm.lua, name);
  }

  static function luaTrampoline(rawState:cpp.RawPointer<Lua_State>):Int
  {
    var state:State = cast rawState;

    var name:String = Lua.tostring(state, Lua.upvalueindex(1));
    var vmKey:String = Lua.tostring(state, Lua.upvalueindex(2));
    if (name == null || vmKey == null) return 0;

    var vm:Null<LuaVm> = getVm(vmKey);
    if (vm == null || vm.closed) return 0;

    Lua.getglobal(state, vm.family.scriptIdGlobal());
    var scriptId:Int = Std.int(Lua.tonumber(state, -1));
    Lua.pop(state, 1);

    var perScript:Null<haxe.ds.StringMap<State->Int>> = vm.callbacks.get(scriptId);
    if (perScript == null) return 0;

    var callback:Null<State->Int> = perScript.get(name);
    if (callback == null) callback = vm.universalCallbacks.get(name);
    if (callback == null) return 0;

    luaCallDepth++;
    var result:Int = 0;
    try
    {
      result = callback(state);
    }
    catch (e:Dynamic)
    {
      LuaErrorReporter.report(vm.family, vm.key, name, Std.string(e));
    }
    luaCallDepth--;
    return result;
  }

  /**
   * Push a Haxe value into a Lua state. Used by every callback dispatcher.
   */
  public static function pushValue(state:State, value:Dynamic):Void
  {
    Convert.toLua(state, value);
  }

  static function loadSource(source:LuaScriptSource):Void
  {
    if (source == null || source.kind == null) return;

    var family:LuaApiFamily = source.kind.family;
    var vm:LuaVm;
    if (source.kind.isShared())
    {
      vm = getOrCreateSharedVm(family);
    }
    else
    {
      vm = createVm('${family.sharedKey()}:${nextScriptId}:${source.path}', family);
    }

    var scriptId:Int = nextScriptId++;
    var script:PsychLuaScript = new PsychLuaScript(source.path, source.source, source.kind, vm, scriptId);
    vm.scripts.set(scriptId, script);
    scripts.push(script);
  }

  static function getOrCreateSharedVm(family:LuaApiFamily):LuaVm
  {
    var key:String = '${family.sharedKey()}:shared';
    var existing:Null<LuaVm> = getVm(key);
    if (existing != null) return existing;

    return createVm(key, family);
  }

  static function createVm(key:String, family:LuaApiFamily):LuaVm
  {
    var lua:State = LuaL.newstate();
    LuaL.openlibs(lua);

    var vm:LuaVm = new LuaVm(key, family, lua);
    vms.set(key, vm);

    Lua.pushnumber(lua, 0);
    Lua.setglobal(lua, family.scriptIdGlobal());
    Lua.pushstring(lua, 'stop');
    Lua.setglobal(lua, 'Function_Stop');
    Lua.pushstring(lua, 'continue');
    Lua.setglobal(lua, 'Function_Continue');
    Lua.pushstring(lua, 'stopLua');
    Lua.setglobal(lua, 'Function_StopLua');
    Lua.pushstring(lua, 'stopHScript');
    Lua.setglobal(lua, 'Function_StopHScript');
    Lua.pushstring(lua, 'stopAll');
    Lua.setglobal(lua, 'Function_StopAll');

    LuaHelperBridge.registerUniversalFunctions(vm);
    return vm;
  }

  static function discoverScriptSources():Array<LuaScriptSource>
  {
    var result:Array<LuaScriptSource> = [];
    var seen:Map<String, Bool> = new Map();

    var assetList:Array<String> = [];
    try
    {
      assetList = assetList.concat(Assets.list(AssetType.TEXT));
      assetList = assetList.concat(Assets.list(AssetType.BINARY));
    }
    catch (e:Dynamic)
    {
      trace('[Lua] Could not list text assets: $e');
    }

    for (asset in assetList)
    {
      // Only read files that can actually be Lua scripts. Reading every text
      // and binary asset in a large APK is far too expensive on mobile.
      if (LuaScriptKind.fromExtension(asset) == null) continue;
      addSource(result, seen, asset, readAsset(asset));
    }

    #if sys
    try
    {
      scanFolder('mods', result, seen, 0);
      scanFolder('assets', result, seen, 0);
    }
    catch (e:Dynamic)
    {
      trace('[Lua] Filesystem scan skipped: $e');
    }
    #end

    result.sort(function(a:LuaScriptSource, b:LuaScriptSource):Int
    {
      var aKind:String = (a.kind : String);
      var bKind:String = (b.kind : String);
      var kindCompare:Int = aKind > bKind ? 1 : (aKind < bKind ? -1 : 0);
      return kindCompare != 0 ? kindCompare : (a.path > b.path ? 1 : (a.path < b.path ? -1 : 0));
    });
    return result;
  }

  static function addSource(result:Array<LuaScriptSource>, seen:Map<String, Bool>, path:String, source:Null<String>):Void
  {
    var kind:Null<LuaScriptKind> = LuaScriptKind.fromExtension(path);
    if (kind == null || source == null) return;

    var kindValue:LuaScriptKind = kind;
    var sourceValue:String = source;
    var canonical:String = canonicalPath(path);
    if (seen.get(canonical) == true) return;
    seen.set(canonical, true);

    result.push({path: canonical, source: sourceValue, kind: kindValue});
  }

  static function canonicalPath(path:String):String
  {
    var value:String = StringTools.replace(path, '\\', '/');
    while (StringTools.startsWith(value, './')) value = value.substring(2);
    if (StringTools.startsWith(value, 'assets/')) value = value.substring(7);
    return value;
  }

  static function readAsset(id:String):Null<String>
  {
    try
    {
      if (Assets.exists(id, AssetType.TEXT)) return Assets.getText(id);
      if (Assets.exists(id, AssetType.BINARY))
      {
        var bytes:openfl.utils.ByteArray = Assets.getBytes(id);
        if (bytes != null) return bytes.readUTFBytes(bytes.length);
      }
    }
    catch (e:Dynamic)
    {
      // Not an embedded asset; fall through to the filesystem below.
    }

    #if sys
    try
    {
      if (sys.FileSystem.exists(id) && !sys.FileSystem.isDirectory(id)) return sys.io.File.getContent(id);
    }
    catch (e:Dynamic)
    {
      trace('[Lua] Could not read "$id": $e');
    }
    #end
    return null;
  }

  #if sys
  static function scanFolder(folder:String, result:Array<LuaScriptSource>, seen:Map<String, Bool>, depth:Int):Void
  {
    if (depth > 6 || !sys.FileSystem.exists(folder) || !sys.FileSystem.isDirectory(folder)) return;

    for (entry in sys.FileSystem.readDirectory(folder))
    {
      if (entry == '.git' || entry == '.haxelib' || entry == 'export') continue;

      var path:String = '$folder/$entry';
      if (sys.FileSystem.isDirectory(path))
      {
        scanFolder(path, result, seen, depth + 1);
      }
      else
      {
        if (LuaScriptKind.fromExtension(path) == null) continue;
        addSource(result, seen, path, readAsset(path));
      }
    }
  }
  #end

  static function callbackName(type:ScriptEventType):Null<String>
  {
    return switch (type)
    {
      case CREATE: 'onCreate';
      case STATE_CREATE: 'onStateCreate';
      case DESTROY: 'onDestroy';
      case ADDED: 'onAdd';
      case UPDATE: 'onUpdate';
      case PAUSE: 'onPause';
      case RESUME: 'onResume';
      case SONG_BEAT_HIT: 'onBeatHit';
      case SONG_STEP_HIT: 'onStepHit';
      case NOTE_INCOMING: 'onNoteIncoming';
      case NOTE_HIT: 'goodNoteHit';
      case NOTE_MISS: 'onNoteMiss';
      case NOTE_HOLD_DROP: 'onNoteHoldDrop';
      case NOTE_GHOST_MISS: 'onGhostTap';
      case SONG_EVENT: 'onEvent';
      case SONG_START: 'onSongStart';
      case SONG_END: 'onEndSong';
      case COUNTDOWN_START: 'onStartCountdown';
      case COUNTDOWN_STEP: 'onCountdownTick';
      case COUNTDOWN_END: 'onCountdownEnd';
      case GAME_OVER: 'onGameOver';
      case SONG_RETRY: 'onRestart';
      case SONG_LOADED: 'onSongLoaded';
      case FOCUS_GAINED: 'onFocusGained';
      case FOCUS_LOST: 'onFocusLost';
      case CAPSULE_SELECTED: 'onCapsuleSelected';
      case DIFFICULTY_SWITCH: 'onDifficultySwitch';
      case SONG_SELECTED: 'onSongSelected';
      case FREEPLAY_INTRO: 'onFreeplayIntro';
      case FREEPLAY_OUTRO: 'onFreeplayOutro';
      case FREEPLAY_CLOSE: 'onFreeplayClose';
      case CHARACTER_SELECTED: 'onCharacterSelect';
      case CHARACTER_DESELECTED: 'onCharacterDeselect';
      case CHARACTER_CONFIRMED: 'onCharacterConfirm';
      case DIALOGUE_START: 'onDialogueStart';
      case DIALOGUE_LINE: 'onDialogueLine';
      case DIALOGUE_COMPLETE_LINE: 'onDialogueCompleteLine';
      case DIALOGUE_SKIP: 'onDialogueSkip';
      case DIALOGUE_END: 'onDialogueEnd';
      default: null;
    };
  }

  static function eventArgs(event:ScriptEvent):Array<Dynamic>
  {
    if (event == null) return [];

    return switch (event.type)
    {
      case UPDATE:
        [cast(event, funkin.modding.events.UpdateScriptEvent).elapsed];
      case SONG_BEAT_HIT | SONG_STEP_HIT:
        var timed:Null<funkin.modding.events.SongTimeScriptEvent> = Std.downcast(event, funkin.modding.events.SongTimeScriptEvent);
        [timed == null ? 0 : timed.step, timed == null ? 0 : timed.beat];
      case COUNTDOWN_STEP:
        var countdown:Null<funkin.modding.events.CountdownScriptEvent> = Std.downcast(event, funkin.modding.events.CountdownScriptEvent);
        [countdown == null ? 0 : Std.string(countdown.step)];
      case NOTE_HIT | NOTE_MISS | NOTE_HOLD_DROP | NOTE_INCOMING:
        var noteEvent:Null<funkin.modding.events.NoteScriptEvent> = Std.downcast(event, funkin.modding.events.NoteScriptEvent);
        [noteEvent == null ? 0 : noteDataOf(noteEvent.note)];
      case NOTE_GHOST_MISS:
        var ghost:Null<funkin.modding.events.GhostMissNoteScriptEvent> = Std.downcast(event, funkin.modding.events.GhostMissNoteScriptEvent);
        [ghost == null ? 0 : Std.string(ghost.dir)];
      case SONG_EVENT:
        var songEvent:Null<funkin.modding.events.SongEventScriptEvent> = Std.downcast(event, funkin.modding.events.SongEventScriptEvent);
        if (songEvent == null || songEvent.eventData == null)
          ['', '', '', 0]
        else
          [songEvent.eventData.eventKind, Std.string(songEvent.eventData.value), '', songEvent.eventData.time];
      default:
        [];
    }
  }

  static function noteDataOf(note:Dynamic):Int
  {
    if (note == null) return 0;
    var data:Dynamic = Reflect.field(note, 'noteData');
    if (data == null) return 0;
    if (Std.isOfType(data, Int)) return cast data;
    return Std.int(Std.parseFloat(Std.string(data)));
  }
  #end
}
