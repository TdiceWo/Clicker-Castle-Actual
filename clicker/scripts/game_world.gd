extends Control

# ---------- Константы ----------
const COIN_TEXTURE := preload("res://assets/img/coin.png")
const COIN_SCENE := preload("res://scenes/coin.tscn")

# Цены частей по уровням: [1 уровень, 2 уровень, 3 уровень]
const PART_COSTS := {
	"left":   [250, 1000, 3000],
	"center": [0, 2000, 5000],
	"right":  [500, 1500, 4000],
}

# ---------- Лагерь: заглушка и положение частей ----------
const CAMP_PLACEHOLDER := preload("res://assets/img/camp_placeholder.png")
const GROW_TIME := 0.3          # за сколько секунд центральная кнопка вырастает

# Отступы (left, top, right, bottom) от нижней середины экрана, как у CampButton и Spot
const BUILDING_OFFSETS := {
	"CenterBuilding": [-228.0, -142.0, 232.0, -2.0],
	"LeftBuilding":   [-446.0, -184.0, -206.0, 5],
	"RightBuilding":  [214.0, -184.0, 454.0, 5],
}
# Путь к настоящей текстуре; пусто = показывается заглушка
const BUILDING_PARTS := {
	"CenterBuilding": "center",
	"LeftBuilding": "left",
	"RightBuilding": "right",
}
# Текстуры по уровням: [уровень 1, уровень 2, уровень 3]; пусто = заглушка
const BUILDING_TEXTURES := {
	"CenterBuilding": ["res://assets/img/appearance/1/camp1.png", "", ""],
	"LeftBuilding":   ["res://assets/img/appearance/1/house.png", "", ""],
	"RightBuilding":  ["res://assets/img/appearance/1/house2.png", "", ""],
}

const SAVE_PATH := "user://save.json"
const AUTOSAVE_SECONDS := 60.0
const MAX_COINS := 100          # максимум монеток на земле
const COLLECT_DELAY := 0.8     # пауза без кликов перед сбором (больше времени падения 0.35)

# ---------- Состояние игры ----------
var coins: int = 0
var click_power: int = 1
var part_levels := {"left": 0, "center": 0, "right": 0}   # 0 = не куплена

var gain_total: int = 0        # сколько монет добавилось за последний сбор
var gain_tween: Tween
var pending_amount: int = 0                 # накликано, но ещё не зачислено
var dropped_coins: Array[Sprite2D] = []     # монетки, лежащие на земле
var collect_timer: Timer

# ---------- Узлы ----------
@onready var coin_label: Label = $CoinBox/CoinLabel
@onready var coin_icon: TextureRect = $CoinBox/TextureRect     # мешочек
@onready var camp_button: Button = $CampButton
@onready var coin_layer: Node2D = $CoinLayer
@onready var spot_center = $SpotCenter
@onready var spot_left = $SpotLeft
@onready var spot_right = $SpotRight
@onready var gain_label: Label = $GainLabel
@onready var click: AudioStreamPlayer2D = $CampButton/Click
@onready var pickup: AudioStreamPlayer2D = $CoinBox/Pickup
@onready var spawn_zone: ColorRect = $CoinSpawnZone

var center_building: TextureRect
var left_building: TextureRect
var right_building: TextureRect

var camp_base := Vector4.ZERO      # исходные offset (left, top, right, bottom) CampButton
var camp_tween: Tween

# Берёт TextureRect из Main или создаёт его там. Старые узлы внутри Game удаляются.
func _ensure_building(node_name: String) -> TextureRect:
	var main := get_parent()
	var existing := get_node_or_null(node_name)
	if existing != null:
		existing.queue_free()

	var rect := main.get_node_or_null(node_name) as TextureRect
	if rect == null:
		rect = TextureRect.new()
		rect.name = node_name
		main.add_child(rect)
		var bg := main.get_node_or_null("Background")
		main.move_child(rect, bg.get_index() + 1 if bg != null else 0)   # над фоном, под меню
		var o: Array = BUILDING_OFFSETS[node_name]
		rect.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		rect.offset_left = o[0]
		rect.offset_top = o[1]
		rect.offset_right = o[2]
		rect.offset_bottom = o[3]

	rect.visible = false
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE      # с текстурами нельзя взаимодействовать
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	return rect


# Ставит текстуру по текущему уровню части, а если её нет, то заглушку
func _apply_building_texture(rect: TextureRect, node_name: String) -> void:
	var level: int = part_levels[BUILDING_PARTS[node_name]]
	var paths: Array = BUILDING_TEXTURES[node_name]
	var path := ""
	if level >= 1 and level <= paths.size():
		path = paths[level - 1]
	if path != "" and ResourceLoader.exists(path):
		rect.texture = load(path)
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
	else:
		rect.texture = CAMP_PLACEHOLDER
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _refresh_textures() -> void:
	var rects := {
		"CenterBuilding": center_building,
		"LeftBuilding": left_building,
		"RightBuilding": right_building,
	}
	for node_name in rects:
		if rects[node_name] != null:
			_apply_building_texture(rects[node_name], node_name)


