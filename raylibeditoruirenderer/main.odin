package raylibeditorui

import clay "project:clay-odin"

import ed "project:editor"
import editorui "project:editorui"
import ut "project:utils"
import rl "vendor:raylib"

import "project:graphics_raylib"

import "core:mem"
import "core:strconv"
import "core:strings"
import "core:slice"
import "base:runtime"

FontKey :: struct {
    id: u16,
    size: u16,
}
FontTable :: struct {
    id_paths : [1]cstring,
    fonts: map[FontKey]rl.Font,
}
font_table: FontTable

init_font_table :: proc(font_table: ^FontTable, allocator: mem.Allocator) {
    font_table.fonts = make(map[FontKey]rl.Font, allocator)
    font_table.id_paths[0] = "./assets/fonts/Open_Sans/static/OpenSans-Regular.ttf"
}

get_font :: proc(font_table: ^FontTable, font_id: u16, font_size: u16) -> rl.Font {
    path := font_table.id_paths[font_id]
    key := FontKey{ id = font_id, size = font_size }
    font, ok := font_table.fonts[key]
    if !ok {
        font_table.fonts[key] = rl.LoadFontEx(path, i32(font_size), nil, 0)
        font = font_table.fonts[key]
    }
    return font
}

measure_text :: proc "c" (
    text: clay.StringSlice,
    config: ^clay.TextElementConfig,
    userData: rawptr,
) -> clay.Dimensions {
    context = runtime.default_context()

    s := strings.string_from_ptr(text.chars, auto_cast text.length)
    cs := strings.clone_to_cstring(s, context.temp_allocator)
	font := get_font(&font_table, config.fontId, config.fontSize)

    return {
        width = f32(rl.MeasureTextEx(font, cs, auto_cast config.fontSize, auto_cast config.letterSpacing).x),
        height = f32(config.fontSize),
    }
}

//measure_text :: proc "c" (text: clay.StringSlice, config: ^clay.TextElementConfig, userData: rawptr) -> clay.Dimensions {
//    context = runtime.default_context()
//	line_width: f32 = 0
//
//	font := get_font(&font_table, config.fontId, config.fontSize)
//	text_str := string(text.chars[:text.length])
//
//	for i in 0 ..< len(text_str) {
//		glyph_index := text_str[i] - 32
//
//		glyph := font.glyphs[glyph_index]
//
//		if glyph.advanceX != 0 {
//			line_width += f32(glyph.advanceX)
//		} else {
//			//line_width += font.recs[glyph_index].width + f32(font.glyphs[glyph_index].offsetX)
//		}
//	}
//
//    //if text_str[len(text_str)-1] == ' ' {
//	//	glyph_index := text_str[len(text_str)-1] - 32
//	//	line_width -= font.recs[glyph_index].width
//    //}
//
//	scaleFactor := f32(config.fontSize) / f32(font.baseSize)
//
//	// Note:
//	//   I'd expect this to be `len(text_str) - 1`,
//	//   but that seems to be one letterSpacing too small
//	//   maybe that's a raylib bug, maybe that's Clay?
//	total_spacing := f32(len(text_str)-1) * f32(config.letterSpacing)
//
//	return {width = line_width * scaleFactor + total_spacing, height = f32(config.fontSize)}
//}

clay_raylib_render :: proc(
    editor_ui: ^editorui.EditorUI, 
    elements: clay.ClayArray(clay.RenderCommand), 
    allocator: mem.Allocator, 
    frame_allocator: mem.Allocator, 
    render_game: editorui.GameRenderFunction,
    appdata: rawptr,
    dt: f32,
) {  
    slx := slice.from_ptr(elements.internalArray, auto_cast elements.length)

    for element in slx {
        render_command: clay.RenderCommand = element;
        //fmt.println(render_command.zIndex)

        switch render_command.commandType {
            case .None:
            case .Rectangle:
                color := render_command.renderData.rectangle.backgroundColor
                rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast ut.f32list_to_color(color))
            case .Border:
                //color := render_command.renderData.border.color
                //rl.DrawRectangleLines(auto_cast render_command.boundingBox, clay_to_raylib_color(color))
            case .Text:
                text_command := render_command.renderData.text
                text := text_command.stringContents
                s := strings.string_from_ptr(text.chars, auto_cast text.length)
                cs := strings.clone_to_cstring(s, context.temp_allocator)
                box := render_command.boundingBox

                rl.DrawTextEx(
                    get_font(&font_table, text_command.fontId, text_command.fontSize), 
                    cs, 
                    {auto_cast box.x, auto_cast box.y},
                    auto_cast text_command.fontSize, 
                    auto_cast text_command.letterSpacing, 
                    auto_cast ut.f32list_to_color(auto_cast text_command.textColor)
                )
            case .Custom:
                //fmt.println(render_command.renderData.custom.customData)
                //TODO false
                render_custom_widget(editor_ui, render_command, editor_ui.render_infos, allocator, frame_allocator, render_game, appdata, dt)
            case .ScissorStart:
                rl.BeginScissorMode(
                    i32(render_command.boundingBox.x),
                    i32(render_command.boundingBox.y),
                    i32(render_command.boundingBox.width),
                    i32(render_command.boundingBox.height)
                )
            case .ScissorEnd:
                rl.EndScissorMode()
            case .Image:
                unimplemented()
            case .OverlayColorStart:
                unimplemented()
            case .OverlayColorEnd:
                unimplemented()
        }
    }
}

