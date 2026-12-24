shader_type particles;
render_mode disable_force;
// Dust, crumbs and leaves of GroundPuffs.gd (BM10.2). Every particle is handed over with its
// place, speed and colour; this moves it, fades it and lets it go.

uniform vec3 pull = vec3(0.0, -7.5, 0.0);
uniform float drag = 0.0;
// 1 for dust: it spreads and thins out. 0 for solid bits: they shrink away at the end.
uniform float soft = 0.0;

void start() {
	USERDATA1 = vec4(0.0, length(TRANSFORM[0].xyz), 0.0, 0.0); // share of its life, first size
}

void process() {
	float age = min(USERDATA1.x + DELTA / LIFETIME, 1.0);
	USERDATA1.x = age;
	VELOCITY += pull * DELTA;
	VELOCITY *= max(1.0 - drag * DELTA, 0.0);
	float size = mix(1.0 - smoothstep(0.75, 1.0, age), 0.5 + 0.9 * age, soft) * USERDATA1.y;
	TRANSFORM[0].xyz = normalize(TRANSFORM[0].xyz) * max(size, 0.0001);
	TRANSFORM[1].xyz = normalize(TRANSFORM[1].xyz) * max(size, 0.0001);
	TRANSFORM[2].xyz = normalize(TRANSFORM[2].xyz) * max(size, 0.0001);
	COLOR.a = mix(1.0, 0.38 * smoothstep(0.0, 0.12, age) * (1.0 - age), soft);
	ACTIVE = age < 1.0;
}
