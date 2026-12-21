package main

import "core:dynlib"
import "core:math/rand"
import "core:fmt"
import "core:mem"
import la "core:math/linalg"
import "core:math"
import tracy "project:odin-tracy"

import "project:editorui"
import ut "project:utils"
import clay "project:clay-odin"
import rn "project:raylibeditoruirenderer"
import rl "vendor:raylib"

Direction :: enum u8 {
    Up,
    Left,
    Down,
    Right,
}

EntityFlags :: enum {
    Something, 
    Physics, 
    DrawHitbox, 
    PlayerControl, 
    CameraFollow,
    CameraRoom,
    LightSource,
    LightBlocker,
    PlayerDroneControl,
}

Entity :: struct {
    flags: bit_set[EntityFlags] "dropdown",
    grid_area: ut.Bounds(i32) "group",
    velocity: la.Vector2f32 "text",
    physics_surface: PhysicsSurface "group",
    hitbox: ut.Bounds(f32) "group",
    transform: ut.Transform(f32) "group",
    sprite: FirstGameSheetId "dropdown",
    mass: f32 "text",
    // 1.0 is no gravity
    gravity_reduction: f32 "text",
}

Environment :: struct {
    flags: bit_set[enum { Exists, Blocked }] "dropdown",
    sprite: FirstGameSheetId "dropdown",
}

EntityId :: distinct u32

Tile :: struct {
    environment: Environment "group",
}

MAX_ENTITIES :: 10000
INIT_MEMORY_BUFFER_SIZE :: 100000000
FRAME_MEMORY_BUFFER_SIZE :: 50000000

ViewportDrag :: struct {
    active: editorui.ViewportIndex,
    mouse_start: la.Vector2f32,
    camera_start: la.Vector2f32,
    camera_inverse_transform_matrix: la.Matrix3f32,
}

Views :: enum {
    WorldViewports,    
    TileEditor,
    Entities,
    ThemeEditor,
    NewWorldBounds,
    Actions,
    LevelData,
    ProgramControl,
    EditorSet,
    Replays,
    PerformanceInfo,
}

EditorPlacement :: enum {
    Right,
    Left,
    InnerRight,
    Hidden,
}

// TODO: add to editor settings once enum arrays added to widget generator
view_placements :: [Views]EditorPlacement {
    .EditorSet = .Left,
    .PerformanceInfo = .Left,
    .WorldViewports = .Left,
    .TileEditor = .Left,
    .Entities = .Left,
    .LevelData = .Left,
    .Replays = .Left,
    .ProgramControl = .Right,
    .ThemeEditor = .Right,
    .Actions = .Right,
    .NewWorldBounds = .Right,
}

EditorSettings :: struct {
    open_views: bit_set[Views] "dropdown",

    selected_tile: Tile,
    placing_entity: Entity,
    // staging entity
    selected_entity: Entity,
    selected_entity_id: u32 "text",
    flags: bit_set[enum {
        EntityPlaceSnapGrid,
    }] "dropdown",
    active_tool: enum {
        Pointer,
        CameraControl,
        GameTool,
        TileBrush,
        EntityBrush,
    } "dropdown",
}

EmptyDrag :: struct {}

Drag :: union {
    EmptyDrag,
    ViewportDrag,
}

GameActionTrigger :: enum { Pressed, Held, Released }

GameAction :: struct {
    type: GameActionNames,
    trigger: GameActionTrigger,
}

// Things bound to keys in game 
GameActionNames :: enum {
    Left,
    Right,
    Up,
    Down,
    DroneToggle,
}

Actions :: enum {
    DoNothing,
    LoadDataFromDisk,
    RecomputeGridHitboxes,
    OverwriteSelectedEntity,
    ResizeWorldBounds,
    DeleteSelectedEntityID,
    OutputMaxrectsTest,
    OutputPerlinNoiseTest,
}

OnExitActions :: bit_set[enum {
    SaveLevel,
    SaveAllConfigs,
}]

ViewportData :: struct {
    game_viewport: editorui.ViewportIndex "readonly text",
    fullscreen_viewport_id: editorui.ViewportIndex "readonly text",

    // not used for game viewport splitting just for editor vs game view for now
    viewports: [2]WorldViewport2D,
}

AppData :: struct {
    input_actions_buffer: []GameAction,
    input_actions_this_frame: []GameAction,

    // this has to be added to to input system soon though
    world_mouse_position: la.Vector2f32,

    pref_stats: struct {
        fps: f32 "readonly text",
        memory_used_bytes: u32 "readonly text",
    },

    // time
    delta_time: f32,
    frame_number: u32,

    control: struct {
        actions: Actions "buttonstrip",
        on_exit: OnExitActions "dropdown",
        load_level: string "text",
    },

    // intermediate state
    camera_follow: CameraFollow,
    drag: Drag,
    game_ui_context: ^clay.Context,
    computed_simplified_collision_hitboxes: []ut.Bounds(f32), // greedy meshed hitboxes

    // if you want to increase or decrease world bounds
    new_bounds: ut.Bounds(i32) "group",

    // true state
    active_tile: GridPosition, // hovered tile essentially

    // entities loaded into here from level data because cbor will marshall the empty space aswell
    entities: []Entity,
    entities_count: u32,

    // memory
    frame_buffer: []u8,
    frame_allocator: mem.Arena,
    frame_mem_alloc: mem.Allocator,

    init_buffer: []u8,
    init_allocator: mem.Arena,
    init_mem_alloc: mem.Allocator,

    // references to loaded data
    editor_settings: EditorSettings,
    using level: LevelFile,
    using viewport_data: ViewportData,

    // assets
    sprite_sheet: SpriteSheet(FirstGameSheetId),

    // editorui
    editor_ui: editorui.EditorUI,
    
    replay_info: ReplayInfo,

    fileviewer: FileViewer,

    // used to reference assets
    selected_path: string,

    world_mesh: WorldMesh,

    frame_lights: [][2]f32,
}

