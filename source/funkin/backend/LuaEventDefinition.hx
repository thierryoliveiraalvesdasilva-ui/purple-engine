package funkin.backend;

import funkin.data.event.SongEventSchema;

/**
 * A custom Chart Editor event contributed by a Lua script.
 */
typedef LuaEventDefinition =
{
  id:String,
  title:String,
  ?schema:SongEventSchema,
  ?icon:String,
  ?scriptPath:String,
  ?family:LuaApiFamily
}
