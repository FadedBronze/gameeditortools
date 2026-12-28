package main

import la "core:math/linalg"
import ut "project:utils"
import "core:math"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"
import "core:mem"
import tracy "project:odin-tracy"

closest_intersection :: proc(rp: la.Vector2f32, rd: la.Vector2f32, world_hitboxes: []ut.Bounds(f32), entities: []Entity, worldspace_bounds: ut.Bounds(f32)) -> la.Vector2f32 {
    closest := la.Vector2f32{-100000000, 100000000}

    for i in 0..<len(world_hitboxes)+len(entities)+1 {
        bound: ut.Bounds(f32)
        if i < len(world_hitboxes) {
            bound = world_hitboxes[i]
        } else if i < len(world_hitboxes)+len(entities) {
            i := i - len(world_hitboxes)
            if .Something in entities[i].flags && .LightBlocker in entities[i].flags {
                bound = ut.apply_matrix_to_bounds(ut.create_matrix_from_transform(entities[i].transform), entities[i].hitbox) 
            } else {
                continue
            }
        } else if i == len(world_hitboxes)+len(entities) {
            bound = worldspace_bounds
        }
        if count, intersections := ut.ray_intersect_bounds(rp, rd, bound); count != 0 {
            for intersection in intersections[0:count] {
                scalar := (intersection-rp) / rd
                if la.distance(rp, intersection) < la.distance(rp, closest) && scalar.x > 0 && scalar.y > 0 {
                    closest = intersection
                }
            }
        }
    }

    return closest
}

closest_intersection_with_line_segment :: proc(
    vertices: [][2]f32,
    indices: []u32,
    start: [2]f32,
    direction: [2]f32,
) -> (distance: f32) {
    tracy.ZoneN("closest_intersection_with_line_segment")

    distance = 1e7

    i := 0
    for i < len(indices) {
        a := vertices[indices[i]]
        b := vertices[indices[i+1]]

        if intersection, curr_distance := ut.line_intersect_line_segment(start, direction, a, b); intersection && curr_distance < distance && curr_distance > 0 {
            distance = curr_distance
        }

        i += 2
    }

    return distance
}

mat3_to_rl_matrix :: proc(mat: matrix[3, 3]f32) -> rl.Matrix {
    return rl.Matrix{
        mat[0, 0], mat[1, 0], 0, mat[0, 2],
        mat[0, 1], mat[1, 1], 0, mat[1, 2],
        0,         0,         1, 0,
        mat[2, 0], mat[2, 1], 0, mat[2, 2],
    }
}

clip_space_mat :: proc(screen_rect: ut.Bounds(f32)) -> matrix[3, 3]f32 {
    return ut.create_matrix_from_values({-1.0, 1.0}, {2/screen_rect.width, -2/screen_rect.height}, 0)
}

