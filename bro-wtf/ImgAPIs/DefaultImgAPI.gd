class_name defaultIMGApi
extends ImgApiBase
var HttpClientWithLog := preload("res://misc/HttpClientWithRedirectLog.cs")
var HttpResponse := preload("res://misc/HttpResponse.cs")
@export var ImageAPIAddress:String = "";
@onready var ImageAPIClient := HttpClientWithLog.new();
var ImgJsonHttpClient: HTTPRequest
var LastDoneCallback:Callable
var ImageProvider := "default"
var ImgApiCnAddress := ""
var CustomScriptPath := ""
var PowerShellCommand := "pwsh"
var CustomScriptThread: Thread
var headers:Dictionary[String,String] = {
	"Accept": "image/png,image/webp,image/bmp,image/jpeg"
}
func _ready() -> void:
	var app_config: Node = get_node_or_null("/root/AppConfig")
	if app_config != null:
		ImageProvider = str(app_config.get("image_provider"))
		ImageAPIAddress = str(app_config.get("image_api_address"))
		ImgApiCnAddress = str(app_config.get("imgapicn_address"))
		CustomScriptPath = str(app_config.call("resolve_custom_script_path", app_config.get("custom_script")))
		PowerShellCommand = str(app_config.get("powershell_command"))
		MaxTryCount = int(app_config.get("image_max_retry_count"))
	add_child(ImageAPIClient)
	ImageAPIClient.OnHTTPReqDone.connect(self._http_request_completed)
	ImageAPIClient.OnHTTPReqError.connect(self._http_request_error)
	if ImageProvider == "imgapicn":
		ImgJsonHttpClient = HTTPRequest.new()
		add_child(ImgJsonHttpClient)
		ImgJsonHttpClient.request_completed.connect(_imgapicn_request_completed)

func _exit_tree() -> void:
	if CustomScriptThread != null and CustomScriptThread.is_started():
		CustomScriptThread.wait_to_finish()

var tryCount:int = 0
@export var MaxTryCount:int =3

func GetNewImage() -> Error:
	print("Downloading image from:", ImageAPIAddress)
	ImageAPIClient.Get(ImageAPIAddress,headers)
	return Error.OK

func retry()->void:
	tryCount += 1
	if(tryCount <= MaxTryCount):
		print("retrying")
		_request_image()
	else:
		tryCount = 0
		print("give up to retry!")

func _request_image() -> void:
	match ImageProvider:
		"default":
			GetNewImage()
		"imgapicn":
			var request_headers := PackedStringArray(["Accept: application/json"])
			var error := ImgJsonHttpClient.request(ImgApiCnAddress, request_headers)
			if error != OK:
				printerr("Could not request imgapicn API: %s" % error_string(error))
				retry()
		"custom_powershell":
			_run_custom_imgapi()
		_:
			printerr("Unsupported image provider: %s" % ImageProvider)

func _imgapicn_request_completed(result: int, response_code: int, _response_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		printerr("imgapicn request failed (result %s, HTTP %s)." % [result, response_code])
		retry()
		return
	var response: Variant = JSON.parse_string(body.get_string_from_utf8())
	if response is Dictionary and response.get("imgurl") is String:
		var url: String = response["imgurl"]
		if url.begins_with("https://") or url.begins_with("http://"):
			print("Downloading image from:", url)
			ImageAPIClient.Get(url, headers)
			return
	printerr("imgapicn response did not contain a valid 'imgurl'.")
	retry()

func _run_custom_imgapi() -> void:
	if CustomScriptThread != null and CustomScriptThread.is_started():
		return
	CustomScriptThread = Thread.new()
	var error := CustomScriptThread.start(_execute_custom_imgapi)
	if error != OK:
		printerr("Could not start custom imgapi script: %s" % error_string(error))
		retry()

func _execute_custom_imgapi() -> void:
	var output: Array[String] = []
	var exit_code := OS.execute(PowerShellCommand, [
		"-NoLogo",
		"-NoProfile",
		"-NonInteractive",
		"-File",
		CustomScriptPath
	], output, true)
	var image_url := ""
	var output_text := "\n".join(PackedStringArray(output))
	for line in output:
		var candidate := str(line).strip_edges()
		if candidate.begins_with("https://") or candidate.begins_with("http://"):
			image_url = candidate
	call_deferred("_on_custom_imgapi_completed", exit_code, image_url, output_text)

func _on_custom_imgapi_completed(exit_code: int, image_url: String, output_text: String) -> void:
	if CustomScriptThread != null and CustomScriptThread.is_started():
		CustomScriptThread.wait_to_finish()
	if exit_code != 0 or image_url.is_empty():
		printerr("Custom imgapi script failed (exit code %s). Output: %s" % [exit_code, output_text])
		retry()
		return
	print("Downloading image from custom imgapi URL:", image_url)
	ImageAPIClient.Get(image_url, headers)

func _http_request_error(redirects:Dictionary) -> void:
	printerr('failed to download image! try %s of %s' % [tryCount,MaxTryCount])
	var s := Engine.capture_script_backtraces(true)
	for n in s:
		print(s)
	retry()

func _http_request_completed(redirects:Dictionary) -> void:
	for i in redirects:
		var response = redirects[i]
		print("Url:%s" % i)
	
	var lastReq = redirects.values()[-1]
	if lastReq.ResponseCode < 200 or lastReq.ResponseCode >= 300:
		printerr("Image request failed with HTTP %s from %s" % [lastReq.ResponseCode, lastReq.Url])
		retry()
		return
	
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
	
func startGetImage(doneCallback:Callable) -> void:
	LastDoneCallback = doneCallback
	_request_image()
