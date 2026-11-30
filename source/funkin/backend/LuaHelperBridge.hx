package funkin.backend;

#if cpp
import flixel.FlxG;
import funkin.Conductor;
import funkin.data.event.SongEventSchema;
import funkin.data.event.SongEventSchema.SongEventSchemaField;
import funkin.play.PlayState;
import llua.Convert;
import llua.Lua;
import llua.State;
#end

/**
 * Functions shared by both Lua API families. They are registered once per VM
 * and resolved by script id at call time, so `.lua/.luag` and `.luap/.luapg`
 * never see each other's API.
 */
@:nullSafety
class LuaHelperBridge
{
  #if cpp
  public static function registerUniversalFunctions(vm:LuaVm):Void
  {
    LuaScriptManager.registerUniversal(vm, 'luaPrint', function(state:State):Int
    {
      var parts:Array<String> = [];
      var count:Int = Lua.gettop(state);
      for (i in 1...count + 1) parts.push(Std.string(Convert.fromLua(state, i)));
      var line:String = '[Lua] ${parts.join(' ')}';
      trace(line);
      FlxG.log.add(line);
      return 0;
    });

    LuaScriptManager.registerUniversal(vm, 'print', function(state:State):Int
    {
      var parts:Array<String> = [];
      var count:Int = Lua.gettop(state);
      for (i in 1...count + 1) parts.push(Std.string(Convert.fromLua(state, i)));
      var line:String = '[Lua] ${parts.join(' ')}';
      trace(line);
      FlxG.log.add(line);
      return 0;
    });

    LuaScriptManager.registerUniversal(vm, 'getData', function(state:State):Int
    {
      var key:String = stringArg(state, 1);
      var value:Dynamic = LuaScriptManager.getData(key);
      LuaScriptManager.pushValue(state, value);
      return 1;
    });

    LuaScriptManager.registerUniversal(vm, 'setData', function(state:State):Int
    {
      LuaScriptManager.setData(stringArg(state, 1), Convert.fromLua(state, 2));
      return 0;
    });

    LuaScriptManager.registerUniversal(vm, 'flushData', function(state:State):Int
    {
      LuaScriptManager.flushData();
      return 0;
    });

    LuaScriptManager.registerUniversal(vm, 'clearData', function(state:State):Int
    {
      LuaScriptManager.clearData();
      return 0;
    });

    LuaScriptManager.registerUniversal(vm, 'reloadScripts', function(state:State):Int
    {
      LuaScriptManager.reload();
      return 0;
    });

    LuaScriptManager.registerUniversal(vm, 'getRecentLuaErrors', function(state:State):Int
    {
      LuaScriptManager.pushValue(state, LuaErrorReporter.getRecentErrors());
      return 1;
    });

    LuaScriptManager.registerUniversal(vm, 'registerSongEvent', function(state:State):Int
    {
      var id:String = stringArg(state, 1);
      if (id == null || id == '') return 0;

      var title:String = stringArg(state, 2, id);
      var fields:Array<SongEventSchemaField> = [];

      if (Lua.istable(state, 3) == 1)
      {
        var index:Int = 1;
        while (true)
        {
          Lua.pushinteger(state, index);
          Lua.gettable(state, 3);
          if (Lua.isnil(state, -1) == 1)
          {
            Lua.pop(state, 1);
            break;
          }

          var raw:Dynamic = Convert.fromLua(state, -1);
          Lua.pop(state, 1);
          if (raw == null) break;

          fields.push(schemaField(raw));
          index++;
        }
      }

      var context:Null<LuaVm> = vmFromState(state);
      LuaScriptManager.registerSongEvent(id, title, new SongEventSchema(fields), null, null, context == null ? null : context.family);
      return 0;
    });

    LuaScriptManager.registerUniversal(vm, 'getSongId', function(state:State):Int
    {
      var playState:Null<PlayState> = currentPlayState();
      Lua.pushstring(state, playState == null || playState.currentSong == null ? '' : Std.string(playState.currentSong.id));
      return 1;
    });

    LuaScriptManager.registerUniversal(vm, 'getDifficulty', function(state:State):Int
    {
      var playState:Null<PlayState> = currentPlayState();
      Lua.pushstring(state, playState == null ? '' : Std.string(playState.currentDifficulty));
      return 1;
    });

    LuaScriptManager.registerUniversal(vm, 'getStep', function(state:State):Int
    {
      Lua.pushinteger(state, Conductor.instance == null ? 0 : Conductor.instance.currentStep);
      return 1;
    });

    LuaScriptManager.registerUniversal(vm, 'getBeat', function(state:State):Int
    {
      Lua.pushinteger(state, Conductor.instance == null ? 0 : Conductor.instance.currentBeat);
      return 1;
    });

    LuaScriptManager.registerUniversal(vm, 'getHealth', function(state:State):Int
    {
      var playState:Null<PlayState> = currentPlayState();
      Lua.pushnumber(state, playState == null ? 0 : playState.health);
      return 1;
    });

    LuaScriptManager.registerUniversal(vm, 'getScore', function(state:State):Int
    {
      var playState:Null<PlayState> = currentPlayState();
      Lua.pushnumber(state, playState == null ? 0 : playState.songScore);
      return 1;
    });
  }

  static function schemaField(raw:Dynamic):SongEventSchemaField
  {
    var field:SongEventSchemaField = {
      name: Std.string(fieldValue(raw, 'name')),
      title: Std.string(fieldValue(raw, 'title', fieldValue(raw, 'name'))),
      type: Std.string(fieldValue(raw, 'type', 'string'))
    };

    var min:Dynamic = fieldValue(raw, 'min');
    if (min != null) field.min = Std.parseFloat(Std.string(min));
    var max:Dynamic = fieldValue(raw, 'max');
    if (max != null) field.max = Std.parseFloat(Std.string(max));
    var step:Dynamic = fieldValue(raw, 'step');
    if (step != null) field.step = Std.parseFloat(Std.string(step));
    var units:Dynamic = fieldValue(raw, 'units');
    if (units != null) field.units = Std.string(units);
    var defaultValue:Dynamic = fieldValue(raw, 'defaultValue');
    if (defaultValue != null) field.defaultValue = defaultValue;

    return field;
  }

  static function fieldValue(raw:Dynamic, key:String, ?fallback:Dynamic):Dynamic
  {
    if (raw == null) return fallback;
    var value:Dynamic = Reflect.field(raw, key);
    return value == null ? fallback : value;
  }

  static function vmFromState(state:State):Null<LuaVm>
  {
    var key:String = Lua.tostring(state, Lua.upvalueindex(2));
    return key == null ? null : LuaScriptManager.getVm(key);
  }

  static function currentPlayState():Null<PlayState>
  {
    return Std.isOfType(FlxG.state, PlayState) ? cast FlxG.state : null;
  }

  static function stringArg(state:State, index:Int, defaultValue:String = ''):String
  {
    var value:Dynamic = Convert.fromLua(state, index);
    return value == null ? defaultValue : Std.string(value);
  }
  #end
}
