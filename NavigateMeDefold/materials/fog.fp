#version 140

// Fog layer above the world (water, land, rocks, whirls, wrecks).
// Alpha 0 shows what is underneath; alpha 1 is solid fog.
// Lane flash: dim amber in the fog color, not a hole.

in highp vec2 var_world_xy;
in mediump vec2 var_texcoord0;

out vec4 out_fragColor;

uniform mediump sampler2D texture_sampler;

uniform fs_uniforms
{
    mediump vec4 emitters[4];
    // params = (k, omega, time, night_strength)
    mediump vec4 params;
    // lane = (band_index, enabled 0/1, 0, 0)
    mediump vec4 lane;
    // Fog rects (up to 2): (x1, x2, y1, y2); inactive when x2 <= x1
    mediump vec4 fog_rect[2];
    // fog_params = (fog_on 0/1, reveal_fade 0..1, time, reveal_r)
    mediump vec4 fog_params;
    // fog_ship = (x, y, active, r) — reveal center, ahead of the bow
    mediump vec4 fog_ship;
    // fog_storm = (x, y, r, flash_amount) — storm lightning reveals under the cloud
    mediump vec4 fog_storm;
    // Trail: (x, y, r, active)
    mediump vec4 fog_p0;
    mediump vec4 fog_p1;
    mediump vec4 fog_p2;
    mediump vec4 fog_p3;
    mediump vec4 fog_p4;
    mediump vec4 fog_p5;
};

mediump float fog_edge_jag(highp vec2 p, mediump float t)
{
    mediump float n1 = sin(p.y * 0.48 + t * 1.35);
    mediump float n2 = cos(p.x * 0.36 + t * 0.95);
    mediump float n3 = sin((p.x * 0.7 + p.y) * 0.2 + t * 1.05);
    return floor(n1 * 3.0 + n2 * 2.5 + n3 * 2.0 + 0.001);
}

mediump float fog_soft_edge(mediump float d, mediump float radius, highp vec2 p, mediump float t)
{
    mediump float jag = fog_edge_jag(p, t);
    mediump float rr = max(radius + jag, 0.5);
    mediump float edge = 4.0;
    mediump float raw = clamp((rr - d) / edge, 0.0, 1.0);
    mediump float grain = mod(floor(p.x) + floor(p.y * 0.5), 2.0);
    raw = clamp(raw + (grain - 0.5) * 0.1, 0.0, 1.0);
    return floor(raw * 5.0 + 0.001) / 4.0;
}

mediump float fog_dist_seg(highp vec2 p, mediump vec2 a, mediump vec2 b)
{
    mediump vec2 pa = p - a;
    mediump vec2 ba = b - a;
    mediump float denom = max(dot(ba, ba), 0.0001);
    mediump float hh = clamp(dot(pa, ba) / denom, 0.0, 1.0);
    return length(pa - ba * hh);
}

mediump float fog_rect_mask(highp vec2 p, mediump vec4 rect, mediump float t)
{
    if (rect.y <= rect.x)
    {
        return 0.0;
    }
    mediump float n1 = sin(p.y * 0.48 + t * 1.35);
    mediump float n2 = cos(p.x * 0.36 + t * 0.95);
    mediump float n3 = sin((p.x * 0.7 + p.y) * 0.2 + t * 1.05);
    mediump float jx = floor(n1 * 4.0 + n3 * 3.0 + 0.001);
    mediump float jy = floor(n2 * 3.0 + n1 * 2.0 + 0.001);
    mediump float x1 = rect.x + jx;
    mediump float x2 = rect.y - floor(n2 * 3.0 + n3 * 2.0 + 0.001);
    mediump float y1 = rect.z + jy;
    mediump float y2 = rect.w - floor(n3 * 3.0 + n2 * 2.0 + 0.001);
    if (p.x < x1 || p.x > x2 || p.y < y1 || p.y > y2)
    {
        return 0.0;
    }
    mediump float edge = 7.0;
    mediump float mx = min(p.x - x1, x2 - p.x);
    mediump float my = min(p.y - y1, y2 - p.y);
    mediump float m = min(mx, my);
    mediump float raw = clamp(m / edge, 0.0, 1.0);
    return floor(raw * 5.0 + 0.001) / 4.0;
}

mediump float fog_rect_inward(highp vec2 p, mediump vec4 rect)
{
    if (rect.y <= rect.x)
    {
        return 0.0;
    }
    mediump float mx = min(p.x - rect.x, rect.y - p.x);
    mediump float my = min(p.y - rect.z, rect.w - p.y);
    return max(min(mx, my), 0.0);
}

