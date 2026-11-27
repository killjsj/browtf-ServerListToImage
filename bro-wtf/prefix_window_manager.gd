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

func _ready() -> void:
	var app_config: Node = get_node_or_null("/root/AppConfig")
	if app_config == null:
		return
	title = str(app_config.call("get_ui_text", "prefix_window_title", "prefix setter"))
	get_node("Control/PanelContainer/VBoxContainer/LinkButton").set(
		"text", app_config.call("get_ui_text", "prefix_docs_button", "click to read official docs"))
	url.placeholder_text = str(app_config.call("get_ui_text", "prefix_url_placeholder", "url here"))
	get_node("Control/PanelContainer/VBoxContainer/HBoxContainer/Button").set(
		"text", app_config.call("get_ui_text", "prefix_apply_button", "Apply"))

func _on_button_pressed() -> void:
	self.hide()
	emit_signal("OnApplyNewPrefix",url.text)

@onready var before_sleep := OS.low_processor_usage_mode_sleep_usec

func _on_focus_entered() -> void:
	OS.low_processor_usage_mode_sleep_usec = 6900


func _on_focus_exited() -> void:
	OS.low_processor_usage_mode_sleep_usec = before_sleep
