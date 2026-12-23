package ui_retained

import runtime from "base:runtime"
import strings from "std:strings"
import imgui from "vendor:imgui"

/*
 * How nodes look. A theme names colours (tokens) and has rules: a style for the nodes of a kind, a class, a state, or
 * any of them together. A node's look is every rule that fits it, in the theme's order, a later rule's fields over an
 * earlier one's; so the order written is the order applied, and nothing comes from a node's parent.
 */

/** A colour: a theme's token by its name, or one of its own. */
Paint :: struct {
    /** The token's name; empty for colour itself. */
    token : string,
    /** The colour, as imgui.im_col32 makes it, when token is empty. */
    colour : u32,
}

/** The colour a theme calls name, which must last as long as the theme, as a constant does. */
token :: fn(name #escaping : string) -> Paint {
    return Paint.{token = name}
}

/** A colour of 8-bit channels, not premultiplied; alpha 0 draws nothing. */
rgba :: fn(r : u32, g : u32, b : u32, a : u32 = 255) -> Paint {
    return Paint.{colour = imgui.im_col32(r, g, b, a)}
}

/** What a rule sets; a null field leaves what the rules before it set. Lengths are in pixels, at a scale of 1. */
Style :: struct {
    /** What a node's rectangle is filled with. */
    background : Paint?,
    /** Its border's colour. */
    border : Paint?,
    /** Its text's colour, and a check mark's. */
    text : Paint?,
    /**
     * The name of an image drawn over its background and under its border, stretched to its rectangle as Image.edges
     * says; empty for none.
     */
    image : string?,
    /** What the colours of its images are times: that one, an Image's own and a Button's icon. White at first. */
    tint : Paint?,
    /** How much of it, and what's in it, is seen: 1 for all, as at first, 0 for none. It's clicked all the same. */
    opacity : f32?,
    /**
     * Its size as it's drawn, times this, about its middle, what's in it along with it. This, turn and the moves lay
     * nothing out, nor move where it's clicked (motion.hsc), so a rule for states may have them.
     */
    zoom : f32?,
    /** Turned as it's drawn, clockwise, in degrees. */
    turn : f32?,
    /** Moved right as it's drawn. */
    move_x : f32?,
    /** Moved down as it's drawn. */
    move_y : f32?,
    /**
     * How long it takes to change to this look, in seconds, as its states or its class do: its colours,
     * corner, border_width, opacity, zoom, turn and moves. 0, as at first, for at once.
     */
    time : f32?,
    /** How it changes to it. */
    ease : Ease?,
    /** Its corners' radius. */
    corner : f32?,
    /** Its border's thickness. */
    border_width : f32?,
    /** Room inside its edges, left and right. Not in a rule for states: a state never moves anything. */
    padding_x : f32?,
    /** Room inside its edges, top and bottom. Not in a rule for states. */
    padding_y : f32?,
    /** Room between its children. Not in a rule for states. */
    gap : f32?,
    /**
     * Its text's size, in pixels, which ImGui's own scales (style.font_scale_main and font_scale_dpi) don't change; 0
     * for ImGui's current size, which they're already in. Not in a rule for states.
     */
    text_size : f32?,
    /** Its text's font, from the context's atlas; it must outlive the theme's use. Not in a rule for states. */
    font : ptr[mut imgui.ImFont]?,
}

/** What a node's in, for rules: several at once, as a held button's hovered too. */
States :: distinct alias u32

States_None : States : 0
/** A checkbox that's checked. */
States_Checked : States : 1 << 0
/** The one the keyboard acts on. */
States_Focused : States : 1 << 1
/** The pointer's over it. */
States_Hovered : States : 1 << 2
/** It's pressed. */
States_Held : States : 1 << 3
/** It can't be used: disabled itself, inside a node that is, or bound to an action that can't run now. */
States_Disabled : States : 1 << 4
/**
 * It's just been shown, or added: what it changes from as it appears, over its look's time. A menu that fades in has a
 * time, and an opacity of 0 for this.
 */
States_Appearing : States : 1 << 5
/**
 * It's been hidden, and is on its way to not being shown: what it changes to, over that look's time. Until it's there
 * it keeps its room, but can't be used. One that's removed is gone at once, as is a window.
 */
States_Leaving : States : 1 << 6
/**
 * It's being dragged: this is its place, not the copy that's at the pointer, which is drawn as this has it but whole.
 */
States_Dragged : States : 1 << 7
/** What's being dragged can be dropped on it. */
States_Accepting : States : 1 << 8
/** What's being dragged would be dropped on it, let go of now; it's accepting too. */
States_Targeted : States : 1 << 9

