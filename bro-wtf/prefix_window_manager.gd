extends Window
class_name prefix_window_manager

@export var despt:Label
@export var url:LineEdit
var reason:String:
	get:
		return _reason
	set(value):
		despt.text = value
		_reason = value
var _reason:String

signal OnApplyNewPrefix(prefix:String)
func _on_button_pressed() -> void:
	self.hide()
	emit_signal("OnApplyNewPrefix",url.text)

@onready var before_sleep := OS.low_processor_usage_mode_sleep_usec

func _on_focus_entered() -> void:
	OS.low_processor_usage_mode_sleep_usec = 6900


func _on_focus_exited() -> void:
	OS.low_processor_usage_mode_sleep_usec = before_sleep
