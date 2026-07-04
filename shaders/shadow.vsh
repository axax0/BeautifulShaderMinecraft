#version 120

varying vec2 texCoord;
varying vec4 color;

vec2 distort(vec2 pos) {
    float d = length(pos);
    float distortionFactor = d * 0.9 + 0.1;
    return pos / distortionFactor;
}

void main() {
    gl_Position = ftransform();
    gl_Position.xyz /= gl_Position.w;
    
    // Apply Shadow Distortion to drastically increase resolution near the player
    gl_Position.xy = distort(gl_Position.xy);
    gl_Position.z = gl_Position.z * 0.2;
    
    texCoord = gl_MultiTexCoord0.st;
    color = gl_Color;
}
