#version 140


in highp vec2 var_world_xy;
in mediump vec2 var_texcoord0;

out vec4 out_fragColor;

uniform mediump sampler2D texture_sampler;

uniform fs_uniforms
{
    mediump vec4 emitters[4];
    // params = (k, omega, time, night_strength)
    mediump vec4 params;
    // night water tint (dark navy)
    mediump vec4 tint;
    // lane = (band_index, enabled 0/1, 0, 0)
    mediump vec4 lane;
    // Current zones (up to 3): (x1, x2, y1, y2); inactive when x2 <= x1
    mediump vec4 zone_rect[3];
    // Pattern offset (integral of vy): (flow0, flow1, flow2, edge_vis)
    mediump vec4 zone_flow;
};

mediump float water_mask(mediump vec3 c)
{
    mediump float water = 0.0;
    if (c.b > 0.55 && c.g > 0.45 && c.b >= c.r + 0.04)
    {
        water = 1.0;
    }
    if (c.b > 0.72 && c.g > 0.65 && c.r > 0.55 && abs(c.g - c.b) < 0.18)
    {
        water = 1.0;
    }
    if (c.b > 0.18 && c.b < 0.48 && c.g < c.b + 0.12 && c.r < c.b && c.b > c.r + 0.04)
    {
        water = 1.0;
    }
    return water;
}

// Soft rectangle mask, quantized to world pixels (no blur).
mediump float zone_mask(highp vec2 p, mediump vec4 rect)
{
    if (rect.y <= rect.x)
    {
        return 0.0;
    }
    mediump float edge = 3.0;
    mediump float mx = min(p.x - rect.x, rect.y - p.x);
    mediump float my = min(p.y - rect.z, rect.w - p.y);
    mediump float m = min(mx, my);
    mediump float raw = clamp(m / edge, 0.0, 1.0);
    return floor(raw * 4.0 + 0.001) / 3.0;
}

// Chevrons every 3rd row, along vy. No white — the mix (~0.5) lives in Lua/config.
mediump float zone_chevrons(highp vec2 p, mediump float flow, mediump float dir, mediump float strength)
{
    mediump float dsign = (dir >= 0.0) ? 1.0 : -1.0;
    mediump float yy = (p.y - flow) * dsign;
    mediump float spacing = mix(13.0, 11.0, strength);
    mediump float row_i = floor(yy / max(spacing, 1.0));
    // Every third row.
    if (mod(row_i, 3.0) > 0.5)
    {
        return 0.0;
    }
    mediump float row = fract(yy / max(spacing, 1.0));
    mediump float col_w = 12.0;
    mediump float lx = fract(p.x / col_w) - 0.5;
    // Tip points along the flow (up when vy>0).
    mediump float crest = 0.78 - abs(lx) * 1.15;
    mediump float d = abs(row - crest);
    mediump float thick = mix(0.06, 0.09, strength);
    mediump float arc = 1.0 - step(thick, d);
    mediump float side = 1.0 - step(0.42, abs(lx));
    mediump float raw = arc * side;
    return floor(raw * 3.0 + 0.001) / 2.0;
}

mediump float zone_border(highp vec2 p, mediump vec4 rect)
{
    mediump float mx = min(p.x - rect.x, rect.y - p.x);
    // Thinner edge (~1 px).
    return step(mx, 1.15) * step(0.15, mx);
}