render_string_dropdown_input :: proc(
    editor_ui: ^editorui.EditorUI,
    render_command: clay.RenderCommand, 
    input_index: ed.InputIndex,
    render_info: editorui.DropdownRenderInfo,
    within: bool,

    readonly: bool,
    selected: u32,
    entry_names: []string,
) {
    if len(entry_names) == 0 { 
        return
    }

    padding := f32(render_info.padding)
    font_size := f32(render_info.font_size)

    mouse_within := ut.position_within_bounds(auto_cast rl.GetMousePosition(), transmute(ut.Bounds(f32))render_command.boundingBox)

    rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_info.back_color)

    active := editorui.custom_is_input(editor_ui.active_id, input_index)
    
    if mouse_within && within && rl.IsMouseButtonPressed(.LEFT) {
        editor_ui.active_id = editorui.custom_input_id(input_index)
    }

    selected_name := entry_names[selected]

    buf: [64]u8
    length := len(selected_name) > 0 ? copy_from_string(buf[:], selected_name) : 0

    buf[length] = '\x00'
    
    length += 1

    if !active {
        rl.DrawTextEx(
            get_font(&font_table, 0, u16(editor_ui.theme.font_size)), 
            strings.unsafe_string_to_cstring(string(buf[:length])),
            {f32(padding + render_command.boundingBox.x),
            f32(render_command.boundingBox.y)},
            f32(font_size),
            f32(editor_ui.theme.letter_spacing),
            auto_cast render_info.text_color,
        )
    }
}

render_string_dropdown_floating_menu :: proc(
    editor_ui: ^editorui.EditorUI,
    render_command: clay.RenderCommand, 
    input_index: ed.InputIndex,
    render_info: editorui.DropdownRenderInfo,
    within: bool,

    readonly: bool,
    selected: u32,
    entry_names: []string,
) -> (select: u32) {
    select = max(u32)

    if len(entry_names) == 0 { 
        return
    }

    padding := f32(render_info.padding)
    gap := f32(render_info.gap)
    font_size := f32(render_info.font_size)

    input_bounds := ut.Bounds(f32) {
        x = render_command.boundingBox.x,
        y = render_command.boundingBox.y,
        width = render_command.boundingBox.width,
        height = font_size,
    }

    mouse_within := ut.position_within_bounds(auto_cast rl.GetMousePosition(), transmute(ut.Bounds(f32))render_command.boundingBox)
    active := editorui.custom_is_input(editor_ui.active_id, input_index)

    rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_info.back_color)
    
    if !mouse_within && rl.IsMouseButtonPressed(.LEFT) && active {
        editor_ui.active_id = editorui.custom_input_id(max(ed.InputIndex))
    }
    
    rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_info.back_color)

    rl.DrawRectangleLinesEx(auto_cast render_command.boundingBox, 1, auto_cast auto_cast render_info.outline_color)
    rl.DrawRectangleLinesEx(transmute(rl.Rectangle)input_bounds, 1, auto_cast render_info.border_color)

    for i in 0..<len(entry_names) {
        name := entry_names[i]
        offset := f32(i+1) * (gap + font_size)

        buf: [64]u8
        length := copy_from_string(buf[:], name)
        buf[length] = '\x00'
        length += 1

        bounds := ut.Bounds(f32) {
            x = render_command.boundingBox.x,
            y = render_command.boundingBox.y + offset + f32(render_info.inner_padding)-f32(render_info.gap)/2,
            width = render_command.boundingBox.width,
            height = f32(render_info.font_size)+f32(render_info.gap),
        }

        if ut.position_within_bounds(auto_cast rl.GetMousePosition(), bounds) {
            rl.DrawRectangleRec(transmute(rl.Rectangle)bounds, auto_cast ut.change_opacity(ut.get_contrasting_color(render_info.back_color), 20))

            if rl.IsMouseButtonDown(.LEFT) {
                select = u32(i)
                editor_ui.active_id = editorui.custom_input_id(max(ed.InputIndex))
            }
        }

        rl.DrawTextEx(
            get_font(&font_table, 0, u16(render_info.font_size)), 
            strings.unsafe_string_to_cstring(string(buf[:length])),
            { f32(padding + render_command.boundingBox.x), f32(render_command.boundingBox.y + offset + f32(render_info.inner_padding)) },
            f32(font_size),
            f32(render_info.letter_spacing),
            auto_cast render_info.text_color,
        )
    }

    selected_name := entry_names[selected]
    buf: [64]u8
    length := copy_from_string(buf[:], selected_name)
    buf[length] = '\x00'
    length += 1

    rl.DrawTextEx(
        get_font(&font_table, 0, u16(render_info.font_size)), 
        strings.unsafe_string_to_cstring(string(buf[:length])),
        {f32(padding + render_command.boundingBox.x),
        f32(render_command.boundingBox.y)},
        f32(font_size),
        f32(editor_ui.theme.letter_spacing),
        auto_cast render_info.text_color,
    )
    
    return select
}

