package utils

import "base:intrinsics"
import "core:math"
import "core:fmt"

Mesh :: struct(V: typeid, I: typeid) { vertices: [][2]V, indices: []I }

// outputs in CCW winding order
marching_squares :: proc(
    $index_type: typeid,
    implicit_fn: proc(^$UserDatatype, [2]$T) -> T, 
    marching_area: Bounds(T), 
    target_square_size: T, 
    threshold: T,
    lower_than_threshold_inside: bool,
    userdata: ^UserDatatype,
    allocator := context.allocator,
    temp_allocator := context.temp_allocator,
) -> Mesh(T, index_type) where intrinsics.type_is_float(T) && intrinsics.type_is_integer(index_type) {
    mesh: IMesh(T, index_type) = {
        vertices = make([dynamic][2]T, allocator),
        indices = make([dynamic]index_type, allocator),
        vertex_cache = make(map[[2]T]index_type, temp_allocator),
    }

    // internal mesh
    IMesh :: struct(U: typeid, I: typeid) {
        vertices: [dynamic][2]U,
        indices: [dynamic]I,
        vertex_cache: map[[2]U]I,
    }

    add_segment :: proc(mesh: ^IMesh($U, $I), a: [2]U, b: [2]U) {
        a_index, a_exists := mesh.vertex_cache[a]
        b_index, b_exists := mesh.vertex_cache[b]

        if a_exists && b_exists {
            append_elem(&mesh.indices, a_index)
            append_elem(&mesh.indices, b_index)
        } else if b_exists {
            append_elem(&mesh.vertices, a)
            a_index := I(len(mesh.vertices)-1)
            mesh.vertex_cache[a] = a_index

            append_elem(&mesh.indices, a_index)
            append_elem(&mesh.indices, b_index)
        } else if a_exists {
            append_elem(&mesh.vertices, b)
            b_index := I(len(mesh.vertices)-1)
            mesh.vertex_cache[b] = b_index

            append_elem(&mesh.indices, a_index)
            append_elem(&mesh.indices, b_index)
        } else {
            append_elem(&mesh.vertices, a)
            a_index := I(len(mesh.vertices)-1)
            mesh.vertex_cache[a] = a_index

            append_elem(&mesh.vertices, b)
            b_index := I(len(mesh.vertices)-1)
            mesh.vertex_cache[b] = b_index

            append_elem(&mesh.indices, a_index)
            append_elem(&mesh.indices, b_index)
        }
    }
    
    x_squares: f32 = math.floor(marching_area.width / target_square_size)
    y_squares: f32 = math.floor(marching_area.height / target_square_size)

    square_width := marching_area.width / f32(x_squares)
    square_height := marching_area.height / f32(y_squares)

    for x in 0..<x_squares {
        for y in 0..<y_squares {
            corner: [2]f32 = {marching_area.x+square_width*x, marching_area.y+square_height*y}

            top_left := corner
            top_left_level := implicit_fn(userdata, top_left)

            top_right := corner + {square_width, 0}
            top_right_level := implicit_fn(userdata, top_right)

            bottom_right := corner + {square_width, square_height}
            bottom_right_level := implicit_fn(userdata, bottom_right)

            bottom_left := corner + {0, square_height}
            bottom_left_level := implicit_fn(userdata, bottom_left)

            cases: bit_set[enum {TopLeft, TopRight, BottomLeft, BottomRight}] 

            if top_left_level < threshold do cases += { .TopLeft }
            if top_right_level < threshold do cases += { .TopRight }
            if bottom_right_level < threshold do cases += { .BottomRight }
            if bottom_left_level < threshold do cases += { .BottomLeft }

            if !lower_than_threshold_inside {
                cases = ~cases
            }

            switch cases {
            // [':] [:'] [.:] [:.]
            // [. ] [ .] [' ] [ ']
            case {.TopLeft, .TopRight, .BottomRight}, {.BottomLeft}:
                y := (threshold-top_left_level)/(bottom_left_level-top_left_level)
                x := (threshold-bottom_left_level)/(bottom_right_level-bottom_left_level)

                left := y * (bottom_left - top_left) + top_left
                bottom := x * (bottom_right - bottom_left) + bottom_left

                if cases == {.BottomLeft} {
                    add_segment(&mesh, bottom, left)
                } else {
                    add_segment(&mesh, left, bottom)
                }
            case {.TopLeft, .TopRight, .BottomLeft}, {.BottomRight}:
                y := (threshold-top_right_level)/(bottom_right_level-top_right_level)
                x := (threshold-bottom_left_level)/(bottom_right_level-bottom_left_level)

                right := y * (bottom_right - top_right) + top_right
                bottom := x * (bottom_right - bottom_left) + bottom_left

                if cases == {.BottomRight} {
                    add_segment(&mesh, right, bottom)
                } else {
                    add_segment(&mesh, bottom, right)
                }
            case {.TopRight, .BottomLeft, .BottomRight}, {.TopLeft}:
                y := (threshold-top_left_level)/(bottom_left_level-top_left_level)
                x := (threshold-top_left_level)/(top_right_level-top_left_level)

                left := y * (bottom_left - top_left) + top_left
                top := x * (top_right - top_left) + top_left

                if cases == {.TopLeft} {
                    add_segment(&mesh, left, top)
                } else {
                    add_segment(&mesh, top, left)
                }
            case {.TopLeft, .BottomLeft, .BottomRight}, {.TopRight}:
                y := (threshold-top_right_level)/(bottom_right_level-top_right_level)
                x := (threshold-top_left_level)/(top_right_level-top_left_level)

                right := y * (bottom_right - top_right) + top_right
                top := x * (top_right - top_left) + top_left

                if cases == {.TopRight} {
                    add_segment(&mesh, top, right)
                } else {
                    add_segment(&mesh, right, top)
                }
            // [: ] [''] 
            // [ :] [..]
            case {.TopLeft, .BottomLeft}, {.TopRight, .BottomRight}:
                x1 := (threshold-bottom_left_level)/(bottom_right_level-bottom_left_level)
                x2 := (threshold-top_left_level)/(top_right_level-top_left_level)

                bottom := x1 * (bottom_right - bottom_left) + bottom_left
                top := x2 * (top_right - top_left) + top_left

                if cases == {.TopLeft, .BottomLeft} {
                    add_segment(&mesh, top, bottom)
                } else {
                    add_segment(&mesh, bottom, top)
                }
            case {.TopLeft, .TopRight}, {.BottomLeft, .BottomRight}:
                y1 := (threshold-top_right_level)/(bottom_right_level-top_right_level)
                y2 := (threshold-top_left_level)/(bottom_left_level-top_left_level)

                right := y1 * (bottom_right - top_right) + top_right
                left := y2 * (bottom_left - top_left) + top_left

                if cases == {.TopLeft, .TopRight} {
                    add_segment(&mesh, left, right)
                } else {
                    add_segment(&mesh, right, left)
                }
            // [. '] [' .]
            // [.*'] ['*.]
            case {.TopRight, .BottomLeft}, {.TopLeft, .BottomRight}:
                y1 := (threshold-top_right_level)/(bottom_right_level-top_right_level)
                y2 := (threshold-top_left_level)/(bottom_left_level-top_left_level)
                x1 := (threshold-bottom_left_level)/(bottom_right_level-bottom_left_level)
                x2 := (threshold-top_left_level)/(top_right_level-top_left_level)

                right := y1 * (bottom_right - top_right) + top_right
                left := y2 * (bottom_left - top_left) + top_left                

                bottom := x1 * (bottom_right - bottom_left) + bottom_left
                top := x2 * (top_right - top_left) + top_left

                middle := (right - left) * (x1+x2)/2 + left
                threshold_middle := implicit_fn(userdata, middle)

                if cases == {.TopRight, .BottomLeft} {
                    if (threshold_middle < threshold) ~ !lower_than_threshold_inside {
                        add_segment(&mesh, top, right)
                        add_segment(&mesh, bottom, left)
                    } else {
                        add_segment(&mesh, bottom, right)
                        add_segment(&mesh, top, left)
                    }
                } else {
                    if (threshold_middle < threshold) ~ !lower_than_threshold_inside {
                        add_segment(&mesh, right, top)
                        add_segment(&mesh, left, bottom)
                    } else {
                        add_segment(&mesh, left, top)
                        add_segment(&mesh, bottom, right)
                    }
                }
            // [::]
            // [  ]
            case {.TopLeft, .TopRight, .BottomLeft, .BottomRight}, {}:
                // no segments pass through here
            }
        }
    }

    return {
        vertices = mesh.vertices[:],
        indices = mesh.indices[:],
    }
}