ReplayFlags :: enum { 
    Recording,
    Playing,
    SaveRecordingOnReplayEnd,
}

ReplayAction :: enum {
    Continue,
    StopSaveReplay,
    StopReplay,
    SaveReplay,
    LoadReplay,
    PlayReplay,
    RecordReplay,
    PlayAndRecordReplay,
}

ReplayInfo :: struct {
    // used when playing back actions
    playback_action_index: u32,

    files_associated_with_level: []string,
    selected_file: u32,

    // recording inputs
    flags: bit_set[ReplayFlags],
    action: ReplayAction,
    loaded: InputReplayFile,

    // dynamic used when recording but not in file
    delta_times: [dynamic]f32,
    actions: [dynamic]GameAction,
    action_frame: [dynamic]u32,
}

// TODO will have to redo the greedy mesher to support varying properties on different tiles
// OR apply different properties to different tiles sharing the same body (which I am leaning towards)
PhysicsSurface :: struct {
    restitution: f32 "text",
    friction: f32 "text",
}

_general_action :: proc(appdata: ^AppData, action_name: GameActionNames, trigger: GameActionTrigger) -> bool {
    for action in appdata.input_actions_this_frame {
        if action.type == action_name && trigger == action.trigger {
            return true
        }
    }
    return false
}

held_action :: proc(appdata: ^AppData, action_name: GameActionNames) -> bool {
    return _general_action(appdata, action_name, .Held)
}

pressed_action :: proc(appdata: ^AppData, action_name: GameActionNames) -> bool {
    return _general_action(appdata, action_name, .Pressed)
}

released_action :: proc(appdata: ^AppData, action_name: GameActionNames) -> bool {
    return _general_action(appdata, action_name, .Released)
}

update_input_actions :: proc(appdata: ^AppData) {
    //TODO UPDATE

    appdata.input_actions_this_frame = appdata.input_actions_buffer
    input_actions_count := 0

    action_binding := [GameActionNames]rl.KeyboardKey {
         .Right = .D,
         .Left = .A,
         .Up = .W,
         .Down = .S,
         .DroneToggle = .SPACE,
    }

    for binding, action in action_binding {
        if rl.IsKeyPressed(binding) {
            appdata.input_actions_buffer[input_actions_count] = GameAction {
                trigger = .Pressed,
                type = action,
            }
            input_actions_count += 1
        } else if rl.IsKeyReleased(binding) {
            appdata.input_actions_buffer[input_actions_count] = GameAction {
                trigger = .Released,
                type = action,
            }
            input_actions_count += 1
        } else if rl.IsKeyDown(binding) {
            appdata.input_actions_buffer[input_actions_count] = GameAction {
                trigger = .Held,
                type = action,
            }
            input_actions_count += 1
        }
        
        assert(input_actions_count < 8, message = "increase input actions per frame limit")
    }

    appdata.input_actions_this_frame = appdata.input_actions_buffer[0:input_actions_count]
}

get_actions_and_delta_for_this_frame_from_replay :: proc(replay_info: ^ReplayInfo, frame_number: u32, buffer: []GameAction) -> (delta_time: f32, actions: []GameAction, finished: bool) {
    actions_this_frame := 0
    i := replay_info.playback_action_index

    frame: u32 = replay_info.loaded.action_frame[i]
    finished = false
    for frame <= frame_number {
        if frame != frame_number {
            fmt.println(frame, frame_number)
        }
        assert(frame == frame_number)

        action := replay_info.loaded.actions[i]

        buffer[actions_this_frame] = action
        actions_this_frame += 1

        i += 1
        if int(i) >= len(replay_info.loaded.action_frame) {
            finished = true
            break;
        }
        frame = replay_info.loaded.action_frame[i]
    }

    replay_info.playback_action_index = i

    return replay_info.loaded.delta_times[frame_number], buffer[0:actions_this_frame], finished
}

start_play_replay :: proc(appdata: ^AppData) {
    if appdata.replay_info.loaded.level_path == "" {
        fmt.eprintln("replay file not loaded")
    } else if .Playing in appdata.replay_info.flags {
        fmt.eprintln("already playing")
    } else {
        load_level_data_from_disk(appdata, appdata.level_path, appdata.frame_mem_alloc, appdata.init_mem_alloc)

        appdata.frame_number = 0
        appdata.replay_info.playback_action_index = 0
        finished := false

        // begin replay
        appdata.delta_time, appdata.input_actions_this_frame, finished = get_actions_and_delta_for_this_frame_from_replay(&appdata.replay_info, appdata.frame_number, appdata.input_actions_buffer)

        assert(!finished)
        
        appdata.replay_info.flags += { .Playing }
    }
}

