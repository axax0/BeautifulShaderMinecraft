#version 120

uniform sampler2D colortex0;
uniform sampler2D depthtex0;
uniform sampler2D shadowtex0;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform vec3 sunPosition;
uniform float far;
uniform vec3 fogColor;
uniform vec3 skyColor;
uniform float rainStrength;

varying vec2 texCoord;

// --- NOISE FUNCTIONS FOR VOLUMETRIC CLOUDS --- //
float hash2(vec2 p) {
    vec3 p3  = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), u.x),
               mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm2(vec2 p) {
    float f = 0.0;
    float amp = 0.5;
    for(int i = 0; i < 3; i++) {
        f += amp * noise2(p);
        p = mat2(0.8, -0.6, 0.6, 0.8) * p * 2.0;
        amp *= 0.5;
    }
    return f;
}

float hash3(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    
    float n000 = hash3(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash3(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash3(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash3(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash3(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash3(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash3(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash3(i + vec3(1.0, 1.0, 1.0));
    
    float n00 = mix(n000, n100, u.x);
    float n10 = mix(n010, n110, u.x);
    float n01 = mix(n001, n101, u.x);
    float n11 = mix(n011, n111, u.x);
    
    float n0 = mix(n00, n10, u.y);
    float n1 = mix(n01, n11, u.y);
    
    return mix(n0, n1, u.z);
}

float cloudMinY = 240.0;
float cloudMaxY = 320.0;

float getCloudDensity(vec3 p, float t) {
    float heightGradient = (p.y - cloudMinY) / (cloudMaxY - cloudMinY);
    if (heightGradient <= 0.0 || heightGradient >= 1.0) return 0.0;
    
    // pow(..., 0.5) creates a wider, flatter curve, making the clouds less perfectly spherical
    float shape = pow(sin(heightGradient * 3.1415926), 0.5);
    
    vec3 wind = vec3(t * 3.0, 0.0, t * 1.5);
    p += wind;
    
    // Macro shape (fast 2D FBM)
    // Rain reduces the subtraction threshold, causing clouds to merge into a massive storm front
    // Capped at 60% and smoothed out so it doesn't thicken instantly
    float smoothedRain = smoothstep(0.3, 1.0, rainStrength);
    float rainCloudBoost = mix(0.1, 0.0, smoothedRain); // Tuned for exactly ~60% solid
    float density = fbm2(p.xz * 0.008) - rainCloudBoost; 
    
    // Force density to 0 smoothly at the top and bottom boundaries
    density -= (1.0 - shape) * 0.6; // Reduced subtraction to soften the shape
    
    // Optimization: Skip expensive 3D noise if completely outside cloud macro-shape
    if (density <= 0.0) return 0.0;
    
    // Micro detail (3D Noise for fluffy edges and volumes)
    // Rain also makes clouds thicker/fluffier
    float detailNoise = noise3(p * 0.05) * 0.4;
    density -= detailNoise * mix(1.0, 0.5, rainStrength); 
    
    return max(0.0, density * 2.5);
}

// Fast version without 3D noise for incredibly cheap lighting/shadow calculations!
float getCloudDensityFast(vec3 p, float t) {
    float heightGradient = (p.y - cloudMinY) / (cloudMaxY - cloudMinY);
    if (heightGradient <= 0.0 || heightGradient >= 1.0) return 0.0;
    
    float shape = pow(sin(heightGradient * 3.1415926), 0.5);
    vec3 wind = vec3(t * 3.0, 0.0, t * 1.5);
    p += wind;
    
    float smoothedRain = smoothstep(0.3, 1.0, rainStrength);
    float rainCloudBoost = mix(0.1, 0.0, smoothedRain); 
    float density = fbm2(p.xz * 0.008) - rainCloudBoost; 
    density -= (1.0 - shape) * 0.6;
    
    return max(0.0, density * 2.5);
}
// --------------------------------------------- //

vec3 getSkyAtmosphere(vec3 rd, vec3 sunDirWorld, float sunHeight) {
    float isDay = smoothstep(-0.1, 0.1, sunHeight);
    
    // Day Sky
    vec3 dayZenith = vec3(0.05, 0.25, 0.6); // Deeper blue
    vec3 dayHorizon = vec3(0.5, 0.75, 0.95);
    vec3 daySky = mix(dayHorizon, dayZenith, max(0.0, rd.y));
    
    // Night Sky
    vec3 nightZenith = vec3(0.01, 0.02, 0.04);
    vec3 nightHorizon = vec3(0.05, 0.1, 0.15);
    vec3 nightSky = mix(nightHorizon, nightZenith, max(0.0, rd.y));
    
    // Darken sky significantly and add thick haze color during rain/storms
    vec3 sky = mix(nightSky, daySky, isDay);
    vec3 rainHazeColor = mix(vec3(0.15, 0.2, 0.25), vec3(0.4, 0.45, 0.5), smoothstep(-0.1, 0.1, sunHeight));
    sky = mix(sky, rainHazeColor, rainStrength * 0.85);
    
    // Sunset Horizon Gradient (Synchronized for both sky and fog)
    float sunsetIntensity = 1.0 - smoothstep(0.0, 0.2, abs(sunHeight));
    if (sunsetIntensity > 0.0) {
        float sunDirXZ = max(0.0, dot(normalize(rd.xz), normalize(sunDirWorld.xz)));
        
        // Multi-layered sunset colors based on vertical height
        vec3 deepOrange = vec3(1.0, 0.35, 0.05);
        vec3 vibrantPink = vec3(1.0, 0.15, 0.45);
        vec3 richPurple = vec3(0.5, 0.1, 0.6);
        
        // Smooth gradient going up into the sky
        vec3 vertGradient = mix(deepOrange, vibrantPink, smoothstep(0.0, 0.15, abs(rd.y)));
        vertGradient = mix(vertGradient, richPurple, smoothstep(0.12, 0.35, abs(rd.y)));
        
        // Spread the sunset out nicely over a larger area
        float horizonBand = exp(-abs(rd.y) * 5.0); // Spread much wider
        float highBand = exp(-abs(rd.y) * 2.0); // Spread much wider
        vec3 sunsetColor = vertGradient * (horizonBand * 1.0 + highBand * 0.3); // Slightly less intense multiplier
        
        // Bright golden/yellow glowing core exactly where the sun is
        vec3 goldenCenter = vec3(1.0, 0.85, 0.2) * pow(sunDirXZ, 6.0) * exp(-abs(rd.y) * 8.0); // Wider and softer core
        
        // Combine everything, heavily weighted towards the sun's horizontal direction
        sky += (sunsetColor * pow(sunDirXZ, 0.8) + goldenCenter) * sunsetIntensity * mix(1.0, 0.05, rainStrength) * 1.1; // Wider spread (0.8 instead of 1.2), slightly reduced final power
    }
    
    return sky;
}

vec3 getProceduralSky(vec3 rd, vec3 sunDirWorld, float sunHeight) {
    vec3 sky = getSkyAtmosphere(rd, sunDirWorld, sunHeight);
    float isDay = smoothstep(-0.1, 0.1, sunHeight);
    
    // Procedural Stars (Stable 3D Grid to prevent aliasing/flickering on movement)
    if (isDay < 1.0) {
        vec3 starGrid = floor(rd * 150.0);
        float starNoise = hash3(starGrid);
        if (starNoise > 0.985) { 
            vec3 cellCenter = normalize((starGrid + 0.5) / 150.0);
            float dist = distance(rd, cellCenter);
            float starSize = mix(0.0008, 0.0018, fract(starNoise * 74.1)); // Made stars smaller
            
            // Bright solid core and large soft glowing halo
            float core = smoothstep(starSize, starSize * 0.1, dist);
            float halo = smoothstep(starSize * 5.0, 0.0, dist) * 0.2; // Fainter, more subtle glow
            
            // TWINKLE LOGIC
            float twinkleSpeed = mix(1.0, 3.0, fract(starNoise * 113.5)); // Random speed per star
            float twinklePhase = fract(starNoise * 291.2) * 6.28318; // Random starting phase
            float twinkle = sin(frameTimeCounter * twinkleSpeed + twinklePhase) * 0.5 + 0.5; // 0.0 to 1.0
            float brightness = mix(0.2, 1.0, twinkle * fract(starNoise * 42.1)); // Random twinkle depth per star
            
            // Give stars a slight magical tint (some blueish, some golden)
            vec3 starColor = mix(vec3(0.7, 0.85, 1.0), vec3(1.0, 0.9, 0.7), fract(starNoise * 53.2));
            vec3 finalStar = starColor * (core + halo) * brightness * fract(starNoise * 12.3) * 2.0;
            
            sky += finalStar * (1.0 - isDay) * smoothstep(0.0, 0.3, rd.y);
        }
    }
    
    // Add beautiful noise variance to the sky (cosmic dust / atmospheric haze)
    float n1 = noise3(rd * 3.0 + vec3(0.0, sunHeight * 0.2, 0.0));
    float n2 = noise3(rd * 8.0);
    float variance = (n1 * 0.7 + n2 * 0.3);
    
    // Night space nebulae/dust
    vec3 spaceDust = mix(vec3(0.01, 0.01, 0.08), vec3(0.12, 0.02, 0.18), variance);
    sky += spaceDust * (1.0 - isDay) * smoothstep(0.2, 0.9, variance) * smoothstep(0.3, 0.6, rd.y); // Fade out entirely near horizon
    
    // Daytime subtle wisps
    sky += vec3(0.15, 0.2, 0.3) * isDay * smoothstep(0.65, 0.95, variance) * smoothstep(0.2, 0.5, rd.y); // Fade out near horizon
    
    return sky;
}

vec2 distort(vec2 pos) {
    float d = length(pos);
    float distortionFactor = d * 0.9 + 0.1;
    return pos / distortionFactor;
}

float getBilinearShadow(vec2 uv, float z, float bias) {
    vec2 resolution = vec2(2048.0);
    vec2 pixelPos = uv * resolution - 0.5;
    vec2 fracPart = fract(pixelPos);
    vec2 integerPart = floor(pixelPos);
    
    vec2 texelSize = 1.0 / resolution;
    
    float d00 = texture2D(shadowtex0, (integerPart + vec2(0.5, 0.5)) * texelSize).r;
    float d10 = texture2D(shadowtex0, (integerPart + vec2(1.5, 0.5)) * texelSize).r;
    float d01 = texture2D(shadowtex0, (integerPart + vec2(0.5, 1.5)) * texelSize).r;
    float d11 = texture2D(shadowtex0, (integerPart + vec2(1.5, 1.5)) * texelSize).r;
    
    float s00 = z - bias > d00 ? 0.0 : 1.0;
    float s10 = z - bias > d10 ? 0.0 : 1.0;
    float s01 = z - bias > d01 ? 0.0 : 1.0;
    float s11 = z - bias > d11 ? 0.0 : 1.0;
    
    float s0 = mix(s00, s10, fracPart.x);
    float s1 = mix(s01, s11, fracPart.x);
    return mix(s0, s1, fracPart.y);
}

void main() {
    vec3 color = texture2D(colortex0, texCoord).rgb;
    float depth = texture2D(depthtex0, texCoord).r;
    
    vec4 ndc = vec4(texCoord * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec4 viewPos = gbufferProjectionInverse * ndc;
    viewPos /= viewPos.w;
    
    vec4 playerPos = gbufferModelViewInverse * viewPos;
    
    float shadowMult = 1.0;
    
    // --- SHADOW CALCULATION ---
    if (depth < 1.0) {
        vec4 shadowViewPos = shadowModelView * playerPos;
        vec4 shadowClipPos = shadowProjection * shadowViewPos;
        shadowClipPos.xyz /= shadowClipPos.w;
        
        shadowClipPos.xy = distort(shadowClipPos.xy);
        shadowClipPos.z = shadowClipPos.z * 0.2;
        
        vec3 shadowNDC = shadowClipPos.xyz;
        vec3 shadowUV = shadowNDC * 0.5 + 0.5;
        
        if (shadowUV.x >= 0.0 && shadowUV.x <= 1.0 && 
            shadowUV.y >= 0.0 && shadowUV.y <= 1.0 && 
            shadowUV.z >= 0.0 && shadowUV.z <= 1.0) {
            
            float bias = 0.001; 
            vec2 texelSize = vec2(1.0 / 2048.0);
            float shadowSum = 0.0;
            
            for(int x = -1; x <= 1; x++) {
                for(int y = -1; y <= 1; y++) {
                    shadowSum += getBilinearShadow(shadowUV.xy + vec2(float(x), float(y)) * texelSize * 2.5, shadowUV.z, bias);
                }
            }
            shadowMult = mix(0.55, 1.0, shadowSum / 9.0);
            
            // Smoothly fade shadows out before reaching the edge of the shadow map to prevent sharp pop-in and glitches
            float distToPlayer = length(playerPos.xyz);
            float shadowFade = smoothstep(150.0, 110.0, distToPlayer);
            shadowMult = mix(1.0, shadowMult, shadowFade);
            
            // Make shadows 50% transparent during rain storms
            shadowMult = mix(shadowMult, mix(shadowMult, 1.0, 0.5), rainStrength);
        }
    }
    
    color *= shadowMult;
    
    // --- GLOBAL VECTORS ---
    mat3 viewToWorld = mat3(
        gbufferModelViewInverse[0].xyz,
        gbufferModelViewInverse[1].xyz,
        gbufferModelViewInverse[2].xyz
    );
    vec3 sunDirWorld = normalize(viewToWorld * sunPosition);
    vec3 ro = cameraPosition;
    vec3 rd = normalize(playerPos.xyz);
    
    // Light direction flips to the moon at night
    vec3 lightDir = sunDirWorld.y > 0.0 ? sunDirWorld : -sunDirWorld;
    
    // --- PROCEDURAL SKYBOX + VANILLA MOON/SUN ---
    if (depth >= 0.99999) {
        vec3 vanillaSunMoon = color;
        color = getProceduralSky(rd, sunDirWorld, sunDirWorld.y);
        
        // gbuffers_skybasic renders the vanilla sky gradient as pure black.
        // The vanilla sun and moon are drawn on top of this black background.
        // We simply add them to our procedural sky! 
        // We only add this above the horizon to avoid the bright void color in the lower hemisphere.
        // Also suppress sun/moon visibility significantly during rainstorms
        if (rd.y > -0.05) {
            color += vanillaSunMoon * mix(1.0, 0.1, rainStrength);
        }
    }
    
    float dither = fract(52.9829189 * fract(dot(texCoord * vec2(1920.0, 1080.0), vec2(0.06711056, 0.00583715))));
    
    // --- ATMOSPHERIC HAZE ---
    if (depth < 1.0) {
        float fogDist = length(playerPos.xyz);
        float fogFactor = 1.0 - exp(-fogDist * 0.003); // Thicker ambient fog globally
        
        // Massive ambient haze during rain that reacts to environment color
        float rainAmbientHaze = 1.0 - exp(-fogDist * 0.03); // Even thicker during rain
        fogFactor = mix(fogFactor, max(fogFactor, rainAmbientHaze), rainStrength);
        
        float worldY = playerPos.y + cameraPosition.y;
        float heightFog = exp(-max(worldY - 60.0, 0.0) * 0.03); 
        fogFactor *= mix(0.2, 1.0, heightFog);
        
        // Solid fog at render distance to completely hide chunk loading/unloading
        float chunkDist2D = length(playerPos.xz);
        float chunkFog = smoothstep(far * 0.4, far * 0.85, chunkDist2D); // Pull chunk fog much closer for a hazier horizon
        fogFactor = max(fogFactor, chunkFog);
        
        // --- SYNCHRONIZE FOG WITH PROCEDURAL SKY ---
        // By using the exact same sky function for the fog color, blocks at the render 
        // distance (100% fog) will mathematically perfectly match the sky behind them!
        vec3 baseFogColor = getSkyAtmosphere(rd, sunDirWorld, sunDirWorld.y);
        
        // Boost fog density heavily during rain
        fogFactor = mix(fogFactor, 1.0, rainStrength * smoothstep(far * 0.1, far * 0.6, chunkDist2D));
        
        float lightDotView = dot(rd, lightDir);
        float lightGlow = max(0.0, lightDotView);
        
        float sunHeight = max(0.0, sunDirWorld.y);
        baseFogColor += vec3(1.0, 0.8, 0.5) * pow(lightGlow, 32.0) * 0.15 * sunHeight * mix(1.0, 0.0, rainStrength); // Suppress bright fog glow during rain
        
        color = mix(color, baseFogColor, clamp(fogFactor, 0.0, 1.0));
    }
    
    // --- SUN FLARE / GLOW ---
    float sunDot = dot(rd, sunDirWorld);
    if (depth >= 0.99999 && sunDot > 0.0 && sunDirWorld.y > -0.05) { // Only draw flare if sun is above/near horizon
        float flare = pow(sunDot, 128.0) * 3.0; // Wider corona
        flare += pow(sunDot, 1024.0) * 20.0; // Intense glowing core
        
        // Simple starburst rays emanating from sun
        vec3 right = normalize(cross(sunDirWorld, vec3(0.0, 1.0, 0.0)));
        vec3 up = normalize(cross(right, sunDirWorld));
        float angle = atan(dot(rd, up), dot(rd, right));
        float starburst = pow(sin(angle * 12.0) * 0.5 + 0.5, 4.0) + pow(sin(angle * 5.0 + 1.2) * 0.5 + 0.5, 8.0);
        flare += starburst * pow(sunDot, 64.0) * 2.0;
        
        float sunHeight = max(0.0, sunDirWorld.y);
        vec3 flareColor = mix(vec3(1.0, 0.4, 0.1), vec3(1.0, 0.95, 0.9), smoothstep(0.0, 0.3, sunHeight));
        
        color += flareColor * flare;
    }
    
    // --- VOLUMETRIC GODRAYS ---
    float maxVlDist = min(depth < 1.0 ? length(playerPos.xyz) : 160.0, 160.0);
    
    if (maxVlDist > 2.0) {
        int vlSteps = 16; 
        float vlStepSize = maxVlDist / float(vlSteps);
        
        float vlRayT = vlStepSize * dither;
        float vlScattering = 0.0;
        
        for (int i = 0; i < vlSteps; i++) {
            vec3 vPos = rd * vlRayT; 
            
            vec4 sViewPos = shadowModelView * vec4(vPos, 1.0);
            vec4 sClipPos = shadowProjection * sViewPos;
            sClipPos.xyz /= sClipPos.w;
            sClipPos.xy = distort(sClipPos.xy);
            sClipPos.z = sClipPos.z * 0.2;
            vec3 sUV = sClipPos.xyz * 0.5 + 0.5;
            
            if (sUV.x > 0.0 && sUV.x < 1.0 && sUV.y > 0.0 && sUV.y < 1.0 && sUV.z > 0.0 && sUV.z < 1.0) {
                float sDepth = texture2D(shadowtex0, sUV.xy).r;
                float sLight = (sUV.z - 0.001 > sDepth) ? 0.0 : 1.0;
                vlScattering += sLight;
            } else {
                vlScattering += 1.0; // Assume fully lit outside shadow map
            }
            vlRayT += vlStepSize;
        }
        
        vlScattering /= float(vlSteps);
        
        float lightDot = dot(rd, lightDir);
        float phase = pow(max(lightDot, 0.0), 6.0) * 1.5 + 0.3; 
        
        float avgWorldY = (rd * (maxVlDist * 0.5)).y + cameraPosition.y; 
        float vlDensity = exp(-max(avgWorldY - 70.0, 0.0) * 0.02);
        
        vec3 dayTint = vec3(1.0, 0.9, 0.7);
        vec3 nightTint = vec3(0.2, 0.4, 0.8);
        vec3 godrayColor = mix(nightTint, dayTint, smoothstep(-0.1, 0.1, sunDirWorld.y));
        
        float intensity = mix(0.8, 0.15, smoothstep(-0.1, 0.1, sunDirWorld.y)); // Massively boost moon rays
        float twilightFade = smoothstep(0.0, 0.03, abs(sunDirWorld.y)); // Quick fade near horizon to hide the sun->moon flip
        
        vec3 godrayTint = godrayColor * phase * intensity * vlDensity * twilightFade; 
        godrayTint *= mix(1.0, 0.0, rainStrength); // No volumetric god rays during rain
        
        color += vlScattering * godrayTint * min(maxVlDist / 50.0, 1.0);
    }
    
    // --- VOLUMETRIC CLOUDS ---
    float maxDist = (depth < 1.0) ? length(playerPos.xyz) : max(far * 1.5, 700.0); // Slightly reduced render distance
    
    float tMin = (cloudMinY - ro.y) / rd.y;
    float tMax = (cloudMaxY - ro.y) / rd.y;
    
    float tStart = min(tMin, tMax);
    float tEnd = max(tMin, tMax);
    
    if (tEnd > 0.0 && tStart < maxDist) {
        tStart = max(tStart, 0.0);
        tEnd = min(tEnd, maxDist);
        
        if (tStart < tEnd) {
            int steps = 16; // Massive optimization: reduced from 30 back to 16
            float stepSize = (tEnd - tStart) / float(steps);
            
            // Jitter/Dither ray start to completely eliminate stair-stepping bands!
            float rayT = tStart + stepSize * dither;
            
            float transmittance = 1.0;
            vec3 scatteredLight = vec3(0.0);
            float time = frameTimeCounter;
            
            // Raymarch loop
            for(int i = 0; i < steps; i++) {
                if (transmittance < 0.05) break;
                
                vec3 p = ro + rd * rayT;
                float density = getCloudDensity(p, time);
                
                // Fade out clouds smoothly towards the edge of render distance
                float dist2d = length(p.xz - cameraPosition.xz);
                float fadeStart = max(far * 1.2, 500.0);
                float fadeEnd = max(far * 1.5, 700.0);
                float distanceFade = smoothstep(fadeEnd, fadeStart, dist2d);
                density *= distanceFade;
                
                if (density > 0.01) {
                    // Massive optimization: use Fast density check (skips 3D noise) for shadows
                    vec3 sunStep = lightDir * 8.0; // Use lightDir so it points to the moon at night!
                    float lightDensity = getCloudDensityFast(p + sunStep, time);
                    
                    float timeOfDay = smoothstep(-0.05, 0.05, sunDirWorld.y); // 0 at night, 1 at day
                    
                    // Reduced attenuation so sunlight penetrates deeper into the cloud, making them less grey
                    // During rain, clouds absorb much more light
                    float rainAbsorption = mix(2.0, 5.0, rainStrength);
                    float lightTransmittance = exp(-lightDensity * rainAbsorption);
                    
                    vec3 nightAmbient = vec3(0.15, 0.2, 0.25); // Brighter night clouds
                    vec3 dayAmbient = vec3(0.4, 0.43, 0.48); // Brighter shadow base
                    vec3 ambientLight = mix(nightAmbient, dayAmbient, timeOfDay); 
                    
                    // Blend clouds directly into the rain haze color so they mathematically match the sky exactly
                    vec3 rainHazeColor = mix(vec3(0.15, 0.2, 0.25), vec3(0.4, 0.45, 0.5), timeOfDay);
                    ambientLight = mix(ambientLight, rainHazeColor * 0.85, rainStrength); // Keep some darkness for volume
                    
                    vec3 nightLightColor = vec3(0.3, 0.5, 0.8);
                    vec3 dayLightColor = vec3(1.0, 0.9, 0.8);
                    vec3 lightColor = mix(nightLightColor, dayLightColor, timeOfDay);
                    lightColor *= mix(1.0, 0.15, rainStrength); // Restore a tiny bit of sun tint for volume
                    
                    float twilightFade = smoothstep(0.0, 0.03, abs(sunDirWorld.y));
                    vec3 directionalLight = lightColor * lightTransmittance * mix(0.5, 1.5, timeOfDay) * twilightFade; 
                    
                    vec3 cloudColor = ambientLight + directionalLight;
                    
                    float stepTransmittance = exp(-density * stepSize * 0.15);
                    float stepAlpha = (1.0 - stepTransmittance);
                    
                    scatteredLight += cloudColor * stepAlpha * transmittance;
                    transmittance *= stepTransmittance;
                }
                rayT += stepSize;
            }
            
            // Blend volumetric clouds over the world/sky
            color = color * transmittance + scatteredLight;
        }
    }
    
    // Darken night globally (subtly) and heavily darken global scene during rain storms
    float nightDarken = mix(0.7, 1.0, smoothstep(-0.1, 0.1, sunDirWorld.y));
    color *= nightDarken;
    
    // Rain darken should be less harsh at night
    float isDayTime = smoothstep(-0.1, 0.1, sunDirWorld.y);
    float rainDarken = mix(1.0, mix(0.7, 0.5, isDayTime), rainStrength);
    color *= rainDarken;
    
    gl_FragData[0] = vec4(color, 1.0);
}
