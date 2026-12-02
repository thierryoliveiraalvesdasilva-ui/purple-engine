package funkin.ui.debug.character;

#if FEATURE_CHARACTER_EDITOR

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.audio.FunkinSound;
import funkin.data.character.CharacterData.CharacterData;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.input.Cursor;
import funkin.save.Save;
import haxe.ui.backend.flixel.UIState;
import funkin.ui.debug.DebugMenuSubState;
import funkin.ui.haxeui.EditorMobileSupport;
import funkin.util.FileUtil;
import haxe.Json;
import haxe.ui.RuntimeComponentBuilder;
import haxe.ui.components.Button;
import haxe.ui.components.CheckBox;
import haxe.ui.components.DropDown;
import haxe.ui.components.Image;
import haxe.ui.components.Label;
import haxe.ui.components.NumberStepper;
import haxe.ui.components.OptionStepper;
import haxe.ui.components.TextField;
import haxe.ui.containers.ListView;
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialog.DialogButton;
import haxe.ui.containers.dialogs.Dialogs;
import haxe.ui.containers.dialogs.MessageBox.MessageBoxType;
import haxe.ui.containers.menus.MenuBar;
import haxe.ui.containers.menus.MenuItem;
import haxe.ui.core.Screen;
import haxe.ui.data.ArrayDataSource;
import haxe.ui.events.UIEvent;
import haxe.ui.notifications.NotificationManager;
import haxe.ui.notifications.NotificationType;
import openfl.net.FileFilter;

using StringTools;

/**
 * Native V-Slice character editor, ported from the Nova Character Editor mod.
 *
 * All files for this editor live under source/funkin/ui/debug/character and
 * assets/preload/data/ui/character-editor / images/ui/character-editor.
 */
class CharacterEditorState extends UIState
{
  static inline final SAVE_MOD_ID:String = 'character-editor';
  static inline final SAVE_KEY:String = 'characterEditor';
  static inline final CHARACTER_DATA_VERSION:String = '1.0.6';
  static final CAM_BOUNDS:Int = 1280;

  // Cameras
  var camHUD:FlxCamera;
  var camMenu:FlxCamera;

  // UI
  var menuBar:MenuBar;
  var welcomeDialog:Dialog;
  var animationDialog:Dialog;
  var iconDialog:Dialog;
  var charNameField:TextField;
  var charAssetPath:TextField;
  var charStartAnim:TextField;
  var charRenderTypeStepper:OptionStepper;
  var charIsPixel:CheckBox;
  var charSingTimeStepper:NumberStepper;
  var charDanceTimeStepper:NumberStepper;
  var charScaleStepper:NumberStepper;
  var charFlipX:CheckBox;
  var charOffsetXStepper:NumberStepper;
  var charOffsetYStepper:NumberStepper;
  var charCamOffsetXStepper:NumberStepper;
  var charCamOffsetYStepper:NumberStepper;
  var charGlobalOffsetXStepper:NumberStepper;
  var charGlobalOffsetYStepper:NumberStepper;
  var charAnimationList:ListView;
  var addAnimationButton:Button;

  // Animation dialog fields
  var animNameField:TextField;
  var animPrefixField:TextField;
  var animAssetPathField:TextField;
  var animIndicesField:TextField;
  var animFrameRateStepper:NumberStepper;
  var animLoopedCheck:CheckBox;
  var animFlipXCheck:CheckBox;
  var animOffsetXStepper:NumberStepper;
  var animOffsetYStepper:NumberStepper;

  // Icon dialog fields
  var iconIDField:TextField;
  var iconOffsetXStepper:NumberStepper;
  var iconOffsetYStepper:NumberStepper;
  var iconScaleStepper:NumberStepper;
  var iconFlipXCheck:CheckBox;
  var iconIsPixelCheck:CheckBox;
  var iconShouldBopCheck:CheckBox;

  // Data/state
  var charData:CharacterData;
  var charID:String = 'newCharacter';
  var savedDataJson:String = '';
  var currentAnimation:String = 'idle';
  var previousAnimation:String = 'idle';
  var curGhosts:Int = 0;
  var isFlipped:Bool = false;
  var isOffsetMode:Bool = false;
  var playedSound:Bool = false;
  var paused:Bool = false;
  var blockInput:Bool = false;

  // Preview objects
  var bg:FlxSprite;
  var camFollow:FlxSprite;
  var camIndicator:FlxSprite;
  var charPosIndicator:FlxSprite;
  var editingCharacter:CharacterEditorPreview;
  var ghostGroup:FlxSpriteGroup;
  var charOffsetText:FlxText;
  var camOffsetText:FlxText;
  var globalOffsetText:FlxText;
  var animationNameText:FlxText;

  // Animation dialog state
  var editingAnimationIndex:Int = -1;

  public function new()
  {
    super();
  }

  override function create():Void
  {
    super.create();

    #if mobile
    EditorMobileSupport.prepare();
    #end

    bgColor = 0xFF585552;

    camMenu = new FlxCamera();
    camMenu.bgColor = 0x0;
    camHUD = new FlxCamera();
    camHUD.bgColor = 0x0;
    FlxG.cameras.reset(camMenu);
    FlxG.cameras.add(camHUD, false);
    FlxG.cameras.setDefaultDrawTarget(camMenu, true);

    setupStage();
    buildUI();
    setupWelcomeDialog();

    FunkinSound.playMusic('chartEditorLoop',
      {
        startingVolume: 0,
        overrideExisting: true,
        restartTrack: false,
        persist: true,
        loop: true
      });
    if (FlxG.sound.music != null) FlxG.sound.music.fadeIn(0.5, 0, 1);

    Cursor.show();

    #if mobile
    EditorMobileSupport.addBackButton(this, exitEditor);
    #end
  }