start_record_replay :: proc(appdata: ^AppData) {
    if .Recording not_in appdata.replay_info.flags {
        load_level_data_from_disk(appdata, appdata.level_path, appdata.frame_mem_alloc, appdata.init_mem_alloc)

        appdata.replay_info.action_frame = make([dynamic]u32)
        appdata.replay_info.actions = make([dynamic]GameAction)
        appdata.replay_info.delta_times = make([dynamic]f32)

        appdata.frame_number = 0
        appdata.replay_info.flags += { .Recording }
    } else {
        fmt.eprintln("already recording")
    }
}

save_replay :: proc(appdata: ^AppData) {
    if .Recording in appdata.replay_info.flags {
        replay: InputReplayFile = {
            level_path = appdata.level_path,
            level_version = appdata.level_version,
            encoding_version = 0,
            action_frame = appdata.replay_info.action_frame[:],
            actions = appdata.replay_info.actions[:],
            delta_times = appdata.replay_info.delta_times[:],
        }
        
        save_replay_file_to_disk(&replay, appdata.level_path, appdata.frame_mem_alloc, appdata.init_mem_alloc)
    } else {
        fmt.eprintln("not currently recording")
    }
}

update :: proc(appdata: ^AppData, delta: f32) {    
    appdata.pref_stats.fps = 1/appdata.delta_time
    // we don't dealloc from init memory
    appdata.pref_stats.memory_used_bytes = u32(appdata.init_allocator.peak_used)

    // overriden if doing replay
    if .Playing not_in appdata.replay_info.flags {
        appdata.delta_time = delta
        update_input_actions(appdata)
    } else {
        finished := false
        appdata.delta_time, appdata.input_actions_this_frame, finished = get_actions_and_delta_for_this_frame_from_replay(&appdata.replay_info, appdata.frame_number, appdata.input_actions_buffer)
        if finished {
            appdata.replay_info.flags -= { .Playing }
            save_replay(appdata)
        }
    }

    if .Recording in appdata.replay_info.flags {
        append(&appdata.replay_info.delta_times, appdata.delta_time)

        for action in appdata.input_actions_this_frame {
            append(&appdata.replay_info.actions, action)
            append(&appdata.replay_info.action_frame, appdata.frame_number)
        }
    }

    //TODO
    switch appdata.replay_info.action {
    case .Continue:
        //do nothing
    case .RecordReplay:
        start_record_replay(appdata)
    case .PlayAndRecordReplay:
        start_play_replay(appdata)
        start_record_replay(appdata)

        appdata.replay_info.flags += { .SaveRecordingOnReplayEnd }
    case .StopReplay:
        appdata.replay_info.flags -= { .Playing }
    case .SaveReplay:
        save_replay(appdata)
    case .StopSaveReplay:
        save_replay(appdata)
        appdata.replay_info.flags -= { .Playing }
    case .LoadReplay:
        load_selected_replay_file_from_disk(&appdata.replay_info, appdata.level_path, appdata.frame_mem_alloc, appdata.init_mem_alloc)
    case .PlayReplay:
        start_play_replay(appdata)
    }        

    appdata.replay_info.action = .Continue

    dt := appdata.delta_time
    b := appdata.grid.bounds

    for i in 0..<appdata.entities_count {
        entity := &appdata.entities[i]

        if .Something not_in entity.flags {
            continue
        }

        if .Physics in entity.flags {
            grid_mat := ut.create_matrix_from_transform(appdata.linegrid.transform)

            entity.velocity += grid_to_world_position({0.0, 9.81} * (1 - entity.gravity_reduction), appdata.linegrid) * f32(appdata.delta_time)
            
            box := ut.apply_matrix_to_bounds(ut.create_matrix_from_transform(entity.transform), entity.hitbox)

            for j in i+1..<appdata.entities_count {
                entity2 := &appdata.entities[j]

                if .Something not_in entity2.flags {
                    continue
                }

                box2 := ut.apply_matrix_to_bounds(ut.create_matrix_from_transform(entity2.transform), entity2.hitbox)

                hit, normal, depth := ut.collide_aabb(box, box2)

                if hit {
                    mass_sum := entity.mass + entity2.mass

                    entity.transform.offset -= normal * depth * entity2.mass / mass_sum
                    entity2.transform.offset += normal * depth * entity.mass / mass_sum

                    delta_v := entity.velocity-entity2.velocity
                    vel_mag := la.length(delta_v)
                    vel_normal := la.normalize(delta_v)
                    surface_normal := normal
                    surface := la.vector2_orthogonal(surface_normal)

                    f := entity.physics_surface.friction*entity2.physics_surface.friction
                    e := entity2.physics_surface.restitution * entity.physics_surface.restitution
                    
                    friction := (la.dot(surface, vel_normal) * vel_mag * f) * surface

                    assert(entity.mass != 0)
                    assert(entity2.mass != 0)

                    J := la.dot(surface_normal, vel_normal) * vel_mag * (e + 1)

                    entity.velocity -= J * entity2.mass / mass_sum * surface_normal
                    entity.velocity -= friction * entity2.mass / mass_sum
                    
                    entity2.velocity += J * entity.mass / mass_sum * surface_normal
                    entity2.velocity += friction * entity.mass / mass_sum
                }
            }

            for bound, i in appdata.computed_simplified_collision_hitboxes {
                hit, normal, depth := ut.collide_aabb(box, bound)

                if hit {
                    entity.transform.offset -= normal * depth

                    vel_mag := la.length(entity.velocity)
                    vel_normal := la.normalize(entity.velocity)
                    surface_normal := normal
                    surface := la.vector2_orthogonal(surface_normal)

                    entity.velocity -= (la.dot(surface_normal, vel_normal) * vel_mag * (appdata.grid_physics.restitution * entity.physics_surface.restitution + 1)) * surface_normal
                    friction := (la.dot(surface, vel_normal) * vel_mag * (appdata.grid_physics.friction * entity.physics_surface.friction)) * surface
                    entity.velocity -= friction
                }
            }

            if hit, normal, depth := perlin_world_collision_against_bounds(appdata.world_mesh.noise, box); hit {
                entity.transform.offset -= normal * depth

                vel_mag := la.length(entity.velocity)
                vel_normal := la.normalize(entity.velocity)
                surface_normal := normal
                surface := la.vector2_orthogonal(surface_normal)

                entity.velocity -= (la.dot(surface_normal, vel_normal) * vel_mag * (appdata.grid_physics.restitution * entity.physics_surface.restitution + 1)) * surface_normal
                friction := (la.dot(surface, vel_normal) * vel_mag * (appdata.grid_physics.friction * entity.physics_surface.friction)) * surface
                entity.velocity -= friction
            }
            
            if .PlayerControl in entity.flags {
                if held_action(appdata, .Right) {
                    if entity.velocity.x < 10 {
                        entity.velocity.x = 10
                    }
                    entity.velocity.x += 5 * dt
                }
                if held_action(appdata, .Left) {
                    if entity.velocity.x > -10 {
                        entity.velocity.x = -10
                    }
                    entity.velocity.x -= 5 * dt
                }
                if held_action(appdata, .Up) {
                    entity.velocity.y = -20
                }
                if held_action(appdata, .Down) {
                    entity.velocity.y += 200 * dt
                }
            }

            //if .PlayerControl in entity.flags {
            //    delta := (appdata.world_mouse_position-entity.transform.offset)

            //    dir: la.Vector2f32 = la.vector_normalize(delta)
            //    rotations_per_second: f32 = 1.0/2.0

            //    if held_action(appdata, .Up) {
            //        entity.velocity += dir * 300 * dt
            //    } else {
            //        entity.velocity = 0
            //    }
            //}

            entity.transform.offset += entity.velocity * dt
        }
    }

    switch appdata.control.actions {
    case .DoNothing:
    case .LoadDataFromDisk:
        load_level_data_from_disk(appdata, appdata.control.load_level, appdata.frame_mem_alloc, appdata.init_mem_alloc)
    case .RecomputeGridHitboxes:
        appdata.computed_simplified_collision_hitboxes = greedy_mesh_grid_into_worldspace_aabb_bounds_list(appdata.grid, appdata.linegrid);
    case .OverwriteSelectedEntity:
        appdata.entities[appdata.editor_settings.selected_entity_id-1] = appdata.editor_settings.selected_entity
    case .ResizeWorldBounds:
        resize_grid(&appdata.grid, appdata.new_bounds, appdata.init_mem_alloc)
    case .DeleteSelectedEntityID:
        appdata.entities[appdata.editor_settings.selected_entity_id-1].flags -= { .Something }
    case .OutputMaxrectsTest:
        pack_random_sprites_and_output()
    case .OutputPerlinNoiseTest:
        output_perlin_bg_test({1024, 1024})
    }
    
    appdata.control.actions = .DoNothing

    appdata.viewports[appdata.game_viewport].camera_position = follow_player(&appdata.camera_follow, appdata, appdata.delta_time)

    load_chunks_around_viewport(&appdata.world_mesh, appdata.viewports[appdata.game_viewport], appdata.init_mem_alloc)

    mem.arena_free_all(&appdata.frame_allocator)
    // frame incremented after
    appdata.frame_number += 1
        
    appdata.frame_lights = get_lights_on_screen(appdata.world_mesh, appdata.viewports[appdata.game_viewport], appdata.frame_mem_alloc)
}

