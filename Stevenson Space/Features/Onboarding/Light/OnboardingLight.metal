// The onboarding's one light: about 60,000 motes that form every scene in
// turn. A mote's place is worked out from its index alone, so nothing is kept
// between frames, and a morph is a mix of the same mote in two formations.
//
// Stage units: x and y are fractions of the stage's width, y up, with the
// origin at the stage's centre.

#include <metal_stdlib>
using namespace metal;

// MARK: - Shared with LightStage.swift

struct Uniforms {
    float4 view;       // width, height (px), time, sprite scale
    float4 stage;      // centre x, centre y (px, y down), unit (px), brightness
    float4 camera;     // yaw, pitch, 1 with Reduce Motion, _
    float4 morph;      // from, to, mix, stars
    float4 ring;       // progress, seconds since the strike, tint mix, overall light
    float4 ringTint;   // rgb
    float4 day;        // segments from, segments to, mix, focused segment
    float4 dayFrom;    // rgb, how far one segment is picked out
    float4 dayTo;      // rgb
    float4 code;       // scan height, _, _, _
    float4 lunch;      // chosen weight of 4th, 5th, 6th, split
    float4 lunchHalf;  // lit half (-1 A, 1 B, 0 both), seconds since a class lit, _, seconds a picture has been turning
    float4 pulse;      // where it set out from (x, y), seconds since (< 0 none), the form it set out through
    float4 voice;      // how loud it is, 0 asking to 1 answering, seconds since the bell swung (< 0 none), _
    float4 touch;      // x, y (px, y down), strength, radius (px)
    float4 fade;       // full light above (px), dark below (px), amount, reveal radius (px, < 0 none)
    float4 phone;      // slid from its head (0) to its foot (1), turned to show its side, its button pressed, sway
    float4 controls[3]; // centre x, y, half the width, half the height
    uint4 bars;        // 95 barcode modules
};

struct GlyphPoint {
    packed_float2 position;
    uchar4 color;      // alpha: how near it is to an edge in the picture
};

enum Form : int {
    formDust = 0, formPoint, formDigit, formRing, formDay, formCode,
    formLunch, formWorld, formEmoji, formPhone, formControls, formVoice, formBell, formTiles
};

constant float TAU = 6.2831853;

/// 1, or 0 with Reduce Motion, when light still shimmers and glows but nothing
/// travels, turns or is thrown about.
static float motion(constant Uniforms &u) { return 1. - u.camera.z; }

// MARK: - Noise and easing

static uint pcg(uint v) {
    uint s = v * 747796405u + 2891336453u;
    uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
    return (w >> 22u) ^ w;
}

static float random(uint i, uint k) { return float(pcg(pcg(i) + k) >> 8) / 16777216.; }

static float hash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float hash(float3 p) {
    p = fract(p * float3(.1031, .1030, .0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}

static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * f * (f * (f * 6. - 15.) + 10.);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x),
               mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
}

static float noise(float3 p) {
    float3 i = floor(p), f = fract(p);
    f = f * f * (3. - 2. * f);
    return mix(mix(mix(hash(i), hash(i + float3(1, 0, 0)), f.x),
                   mix(hash(i + float3(0, 1, 0)), hash(i + float3(1, 1, 0)), f.x), f.y),
               mix(mix(hash(i + float3(0, 0, 1)), hash(i + float3(1, 0, 1)), f.x),
                   mix(hash(i + float3(0, 1, 1)), hash(i + float3(1, 1, 1)), f.x), f.y), f.z);
}

static float clouds(float2 p) {
    float a = .5, s = 0.;
    float2x2 turn = float2x2(float2(.8, .6), float2(-.6, .8));
    for (int i = 0; i < 4; i++) {
        s += a * noise(p);
        p = turn * p * 2.03 + 7.1;
        a *= .5;
    }
    return s;
}

// `smoothstep` is undefined when the edges run downwards, which these do.
static float ramp(float a, float b, float x) {
    float k = clamp((x - a) / (b - a), 0., 1.);
    return k * k * (3. - 2. * k);
}

static float easeInOut(float a, float b, float x) {
    float k = clamp((x - a) / (b - a), 0., 1.);
    return k * k * k * (k * (k * 6. - 15.) + 10.);
}

static float easeOut(float a, float b, float x) {
    float k = clamp((x - a) / (b - a), 0., 1.);
    return 1. - pow(1. - k, 4.);
}