create_shadow_map_from_mesh :: proc(
    shadow_shader: rl.Shader,
    viewport: WorldViewport2D, 
    game_viewport: WorldViewport2D,
    world_mesh: WorldMesh,
    light_sources: []LightSource,
    frame_allocator: mem.Allocator,
) {
    vertices: [dynamic]Vertex = make([dynamic]Vertex, frame_allocator)
    indices: [dynamic]u16 = make([dynamic]u16, frame_allocator)

    reserve(&vertices, 2000)
    reserve(&indices, 3*2000)

    mat := get_viewport_matrix_without_offset(viewport)

    chunk_area := get_chunk_loading_area(game_viewport)

    intensity_for_now: f32 = 10.0

    for light_source in light_sources {
        chunk_bounds := find_chunks_within_bounds(world_mesh, viewport.screen_rect_worldspace)

        divisions := 60
        increment := math.PI*2 / f32(divisions)

        prev_point: [2]f32
        
        light_source_vertex_num := u16(len(vertices))
        append(&vertices, Vertex{light_source.position, light_source.position, light_source.intensity})

        for i in -1..<divisions {
            angle := increment*f32(i)+0.01
            dir := [2]f32{math.cos_f32(angle), math.sin_f32(angle)}
            distance: f32 = 1e7
            closest_point: [2]f32 = light_source.position + dir*distance

            if intersection_count, intersections := ut.ray_intersect_bounds(light_source.position, dir, chunk_area); intersection_count > 0 {
                closest_point = intersections[0]
                distance = la.vector_length2((closest_point-light_source.position)/dir)
            }

            {
                for x in chunk_bounds.x..<chunk_bounds.x+chunk_bounds.width {
                    for y in chunk_bounds.y..<chunk_bounds.y+chunk_bounds.height {
                        if intersection_count, _ := ut.ray_intersect_bounds(light_source.position, dir, get_chunk_area(world_mesh, {x, y})); intersection_count > 0 {
                            if chunk, ok := world_mesh.chunk_map[{x, y}]; ok {
                                distance_in_chunk := closest_intersection_with_line_segment(chunk.vertices, chunk.indices, light_source.position, dir)

                                if distance_in_chunk < distance {
                                    distance = distance_in_chunk
                                    closest_point = light_source.position + dir*distance
                                }
                            }
                        }
                    }
                }
            }

            closest_point_screenspace := ut.apply_matrix_to_point(mat, closest_point)

            if angle >= 0 {
                vertex_num := u16(len(vertices))
                append(&vertices, Vertex{prev_point, light_source.position, light_source.intensity})
                append(&vertices, Vertex{closest_point, light_source.position, light_source.intensity})

                append(&indices, light_source_vertex_num)
                append(&indices, vertex_num)
                append(&indices, vertex_num+1)
            }

            prev_point = closest_point
        }
    }

    assert(len(indices) % 3 == 0)

    shadow_render_data := viewport.shadow_map_render_data

    rlgl.DisableBackfaceCulling()

    rl.BeginTextureMode(shadow_render_data.texture)
    defer rl.EndTextureMode()
    rl.ClearBackground(rl.Color{0, 0, 0, 200})
 
    rlgl.DrawRenderBatchActive()

    rl.BeginBlendMode(.CUSTOM_SEPARATE)
    rlgl.SetBlendFactorsSeparate(rlgl.ZERO, rlgl.ZERO, rlgl.ONE, rlgl.ONE, rlgl.FUNC_ADD, rlgl.FUNC_REVERSE_SUBTRACT);
    defer rl.EndBlendMode()

    rlgl.EnableShader(shadow_shader.id)
    defer rlgl.DisableShader()

    rlgl.EnableVertexBufferElement(shadow_render_data.ebo)
    rlgl.UpdateVertexBufferElements(shadow_render_data.ebo, raw_data(indices), i32(len(indices)) * size_of(u16), 0)
    rlgl.DisableVertexBufferElement()

    rlgl.EnableVertexBuffer(shadow_render_data.vbo)
    rlgl.UpdateVertexBuffer(shadow_render_data.vbo, raw_data(vertices), i32(len(vertices)) * size_of(Vertex), 0)
    rlgl.DisableVertexBuffer()

    rlgl.SetUniformMatrix(viewport.shadow_map_render_data.transformUniformLoc, mat3_to_rl_matrix(clip_space_mat(viewport.screen_rect)*mat))

    // draw
    rlgl.EnableVertexArray(shadow_render_data.vao)
    defer rlgl.DisableVertexArray()
 
    rlgl.DrawVertexArrayElements(0, i32(len(indices)), nil)
}

Vertex :: struct {
    position: [2]f32,
    lightSource: [2]f32,
    lightIntensity: f32,
}

ShadowMapRenderData :: struct {
    texture: rl.RenderTexture2D,
    vao: u32,
    vbo: u32,
    ebo: u32,
    transformUniformLoc: i32,
}

