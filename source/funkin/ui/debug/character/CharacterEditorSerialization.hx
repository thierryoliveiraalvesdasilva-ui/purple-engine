package funkin.ui.debug.character;

#if FEATURE_CHARACTER_EDITOR

import funkin.data.character.CharacterData.CharacterData;
import funkin.data.character.CharacterData.CharacterDataParser;
import haxe.Json;

/**
 * Native serialization helpers for the Character Editor.
 *
 * The old Polymod version incremented the version number every time it saved.
 * That produced files the engine could not load. This version always writes the
 * engine's current character data version.
 */
class CharacterEditorSerialization
{
  public static final VERSION:String = CharacterDataParser.CHARACTER_DATA_VERSION;

  public static function getBaseTemplate():CharacterData
  {
    return normalize({
      name: 'New Character',
      assetPath: 'characters/',
      renderType: 'sparrow',
      version: VERSION
    }, 'newCharacter');
  }

  public static function clone(data:CharacterData):CharacterData
  {
    return normalize(Json.parse(toJson(data)), null);
  }

  /**
   * Convert editor data into a JSON string which the engine can load directly.
   */
  public static function toJson(data:CharacterData):String
  {
    if (data == null) data = getBaseTemplate();

    var healthIcon:Dynamic = data.healthIcon;
    var animations:Array<Dynamic> = [];

    if (data.animations != null)
    {
      for (anim in data.animations)
      {
        if (anim == null) continue;

        animations.push({
          name: anim.name ?? 'idle',
          prefix: anim.prefix ?? '',
          assetPath: anim.assetPath,
          offsets: toFloatArray(anim.offsets, [0, 0]),
          looped: anim.looped ?? false,
          flipX: anim.flipX ?? false,
          flipY: anim.flipY ?? false,
          frameRate: anim.frameRate ?? 24,
          frameIndices: toIntArray(anim.frameIndices, []),
          animType: anim.animType ?? 'framelabel',
          renderType: anim.renderType ?? '',
          atlasSettings: anim.atlasSettings
        });
      }
    }

    var output:Dynamic = {
      version: VERSION,
      name: data.name ?? 'Untitled Character',
      renderType: Std.string(data.renderType ?? 'sparrow'),
      assetPath: data.assetPath ?? 'characters/',
      scale: data.scale ?? 1.0,
      healthIcon: {
        id: healthIcon?.id ?? null,
        shouldBop: healthIcon?.shouldBop ?? true,
        scale: healthIcon?.scale ?? 1.0,
        flipX: healthIcon?.flipX ?? false,
        isPixel: healthIcon?.isPixel ?? data.isPixel ?? false,
        offsets: toFloatArray(healthIcon?.offsets, [0, 0])
      },
      offsets: toFloatArray(data.offsets, [0, 0]),
      cameraOffsets: toFloatArray(data.cameraOffsets, [0, 0]),
      isPixel: data.isPixel ?? false,
      danceEvery: data.danceEvery ?? 1.0,
      singTime: data.singTime ?? 8.0,
      startingAnimation: data.startingAnimation ?? 'idle',
      animations: animations,
      flipX: data.flipX ?? false,
      flipY: false,
      applyStageMatrix: data.applyStageMatrix ?? false,
      atlasSettings: data.atlasSettings
    };

    if (data.death != null) output.death = data.death;

    return Json.stringify(output, null, '\t');
  }

