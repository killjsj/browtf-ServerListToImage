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
	LastUpdated = lastUpdated

var Alive:bool:
	get:
		return Time.get_unix_time_from_system() - LastUpdated < 600

var status:String:
	get:
		var SupposedDiedstr:String = "Died"
		if(Alive):
			SupposedDiedstr = "Alive"
		if(idle):
			SupposedDiedstr += ",Last report:in Idle State,tps report not reliable"
		return "%s,Last update at:%s" % \
			[SupposedDiedstr,Time.get_datetime_string_from_unix_time((LastUpdated + 60 *Time.get_time_zone_from_system()["bias"]),true)]
