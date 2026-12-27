#version 330

in vec2 position;
in vec2 lightSource;

out vec2 fragWorldPosition;
out vec2 fragLightSourcePosition;

uniform mat4 transform;

void main() {
    fragWorldPosition = position;
    fragLightSourcePosition = lightSource;
    gl_Position = transform*vec4(position, 0.0, 1.0);
}
