class_name serverData
extends RefCounted

@export var serverName:String = ""
@export var port:String = ""
@export var player:int = 0
@export var maxplayer:int = 0
@export var tps:int = 0
@export var maxtps:int = 0
@export var id:int = -1
@export var idle:bool = false
var LastUpdated:float

func FromDict(dict:Dictionary,lastUpdated:float = Time.get_unix_time_from_system()):
	maxtps = dict.get("maxtps",maxtps)
	tps = dict.get("tps",tps)
	maxplayer = dict.get("maxplayer",maxplayer)
	player = dict.get("player",player)
	serverName = dict.get("servername",serverName)
	port = dict.get("port",port)
	id = dict.get("id",id)
	idle = dict.get("idle",idle)
	if idle:
		tps = maxtps
	LastUpdated = lastUpdated

var Alive:bool:
	get:
		return Time.get_unix_time_from_system() - LastUpdated < 600

var status:String:
	get:
		var scene_tree := Engine.get_main_loop() as SceneTree
		var app_config: Node = scene_tree.root.get_node_or_null("AppConfig") if scene_tree != null else null
		var died_text := "Died"
		var alive_text := "Alive"
		var idle_suffix := ",Last report:in Idle State,tps report not reliable"
		var last_update_format := ",Last update at:%s"
		if app_config != null:
			died_text = str(app_config.call("get_ui_text", "server_died", died_text))
			alive_text = str(app_config.call("get_ui_text", "server_alive", alive_text))
			idle_suffix = str(app_config.call("get_ui_text", "server_idle_suffix", idle_suffix))
			last_update_format = str(app_config.call("get_ui_text", "server_last_update", last_update_format))
		var SupposedDiedstr:String = died_text
		if(Alive):
			SupposedDiedstr = alive_text
		if(idle):
			SupposedDiedstr += idle_suffix
		return "%s%s" % \
			[SupposedDiedstr,last_update_format % Time.get_datetime_string_from_unix_time((LastUpdated + 60 *Time.get_time_zone_from_system()["bias"]),true)]