/** A style and the nodes it's for: those that fit every condition given. */
Rule :: struct {
    /** Only nodes of a kind; null for any. */
    kind : NodeKind? = null,
    /** Only nodes of a class; empty for any. */
    class : string,
    /** Only nodes in all of these states at once. */
    states : States = States_None,
    /** What it sets. */
    style : Style,
}

/** A token's colour. */
Token :: struct {
    name : string,
    colour : u32,
}

/** A theme. The zero value has no rules: text is white and nothing else is drawn. */
Theme :: struct {
    /** The colours by name; a later one of a name is used over an earlier. */
    tokens : Token[..],
    /** The rules, in the order they're applied. */
    rules : Rule[..],
}

/** Give a theme's token a colour, new or over what it had. The name must last as long as the theme. */
set_token :: fn(theme : ptr[mut Theme], name #escaping : string, colour : Paint) {
    for &each in theme.tokens {
        if strings.equal(each.name, name) {
            each.colour = colour.colour
            return void
        }
    }
    runtime.array_add(&theme.tokens, Token.{name = name, colour = colour.colour})
}

/** Add a rule after a theme's others. Its strings must last as long as the theme. */
add_rule :: fn(theme : ptr[mut Theme], rule #escaping : Rule) {
    runtime.array_add(&theme.rules, rule)
}

/** Free a theme's memory. */
free_theme :: fn(theme : ptr[mut Theme]) {
    runtime.array_free(&theme.tokens)
    runtime.array_free(&theme.rules)
}

/** The colour a missing token's shown as, to be seen: magenta. */
MISSING_COLOUR : u32 : 0xffff00ff

/** A paint's colour in a theme; MISSING_COLOUR for a token it doesn't have. */
colour_in :: fn(theme : ptr[Theme], paint : Paint) -> u32 {
    if paint.token.count == 0 {
        return paint.colour
    }
    for each in theme.tokens {
        if strings.equal(each.name, paint.token) {
            return each.colour
        }
    }
    return MISSING_COLOUR
}

/** A style with every field decided: how a node is drawn. Colours as imgui.im_col32 makes them. */
Look :: struct {
    background : u32,
    border : u32,
    text : u32 = 0xffffffff,
    /** An image's name; empty for none. */
    image : string,
    tint : u32 = 0xffffffff,
    /** Its opacity, zoom, turn and moves. */
    pose : Pose,
    /** How long a change to this takes, in seconds. */
    time         : f32,
    ease         : Ease,
    corner       : f32,
    border_width : f32 = 1,
    padding_x    : f32,
    padding_y    : f32,
    gap          : f32,
    /** 0 for ImGui's current size. */
    text_size : f32,
    /** Null for ImGui's current font. */
    font : ptr[mut imgui.ImFont]?,
}

/**
 * A node's look in a theme.
 *
 * @param theme The theme.
 * @param kind The node's kind.
 * @param class Its class; empty for none.
 * @param states What it's in.
 */
look_of :: fn(theme : ptr[Theme], kind : NodeKind, class : string, states : States) -> Look {
    look := Look.{}
    for &rule in theme.rules {
        if (rule.states & states) != rule.states {
            continue
        }
        if rule.class.count > 0 && !strings.equal(rule.class, class) {
            continue
        }
        match rule.kind {
            case Some(only) => if only != kind {
                continue
            }
            case None => {}
        }
        style :: &rule.style
        match style.background {
            case Some(paint) => look.background = colour_in(theme, paint)
            case None => {}
        }
        match style.border {
            case Some(paint) => look.border = colour_in(theme, paint)
            case None => {}
        }
        match style.text {
            case Some(paint) => look.text = colour_in(theme, paint)
            case None => {}
        }
        match style.tint {
            case Some(paint) => look.tint = colour_in(theme, paint)
            case None => {}
        }
        look.image = style.image or_else look.image
        look.pose.opacity = style.opacity or_else look.pose.opacity
        look.pose.zoom = style.zoom or_else look.pose.zoom
        look.pose.turn = style.turn or_else look.pose.turn
        look.pose.move_x = style.move_x or_else look.pose.move_x
        look.pose.move_y = style.move_y or_else look.pose.move_y
        look.time = style.time or_else look.time
        look.ease = style.ease or_else look.ease
        look.corner = style.corner or_else look.corner
        look.border_width = style.border_width or_else look.border_width
        if rule.states != States_None {
            continue
        }
        look.padding_x = style.padding_x or_else look.padding_x
        look.padding_y = style.padding_y or_else look.padding_y
        look.gap = style.gap or_else look.gap
        look.text_size = style.text_size or_else look.text_size
        if style.font is_some {
            look.font = style.font
        }
    }
    return look
}

