package funkin.backend;

import flixel.FlxBasic;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.input.FlxInput.FlxInputState;
import flixel.input.gamepad.FlxGamepadInputID;
import flixel.input.keyboard.FlxKey;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.sound.FlxSound;
import flixel.math.FlxMath;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.util.FlxAxes;
import flixel.util.FlxColor;
import funkin.Conductor;
import funkin.util.Constants;
import funkin.Highscore;
import funkin.Paths;
import funkin.Preferences;
#if mobile
import funkin.mobile.input.ControlsHandler;
import funkin.mobile.ui.FunkinHitbox.FunkinHitboxControlSchemes;
#end
import funkin.play.PlayState;
import haxe.ds.StringMap;
import openfl.display.BlendMode;
import openfl.utils.Assets;

#if cpp
import llua.Lua;
import llua.LuaL;
import llua.State;
import llua.State.Lua_State;
#end

class PsychLuaScript
{
  static inline var LUA_OK:Int = 0;
  static inline var MUSIC_SOUND_TAG:String = "__music__";

  public var scriptPath(default, null):String;
  public var isLoaded(default, null):Bool = false;
  public var kind(default, null):LuaScriptKind;
  public var scriptId(default, null):Int;
  public var family(get, never):LuaApiFamily;

  var vm:LuaVm;
  var playState:PlayState;
  var luaObjects:StringMap<FlxBasic> = new StringMap<FlxBasic>();
  var luaSounds:StringMap<FlxSound> = new StringMap<FlxSound>();
  var noteObjects:StringMap<Dynamic> = new StringMap<Dynamic>();
  var shaderObjects:StringMap<Dynamic> = new StringMap<Dynamic>();
  var scriptVars:StringMap<Dynamic> = new StringMap<Dynamic>();
  var finishedSounds:StringMap<Bool> = new StringMap<Bool>();
  var psychRatingPercent:Float = 0;
  var psychRatingName:String = '?';
  var psychRatingFC:String = '';
  var activeTweens:Array<TweenInfo> = [];
  var activeTimers:Array<TimerInfo> = [];
  var activeSoundFades:Array<SoundFadeInfo> = [];
  #if cpp
  var lua:State;
  #end

  function get_family():LuaApiFamily
  {
    return kind == null ? NATIVE : kind.family;
  }


  public function new(scriptPath:String, sourceCode:String, kind:LuaScriptKind, vm:LuaVm, scriptId:Int)
  {
    this.scriptPath = scriptPath;
    this.kind = kind;
    this.scriptId = scriptId;
    this.vm = vm;
    this.playState = currentPlayState();

    #if cpp
    if (vm == null || vm.closed || vm.lua == null || sourceCode == null)
    {
      if (sourceCode == null) reportError('load', 'missing Lua source code');
      return;
    }

    lua = vm.lua;
    registerApiFunctions();

    // Set the id before running the chunk so load-time Haxe calls route here.
    Lua.pushnumber(lua, scriptId);
    Lua.setglobal(lua, family.scriptIdGlobal());
    syncGlobals();

    var status:Int = LuaL.loadstring(lua, sourceCode);
    if (status == LUA_OK) status = Lua.pcall(lua, 0, 0, 0);
    if (status != LUA_OK)
    {
      reportError('load', stackString(-1));
      return;
    }

    isLoaded = true;
    #end
  }

  function registerApiFunctions():Void
  {
    #if cpp
    if (family == PSYCH) registerPsychFunctions();
    else registerNativeFunctions();
    #end
  }



  public function callPublic(name:String, ?arguments:Array<Dynamic>):Void call(name, arguments ?? []);

  public function callOnCreate():Void call('onCreate', []);
  public function callOnCreatePost():Void call('onCreatePost', []);
  public function callOnSongStart():Void call('onSongStart', []);
  public function callOnResume():Void call('onResume', []);
  public function callOnDestroy():Void call('onDestroy', []);
  public function callOnEvent(name:String, value1:String, value2:String, strumTime:Float = 0):Void
    call('onEvent', [name, value1, value2, strumTime]);
  public function callOnUpdatePost(elapsed:Float):Void call('onUpdatePost', [elapsed]);
  public function callOnStartCountdown():Bool return callStopHook('onStartCountdown');
  public function callOnGameOver():Bool return callStopHook('onGameOver');
  public function callOnPause():Bool return callStopHook('onPause');
  public function callOnEndSong():Bool return callStopHook('onEndSong');


  function callStopHook(name:String, ?arguments:Array<Dynamic>):Bool
  {
    return isStopResult(call(name, arguments ?? []));
  }

  static function isStopResult(result:Null<String>):Bool
  {
    if (result == null) return false;
    return result == 'stop' || result == 'stopLua' || result == 'stopHScript' || result == 'stopAll' || result == 'cancel';
  }


  /**
   * Psych custom note callbacks receive four arguments:
   * `(membersIndex, noteData, noteType, isSustainNote)`. The mod's
   * `opponentNoteHit(_, d, t)` relies on that shape, so translate the V-Slice
   * SongNoteData into the same arguments instead of passing one object.
   */
  static function psychNoteHitArguments(noteData:Dynamic):Array<Dynamic>
  {
    var raw:Dynamic = noteData;
    if (raw != null && Reflect.getProperty(raw, "noteData") != null) raw = Reflect.getProperty(raw, "noteData");

    var direction:Int = 0;
    var length:Float = 0;
    var noteType:String = "";

    if (raw != null)
    {
      var getDirection:Dynamic = Reflect.field(raw, "getDirection");
      if (Reflect.isFunction(getDirection))
      {
        direction = Std.int(dynamicFloat(Reflect.callMethod(raw, getDirection, []), 0));
      }
      else
      {
        direction = Std.int(dynamicFloat(Reflect.getProperty(raw, "data"), 0)) % 4;
      }
      length = dynamicFloat(Reflect.getProperty(raw, "length"), 0);

      var kind:Dynamic = Reflect.getProperty(raw, "kind");
      noteType = kind == null ? "" : Std.string(kind);
      var params:Dynamic = Reflect.getProperty(raw, "params");
      if (Std.isOfType(params, Array))
      {
        for (param in (cast params:Array<Dynamic>))
        {
          if (param != null && Reflect.getProperty(param, "name") == "psychNoteType")
          {
            var value:Dynamic = Reflect.getProperty(param, "value");
            noteType = value == null ? noteType : Std.string(value);
            break;
          }
        }
      }
    }

    return [0, direction, noteType, length > 0];
  }

  static function dynamicFloat(value:Dynamic, fallback:Float = 0):Float
  {
    if (value == null) return fallback;
    if (Std.isOfType(value, Float) || Std.isOfType(value, Int)) return value;
    var parsed:Float = Std.parseFloat(Std.string(value));
    return Math.isNaN(parsed) ? fallback : parsed;
  }

  /**
   * Same downscroll rule PlayState uses for its HUD. Keeping this in sync is
   * what makes Psych HUD scripts move the health bar, icons and score
   * together instead of splitting them between the top and bottom.
   */
  static function psychDownscroll():Bool
  {
    #if mobile
    if (!ControlsHandler.hasExternalInputDevice && Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows) return true;
    #end
    return Preferences.downscroll;
  }

  public function callOnUpdate(elapsed:Float):Void call('onUpdate', [elapsed]);
  public function callOnBeatHit(beat:Int):Void call('onBeatHit', [beat]);
  public function callOnStepHit(step:Int):Void call('onStepHit', [step]);
  public function callOnSectionHit():Void call('onSectionHit', []);

  public function applySetProperty(path:String, value:Dynamic):Dynamic return setProperty(path, value);

  public function callOnCountdownTick(counter:Int):Void call('onCountdownTick', [counter]);
  public function callOnGameOverStart():Void call('onGameOverStart', []);
  public function callOnGameOverConfirm():Bool return callStopHook('onGameOverConfirm');
  public function callGoodNoteHit(noteData:Dynamic):Void call('goodNoteHit', psychNoteHitArguments(noteData));
  public function callOpponentNoteHit(noteData:Dynamic):Void call('opponentNoteHit', psychNoteHitArguments(noteData));
  public function callOnNoteMiss(noteData:Dynamic):Void call('onNoteMiss', psychNoteHitArguments(noteData));
  public function callOnGhostTap(direction:Int):Void call('onGhostTap', [direction]);
  public function callNoteMissPress(direction:Int):Void call('noteMissPress', [direction]);
  public function callOnTimerCompleted(tag:String, ?loopsCompleted:Int, ?loopsLeft:Int):Void
  {
    var arguments:Array<Dynamic> = [tag];
    if (loopsCompleted != null) arguments.push(loopsCompleted);
    if (loopsLeft != null) arguments.push(loopsLeft);
    call('onTimerCompleted', arguments);
  }
  public function callOnTweenCompleted(tag:String):Void call('onTweenCompleted', [tag]);
  public function callOnSoundFinished(tag:String):Void call('onSoundFinished', [tag]);
  public function callOnFocus():Void call('onFocus', []);
  public function callOnRestart():Void call('onRestart', []);


  /**
   * Drives the custom tween/timer implementation. The PlayState should call
   * this once per frame alongside the other script hooks.
   */
  public function updateTweensTimers(elapsed:Float):Void
  {
    if (!isLoaded) return;

    var index:Int = activeTweens.length - 1;
    while (index >= 0)
    {
      var tween:TweenInfo = activeTweens[index];
      updateTween(tween, elapsed);
      if (!tween.active) activeTweens.splice(index, 1);
      index--;
    }

    index = activeTimers.length - 1;
    while (index >= 0)
    {
      var timer:TimerInfo = activeTimers[index];
      timer.remaining -= elapsed;
      var loopsCompleted:Int = 0;
      while (timer.active && timer.remaining <= 0)
      {
        timer.remaining += timer.time;
        loopsCompleted++;
        if (timer.loops > 0)
        {
          timer.loops--;
          if (timer.loops <= 0) timer.active = false;
        }
        callOnTimerCompleted(timer.tag, loopsCompleted, timer.loops);
        if (timer.time <= 0)
        {
          timer.active = false;
          break;
        }
      }
      if (!timer.active) activeTimers.splice(index, 1);
      index--;
    }

    index = activeSoundFades.length - 1;
    while (index >= 0)
    {
      var fade:SoundFadeInfo = activeSoundFades[index];
      fade.elapsed += elapsed;
      var sound:Null<FlxSound> = resolveSound(fade.tag);
      if (sound == null)
      {
        activeSoundFades.splice(index, 1);
        index--;
        continue;
      }
      var progress:Float = fade.duration <= 0 ? 1 : Math.min(1, fade.elapsed / fade.duration);
      sound.volume = fade.fromValue + (fade.toValue - fade.fromValue) * progress;
      if (progress >= 1) activeSoundFades.splice(index, 1);
      index--;
    }

    // FlxSound has no completion callback we can attach safely, so poll tags.
    var completed:Array<String> = [];
    for (tag in finishedSounds.keys())
    {
      var sound:Null<FlxSound> = luaSounds.get(tag);
      if (sound == null || !sound.playing) completed.push(tag);
    }
    for (tag in completed)
    {
      finishedSounds.remove(tag);
      luaSounds.remove(tag);
      callOnSoundFinished(tag);
    }
  }

  /**
   * Frame hook used by LuaScriptManager.update(). Refreshes the PlayState
   * reference, gameplay globals and script-owned tweens/timers.
   */
  public function tick(elapsed:Float, playState:Null<PlayState>):Void
  {
    this.playState = playState != null ? playState : currentPlayState();
    if (!isLoaded) return;
    syncGlobals();
    updateTweensTimers(elapsed);
  }

  public function destroy():Void
  {
    for (object in luaObjects)
    {
      if (object != null && playState != null) playState.remove(object, true);
    }
    luaObjects = new StringMap<FlxBasic>();
    for (sound in luaSounds)
    {
      if (sound != null) sound.stop();
    }
    luaSounds = new StringMap<FlxSound>();
    noteObjects = new StringMap<Dynamic>();
    shaderObjects = new StringMap<Dynamic>();
    scriptVars = new StringMap<Dynamic>();
    finishedSounds = new StringMap<Bool>();
    activeTweens = [];
    activeTimers = [];
    activeSoundFades = [];
    isLoaded = false;

    // The VM belongs to LuaScriptManager; never close it here.
    #if cpp
    if (vm != null) vm.callbacks.remove(scriptId);
    #end
  }


  public function call(callbackName:String, args:Array<Dynamic>):String
  {
    #if cpp
    if (!isLoaded || lua == null || callbackName == null) return null;
    syncGlobals();

    // Shared VMs dispatch Haxe callbacks by script id in the family global.
    Lua.pushnumber(lua, scriptId);
    Lua.setglobal(lua, family.scriptIdGlobal());

    Lua.getglobal(lua, callbackName);
    if (Lua.type(lua, -1) != Lua.LUA_TFUNCTION)
    {
      Lua.pop(lua, 1);
      return null;
    }

    var argumentCount:Int = args == null ? 0 : args.length;
    if (args != null)
    {
      for (argument in args) LuaScriptManager.pushValue(lua, argument);
    }

    var status:Int = Lua.pcall(lua, argumentCount, 1, 0);
    if (status != LUA_OK)
    {
      var message:String = stackString(-1);
      Lua.pop(lua, 1);
      reportError(callbackName, message);
      return null;
    }

    var result:String = Lua.type(lua, -1) == Lua.LUA_TSTRING ? Lua.tostring(lua, -1) : null;
    Lua.pop(lua, 1);
    return result;
    #else
    return null;
    #end
  }


  #if cpp
  function removeObjectFromParent(object:FlxBasic, destroy:Bool, ?groupName:String):Void
  {
    if (object == null || playState == null) return;

    var group:Dynamic = (groupName != null && groupName != '') ? resolveObject(groupName) : null;
    if (group != null)
    {
      var method:Dynamic = Reflect.field(group, "remove");
      if (Reflect.isFunction(method))
      {
        Reflect.callMethod(group, method, [object, destroy]);
        return;
      }
    }

    var stage:Dynamic = playState.currentStage;
    if (stage != null && stage.members != null)
    {
      var members:Array<Dynamic> = cast stage.members;
      if (members.indexOf(object) >= 0)
      {
        stage.remove(object, destroy);
        return;
      }
    }
    playState.remove(object, destroy);
  }

  function clearLuaObject(tag:String):Void
  {
    if (tag == null || tag == '') return;
    var existing:Null<FlxBasic> = luaObjects.get(tag);
    if (existing == null) return;
    removeObjectFromParent(existing, true);
    existing.destroy();
    luaObjects.remove(tag);
  }

