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
const MAX_LEVEL := 3
const UPGRADE_DELAY := 1.0        # пауза после улучшения стороны
const CONSTRUCTION_TIME := 3.0    # длительность стройки
# Во сколько раз больше размер текстуры на 1, 2, 3 уровне (пока временно)
const LEVEL_SCALE := [1.0, 1.2, 1.4]
const PART_NODES := {
	"left": "LeftBuilding",
	"center": "CenterBuilding",
	"right": "RightBuilding",
}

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
const MAX_COINS := 300          # максимум монеток на земле
const COLLECT_DELAY := 0.8     # пауза без кликов перед сбором (больше времени падения 0.35)

# ---------- Состояние игры ----------
var coins: int = 0
var click_power: int = 1
var part_levels := {"left": 0, "center": 0, "right": 0}   # 0 = не куплена
var busy := {"left": false, "center": false, "right": false}   # идёт улучшение стороны
var construction_active := false     # идёт стройка всего лагеря
var game_epoch := 0                  # растёт при сбросе игры (F2)
var construction_rect: TextureRect
@export var left_stages: Array[BuildingStage] = []
@export var center_stages: Array[BuildingStage] = []
@export var right_stages: Array[BuildingStage] = []
var debug_rects := {}          # временные размеры из режима правки (шаг 6)
var anim_enabled := false      # анимации появления включаются после загрузки игры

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
@onready var upgrade_side_sound: AudioStreamPlayer2D = $UpgradeSideSound
@onready var building_sound: AudioStreamPlayer2D = $BuildingSound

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
	anim_enabled = true


# Кнопка лагеря невидима, чтобы были видны текстуры под ней; при наведении слегка подсвечивается
func _style_camp_button() -> void:
	camp_button.text = ""
	var empty := StyleBoxEmpty.new()
	for style_name in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		camp_button.add_theme_stylebox_override(style_name, empty)


func _update_camp_button(animate: bool) -> void:
	# базовый прямоугольник растёт вместе с центром (на 1 уровне он не меняется)
	var c1: Array = _rect_for("CenterBuilding", 1)
	var cl: Array = _rect_for("CenterBuilding", maxi(part_levels["center"], 1))
	var sx: float = (cl[2] - cl[0]) / (c1[2] - c1[0])
	var sy: float = (cl[3] - cl[1]) / (c1[3] - c1[1])
	var base_cx: float = (camp_base.x + camp_base.z) / 2.0
	var base_w: float = (camp_base.z - camp_base.x) * sx
	var base_h: float = (camp_base.w - camp_base.y) * sy
	var l: float = base_cx - base_w / 2.0
	var r: float = base_cx + base_w / 2.0
	var b: float = camp_base.w
	var t: float = b - base_h

	# плюс купленные левая и правая стороны
	for part in ["left", "right"]:
		if part_levels[part] >= 1:
			var o: Array = _rect_for(PART_NODES[part], part_levels[part])
			l = minf(l, o[0])
			t = minf(t, o[1])
			r = maxf(r, o[2])
			b = maxf(b, o[3])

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


const SPAWN_ZONE_SIZE := Vector2(630, 37)   # размер зоны, где падают монеты
const SPAWN_ZONE_BOTTOM := -20.0             # насколько выше низа экрана кончается зона

func _random_spawn_point() -> Vector2:
	var bottom := size.y + SPAWN_ZONE_BOTTOM
	var left := size.x / 2.0 - SPAWN_ZONE_SIZE.x / 2.0
	var local_pos := Vector2(
		left + randf() * SPAWN_ZONE_SIZE.x,
		bottom - randf() * SPAWN_ZONE_SIZE.y)
	return coin_layer.to_local(global_position + local_pos)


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
			game_epoch += 1
			for p in busy:
				busy[p] = false
			construction_active = false
			if construction_rect != null:
				construction_rect.visible = false
			click_power = 1
			for part in part_levels.keys():
				part_levels[part] = 0
			update_ui()
			refresh_camp()
			save_game()
			