/** A dark theme for every kind, over tokens a program can set to its own: free it with free_theme. */
default_theme :: fn() -> Theme {
    theme := Theme.{}
    set_token(&theme, "surface", rgba(28, 30, 36))
    set_token(&theme, "menu", rgba(38, 41, 50))
    set_token(&theme, "control", rgba(52, 56, 68))
    set_token(&theme, "control.hovered", rgba(66, 72, 88))
    set_token(&theme, "control.held", rgba(40, 44, 54))
    set_token(&theme, "control.disabled", rgba(38, 41, 50))
    set_token(&theme, "accent", rgba(62, 112, 206))
    set_token(&theme, "accent.hovered", rgba(82, 132, 226))
    set_token(&theme, "border", rgba(72, 78, 94))
    set_token(&theme, "text", rgba(232, 234, 240))
    set_token(&theme, "text.muted", rgba(140, 146, 160))
    add_rule(&theme, Rule.{style = Style.{text = token("text"), border = token("border"), border_width = 0}})
    add_rule(
        &theme,
        Rule.{class = "surface", style = Style.{background = token("surface"), padding_x = 12, padding_y = 12, gap = 8}}
    )
    // A surface over others: a menu, or a tooltip
    add_rule(
        &theme,
        Rule.{
            class = "menu",
            style = Style.{
                background = token("menu"),
                border = token("border"),
                border_width = 1,
                corner = 4,
                padding_x = 8,
                padding_y = 8,
                gap = 4,
            },
        }
    )
    add_rule(&theme, Rule.{class = "backdrop", style = Style.{background = rgba(0, 0, 0, 120)}})
    add_rule(
        &theme,
        Rule.{
            class = "tooltip",
            style = Style.{
                background = token("menu"),
                border = token("border"),
                border_width = 1,
                corner = 4,
                padding_x = 8,
                padding_y = 5,
            },
        }
    )
    // Windows, whose frames and tabs ImGui draws, from colours alone
    add_rule(
        &theme,
        Rule.{
            class = "window",
            style = Style.{
                background = token("surface"),
                border = token("border"),
                padding_x = 8,
                padding_y = 8,
                gap = 6,
            },
        }
    )
    add_rule(&theme, Rule.{class = "title-bar", style = Style.{background = token("menu")}})
    add_rule(&theme, Rule.{class = "tab", style = Style.{background = token("menu"), border = token("border")}})
    add_rule(&theme, Rule.{class = "tab", states = States_Checked, style = Style.{background = token("control")}})
    add_rule(
        &theme,
        Rule.{
            class = "tab",
            states = States_Checked | States_Focused,
            style = Style.{background = token("control.hovered"), border = token("accent")},
        }
    )
    add_rule(
        &theme,
        Rule.{class = "tab", states = States_Hovered, style = Style.{background = token("control.hovered")}}
    )
    add_rule(&theme, Rule.{class = "muted", style = Style.{text = token("text.muted")}})
    for kind in NodeKind.[.Button, .TextInput] {
        add_rule(
            &theme,
            Rule.{
                kind = kind,
                style = Style.{background = token("control"), corner = 4, padding_x = 10, padding_y = 5, gap = 6},
            }
        )
    }
    for kind in NodeKind.[.Button, .Image] {
        add_rule(&theme, Rule.{kind = kind, states = States_Disabled, style = Style.{tint = rgba(255, 255, 255, 110)}})
    }
    add_rule(&theme, Rule.{kind = .Checkbox, style = Style.{background = token("control"), corner = 3, gap = 6}})
    for kind in NodeKind.[.Button, .Checkbox, .TextInput] {
        add_rule(
            &theme,
            Rule.{kind = kind, states = States_Focused, style = Style.{border = token("accent"), border_width = 1}}
        )
    }
    for kind in NodeKind.[.Button, .Checkbox] {
        add_rule(
            &theme,
            Rule.{kind = kind, states = States_Hovered, style = Style.{background = token("control.hovered")}}
        )
        add_rule(&theme, Rule.{kind = kind, states = States_Held, style = Style.{background = token("control.held")}})
    }
    add_rule(&theme, Rule.{class = "primary", style = Style.{background = token("accent")}})
    add_rule(
        &theme,
        Rule.{class = "primary", states = States_Hovered, style = Style.{background = token("accent.hovered")}}
    )
    add_rule(&theme, Rule.{class = "primary", states = States_Held, style = Style.{background = token("accent")}})
    // Over hovered, so a checked box never looks unchecked
    add_rule(&theme, Rule.{kind = .Checkbox, states = States_Checked, style = Style.{background = token("accent")}})
    for kind in NodeKind.[.Button, .Checkbox, .TextInput] {
        add_rule(
            &theme,
            Rule.{
                kind = kind,
                states = States_Disabled,
                style = Style.{background = token("control.disabled"), text = token("text.muted")},
            }
        )
    }
    return theme
}
