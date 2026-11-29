#version 140

// Window emission. In the fog apron (±40 px): a soft amber blob.
// Elsewhere: sharp windows times tint.

in highp vec2 var_world_xy;
in mediump vec2 var_texcoord0;
out vec4 out_fragColor;
uniform mediump sampler2D texture_sampler;
uniform fs_uniforms
{
    mediump vec4 params;
    mediump vec4 fog_glow;
    mediump vec4 fog_rect;
    mediump vec4 fog_params;
    mediump vec4 fog_ship;
    mediump vec4 fog_p0;
    mediump vec4 fog_p1;
    mediump vec4 fog_p2;
    mediump vec4 fog_p3;
    mediump vec4 fog_p4;
    mediump vec4 fog_p5;
    mediump vec4 tint;
};

mediump float tile_hash(highp vec2 tile)
{
    return fract(sin(dot(tile, vec2(12.9898, 78.233))) * 43758.5453);
}

mediump float fog_rect_signed(highp vec2 p, mediump vec4 rect)
{
    if (rect.y <= rect.x)
    {
        return -9999.0;
    }
    mediump float dx = 0.0;
    if (p.x < rect.x)
    {
        dx = rect.x - p.x;
    }
    else if (p.x > rect.y)
    {
        dx = p.x - rect.y;
    }
    mediump float dy = 0.0;
    if (p.y < rect.z)
    {
        dy = rect.z - p.y;
    }
    else if (p.y > rect.w)
    {
        dy = p.y - rect.w;
    }
    if (dx > 0.0 || dy > 0.0)
    {
        return -max(dx, dy);
    }
    mediump float mx = min(p.x - rect.x, rect.y - p.x);
    mediump float my = min(p.y - rect.z, rect.w - p.y);
    return max(min(mx, my), 0.0);
}

// Simplified fog reveal (same idea as fog.fp, sampled at the tile center, no fringe).
mediump float seg_dist(highp vec2 p, highp vec2 a, highp vec2 b)
{
    highp vec2 ab = b - a;
    mediump float L = max(dot(ab, ab), 0.0001);
    mediump float h = clamp(dot(p - a, ab) / L, 0.0, 1.0);
    return distance(p, a + ab * h);
}

mediump float tile_revealed(highp vec2 c)
{
    mediump float fade = clamp(fog_params.y, 0.0, 1.0);
    mediump vec4 pts[7];
    pts[0] = fog_p0;
    pts[1] = fog_p1;
    pts[2] = fog_p2;
    pts[3] = fog_p3;
    pts[4] = fog_p4;
    pts[5] = fog_p5;
    pts[6] = vec4(fog_ship.xy, fog_ship.w, fog_ship.z);
    highp vec2 prev = vec2(0.0);
    mediump float prev_r = 0.0;
    mediump float have_prev = 0.0;
    for (int i = 0; i < 7; ++i)
    {
        if (pts[i].w > 0.5)
        {
            mediump float rr = max(pts[i].z, 0.0) * fade;
            if (rr > 0.5)
            {
                if (distance(c, pts[i].xy) < rr) return 1.0;
                if (have_prev > 0.5 && seg_dist(c, prev, pts[i].xy) < min(prev_r, rr)) return 1.0;
                prev = pts[i].xy;
                prev_r = rr;
                have_prev = 1.0;
            }
        }
    }
    return 0.0;
}

void main()
{
    mediump vec4 tex = texture(texture_sampler, var_texcoord0);
    mediump float tint_keep = tint.a * 0.0000001 + tint.r * 0.0000001 + tint.g * 0.00000019;

    highp vec2 p = floor(var_world_xy) + vec2(0.5, 0.5);
    mediump float sd = fog_rect_signed(p, fog_rect);
    mediump float fog_live = step(0.5, fog_params.x);
    highp vec2 tile = floor(p / 16.0);
    // Whole-tile decision: soft only when the tile is under fog or on its edge
    // and not revealed. Otherwise: sharp windows.
    highp vec2 tc = tile * 16.0 + vec2(8.0, 8.0);
    mediump float sd_t = fog_rect_signed(tc, fog_rect);
    mediump float in_soft = fog_live * step(-12.0, sd_t) * (1.0 - tile_revealed(tc));
    mediump float ph = tile_hash(tile) * 6.2831853;
    mediump float period = max(params.y, 0.5);
    mediump float flicker = 0.88 + 0.12 * sin(params.x * (6.2831853 / period) + ph);

    if (in_soft > 0.5)
    {
        // Do not discard on tex.a — that clips the gaussian to the atlas window shape
        // and it reads as a hard salmon blob instead of a soft glow.
        highp vec2 local = p - (tile * 16.0 + vec2(8.0, 8.0));
        // Disc inscribed in the 16x16 quad: fades to 0 at r=8, so no square edge.
        mediump float blob = 1.0 - smoothstep(1.5, 7.5, length(local));
        blob = blob * blob;
        mediump float fog_a = clamp(params.z, 0.0, 0.6);
        // Falloff at the apron shore (sd→-40); at the fog edge (sd≈0) the soft glow is faint too.
        mediump float edge = smoothstep(-12.0, 2.0, sd_t);
        mediump float a = clamp(blob * fog_a * flicker * max(edge, 0.6), 0.0, 0.6) + tint_keep;
        if (a < 0.015)
        {
            discard;
        }
        // Blend Defolda: premultiplied alpha.
        out_fragColor = vec4(fog_glow.rgb * a, a);
        return;
    }

    // While fog is live, in the wider band around the rect (−80…−40): no sharp atlas sample
    // (otherwise salmon shows just past the soft apron). Far from fog (sd < −80) sharp is fine.

    if (tex.a < 0.015)
    {
        discard;
    }
    mediump float sharp_a = tex.a * flicker;
    if (sharp_a < 0.015)
    {
        discard;
    }
    out_fragColor = vec4(tex.rgb * tint.rgb, sharp_a * tint.a);
}
