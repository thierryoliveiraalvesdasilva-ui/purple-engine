package funkin.ui.debug.character;

#if FEATURE_CHARACTER_EDITOR

import funkin.data.character.CharacterData.CharacterData;
import funkin.ui.debug.character.CharacterEditorSerialization;
import haxe.Json;
import StringTools;
import Xml;

/**
 * Converters for the two formats the original Nova editor accepted.
 *
 * They now return engine-compatible `CharacterData` objects instead of the old
 * ad-hoc anonymous structures, and never write files themselves.
 */
class CharacterEditorConverters
{
  public static function parseBool(value:String):Bool
  {
    return value == 'true' || value == '1';
  }

  public static function charFromCNE(obj:Xml, ?id:String):CharacterData
  {
    var source:Xml = obj;
    if (source.nodeType == Xml.Document)
    {
      source = source.firstElement();
    }
    if (source == null)
    {
      throw 'Invalid Codename Engine character XML.';
    }

    var charElement:Xml = source;
    if (charElement.nodeName != 'character')
    {
      var first:Xml = charElement.firstElement();
      if (first != null) charElement = first;
    }

    var sprite:String = charElement.exists('sprite') ? charElement.get('sprite') : '';
    var assetPath:String = sprite == '' ? 'characters/' : 'characters/' + sprite.replace('\\', '/');

    var animations:Array<Dynamic> = [];
    for (child in charElement.iterator())
    {
      if (child.nodeType != Xml.Element) continue;
      if (!child.exists('anim')) continue;

      var prefix:String = child.get('anim') ?? '';
      var name:String = child.exists('name') ? child.get('name') : prefix;
      if (name == null || name == '') name = prefix;

      var indices:Array<Int> = [];
      if (child.exists('indices'))
      {
        var parts:Array<String> = StringTools.replace(child.get('indices'), ' ', '').split(',');
        for (part in parts)
        {
          if (part == '') continue;

          if (part.indexOf('..') != -1)
          {
            var range:Array<String> = part.split('..');
            var start:Null<Int> = Std.parseInt(range[0]);
            if (start == null) continue;
            var startValue:Int = start;
            var finish:Null<Int> = range.length > 1 ? Std.parseInt(range[1]) : startValue;
            var finishValue:Int = finish == null ? startValue : finish;

            var step:Int = startValue <= finishValue ? 1 : -1;
            var index:Int = startValue;
            while (step > 0 ? index <= finishValue : index >= finishValue)
            {
              indices.push(index);
              index += step;
            }
          }
          else
          {
            var parsed:Null<Int> = Std.parseInt(part);
            if (parsed != null) indices.push(parsed);
          }
        }
      }

      animations.push({
        name: name,
        prefix: prefix,
        assetPath: null,
        offsets: [
          child.exists('x') ? Std.parseFloat(child.get('x')) : 0,
          child.exists('y') ? Std.parseFloat(child.get('y')) : 0
        ],
        looped: child.exists('looped') ? parseBool(child.get('looped')) : false,
        flipX: child.exists('flipX') ? parseBool(child.get('flipX')) : false,
        flipY: child.exists('flipY') ? parseBool(child.get('flipY')) : false,
        frameRate: child.exists('fps') ? Std.parseInt(child.get('fps')) : 24,
        frameIndices: indices
      });
    }

    var characterId:String = id ?? 'newCharacter';
    var healthIconId:String = charElement.exists('icon') ? charElement.get('icon') : characterId;

    return CharacterEditorSerialization.normalize({
      name: capitalize(characterId),
      assetPath: assetPath,
      renderType: 'sparrow',
      singTime: charElement.exists('holdTime') ? Std.parseFloat(charElement.get('holdTime')) : 4.0,
      scale: charElement.exists('scale') ? Std.parseFloat(charElement.get('scale')) : 1.0,
      offsets: [
        charElement.exists('x') ? Std.parseFloat(charElement.get('x')) : 0,
        charElement.exists('y') ? Std.parseFloat(charElement.get('y')) : 0
      ],
      flipX: charElement.exists('flipX') ? parseBool(charElement.get('flipX')) : false,
      healthIcon: {id: healthIconId},
      animations: animations
    }, characterId);
  }

  public static function charFromPsych(obj:Dynamic, ?id:String):CharacterData
  {
    if (obj == null) throw 'Invalid Psych Engine character JSON.';

    var characterId:String = id ?? 'newCharacter';
    var image:String = Std.string(obj.image ?? obj.imagePath ?? 'characters/');
    if (StringTools.startsWith(image, 'characters/')) image = StringTools.replace(image, 'characters/', '');

    var rawAnimations:Array<Dynamic> = obj.animations;
    if (rawAnimations == null) rawAnimations = [];

    var animations:Array<Dynamic> = [];
    for (rawAnim in rawAnimations)
    {
      if (rawAnim == null) continue;

      animations.push({
        name: Std.string(rawAnim.anim ?? rawAnim.name ?? 'idle'),
        prefix: Std.string(rawAnim.name ?? rawAnim.prefix ?? ''),
        assetPath: rawAnim.assetPath ?? null,
        offsets: rawAnim.offsets ?? [0, 0],
        looped: rawAnim.looped ?? false,
        flipX: rawAnim.flipX ?? false,
        flipY: rawAnim.flipY ?? false,
        frameRate: rawAnim.fps ?? rawAnim.frameRate ?? 24,
        frameIndices: rawAnim.indices ?? rawAnim.frameIndices ?? []
      });
    }

    var healthIconId:String = Std.string(obj.healthIcon ?? obj.health_icon ?? characterId);

    return CharacterEditorSerialization.normalize({
      name: capitalize(characterId),
      assetPath: 'characters/' + image,
      renderType: 'sparrow',
      singTime: obj.sing_duration ?? obj.singTime ?? 4.0,
      scale: obj.scale ?? 1.0,
      offsets: obj.position ?? [0, 0],
      flipX: obj.flip_x ?? obj.flipX ?? false,
      healthIcon: {id: healthIconId},
      animations: animations
    }, characterId);
  }

  public static function dataFromJson(text:String, ?id:String):CharacterData
  {
    return CharacterEditorSerialization.normalize(Json.parse(text), id);
  }

  public static function capitalize(value:String):String
  {
    if (value == null || value == '') return value;

    var characters:Array<String> = value.split('');
    characters[0] = characters[0].toUpperCase();
    return characters.join('');
  }
}

#end