render_dropdown_floating_menu :: proc(
    editor_ui: ^editorui.EditorUI,
    render_command: clay.RenderCommand, 
    dropdown_input: ed.Dropdown($T), 
    input_index: ed.InputIndex,
    render_info: editorui.DropdownRenderInfo,
    within: bool,
) {
    padding := f32(render_info.padding)
    gap := f32(render_info.gap)
    font_size := f32(render_info.font_size)

    input_bounds := ut.Bounds(f32) {
        x = render_command.boundingBox.x,
        y = render_command.boundingBox.y,
        width = render_command.boundingBox.width,
        height = font_size,
    }

    mouse_within := ut.position_within_bounds(auto_cast rl.GetMousePosition(), transmute(ut.Bounds(f32))render_command.boundingBox)
    active := editorui.custom_is_input(editor_ui.active_id, input_index)

    rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_info.back_color)
    
    if !mouse_within && rl.IsMouseButtonPressed(.LEFT) && active {
        editor_ui.active_id = editorui.custom_input_id(max(ed.InputIndex))
    }
    
    rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_info.back_color)

    rl.DrawRectangleLinesEx(auto_cast render_command.boundingBox, 1, auto_cast auto_cast render_info.outline_color)
    rl.DrawRectangleLinesEx(transmute(rl.Rectangle)input_bounds, 1, auto_cast render_info.border_color)

    for i in 0..<len(dropdown_input.enum_names) {
        name := dropdown_input.enum_names[i]
        value := dropdown_input.enum_values[i]
        offset := f32(i+1) * (gap + font_size)

        buf: [64]u8
        length := copy_from_string(buf[:], name)
        buf[length] = '\x00'
        length += 1

        bounds := ut.Bounds(f32) {
            x = render_command.boundingBox.x,
            y = render_command.boundingBox.y + offset + f32(render_info.inner_padding)-f32(render_info.gap)/2,
            width = render_command.boundingBox.width,
            height = f32(render_info.font_size)+f32(render_info.gap),
        }

        if ut.position_within_bounds(auto_cast rl.GetMousePosition(), bounds) {
            rl.DrawRectangleRec(transmute(rl.Rectangle)bounds, auto_cast ut.change_opacity(ut.get_contrasting_color(render_info.back_color), 20))

            if rl.IsMouseButtonDown(.LEFT) {
                dropdown_input.current^ = T(value)
                editor_ui.active_id = editorui.custom_input_id(max(ed.InputIndex))
            }
        }

        rl.DrawTextEx(
            get_font(&font_table, 0, u16(render_info.font_size)), 
            strings.unsafe_string_to_cstring(string(buf[:length])),
            { f32(padding + render_command.boundingBox.x), f32(render_command.boundingBox.y + offset + f32(render_info.inner_padding)) },
            f32(font_size),
            f32(render_info.letter_spacing),
            auto_cast render_info.text_color,
        )
    }

    selected_name := dropdown_input.enum_names[dropdown_input.current^]
    buf: [64]u8
    length := copy_from_string(buf[:], selected_name)
    buf[length] = '\x00'
    length += 1

    rl.DrawTextEx(
        get_font(&font_table, 0, u16(render_info.font_size)), 
        strings.unsafe_string_to_cstring(string(buf[:length])),
        {f32(padding + render_command.boundingBox.x),
        f32(render_command.boundingBox.y)},
        f32(font_size),
        f32(editor_ui.theme.letter_spacing),
        auto_cast render_info.text_color,
    )
}

render_dropdown_input :: proc(
    editor_ui: ^editorui.EditorUI,
    render_command: clay.RenderCommand, 
    dropdown_input: ed.Dropdown($T), 
    input_index: ed.InputIndex,
    render_info: editorui.DropdownRenderInfo,
    within: bool,
) {
    padding := f32(render_info.padding)
    font_size := f32(render_info.font_size)

    mouse_within := ut.position_within_bounds(auto_cast rl.GetMousePosition(), transmute(ut.Bounds(f32))render_command.boundingBox)

    rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_info.back_color)

    active := editorui.custom_is_input(editor_ui.active_id, input_index)
    
    if mouse_within && within && rl.IsMouseButtonPressed(.LEFT) {
        editor_ui.active_id = editorui.custom_input_id(input_index)
    }

    selected_name := dropdown_input.enum_names[dropdown_input.current^]

    buf: [64]u8
    length := len(selected_name) > 0 ? copy_from_string(buf[:], selected_name) : 0

    buf[length] = '\x00'
    
    length += 1

    if !active {
        rl.DrawTextEx(
            get_font(&font_table, 0, u16(editor_ui.theme.font_size)), 
            strings.unsafe_string_to_cstring(string(buf[:length])),
            {f32(padding + render_command.boundingBox.x),
            f32(render_command.boundingBox.y)},
            f32(font_size),
            f32(editor_ui.theme.letter_spacing),
            auto_cast render_info.text_color,
        )
    }
}