  /**
   * Fill in every field the editor and the engine expect. Accepts loose JSON
   * from the welcome dialog, imported characters and the save file.
   */
  public static function normalize(value:Dynamic, ?fallbackId:String):CharacterData
  {
    if (value == null) value = {};

    var name:String = Std.string(value.name ?? fallbackId ?? 'Untitled Character');
    if (name == '' || name == 'null') name = 'Untitled Character';

    var assetPath:String = Std.string(value.assetPath ?? 'characters/');
    if (assetPath == '' || assetPath == 'null') assetPath = 'characters/';

    var renderType:String = Std.string(value.renderType ?? 'sparrow');
    if (renderType == '' || renderType == 'null') renderType = 'sparrow';

    var icon:Dynamic = value.healthIcon;
    var iconId:String = Std.string(icon?.id ?? fallbackId ?? 'face');
    if (iconId == '' || iconId == 'null') iconId = 'face';

    var animationsInput:Array<Dynamic> = [];
    if (value.animations != null)
    {
      try
      {
        animationsInput = cast value.animations;
      }
      catch (e:Dynamic)
      {
        animationsInput = [];
      }
    }

    var animations:Array<Dynamic> = [];
    for (rawAnim in animationsInput)
    {
      if (rawAnim == null) continue;

      var animName:String = Std.string(rawAnim.name ?? 'idle');
      if (animName == '' || animName == 'null') animName = 'idle';

      animations.push({
        name: animName,
        prefix: Std.string(rawAnim.prefix ?? ''),
        assetPath: rawAnim.assetPath,
        offsets: toFloatArray(rawAnim.offsets, [0, 0]),
        looped: rawAnim.looped ?? false,
        flipX: rawAnim.flipX ?? false,
        flipY: rawAnim.flipY ?? false,
        frameRate: toInt(rawAnim.frameRate, 24),
        frameIndices: toIntArray(rawAnim.frameIndices ?? rawAnim.indices, []),
        animType: Std.string(rawAnim.animType ?? 'framelabel'),
        renderType: Std.string(rawAnim.renderType ?? ''),
        atlasSettings: rawAnim.atlasSettings
      });
    }

    var startingAnimation:String = Std.string(value.startingAnimation ?? 'idle');
    if (startingAnimation == '' || startingAnimation == 'null')
    {
      startingAnimation = animations.length > 0 ? animations[0].name : 'idle';
    }

    var result:Dynamic = {
      version: VERSION,
      name: name,
      renderType: renderType,
      assetPath: assetPath,
      scale: toFloat(value.scale, 1.0),
      healthIcon: {
        id: iconId,
        shouldBop: icon?.shouldBop ?? true,
        scale: toFloat(icon?.scale, 1.0),
        flipX: icon?.flipX ?? false,
        isPixel: icon?.isPixel ?? value.isPixel ?? false,
        offsets: toFloatArray(icon?.offsets, [0, 0])
      },
      offsets: toFloatArray(value.offsets, [0, 0]),
      cameraOffsets: toFloatArray(value.cameraOffsets ?? value.camOffsets, [0, 0]),
      isPixel: value.isPixel ?? false,
      danceEvery: toFloat(value.danceEvery, 1.0),
      singTime: toFloat(value.singTime ?? value.sing_duration, 8.0),
      startingAnimation: startingAnimation,
      animations: animations,
      flipX: value.flipX ?? false,
      flipY: value.flipY ?? false,
      applyStageMatrix: value.applyStageMatrix ?? false,
      atlasSettings: value.atlasSettings
    };

    if (value.death != null) result.death = value.death;

    return cast result;
  }

  static function toFloat(value:Dynamic, fallback:Float):Float
  {
    if (value == null) return fallback;

    var result:Float = Std.parseFloat(Std.string(value));
    return Math.isNaN(result) ? fallback : result;
  }

  static function toInt(value:Dynamic, fallback:Int):Int
  {
    if (value == null) return fallback;

    var result:Null<Int> = Std.parseInt(Std.string(value));
    return result == null ? fallback : result;
  }

  static function toFloatArray(value:Dynamic, fallback:Array<Float>):Array<Float>
  {
    if (value == null) return fallback.copy();

    try
    {
      var input:Array<Dynamic> = cast value;
      var output:Array<Float> = [];
      for (entry in input) output.push(toFloat(entry, 0));
      return output.length >= 2 ? output : fallback.copy();
    }
    catch (e:Dynamic)
    {
      return fallback.copy();
    }
  }

  static function toIntArray(value:Dynamic, fallback:Array<Int>):Array<Int>
  {
    if (value == null) return fallback.copy();

    try
    {
      var input:Array<Dynamic> = cast value;
      var output:Array<Int> = [];
      for (entry in input)
      {
        var parsed:Null<Int> = Std.parseInt(Std.string(entry));
        if (parsed != null) output.push(parsed);
      }
      return output;
    }
    catch (e:Dynamic)
    {
      return fallback.copy();
    }
  }
}

#end