find_closest_entity_within_distance :: proc(appdata: ^AppData, world_position: la.Vector2f32, distance: f32) -> (u32, ^Entity) {
    smallest_distance: f32 = distance
    closest_entity: ^Entity = nil
    closest_id: u32 = 0

    for i in 0..<appdata.entities_count {
        entity := &appdata.entities[i]

        if .Something in entity.flags {
            d := la.length(entity.transform.offset - world_position)
            if d < smallest_distance {
                smallest_distance = d
                closest_entity = entity
                closest_id = i+1
            }
        }
    }

    return closest_id, closest_entity
}

place_entity :: proc(appdata: ^AppData, viewport_id: editorui.ViewportIndex, allocator: mem.Allocator) {
    viewport := &appdata.viewports[viewport_id]
    tile_grid := &appdata.linegrid
    
    mouse_pos := rl.GetMousePosition()
    // TODO: needs to be replaced with pointer over from editor since ui may need to go over
    within := ut.position_within_bounds(la.Vector2f32{f32(mouse_pos.x), f32(mouse_pos.y)}, viewport.screen_rect)
    world_mouse_pos := screen_to_world_space(viewport^, auto_cast mouse_pos)
    
    // snapping stuff thinggy
    tilegrid_position := world_to_tile_pos(world_mouse_pos, appdata.linegrid)

    if rl.IsMouseButtonPressed(.LEFT) && within {
        if rl.IsKeyDown(.LEFT_SHIFT) {
            id, entity := find_closest_entity_within_distance(appdata, world_mouse_pos, 0.5)

            if entity != nil && .Something in entity.flags {
                appdata.editor_settings.selected_entity = entity^
                appdata.editor_settings.selected_entity_id = id

                fmt.println("found")
                fmt.println(entity)
            }
        } else {
            en := create_entity(appdata, appdata.editor_settings.placing_entity)
            en.transform.offset = world_mouse_pos
        }
    }
}

