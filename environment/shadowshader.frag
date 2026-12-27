#version 330

in vec2 outPosition;
in vec2 outLightSource;

out vec4 finalColor;

float distanceSquared(vec2 a, vec2 b) {
    vec2 d = b-a;
    return d.x*d.x + d.y*d.y;
}

void main() {
    float lightValue = distanceSquared(outLightSource, outPosition);
    float k = 1;
    finalColor = vec4(0, 0, 0, lightValue);
}
