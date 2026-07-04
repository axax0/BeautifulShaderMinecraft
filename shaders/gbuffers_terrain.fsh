#version 120

uniform sampler2D gtexture;
uniform sampler2D lightmap;

varying vec2 texCoord;
varying vec2 lmCoord;
varying vec4 glColor;

void main() {
    vec4 color = texture2D(gtexture, texCoord) * glColor;
    if (color.a < 0.1) discard;
    
    color *= texture2D(lightmap, lmCoord);
    
    gl_FragData[0] = color;
}
