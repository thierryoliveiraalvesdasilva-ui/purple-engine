package funkin.ui.debug.character;

#if FEATURE_CHARACTER_EDITOR

import animate.FlxAnimateFrames;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxFramesCollection;
import flixel.math.FlxPoint;
import funkin.data.character.CharacterData.CharacterData;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.graphics.FunkinSprite;
import funkin.play.stage.Bopper;
import funkin.util.assets.FlxAnimationUtil;

/**
 * A lightweight, editor-owned character preview.
 *
 * It extends `Bopper` (which is a FunkinSprite) so it can render arbitrary
 * edited data without touching `BaseCharacter._data` or the character cache.
 */
class CharacterEditorPreview extends Bopper
{
  public var editData:CharacterData;

  public var cameraFocusPoint(default, null):FlxPoint = new FlxPoint(0, 0);

  public var characterOrigin(get, never):FlxPoint;

  function get_characterOrigin():FlxPoint
  {
    return new FlxPoint(width / 2, height);
  }

  public var feetPosition(get, never):FlxPoint;

  function get_feetPosition():FlxPoint
  {
    return new FlxPoint(x + characterOrigin.x, y + characterOrigin.y);
  }

  final usedAtlases:Array<FlxAtlasFrames> = [];

  public function new(data:CharacterData)
  {
    super(data?.danceEvery ?? 1.0);

    editData = data;
    globalOffsets = editData.offsets ?? [0, 0];
    shouldBop = false;
  }

  public function loadFromData(data:CharacterData):Void
  {
    editData = data;
    globalOffsets = editData.offsets ?? [0, 0];
    danceEvery = editData.danceEvery ?? 1.0;
    shouldAlternate = null;

    loadFrames();
    loadAnimations();
    resetCameraFocusPoint();
  }

  public function resetCameraFocusPoint():Void
  {
    var camOffsets:Array<Float> = editData.cameraOffsets ?? [0, 0];
    var charCenterX:Float = originalPosition.x + width / 2;
    var charCenterY:Float = originalPosition.y + height / 2;
    cameraFocusPoint.set(charCenterX + camOffsets[0], charCenterY + camOffsets[1]);
  }

  public function setCharacterScale(scale:Null<Float>):Void
  {
    if (scale == null) scale = 1.0;

    var feetPos:FlxPoint = feetPosition;
    this.scale.set(scale, scale);
    this.updateHitbox();
    this.x = feetPos.x - characterOrigin.x + globalOffsets[0];
    this.y = feetPos.y - characterOrigin.y + globalOffsets[1];
  }

  public function resetPositionToOrigin():Void
  {
    this.x = originalPosition.x;
    this.y = originalPosition.y;
  }

