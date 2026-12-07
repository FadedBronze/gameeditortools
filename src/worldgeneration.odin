package main

import la "core:math/linalg"
import "core:math/rand"
import "core:math"
import "core:hash/xxhash"
import "core:slice"
import rl "vendor:raylib"
import ut "project:utils"
import "vendor:raylib/rlgl"

// position should be floored to a corner point
//get_position_grad_vector :: proc(seed: u32, position: la.Vector2f64) -> la.Vector2f64 {
//    seed := seed
//
//    position_i32 := [2]i32{
//        i32(position.x),
//        i32(position.y),
//    }
//
//    position_bytes := slice.from_ptr(transmute(^u8)&position_i32, 8)
//    seed_bytes := slice.from_ptr(transmute(^u8)&seed, 4)
//
//    hash_bytes: [12]u8
//    copy(hash_bytes[0:8], position_bytes)
//    copy(hash_bytes[8:12], seed_bytes)
//
//    // there likely is a better way to do this
//    bottom_left_seed := xxhash.XXH3_64(hash_bytes[:])
//    rand.reset(bottom_left_seed)
//
//    angle := rand.float64_uniform(0.0, math.PI*2)
//
//    return {math.cos(angle), math.sin(angle)}
//}

fract :: proc(num: $T) -> T {
    return num - math.floor(num)
}

// exists in fragment shader aswell
uint32_hash :: proc(num: u32) -> u32 {
    x: u32 = num
    x ~= x >> 16
    x *= 0x7FEB352D
    x ~= x >> 15;
    x *= 0x846CA68B
    x ~= x >> 16;
    return x;
}

// exists in fragment shader aswell
get_position_grad_vector :: proc(seed: u32, position: la.Vector2f64) -> la.Vector2f64 {
    hashed: u32 = uint32_hash(
        u32(i32(position.x))*2000+
        u32(i32(position.y))*1243+
        seed
    )
    random := f32(hashed) / 4294967295.0;
    angle := f64(random * 2.0 * math.PI);
    return la.Vector2f64{math.cos(angle), math.sin(angle)};
}

ease :: proc(t: f64) -> f64 {
    return ((6*t - 15)*t + 10)*t*t*t;
}

sample_perlin_noise :: proc(seed: u32, position: la.Vector2f64) -> f64 {
    // each cell is 1 unit
    corner := la.Vector2f64{math.floor(position.x), math.floor(position.y)}

    bottom_left := corner
    bottom_left_grad := get_position_grad_vector(seed, bottom_left)
    bottom_left_delta := position - bottom_left
    dp_bottom_left := la.dot(bottom_left_delta, bottom_left_grad)

    bottom_right := corner + {1, 0}
    bottom_right_grad := get_position_grad_vector(seed, bottom_right)
    bottom_right_delta := position - bottom_right
    dp_bottom_right := la.dot(bottom_right_delta, bottom_right_grad)

    top_right := corner + {1, 1}
    top_right_grad := get_position_grad_vector(seed, top_right)
    top_right_delta := position - top_right
    dp_top_right := la.dot(top_right_delta, top_right_grad)

    top_left := corner + {0, 1}
    top_left_grad := get_position_grad_vector(seed, top_left)
    top_left_delta := position - top_left
    dp_top_left := la.dot(top_left_delta, top_left_grad)

    corner_delta := position - corner

    ex := ease(corner_delta.x)
    ey := ease(corner_delta.y)

    sample := math.lerp(
        math.lerp(dp_bottom_left, dp_top_left, ey), 
        math.lerp(dp_bottom_right, dp_top_right, ey), 
        ex
    )
    
    return sample/2+0.5
}

PerlinNoiseWorld :: struct {
    seed: u32,
    origin_offset: la.Vector2f64,
    frequency: f64,
    // for collisions and rendering
    threshold: f64,
    shader: rl.Shader,
}

perlin_search_axis_collision :: proc(
    noise: PerlinNoiseWorld, 
    offset: la.Vector2f64,
    // make negative if you want collision in top/left direction
    axis: la.Vector2f64,
    max: f64,
    min: f64,
) -> f64 {
    // change to some small value maybe
    if max-min < 1 {
        return min
    }

    mid := (max + min)/2
    highsample := sample_perlin_noise(noise.seed, mid*axis+offset) > noise.threshold

    if highsample {
        return perlin_search_axis_collision(noise, offset, axis, mid, min)
    } else {
        return perlin_search_axis_collision(noise, offset, axis, max, mid)
    }

    unreachable()
}