  function registerPsychFunctions():Void
  {
    LuaScriptManager.registerFunction(vm, scriptId, "makeLuaSprite", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      // Psych strips dots from Lua tags and replaces any existing object.
      tag = StringTools.replace(tag, ".", "");
      clearLuaObject(tag);
      var image:String = stringArg(state, 2);
      var sprite:FlxSprite = new FlxSprite(numberArg(state, 3), numberArg(state, 4));
      sprite.active = true;
      if (image != null && image.length > 0) sprite.loadGraphic(Paths.image(image));
      luaObjects.set(tag, sprite);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextFont", function(state:State):Int
    {
      var object:FlxText = Std.downcast(luaObjects.get(stringArg(state, 1)), FlxText);
      if (object != null) object.font = Paths.font(stringArg(state, 2));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "makeAnimatedLuaSprite", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var image:String = stringArg(state, 2);
      var sprite:FlxSprite = new FlxSprite(numberArg(state, 3), numberArg(state, 4));
      if (image != null && image.length > 0) sprite.frames = Paths.getSparrowAtlas(image);
      luaObjects.set(tag, sprite);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addAnimationByPrefix", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var success:Bool = sprite != null;
      if (success)
      {
        sprite.animation.addByPrefix(stringArg(state, 2), stringArg(state, 3), Std.int(numberArg(state, 4, 24)),
          boolArg(state, 5, true));
      }
      Lua.pushboolean(state, success);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addAnimationByIndices", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var success:Bool = sprite != null;
      if (success)
      {
        var indices:Array<Int> = frameIndices(state, 4);
        sprite.animation.addByIndices(stringArg(state, 2), stringArg(state, 3), indices, "",
          Std.int(numberArg(state, 5, 24)), boolArg(state, 6));
      }
      Lua.pushboolean(state, success);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addAnimation", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var success:Bool = sprite != null;
      if (success)
      {
        sprite.animation.add(stringArg(state, 2), frameIndices(state, 3), Std.int(numberArg(state, 4, 24)),
          boolArg(state, 5, true));
      }
      Lua.pushboolean(state, success);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "loadMultipleFrames", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var images:Array<String> = tableStringArray(state, 2);
      if (sprite != null && images.length > 0)
      {
        var frames:FlxAtlasFrames = Paths.getSparrowAtlas(images[0]);
        if (frames != null)
        {
          for (i in 1...images.length)
          {
            var extra:FlxAtlasFrames = Paths.getSparrowAtlas(images[i]);
            if (extra != null) frames.concat(extra);
          }
          sprite.frames = frames;
        }
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "playAnim", function(state:State):Int
    {
      var sprite:FlxSprite = Std.downcast(resolveObject(stringArg(state, 1)), FlxSprite);
      if (sprite != null) sprite.animation.play(stringArg(state, 2), boolArg(state, 3), boolArg(state, 4), Std.int(numberArg(state, 5)));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addLuaSprite", function(state:State):Int
    {
      var object:FlxBasic = luaObjects.get(stringArg(state, 1));
      if (object != null)
      {
        // Psych defaults to `inFront = false`, placing the sprite behind the
        // lowest character group but above the stage background.
        if (boolArg(state, 2, false))
        {
          playState.add(object);
        }
        else
        {
          var stage:Dynamic = playState.currentStage;
          if (stage != null && Reflect.isFunction(Reflect.field(stage, "add")))
          {
            var lowestZ:Float = Math.POSITIVE_INFINITY;
            for (name in ["gf", "dad", "bf"])
            {
              var character:Null<FlxSprite> = characterSprite(name);
              if (character != null) lowestZ = Math.min(lowestZ, character.zIndex);
            }
            object.zIndex = Math.isFinite(lowestZ) ? Std.int(lowestZ) - 1 : -1;
            Reflect.callMethod(stage, Reflect.field(stage, "add"), [object]);
            if (Reflect.isFunction(Reflect.field(stage, "refresh"))) Reflect.callMethod(stage, Reflect.field(stage, "refresh"), []);
          }
          else
          {
            playState.insert(0, object);
          }
        }
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "removeLuaSprite", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var destroy:Bool = boolArg(state, 2, true);
      var groupName:String = stringArg(state, 3);
      var object:FlxBasic = luaObjects.get(tag);
      if (object != null)
      {
        removeObjectFromParent(object, destroy, groupName);
        if (destroy)
        {
          object.destroy();
          // Psych only drops the Lua variable when the object is destroyed.
          luaObjects.remove(tag);
        }
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setScrollFactor", function(state:State):Int
    {
      var object:FlxSprite = Std.downcast(luaObjects.get(stringArg(state, 1)), FlxSprite);
      if (object != null) object.scrollFactor.set(numberArg(state, 2, 1), numberArg(state, 3, 1));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setObjectCamera", function(state:State):Int
    {
      var object:FlxBasic = Std.downcast(resolveObject(stringArg(state, 1)), FlxBasic);
      if (object != null)
      {
        var cameraName:String = (stringArg(state, 2) ?? "").toLowerCase();
        var camera:FlxCamera = switch (cameraName)
        {
          case "camhud", "hud": playState.camHUD;
          case "camother", "other": cast Reflect.field(playState, "camOther");
          case "camcutscene", "cutscene": cast Reflect.field(playState, "camCutscene");
          default: playState.camGame;
        };
        if (camera != null) object.cameras = [camera];
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "scaleObject", function(state:State):Int
    {
      var object:FlxSprite = Std.downcast(luaObjects.get(stringArg(state, 1)), FlxSprite);
      if (object != null)
      {
        object.scale.set(numberArg(state, 2, 1), numberArg(state, 3, 1));
        object.updateHitbox();
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setGraphicSize", function(state:State):Int
    {
      var object:FlxSprite = Std.downcast(luaObjects.get(stringArg(state, 1)), FlxSprite);
      if (object != null) object.setGraphicSize(Std.int(numberArg(state, 2)), Std.int(numberArg(state, 3)));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "updateHitbox", function(state:State):Int
    {
      var object:FlxSprite = Std.downcast(luaObjects.get(stringArg(state, 1)), FlxSprite);
      if (object != null) object.updateHitbox();
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "screenCenter", function(state:State):Int
    {
      var object:FlxSprite = Std.downcast(luaObjects.get(stringArg(state, 1)), FlxSprite);
      if (object != null)
      {
        var axes:FlxAxes = switch (stringArg(state, 2))
        {
          case "X": FlxAxes.X;
          case "Y": FlxAxes.Y;
          default: FlxAxes.XY;
        };
        object.screenCenter(axes);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getPropertyFromGroup", function(state:State):Int
    {
      // Psych's `getPropertyFromGroup()` indexes the group's `members` array.
      var path:String = '${stringArg(state, 1)}.members[${Std.int(numberArg(state, 2))}].${stringArg(state, 3)}';
      pushValue(getProperty(path));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setPropertyFromGroup", function(state:State):Int
    {
      // Psych's `setPropertyFromGroup()` also indexes `group.members`.
      var path:String = '${stringArg(state, 1)}.members[${Std.int(numberArg(state, 2))}].${stringArg(state, 3)}';
      setProperty(path, valueArg(state, 4));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getObjectOrder", function(state:State):Int
    {
      var object:FlxBasic = orderObject(stringArg(state, 1), stringArg(state, 2));
      Lua.pushnumber(state, object == null ? -1 : objectOrder(object, stringArg(state, 2)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setObjectOrder", function(state:State):Int
    {
      var object:FlxBasic = orderObject(stringArg(state, 1), stringArg(state, 3));
      if (object != null) setPsychObjectOrder(object, Std.int(numberArg(state, 2)), stringArg(state, 3));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getColorFromHex", function(state:State):Int
    {
      var color:FlxColor = FlxColor.fromString(stringArg(state, 1));
      Lua.pushnumber(state, color);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setProperty", function(state:State):Int
    {
      pushValue(setProperty(stringArg(state, 1), valueArg(state, 2)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextColor", function(state:State):Int
    {
      var object:FlxText = Std.downcast(luaObjects.get(stringArg(state, 1)), FlxText);
      if (object != null) object.color = FlxColor.fromString(stringArg(state, 2));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getProperty", function(state:State):Int
    {
      pushValue(getProperty(stringArg(state, 1)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "makeLuaText", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var text:String = stringArg(state, 2);
      var width:Float = numberArg(state, 3);
      var x:Float = numberArg(state, 4);
      var y:Float = numberArg(state, 5);
      var object:FlxText = new FlxText(x, y, width, text == null ? "" : text, 16);
      luaObjects.set(tag, object);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextString", function(state:State):Int
    {
      var object:Dynamic = textObject(stringArg(state, 1));
      if (object != null) Reflect.setProperty(object, 'text', stringArg(state, 2));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextSize", function(state:State):Int
    {
      var object:Dynamic = textObject(stringArg(state, 1));
      if (object != null)
      {
        var size:Float = numberArg(state, 2, 16);
        if (Reflect.hasField(object, 'size')) Reflect.setProperty(object, 'size', size);
        // FlxBitmapText has no `size`; approximate Psych's font size with scale.
        else Reflect.setProperty(object, 'scale', FlxPoint.get(size / 16, size / 16));
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addLuaText", function(state:State):Int
    {
      var object:FlxBasic = luaObjects.get(stringArg(state, 1));
      if (object != null) playState.add(object);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "removeLuaText", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var object:FlxBasic = luaObjects.get(tag);
      if (object != null)
      {
        playState.remove(object, true);
        luaObjects.remove(tag);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "playSound", function(state:State):Int
    {
      var sound:String = stringArg(state, 1);
      var volume:Float = numberArg(state, 2, 1);
      var tag:String = stringArg(state, 3);
      var looped:Bool = boolArg(state, 4);
      if (sound != null && sound.length > 0)
      {
        var instance:FlxSound = FlxG.sound.play(Paths.sound(sound), volume, looped);
        if (tag != null && tag.length > 0)
        {
          luaSounds.set(tag, instance);
          finishedSounds.set(tag, true);
          Lua.pushstring(state, tag);
          return 1;
        }
      }
      Lua.pushnil(state);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "playMusic", function(state:State):Int
    {
      var sound:String = stringArg(state, 1);
      var volume:Float = numberArg(state, 2, 1);
      var looped:Bool = boolArg(state, 3, true);
      if (sound != null && sound.length > 0)
      {
        FlxG.sound.playMusic(Paths.music(sound), volume, looped);
        luaSounds.set(MUSIC_SOUND_TAG, FlxG.sound.music);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "triggerEvent", function(state:State):Int
    {
      var eventName:String = stringArg(state, 1);
      var value1:String = stringArg(state, 2);
      var value2:String = stringArg(state, 3);
      var time:Float = Conductor.instance == null ? 0 : Conductor.instance.songPosition;
      LuaScriptManager.callAll('onEvent', [eventName, value1, value2, time]);
      return 0;
    });

    // Script communication helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "getRunningScripts", function(state:State):Int
    {
      var paths:Array<String> = [];
      for (script in LuaScriptManager.getScripts())
      {
        if (script.scriptPath != null && paths.indexOf(script.scriptPath) < 0) paths.push(script.scriptPath);
      }
      pushArray(state, paths);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "callScript", function(state:State):Int
    {
      var file:String = stringArg(state, 1);
      var functionName:String = stringArg(state, 2);
      var args:Array<Dynamic> = tableArgs(state, 3);
      LuaScriptManager.callByName(functionName, args, file);
      Lua.pushnil(state);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "isRunning", function(state:State):Int
    {
      Lua.pushboolean(state, hasScriptPath(stringArg(state, 1)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setVar", function(state:State):Int
    {
      var name:String = stringArg(state, 1);
      var value:Dynamic = valueArg(state, 2);
      if (name != null) scriptVars.set(name, value);
      pushValueTo(state, value);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getVar", function(state:State):Int
    {
      var name:String = stringArg(state, 1);
      pushValueTo(state, name == null ? null : scriptVars.get(name));
      return 1;
    });

    

    LuaScriptManager.registerFunction(vm, scriptId, "setPropertyFromClass", function(state:State):Int
    {
      setClassProperty(stringArg(state, 1), stringArg(state, 2), valueArg(state, 3));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getPropertyFromClass", function(state:State):Int
    {
      pushValue(getClassProperty(stringArg(state, 1), stringArg(state, 2)));
      return 1;
    });
    // Reflection helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "callMethod", function(state:State):Int
    {
      pushValue(callDynamicMethod(stringArg(state, 1), tableArgs(state, 2)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "callMethodFromClass", function(state:State):Int
    {
      pushValue(callClassMethod(stringArg(state, 1), stringArg(state, 2), tableArgs(state, 3)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "createInstance", function(state:State):Int
    {
      var created:Bool = createInstance(stringArg(state, 1), stringArg(state, 2), tableArgs(state, 3));
      Lua.pushboolean(state, created);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "instanceArg", function(state:State):Int
    {
      Lua.pushstring(state, stringArg(state, 1) ?? "");
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addInstance", function(state:State):Int
    {
      var object:FlxBasic = luaObjects.get(stringArg(state, 1));
      if (object != null)
      {
        if (boolArg(state, 2)) playState.add(object);
        else playState.insert(0, object);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addToGroup", function(state:State):Int
    {
      addToGroup(stringArg(state, 1), resolveObject(stringArg(state, 2)), Std.int(numberArg(state, 3, -1)));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "removeFromGroup", function(state:State):Int
    {
      removeFromGroup(stringArg(state, 1), Std.int(numberArg(state, 2, -1)), stringArg(state, 3), boolArg(state, 4, true));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setBlendMode", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var success:Bool = false;
      if (sprite != null)
      {
        // BlendMode is an enum abstract, so it cannot be reflected directly.
        // Use a plain lookup table of the values Psych scripts commonly use.
        var blendValues = {
          ADD: BlendMode.ADD, ALPHA: BlendMode.ALPHA, COLOR: BlendMode.COLOR,
          COLORBURN: BlendMode.COLORBURN, COLORDODGE: BlendMode.COLORDODGE,
          DARKEN: BlendMode.DARKEN, DIFFERENCE: BlendMode.DIFFERENCE,
          ERASE: BlendMode.ERASE, EXCLUSION: BlendMode.EXCLUSION,
          HARDLIGHT: BlendMode.HARDLIGHT, HUE: BlendMode.HUE,
          INVERT: BlendMode.INVERT, LAYER: BlendMode.LAYER,
          LIGHTEN: BlendMode.LIGHTEN, LUMINOSITY: BlendMode.LUMINOSITY,
          MULTIPLY: BlendMode.MULTIPLY, NORMAL: BlendMode.NORMAL,
          OVERLAY: BlendMode.OVERLAY, SATURATION: BlendMode.SATURATION,
          SCREEN: BlendMode.SCREEN, SHADER: BlendMode.SHADER,
          SOFTLIGHT: BlendMode.SOFTLIGHT, SUBTRACT: BlendMode.SUBTRACT
        };
        var blendName:String = stringArg(state, 2);
        if (blendName == null || blendName.length == 0) blendName = "NORMAL";
        var blend:Null<BlendMode> = Reflect.field(blendValues, blendName.toUpperCase());
        if (blend != null)
        {
          sprite.blend = blend;
          success = true;
        }
      }
      Lua.pushboolean(state, success);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getMidpointX", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      Lua.pushnumber(state, sprite == null ? 0 : sprite.x + sprite.width * 0.5);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getMidpointY", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      Lua.pushnumber(state, sprite == null ? 0 : sprite.y + sprite.height * 0.5);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getGraphicMidpointX", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      Lua.pushnumber(state, sprite == null ? 0 : sprite.x + sprite.frameWidth * 0.5);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getGraphicMidpointY", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      Lua.pushnumber(state, sprite == null ? 0 : sprite.y + sprite.frameHeight * 0.5);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getScreenPositionX", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var camera:FlxCamera = cameraForName(stringArg(state, 2));
      Lua.pushnumber(state, sprite == null ? 0 : worldToScreenX(sprite.x, sprite.scrollFactor.x, camera));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getScreenPositionY", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var camera:FlxCamera = cameraForName(stringArg(state, 2));
      Lua.pushnumber(state, sprite == null ? 0 : worldToScreenY(sprite.y, sprite.scrollFactor.y, camera));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getPixelColor", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var color:Int = 0;
      if (sprite != null && sprite.graphic != null && sprite.graphic.bitmap != null)
      {
        color = sprite.graphic.bitmap.getPixel(Std.int(numberArg(state, 2)), Std.int(numberArg(state, 3)));
      }
      Lua.pushnumber(state, color);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "objectsOverlap", function(state:State):Int
    {
      var first:Null<FlxObject> = Std.downcast(resolveObject(stringArg(state, 1)), FlxObject);
      var second:Null<FlxObject> = Std.downcast(resolveObject(stringArg(state, 2)), FlxObject);
      Lua.pushboolean(state, first != null && second != null && first.overlaps(second));
      return 1;
    });

    // Sprite helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "makeGraphic", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      if (sprite != null)
      {
        sprite.makeGraphic(Std.int(numberArg(state, 2, 256)), Std.int(numberArg(state, 3, 256)),
          FlxColor.fromString(stringArg(state, 4)));
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "loadGraphic", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var image:String = stringArg(state, 2);
      if (sprite != null && image != null && image.length > 0)
      {
        var gridX:Int = Std.int(numberArg(state, 3));
        var gridY:Int = Std.int(numberArg(state, 4));
        sprite.loadGraphic(Paths.image(image), gridX > 0 && gridY > 0, gridX, gridY);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "loadFrames", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      var image:String = stringArg(state, 2);
      if (sprite != null && image != null && image.length > 0)
      {
        var kind:String = (stringArg(state, 3) ?? "auto").toLowerCase();
        sprite.frames = kind == "packer" || kind == "json" ? Paths.getPackerAtlas(image) : Paths.getSparrowAtlas(image);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addOffset", function(state:State):Int
    {
      var sprite:FlxSprite = spriteObject(stringArg(state, 1));
      if (sprite != null) sprite.offset.set(numberArg(state, 3), numberArg(state, 4));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "luaSpriteExists", function(state:State):Int
    {
      Lua.pushboolean(state, spriteObject(stringArg(state, 1)) != null);
      return 1;
    });

    // Text helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "setTextWidth", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      if (text != null) text.fieldWidth = numberArg(state, 2);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextHeight", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      if (text != null && text.textField != null)
      {
        var target:Float = numberArg(state, 2);
        if (target > 0 && text.textField.textHeight > 0) text.scale.y = target / text.textField.textHeight;
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextAutoSize", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      if (text != null) text.autoSize = boolArg(state, 2);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextBorder", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      if (text != null)
      {
        text.borderSize = numberArg(state, 2, 1);
        text.borderColor = FlxColor.fromString(stringArg(state, 3));
        var style:String = stringArg(state, 4);
        if (style != null) Reflect.setProperty(text, "borderStyle", style.toUpperCase());
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextAlignment", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      if (text != null) Reflect.setProperty(text, "alignment", stringArg(state, 2, "left"));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTextItalic", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      var success:Bool = text != null;
      if (success) text.italic = boolArg(state, 2);
      Lua.pushboolean(state, success);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getTextString", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      Lua.pushstring(state, text == null ? "" : text.text);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getTextSize", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      Lua.pushnumber(state, text == null ? 0 : text.size);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getTextFont", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      Lua.pushstring(state, text == null || text.font == null ? "" : text.font);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getTextWidth", function(state:State):Int
    {
      var text:FlxText = textObject(stringArg(state, 1));
      Lua.pushnumber(state, text == null ? 0 : Std.int(text.width));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "luaTextExists", function(state:State):Int
    {
      Lua.pushboolean(state, textObject(stringArg(state, 1)) != null);
      return 1;
    });
    // Sound helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "soundFadeIn", function(state:State):Int
    {
      startSoundFade(stringArg(state, 1), numberArg(state, 2), numberArg(state, 3, 0), numberArg(state, 4, 1));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "soundFadeOut", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var sound:Null<FlxSound> = resolveSound(tag);
      startSoundFade(tag, numberArg(state, 2), sound == null ? 0 : sound.volume, numberArg(state, 3, 0));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "soundFadeCancel", function(state:State):Int
    {
      var tag:String = soundKey(stringArg(state, 1));
      activeSoundFades = activeSoundFades.filter(function(fade:SoundFadeInfo):Bool return soundKey(fade.tag) != tag);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "stopSound", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      if (sound != null) sound.stop();
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "pauseSound", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      if (sound != null) sound.pause();
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "resumeSound", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      if (sound != null) sound.resume();
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "luaSoundExists", function(state:State):Int
    {
      Lua.pushboolean(state, resolveSound(stringArg(state, 1)) != null);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getSoundVolume", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      Lua.pushnumber(state, sound == null ? 0 : sound.volume);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setSoundVolume", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      if (sound != null) sound.volume = numberArg(state, 2);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getSoundTime", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      Lua.pushnumber(state, sound == null ? 0 : sound.time);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setSoundTime", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      if (sound != null) sound.time = numberArg(state, 2);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getSoundPitch", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      Lua.pushnumber(state, sound == null ? 1 : sound.pitch);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setSoundPitch", function(state:State):Int
    {
      var sound:Null<FlxSound> = resolveSound(stringArg(state, 1));
      if (sound != null)
      {
        var wasPlaying:Bool = sound.playing;
        if (boolArg(state, 3) && wasPlaying) sound.pause();
        sound.pitch = numberArg(state, 2, 1);
        if (boolArg(state, 3) && wasPlaying) sound.resume();
      }
      return 0;
    });

    // Camera helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "setCameraScroll", function(state:State):Int
    {
      playState.camGame.scroll.set(numberArg(state, 1), numberArg(state, 2));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addCameraScroll", function(state:State):Int
    {
      playState.camGame.scroll.x += numberArg(state, 1);
      playState.camGame.scroll.y += numberArg(state, 2);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getCameraScrollX", function(state:State):Int
    {
      Lua.pushnumber(state, playState.camGame.scroll.x);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getCameraScrollY", function(state:State):Int
    {
      Lua.pushnumber(state, playState.camGame.scroll.y);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setCameraFollowPoint", function(state:State):Int
    {
      if (playState.cameraFollowPoint != null)
      {
        playState.cameraFollowPoint.setPosition(numberArg(state, 1), numberArg(state, 2));
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addCameraFollowPoint", function(state:State):Int
    {
      if (playState.cameraFollowPoint != null)
      {
        playState.cameraFollowPoint.x += numberArg(state, 1);
        playState.cameraFollowPoint.y += numberArg(state, 2);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getCameraFollowX", function(state:State):Int
    {
      Lua.pushnumber(state, playState.cameraFollowPoint == null ? 0 : playState.cameraFollowPoint.x);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getCameraFollowY", function(state:State):Int
    {
      Lua.pushnumber(state, playState.cameraFollowPoint == null ? 0 : playState.cameraFollowPoint.y);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "cameraSetTarget", function(state:State):Int
    {
      var character:String = stringArg(state, 1);
      var target:FlxSprite = switch (character)
      {
        case "dad", "opponent": spriteFromStage("getDad");
        case "gf", "girlfriend": spriteFromStage("getGirlfriend");
        default: spriteFromStage("getBoyfriend");
      };
      if (target != null && playState.cameraFollowPoint != null)
      {
        playState.cameraFollowPoint.setPosition(target.x + target.width * 0.5, target.y + target.height * 0.5);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "cameraShake", function(state:State):Int
    {
      cameraForName(stringArg(state, 1)).shake(numberArg(state, 2, 0.05), numberArg(state, 3, 0.5));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "cameraFlash", function(state:State):Int
    {
      cameraForName(stringArg(state, 1)).flash(FlxColor.fromString(stringArg(state, 2)), numberArg(state, 3, 0.5),
        null, boolArg(state, 4, true));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "cameraFade", function(state:State):Int
    {
      cameraForName(stringArg(state, 1)).fade(FlxColor.fromString(stringArg(state, 2)), numberArg(state, 3, 0.5),
        boolArg(state, 5), null, boolArg(state, 4));
      return 0;
    });

    // Input helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "mouseClicked", function(state:State):Int
    {
      Lua.pushboolean(state, mouseButtonState(stringArg(state, 1, "left"), "justPressed"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "mousePressed", function(state:State):Int
    {
      Lua.pushboolean(state, mouseButtonState(stringArg(state, 1, "left"), "pressed"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "mouseReleased", function(state:State):Int
    {
      Lua.pushboolean(state, mouseButtonState(stringArg(state, 1, "left"), "justReleased"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getMouseX", function(state:State):Int
    {
      var cameraName:String = stringArg(state, 1, "game");
      var camera:FlxCamera = cameraForName(cameraName);
      Lua.pushnumber(state, (cameraName == "hud" ? FlxG.mouse.screenX : FlxG.mouse.x) / camera.zoom + camera.scroll.x);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getMouseY", function(state:State):Int
    {
      var cameraName:String = stringArg(state, 1, "game");
      var camera:FlxCamera = cameraForName(cameraName);
      Lua.pushnumber(state, (cameraName == "hud" ? FlxG.mouse.screenY : FlxG.mouse.y) / camera.zoom + camera.scroll.y);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "keyJustPressed", function(state:State):Int
    {
      Lua.pushboolean(state, keyState(stringArg(state, 1), "P"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "keyPressed", function(state:State):Int
    {
      Lua.pushboolean(state, keyState(stringArg(state, 1), ""));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "keyReleased", function(state:State):Int
    {
      Lua.pushboolean(state, keyState(stringArg(state, 1), "R"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "keyboardJustPressed", function(state:State):Int
    {
      Lua.pushboolean(state, keyboardState(stringArg(state, 1), "JUST_PRESSED"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "keyboardPressed", function(state:State):Int
    {
      Lua.pushboolean(state, keyboardState(stringArg(state, 1), "PRESSED"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "keyboardReleased", function(state:State):Int
    {
      Lua.pushboolean(state, keyboardState(stringArg(state, 1), "JUST_RELEASED"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "anyGamepadJustPressed", function(state:State):Int
    {
      Lua.pushboolean(state, gamepadState(-1, stringArg(state, 1), "justPressed"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "anyGamepadPressed", function(state:State):Int
    {
      Lua.pushboolean(state, gamepadState(-1, stringArg(state, 1), "pressed"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "anyGamepadReleased", function(state:State):Int
    {
      Lua.pushboolean(state, gamepadState(-1, stringArg(state, 1), "justReleased"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "gamepadJustPressed", function(state:State):Int
    {
      Lua.pushboolean(state, gamepadState(Std.int(numberArg(state, 1)), stringArg(state, 2), "justPressed"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "gamepadPressed", function(state:State):Int
    {
      Lua.pushboolean(state, gamepadState(Std.int(numberArg(state, 1)), stringArg(state, 2), "pressed"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "gamepadReleased", function(state:State):Int
    {
      Lua.pushboolean(state, gamepadState(Std.int(numberArg(state, 1)), stringArg(state, 2), "justReleased"));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "gamepadAnalogX", function(state:State):Int
    {
      Lua.pushnumber(state, gamepadAnalog(Std.int(numberArg(state, 1)), boolArg(state, 2, true), true));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "gamepadAnalogY", function(state:State):Int
    {
      Lua.pushnumber(state, gamepadAnalog(Std.int(numberArg(state, 1)), boolArg(state, 2, true), false));
      return 1;
    });
    // Tween helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "startTween", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var objectTag:String = stringArg(state, 2);
      var duration:Float = numberArg(state, 4);
      var optionsIndex:Int = 5;
      var target:Dynamic = getProperty(objectTag);
      if (target == null) target = resolveObject(objectTag);

      var values:Array<String> = luaTableKeys(state, 3);
      for (property in values)
      {
        var value:Dynamic = luaTableValue(state, 3, property);
        var current:Dynamic = readTweenValue(target, objectTag, property);
        if (current == null || Std.isOfType(value, String)) continue;
        addTweenFromOptions(tag, target, objectTag, property, current, value, duration, optionsIndex, state);
      }
      Lua.pushstring(state, tag ?? "");
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "doTweenX", function(state:State):Int
    {
      return registerSimpleTween(state, "x");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "doTweenY", function(state:State):Int
    {
      return registerSimpleTween(state, "y");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "doTweenAngle", function(state:State):Int
    {
      return registerSimpleTween(state, "angle");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "doTweenAlpha", function(state:State):Int
    {
      return registerSimpleTween(state, "alpha");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "doTweenColor", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var objectTag:String = stringArg(state, 2);
      var target:Dynamic = resolveObject(objectTag);
      var startValue:Dynamic = readTweenValue(target, objectTag, "color");
      var endValue:Dynamic = FlxColor.fromString(stringArg(state, 3));
      addTween(tag, target, objectTag, "color", startValue, endValue, numberArg(state, 4), stringArg(state, 5, "linear"), true, null, 0);
      Lua.pushstring(state, tag ?? "");
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "doTweenZoom", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var camera:FlxCamera = cameraForName(stringArg(state, 2));
      if (camera != null)
      {
        addTween(tag, camera, "camGame", "zoom", camera.zoom, valueArg(state, 3), numberArg(state, 4),
          stringArg(state, 5, "linear"), false, null, 0);
      }
      Lua.pushstring(state, tag ?? "");
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "noteTweenX", function(state:State):Int
    {
      return registerNoteTween(state, "x");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "noteTweenY", function(state:State):Int
    {
      return registerNoteTween(state, "y");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "noteTweenAngle", function(state:State):Int
    {
      return registerNoteTween(state, "angle");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "noteTweenAlpha", function(state:State):Int
    {
      return registerNoteTween(state, "alpha");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "noteTweenDirection", function(state:State):Int
    {
      return registerNoteTween(state, "angle");
    });

    LuaScriptManager.registerFunction(vm, scriptId, "cancelTween", function(state:State):Int
    {
      var tag:String = soundKey(stringArg(state, 1));
      activeTweens = activeTweens.filter(function(tween:TweenInfo):Bool return soundKey(tween.tag) != tag);
      return 0;
    });

    // Timer helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "runTimer", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var time:Float = numberArg(state, 2, 1);
      var loops:Int = Std.int(numberArg(state, 3, 1));
      var timer:TimerInfo = new TimerInfo(tag ?? "", time, loops);
      var existingIndex:Int = -1;
      for (i in 0...activeTimers.length)
      {
        if (soundKey(activeTimers[i].tag) == soundKey(timer.tag))
        {
          existingIndex = i;
          break;
        }
      }
      if (existingIndex >= 0) activeTimers[existingIndex] = timer;
      else activeTimers.push(timer);
      Lua.pushstring(state, tag ?? "");
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "cancelTimer", function(state:State):Int
    {
      var tag:String = soundKey(stringArg(state, 1));
      activeTimers = activeTimers.filter(function(timer:TimerInfo):Bool return soundKey(timer.tag) != tag);
      return 0;
    });

    // Character helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "characterDance", function(state:State):Int
    {
      var character:FlxSprite = characterSprite(stringArg(state, 1));
      if (character != null) Reflect.callMethod(character.animation, Reflect.field(character.animation, "play"), ["idle", true]);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getCharacterX", function(state:State):Int
    {
      var character:FlxSprite = characterSprite(stringArg(state, 1));
      Lua.pushnumber(state, character == null ? 0 : character.x);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getCharacterY", function(state:State):Int
    {
      var character:FlxSprite = characterSprite(stringArg(state, 1));
      Lua.pushnumber(state, character == null ? 0 : character.y);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setCharacterX", function(state:State):Int
    {
      var character:FlxSprite = characterSprite(stringArg(state, 1));
      if (character != null) character.x = numberArg(state, 2);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setCharacterY", function(state:State):Int
    {
      var character:FlxSprite = characterSprite(stringArg(state, 1));
      if (character != null) character.y = numberArg(state, 2);
      return 0;
    });

    // Miscellaneous helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "FlxColor", function(state:State):Int
    {
      Lua.pushnumber(state, FlxColor.fromString(stringArg(state, 1)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getColorFromName", function(state:State):Int
    {
      Lua.pushnumber(state, FlxColor.fromString(stringArg(state, 1)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getColorFromString", function(state:State):Int
    {
      Lua.pushnumber(state, FlxColor.fromString(stringArg(state, 1)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "stringStartsWith", function(state:State):Int
    {
      Lua.pushboolean(state, StringTools.startsWith(stringArg(state, 1) ?? "", stringArg(state, 2) ?? ""));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "stringEndsWith", function(state:State):Int
    {
      Lua.pushboolean(state, StringTools.endsWith(stringArg(state, 1) ?? "", stringArg(state, 2) ?? ""));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "stringSplit", function(state:State):Int
    {
      var separator:String = stringArg(state, 2);
      var pieces:Array<String> = separator == null || separator.length == 0
        ? (stringArg(state, 1) ?? "").split("")
        : (stringArg(state, 1) ?? "").split(separator);
      pushArray(state, pieces);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "stringTrim", function(state:State):Int
    {
      Lua.pushstring(state, StringTools.trim(stringArg(state, 1) ?? ""));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getRandomBool", function(state:State):Int
    {
      Lua.pushboolean(state, FlxG.random.float(0, 100) < numberArg(state, 1, 50));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getRandomInt", function(state:State):Int
    {
      var min:Int = Std.int(numberArg(state, 1));
      var max:Int = Std.int(numberArg(state, 2, FlxMath.MAX_VALUE_INT));
      var excluded:String = stringArg(state, 3) ?? "";
      var result:Int = min;
      for (attempt in 0...32)
      {
        result = FlxG.random.int(min, max);
        if (!isExcludedValue(result, excluded)) break;
      }
      Lua.pushnumber(state, result);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getRandomFloat", function(state:State):Int
    {
      var min:Float = numberArg(state, 1);
      var max:Float = numberArg(state, 2, 1);
      var excluded:String = stringArg(state, 3) ?? "";
      var result:Float = min;
      for (attempt in 0...32)
      {
        result = FlxG.random.float(min, max);
        if (!isExcludedValue(result, excluded)) break;
      }
      Lua.pushnumber(state, result);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "debugPrint", function(state:State):Int
    {
      trace('Psych Lua: ${Std.string(valueArg(state, 1))}');
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "getModSetting", function(state:State):Int
    {
      // Mod settings are stored in engine-specific save data, not Lua.
      Lua.pushnil(state);
      return 1;
    });

    // Score helpers. getScore/getHealth are provided by the universal bridge.
    LuaScriptManager.registerFunction(vm, scriptId, "addScore", function(state:State):Int
    {
      if (playState != null)
      {
        playState.songScore += numberArg(state, 1);
        Highscore.tallies.score = Std.int(playState.songScore);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setScore", function(state:State):Int
    {
      if (playState != null)
      {
        playState.songScore = numberArg(state, 1);
        Highscore.tallies.score = Std.int(playState.songScore);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addHealth", function(state:State):Int
    {
      if (playState != null) playState.health += numberArg(state, 1);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setHealth", function(state:State):Int
    {
      if (playState != null) playState.health = numberArg(state, 1, 1);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addMisses", function(state:State):Int
    {
      Highscore.tallies.missed += Std.int(numberArg(state, 1));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setMisses", function(state:State):Int
    {
      Highscore.tallies.missed = Std.int(numberArg(state, 1));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addHits", function(state:State):Int
    {
      Highscore.tallies.totalNotesHit += Std.int(numberArg(state, 1));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setHits", function(state:State):Int
    {
      Highscore.tallies.totalNotesHit = Std.int(numberArg(state, 1));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setRatingPercent", function(state:State):Int
    {
      psychRatingPercent = numberArg(state, 1);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setRatingName", function(state:State):Int
    {
      psychRatingName = stringArg(state, 1, "");
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setRatingFC", function(state:State):Int
    {
      psychRatingFC = stringArg(state, 1, "");
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "updateScoreText", function(state:State):Int
    {
      callPlayStateMethod("updateScoreText", []);
      return 0;
    });

    // PlayState helpers.
    LuaScriptManager.registerFunction(vm, scriptId, "getSongPosition", function(state:State):Int
    {
      Lua.pushnumber(state, Conductor.instance.songPosition);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "restartSong", function(state:State):Int
    {
      callPlayStateMethod("restartSong", [boolArg(state, 1)]);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "exitSong", function(state:State):Int
    {
      callPlayStateMethod("exitSong", [boolArg(state, 1)]);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "startCountdown", function(state:State):Int
    {
      callPlayStateMethod("startCountdown", []);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "endSong", function(state:State):Int
    {
      callPlayStateMethod("endSong", [boolArg(state, 1)]);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "loadSong", function(state:State):Int
    {
      callPlayStateMethod("loadSong", [stringArg(state, 1), Std.int(numberArg(state, 2, -1))]);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "startDialogue", function(state:State):Int
    {
      callPlayStateMethod("startDialogue", [stringArg(state, 1), stringArg(state, 2)]);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setHealthBarColors", function(state:State):Int
    {
      if (playState.healthBar != null)
      {
        playState.healthBar.createFilledBar(FlxColor.fromString(stringArg(state, 1)), FlxColor.fromString(stringArg(state, 2)));
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setTimeBarColors", function(state:State):Int
    {
      // The V-Slice does not have a separate time bar; health bar is the closest match.
      if (playState.healthBar != null)
      {
        playState.healthBar.createFilledBar(FlxColor.fromString(stringArg(state, 1)), FlxColor.fromString(stringArg(state, 2)));
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "createShader", function(state:State):Int
    {
      var name:String = stringArg(state, 1);
      var path:String = stringArg(state, 2);
      var source:String = loadShaderSource(path);

      var created:Bool = false;
      if (name != null && source != null)
      {
        try
        {
          var intDefaults:Map<String, Int> = new Map<String, Int>();
          var floatDefaults:Map<String, Float> = new Map<String, Float>();
          var prepared:String = preparePsychShaderSource(source, intDefaults, floatDefaults);
          var shader:Dynamic = new PsychRuntimeShader(prepared, null, null, name);
          applyPsychShaderDefaults(shader, intDefaults, floatDefaults);
          shaderObjects.set(name, shader);
          created = shader != null;
        }
        catch (error:Dynamic) reportError('createShader', '$error');
      }
      Lua.pushboolean(state, created);
      return 1;
    });


    // Psych's shader helpers resolve the shader by its .frag file name and
    // attach it directly to a sprite tag.
    LuaScriptManager.registerFunction(vm, scriptId, "setSpriteShader", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var name:String = stringArg(state, 2);
      var target:Dynamic = resolveObject(tag);
      var shader:Dynamic = shaderFromName(name);
      if (target != null && shader != null)
      {
        try Reflect.setProperty(target, "shader", shader) catch (error:Dynamic) {}
      }
      shaderObjects.set(tag, shader);
      Lua.pushboolean(state, target != null && shader != null);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setShaderInt", function(state:State):Int
    {
      var shader:Dynamic = shaderForTag(stringArg(state, 1));
      if (shader != null)
      {
        try
        {
          var method:Dynamic = Reflect.field(shader, "setInt");
          if (Reflect.isFunction(method)) Reflect.callMethod(shader, method, [stringArg(state, 2), Std.int(numberArg(state, 3))]);
          else
          {
            var floatMethod:Dynamic = Reflect.field(shader, "setFloat");
            if (Reflect.isFunction(floatMethod)) Reflect.callMethod(shader, floatMethod, [stringArg(state, 2), numberArg(state, 3)]);
          }
        }
        catch (error:Dynamic) {}
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setShader", function(state:State):Int
    {
      var target:Dynamic = luaObjects.get(stringArg(state, 1));
      if (target == null) target = noteObjects.get(stringArg(state, 1));
      var shader:Dynamic = shaderObjects.get(stringArg(state, 2));
      if (target != null && shader != null)
      {
        try Reflect.setProperty(target, "shader", shader) catch (error:Dynamic) {}
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setShaderFloat", function(state:State):Int
    {
      var shader:Dynamic = shaderForTag(stringArg(state, 1));
      if (shader != null)
      {
        try
        {
          var method:Dynamic = Reflect.field(shader, "setFloat");
          if (Reflect.isFunction(method)) Reflect.callMethod(shader, method, [stringArg(state, 2), numberArg(state, 3)]);
        }
        catch (error:Dynamic) {}
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setShaderBool", function(state:State):Int
    {
      var shader:Dynamic = shaderForTag(stringArg(state, 1));
      if (shader != null)
      {
        try
        {
          var method:Dynamic = Reflect.field(shader, "setBool");
          if (Reflect.isFunction(method)) Reflect.callMethod(shader, method, [stringArg(state, 2), boolArg(state, 3)]);
        }
        catch (error:Dynamic) {}
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "setShaderColor", function(state:State):Int
    {
      var shader:Dynamic = shaderForTag(stringArg(state, 1));
      if (shader != null)
      {
        var raw:String = stringArg(state, 3);
        var color:FlxColor = raw != null ? FlxColor.fromString(raw) : Std.int(numberArg(state, 3));
        try
        {
          var method:Dynamic = Reflect.field(shader, "setFloatArray");
          if (Reflect.isFunction(method))
          {
            Reflect.callMethod(shader, method, [stringArg(state, 2), [color.red / 255, color.green / 255, color.blue / 255, color.alpha / 255]]);
          }
        }
        catch (error:Dynamic) {}
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "removeShader", function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var target:Dynamic = luaObjects.get(tag);
      if (target != null)
      {
        try Reflect.setProperty(target, "shader", null) catch (error:Dynamic) {}
      }
      shaderObjects.remove(tag);
      return 0;
    });

    // File reads are backed by the shared Lua data store; no filesystem access.
    LuaScriptManager.registerFunction(vm, scriptId, "getTextFromFile", function(state:State):Int
    {
      var value:Dynamic = LuaScriptManager.getData(stringArg(state, 1));
      LuaScriptManager.pushValue(state, value);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "checkFileExists", function(state:State):Int
    {
      Lua.pushboolean(state, LuaScriptManager.getData(stringArg(state, 1)) != null);
      return 1;
    });



    // Runtime script management. Newly added scripts join the same list the
    // gameplay callbacks iterate, so custom note/event scripts behave like
    // they do in Psych.
    LuaScriptManager.registerFunction(vm, scriptId, "callOnLuas", function(state:State):Int
    {
      LuaScriptManager.callByName(stringArg(state, 1), tableArgs(state, 2));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "callOnScripts", function(state:State):Int
    {
      LuaScriptManager.callByName(stringArg(state, 1), tableArgs(state, 2));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "addLuaScript", function(state:State):Int
    {
      reportError('addLuaScript', 'dynamic script loading is not available');
      Lua.pushboolean(state, false);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, "removeLuaScript", function(state:State):Int
    {
      reportError('removeLuaScript', 'dynamic script unloading is not available');
      Lua.pushboolean(state, false);
      return 1;
    });

    // Runtime Haxe snippets are disabled. Only a diagnostic is logged.
    LuaScriptManager.registerFunction(vm, scriptId, "runHaxeCode", function(state:State):Int
    {
      reportError('runHaxeCode', 'Haxe snippets are disabled in this Lua layer');
      Lua.pushnil(state);
      return 1;
    });


    // Safe stubs for APIs this fork does not implement. They are registered so
    // scripts written for Psych Engine do not fail on a missing global.
    var stubNames:Array<String> = [
      "startVideo", "startVideoSprite", "initDiscordRPC", "updateDiscordPresence", "closeDiscordRPC",
      "addHScript", "removeHScript", "customFunction", "close", "setOnScripts", "setOnLuas",
      "setOnHScript", "addHaxeLibrary"
    ];
    for (stubName in stubNames)
    {
      LuaScriptManager.registerFunction(vm, scriptId, stubName, function(state:State):Int
      {
        Lua.pushnil(state);
        return 1;
      });
    }
  }


  function stringArg(state:State, index:Int, defaultValue:String = null):String
  {
    if (Lua.type(state, index) != Lua.LUA_TSTRING)
    {
      if (Lua.type(state, index) == Lua.LUA_TNUMBER) return Std.string(Lua.tonumber(state, index));
      return defaultValue;
    }
    return Lua.tostring(state, index);
  }

  function numberArg(state:State, index:Int, defaultValue:Float = 0):Float
  {
    if (Lua.type(state, index) != Lua.LUA_TNUMBER) return defaultValue;
    return Lua.tonumber(state, index);
  }

  function boolArg(state:State, index:Int, defaultValue:Bool = false):Bool
  {
    if (Lua.type(state, index) == Lua.LUA_TNONE || Lua.type(state, index) == Lua.LUA_TNIL) return defaultValue;
    return Lua.toboolean(state, index);
  }

  function valueArg(state:State, index:Int):Dynamic
  {
    return switch (Lua.type(state, index))
    {
      case Lua.LUA_TBOOLEAN: Lua.toboolean(state, index);
      case Lua.LUA_TNUMBER: Lua.tonumber(state, index);
      case Lua.LUA_TSTRING: Lua.tostring(state, index);
      case _: null;
    };
  }


  /**
   * Psych shaders start with `#pragma header`. OpenFL only expands that token
   * when compiling shader metadata, not when compiling runtime source, so
   * expand it ourselves before handing the file to FlxRuntimeShader.
   */
  static final PSYCH_SHADER_HEADER:String = '
    varying float openfl_Alphav;
    varying vec4 openfl_ColorMultiplierv;
    varying vec4 openfl_ColorOffsetv;
    varying vec2 openfl_TextureCoordv;

    uniform bool openfl_HasColorTransform;
    uniform vec2 openfl_TextureSize;
    uniform sampler2D bitmap;

    uniform bool hasTransform;
    uniform bool hasColorTransform;
    uniform bool premultiplyAlpha;

    vec4 flixel_texture2D(sampler2D bitmap, vec2 coord)
    {
      vec4 color = texture2D(bitmap, coord);
      if (premultiplyAlpha) color.rgb *= color.a;
      if (!(hasTransform || openfl_HasColorTransform)) return color;
      if (color.a == 0.0) return vec4(0.0, 0.0, 0.0, 0.0);
      if (openfl_HasColorTransform || hasColorTransform)
      {
        color = vec4(color.rgb / color.a, color.a);
        vec4 mult = vec4(openfl_ColorMultiplierv.rgb, 1.0);
        color = clamp(openfl_ColorOffsetv + (color * mult), 0.0, 1.0);
        if (color.a == 0.0) return vec4(0.0, 0.0, 0.0, 0.0);
        return vec4(color.rgb * color.a * openfl_Alphav, color.a * openfl_Alphav);
      }
      return color * openfl_Alphav;
    }
  ';

  /**
   * Psych shaders are written against a Haxe/OpenFL fork that accepts
   * `uniform int amount = 4;`. Strict GLSL ES 1.00 rejects uniform
   * initializers and does not implicitly convert int to float. Rewrite those
   * two constructs in memory so the mod's `.frag` files stay untouched.
   */
  static function preparePsychShaderSource(source:String, ?intDefaults:Map<String, Int>, ?floatDefaults:Map<String, Float>):String
  {
    if (source == null) return null;
    if (intDefaults == null) intDefaults = new Map<String, Int>();
    if (floatDefaults == null) floatDefaults = new Map<String, Float>();

    var prepared:String = StringTools.replace(source, '#pragma header', PSYCH_SHADER_HEADER);

    // Strip initializers from uniform declarations and remember their values.
    var uniformRegex:EReg = new EReg('uniform\\s+(int|float|bool|vec[234]|mat[234]|sampler2D)\\s+([A-Za-z_]\\w*)\\s*=\\s*([^;]+);', 'g');
    var output:StringBuf = new StringBuf();
    var rest:String = prepared;
    while (uniformRegex.match(rest))
    {
      var matchPos = uniformRegex.matchedPos();
      output.addSub(rest, 0, matchPos.pos);

      var type:String = uniformRegex.matched(1);
      var name:String = uniformRegex.matched(2);
      var value:String = StringTools.trim(uniformRegex.matched(3));

      output.add('uniform $type $name;');
      if (type == 'int') intDefaults.set(name, Std.parseInt(value));
      else if (type == 'float') floatDefaults.set(name, Std.parseFloat(value));

      rest = rest.substr(matchPos.pos + matchPos.len);
    }
    output.add(rest);
    prepared = output.toString();

    // Cast integer uniforms where float arithmetic needs them.
    var intNames:Array<String> = [];
    for (name in intDefaults.keys()) intNames.push(name);
    if (intNames.length > 0)
    {
      var lines:Array<String> = prepared.split('\n');
      for (index in 0...lines.length)
      {
        var trimmed:String = StringTools.trim(lines[index]);
        if (StringTools.startsWith(trimmed, 'uniform int ')) continue;
        for (name in intNames) lines[index] = replaceWholeWord(lines[index], name, 'float($name)');
      }
      prepared = lines.join('\n');
    }

    return prepared;
  }

  static function replaceWholeWord(source:String, word:String, replacement:String):String
  {
    var regex:EReg = new EReg('\\b' + word + '\\b', 'g');
    return regex.map(source, function(_:EReg):String return replacement);
  }

  static function applyPsychShaderDefaults(shader:Dynamic, intDefaults:Map<String, Int>, floatDefaults:Map<String, Float>):Void
  {
    if (shader == null) return;
    for (name => value in intDefaults)
    {
      var method:Dynamic = Reflect.field(shader, 'setInt');
      if (!Reflect.isFunction(method)) continue;
      try Reflect.callMethod(shader, method, [name, value]) catch (error:Dynamic) {}
    }
    for (name => value in floatDefaults)
    {
      var method:Dynamic = Reflect.field(shader, 'setFloat');
      if (!Reflect.isFunction(method)) continue;
      try Reflect.callMethod(shader, method, [name, value]) catch (error:Dynamic) {}
    }
  }

  /**
   * Psych shaders are referenced by file name (`shaders/<name>.frag`) and
   * resolved from embedded assets only.
   */
  function shaderFromName(name:String):Dynamic
  {
    if (name == null || name.length == 0) return null;
    var source:String = loadShaderSource('shaders/$name.frag');


    if (source == null)
    {
      reportError('shader', 'shader "$name" was not found in the embedded assets');
      return null;
    }

    try
    {
      var intDefaults:Map<String, Int> = new Map<String, Int>();
      var floatDefaults:Map<String, Float> = new Map<String, Float>();
      var prepared:String = preparePsychShaderSource(source, intDefaults, floatDefaults);
      var shader:Dynamic = new PsychRuntimeShader(prepared, null, null, name);
      applyPsychShaderDefaults(shader, intDefaults, floatDefaults);
      shaderObjects.set(name, shader);
      return shader;
    }
    catch (error:Dynamic)
    {
      trace('Could not create Psych Lua shader "$name": $error');
      return null;
    }
  }

  function shaderForTag(tag:String):Dynamic
  {
    var target:Dynamic = resolveObject(tag);
    if (target != null)
    {
      var shader:Dynamic = Reflect.getProperty(target, "shader");
      if (shader != null) return shader;
    }
    return shaderObjects.get(tag);
  }

  function pushValue(value:Dynamic):Void
  {
    pushValueTo(lua, value);
  }

  function pushValueTo(state:State, value:Dynamic):Void
  {
    if (value == null)
    {
      Lua.pushnil(state);
      return;
    }

    // Psych exposes arrays such as `singAnimations` as Lua tables. Without this,
    // `getProperty('singAnimations')[d + 1]` indexes a string and returns nil.
    if (Std.isOfType(value, Array))
    {
      var values:Array<Dynamic> = cast value;
      Lua.createtable(state, values.length, 0);
      for (i in 0...values.length)
      {
        pushValueTo(state, values[i]);
        Lua.rawseti(state, -2, i + 1);
      }
      return;
    }

    switch (Type.typeof(value))
    {
      case TInt: Lua.pushnumber(state, value);
      case TFloat: Lua.pushnumber(state, value);
      case TBool: Lua.pushboolean(state, value);
      case TClass(String): Lua.pushstring(state, value);
      default: Lua.pushstring(state, Std.string(value));
    }
  }

  function tableArgs(state:State, index:Int):Array<Dynamic>
  {
    var args:Array<Dynamic> = [];
    if (Lua.type(state, index) != Lua.LUA_TTABLE)
    {
      for (i in index...Lua.gettop(state) + 1) args.push(valueArg(state, i));
      return args;
    }

    var length:Int = Lua.objlen(state, index);
    for (i in 1...length + 1)
    {
      Lua.rawgeti(state, index, i);
      args.push(valueArg(state, -1));
      Lua.pop(state, 1);
    }
    return args;
  }

  function luaTableKeys(state:State, index:Int):Array<String>
  {
    var keys:Array<String> = [];
    if (Lua.type(state, index) != Lua.LUA_TTABLE) return keys;

    Lua.pushnil(state);
    while (Lua.next(state, index) != 0)
    {
      var key:Dynamic = valueArg(state, -2);
      if (key != null) keys.push(Std.string(key));
      Lua.pop(state, 1);
    }
    return keys;
  }

  function luaTableValue(state:State, index:Int, key:String):Dynamic
  {
    if (Lua.type(state, index) != Lua.LUA_TTABLE) return null;
    Lua.getfield(state, index, key);
    var value:Dynamic = valueArg(state, -1);
    Lua.pop(state, 1);
    return value;
  }

  function pushArray(state:State, values:Array<String>):Void
  {
    Lua.createtable(state, values.length, 0);
    for (i in 0...values.length)
    {
      Lua.pushstring(state, values[i]);
      Lua.rawseti(state, -2, i + 1);
    }
  }

  function scriptPeers():Array<PsychLuaScript>
  {
    return LuaScriptManager.getScripts();
  }

  static function normalizeScriptPath(path:String):String
  {
    if (path == null) return "";
    var normalized:String = StringTools.replace(path, "\\", "/").toLowerCase();
    if (StringTools.startsWith(normalized, "assets/")) normalized = normalized.substring(7);
    if (StringTools.endsWith(normalized, ".lua")) normalized = normalized.substring(0, normalized.length - 4);
    return normalized;
  }

  static function scriptPathsMatch(first:String, second:String):Bool
  {
    var a:String = normalizeScriptPath(first);
    var b:String = normalizeScriptPath(second);
    if (a.length == 0 || b.length == 0) return false;
    return a == b || StringTools.endsWith(a, "/$b") || StringTools.endsWith(b, "/$a");
  }

  function frameIndices(state:State, index:Int):Array<Int>
  {
    var indices:Array<Int> = [];
    if (Lua.type(state, index) == Lua.LUA_TSTRING)
    {
      for (token in stringArg(state, index, "").split(","))
      {
        var value:String = StringTools.trim(token);
        if (value.length > 0) indices.push(Std.int(Std.parseFloat(value)));
      }
      return indices;
    }

    if (Lua.type(state, index) != Lua.LUA_TTABLE) return indices;
    var length:Int = Lua.objlen(state, index);
    for (i in 1...length + 1)
    {
      Lua.rawgeti(state, index, i);
      indices.push(Std.int(numberArg(state, -1)));
      Lua.pop(state, 1);
    }
    return indices;
  }

  function tableStringArray(state:State, index:Int):Array<String>
  {
    var values:Array<String> = [];
    if (Lua.type(state, index) != Lua.LUA_TTABLE) return values;
    var length:Int = Lua.objlen(state, index);
    for (i in 1...length + 1)
    {
      Lua.rawgeti(state, index, i);
      values.push(stringArg(state, -1, ""));
      Lua.pop(state, 1);
    }
    return values;
  }

  function callDynamicMethod(path:String, args:Array<Dynamic>):Dynamic
  {
    if (path == null) return null;
    var parts:Array<String> = splitPropertyPath(path);
    if (parts.length == 0) return null;
    var method:String = parts.pop();
    var target:Dynamic = resolveRoot(parts.shift());
    for (part in parts)
    {
      if (target == null) return null;
      target = getMember(target, part);
    }
    if (target == null) return null;

    // Psych characters expose `getAnimationName()`; V-Slice reads it through
    // the animation controller instead.
    if (method == "getAnimationName")
    {
      var controller:Dynamic = Reflect.getProperty(target, "animation");
      var current:Dynamic = controller == null ? null : Reflect.getProperty(controller, "curAnim");
      if (current != null) return Reflect.getProperty(current, "name");
      return controller == null ? null : Reflect.getProperty(controller, "name");
    }

    var callback:Dynamic = Reflect.field(target, method);
    if (!Reflect.isFunction(callback)) return null;
    try
    {
      return Reflect.callMethod(target, callback, args);
    }
    catch (error:Dynamic)
    {
      trace('Psych Lua callMethod("$path") failed: $error');
      return null;
    }
  }

  function callClassMethod(className:String, method:String, args:Array<Dynamic>):Dynamic
  {
    var classType:Class<Dynamic> = resolveLuaClass(className);
    if (classType == null) return null;
    var callback:Dynamic = Reflect.field(classType, method);
    if (!Reflect.isFunction(callback)) return null;
    try
    {
      return Reflect.callMethod(classType, callback, args);
    }
    catch (error:Dynamic)
    {
      trace('Psych Lua callMethodFromClass("$className", "$method") failed: $error');
      return null;
    }
  }

  function createInstance(tag:String, className:String, args:Array<Dynamic>):Bool
  {
    // Psych constructs characters with `objects.Character(x, y, id, isPlayer)`.
    // V-Slice builds them through the character registry instead.
    if (className == "objects.Character" || StringTools.endsWith(className, ".Character"))
    {
      var charId:String = args != null && args.length > 2 ? Std.string(args[2]) : "";
      var character:Dynamic = funkin.data.character.CharacterData.CharacterDataParser.fetchCharacter(charId);
      if (character == null || tag == null)
      {
        trace('Psych Lua createInstance("$className") failed for character "$charId"');
        return false;
      }
      if (args != null && args.length > 0) Reflect.setProperty(character, "x", dynamicFloat(args[0]));
      if (args != null && args.length > 1) Reflect.setProperty(character, "y", dynamicFloat(args[1]));
      if (args != null && args.length > 3)
      {
        var isPlayer:Bool = args[3] == true;
        var jsonFlipX:Bool = Reflect.getProperty(character, 'flipX') == true;
        // Psych: `flipX = json.flip_x != isPlayer`.
        Reflect.setProperty(character, 'flipX', jsonFlipX != isPlayer);
      }
      luaObjects.set(tag, cast character);
      return true;
    }

    var classType:Class<Dynamic> = resolveLuaClass(className);
    if (classType == null || tag == null) return false;
    try
    {
      var instance:FlxBasic = Type.createInstance(classType, args);
      luaObjects.set(tag, instance);
      return true;
    }
    catch (error:Dynamic)
    {
      trace('Psych Lua createInstance("$className") failed: $error');
      return false;
    }
  }

  function resolveLuaClass(className:String):Class<Dynamic>
  {
    if (className == null) return null;
    var direct:Class<Dynamic> = Type.resolveClass(className);
    if (direct != null) return direct;
    for (prefix in ["funkin.", "flixel.", "flixel.addons.", "openfl."])
    {
      var candidate:Class<Dynamic> = Type.resolveClass(prefix + className);
      if (candidate != null) return candidate;
    }
    return null;
  }

  function keyState(button:String, suffix:String):Bool
  {
    var controls:Dynamic = playState == null ? null : Reflect.field(playState, "controls");
    if (controls == null) return false;
    var name:String = switch ((button ?? "").toLowerCase())
    {
      case "left": "NOTE_LEFT";
      case "down": "NOTE_DOWN";
      case "up": "NOTE_UP";
      case "right": "NOTE_RIGHT";
      case "ui_left": "UI_LEFT";
      case "ui_down": "UI_DOWN";
      case "ui_up": "UI_UP";
      case "ui_right": "UI_RIGHT";
      case "accept": "ACCEPT";
      case "back": "BACK";
      case "pause": "PAUSE";
      case "reset": "RESET";
      case "volume_mute": "VOLUME_MUTE";
      case "volume_up", "volume_up_down": "VOLUME_UP";
      case "volume_down": "VOLUME_DOWN";
      default: null;
    };
    if (name == null) return false;
    return Reflect.getProperty(controls, name + suffix) == true;
  }

  function keyboardState(keyName:String, statusName:String):Bool
  {
    var key:Dynamic = FlxKey.fromStringMap.get((keyName ?? "").toUpperCase());
    if (key == null) return false;
    // FlxInputState is an enum abstract; map the name to a concrete value.
    var status:Null<FlxInputState> = switch ((statusName ?? "").toUpperCase())
    {
      case "JUST_RELEASED": FlxInputState.JUST_RELEASED;
      case "RELEASED": FlxInputState.RELEASED;
      case "JUST_PRESSED": FlxInputState.JUST_PRESSED;
      case "PRESSED": FlxInputState.PRESSED;
      default: null;
    };
    if (status == null) return false;
    return FlxG.keys.checkStatus(key, status);
  }

  function mouseButtonState(button:String, state:String):Bool
  {
    var suffix:String = switch ((button ?? "left").toLowerCase())
    {
      case "right": "Right";
      case "middle": "Middle";
      default: "";
    };
    var property:String = state + suffix;
    return Reflect.getProperty(FlxG.mouse, property) == true;
  }

  function gamepadState(id:Int, button:String, state:String):Bool
  {
    var name:String = gamepadButtonName(button);
    var pads:Array<Dynamic> = [];
    if (id < 0)
    {
      for (index in 0...FlxG.gamepads.numActiveGamepads)
      {
        var pad:Dynamic = FlxG.gamepads.getByID(index);
        if (pad != null) pads.push(pad);
      }
    }
    else
    {
      var pad:Dynamic = FlxG.gamepads.getByID(id);
      if (pad != null) pads.push(pad);
    }

    for (pad in pads)
    {
      var list:Dynamic = Reflect.field(pad, state);
      if (list != null && Reflect.getProperty(list, name) == true) return true;
    }
    return false;
  }

  function gamepadButtonName(button:String):String
  {
    return switch ((button ?? "").toLowerCase())
    {
      case "left": "DPAD_LEFT";
      case "down": "DPAD_DOWN";
      case "up": "DPAD_UP";
      case "right": "DPAD_RIGHT";
      case "accept": "A";
      case "back": "B";
      case "pause": "START";
      default: (button ?? "").toUpperCase();
    };
  }

  function gamepadAnalog(id:Int, leftStick:Bool, xAxis:Bool):Float
  {
    var pad:Null<flixel.input.gamepad.FlxGamepad> = FlxG.gamepads.getByID(id);
    if (pad == null) pad = FlxG.gamepads.firstActive;
    if (pad == null) return 0;
    var stickName:String = leftStick ? "LEFT_ANALOG_STICK" : "RIGHT_ANALOG_STICK";
    var stickId:Dynamic = FlxGamepadInputID.fromStringMap.get(stickName);
    if (stickId == null) return 0;
    var point:flixel.math.FlxPoint = pad.getAnalogAxes(stickId);
    return point == null ? 0 : (xAxis ? point.x : point.y);
  }

  function setGlobalNumber(name:String, value:Float):Void
  {
    Lua.pushnumber(lua, value);
    Lua.setglobal(lua, name);
  }

  function setGlobalString(name:String, value:String):Void
  {
    Lua.pushstring(lua, value == null ? "" : value);
    Lua.setglobal(lua, name);
  }

  function setGlobalBool(name:String, value:Bool):Void
  {
    Lua.pushboolean(lua, value);
    Lua.setglobal(lua, name);
  }

  static function globalString(target:Dynamic, field:String):String
  {
    var value:Dynamic = target == null ? null : Reflect.getProperty(target, field);
    return value == null ? "" : Std.string(value);
  }

  static function globalNumber(target:Dynamic, field:String, ?defaultValue:Float):Float
  {
    var value:Dynamic = target == null ? null : Reflect.getProperty(target, field);
    return Std.isOfType(value, Float) || Std.isOfType(value, Int) ? value : (defaultValue == null ? 0 : defaultValue);
  }

  function syncGlobals():Void
  {
    if (lua == null) return;

    if (family == NATIVE)
    {
      syncNativeGlobals();
      return;
    }

    setGlobalBool("luaDebugMode", false);
    setGlobalBool("luaDeprecatedWarnings", true);
    setGlobalString("scriptName", scriptPath == null ? "" : scriptPath);
    setGlobalString("currentModDirectory", "");
    setGlobalString("version", Constants.VERSION);
    setGlobalString("buildTarget", #if windows "windows" #elseif linux "linux" #elseif mac "mac" #else "mobile" #end);
    setGlobalNumber("screenWidth", FlxG.width);
    setGlobalNumber("screenHeight", FlxG.height);

    var conductor:Conductor = Conductor.instance;
    setGlobalNumber("curStep", conductor.currentStep);
    setGlobalNumber("curBeat", conductor.currentBeat);
    setGlobalNumber("curSection", Math.floor(conductor.currentStep / Math.max(1, conductor.stepsPerMeasure)));
    setGlobalNumber("curDecStep", conductor.getTimeInSteps(conductor.songPosition));
    setGlobalNumber("curDecBeat", conductor.getTimeInSteps(conductor.songPosition) / 4);
    setGlobalNumber("bpm", conductor.bpm);
    setGlobalNumber("curBpm", conductor.bpm);
    setGlobalNumber("crochet", conductor.beatLengthMs);
    setGlobalNumber("stepCrochet", conductor.stepLengthMs);
    setGlobalNumber("songPosition", conductor.songPosition);

    if (playState == null) return;
    var song:Dynamic = playState.currentSong;
    setGlobalString("songName", globalString(song, "songName"));
    setGlobalString("songPath", globalString(song, "id"));
    setGlobalString("loadedSongName", globalString(song, "songName"));
    setGlobalString("loadedSongPath", globalString(song, "id"));
    setGlobalNumber("songLength", globalNumber(playState, "currentSongLengthMs"));
    setGlobalString("difficulty", playState.currentDifficulty);
    setGlobalString("difficultyName", playState.currentDifficulty);
    setGlobalString("difficultyPath", playState.currentDifficulty == "normal" ? "" : '-${playState.currentDifficulty}');
    setGlobalString("curStage", Std.string(readScriptState('currentStageId', '')));
    setGlobalNumber("scrollSpeed", playState.playerStrumline == null ? 1 : playState.playerStrumline.scrollSpeed);
    setGlobalBool("startedCountdown", Reflect.getProperty(playState, "startedCountdown") == true);
    setGlobalBool("seenCutscene", Reflect.getProperty(playState, "seenCutscene") == true);
    setGlobalBool("inGameOver", readScriptState('isGameOverState', false) == true);
    var playlistClass:Class<Dynamic> = Type.resolveClass("funkin.play.PlayStatePlaylist");
    setGlobalBool("isStoryMode", playlistClass != null && Reflect.field(playlistClass, "isStoryMode") == true);
    setGlobalNumber("weekRaw", 0);
    setGlobalBool("hasVocals", playState.vocals != null);

    setGlobalNumber("health", playState.health);
    setGlobalNumber("score", playState.songScore);
    setGlobalNumber("combo", Highscore.tallies.combo);
    setGlobalNumber("misses", Highscore.tallies.missed);
    setGlobalNumber("hits", Highscore.tallies.sick + Highscore.tallies.good + Highscore.tallies.bad);
    setGlobalNumber("deaths", playState.deathCounter);
    setGlobalNumber("rating", psychRatingPercent);
    setGlobalString("ratingName", psychRatingName);
    setGlobalString("ratingFC", psychRatingFC);
    setGlobalNumber("totalPlayed", Highscore.tallies.totalNotes);
    setGlobalNumber("totalNotesHit", Highscore.tallies.totalNotesHit);

    setGlobalNumber("playbackRate", playState.playbackRate);
    setGlobalBool("botPlay", playState.isBotPlayMode);
    setGlobalBool("instakillOnMiss", false);
    setGlobalBool("practice", playState.isPracticeMode);
    // Psych scripts decide where to put the health bar, icons and score from
    // the `downscroll` global. V-Slice forces downscroll on mobile arrow
    // controls without external input, so expose the same effective value
    // instead of the raw preference. Otherwise a Psych HUD script can put the
    // score at the top and leave the bar/icons at the bottom.
    setGlobalBool("downscroll", psychDownscroll());
    setGlobalBool("middlescroll", false);
    setGlobalBool("ghostTapping", true);
    setGlobalBool("hideHud", false);
    setGlobalNumber("framerate", Preferences.framerate);
    setGlobalBool("flashingLights", Preferences.flashingLights);
    setGlobalBool("cameraZoomOnBeat", Preferences.zoomCamera);
    setGlobalBool("camZooms", Preferences.zoomCamera);
    setGlobalNumber("noteOffset", Preferences.globalOffset);
    setGlobalBool("lowQuality", false);
    setGlobalBool("shadersEnabled", true);
    pushArray(lua, ["singLEFT", "singDOWN", "singUP", "singRIGHT"]);
    Lua.setglobal(lua, "singAnimations");
    setGlobalNumber("cameraSpeed", dynamicFloat(readScriptState('cameraSpeed', 1), 1));

    var stage = playState.currentStage;
    var boyfriend:Dynamic = stage == null ? null : stage.getBoyfriend();
    var dad:Dynamic = stage == null ? null : stage.getDad();
    var girlfriend:Dynamic = stage == null ? null : stage.getGirlfriend();
    setGlobalString("boyfriendName", globalString(boyfriend, "characterId"));
    setGlobalString("dadName", globalString(dad, "characterId"));
    setGlobalString("gfName", globalString(girlfriend, "characterId"));
    setGlobalNumber("defaultBoyfriendX", globalNumber(boyfriend, "x"));
    setGlobalNumber("defaultBoyfriendY", globalNumber(boyfriend, "y"));
    setGlobalNumber("defaultOpponentX", globalNumber(dad, "x"));
    setGlobalNumber("defaultOpponentY", globalNumber(dad, "y"));
    setGlobalNumber("defaultGirlfriendX", globalNumber(girlfriend, "x"));
    setGlobalNumber("defaultGirlfriendY", globalNumber(girlfriend, "y"));

    for (i in 0...4)
    {
      setGlobalNumber('defaultPlayerStrumX$i', 732 + i * 112);
      setGlobalNumber('defaultPlayerStrumY$i', 50);
      setGlobalNumber('defaultOpponentStrumX$i', 92 + i * 112);
      setGlobalNumber('defaultOpponentStrumY$i', 50);
    }
  }

  function registerSimpleTween(state:State, property:String):Int
  {
    var tag:String = stringArg(state, 1);
    var objectTag:String = stringArg(state, 2);
    var target:Dynamic = resolveObject(objectTag);
    var startValue:Dynamic = readTweenValue(target, objectTag, property);
    addTween(tag, target, objectTag, property, startValue, valueArg(state, 3), numberArg(state, 4),
      stringArg(state, 5, "linear"), property == "color", null, 0, false, false);
    Lua.pushstring(state, tag ?? "");
    return 1;
  }

  function registerNoteTween(state:State, property:String):Int
  {
    var tag:String = stringArg(state, 1);
    var noteIndex:Int = Std.int(numberArg(state, 2));
    var note:Dynamic = noteObject(noteIndex);
    var path:String = note == null ? '' : 'note_$noteIndex';
    if (note != null) noteObjects.set(path, note);
    var startValue:Dynamic = note == null ? 0 : readTweenValue(note, path, property);
    addTween(tag, note, path, property, startValue, valueArg(state, 3), numberArg(state, 4),
      stringArg(state, 5, "linear"), false, null, 0, false, false);
    Lua.pushstring(state, tag ?? "");
    return 1;
  }

  function addTweenFromOptions(tag:String, target:Dynamic, path:String, property:String, startValue:Dynamic,
    endValue:Dynamic, duration:Float, optionsIndex:Int, state:State):Void
  {
    var ease:String = Std.string(luaTableValue(state, optionsIndex, "ease") ?? "linear");
    var complete:Dynamic = luaTableValue(state, optionsIndex, "onComplete");
    var type:String = Std.string(luaTableValue(state, optionsIndex, "type") ?? "");
    var delayValue:Dynamic = luaTableValue(state, optionsIndex, "startDelay");
    var delay:Float = delayValue == null ? 0 : Std.parseFloat(Std.string(delayValue));
    addTween(tag, target, path, property, startValue, endValue, duration, ease, property == "color",
      complete == null ? null : Std.string(complete), delay,
      type.toLowerCase() == "loop", type.toLowerCase() == "pingpong");
  }

  function addTween(tag:String, target:Dynamic, path:String, property:String, startValue:Dynamic, endValue:Dynamic,
    duration:Float, ease:String, isColor:Bool = false, ?callback:String, startDelay:Float = 0,
    loop:Bool = false, pingPong:Bool = false):Void
  {
    var start:Float = Std.isOfType(startValue, Float) || Std.isOfType(startValue, Int) ? startValue : 0;
    var end:Float = Std.isOfType(endValue, Float) || Std.isOfType(endValue, Int) ? endValue : 0;
    var tween:TweenInfo = new TweenInfo(tag ?? "", target, path ?? "", property ?? "", start, end,
      Math.max(0, duration), ease ?? "linear", isColor, callback, startDelay, loop, pingPong);
    var existingIndex:Int = -1;
    for (i in 0...activeTweens.length)
    {
      if (soundKey(activeTweens[i].tag) == soundKey(tween.tag))
      {
        existingIndex = i;
        break;
      }
    }
    if (existingIndex >= 0) activeTweens[existingIndex] = tween;
    else activeTweens.push(tween);
  }

  function stackString(index:Int):String
  {
    var message:String = Lua.tostring(lua, index);
    return message == null ? "unknown Lua error" : message;
  }

  function reportError(callback:String, message:String):Void
  {
    LuaErrorReporter.report(family, scriptPath, callback, message == null ? 'unknown error' : message);
  }

  function currentPlayState():Null<PlayState>
  {
    return Std.isOfType(FlxG.state, PlayState) ? cast FlxG.state : null;
  }

  function readScriptState(name:String, fallback:Dynamic):Dynamic
  {
    if (playState != null)
    {
      try
      {
        var value:Dynamic = Reflect.field(playState, name);
        if (value != null) return value;
      }
      catch (error:Dynamic) {}
    }
    var stored:Dynamic = scriptVars.get(name);
    return stored == null ? fallback : stored;
  }

  function writeScriptState(name:String, value:Dynamic):Void
  {
    var stored:Bool = false;
    if (playState != null)
    {
      try
      {
        if (Reflect.hasField(playState, name))
        {
          Reflect.setField(playState, name, value);
          stored = true;
        }
      }
      catch (error:Dynamic) {}
    }
    if (!stored) scriptVars.set(name, value);
  }

  function loadShaderSource(path:String):Null<String>
  {
    if (path == null || path.length == 0) return null;
    var candidates:Array<String> = [path];
    if (!StringTools.startsWith(path, 'assets/')) candidates.push('assets/$path');
    if (StringTools.startsWith(path, 'assets/')) candidates.push(path.substring(7));

    for (candidate in candidates)
    {
      try
      {
        if (Assets.exists(candidate)) return Assets.getText(candidate);
      }
      catch (error:Dynamic) {}
    }
    return null;
  }

  function hasScriptPath(path:String):Bool
  {
    var normalized:String = normalizeScriptPath(path);
    if (normalized.length == 0) return false;
    for (script in LuaScriptManager.getScripts())
    {
      if (scriptPathsMatch(script.scriptPath, path)) return true;
    }
    return false;
  }

  function syncNativeGlobals():Void
  {
    var conductor:Conductor = Conductor.instance;
    setGlobalNumber('curStep', conductor == null ? 0 : conductor.currentStep);
    setGlobalNumber('curBeat', conductor == null ? 0 : conductor.currentBeat);

    var song:Dynamic = playState == null ? null : playState.currentSong;
    setGlobalString('songName', globalString(song, 'songName'));
    setGlobalNumber('health', playState == null ? 0 : playState.health);
    setGlobalNumber('score', playState == null ? 0 : playState.songScore);
    setGlobalString('difficulty', playState == null ? '' : Std.string(playState.currentDifficulty));
  }

  function nativeGlobalName(name:String):Bool
  {
    return name == 'curStep' || name == 'curBeat' || name == 'songName'
      || name == 'health' || name == 'score' || name == 'difficulty';
  }

  function registerNativeFunctions():Void
  {
    LuaScriptManager.registerFunction(vm, scriptId, 'createSprite', function(state:State):Int
    {
      var tag:String = nativeTag(stringArg(state, 1));
      clearLuaObject(tag);
      var sprite:FlxSprite = new FlxSprite(numberArg(state, 3), numberArg(state, 4));
      var image:String = stringArg(state, 2);
      if (image != null && image.length > 0) sprite.loadGraphic(Paths.image(image));
      luaObjects.set(tag, sprite);
      Lua.pushboolean(state, true);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'createText', function(state:State):Int
    {
      var tag:String = nativeTag(stringArg(state, 1));
      clearLuaObject(tag);
      var text:String = stringArg(state, 2);
      var object:FlxText = new FlxText(numberArg(state, 4), numberArg(state, 5),
        Std.int(numberArg(state, 3, 640)), text == null ? '' : text, 16);
      luaObjects.set(tag, object);
      Lua.pushboolean(state, true);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'addSprite', function(state:State):Int
    {
      addLuaObject(stringArg(state, 1), boolArg(state, 2, false));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'removeSprite', function(state:State):Int
    {
      var tag:String = nativeTag(stringArg(state, 1));
      var object:FlxBasic = luaObjects.get(tag);
      if (object != null)
      {
        removeObjectFromParent(object, boolArg(state, 2, true));
        object.destroy();
        luaObjects.remove(tag);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'setSprite', function(state:State):Int
    {
      setProperty('${nativeTag(stringArg(state, 1))}.${stringArg(state, 2)}', valueArg(state, 3));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'getSprite', function(state:State):Int
    {
      pushValue(getProperty('${nativeTag(stringArg(state, 1))}.${stringArg(state, 2)}'));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'playSound', function(state:State):Int
    {
      var sound:String = stringArg(state, 1);
      if (sound == null || sound.length == 0)
      {
        Lua.pushnil(state);
        return 1;
      }
      var instance:FlxSound = FlxG.sound.play(Paths.sound(sound), numberArg(state, 2, 1), boolArg(state, 4));
      var tag:String = nativeTag(stringArg(state, 3));
      if (tag != null && tag.length > 0)
      {
        luaSounds.set(tag, instance);
        finishedSounds.set(tag, true);
        Lua.pushstring(state, tag);
        return 1;
      }
      Lua.pushnil(state);
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'playMusic', function(state:State):Int
    {
      var sound:String = stringArg(state, 1);
      if (sound != null && sound.length > 0)
      {
        FlxG.sound.playMusic(Paths.music(sound), numberArg(state, 2, 1), boolArg(state, 3, true));
        luaSounds.set(MUSIC_SOUND_TAG, FlxG.sound.music);
      }
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'addTween', function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var objectTag:String = stringArg(state, 2);
      var target:Dynamic = resolveObject(objectTag);

      if (Lua.type(state, 3) == Lua.LUA_TTABLE)
      {
        var duration:Float = numberArg(state, 4);
        for (property in luaTableKeys(state, 3))
        {
          var current:Dynamic = readTweenValue(target, objectTag, property);
          var value:Dynamic = luaTableValue(state, 3, property);
          if (current == null || value == null) continue;
          addTweenFromOptions(tag, target, objectTag, property, current, value, duration, 5, state);
        }
      }
      else
      {
        var property:String = stringArg(state, 3);
        var start:Dynamic = readTweenValue(target, objectTag, property);
        addTween(tag, target, objectTag, property, start, valueArg(state, 4), numberArg(state, 5),
          stringArg(state, 6, 'linear'), property == 'color', null, 0);
      }

      Lua.pushstring(state, tag ?? '');
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'setTimer', function(state:State):Int
    {
      var tag:String = stringArg(state, 1);
      var timer:TimerInfo = new TimerInfo(tag ?? '', numberArg(state, 2, 1), Std.int(numberArg(state, 3, 1)));
      var existingIndex:Int = -1;
      for (i in 0...activeTimers.length)
      {
        if (soundKey(activeTimers[i].tag) == soundKey(timer.tag))
        {
          existingIndex = i;
          break;
        }
      }
      if (existingIndex >= 0) activeTimers[existingIndex] = timer;
      else activeTimers.push(timer);
      Lua.pushstring(state, tag ?? '');
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'getProperty', function(state:State):Int
    {
      pushValue(nativeGetProperty(stringArg(state, 1)));
      return 1;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'setProperty', function(state:State):Int
    {
      nativeSetProperty(stringArg(state, 1), valueArg(state, 2));
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'setGlobal', function(state:State):Int
    {
      var name:String = stringArg(state, 1);
      if (!nativeGlobalName(name)) return 0;
      LuaScriptManager.pushValue(state, convertArg(state, 2));
      Lua.setglobal(state, name);
      return 0;
    });

    LuaScriptManager.registerFunction(vm, scriptId, 'getGlobal', function(state:State):Int
    {
      var name:String = stringArg(state, 1);
      if (!nativeGlobalName(name))
      {
        Lua.pushnil(state);
        return 1;
      }
      Lua.getglobal(state, name);
      return 1;
    });
  }

  function nativeTag(tag:String):String
  {
    if (tag == null) return '';
    return StringTools.replace(tag, '.', '');
  }

  function convertArg(state:State, index:Int):Dynamic
  {
    return llua.Convert.fromLua(state, index);
  }

  function nativeGetProperty(path:String):Dynamic
  {
    var parts:Array<String> = splitPropertyPath(path);
    if (parts.length == 0) return null;
    var target:Dynamic = resolveRoot(parts.shift());
    for (part in parts)
    {
      if (target == null) return null;
      target = getMember(target, part);
    }
    return target;
  }

  function nativeSetProperty(path:String, value:Dynamic):Void
  {
    var parts:Array<String> = splitPropertyPath(path);
    if (parts.length == 0) return;
    var root:String = parts.shift();
    var target:Dynamic = resolveRoot(root);
    if (target == null) return;
    if (parts.length == 0)
    {
      writeScriptState(root, value);
      return;
    }
    while (parts.length > 1)
    {
      target = getMember(target, parts.shift());
      if (target == null) return;
    }
    setMember(target, parts[0], value);
  }

  function addLuaObject(tag:String, inFront:Bool):Void
  {
    if (playState == null) return;
    var object:FlxBasic = luaObjects.get(nativeTag(tag));
    if (object == null) return;
    if (inFront)
    {
      playState.add(object);
      return;
    }
    var stage:Dynamic = playState.currentStage;
    if (stage != null && Reflect.isFunction(Reflect.field(stage, 'add')))
    {
      Reflect.callMethod(stage, Reflect.field(stage, 'add'), [object]);
      if (Reflect.isFunction(Reflect.field(stage, 'refresh'))) Reflect.callMethod(stage, Reflect.field(stage, 'refresh'), []);
    }
    else playState.insert(0, object);
  }
#else
  function syncGlobals():Void {}

  function setGlobalNumber(name:String, value:Float):Void {}

  function currentPlayState():Null<PlayState> return null;

  function readScriptState(name:String, fallback:Dynamic):Dynamic return fallback;

  function writeScriptState(name:String, value:Dynamic):Void {}
#end

  function spriteObject(tag:String):Null<FlxSprite>
  {
    return Std.downcast(luaObjects.get(tag), FlxSprite);
  }

  function textObject(tag:String):Dynamic
  {
    // Psych's `scoreTxt` is an FlxText. V-Slice uses FlxBitmapText, so keep
    // this dynamic and let text helpers write the common fields by reflection.
    return resolveObject(tag);
  }

  function characterSprite(name:String):Null<FlxSprite>
  {
    if (playState == null || playState.currentStage == null || name == null) return null;
    var getter:String = switch (name.toLowerCase())
    {
      case "dad", "opponent": "getDad";
      case "gf", "girlfriend": "getGirlfriend";
      default: "getBoyfriend";
    };
    var method:Dynamic = Reflect.field(playState.currentStage, getter);
    if (!Reflect.isFunction(method)) return null;
    return Std.downcast(Reflect.callMethod(playState.currentStage, method, []), FlxSprite);
  }

  function spriteFromStage(getter:String):Null<FlxSprite>
  {
    if (playState == null || playState.currentStage == null) return null;
    var method:Dynamic = Reflect.field(playState.currentStage, getter);
    if (!Reflect.isFunction(method)) return null;
    return Std.downcast(Reflect.callMethod(playState.currentStage, method, []), FlxSprite);
  }

  /**
   * Psych keeps its three characters in FlxSpriteGroups. V-Slice keeps them
   * inside the Stage group, so map those group names to the actual sprites
   * before handling `getObjectOrder()` / `setObjectOrder()`.
   */
  function psychCharacterGroup(name:String):Null<FlxSprite>
  {
    if (name == null) return null;
    return switch (name.toLowerCase())
    {
      case "boyfriendgroup", "playergroup": characterSprite("bf");
      case "dadgroup", "opponentgroup": characterSprite("dad");
      case "gfgroup", "girlfriendgroup": characterSprite("gf");
      default: null;
    };
  }

  function orderObject(name:String, ?groupName:String):FlxBasic
  {
    var groupSprite:Null<FlxSprite> = psychCharacterGroup(name);
    if (groupSprite != null) return groupSprite;

    if (groupName != null && groupName != '')
    {
      var group:Dynamic = resolveObject(groupName);
      if (group != null)
      {
        var direct:Dynamic = Reflect.field(group, name);
        if (Std.isOfType(direct, FlxBasic)) return cast direct;
      }
    }
    return Std.downcast(resolveRoot(name), FlxBasic);
  }

  function objectOrder(object:FlxBasic, ?groupName:String):Int
  {
    if (object == null || playState == null) return -1;

    if (groupName != null && groupName != '')
    {
      var group:Dynamic = resolveObject(groupName);
      if (group != null && group.members != null)
      {
        var groupMembers:Array<Dynamic> = cast group.members;
        var groupIndex:Int = groupMembers.indexOf(object);
        if (groupIndex >= 0) return groupIndex;
      }
    }

    var stage:Dynamic = playState.currentStage;
    if (stage != null && stage.members != null)
    {
      var members:Array<Dynamic> = cast stage.members;
      var stageIndex:Int = members.indexOf(object);
      if (stageIndex >= 0) return stageIndex;
    }
    return playState.members.indexOf(object);
  }

  function setPsychObjectOrder(object:FlxBasic, order:Int, ?groupName:String):Void
  {
    if (object == null || playState == null) return;

    // Psych's explicit `group` argument uses remove/insert on that group.
    if (groupName != null && groupName != '')
    {
      var group:Dynamic = resolveObject(groupName);
      if (group != null && group.members != null)
      {
        var members:Array<Dynamic> = cast group.members;
        members.remove(object);
        var clamped:Int = Std.int(Math.max(0, Math.min(order, members.length)));
        members.insert(clamped, object);
        return;
      }
    }

    var stage:Dynamic = playState.currentStage;
    if (stage != null && stage.members != null)
    {
      var members:Array<Dynamic> = cast stage.members;
      if (members.indexOf(object) >= 0)
      {
        // Respect Psych scripts: move the object to the requested order. The
        // Stage is sorted by z-index, so mirror the move there instead of
        // physically removing/reinserting children (Stage.preAdd() offsets
        // their positions when they are added again).
        var desired:Array<Dynamic> = members.copy();
        desired.remove(object);
        var clamped:Int = Std.int(Math.max(0, Math.min(order, desired.length)));
        desired.insert(clamped, object);
        for (index in 0...desired.length) desired[index].zIndex = index;
        stage.refresh();
        return;
      }
    }

    playState.remove(object, false);
    var clampedOrder:Int = Std.int(Math.max(0, Math.min(order, playState.members.length)));
    playState.insert(clampedOrder, object);
  }

  function resolveObject(tag:String):Dynamic
  {
    if (tag == null) return null;
    var object:FlxBasic = luaObjects.get(tag);
    if (object != null) return object;
    if (noteObjects.exists(tag)) return noteObjects.get(tag);
    var group:Dynamic = psychGroup(tag);
    if (group != null) return group;
    return switch (tag.toLowerCase())
    {
      case "camgame": playState == null ? null : playState.camGame;
      case "camhud": playState == null ? null : playState.camHUD;
      case "camcutscene": playState == null ? null : Reflect.field(playState, "camCutscene");
      case "scoretxt": playState == null ? null : Reflect.field(playState, "scoreText");
      case "healthbarbg": playState == null ? null : playState.healthBarBG;
      default: playState == null ? null : Reflect.field(playState, tag);
    };
  }

  function cameraForName(name:String):FlxCamera
  {
    if (playState == null) return FlxG.camera;
    return switch ((name ?? "").toLowerCase())
    {
      case "hud", "other": playState.camHUD;
      case "cutscene": Reflect.field(playState, "camCutscene");
      default: playState.camGame;
    };
  }

  function worldToScreenX(x:Float, scrollFactor:Float, camera:FlxCamera):Float
  {
    return (x - camera.scroll.x * scrollFactor) * camera.zoom + camera.x;
  }

  function worldToScreenY(y:Float, scrollFactor:Float, camera:FlxCamera):Float
  {
    return (y - camera.scroll.y * scrollFactor) * camera.zoom + camera.y;
  }

  function noteObject(index:Int):Dynamic
  {
    if (playState == null || index < 0) return null;
    var strumline:Dynamic = index < 4 ? playState.opponentStrumline : playState.playerStrumline;
    if (strumline == null) return null;
    var group:Dynamic = Reflect.field(strumline, "strumlineNotes");
    if (group == null) return null;
    var members:Array<Dynamic> = Reflect.field(group, "members");
    if (members == null) return null;
    var noteIndex:Int = index % 4;
    return noteIndex < members.length ? members[noteIndex] : null;
  }

  function readTweenValue(target:Dynamic, path:String, property:String):Float
  {
    var value:Dynamic = null;
    if (target != null)
    {
      value = StringTools.contains(property, ".")
        ? getNestedProperty(target, property)
        : getMember(target, property);
    }
    if (value == null && path != null && path.length > 0) value = getProperty('$path.$property');
    return Std.isOfType(value, Float) || Std.isOfType(value, Int) ? value : 0;
  }

  function writeTweenValue(tween:TweenInfo, value:Float):Void
  {
    if (tween.target != null)
    {
      if (StringTools.contains(tween.property, ".")) setNestedProperty(tween.target, tween.property, value);
      else setMember(tween.target, tween.property, value);
    }
    if (tween.path != null && tween.path.length > 0) setProperty('${tween.path}.${tween.property}', value);
  }

  function updateTween(tween:TweenInfo, elapsed:Float):Void
  {
    if (!tween.active) return;

    if (tween.delay > 0)
    {
      tween.delay -= elapsed;
      if (tween.delay > 0) return;
      elapsed = -tween.delay;
      tween.delay = 0;
    }

    tween.time += elapsed;
    var ratio:Float = tween.duration <= 0 ? 1 : Math.min(1, tween.time / tween.duration);
    var progress:Float = easeValue(tween.ease, ratio);
    if (tween.pingPong && tween.duration > 0)
    {
      var cycle:Int = Math.floor(tween.time / tween.duration);
      if (cycle % 2 == 1) progress = 1 - progress;
    }

    if (tween.isColor)
    {
      var from:FlxColor = FlxColor.fromInt(Std.int(tween.startValue));
      var to:FlxColor = FlxColor.fromInt(Std.int(tween.endValue));
      var red:Int = Std.int(from.red + (to.red - from.red) * progress);
      var green:Int = Std.int(from.green + (to.green - from.green) * progress);
      var blue:Int = Std.int(from.blue + (to.blue - from.blue) * progress);
      var alpha:Int = Std.int(from.alpha + (to.alpha - from.alpha) * progress);
      writeTweenValue(tween, FlxColor.fromRGB(red, green, blue, alpha));
    }
    else
    {
      writeTweenValue(tween, tween.startValue + (tween.endValue - tween.startValue) * progress);
    }

    if (ratio < 1) return;

    if (tween.loop)
    {
      tween.time = 0;
      if (tween.pingPong)
      {
        var oldStart:Float = tween.startValue;
        tween.startValue = tween.endValue;
        tween.endValue = oldStart;
      }
      return;
    }

    tween.active = false;
    callOnTweenCompleted(tween.tag);
    if (tween.callback != null && tween.callback.length > 0) call(tween.callback, [tween.tag, tween.path]);
  }

  static function easeValue(ease:String, t:Float):Float
  {
    var name:String = (ease ?? "linear").toLowerCase();
    var mode:String = "inout";
    var base:String = name;
    if (StringTools.endsWith(name, "inout"))
    {
      base = name.substring(0, name.length - 5);
      mode = "inout";
    }
    else if (StringTools.endsWith(name, "out"))
    {
      base = name.substring(0, name.length - 3);
      mode = "out";
    }
    else if (StringTools.endsWith(name, "in") && name.length > 2)
    {
      base = name.substring(0, name.length - 2);
      mode = "in";
    }

    function bounceOut(value:Float):Float
    {
      if (value < 1 / 2.75) return 7.5625 * value * value;
      if (value < 2 / 2.75)
      {
        value -= 1.5 / 2.75;
        return 7.5625 * value * value + 0.75;
      }
      if (value < 2.5 / 2.75)
      {
        value -= 2.25 / 2.75;
        return 7.5625 * value * value + 0.9375;
      }
      value -= 2.625 / 2.75;
      return 7.5625 * value * value + 0.984375;
    }

    function easeIn(value:Float):Float
    {
      return switch (base)
      {
        case "quad": value * value;
        case "cubic": value * value * value;
        case "quart": Math.pow(value, 4);
        case "quint": Math.pow(value, 5);
        case "sine": 1 - Math.cos(value * Math.PI * 0.5);
        case "expo": value <= 0 ? 0 : Math.pow(2, 10 * (value - 1));
        case "circ": 1 - Math.sqrt(Math.max(0, 1 - value * value));
        case "elastic":
          if (value <= 0) 0
          else if (value >= 1) 1
          else -Math.pow(2, 10 * (value - 1)) * Math.sin((value - 1.075) * (Math.PI * 2) / 0.3);
        case "back": value * value * ((1.70158 + 1) * value - 1.70158);
        case "bounce": 1 - bounceOut(1 - value);
        default: value;
      };
    }

    return switch (mode)
    {
      case "in": easeIn(t);
      case "out": 1 - easeIn(1 - t);
      default: t < 0.5 ? easeIn(t * 2) * 0.5 : (1 - easeIn((1 - t) * 2)) * 0.5 + 0.5;
    };
  }

  function soundKey(tag:String):String
  {
    return tag == null || tag.length == 0 ? MUSIC_SOUND_TAG : tag;
  }

  function resolveSound(tag:String):Null<FlxSound>
  {
    return luaSounds.get(soundKey(tag));
  }

  function startSoundFade(tag:String, duration:Float, fromValue:Float, toValue:Float):Void
  {
    var key:String = soundKey(tag);
    var sound:Null<FlxSound> = luaSounds.get(key);
    if (sound == null) return;
    var fade:SoundFadeInfo = new SoundFadeInfo(key, Math.max(0, duration), fromValue, toValue);
    for (i in 0...activeSoundFades.length)
    {
      if (soundKey(activeSoundFades[i].tag) == key)
      {
        activeSoundFades[i] = fade;
        return;
      }
    }
    activeSoundFades.push(fade);
  }

  function callPlayStateMethod(name:String, args:Array<Dynamic>):Void
  {
    if (playState == null) return;
    var method:Dynamic = Reflect.field(playState, name);
    if (!Reflect.isFunction(method)) return;
    Reflect.callMethod(playState, method, args);
  }

  function isExcludedValue(value:Float, excluded:String):Bool
  {
    if (excluded == null || excluded.length == 0) return false;
    for (token in excluded.split(","))
    {
      var parsed:String = StringTools.trim(token);
      if (parsed.length == 0) continue;
      if (Std.parseFloat(parsed) == value) return true;
    }
    return false;
  }

  function addToGroup(groupName:String, object:Dynamic, index:Int):Void
  {
    var group:Dynamic = resolveObject(groupName);
    if (group == null || object == null) return;
    if (Std.isOfType(group, Array))
    {
      var values:Array<Dynamic> = cast group;
      if (index < 0 || index >= values.length) values.push(object);
      else values.insert(index, object);
      return;
    }
    var methodName:String = index < 0 ? "add" : "insert";
    var method:Dynamic = Reflect.field(group, methodName);
    if (Reflect.isFunction(method))
    {
      if (index < 0) Reflect.callMethod(group, method, [object]);
      else Reflect.callMethod(group, method, [index, object]);
    }
  }

  function removeFromGroup(groupName:String, index:Int, tag:String, destroy:Bool):Void
  {
    var group:Dynamic = resolveObject(groupName);
    if (group == null) return;
    var object:Dynamic = tag == null ? null : resolveObject(tag);
    var members:Array<Dynamic> = Reflect.field(group, "members");
    if (object == null && members != null)
    {
      var targetIndex:Int = index < 0 ? members.length - 1 : index;
      if (targetIndex >= 0 && targetIndex < members.length) object = members[targetIndex];
    }
    if (object == null) return;

    if (Std.isOfType(group, Array))
    {
      var values:Array<Dynamic> = cast group;
      var arrayIndex:Int = values.indexOf(object);
      if (arrayIndex >= 0) values.splice(arrayIndex, 1);
      return;
    }
    var method:Dynamic = Reflect.field(group, "remove");
    if (Reflect.isFunction(method)) Reflect.callMethod(group, method, [object, destroy]);
  }

  function setProperty(path:String, value:Dynamic):Dynamic
  {
    // Psych's `healthBar` includes its own background. V-Slice keeps the white
    // base in a separate sprite, so move it with the bar or a HUD script ends
    // up showing the green bar and icons in one place and the base/score in
    // another.
    if (path == "healthBar.y" && playState != null && playState.healthBarBG != null)
    {
      playState.healthBarBG.y = dynamicFloat(value, playState.healthBarBG.y);
    }
    if (path == "healthBar.x" && playState != null && playState.healthBarBG != null)
    {
      playState.healthBarBG.x = dynamicFloat(value, playState.healthBarBG.x) - 4;
    }

    if (path == "cameraSpeed" || path == "gfSpeed" || path == "currentStageId" || path == "isGameOverState")
    {
      writeScriptState(path, value);
      return value;
    }

    var parts:Array<String> = splitPropertyPath(path);
    if (parts.length == 0) return value;

    var rootName:String = parts.shift();
    var target:Dynamic = resolveRoot(rootName);
    if (target == null) return value;
    if (parts.length == 0)
    {
      // Psych scripts commonly set convenience fields that only exist in
      // Psych. Keep them in script state instead of crashing on reflection.
      try
      {
        Reflect.setProperty(playState, rootName, value);
      }
      catch (error:Dynamic)
      {
        scriptVars.set(rootName, value);
      }
      return value;
    }

    while (parts.length > 1)
    {
      target = getMember(target, parts.shift());
      if (target == null) return value;
    }
    if (parts.length == 1) setMember(target, parts[0], value);
    return value;
  }

  function getProperty(path:String):Dynamic
  {
    if (path == "cameraSpeed" || path == "gfSpeed" || path == "currentStageId" || path == "isGameOverState")
      return readScriptState(path, path == "cameraSpeed" || path == "gfSpeed" ? 1 : null);
    if (path == "singAnimations") return ["singLEFT", "singDOWN", "singUP", "singRIGHT"];

    var parts:Array<String> = splitPropertyPath(path);
    if (parts.length == 0) return null;

    var value:Dynamic = resolveRoot(parts.shift());
    for (part in parts)
    {
      if (value == null) return null;
      value = getMember(value, part);
    }
    return value;
  }

  /**
   * Psych exposes a few gameplay groups directly as globals. V-Slice splits
   * them into opponent/player strumlines, so rebuild the Psych-shaped view on
   * demand instead of asking mods to change their scripts.
   */
  function psychGroup(name:String):Dynamic
  {
    if (playState == null || name == null) return null;
    switch (name.toLowerCase())
    {
      case "strumlinenotes":
        var members:Array<Dynamic> = [];
        var opponent:Dynamic = playState.opponentStrumline;
        var player:Dynamic = playState.playerStrumline;
        if (opponent != null && opponent.strumlineNotes != null)
        {
          var opponentMembers:Array<Dynamic> = cast opponent.strumlineNotes.members;
          for (note in opponentMembers) members.push(note);
        }
        if (player != null && player.strumlineNotes != null)
        {
          var playerMembers:Array<Dynamic> = cast player.strumlineNotes.members;
          for (note in playerMembers) members.push(note);
        }
        return { members: members, length: members.length };
      case "notes":
        var noteMembers:Array<Dynamic> = [];
        var noteOpponent:Dynamic = playState.opponentStrumline;
        var notePlayer:Dynamic = playState.playerStrumline;
        if (noteOpponent != null && noteOpponent.notes != null)
        {
          var noteOpponentMembers:Array<Dynamic> = cast noteOpponent.notes.members;
          for (note in noteOpponentMembers) noteMembers.push(note);
        }
        if (notePlayer != null && notePlayer.notes != null)
        {
          var notePlayerMembers:Array<Dynamic> = cast notePlayer.notes.members;
          for (note in notePlayerMembers) noteMembers.push(note);
        }
        return { members: noteMembers, length: noteMembers.length };
      default:
        return null;
    }
  }

  function resolveRoot(name:String):Dynamic
  {
    var group:Dynamic = psychGroup(name);
    if (group != null) return group;
    var groupSprite:Null<FlxSprite> = psychCharacterGroup(name);
    if (groupSprite != null) return groupSprite;
    return switch (name)
    {
      case "boyfriend": playState.currentStage == null ? null : playState.currentStage.getBoyfriend();
      case "dad": playState.currentStage == null ? null : playState.currentStage.getDad();
      case "gf", "girlfriend": playState.currentStage == null ? null : playState.currentStage.getGirlfriend();
      case "camGame": playState.camGame;
      case "camHUD": playState.camHUD;
      case "scoreTxt": Reflect.field(playState, "scoreText");
      case "healthBarBG": playState.healthBarBG;
      default:
        var object:FlxBasic = luaObjects.get(name);
        object == null ? Reflect.field(playState, name) : object;
    };
  }

  function setClassProperty(className:String, path:String, value:Dynamic):Void
  {
    var classType:Class<Dynamic> = Type.resolveClass(className);
    if (classType == null) return;
    setNestedProperty(classType, path, value);
  }

  function getClassProperty(className:String, path:String):Dynamic
  {
    // Psych scripts use this to switch to pixel-perfect rendering. V-Slice has
    // no single flag, but note styles can be pixel; expose the same query.
    if (StringTools.endsWith(className, 'PlayState') && path == 'isPixelStage')
    {
      if (playState == null) return false;
      var noteStyle:Dynamic = Reflect.field(playState, 'currentNoteStyle');
      if (noteStyle == null) noteStyle = Reflect.field(playState, 'noteStyle');
      return noteStyle != null && Reflect.field(noteStyle, 'isPixel') == true;
    }

    var classType:Class<Dynamic> = Type.resolveClass(className);
    return classType == null ? null : getNestedProperty(classType, path);
  }

  function setNestedProperty(root:Dynamic, path:String, value:Dynamic):Void
  {
    var parts:Array<String> = splitPropertyPath(path);
    if (parts.length == 0) return;
    var target:Dynamic = root;
    while (parts.length > 1)
    {
      target = getMember(target, parts.shift());
      if (target == null) return;
    }
    setMember(target, parts[0], value);
  }

  function getNestedProperty(root:Dynamic, path:String):Dynamic
  {
    var value:Dynamic = root;
    for (part in splitPropertyPath(path))
    {
      if (value == null) return null;
      value = getMember(value, part);
    }
    return value;
  }

  function splitPropertyPath(path:String):Array<String>
  {
    var normalized:String = StringTools.replace(path, "[", ".");
    normalized = StringTools.replace(normalized, "]", "");
    normalized = StringTools.replace(normalized, "'", "");
    normalized = StringTools.replace(normalized, '"', "");
    return normalized.split(".").filter(function(part:String):Bool return part.length > 0);
  }

  function getMember(target:Dynamic, name:String):Dynamic
  {
    if (Std.isOfType(target, Array))
    {
      var index:Null<Int> = Std.parseInt(name);
      var values:Array<Dynamic> = cast target;
      return index == null || index < 0 || index >= values.length ? null : values[index];
    }

    // Psych's animation controller exposes the current animation directly;
    // Flixel keeps it inside `curAnim`.
    var currentAnim:Dynamic = Reflect.getProperty(target, 'curAnim');
    if (currentAnim != null)
    {
      switch (name)
      {
        case 'name': return Reflect.getProperty(currentAnim, 'name');
        case 'finished': return Reflect.getProperty(currentAnim, 'finished');
        case 'curFrame': return Reflect.getProperty(currentAnim, 'curFrame');
        case 'numFrames': return Reflect.getProperty(currentAnim, 'numFrames');
      }
    }

    // Psych notes are plain objects with an integer `noteData`. V-Slice uses a
    // structured `noteData`, so translate the Psych-facing names before the
    // generic reflection lookup.
    var noteDataObj:Dynamic = Reflect.getProperty(target, 'noteData');
    if (noteDataObj != null && Reflect.hasField(noteDataObj, 'data'))
    {
      var psychNoteType:String = psychNoteTypeName(noteDataObj);
      switch (name)
      {
        case 'noteData': return Reflect.getProperty(noteDataObj, 'data');
        case 'mustPress': return Std.int(dynamicFloat(Reflect.getProperty(noteDataObj, 'data'), 0)) < 4;
        case 'gfNote':
          var gfKind:String = Std.string(Reflect.getProperty(noteDataObj, 'kind') ?? '').toLowerCase();
          return StringTools.contains(gfKind, 'gf') || StringTools.contains(psychNoteType.toLowerCase(), 'gf');
        case 'noAnimation':
          var animKind:String = Std.string(Reflect.getProperty(noteDataObj, 'kind') ?? '').toLowerCase();
          return StringTools.contains(animKind, 'no animation') || StringTools.contains(psychNoteType.toLowerCase(), 'no animation');
        case 'noteType': return psychNoteType;
        case 'strumTime': return Reflect.getProperty(noteDataObj, 'time');
        case 'sustainLength': return Reflect.getProperty(noteDataObj, 'length');
        case 'isSustainNote': return dynamicFloat(Reflect.getProperty(noteDataObj, 'length'), 0) > 0;
      }
    }

    var direct:Dynamic = Reflect.getProperty(target, name);
    if (direct != null) return direct;

    return switch (name)
    {
      case 'idleSuffix':
        // Psych characters expose this even when the character has no alt idle.
        '';
      case 'noteType':
        var kind:String = Reflect.getProperty(target, 'kind');
        kind == null || kind == '' ? null : kind;
      default: null;
    };
  }

  static function psychNoteTypeName(noteDataObj:Dynamic):String
  {
    var kind:String = Std.string(Reflect.getProperty(noteDataObj, 'kind') ?? '');
    var params:Array<Dynamic> = Reflect.getProperty(noteDataObj, 'params');
    if (params != null)
    {
      for (param in params)
      {
        if (param != null && Reflect.getProperty(param, 'name') == 'psychNoteType') return Std.string(Reflect.getProperty(param, 'value') ?? '');
      }
    }
    return kind;
  }

  function setMember(target:Dynamic, name:String, value:Dynamic):Void
  {
    if (Std.isOfType(target, Array))
    {
      var index:Null<Int> = Std.parseInt(name);
      var values:Array<Dynamic> = cast target;
      if (index != null && index >= 0 && index < values.length) values[index] = value;
      return;
    }

    try
    {
      Reflect.setProperty(target, name, value);
    }
    catch (error:Dynamic)
    {
      // Some Psych note/script fields have no V-Slice equivalent.
    }
  }
}

private class TweenInfo
{
  public var tag:String;
  public var target:Dynamic;
  public var path:String;
  public var property:String;
  public var startValue:Float;
  public var endValue:Float;
  public var duration:Float;
  public var time:Float = 0;
  public var delay:Float;
  public var ease:String;
  public var isColor:Bool;
  public var callback:Null<String>;
  public var loop:Bool;
  public var pingPong:Bool;
  public var active:Bool = true;

  public function new(tag:String, target:Dynamic, path:String, property:String, startValue:Float, endValue:Float,
    duration:Float, ease:String, isColor:Bool, ?callback:String, delay:Float, loop:Bool, pingPong:Bool)
  {
    this.tag = tag;
    this.target = target;
    this.path = path;
    this.property = property;
    this.startValue = startValue;
    this.endValue = endValue;
    this.duration = duration;
    this.delay = delay;
    this.ease = ease;
    this.isColor = isColor;
    this.callback = callback;
    this.loop = loop;
    this.pingPong = pingPong;
  }
}

private class TimerInfo
{
  public var tag:String;
  public var time:Float;
  public var remaining:Float;
  public var loops:Int;
  public var active:Bool = true;

  public function new(tag:String, time:Float, loops:Int)
  {
    this.tag = tag;
    this.time = Math.max(0.001, time);
    this.remaining = this.time;
    this.loops = loops;
  }
}

private class SoundFadeInfo
{
  public var tag:String;
  public var duration:Float;
  public var fromValue:Float;
  public var toValue:Float;
  public var elapsed:Float = 0;

  public function new(tag:String, duration:Float, fromValue:Float, toValue:Float)
  {
    this.tag = tag;
    this.duration = duration;
    this.fromValue = fromValue;
    this.toValue = toValue;
  }
}