  function loadFrames():Void
  {
    var renderType:String = Std.string(editData.renderType ?? 'sparrow');
    var assetPath:String = editData.assetPath ?? 'characters/';

    switch (renderType)
    {
      case 'sparrow' | 'packer':
        var atlas:FlxAtlasFrames = Paths.getSparrowAtlas(assetPath);
        if (atlas == null) throw 'Could not load spritesheet: $assetPath';
        this.frames = atlas;
        registerAtlas(atlas);

      case 'animateatlas':
        var library:String = Paths.getLibrary(assetPath);
        var path:String = Paths.stripLibrary(assetPath);
        loadTextureAtlas(path, library, getAtlasSettings());

      case 'multisparrow':
        var textureList:Array<FlxAtlasFrames> = [];
        var mainTexture:FlxAtlasFrames = Paths.getSparrowAtlas(assetPath);
        if (mainTexture == null) throw 'Could not load primary spritesheet: $assetPath';
        mainTexture.parent.destroyOnNoUse = false;
        registerAtlas(mainTexture);

        var added:Array<String> = [assetPath];
        if (editData.animations != null)
        {
          for (anim in editData.animations)
          {
            if (anim?.assetPath == null || anim.assetPath == '' || added.contains(anim.assetPath)) continue;

            var subTexture:FlxAtlasFrames = null;
            if (anim.renderType == 'animateatlas')
            {
              var subLibrary:String = Paths.getLibrary(anim.assetPath);
              var subPath:String = Paths.stripLibrary(anim.assetPath);
              subTexture = Paths.getAnimateAtlas(subPath, subLibrary, cast anim.atlasSettings ?? getAtlasSettings());
            }
            else
            {
              subTexture = Paths.getSparrowAtlas(anim.assetPath);
            }

            if (subTexture == null) continue;
            subTexture.parent.destroyOnNoUse = false;
            registerAtlas(subTexture);
            textureList.push(subTexture);
            added.push(anim.assetPath);
          }
        }

        textureList.push(mainTexture);
        this.frames = FlxAnimateFrames.combineAtlas(textureList);

      case 'multianimateatlas':
        var textureList:Array<FlxAtlasFrames> = [];
        var library:String = Paths.getLibrary(assetPath);
        var path:String = Paths.stripLibrary(assetPath);
        var mainTexture:FlxAtlasFrames = Paths.getAnimateAtlas(path, library, getAtlasSettings());
        if (mainTexture == null) throw 'Could not load primary texture atlas: $assetPath';
        mainTexture.parent.destroyOnNoUse = false;
        registerAtlas(mainTexture);
        textureList.push(mainTexture);

        var atlasSettings:Dynamic = editData.atlasSettings ?? CharacterDataParser.DEFAULT_ATLASSETTINGS;
        if (atlasSettings != null)
        {
          this.useRenderTexture = atlasSettings.useRenderTexture ?? false;
          this.applyStageMatrix = atlasSettings.applyStageMatrix ?? false;
        }

        var added:Array<String> = [assetPath];
        if (editData.animations != null)
        {
          for (anim in editData.animations)
          {
            if (anim?.assetPath == null || anim.assetPath == '' || added.contains(anim.assetPath)) continue;

            var subTexture:FlxAtlasFrames = null;
            if (anim.renderType == 'sparrow')
            {
              subTexture = Paths.getSparrowAtlas(anim.assetPath);
            }
            else
            {
              var subLibrary:String = Paths.getLibrary(anim.assetPath);
              var subPath:String = Paths.stripLibrary(anim.assetPath);
              subTexture = Paths.getAnimateAtlas(subPath, subLibrary, cast anim.atlasSettings ?? getAtlasSettings());
            }

            if (subTexture == null) continue;
            subTexture.parent.destroyOnNoUse = false;
            registerAtlas(subTexture);
            textureList.push(subTexture);
            added.push(anim.assetPath);
          }
        }

        this.frames = FlxAnimateFrames.combineAtlas(textureList);

      default:
        throw 'Unsupported render type: $renderType';
    }

    if (editData.isPixel ?? false)
    {
      this.isPixel = true;
      this.antialiasing = false;
    }
    else
    {
      this.isPixel = false;
      this.antialiasing = true;
    }

    this.flipX = editData.flipX ?? false;
    this.scale.set(editData.scale ?? 1.0, editData.scale ?? 1.0);
    this.updateHitbox();
  }

  function loadAnimations():Void
  {
    if (this.animation == null) return;

    this.animation.destroyAnimations();
    this.animationOffsets.clear();

    var renderType:String = Std.string(editData.renderType ?? 'sparrow');
    var isAtlas:Bool = renderType == 'animateatlas' || renderType == 'multianimateatlas';

    if (editData.animations == null) return;

    for (anim in editData.animations)
    {
      if (anim == null || anim.name == null) continue;

      var useTextureAtlas:Bool = isAtlas && anim.renderType != 'sparrow';
      if (anim.renderType == 'animateatlas') useTextureAtlas = true;

      try
      {
        if (useTextureAtlas)
        {
          FlxAnimationUtil.addTextureAtlasAnimation(cast this, anim);
        }
        else
        {
          FlxAnimationUtil.addAtlasAnimation(this, anim);
        }
      }
      catch (e:Dynamic)
      {
        trace('[CharacterEditorPreview] Could not add animation ${anim.name}: $e');
      }

      var ox:Float = anim.offsets != null && anim.offsets.length > 0 ? anim.offsets[0] : 0;
      var oy:Float = anim.offsets != null && anim.offsets.length > 1 ? anim.offsets[1] : 0;
      setAnimationOffsets(anim.name, ox, oy);
    }
  }

  function getAtlasSettings():Dynamic
  {
    return cast(editData.atlasSettings ?? CharacterDataParser.DEFAULT_ATLASSETTINGS);
  }

  function registerAtlas(atlas:FlxAtlasFrames):Void
  {
    if (atlas != null && !usedAtlases.contains(atlas)) usedAtlases.push(atlas);
  }

  override function destroy():Void
  {
    for (atlas in usedAtlases)
    {
      if (atlas != null && atlas.parent != null) atlas.parent.destroyOnNoUse = true;
    }
    usedAtlases.clear();

    super.destroy();
  }
}

#end