perlin_world_collision_against_bounds :: proc(
    noise: PerlinNoiseWorld, 
    bounds: ut.Bounds(f64)
) -> (collided: bool, normal: la.Vector2f64, depth: f64) {
    top_left_sample := sample_perlin_noise(noise.seed, {bounds.x, bounds.y}) < noise.threshold
    top_right_sample := sample_perlin_noise(noise.seed, {bounds.x+bounds.width, bounds.y}) < noise.threshold
    bottom_left_sample := sample_perlin_noise(noise.seed, {bounds.x, bounds.y+bounds.height}) < noise.threshold
    bottom_right_sample := sample_perlin_noise(noise.seed, {bounds.x+bounds.width, bounds.y+bounds.height}) < noise.threshold

    collided = false

    if top_left_sample || bottom_left_sample {
        if top_left_sample {
            curr_depth := perlin_search_axis_collision(noise, {bounds.x, bounds.y}, {0, -1}, bounds.height, 0)
            if curr_depth < depth {
                depth = curr_depth
                collided = true
                normal = {0, 1}
            }
        } else if bottom_left_sample {
            curr_depth := perlin_search_axis_collision(noise, {bounds.x, bounds.y+bounds.height}, {0, 1}, bounds.height, 0)
            if curr_depth < depth {
                depth = curr_depth
                collided = true
                normal = {0, 1}
            }
        } else {
            fmt.println(noise, bounds, "both ways!!")
            assert(false)
        }
    }

    if bottom_left_sample || bottom_right_sample {
        if bottom_left_sample {
            curr_depth := perlin_search_axis_collision(noise, {bounds.x, bounds.y+bounds.height}, {1, 0}, 0, bounds.width)
            if curr_depth < depth {
                depth = curr_depth
                collided = true
                normal = {0, 1}
            }
        } else if bottom_right_sample {
            curr_depth := perlin_search_axis_collision(noise, {bounds.x, bounds.y+bounds.height}, {-1, 0}, 0, bounds.width)
            if curr_depth < depth {
                depth = curr_depth
                collided = true
                normal = {0, 1}
            }
        } else {
            fmt.println(noise, bounds, "both ways!!")
            assert(false)
        }
    }

    if top_left_sample || top_right_sample {
        if top_left_sample {
            curr_depth := perlin_search_axis_collision(noise, {bounds.x, bounds.y+bounds.height}, {1, 0}, 0, bounds.width)
            if curr_depth < depth {
                depth = curr_depth
                collided = true
                normal = {0, 1}
            }
        } else if top_right_sample {
            curr_depth := perlin_search_axis_collision(noise, {bounds.x+bounds.width, bounds.y+bounds.height}, {-1, 0}, 0, bounds.width)
            if curr_depth < depth {
                depth = curr_depth
                collided = true
                normal = {0, 1}
            }
        } else {
            fmt.println(noise, bounds, "both ways!!")
            assert(false)
        }
    }
    
    if top_right_sample || bottom_right_sample {
        if top_right_sample {
            curr_depth := perlin_search_axis_collision(noise, {bounds.x+bounds.width, bounds.y+bounds.height}, {0, -1}, bounds.height, 0)
            if curr_depth < depth {
                depth = curr_depth
                collided = true
                normal = {0, 1}
            }
        } else if bottom_right_sample {
            curr_depth := perlin_search_axis_collision(noise, {bounds.x+bounds.width, bounds.y}, {0, 1}, bounds.height, 0)
            if curr_depth < depth {
                depth = curr_depth
                collided = true
                normal = {0, 1}
            }
        } else {
            fmt.println(noise, bounds, "both ways!!")
            assert(false)
        }
    }

    return collided, normal, depth
}

render_perlin_noise_cpu :: proc(noise: PerlinNoiseWorld, viewport: WorldViewport2D) {
    inv_mat := la.inverse(get_viewport_matrix(viewport))

    for x in viewport.screen_rect.x..<viewport.screen_rect.x+viewport.screen_rect.width {
        for y in viewport.screen_rect.y..<viewport.screen_rect.y+viewport.screen_rect.height {
            // lags otherwise
            if i32(x) % 40 != 0 || i32(y) % 40 != 0 {
                continue
            }

            sample_pos := ut.apply_matrix_to_point(inv_mat, {x, y})+noise.origin_offset

            if sample_perlin_noise(noise.seed, sample_pos * noise.frequency) < noise.threshold {
                rl.DrawCircle(auto_cast x, auto_cast y, 2.5, rl.RED)
            }
        }
    }
}

