package funkin.ui.options;

import flixel.FlxG;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.audio.FunkinSound;
import funkin.ui.AtlasText.AtlasFont;
import funkin.ui.Page;
import funkin.ui.TextMenuList;
#if FEATURE_TOUCH_CONTROLS
import funkin.mobile.ui.FunkinBackButton;
#end

/**
 * Options sub-page containing the language selector.
 */
class LanguageMenu extends Page<OptionsState.OptionsMenuPageName>
{
  var items:TextMenuList;

  public function new()
  {
    super();
    add(items = new TextMenuList());

    var englishLabel:String = Language.get('language.english');
    var portugueseLabel:String = Language.get('language.portuguese');
    var current:String = Language.getLanguage();

    var enItem = items.createItem(0, 180, current == Language.ENGLISH ? '> ' + englishLabel : englishLabel, AtlasFont.BOLD, function()
    {
      selectLanguage(Language.ENGLISH);
    });
    enItem.screenCenter(X);

    var ptItem = items.createItem(0, 290, current == Language.PORTUGUESE ? '> ' + portugueseLabel : portugueseLabel, AtlasFont.BOLD, function()
    {
      selectLanguage(Language.PORTUGUESE);
    });
    ptItem.screenCenter(X);

    #if NO_FEATURE_TOUCH_CONTROLS
    var exitItem = items.createItem(0, 400, Language.get('options.exit'), AtlasFont.BOLD, exit);
    exitItem.screenCenter(X);
    #end

    items.selectItem(current == Language.PORTUGUESE ? 1 : 0);

    var description = new FlxText(0, 520, FlxG.width - 80, Language.get('language.description'), 28);
    description.setFormat(Paths.font('vcr.ttf'), 28, FlxColor.WHITE, FlxTextAlign.CENTER);
    description.screenCenter(X);
    add(description);

    #if FEATURE_TOUCH_CONTROLS
    add(new FunkinBackButton(FlxG.width - 230, FlxG.height - 200, exit, 1.0));
    #end
  }

  function selectLanguage(code:String):Void
  {
    if (code == Language.getLanguage()) return;

    FunkinSound.playOnce(Paths.sound('confirmMenu'));
    Language.setLanguage(code);
    OptionsState.reopenLanguagePage = true;
    // Rebuild the options screen so every label switches immediately.
    // The game itself is not restarted.
    haxe.Timer.delay(() -> FlxG.resetState(), 0);
  }
}
