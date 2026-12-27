#version 330

in vec2 position;
in vec2 lightSource;

out vec2 outPosition;
out vec2 outLightSource;

uniform mat4 transform;

void main() {
    outPosition = (transform*vec4(position, 0.0, 1.0)).xy;
    outLightSource = (transform*vec4(lightSource, 0.0, 1.0)).xy;
    gl_Position = vec4(outPosition, 0.0, 1.0);
}