place_tile :: proc(appdata: ^AppData, viewport_id: editorui.ViewportIndex, allocator: mem.Allocator) {
    viewport := &appdata.viewports[viewport_id]
    tile_grid := &appdata.linegrid

    mouse_pos := rl.GetMousePosition()
    // TODO: needs to be replaced with pointer over from editor since ui may need to go over
    within := ut.position_within_bounds(la.Vector2f32{f32(mouse_pos.x), f32(mouse_pos.y)}, viewport.screen_rect)
    world_mouse_pos := screen_to_world_space(viewport^, auto_cast mouse_pos)

    tilegrid_position := world_to_tile_pos(world_mouse_pos, appdata.linegrid)

    if rl.IsMouseButtonPressed(.LEFT) && within {
        if rl.IsKeyDown(.LEFT_SHIFT) {
            fmt.println(get_tile(appdata.grid, tilegrid_position), tilegrid_position)
        } else {
            appdata.active_tile = tilegrid_position
            create_tile(appdata, tilegrid_position)
        }
    }
}

grid_to_world_position :: proc(position: la.Vector2f32, linegrid: RectangleLineGrid) -> la.Vector2f32 {
    mat := ut.create_matrix_from_transform(linegrid.transform)
    return ut.apply_matrix_to_point(mat, la.Vector2f32{position.x*linegrid.width, position.y*linegrid.height})
}

grid_bounds_to_worldspace_bounds :: proc(bound: ut.Bounds(f32), linegrid: RectangleLineGrid) -> (worldspace_bounds: ut.Bounds(f32)) {
    cellsize_scaled_cell_bound := ut.Bounds(f32) {
        bound.x*linegrid.width, 
        bound.y*linegrid.height, 
        bound.width*linegrid.width, 
        bound.height*linegrid.height
    }

    mat := ut.create_matrix_from_transform(linegrid.transform)
    return ut.apply_matrix_to_bounds(mat, cellsize_scaled_cell_bound)
}

draw_raycaster_intersection_test :: proc(appdata: ^AppData, index: editorui.ViewportIndex) {
    viewport := &appdata.viewports[index]

    mouse_pos := rl.GetMousePosition()

    viewport_mat := get_viewport_matrix(viewport^)
    inverse_viewport_mat := la.inverse(viewport_mat)

    player := -1
    for entity, i in appdata.entities {
        if .Something in entity.flags && .PlayerControl in entity.flags {
            player = i
        }
    }

    if player != -1 {
        player := &appdata.entities[player]
        screen_player := ut.apply_matrix_to_point(viewport_mat, player.transform.offset)
        world_mouse := ut.apply_matrix_to_point(inverse_viewport_mat, auto_cast mouse_pos)

        for bound in appdata.computed_simplified_collision_hitboxes {
            rp, rd := player.transform.offset, world_mouse - player.transform.offset

            if intersection_count, intersections := ut.ray_intersect_bounds(rp, rd, bound); intersection_count!=0 {
                for intersection in intersections[0:1] {
                    p := ut.apply_matrix_to_point(viewport_mat, intersection)
                    rl.DrawCircle(i32(p.x), i32(p.y), 5, rl.ORANGE)
                }
            }
        }

        rl.DrawLine(i32(mouse_pos.x), i32(mouse_pos.y), i32(screen_player.x), i32(screen_player.y), auto_cast rl.RED)

        chunk_bounds := find_chunks_within_bounds(appdata.world_mesh, appdata.viewports[appdata.game_viewport].screen_rect_worldspace)

        closest: [2]f32 = {0, 0}
        closest_distance: f32 = 10000000

        for x in chunk_bounds.x..<chunk_bounds.x+chunk_bounds.width {
            for y in chunk_bounds.y..<chunk_bounds.y+chunk_bounds.height {
                if chunk, ok := appdata.world_mesh.chunk_map[{x, y}]; ok {
                    rp := player.transform.offset
                    rd := la.normalize(world_mouse-player.transform.offset)

                    distance := closest_intersection_with_line_segment(chunk.vertices, chunk.indices, rp, rd)

                    if distance < closest_distance && distance > 0 {
                        closest_distance = distance
                        closest = rp+rd*distance
                    }
                }
            }
        }

        rl.DrawCircleV(ut.apply_matrix_to_point(viewport_mat, closest), 20, rl.ORANGE)
    }
}