render_multi_dropdown_floating_menu :: proc(
    ui: ^editorui.ActiveInfo,
    render_command: clay.RenderCommand, 
    dropdown_input: ed.MultiDropdown, 
    input_index: ed.InputIndex,
    render_info: editorui.DropdownRenderInfo,
    frame_allocator: mem.Allocator,
    within: bool,
) {
    if !editorui.custom_is_input(ui.active_id, input_index) {
        return
    }

    padding := f32(render_info.padding)
    gap := f32(render_info.gap)
    font_size := f32(render_info.font_size)

    input_bounds := ut.Bounds(f32) {
        x = render_command.boundingBox.x,
        y = render_command.boundingBox.y,
        width = render_command.boundingBox.width,
        height = font_size,
    }

    mouse_within := ut.position_within_bounds(auto_cast rl.GetMousePosition(), transmute(ut.Bounds(f32))render_command.boundingBox)

    if !mouse_within && rl.IsMouseButtonPressed(.LEFT) {
        ui.active_id = editorui.custom_input_id(max(ed.InputIndex))
    }

    floating_box := rl.Rectangle {
        x = render_command.boundingBox.x,
        y = render_command.boundingBox.y + font_size,
        width = render_command.boundingBox.width,
        height = render_command.boundingBox.height - font_size,
    }
    
    rl.DrawRectangleRec(floating_box, auto_cast render_info.back_color)

    rl.DrawRectangleLinesEx(floating_box, 1, auto_cast auto_cast render_info.outline_color)
    rl.DrawRectangleLinesEx(transmute(rl.Rectangle)input_bounds, 1, auto_cast render_info.border_color)

    i := 0
    count := 0
    for {
        multi_dropdown := ui.active_data.(editorui.MultiDropdown)
        search_str := transmute(string)multi_dropdown.text.buf[0:multi_dropdown.text.buf_len]
        name, next_i, ok := editorui.iterate_dropdown_entries(i, dropdown_input, search_str, frame_allocator)

        if !ok {
            break
        }

        bit_index := u32(i) + dropdown_input.lower

        if bit_index > dropdown_input.upper {
            break
        }
        
        value := ut.get_bit(dropdown_input.current, bit_index)
        // based on i which is not the actual 'position' in the list
        offset := f32(count+1) * (gap + font_size)

        buf: [64]u8
        length := copy_from_string(buf[:], name)
        buf[length] = '\x00'
        length += 1

        bounds := ut.Bounds(f32) {
            x = render_command.boundingBox.x,
            y = render_command.boundingBox.y + offset + f32(render_info.inner_padding)-f32(render_info.gap)/2,
            width = render_command.boundingBox.width,
            height = f32(render_info.font_size)+f32(render_info.gap),
        }

        {
            toggle_size := f32(10)
            padding := (bounds.height - toggle_size) / 2

            rect := rl.Rectangle {
                x = bounds.x + bounds.width - toggle_size - padding,
                y = bounds.y + padding,
                width = toggle_size,
                height = toggle_size,
            }

            if value {
                rl.DrawRectangleRec(rect, auto_cast ut.get_contrasting_color(render_info.back_color))
            } else {
                rl.DrawRectangleRec(rect, auto_cast ut.change_opacity(ut.get_contrasting_color(render_info.back_color), 20))
            }
        }

        if ut.position_within_bounds(auto_cast rl.GetMousePosition(), bounds) {
            rl.DrawRectangleRec(transmute(rl.Rectangle)bounds, auto_cast ut.change_opacity(ut.get_contrasting_color(render_info.back_color), 20))

            if rl.IsMouseButtonPressed(.LEFT) {
                ut.set_bit(dropdown_input.current, bit_index, !value)
            }
        }

        rl.DrawTextEx(
            get_font(&font_table, 0, u16(render_info.font_size)), 
            strings.unsafe_string_to_cstring(string(buf[:length])),
            { f32(padding + render_command.boundingBox.x), f32(render_command.boundingBox.y + offset + f32(render_info.inner_padding)) },
            f32(font_size),
            f32(render_info.letter_spacing),
            auto_cast render_info.text_color,
        )

        i = next_i
        count += 1
    }
}

render_multi_dropdown_input :: proc(
    ui: ^editorui.ActiveInfo,
    render_command: clay.RenderCommand, 
    dropdown_input: ed.MultiDropdown, 
    input_index: ed.InputIndex,
    render_info: editorui.DropdownRenderInfo,
    text_render_info: editorui.TextInputRenderInfo,
    allocator: mem.Allocator,
    frame_allocator: mem.Allocator,
    within: bool,
) {
    id := editorui.CustomId {
        type = .DropdownTextInput,
        value = {
            input_index = input_index,
        }
    }
    
    active := editorui.custom_input_id(input_index) == ui.active_id
    text_data: ^editorui.TextInput

    if active {
        multi_dropdown := &ui.active_data.(editorui.MultiDropdown)
        text_data = &multi_dropdown.text
    } else {
        empty: editorui.TextInput
        text_data = &empty
    }
    
    focus, commit := render_text_input(
        text_data,
        active,
        transmute(ut.Bounds(f32))render_command.boundingBox, 
        "", "", 
        text_render_info, 
        allocator,
        frame_allocator,
        within,
        dropdown_input.readonly,
    )

    if focus {
        ui.active_id = editorui.custom_input_id(input_index)
        ui.active_data = editorui.MultiDropdown {
            text = text_data^,
            selected = 0,
        }
    }
}

