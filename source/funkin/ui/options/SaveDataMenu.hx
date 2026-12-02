package funkin.ui.options;

#if FEATURE_NEWGROUNDS
import funkin.api.newgrounds.NewgroundsClient;
#end
import funkin.save.Save;

class SaveDataMenu extends Page<OptionsState.OptionsMenuPageName>
{
  var items:TextMenuList;

  public function new()
  {
    super();

    add(items = new TextMenuList());

    createItem(Language.get('options.clearSaveData'), openSaveDataPrompt);

    #if FEATURE_NEWGROUNDS
    if (NewgroundsClient.instance.isLoggedIn())
    {
      createItem(Language.get('save.loadNG'), function()
      {
        openConfirmPrompt(Language.get('save.willOverwrite') + '\n' + Language.get('save.allYourData') + '\n' + Language.get('save.sure'), Language.get('common.overwrite'),
          () -> Save.loadFromNewgrounds(() -> FlxG.switchState(() -> new funkin.InitState())));
      });

      createItem(Language.get('save.saveNG'), function()
      {
        openConfirmPrompt(Language.get('save.willOverwrite') + '\n' + Language.get('save.allSavedData') + '\n' + Language.get('save.onNG'), Language.get('common.overwrite'), function()
        {
          Save.saveToNewgrounds();
        });
      });

      createItem(Language.get('save.clearNG'), function()
      {
        openConfirmPrompt(Language.get('save.willDelete') + '\n' + Language.get('save.allSavedData') + '\n' + Language.get('save.onNG'), Language.get('common.delete'), function()
        {
          funkin.api.newgrounds.NGSaveSlot.instance.clear();
        });
      });
    }
    #end

    createItem(Language.get('options.exit'), exit);
  }

  function createItem(name:String, callback:Void->Void, fireInstantly = false)
  {
    var item = items.createItem(0, 100 + items.length * 100, name, BOLD, callback);
    item.fireInstantly = fireInstantly;
    item.screenCenter(X);
    return item;
  }

  override function update(elapsed:Float)
  {
    enabled = (prompt == null);
    super.update(elapsed);
  }

  override function set_enabled(value:Bool)
  {
    items.enabled = value;
    return super.set_enabled(value);
  }

  var prompt:Prompt;

  function openConfirmPrompt(text:String, yesText:String, onYes:Void->Void, ?groupToOpenOn:Null<flixel.group.FlxGroup>):Void
  {
    if (prompt != null) return;

    prompt = new Prompt(text, Custom(yesText, Language.get('common.cancel')));
    prompt.create();
    prompt.createBgFromMargin(100, 0xFFFAFD6D);
    prompt.back.scrollFactor.set(0, 0);
    FlxG.state.add(prompt);
    // Disable page navigation while the prompt is open
    codex.currentPage.enabled = false;

    final closePrompt:()->Void = () -> {
      codex.currentPage.enabled = true;
      prompt.close();
      prompt.destroy();
      prompt = null;
    };

    prompt.onYes = function()
    {
      onYes();

      closePrompt();
    };

    prompt.onNo = closePrompt;
  }

  public function openSaveDataPrompt()
  {
    openConfirmPrompt(Language.get('save.willDelete') + '\n' + Language.get('save.allYourData') + '\n' + Language.get('save.sure'), Language.get('common.delete'), function()
    {
      // Clear the save data.
      Save.clearData();

      FlxG.switchState(() -> new funkin.InitState());
    });
  }

  /**
   * True if this page has multiple options, excluding the exit option.
   * If false, there's no reason to ever show this page.
   */
  public function hasMultipleOptions():Bool
  {
    return items.length > 2;
  }
}
