class_name content_manager
extends Control
@export var imgapi:ImgApiBase
@export var table:TableContainer
@export var lastupdateText:String
@export var lastupdate:Label
@export var ImageURLText:String
@export var ImageURL:Label
@export var serverPrefab:PackedScene
@export var conclusPrefab:PackedScene
var ServerStateListenerClass := preload("res://ServerStateListener.cs")
@export var serverstate:Control

@export var screenWidth:int:
	set(value):
		_screenWidth = value
		_apply_window_size()
	get:
		return _screenWidth
var _screenWidth:int
	
@export var screenHeight:int:
	set(value):
		_screenHeight = value
		_apply_window_size()
	get:
		return _screenHeight
var _screenHeight:int
var _window_mode := "fixed"
var _current_image_size := Vector2i.ZERO
var _app_config: Node

var instantiatedItems:Array[Node] = []
var CacheServerList: Array[serverData] = []

@export var ConclusionNode:HFlowContainer
var _conclusion_nodes: Array[Node] = []

func _ready() -> void:
	_app_config = get_node_or_null("/root/AppConfig")
	if _app_config != null:
		_window_mode = str(_app_config.get("window_mode"))
		screenWidth = int(_app_config.get("window_width"))
		screenHeight = int(_app_config.get("window_height"))
	_apply_window_size()
	_apply_localized_static_text()
	lastupdateText = _ui_text("last_update", lastupdateText)
	ImageURLText = _ui_text("image_url", ImageURLText)
	ImageURL.text = _ui_text("image_url_placeholder", "Image Url:")
	_refresh_uis()
	GetNewImage()

func _apply_window_size() -> void:
	if _screenWidth <= 0 or _screenHeight <= 0:
		return
	var target_size := Vector2i(_screenWidth, _screenHeight)
	if _window_mode == "image_ratio" and _app_config != null:
		target_size = Vector2i(
			int(_app_config.get("image_ratio_width")),
			int(_app_config.get("image_ratio_height"))
		)
		if _current_image_size.x > 0:
			target_size = _app_config.call("get_window_size_for_image", _current_image_size)
	if DisplayServer.window_get_size() != target_size:
		DisplayServer.window_set_size(target_size)

func _ui_text(key: String, fallback: String) -> String:
	var app_config: Node = _app_config
	if app_config == null:
		app_config = get_node_or_null("/root/AppConfig")
	if app_config != null:
		return str(app_config.call("get_ui_text", key, fallback))
	return fallback

func _apply_localized_static_text() -> void:
	var labels := {
		"../PanelContainer/VBoxContainer/Main/PanelContainer/VBoxContainer/PanelContainer/title": ["server_list_title", "Server list:"],
		"../PanelContainer/VBoxContainer/detailed/VBoxContainer/table/HBoxContainer/PanelContainer/name": ["column_name", "name"],
		"../PanelContainer/VBoxContainer/detailed/VBoxContainer/table/HBoxContainer/PanelContainer2/port": ["column_port", "port"],
		"../PanelContainer/VBoxContainer/detailed/VBoxContainer/table/HBoxContainer/PanelContainer3/players": ["column_players", "players"],
		"../PanelContainer/VBoxContainer/detailed/VBoxContainer/table/HBoxContainer/PanelContainer4/tps": ["column_tps", "tps"],
		"../PanelContainer/VBoxContainer/detailed/VBoxContainer/table/HBoxContainer/PanelContainer5/status": ["column_status", "status"]
	}
	for path in labels:
		var label: Node = get_node_or_null(path)
		if label != null:
			label.set("text", _ui_text(labels[path][0], labels[path][1]))

func _on_control_on_flush_servers(ServerList: Array) -> void:
	CacheServerList.clear()
	for item in ServerList:
		var dict:Dictionary = item
		var server:serverData = serverData.new()
		server.FromDict(dict)
		CacheServerList.append(server)
	_refresh_uis()

signal OnUpdateUI(instantiatedItems:Array[Node])

func _ensure_server_row_count(count: int) -> void:
	while instantiatedItems.size() < count:
		var node = serverPrefab.instantiate()
		table.add_child(node)
		instantiatedItems.append(node)
	while instantiatedItems.size() > count:
		var n = instantiatedItems.pop_back()
		if is_instance_valid(n):
			n.queue_free()

func _ensure_conclusion_count(count: int) -> void:
	while _conclusion_nodes.size() < count:
		var node = conclusPrefab.instantiate()
		ConclusionNode.add_child(node)
		_conclusion_nodes.append(node)
	while _conclusion_nodes.size() > count:
		var n = _conclusion_nodes.pop_back()
		if is_instance_valid(n):
			n.queue_free()

func _set_conclusion_text(index: int, text: String) -> void:
	if index >= _conclusion_nodes.size():
		return
	var node = _conclusion_nodes[index]
	for n in node.get_children():
		if n is RichTextLabel:
			n.text = text
			return

