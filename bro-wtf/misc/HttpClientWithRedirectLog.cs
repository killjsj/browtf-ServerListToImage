using Godot;
using System;
using Godot.Collections;
using System.Net;
using System.Net.Http;
using System.Threading.Tasks;
using System.Threading;
using Dictionary = Godot.Collections.Dictionary;
public partial class HttpClientWithRedirectLog : Node
{
	public override void _Ready()
	{
	}

	public override void _Process(double delta)
	{
	}
	public override void _ExitTree()
	{
		CancelCurrent();
		base._ExitTree();
	}

	public CancellationTokenSource cancellationToken = new();
	private GodotThread current = new();
	public void CancelCurrent()
	{
		if (!cancellationToken.IsCancellationRequested) cancellationToken.Cancel();
		if (cancellationToken != null) cancellationToken.Dispose();
		cancellationToken = new();
		if (current.IsStarted()) current.WaitToFinish();
	}
	public void Get(string Url, Dictionary<string, string> headers)
	{
		CancelCurrent();
		current.Start(Callable.From(() => GetThread(Url, headers, cancellationToken.Token)));
	}
	private void GetThread(string Url, Dictionary<string, string> headers, CancellationToken token)
	{
		token.ThrowIfCancellationRequested();
		var re = GetAsync(Url, headers, true, token).Result;
		if(re != null && re.Count > 0 && !token.IsCancellationRequested){
			CallDeferred(Node.MethodName.EmitSignal, SignalName.OnHTTPReqDone, re);
		}
		else{
			if(token.IsCancellationRequested) return;
			if(re == null) re = new();
			CallDeferred(Node.MethodName.EmitSignal, SignalName.OnHTTPReqError, re);
		}

	}
	[Signal]
	public delegate void OnHTTPReqDoneEventHandler(Dictionary<string, HttpResponse> redirects);
	[Signal]
	public delegate void OnHTTPReqErrorEventHandler(Dictionary<string, HttpResponse> LastUrls);
	public static async Task<Dictionary<string, HttpResponse>> GetAsync(string startUrl, Dictionary<string, string> headers, bool OnlyAppendHeaderAtFirst, CancellationToken token)
	{
		token.ThrowIfCancellationRequested();
		var redirects = new Dictionary<string, HttpResponse>();
		var handler = new HttpClientHandler { AllowAutoRedirect = false };
		try
		{
			using (var client = new System.Net.Http.HttpClient(handler))
			{
				client.Timeout = TimeSpan.FromSeconds(30);

				string currentUrl = startUrl;
				int maxRedirects = 20;
				int count = 0;

				while (count < maxRedirects)
				{
					using (var request = new HttpRequestMessage(HttpMethod.Get, currentUrl))
					{
						if (count == 0 || !OnlyAppendHeaderAtFirst)
						{
							if (headers != null)
							{
								foreach (var kvp in headers)
								{
									request.Headers.TryAddWithoutValidation(kvp.Key, kvp.Value);
								}
							}
						}
						using (var response = await client.SendAsync(request, token))
						{
							redirects.Add(currentUrl, HttpResponse.ParseFromNet(response));
							if (response.StatusCode == HttpStatusCode.Redirect ||
								response.StatusCode == HttpStatusCode.MovedPermanently |
								response.StatusCode == HttpStatusCode.TemporaryRedirect ||
								response.StatusCode == HttpStatusCode.PermanentRedirect)
							{
								var location = response.Headers.Location;
								if (location == null)
									break;

								if (!location.IsAbsoluteUri)
								{
									location = new Uri(new Uri(currentUrl), location);
								}

								string redirectUrl = location.ToString();
								currentUrl = redirectUrl;
								count++;
							}
							else
							{
								break;
							}
						}
					}

				}
			}
		}
		catch(Exception e)
		{
			GD.PrintErr(e);
			return null;
		}
		return redirects;
	}
}
