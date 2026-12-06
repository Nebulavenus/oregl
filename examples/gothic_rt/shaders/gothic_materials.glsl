float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void evalGothicMaterial(int matMode, vec3 wPos, vec3 localPos, vec3 n, vec2 uv, vec3 viewDir,
                        out vec3 albedo, out float rough, out float metal, out float emiss, out float isSlime) {
	albedo = vec3(0.5);
	rough = 0.85;
	metal = 0.0;
	emiss = 0.0;
	isSlime = 0.0;

	if (matMode == 0) {
		vec2 p = floor(wPos.xz * 8.0);
		vec2 brick = vec2(floor(p.x / 4.0), floor(p.y / 3.0));
		float shift = mod(brick.y, 2.0) * 2.0;
		vec2 cell = vec2(mod(p.x + shift, 4.0), mod(p.y, 3.0));
		float mortar = (cell.x < 0.5 || cell.y < 0.5) ? 0.0 : 1.0;
		float h = hash21(vec2(floor((p.x + shift) / 4.0), brick.y));
		float grain = hash21(p) * 0.14;
		vec3 stone = mix(vec3(0.22, 0.23, 0.26), vec3(0.35, 0.34, 0.33), h) + grain - 0.07;
		float moss = smoothstep(0.72, 0.92, hash21(floor(wPos.xz * 1.5)));
		stone = mix(stone, vec3(0.16, 0.25, 0.14), moss * 0.35);
		albedo = mix(vec3(0.08, 0.08, 0.09), stone, mortar);
		rough = mix(0.95, 0.72, mortar);
	} else if (matMode == 1 || matMode == 2) {
		vec2 tc = abs(n.x) > 0.5 ? wPos.zy : (abs(n.z) > 0.5 ? wPos.xy : wPos.xz);
		vec2 p = floor(tc * 8.0);
		float row = floor(p.y / 3.0);
		float shift = mod(row, 2.0) * 3.0;
		vec2 cell = vec2(mod(p.x + shift, 6.0), mod(p.y, 3.0));
		float mortar = (cell.x < 0.5 || cell.y < 0.5) ? 0.0 : 1.0;
		float h = hash21(vec2(floor((p.x + shift) / 6.0), row));
		float grain = hash21(p) * 0.12 - 0.06;
		vec3 warmStone = matMode == 2
			? mix(vec3(0.32, 0.30, 0.27), vec3(0.45, 0.42, 0.37), h)
			: mix(vec3(0.26, 0.25, 0.23), vec3(0.38, 0.36, 0.33), h);
		float damp = smoothstep(0.0, 1.4, wPos.y);
		albedo = mix(vec3(0.09, 0.09, 0.10), warmStone + grain, mortar) * mix(0.68, 1.0, damp);
		rough = 0.86;
	} else if (matMode == 3) {
		vec2 tc = abs(n.y) > 0.5 ? wPos.xz : (abs(n.x) > 0.5 ? wPos.zy : wPos.xy);
		vec2 p = floor(tc * 10.0);
		float h = hash21(p) * 0.09;
		albedo = vec3(0.18, 0.19, 0.22) + h;
		rough = 0.65;
		metal = 0.08;
	} else if (matMode == 4) {
		vec2 p = floor(uv * 16.0);
		float border = (p.x < 2.0 || p.x >= 14.0 || p.y < 2.0 || p.y >= 14.0) ? 1.0 : 0.0;
		float plankSeam = mod(p.y, 4.0) < 0.5 ? 1.0 : 0.0;
		float diag = abs(p.x - p.y) < 1.3 ? 1.0 : 0.0;
		float grain = hash21(vec2(p.x * 0.35, p.y)) * 0.14;
		vec3 wood = vec3(0.46, 0.29, 0.14) + grain - 0.05;
		vec3 trim = vec3(0.28, 0.17, 0.08) + grain * 0.5;
		albedo = mix(wood, trim, clamp(border + diag * 0.7, 0.0, 1.0));
		albedo *= mix(1.0, 0.55, plankSeam * (1.0 - border));
		rough = 0.78;
	} else if (matMode == 5) {
		vec2 p = floor(uv * 16.0);
		float band = (abs(p.y - 3.5) < 1.2 || abs(p.y - 12.5) < 1.2) ? 1.0 : 0.0;
		float stave = mod(p.x, 3.0) < 0.5 ? 0.65 : 1.0;
		float grain = hash21(p) * 0.10;
		vec3 oak = (vec3(0.32, 0.19, 0.10) + grain) * stave;
		vec3 iron = vec3(0.16, 0.17, 0.19) + grain * 0.5;
		albedo = mix(oak, iron, band);
		rough = mix(0.75, 0.32, band);
		metal = mix(0.0, 0.85, band);
	} else if (matMode == 6) {
		albedo = vec3(0.78, 0.82, 0.88);
		rough = 0.18;
		metal = 0.94;
	} else if (matMode == 11) {
		albedo = vec3(0.62, 0.44, 0.18);
		rough = 0.32;
		metal = 0.82;
	} else if (matMode == 12) {
		float bowl = smoothstep(0.90, 1.00, localPos.y) * smoothstep(0.35, 0.85, n.y);
		albedo = mix(vec3(0.20, 0.19, 0.22), vec3(1.0, 0.45, 0.08), bowl * 0.85);
		rough = mix(0.38, 0.16, bowl);
		metal = mix(0.84, 0.05, bowl);
		emiss = bowl * 3.0;
	} else if (matMode == 7) {
		float core = 0.60 + 0.65 * pow(max(dot(n, viewDir), 0.0), 1.4);
		albedo = vec3(1.0, 0.42, 0.08);
		rough = 0.15;
		emiss = 3.2 * core;
	} else if (matMode == 8) {
		float core = 0.60 + 0.65 * pow(max(dot(n, viewDir), 0.0), 1.4);
		albedo = vec3(0.18, 0.78, 1.0);
		rough = 0.15;
		emiss = 3.2 * core;
	} else if (matMode == 9) {
		albedo = vec3(0.18, 0.85, 0.34);
		rough = 0.08;
		metal = 0.10;
		emiss = 0.06;
		isSlime = 1.0;
	} else if (matMode == 10) {
		vec2 p = floor(uv * vec2(12.0, 24.0));
		float goldTrim = (p.x < 1.5 || p.x >= 10.5 || p.y >= 22.0) ? 1.0 : 0.0;
		float cx = abs(p.x - 5.5);
		float cy = abs(p.y - 10.5);
		float crossEmblem = ((cx < 1.1 && cy < 4.5) || (cy < 1.1 && cx < 3.2)) ? 1.0 : 0.0;
		float weave = hash21(p) * 0.08;
		vec3 crimson = vec3(0.58, 0.07, 0.08) + weave;
		vec3 gold = vec3(0.84, 0.66, 0.18) + weave * 0.5;
		albedo = mix(crimson, gold, clamp(goldTrim + crossEmblem, 0.0, 1.0));
		rough = mix(0.90, 0.42, clamp(goldTrim + crossEmblem, 0.0, 1.0));
		metal = mix(0.0, 0.45, clamp(goldTrim + crossEmblem, 0.0, 1.0));
	}
}
