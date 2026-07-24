shader_type canvas_item;

uniform float blur_amount : hint_range(0.0, 10.0) = 4.0;
uniform float brightness : hint_range(0.0, 1.0) = 0.8;
uniform int quality : hint_range(0, 2) = 1;

void fragment() {
	{
		vec4 color = vec4(0.0);
		float total_weight = 0.0;
		float range = float(2);

		for (float x = -range; x <= range; x += 1.0) {
			for (float y = -range; y <= range; y += 1.0) {
				vec2 offset = vec2(x, y) * blur_amount * TEXTURE_PIXEL_SIZE;
				color += texture(TEXTURE, UV + offset);
				total_weight += 1.0;
			}
		}

		COLOR = (color / total_weight) * vec4(brightness, brightness, brightness, 1.0);
	}
}
