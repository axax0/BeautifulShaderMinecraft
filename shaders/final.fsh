#version 120

uniform sampler2D colortex0;
varying vec2 texCoord;

void main() {
    vec3 color = texture2D(colortex0, texCoord).rgb;
    
    // Tonemapping (ACES approximation)
    color = clamp((color * (2.51 * color + 0.03)) / (color * (2.43 * color + 0.59) + 0.14), 0.0, 1.0);
    
    // Vignette
    float dist = distance(texCoord, vec2(0.5));
    float vignette = smoothstep(0.8, 0.3, dist);
    color = mix(color, color * vignette, 0.3); // Make vignette very subtle
    
    // Saturation & Contrast
    const float Saturation = 1.05; // Was 1.3
    const float Contrast = 1.05; // Was 1.15
    const float Brightness = 1.0; // Was 1.1
    
    vec3 lumaWeights = vec3(0.2126, 0.7152, 0.0722);
    float luma = dot(color, lumaWeights);
    color = mix(vec3(luma), color, Saturation);
    color = (color - 0.5) * Contrast + 0.5;
    color *= Brightness;
    
    gl_FragColor = vec4(color, 1.0);
}
