package main

import la "core:math/linalg"
import ut "project:utils"
import "core:sort"
import "core:math"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"
import "core:mem"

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
) -> (closest_point: [2]f32, distance: f32) {
    distance = 1e7

    i := 0
    for i < len(indices) {
        a := vertices[indices[i]]
        b := vertices[indices[i+1]]

        if intersection, point := ut.ray_intersect_line_segment(start, direction, a, b); intersection {
            current_distance := la.distance(point, start)

            scalar := (point-start) / direction
            if la.distance(start, point) < la.distance(start, closest_point) && scalar.x > 0 && scalar.y > 0 {
                closest_point = point
                distance = current_distance
            }
        }

        i += 2
    }
    
    return closest_point, distance
}

scan_and_paint_recurse :: proc(
    angle_start: f32, 
    angle_end: f32, 
    increment: f32, 
    concerning_delta: f32, 
    light_source: [2]f32, 
    world_mesh: WorldMesh,
    chunk_bounds: ut.Bounds(i32),
    mat: la.Matrix3x3f32,
    depth: int,
) {
    if depth <= 0 {
        return
    }

    angle: f32 = angle_start
    prev_point_screenspace: [2]f32 = {0, 0}
    prev_distance: f32 = 1e7
    light_source_screenspace := ut.apply_matrix_to_point(mat, light_source)

    for angle < angle_end {
        dir := [2]f32{math.cos_f32(angle), math.sin_f32(angle)}
        closest_point: [2]f32 = {0, 0}
        distance: f32 = 1e7

        for x in chunk_bounds.x..<chunk_bounds.x+chunk_bounds.width {
            for y in chunk_bounds.y..<chunk_bounds.y+chunk_bounds.height {
                if chunk, ok := world_mesh.chunk_map[{x, y}]; ok {
                    closest_point_in_chunk, distance_in_chunk := closest_intersection_with_line_segment(chunk.vertices, chunk.indices, light_source, dir)
                    if distance_in_chunk < distance {
                        distance = distance_in_chunk
                        closest_point = closest_point_in_chunk
                    }
                }
            }
        }

        if distance >= 1e7 {
            angle += increment
            continue
        }

        if abs(prev_distance-distance) > concerning_delta {
            scan_and_paint_recurse(angle-increment, angle, increment/3, concerning_delta, light_source, world_mesh, chunk_bounds, mat, depth-1)

            closest_point_screenspace := ut.apply_matrix_to_point(mat, closest_point)

            if depth-1 <= 0 && prev_point_screenspace != {0, 0} {
                rl.DrawTriangle(
                    auto_cast light_source_screenspace, 
                    auto_cast prev_point_screenspace, 
                    auto_cast closest_point_screenspace, 
                    rl.BLANK
                )
            }

            angle += increment
            prev_point_screenspace = closest_point_screenspace
            prev_distance = distance
        } else {
            closest_point_screenspace := ut.apply_matrix_to_point(mat, closest_point)

            if prev_point_screenspace != {0, 0} {
                // do drawing here
                rl.DrawTriangle(
                    auto_cast light_source_screenspace, 
                    auto_cast prev_point_screenspace, 
                    auto_cast closest_point_screenspace, 
                    rl.BLANK
                )

                //rl.DrawCircleV(closest_point_screenspace, 20, rl.RED)
            }

            angle += increment
            prev_point_screenspace = closest_point_screenspace
            prev_distance = distance
        }
    }
}

import "core:fmt"

