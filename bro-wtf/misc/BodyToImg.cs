using Godot;
using System;
using System.Text;
[GlobalClass]
public partial class BodyToImg : Node
{
	public static Image bytesToImage(byte[] body, string contentType)
	{
		if (body == null || body.Length == 0)
		{
			GD.PrintErr("Cannot decode an empty image response.");
			return null;
		}

		var format = DetectFormat(body) ?? FormatFromContentType(contentType);
		if (format == null)
		{
			var signatureLength = Math.Min(body.Length, 16);
			var signature = Convert.ToHexString(body.AsSpan(0, signatureLength));
			GD.PrintErr($"Unsupported image format. Content-Type: '{contentType}', first bytes: {signature}");
			return null;
		}

		var image = new Image();
		Error err;
		switch (format)
		{
			case "PNG":
				err = image.LoadPngFromBuffer(body);
				break;
			case "JPEG":
				err = image.LoadJpgFromBuffer(body);
				break;
			case "BMP":
				err = image.LoadBmpFromBuffer(body);
				break;
			case "WebP":
				err = image.LoadWebpFromBuffer(body);
				break;
			case "SVG":
				err = image.LoadSvgFromBuffer(body);
				break;
			default:
				GD.PrintErr($"Image format '{format}' is not supported.");
				return null;
		}

		if (err != Error.Ok)
		{
			GD.PrintErr($"Could not decode {format} image from response. error: {err}");
			return null;
		}

		return image;
	}

	private static string DetectFormat(byte[] data)
	{
		if (HasPngSignature(data)) return "PNG";
		if (HasJpegSignature(data)) return "JPEG";
		if (HasBmpSignature(data)) return "BMP";
		if (HasWebpSignature(data)) return "WebP";
		if (LooksLikeSvg(data)) return "SVG";
		return null;
	}

	private static string FormatFromContentType(string contentType)
	{
		var mediaType = contentType?.Split(';', 2)[0].Trim().ToLowerInvariant();
		return mediaType switch
		{
			"image/png" => "PNG",
			"image/jpeg" or "image/jpg" => "JPEG",
			"image/bmp" or "image/x-bmp" => "BMP",
			"image/webp" => "WebP",
			"image/svg+xml" => "SVG",
			_ => null
		};
	}

	private static bool HasPngSignature(byte[] data) =>
		data.Length >= 8 &&
		data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47 &&
		data[4] == 0x0D && data[5] == 0x0A && data[6] == 0x1A && data[7] == 0x0A;

	private static bool HasJpegSignature(byte[] data) =>
		data.Length >= 3 && data[0] == 0xFF && data[1] == 0xD8 && data[2] == 0xFF;

	private static bool HasBmpSignature(byte[] data) =>
		data.Length >= 2 && data[0] == (byte)'B' && data[1] == (byte)'M';

	private static bool HasWebpSignature(byte[] data) =>
		data.Length >= 12 &&
		data[0] == (byte)'R' && data[1] == (byte)'I' && data[2] == (byte)'F' && data[3] == (byte)'F' &&
		data[8] == (byte)'W' && data[9] == (byte)'E' && data[10] == (byte)'B' && data[11] == (byte)'P';

	private static bool LooksLikeSvg(byte[] data)
	{
		var probeLength = Math.Min(data.Length, 4096);
		var prefix = Encoding.UTF8.GetString(data, 0, probeLength);
		return prefix.IndexOf("<svg", StringComparison.OrdinalIgnoreCase) >= 0;
	}
}