# ================== УЛУЧШЕНИЯ ЗАМКА (задача 1, этап 1) ==================

# Сколько уровней облика завершено (минимум из трёх сторон)
func appearance_level() -> int:
	return mini(part_levels["left"], mini(part_levels["center"], part_levels["right"]))


# Можно ли сейчас купить/улучшить сторону
func can_upgrade(part: String) -> bool:
	var lvl: int = part_levels[part]
	if lvl >= MAX_LEVEL:
		return false
	if lvl == 0:
		return part == "center" or part_levels["center"] >= 1
	return appearance_level() >= lvl      # остальные стороны уже догнали этот уровень


# Размер и позиция постройки на нужном уровне (offset left, top, right, bottom)
func _default_rect_for(node_name: String, level: int) -> Array:
	var o: Array = BUILDING_OFFSETS[node_name]
	var s: float = LEVEL_SCALE[clampi(level, 1, 3) - 1]
	var cx: float = (o[0] + o[2]) / 2.0
	var w: float = (o[2] - o[0]) * s
	var h: float = (o[3] - o[1]) * s
	return [cx - w / 2.0, o[3] - h, cx + w / 2.0, o[3]]


func _spot_for(part: String) -> Control:
	match part:
		"left": return spot_left
		"right": return spot_right
	return spot_center


func building_for(part: String) -> TextureRect:
	match part:
		"left": return left_building
		"right": return right_building
	return center_building


# Ставит кругляш чуть выше верхнего края текстуры
func _place_spot(spot: Control, part: String) -> void:
	var lvl: int = maxi(part_levels[part], 1)
	var o: Array = _rect_for(PART_NODES[part], lvl)
	var cx: float = (o[0] + o[2]) / 2.0
	var top: float = o[1] - 35.0 - 12.0      # 35 = низ кружка в Spot, 12 = зазор
	spot.offset_left = cx - 60.0
	spot.offset_right = cx + 60.0
	spot.offset_top = top
	spot.offset_bottom = top + 104.0


func _apply_building_texture(rect: TextureRect, node_name: String) -> void:
	var part: String = BUILDING_PARTS[node_name]
	var level: int = part_levels[part]
	if level < 1:
		return
	var o: Array = _rect_for(node_name, level)
	rect.offset_left = o[0]
	rect.offset_top = o[1]
	rect.offset_right = o[2]
	rect.offset_bottom = o[3]

	# настоящая текстура: 1 уровень сразу, 2-3 только когда подтянулись все стороны
	var done: bool = level <= 1 or appearance_level() >= level
	var stage := _stage_for(node_name, level)
	var tex: Texture2D = null
	if done:
		if stage != null and stage.texture != null:
			tex = stage.texture                      # из Инспектора
		else:
			var paths: Array = BUILDING_TEXTURES[node_name]
			var path: String = paths[level - 1]
			if path != "" and ResourceLoader.exists(path):
				tex = load(path)

	if tex != null:
		rect.texture = tex
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
	else:
		rect.texture = CAMP_PLACEHOLDER
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	# анимация появления: только когда картинка действительно появилась на экране
	var key := "%d_%s" % [level, "tex" if tex != null else "ph"]
	if not rect.visible:
		rect.set_meta("shown_key", "")
	elif rect.get_meta("shown_key", "") != key:
		rect.set_meta("shown_key", key)
		if anim_enabled:
			_play_appear(rect, stage)


# Покупка и улучшение
func buy_part(part: String) -> void:
	if busy[part] or construction_active or not can_upgrade(part):
		return
	var level: int = part_levels[part]
	var price: int = PART_COSTS[part][level]
	if coins < price:
		return
	coins -= price
	part_levels[part] += 1
	update_ui()
	if part_levels[part] == 1:
		upgrade_side_sound.play()   # звук первой постройки (центр / лево / право)
		refresh_camp(true)          # 1 уровень работает как раньше
	else:
		_upgrade_side(part)         # 2 и 3 уровень: задержка и заглушка
	save_game()


