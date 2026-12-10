class_name BuildingStage
extends Resource

enum Appear { NONE, FADE, POP, RISE }   # нет, проявление, «выпрыгивание», рост снизу

@export var texture: Texture2D          # пусто = заглушка
@export var rect := Rect2()             # позиция и размер от нижнего центра экрана (0 = по умолчанию)
@export var appear: Appear = Appear.POP
@export var appear_time := 0.4