# Выполняется после того, как сцена полностью построена (см. шаг 3)
func _setup_buildings() -> void:
	center_building = _ensure_building("CenterBuilding")
	left_building = _ensure_building("LeftBuilding")
	right_building = _ensure_building("RightBuilding")
	refresh_camp()


# Кнопка лагеря невидима, чтобы были видны текстуры под ней; при наведении слегка подсвечивается
func _style_camp_button() -> void:
	camp_button.text = ""
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1, 1, 1, 0.12)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(1, 1, 1, 0.25)
	camp_button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	camp_button.add_theme_stylebox_override("hover", hover)
	camp_button.add_theme_stylebox_override("pressed", pressed)


# Растягивает CampButton на все купленные части лагеря
func _update_camp_button(animate: bool) -> void:
	var l := camp_base.x
	var t := camp_base.y
	var r := camp_base.z
	var b := camp_base.w
	for part in ["left", "right"]:
		var building: TextureRect = left_building if part == "left" else right_building
		if building != null and part_levels[part] >= 1:
			l = minf(l, building.offset_left)
			t = minf(t, building.offset_top)
			r = maxf(r, building.offset_right)
			b = maxf(b, building.offset_bottom)

	if camp_tween != null:
		camp_tween.kill()
	if animate:
		camp_tween = create_tween().set_parallel(true)
		camp_tween.tween_property(camp_button, "offset_left", l, GROW_TIME)
		camp_tween.tween_property(camp_button, "offset_top", t, GROW_TIME)
		camp_tween.tween_property(camp_button, "offset_right", r, GROW_TIME)
		camp_tween.tween_property(camp_button, "offset_bottom", b, GROW_TIME)
	else:
		camp_button.offset_left = l
		camp_button.offset_top = t
		camp_button.offset_right = r
		camp_button.offset_bottom = b


func _ready() -> void:
	camp_base = Vector4(camp_button.offset_left, camp_button.offset_top,
			camp_button.offset_right, camp_button.offset_bottom)
	_style_camp_button()
	_setup_buildings.call_deferred()

	camp_button.pressed.connect(_on_camp_pressed)
	spot_center.buy_pressed.connect(buy_part.bind("center"))
	spot_left.buy_pressed.connect(buy_part.bind("left"))
	spot_right.buy_pressed.connect(buy_part.bind("right"))
	
	gain_label.modulate.a = 0.0

	# таймер сбора монеток
	collect_timer = Timer.new()
	collect_timer.one_shot = true
	collect_timer.wait_time = COLLECT_DELAY
	collect_timer.timeout.connect(collect_coins)
	add_child(collect_timer)

	# автосохранение раз в минуту
	var save_timer := Timer.new()
	save_timer.wait_time = AUTOSAVE_SECONDS
	save_timer.autostart = true
	save_timer.timeout.connect(save_game)
	add_child(save_timer)

	load_game()
	update_ui()
	refresh_camp()


# ---------- Клик по лагерю ----------
func _on_camp_pressed() -> void:
	click.play()
	var mouse_pos := get_local_mouse_position()
	pending_amount += click_power
	spawn_popup(mouse_pos)
	spawn_coin(_random_spawn_point()) # <-- Вместо mouse_pos
	collect_timer.start()           # каждый клик перезапускает отсчёт


# ---------- Покупка частей лагеря ----------
func buy_part(part: String) -> void:
	var level: int = part_levels[part]
	if level >= 1:                      # пока умеем только 1 уровень
		return
	var price: int = PART_COSTS[part][level]
	if coins < price:                   # не хватает денег
		return
	coins -= price
	part_levels[part] += 1
	update_ui()
	refresh_camp(true)
	save_game()


# Показывает/прячет всё в зависимости от купленного
func refresh_camp(animate: bool = false) -> void:
	var center_bought: bool = part_levels["center"] >= 1

	camp_button.visible = center_bought
	if center_building != null:
		center_building.visible = center_bought
	if left_building != null:
		left_building.visible = part_levels["left"] >= 1
	if right_building != null:
		right_building.visible = part_levels["right"] >= 1
	
	_refresh_textures()
	_update_camp_button(animate)
	spot_center.visible = not center_bought
	spot_left.visible = center_bought and part_levels["left"] < 1
	spot_right.visible = center_bought and part_levels["right"] < 1

	spot_center.set_price(PART_COSTS["center"][0])
	spot_left.set_price(PART_COSTS["left"][0])
	spot_right.set_price(PART_COSTS["right"][0])


# ---------- Монеты ----------
func add_coins(amount: int) -> void:
	coins += amount
	update_ui()