# Показывает/прячет всё в зависимости от состояния
func refresh_camp(animate: bool = false) -> void:
	var center_bought: bool = part_levels["center"] >= 1
	camp_button.visible = center_bought

	if center_building != null:
		center_building.visible = center_bought and not construction_active and not busy["center"]
	if left_building != null:
		left_building.visible = part_levels["left"] >= 1 and not construction_active and not busy["left"]
	if right_building != null:
		right_building.visible = part_levels["right"] >= 1 and not construction_active and not busy["right"]

	_refresh_textures()
	_update_camp_button(animate)

	for part in PART_NODES:
		var spot := _spot_for(part)
		var lvl: int = part_levels[part]
		spot.visible = can_upgrade(part) and not busy[part] and not construction_active
		if lvl < MAX_LEVEL:
			spot.set_price(PART_COSTS[part][lvl], lvl >= 1)
		_place_spot(spot, part)


# Улучшение стороны: старая текстура пропадает, через 1 сек заглушка и звук
func _upgrade_side(part: String) -> void:
	var epoch := game_epoch
	busy[part] = true
	refresh_camp()
	await get_tree().create_timer(UPGRADE_DELAY).timeout
	if epoch != game_epoch:
		return                      # игру сбросили, пока ждали
	busy[part] = false
	refresh_camp()
	upgrade_side_sound.play()
	_try_start_construction(part)


# Стройка стартует, когда все три стороны дошли до одного уровня
func _try_start_construction(part: String) -> void:
	if construction_active or busy.values().has(true):
		return
	if appearance_level() != part_levels[part]:
		return
	_start_construction(part_levels[part])


func _start_construction(level: int) -> void:
	var epoch := game_epoch
	construction_active = true

	# заглушка размером со весь лагерь
	var l := INF
	var t := INF
	var r := -INF
	var b := -INF
	for node_name in BUILDING_PARTS:
		var o: Array = _rect_for(node_name, level)
		l = minf(l, o[0])
		t = minf(t, o[1])
		r = maxf(r, o[2])
		b = maxf(b, o[3])
	var cr := _get_construction_rect()
	cr.offset_left = l
	cr.offset_top = t
	cr.offset_right = r
	cr.offset_bottom = b
	cr.visible = true

	refresh_camp()                  # прячет три стороны и кругляши
	building_sound.play()
	await get_tree().create_timer(CONSTRUCTION_TIME).timeout
	if epoch != game_epoch:
		return

	construction_active = false
	cr.visible = false
	refresh_camp()                  # теперь показывает новые текстуры (или заглушки)
	save_game()


func _get_construction_rect() -> TextureRect:
	if construction_rect == null:
		construction_rect = TextureRect.new()
		construction_rect.texture = CAMP_PLACEHOLDER
		construction_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		construction_rect.stretch_mode = TextureRect.STRETCH_SCALE
		construction_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		construction_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		construction_rect.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		var main := get_parent()
		main.add_child(construction_rect)
		var bg := main.get_node_or_null("Background")
		main.move_child(construction_rect, bg.get_index() + 1 if bg != null else 0)
	return construction_rect


# Описание стадии из Инспектора (или null, если не заполнено)
func _stage_for(node_name: String, level: int) -> BuildingStage:
	var arr: Array[BuildingStage]
	match node_name:
		"LeftBuilding": arr = left_stages
		"RightBuilding": arr = right_stages
		_: arr = center_stages
	if level >= 1 and level <= arr.size():
		return arr[level - 1]
	return null


