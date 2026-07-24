using Godot;
using Godot.Collections;
using System;
using System.Collections;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Threading;
using Array = Godot.Collections.Array;
using HttpClient = Godot.HttpClient;

public partial class ServerStateListener : Control
{
    public static HttpListener listener;
    public static bool Inited = false;
    public Godot.Mutex SyncLock = new();
    public Godot.Mutex EncodeLock = new();
    public Queue<string> FlushQueue = new();
    public Queue<byte[]> ScreenshotDataQueue = new();
    public Queue<Image> RawImageQueue = new();
    public Queue<byte[]> EncodedDataQueue = new();
    public Queue<string> putQueue = new();
    public Queue<string> deleteQueue = new();
    [Signal]
    public delegate void OnHttpListenerFailedEventHandler(string info, bool isNeedChangeUrl);
    [Signal]
    public delegate void OnUpdateServerEventHandler(Dictionary serverInfo);
    [Signal]
    public delegate void OnFlushServersEventHandler(Array ServerList);
    [Signal]
    public delegate void OnDeleteServersEventHandler(int Server);
    [Signal]
    public delegate void AfterGetScreenshotEventHandler();
    public GodotThread thread = new();
    public GodotThread encoderThread = new();
    public Control targetControl;
    public bool isNeedScreenShot = false;
    public bool isStoping = false;
    CancellationTokenSource cancellationToken;
    [Export]
    public string HttpListenerPrefix = "http://127.0.0.1:1234/";
    private int _cid = 0;
    public int nid { get { _cid++; return _cid; } }
    public void TryInit()
    {
        if (!Inited)
        {
            try
            {
                cancellationToken = new();
                listener = new();
                listener.Prefixes.Add(HttpListenerPrefix);
                listener.Start();
                isStoping = false;
                encoderThread.Start(Callable.From(EncodeThread));
                thread.Start(Callable.From(HTTPListenThread));
                Inited = true;
            }
            catch (Exception e)
            {
                bool isneedchanged = e is HttpListenerException he && he.ErrorCode == 5;
                if (e is ArgumentException) isneedchanged = true;
                EmitSignalOnHttpListenerFailed(e.ToString(), isneedchanged);
            }
        }
        else
        {
            GD.PrintErr("Twice init!Regening args");
            isStoping = true;
            listener.Stop();
            cancellationToken.Cancel();

            thread.WaitToFinish();
            encoderThread.WaitToFinish();

            listener.Abort();
            cancellationToken.Dispose();
            Inited = false;
            TryInit();
        }
    }
    public override void _Ready()
    {
        targetControl = this;
        if (targetControl == null) { GD.PrintErr("[_Ready]targetControl == null"); return; }
        TryInit();
    }

