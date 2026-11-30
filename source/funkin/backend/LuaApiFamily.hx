package funkin.backend;

/**
 * Separates the two Lua API surfaces supported by the engine.
 *
 * The native family is the V-Slice Lua API (`.lua` and `.luag`). The Psych
 * family is the Psych Engine 1.0.4-style script API (`.luap` and `.luapg`).
 * They never share globals or function registries.
 */
@:nullSafety
enum abstract LuaApiFamily(String) from String to String
{
  public var NATIVE = 'native';
  public var PSYCH = 'psych';

  public inline function scriptIdGlobal():String
  {
    return this == PSYCH ? '__lua_psych_script_id' : '__lua_native_script_id';
  }

  public inline function sharedKey():String
  {
    return this == PSYCH ? 'psych' : 'native';
  }

  public inline function label():String
  {
    return this == PSYCH ? 'Psych Lua' : 'Lua';
  }
}
