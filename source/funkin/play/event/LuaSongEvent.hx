package funkin.play.event;

import funkin.backend.LuaEventDefinition;
import funkin.data.event.SongEventSchema;
import funkin.data.song.SongData.SongEventData;

#if cpp
import funkin.backend.LuaScriptManager;
#end

/**
 * A Chart Editor event whose title, schema and handler come from a Lua script.
 *
 * This is a normal V-Slice `SongEvent`, so it automatically appears in the
 * Chart Editor's event dropdown and uses the existing schema UI. Lua scripts
 * register definitions at load time; no Psych chart/event format is involved.
 */
@:nullSafety
class LuaSongEvent extends SongEvent
{
  static var definitions:Map<String, LuaEventDefinition> = new Map();

  public static function registerDefinition(definition:LuaEventDefinition):Void
  {
    if (definition == null || definition.id == null || definition.id == '') return;
    definitions.set(definition.id, definition);
  }

  public static function clearDefinitions():Void
  {
    definitions = new Map();
  }

  public static function instantiateDefinitions():Array<SongEvent>
  {
    var result:Array<SongEvent> = [];
    for (definition in definitions)
    {
      var event:LuaSongEvent = new LuaSongEvent(definition.id);
      event.definition = definition;
      result.push(event);
    }
    return result;
  }

  var definition:Null<LuaEventDefinition>;

  public function new(id:String)
  {
    super(id);
    this.id = id;
  }

  override public function handleEvent(data:SongEventData):Void
  {
    #if cpp
    LuaScriptManager.dispatchSongEvent(this.id, data);
    #end
  }

  override public function getTitle():String
  {
    return definition != null && definition.title != null ? definition.title : super.getTitle();
  }

  override public function getIconPath():String
  {
    return definition != null && definition.icon != null && definition.icon != '' ? definition.icon : super.getIconPath();
  }

  override public function getEventSchema():SongEventSchema
  {
    return definition != null && definition.schema != null ? definition.schema : super.getEventSchema();
  }
}
