package funkin.backend;

#if cpp
import llua.State;
import llua.State.Lua_State;

/**
 * `llua` declares `pushcclosure` without a return type. This binding supplies
 * the real native signature so we can register Haxe callbacks as Lua C
 * functions.
 */
extern class LuaNative
{
  @:native('linc::lua::pushcclosure')
  static function pushcclosure(l:State, callback:cpp.Callable<cpp.RawPointer<Lua_State>->Int>, upvalueCount:Int):Void;
}
#end