Vertex :: struct {
    position: [2]f32,
}

import "core:fmt"

render_perlin_noise :: proc(noise: ^PerlinNoiseWorld, viewport: WorldViewport2D) {
    inv_mat := la.inverse(get_viewport_matrix(viewport))
    screen_rect := viewport.screen_rect

    perlinSeedLoc := rl.GetShaderLocation(noise.shader, "perlinSeed")
    thresholdLoc := rl.GetShaderLocation(noise.shader, "threshold")
    frequencyLoc := rl.GetShaderLocation(noise.shader, "frequency")

    threshold := f32(noise.threshold)
    frequency := f32(noise.frequency)

    rl.BeginShaderMode(noise.shader)

    rl.SetShaderValue(noise.shader, perlinSeedLoc, &noise.seed, auto_cast 8)
    rl.SetShaderValue(noise.shader, thresholdLoc, &threshold, .FLOAT)
    rl.SetShaderValue(noise.shader, frequencyLoc, &frequency, .FLOAT)

    rlgl.Begin(rlgl.QUADS)

    top_left := ut.apply_matrix_to_point(inv_mat, {screen_rect.x, screen_rect.y})
    rlgl.TexCoord2f(f32(top_left.x), f32(top_left.y))
    rlgl.Vertex2f(auto_cast screen_rect.x, auto_cast screen_rect.y)

    bottom_left := ut.apply_matrix_to_point(inv_mat, {screen_rect.x, screen_rect.y+screen_rect.height})
    rlgl.TexCoord2f(f32(bottom_left.x), f32(bottom_left.y))
    rlgl.Vertex2f(auto_cast screen_rect.x, auto_cast (screen_rect.y+screen_rect.height))

    bottom_right := ut.apply_matrix_to_point(inv_mat, {screen_rect.x+screen_rect.width, screen_rect.y+screen_rect.height})
    rlgl.TexCoord2f(f32(bottom_right.x), f32(bottom_right.y))
    rlgl.Vertex2f(auto_cast (screen_rect.x+screen_rect.width), auto_cast (screen_rect.y+screen_rect.height))

    top_right := ut.apply_matrix_to_point(inv_mat, {screen_rect.x+screen_rect.width, screen_rect.y})
    rlgl.TexCoord2f(f32(top_right.x), f32(top_right.y))
    rlgl.Vertex2f(auto_cast (screen_rect.x+screen_rect.width), auto_cast screen_rect.y)

    rlgl.End()

    rl.EndShaderMode()

    render_perlin_noise_cpu(noise^, viewport)

    //seedColor := f32(noise.seed)/255//f32(uint32_hash(noise.seed+10))/4294967295.0;
    //seedColor := f32(uint32_hash(noise.seed))/4294967295.0;
    //fmt.println(seedColor)
}

output_perlin_bg_test :: proc(size: [2]u16) {
    seed: u32 = 101

    render_texture := rl.LoadRenderTexture(auto_cast size.x, auto_cast size.y)
    rl.BeginTextureMode(render_texture)

    for x in 0..<f64(size.x) {
        for y in 0..<f64(size.y) {
            f: f64 = 0.1
            s1 := sample_perlin_noise(seed, {x*0.1*f, y*0.1*f})*0.5*0.5*0.75
            s2 := sample_perlin_noise(seed, {x*0.4*f, y*0.4*f})*0.5*0.5*0.75
            s3 := sample_perlin_noise(seed, {x*0.025*f, y*0.025*f})*0.75*0.50
            s4 := sample_perlin_noise(seed, {x*0.0125*f, y*0.0125*f})*0.25
            s := (s1+s2+s3+s4)//*255
            //rl.DrawPixel(auto_cast x, auto_cast y, rl.Color{u8(s), u8(s), u8(s), 255})

            if s > 0.5 {
                rl.DrawPixel(auto_cast x, auto_cast y, rl.WHITE)
            } else {
                rl.DrawPixel(auto_cast x, auto_cast y, rl.BLACK)
            }
        }
    }

    img := rl.LoadImageFromTexture(render_texture.texture)
    rl.ExportImage(img, "./perlin_bg_test.png")
}
