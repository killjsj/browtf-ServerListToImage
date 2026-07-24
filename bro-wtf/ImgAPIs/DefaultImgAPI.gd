class_name defaultIMGApi
extends ImgApiBase
var HttpClientWithLog := preload("res://misc/HttpClientWithRedirectLog.cs")
var HttpResponse := preload("res://misc/HttpResponse.cs")
@export var ImageAPIAddress:String = "";
@onready var ImageAPIClient := HttpClientWithLog.new();
var LastDoneCallback:Callable
var headers:Dictionary[String,String] = {
	"Accept": "image/png,image/webp,image/bmp,image/jpeg"
}
func _ready() -> void:
	add_child(ImageAPIClient)
	ImageAPIClient.OnHTTPReqDone.connect(self._http_request_completed)
	ImageAPIClient.OnHTTPReqError.connect(self._http_request_error)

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
		ImageAPIClient.Get(ImageAPIAddress,headers)
	else:
		tryCount = 0
		print("give up to retry!")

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
	
	if(lastReq.body.size() > 0):
		var image := BodyToImg.bytesToImage(lastReq.body)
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
	GetNewImage()
