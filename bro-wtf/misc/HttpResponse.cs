using Godot;
using Godot.Collections;
using System;
using System.Linq;
using System.Net.Http;
using System.Runtime.Intrinsics.X86;

public partial class HttpResponse : GodotObject
{
    public int ResponseCode = 400;
    public Dictionary<string,Array<string>> headers = new();
    public string Url = "";
    public byte[] body;
    public static HttpResponse ParseFromNet(HttpResponseMessage msg)
    {
        var re = new HttpResponse();
        re.body = msg.Content.ReadAsByteArrayAsync().Result;
        re.ResponseCode = (int)msg.StatusCode;
        foreach (var n in msg.Content.Headers)
        {
            if(!re.headers.TryGetValue(n.Key,out var ss))
            {
                ss = new();
            }
            foreach(var i in n.Value)
            {
                ss.Add(i);
            }
            re.headers[n.Key] = ss;
        }
        re.Url = msg.RequestMessage.RequestUri?.AbsoluteUri ?? "";
        return re;

    }
}
