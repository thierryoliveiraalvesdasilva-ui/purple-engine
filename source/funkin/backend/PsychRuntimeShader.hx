package funkin.backend;

import flixel.addons.display.FlxRuntimeShader;
import lime.graphics.opengl.GLProgram;

/**
 * Runtime shader used by Psych Lua scripts.
 *
 * OpenFL compiles GLSL lazily and reports shader errors with `Log.error()`,
 * which throws and takes down the whole game. This subclass catches that
 * error, logs the final source, and swaps in a safe pass-through fragment
 * shader so a single unsupported mod shader cannot kill the build.
 */
class PsychRuntimeShader extends FlxRuntimeShader
{
  public var psychName(default, null):String;
  public var psychSource(default, null):String;

  public function new(?fragmentSource:String, ?vertexSource:String, ?glslVersion:String, ?psychName:String)
  {
    this.psychName = psychName ?? 'unnamed';
    this.psychSource = fragmentSource;
    super(fragmentSource, vertexSource, glslVersion);
  }

  override function __createGLProgram(vertexSource:String, fragmentSource:String):GLProgram
  {
    try
    {
      return super.__createGLProgram(vertexSource, fragmentSource);
    }
    catch (error:Dynamic)
    {
      trace('Psych shader "${psychName}" failed to compile: $error');
      trace('Psych shader "${psychName}" source:\n${psychSource ?? fragmentSource}');

      // Keep the already-prepared prefix/header but replace the shader body.
      // If even the header is the problem, fall back to a minimal version.
      try
      {
        var mainIndex:Int = fragmentSource == null ? -1 : fragmentSource.indexOf('void main');
        var safeSource:String = mainIndex > 0
          ? fragmentSource.substring(0, mainIndex) + 'void main(void) { gl_FragColor = texture2D(bitmap, openfl_TextureCoordv); }'
          : minimalFragmentSource(fragmentSource);
        return super.__createGLProgram(vertexSource, safeSource);
      }
      catch (fallbackError:Dynamic)
      {
        trace('Psych shader "${psychName}" fallback also failed: $fallbackError');
        return null;
      }
    }
  }

  static function minimalFragmentSource(source:String):String
  {
    var prefix:String = '#ifdef GL_ES\nprecision mediump float;\n#endif\n';
    if (source != null)
    {
      var varyingIndex:Int = source.indexOf('varying');
      if (varyingIndex > 0) prefix = source.substring(0, varyingIndex);
    }
    return prefix
      + 'varying vec2 openfl_TextureCoordv;\n'
      + 'uniform sampler2D bitmap;\n'
      + 'void main(void) { gl_FragColor = texture2D(bitmap, openfl_TextureCoordv); }\n';
  }
}
