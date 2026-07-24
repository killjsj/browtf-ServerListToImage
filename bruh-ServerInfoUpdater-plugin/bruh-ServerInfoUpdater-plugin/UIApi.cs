using LabApi.Features.Console;
using LabApi.Features.Wrappers;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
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
        public string apiUrl { get { return Url.AbsoluteUri; } set { Url = new Uri(value); } }
        private Uri Url;
        public bool isReady = false;
        public int id = ServerStatic.ServerPort;
        public static string RemoveRichTextTags(string input)
        {
            if (string.IsNullOrEmpty(input))
                return input;
            Regex richTextRegex = new Regex(@"<[^>]*>");
            return richTextRegex.Replace(input, string.Empty);
        }
        static readonly HttpClient client = new HttpClient();
        public async Task UpdateServerInfo(bool updateIdle = false,bool Idle = false)
        {
            if (!isReady) await GetNextID();
            try
            {
                var d = new UpdateData();
                d.id = id;
                d.player = Player.Count;
                d.maxplayer = CustomNetworkManager.slots;
                d.tps = (int)Math.Floor((double)(1f / Time.smoothDeltaTime));
                d.maxtps = ServerStatic.ServerTickrate;
                d.port = ServerStatic.ServerPort.ToString();
                d.servername = RemoveRichTextTags(ServerConsole.ServerName);
                if (!updateIdle)
                {
                    d.idle = IdleMode.IdleModeActive;
                    var s = JsonConvert.SerializeObject(d);
                    var re = UnityWebRequest.Put(Url, Encoding.UTF8.GetBytes(s));
                    await re.SendWebRequest();
                    if (re.result == UnityWebRequest.Result.ProtocolError || re.result == UnityWebRequest.Result.DataProcessingError || re.result == UnityWebRequest.Result.ConnectionError)
                    {
                        Logger.Error($"failed to PUT! error:{re.error}");
                    }
                }
                else
                {
                    d.idle = Idle;
                    var s = JsonConvert.SerializeObject(d);

                    using var content = new StringContent(
                        s,
                        Encoding.UTF8,
                        "application/json"
                    );

                    var response = await client.PutAsync(Url, content);
                }

            }
            catch (Exception e) { 
                    Logger.Error($"failed to PUT! error:{e}");

            }
        }
        public void DeleteServer()
        {
                Logger.Error($"trying to delete");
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
                Logger.Error($"failed to PUT! error:{e}");

            }
        }

        public async Awaitable GetNextID()
        {
            var t = apiUrl + "getId";
            var re = UnityWebRequest.Get(t);
            await re.SendWebRequest();
            if (re.result == UnityWebRequest.Result.ProtocolError || re.result == UnityWebRequest.Result.DataProcessingError || re.result == UnityWebRequest.Result.ConnectionError)
            {
                Logger.Error($"failed to get id! error:{re.error}");
            }
            else
            {
                var jobj = JObject.Parse(re.downloadHandler.text);
                if (jobj != null)
                {
                    if (jobj.ContainsKey("id"))
                    {
                        if (jobj["id"].Type == JTokenType.Integer || jobj["id"].Type == JTokenType.Float)
                        {
                            id = (int)jobj["id"];
                            isReady = true;
                        }
                    }
                }
            }
            return;
        }
    }
}