# Позиция и размер: сначала правка по F3, потом Инспектор, потом значения по умолчанию
func _rect_for(node_name: String, level: int) -> Array:
	var key := "%s_%d" % [node_name, level]
	var r := Rect2()
	if debug_rects.has(key):
		r = debug_rects[key]
	else:
		var st := _stage_for(node_name, level)
		if st != null:
			r = st.rect
	if r.size == Vector2.ZERO:
		return _default_rect_for(node_name, level)
	return [r.position.x, r.position.y, r.end.x, r.end.y]


func _play_appear(rect: TextureRect, stage: BuildingStage) -> void:
	var kind := BuildingStage.Appear.POP
	var time := 0.4
	if stage != null:
		kind = stage.appear
		time = stage.appear_time

	if rect.has_meta("appear_tween"):
		var old = rect.get_meta("appear_tween")
		if old != null and old.is_valid():
			old.kill()
	rect.scale = Vector2.ONE
	rect.modulate.a = 1.0
	if kind == BuildingStage.Appear.NONE:
		return

	# масштабируем от нижнего центра, чтобы постройка «росла» от земли
	rect.pivot_offset = Vector2((rect.offset_right - rect.offset_left) / 2.0,
			rect.offset_bottom - rect.offset_top)
	var tween := create_tween()
	rect.set_meta("appear_tween", tween)
	match kind:
		BuildingStage.Appear.FADE:
			rect.modulate.a = 0.0
			tween.tween_property(rect, "modulate:a", 1.0, time)
		BuildingStage.Appear.POP:
			rect.scale = Vector2(0.6, 0.6)
			rect.modulate.a = 0.0
			tween.set_parallel(true)
			tween.tween_property(rect, "scale", Vector2.ONE, time) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tween.tween_property(rect, "modulate:a", 1.0, time * 0.5)
		BuildingStage.Appear.RISE:
			rect.scale = Vector2(1.0, 0.05)
			tween.tween_property(rect, "scale", Vector2.ONE, time) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


var edit_mode := false
var edit_part := "center"

func _input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode == KEY_F3 and not key.echo:
		edit_mode = not edit_mode
		print("Режим правки текстур: ", "ВКЛ (1/2/3 - сторона, стрелки - двигать, +/- - размер, Shift - крупнее)" if edit_mode else "выкл")
		return
	if not edit_mode:
		return

	var step := 10.0 if key.shift_pressed else 1.0
	var factor := 0.05 if key.shift_pressed else 0.01
	match key.keycode:
		KEY_1: edit_part = "left"
		KEY_2: edit_part = "center"
		KEY_3: edit_part = "right"
		KEY_LEFT: _edit_rect(Vector2(-step, 0), 1.0)
		KEY_RIGHT: _edit_rect(Vector2(step, 0), 1.0)
		KEY_UP: _edit_rect(Vector2(0, -step), 1.0)
		KEY_DOWN: _edit_rect(Vector2(0, step), 1.0)
		KEY_EQUAL, KEY_KP_ADD: _edit_rect(Vector2.ZERO, 1.0 + factor)
		KEY_MINUS, KEY_KP_SUBTRACT: _edit_rect(Vector2.ZERO, 1.0 - factor)
		_: return
	get_viewport().set_input_as_handled()


func _edit_rect(move: Vector2, factor: float) -> void:
	var node_name: String = PART_NODES[edit_part]
	var level: int = maxi(part_levels[edit_part], 1)
	var o: Array = _rect_for(node_name, level)
	var r := Rect2(o[0], o[1], o[2] - o[0], o[3] - o[1])
	# размер меняем от нижнего центра
	var cx := r.position.x + r.size.x / 2.0
	var bottom := r.end.y
	r.size *= factor
	r.position = Vector2(cx - r.size.x / 2.0, bottom - r.size.y) + move
	debug_rects["%s_%d" % [node_name, level]] = r
	print("%s, уровень %d:  Rect2(%.0f, %.0f, %.0f, %.0f)" % [
		node_name, level, r.position.x, r.position.y, r.size.x, r.size.y])
	refresh_camp()
