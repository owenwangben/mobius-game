extends RefCounted
## One consistent look for every panel and control: dark smoked-glass panels with a thin
## cool border, amber accents (the colour of the station's clock and warning lamps).

const AMBER := Color(1.0, 0.78, 0.32)
const TEXT := Color(0.92, 0.94, 0.97)
const MUTED := Color(0.62, 0.68, 0.75)

const SOURCE_COLORS := {
	"first_hand": Color(0.45, 0.85, 0.55),
	"document": Color(0.95, 0.78, 0.35),
	"device": Color(0.45, 0.8, 0.92),
	"derived": Color(0.72, 0.62, 0.96),
	"statement": Color(0.55, 0.72, 1.0),
	"claim": Color(0.92, 0.55, 0.5),
}


static func box(bg: Color, border: Color, radius := 8, border_w := 1, pad := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 8
	if pad > 0:
		s.set_content_margin_all(pad)
	return s


## A card with a coloured left edge (journal entries).
static func card(accent: Color, bg := Color(0.07, 0.09, 0.115, 0.92)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = accent
	s.border_width_left = 5
	s.set_corner_radius_all(6)
	s.content_margin_left = 16
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 12
	return s


static func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = 24
	t.set_stylebox("panel", "PanelContainer", box(Color(0.04, 0.052, 0.068, 0.9), Color(0.55, 0.65, 0.75, 0.32), 12, 1))
	t.set_color("font_color", "Label", TEXT)

	var normal := box(Color(0.08, 0.1, 0.13, 0.95), Color(0.5, 0.6, 0.7, 0.4), 8, 1, 10)
	var hover := box(Color(0.13, 0.16, 0.2, 0.98), AMBER * Color(1, 1, 1, 0.7), 8, 1, 10)
	var pressed := box(Color(0.3, 0.22, 0.08, 0.98), AMBER, 8, 2, 10)
	var focus := box(Color(0.08, 0.1, 0.13, 0.0), AMBER, 8, 2, 10)
	for ty in ["Button", "OptionButton"]:
		t.set_stylebox("normal", ty, normal)
		t.set_stylebox("hover", ty, hover)
		t.set_stylebox("pressed", ty, pressed)
		t.set_stylebox("focus", ty, focus)
		t.set_color("font_color", ty, TEXT)
		t.set_color("font_hover_color", ty, Color.WHITE)
		t.set_color("font_pressed_color", ty, AMBER)
		t.set_color("font_focus_color", ty, Color.WHITE)

	# primary action button
	t.set_type_variation("AccentButton", "Button")
	t.set_stylebox("normal", "AccentButton", box(Color(0.82, 0.58, 0.14, 0.96), Color(1, 0.85, 0.5, 0.8), 8, 1, 10))
	t.set_stylebox("hover", "AccentButton", box(Color(0.95, 0.7, 0.22, 1.0), Color(1, 0.92, 0.65, 1), 8, 1, 10))
	t.set_stylebox("pressed", "AccentButton", box(Color(0.65, 0.45, 0.1, 1.0), Color.WHITE, 8, 2, 10))
	t.set_color("font_color", "AccentButton", Color(0.1, 0.07, 0.02))
	t.set_color("font_hover_color", "AccentButton", Color(0.05, 0.03, 0.0))
	t.set_color("font_pressed_color", "AccentButton", Color.WHITE)

	t.set_stylebox("normal", "LineEdit", box(Color(0.03, 0.04, 0.055, 0.95), Color(0.5, 0.6, 0.7, 0.45), 8, 1, 12))
	t.set_stylebox("focus", "LineEdit", box(Color(0.03, 0.04, 0.055, 0.98), AMBER, 8, 2, 12))
	t.set_color("font_color", "LineEdit", Color.WHITE)
	t.set_color("caret_color", "LineEdit", AMBER)
	t.set_color("font_placeholder_color", "LineEdit", MUTED)

	var popup := box(Color(0.05, 0.065, 0.085, 0.98), Color(0.55, 0.65, 0.75, 0.4), 8, 1, 6)
	t.set_stylebox("panel", "PopupMenu", popup)
	t.set_stylebox("hover", "PopupMenu", box(Color(0.3, 0.22, 0.08, 0.95), AMBER, 6, 1, 6))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_font_size("font_size", "PopupMenu", 24)
	return t
