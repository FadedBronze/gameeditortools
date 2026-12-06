#version 330

in vec2 perlinSamplePos;
out vec4 finalColor;

uniform uint perlinSeed;
uniform float threshold;
uniform float frequency;

const float PI = 3.14159265359;

vec2 random_grad(uint seed, vec2 st) {
    // will choose a different method this is fine for now
    float fseed = float(seed % 10000u);
    float angle = fract(sin(dot(vec3(st.x, st.y, fseed), vec3(12.9898, 78.233, 32.932))) * 43758.5453123)*PI*2;
    return vec2(cos(angle), sin(angle));
}

float ease(float t) {
    return ((6*t - 15)*t + 10)*t*t*t;
}

float lerp(float a, float b, float t) {
    return a+(b-a)*t;
}

float sample_perlin_noise(uint perlinSeed, vec2 position) {
    vec2 corner = floor(position);

    vec2 bottom_left = corner + vec2(0, 0);
    vec2 bottom_left_grad = random_grad(perlinSeed, bottom_left);
    vec2 bottom_left_delta = position - bottom_left;
    float dp_bottom_left = dot(bottom_left_delta, bottom_left_grad);

    vec2 bottom_right = corner + vec2(1, 0);
    vec2 bottom_right_grad = random_grad(perlinSeed, bottom_right);
    vec2 bottom_right_delta = position - bottom_right;
    float dp_bottom_right = dot(bottom_right_delta, bottom_right_grad);

    vec2 top_right = corner + vec2(1, 1);
    vec2 top_right_grad = random_grad(perlinSeed, top_right);
    vec2 top_right_delta = position - top_right;
    float dp_top_right = dot(top_right_delta, top_right_grad);
    
    vec2 top_left = corner + vec2(0, 1);
    vec2 top_left_grad = random_grad(perlinSeed, top_left);
    vec2 top_left_delta = position - top_left;
    float dp_top_left = dot(top_left_delta, top_left_grad);

    vec2 corner_delta = position - corner;
    
    float ex = ease(corner_delta.x);
    float ey = ease(corner_delta.y);

    float samp = lerp(
        lerp(dp_bottom_left, dp_top_left, ey),
        lerp(dp_bottom_right, dp_top_right, ey),
        ex
    );

    // put in 0..<1 range
    return samp/2+0.5;
}

void main() {
    float samp = sample_perlin_noise(perlinSeed, perlinSamplePos*frequency);
    //finalColor = vec4(1.0*samp, 1.0*samp, 1.0*samp, 1.0);//vec4(perlinSamplePos, 1.0, 1.0);
    if (samp > threshold) {
        finalColor = vec4(1.0, 1.0, 1.0, 0.0);
    } else {
        finalColor = vec4(0.0, 0.0, 0.0, 1.0);
    }
}
