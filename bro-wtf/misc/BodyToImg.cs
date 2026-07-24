using Godot;
using System;
[GlobalClass]
public partial class BodyToImg : Node
{
	public static Image bytesToImage(byte[] body)
	{
		var image = new Image();
		var err = image.LoadJpgFromBuffer(body);
		if (err == Error.ParseError)
		{
			err = image.LoadPngFromBuffer(body);
			if (err == Error.ParseError)
			{
				err = image.LoadBmpFromBuffer(body);
				if (err == Error.ParseError)
				{
					err = image.LoadWebpFromBuffer(body);
					if (err == Error.ParseError)
					{
						err = image.LoadSvgFromBuffer(body);
						if (err != Error.Ok)
						{
							GD.PrintErr($"Couldn't load the image from buffer. error: {err}");
							return null;
						}
					}
					else if(err!= Error.Ok)
					{
						GD.PrintErr($"LoadWebpFromBuffer error: {err}");
						return null;
					}
				}
				else if(err!= Error.Ok)
				{
					GD.PrintErr($"LoadBmpFromBuffer error: {err}");
					return null;
				}
			}
			else if(err!= Error.Ok)
			{
				GD.PrintErr($"LoadPngFromBuffer error: {err}");
				return null;
			}
		}
		else if(err!= Error.Ok)
		{
			GD.PrintErr($"LoadJpgFromBuffer error: {err}");
			return null;
		}
		return image;
	}
}