    public override void _ExitTree()
    {
        isStoping = true;
        listener.Stop();
        cancellationToken.Cancel();

        thread.WaitToFinish();
        encoderThread.WaitToFinish();

        listener.Abort();
        cancellationToken.Dispose();

        Inited = false;
        base._ExitTree();
    }
    public async void HTTPListenThread()
    {
        cancellationToken.Token.ThrowIfCancellationRequested();
        try
        {
            while (!isStoping)
            {

                if (targetControl == null) { GD.PrintErr("[HTTPListenThread]targetControl == null"); return; }
                var context = await listener.GetContextAsync();
                if (context != null)
                {
                    var req = context.Request;
                    if (req.Url.Segments.Length == 2 && req.Url.Segments.Last() == "favicon.ico")
                    {
                        context.Response.StatusCode = 404;
                        context.Response.Close();
                        continue;
                    }
                    var logstr = $"[HTTP] Request in! Method:{req.HttpMethod} IP:{req.RemoteEndPoint} context.User.Identity:{context.User?.Identity} req.Url:{req.Url}";
                    GD.Print(logstr);

                    if (req.HttpMethod == "POST")
                    {
                        ProcessPostReq(context, req);
                    }
                    else if (req.HttpMethod == "GET")
                    {
                        ProcessGetReq(context, req);
                    }
                    else if (req.HttpMethod == "PUT")
                    {
                        ProcessPutReq(context, req);
                    }
                    else if (req.HttpMethod == "DELETE")
                    {
                        ProcessDeleteReq(context, req);
                    }
                    GD.Print($"[HTTP] Request out:Method:{req.HttpMethod} IP:{req.RemoteEndPoint} context.User.Identity:{context.User?.Identity} with result code:{context.Response.StatusCode}");
                }

            }
        }
        catch (Exception e)
        {
            if (e is HttpListenerException es && es.ErrorCode == 995)
            {
                return;
            }
            GD.PrintErr(e);
        }
    }
    private void ProcessDeleteReq(HttpListenerContext context, HttpListenerRequest req)
    {
        if (req.HasEntityBody)
        {
            var s = req.InputStream;
            var enc = req.ContentEncoding;
            var reader = new System.IO.StreamReader(s, enc);
            string js = reader.ReadToEnd();
            {
                SyncLock.Lock();
                deleteQueue.Enqueue(js);
                SyncLock.Unlock();
            }
            reader.Close();
            s.Close();

            HttpListenerResponse response = context.Response;
            response.StatusCode = 200;
            string responseString = "OK";
            byte[] buffer = System.Text.Encoding.UTF8.GetBytes(responseString);
            response.ContentLength64 = buffer.Length;
            System.IO.Stream output = response.OutputStream;
            output.Write(buffer, 0, buffer.Length);
            output.Close();
        }
    }
    private void ProcessGetReq(HttpListenerContext context, HttpListenerRequest req)
    {
        var url = req.Url;
        HttpListenerResponse response = context.Response;
        if (url.AbsoluteUri.Last() == '/')
        {
            var nom = url.AbsoluteUri.SkipLast(1);
            var s = new string(nom.ToArray());
            url = new Uri(s);
        }
        if (url.Segments.Length == 2 && url.Segments[1] == "getId")
        {
            Dictionary jsondata = new Dictionary()
            {
              {"id",nid}
            };
            var json = Json.Stringify(jsondata);
            byte[] err = System.Text.Encoding.UTF8.GetBytes(json);
            response.StatusCode = 200;
            response.ContentLength64 = err.Length;
            response.OutputStream.Write(err, 0, err.Length);
        }
        else
        {
            isNeedScreenShot = true;
            byte[] pngBytes = null;
            var timeout = DateTime.UtcNow.AddSeconds(3);
            while (DateTime.UtcNow < timeout)
            {
                if (SyncLock.TryLock())
                {
                    bool hasData = ScreenshotDataQueue.TryDequeue(out pngBytes);
                    SyncLock.Unlock();
                    if (hasData) break;
                }
                System.Threading.Thread.Sleep(10);
            }
            if (pngBytes != null)
            {
                response.StatusCode = 200;
                response.ContentType = "image/png";
                response.ContentLength64 = pngBytes.Length;
                response.OutputStream.Write(pngBytes, 0, pngBytes.Length);
            }
            else
            {
                response.StatusCode = 500;
                byte[] err = System.Text.Encoding.UTF8.GetBytes("Screenshot timeout");
                response.ContentLength64 = err.Length;
                response.OutputStream.Write(err, 0, err.Length);
            }
            response.OutputStream.Close();
            response.Close();
        }
    }
    private void ProcessPutReq(HttpListenerContext context, HttpListenerRequest req)
    {
        if (req.HasEntityBody)
        {
            var s = req.InputStream;
            var enc = req.ContentEncoding;
            var reader = new System.IO.StreamReader(s, enc);
            string js = reader.ReadToEnd();
            {
                SyncLock.Lock();
                putQueue.Enqueue(js);
                SyncLock.Unlock();
            }
            reader.Close();
            s.Close();

            HttpListenerResponse response = context.Response;
            response.StatusCode = 200;
            string responseString = "OK";
            byte[] buffer = System.Text.Encoding.UTF8.GetBytes(responseString);
            response.ContentLength64 = buffer.Length;
            System.IO.Stream output = response.OutputStream;
            output.Write(buffer, 0, buffer.Length);
            output.Close();
        }
    }
    private void ProcessPostReq(HttpListenerContext context, HttpListenerRequest req)
    {
        if (req.HasEntityBody)
        {
            var s = req.InputStream;
            var enc = req.ContentEncoding;
            var reader = new System.IO.StreamReader(s, enc);
            string js = reader.ReadToEnd();
            {
                SyncLock.Lock();
                FlushQueue.Enqueue(js);
                SyncLock.Unlock();
            }
            reader.Close();
            s.Close();
            HttpListenerResponse response = context.Response;
            response.StatusCode = 200;
            string responseString = "OK";
            byte[] buffer = System.Text.Encoding.UTF8.GetBytes(responseString);
            response.ContentLength64 = buffer.Length;
            System.IO.Stream output = response.OutputStream;
            output.Write(buffer, 0, buffer.Length);
            output.Close();
        }
    }
    public override void _PhysicsProcess(double delta)
    {
        if (targetControl == null) { GD.PrintErr("[_Process]targetControl == null"); return; }
        if (SyncLock.TryLock())
        {
            if (isNeedScreenShot)
            {
                GetScreenShot();
            }
            var CurrentJson = new Json();
            while (FlushQueue.TryDequeue(out var result))
            {
                if (!string.IsNullOrEmpty(result))
                {
                    var err = CurrentJson.Parse(result);
                    if (err == Error.Ok)
                    {
                        UpdateAllServer(CurrentJson);
                    }
                    else
                    {
                        GD.PrintErr($"var err = CurrentJson.Parse(result); -> {err},get_error_message()->{CurrentJson.GetErrorMessage()},result:{result}");
                    }
                }
            }
            while (putQueue.TryDequeue(out var putJson))
            {
                if (!string.IsNullOrEmpty(putJson))
                {
                    var err = CurrentJson.Parse(putJson);
                    if (err == Error.Ok)
                    {
                        UpdateServer(CurrentJson);
                    }
                    else
                    {
                        GD.PrintErr($"PUT JSON parse error: {CurrentJson.GetErrorMessage()}");
                    }
                }
            }
            while (deleteQueue.TryDequeue(out var deleteJson))
            {
                if (!string.IsNullOrEmpty(deleteJson))
                {
                    var err = CurrentJson.Parse(deleteJson);
                    if (err == Error.Ok)
                    {
                        DeleteServer(CurrentJson);
                    }
                    else
                    {
                        GD.PrintErr($"delete JSON parse error: {CurrentJson.GetErrorMessage()}");
                    }
                }
            }
            if (EncodeLock.TryLock())
            {
                while (EncodedDataQueue.TryDequeue(out var encodedPng))
                {
                    ScreenshotDataQueue.Enqueue(encodedPng);
                }
                EncodeLock.Unlock();
            }
            SyncLock.Unlock();
        }
    }
    private void DeleteServer(Json CurrentJson)
    {
        var data = CurrentJson.Data;
        if (data.VariantType == Variant.Type.Dictionary)
        {
            try
            {
                var dict = (Dictionary)data;
                if (dict.ContainsKey("id") && (dict["id"].VariantType == Variant.Type.Int || dict["id"].VariantType == Variant.Type.Float))
                {
                    EmitSignalOnDeleteServers(dict["id"].As<int>());
                }
                else
                {
                    GD.PrintErr($"Delete request missing 'id' field.,dict.ContainsKey(\"id\"):{dict.ContainsKey("id")},dict[\"id\"].VariantType -> {(dict.ContainsKey("id") ? dict["id"].VariantType : "not Contain key!")}");
                }
            }
            catch (Exception e)
            {
                GD.PrintErr(e);
            }
        }
        else
        {
            GD.PrintErr("PUT request body must be a single JSON object, not array.");
        }
    }
    private void UpdateServer(Json CurrentJson)
    {
        var data = CurrentJson.Data;
        if (data.VariantType == Variant.Type.Dictionary)
        {
            try
            {
                var dict = (Dictionary)data;
                if (dict.ContainsKey("id"))
                {
                    EmitSignalOnUpdateServer(dict);
                }
                else
                {
                    GD.PrintErr("PUT request missing 'id' field.");
                }
            }
            catch (Exception e)
            {
                GD.PrintErr(e);
            }
        }
        else
        {
            GD.PrintErr("PUT request body must be a single JSON object, not array.");
        }
    }
    private void UpdateAllServer(Json CurrentJson)
    {
        var data = CurrentJson.Data;
        if (data.VariantType != Variant.Type.Array)
        {
            GD.PrintErr($"data.VariantType != Variant.Type.Array -> {data.VariantType}");
        }
        try
        {
            var array = (Array)data;
            EmitSignalOnFlushServers(array);
        }
        catch (System.Exception e)
        {
            GD.PrintErr(e);
            throw;
        }
    }
    private void EncodeThread()
    {
        while (!isStoping)
        {
            Image img = null;
            EncodeLock.Lock();
            if (RawImageQueue.TryDequeue(out img))
            {
                EncodeLock.Unlock();
                if (img != null)
                {
                    byte[] pngData = img.SavePngToBuffer();
                    EncodeLock.Lock();
                    EncodedDataQueue.Enqueue(pngData);
                    EncodeLock.Unlock();
                }
            }
            else
            {
                EncodeLock.Unlock();
                System.Threading.Thread.Sleep(5);
            }
        }
    }

    private void GetScreenShot()
    {
        GD.Print("Getting ScreenShot");
        var img = targetControl.GetViewport().GetTexture().GetImage();
        if (img != null)
        {
            EncodeLock.Lock();
            RawImageQueue.Enqueue(img);
            EncodeLock.Unlock();
            EmitSignalAfterGetScreenshot();
        }
        else
        {
            GD.Print("Get ScreenShot Failed!");
        }
        isNeedScreenShot = false;
    }
}
