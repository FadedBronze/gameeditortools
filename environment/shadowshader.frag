#version 330

in vec2 fragWorldPosition;
in vec2 fragLightSourcePosition;
in float fragLightIntensity;

uniform mat4 transform;

out vec4 finalColor;

float distanceSquared(vec2 a, vec2 b) {
    vec2 d = b-a;
    return d.x*d.x + d.y*d.y;
}

void main() {
    float lightsourceDistance = pow(distanceSquared(fragWorldPosition, fragLightSourcePosition), 1.6/2);
    //finalColor = vec4(0, 0, 0, 0);
    //finalColor = vec4(0, 0, 0, 0.39216);
    finalColor = vec4(0, 0, 0, fragLightIntensity/lightsourceDistance);
}
