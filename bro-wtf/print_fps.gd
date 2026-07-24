extends Node

func _ready():
	var timer = Timer.new()
	timer.wait_time = 1.0
	timer.one_shot = false
	timer.timeout.connect(_print_fps)
	add_child(timer)
	timer.start()

func _print_fps():
	pass
	#print("FPS: ", Engine.get_frames_per_second())