  function setupStage():Void
  {
    bg = new FlxSprite().loadGraphic(Paths.image('ui/character-editor/bg'));
    bg.screenCenter();
    bg.scrollFactor.set(0, 0);
    add(bg);

    camFollow = new FlxSprite(0, 0).makeGraphic(5, 5, FlxColor.WHITE);
    camFollow.screenCenter();
    add(camFollow);

    charPosIndicator = new FlxSprite().makeGraphic(5, 5, FlxColor.RED);
    charPosIndicator.screenCenter();
    add(charPosIndicator);

    ghostGroup = new FlxSpriteGroup();
    add(ghostGroup);

    camIndicator = new FlxSprite().makeGraphic(32, 32, FlxColor.WHITE);
    camIndicator.alpha = 0.6;
    camIndicator.visible = false;
    add(camIndicator);

    charOffsetText = new FlxText(10, FlxG.height - 120, 0, '', 16);
    charOffsetText.cameras = [camHUD];
    charOffsetText.scrollFactor.set();
    add(charOffsetText);

    camOffsetText = new FlxText(10, FlxG.height - 95, 0, '', 16);
    camOffsetText.cameras = [camHUD];
    camOffsetText.scrollFactor.set();
    add(camOffsetText);

    globalOffsetText = new FlxText(10, FlxG.height - 70, 0, '', 16);
    globalOffsetText.cameras = [camHUD];
    globalOffsetText.scrollFactor.set();
    add(globalOffsetText);

    animationNameText = new FlxText(10, 40, 0, '', 20);
    animationNameText.cameras = [camHUD];
    animationNameText.scrollFactor.set();
    add(animationNameText);

    FlxG.camera.follow(camFollow, LOCKON, 0.1);
    FlxG.camera.zoom = 0.7;
  }

  function buildUI():Void
  {
    menuBar = cast RuntimeComponentBuilder.fromAsset(Paths.ui('character-editor/menubar'));
    menuBar.cameras = [camHUD];
    add(menuBar);

    bindMenuItem('newCharacter', function(_) newCharacter());
    bindMenuItem('saveCharacter', function(_) saveCharacter());
    #if !mobile
    bindMenuItem('saveFilePsych', function(_) saveCharacterPsychDesktop());
    bindMenuItem('saveFileCNE', function(_) saveCharacterCNEDesktop());
    #end
    bindMenuItem('exitToMenu', function(_) exitEditor());
    bindMenuItem('editHealthIcon', function(_) openIconDialog());
    bindMenuItem('editCopyOffests', function(_) copyOffsets());
    bindMenuItem('editPasteOffests', function(_) pasteOffsets());
    bindMenuItem('editLockCam', function(_) isOffsetMode = !isOffsetMode);
    bindMenuItem('helpUserGuide', function(_) openUserGuide());
    bindMenuItem('helpGoToWiki', function(_) openUrl('https://funkincrew.github.io/funkin-modding-docs/'));

    var charWindow = RuntimeComponentBuilder.fromAsset(Paths.ui('character-editor/characterDataWindow'));
    charWindow.cameras = [camHUD];
    charWindow.x = FlxG.width - 360;
    charWindow.y = 40;
    add(charWindow);

    charNameField = charWindow.findComponent('charNameField', TextField);
    charAssetPath = charWindow.findComponent('charAssetPath', TextField);
    charStartAnim = charWindow.findComponent('charStartAnim', TextField);
    charRenderTypeStepper = charWindow.findComponent('charRenderTypeStepper', OptionStepper);
    charIsPixel = charWindow.findComponent('charIsPixel', CheckBox);
    charSingTimeStepper = charWindow.findComponent('charSingTimeStepper', NumberStepper);
    charDanceTimeStepper = charWindow.findComponent('charDanceTimeStepper', NumberStepper);
    charScaleStepper = charWindow.findComponent('charScaleStepper', NumberStepper);
    charFlipX = charWindow.findComponent('charFlipX', CheckBox);
    charOffsetXStepper = charWindow.findComponent('charOffsetXStepper', NumberStepper);
    charOffsetYStepper = charWindow.findComponent('charOffsetYStepper', NumberStepper);
    charCamOffsetXStepper = charWindow.findComponent('charCamOffsetXStepper', NumberStepper);
    charCamOffsetYStepper = charWindow.findComponent('charCamOffsetYStepper', NumberStepper);
    charGlobalOffsetXStepper = charWindow.findComponent('charGlobalOffsetXStepper', NumberStepper);
    charGlobalOffsetYStepper = charWindow.findComponent('charGlobalOffsetYStepper', NumberStepper);
    charAnimationList = charWindow.findComponent('charAnimationList', ListView);
    addAnimationButton = charWindow.findComponent('addAnimationButton', Button);

    bindFieldChanges();
    setupRenderTypeOptions();
    addAnimationButton.onClick = function(_) openAnimationDialog(-1);
  }

  function bindMenuItem(id:String, callback:UIEvent->Void):Void
  {
    var item:MenuItem = menuBar.findComponent(id, MenuItem);
    if (item != null) item.onClick = callback;
  }

  /**
   * HaxeUI components dispatch CHANGE while they validate. Reading another
   * component's value from inside that callback can call invalidate() during
   * validation and trigger an infinite syncValidation loop on mobile. Defer the
   * read to the next frame so the UI can finish validating first.
   */
  function deferFieldChange(callback:Void->Void):Void
  {
    if (blockInput || charData == null) return;
    haxe.Timer.delay(callback, 0);
  }

  /**
   * The XML must not contain <data> for this stepper: HaxeUI validates the
   * dataSource while the screen is already validating and throws
   * "syncValidation returned too many times" on mobile. Populate it one frame
   * later, after the initial validation has finished.
   */
  function setupRenderTypeOptions():Void
  {
    if (charRenderTypeStepper == null) return;

    haxe.Timer.delay(() ->
    {
      if (charRenderTypeStepper == null) return;

      var dataSource = new ArrayDataSource<Dynamic>();
      dataSource.add({text: 'Sparrow', value: 'Sparrow'});
      dataSource.add({text: 'Texture Atlas', value: 'Texture Atlas'});
      charRenderTypeStepper.dataSource = dataSource;
      charRenderTypeStepper.selectedIndex = 0;
    }, 0);
  }