render_custom_widget :: proc(
    editor_ui: ^editorui.EditorUI, 
    render_command: clay.RenderCommand, 
    render_infos: editorui.RenderInfos, 
    allocator: mem.Allocator, 
    frame_allocator: mem.Allocator, 
    render_game: editorui.GameRenderFunction,
    appdata: rawptr,
    dt: f32
) {
    custom_id := transmute(editorui.CustomId)render_command.renderData.custom.customData

    #partial switch custom_id.type {
    case .DropdownTextInput:
        unreachable()
    case .Null:
        unreachable()
    case .Button:
        //render_command.boundingBox
    case .Gameview:
        if clay.UI()({ 
            layout = {
                sizing = {
                    width = clay.SizingFixed(render_command.boundingBox.width),
                    height = clay.SizingFixed(render_command.boundingBox.height),
                }
            },
            floating = {
                attachTo = .Root,
                offset = { 
                    render_command.boundingBox.x,
                    render_command.boundingBox.y,
                },
            },
            clip = {
                horizontal = true,
                vertical = true,
            }
        }) {
            render_game(appdata, transmute(ut.Bounds(f32))render_command.boundingBox, custom_id.value.gameview_id)
            clay.SetCurrentContext(editor_ui.editor_context)
        }
    case .DropdownFloatingMenu:
        input_index: ed.InputIndex = custom_id.value.input_index
        input := editor_ui.panel_pool.inputs[input_index]
        
        clay_id := clay.ID("widget-dropdown", auto_cast input_index)
        within := clay.PointerOver(clay_id)

        #partial switch input_data in input {
        case ed.Dropdown(u8):
            render_dropdown_floating_menu(editor_ui, render_command, input_data, input_index, render_infos.dropdown, within)
        case ed.Dropdown(u16):
            render_dropdown_floating_menu(editor_ui, render_command, input_data, input_index, render_infos.dropdown, within)
        case ed.Dropdown(u32):
            render_dropdown_floating_menu(editor_ui, render_command, input_data, input_index, render_infos.dropdown, within)
        case ed.Dropdown(u64):
            render_dropdown_floating_menu(editor_ui, render_command, input_data, input_index, render_infos.dropdown, within)
        case ed.MultiDropdown:
            render_multi_dropdown_floating_menu(editor_ui, render_command, input_data, input_index, render_infos.dropdown, frame_allocator, within)
        case ed.StringDropdown:
            select := render_string_dropdown_floating_menu(editor_ui, render_command, input_index, render_infos.dropdown, within, input_data.readonly, input_data.selected^, input_data.values^)
            if select != max(u32) {
                input_data.selected^ = select
            }
        case:
            unreachable()
        }
    case .InputIndex:
        input_index: ed.InputIndex = custom_id.value.input_index

        input := editor_ui.panel_pool.inputs[input_index]

        clay_id := clay.ID("widget", auto_cast input_index)
        within := clay.PointerOver(clay_id)

        switch input_data in input {
        case ed.EnumButtonStrip:
            unimplemented()
        case ed.StringDropdown:
            render_string_dropdown_input(editor_ui, render_command, input_index, render_infos.dropdown, within, input_data.readonly, input_data.selected^, input_data.values^)
        case ed.MultiDropdown:
            render_multi_dropdown_input(&editor_ui.active, render_command, input_data, input_index, render_infos.dropdown, render_infos.text, allocator, frame_allocator, within)
        case ed.Dropdown(u8):
            render_dropdown_input(editor_ui, render_command, input_data, input_index, render_infos.dropdown, within)
        case ed.Dropdown(u16):
            render_dropdown_input(editor_ui, render_command, input_data, input_index, render_infos.dropdown, within)
        case ed.Dropdown(u32):
            render_dropdown_input(editor_ui, render_command, input_data, input_index, render_infos.dropdown, within)
        case ed.Dropdown(u64):
            render_dropdown_input(editor_ui, render_command, input_data, input_index, render_infos.dropdown, within)
        case ed.Toggle:
            within_bounds := ut.position_within_bounds(rl.GetMousePosition(), transmute(ut.Bounds(f32))render_command.boundingBox)
            if within && within_bounds && rl.IsMouseButtonPressed(.LEFT) {
                input_data.current^ = !input_data.current^
            }
            if input_data.current^ {
                rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_infos.toggle.true_color)
            } else {
                rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_infos.toggle.false_color)
            }
        case ed.TextInputString:
            active := editorui.custom_is_input(editor_ui.active_id, input_index)
            t := editorui.TextInput {} 
            text_input := &t

            if active {
                text_input = &editor_ui.active_data.(editorui.TextInput)
            }

            focus, commit := render_text_input(
                text_input,
                active,
                transmute(ut.Bounds(f32))render_command.boundingBox, 
                "", input_data.text^, 
                editor_ui.render_infos.text, 
                allocator,
                frame_allocator,
                within,
                input_data.readonly
            )

            if focus {
                editor_ui.active_id = editorui.custom_input_id(input_index)
                editor_ui.active_data = text_input^ 
            }
            
            if commit {
                editor_ui.active_id = editorui.custom_input_id(max(ed.InputIndex))
                input_data.text^ = string(text_input.buf[0:text_input.buf_len])
            }
        case ed.NumberInput(f64):
            render_number_input(editor_ui, render_command, input_data, input_index, render_infos.slider, render_infos.text, allocator, frame_allocator, within)
        case ed.NumberInput(i32):
            render_number_input(editor_ui, render_command, input_data, input_index, render_infos.slider, render_infos.text, allocator, frame_allocator, within)
        case ed.NumberInput(u8):
            render_number_input(editor_ui, render_command, input_data, input_index, render_infos.slider, render_infos.text, allocator, frame_allocator, within)
        case ed.NumberInput(f32):
            render_number_input(editor_ui, render_command, input_data, input_index, render_infos.slider, render_infos.text, allocator, frame_allocator, within)
        case ed.NumberInput(u64):
            render_number_input(editor_ui, render_command, input_data, input_index, render_infos.slider, render_infos.text, allocator, frame_allocator, within)
        case ed.NumberInput(u32):
            render_number_input(editor_ui, render_command, input_data, input_index, render_infos.slider, render_infos.text, allocator, frame_allocator, within)
        }
    }
}

