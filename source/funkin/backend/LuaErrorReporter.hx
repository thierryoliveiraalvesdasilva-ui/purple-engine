package funkin.backend;

import flixel.FlxG;

/**
 * Central error sink for Lua scripts.
 *
 * Errors are logged with the script path, API family and callback name so a
 * broken script never takes down the rest of the game or the native HScript
 * mod pipeline.
 */
@:nullSafety
class LuaErrorReporter
{
  static final MAX_REPORTED_ERRORS:Int = 100;
  static var recentErrors:Array<String> = [];

  public static function report(family:LuaApiFamily, scriptPath:String, callback:String, message:String):Void
  {
    var line:String = '[${family.label()}] $callback in "$scriptPath": $message';
    recentErrors.push(line);
    if (recentErrors.length > MAX_REPORTED_ERRORS) recentErrors.shift();

    trace(line);
    FlxG.log.add(line);
  }

  public static function getRecentErrors():Array<String>
  {
    return recentErrors.copy();
  }

  public static function clear():Void
  {
    recentErrors.resize(0);
  }
}