create_shadow_map_from_mesh :: proc(
    viewport: WorldViewport2D, 
    game_viewport: WorldViewport2D,
    world_mesh: WorldMesh,
    light_sources: [][2]f32,
    frame_allocator: mem.Allocator
) {
    mat := get_viewport_matrix_without_offset(viewport)

    rl.BeginTextureMode(viewport.shadow_map_texture)
    rl.ClearBackground(rl.Color{0, 0, 0, 125})
    rl.BeginBlendMode(.CUSTOM)
    rlgl.SetBlendFactors(rlgl.ONE, rlgl.ZERO, rlgl.FUNC_ADD);

    // maybe theres a way to calculate a good value for this
    concerning_delta: f32 = 1

    for light_source in light_sources {
        base_iterations: f32 = 10
        
        chunk_bounds := find_chunks_within_bounds(world_mesh, game_viewport.screen_rect_worldspace)

        scan_and_paint_recurse(0, math.PI*2, 2*math.PI/base_iterations, concerning_delta, light_source, world_mesh, chunk_bounds, mat, 3)
    }

    rl.EndBlendMode()
    rl.EndTextureMode()
}

create_shadow_map :: proc(entities: []Entity, world_hitboxes: []ut.Bounds(f32), light_bounds: ut.Bounds(f32), viewport: WorldViewport2D, frame_allocator: mem.Allocator) {
    mat := get_viewport_matrix_without_offset(viewport)
    inv_mat := la.inverse(mat)

    angles := make([dynamic]f32, allocator = frame_allocator)
    
    granularity: f32 = 2*math.PI/2048

    for entity, i in entities {
        if .Something in entity.flags && .LightSource in entity.flags {
            light_source := entity.transform.offset
            
            for entity_blocker, j in entities {
                if i == j || .Something not_in entity_blocker.flags || .LightBlocker not_in entity_blocker.flags {
                    continue
                }

                hitbox := ut.apply_matrix_to_bounds(ut.create_matrix_from_transform(entity_blocker.transform), entity_blocker.hitbox)

                for corner in ut.get_aabb_corners(hitbox) {
                    c := corner - light_source
                    append(&angles, math.atan2(c.y, c.x)+granularity/2)
                    append(&angles, math.atan2(c.y, c.x)-granularity/2)
                }
            }
            for bound in world_hitboxes {
                for corner in ut.get_aabb_corners(bound) {
                    c := corner - light_source
                    append(&angles, math.atan2(c.y, c.x)+granularity/2)
                    append(&angles, math.atan2(c.y, c.x)-granularity/2)
                }
            }
            for corner in ut.get_aabb_corners(light_bounds) {
                c := corner - light_source
                append(&angles, math.atan2(c.y, c.x)+granularity/2)
                append(&angles, math.atan2(c.y, c.x)-granularity/2)
            }
        }
    }

    sort.quick_sort(angles[:])

    // create a shadow map

    rl.BeginTextureMode(viewport.shadow_map_texture)
    rl.ClearBackground(rl.Color{0, 0, 0, 125})
    rl.BeginBlendMode(.CUSTOM)
    rlgl.SetBlendFactors(rlgl.ONE, rlgl.ZERO, rlgl.FUNC_ADD);

    for entity in entities {
        if .Something in entity.flags && .LightSource in entity.flags {
            light_source := entity.transform.offset

            prev := la.Vector2f32{0, 0}
            first := true
            first_closest := la.Vector2f32{0, 0}

            for angle in angles {
                if !first {
                    rd := la.Vector2f32{math.cos(angle), math.sin(angle)}

                    closest := closest_intersection(light_source, rd, world_hitboxes, entities, light_bounds)

                    cu := ut.apply_matrix_to_point(mat, closest)
                    ls := ut.apply_matrix_to_point(mat, light_source)
                    pr := ut.apply_matrix_to_point(mat, prev)
                    rl.DrawTriangle(auto_cast ls, auto_cast pr, auto_cast cu, rl.BLANK)

                    prev = closest
                } else {
                    angle := angles[len(angles)-1]
                    rd := la.Vector2f32{math.cos(angle), math.sin(angle)}
                    prev = closest_intersection(light_source, rd, world_hitboxes, entities, light_bounds)
                    first = false
                }
            }
        }
    }

    rl.EndBlendMode()
    rl.EndTextureMode()
}


