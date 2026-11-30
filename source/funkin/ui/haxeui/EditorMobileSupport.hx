package funkin.ui.haxeui;

import flixel.FlxG;
import flixel.FlxState;
import flixel.util.FlxColor;

#if FEATURE_TOUCH_CONTROLS
import funkin.mobile.ui.FunkinBackButton;
#end

/**
 * Shared touch adjustments for the engine's native editors.
 *
 * The editors were originally designed around keyboard shortcuts and dense
 * desktop HaxeUI panels. This helper enlarges the interactive controls and
 * gives every editor a consistent back button on touch devices.
 */
@:nullSafety
class EditorMobileSupport
{
  static var stylesApplied:Bool = false;

  /**
   * Call once when an editor state is created. Safe to call every time.
   */
  public static function prepare():Void
  {
    #if mobile
    if (stylesApplied) return;
    stylesApplied = true;

    #if FEATURE_HAXEUI
    try
    {
      haxe.ui.Toolkit.styleSheet.parse('
        .button, .menu, .menuitem, .menuLabel, .menuitem-checkbox, .menuHeader,
        .textfield, .dropdown, .checkbox, .radiobutton, .numericstepper, .slider {
          font-size: 16px;
          min-height: 44px;
        }
        .dialog, .window, .panel {
          padding: 12px;
        }
        .tabbar, .accordion, .listview {
          min-height: 44px;
        }
      ', 'default', true);
    }
    catch (e:Dynamic)
    {
      trace('[EditorMobileSupport] Could not apply touch stylesheet: $e');
    }
    #end
    #end
  }

  /**
   * Adds a large back button to an editor state. The callback should use the
   * editor's own exit path so unsaved-change prompts still work.
   */
  public static function addBackButton(state:FlxState, onBack:Void->Void):Void
  {
    #if FEATURE_TOUCH_CONTROLS
    var button:FunkinBackButton = new FunkinBackButton(FlxG.width - 230, FlxG.height - 200, FlxColor.WHITE, onBack, 1.0);
    button.scrollFactor.set(0, 0);
    state.add(button);
    #else
    // Keep the callback referenced on non-touch targets.
    if (onBack != null) {}
    #end
  }
}