TextInputType :: union {
    ed.TextInputString,
    ed.NumberInput,
}

render_text_input :: proc(
    active_data: ^editorui.TextInput,
    active: bool,

    bounding_box: ut.Bounds(f32),

    placeholder: string,
    text: string,

    render_info: editorui.TextInputRenderInfo,

    allocator: mem.Allocator,
    frame_allocator: mem.Allocator,

    within: bool,
    readonly: bool,
) -> (focus: bool, commit: bool) {
    mouse_within := ut.position_within_bounds(auto_cast rl.GetMousePosition(), auto_cast bounding_box)
    rl.DrawRectangleRec(transmute(rl.Rectangle)bounding_box, auto_cast render_info.back_color)
    padding := f32(render_info.padding)

    if active {
        rl.DrawRectangleLinesEx(transmute(rl.Rectangle)bounding_box, 1, auto_cast render_info.border_color)
    }

    if mouse_within && within && rl.IsMouseButtonPressed(.LEFT) {
        // TODO: decide how this gets freed properly
        if !readonly {
            new_active_data := editorui.TextInput{
                buf = make([]u8, 32),
                buf_len = 1,
            }

            prev_str := text

            copy_from_string(new_active_data.buf, prev_str)
            new_active_data.buf_len = u8(len(prev_str))

            if new_active_data.buf_len == 0 || new_active_data.buf[new_active_data.buf_len-1] != '\x00' {
                new_active_data.buf[new_active_data.buf_len] = '\x00'
                new_active_data.buf_len += 1
            }

            active_data^ = new_active_data
        }
        focus = true
    }

    //TODOs: 
    // - retrigger delete on backspace hold
    // - proper caret position
    // - undo/(redo??)
    if active && !readonly {
        ctrl := rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL)

        if !ctrl {
            char := u8(rl.GetCharPressed())

            for char != 0 && active_data.buf_len < u8(len(active_data.buf)-1) {

                active_data.buf[active_data.buf_len-1] = char

                active_data.buf_len += 1

                active_data.buf[active_data.buf_len-1] = '\x00'

                char = u8(rl.GetCharPressed())
            }

        }

        key := rl.GetKeyPressed()

        for key != rl.KeyboardKey.KEY_NULL {
            #partial switch key {
            case .BACKSPACE:
                if ctrl {
                    i := active_data.buf_len-1
                    for active_data.buf[i] != ' ' && i != 0 {
                        i -= 1
                    }
                    active_data.buf_len = i+1
                    active_data.buf[active_data.buf_len-1] = '\x00'
                } else {
                    if active_data.buf_len > 1 {
                        active_data.buf_len -= 1
                        active_data.buf[active_data.buf_len-1] = '\x00'
                    }
                }
            case .V:
                if ctrl {
                    clipboard_string := string(rl.GetClipboardText())
                    copy_from_string(active_data.buf[active_data.buf_len-1:], clipboard_string)
                    active_data.buf_len += u8(len(clipboard_string))
                    active_data.buf[active_data.buf_len-1] = '\x00'
                }
            case .ENTER:
                commit = true
            }
            
            key = rl.GetKeyPressed()
        }
    }

    if (rl.IsKeyPressed(.ESCAPE) || rl.IsMouseButtonPressed(.LEFT) && !mouse_within) && active {
        commit = true
    }
    
    empty := text == ""
    render_string: cstring
    text_color: ut.Color

    if active && !readonly {
        text_cstring := strings.clone_to_cstring(string(active_data.buf[:active_data.buf_len]), frame_allocator)
        render_string = text_cstring
        text_color = render_info.text_color
    } else if empty {
        placeholder := strings.clone_to_cstring(placeholder, frame_allocator)
        render_string = placeholder 
        text_color = render_info.placeholder_text_color
    } else {
        text_cstring := strings.clone_to_cstring(text, frame_allocator)
        render_string = text_cstring
        text_color = render_info.text_color
    }
    
    font := get_font(&font_table, 0, u16(render_info.font_size))
    text_width: i32 = auto_cast rl.MeasureTextEx(font, render_string, f32(render_info.font_size), f32(render_info.letter_spacing)).x

    if active && !readonly {
        rl.DrawRectangle(
            i32(padding+bounding_box.x)+text_width, 
            i32(bounding_box.y+padding), 
            i32(render_info.caret_width),
            i32(bounding_box.height-padding*2),
            auto_cast render_info.caret_color,
        )
    }

    rl.DrawTextEx(
        font, 
        render_string, 
        {f32(padding + bounding_box.x), 
        f32(bounding_box.y)}, 
        f32(render_info.font_size), 
        f32(render_info.letter_spacing), 
        auto_cast text_color
    )

    return focus, commit
}

