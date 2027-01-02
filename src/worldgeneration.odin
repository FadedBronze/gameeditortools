package main

import la "core:math/linalg"
import "core:math"
import rl "vendor:raylib"
import ut "project:utils"
import "vendor:raylib/rlgl"
import "core:mem"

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
get_position_grad_vector :: proc(seed: u32, position: la.Vector2f32) -> la.Vector2f32 {
    hashed: u32 = uint32_hash(
        u32(i32(position.x))*2000+
        u32(i32(position.y))*1243+
        seed
    )
    random := f32(hashed) / 4294967295.0;
    angle := f32(random * 2.0 * math.PI);
    return la.Vector2f32{math.cos(angle), math.sin(angle)};
}

ease :: proc(t: f32) -> f32 {
    return ((6*t - 15)*t + 10)*t*t*t;
}

sample_perlin_noise :: proc(seed: u32, position: la.Vector2f32) -> f32 {
    // each cell is 1 unit
    corner := la.Vector2f32{math.floor(position.x), math.floor(position.y)}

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
    origin_offset: la.Vector2f32,
    shader: rl.Shader,
    threshold: f32,
}

sample_noise :: proc(noise: ^PerlinNoiseWorld, position: la.Vector2f32) -> f32 {
    //0.0034
    result: f32 = sample_perlin_noise(noise.seed, (position+noise.origin_offset)*0.07)
    add := sample_perlin_noise(noise.seed, (position+noise.origin_offset)*0.024)
    add2 := sample_perlin_noise(noise.seed, (position+noise.origin_offset)*0.0034)

    result = min(1, result + 0.10*add)
    result = min(1, result + add2*add2*add2*add2*add2)

    return result
}

sample_noise_under_threshold :: proc(noise: ^PerlinNoiseWorld, position: [2]f32) -> bool {
    return sample_noise(noise, position) < noise.threshold
}

