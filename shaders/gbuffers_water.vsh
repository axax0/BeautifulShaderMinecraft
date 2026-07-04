#version 120

attribute vec2 mc_Entity;
uniform float frameTimeCounter;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;

varying vec2 texCoord;
varying vec2 lmCoord;
varying vec4 glColor;
varying vec3 worldPos;
varying vec3 viewPos;
varying vec3 normal;
varying float isWater;
varying float macroNoise;

float hash(vec2 p) {
    vec3 p3  = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float getMacroNoise(vec2 pos, float time) {
    float n = noise(pos * 0.03 + vec2(time * 0.01));
    n += noise(pos * 0.06 - vec2(time * 0.02)) * 0.5;
    return n / 1.5;
}

void main() {
    vec4 pos = gl_Vertex;
    
    vec4 playerRelative = gbufferModelViewInverse * gl_ModelViewMatrix * pos;
    worldPos = playerRelative.xyz + cameraPosition;
    isWater = 0.0;
    macroNoise = 0.0;
    
    if (mc_Entity.x > 10001.5 && mc_Entity.x < 10002.5) {
        isWater = 1.0;
        
        float t = frameTimeCounter * 0.75; // Slower wave animation
        macroNoise = getMacroNoise(worldPos.xz, t);
        float waveAmp = mix(0.1, 3.5, macroNoise);
        
        float wave = noise(worldPos.xz * 0.3 + vec2(t * 0.5, t * 0.3));
        wave += noise(worldPos.xz * 0.7 - vec2(t * 0.2, t * 0.4)) * 0.5;
        
        // Negative Wave Offset: Waves pull DOWN into deep troughs, never rising above standard water level
        pos.y -= (wave * 0.2) * waveAmp; 
    }
    
    viewPos = (gl_ModelViewMatrix * pos).xyz;
    normal = normalize(gl_NormalMatrix * gl_Normal);
    
    gl_Position = gl_ModelViewProjectionMatrix * pos;
    texCoord = gl_MultiTexCoord0.st;
    lmCoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glColor = gl_Color;
}
