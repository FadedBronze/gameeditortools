#version 330

in vec2 outVertexPosition;
in vec2 outLightPosition;

out vec4 finalColor;

float distanceSquared(vec2 a, vec2 b) {
    vec2 d = b-a;
    return d.x*d.x + d.y*d.y;
}

void main() {
    float lightValue = distanceSquared(outLightPosition, outVertexPosition);
    float k = 1;
    finalColor = vec4(1.0, 0.0, 0.0, 1.0); //vec4(0, 0, 0, k/max(lightValue, 0.00001));
}