perlin_world_collision_against_bounds :: proc(
    noise: PerlinNoiseWorld, 
    bounds: ut.Bounds(f32)
) -> (collided: bool, normal: la.Vector2f32, depth: f32) {
    y_offset: f32 = 0
    x_offset: f32 = 0

    noise := noise

    bottom_left_sample := sample_noise_under_threshold(&noise, {bounds.x, bounds.y+bounds.height})
    bottom_right_sample := sample_noise_under_threshold(&noise, {bounds.x+bounds.width, bounds.y+bounds.height})

    collided = false
    increment: f32 = 0.01
    depth = 1000000

    for bottom_left_sample || bottom_right_sample {
        bottom_left_sample = sample_noise_under_threshold(&noise, {bounds.x, bounds.y+bounds.height-y_offset})
        bottom_right_sample = sample_noise_under_threshold(&noise, {bounds.x+bounds.width, bounds.y+bounds.height-y_offset})
        y_offset += increment
    }

    if y_offset > 0 && y_offset < depth {
        depth = y_offset
        normal = {0, 1}
        collided = true
    }

    y_offset = 0

    top_left_sample := sample_noise_under_threshold(&noise, {bounds.x, bounds.y})
    top_right_sample := sample_noise_under_threshold(&noise, {bounds.x+bounds.width, bounds.y})

    for top_left_sample || top_right_sample {
        top_left_sample = sample_noise_under_threshold(&noise, {bounds.x, bounds.y+y_offset})
        top_right_sample = sample_noise_under_threshold(&noise, {bounds.x+bounds.width, bounds.y+y_offset})
        y_offset += increment
    }

    if y_offset > 0 && y_offset < depth {
        depth = y_offset
        normal = {0, -1}
        collided = true
    }

    y_offset = 0
    
    top_left_sample = sample_noise_under_threshold(&noise, {bounds.x, bounds.y})
    bottom_left_sample = sample_noise_under_threshold(&noise, {bounds.x, bounds.y+bounds.height})
    
    for top_left_sample || bottom_left_sample {
        top_left_sample = sample_noise_under_threshold(&noise, {bounds.x+x_offset, bounds.y})
        bottom_left_sample = sample_noise_under_threshold(&noise, {bounds.x+x_offset, bounds.y+bounds.height})
        x_offset += increment
    }

    if x_offset > 0 && x_offset < depth {
        depth = x_offset
        normal = {-1, 0}
        collided = true
    }

    x_offset = 0
    
    bottom_right_sample = sample_noise_under_threshold(&noise, {bounds.x+bounds.width, bounds.y+bounds.height})
    top_right_sample = sample_noise_under_threshold(&noise, {bounds.x+bounds.width, bounds.y})
    
    for top_right_sample || bottom_right_sample {
        top_right_sample = sample_noise_under_threshold(&noise, {bounds.x+bounds.width-x_offset, bounds.y})
        bottom_right_sample = sample_noise_under_threshold(&noise, {bounds.x+bounds.width-x_offset, bounds.y+bounds.height})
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

render_perlin_noise :: proc(seed: u32, frequency: f32, threshold: f32, shader: rl.Shader, viewport: WorldViewport2D) {
    inv_mat := la.inverse(get_viewport_matrix(viewport))
    screen_rect := viewport.screen_rect

    perlinSeedLoc := rl.GetShaderLocation(shader, "perlinSeed")
    thresholdLoc := rl.GetShaderLocation(shader, "threshold")
    frequencyLoc := rl.GetShaderLocation(shader, "frequency")

    threshold := threshold
    frequency := frequency
    seed := seed

    rl.BeginShaderMode(shader)

    rl.SetShaderValue(shader, perlinSeedLoc, &seed, auto_cast 8)
    rl.SetShaderValue(shader, thresholdLoc, &threshold, .FLOAT)
    rl.SetShaderValue(shader, frequencyLoc, &frequency, .FLOAT)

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

    for x in 0..<f32(size.x) {
        for y in 0..<f32(size.y) {
            f: f32 = 0.1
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
    position: [2]i32,
    vertices: [][2]f32,
    indices: []u32,
}

WorldMesh :: struct {
    chunks: [dynamic]Chunk,
    chunk_size: [2]f32,
    chunk_map: map[[2]i32]^Chunk,
    noise: PerlinNoiseWorld,
}

render_chunk_boundraries :: proc(world_mesh: WorldMesh, viewport: WorldViewport2D, game_viewport: WorldViewport2D, within_view_color: ut.Color, loaded_color: ut.Color) {
    chunks_in_view_bounds := find_chunks_within_bounds(world_mesh, game_viewport.screen_rect_worldspace)

    viewport_mat := get_viewport_matrix(viewport)

    for chunk in world_mesh.chunks {
        within_view := ut.position_within_bounds(chunk.position, chunks_in_view_bounds)

        chunk_area := get_chunk_area(world_mesh, chunk.position)
        chunk_area_viewport := ut.apply_matrix_to_bounds(viewport_mat, chunk_area)

        if within_view {
            rl.DrawRectangleLinesEx(transmute(rl.Rectangle)chunk_area_viewport, 3.0, auto_cast within_view_color)
        } else {
            rl.DrawRectangleLinesEx(transmute(rl.Rectangle)chunk_area_viewport, 3.0, auto_cast loaded_color)
        }
    }
}

// top left corner
chunk_position_to_worldspace :: proc(world_mesh: ^WorldMesh, position: [2]i32) -> [2]f32 {
    return { f32(position.x) * world_mesh.chunk_size.x, f32(position.y) * world_mesh.chunk_size.y }
} 

render_world_mesh :: proc(world_mesh: WorldMesh, viewport: WorldViewport2D, color: ut.Color) {
    chunk_bounds := find_chunks_within_bounds(world_mesh, viewport.screen_rect_worldspace)
    viewport_mat := get_viewport_matrix(viewport)

    for x in chunk_bounds.x..<chunk_bounds.x+chunk_bounds.width {
        for y in chunk_bounds.y..<chunk_bounds.y+chunk_bounds.height {
            if chunk, exists := world_mesh.chunk_map[{x, y}]; exists {
                assert(len(chunk.indices) % 2 == 0)
                
                i := 0
                for i < len(chunk.indices) {
                    a_index := chunk.indices[i]
                    b_index := chunk.indices[i+1]

                    a := chunk.vertices[a_index]
                    b := chunk.vertices[b_index]

                    //render_worldspace_point(viewport, a, 2, color)
                    //fmt.println("whoop", a)

                    if (b-a).x > 0 {
                        render_worldspace_line(viewport, b, a, 2, color)
                        render_worldspace_line(viewport, a, b, 2, color)
                    } else {
                        render_worldspace_line(viewport, b, a, 2, ut.BLUE)
                        render_worldspace_line(viewport, a, b, 2, ut.BLUE)
                    }

                    //a_viewspace := ut.apply_matrix_to_point(viewport_mat, a+worldspace_offset)
                    //b_viewspace := ut.apply_matrix_to_point(viewport_mat, b+worldspace_offset)

                    //rl.DrawCircleV(a, 100, auto_cast color)

                    i += 2
                }
            } else {
                //fmt.eprintln("chunk in viewport not loaded")
            }
        }
    }
}

create_world_mesh :: proc(chunk_size: [2]f32, noise: PerlinNoiseWorld, allocator := context.allocator) -> WorldMesh {
    return WorldMesh {
        chunks = make([dynamic]Chunk, allocator),
        chunk_size = chunk_size,
        chunk_map = make(map[[2]i32]^Chunk, allocator),
        noise = noise,
    }
}

find_chunks_within_bounds :: proc(world: WorldMesh, bounds: ut.Bounds(f32)) -> ut.Bounds(i32) {
    chunks_x := math.floor(bounds.x / world.chunk_size.x)-1
    chunks_width := math.floor(bounds.width / world.chunk_size.x)+3
    chunks_y := math.floor(bounds.y / world.chunk_size.y)-1
    chunks_height := math.floor(bounds.height / world.chunk_size.y)+3

    return ut.Bounds(i32) {
        x = i32(chunks_x),
        y = i32(chunks_y),
        width = i32(chunks_width),
        height = i32(chunks_height)
    }
}

get_chunk_area :: proc(world: WorldMesh, position: [2]i32) -> ut.Bounds(f32) {
    chunk_area: ut.Bounds(f32) = {
        x = f32(position.x) * world.chunk_size.x,
        y = f32(position.y) * world.chunk_size.y,
        width = world.chunk_size.x,
        height = world.chunk_size.y,
    }
    return chunk_area
}

get_chunk_loading_area :: proc(viewport: WorldViewport2D) -> ut.Bounds(f32) {
    preload_chunks_within_distance := viewport.load_chunks_within_distance

    chunk_loading_area := ut.Bounds(f32){
        x = viewport.screen_rect_worldspace.x - preload_chunks_within_distance,
        y = viewport.screen_rect_worldspace.y - preload_chunks_within_distance,
        width = viewport.screen_rect_worldspace.width + 2*preload_chunks_within_distance,
        height = viewport.screen_rect_worldspace.height + 2*preload_chunks_within_distance,
    }

    return chunk_loading_area
}

// if part of a chunk is within `preload_chunks_within_distance` of a viewport edge it will also get loaded
load_chunks_around_viewport :: proc(
    world: ^WorldMesh, 
    viewport: WorldViewport2D, 
    init_allocator := context.allocator
) {
    chunks := find_chunks_within_bounds(world^, get_chunk_loading_area(viewport))

    assert(world.chunk_size.x != 0)
    assert(world.chunk_size.y != 0)

    for x in chunks.x..<chunks.x+chunks.width {
        for y in chunks.y..<chunks.y+chunks.height {
            chunk_area := get_chunk_area(world^, {x, y})

            if _, exists := world.chunk_map[{x, y}]; exists {
                continue
            } else {

                mesh := ut.marching_squares(
                    index_type = u32, 
                    implicit_fn = sample_noise, 
                    marching_area = chunk_area, 
                    target_square_size = 1,
                    threshold = world.noise.threshold,
                    lower_than_threshold_inside = true,
                    userdata = &world.noise,
                    allocator = init_allocator,
                )

                append(&world.chunks, Chunk {
                    vertices = mesh.vertices,
                    indices = mesh.indices,
                    position = {x,y},
                })
                new_chunk_index := len(world.chunks)-1
                world.chunk_map[{x, y}] = &world.chunks[new_chunk_index]
            }
        }
    }
}

random_from_position_seed_and_random_id :: proc(position: [2]i32, seed: u32, random_id: u32) -> f32 {
    return f32(uint32_hash(seed+random_id+u32(position.x*123+position.y*-23))) / 4294967295.0
}

get_lights_on_screen :: proc(world: WorldMesh, game_viewport: WorldViewport2D, frame_allocator: mem.Allocator) -> []LightSource {
    chunks := find_chunks_within_bounds(world, get_chunk_loading_area(game_viewport))

    assert(world.chunk_size.x != 0)
    assert(world.chunk_size.y != 0)

    lights := make([dynamic]LightSource, frame_allocator)

    for x in chunks.x..<chunks.x+chunks.width {
        for y in chunks.y..<chunks.y+chunks.height {
            chunk_area := get_chunk_area(world, {x, y})

            if chunk, exists := world.chunk_map[{x, y}]; exists {
                random := random_from_position_seed_and_random_id(chunk.position, world.noise.seed, 121)

                if int(random*8) == 0 {
                    rx := random_from_position_seed_and_random_id(chunk.position, world.noise.seed, 2389)
                    ry := random_from_position_seed_and_random_id(chunk.position, world.noise.seed, 382)
                    ri := random_from_position_seed_and_random_id(chunk.position, world.noise.seed, 3832)

                    pos: [2]f32 = {world.chunk_size.x*(rx+f32(x)), world.chunk_size.y*(ry+f32(y))}

                    noise := world.noise
                    if sample_noise(&noise, pos) > world.noise.threshold {
                        append_elem(&lights, LightSource{pos, ri*ri*ri*13})
                    }
                }
            }
        }
    }

    return lights[:]
}
