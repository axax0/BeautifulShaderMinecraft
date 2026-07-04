#version 120

uniform sampler2D texture;
uniform sampler2D lightmap;
uniform float frameTimeCounter;
uniform vec3 sunPosition;
uniform vec3 cameraPosition;
uniform mat4 gbufferModelViewInverse;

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

float waterNoise(vec2 p, float time) {
    float value = 0.0;
    float amp = 0.5;
    float freq = 1.0;
    vec2 shift = vec2(time * 0.5, time * 0.5);
    
    for (int i = 0; i < 3; i++) {
        value += amp * noise(p * freq + shift);
        p = mat2(0.737, -0.675, 0.675, 0.737) * p;
        freq *= 2.0;
        amp *= 0.5;
        shift = shift * 1.5 + time * 0.2;
    }
    return value;
}

void main() {
    vec4 color = texture2D(texture, texCoord) * glColor;
    if (color.a < 0.05) discard;
    
    vec4 lmColor = texture2D(lightmap, lmCoord);
    color.rgb *= lmColor.rgb;
    
    if (isWater > 0.5) {
        float waveAmp = mix(0.1, 2.0, macroNoise); // Match vertex shader
        
        // 1. Color Variation (3-Point Ramp for more variety)
        vec3 colorDark = vec3(0.01, 0.05, 0.25); // Deep Indigo/Navy
        vec3 colorMid = vec3(0.05, 0.35, 0.65);  // Ocean Teal
        vec3 colorLight = vec3(0.1, 0.8, 0.6);   // Tropical Emerald Green
        
        vec3 waterTint;
        if (macroNoise < 0.5) {
            waterTint = mix(colorDark, colorMid, macroNoise * 2.0);
        } else {
            waterTint = mix(colorMid, colorLight, (macroNoise - 0.5) * 2.0);
        }
        
        waterTint *= lmColor.rgb; // Darken the water tint at night
        
        color.rgb = mix(color.rgb, waterTint, 0.85); 
        color.a = mix(0.85, 0.6, macroNoise); 
        
        float t = frameTimeCounter * 0.75; // Slower wave animation
        float eps = 0.05; 
        vec2 p = worldPos.xz * 1.5; 
        
        // 2. Wave Amplitude Modulation
        float h  = waterNoise(p, t) * waveAmp;
        float hx = waterNoise(p + vec2(eps, 0.0), t) * waveAmp;
        float hz = waterNoise(p + vec2(0.0, eps), t) * waveAmp;
        
        float dx = (hx - h) / eps;
        float dz = (hz - h) / eps;
        
        float dist = length(viewPos);
        float waveFade = smoothstep(120.0, 30.0, dist); // Blur water surface far away
        
        dx *= waveFade;
        dz *= waveFade;
        
        float normalStrength = 4.0; 
        vec3 waveNormalWorld = normalize(vec3(-dx, normalStrength, -dz));
        
        // 3. Procedural Sea Foam Generation
        // Lowered threshold to 0.5 to ensure foam appears frequently again
        float foamThreshold = 0.5; 
        float foamAmount = smoothstep(foamThreshold, foamThreshold + 0.5, h);
        
        // High-frequency noise to break up the foam into bubbles/spray
        float foamNoise = noise(worldPos.xz * 8.0 - vec2(t * 2.0));
        foamAmount *= mix(0.2, 1.0, foamNoise); // More dynamic appearing/disappearing
        
        // Fade foam in the distance so it doesn't turn into white noisy pixels
        foamAmount *= smoothstep(100.0, 50.0, dist);
        
        // Apply Foam - 50% transparent, soft white, properly shaded by lightmap
        vec3 foamColor = vec3(1.0, 1.0, 1.0) * lmColor.rgb; 
        color.rgb = mix(color.rgb, foamColor, clamp(foamAmount * 0.5, 0.0, 1.0)); 
        color.a = mix(color.a, 0.85, clamp(foamAmount * 0.5, 0.0, 1.0));
        
        color.rgb += h * 0.02;
        
        // Specular & Fresnel Calculation
        mat3 viewToWorld = mat3(
            gbufferModelViewInverse[0].xyz,
            gbufferModelViewInverse[1].xyz,
            gbufferModelViewInverse[2].xyz
        );
        vec3 sunDirWorld = normalize(viewToWorld * sunPosition);
        vec3 viewDirWorld = normalize(cameraPosition - worldPos);
        
        vec3 halfDir = normalize(sunDirWorld + viewDirWorld);
        float NdotH = max(dot(waveNormalWorld, halfDir), 0.0);
        float spec = pow(NdotH, 512.0); 
        
        // Foam absorbs light and prevents specular reflections / sky reflections
        color.rgb += vec3(1.0, 0.9, 0.8) * spec * 1.5 * (1.0 - foamAmount);
        
        float NdotV = max(dot(waveNormalWorld, viewDirWorld), 0.0);
        float fresnel = pow(1.0 - NdotV, 5.0);
        fresnel = clamp(fresnel, 0.0, 0.8);
        
        color.a = mix(color.a, 0.95, fresnel); 
        color.rgb = mix(color.rgb, vec3(0.4, 0.6, 0.8), fresnel * 0.7 * (1.0 - foamAmount)); 
    }
    
    gl_FragData[0] = color;
}
