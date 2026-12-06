shader_type canvas_item;
render_mode unshaded;

// Stationary grain and a soft edge shadow on the desk blotter.
void fragment() {
	vec2 pixel = floor(FRAGCOORD.xy);
	float grain = fract(sin(dot(pixel, vec2(12.9898, 78.233))) * 43758.5453);
	float edge = smoothstep(0.23, 0.76, length(UV - vec2(0.5)));
	COLOR.rgb *= 1.035 - edge * 0.12 + (grain - 0.5) * 0.045;
}