scale_down_font_size :: proc(size: u16) -> u16 {
    return u16(f32(size) / 1.2)
}

render_number_input :: proc(
    editor_ui: ^editorui.EditorUI,
    render_command: clay.RenderCommand, 
    number_input: ed.NumberInput($T), 
    input_index: ed.InputIndex,
    render_info: editorui.SliderRenderInfo,
    text_render_info: editorui.TextInputRenderInfo,
    allocator: mem.Allocator,
    frame_allocator: mem.Allocator,
    within: bool,
) {
    handle_size := f32(render_info.handle_size)
    bar_padding_x := f32(render_info.bar_padding_x)
    bar_height := f32(render_info.bar_height)

    fmt_number :: proc(buf: []u8, num: $T) -> cstring {
        type_info := type_info_of(T)

        #partial switch v in type_info.variant {
        case runtime.Type_Info_Float:
            buf_len := len(strconv.write_float(buf[:], cast(f64)num, 'f', 2, type_info.size*8))
            buf[buf_len] = '\x00'
            buf_len += 1
            return strings.unsafe_string_to_cstring(string(buf[0:buf_len]))
        case runtime.Type_Info_Integer:
            buf_len := len(strconv.write_int(buf[:], i64(num), 10))
            buf[buf_len] = '\x00'
            buf_len += 1
            return strings.unsafe_string_to_cstring(string(buf[0:buf_len]))
        case:
            assert(false, message = "fmt_number requires number")
        }

        unreachable()
    }

    parse_number :: proc($T: typeid, numstr: string) -> (T, bool) {
        type_info := type_info_of(T)

        #partial switch v in type_info.variant {
        case runtime.Type_Info_Float:
            val, ok := strconv.parse_f64(numstr)
            return T(val), ok
        case runtime.Type_Info_Integer:
            val, ok := strconv.parse_i64(numstr)
            return T(val), ok
        case:
            assert(false, message = "parse_number requires number")
        }

        unreachable()
    }

    switch number_input.type {
        case .Slider:
            mouse_within := ut.position_within_bounds(auto_cast rl.GetMousePosition(), transmute(ut.Bounds(f32))render_command.boundingBox)
            active := editorui.custom_is_input(editor_ui.active_id, input_index)

            if mouse_within && within && rl.IsMouseButtonPressed(.LEFT) {
                editor_ui.active_id = editorui.custom_input_id(input_index)
            }

            rl.DrawRectangleRec(auto_cast render_command.boundingBox, auto_cast render_info.back_color)

            vertical_padding_1 := f32(render_info.font_size)/2-bar_height/2
            
            mouse_ratio_x := (rl.GetMousePosition().x - (render_command.boundingBox.x+bar_padding_x) - handle_size/2) / (f32(render_command.boundingBox.width) - bar_padding_x*2 - handle_size)
            mouse_ratio_x = max(0.0, min(1.0, mouse_ratio_x))
            
            rl.DrawRectangleRec(rl.Rectangle {
                x = render_command.boundingBox.x+bar_padding_x,
                y = render_command.boundingBox.y+vertical_padding_1,
                width = f32(render_command.boundingBox.width) - bar_padding_x*2,
                height = bar_height,
            }, auto_cast render_info.bar_color)

            range := f32(number_input.max - number_input.min)
            value := f32(number_input.current^ - number_input.min)
            ratio := value / range
            handle_region := render_command.boundingBox.width-bar_padding_x*2-handle_size
            
            if active && rl.IsMouseButtonReleased(.LEFT) {
                editor_ui.active_id = editorui.custom_input_id(max(ed.InputIndex))
                number_input.current^ = auto_cast ((range * mouse_ratio_x)+f32(number_input.min))
            }

            vertical_padding_2 := f32(render_info.font_size)/2-f32(handle_size/2)

            if !active {
                mouse_ratio_x = ratio
            }

            rl.DrawRectangleRec(rl.Rectangle {
                x = render_command.boundingBox.x+bar_padding_x+mouse_ratio_x*handle_region,
                y = render_command.boundingBox.y+vertical_padding_2,
                width = handle_size,
                height = handle_size,
            }, auto_cast render_info.handle_color)
             
            min_text_buf: [16]u8
            min_text_cstring: cstring = fmt_number(min_text_buf[:], number_input.min)
            
            scaled_size: f32 = auto_cast scale_down_font_size(auto_cast editor_ui.theme.font_size)

            min_text_x := f32(render_command.boundingBox.x+bar_padding_x)

            font := get_font(&font_table, 0, u16(scaled_size))
            
            min_text_width: i32 = auto_cast rl.MeasureTextEx(font, min_text_cstring, f32(scaled_size), f32(editor_ui.theme.letter_spacing)).x
            
            rl.DrawTextEx(
                font,
                min_text_cstring, 
                {auto_cast min_text_x, auto_cast (render_command.boundingBox.y+f32(render_info.font_size))},
                auto_cast scaled_size,
                f32(editor_ui.theme.letter_spacing),
                auto_cast render_info.text_color
            )

            max_text_buf: [16]u8
            max_text_cstring: cstring = fmt_number(max_text_buf[:], number_input.max)
            
            max_text_width: i32 = auto_cast rl.MeasureTextEx(font, max_text_cstring, f32(scaled_size), f32(editor_ui.theme.letter_spacing)).x

            max_text_x := f32(render_command.boundingBox.x+render_command.boundingBox.width-f32(bar_padding_x)-f32(max_text_width))
 
            rl.DrawTextEx(
                get_font(&font_table, 0, u16(scaled_size)),
                max_text_cstring, 
                {auto_cast max_text_x, auto_cast (render_command.boundingBox.y+f32(render_info.font_size))},
                scaled_size, 
                f32(editor_ui.theme.letter_spacing),
                auto_cast render_info.text_color
            )

            current := ((range * mouse_ratio_x)+f32(number_input.min))
            
            text_buf: [16]u8
            text_cstring := fmt_number(text_buf[:], T(current))
            
            text_width: i32 = auto_cast rl.MeasureTextEx(font, text_cstring, f32(scaled_size), f32(editor_ui.theme.letter_spacing)).x

            text_x: i32 = i32(render_command.boundingBox.x+f32(bar_padding_x)+mouse_ratio_x*handle_region-f32(text_width)/2+f32(handle_size)/2)
            
            rl.DrawTextEx(
                get_font(&font_table, 0, u16(scaled_size)),
                text_cstring, 
                {
                    f32(min(i32(max_text_x)-i32(bar_padding_x)-max_text_width, max(i32(min_text_x)+i32(bar_padding_x)+min_text_width, text_x))),
                    auto_cast (render_command.boundingBox.y+f32(render_info.font_size))
                },
                scaled_size,
                f32(editor_ui.theme.letter_spacing),
                auto_cast render_info.handle_color
            )
        case .Text:
            buf: [32]u8
            str := fmt_number(buf[:], number_input.current^)
            id := editorui.custom_input_id(input_index)
            active := editor_ui.active_id == id
            text_input := active ? &editor_ui.active_data.(editorui.TextInput) : &editorui.TextInput{}
            
            focus, commit := render_text_input(
                text_input,
                active,
                transmute(ut.Bounds(f32))render_command.boundingBox, 
                number_input.placeholder,
                string(str),
                text_render_info,
                allocator,
                frame_allocator,
                within,
                number_input.readonly,
            )

            if focus {
                editor_ui.active_id = id
                editor_ui.active_data = text_input^
            }

            if commit {
                editor_ui.active_id = editorui.custom_input_id(max(ed.InputIndex))

                if !number_input.readonly {
                    commit_string := transmute(string)text_input.buf[0:text_input.buf_len]

                    editor_ui.active_id = editorui.custom_input_id(max(ed.InputIndex))

                    parse_str := commit_string
                    if commit_string[len(commit_string)-1] == '\x00' {
                        parse_str = commit_string[:len(commit_string)-1]
                    }

                    val, ok := parse_number(T, parse_str)

                    if ok {
                        number_input.current^ = val
                    }
                }
            }
    }
}

