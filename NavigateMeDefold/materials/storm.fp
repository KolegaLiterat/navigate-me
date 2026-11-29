#version 140

// Cloud v4: alpha wave on the rim, shadow from the mask. Premultiplied alpha: rgb * a.
// The eye flash lives in atlas frames (columns 1-3). No Bayer dither and no separate eye-flash.

in highp vec2 var_world_xy;
in mediump vec2 var_texcoord0;

out vec4 out_fragColor;

uniform mediump sampler2D texture_sampler;

uniform fs_uniforms
{
    // tint.xyz = color, tint.w = alpha (shadow / role)
    mediump vec4 tint;
    // anim = (time, unused, unused, unused)
    mediump vec4 anim;
    // wave = (amp, freq, darken, mode) mode: 0 cloud, 1 shadow
    mediump vec4 wave;
    // center = (cx, cy, half_w, half_h) — spare values for tuning
    mediump vec4 center;
};

mediump float edge_noise(highp vec2 p, mediump float t)
{
    mediump float n1 = sin(p.x * 0.55 + t * 1.7);
    mediump float n2 = cos(p.y * 0.48 + t * 1.1);
    mediump float n3 = sin((p.x + p.y) * 0.31 + t * 0.9);
    return (n1 + n2 * 0.7 + n3 * 0.5) * 0.33;
}

void main()
{
    mediump vec4 tex = texture(texture_sampler, var_texcoord0);
    mediump float a = tex.a;
    if (a < 0.02)
    {
        discard;
    }

    highp vec2 p = floor(var_world_xy) + vec2(0.5);
    mediump float t = anim.x;
    mediump float mode = wave.w;

    // Wave the outer alpha rings (3 levels on the rim).
    mediump float amp = wave.x;
    if (amp > 0.001 && a < 0.92)
    {
        mediump float n = edge_noise(p, t * wave.y);
        mediump float aa = a + n * amp;
        aa = floor(aa * 4.0 + 0.001) / 3.0;
        a = clamp(aa, 0.0, 1.0);
        if (a < 0.02)
        {
            discard;
        }
    }

    mediump vec3 col = tex.rgb;
    mediump float darken = clamp(wave.z, 0.0, 1.0);
    col *= darken;

    if (mode > 0.5)
    {
        // Shadow: one color, alpha from the mask.
        mediump float sa = a * tint.w;
        out_fragColor = vec4(tint.xyz * sa, sa);
        return;
    }

    mediump float ta = a * tint.w;
    mediump vec3 out_rgb = col * tint.xyz * ta;
    out_fragColor = vec4(out_rgb, ta);
}
