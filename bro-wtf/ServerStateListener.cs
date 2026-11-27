using Godot;
using Godot.Collections;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging;
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Array = Godot.Collections.Array;

public partial class ServerStateListener : Control
{
    public static bool Inited = false;
    public Godot.Mutex SyncLock = new();
    public Godot.Mutex EncodeLock = new();
    public Queue<string> FlushQueue = new();
    public Queue<byte[]> ScreenshotDataQueue = new();
    public Queue<Image> RawImageQueue = new();
    public Queue<byte[]> EncodedDataQueue = new();
    public Queue<string> putQueue = new();
    public Queue<string> deleteQueue = new();
    private WebApplication application;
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
    public GodotThread encoderThread = new();
    public Control targetControl;
    public bool isStoping = false;
    private int screenshotRequested;
    CancellationTokenSource cancellationToken;
    private CancellationToken serverLifetimeToken;
    [Export]
    public string HttpListenerPrefix = "http://127.0.0.1:1234/";
    private int _cid = 0;
    public int nid { get { return Interlocked.Increment(ref _cid); } }

    public void TryInit()
    {
        StopServer().GetAwaiter().GetResult();
        WebApplication newApplication = null;
        try
        {
            cancellationToken = new();
            serverLifetimeToken = cancellationToken.Token;
            isStoping = false;
            encoderThread = new GodotThread();
            encoderThread.Start(Callable.From(EncodeThread));

            var builder = WebApplication.CreateBuilder(new WebApplicationOptions
            {
                Args = System.Array.Empty<string>()
            });
            builder.Logging.ClearProviders();
            builder.WebHost.UseUrls(GetKestrelAddress(HttpListenerPrefix));
            newApplication = builder.Build();
            newApplication.Run(HandleHttpRequestAsync);
            newApplication.StartAsync(cancellationToken.Token).GetAwaiter().GetResult();

            application = newApplication;
            Inited = true;
        }
        catch (Exception e)
        {
            isStoping = true;
            cancellationToken?.Cancel();
            if (newApplication != null)
            {
                newApplication.DisposeAsync().AsTask().GetAwaiter().GetResult();
            }
            if (encoderThread.IsStarted())
            {
                encoderThread.WaitToFinish();
            }
            cancellationToken?.Dispose();
            cancellationToken = null;
            Inited = false;
            GD.PrintErr(e);
            EmitSignalOnHttpListenerFailed(e.ToString(), true);
        }
    }

    public override void _Ready()
    {
        targetControl = this;
        if (targetControl == null) { GD.PrintErr("[_Ready]targetControl == null"); return; }
        var appConfig = GetNodeOrNull<Node>("/root/AppConfig");
        if (appConfig != null)
        {
            var configuredPrefix = appConfig.Get("server_prefix").AsString();
            if (!string.IsNullOrWhiteSpace(configuredPrefix))
            {
                HttpListenerPrefix = configuredPrefix;
            }
        }
        TryInit();
    }

    public override void _ExitTree()
    {
        _ = StopServer();
        base._ExitTree();
    }

    private Task StopServer()
    {
        isStoping = true;
        var serverLifetime = cancellationToken;
        serverLifetime?.Cancel();

        var server = application;
        application = null;
        cancellationToken = null;
        Inited = false;

        if (encoderThread.IsStarted())
        {
            encoderThread.WaitToFinish();
        }

        if (server == null)
        {
            serverLifetime?.Dispose();
            return Task.CompletedTask;
        }

        return StopServerAsync(server, serverLifetime);
    }

