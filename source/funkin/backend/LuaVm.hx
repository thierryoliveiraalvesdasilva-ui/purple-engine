package funkin.backend;

#if cpp
import llua.State;
#end

/**
 * One Lua state. Isolated scripts own their state; `.luag` and `.luapg`
 * scripts share one state per API family. Callbacks are keyed by script id so
 * shared states never cross-call callbacks from the wrong script.
 */
@:nullSafety
class LuaVm
{
  public var key:String;
  public var family:LuaApiFamily;

  #if cpp
  public var lua:State;
  public var callbacks:Map<Int, haxe.ds.StringMap<State->Int>> = new Map();
  public var universalCallbacks:haxe.ds.StringMap<State->Int> = new haxe.ds.StringMap();
  public var registeredGlobals:haxe.ds.StringMap<Bool> = new haxe.ds.StringMap();
  public var scripts:Map<Int, PsychLuaScript> = new Map();
  public var closed:Bool = false;

  public function new(key:String, family:LuaApiFamily, lua:State)
  {
    this.key = key;
    this.family = family;
    this.lua = lua;
  }
  #else
  public function new(key:String, family:LuaApiFamily)
  {
    this.key = key;
    this.family = family;
  }
  #end
}