render_outside_clipping_rect :: proc(appdata: ^AppData, viewport: ^WorldViewport2D) {
    if .RenderShadows in viewport.flags {
        update_shadow_map(appdata, viewport, appdata.frame_mem_alloc)
    }
}

render_worldspace_point :: proc(viewport: WorldViewport2D, point: [2]f32, radius: f32, color: ut.Color) {
    point := ut.apply_matrix_to_point(get_viewport_matrix(viewport), point)
    rl.DrawCircleV(auto_cast point, auto_cast radius, auto_cast color)
}

render_worldspace_line :: proc(viewport: WorldViewport2D, a: [2]f32, b: [2]f32, thickness: f32, color: ut.Color) {
    mat := get_viewport_matrix(viewport)
    a := ut.apply_matrix_to_point(mat, a)
    b := ut.apply_matrix_to_point(mat, b)
    rl.DrawLineEx(a, b, thickness, auto_cast color)
}

render :: proc(appdata: rawptr, screen_rect: ut.Bounds(f32), id: editorui.ViewportIndex) {
    appdata: ^AppData = cast(^AppData)appdata

    viewport := &appdata.viewports[id]
    viewport_mat :=  get_viewport_matrix(viewport^)
    viewport.screen_rect = screen_rect
    viewport.screen_rect_worldspace = ut.apply_matrix_to_bounds(la.inverse(viewport_mat), viewport.screen_rect)

    rl.DrawRectangleRec(transmute(rl.Rectangle)screen_rect, rl.WHITE)
    within := ut.position_within_bounds(rl.GetMousePosition(), screen_rect)

    if rl.IsKeyDown(.LEFT_CONTROL) && rl.IsKeyDown(.LEFT_SHIFT) && rl.IsKeyPressed(.F) && within {
        if appdata.fullscreen_viewport_id == id {
            appdata.fullscreen_viewport_id = max(editorui.ViewportIndex)
        } else {
            appdata.fullscreen_viewport_id = id
        }
    }

    if .RenderGrid in viewport.flags {
        render_tile_grid_lines(viewport^, appdata.linegrid)
    }

    // render tiles
    mat := ut.create_matrix_from_transform(appdata.linegrid.transform) * viewport_mat
    b := appdata.grid.bounds

    if within {
        appdata.world_mouse_position = ut.apply_matrix_to_point(la.inverse(mat), auto_cast rl.GetMousePosition())
    }

    for y in b.y..<b.height+b.y {
        for x in b.x..<b.width+b.x {
            tile := get_tile(appdata.grid, {x, y})

            if .Exists in tile.environment.flags {
                id: FirstGameSheetId = tile.environment.sprite
                
                viewport_bounds := ut.apply_matrix_to_bounds(mat, ut.Bounds(f32) {
                    x = f32(x),
                    y = f32(y),
                    width = 1,
                    height = 1,
                })

                draw_sprite(id, appdata.sprite_sheet, ut.bounds_to_bounds(f32, viewport_bounds))
            }
        }
    }

    // entities
    for i in 0..<appdata.entities_count {
        entity: ^Entity = &appdata.entities[i]

        if .Something not_in entity.flags {
            continue
        }

        if .CameraRoom in entity.flags && .HighlightCameraRooms in viewport.flags {
            box := ut.bounds_to_bounds(f32, entity.grid_area)
            box = grid_bounds_to_worldspace_bounds(box, appdata.linegrid)
            box = ut.apply_matrix_to_bounds(viewport_mat, box)
            
            rl.DrawRectangleLinesEx(
                transmute(rl.Rectangle)ut.bounds_to_bounds(f32, box), 
                1.0,
                auto_cast ut.GREEN,
            )
        }

        if .DrawHitbox in entity.flags {
            world_hitbox := ut.apply_matrix_to_bounds(
                viewport_mat * ut.create_matrix_from_transform(entity.transform),
                entity.hitbox
            )

            if .HighlightSelectedEntity in viewport.flags && i+1 == appdata.editor_settings.selected_entity_id {
                rl.DrawRectangleLinesEx(
                    transmute(rl.Rectangle)ut.bounds_to_bounds(f32, world_hitbox), 
                    1.0,
                    auto_cast ut.BLUE
                )
            } else {
                rl.DrawRectangleLinesEx(
                    transmute(rl.Rectangle)ut.bounds_to_bounds(f32, world_hitbox), 
                    1.0,
                    auto_cast ut.RED
                )
            }
        }
    }

    // hitboxes
    if .RenderHitboxes in viewport.flags {
        for i in 0..<len(appdata.computed_simplified_collision_hitboxes) {
            box := appdata.computed_simplified_collision_hitboxes[i]
            box = ut.apply_matrix_to_bounds(viewport_mat, box)

            rl.DrawRectangleLinesEx(
                transmute(rl.Rectangle)ut.bounds_to_bounds(f32, box), 
                1.0,
                auto_cast ut.RED
            )
        }
    }

    if .ShowGridOuterBounds in viewport.flags {
        box := ut.bounds_to_bounds(f32, appdata.grid.bounds)
        box = grid_bounds_to_worldspace_bounds(box, appdata.linegrid)
        box = ut.apply_matrix_to_bounds(viewport_mat, box)
        
        rl.DrawRectangleLinesEx(
            transmute(rl.Rectangle)ut.bounds_to_bounds(f32, box), 
            1.0,
            auto_cast ut.ORANGE,
        )
    }

    switch appdata.editor_settings.active_tool {
    case .Pointer:
        drag_camera(appdata, id)
        zoom_camera(appdata, id)
        
        if rl.IsKeyDown(.LEFT_CONTROL) {
            // This section of the code needs to be refactor maybe we have some temporary data that
            // says where we are on the tilegrid and our world transform position and if we are clicking
            // ect and then the indiviual logic can be more simple
        }
    case .CameraControl:
        drag_camera(appdata, id)
        zoom_camera(appdata, id)
    case .TileBrush:
        if rl.IsKeyDown(.LEFT_CONTROL) {
            drag_camera(appdata, id)
        } else {
            place_tile(appdata, id, appdata.init_mem_alloc)
        }
        zoom_camera(appdata, id)
    case .EntityBrush:
        if rl.IsKeyDown(.LEFT_CONTROL) {
            drag_camera(appdata, id)
        } else {
            place_entity(appdata, id, appdata.init_mem_alloc)
        }
        
        zoom_camera(appdata, id)
    case .GameTool:
    }

    if .ShowGameUI in viewport.flags {
        clay.SetCurrentContext(appdata.game_ui_context)
        clay.SetLayoutDimensions({screen_rect.width, screen_rect.height})
        clay.BeginLayout()

        gameui()
        fmt.println(screen_rect)

        elements := clay.EndLayout(appdata.delta_time)
        clay_basic_renderer(elements, screen_rect)
    }    

    if .ShowRaycasterIntersectionTest in viewport.flags {
        draw_raycaster_intersection_test(appdata, id)
    }

    if .RenderChunkBorders in viewport.flags {
        render_chunk_boundraries(appdata.world_mesh, viewport^, appdata.viewports[appdata.game_viewport], ut.MAGENTA, ut.YELLOW)
    }
    
    //render_perlin_noise(&appdata.world_mesh.noise, viewport^)
    
    if .RenderShadows in viewport.flags {
        render_shadow_map(appdata, viewport^)
    }
    
    render_world_mesh(appdata.world_mesh, viewport^, ut.ORANGE)

    for light in appdata.frame_lights {
        render_worldspace_point(viewport^, light, 10, ut.BLUE)
    }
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

    light_sources_buf: [dynamic][2]f32 = make([dynamic][2]f32, frame_allocator)

    for entities in appdata.entities[0:appdata.entities_count] {
        if .LightSource in entities.flags && .Something in entities.flags {
            append(&light_sources_buf, entities.transform.offset)
        }
    }

    if player != -1 {
        recreate_condition := abs(f32(viewport.shadow_map_texture.texture.height) - viewport.screen_rect.height) > 2 || \
            abs(f32(viewport.shadow_map_texture.texture.height) - viewport.screen_rect.height) > 2

        if recreate_condition {
            //fmt.println(viewport.screen_rect.width)
            rl.UnloadRenderTexture(viewport.shadow_map_texture)
            viewport.shadow_map_texture = rl.LoadRenderTexture(auto_cast viewport.screen_rect.width, auto_cast viewport.screen_rect.height)
        }

        append_elems(&light_sources_buf, ..appdata.frame_lights)

        create_shadow_map_from_mesh(viewport^, appdata.viewports[appdata.game_viewport], appdata.world_mesh, light_sources_buf[:], frame_allocator)
    }
}