create_shadow_map_render_data :: proc(shader: rl.Shader, screen_rect: ut.Bounds(f32)) -> ShadowMapRenderData {
    vao := rlgl.LoadVertexArray()

    assert(rlgl.EnableVertexArray(vao), "failed to enable vertex array")

    texture := rl.LoadRenderTexture(auto_cast screen_rect.width, auto_cast screen_rect.height)

    vbo := rlgl.LoadVertexBuffer(nil, 2000 * size_of(Vertex), true)
    ebo := rlgl.LoadVertexBufferElement(nil, 3 * 2000 * size_of(u16), true)

    rlgl.EnableVertexBuffer(vbo)

    vertexPositionLoc := rl.GetShaderLocationAttrib(shader, "position")
    lightSourceLoc :=    rl.GetShaderLocationAttrib(shader, "lightSource")
    lightIntensityLoc := rl.GetShaderLocationAttrib(shader, "lightIntensity")

    assert(vertexPositionLoc != -1, "vertex position loc is -1")
    assert(lightSourceLoc    != -1, "light source loc is -1")
    assert(lightIntensityLoc != -1, "light intensity loc is -1")

    rlgl.EnableVertexAttribute(u32(vertexPositionLoc))
    rlgl.EnableVertexAttribute(u32(lightSourceLoc   ))
    rlgl.EnableVertexAttribute(u32(lightIntensityLoc))

    stride := i32(size_of(Vertex))
    rlgl.SetVertexAttribute(u32(vertexPositionLoc), 2, rlgl.FLOAT, false, stride, i32(offset_of(Vertex, position      )))
    rlgl.SetVertexAttribute(u32(lightSourceLoc   ), 2, rlgl.FLOAT, false, stride, i32(offset_of(Vertex, lightSource   )))
    rlgl.SetVertexAttribute(u32(lightIntensityLoc), 1, rlgl.FLOAT, false, stride, i32(offset_of(Vertex, lightIntensity)))

    rlgl.EnableVertexBufferElement(ebo)

    rlgl.DisableVertexArray()
    rlgl.DisableVertexBuffer()
    rlgl.DisableVertexBufferElement()

    transformUniformLoc := rl.GetShaderLocation(shader, "transform")
    assert(transformUniformLoc != -1, "transform uniform loc is -1")

    return ShadowMapRenderData {
        transformUniformLoc = i32(transformUniformLoc),
        vao = vao,
        ebo = ebo,
        vbo = vbo,
        texture = texture
    }
}

LightSource :: struct {
    position: [2]f32,
    intensity: f32,
}

update_shadow_map :: proc(appdata: ^AppData, viewport: ^WorldViewport2D, frame_allocator: mem.Allocator) {
    mouse_pos := rl.GetMousePosition()

    viewport_mat := get_viewport_matrix(viewport^)
    inverse_viewport_mat := la.inverse(viewport_mat)

    player := -1
    for entity, i in appdata.entities {
        if .Something in entity.flags && .PlayerControl in entity.flags {
            player = i
        }
    }

    light_sources_buf: [dynamic]LightSource = make([dynamic]LightSource, frame_allocator)

    for entities in appdata.entities[0:appdata.entities_count] {
        if .LightSource in entities.flags && .Something in entities.flags {
            append(&light_sources_buf, LightSource{entities.transform.offset, 10.0})
        }
    }

    if player != -1 {
        recreate_condition := abs(f32(viewport.shadow_map_render_data.texture.texture.height) - viewport.screen_rect.height) > 2 || \
            abs(f32(viewport.shadow_map_render_data.texture.texture.width) - viewport.screen_rect.width) > 2

        if recreate_condition {
            rl.UnloadRenderTexture(viewport.shadow_map_render_data.texture)
            viewport.shadow_map_render_data.texture = rl.LoadRenderTexture(auto_cast viewport.screen_rect.width, auto_cast viewport.screen_rect.height)
        }

        append_elems(&light_sources_buf, ..appdata.frame_lights)

        create_shadow_map_from_mesh(
            appdata.shadow_shader,
            viewport^, 
            appdata.viewports[appdata.game_viewport], 
            appdata.world_mesh, 
            light_sources_buf[:],
            frame_allocator,
        )
    }
}

render_shadow_map :: proc(appdata: ^AppData, viewport: WorldViewport2D) {
    rl.DrawTextureEx(viewport.shadow_map_render_data.texture.texture, {auto_cast viewport.screen_rect.x, auto_cast viewport.screen_rect.y}, 0, 1.0, rl.WHITE)
}
