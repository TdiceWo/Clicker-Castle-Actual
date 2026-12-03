extends Node

const CURSORS := {
	"base":        {"tex": preload("res://assets/img/cursor/base.png"),        "hotspot": Vector2(2, 2)},
	"finger":      {"tex": preload("res://assets/img/cursor/finger.png"),      "hotspot": Vector2(10, 2)},
	"finger_down": {"tex": preload("res://assets/img/cursor/finger_down.png"), "hotspot": Vector2(10, 4)},
	"hammer":      {"tex": preload("res://assets/img/cursor/hammer.png"),      "hotspot": Vector2(8, 8)},
	"hammer_down": {"tex": preload("res://assets/img/cursor/hammer_down.png"), "hotspot": Vector2(8, 8)},
}

const HAMMER_ENABLED := true
const HAMMER_BUTTON_NAME := "CampButton"

# Размер курсора относительно кнопок: 1.0 = как исходные PNG при базовом размере окна,
# 2.0 = вдвое больше и т.д. Дальше курсор сам следует за масштабом окна.
const CURSOR_BASE_SCALE := 1.5
const MAX_CURSOR_SIZE := 256

var pressed_on: BaseButton = null
var current := ""

var _scaled := {}      # увеличенные текстуры
var _hotspots := {}    # пересчитанные точки клика
var _scale := 0.0


func _ready() -> void:
	get_window().size_changed.connect(_rebuild)
	_rebuild()


func _process(_delta: float) -> void:
	_update(_hovered_button())


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pressed_on = _hovered_button() if event.pressed else null
		_update(_hovered_button())


func _window_scale() -> float:
	var base := Vector2(
		ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))
	var size := Vector2(get_window().size)
	return minf(size.x / base.x, size.y / base.y)


func _rebuild() -> void:
	var s := snappedf(_window_scale() * CURSOR_BASE_SCALE, 0.25)
	if s <= 0.0 or is_equal_approx(s, _scale):
		return
	_scale = s
	_scaled.clear()
	_hotspots.clear()
	for key in CURSORS:
		var img: Image = CURSORS[key]["tex"].get_image()
		var ow := img.get_width()
		var oh := img.get_height()
		var w := mini(maxi(1, roundi(ow * s)), MAX_CURSOR_SIZE)
		var h := mini(maxi(1, roundi(oh * s)), MAX_CURSOR_SIZE)
		img.resize(w, h, Image.INTERPOLATE_NEAREST)
		_scaled[key] = ImageTexture.create_from_image(img)
		_hotspots[key] = CURSORS[key]["hotspot"] * Vector2(float(w) / ow, float(h) / oh)
	var key_now := current if current != "" else "base"
	current = ""
	_set_cursor(key_now)


func _hovered_button() -> BaseButton:
	var c: Control = get_viewport().gui_get_hovered_control()
	while c != null:
		if c is BaseButton:
			return c
		c = c.get_parent() as Control
	return null


func _update(btn: BaseButton) -> void:
	var key := "base"
	if btn != null and not btn.disabled:
		var use_hammer: bool = HAMMER_ENABLED and btn.name == HAMMER_BUTTON_NAME
		key = "hammer" if use_hammer else "finger"
		if pressed_on == btn:
			key += "_down"
	_set_cursor(key)


func _set_cursor(key: String) -> void:
	if key == current or not _scaled.has(key):
		return
	current = key
	Input.set_custom_mouse_cursor(_scaled[key], Input.CURSOR_ARROW, _hotspots[key])