void main()
{
    mediump vec4 tex = texture(texture_sampler, var_texcoord0);
    if (tex.a < 0.01)
    {
        discard;
    }

    mediump float night = params.w;
    mediump float wmask = water_mask(tex.rgb);

    mediump vec3 shore_col = tex.rgb * vec3(0.42, 0.52, 0.78);

    mediump vec3 water_tint = tint.xyz * tint.w;
    mediump vec3 base = tex.rgb * water_tint;

    highp vec2 p = floor(var_world_xy) + vec2(0.5, 0.5);

    // Current band: slightly brighter water, blue chevrons (alpha ~0.5), faint edges.
    // emitters[2]=(vy0,vy1,0,ref) emitters[3]=(vy2,fill,0,chevron) — .z=0 (not an emitter).
    // zone_flow.w = edge_vis
    mediump vec3 cool_fill = vec3(0.14, 0.34, 0.50);
    mediump vec3 cool_arc = vec3(0.26, 0.50, 0.70);
    mediump vec3 cool_edge = vec3(0.32, 0.55, 0.72);
    mediump float flows[3];
    mediump float vels[3];
    flows[0] = zone_flow.x;
    flows[1] = zone_flow.y;
    flows[2] = zone_flow.z;
    vels[0] = emitters[2].x;
    vels[1] = emitters[2].y;
    vels[2] = emitters[3].x;
    mediump float ref_vy = max(emitters[2].w, 1.0);
    mediump float vis_fill = max(emitters[3].y, 0.05);
    mediump float vis_chev = max(emitters[3].w, 0.05);
    mediump float vis_edge = max(zone_flow.w, 0.05);
    for (int zi = 0; zi < 3; ++zi)
    {
        mediump float zm = zone_mask(p, zone_rect[zi]) * wmask;
        if (zm > 0.001)
        {
            mediump float strength = clamp(abs(vels[zi]) / ref_vy, 0.3, 1.0);
            mediump float chev = zone_chevrons(p, flows[zi], vels[zi], strength);
            mediump float border = zone_border(p, zone_rect[zi]);
            base = mix(base, cool_fill, zm * vis_fill * mix(0.8, 1.05, strength));
            // Szewrony: niebieski wody, α ≈ 0.5.
            base = mix(base, cool_arc, zm * chev * vis_chev);
            base = mix(base, cool_edge, zm * border * vis_edge);
            mediump float near_land = step(0.55, wmask) * (1.0 - step(0.92, wmask));
            base = mix(base, cool_edge, zm * near_land * 0.25);
        }
    }

    mediump float k = params.x;
    mediump float omega = params.y;
    mediump float t = params.z;

    mediump float sum_re = 0.0;
    mediump float sum_im = 0.0;
    mediump float n = 0.0;
    mediump float rings = 0.0;

    for (int i = 0; i < 4; ++i)
    {
        if (emitters[i].z > 0.5)
        {
            mediump vec2 e = emitters[i].xy;
            mediump float phase = emitters[i].w;
            mediump float dx = p.x - e.x;
            mediump float dy = p.y - e.y;
            mediump float r = sqrt(dx * dx + dy * dy);
            mediump float ang = k * r + phase;
            sum_re += cos(ang);
            sum_im += sin(ang);
            n += 1.0;

            mediump float crest = cos(k * r - omega * t + phase);
            mediump float ring = step(0.94, crest);
            mediump float fade = floor(clamp(1.0 - r / 95.0, 0.0, 0.999) * 3.0) / 2.0;
            rings += ring * fade;
        }
    }

    mediump float I = 0.0;
    if (n > 0.5)
    {
        I = (sum_re * sum_re + sum_im * sum_im) / (n * n);
    }
    I = clamp(I, 0.0, 1.0);

    // Row number (2 masts): m = round((k·(r0−r1) − (φ1−φ0)) / 2π)
    mediump float band_here = 0.0;
    if (emitters[0].z > 0.5 && emitters[1].z > 0.5)
    {
        mediump float r0 = distance(p, emitters[0].xy);
        mediump float r1 = distance(p, emitters[1].xy);
        mediump float dphi = emitters[1].w - emitters[0].w;
        mediump float m = (k * (r0 - r1) - dphi) / 6.2831853;
        band_here = floor(m + 0.5);
    }

    mediump float lane_w = 0.0;
    lane_w += step(0.91, I) * 0.28;
    lane_w += step(0.955, I) * 0.32;
    lane_w += step(0.985, I) * 0.30;

    mediump float highlight_on = step(0.5, lane.y);
    mediump float same_band = 1.0 - step(0.5, abs(band_here - lane.x));
    // Active lane: bright saturated amber; other lanes: darker amber (not grey).
    mediump float boost = mix(1.0, mix(0.55, 1.15, same_band), highlight_on);
    lane_w = clamp(lane_w * boost, 0.0, 1.0);

    mediump float ring_q = floor(clamp(rings, 0.0, 0.999) * 3.0) / 2.0;

    mediump vec3 amber = vec3(0.92, 0.55, 0.12);
    mediump vec3 bright_amber = vec3(1.0, 0.72, 0.18);
    mediump vec3 lane_col = mix(amber, bright_amber, highlight_on * same_band);
    // Lanes over a zone — amber does not fade inside the current.
    mediump float mix_w = clamp(lane_w * night, 0.0, 1.0);
    mediump vec3 lit = mix(base, lane_col, mix_w);
    lit = mix(lit, amber, ring_q * night * 0.18);

    mediump vec3 col = mix(shore_col, clamp(lit, 0.0, 1.0), wmask);

    out_fragColor = vec4(col, tex.a);
}
