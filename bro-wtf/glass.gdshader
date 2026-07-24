shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

uniform float blur_amount : hint_range(0.0, 10.0) = 4.0;
uniform float brightness : hint_range(0.0, 2.0) = 0.95;
uniform vec4 tint : source_color = vec4(0.5, 0.5, 0.5, 0.0);

void fragment() {
	vec4 color;
		color = vec4(0.0);
	
		float total_weight = 0.0;
		vec2 uv = SCREEN_UV;
		vec2 pixel = SCREEN_PIXEL_SIZE * blur_amount;
		float range = 2.0;

		for (float x = -range; x <= range; x += 1.0) {
			for (float y = -range; y <= range; y += 1.0) {
				vec2 offset = vec2(x, y) * pixel;
				color += texture(screen_texture, uv + offset);
				total_weight += 1.0;
			}
		}
		color /= total_weight;
		color.rgb *= brightness;
		COLOR = mix(color, tint, tint.a);
	

	
}
