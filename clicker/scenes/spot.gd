extends Control

signal buy_pressed          # "кнопку Купить нажали" - сообщаем наружу

@onready var circle: Panel = $Circle
@onready var buy_button: Button = $BuyButton


func _ready() -> void:
	buy_button.visible = false
	buy_button.pressed.connect(_on_buy_button_pressed)


func _process(_delta: float) -> void:
	var mouse := get_global_mouse_position()
	# кнопка показывается, пока мышь над кругляшом...
	var hovered := circle.get_global_rect().has_point(mouse)
	# ...а если кнопка уже видна, то и пока мышь над ней
	if buy_button.visible:
		hovered = hovered or buy_button.get_global_rect().has_point(mouse)
	buy_button.visible = hovered


func set_price(price: int, is_upgrade: bool = false) -> void:
	var word := "Улучшить" if is_upgrade else "Купить"
	if price == 0:
		buy_button.text = word + "\nБесплатно"
	else:
		buy_button.text = word + "\n%d" % price


func _on_buy_button_pressed() -> void:
	buy_pressed.emit()
