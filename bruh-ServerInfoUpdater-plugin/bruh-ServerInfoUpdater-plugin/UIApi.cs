using LabApi.Features.Console;
using LabApi.Features.Wrappers;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using UnityEngine;
using UnityEngine.Networking;
using Logger = LabApi.Features.Console.Logger;

namespace bruh_ServerInfoUpdater_plugin
{
    public class UpdateData //     {"id": 2, "maxtps": 60, "tps": 69, "maxplayer": 50, "player": 48, "servername": "2", "port": "25566"}
    {
        public string servername { get; set; }
        public string port { get; set; }
        public int id { get; set; }
        public int tps { get; set; }
        public int maxtps { get; set; }
        public int player { get; set; }
        public int maxplayer { get; set; }
        public bool idle { get; set; }
    }
    public class idData //     {"id": 2}
    {
        public int id { get; set; }
    }
    public class UIApi
    {
        public string apiUrl { get { return Url.AbsoluteUri; } set { Url = new Uri(value); CaptureMainThreadContext(); } }
        private Uri Url;
        public bool isReady = false;
        public int id = ServerStatic.ServerPort;
        private const int MaxAttempts = 3;
        private static readonly TimeSpan LogInterval = TimeSpan.FromMinutes(1);
        private static readonly Dictionary<string, DateTime> LastFailureLogs = new Dictionary<string, DateTime>();
        private static readonly object FailureLogLock = new object();
        private static SynchronizationContext mainThreadContext;
        private readonly SemaphoreSlim updateLock = new SemaphoreSlim(1, 1);
        private readonly SemaphoreSlim idLock = new SemaphoreSlim(1, 1);
        public static string RemoveRichTextTags(string input, int smallestSize = 2)
        {
            if (string.IsNullOrEmpty(input))
                return input;

            input = Regex.Replace(
                input,
                @"<size\s*=\s*(?<size>\d+)\s*>(?<content>.*?)</size(?:\s*=\s*0)?\s*>",
                match => int.TryParse(match.Groups["size"].Value, NumberStyles.None, CultureInfo.InvariantCulture, out var size) && size <= smallestSize
                    ? string.Empty
                    : match.Value,
                RegexOptions.IgnoreCase | RegexOptions.Singleline
            );

            Regex richTextRegex = new Regex(@"<[^>]*>");
            return richTextRegex.Replace(input, string.Empty);
        }
        static readonly HttpClient client = new HttpClient();
        public async Task UpdateServerInfo(bool updateIdle = false,bool Idle = false)
        {
            CaptureMainThreadContext();
            if (!await updateLock.WaitAsync(0)) return;
            try
            {
                if (!isReady) await GetNextID();
                if (!isReady) return;

                var d = new UpdateData();
                d.id = id;
                d.player = Player.Count;
                d.maxplayer = CustomNetworkManager.slots;
                d.tps = (int)Math.Floor((double)(1f / Time.smoothDeltaTime));
                d.maxtps = ServerStatic.ServerTickrate;
                d.port = ServerStatic.ServerPort.ToString();
                d.servername = RemoveRichTextTags(ServerConsole.ServerName, plugin.plug?.Config.SmallestSize ?? 2);
                d.idle = updateIdle ? Idle : IdleMode.IdleModeActive;
                var json = JsonConvert.SerializeObject(d);
                var body = Encoding.UTF8.GetBytes(json);
                string error = null;

                for (var attempt = 1; attempt <= MaxAttempts; attempt++)
                {
                    using (var request = UnityWebRequest.Put(Url, body))
                    {
                        request.timeout = 10;
                        try
                        {
                            await request.SendWebRequest();
                            if (request.result == UnityWebRequest.Result.Success)
                            {
                                ClearFailureLog("put");
                                return;
                            }

                            error = $"{request.error} (HTTP {request.responseCode})";
                            if (!ShouldRetry(request) || attempt == MaxAttempts) break;
                        }
                        catch (Exception e)
                        {
                            error = e.Message;
                            if (attempt == MaxAttempts) break;
                        }
                    }

                    await Task.Delay(TimeSpan.FromSeconds(attempt));
                }
                LogFailureThrottled("put", $"failed to PUT after retries! error:{error}");
            }
            catch (Exception e)
            {
                LogFailureThrottled("put", $"failed to PUT! error:{e.Message}");
            }
            finally
            {
                updateLock.Release();
            }
        }
        public void DeleteServer()
        {
            CaptureMainThreadContext();
            try
            {
                var d = new idData();
                d.id = id;

                var json = JsonConvert.SerializeObject(d);

                using var content = new StringContent(
                    json,
                    Encoding.UTF8,
                    "application/json"
                );

                var response = client.SendAsync(
                    new HttpRequestMessage(HttpMethod.Delete, Url)
                    {
                        Content = content
                    }
                ).GetAwaiter().GetResult();

                var result = response.Content
                                     .ReadAsStringAsync()
                                     .GetAwaiter()
                                     .GetResult();
            }
            catch (Exception e)
            {
                LogOnMainThread($"failed to DELETE! error:{e.Message}");

            }
        }

