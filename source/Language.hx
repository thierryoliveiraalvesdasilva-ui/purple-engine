import funkin.Assets;
import funkin.Paths;
import funkin.save.Save;

/**
 * Lightweight localization for the game menus.
 *
 * Translation tables are parsed once, on first use, and kept in memory.
 * The selected language is stored in the regular save file so it survives
 * closing the game. Missing keys fall back to English, then to the key itself.
 */
class Language
{
  public static final ENGLISH:String = 'en';
  public static final PORTUGUESE:String = 'pt_BR';

  static var currentCode:Null<String> = null;
  static var tables:Map<String, Map<String, String>> = new Map();

  /** Currently active language code. */
  public static function getLanguage():String
  {
    if (currentCode == null)
    {
      var saved:Null<String> = null;
      try
      {
        saved = Save.instance.options.language;
      }
      catch (e:Dynamic) {}
      currentCode = normalize(saved);
    }
    return currentCode;
  }

  /** Change the active language and persist it immediately. */
  public static function setLanguage(code:String):Void
  {
    var next:String = normalize(code);
    if (next == getLanguage()) return;

    currentCode = next;
    try
    {
      Save.instance.options.language = next;
      Save.system.flush();
    }
    catch (e:Dynamic) {}
  }

  /** Translate a key into the active language. */
  public static function get(key:String):String
  {
    var code:String = getLanguage();
    var value:Null<String> = table(code).get(key);
    if (value != null) return value;

    // Fall back to English for keys not yet translated.
    if (code != ENGLISH)
    {
      value = table(ENGLISH).get(key);
      if (value != null) return value;
    }
    return key;
  }

  static inline function normalize(code:Null<String>):String
  {
    return switch (code)
    {
      case 'pt_BR' | 'pt' | 'pt-BR' | 'ptbr':
        PORTUGUESE;
      case _:
        ENGLISH;
    };
  }

  static function table(code:String):Map<String, String>
  {
    var cached:Null<Map<String, String>> = tables.get(code);
    if (cached != null) return cached;

    var result:Map<String, String> = new Map();
    try
    {
      var raw:String = Assets.getText(Paths.json('translations/$code'));
      var parsed:Dynamic = haxe.Json.parse(raw);
      for (key in Reflect.fields(parsed))
      {
        result.set(key, Std.string(Reflect.field(parsed, key)));
      }
    }
    catch (e:Dynamic)
    {
      trace('[Language] Could not load translations for $code: $e');
    }
    tables.set(code, result);
    return result;
  }
}