func _refresh_uis():
	var avgTps: float = 0.0
	var Maxplayers: int = 0
	var players: int = 0
	var Maxserver: int = CacheServerList.size()
	var onlineserver: int = 0

	_ensure_server_row_count(Maxserver)

	for idx in range(Maxserver):
		var server = CacheServerList[idx]
		avgTps += server.tps
		Maxplayers += server.maxplayer
		players += server.player
		if server.Alive:
			onlineserver += 1
		_apply_server_data(instantiatedItems[idx], server)

	var div = maxi(onlineserver, 1)
	avgTps = avgTps / div

	_ensure_conclusion_count(5)
	_set_conclusion_text(0, _ui_text("total_servers", "Total server:%s") % Maxserver)
	_set_conclusion_text(1, _ui_text("online_servers", "Online server:%s") % onlineserver)
	_set_conclusion_text(2, _ui_text("offline_servers", "Offline server:%s") % (Maxserver - onlineserver))
	_set_conclusion_text(3, _ui_text("player_summary", "Player:%s / %s") % [Maxplayers, players])
	_set_conclusion_text(4, _ui_text("average_tps", "Avg Tps:%s") % avgTps)

	lastupdate.text = lastupdateText % Time.get_datetime_string_from_system(false, true)
	table.refresh()
	OnUpdateUI.emit(instantiatedItems)

func _apply_server_data(node: Node, server: serverData) -> void:
	_apply_server_data_recursive(node, server.serverName, server.port, server.player,
		server.maxplayer, server.tps, server.maxtps, server.status)

func _apply_server_data_recursive(node: Node, servername: String, port: String,
		player: int, maxplayer: int, tps: int, maxtps: int, status: String) -> void:
	for n in node.get_children():
		var r = n as RichTextLabel
		match n.name:
			"name":
				r.text = servername
			"port":
				r.text = port
			"players":
				r.text = "%d/%d" % [player, maxplayer]
			"tpsCount":
				r.text = _ui_text("tps_value", "tps: %d/%d") % [tps, maxtps]
			"status":
				r.text = status
		if n.name == "tpsStick" and n is Panel:
			var stick = n as Panel
			var ratio: float = 0.0
			if maxtps > 0:
				ratio = clamp(float(tps) / float(maxtps), 0.0, 1.0)
			stick.anchor_right = 0.018 + (0.9 - 0.018) * ratio
			var red = Color.RED
			var cyan = Color("#00abc9")
			var new_color = red.lerp(cyan, ratio)
			var style = stick.get_theme_stylebox("panel")
			if style is StyleBoxFlat:
				style.bg_color = new_color
			else:
				style = StyleBoxFlat.new()
				style.corner_radius_top_left = 5
				style.corner_radius_top_right = 5
				style.corner_radius_bottom_right = 5
				style.corner_radius_bottom_left = 5
				style.bg_color = new_color
				stick.add_theme_stylebox_override("panel", style)
		if n.get_child_count() > 0:
			_apply_server_data_recursive(n, servername, port, player, maxplayer, tps, maxtps, status)

func _on_control_on_update_server(serverInfo: Dictionary) -> void:
	var sid = serverInfo["id"]
	var found = false
	for item in CacheServerList:
		if item != null and item.id == sid:
			item.FromDict(serverInfo)
			found = true
			break
	if !found:
		var newdata: serverData = serverData.new()
		newdata.FromDict(serverInfo)
		CacheServerList.append(newdata)
	_refresh_uis()

func _on_control_on_delete_servers(Server: int) -> void:
	for item in CacheServerList:
		if item != null and item.id == Server:
			CacheServerList.erase(item)
			_refresh_uis()
			break

signal OnImgAccquired(texture:ImageTexture)

func GetNewImage() -> void:
	imgapi.startGetImage(done)

func done(image:Image,redirects:Dictionary) -> void:
	_current_image_size = Vector2i(image.get_width(), image.get_height())
	_apply_window_size()
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	emit_signal("OnImgAccquired", texture)
	var url:String = redirects.values()[-1].Url
	if(url != ""):
		ImageURL.text = ImageURLText % url

func _on_control_after_get_screenshot() -> void:
	GetNewImage()

var dialog:AcceptDialog

@export var prefabOfWindow:PackedScene
var prefixWindow:prefix_window_manager
const change_url_action := "change_url"
func _on_control_on_http_listener_failed(info: String, isNeedChangeUrl: bool) -> void:
	if(dialog == null):
		dialog = AcceptDialog.new()
		dialog.add_button(_ui_text("listener_change_button", "change url?"),true,change_url_action)
		dialog.custom_action.connect(_custom_action)
		dialog.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_SCREEN_WITH_MOUSE_FOCUS
		self.get_parent().add_child(dialog)
	dialog.dialog_text = _ui_text("listener_error", "Listener failed: %s") % info
	dialog.show()
	if(isNeedChangeUrl):
		openUrlWindow(_ui_text("listener_change_hint", "Failed to listen:%s, try changing the URL or run as administrator") % serverstate.HttpListenerPrefix)
func _custom_action(action: StringName):
	if(action == change_url_action):
		openUrlWindow(_ui_text("listener_change_hint", "Failed to listen:%s, try changing the URL or run as administrator") % serverstate.HttpListenerPrefix)
	
func openUrlWindow(reason:String):
	if(prefixWindow == null):
		var res := prefabOfWindow.instantiate()
		self.add_child(res)
		if(res is prefix_window_manager):
			prefixWindow = res
			res.OnApplyNewPrefix.connect(_onApplyNewPrefix)
			
	prefixWindow.reason = reason
	prefixWindow.show()

func _onApplyNewPrefix(prefix:String) -> void:
	serverstate.HttpListenerPrefix = prefix
	get_node("/root/AppConfig").call("set_server_prefix", prefix)
	serverstate.TryInit()
