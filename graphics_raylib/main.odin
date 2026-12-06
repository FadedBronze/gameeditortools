package graphics_raylib

import ut "project:utils"
import rl "vendor:raylib"
import la "core:math/linalg"

Graphics :: struct {
}

draw_rectangle :: proc(rectangle: ut.Bounds($T)) {
    rect := ut.bounds_to_bounds(i32, rectangle)
    rl.DrawRectangle(rect.x, rect.y, rect.width, rect.height, ut.Color)
}

draw_triangle :: proc(a: [2]$T, b: [2]T, c: [2]T, color: ut.Color) {
    p1 := {f32(a.x), f32(a.y)}
    p2 := {f32(b.x), f32(b.y)}
    p3 := {f32(c.x), f32(c.y)}

    ab := b-a
    ac := c-a

    perp_ab := {
        x = -ab.y,
        y = ab.x,
    }

    dot := la.dot(perp_ab, ac)

    if dot > 0 {
        rl.DrawTriangle(p1, p3, p2, color)
    }

    rl.DrawTriangle(p1, p2, p3, color)
}

draw_line :: proc(a: [2]$T, b: [2]T, color: ut.Color) {
    p1 := {f32(a.x), f32(a.y)}
    p2 := {f32(b.x), f32(b.y)}

    rl.DrawLineV(p1, p2, color)
}


//draw_text :: proc(text: string) {
//    rl.DrawText()
//}
