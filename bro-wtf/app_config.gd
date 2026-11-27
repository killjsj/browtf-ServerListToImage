extends Node

const CONFIG_FILE_NAME := "config.yaml"
const DEFAULT_SERVER_PREFIX := "http://127.0.0.1:1234/"
const DEFAULT_WINDOW_MODE := "fixed_resolution"
const DEFAULT_WINDOW_WIDTH := 1200
const DEFAULT_WINDOW_HEIGHT := 800
const DEFAULT_IMAGE_RATIO_WIDTH := 1200
const DEFAULT_IMAGE_RATIO_HEIGHT := 800
const DEFAULT_IMAGE_PROVIDER := "default"
const DEFAULT_IMAGE_API_ADDRESS := "https://io.wss.moe/image"
const DEFAULT_IMGAPICN_ADDRESS := "https://imgapi.cn/api.php?fl=dongman&gs=json"
const DEFAULT_CUSTOM_SCRIPT := "custom_imgapi.ps1"
const DEFAULT_POWERSHELL_COMMAND := "pwsh"
const DEFAULT_IMAGE_MAX_RETRY_COUNT := 3
const DEFAULT_UI_TEXTS := {
	"server_list_title": "Server list:",
	"column_name": "name",
	"column_port": "port",
	"column_players": "players",
	"column_tps": "tps",
	"column_status": "status",
	"last_update": "Last update: %s",
	"image_url": "Image Url: %s",
	"image_url_placeholder": "Image Url:",
	"total_servers": "Total server:%s",
	"online_servers": "Online server:%s",
	"offline_servers": "Offline server:%s",
	"player_summary": "Player:%s / %s",
	"average_tps": "Avg Tps:%s",
	"tps_value": "tps: %d/%d",
	"server_alive": "Alive",
	"server_died": "Died",
	"server_idle_suffix": ",Last report:in Idle State,tps report not reliable",
	"server_last_update": ",Last update at:%s",
	"listener_error": "Listener failed: %s",
	"listener_change_hint": "Failed to listen:%s, try changing the URL or run as administrator",
	"listener_change_button": "change url?",
	"prefix_window_title": "prefix setter",
	"prefix_docs_button": "click to read official docs",
	"prefix_url_placeholder": "url here",
	"prefix_apply_button": "Apply"
}

var server_prefix := DEFAULT_SERVER_PREFIX
var window_mode := DEFAULT_WINDOW_MODE
var window_width := DEFAULT_WINDOW_WIDTH
var window_height := DEFAULT_WINDOW_HEIGHT
var image_ratio_width := DEFAULT_IMAGE_RATIO_WIDTH
var image_ratio_height := DEFAULT_IMAGE_RATIO_HEIGHT
var image_provider := DEFAULT_IMAGE_PROVIDER
var image_api_address := DEFAULT_IMAGE_API_ADDRESS
var imgapicn_address := DEFAULT_IMGAPICN_ADDRESS
var custom_script := DEFAULT_CUSTOM_SCRIPT
var powershell_command := DEFAULT_POWERSHELL_COMMAND
var image_max_retry_count := DEFAULT_IMAGE_MAX_RETRY_COUNT
var config_path: String
var ui_texts: Dictionary = DEFAULT_UI_TEXTS.duplicate()

