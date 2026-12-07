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

sample_noise :: proc(noise: PerlinNoiseWorld, position: la.Vector2f64) -> bool {
    return sample_perlin_noise(noise.seed, (position+noise.origin_offset)*noise.frequency) < noise.threshold
}

perlin_world_collision_against_bounds :: proc(
    noise: PerlinNoiseWorld, 
    bounds: ut.Bounds(f64)
) -> (collided: bool, normal: la.Vector2f64, depth: f64) {
    y_offset: f64 = 0
    x_offset: f64 = 0

    bottom_left_sample := sample_noise(noise, {bounds.x, bounds.y+bounds.height})
    bottom_right_sample := sample_noise(noise, {bounds.x+bounds.width, bounds.y+bounds.height})

    collided = false
    increment: f64 = 0.01
    depth = 1000000

    for bottom_left_sample || bottom_right_sample {
        bottom_left_sample = sample_noise(noise, {bounds.x, bounds.y+bounds.height-y_offset})
        bottom_right_sample = sample_noise(noise, {bounds.x+bounds.width, bounds.y+bounds.height-y_offset})
        y_offset += increment
    }

    if y_offset > 0 && y_offset < depth {
        depth = y_offset
        normal = {0, 1}
        collided = true
    }

    y_offset = 0

    top_left_sample := sample_noise(noise, {bounds.x, bounds.y})
    top_right_sample := sample_noise(noise, {bounds.x+bounds.width, bounds.y})

    for top_left_sample || top_right_sample {
        top_left_sample = sample_noise(noise, {bounds.x, bounds.y+y_offset})
        top_right_sample = sample_noise(noise, {bounds.x+bounds.width, bounds.y+y_offset})
        y_offset += increment
    }

    if y_offset > 0 && y_offset < depth {
        depth = y_offset
        normal = {0, -1}
        collided = true
    }

    y_offset = 0
    
    top_left_sample = sample_noise(noise, {bounds.x, bounds.y})
    bottom_left_sample = sample_noise(noise, {bounds.x, bounds.y+bounds.height})
    
    for top_left_sample || bottom_left_sample {
        top_left_sample = sample_noise(noise, {bounds.x+x_offset, bounds.y})
        bottom_left_sample = sample_noise(noise, {bounds.x+x_offset, bounds.y+bounds.height})
        x_offset += increment
    }

    if x_offset > 0 && x_offset < depth {
        depth = x_offset
        normal = {-1, 0}
        collided = true
    }

    x_offset = 0
    
    bottom_right_sample = sample_noise(noise, {bounds.x+bounds.width, bounds.y+bounds.height})
    top_right_sample = sample_noise(noise, {bounds.x+bounds.width, bounds.y})
    
    for top_right_sample || bottom_right_sample {
        top_right_sample = sample_noise(noise, {bounds.x+bounds.width-x_offset, bounds.y})
        bottom_right_sample = sample_noise(noise, {bounds.x+bounds.width-x_offset, bounds.y+bounds.height})
        x_offset += increment
    }

    if x_offset > 0 && x_offset < depth {
        depth = x_offset
        normal = {1, 0}
        collided = true
    }

    x_offset = 0
    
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

    //render_perlin_noise_cpu(noise^, viewport)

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

Chunk :: struct {
    vertices: [][2]f32,
    indices: []u32,
}

WorldMesh :: struct {
    chunks: [dynamic]Chunk,
    chunk_size: [2]f32,
    chunk_map: map[[2]i32]^Chunk,
    noise: PerlinNoiseWorld,
}

find_chunks_within_bounds :: proc(world: ^WorldMesh, bounds: ut.Bounds(f32)) -> ut.Bounds(i32) {
    unimplemented()
}

// if part of a chunk is within `preload_chunks_within_distance` of a viewport edge it will also get loaded
load_chunks_around_viewport :: proc(world: ^WorldMesh, viewport: WorldViewport2D, preload_chunks_within_distance: f32, init_allocator := context.allocator) {
    mat := get_viewport_matrix(viewport)
    inv_mat := la.inverse(mat)
    preload_chunks_within_distance := f64(preload_chunks_within_distance)

    chunk_loading_area := ut.apply_matrix_to_bounds(inv_mat, {
        x = viewport.screen_rect.x - preload_chunks_within_distance,
        y = viewport.screen_rect.y - preload_chunks_within_distance,
        width = viewport.screen_rect.width + 2*preload_chunks_within_distance,
        height = viewport.screen_rect.height + 2*preload_chunks_within_distance,
    })

    chunks := find_chunks_within_bounds(world, ut.bounds_to_bounds(f32, chunk_loading_area))

    assert(world.chunk_size.x != 0)
    assert(world.chunk_size.y != 0)

    for x in chunks.x..<chunks.x+chunks.width {
        for y in chunks.y..<chunks.y+chunks.height {
            chunk_area: ut.Bounds(f32) = {
                x = f32(x) * world.chunk_size.x,
                y = f32(y) * world.chunk_size.y,
                width = world.chunk_size.x,
                height = world.chunk_size.y,
            }

            if _, exists := world.chunk_map[{x, y}]; exists {
                continue
            } else {
                mesh := ut.marching_squares(
                    index_type = u32, 
                    implicit_fn = proc(userdata: ^PerlinNoiseWorld, position: [2]f32) -> f32 {
                        noise := userdata
                        return f32(sample_perlin_noise(noise.seed, ({f64(position.x), f64(position.y)}+noise.origin_offset)*noise.frequency))
                    }, 
                    marching_area = chunk_area, 
                    target_square_size = 0.1,
                    threshold = f32(world.noise.threshold),
                    lower_than_threshold_inside = true,
                    userdata = &world.noise,
                    allocator = init_allocator,
                )
                append(&world.chunks, Chunk {
                    vertices = mesh.vertices,
                    indices = mesh.indices,
                })
                new_chunk_index := len(world.chunks)-1
                world.chunk_map[{x, y}] = &world.chunks[new_chunk_index]
            }
        }
    }
}