// Best reveal: circles at their own r, plus segments at r = min(ra, rb).
mediump float fog_reveal_at(highp vec2 p)
{
    mediump float fade = clamp(fog_params.y, 0.0, 1.0);
    if (fade < 0.001)
    {
        return 0.0;
    }
    mediump float t = fog_params.z;
    mediump float best = 0.0;
    mediump vec2 prev = vec2(0.0);
    mediump float prev_r = 0.0;
    mediump float have_prev = 0.0;

    mediump vec4 pts[7];
    pts[0] = fog_p0;
    pts[1] = fog_p1;
    pts[2] = fog_p2;
    pts[3] = fog_p3;
    pts[4] = fog_p4;
    pts[5] = fog_p5;
    pts[6] = vec4(fog_ship.xy, fog_ship.w, fog_ship.z);

    for (int i = 0; i < 7; ++i)
    {
        if (pts[i].w > 0.5)
        {
            mediump float rr = max(pts[i].z, 0.0) * fade;
            if (rr > 0.5)
            {
                mediump float d = distance(p, pts[i].xy);
                best = max(best, fog_soft_edge(d, rr, p, t));
                if (have_prev > 0.5)
                {
                    mediump float sr = min(prev_r, rr);
                    if (sr > 0.5)
                    {
                        mediump float ds = fog_dist_seg(p, prev, pts[i].xy);
                        best = max(best, fog_soft_edge(ds, sr, p, t));
                    }
                }
                prev = pts[i].xy;
                prev_r = rr;
                have_prev = 1.0;
            }
        }
    }
    return best;
}

void main()
{
    mediump vec4 tex = texture(texture_sampler, var_texcoord0);
    if (tex.a < 0.01)
    {
        discard;
    }

    highp vec2 p = floor(var_world_xy) + vec2(0.5, 0.5);
    mediump float t = fog_params.z;
    mediump float fog_on = fog_params.x;

    // With fog off this layer is invisible (building lights are a separate tilemap).
    if (fog_on < 0.5)
    {
        discard;
    }

    mediump float fm = 0.0;
    fm = max(fm, fog_rect_mask(p, fog_rect[0], t));
    fm = max(fm, fog_rect_mask(p, fog_rect[1], t));

    mediump float reveal = fog_reveal_at(p);
    mediump float storm_c = 0.0;
    if (fog_storm.w > 0.05 && fog_storm.z > 0.5)
    {
        mediump float sd = distance(p, fog_storm.xy);
        // Hard disc in the center (terrain reveal), soft edge 6 px.
        mediump float hard = 1.0 - step(fog_storm.z - 6.0, sd);
        mediump float soft = fog_soft_edge(sd, fog_storm.z, p, t);
        storm_c = max(hard, soft) * clamp(fog_storm.w, 0.0, 1.0);
    }
    mediump float cover = fm * (1.0 - clamp(reveal, 0.0, 1.0))
        * (1.0 - clamp(storm_c, 0.0, 1.0));
    cover = floor(cover * 5.0 + 0.001) / 4.0;

    if (cover < 0.001)
    {
        discard;
    }

    mediump vec3 fog_lo = vec3(0.16, 0.24, 0.40);
    mediump vec3 fog_hi = vec3(0.24, 0.34, 0.48);
    mediump float grain = mod(floor(p.x) + floor(p.y * 0.5), 2.0);
    mediump vec3 fcol = mix(fog_lo, fog_hi, grain * 0.22);

    mediump float k = params.x;
    mediump float night = params.w;
    mediump float sum_re = 0.0;
    mediump float sum_im = 0.0;
    mediump float n = 0.0;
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
        }
    }
    mediump float I = 0.0;
    if (n > 0.5)
    {
        I = (sum_re * sum_re + sum_im * sum_im) / (n * n);
    }
    I = clamp(I, 0.0, 1.0);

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
    mediump float boost = mix(1.0, mix(0.55, 1.15, same_band), highlight_on);
    lane_w = clamp(lane_w * boost, 0.0, 1.0);
    mediump vec3 amber = vec3(0.92, 0.55, 0.12);
    mediump vec3 bright_amber = vec3(1.0, 0.72, 0.18);
    mediump vec3 lane_col = mix(amber, bright_amber, highlight_on * same_band);
    mediump float mix_w = clamp(lane_w * night, 0.0, 1.0);
    fcol = mix(fcol, lane_col, clamp(0.35 * mix_w, 0.0, 1.0));

    out_fragColor = vec4(fcol, cover * tex.a);
}
