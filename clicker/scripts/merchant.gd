extends Control

const COIN_SCENE := preload("res://scenes/coin.tscn")
# Если положишь настоящий buy_sound в assets/sounds, он подхватится сам
const BUY_SOUND_PATHS := [
	"res://assets/sounds/buy_sound.mp3", "res://assets/sounds/buy_sound.MP3",
	"res://assets/sounds/buy_sound.wav", "res://assets/sounds/buy_sound.ogg",
]
const SAVE_PATH := "user://merchant.json"
const MAX_LEVEL := 3

const IDS := ["hammer", "passive_hammer", "passive_spade", "passive_brick"]
const NAMES := {
	"hammer": "Молот", "passive_hammer": "Молоты",
	"passive_spade": "Шпатели", "passive_brick": "Кирпичи",
}
# Цена перехода с текущего уровня на следующий (индекс = текущий уровень). 0 = бесплатно, нужно нажать «Получить»
# Молот: ур.1 есть с начала игры -> ур.2 бесплатно -> ур.3 за 3300
const COSTS := {
	"hammer": [0, 0, 3300],
	"passive_hammer": [500, 0, 2400],
	"passive_spade": [700, 0, 2700],
	"passive_brick": [900, 0, 3000],
}
# Минимальный уровень облика замка (1 = Лагерь, 2 = Форт), нужный для перехода с текущего уровня
const UNLOCK_APPEARANCE := {
	"hammer": [0, 2, 2],
	"passive_hammer": [0, 0, 0],
	"passive_spade": [0, 0, 0],
	"passive_brick": [0, 0, 0],
}
# Какая сторона замка должна быть улучшена до 2 уровня, чтобы получить 2 уровень пассивки
const UNLOCK_PART := {
	"passive_hammer": "left",
	"passive_spade": "right",
	"passive_brick": "center",
}
const PART_TITLES := {"left": "Лево", "center": "Центр", "right": "Право"}
const START_LEVEL := {"hammer": 1, "passive_hammer": 0, "passive_spade": 0, "passive_brick": 0}
const CLICK_POWER := [0, 1, 2, 3]      # монет за клик по уровню молота 1..3
# монет за удар по уровню 0..3 (у каждой пассивки своя мощность)
const PASSIVE_POWER := {
	"passive_hammer": [0, 2, 5, 8],
	"passive_spade": [0, 3, 6, 9],
	"passive_brick": [0, 4, 7, 10],
}
const PASSIVE_INTERVAL := 1         # секунд между ударами

@onready var merchant_btn: TextureButton = $MerchantButton
@onready var window: Panel = $MerchantWindow
@onready var click_player: AudioStreamPlayer = $ClickPlayer
@onready var buy_player: AudioStreamPlayer = $BuyPlayer
@onready var buttons := {
	"hammer": $MerchantWindow/Box/HammerButton,
	"passive_hammer": $MerchantWindow/Box/PassiveHammerButton,
	"passive_spade": $MerchantWindow/Box/PassiveSpadeButton,
	"passive_brick": $MerchantWindow/Box/PassiveBrickButton,
}
@onready var passive_nodes := {
	"passive_hammer": $PassiveHammer,
	"passive_spade": $PassiveSpade,
	"passive_brick": $PassiveBrick,
}

var world: Node = null
var ok := false
var levels := START_LEVEL.duplicate()
var passive_timers := {}
var menu_button: Button = null
var overlay: Node = null
var _sig := []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	window.visible = false
	merchant_btn.pressed.connect(_toggle_window)
	for id in buttons:
		buttons[id].pressed.connect(_buy.bind(id))
	for id in passive_nodes:
		passive_nodes[id].visible = false
		var timer := Timer.new()
		timer.wait_time = PASSIVE_INTERVAL
		timer.timeout.connect(_passive_hit.bind(id))
		add_child(timer)
		passive_timers[id] = timer
	for path in BUY_SOUND_PATHS:
		if ResourceLoader.exists(path):
			buy_player.stream = load(path)
			break
	visibility_changed.connect(_on_visibility_changed)
	# связываемся с игрой после того, как вся сцена готова
	_bind_world.call_deferred()


func _bind_world() -> void:
	# Сцену можно положить в Main (рядом с Game) или внутрь Game
	var p := get_parent()
	if p != null and p.has_method("add_coins"):
		world = p
	elif p != null:
		world = p.get_node_or_null("Game")
	if world == null or not world.has_method("add_coins") or not ("coin_layer" in world):
		push_warning("Merchant: не найден узел Game, положи сцену в Main или в Game")
		return
	overlay = world.get_node_or_null("ConfirmOverlay")
	if world == p:
		if overlay != null:
			world.move_child(self, overlay.get_index())      # под окном выхода
	else:
		p.move_child(self, world.get_index() + 1)            # сразу над узлом Game
	menu_button = world.get_node_or_null("MenuButton") as Button
	_load_levels()
	ok = true
	_apply_click_power()
	_refresh_passives()
	_refresh_buttons()


func _in_game() -> bool:
	return ok and world.is_visible_in_tree()