render_shadow_map :: proc(appdata: ^AppData, viewport: WorldViewport2D) {
    rl.DrawTextureEx(viewport.shadow_map_texture.texture, {auto_cast viewport.screen_rect.x, auto_cast viewport.screen_rect.y}, 0, 1.0, rl.WHITE)
}

spawn_random_land :: proc(appdata: ^AppData) {
    frame_allocator := appdata.frame_mem_alloc
    land := make([]bool, len(appdata.grid.tiles))
    for i in 0..<len(appdata.grid.tiles)/30 {
        land[i] = true
    }
    rand.shuffle(land)
    
    for i in 0..<len(appdata.grid.tiles) {
        if land[i] {
            appdata.grid.tiles[i].environment = Environment {
                sprite = .ChoosePlus,
                flags = { .Exists, .Blocked }
            }
        }
    }
}

spawn_land_borders :: proc(appdata: ^AppData) {
    frame_allocator := appdata.frame_mem_alloc
    
    block := Tile {
        environment = Environment {
            flags = { .Blocked, .Exists },
            sprite = .ChoosePlus
        }
    }

    for x in 1..<appdata.grid.bounds.width-1 {
        set_tile_base(&appdata.grid, {x + appdata.grid.bounds.x, appdata.grid.bounds.y}, block)
        set_tile_base(&appdata.grid, {x + appdata.grid.bounds.x, appdata.grid.bounds.y+appdata.grid.bounds.height-1}, block)
    }
    for y in 0..<appdata.grid.bounds.height {
        set_tile_base(&appdata.grid, {appdata.grid.bounds.x, appdata.grid.bounds.y + y}, block)
        set_tile_base(&appdata.grid, {appdata.grid.bounds.x+appdata.grid.bounds.width-1, appdata.grid.bounds.y + y}, block)
    }
}

