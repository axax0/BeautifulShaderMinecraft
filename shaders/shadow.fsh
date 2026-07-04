#version 120

uniform sampler2D gtexture; // Vanilla texture

varying vec2 texCoord;
varying vec4 color;

void main() {
    vec4 texColor = texture2D(gtexture, texCoord);
    if (texColor.a < 0.1) discard; // Support transparent leaves/grass
    gl_FragColor = texColor * color;
}