static float2 rotate(float a, float2 v) {
    float c = cos(a), s = sin(a);
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// MARK: - Colour

// Each ramp runs from a deep shade through the colour to white-hot.
static float3 gold(float h) {
    float3 c = mix(float3(.55, .14, .01), float3(1., .56, .12), ramp(0., .5, h));
    return mix(c, float3(1.5, 1.25, .86), ramp(.55, 1., h));
}

static float3 ice(float h) {
    float3 c = mix(float3(.02, .10, .42), float3(.16, .52, 1.), ramp(0., .5, h));
    return mix(c, float3(1.05, 1.3, 1.55), ramp(.55, 1., h));
}

static float3 leaf(float h) {
    float3 c = mix(float3(.0, .20, .09), float3(.10, .86, .42), ramp(0., .5, h));
    return mix(c, float3(1.05, 1.5, 1.2), ramp(.55, 1., h));
}

static float3 violet(float h) {
    float3 c = mix(float3(.12, .03, .42), float3(.56, .30, 1.), ramp(0., .5, h));
    return mix(c, float3(1.3, 1.15, 1.6), ramp(.55, 1., h));
}

static float3 tinted(float3 tint, float h) {
    float3 c = mix(tint * tint * .5, tint, ramp(0., .5, h));
    return mix(c, float3(1.2) + tint * .35, ramp(.6, 1., h));
}

// MARK: - Formations

struct Mote {
    float3 p;
    float3 c;
    float size;
    float light;
};

// Four random numbers that belong to one mote for good.
struct Seed {
    uint id;
    float a, b, c, d;
};

/// How far a spark has flown. With Reduce Motion it glints where it is.
static float flown(float life, Seed m, constant Uniforms &u) {
    return motion(u) == 0. ? m.c : life;
}

/// What an edge has with Reduce Motion in place of a light that runs round it:
/// parts of it glow and fade where they are.
static float glimmer(float2 at, float t) {
    return .75 * noise(float3(at * 7., t * .7));
}

/// The countdown: strands of light woven round a ring, corona wisps, sparks.
static Mote ring(Seed m, constant Uniforms &u) {
    const float R = .285;
    float t = u.view.z, a = m.a * TAU, hot;
    float progress = u.ring.x, since = u.ring.y;
    // Landing on Home, the weave pulls tight into the dial's own flat ring.
    float settled = u.ring.z * ramp(.75, 1.6, since);
    Mote o;
    if (m.d < .60) {
        float strand = floor(m.b * 6.);
        float twist = strand * TAU / 6. + 4. * a + t * (.55 + .1 * strand) * motion(u);
        float n = noise(float3(cos(a) * 1.7, sin(a) * 1.7, t * .22 + strand * 3.));
        float rho = (.010 + .034 * n * n) * (1. + .25 * sin(3. * a - t * motion(u))) * (1. - settled);
        float r = R + rho * cos(twist) + (m.c - .5) * mix(.0035, .032, settled);
        o.p = float3(r * sin(a), r * cos(a), rho * sin(twist) * 1.7);
        hot = .42 + .40 * n + .25 * cos(twist);
        o.size = 1.35;
        o.light = .62;
    } else if (m.d < .93) {
        float w = noise(float3(sin(a) * 2.3, cos(a) * 2.3, t * .18)) * .65
                + noise(float3(sin(a) * 6., cos(a) * 6., t * .3 + 9.)) * .45;
        float e = pow(m.c, 2.6);
        float outside = R + .012 + .20 * e * w * w * 1.7, inside = R - .012 - .055 * e * w;
        float r = mix(outside, inside, step(.80, m.b));
        a += t * .05 * motion(u) + e * .30;
        o.p = float3(r * sin(a), r * cos(a), (m.b - .5) * .05 * (1. + 3. * e));
        hot = .40 * (1. - e) + .12;
        o.size = 1.25;
        o.light = .50 * (1. - e * .85);
    } else {
        float life = fract(t / (2.2 + 2.5 * m.b) + m.c);
        float way = flown(life, m, u), r = R + .02 + .26 * way * (.4 + m.b);
        a += way * .5;
        o.p = float3(r * sin(a), r * cos(a), (m.b - .5) * .3 * way);
        hot = .75;
        o.size = 1.7;
        o.light = .95 * (1. - life) * ramp(0., .1, life);
    }

    // Lit up to the time that has passed, with a bright head at the present.
    float turn = fract(a / TAU), ahead = progress - turn;
    float lit = ramp(-.004, .004, ahead);
    float head = exp(-abs(ahead) * 26.) * lit;
    if (m.d >= .60) {
        lit = mix(ramp(-.05, .03, ahead) * ramp(0., .07, turn), 1., ramp(.985, 1., progress));
        o.light *= 1. - settled;
    }
    float heat = mix(clamp(hot + .55 * head, 0., 1.), .5, settled);
    o.c = mix(gold(heat), tinted(u.ringTint.rgb, heat), u.ring.z);
    o.light *= mix(.13, 1., lit) * (1. + 1.4 * head);

    // The strike throws the ring open from a point, a little past its size.
    float open = easeOut(0., .75 + .5 * m.b, since);
    float overshoot = 1. + .42 * exp(-since * 3.2) * sin(since * 7.5 + m.c) * m.c;
    float flash = exp(-since * 2.6);
    o.p *= open * overshoot;
    o.c = mix(o.c, mix(gold(1.), tinted(u.ringTint.rgb, 1.), u.ring.z), flash * .8);
    o.light *= 1. + 2.5 * flash;
    o.light = mix(o.light, .5 + .5 * o.light, ramp(1.5, .0, since) * .4);
    return o;
}

/// The day: one curtain of light per period, as wide as the period is long.
static Mote curtains(Seed m, constant float4 *segments, int count, float3 color,
                     float focus, float picked, float t, float motion) {
    float f = m.a * float(count);
    int i = min(int(f), count - 1);
    float l = f - float(i);
    float4 s = segments[i];
    float x = mix(s.x, s.y, l), base = -.20;
    float n1 = noise(float3(x * 7., t * .28, float(i) * 1.7));
    float n2 = noise(float3(x * 46., t * .5, 3.));
    float ray = pow(n2, 2.2) * 2.6;
    // The period under the finger stands taller and brighter than the rest, or
    // only brighter with Reduce Motion.
    float held = picked * exp(-abs(float(i) - focus) * 2.2);
    float quiet = mix(1., .45, picked) + .80 * held;
    float y, hot;
    Mote o;
    o.size = 1.25;
    if (m.d < .09) {
        y = base + (m.c - .5) * .003;
        hot = .80;
        o.light = .55;
        o.size = 1.35;
    } else if (m.d < .93) {
        float e = pow(m.c, 1.35);
        float height = (.24 + .40 * n1) * (.75 + .5 * s.z) * (1. + .28 * held * motion);
        y = base + e * height;
        float edge = ramp(0., .08, l) * ramp(1., .92, l);
        hot = mix(.62, .10, ramp(0., .75, e)) + .22 * ray * (1. - e) + .18 * held * (1. - e);
        o.light = (.16 + .95 * ray) * pow(1. - e, .95) * 1.1 + .55 * (1. - edge) * (1. - e);
    } else {
        y = base - .012 - .10 * m.c * m.c;
        hot = .25;
        o.light = .20 * (1. - m.c);
    }
    float z = .05 * sin(x * 8. + t * .45) + .030 * sin(x * 19. - t * .6);
    x += .006 * sin(y * 22. + t * .8 + x * 9.) * ramp(base, .2, y);
    o.p = float3(x, y, z * ramp(base - .02, base + .1, y));
    o.c = tinted(color, hot);
    o.light *= quiet;
    return o;
}

static Mote day(Seed m, constant Uniforms &u, constant float4 *segments) {
    float delay = m.a * .25 + m.c * .18;
    float k = easeInOut(delay, .57 + delay, u.day.z);
    float t = u.view.z, focus = u.day.w, picked = u.dayFrom.w;
    if (k <= 0.) return curtains(m, segments, int(u.day.x), u.dayFrom.rgb, focus, picked, t, motion(u));
    Mote to = curtains(m, segments + 12, int(u.day.y), u.dayTo.rgb, focus, picked, t, motion(u));
    if (k >= 1.) return to;
    Mote o = curtains(m, segments, int(u.day.x), u.dayFrom.rgb, focus, picked, t, motion(u));
    float swirl = k * (1. - k) * 4.;
    o.p = mix(o.p, to.p, k);
    o.p.y += .05 * swirl * (m.b - .3);
    o.p.z += .16 * swirl * (m.c - .5);
    o.c = mix(o.c, to.c, k);
    o.light = mix(o.light, to.light, k) * (1. + .6 * swirl);
    return o;
}

/// The ID: 95 modules of a barcode spun out of falling light. The pattern is
/// made up, and scans as nothing.
static Mote barcode(Seed m, constant Uniforms &u) {
    float t = u.view.z, scan = u.code.x;
    int module = int(m.a * 95.);
    for (int k = 0; k < 5; k++) {
        if (((u.bars[module >> 5] >> uint(module & 31)) & 1u) == 1u) break;
        module = (module + 1) % 95;
    }
    const float width = .78, half_ = .185;
    float x = (float(module) + .06 + .88 * m.b) / 95. * width - width * .5;
    float fall = m.c * 2. * half_ + t * (.035 + .0875 * random(uint(module), 9u)) * motion(u);
    float y = fall - 2. * half_ * floor(fall / (2. * half_)) - half_;
    float fiber = noise(float3(x * 220., y * 9. - t * .8 * motion(u), 2. + t * .8 * (1. - motion(u))));
    float above = y - scan;
    float near = exp(-abs(above) * 34.);
    float trail = exp(-max(above, 0.) * 9.) * step(0., above);
    Mote o;
    float hot = .30 + .34 * fiber + .5 * near + .18 * trail;
    o.p = float3(x, y, .022 * sin(x * 11. + t * .7 * motion(u)) + .05 * near);
    o.size = 1.25 + .5 * near;
    o.light = (.28 + .62 * fiber * fiber) * (1. + 1.6 * near + .5 * trail);
    if (m.d > .95) {
        float life = fract(t / (2. + 2. * m.b) + m.c);
        float way = flown(life, m, u);
        o.p = float3(x * (1. + .12 * way), scan + (m.b - .5) * .22 * way, .25 * way * (m.c - .3));
        o.light = .9 * (1. - life) * max(motion(u), ramp(0., .1, life));
        hot = .85;
        o.size = 1.7;
    }
    o.c = leaf(clamp(hot, 0., 1.));
    return o;
}

/// Lunch: 4th, 5th and 6th period as worlds. The chosen one grows, turns gold
/// and parts into its halves, taking light from the other two.
static Mote worlds(Seed m, constant Uniforms &u) {
    float t = u.view.z;
    float3 chosen = u.lunch.xyz;
    float any = min(chosen.x + chosen.y + chosen.z, 1.);
    int own = int(m.id % 3u);
    // Two motes in five go wherever lunch is.
    float3 share = float3(own == 0, own == 1, own == 2);
    if (m.d >= .60) share = mix(share, chosen / max(any, .001), any);

    float y = 1. - 2. * fract(m.a * 7.13 + m.b), r = sqrt(max(1. - y * y, 0.)), a = m.b * TAU;
    float3 n = float3(r * cos(a), y, r * sin(a));
    float which = share.y + 2. * share.z;
    float surface = noise(n * 2.2 + float3(which * 7., t * .22, 0.)) * .6
                  + noise(n * 5. + t * .15 + which * 3.) * .3 + noise(n * 11. + which) * .14;
    float land = ramp(.42, .72, surface);

    float me = dot(share, chosen);
    float split = u.lunch.w * me;
    n.xz = rotate((t * .30 * motion(u) + which * 1.3) * (1. - split), n.xz);
    float side = step(0., n.x) * 2. - 1.;

    // Each world's own size and place, blended by how much this mote is in it.
    float3 radius = mix(float3(.118 - .045 * any), float3(.200), chosen);
    // The other two step aside for the chosen one.
    float3 rest = float3(-.30, 0., .30);
    float3 aside = float3(-.355 - .045 * chosen.y, chosen.x * .20 - chosen.z * .20, .355 + .045 * chosen.y);
    float3 place = mix(mix(rest, aside, any), rest * .62, chosen);
    float size = dot(share, radius), centre = dot(share, place);

    float3 p = n * size * (1. + .10 * (surface - .45));
    p.x += side * .030 * split;
    p += float3(centre, mix(-.02, .02, me) * any, -.14 * any * (1. - me));

    float rim = 1. - abs(n.z);
    float hot = .12 + .50 * land + .22 * rim * rim;
    Mote o;
    o.p = p;
    o.size = 1.2 + .6 * max(n.z, 0.);
    o.light = (.16 + .80 * land + .35 * pow(rim, 3.)) * (n.z < 0. ? .22 : 1.) * mix(1., .55, any * (1. - me));
    float3 lunch = gold(clamp(hot + .12, 0., 1.));
    float3 other = mix(float3(.10, .13, .14), float3(.42, .50, .52), hot);
    float lit = u.lunchHalf.x == 0. ? 1. : step(0., side * u.lunchHalf.x);
    float3 halves = mix(other, lunch * 1.15, lit);
    o.c = mix(mix(leaf(hot * .85), lunch, me), halves, split);
    return o;
}

/// A class before it has a name: a world with nothing on it yet.
static Mote world(Seed m, constant Uniforms &u) {
    float t = u.view.z;
    float y = 1. - 2. * m.a, r = sqrt(max(1. - y * y, 0.)), a = m.b * TAU;
    float3 n = float3(r * cos(a), y, r * sin(a));
    float surface = noise(n * 2. + float3(0., t * .25, 0.)) * .6
                  + noise(n * 4.8 - t * .2) * .3 + noise(n * 10.) * .13;
    float land = ramp(.42, .74, surface);
    n.xz = rotate(t * .35 * motion(u), n.xz);
    float rim = 1. - abs(n.z);
    Mote o;
    o.p = n * .205 * (1. + .16 * (surface - .45));
    o.c = ice(.10 + .42 * land + .25 * rim * rim) * .75;
    o.light = (.14 + .7 * land + .35 * pow(rim, 3.)) * (n.z < 0. ? .22 : 1.);
    o.size = 1.2 + .6 * max(n.z, 0.);
    return o;
}

/// A digit or an emoji, from points sampled inside its shape.
static Mote glyph(Seed m, constant Uniforms &u, const device GlyphPoint *points, bool isDigit) {
    GlyphPoint g = points[m.id];
    float2 at = float2(g.position);
    float3 color = float3(g.color.rgb) / 255.;
    float edge = float(g.color.a) / 255.;   // what holds the light
    Mote o;
    if (isDigit) {
        // A hot rim round a dimmer body, with a few grains straying off it.
        float t = u.view.z, stray = pow(m.d, 9.), way = m.b * TAU;
        float flow = noise(float3(at * 7., t * .5));
        o.p = float3(at * .62, (m.c - .5) * .05);
        o.p.xy += float2(cos(way), sin(way)) * (.003 + .055 * stray * (.6 + .4 * sin(t * 1.7 + m.c * TAU)));
        float hot = mix(.18 + .45 * flow, .74, edge) + .12 * (m.b - .5);
        o.c = color.r > .1 ? gold(hot) : leaf(hot);   // a tick has no red in it
        o.light = mix(.16 + .42 * flow, .78, edge) * (1. - .5 * stray);
        o.size = 1.35;
    } else {
        // Cut from a slab, brighter parts forward, and swung round from the
        // moment it catches light, though never so far that the slab shows.
        float since = u.lunchHalf.w;
        o.p = float3(at * .50 + float2(0., .02),
                     (color.r + color.g + color.b - 1.2) * .045 + (m.c - .5) * .075);
        o.p.xz = rotate(mix(.2, .46 * cos(since * 1.45), motion(u)), o.p.xz);
        // A gleam crosses it now and then.
        float gleam = at.x * .8 + at.y * .6 + 1.3 - 2.6 * fract(since * .36);
        o.c = color * color * 1.25 + color * .18;
        o.light = mix(.40, .92, edge) * (1. + 1.1 * exp(-gleam * gleam / .018) * motion(u));
        o.size = 1.45;
    }
    return o;
}

/// A point `along` (0 to 1) a rounded rectangle, from the top centre round.
static float2 outline(float along, float2 size, float r, thread float2 &normal) {
    float2 q = size - r;
    float across = 2. * q.x, down = 2. * q.y, corner = .5 * M_PI_F * r;
    float d = along * (2. * across + 2. * down + 4. * corner);
    if (d < across * .5) { normal = float2(0, 1); return float2(d, size.y); }
    d -= across * .5;
    if (d < corner) { normal = float2(sin(d / r), cos(d / r)); return q + r * normal; }
    d -= corner;
    if (d < down) { normal = float2(1, 0); return float2(size.x, q.y - d); }
    d -= down;
    if (d < corner) { normal = float2(cos(d / r), -sin(d / r)); return float2(q.x, -q.y) + r * normal; }
    d -= corner;
    if (d < across) { normal = float2(0, -1); return float2(q.x - d, -size.y); }
    d -= across;
    if (d < corner) { normal = float2(-sin(d / r), -cos(d / r)); return -q + r * normal; }
    d -= corner;
    if (d < down) { normal = float2(-1, 0); return float2(-size.x, -q.y + d); }
    d -= down;
    if (d < corner) { normal = float2(-cos(d / r), sin(d / r)); return float2(-q.x, q.y) + r * normal; }
    d -= corner;
    normal = float2(0, 1);
    return float2(-q.x + d, size.y);
}

/// How strongly the last pulse is passing a place. With Reduce Motion it doesn't
/// set out, but lights up what is round it.
static float crossing(float2 at, constant Uniforms &u) {
    float since = u.pulse.z;
    if (since < 0.) return 0.;
    if (motion(u) == 0.) return ramp(0., .12, since) * exp(-since * 2.2) * exp(-length(at - u.pulse.xy) / .09);
    float d = (length(at - u.pulse.xy) - since * .75) / .09;
    return exp(-since * 2.2) * exp(-d * d);
}

/// A phone turned until its left side faces us, as Settings shows the Action
/// button: `turn` goes from 0, flat, to 1. It turns about that button, which
/// ends at a depth of 0, so a label laid over it needs no perspective.
struct Side {
    float turn, zoom, c, s;
    float half_;      // half as deep as the phone
    float3 pivot, place;
};

constant float sideAngle = 1.05;

static Side side(float slide, float turn, float sway) {
    float angle = turn * (sideAngle + sway);
    return { turn, mix(1., 1.7, turn), cos(angle), sin(angle), .052 * turn,
             float3(-.300, .140 + .45 * slide, 0.), float3(-.17, .0, 0.) };
}

static float3 turned(float3 v, Side a) {
    return float3(v.x * a.c + v.z * a.s, v.y, v.z * a.c - v.x * a.s);
}

static float3 placed(float3 p, Side a) {
    return mix(a.pivot, a.place, a.turn) + a.zoom * turned(p - a.pivot, a);
}

/// Light that runs round the edge of a phone, and jumps where a pulse crosses
/// it. The phone is taller than the stage: `slide` moves it from its head (0) to
/// its foot (1), and the other end fades out.
static Mote phone(Seed m, constant Uniforms &u, float slide, float turn, bool isGreen) {
    float t = u.view.z;
    Side a = side(slide, turn, u.phone.w);
    float2 normal;
    float3 q = float3(outline(m.a, float2(.300, .60), .095, normal), 0.);
    q.y += mix(-.215, .235, slide);
    // Turned, half of the strands go to the edge at the back, and the haze lies
    // on the metal between the two.
    bool isFront = false;
    float run = exp(-fract(m.a - t * .11) * 6.) + exp(-fract(m.a - t * .11 + .5) * 6.);
    if (motion(u) == 0.) run = glimmer(q.xy, t);
    float hot;
    Mote o;
    if (m.d < .66) {
        float strand = floor(m.b * 4.);
        float twist = strand * TAU / 4. + m.a * TAU * 13. + t * .9 * motion(u);
        float n = noise(float3(q.xy * 4., t * .25 + strand * 2.));
        float rho = (.004 + .013 * n) * mix(1., .10, turn);
        isFront = strand < 2.;
        o.p = q + float3(normal * (rho * cos(twist) + (m.c - .5) * .002), rho * sin(twist) * 1.8);
        o.p.z += isFront ? a.half_ : -a.half_;
        hot = .34 + .25 * n + .42 * run;
        o.size = 1.3;
        o.light = .55 + .7 * run;
    } else if (m.d < .92) {
        float e = pow(m.c, 2.8), n = noise(float3(q.xy * 5., t * .3));
        o.p = q + float3(normal * (.006 + .10 * e * (.3 + n)) * (1. - turn), (m.b - .5) * mix(.06, 2. * a.half_, turn));
        hot = .35 * (1. - e) + .2 * run;
        o.size = 1.2;
        o.light = .42 * (1. - e) * (.6 + run);
    } else {
        float life = fract(t / (2.4 + 2. * m.b) + m.c);
        float way = flown(life, m, u);
        o.p = q + float3(normal * (.02 + .17 * way), (m.b - .5) * .3 * way);
        hot = .8;
        o.size = 1.7;
        o.light = .8 * (1. - life) * ramp(0., .1, life);
    }
    o.p = placed(o.p, a);
    float3 out = turned(float3(normal, 0.), a);
    float ripple = crossing(placed(q, a).xy, u);
    hot = clamp(hot + .7 * ripple, 0., 1.);
    float y = o.p.y / (1. - .9 * o.p.z);
    o.light *= (1. + 2. * ripple) * mix(ramp(-.44, -.10, y), ramp(.44, .10, y), slide);
    if (turn > 0.) {
        // The glass is in front of what faces away, and the far edge is dimmer.
        float seen = isFront ? 1. : ramp(0., .08, dot(out, normalize(float3(0., 0., 1.11) - o.p)));
        o.light *= mix(1., seen, ramp(0., .35, turn)) * mix(1., .35, turn * ramp(0., -.9, o.p.z));
    }
    o.p += out * .022 * ripple * motion(u);
    o.c = isGreen ? leaf(hot) : ice(hot);
    return o;
}

/// The three controls on a phone: a woven rim each, with light adrift inside it.
static Mote controls(Seed m, constant Uniforms &u) {
    if (m.d < .55) {
        m.d /= .55;
        return phone(m, u, u.phone.x, u.phone.y, true);
    }
    m.d = (m.d - .55) / .45;
    float t = u.view.z, which = float(m.id % 3u);
    float4 rim = u.controls[m.id % 3u];
    float r = min(rim.z, rim.w), hot;
    float2 normal, size = max(rim.zw, .001);
    float3 q;
    Mote o;
    if (m.d < .60) {
        q = float3(outline(m.a, size, max(r, .001), normal), 0.);
        float strand = floor(m.b * 4.);
        float twist = strand * TAU / 4. + m.a * TAU * 8. + t * .9 * motion(u);
        float n = noise(float3(q.xy * 20. + which * 5., t * .3 + strand * 2.));
        float rho = (.0015 + .006 * n) * min(r / .05, 1.) * mix(1., .4, u.phone.y);
        float run = exp(-fract(m.a - t * .16 + which * .33) * 5.);
        if (motion(u) == 0.) run = glimmer(rim.xy + q.xy, t);
        q += float3(normal * (rho * cos(twist) + (m.c - .5) * .0015), rho * sin(twist) * 1.8);
        hot = .40 + .25 * n + .42 * run;
        o.size = 1.3;
        o.light = .65 + .8 * run;
    } else if (m.d < .90) {
        float in = sqrt(m.c);
        q = float3(outline(fract(m.a + t * (.055 - .04 * m.c) * motion(u)), size, max(r, .001), normal) * .93 * in, (m.b - .5) * .03);
        float n = noise(float3(q.xy * 34. + which * 4., t * .4));
        hot = .08 + .34 * n;
        o.size = 1.25;
        o.light = .08 + .30 * n * n;
    } else {
        float life = fract(t / (2.2 + 2. * m.b) + m.c);
        float way = flown(life, m, u);
        q = float3(outline(m.a, size, max(r, .001), normal), (m.b - .5) * .2 * way);
        q.xy += normal * (.008 + .09 * way * (.4 + m.b));
        hot = .8;
        o.size = 1.6;
        o.light = .7 * (1. - life) * ramp(0., .1, life);
    }
    // On the Action button all three lie on the phone's side, a little proud of
    // it until it is pressed.
    float turn = u.phone.y;
    q.z += turn * (.016 - .024 * u.phone.z * motion(u));
    q.xz = rotate(turn * (M_PI_F / 2. - sideAngle - u.phone.w), q.xz);
    o.p = float3(rim.xy, 0.) + q;
    o.light *= mix(1., (m.d < .60 ? .45 : .12) + .25 * u.phone.z, turn);
    float ripple = crossing(o.p.xy, u);
    o.p.xy += normal * .020 * ripple * motion(u);
    // One with no size isn't there, and it goes before it is a bright dot.
    o.light *= (1. + 2.2 * ripple) * ramp(.012, .038, max(rim.z, rim.w));
    o.c = leaf(clamp(hot + .6 * ripple, 0., 1.));
    return o;
}

/// A voice: ribbons that swell as it speaks, cool while it asks and violet
/// while it answers.
static Mote voice(Seed m, constant Uniforms &u) {
    float t = u.view.z, loud = u.voice.x, answer = u.voice.y;
    float x = (m.a - .5) * .94;
    float edge = cos(x / .94 * M_PI_F), reach = edge * sqrt(edge);
    float strand = floor(m.b * 8.);
    // Louder and softer by the syllable, and each ribbon on its own.
    float syllable = mix(.55, 1.35, noise(float2(t * 4.6, strand * .37)));
    // With Reduce Motion the ribbons hold their shape, and only shine as it speaks.
    bool isStill = motion(u) == 0.;
    float swell = isStill ? .4 : loud, flow = t * motion(u);
    float height = reach * (.010 + .165 * swell * (isStill ? 1. : syllable)) * (1. - .085 * strand);
    float wave = sin(x * (9. + 1.5 * strand) + flow * (2.4 + .45 * strand) + strand * 1.9) * .72
               + sin(x * (21. - strand) - flow * (3.6 + .3 * strand) + strand) * .28;
    float hot;
    Mote o;
    if (m.d < .80) {
        o.p = float3(x, height * wave + (m.c - .5) * .0035,
                     .10 * reach * cos(x * 7. + flow * 1.3 + strand));
        hot = .30 + .34 * abs(wave) * loud + .24 * reach;
        o.size = 1.3;
        o.light = (.22 + .62 * reach) * (.7 + .5 * loud);
    } else if (m.d < .94) {
        // The mist the ribbons move through.
        float e = pow(m.c, 1.8);
        o.p = float3(x, height * wave * (1. - e) + (step(.5, fract(m.b * 8.)) * 2. - 1.) * e * (.03 + .16 * swell) * reach, 0.);
        hot = .30 * (1. - e);
        o.size = 1.25;
        o.light = .34 * (1. - e) * reach;
    } else {
        float life = fract(t / (1.8 + 2. * m.b) + m.c), way = flown(life, m, u);
        o.p = float3(x, height * wave + (m.c > .5 ? 1. : -1.) * way * (.05 + .20 * swell), (m.b - .5) * .3 * way);
        hot = .8;
        o.size = 1.7;
        o.light = .85 * (1. - life) * ramp(0., .1, life) * reach;
    }
    float ripple = crossing(o.p.xy, u);
    o.light *= 1. + 1.5 * ripple;
    hot = clamp(hot + .4 * ripple, 0., 1.);
    o.c = mix(ice(hot), mix(violet(hot), ice(hot), strand / 14.), answer);
    return o;
}

/// How far the bell has swung. It hangs from its top and slowly comes to rest.
static float swing(float since) {
    return since < 0. ? 0. : .42 * exp(-since * .62) * sin(since * TAU / 1.25);
}

/// The bell, with its clapper a beat behind it.
static Mote bell(Seed m, constant Uniforms &u, const device GlyphPoint *points) {
    Mote o = glyph(m, u, points, true);
    float since = u.voice.z;
    bool isClapper = points[m.id].position[1] < -.315;
    float angle = isClapper ? 1.5 * swing(max(since - .11, -1.)) : swing(since);
    angle = (angle + .03 * sin(u.view.z * 1.3)) * motion(u);
    float2 pivot = float2(0., .25);
    o.p.xy = pivot + rotate(angle, o.p.xy - pivot);
    o.p.xy = o.p.xy * .76 + float2(0., .155);
    o.light *= 1. + .8 * exp(-max(since, 0.) * 1.4) * step(0., since);
    return o;
}

/// Everything at once: four tiles, each edged in the colour of its own scene.
static Mote tiles(Seed m, constant Uniforms &u) {
    float t = u.view.z;
    uint which = m.id % 4u;
    float2 centre = float2(which % 2u == 0u ? -.222 : .222, which < 2u ? .197 : -.197), normal;
    float3 q = float3(centre + outline(m.a, float2(.207, .181), .052, normal), 0.);
    float run = exp(-fract(m.a - t * .13 + float(which) * .25) * 5.);
    if (motion(u) == 0.) run = glimmer(q.xy, t);
    float hot;
    Mote o;
    if (m.d < .70) {
        float strand = floor(m.b * 3.);
        float twist = strand * TAU / 3. + m.a * TAU * 11. + t * .9 * motion(u);
        float n = noise(float3(q.xy * 5., t * .25 + strand * 2.));
        float rho = .0015 + .0065 * n;
        o.p = q + float3(normal * (rho * cos(twist) + (m.c - .5) * .002), rho * sin(twist) * 1.8);
        hot = .32 + .25 * n + .45 * run;
        o.size = 1.3;
        o.light = .50 + .9 * run;
    } else if (m.d < .92) {
        float e = pow(m.c, 2.2);
        o.p = q - float3(normal * .075 * e, 0.);
        hot = .28 * (1. - e) + .2 * run;
        o.size = 1.2;
        o.light = .34 * (1. - e) * (.6 + run);
    } else {
        float life = fract(t / (2.4 + 2. * m.b) + m.c);
        float way = flown(life, m, u);
        o.p = q + float3(normal * (.01 + .09 * way), (m.b - .5) * .25 * way);
        hot = .8;
        o.size = 1.7;
        o.light = .8 * (1. - life) * ramp(0., .1, life);
    }
    float ripple = crossing(q.xy, u);
    o.p.xy += normal * .012 * ripple * motion(u);
    o.light *= 1. + 2. * ripple;
    hot = clamp(hot + .6 * ripple, 0., 1.);
    o.c = which == 0u ? ice(hot) : which == 1u ? leaf(hot) : which == 2u ? violet(hot) : gold(hot);
    return o;
}

/// Light scattered through the room, on its way in or out.
static Mote dust(Seed m, constant Uniforms &u) {
    float t = u.view.z;
    float3 p = float3((m.a - .5) * 1.9, (m.c - .5) * 2.4, -.5 + m.b);
    p.xy += .03 * float2(sin(t * .4 + m.d * 40.), cos(t * .33 + m.a * 40.));
    return { p, gold(.3 + .4 * m.d), 1.3, .05 };
}

/// Everything gathered to one bright grain, the moment before a strike.
static Mote grain(Seed m) {
    float y = 1. - 2. * m.b, r = sqrt(max(1. - y * y, 0.));
    float3 n = float3(r * cos(m.a * TAU), y, r * sin(m.a * TAU));
    return { n * .012 * m.c, gold(.45 + .35 * m.b), 1.35, .12 };
}

static Mote formation(int form, Seed m, constant Uniforms &u, constant float4 *segments,
                      const device GlyphPoint *points) {
    switch (form) {
        case formPoint: return grain(m);
        case formDigit: return glyph(m, u, points, true);
        case formRing: return ring(m, u);
        case formDay: return day(m, u, segments);
        case formCode: return barcode(m, u);
        case formLunch: return worlds(m, u);
        case formWorld: return world(m, u);
        case formEmoji: return glyph(m, u, points, false);
        case formPhone: return phone(m, u, 0., 0., false);
        case formControls: return controls(m, u);
        case formVoice: return voice(m, u);
        case formBell: return bell(m, u, points);
        case formTiles: return tiles(m, u);
        default: return dust(m, u);
    }
}

// MARK: - Motes

struct MoteOut {
    float4 position [[position]];
    float size [[point_size]];
    float3 color;
};

vertex MoteOut moteVertex(uint vid [[vertex_id]],
                          constant Uniforms &u [[buffer(0)]],
                          constant float4 *segments [[buffer(1)]],
                          const device GlyphPoint *fromGlyph [[buffer(2)]],
                          const device GlyphPoint *toGlyph [[buffer(3)]],
                          constant Uniforms &leaving [[buffer(4)]],
                          constant float4 *leavingSegments [[buffer(5)]]) {
    Seed m = { vid, random(vid, 1u), random(vid, 2u), random(vid, 3u), random(vid, 4u) };
    float k = u.morph.z;
    // Motes leave and arrive a little apart. Symmetric, so a morph can
    // go back the way it came.
    float eased = easeInOut(0., 1., clamp(k * 1.55 - m.b * .55, 0., 1.));
    // Reduce Motion: a mote goes out where it was, then comes on where it will be,
    // in no order that would look like a sweep.
    float turn = clamp(k * 2. - fract(m.a * 91.7 + m.b * 57.3 + m.c * 33.1), 0., 1.);
    bool isLeaving = motion(u) == 0. && turn < .5;
    constant Uniforms &its = isLeaving ? leaving : u;
    Mote o;
    if (motion(u) == 0.) {
        o = isLeaving ? formation(int(u.morph.x), m, leaving, leavingSegments, fromGlyph)
                      : formation(int(u.morph.y), m, u, segments, toGlyph);
        o.light *= ramp(0., 1., abs(turn * 2. - 1.));
    } else if (eased <= 0.) {
        o = formation(int(u.morph.x), m, u, segments, fromGlyph);
    } else {
        o = formation(int(u.morph.y), m, u, segments, toGlyph);
        if (eased < 1.) {
            Mote from = formation(int(u.morph.x), m, u, segments, fromGlyph);
            float swirl = eased * (1. - eased) * 4.;
            o.p = mix(from.p, o.p, eased);
            o.p.xz = rotate(swirl * 2.2 * (m.c - .3), o.p.xz);
            o.p.xy = rotate(swirl * .5 * (m.d - .3), o.p.xy);
            o.p *= 1. + .60 * swirl * (m.d - .35);
            o.c = mix(from.c, o.c, eased);
            o.light = mix(from.light, o.light, eased) * (1. - .25 * swirl);
            o.size = mix(from.size, o.size, eased);
        }
    }

    float3 p = o.p;
    p.xz = rotate(-its.camera.x, p.xz);
    p.yz = rotate(-its.camera.y, p.yz);
    float near = 1. / max(1. - p.z * .9, .12);
    float2 at = its.stage.xy + float2(p.x, -p.y) * near * its.stage.z;

    // A finger parts the light, and warms what it moves.
    float2 away = at - u.touch.xy;
    float distance = max(length(away), .001);
    float push = u.touch.z * exp(-distance * distance / (u.touch.w * u.touch.w));
    at += away / distance * push * u.touch.w * (.45 + .35 * m.c) * motion(u);

    float size = o.size * near * its.view.w * (1. + .5 * push);
    MoteOut out;
    out.position = float4(at.x / u.view.x * 2. - 1., 1. - at.y / u.view.y * 2., 0., 1.);
    out.size = max(size, 1.) * 1.6;
    out.color = o.c * o.light * (.40 + .5 * push) * min(1., size * size / 1.8) * its.stage.w * its.ring.w;
    return out;
}

vertex MoteOut starVertex(uint vid [[vertex_id]], constant Uniforms &u [[buffer(0)]]) {
    float a = random(vid, 11u), b = random(vid, 12u), c = random(vid, 13u), d = random(vid, 14u);
    float t = u.view.z, depth = .6 + .4 * d;
    float2 at = float2(a, b) * u.view.xy + float2(u.camera.x, u.camera.y) * motion(u) * depth * u.view.x * .10;
    MoteOut out;
    out.position = float4(at.x / u.view.x * 2. - 1., 1. - at.y / u.view.y * 2., 0., 1.);
    out.size = max((1. + 1.4 * pow(d, 10.)) * u.view.w, 1.) * 1.6;
    float twinkle = .6 + .4 * sin(t * (1. + 2. * c) + a * 40.);
    out.color = mix(float3(.6, .72, 1.), float3(1., .86, .66), c)
              * (.09 + .5 * pow(d, 8.)) * twinkle * u.morph.w;
    return out;
}

fragment float4 moteFragment(MoteOut in [[stage_in]], float2 at [[point_coord]]) {
    float2 q = at * 2. - 1.;
    return float4(in.color * exp(-dot(q, q) * 2.6), 0.);
}

// MARK: - Light that isn't made of motes

struct ScreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex ScreenOut screenVertex(uint vid [[vertex_id]]) {
    float2 corner = float2((vid << 1) & 2, vid & 2);
    return { float4(corner.x * 2. - 1., 1. - corner.y * 2., 0., 1.), corner };
}

static float gauss(float x, float width) { return exp(-(x / width) * (x / width)); }

/// The colour of a pulse going out through a formation.
static float3 pulseColor(int form, constant Uniforms &u) {
    switch (form) {
        case formControls: return float3(.35, 1., .62);
        case formVoice: return mix(float3(.25, .60, 1.), float3(.62, .42, 1.), u.voice.y);
        case formTiles: return float3(.75, .80, 1.);
        default: return float3(.25, .60, 1.);
    }
}

/// How far a place is outside a box with round corners.
static float beyond(float2 at, float2 size, float r) {
    float2 b = abs(at) - size + r;
    return length(max(b, 0.)) + min(max(b.x, b.y), 0.) - r;
}

/// The place on a turned phone's glass that shows at `q`.
static float2 onGlass(float2 q, Side a) {
    float2 at = mix(a.pivot, a.place, a.turn).xy;
    float x = (at.x + a.zoom * a.half_ * a.s - q.x * (1. - .9 * a.zoom * a.half_ * a.c))
            / min(a.zoom * (.9 * q.x * a.s - a.c), -.05);
    float z = a.zoom * (a.half_ * a.c - x * a.s);
    return a.pivot.xy + float2(x, (q.y * (1. - .9 * z) - at.y) / a.zoom);
}

/// The metal of a turned phone's side: bright where it curves away, dark in
/// between, with the volume buttons under the Action button.
static float3 flank(float2 q, Side a, constant Uniforms &u) {
    float shown = ramp(.15, .8, a.turn);
    if (shown == 0.) return 0.;
    float2 at = mix(a.pivot, a.place, a.turn).xy;
    // Where the side starts to curve into the top, above the button.
    const float r = .095, straight = .505 - .215 - .140;
    float x = 0., y = 0., z = 0.;
    for (int i = 0; i < 3; i++) {
        z = (q.x * (1. + .9 * a.zoom * x * a.s) - at.x - a.zoom * x * a.c)
          / max(a.zoom * (a.s + .9 * q.x * a.c), .05);
        y = (q.y * (1. - .9 * a.zoom * (z * a.c - x * a.s)) - at.y) / a.zoom;
        float over = clamp(y - straight, 0., r * .98);
        x = r - sqrt(r * r - over * over);
    }
    float across = z / max(a.half_, .001);
    float inside = ramp(1., .94, abs(across)) * ramp(straight + r * .98, straight + r * .6, y);
    float glint = .66 + u.phone.w * 1.6;
    float light = .07 + .10 * ramp(-1., .4, across) + .55 * gauss(across - glint, .17) + .30 * gauss(across + .88, .07);
    light *= .75 + .5 * noise(float2(y * 5., u.view.z * .25));
    float2 on = float2(z, y) * a.zoom;
    // Each button sits in a dark groove.
    float button = beyond(on, u.controls[0].zw, min(u.controls[0].z, u.controls[0].w));
    float volume = min(beyond(on + float2(0., .207), float2(.034, .076), .034),
                       beyond(on + float2(0., .384), float2(.034, .076), .034));
    float groove = min(button, volume);
    light *= mix(.2, 1., ramp(0., .012, abs(groove + .002)));
    light += .75 * gauss(volume + .005, .003) + .14 * ramp(0., -.02, volume);
    float3 hue = mix(float3(.50, .66, .60), float3(.10, .95, .46), .85 * exp(-max(button, 0.) / .07));
    light += .30 * exp(-max(button, 0.) / .05) * (.6 + u.phone.z);
    return hue * light * .68 * inside * shown * ramp(-.46, -.18, q.y);
}

/// Slow curtains of light behind a phone's glass. `at` is the place on the glass
/// that shows at `q`.
static float3 wallpaper(float2 at, float2 q, float slide, float3 one, float3 other, float t) {
    float inside = ramp(.0, -.05, beyond(at - float2(0., mix(-.215, .235, slide)), float2(.300, .60), .095));
    if (inside <= 0.) return 0.;
    float folds = clouds(float2(at.x * 3.4 + .5 * sin(at.y * 4. + t * .16), at.y * .9 - t * .05));
    float3 hue = mix(one, other, clouds(at * 2.1 + float2(t * .05, 4.)));
    return hue * inside * pow(folds, 2.4) * 1.05 * mix(ramp(-.40, .10, q.y), ramp(.40, -.10, q.y), slide);
}

/// The Dynamic Island on a turned phone: how far a place on the glass is outside it.
static float island(float2 at) {
    return beyond(at - float2(0., .315), float2(.094, .024), .024);
}

/// Thin cores, shockwaves, beams and haze for one formation.
static float3 glow(int form, float2 q, constant Uniforms &u) {
    float t = u.view.z, r = length(q);
    // The forms before the code, up to the day, have none.
    float haze = form >= formCode ? .4 + 1.2 * clouds(q * 3. + t * .06) : 0.;
    switch (form) {
        case formRing: {
            float since = u.ring.y, progress = u.ring.x;
            float2 e = float2(q.x / max(cos(u.camera.x), .2), q.y / cos(u.camera.y));
            float rr = length(e), angle = atan2(e.x, e.y), turn = fract(angle / TAU);
            float open = easeOut(0., .8, since), R = .285 * open;
            float3 core = mix(float3(1., .62, .20), u.ringTint.rgb, u.ring.z);
            float3 deep = mix(float3(1., .40, .09), u.ringTint.rgb * u.ringTint.rgb, u.ring.z);
            float lit = ramp(-.003, .003, progress - turn), d = abs(rr - R);
            float3 c = core * (1.1 * gauss(d, .0016) + .10 * exp(-d / .012)) * mix(.07, 1., lit);
            float h = abs(progress - turn) * TAU * R;
            c += (core * .5 + .5) * ramp(.2, .6, since)
               * (1.6 * exp(-(h * h + d * d) / .00006) + .16 * exp(-sqrt(h * h + d * d) / .022));
            if (rr >= R) {
                float corona = clouds(float2(cos(angle), sin(angle)) * 3.1 + float2(t * .07, -t * .05) + rr * 1.2);
                float rays = pow(clouds(float2(angle * 6., rr * 1.3 - t * .12)), 2.2);
                c += deep * exp(-(rr - R) / .075) * (.26 * corona + .55 * rays)
                   * mix(.20, 1., ramp(-.05, .03, progress - turn) * ramp(0., .07, turn)) * open;
            }
            // The bell's wave going out, and the light it was struck with.
            c += (core * .7 + .3) * (.55 * gauss(r - since * .95, .008 + since * .035) * exp(-since * 2.4)
               + .26 * exp(-since * 5.) * exp(-r * 5.5));
            return c;
        }
        case formDay: {
            float3 color = mix(u.dayFrom.rgb, u.dayTo.rgb, ramp(0., 1., u.day.z));
            float y = q.y + .20;
            return color * (.05 * exp(-abs(y) / .030) * ramp(.50, .36, abs(q.x))
                 + .06 * exp(-max(y, 0.) / .20) * step(0., y) * ramp(.52, .1, abs(q.x))
                   * (.4 + 1.1 * clouds(float2(q.x * 5., t * .2))));
        }
        case formCode: {
            float y = q.y - u.code.x, reach = ramp(.43, .24, abs(q.x));
            float3 c = float3(.75, 1., .86) * reach
                     * (gauss(y, .0015) + .16 * exp(-abs(y) / .012) + .035 * exp(-abs(y) / .05));
            c += float3(.6, 1., .8) * .45 * gauss(y, .004) * exp(-abs(abs(q.x) - .40) / .02);
            c += float3(.05, .55, .28) * .07 * exp(-pow(abs(q.y) / .24, 4.)) * exp(-pow(abs(q.x) / .46, 6.)) * haze;
            return c;
        }
        case formLunch: {
            float any = min(u.lunch.x + u.lunch.y + u.lunch.z, 1.);
            float3 c = mix(float3(.03, .42, .20), float3(.85, .42, .08), any)
                     * .10 * exp(-r * mix(4.2, 5.2, any)) * haze;
            float x = q.x - (u.lunch.z - u.lunch.x) * .186;
            float seam = ramp(.24, .05, abs(q.y - .02));
            return c + float3(1., .78, .42) * u.lunch.w * seam * (.9 * gauss(x, .0016) + .13 * exp(-abs(x) / .014));
        }
        case formWorld:
            return float3(.05, .16, .50) * .11 * exp(-r * 4.4) * haze;
        case formEmoji:
            return float3(.10, .42, .40) * .11 * exp(-r * 4.4) * haze;
        case formPhone: {
            float3 c = float3(.05, .16, .55) * .12 * exp(-length(q * float2(1.4, 1.)) * 3.6) * haze;
            return c + wallpaper(q, q, 0., float3(.06, .22, .85), float3(.42, .14, .80), t);
        }
        case formControls: {
            float3 c = float3(.03, .34, .17) * .12 * exp(-length(q * float2(1.4, 1.)) * 3.6) * haze;
            // The motes turn with the camera as well, which shows at the far edge.
            Side a = side(u.phone.x, u.phone.y, u.phone.w + u.camera.x);
            float2 at = onGlass(q, a);
            float cutout = island(at - float2(0., .45 * u.phone.x)), shown = ramp(.4, 1., a.turn);
            c += mix(1., 1.6, a.turn) * wallpaper(at, q, u.phone.x, float3(.02, .34, .20), float3(.03, .22, .36), t)
               * mix(1., ramp(-.003, .003, cutout), shown);
            // The glass round it is always lit, or it would be lost where the curtains are dark.
            float glass = ramp(0., -.05, beyond(at - float2(0., mix(-.215, .235, u.phone.x)), float2(.300, .60), .095));
            c += (float3(.05, .30, .27) * ramp(-.003, .003, cutout) * exp(-max(cutout, 0.) / .07)
               + float3(.35, .80, .68) * .30 * gauss(cutout, .0028)) * glass * shown;
            c += flank(q, a, u);
            float narrow = cos(a.turn * (M_PI_F / 2. - sideAngle - u.phone.w));
            float fill = mix(.30, .22 + .28 * u.phone.z, a.turn);
            for (int i = 0; i < 3; i++) {
                float4 rim = u.controls[i];
                float d = beyond((q - rim.xy) / float2(narrow, 1.), rim.zw, min(rim.z, rim.w));
                c += (float3(.45, 1., .68) * .45 * gauss(d, .0015) + float3(.04, .40, .20) * fill * ramp(0., -.04, d))
                   * ramp(.012, .038, max(rim.z, rim.w));
            }
            return c;
        }
        case formVoice: {
            float3 hue = mix(float3(.06, .24, .75), float3(.34, .14, .80), u.voice.y);
            float reach = ramp(.50, .10, abs(q.x));
            return hue * reach * (.10 + .34 * u.voice.x) * exp(-abs(q.y) / (.035 + .11 * mix(.4, u.voice.x, motion(u)))) * haze;
        }
        case formBell: {
            float2 from = q - float2(0., .14);
            float3 c = float3(.62, .32, .06) * .13 * exp(-length(from) * 4.) * haze;
            // A ring of sound for every time the clapper meets the bell.
            for (int i = 0; i < 5; i++) {
                float since = u.voice.z - .31 - .625 * float(i);
                if (u.voice.z < 0. || since < 0.) break;
                c += float3(1., .74, .34) * .60 * exp(-.42 * float(i) - since * 2.3)
                   * mix(ramp(0., .1, since) * .5 * exp(-length(from) / .12),
                         gauss(length(from) - .10 - since * .85, .007 + .030 * since), motion(u));
            }
            return c;
        }
        case formTiles:
            return float3(.10, .12, .24) * .10 * exp(-r * 2.6) * haze;
        default:
            return float3(0.);
    }
}

static float2 onStage(float2 at, constant Uniforms &u) {
    return float2(at.x - u.stage.x, u.stage.y - at.y) / u.stage.z;
}

fragment float4 glowFragment(ScreenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                             constant Uniforms &leaving [[buffer(1)]]) {
    float2 q = onStage(in.position.xy, u);
    float k = easeInOut(.1, .9, u.morph.z);
    float3 c = float3(0.);
    if (k < 1.) c += glow(int(u.morph.x), onStage(in.position.xy, leaving), leaving) * (1. - k) * leaving.ring.w;
    if (k > 0.) c += glow(int(u.morph.y), q, u) * k * u.ring.w;
    // A class lighting up sends out a wave of its own.
    float since = u.lunchHalf.y;
    if (since >= 0. && since < 3.) {
        c += float3(.5, .9, 1.) * exp(-since * 2.6) * .30 * u.ring.w
           * mix(ramp(0., .15, since) * exp(-length(q) / .14), gauss(length(q) - since * .8, .006 + .018 * since), motion(u))
           * (.35 + 1.3 * clouds(float2(atan2(q.x, q.y) * 4., u.view.z * 2.)));
    }
    float pulse = u.pulse.z;
    if (pulse >= 0. && pulse < 3.) {
        float from = length(q - u.pulse.xy);
        c += pulseColor(int(u.pulse.w), u) * .42 * exp(-pulse * 2.) * u.ring.w
           * mix(ramp(0., .12, pulse) * .7 * exp(-from / .08), gauss(from - pulse * .75, .012 + .03 * pulse), motion(u));
    }
    return float4(max(c, 0.) * u.stage.w, 0.);
}

// MARK: - Bloom and the final picture

constexpr sampler smooth(filter::linear, address::clamp_to_edge);

fragment float4 blurFragment(ScreenOut in [[stage_in]], texture2d<float> source [[texture(0)]],
                             constant float2 &step_ [[buffer(0)]]) {
    float3 c = float3(0.);
    float total = 0.;
    for (int i = -6; i <= 6; i++) {
        float w = exp(-float(i * i) / 14.);
        c += source.sample(smooth, in.uv + step_ * float(i)).rgb * w;
        total += w;
    }
    return float4(c / total, 1.);
}

fragment float4 compositeFragment(ScreenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                  texture2d<float> scene [[texture(0)]],
                                  texture2d<float> near [[texture(1)]],
                                  texture2d<float> far [[texture(2)]]) {
    float3 c = scene.sample(smooth, in.uv).rgb
             + near.sample(smooth, in.uv).rgb * .55 + far.sample(smooth, in.uv).rgb * .75;
    // Dark under the words.
    c *= mix(1., mix(.04, 1., ramp(u.fade.y, u.fade.x, in.position.y)), u.fade.z);

    // While the light lands on Home, a wave from the bell clears the dark away.
    float cover = 1.;
    if (u.fade.w >= 0.) {
        float r = length(in.position.xy - u.stage.xy), soft = .22 * u.stage.z;
        cover = ramp(u.fade.w - soft, u.fade.w, r);
        c += mix(float3(1., .72, .38), u.ringTint.rgb, u.ring.z)
           * .7 * gauss(r - u.fade.w + soft * .3, soft * .3);
    }

    c = (c * (2.51 * c + .03)) / (c * (2.43 * c + .59) + .14);
    c = clamp(c, 0., 1.);
    // A little noise, or the dark gradients show steps.
    c += (hash(in.position.xy + .37) - .5) / 220. * cover;
    c = max(c, 0.);
    return float4(c, max(cover, max(c.r, max(c.g, c.b))));
}
