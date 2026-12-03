extends Control

@onready var main_menu = $MainMenu
@onready var game = $Game
@onready var settings = $Settings
@onready var contacts = $Contacts
@onready var confirm_overlay = $Game/ConfirmOverlay
@onready var start: AudioStreamPlayer2D = $MainMenu/PlayButton/Start
@onready var slider_sound: AudioStreamPlayer2D = $Settings/MarginS/ContentS/MasterSlider/slider_sound

const SETTINGS_PATH := "user://settings.cfg"

@onready var master_slider: HSlider = $Settings/MarginS/ContentS/MasterSlider
@onready var sfx_slider: HSlider = $Settings/MarginS/ContentS/SFXSlider
@onready var music_slider: HSlider = $Settings/MarginS/ContentS/MusicSlider
@onready var fullscreen_check: CheckButton = $Settings/MarginS/ContentS/FullscreenCheck



var is_transitioning := false

func _ready() -> void:
	load_settings()
	

func _on_play_button_pressed():
	if is_transitioning:
		return
	is_transitioning = true
	start.play()

	game.visible = true
	game.modulate.a = 0.0

	var tween := create_tween()
	tween.set_parallel(true)                # анимации идут одновременно
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(main_menu, "modulate:a", 0.0, 0.6)
	tween.tween_property(game, "modulate:a", 1.0, 0.6)

	await tween.finished

	main_menu.visible = false
	main_menu.modulate.a = 1.0
	game.modulate.a = 1.0
	is_transitioning = false

func _on_exit_button_pressed():
	start.play()
	game.save_game()
	get_tree().quit()

func _on_settings_button_pressed():
	start.play()
	main_menu.visible = false
	settings.visible = true

func _on_back_button_pressed():
	start.play()
	save_settings()
	settings.visible = false
	main_menu.visible = true


func _on_fullscreen_check_toggled(toggled_on):
	start.play()
	if toggled_on:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

func _on_game_menu_button_pressed():
	start.play()
	confirm_overlay.visible = true

func _on_confirm_exit_button_pressed():
	start.play()
	game.save_game()
	confirm_overlay.visible = false
	game.visible = false
	main_menu.visible = true

func _on_stay_button_pressed():
	start.play()
	confirm_overlay.visible = false

func _on_contact_button_pressed():
	start.play()
	main_menu.visible = false
	contacts.visible = true

func _on_contacts_back_button_pressed():
	start.play()
	contacts.visible = false
	main_menu.visible = true

func set_bus_volume(bus_name: String, value: float):
	var index = AudioServer.get_bus_index(bus_name)
	AudioServer.set_bus_volume_db(index, linear_to_db(value))
	AudioServer.set_bus_mute(index, value <= 0.0)

func _on_master_slider_value_changed(value):
	set_bus_volume("Master", value)
	slider_sound.play()

func _on_music_slider_value_changed(value):
	set_bus_volume("Music", value)

func _on_sfx_slider_value_changed(value):
	slider_sound.play()
	set_bus_volume("SFX", value)

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "master", master_slider.value)
	cfg.set_value("audio", "music", music_slider.value)
	cfg.set_value("audio", "sfx", sfx_slider.value)
	cfg.set_value("video", "fullscreen", fullscreen_check.button_pressed)
	cfg.save(SETTINGS_PATH)

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return                      # файла ещё нет, остаются значения по умолчанию

	var master := float(cfg.get_value("audio", "master", 1.0))
	var music := float(cfg.get_value("audio", "music", 1.0))
	var sfx := float(cfg.get_value("audio", "sfx", 1.0))
	var fullscreen := bool(cfg.get_value("video", "fullscreen", false))

	# ставим ползунки и галочку "тихо", без сигналов и звуков
	master_slider.set_value_no_signal(master)
	music_slider.set_value_no_signal(music)
	sfx_slider.set_value_no_signal(sfx)
	fullscreen_check.set_pressed_no_signal(fullscreen)

	# а громкость и режим окна применяем сами
	set_bus_volume("Master", master)
	set_bus_volume("Music", music)
	set_bus_volume("SFX", sfx)
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_settings()