draw_editor_immediate_from_layout :: proc(
    data: ^RaylibEditorRendererData,
    params: editorui.DrawEditorParams,
) {
    mouse_position := rl.GetMousePosition()
    mouse_down := rl.IsMouseButtonDown(.LEFT)

    rl.ClearBackground(auto_cast params.editor_ui.theme.background_color)
    clay.SetMeasureTextFunction(measure_text, nil)
    clay.SetCurrentContext(params.editor_ui.editor_context)
    clay.SetPointerState(mouse_position, mouse_down)
    clay.SetLayoutDimensions({auto_cast rl.GetScreenWidth(), auto_cast rl.GetScreenHeight()})
    clay.UpdateScrollContainers(false, rl.GetMouseWheelMoveV().yy*10, rl.GetFrameTime())

    layout := params.layout_fn(params.editor_ui, params.appdata, params.dt)
    
    clay_raylib_render(params.editor_ui, layout, context.allocator, context.temp_allocator, params.game_render_fn, params.appdata, params.dt)
}

should_close_app :: proc(data: ^RaylibEditorRendererData, editor_ui: ^editorui.EditorUI) -> bool {
    return rl.WindowShouldClose() || editor_ui.control_panel.state == .Close
}

RaylibEditorRendererData :: struct {}

init :: proc(data: ^RaylibEditorRendererData) {
}

get_interface :: proc() -> editorui.InterfaceUIRenderer(RaylibEditorRendererData) {
    return {
        draw_editor = draw_editor_immediate_from_layout,
        implementation_data = nil,
        init = init,
        should_close = should_close_app,
    }
}
