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