        public async Awaitable GetNextID()
        {
            CaptureMainThreadContext();
            await idLock.WaitAsync();
            try
            {
                if (isReady) return;

                var url = apiUrl + "getId";
                string error = null;
                for (var attempt = 1; attempt <= MaxAttempts; attempt++)
                {
                    using (var request = UnityWebRequest.Get(url))
                    {
                        request.timeout = 10;
                        try
                        {
                            await request.SendWebRequest();
                            if (request.result == UnityWebRequest.Result.Success)
                            {
                                var jobj = JObject.Parse(request.downloadHandler.text);
                                var token = jobj["id"];
                                if (token != null && (token.Type == JTokenType.Integer || token.Type == JTokenType.Float))
                                {
                                    id = (int)token;
                                    isReady = true;
                                    ClearFailureLog("getId");
                                    return;
                                }

                                error = "response does not contain a numeric id";
                                break;
                            }

                            error = $"{request.error} (HTTP {request.responseCode})";
                            if (!ShouldRetry(request) || attempt == MaxAttempts) break;
                        }
                        catch (Exception e)
                        {
                            error = e.Message;
                            if (attempt == MaxAttempts) break;
                        }
                    }

                    await Task.Delay(TimeSpan.FromSeconds(attempt));
                }

                LogFailureThrottled("getId", $"failed to get id after retries! error:{error}");
            }
            catch (Exception e)
            {
                LogFailureThrottled("getId", $"failed to get id! error:{e.Message}");
            }
            finally
            {
                idLock.Release();
            }
        }

        private static bool ShouldRetry(UnityWebRequest request)
        {
            return request.result == UnityWebRequest.Result.ConnectionError
                || request.result == UnityWebRequest.Result.DataProcessingError
                || (request.result == UnityWebRequest.Result.ProtocolError
                    && (request.responseCode == 408 || request.responseCode == 429 || request.responseCode >= 500));
        }

        private static void LogFailureThrottled(string key, string message)
        {
            lock (FailureLogLock)
            {
                var now = DateTime.UtcNow;
                if (LastFailureLogs.TryGetValue(key, out var lastLog) && now - lastLog < LogInterval) return;
                LastFailureLogs[key] = now;
            }

            LogOnMainThread(message);
        }

        private static void CaptureMainThreadContext()
        {
            var currentContext = SynchronizationContext.Current;
            if (currentContext != null)
            {
                Interlocked.CompareExchange(ref mainThreadContext, currentContext, null);
            }
        }

        private static void LogOnMainThread(string message)
        {
            var context = mainThreadContext;
            if (context == null)
            {
                CaptureMainThreadContext();
                context = mainThreadContext;
            }

            if (context == null) return;
            if (ReferenceEquals(SynchronizationContext.Current, context))
            {
                Logger.Error(message);
                return;
            }

            context.Post(_ => Logger.Error(message), null);
        }

        private static void ClearFailureLog(string key)
        {
            lock (FailureLogLock)
            {
                LastFailureLogs.Remove(key);
            }
        }
    }
}