func _process(_delta: float) -> void:
	if not ok:
		return
	var in_game := _in_game()
	# торговец виден всегда (и в главном меню), прячется только под окном выхода
	var show_it: bool = not (overlay != null and overlay.visible)
	if show_it != visible:
		visible = show_it
	# в главном меню текстура торговца есть, но нажать на неё нельзя
	var want_filter := Control.MOUSE_FILTER_STOP if in_game else Control.MOUSE_FILTER_IGNORE
	if merchant_btn.mouse_filter != want_filter:
		merchant_btn.mouse_filter = want_filter
	if not in_game and window.visible:
		_set_window(false)
	for id in passive_nodes:
		passive_nodes[id].visible = in_game and levels[id] > 0
	# обновляем кнопки, когда меняются монеты или части замка
	var pl: Dictionary = world.part_levels
	var sig := [world.coins, pl["left"], pl["center"], pl["right"]]
	if sig != _sig:
		_sig = sig
		_refresh_buttons()


# ---------- Окно ----------
func _toggle_window() -> void:
	if not ok:
		return
	_set_window(not window.visible)


func _set_window(open: bool) -> void:
	window.visible = open
	if menu_button != null:
		menu_button.disabled = open      # пока открыт торговец, меню выхода недоступно
	if open and ok:
		_refresh_buttons()


func _on_visibility_changed() -> void:
	if window != null and window.visible and not is_visible_in_tree():
		_set_window(false)


# Что мешает купить следующий уровень (пустая строка = можно)
func _lock_reason(id: String, lvl: int) -> String:
	var need: int = UNLOCK_APPEARANCE[id][lvl]
	if world.appearance_level() < need:
		return "нужен Форт"
	if lvl == 1 and UNLOCK_PART.has(id):
		var part: String = UNLOCK_PART[id]
		if world.part_levels[part] < 2:
			return "нужно: %s ур.2" % PART_TITLES[part]
	return ""


func _refresh_buttons() -> void:
	for id in IDS:
		var lvl: int = levels[id]
		var b: Button = buttons[id]
		if lvl >= MAX_LEVEL:
			b.text = "%s: макс." % NAMES[id]
			b.disabled = true
			continue
		var reason := _lock_reason(id, lvl)
		if reason != "":
			b.text = "%s (ур. %d)\n%s" % [NAMES[id], lvl, reason]
			b.disabled = true
			continue
		var price: int = COSTS[id][lvl]
		if price == 0:
			b.text = "%s (ур. %d)\nПолучить: бесплатно" % [NAMES[id], lvl]
			b.disabled = false
		else:
			var word := "Улучшить" if lvl > 0 else "Купить"
			b.text = "%s (ур. %d)\n%s: %d" % [NAMES[id], lvl, word, price]
			b.disabled = world.coins < price


# ---------- Покупка ----------
func _buy(id: String) -> void:
	if not _in_game():
		return
	var lvl: int = levels[id]
	if lvl >= MAX_LEVEL or _lock_reason(id, lvl) != "":
		return
	var price: int = COSTS[id][lvl]
	if world.coins < price:
		return
	world.coins -= price
	levels[id] = lvl + 1
	buy_player.play()
	_apply_click_power()
	_refresh_passives()
	world.update_ui()
	_refresh_buttons()
	_save_levels()
	world.save_game()


func _apply_click_power() -> void:
	world.click_power = CLICK_POWER[clampi(levels["hammer"], 1, MAX_LEVEL)]


# ---------- Пассивные клики ----------
func _refresh_passives() -> void:
	for id in passive_nodes:
		var lvl: int = levels[id]
		var node: TextureRect = passive_nodes[id]
		var t: Timer = passive_timers[id]
		node.visible = _in_game() and lvl > 0
		if lvl > 0 and t.is_stopped():
			t.start()
		elif lvl == 0:
			t.stop()


func _passive_hit(id: String) -> void:
	if not _in_game() or not is_visible_in_tree():
		return
	var lvl: int = levels[id]
	if lvl <= 0:
		return
	var node: TextureRect = passive_nodes[id]
	click_player.play()
	node.pivot_offset = node.size / 2.0
	var swing := create_tween()                  # взмах (потом можно заменить анимацией)
	swing.tween_property(node, "rotation", deg_to_rad(25.0), 0.1)
	swing.tween_property(node, "rotation", 0.0, 0.15)
	var layer: Node2D = world.coin_layer
	var pos: Vector2 = layer.to_local(node.get_global_rect().get_center())
	world.spawn_popup(pos)
	_fly_coin(pos, PASSIVE_POWER[id][lvl])


# Монетка сразу летит в счётчик и на земле не остаётся
func _fly_coin(pos: Vector2, amount: int) -> void:
	var layer: Node2D = world.coin_layer
	var coin: Sprite2D = COIN_SCENE.instantiate()
	layer.add_child(coin)
	coin.position = pos
	var target: Vector2 = layer.to_local(world.coin_icon.get_global_rect().get_center())
	var tween := create_tween()
	tween.tween_property(coin, "position", target, 0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_on_coin_arrived.bind(coin, amount))


func _on_coin_arrived(coin: Sprite2D, amount: int) -> void:
	if is_instance_valid(coin):
		coin.queue_free()
	world.pickup.play()
	world.add_coins(amount)      # без show_gain: счётчик под монетами только для ручных кликов


# ---------- Сохранение ----------
func _save_levels() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(levels))


func _load_levels() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return
	for id in levels.keys():
		levels[id] = clampi(int(data.get(id, START_LEVEL[id])), START_LEVEL[id], MAX_LEVEL)


# F2 в игре сбрасывает прогресс, сбрасываем и покупки торговца
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F2:
		for id in levels.keys():
			levels[id] = START_LEVEL[id]
		_save_levels()
		if ok:
			_apply_click_power()
			_refresh_passives()
			_refresh_buttons()