func _ready() -> void:
	config_path = _get_config_path()
	if not FileAccess.file_exists(config_path):
		_save_config()
		return

	var file := FileAccess.open(config_path, FileAccess.READ)
	if file == null:
		printerr("Could not read configuration at %s: %s" % [config_path, error_string(FileAccess.get_open_error())])
		return
	var contents := file.get_as_text()
	file.close()
	var settings := _parse_yaml(contents)
	server_prefix = _get_string_setting(settings, "server", "prefix", DEFAULT_SERVER_PREFIX)
	window_mode = _get_string_setting(settings, "window", "mode", DEFAULT_WINDOW_MODE)
	if window_mode not in ["fixed_resolution", "image_ratio"]:
		printerr("Unknown window mode '%s'; using '%s'." % [window_mode, DEFAULT_WINDOW_MODE])
		window_mode = DEFAULT_WINDOW_MODE
	window_width = _get_positive_int_setting(settings, "window", "width", DEFAULT_WINDOW_WIDTH)
	window_height = _get_positive_int_setting(settings, "window", "height", DEFAULT_WINDOW_HEIGHT)
	var window_settings: Dictionary = settings.get("window", {})
	var needs_window_migration := not window_settings.has("image_ratio_width") or not window_settings.has("image_ratio_height")
	image_ratio_width = _get_positive_int_setting(settings, "window", "image_ratio_width", window_width)
	image_ratio_height = _get_positive_int_setting(settings, "window", "image_ratio_height", window_height)
	image_provider = _get_string_setting(settings, "image", "provider", DEFAULT_IMAGE_PROVIDER)
	if image_provider not in ["default", "imgapicn", "custom_powershell"]:
		printerr("Unknown image provider '%s'; using '%s'." % [image_provider, DEFAULT_IMAGE_PROVIDER])
		image_provider = DEFAULT_IMAGE_PROVIDER
	image_api_address = _get_string_setting(settings, "image", "api_address", DEFAULT_IMAGE_API_ADDRESS)
	imgapicn_address = _get_string_setting(settings, "image", "imgapicn_address", DEFAULT_IMGAPICN_ADDRESS)
	custom_script = _get_string_setting(settings, "image", "custom_script", DEFAULT_CUSTOM_SCRIPT)
	powershell_command = _get_string_setting(settings, "image", "powershell_command", DEFAULT_POWERSHELL_COMMAND)
	image_max_retry_count = _get_int_setting(settings, "image", "max_retry_count", DEFAULT_IMAGE_MAX_RETRY_COUNT)
	var configured_ui_texts: Dictionary = settings.get("ui", {})
	var needs_ui_text_migration := false
	for key in DEFAULT_UI_TEXTS:
		if not configured_ui_texts.has(key):
			needs_ui_text_migration = true
		var value: Variant = configured_ui_texts.get(key, DEFAULT_UI_TEXTS[key])
		if value is String:
			ui_texts[key] = value
		else:
			printerr("Invalid UI text for '%s'; using default." % key)
			ui_texts[key] = DEFAULT_UI_TEXTS[key]
			needs_ui_text_migration = true
	if needs_window_migration or needs_ui_text_migration:
		_save_config()

func set_server_prefix(value: String) -> void:
	server_prefix = value
	_save_config()

func get_ui_text(key: String, fallback: String = "") -> String:
	return str(ui_texts.get(key, fallback))

func get_window_size_for_image(image_size: Vector2i) -> Vector2i:
	if window_mode != "image_ratio" or image_size.x <= 0 or image_size.y <= 0:
		return Vector2i(window_width, window_height)
	var configured_size := Vector2i(image_ratio_width, image_ratio_height)
	if configured_size.x <= 0 or configured_size.y <= 0:
		return configured_size
	var scale := minf(
		float(image_ratio_width) / image_size.x,
		float(image_ratio_height) / image_size.y
	)
	return Vector2i(
		maxi(1, roundi(image_size.x * scale)),
		maxi(1, roundi(image_size.y * scale))
	)

func resolve_config_path(path: String) -> String:
	if path.is_absolute_path():
		return path
	return config_path.get_base_dir().path_join(path)

func resolve_custom_script_path(path: String) -> String:
	var resolved_path := resolve_config_path(path)
	if FileAccess.file_exists(resolved_path) or OS.has_feature("editor") or path != DEFAULT_CUSTOM_SCRIPT:
		return resolved_path

	var source := FileAccess.open("res://custom_imgapi.ps1", FileAccess.READ)
	if source == null:
		printerr("Could not read bundled custom imgapi script: %s" % error_string(FileAccess.get_open_error()))
		return resolved_path
	var destination := FileAccess.open(resolved_path, FileAccess.WRITE)
	if destination == null:
		printerr("Could not copy custom imgapi script to %s: %s" % [resolved_path, error_string(FileAccess.get_open_error())])
		source.close()
		return resolved_path
	destination.store_buffer(source.get_buffer(source.get_length()))
	source.close()
	destination.close()
	return resolved_path