  function bindFieldChanges():Void
  {
    if (charNameField != null) charNameField.onChange = function(_) deferFieldChange(function() charData.name = charNameField.text);
    if (charAssetPath != null) charAssetPath.onChange = function(_) deferFieldChange(function() charData.assetPath = charAssetPath.text);
    if (charStartAnim != null) charStartAnim.onChange = function(_) deferFieldChange(function() charData.startingAnimation = charStartAnim.text);
    if (charRenderTypeStepper != null) charRenderTypeStepper.onChange = function(_) deferFieldChange(function() charData.renderType = getRenderTypeValue());
    if (charIsPixel != null) charIsPixel.onChange = function(_) deferFieldChange(function() charData.isPixel = charIsPixel.selected);
    if (charSingTimeStepper != null) charSingTimeStepper.onChange = function(_) deferFieldChange(function() charData.singTime = charSingTimeStepper.pos);
    if (charDanceTimeStepper != null) charDanceTimeStepper.onChange = function(_) deferFieldChange(function() charData.danceEvery = charDanceTimeStepper.pos);
    if (charScaleStepper != null) charScaleStepper.onChange = function(_) deferFieldChange(function() applyScaleFromUI());
    if (charFlipX != null) charFlipX.onChange = function(_) deferFieldChange(function() applyFlipXFromUI());
    if (charOffsetXStepper != null) charOffsetXStepper.onChange = function(_) deferFieldChange(function() applyCurrentAnimationOffsetFromUI());
    if (charOffsetYStepper != null) charOffsetYStepper.onChange = function(_) deferFieldChange(function() applyCurrentAnimationOffsetFromUI());
    if (charCamOffsetXStepper != null) charCamOffsetXStepper.onChange = function(_) deferFieldChange(function() applyCameraOffsetFromUI());
    if (charCamOffsetYStepper != null) charCamOffsetYStepper.onChange = function(_) deferFieldChange(function() applyCameraOffsetFromUI());
    if (charGlobalOffsetXStepper != null) charGlobalOffsetXStepper.onChange = function(_) deferFieldChange(function() applyGlobalOffsetFromUI());
    if (charGlobalOffsetYStepper != null) charGlobalOffsetYStepper.onChange = function(_) deferFieldChange(function() applyGlobalOffsetFromUI());
    if (charAnimationList != null) charAnimationList.onChange = function(_) deferFieldChange(function() onAnimationSelected());
  }