    private static async Task StopServerAsync(WebApplication server, CancellationTokenSource serverLifetime)
    {
        try
        {
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(3));
            await server.StopAsync(timeout.Token).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            Console.Error.WriteLine("Timed out while stopping Kestrel.");
        }
        catch (Exception e)
        {
            Console.Error.WriteLine($"Error stopping Kestrel: {e}");
        }
        finally
        {
            try
            {
                await server.DisposeAsync().ConfigureAwait(false);
            }
            catch (Exception e)
            {
                Console.Error.WriteLine($"Error disposing Kestrel: {e}");
            }
            finally
            {
                serverLifetime?.Dispose();
            }
        }
    }

    private static string GetKestrelAddress(string prefix)
    {
        var normalizedPrefix = prefix
            .Replace("http://+:", "http://0.0.0.0:", StringComparison.OrdinalIgnoreCase)
            .Replace("http://*:", "http://0.0.0.0:", StringComparison.OrdinalIgnoreCase);
        if (!Uri.TryCreate(normalizedPrefix, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttp)
        {
            throw new ArgumentException("Kestrel requires a valid HTTP address, for example http://127.0.0.1:1234/.", nameof(prefix));
        }

        var host = uri.Host is "+" or "*" ? "0.0.0.0" : uri.Host;
        var address = new UriBuilder(uri)
        {
            Host = host,
            Path = string.Empty,
            Query = string.Empty,
            Fragment = string.Empty
        };
        return address.Uri.GetLeftPart(UriPartial.Authority);
    }

    private async Task HandleHttpRequestAsync(HttpContext context)
    {
        using var requestLifetime = CancellationTokenSource.CreateLinkedTokenSource(
            context.RequestAborted,
            serverLifetimeToken);
        context.RequestAborted = requestLifetime.Token;

        var request = context.Request;
        var remoteAddress = context.Connection.RemoteIpAddress?.ToString() ?? "unknown";
        try
        {
            if (targetControl == null)
            {
                await WriteTextResponseAsync(context, StatusCodes.Status503ServiceUnavailable, "Server is not ready.");
                return;
            }

            if (string.Equals(request.Path.Value, "/favicon.ico", StringComparison.OrdinalIgnoreCase))
            {
                context.Response.StatusCode = StatusCodes.Status404NotFound;
                return;
            }

            GD.Print($"[HTTP] Request in! Method:{request.Method} IP:{remoteAddress} req.Url:{request.Scheme}://{request.Host}{request.Path}{request.QueryString}");
            switch (request.Method)
            {
                case "GET":
                    await ProcessGetReqAsync(context);
                    break;
                case "POST":
                    await ProcessBodyReqAsync(context, FlushQueue);
                    break;
                case "PUT":
                    await ProcessBodyReqAsync(context, putQueue);
                    break;
                case "DELETE":
                    await ProcessBodyReqAsync(context, deleteQueue);
                    break;
                default:
                    context.Response.Headers.Allow = "GET, POST, PUT, DELETE";
                    await WriteTextResponseAsync(context, StatusCodes.Status405MethodNotAllowed, "Method not allowed.");
                    break;
            }
        }
        catch (OperationCanceledException) when (context.RequestAborted.IsCancellationRequested)
        {
        }
        catch (Exception e)
        {
            GD.PrintErr($"HTTP request failed: {e}");
            if (!context.Response.HasStarted)
            {
                await WriteTextResponseAsync(context, StatusCodes.Status500InternalServerError, "Internal server error.");
            }
        }

        GD.Print($"[HTTP] Request out:Method:{request.Method} IP:{remoteAddress} with result code:{context.Response.StatusCode}");
    }

    private async Task ProcessBodyReqAsync(HttpContext context, Queue<string> queue)
    {
        string body;
        using (var reader = new StreamReader(context.Request.Body, Encoding.UTF8, true, 1024, true))
        {
            body = await reader.ReadToEndAsync(context.RequestAborted);
        }

        if (!string.IsNullOrEmpty(body))
        {
            SyncLock.Lock();
            try
            {
                queue.Enqueue(body);
            }
            finally
            {
                SyncLock.Unlock();
            }
        }

        await WriteTextResponseAsync(context, StatusCodes.Status200OK, "OK");
    }

    private async Task ProcessGetReqAsync(HttpContext context)
    {
        var path = context.Request.Path.Value?.TrimEnd('/') ?? string.Empty;
        if (string.Equals(path, "/getId", StringComparison.OrdinalIgnoreCase))
        {
            Dictionary jsondata = new()
            {
                { "id", nid }
            };
            await WriteTextResponseAsync(context, StatusCodes.Status200OK, Json.Stringify(jsondata), "application/json; charset=utf-8");
            return;
        }

        Interlocked.Exchange(ref screenshotRequested, 1);
        byte[] pngBytes = null;
        var timeout = DateTime.UtcNow.AddSeconds(3);
        while (DateTime.UtcNow < timeout)
        {
            if (SyncLock.TryLock())
            {
                try
                {
                    if (ScreenshotDataQueue.TryDequeue(out pngBytes))
                    {
                        break;
                    }
                }
                finally
                {
                    SyncLock.Unlock();
                }
            }

            await Task.Delay(10, context.RequestAborted);
        }

        if (pngBytes == null)
        {
            await WriteTextResponseAsync(context, StatusCodes.Status500InternalServerError, "Screenshot timeout");
            return;
        }

        context.Response.StatusCode = StatusCodes.Status200OK;
        context.Response.ContentType = "image/png";
        context.Response.ContentLength = pngBytes.Length;
        await context.Response.Body.WriteAsync(pngBytes, context.RequestAborted);
    }

    private static async Task WriteTextResponseAsync(HttpContext context, int statusCode, string body, string contentType = "text/plain; charset=utf-8")
    {
        var buffer = Encoding.UTF8.GetBytes(body);
        context.Response.StatusCode = statusCode;
        context.Response.ContentType = contentType;
        context.Response.ContentLength = buffer.Length;
        await context.Response.Body.WriteAsync(buffer, context.RequestAborted);
    }

    public override void _PhysicsProcess(double delta)
    {
        if (targetControl == null) { GD.PrintErr("[_Process]targetControl == null"); return; }
        if (SyncLock.TryLock())
        {
            if (Interlocked.Exchange(ref screenshotRequested, 0) != 0)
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
    }
}
