#version 330

in vec2 vertexPosition;
in vec2 lightSource;

out vec2 outVertexPosition;
out vec2 outLightSource;

uniform mat4 transform;

void main() {
    outVertexPosition = vertexPosition;
    outLightSource = lightSource;
    //outVertexPosition = (transform*vec4(vertexPosition, 0.0, 1.0)).xy;
    //outLightSource = (transform*vec4(lightSource, 0.0, 1.0)).xy;
    gl_Position = vec4(outVertexPosition, 0.0, 1.0);
}