  function setupWelcomeDialog():Void
  {
    welcomeDialog = cast RuntimeComponentBuilder.fromAsset(Paths.ui('character-editor/dialogs/welcome'));
    welcomeDialog.cameras = [camHUD];
    welcomeDialog.closable = false;

    bindWelcomeButton('splashCreateSparrow', function(_) createFromTemplate('sparrow'));
    bindWelcomeButton('splashCreateAnimateAtlas', function(_) createFromTemplate('animateatlas'));
    bindWelcomeButton('splashImportCharacterCNE', function(_) #if !mobile browseCodenameDesktop() #else notify('Desktop only', 'Use JSON paste or character ID on mobile.', NotificationType.Warning) #end);
    bindWelcomeButton('splashImportCharacterPsych', function(_) #if !mobile browsePsychDesktop() #else notify('Desktop only', 'Use JSON paste or character ID on mobile.', NotificationType.Warning) #end);
    bindWelcomeButton('splashImportJsonBtn', function(_) importFromJsonField());
    bindWelcomeButton('splashImportCharIdBtn', function(_) importFromCharIdField());
    #if !mobile
    bindWelcomeButton('splashBrowseBackups', function(_) browseBackupDesktop());
    #end

    var recentContainer = welcomeDialog.findComponent('splashRecentContainer');
    if (recentContainer != null)
    {
      var ids:Array<String> = CharacterDataParser.listCharacterIds();
      ids.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : 1);
      var count:Int = 0;
      for (id in ids)
      {
        if (count++ > 60) break;
        var btn:Button = new Button();
        btn.text = id;
        btn.percentWidth = 100;
        btn.onClick = function(_) loadCharacter(id);
        recentContainer.addComponent(btn);
      }
    }

    Screen.instance.addComponent(welcomeDialog);
    welcomeDialog.showDialog(false);
  }

  function bindWelcomeButton(id:String, callback:UIEvent->Void):Void
  {
    var btn = welcomeDialog.findComponent(id);
    if (btn != null) btn.onClick = callback;
  }

  function closeWelcomeDialog():Void
  {
    if (welcomeDialog == null) return;
    try
    {
      welcomeDialog.hideDialog(DialogButton.CANCEL);
    }
    catch (e:Dynamic) {}
    try
    {
      Screen.instance.removeComponent(welcomeDialog, true);
    }
    catch (e:Dynamic) {}
    welcomeDialog = null;
  }

  function createFromTemplate(renderType:String):Void
  {
    charID = 'newCharacter';
    charData = CharacterEditorSerialization.normalize({
      name: 'New Character',
      version: CHARACTER_DATA_VERSION,
      assetPath: renderType == 'animateatlas' ? 'characters/bf' : 'characters/bf',
      renderType: renderType,
      singTime: 8.0,
      isPixel: false,
      scale: 1,
      healthIcon: {id: 'face'},
      animations: [
        {name: 'idle', prefix: 'BF idle dance', offsets: [0, 0], frameRate: 24, looped: false, flipX: false, flipY: false}
      ],
      startingAnimation: 'idle',
      flipX: false
    }, charID);
    finishLoad();
  }

  // --- Public API required by task ---

  public function saveCharacter():Void
  {
    if (charData == null) return;

    syncDataFromUI();
    charData.version = CharacterDataParser.CHARACTER_DATA_VERSION; // engine loadable
    var json:String = CharacterEditorSerialization.toJson(charData);

    #if !mobile
    saveCharacterDesktop(json);
    #else
    savedDataJson = json;
    saveCharacterMobile(json);
    notify('Character saved', 'Saved ${charData.name ?? charID}', NotificationType.Success);
    #end
  }

  public function loadCharacter(id:String):Void
  {
    var data:CharacterData = null;
    try
    {
      data = CharacterDataParser.fetchCharacterData(id);
    }
    catch (e:Dynamic)
    {
      data = null;
    }

    if (data == null)
    {
      notify('Character not found', 'Could not load character "$id".', NotificationType.Error);
      return;
    }

    charID = id;
    charData = CharacterEditorSerialization.clone(data);
    finishLoad();
  }

  public function newCharacter():Void
  {
    if (hasUnsavedChanges())
    {
      #if !mobile
      Dialogs.messageBox('You have unsaved changes. Create a new character anyway?', 'Unsaved Changes', MessageBoxType.TYPE_YESNO, true, function(button)
      {
        if (button == DialogButton.YES) showWelcomeAgain();
      });
      #else
      showWelcomeAgain();
      #end
      return;
    }

    showWelcomeAgain();
  }

  public function exitEditor():Void
  {
    if (hasUnsavedChanges())
    {
      #if !mobile
      Dialogs.messageBox('You have unsaved changes. Exit anyway?', 'Unsaved Changes', MessageBoxType.TYPE_YESNO, true, function(button)
      {
        if (button == DialogButton.YES) doExit();
      });
      #else
      doExit();
      #end
      return;
    }

    doExit();
  }

  // --- Save implementations ---

  function saveCharacterDesktop(json:String):Void
  {
    var defaultPath:String = '${charID}.json';
    try
    {
      FileUtil.saveFile('Save Character', haxe.io.Bytes.ofString(json), [new FileFilter('JSON Files', '*.json')], function(path)
      {
        savedDataJson = json;
        notify('Character saved', 'Saved ${charData.name ?? charID}', NotificationType.Success);
      }, function() {}, defaultPath);
    }
    catch (e:Dynamic)
    {
      trace('[CharacterEditor] Desktop save failed: $e');
      notify('Save failed', '$e', NotificationType.Error);
    }
  }

  function saveCharacterMobile(json:String):Void
  {
    var envelope:Dynamic = Save.instance.getModOptions(SAVE_MOD_ID);
    if (envelope == null) envelope = {};
    if (envelope.characters == null) envelope.characters = {};

    var chars:Dynamic = envelope.characters;
    Reflect.setField(chars, charID, {
      id: charID,
      version: CHARACTER_DATA_VERSION,
      savedAt: Date.now().toString(),
      characterData: Json.parse(json)
    });

    Save.instance.setModOptions(SAVE_MOD_ID, envelope);
    Save.instance.flush();
  }

  #if !mobile
  function saveCharacterPsychDesktop():Void
  {
    notify('Not implemented', 'Psych export is not available in this native port yet.', NotificationType.Warning);
  }

  function saveCharacterCNEDesktop():Void
  {
    notify('Not implemented', 'CNE export is not available in this native port yet.', NotificationType.Warning);
  }

  function browseBackupDesktop():Void
  {
    browseDesktopFile([new FileFilter('JSON', '*.json')], function(name:String, text:String) {
      var parsed:Dynamic = Json.parse(text);
      if (parsed != null && parsed.characterData != null) parsed = parsed.characterData;
      charID = name.replace('.json', '');
      charData = CharacterEditorSerialization.normalize(parsed, charID);
      finishLoad();
    });
  }

  function browseCodenameDesktop():Void
  {
    browseDesktopFile([new FileFilter('XML', '*.xml')], function(name:String, text:String) {
      var xml:Xml = Xml.parse(text);
      charID = name.replace('.xml', '');
      charData = CharacterEditorConverters.charFromCNE(xml, charID);
      finishLoad();
    });
  }

  function browsePsychDesktop():Void
  {
    browseDesktopFile([new FileFilter('JSON', '*.json')], function(name:String, text:String) {
      charID = name.replace('.json', '');
      charData = CharacterEditorConverters.charFromPsych(Json.parse(text), charID);
      finishLoad();
    });
  }

  function browseDesktopFile(filters:Array<FileFilter>, onLoad:(String, String) -> Void):Void
  {
    #if (desktop || html5)
    var fr = new openfl.net.FileReference();
    fr.addEventListener(openfl.events.Event.SELECT, function(_) fr.load());
    fr.addEventListener(openfl.events.Event.COMPLETE, function(_) {
      try
      {
        var text:String = fr.data.toString();
        onLoad(fr.name, text);
      }
      catch (e:Dynamic)
      {
        notify('Import failed', '$e', NotificationType.Error);
      }
    });
    try
    {
      fr.browse(filters);
    }
    catch (e:Dynamic)
    {
      notify('Import failed', '$e', NotificationType.Error);
    }
    #else
    notify('Not supported', 'File browse is not available on this platform.', NotificationType.Warning);
    #end
  }
  #end

  function importFromJsonField():Void
  {
    if (welcomeDialog == null) return;
    var field:TextField = welcomeDialog.findComponent('splashImportJson', TextField);
    if (field == null || field.text == null || field.text.trim() == '')
    {
      notify('Import JSON', 'Paste character JSON first.', NotificationType.Warning);
      return;
    }

    try
    {
      var parsed:Dynamic = Json.parse(field.text);
      if (parsed != null && parsed.characterData != null) parsed = parsed.characterData;
      charID = Std.string(parsed?.name ?? 'imported').toLowerCase().replace(' ', '-');
      charData = CharacterEditorSerialization.normalize(parsed, charID);
      finishLoad();
    }
    catch (e:Dynamic)
    {
      notify('Import failed', '$e', NotificationType.Error);
    }
  }

  function importFromCharIdField():Void
  {
    if (welcomeDialog == null) return;
    var field:TextField = welcomeDialog.findComponent('splashImportCharId', TextField);
    if (field == null || field.text == null || field.text.trim() == '')
    {
      notify('Load ID', 'Enter a character ID from the cache.', NotificationType.Warning);
      return;
    }

    loadCharacter(field.text.trim());
  }

  // --- Load/finish ---

  function finishLoad():Void
  {
    closeWelcomeDialog();
    if (charData == null) charData = CharacterEditorSerialization.getBaseTemplate();
    charData = CharacterEditorSerialization.normalize(charData, charID);
    charData.version = CHARACTER_DATA_VERSION;

    syncUIFromData();
    rebuildCharacterPreview();
    rebuildAnimationList();
    playAnimation(charData.startingAnimation ?? 'idle', true);
    savedDataJson = CharacterEditorSerialization.toJson(charData);
  }

  function syncUIFromData():Void
  {
    blockInput = true;
    if (charNameField != null) charNameField.text = charData.name ?? '';
    if (charAssetPath != null) charAssetPath.text = charData.assetPath ?? '';
    if (charStartAnim != null) charStartAnim.text = charData.startingAnimation ?? 'idle';
    if (charRenderTypeStepper != null) charRenderTypeStepper.value = getRenderTypeLabel(Std.string(charData.renderType ?? 'sparrow'));
    if (charIsPixel != null) charIsPixel.selected = charData.isPixel ?? false;
    if (charSingTimeStepper != null) charSingTimeStepper.pos = charData.singTime ?? 8.0;
    if (charDanceTimeStepper != null) charDanceTimeStepper.pos = charData.danceEvery ?? 1.0;
    if (charScaleStepper != null) charScaleStepper.pos = charData.scale ?? 1.0;
    if (charFlipX != null) charFlipX.selected = charData.flipX ?? false;
    if (charGlobalOffsetXStepper != null) charGlobalOffsetXStepper.pos = charData.offsets != null && charData.offsets.length > 0 ? charData.offsets[0] : 0;
    if (charGlobalOffsetYStepper != null) charGlobalOffsetYStepper.pos = charData.offsets != null && charData.offsets.length > 1 ? charData.offsets[1] : 0;
    if (charCamOffsetXStepper != null) charCamOffsetXStepper.pos = charData.cameraOffsets != null && charData.cameraOffsets.length > 0 ? charData.cameraOffsets[0] : 0;
    if (charCamOffsetYStepper != null) charCamOffsetYStepper.pos = charData.cameraOffsets != null && charData.cameraOffsets.length > 1 ? charData.cameraOffsets[1] : 0;
    blockInput = false;
  }

  function syncDataFromUI():Void
  {
    if (charData == null) return;
    charData.name = charNameField?.text ?? charData.name;
    charData.assetPath = charAssetPath?.text ?? charData.assetPath;
    charData.startingAnimation = charStartAnim?.text ?? charData.startingAnimation;
    charData.renderType = getRenderTypeValue();
    charData.isPixel = charIsPixel?.selected ?? false;
    charData.singTime = charSingTimeStepper?.pos ?? 8.0;
    charData.danceEvery = charDanceTimeStepper?.pos ?? 1.0;
    charData.scale = charScaleStepper?.pos ?? 1.0;
    charData.flipX = charFlipX?.selected ?? false;
    charData.offsets = [charGlobalOffsetXStepper?.pos ?? 0, charGlobalOffsetYStepper?.pos ?? 0];
    charData.cameraOffsets = [charCamOffsetXStepper?.pos ?? 0, charCamOffsetYStepper?.pos ?? 0];
  }

  function getRenderTypeValue():String
  {
    if (charRenderTypeStepper == null) return Std.string(charData?.renderType ?? 'sparrow');

    return switch (charRenderTypeStepper.selectedIndex)
    {
      case 1: 'animateatlas';
      case 2: 'multisparrow';
      case 3: 'multianimateatlas';
      default: 'sparrow';
    };
  }

  function getRenderTypeLabel(type:String):String
  {
    return switch (type)
    {
      case 'animateatlas': 'Texture Atlas';
      case 'multisparrow': 'Multi-Sparrow';
      case 'multianimateatlas': 'Multi-Texture Atlas';
      default: 'Sparrow';
    };
  }

  function rebuildCharacterPreview():Void
  {
    if (editingCharacter != null)
    {
      remove(editingCharacter, true);
      editingCharacter.destroy();
      editingCharacter = null;
    }

    try
    {
      editingCharacter = new CharacterEditorPreview(charData);
      editingCharacter.loadFromData(charData);
      editingCharacter.screenCenter();
      editingCharacter.originalPosition.set(editingCharacter.x, editingCharacter.y);
      editingCharacter.resetPositionToOrigin();
      editingCharacter.setCharacterScale(charData.scale ?? 1.0);
      add(editingCharacter);

      if (camIndicator != null)
      {
        remove(camIndicator, true);
        add(camIndicator);
      }
    }
    catch (e:Dynamic)
    {
      trace('[CharacterEditor] Failed to build preview: $e');
      notify('Preview error', 'Could not load character preview: $e', NotificationType.Error);
    }
  }

  function rebuildAnimationList():Void
  {
    if (charAnimationList == null) return;
    var selectedName:String = currentAnimation;
    var dataSource = charAnimationList.dataSource;
    if (dataSource == null) return;
    dataSource.clear();

    if (charData.animations == null) charData.animations = [];
    for (anim in charData.animations)
    {
      if (anim == null) continue;
      dataSource.add({text: anim.name, animName: anim.name});
    }

    // Select current animation if present.
    for (i in 0...charData.animations.length)
    {
      if (charData.animations[i] != null && charData.animations[i].name == selectedName)
      {
        charAnimationList.selectedIndex = i;
        break;
      }
    }
  }

  function onAnimationSelected():Void
  {
    if (charAnimationList == null || charAnimationList.selectedItem == null) return;
    var item:Dynamic = charAnimationList.selectedItem;
    var name:String = item.animName ?? item.text;
    if (name != null && name != '') playAnimation(name, true);
  }

  function playAnimation(name:String, force:Bool = false):Void
  {
    if (editingCharacter == null || name == null || name == '') return;
    if (!editingCharacter.hasAnimation(name))
    {
      trace('[CharacterEditor] Missing animation: $name');
      return;
    }

    previousAnimation = currentAnimation;
    currentAnimation = name;
    editingCharacter.playAnimation(name, force, false, false);
    animationNameText.text = 'Animation: $name';
    updateOffsetSteppersForCurrentAnimation();
  }

  function updateOffsetSteppersForCurrentAnimation():Void
  {
    var anim = getAnimationByName(currentAnimation);
    blockInput = true;
    if (anim != null && charOffsetXStepper != null) charOffsetXStepper.pos = anim.offsets != null && anim.offsets.length > 0 ? anim.offsets[0] : 0;
    if (anim != null && charOffsetYStepper != null) charOffsetYStepper.pos = anim.offsets != null && anim.offsets.length > 1 ? anim.offsets[1] : 0;
    blockInput = false;
  }

  function getAnimationByName(name:String):Dynamic
  {
    if (charData?.animations == null) return null;
    for (anim in charData.animations)
    {
      if (anim != null && anim.name == name) return anim;
    }
    return null;
  }

  function applyCurrentAnimationOffsetFromUI():Void
  {
    var anim = getAnimationByName(currentAnimation);
    if (anim == null) return;
    var ox:Float = charOffsetXStepper?.pos ?? 0;
    var oy:Float = charOffsetYStepper?.pos ?? 0;
    anim.offsets = [ox, oy];
    if (editingCharacter != null)
    {
      editingCharacter.setAnimationOffsets(currentAnimation, ox, oy);
      editingCharacter.playAnimation(currentAnimation, true, false, false);
    }
  }

  function applyCameraOffsetFromUI():Void
  {
    charData.cameraOffsets = [charCamOffsetXStepper?.pos ?? 0, charCamOffsetYStepper?.pos ?? 0];
    if (editingCharacter != null) editingCharacter.resetCameraFocusPoint();
  }

  function applyGlobalOffsetFromUI():Void
  {
    charData.offsets = [charGlobalOffsetXStepper?.pos ?? 0, charGlobalOffsetYStepper?.pos ?? 0];
    if (editingCharacter != null)
    {
      editingCharacter.globalOffsets = charData.offsets;
      editingCharacter.resetPositionToOrigin();
    }
  }

  function applyScaleFromUI():Void
  {
    charData.scale = charScaleStepper?.pos ?? 1.0;
    if (editingCharacter != null)
    {
      editingCharacter.setCharacterScale(charData.scale);
      editingCharacter.originalPosition.set(editingCharacter.x, editingCharacter.y);
    }
  }

  function applyFlipXFromUI():Void
  {
    charData.flipX = charFlipX?.selected ?? false;
    if (editingCharacter != null) editingCharacter.flipX = charData.flipX;
  }

  // --- Animation dialog ---

  function openAnimationDialog(index:Int):Void
  {
    editingAnimationIndex = index;
    animationDialog = cast RuntimeComponentBuilder.fromAsset(Paths.ui('character-editor/dialogs/animationData'));
    animationDialog.cameras = [camHUD];
    animNameField = animationDialog.findComponent('animName', TextField);
    animPrefixField = animationDialog.findComponent('animPrefix', TextField);
    animAssetPathField = animationDialog.findComponent('assetPath', TextField);
    animIndicesField = animationDialog.findComponent('animIndices', TextField);
    animFrameRateStepper = animationDialog.findComponent('animFrameRate', NumberStepper);
    animLoopedCheck = null;
    animFlipXCheck = null;
    animOffsetXStepper = animationDialog.findComponent('animOffsetX', NumberStepper);
    animOffsetYStepper = animationDialog.findComponent('animOffsetY', NumberStepper);

    if (index >= 0 && charData.animations != null && index < charData.animations.length)
    {
      var anim = charData.animations[index];
      animNameField.text = anim.name ?? '';
      animPrefixField.text = anim.prefix ?? '';
      animAssetPathField.text = anim.assetPath ?? '';
      animIndicesField.text = (anim.frameIndices != null) ? anim.frameIndices.join(',') : '';
      if (animFrameRateStepper != null) animFrameRateStepper.pos = anim.frameRate ?? 24;
      setOptionBool(animationDialog, 'animLooped', anim.looped ?? false);
      setOptionBool(animationDialog, 'animFlipX', anim.flipX ?? false);
      if (animOffsetXStepper != null) animOffsetXStepper.pos = anim.offsets != null && anim.offsets.length > 0 ? anim.offsets[0] : 0;
      if (animOffsetYStepper != null) animOffsetYStepper.pos = anim.offsets != null && anim.offsets.length > 1 ? anim.offsets[1] : 0;
    }

    var saveBtn = animationDialog.findComponent('saveAnimationButton', Button);
    if (saveBtn != null) saveBtn.onClick = function(_) saveAnimationDialog();
    var cancelBtn = animationDialog.findComponent('cancelAnimationButton', Button);
    if (cancelBtn != null) cancelBtn.onClick = function(_) closeAnimationDialog();

    Screen.instance.addComponent(animationDialog);
    animationDialog.showDialog(false);
  }

  function closeAnimationDialog():Void
  {
    if (animationDialog == null) return;
    try
    {
      animationDialog.hideDialog(DialogButton.CANCEL);
    }
    catch (e:Dynamic) {}
    try
    {
      Screen.instance.removeComponent(animationDialog, true);
    }
    catch (e:Dynamic) {}
    animationDialog = null;
  }

  function saveAnimationDialog():Void
  {
    if (charData.animations == null) charData.animations = [];
    var indices:Array<Int> = parseIndices(animIndicesField?.text ?? '');
    var looped:Bool = getOptionBool(animationDialog, 'animLooped', false);
    var flipX:Bool = getOptionBool(animationDialog, 'animFlipX', false);
    var anim:Dynamic = {
      name: animNameField?.text ?? 'idle',
      prefix: animPrefixField?.text ?? '',
      assetPath: (animAssetPathField?.text != null && animAssetPathField.text != '') ? animAssetPathField.text : null,
      offsets: [animOffsetXStepper?.pos ?? 0, animOffsetYStepper?.pos ?? 0],
      looped: looped,
      flipX: flipX,
      flipY: false,
      frameRate: Std.int(animFrameRateStepper?.pos ?? 24),
      frameIndices: indices
    };

    if (editingAnimationIndex >= 0 && editingAnimationIndex < charData.animations.length)
    {
      charData.animations[editingAnimationIndex] = anim;
    }
    else
    {
      charData.animations.push(anim);
    }

    closeAnimationDialog();
    rebuildCharacterPreview();
    rebuildAnimationList();
    playAnimation(anim.name, true);
  }

  function getOptionBool(dialog:Dynamic, id:String, fallback:Bool):Bool
  {
    if (dialog == null) return fallback;
    var comp = dialog.findComponent(id);
    if (comp == null) return fallback;
    try
    {
      if (Std.isOfType(comp, OptionStepper))
      {
        var v:String = Std.string(cast(comp, OptionStepper).value).toLowerCase();
        return v == 'true';
      }
      if (Std.isOfType(comp, CheckBox)) return cast(comp, CheckBox).selected;
    }
    catch (e:Dynamic) {}
    return fallback;
  }

  function setOptionBool(dialog:Dynamic, id:String, value:Bool):Void
  {
    if (dialog == null) return;
    var comp = dialog.findComponent(id);
    if (comp == null) return;
    try
    {
      if (Std.isOfType(comp, OptionStepper))
      {
        cast(comp, OptionStepper).value = value ? 'True' : 'False';
        return;
      }
      if (Std.isOfType(comp, CheckBox)) cast(comp, CheckBox).selected = value;
    }
    catch (e:Dynamic) {}
  }

  function parseIndices(text:String):Array<Int>
  {
    var result:Array<Int> = [];
    if (text == null) return result;
    var cleaned:String = StringTools.replace(text, ' ', '');
    if (cleaned == '') return result;
    for (part in cleaned.split(','))
    {
      if (part == '') continue;
      if (part.indexOf('..') != -1)
      {
        var range = part.split('..');
        var start:Null<Int> = Std.parseInt(range[0]);
        if (start == null) continue;
        var startValue:Int = start;
        var end:Null<Int> = range.length > 1 ? Std.parseInt(range[1]) : startValue;
        var endValue:Int = end == null ? startValue : end;
        var step:Int = startValue <= endValue ? 1 : -1;
        var i:Int = startValue;
        while (step > 0 ? i <= endValue : i >= endValue)
        {
          result.push(i);
          i += step;
        }
      }
      else
      {
        var parsed:Null<Int> = Std.parseInt(part);
        if (parsed != null) result.push(parsed);
      }
    }
    return result;
  }

  // --- Icon dialog / misc ---

  function openIconDialog():Void
  {
    iconDialog = cast RuntimeComponentBuilder.fromAsset(Paths.ui('character-editor/dialogs/iconData'));
    iconDialog.cameras = [camHUD];
    iconIDField = iconDialog.findComponent('iconID', TextField);
    iconOffsetXStepper = iconDialog.findComponent('iconOffsetX', NumberStepper);
    iconOffsetYStepper = iconDialog.findComponent('iconOffsetY', NumberStepper);
    iconScaleStepper = iconDialog.findComponent('iconScaleStepper', NumberStepper);
    iconFlipXCheck = null;
    iconIsPixelCheck = null;
    iconShouldBopCheck = null;

    var icon = charData.healthIcon;
    if (iconIDField != null) iconIDField.text = icon?.id ?? charID;
    if (iconOffsetXStepper != null) iconOffsetXStepper.pos = icon?.offsets != null && icon.offsets.length > 0 ? icon.offsets[0] : 0;
    if (iconOffsetYStepper != null) iconOffsetYStepper.pos = icon?.offsets != null && icon.offsets.length > 1 ? icon.offsets[1] : 0;
    if (iconScaleStepper != null) iconScaleStepper.pos = icon?.scale ?? 1.0;
    setOptionBool(iconDialog, 'iconFlipX', icon?.flipX ?? false);
    setOptionBool(iconDialog, 'iconIsPixel', icon?.isPixel ?? false);
    setOptionBool(iconDialog, 'iconShouldBop', icon?.shouldBop ?? true);

    var saveBtn = iconDialog.findComponent('saveIconButton', Button);
    if (saveBtn != null) saveBtn.onClick = function(_) saveIconDialog();
    var cancelBtn = iconDialog.findComponent('cancelIconButton', Button);
    if (cancelBtn != null) cancelBtn.onClick = function(_) closeIconDialog();

    Screen.instance.addComponent(iconDialog);
    iconDialog.showDialog(false);
  }

  function saveIconDialog():Void
  {
    charData.healthIcon = {
      id: iconIDField?.text ?? charID,
      shouldBop: getOptionBool(iconDialog, 'iconShouldBop', true),
      scale: iconScaleStepper?.pos ?? 1.0,
      flipX: getOptionBool(iconDialog, 'iconFlipX', false),
      isPixel: getOptionBool(iconDialog, 'iconIsPixel', false),
      offsets: [iconOffsetXStepper?.pos ?? 0, iconOffsetYStepper?.pos ?? 0]
    };
    closeIconDialog();
  }

  function closeIconDialog():Void
  {
    if (iconDialog == null) return;
    try
    {
      iconDialog.hideDialog(DialogButton.CANCEL);
    }
    catch (e:Dynamic) {}
    try
    {
      Screen.instance.removeComponent(iconDialog, true);
    }
    catch (e:Dynamic) {}
    iconDialog = null;
  }

  function openUserGuide():Void
  {
    var guide = RuntimeComponentBuilder.fromAsset(Paths.ui('character-editor/userGuide'));
    guide.cameras = [camHUD];
    Screen.instance.addComponent(guide);
    if (Std.isOfType(guide, Dialog))
    {
      cast(guide, Dialog).showDialog(false);
    }
  }

  function copyOffsets():Void
  {
    var anim = getAnimationByName(currentAnimation);
    if (anim == null) return;
    var text:String = (anim.offsets != null ? anim.offsets.join(',') : '0,0');
    #if (desktop || html5)
    openfl.system.System.setClipboard(text);
    notify('Offsets copied', text, NotificationType.Info);
    #else
    notify('Offsets', text, NotificationType.Info);
    #end
  }

  function pasteOffsets():Void
  {
    // No clipboard read on all targets; keep as no-op with hint.
    notify('Paste offsets', 'Use the offset steppers to set offsets.', NotificationType.Info);
  }

  function openUrl(url:String):Void
  {
    #if linux
    Sys.command('/usr/bin/xdg-open', [url]);
    #elseif windows
    Sys.command('start', [url]);
    #elseif mac
    Sys.command('open', [url]);
    #end
  }

  function hasUnsavedChanges():Bool
  {
    if (charData == null) return false;
    syncDataFromUI();
    var current:String = CharacterEditorSerialization.toJson(charData);
    return current != savedDataJson;
  }

  function showWelcomeAgain():Void
  {
    savedDataJson = '';
    setupWelcomeDialog();
  }

  function doExit():Void
  {
    FlxG.switchState(() -> new funkin.ui.mainmenu.MainMenuState());
  }

  function notify(title:String, body:String, type:NotificationType):Void
  {
    try
    {
      NotificationManager.instance.addNotification({title: title, body: body, type: type});
    }
    catch (e:Dynamic)
    {
      trace('[CharacterEditor] $title: $body');
    }
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (editingCharacter == null || charData == null) return;

    // Keep camera indicator in sync
    var camOffsets:Array<Float> = charData.cameraOffsets ?? [0, 0];
    if (camIndicator != null)
    {
      camIndicator.visible = isOffsetMode;
      camIndicator.x = charPosIndicator.x + camOffsets[0];
      camIndicator.y = charPosIndicator.y + camOffsets[1];
    }

    charOffsetText.text = 'Anim Offset: ${Std.int(charOffsetXStepper?.pos ?? 0)}, ${Std.int(charOffsetYStepper?.pos ?? 0)}';
    camOffsetText.text = 'Cam Offset: ${Std.int(charCamOffsetXStepper?.pos ?? 0)}, ${Std.int(charCamOffsetYStepper?.pos ?? 0)}';
    globalOffsetText.text = 'Global Offset: ${Std.int(charGlobalOffsetXStepper?.pos ?? 0)}, ${Std.int(charGlobalOffsetYStepper?.pos ?? 0)}';

    handleInput(elapsed);
  }

  function handleInput(elapsed:Float):Void
  {
    if (blockInput) return;
    if (FlxG.keys.justPressed.ESCAPE) exitEditor();

    var shift:Bool = FlxG.keys.pressed.SHIFT;
    var ctrl:Bool = FlxG.keys.pressed.CONTROL;

    if (ctrl && FlxG.keys.justPressed.S) saveCharacter();
    if (ctrl && FlxG.keys.justPressed.N) newCharacter();

    // Camera movement
    var camSpeed:Float = shift ? 500 : 200;
    if (FlxG.keys.pressed.I) camFollow.y -= camSpeed * elapsed;
    if (FlxG.keys.pressed.K) camFollow.y += camSpeed * elapsed;
    if (FlxG.keys.pressed.J) camFollow.x -= camSpeed * elapsed;
    if (FlxG.keys.pressed.L) camFollow.x += camSpeed * elapsed;

    if (FlxG.keys.justPressed.E) FlxG.camera.zoom += 0.1;
    if (FlxG.keys.justPressed.Q) FlxG.camera.zoom -= 0.1;
    FlxG.camera.zoom = Math.max(0.1, Math.min(5, FlxG.camera.zoom));

    // Animation cycling
    if (FlxG.keys.justPressed.W) cycleAnimation(-1);
    if (FlxG.keys.justPressed.S && !ctrl) cycleAnimation(1);
    if (FlxG.keys.justPressed.SPACE) playAnimation(currentAnimation, true);

    // Offset nudging
    var nudge:Int = shift ? 10 : 1;
    var dx:Int = 0;
    var dy:Int = 0;
    if (FlxG.keys.justPressed.LEFT) dx = -nudge;
    if (FlxG.keys.justPressed.RIGHT) dx = nudge;
    if (FlxG.keys.justPressed.UP) dy = -nudge;
    if (FlxG.keys.justPressed.DOWN) dy = nudge;

    if (dx != 0 || dy != 0)
    {
      if (isOffsetMode)
      {
        charCamOffsetXStepper.pos += dx;
        charCamOffsetYStepper.pos += dy;
        applyCameraOffsetFromUI();
      }
      else
      {
        charOffsetXStepper.pos += dx;
        charOffsetYStepper.pos += dy;
        applyCurrentAnimationOffsetFromUI();
      }
    }

    #if mobile
    // Basic touch drag: move camera
    for (touch in FlxG.touches.list)
    {
      if (touch.justPressed) {}
    }
    #end
  }

  function cycleAnimation(dir:Int):Void
  {
    if (charData.animations == null || charData.animations.length == 0) return;
    var idx:Int = 0;
    for (i in 0...charData.animations.length)
    {
      if (charData.animations[i] != null && charData.animations[i].name == currentAnimation)
      {
        idx = i;
        break;
      }
    }
    idx += dir;
    if (idx < 0) idx = charData.animations.length - 1;
    if (idx >= charData.animations.length) idx = 0;
    var anim = charData.animations[idx];
    if (anim != null) playAnimation(anim.name, true);
    if (charAnimationList != null) charAnimationList.selectedIndex = idx;
  }
}

#end