create_entity :: proc(appdata: ^AppData, entity: Entity) -> ^Entity {
    appdata.entities[appdata.entities_count] = entity
    appdata.entities_count += 1
    return &appdata.entities[appdata.entities_count-1]
}

base_theme := editorui.EditorUITheme {
    font_size = 16,
    letter_spacing = 1,
    text_color = ut.Color {192, 192, 192, 240},
    background_color = ut.BLACK,
    highlight_color = ut.Color {255, 0, 0, 255}
}

entity_stub := Entity {}

init_app :: proc(appdata: ^AppData, allocator: mem.Allocator) {
    // memory
    appdata.input_actions_buffer = make([]GameAction, 16)

    appdata.frame_buffer = make([]u8, FRAME_MEMORY_BUFFER_SIZE)
    mem.arena_init(&appdata.frame_allocator, appdata.frame_buffer)
    appdata.frame_mem_alloc = mem.arena_allocator(&appdata.frame_allocator)

    appdata.init_buffer = make([]u8, INIT_MEMORY_BUFFER_SIZE)
    mem.arena_init(&appdata.init_allocator, appdata.init_buffer)
    appdata.init_mem_alloc = mem.arena_allocator(&appdata.init_allocator)

    // clay
    min_memory_size := clay.MinMemorySize()
    memory := make([^]u8, min_memory_size, appdata.init_mem_alloc)
    arena: clay.Arena = clay.CreateArenaWithCapacityAndMemory(uint(min_memory_size), memory)
    game_ui_context := clay.Initialize(arena, {1080, 720}, { handler = error_handler })
    appdata.game_ui_context = game_ui_context
    
    // ===== game initialization =====
    appdata.sprite_sheet = create_first_game_sheet()

    //spawn_land_borders(appdata)
    
    // ===== editor ui
    load_config_file_from_disk(
        &appdata.editor_ui.theme, 
        "theme_settings", 
        appdata.frame_mem_alloc, 
        appdata.init_mem_alloc
    )

    appdata.editor_ui = editorui.create_editorui(&appdata.editor_ui.theme, context.allocator)
    
    load_config_file_from_disk(
        &appdata.editor_settings, 
        "editor_settings", 
        appdata.frame_mem_alloc, 
        appdata.init_mem_alloc
    )
    
    load_config_file_from_disk(
        &appdata.viewport_data, 
        "viewport_settings", 
        appdata.frame_mem_alloc, 
        appdata.init_mem_alloc
    )
    
    load_config_file_from_disk(
        &appdata.fileviewer.configs, 
        "fileviewer_settings", 
        appdata.frame_mem_alloc, 
        appdata.init_mem_alloc
    )

    appdata.editor_settings.selected_entity = entity_stub
    
    rn.init_font_table(&rn.font_table, context.allocator)

    init_fileviewer_data_with_cwd(&appdata.fileviewer, appdata.init_mem_alloc, appdata.frame_mem_alloc)

    appdata.world_mesh = create_world_mesh({20, 20}, PerlinNoiseWorld {
        seed = 138,
        threshold = 0.5,
        origin_offset = {0.0, 0.0},
        shader = rl.LoadShader("shader.vert", "shader.frag"),
    }, appdata.init_mem_alloc)

    appdata.control.load_level = "perlin"
    load_level_data_from_disk(appdata, appdata.control.load_level, appdata.frame_mem_alloc, appdata.init_mem_alloc)

    for &viewport in appdata.viewports {
        // load shadow map initially
        viewport.shadow_map_texture = rl.LoadRenderTexture(auto_cast viewport.screen_rect.width, auto_cast viewport.screen_rect.height)
    }            
}

frequencies: [2]f32 = {0.07, 0.0034}

exit_app :: proc(appdata: ^AppData) { 
    if .SaveLevel in appdata.control.on_exit {
        save_level_data_to_disk(appdata, appdata.control.load_level, appdata.frame_mem_alloc)
    }    

    if .SaveAllConfigs in appdata.control.on_exit {
        save_config_data_to_disk(
            appdata.editor_ui.theme, 
            "theme_settings", 
            appdata.frame_mem_alloc, 
        )

        save_config_data_to_disk(
            appdata.editor_settings, 
            "editor_settings", 
            appdata.frame_mem_alloc, 
        ) 

        save_config_data_to_disk(
            appdata.viewport_data, 
            "viewport_settings", 
            appdata.frame_mem_alloc, 
        ) 

        save_config_data_to_disk(
            appdata.fileviewer.configs, 
            "fileviewer_settings", 
            appdata.frame_mem_alloc, 
        ) 
    }
}
