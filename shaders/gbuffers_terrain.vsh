#version 120

attribute vec2 mc_Entity;
uniform float frameTimeCounter;
uniform vec3 cameraPosition;

uniform mat4 gbufferModelViewInverse;

varying vec2 texCoord;
varying vec2 lmCoord;
varying vec4 glColor;

void main() {
    vec4 pos = gl_Vertex;
    
    // Extract absolute world position
    vec4 viewPos = gl_ModelViewMatrix * pos;
    vec4 playerRelative = gbufferModelViewInverse * viewPos;
    vec3 absoluteWorld = playerRelative.xyz + cameraPosition;
    
    if (mc_Entity.x == 10000.0 || mc_Entity.x == 10001.0) {
        float speed = 2.0;
        float waveAmount = (mc_Entity.x == 10000.0) ? 0.08 : 0.04;
        
        // Modulo limits the phase to prevent precision glitches at high coordinates
        float phase = mod(frameTimeCounter * speed + absoluteWorld.x + absoluteWorld.y + absoluteWorld.z, 6.2831853);
        float wave = sin(phase) * waveAmount;
        
        if (mc_Entity.x == 10000.0) {
            // Only wave top of grass
            if (fract(absoluteWorld.y + 0.01) > 0.5) {
                pos.x += wave;
                pos.z += wave;
            }
        } else {
            // Leaves wave entirely
            pos.x += wave;
            pos.z += wave;
            pos.y += wave * 0.5;
        }
    }
    
    gl_Position = gl_ModelViewProjectionMatrix * pos;
    texCoord = gl_MultiTexCoord0.st;
    lmCoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).st;
    glColor = gl_Color;
}