func update_ui() -> void:
	coin_label.text = str(coins)


# Всплывающий "+" с картинкой монетки
func spawn_popup(pos: Vector2) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.position = pos - Vector2(20, 40)

	var label := Label.new()
	label.text = "+"
	label.add_theme_font_size_override("font_size", 28)
	box.add_child(label)

	var icon := TextureRect.new()
	icon.texture = COIN_TEXTURE
	icon.custom_minimum_size = Vector2(18, 18)          # 9 * 3
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(icon)

	coin_layer.add_child(box)

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(box, "position:y", box.position.y - 60, 0.6)
	tween.tween_property(box, "modulate:a", 0.0, 0.6)
	tween.chain().tween_callback(box.queue_free)


# Падающая монетка, остаётся лежать у места клика
func _random_spawn_point() -> Vector2:
	var rect := spawn_zone.get_global_rect()
	var global_pos := Vector2(
		randf_range(rect.position.x, rect.end.x),
		randf_range(rect.position.y, rect.end.y)
	)
	return coin_layer.to_local(global_pos)


func spawn_coin(pos: Vector2) -> void:
	if dropped_coins.size() >= MAX_COINS:
		return
	var coin: Sprite2D = COIN_SCENE.instantiate()
	coin_layer.add_child(coin)

	coin.position = pos + Vector2(0, -50) # Падает сверху
	var tween := create_tween()
	tween.tween_property(coin, "position", pos, 0.35) \
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	
	# Запускаем левитацию после падения
	tween.tween_callback(_start_levitation.bind(coin))
	coin.set_meta("active_tween", tween)

	dropped_coins.append(coin)


# Новая функция левитации
func _start_levitation(coin: Sprite2D) -> void:
	if not is_instance_valid(coin):
		return
	var base_y: float = coin.position.y
	var tween := create_tween()
	tween.set_loops()
	# Настройки (амплитуда 12px, скорость 0.6 сек)
	tween.tween_property(coin, "position:y", base_y - 12.0, 0.6) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(coin, "position:y", base_y, 0.6) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	coin.set_meta("active_tween", tween)


# Все монетки летят в счётчик, накопленная сумма делится между ними
func collect_coins() -> void:
	var n := dropped_coins.size()
	if n == 0:
		return

	@warning_ignore("integer_division")
	var share: int = pending_amount / n         # доля каждой монетки
	var remainder: int = pending_amount % n     # остаток раздадим первым
	pending_amount = 0

	var target: Vector2 = coin_layer.to_local(coin_icon.get_global_rect().get_center())

	for i in n:
		var coin: Sprite2D = dropped_coins[i]
		var amount: int = share + (1 if i < remainder else 0)

		# --- Гасим левитацию перед полетом ---
		var old_tween = coin.get_meta("active_tween", null)
		if old_tween != null and old_tween.is_valid():
			old_tween.kill()
		# -------------------------------------

		var tween := create_tween()
		tween.tween_interval(i * 0.02)
		tween.tween_property(coin, "position", target, 0.5) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(_on_coin_arrived.bind(coin, amount))

	dropped_coins.clear()                       # эти монетки уже летят


func _on_coin_arrived(coin: Sprite2D, amount: int) -> void:
	pickup.play()
	add_coins(amount)
	show_gain(amount)
	coin.queue_free()


func show_gain(amount: int) -> void:
	gain_total += amount
	gain_label.text = "+%d" % gain_total
	gain_label.modulate.a = 1.0

	# каждая прилетевшая монетка перезапускает отсчёт до затухания
	if gain_tween != null:
		gain_tween.kill()
	gain_tween = create_tween()
	gain_tween.tween_interval(1.0)
	gain_tween.tween_property(gain_label, "modulate:a", 0.0, 0.5)
	gain_tween.tween_callback(_reset_gain)


func _reset_gain() -> void:
	gain_total = 0


# ---------- Сохранение ----------
func save_game() -> void:
	var data := {
		"coins": coins + pending_amount,        # накликанное, но не долетевшее, тоже сохраняем
		"click_power": click_power,
		"part_levels": part_levels,
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Не удалось сохранить игру")
		return
	file.store_string(JSON.stringify(data))


func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	var data = JSON.parse_string(file.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return
	coins = int(data.get("coins", 0))
	click_power = int(data.get("click_power", 1))
	var saved_levels: Dictionary = data.get("part_levels", {})
	for part in part_levels.keys():
		part_levels[part] = int(saved_levels.get(part, 0))


# сохранение при закрытии окна крестиком
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F1:          # +1 000 000 монет
			add_coins(1000000)
		elif event.keycode == KEY_F2:        # полный сброс прогресса
			coins = 0
			pending_amount = 0
			click_power = 1
			for part in part_levels.keys():
				part_levels[part] = 0
			update_ui()
			refresh_camp()
			save_game()