func _get_config_path() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://").path_join(CONFIG_FILE_NAME)
	return OS.get_executable_path().get_base_dir().path_join(CONFIG_FILE_NAME)

func _parse_yaml(contents: String) -> Dictionary:
	var result := {}
	var section := ""
	for line in contents.split("\n"):
		var trimmed := line.strip_edges()
		if trimmed.is_empty() or trimmed.begins_with("#"):
			continue
		if not line.begins_with(" ") and trimmed.ends_with(":"):
			section = trimmed.trim_suffix(":")
			result[section] = {}
			continue
		if section.is_empty():
			continue
		var separator := trimmed.find(":")
		if separator < 0:
			continue
		var key := trimmed.substr(0, separator).strip_edges()
		var raw_value := trimmed.substr(separator + 1).strip_edges()
		var parsed_value: Variant = JSON.parse_string(raw_value)
		if parsed_value == null and raw_value != "null":
			parsed_value = raw_value
		result[section][key] = parsed_value
	return result

func _get_string_setting(settings: Dictionary, section: String, key: String, default_value: String) -> String:
	var section_settings: Dictionary = settings.get(section, {})
	var value: Variant = section_settings.get(key, default_value)
	if value is String:
		return value
	printerr("Invalid configuration value [%s] %s; using default." % [section, key])
	return default_value

func _get_int_setting(settings: Dictionary, section: String, key: String, default_value: int) -> int:
	var section_settings: Dictionary = settings.get(section, {})
	var value: Variant = section_settings.get(key, default_value)
	if value is int and value >= 0:
		return value
	if value is float and is_finite(value) and value >= 0 and value <= 2147483647 and floor(value) == value:
		return int(value)
	printerr("Invalid configuration value [%s] %s; using default." % [section, key])
	return default_value

func _get_positive_int_setting(settings: Dictionary, section: String, key: String, default_value: int) -> int:
	var value := _get_int_setting(settings, section, key, default_value)
	if value > 0:
		return value
	printerr("Configuration value [%s] %s must be greater than zero; using default." % [section, key])
	return default_value

func _save_config() -> void:
	var file := FileAccess.open(config_path, FileAccess.WRITE)
	if file == null:
		printerr("Could not save configuration at %s: %s" % [config_path, error_string(FileAccess.get_open_error())])
		return
	file.store_string("""# broWTF settings. Relative script paths are resolved from this file's directory.
# In the editor this file is next to project.godot; in an exported build it is next to the executable.

server:
  # HttpListener prefix for server updates and screenshots.
  prefix: %s

window:
  # Select fixed_resolution or image_ratio. image_ratio preserves the downloaded image ratio.
  mode: %s
  # Window size used by fixed_resolution mode.
  width: %d
  height: %d
  # Maximum bounds used by image_ratio mode.
  image_ratio_width: %d
  image_ratio_height: %d

image:
  # Select: default (direct image response), imgapicn (JSON with imgurl), or custom_powershell.
  provider: %s
  # Direct image endpoint used by the default provider.
  api_address: %s
  # JSON API endpoint used by the imgapicn provider.
  imgapicn_address: %s
  # Custom script must write a direct image URL to stdout as its final output line.
  custom_script: %s
  # PowerShell executable name or absolute path, e.g. pwsh or powershell.exe.
  powershell_command: %s
  # Number of retries after an image request fails.
  max_retry_count: %d
""" % [
		JSON.stringify(server_prefix),
		JSON.stringify(window_mode),
		window_width,
		window_height,
		image_ratio_width,
		image_ratio_height,
		JSON.stringify(image_provider),
		JSON.stringify(image_api_address),
		JSON.stringify(imgapicn_address),
		JSON.stringify(custom_script),
		JSON.stringify(powershell_command),
		image_max_retry_count
	])
	var contents := """ui:
  # Override any UI string to translate or customize it. Keep format tokens such as %s and %d.
"""
	for key in DEFAULT_UI_TEXTS:
		contents += "  %s: %s\n" % [key, JSON.stringify(ui_texts.get(key, DEFAULT_UI_TEXTS[key]))]
	file.store_string(contents)
	file.close()
