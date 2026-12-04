package main

import la "core:math/linalg"
import "core:mem"
import "core:math/rand"
import ut "project:utils"
import "core:math"
import "core:hash/xxhash"
import "core:slice"
import rl "vendor:raylib"

// position should be floored to a corner point
get_position_grad_vector :: proc(seed: u32, position: la.Vector2f64) -> la.Vector2f64 {
    seed := seed

    position_i32 := [2]i32{
        i32(position.x),
        i32(position.y),
    }

    position_bytes := slice.from_ptr(transmute(^u8)&position_i32, 8)
    seed_bytes := slice.from_ptr(transmute(^u8)&seed, 4)

    hash_bytes: [12]u8
    copy(hash_bytes[0:8], position_bytes)
    copy(hash_bytes[8:12], seed_bytes)

    // there likely is a better way to do this
    bottom_left_seed := xxhash.XXH3_64(hash_bytes[:])
    rand.reset(bottom_left_seed)

    angle := rand.float64_uniform(0.0, math.PI*2)

    return {math.cos(angle), math.sin(angle)}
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

    sample := math.lerp(
        math.lerp(dp_top_left, dp_bottom_left, corner_delta.x), 
        math.lerp(dp_top_right, dp_bottom_right, corner_delta.x), 
        corner_delta.y
    )
    
    return sample
}

import "core:fmt"

output_perlin_bg_test :: proc(size: [2]u16) {
    seed: u32 = 101

    render_texture := rl.LoadRenderTexture(auto_cast size.x, auto_cast size.y)
    rl.BeginTextureMode(render_texture)

    for x in 0..<f64(size.x) {
        for y in 0..<f64(size.y) {
            s := sample_perlin_noise(seed, {x*0.01, y*0.01})*255
            fmt.println(s)
            rl.DrawPixel(auto_cast x, auto_cast y, rl.Color{u8(s), u8(s), u8(s), 255})
        }
    }

    img := rl.LoadImageFromTexture(render_texture.texture)
    rl.ExportImage(img, "./perlin_bg_test.png")
}
