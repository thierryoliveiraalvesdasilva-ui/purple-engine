package funkin.backend;

/**
 * The four Lua script flavours exposed to mods.
 *
 * `.lua` / `.luag` use the engine's native Lua API.
 * `.luap` / `.luapg` use the Psych Engine 1.0.4-style script API.
 * The "g" variants share one Lua state per API family instead of getting a
 * private state. Shared states are isolated from each other.
 */
@:nullSafety
enum abstract LuaScriptKind(String) from String to String
{
  public var NATIVE_ISOLATED = 'native_isolated';
  public var NATIVE_SHARED = 'native_shared';
  public var PSYCH_ISOLATED = 'psych_isolated';
  public var PSYCH_SHARED = 'psych_shared';

  public static function fromExtension(path:Null<String>):Null<LuaScriptKind>
  {
    if (path == null) return null;

    var lower:String = path.toLowerCase();
    if (StringTools.endsWith(lower, '.luag')) return NATIVE_SHARED;
    if (StringTools.endsWith(lower, '.luapg')) return PSYCH_SHARED;
    if (StringTools.endsWith(lower, '.luap')) return PSYCH_ISOLATED;
    if (StringTools.endsWith(lower, '.lua')) return NATIVE_ISOLATED;
    return null;
  }

  public var family(get, never):LuaApiFamily;

  function get_family():LuaApiFamily
  {
    return isPsych() ? PSYCH : NATIVE;
  }

  public inline function isPsych():Bool
  {
    return this == PSYCH_ISOLATED || this == PSYCH_SHARED;
  }

  public inline function isShared():Bool
  {
    return this == NATIVE_SHARED || this == PSYCH_SHARED;
  }

  public inline function label():String
  {
    if (this == NATIVE_ISOLATED) return '.lua';
    if (this == NATIVE_SHARED) return '.luag';
    if (this == PSYCH_ISOLATED) return '.luap';
    return '.luapg';
  }
}
