#version 120
void main() {
    // Render the vanilla sky gradient as pure black!
    // This removes the vanilla sunset/sky colors completely.
    // However, gbuffers_skytextured will still draw the sun and moon on top of this black background.
    // Then in composite.fsh, we can safely ADD the sun and moon to our procedural sky!
    gl_FragData[0] = vec4(0.0, 0.0, 0.0, 1.0);
}
