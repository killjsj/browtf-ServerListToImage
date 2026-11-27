class_name imgapicnIMGApi
extends ImgApiBase
var HttpClientWithLog := preload("res://misc/HttpClientWithRedirectLog.cs")
var HttpResponse := preload("res://misc/HttpResponse.cs")
@export var ImageAPIAddress:String = "https://imgapi.cn/api.php?fl=dongman&gs=json";
@onready var DownloadImgHttpClient := HttpClientWithLog.new();
@onready var ImgJsonHttpClient := HTTPRequest.new();
var LastDoneCallback:Callable
var headers:Dictionary[String,String] = {
	"Accept": "application/json"
}
func _ready() -> void:
	add_child(DownloadImgHttpClient)
	add_child(ImgJsonHttpClient)
	DownloadImgHttpClient.OnHTTPReqDone.connect(self._http_request_completed)
	DownloadImgHttpClient.OnHTTPReqError.connect(self._http_request_error)
	ImgJsonHttpClient.request_completed.connect(self._request_completed)

var tryCount:int = 0
@export var MaxTryCount:int =3

var ImageTargetUrl:String = ""

func DownloadGetNewImage(url:String) -> Error:
	ImageTargetUrl = url
	print("Downloading image from:", ImageTargetUrl)
	DownloadImgHttpClient.Get(url,headers)
	return Error.OK

func retry()->void:
	tryCount += 1
	if(tryCount <= MaxTryCount):
		var Aheaders:Array
		print("retrying")
		for n in headers:
			var v = headers[n]
			Aheaders.append("%s: %s" % [n,v])
		ImgJsonHttpClient.request(ImageAPIAddress,Aheaders)
	else:
		tryCount = 0
		print("give up to retry!")

func _http_request_error(redirects:Dictionary) -> void:
	printerr('failed to download image! try %s of %s' % [tryCount,MaxTryCount])
	if(redirects.size() > 0):
		for n in redirects:
			var r = redirects[n]
			print("%s: %s" % [n,r])
	var s := Engine.capture_script_backtraces(true)
	for n in s:
		print(s)
	retry()

func _http_request_completed(redirects:Dictionary) -> void:
	for i in redirects:
		var response = redirects[i]
		print("Url:%s" % i)
	
	var lastReq = redirects.values()[-1]
	
	if(lastReq.body.size() > 0):
		var content_types: Array = lastReq.headers.get("Content-Type", [])
		var content_type := str(content_types[0]) if not content_types.is_empty() else ""
		var image := BodyToImg.bytesToImage(lastReq.body, content_type)
		if(image != null):
			LastDoneCallback.call_deferred(image,redirects)
			tryCount = 0
		else:
			printerr('failed to download image!')
			var s := Engine.capture_script_backtraces(true)
			for n in s:
				print(s)
			retry()
	else:
		printerr('failed to download image!')
		var s := Engine.capture_script_backtraces(true)
		for n in s:
			print(s)
		retry()
	
func _request_completed(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray):
	var j = JSON.parse_string(body.get_string_from_utf8())
	if(j is Dictionary):
		if(j.has("imgurl") && typeof(j["imgurl"]) == TYPE_STRING):
			var url:String = j["imgurl"]
			DownloadGetNewImage(url)
	pass
	
func startGetImage(doneCallback:Callable) -> void:
	LastDoneCallback = doneCallback
	var Aheaders:PackedStringArray
	for n in headers:
		var v = headers[n]
		Aheaders.append("%s: %s" % [n,v])
	ImgJsonHttpClient.request(ImageAPIAddress,Aheaders)
	
