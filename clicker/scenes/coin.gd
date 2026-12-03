extends Sprite2D

@onready var player: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	player.play("coin_spin")
	# у каждой монетки свой стартовый момент, чтобы они не блестели синхронно
	player.seek(randf() * player.current_animation_length, true)
