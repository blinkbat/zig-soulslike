const art = @import("foeart.zig");
const std = @import("std");
const anim = @import("../core/anim.zig");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const heromod = @import("../play/hero.zig");
const foe = @import("foe.zig");
const behave = @import("behave.zig");
const collision = @import("../core/collision.zig");
const wf = @import("../world/worldfmt.zig");
const sfx = @import("../core/audio.zig");
const propart = @import("../props/propart.zig");

const v3 = mathx.v3;
const rgba = mathx.rgba;
const Builder = gfx.Builder;


pub const BONE = rgba(126, 116, 92, 255);
pub const BONE_DK = rgba(78, 70, 55, 255);
pub const BONE_LT = rgba(154, 144, 120, 255);
const STAIN = rgba(96, 82, 60, 255);
const SOCKET = rgba(12, 10, 9, 255);
const TEETH = rgba(188, 178, 152, 255);
const BOWWOOD = rgba(32, 22, 13, 255);
const BOWWOOD_LT = rgba(48, 35, 21, 255);
const GRIP_WRAP = rgba(50, 38, 27, 255);
const STRINGCOL = rgba(170, 162, 140, 255);
const QUIVER_HIDE = rgba(46, 34, 24, 255);
const QUIVER_LT = rgba(64, 49, 34, 255);
const ARROW_SHAFT = rgba(118, 102, 76, 255);
const ARROW_HEAD = rgba(158, 166, 178, 170);
const ARROW_FLETCH = rgba(176, 166, 140, 150);
const PITCH_SHAFT = rgba(74, 58, 40, 255);
const HEAT_IRON = rgba(44, 40, 48, 255);
const FLETCH_CHAR = rgba(120, 86, 62, 170);

const N = heromod.N;
const ROOT = heromod.ROOT;
const SPINE = heromod.SPINE;
const CHEST = heromod.CHEST;
const NECK = heromod.NECK;
const SKULL = heromod.HEAD;
const HIPL = heromod.HIPL;
const KNEEL = heromod.KNEEL;
const ANKL = heromod.ANKL;
const HIPR = heromod.HIPR;
const KNEER = heromod.KNEER;
const ANKR = heromod.ANKR;
const SHL = heromod.SHL;
const ELL = heromod.ELL;
const WRL = heromod.WRL;
const SHR = heromod.SHR;
const ELR = heromod.ELR;
const WRR = heromod.WRR;
const BOW = heromod.HELD;


const H: f32 = heromod.H;
// From the shared source — `legChain`'s strafe geometry is measured off them, so a local copy that drifted would make this skeleton's planted feet skate.
const SEG_THIGH = heromod.SEG_THIGH;
const SEG_SHANK = heromod.SEG_SHANK;
const SEG_UPARM = heromod.SEG_UPARM;
const SEG_FOREARM = heromod.SEG_FOREARM;

const REST = heromod.restHumanoid(heromod.HIP_HALF, heromod.SHOULDER_HALF, H);

const rx = mathx.rx;
const ry = mathx.ry;
const rz = mathx.rz;
const tr = mathx.tr;
const mul = mathx.mul;
const mul3 = mathx.mul3;
const scaleV = mathx.scaleV;
const scaleM = mathx.scaleM;

const setLocal = heromod.setHumanoid;

const BOW_FY = foe.FIST_YF * H;
const BOW_FZ = foe.FIST_ZF * H;
const TIP_UP = 0.40 * H;
const TIP_DN = 0.37 * H;
const TIP_Z = 0.06 * H;
const FIST_L = v3(0, BOW_FY, BOW_FZ);

pub const BowPose = struct {
    string: [2]rl.Matrix,
    nock: rl.Matrix,
    at: rl.Vector3,
};

pub fn poseBow(bowXf: rl.Matrix, handXf: rl.Matrix, drawAmt: f32) BowPose {
    const tipU = rl.math.vector3Transform(v3(0, BOW_FY + TIP_UP, BOW_FZ + TIP_Z), bowXf);
    const tipD = rl.math.vector3Transform(v3(0, BOW_FY - TIP_DN, BOW_FZ + TIP_Z), bowXf);
    const restLine = mathx.lerpV(tipU, tipD, 0.52);
    const hand = rl.math.vector3Transform(FIST_L, handXf);
    const nock = mathx.lerpV(restLine, hand, drawAmt);
    const grip = rl.math.vector3Transform(v3(0, BOW_FY + 0.01 * H, BOW_FZ), bowXf);
    const dir = mathx.normV(mathx.subV(grip, nock));
    return .{
        .string = .{ stretchZ(tipU, nock), stretchZ(nock, tipD) },
        .nock = mul(orientZ(dir), tr(nock.x, nock.y, nock.z)),
        .at = nock,
    };
}

fn orientZ(dir: rl.Vector3) rl.Matrix {
    const yaw = mathx.degrees(mathx.headingXZ(dir));
    const pitch = mathx.degrees(std.math.asin(mathx.clampF(-dir.y, -1, 1)));
    return mul(rx(pitch), ry(yaw));
}

fn stretchZ(a: rl.Vector3, b: rl.Vector3) rl.Matrix {
    const d = mathx.subV(b, a);
    const len = mathx.maxF(mathx.lenV(d), 1e-4);
    return mul(scaleM(1, 1, len), mul(orientZ(mathx.scaleV(d, 1.0 / len)), tr(a.x, a.y, a.z)));
}

pub const SCALE = (H + 0.305) / H; // 0.305 m = one foot over the hero's stature
const WALK_SPEED = heromod.WALK_SPEED_BANK * 0.95;
pub var AGGRO_R: f32 = 24.0;
const RANGE_MIN = 8.0;
const RANGE_MAX = 20.0;
const TURN_RATE = 6.0;
const BODY_R = 0.34;
const HURT_R = 0.42;
/// WHERE THE HP BAR HANGS, as a fraction of stature. Shared with `warrior.zig` and `necro.zig`.
pub const TOP_F: f32 = 1.15;
pub const LOCK_AT = v3(0, 0.015 * H, 0);

/// Shared with `warrior.zig`: the same skeleton stands on the same feet, and `footMesh` is the one thing these are measured off.
pub const solePatches = [_]heromod.SolePatch{
    .{ .bone = ANKL, .heel = 0.04 * H, .toe = 0.245 * H, .halfW = 0.05 * H, .drop = 0.034 * H },
    .{ .bone = ANKR, .heel = 0.04 * H, .toe = 0.245 * H, .halfW = 0.05 * H, .drop = 0.034 * H },
};

const A_PROT = 4.0; // deg of pelvic TRANSVERSE rotation per stride (the hero walks on 3.5; bare

const DRAW_DUR = 0.85;
const HOLD_DUR = 0.45;
const LOOSE_DUR = 0.14;
const RECOVER_DUR = 0.55;
const RELOAD_CD = 1.1;
const REPOSITION_DUR = 1.6;

const STEP_IN = [_]behave.Step{
    .{ .close = .{ .to = RANGE_MAX - 2.0 } },
};

const STRAFE = [_]behave.Step{
    .{ .strafe = .{ .secs = 0.8 } },
};

const BUTT_R = 1.7;
const BOW_EDGE_R = 0.035;
const BUTT_WIND = 0.36; // over `foe.TELL_MIN`: the stave turns flat and the shoulder cocks before anything lands
const BUTT_STRIKE = 0.14;
const BUTT_CD = 2.6;
const BUTT_STEP = 0.30; // metres he steps into it — a jab off planted feet reads as swatting a fly
/// cos 62 deg: the front the stave answers for. A hero round the back of the shoulder driving it is not in it.
const BUTT_FRONT_DOT = 0.47;
const BUTT_IMPACT_K: f32 = 0.45;
const BUTT_HIT = combat.Hit{ .dmg = 8, .poise = 14, .shove = BUTT_SHOVE };
/// Metres it puts between them, well under the leap's 4.7 — this returns him to a shot. `heroShoved` is an instant `walkStep`, so at 2.2 the magnitude read as a teleport.
pub const BUTT_SHOVE = 0.40;

const BACKSTEP_R = 3.9;
const BACKSTEP_CD = 7.0;
const BACKSTEP_GATHER = 0.13;
const BACKSTEP_FLIGHT = 0.44;
const BACKSTEP_LAND = 0.30;
const BACKSTEP_DIST = 4.7;
const BACKSTEP_RISE = 0.34;

const HP_MAX = 58.0;
const POISE_MAX = 14.0;
const STANCE_MAX = 30.0;
const RESISTS = combat.resists(.{ .fire = -35, .cold = 60, .chaos = 45 });
pub var ARROW_HIT = combat.Hit{ .dmg = 16, .poise = 10 };
pub const DEATH_DUR = 1.15;
pub var SOULS: u32 = 130;
pub const DISS_DUR = 0.9;
pub const BONE_CHIP = rgba(150, 140, 116, 235);
pub const DISSOLVE = foe.Dissolve{ .flake = BONE_CHIP };
pub fn boneChips(k: f32) foe.Spray {
    return .{
        .fanLo = 0.2,          .fanHi = 1.0 * k,
        .upLo = 0.8 * k,       .upHi = 2.8 * k,
        .lifeLo = 0.30 * k,    .lifeHi = 0.56 * k,
        .rLo = 0.020 * k,      .rHi = 0.045 * k,
        .r1 = 0.008,           .col = BONE_CHIP, .grav = 8.0,
        .stretch = 0.030,      .bounce = 0.42,
    };
}
const CHIP_SPRAY = boneChips(1.0);
const CHIP_LIGHT = 10;
const CHIP_HEAVY = 16;
const CHIP_DEATH = 18;
const NPART = 56;
comptime {
    std.debug.assert(NPART >= foe.hitParts(CHIP_HEAVY) + foe.hitParts(CHIP_DEATH) + foe.WOUND_PARTS);
}
const SHOVE_DECAY = 7.0;

const ARROW_SPEED = 15.0;
pub const HERO_CENTER_Y: f32 = 1.0;
const ARROW_HOMING = 0.85;
const ARROW_HOME_FADE = 0.45;
const ARROW_GRAV: f32 = 3.0;
const CLUMP_GRAV: f32 = 9.0;
const VENOM_GRAV: f32 = 11.0;
const BOLT_GRAV: f32 = 0.8;
const WISP_GRAV: f32 = 1.1;
const EMBER_GRAV: f32 = 10.5;
const SAC_GRAV: f32 = 12.0;
const POWDER_GRAV: f32 = 10.0;
const SPARK_GRAV: f32 = 3.0;
const ARROW_LIFE = 3.5;
const ARROW_STICK_FADE = 1.4;

pub fn lingerOf(s: Shot) f32 {
    return switch (s) {
        .arrow, .firearrow => ARROW_STICK_FADE,
        .clump, .crock, .venom, .bolt, .wisp, .emberball, .sac, .spark, .powder, .rock, .acorn, .bomb => 0,
    };
}
pub const ARROW_COVER_MARGIN: f32 = 0.04;
const ARROW_HIT_R = 0.5;
const ARROW_HIT_HALF_H = 0.85;

pub const TRAIL_N = 10;
const TRAIL_LIFE = 0.17;
const TRAIL_W = 0.055;
const TRAIL_COL = rgba(214, 198, 158, 255);
const TRAIL_FIRE = rgba(255, 146, 40, 255);
const TRAIL_SPORE = rgba(255, 108, 152, 255);
const TRAIL_BOLT = rgba(178, 92, 224, 255);
const TRAIL_WISP = rgba(96, 118, 176, 255);
const TRAIL_CROCK = rgba(198, 228, 252, 255);

const TRAIL_SAC = rgba(206, 186, 202, 255);
const TRAIL_POWDER = rgba(186, 208, 96, 255);
const TRAIL_SPARK = rgba(196, 214, 255, 255);

fn trailCol(s: Shot) rl.Color {
    return switch (s) {
        .emberball => TRAIL_SPORE,
        .firearrow, .clump => TRAIL_FIRE,
        .bolt => TRAIL_BOLT,
        .wisp => TRAIL_WISP,
        .crock => TRAIL_CROCK,
        .sac => TRAIL_SAC,
        .spark => TRAIL_SPARK,
        .powder => TRAIL_POWDER,
        .rock => TRAIL_ROCK,
        .acorn => TRAIL_ACORN,
        .bomb => TRAIL_FUSE,
        .arrow, .venom => TRAIL_COL,
    };
}
const TRAIL_ROCK = rgba(150, 132, 96, 255);
/// The FUSE, not the shell: a thrown bomb trails the spark burning down into it.
const TRAIL_FUSE = rgba(255, 196, 96, 255);
const TRAIL_ACORN = rgba(146, 168, 84, 255);

pub const Shot = enum { arrow, clump, venom, firearrow, bolt, wisp, crock, emberball, sac, spark, powder, rock, acorn, bomb };

pub fn dropOf(s: Shot) f32 {
    return switch (s) {
        .arrow, .firearrow => ARROW_GRAV,
        .clump, .crock => CLUMP_GRAV,
        .venom => VENOM_GRAV,
        .sac => SAC_GRAV,
        .spark => SPARK_GRAV,
        .bolt => BOLT_GRAV,
        .wisp => WISP_GRAV,
        .emberball => EMBER_GRAV,
        .powder => POWDER_GRAV,
        .rock => ROCK_GRAV,
        .acorn => ACORN_GRAV,
        .bomb => BOMB_GRAV,
    };
}
const ROCK_GRAV: f32 = 14.0;
const ACORN_GRAV: f32 = 11.0;
/// Heavier than the crock: a bomb is thrown UNDERARM and lands short of where an arrow would.
const BOMB_GRAV: f32 = 15.0;

/// **HOW MUCH OF THE BALLISTIC SOLVE A SHOT ACTUALLY TAKES.** 1.0 is the honest arc that lands on the target;
fn loftOf(s: Shot) f32 {
    return switch (s) {
        .emberball => EMBER_LOFT,
        .arrow, .firearrow, .clump, .crock, .venom, .bolt, .wisp, .sac, .spark, .powder, .rock, .acorn, .bomb => 1.0,
    };
}
pub const EMBER_LOFT: f32 = 0.52;

fn keepY(s: Shot) f32 {
    return if (s == .emberball) EMBER_KEEP_Y else BOUNCE_KEEP_Y;
}
fn keepXZ(s: Shot) f32 {
    return if (s == .emberball) EMBER_KEEP_XZ else BOUNCE_KEEP_XZ;
}
const EMBER_KEEP_Y: f32 = 0.42;
const EMBER_KEEP_XZ: f32 = 0.66;

pub fn bouncesOf(s: Shot) u8 {
    return switch (s) {
        .emberball => EMBER_BOUNCES,
        .arrow, .firearrow, .clump, .crock, .venom, .bolt, .wisp, .sac, .spark, .powder, .rock, .acorn, .bomb => 0,
    };
}
const EMBER_BOUNCES: u8 = 3;
const BOUNCE_KEEP_Y: f32 = 0.56;
const BOUNCE_KEEP_XZ: f32 = 0.86;
const BOUNCE_MIN_UP: f32 = 1.0;
const EMBER_MIN_UP: f32 = 0.45;
fn minUp(s: Shot) f32 {
    return if (s == .emberball) EMBER_MIN_UP else BOUNCE_MIN_UP;
}

/// HOW LONG EACH THING STAYS UP. The fireball's is its own: at `EMBER_GRAV` and three bounces its whole journey is most of four seconds, and on the shared 3.5 it winked out mid-arc.
fn lifeOf(s: Shot) f32 {
    return switch (s) {
        .emberball => EMBER_LIFE,
        .arrow, .firearrow, .clump, .crock, .venom, .bolt, .wisp, .sac, .spark, .powder, .rock, .acorn, .bomb => ARROW_LIFE,
    };
}
const EMBER_LIFE: f32 = 6.0;
pub const EMBER_LIFE_S: f32 = EMBER_LIFE;

pub const Arrow = struct {
    target: foe.ShotTarget = .hero,
    lostTarget: bool = false,
    pos: rl.Vector3 = mathx.zero3,
    vel: rl.Vector3 = mathx.zero3,
    live: bool = false,
    stuck: bool = false,
    age: f32 = 0,
    hit: bool = false,
        /// A one-frame edge like `hit`; `game.zig` turns it into a thud and a puff. The thrower is long out of the conversation, so the flag rides the shot.
    bounced: bool = false,
    bounces: u8 = 0,
    struck: ?collision.Surface = null,
    shot: Shot = .arrow,
    blow: combat.Hit = .{},
    trail: [TRAIL_N]rl.Vector3 = [_]rl.Vector3{mathx.zero3} ** TRAIL_N,
    trailAge: [TRAIL_N]f32 = [_]f32{mathx.LONG_AGO} ** TRAIL_N,
    trailHead: usize = 0,
};

pub fn drawArrowTrails(arrows: []const Arrow) void {
    for (arrows) |*a| drawArrowTrail(a);
}

fn drawArrowTrail(a: *const Arrow) void {
    if (!a.live) return;
    const col = trailCol(a.shot);
    var i: usize = 0;
    while (i + 1 < TRAIL_N) : (i += 1) {
        const ia = (a.trailHead + TRAIL_N - i) % TRAIL_N;
        const ib = (a.trailHead + TRAIL_N - i - 1) % TRAIL_N;
        const g0 = a.trailAge[ia];
        const g1 = a.trailAge[ib];
        if (g0 >= TRAIL_LIFE or g1 >= TRAIL_LIFE) break;
        const p0 = a.trail[ia];
        const p1 = a.trail[ib];
        const seg = mathx.subV(p1, p0);
        if (mathx.lenV(seg) < 1e-4) continue;
        const w0 = TRAIL_W * (0.35 + 0.65 * (1.0 - g0 / TRAIL_LIFE));
        const w1 = TRAIL_W * (0.35 + 0.65 * (1.0 - g1 / TRAIL_LIFE));
        const f = 1.0 - 0.5 * (g0 + g1) / TRAIL_LIFE;
        rl.drawCylinderEx(p0, p1, w0, w1, 4, mathx.withAlpha(col, mathx.u8f(190.0 * f)));
    }
}

fn launchAt(from: rl.Vector3, target: rl.Vector3, speed: f32, shot: Shot, loft: bool) Arrow {
    var d = mathx.subV(target, from);
    const dist = mathx.lenV(d);
    d = if (dist < 1e-3) v3(0, 0, 1) else mathx.scaleV(d, 1.0 / dist);
    var vel = mathx.scaleV(d, speed);
    if (loft) vel.y += 0.5 * dropOf(shot) * (dist / speed) * loftOf(shot);
    return .{ .pos = from, .vel = vel, .live = true, .shot = shot };
}

pub fn launchArrow(from: rl.Vector3, target: rl.Vector3) Arrow {
    var a = launchAt(from, target, ARROW_SPEED, .arrow, true);
    a.blow = ARROW_HIT;
    return a;
}

pub fn launchShaft(from: rl.Vector3, target: rl.Vector3, speed: f32, blow: combat.Hit, loft: bool, shot: Shot) Arrow {
    var a = launchAt(from, target, speed, shot, loft);
    a.blow = blow;
    return a;
}

pub const SHAFT_R: f32 = 0.16;

const COVER_STEP: f32 = 0.18;
const COVER_SAMPLES_MAX: f32 = 24;

fn coverHit(prev: rl.Vector3, to: rl.Vector3, solids: []const collision.Solid) ?struct { at: rl.Vector3, surf: collision.Surface } {
    const span = mathx.lenV(mathx.subV(to, prev));
    const n: usize = @intFromFloat(mathx.clampF(@ceil(span / COVER_STEP), 1, COVER_SAMPLES_MAX));
    var i: usize = 1;
    while (i <= n) : (i += 1) {
        const p = mathx.lerpV(prev, to, @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n)));
        if (collision.blockerAt(p, ARROW_COVER_MARGIN, solids)) |s| return .{ .at = p, .surf = s };
    }
    return null;
}

const EMBED: f32 = 0.26;
const GROUND_BITE: f32 = 0.02;

fn flying(a: *Arrow, dt: f32) bool {
    if (!a.live) return false;
    for (&a.trailAge) |*ag| ag.* = @min(ag.* + dt, mathx.LONG_AGO);
    if (a.stuck) {
        a.age += dt;
        if (a.age >= lingerOf(a.shot)) a.live = false;
        return false;
    }
    a.age += dt;
    return true;
}

fn advance(a: *Arrow, dt: f32) rl.Vector3 {
    a.vel.y -= dropOf(a.shot) * dt;
    const prev = a.pos;
    a.pos = mathx.addV(a.pos, mathx.scaleV(a.vel, dt));
    a.trailHead = (a.trailHead + 1) % TRAIL_N;
    a.trail[a.trailHead] = a.pos;
    a.trailAge[a.trailHead] = 0;
    return prev;
}

fn plantIn(a: *Arrow, at: rl.Vector3, surf: collision.Surface) void {
    a.struck = surf;
    a.pos = mathx.subV(at, mathx.scaleV(mathx.normV(a.vel), EMBED));
    plantShaft(a);
}

fn plantGround(a: *Arrow, groundY: f32) bool {
    const floor = groundY + GROUND_BITE;
    if (a.pos.y <= floor) {
        const up = @abs(a.vel.y) * keepY(a.shot);
        if (a.bounces < bouncesOf(a.shot) and up >= minUp(a.shot)) {
            a.bounces += 1;
            a.bounced = true;
            a.pos.y = floor;
            a.vel.y = up;
            a.vel.x *= keepXZ(a.shot);
            a.vel.z *= keepXZ(a.shot);
            return false;
        }
        a.pos.y = floor;
        plantShaft(a);
        return true;
    }
    if (a.age < lifeOf(a.shot)) return false;
    a.live = false;
    return true;
}

pub fn stepShaft(a: *Arrow, groundY: f32, solids: []const collision.Solid, dt: f32) ?[2]rl.Vector3 {
    if (!flying(a, dt)) return null;
    const prev = advance(a, dt);
    if (coverHit(prev, a.pos, solids)) |c| {
        plantIn(a, c.at, c.surf);
        return null;
    }
    if (plantGround(a, groundY)) return null;
    return .{ prev, a.pos };
}

pub fn plantShaft(a: *Arrow) void {
    a.stuck = true;
    a.age = 0;
}

/// `ARROW_HIT_HALF_H` is 0.85 about a centre a metre up, so it opens 0.15 m ABOVE the ground — right for a shaft at chest height, wrong for a ball skimming the grass, which rolled through his shins.
fn hitBoxOf(s: Shot) struct { r: f32, halfH: f32 } {
    return switch (s) {
        .emberball => .{ .r = EMBER_HIT_R, .halfH = EMBER_HIT_HALF_H },
        .sac => .{ .r = SAC_HIT_R, .halfH = SAC_HIT_HALF_H },
        .rock => .{ .r = ROCK_HIT_R, .halfH = ROCK_HIT_HALF_H },
        .acorn => .{ .r = ACORN_HIT_R, .halfH = ACORN_HIT_HALF_H },
        .bomb => .{ .r = BOMB_HIT_R, .halfH = BOMB_HIT_HALF_H },
        .arrow, .firearrow, .clump, .crock, .venom, .bolt, .wisp, .spark, .powder => .{ .r = ARROW_HIT_R, .halfH = ARROW_HIT_HALF_H },
    };
}
/// A ball skimming the grass, the rock's box: it has to meet his shins or it rolls through them.
const BOMB_HIT_R: f32 = 0.40;
const BOMB_HIT_HALF_H: f32 = 1.05;
const ACORN_HIT_R: f32 = 0.40;
const ACORN_HIT_HALF_H: f32 = 1.10;
const ROCK_HIT_R: f32 = 0.62;
const ROCK_HIT_HALF_H: f32 = 1.15;
const EMBER_HIT_R: f32 = 0.62;
const EMBER_HIT_HALF_H: f32 = 1.15;
const SAC_HIT_R: f32 = 0.58;
const SAC_HIT_HALF_H: f32 = 1.15;

fn heroReached(a: *const Arrow, p: rl.Vector3, hero: rl.Vector3, heroCenterY: f32) bool {
    const box = hitBoxOf(a.shot);
    return mathx.distXZ(p, hero) <= box.r and @abs(p.y - heroCenterY) <= box.halfH;
}

pub fn stepArrow(a: *Arrow, hero: rl.Vector3, heroCenterY: f32, groundY: f32, heroDodging: bool, solids: []const collision.Solid, dt: f32) void {
    if (!flying(a, dt)) return;
    const target = v3(hero.x, heroCenterY, hero.z);
    const hs = mathx.lenXZ(a.vel);
    if (hs > 1e-3) {
        const assist = ARROW_HOMING * (1.0 - mathx.smoothstep(0, ARROW_HOME_FADE, a.age));
        const cur = v3(a.vel.x / hs, 0, a.vel.z / hs);
        const to = mathx.dirXZ(a.pos, target);
        if (assist > 0 and cur.x * to.x + cur.z * to.z > 0.2) {
            const bent = mathx.normV(mathx.lerpV(cur, to, mathx.clampF(assist * dt, 0, 1)));
            a.vel.x = bent.x * hs;
            a.vel.z = bent.z * hs;
        }
    }
    const prev = advance(a, dt);
    if (coverHit(prev, a.pos, solids)) |c| return plantIn(a, c.at, c.surf);
    const mid = mathx.lerpV(prev, a.pos, 0.5);
    if (!heroDodging and (heroReached(a, a.pos, hero, heroCenterY) or heroReached(a, mid, hero, heroCenterY))) {
        a.hit = true;
        plantShaft(a);
    } else _ = plantGround(a, groundY);
}

pub fn arrowXform(a: *const Arrow) rl.Matrix {
    const spd = mathx.lenV(a.vel);
    const dir = if (spd > 1e-3) mathx.scaleV(a.vel, 1.0 / spd) else v3(0, -1, 0);
    const fade = if (a.stuck) 1.0 - mathx.smoothstep(ARROW_STICK_FADE * 0.5, ARROW_STICK_FADE, a.age) else 1.0;
    const s = mathx.clampF(fade, 0.06, 1.0);
    return mul(scaleM(s, s, s), mul(orientZ(dir), tr(a.pos.x, a.pos.y, a.pos.z)));
}

const State = enum { idle, draw, hold, loose, recover, reposition, backstep, buttwind, butt, stunlight, stunheavy, dead };

const Choice = enum { shoot, back_off, close_in, strafe, hold_ground };
fn classify(dist: f32, reloaded: bool) Choice {
    if (dist > AGGRO_R) return .hold_ground;
    if (dist < RANGE_MIN) return .back_off;
    if (dist > RANGE_MAX) return .close_in;
    return if (reloaded) .shoot else .strafe;
}

fn wantsBackstep(dist: f32, cd: f32, s: State, rooted: bool) bool {
    if (dist > BACKSTEP_R or cd > 0 or rooted) return false;
    return switch (s) {
        .idle, .draw, .hold, .recover, .reposition => true,
        .loose, .backstep, .buttwind, .butt, .stunlight, .stunheavy, .dead => false,
    };
}

fn wantsButt(dist: f32, scale: f32, cd: f32, s: State) bool {
    if (dist > foe.triggerBand(BUTT_R, SCALE, scale) or cd > 0) return false;
    return switch (s) {
        .idle, .draw, .hold, .recover, .reposition => true,
        .loose, .backstep, .buttwind, .butt, .stunlight, .stunheavy, .dead => false,
    };
}

fn leapU(t: f32) f32 {
    return mathx.clampF((t - BACKSTEP_GATHER) / BACKSTEP_FLIGHT, 0, 1);
}
fn leapTravel(t: f32) f32 {
    const u = leapU(t);
    const e = 1.0 - (1.0 - u) * (1.0 - u);
    return BACKSTEP_DIST * e;
}

pub const Model = struct {
    mesh: [N]rl.Mesh,
    string: rl.Mesh,
    nockArrow: rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "archer");
        return .{ .mesh = buildMeshes(), .string = stringMesh(), .nockArrow = nockArrowMesh(), .mat = mat };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, a: *const Archer) void {
        for (0..N) |i| rl.drawMesh(self.mesh[i], self.mat, a.xf[i]);
        for (a.stringXf) |sm| rl.drawMesh(self.string, self.mat, sm);
        if (a.nockVis) rl.drawMesh(self.nockArrow, self.mat, a.nockXf);
    }
};

pub const Archer = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,

    state: State = .idle,
    t: f32 = 0,
    reloadCd: f32 = 0,
    elapsed: f32 = 0,
    drawAmt: f32 = 0,
    armT: f32 = 0,
    kick: f32 = 0,
    headScan: f32 = 0,
    kiteDir: rl.Vector3 = mathx.zero3,
    routine: behave.Routine = .{},
    looseFired: bool = false,
    backstepCd: f32 = 0,
    leapDone: f32 = 0,
    hop: f32 = 0,
    cutFall: foe.Fall = .{},
    buttCd: f32 = 0,
    /// -1 fully cocked, +1 fully driven out. ONE signed channel, so the cock and the jab cannot disagree about where the stave is.
    buttK: f32 = 0,
    jab: anim.Spring = .{},
    jabRecover: bool = false,
    buttDone: f32 = 0,
    /// The one-frame blow, read by the loop the frame it appears (`game.zig`) — an archer's only melee.
    heroHit: ?combat.Hit = null,
    heroLatch: bool = false,
    parry: foe.Parry = .{},
    parried: bool = false,
    deflect: foe.Deflect = .{},

    phase: f32 = 0,
    moving: f32 = 0,
    fwdB: f32 = 1,
    latB: f32 = 0,
    speedS: f32 = 0,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    justDied: bool = false,
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    heldOpen: bool = false,
    wasRaised: bool = false,
    fade: f32 = 0,
    gone: bool = false,

    parts: [NPART]foe.Particle = [_]foe.Particle{.{}} ** NPART,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),

    xf: [N]rl.Matrix = undefined,
    stringXf: [2]rl.Matrix = undefined,
    nockXf: rl.Matrix = undefined,
    nockVis: bool = false,
    lastNock: rl.Vector3 = mathx.zero3,
    aimAt: rl.Vector3 = mathx.zero3,
    rest: [N]rl.Vector3 = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Archer {
        var a = Archer{ .pos = home, .home = home, .facing = faceYaw, .scale = scale * SCALE, .seed = seed };
        a.rest = REST;
        a.fxRng = foe.fxStream(seed, 71237.0, 11);
        a.reloadCd = 0.4 + seed;
        a.aimAt = mathx.addV(home, mathx.scaleV(mathx.headingDir(faceYaw), 12));
        a.pose();
        return a;
    }

    /// THE HURT SPHERE RIDES THE CHEST BONE, NOT A FRACTION OF STATURE. At a flat 0.95·H it sat at 1.71 m — above the skull joint's own 1.593 — and everything under 1.29 m was unreachable: the sphere stayed standing while the man went down.
    pub fn centerWorld(self: *const Archer) rl.Vector3 {
        return foe.markOn(self.xf[CHEST], mathx.zero3);
    }
    pub fn hurtRadius(self: *const Archer) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Archer) f32 {
        return BODY_R * self.scale;
    }
    pub fn lockPoint(self: *const Archer) rl.Vector3 {
        return foe.markOn(self.xf[SKULL], LOCK_AT);
    }
    pub fn topWorld(self: *const Archer) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * H, self.scale, self.hop);
    }
    pub fn alive(self: *const Archer) bool {
        return !self.gone;
    }
    pub fn staggered(self: *const Archer) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn dying(self: *const Archer) bool {
        return self.state == .dead;
    }
    pub fn flashFrac(self: *const Archer) f32 {
        return foe.flashFrac(self.flash);
    }
    /// Off `hop` alone: a backstep cut by a stagger is still falling on `cutFall`.
    pub fn airborne(self: *const Archer) bool {
        return self.hop > foe.AIRBORNE_LIFT;
    }

    fn faceToward(self: *Archer, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    pub fn navWant(self: *const Archer, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .reposition) return null;
        if (self.routine.current() != null) return self.routine.walkTo(self.pos, hero);
        return mathx.addV(self.pos, self.kiteDir);
    }

    pub fn nockWorld(self: *const Archer) rl.Vector3 {
        return self.lastNock;
    }

    pub fn update(self: *Archer, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) bool {
        return self.updateAimed(dt, hero, mathx.addV(hero, v3(0, HERO_CENTER_Y, 0)), bounds, blade);
    }

    pub fn updateAimed(self: *Archer, dt: f32, hero: rl.Vector3, aim: rl.Vector3, bounds: f32, blade: foe.Blade) bool {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return false;
        }
        const wasBow = self.bowEdge();
        var jabLive = false;
        var jabTarget: f32 = 0;
        self.justDied = false;
        self.heroHit = null;
        self.parried = false;
        self.deflect.tick(dt);
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer if (!self.airborne()) grip.hold(&self.pos);
        self.elapsed += dt;
        self.aimAt = aim;
        self.vit.tick(dt);
        self.reloadCd = mathx.maxF(0, self.reloadCd - dt);
        self.backstepCd = mathx.maxF(0, self.backstepCd - dt);
        self.buttCd = mathx.maxF(0, self.buttCd - dt);
        foe.tickBody(self, dt, hero, bounds, AGGRO_R, SHOVE_DECAY);
        self.t += dt;
        var loosed = false;
        var movedDist: f32 = 0;
        var moveYaw: ?f32 = null;

        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        if (wantsBackstep(d, self.backstepCd, self.state, !foe.canLeap(&self.root))) {
            self.enterBackstep();
        } else if (wantsButt(d, self.scale, self.buttCd, self.state)) self.enterButt();
        switch (self.state) {
            .idle => {
                self.armT = mathx.approach(self.armT, 0, dt * 4.0);
                self.drawAmt = mathx.approach(self.drawAmt, 0, dt * 6.0);
                if (d <= AGGRO_R) {
                    self.faceToward(hero, dt);
                    self.headScan = mathx.approach(self.headScan, 0, dt * 70.0);
                } else {
                    self.headScan = mathx.approach(self.headScan, 32.0 * mathx.sinf(self.elapsed * 0.55 + self.seed * 9.0), dt * 45.0);
                }
                _ = foe.postDrive(self, dt, bounds, WALK_SPEED, d, AGGRO_R, TURN_RATE, &movedDist, null, &moveYaw);
                self.decide(d);
            },
            .draw => {
                self.faceToward(hero, dt);
                const u = mathx.clampF(self.t / DRAW_DUR, 0, 1);
                self.armT = mathx.smoothstep(0, 0.92, u);
                self.drawAmt = mathx.smoothstep(0.60, 1.0, u);
                if (self.t >= DRAW_DUR) self.enter(.hold);
            },
            .hold => {
                self.faceToward(hero, dt);
                self.armT = 1.0;
                self.drawAmt = 1.0;
                if (self.t >= HOLD_DUR) self.enter(.loose);
            },
            .loose => {
                const first = !self.looseFired;
                if (first) {
                    self.looseFired = true;
                    loosed = true;
                }
                if (!first) {
                    const u = mathx.clampF(self.t / LOOSE_DUR, 0, 1);
                    self.drawAmt = 1.0 - mathx.smoothstep(0, 0.38, u);
                    self.kick = mathx.smoothstep(0, 0.5, u);
                }
                if (self.t >= LOOSE_DUR) {
                    self.reloadCd = RELOAD_CD;
                    self.enter(.recover);
                }
            },
            .recover => {
                self.faceToward(hero, dt);
                self.armT = mathx.approach(self.armT, 0, dt * 2.4);
                self.drawAmt = mathx.approach(self.drawAmt, 0, dt * 8.0);
                if (self.t >= RECOVER_DUR) self.decide(d);
            },
            .reposition => {
                self.armT = mathx.approach(self.armT, 0.15, dt * 3.0);
                self.drawAmt = mathx.approach(self.drawAmt, 0, dt * 6.0);
                if (self.routine.running) {
                    const w = self.routine.step(dt, .{ .at = self.pos, .facing = self.facing, .quarry = hero, .nav = self.nav });
                    self.faceToward(w.look orelse hero, dt);
                    if (behave.heading(w, self.pos)) |go| behave.walk(&self.pos, go, dt, bounds, WALK_SPEED, &movedDist, null, &moveYaw);
                    if (!self.routine.running) self.decide(d);
                } else {
                    foe.faceToward(self.pos, &self.facing, mathx.addV(self.pos, self.kiteDir), TURN_RATE, dt);
                    behave.walk(&self.pos, self.nav.along(self.kiteDir), dt, bounds, WALK_SPEED, &movedDist, null, &moveYaw);
                    if (self.t >= REPOSITION_DUR) self.decide(d);
                }
            },
            .backstep => {
                self.faceToward(hero, dt);
                self.armT = mathx.approach(self.armT, 0.15, dt * 5.0);
                self.drawAmt = mathx.approach(self.drawAmt, 0, dt * 12.0);
                if (foe.launchRefused(self, BACKSTEP_GATHER, dt)) {
                    self.hop = 0;
                    self.decide(d);
                } else {
                    const want = leapTravel(self.t);
                    const step = want - self.leapDone;
                    self.leapDone = want;
                    mathx.stepXZ(&self.pos, self.kiteDir, step, bounds);
                    self.hop = BACKSTEP_RISE * mathx.sinf(leapU(self.t) * std.math.pi);
                    if (self.t >= BACKSTEP_GATHER + BACKSTEP_FLIGHT + BACKSTEP_LAND) {
                        self.hop = 0;
                        // RE-MEASURED (it leapt), BUT STILL THROUGH THE LEASH — see the kobold's dash.
                        self.decide(foe.senseHero(&self.leash, self.pos, hero, AGGRO_R));
                    }
                }
            },
            .buttwind => {
                self.faceToward(hero, dt);
                self.armT = mathx.approach(self.armT, 0, dt * 8.0);
                self.drawAmt = mathx.approach(self.drawAmt, 0, dt * 10.0);
                jabTarget = anim.keyAt(&.{
                    .{ .t = 0, .v = 0 },
                    .{ .t = 0.72, .v = -1 },
                    .{ .t = 1, .v = -1, .ease = .hold },
                }, self.t / BUTT_WIND);
                if (self.t >= BUTT_WIND) self.enter(.butt);
            },
            .butt => {
                foe.faceToward(self.pos, &self.facing, hero, TURN_RATE * 0.5, dt);
                const u = mathx.clampF(self.t / BUTT_STRIKE, 0, 1);
                const e = foe.swingCurve(u);
                jabTarget = anim.keyAt(&.{
                    .{ .t = 0, .v = -1 },
                    .{ .t = 0.80, .v = 1.12, .ease = .accel },
                    .{ .t = 1, .v = 1.05, .ease = .decel },
                }, u);
                const want = BUTT_STEP * self.scale * e;
                mathx.stepXZ(&self.pos, mathx.headingDir(self.facing), want - self.buttDone, bounds);
                self.buttDone = want;
                jabLive = self.t >= BUTT_STRIKE * BUTT_IMPACT_K;
                if (self.t >= BUTT_STRIKE) {
                    self.enter(.recover);
                    self.jabRecover = true;
                }
            },
            .stunlight => {
                self.armT = mathx.approach(self.armT, 0, dt * 8.0);
                if (foe.stunOver(self, false)) self.enter(.idle);
            },
            .stunheavy => {
                self.armT = mathx.approach(self.armT, 0, dt * 8.0);
                if (foe.stunOver(self, true)) self.enter(.idle);
            },
            .dead => {
                self.armT = mathx.approach(self.armT, 0, dt * 3.0);
                self.drawAmt = mathx.approach(self.drawAmt, 0, dt * 8.0);
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
        }
        if (self.state != .loose) self.kick = mathx.approach(self.kick, 0, dt * 4.5);
        if (self.state == .recover and self.jabRecover and !jabLive) {
            jabTarget = anim.keyAt(&.{
                .{ .t = 0, .v = 1.05 },
                .{ .t = 0.24, .v = 0.58, .ease = .decel },
                .{ .t = 0.55, .v = -0.12 },
                .{ .t = 0.82, .v = 0 },
                .{ .t = 1, .v = 0, .ease = .hold },
            }, self.t / RECOVER_DUR);
        }
        self.buttK = self.jab.step(jabTarget, 12000, 0.8, dt);

        // `legChain`'s geometry is RIG-LOCAL (it divides the measured hip height by the root matrix's own scale), so the stride phase must be fed a SCALE-CORRECTED distance or a scale≠1 archer skates.
        const gaitSpeed: f32 = if (movedDist > 0) WALK_SPEED else 0;
        heromod.advanceGait(&self.phase, &self.moving, &self.fwdB, &self.latB, &self.speedS, dt, movedDist / self.scale, gaitSpeed, moveYaw, self.facing);
        if (self.state != .backstep and self.cutFall.lift > 0) self.hop = self.cutFall.step(dt);
        self.pose();
        self.takeParry(wasBow);
        self.tryHit(blade);
        if (jabLive and !self.staggered()) self.tryButt(hero, wasBow);
        // After the blade is billed: a stagger on the loose frame keeps the arrow.
        if (!loosed or self.staggered()) return false;
        self.leash.noteCombat();
        sfx.world(.bow_loose, self.pos);
        return true;
    }

    fn toImpact(self: *const Archer) ?f32 {
        const at = BUTT_STRIKE * BUTT_IMPACT_K;
        return switch (self.state) {
            .buttwind => (BUTT_WIND - self.t) + at,
            .butt => at - self.t,
            .idle, .draw, .hold, .loose, .recover, .reposition, .backstep, .stunlight, .stunheavy, .dead => null,
        };
    }

    fn parryable(self: *const Archer) ?f32 {
        _ = foe.parryOpen(self, self.toImpact()) orelse return null;
        return foe.hurtReach(BUTT_R, self.scale);
    }

    fn takeParry(self: *Archer, was: [2]rl.Vector3) void {
        const touching = self.state == .butt and self.t > 0.03 and !self.heroLatch and
            foe.weaponReaches(was, self.bowEdge(), self.parry.at, foe.hurtReach(BOW_EDGE_R, self.scale));
        if (!foe.caught(self, foe.hurtReach(BUTT_R, self.scale), self.toImpact(), touching)) return;
        self.buttCd = BUTT_CD;
        self.heroLatch = true;
        self.chips(foe.markOn(self.xf[BOW], mathx.zero3), mathx.dirXZ(self.pos, self.parry.at), 9, 2.8);
        sfx.world(.bone_hurt, self.pos);
        self.enterStun(if (foe.parryBroke(self)) .stunheavy else .stunlight);
    }

    fn enter(self: *Archer, s: State) void {
        self.state = s;
        self.t = 0;
        self.looseFired = false;
        self.jabRecover = false;
        if (s == .draw) sfx.world(.bow_draw, self.pos);
    }

    fn decide(self: *Archer, dist: f32) void {
        if (self.leash.goingHome()) {
            self.routine.stop();
            self.kiteDir = mathx.dirXZ(self.pos, foe.tetherFor(self));
            return self.enter(.reposition);
        }
        switch (classify(dist, self.reloadCd <= 0)) {
            .shoot => self.enter(.draw),
            .back_off => {
                self.routine.start(&behave.KITE, self.seed - 0.5);
                self.enter(.reposition);
            },
            .close_in => {
                self.routine.start(&STEP_IN, self.seed - 0.5);
                self.enter(.reposition);
            },
            .strafe => {
                self.routine.start(&STRAFE, self.seed - 0.5);
                self.enter(.reposition);
            },
            .hold_ground => self.enter(.idle),
        }
    }
    fn awayDir(self: *const Archer) rl.Vector3 {
        const skew = (self.seed - 0.5) * 0.7;
        const yaw = self.facing + std.math.pi + skew;
        return mathx.headingDir(yaw);
    }

    fn enterBackstep(self: *Archer) void {
        self.state = .backstep;
        self.t = 0;
        self.looseFired = false;
        self.kiteDir = self.awayDir();
        self.leapDone = 0;
        self.hop = 0;
        self.backstepCd = BACKSTEP_CD;
    }

    fn enterButt(self: *Archer) void {
        self.state = .buttwind;
        self.t = 0;
        self.looseFired = false;
        self.buttDone = 0;
        self.heroLatch = false;
        self.buttCd = BUTT_CD;
        sfx.world(.swing_light, self.pos);
    }

    fn bowEdge(self: *const Archer) [2]rl.Vector3 {
        return .{
            foe.markOn(self.xf[BOW], v3(0, BOW_FY + TIP_UP, BOW_FZ + TIP_Z)),
            foe.markOn(self.xf[BOW], v3(0, BOW_FY - TIP_DN, BOW_FZ + TIP_Z)),
        };
    }

    fn tryButt(self: *Archer, hero: rl.Vector3, was: [2]rl.Vector3) void {
        if (self.heroLatch) return;
        if (!foe.inFront(self.pos, self.facing, hero, foe.hurtReach(BUTT_R, self.scale), BUTT_FRONT_DOT)) return;
        if (!foe.weaponReaches(was, self.bowEdge(), hero, foe.hurtReach(BOW_EDGE_R, self.scale))) return;
        foe.bill(self, BUTT_HIT);
        sfx.world(.bone_hurt, self.pos);
    }

    fn catchFall(self: *Archer) void {
        if (self.state == .backstep) self.cutFall.carry(self.hop, leapU(self.t), BACKSTEP_RISE, BACKSTEP_FLIGHT);
        self.hop = self.cutFall.lift;
    }

    fn enterStun(self: *Archer, s: State) void {
        self.catchFall();
        self.state = s;
        self.t = 0;
        self.drawAmt = 0;
        self.looseFired = false;
        self.jabRecover = false;
    }
    fn enterDeath(self: *Archer) void {
        self.catchFall();
        self.state = .dead;
        self.t = 0;
        self.justDied = true;
    }

    pub fn stagger(self: *Archer, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }

    pub fn raisable(self: *const Archer) bool {
        return foe.raisableAfter(self, DEATH_DUR);
    }

    pub fn reraise(self: *Archer, frac: f32) void {
        foe.rekindle(self, frac);
        self.enterStun(.stunlight);
        self.vit.beginStun(.light);
        self.pose();
    }

    pub fn debugKill(self: *Archer) void {
        self.enterDeath();
    }

    fn leapCrouch(self: *const Archer) f32 {
        if (self.state != .backstep) return 0;
        if (self.t < BACKSTEP_GATHER) return 0.11 * H * mathx.smoothstep(0, BACKSTEP_GATHER, self.t);
        const land = (self.t - BACKSTEP_GATHER - BACKSTEP_FLIGHT) / BACKSTEP_LAND;
        if (land < 0) {
            const u = leapU(self.t);
            return 0.11 * H * (1.0 - u) + 0.14 * H * mathx.smoothstep(0.6, 1.0, u);
        }
        return H * anim.keyAt(&.{
            .{ .t = 0, .v = 0.14 },
            .{ .t = 0.22, .v = 0.17, .ease = .decel },
            .{ .t = 0.72, .v = -0.008 },
            .{ .t = 1, .v = 0 },
        }, land);
    }

    pub fn tryHit(self: *Archer, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        const heavyBlow = foe.wounded(self, s, blade, .{ .light = 1.15, .heavy = 1.8 });
        self.chips(s.contact, s.dir, if (heavyBlow) CHIP_HEAVY else CHIP_LIGHT, if (heavyBlow) 3.0 else 2.2);
        sfx.world(.bone_hurt, self.pos);
        switch (s.reaction) {
            .death => {
                sfx.world(.bone_die, self.pos);
                self.chips(s.contact, s.dir, CHIP_DEATH, 2.8);
                self.enterDeath();
            },
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn chips(self: *Archer, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32) void {
        foe.ownSpray(self, at, dir, n, spd, self.scale, CHIP_SPRAY);
    }

    pub fn pose(self: *Archer) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(foe.SINK_HUMANOID, self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const hipY = self.rest[ROOT].y;

        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.45);
        const stunAmt = self.stunAmount();

        const m = self.moving * (1.0 - dk);
        const pel = heromod.pelvisChannels(self.phase, m, self.fwdB, self.latB, A_PROT);
        const bob = pel.bob;
        const sway = pel.sway;
        const prot = pel.prot;
        const dip = pel.dip;

        var wx: [N]rl.Matrix = undefined;
        const collapse = mathx.lerpF(hipY, 0.22 * H, dk);
        const pitchBody = 20.0 * dk;
        const pelvY = if (dead) collapse else hipY + bob - dip - self.leapCrouch();
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = 10.0 * dk,
            .pitch = pitchBody,
            .prot = prot,
            .sway = sway,
            .pelvY = pelvY,
            .lift = sink + self.hop,
        }, facingDeg, self.pos);

        if (dead) {
            heromod.deadLegs(&wx, self.rest, solePatches, self.pos.y + sink + self.hop, self.facing, dk);
        } else {
            heromod.legPair(&wx, &self.rest, self.pos.y, self.phase, m, 0, self.fwdB, self.latB, solePatches);
        }
        self.poseUpper(&wx, dk, stunAmt, prot);
        self.poseAim(&wx, fs);
        heromod.deflectUpper(&wx, self.deflect.spring.v, self.facing, true);
        self.xf = wx;
        self.poseString();
    }

    fn aimArm(self: *const Archer, wx: *[N]rl.Matrix, sh: usize, el: usize, wr: usize, target: rl.Vector3, hint: rl.Vector3, frame: rl.Matrix, k: f32) void {
        const wrist = foe.markOn(wx[wr], mathx.zero3);
        const down = mathx.subV(foe.markOn(wx[wr], v3(0, -1, 0)), wrist);
        const palm = mathx.subV(foe.markOn(wx[wr], v3(0, 0, 1)), wrist);
        const bend = mathx.subV(foe.markOn(wx[el], mathx.zero3), foe.markOn(wx[sh], mathx.zero3));
        heromod.armTo(wx, self.rest, sh, el, wr, mathx.lerpV(wrist, target, k),
            mathx.lerpV(bend, hint, k),
            mathx.lerpV(down, foe.markOn(frame, v3(0, -1, 0)), k),
            mathx.lerpV(palm, foe.markOn(frame, v3(0, 0, 1)), k));
    }

    fn poseAim(self: *const Archer, wx: *[N]rl.Matrix, fs: f32) void {
        const k = mathx.smoothstep(0.15, 0.74, self.armT);
        if (k <= 0) return;
        const body = mul3(scaleM(fs, fs, fs), ry(mathx.degrees(self.facing)), heromod.rootAt(self.pos));
        const anchor = foe.markOn(body, v3(-0.05 * H, 0.85 * H + self.hop / fs, 0.06 * H));
        const axis = mathx.normV(launchArrow(anchor, self.aimAt).vel);
        const frame = mul(scaleM(fs, fs, fs), orientZ(mathx.scaleV(axis, -1)));
        const grip = mathx.addV(anchor, mathx.scaleV(axis, 0.22 * H * fs));
        const bowWrist = mathx.subV(grip, foe.markOn(frame, v3(0, BOW_FY + 0.01 * H, BOW_FZ)));
        const bowHint = mathx.subV(foe.markOn(body, v3(-1, -0.5, 0)), self.pos);
        const from = rl.math.quaternionFromMatrix(mul(wx[BOW], scaleM(1 / fs, 1 / fs, 1 / fs)));
        const to = rl.math.quaternionFromMatrix(orientZ(mathx.scaleV(axis, -1)));
        self.aimArm(wx, SHR, ELR, WRR, bowWrist, bowHint, frame, k);
        const wrist = foe.markOn(wx[WRR], mathx.zero3);
        wx[BOW] = mul3(scaleM(fs, fs, fs), rl.math.quaternionToMatrix(rl.math.quaternionSlerp(from, to, k)), tr(wrist.x, wrist.y, wrist.z));
        const releasing = self.state == .loose or self.state == .recover;
        const pull = if (releasing) @as(f32, 1) else self.drawAmt;
        const nock = mathx.subV(mathx.lerpV(mathx.subV(grip, mathx.scaleV(axis, 0.07 * H * fs)), anchor, pull), mathx.scaleV(axis, self.kick * 0.035 * H * fs));
        const drawWrist = mathx.subV(nock, foe.markOn(frame, FIST_L));
        const drawHint = mathx.subV(foe.markOn(body, v3(1, 0.2, -0.5)), self.pos);
        self.aimArm(wx, SHL, ELL, WRL, drawWrist, drawHint, frame, k);
    }

    fn poseString(self: *Archer) void {
        const rebound = if (self.state == .loose and self.looseFired) anim.keyAt(&.{
            .{ .t = 0.32, .v = 0 },
            .{ .t = 0.46, .v = -0.22 },
            .{ .t = 0.64, .v = 0.10 },
            .{ .t = 0.83, .v = -0.04 },
            .{ .t = 1, .v = 0 },
        }, self.t / LOOSE_DUR) else 0;
        const flex = self.drawAmt + rebound;
        const gy = BOW_FY + 0.01 * H;
        const bend = mul3(tr(0, -gy, -BOW_FZ), scaleM(1, 1 - 0.057 * flex, 1 + 0.49 * flex), tr(0, gy, BOW_FZ));
        self.xf[BOW] = mul(bend, self.xf[BOW]);
        const caught = if (self.state == .draw) mathx.smoothstep(0.54, 0.74, self.armT) else self.drawAmt;
        const p = poseBow(self.xf[BOW], self.xf[WRL], caught);
        self.stringXf = p.string;
        self.nockXf = p.nock;
        self.lastNock = p.at;
        self.nockVis = (self.state == .draw or self.state == .hold or (self.state == .loose and !self.looseFired)) and self.drawAmt > 0.03;
    }

    fn leapLean(self: *const Archer) f32 {
        if (self.state != .backstep) return 0;
        const inAir = BACKSTEP_GATHER + BACKSTEP_FLIGHT;
        if (self.t < inAir) return mathx.smoothstep(0, BACKSTEP_GATHER * 1.4, self.t);
        return 1.0 - mathx.smoothstep(0, 1, mathx.clampF((self.t - inAir) / BACKSTEP_LAND, 0, 1));
    }

    fn stunAmount(self: *const Archer) f32 {
        return foe.stunShape(self, foe.boneRecoil);
    }

    fn poseUpper(self: *Archer, wx: *[N]rl.Matrix, dk: f32, stun: f32, prot: f32) void {
        const rest = self.rest;
        const at = self.armT;
        const dr = self.drawAmt;
        const reach = mathx.smoothstep(0.0, 0.45, at);
        const pull = mathx.smoothstep(0.45, 1.0, at);
        const wonk = (self.seed - 0.5) * 6.0;
        const idleAmt = (1.0 - mathx.clampF(self.moving * 2.0, 0, 1)) * (1.0 - dk);
        const swayArg = self.elapsed * (0.55 + 0.25 * (0.5 + 0.5 * mathx.sinf(self.seed * 31.7))) + self.seed * 6.28;
        const swy = mathx.sinf(swayArg) * idleAmt;
        const swyLag = mathx.sinf(swayArg - 0.8) * idleAmt;

        const gait = self.moving * (1 - at) * (1 - mathx.clampF(@abs(self.buttK), 0, 1)) * (1 - dk);
        const swing = 9.0 * heromod.armSwing(self.phase) * gait * self.fwdB;
        const nod = 1.1 * mathx.sinf(std.math.tau * self.phase * 2 - 0.4) * gait;
        const twist = 26.0 * self.buttK;
        const spineX = 4.0 - 3.0 * dr + 22.0 * dk - 46.0 * stun + 26.0 * self.leapLean() + 7.0 * self.buttK + nod;
        setLocal(wx, SPINE, rest, mul3(rx(spineX * 0.5 + 0.8 * swy), ry(-0.35 * prot + twist * 0.35), rz(wonk * 0.5 + 1.1 * swy)));
        setLocal(wx, CHEST, rest, mul3(rx(spineX * 0.5 + 0.6 * swyLag), ry(-0.5 * prot - 5.0 * reach - 9.0 * pull + 2.0 * swyLag + twist * 0.65), rz(-wonk * 0.3 - 0.8 * swyLag)));
        setLocal(wx, NECK, rest, rx(3.0 + 12.0 * dk - 8.0 * stun));
        setLocal(wx, SKULL, rest, mul3(
            rx(6.0 + 4.0 * pull + 20.0 * dk - 30.0 * stun),
            ry(self.headScan + 8.0 * pull - 4.0 * swyLag * (1 - pull)),
            rz(wonk + 4.5 * idleAmt * (1 - pull) * art.glance(self.elapsed * 0.68, self.seed) + 9.0 * dr + 14.0 * dk - 1.4 * swyLag - 1.2 * heromod.armSwing(self.phase - 0.08) * gait),
        ));

        if (self.state == .backstep) {
            const u = leapU(self.t);
            const w = mathx.sinf(mathx.clampF(u, 0, 1) * std.math.pi);
            if (w > 0.02) {
                const catchUp = mathx.smoothstep(0.52, 1.0, u);
                const thigh = SEG_THIGH * H;
                const shank = SEG_SHANK * H;
                const height = thigh + shank - self.leapCrouch();
                const brace = mathx.legAngles(thigh, shank, height);
                const braceHip = brace.hip;
                const braceKnee = brace.knee;
                const hipA = -braceHip - 20 * w + 12 * catchUp * w;
                const kneeA = braceKnee + 45 * w;
                setLocal(wx, HIPL, rest, mul(rx(hipA + 7 * w), rz(-4)));
                setLocal(wx, KNEEL, rest, rx(kneeA + 9 * w));
                setLocal(wx, ANKL, rest, rx(-hipA - kneeA - 16 * w));
                setLocal(wx, HIPR, rest, mul(rx(hipA - 6 * w), rz(4)));
                setLocal(wx, KNEER, rest, rx(kneeA - 7 * w));
                setLocal(wx, ANKR, rest, rx(-hipA - kneeA - 9 * w));
            }
        }

        const armStun = -70.0 * stun;
        const bowT = mathx.clampF(at * 1.7, 0, 1);
        const bk = self.buttK;
        const flat = @abs(bk);
        const bowShFwd = mathx.lerpF(-26.0, -88.0, bowT) + 5.0 * self.kick + armStun + 2.2 * swyLag - 54.0 * bk + swing;
        setLocal(wx, SHR, rest, mul3(rx(bowShFwd - 30.0 * dk), rz(-9.0 + wonk * 0.4 - 16.0 * flat), ry(-30.0 * bk)));
        setLocal(wx, ELR, rest, rx(-(8.0 + 5.0 * bowT) - 52.0 * flat + 46.0 * mathx.maxF(0, bk) - 0.65 * mathx.maxF(0, -swing)));
        setLocal(wx, WRR, rest, rz(-6.0 - 4.0 * self.kick));
        setLocal(wx, BOW, rest, mul(ry(180.0 - 26.0 * flat), rx(100.0 - 3.0 * self.kick - 68.0 * flat)));

        const wob = (mathx.sinf(self.elapsed * 9.0 + self.seed * 7.0) + 0.5 * mathx.sinf(self.elapsed * 23.0)) * 1.1 * dr;
        const drawSh = -26.0 - 102.0 * reach + 44.0 * pull + armStun - 30.0 * dk + wob + 1.8 * swy - swing;
        const drawYaw = -26.0 * reach + 10.0 * pull;
        const drawRz = 9.0 + 24.0 * pull - wonk * 0.4;
        const drawEl = 16.0 + 104.0 * reach + 32.0 * pull - 30.0 * self.kick + 0.65 * mathx.maxF(0, swing);
        setLocal(wx, SHL, rest, mul3(rx(drawSh), ry(drawYaw), rz(drawRz)));
        setLocal(wx, ELL, rest, rx(-drawEl));
        setLocal(wx, WRL, rest, rx(-12.0 * self.kick));
    }

    pub fn draw(self: *const Archer, model: *const Model) void {
        model.draw(self);
    }
};

const CAP = wf.MAX_PER_KIND;

pub const Line = struct {
    model: Model,
    archers: [CAP]Archer = undefined,
    n: usize = 0,

    pub fn init(shader: rl.Shader) Line {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Line) []Archer {
        return self.archers[0..self.n];
    }
    pub fn liveConst(self: *const Line) []const Archer {
        return self.archers[0..self.n];
    }
    pub fn reset(self: *Line, m: *const wf.Map) void {
        foe.resetGroup(Archer, &self.archers, &self.n, m, .archer);
    }
    pub fn setShader(self: *Line, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn draw(self: *const Line, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Line) void {
        for (self.liveConst()) |*a| foe.drawParticles(&a.parts);
    }
    pub fn pierce(self: *Line, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn setParry(self: *Line, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Line) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn anyDied(self: *const Line) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Line) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Line) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Line) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn buildMeshes() [N]rl.Mesh {
    var mesh = skeletonMeshes(true);
    mesh[BOW] = bowMesh();
    return mesh;
}

/// THE ARCHER SKELETON WITHOUT ITS QUIVER, which is what the warrior stands on. Not `foe.boneMeshes`, which is a different thing a package away.
pub fn bareSkeleton() [N]rl.Mesh {
    return skeletonMeshes(false);
}

fn skeletonMeshes(quiver: bool) [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    mesh[ROOT] = pelvisMesh();
    mesh[SPINE] = lumbarMesh();
    mesh[CHEST] = ribcageMesh(quiver);
    mesh[NECK] = neckMesh();
    mesh[SKULL] = skullMesh(quiver);
    mesh[HIPL] = femurMesh(101);
    mesh[KNEEL] = tibiaMesh(102);
    mesh[ANKL] = footMesh(1.0, 103);
    mesh[HIPR] = femurMesh(104);
    mesh[KNEER] = tibiaMesh(105);
    mesh[ANKR] = footMesh(-1.0, 106);
    mesh[SHL] = humerusMesh(107);
    mesh[ELL] = forearmMesh(108);
    mesh[WRL] = handMesh(109);
    mesh[SHR] = humerusMesh(110);
    mesh[ELR] = forearmMesh(111);
    mesh[WRR] = handMesh(112);
    return mesh;
}

fn bone(b: *Builder, rng: *mathx.Rng, a: rl.Vector3, e: rl.Vector3, r: f32, col: rl.Color) void {
    const mid = v3(
        (a.x + e.x) * 0.5 + rng.range(-0.007, 0.007) * H,
        (a.y + e.y) * 0.5,
        (a.z + e.z) * 0.5 + rng.range(-0.007, 0.007) * H,
    );
    const rm = r * rng.range(0.78, 0.9);
    b.addCapsule(a, mid, r, rm, 9, col);
    b.addCapsule(mid, e, rm, r * 0.92, 9, col);
    b.addBlob(a, v3(r * rng.range(1.5, 1.75), r * 0.95, r * 1.55), 6, 10, BONE_LT);
    b.addBlob(e, v3(r * rng.range(1.4, 1.65), r * 0.9, r * 1.5), 6, 10, BONE_LT);
}

fn pelvisMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addBlob(v3(0, -0.005 * H, -0.030 * H), v3(0.039 * H, 0.052 * H, 0.029 * H), 7, 11, BONE_DK);
    for ([_]f32{ -1, 1 }) |side| {
        const col = if (side < 0) STAIN else BONE;
        const shift: f32 = if (side < 0) -0.004 else 0;
        b.addBlob(v3(side * 0.078 * H, (0.025 + shift) * H, -0.018 * H), v3(0.047 * H, 0.063 * H, 0.026 * H), 8, 12, col);
        b.addCapsule(v3(side * 0.067 * H, 0.036 * H, -0.017 * H), v3(side * 0.092 * H, -0.027 * H, 0.012 * H), 0.026 * H, 0.025 * H, 9, col);
        b.addCapsule(v3(side * 0.09 * H, -0.026 * H, 0.015 * H), v3(side * 0.065 * H, -0.070 * H, 0.033 * H), 0.018 * H, 0.013 * H, 8, BONE_DK);
        b.addCapsule(v3(side * 0.065 * H, -0.070 * H, 0.033 * H), v3(0, -0.055 * H, 0.038 * H), 0.013 * H, 0.014 * H, 8, col);
    }
    return b.toMesh();
}

fn lumbarMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    const base = REST[ROOT].y - REST[SPINE].y;
    const top = REST[CHEST].y - REST[SPINE].y - 0.056 * H;
    const sacrum = v3(0, base, -0.024 * H);
    const thorax = v3(0, top, -0.065 * H);
    b.addCapsule(sacrum, thorax, 0.017 * H, 0.014 * H, 9, BONE_DK);
    for (0..6) |i| {
        const t = (@as(f32, @floatFromInt(i)) + 0.5) / 6.0;
        const p = mathx.lerpV(sacrum, thorax, t);
        const w = (0.031 - 0.009 * t) * H;
        b.addBlob(p, v3(w, 0.013 * H, w * 0.87), 6, 10, if (i == 2) STAIN else BONE);
        b.addCapsule(p, v3(p.x, p.y - 0.008 * H, p.z - 1.5 * w), 0.012 * H, 0.006 * H, 7, BONE_DK);
    }
    return b.toMesh();
}

fn ribcageMesh(quiver: bool) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addCapsule(v3(0, -0.066 * H, -0.065 * H), v3(0, 0.105 * H, -0.068 * H), 0.026 * H, 0.023 * H, 9, BONE_DK);
    b.addCapsule(v3(0, -0.031 * H, 0.078 * H), v3(0, 0.088 * H, 0.073 * H), 0.015 * H, 0.020 * H, 9, BONE_LT);
    b.addCapsule(v3(0.008 * H, 0.095 * H, 0.055 * H), v3(0.145 * H, 0.10 * H, 0.014 * H), 0.014 * H, 0.013 * H, 9, BONE);
    b.addCapsule(v3(-0.008 * H, 0.095 * H, 0.055 * H), v3(-0.145 * H, 0.105 * H, 0.014 * H), 0.014 * H, 0.012 * H, 9, STAIN);
    var rng = mathx.Rng.init(911);
    const levels = [_]f32{ 0.088, 0.052, 0.014, -0.024, -0.060 };
    const halfw = [_]f32{ 0.104, 0.122, 0.120, 0.105, 0.082 };
    const fwd = [_]f32{ 0.080, 0.094, 0.090, 0.076, 0.056 };
    for (0..levels.len) |li| {
        const y = levels[li] * H;
        const w = halfw[li] * H;
        const fz = fwd[li] * H;
        const rr = 0.0095 * H * rng.range(0.9, 1.12);
        const col = if (@mod(li, 2) == 0) BONE else BONE_LT;
        for ([_]f32{ 1, -1 }) |sgn| {
            const droop = rng.range(-0.004, 0.010) * H;
            const broken = li == 3 and sgn > 0;
            const arc: f32 = if (broken) 2.0 else 2.96;
            var prev = v3(0, y, -0.06 * H);
            for (1..8) |seg| {
                const t = @as(f32, @floatFromInt(seg)) / 7;
                const a = arc * t;
                const next = v3(sgn * w * mathx.sinf(a), y - (0.014 * H + droop) * t, -0.06 * H + (fz + 0.06 * H) * (1 - mathx.cosf(a)) * 0.5);
                const taper = if (broken and seg == 7) @as(f32, 0.65) else 1 - 0.15 * t;
                b.addCapsule(prev, next, rr * (1 - 0.15 * (t - 1.0 / 7.0)), rr * taper, 8, col);
                prev = next;
            }
        }
    }
    if (!quiver) return b.toMesh();
    b.setMat(.leather);
    const qBase = v3(0.010 * H, -0.095 * H, -0.105 * H);
    const qMouth = v3(0.125 * H, 0.115 * H, -0.120 * H);
    b.addCylinder(qBase, qMouth, 0.026 * H, 0.033 * H, 7, QUIVER_HIDE);
    b.addCylinder(mathx.lerpV(qBase, qMouth, 0.94), qMouth, 0.036 * H, 0.035 * H, 7, QUIVER_LT);
    b.addCylinder(mathx.lerpV(qBase, qMouth, 0.30), mathx.lerpV(qBase, qMouth, 0.44), 0.0345 * H, 0.0345 * H, 7, QUIVER_LT);
    const strap = [_]rl.Vector3{
        qBase, v3(-0.084 * H, -0.083 * H, -0.058 * H), v3(-0.101 * H, -0.069 * H, 0.012 * H),
        v3(-0.065 * H, -0.035 * H, 0.078 * H), v3(0, 0.026 * H, 0.108 * H),
        v3(0.065 * H, 0.090 * H, 0.082 * H), v3(0.084 * H, 0.125 * H, 0.027 * H),
        v3(0.094 * H, 0.12 * H, -0.062 * H), qMouth,
    };
    for (strap[0 .. strap.len - 1], strap[1..], 0..) |a, e, i| {
        const half = scaleV(mathx.subV(e, a), 0.55);
        const width = scaleV(mathx.normV(mathx.crossV(half, mathx.crossV(v3(-1, 1, 0), half))), 0.015 * H);
        const depth = scaleV(mathx.normV(mathx.crossV(half, width)), 0.005 * H);
        const mid = mathx.lerpV(a, e, 0.5);
        b.addBox(mid, half, width, depth, QUIVER_HIDE);
        if (i == 4) {
            b.setMat(.steel);
            b.addBox(mid, scaleV(half, 0.29), scaleV(width, 1.30), scaleV(depth, 1.6), rgba(141, 93, 41, 255));
            b.setMat(.leather);
            b.addBox(mid, scaleV(half, 0.17), width, scaleV(depth, 1.71), QUIVER_LT);
        }
    }
    b.setMat(.wood);
    var qi: i32 = 0;
    while (qi < 3) : (qi += 1) {
        const fi = @as(f32, @floatFromInt(qi));
        const off = v3(rng.range(-0.012, 0.012) * H, 0, rng.range(-0.012, 0.012) * H);
        const foot = mathx.addV(mathx.lerpV(qBase, qMouth, 0.5), off);
        const tip = mathx.addV(mathx.addV(qMouth, off), v3(rng.range(0.0, 0.03) * H + fi * 0.008 * H, rng.range(0.08, 0.15) * H, rng.range(-0.02, 0.01) * H));
        b.addCylinder(foot, tip, 0.006 * H, 0.005 * H, 4, ARROW_SHAFT);
        if (qi != 1) {
            b.setMat(.cloth);
            const fb = mathx.lerpV(foot, tip, 0.82);
            b.addBox(fb, v3(0.002 * H, 0, 0), v3(0, 0.022 * H, 0.004 * H), v3(0, 0.004 * H, 0.020 * H), ARROW_FLETCH);
            b.setMat(.wood);
        }
    }
    return b.toMesh();
}

fn neckMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addCylinder(v3(0, 0, 0), v3(0, 0.070 * H, 0), 0.026 * H, 0.024 * H, 7, BONE_DK);
    b.addCube(v3(0, 0.020 * H, 0), v3(0.032 * H, 0.018 * H, 0.032 * H), BONE);
    b.addCube(v3(0, 0.048 * H, -0.004 * H), v3(0.028 * H, 0.014 * H, 0.028 * H), STAIN);
    return b.toMesh();
}

fn skullMesh(quiver: bool) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    if (quiver) {
        b.setMat(.cloth);
        const dye = rgba(12, 35, 39, 255);
        art.mottled(&b, v3(0, 0.084 * H, -0.019 * H), v3(0.081 * H, 0.065 * H, 0.084 * H), 10, 18, rgba(5, 12, 16, 255), dye, 6);
        art.ruff(&b, v3(0, 0.086 * H, -0.046 * H), 0.053 * H, 0.038 * H, dye, rgba(38, 65, 61, 255), .{ .count = 13, .seed = 192, .reach = 0.043 * H, .fall = 0.13 * H, .width = 0.029 * H, .sweep = 0.6 });
        b.setMat(.plain);
    }
    art.mottled(&b, v3(0, 0.058 * H, -0.004 * H), v3(0.072 * H, 0.062 * H, 0.071 * H), 11, 18, BONE_DK, BONE_LT, 10);
    b.addBlob(v3(0, 0.042 * H, -0.034 * H), v3(0.062 * H, 0.050 * H, 0.052 * H), 7, 12, BONE);
    b.addBlob(v3(0.020 * H, 0.102 * H, 0.008 * H), v3(0.010 * H, 0.019 * H, 0.055 * H), 5, 9, STAIN);
    for ([_]f32{ -1, 1 }) |side| {
        b.addCapsule(v3(side * 0.006 * H, 0.060 * H, 0.066 * H), v3(side * 0.055 * H, 0.081 * H, 0.051 * H), 0.011 * H, 0.016 * H, 9, BONE_LT);
    }
    b.addBlob(v3(0.042 * H, 0.048 * H, 0.062 * H), v3(0.027 * H, 0.024 * H, 0.015 * H), 6, 10, SOCKET);
    b.addBlob(v3(-0.040 * H, 0.046 * H, 0.061 * H), v3(0.024 * H, 0.021 * H, 0.014 * H), 6, 10, SOCKET);
    b.addBlob(v3(0, 0.028 * H, 0.064 * H), v3(0.013 * H, 0.022 * H, 0.013 * H), 5, 9, SOCKET);
    b.addBlob(v3(0.056 * H, 0.028 * H, 0.048 * H), v3(0.018 * H, 0.015 * H, 0.024 * H), 6, 10, BONE_DK);
    b.addBlob(v3(-0.054 * H, 0.025 * H, 0.046 * H), v3(0.014 * H, 0.012 * H, 0.020 * H), 6, 10, STAIN);
    b.addBlob(v3(0, 0.008 * H, 0.048 * H), v3(0.044 * H, 0.017 * H, 0.034 * H), 7, 12, BONE);
    b.addBlob(v3(0, -0.020 * H, 0.044 * H), v3(0.037 * H, 0.015 * H, 0.029 * H), 6, 11, SOCKET);
    b.addBlob(v3(0, -0.038 * H, 0.043 * H), v3(0.041 * H, 0.012 * H, 0.031 * H), 7, 12, BONE_DK);
    for ([_]f32{ -1, 1 }) |side| {
        b.addCapsule(v3(side * 0.049 * H, 0.026 * H, 0.015 * H), v3(side * 0.034 * H, -0.036 * H, 0.042 * H), 0.009 * H, 0.010 * H, 8, STAIN);
        b.addCapsule(v3(side * 0.057 * H, 0.028 * H, 0.045 * H), v3(side * 0.026 * H, 0.016 * H, 0.071 * H), 0.011 * H, 0.008 * H, 8, BONE_LT);
    }
    var trng = mathx.Rng.init(4801);
    var i: i32 = -3;
    while (i <= 3) : (i += 1) {
        const txf = @as(f32, @floatFromInt(i)) * 0.014;
        const tx = txf * H;
        if (trng.float() >= 0.14)
            b.addCube(v3(tx, -0.004 * H, (0.080 - 10.0 * txf * txf) * H), v3(0.010 * H, 0.020 * H * trng.range(0.7, 1.25), 0.009 * H), TEETH);
        if (trng.float() >= 0.25)
            b.addCube(v3(tx + 0.004 * H, -0.029 * H, (0.072 - 10.0 * txf * txf) * H), v3(0.009 * H, 0.013 * H * trng.range(0.6, 1.1), 0.008 * H), TEETH);
    }
    return b.toMesh();
}

fn femurMesh(seed: u64) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    var rng = mathx.Rng.init(seed);
    bone(&b, &rng, v3(0, 0, 0), v3(0, -SEG_THIGH * H, 0), 0.024 * H, if (rng.float() < 0.4) STAIN else BONE);
    return b.toMesh();
}

fn tibiaMesh(seed: u64) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    var rng = mathx.Rng.init(seed);
    bone(&b, &rng, v3(0, 0, 0), v3(0, -SEG_SHANK * H, 0), 0.020 * H, BONE);
    b.addCylinder(v3(0.014 * H, -0.01 * H, 0.006 * H), v3(0.007 * H, -SEG_SHANK * H * 0.82, 0.004 * H), 0.008 * H, 0.005 * H, 5, STAIN);
    return b.toMesh();
}

/// PUBLIC because `solePatches` is measured off it — the necromancer replaces every other bone with robe and needs this one.
pub fn footMesh(side: f32, seed: u64) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    var rng = mathx.Rng.init(seed);
    const ay = 0.039 * H;
    b.addBlob(v3(0, -ay + 0.020 * H, -0.013 * H), v3(0.024 * H, 0.015 * H, 0.027 * H), 7, 11, STAIN);
    b.addCapsule(v3(0, 0, 0), v3(0, -0.010 * H, 0.036 * H), 0.020 * H, 0.015 * H, 9, BONE_DK);
    for (0..5) |i| {
        const lane = @as(f32, @floatFromInt(i)) - 2;
        const x = lane * side * H;
        const r = (0.0072 - 0.0008 * lane) * H;
        const joint = v3(x * 0.016, -ay + r + 0.005 * H, (0.104 - 0.004 * lane) * H);
        const tip = v3(x * 0.018, joint.y, (rng.range(0.134, 0.141) - 0.006 * lane) * H);
        b.addCapsule(v3(x * 0.008, -0.010 * H, 0.024 * H), joint, r * 0.86, r, 7, BONE_DK);
        b.addCapsule(joint, tip, r * 0.81, r * 0.68, 7, BONE);
    }
    return b.toMesh();
}

fn humerusMesh(seed: u64) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    var rng = mathx.Rng.init(seed);
    bone(&b, &rng, v3(0, 0, 0), v3(0, -SEG_UPARM * H, 0), 0.020 * H, if (rng.float() < 0.3) STAIN else BONE);
    return b.toMesh();
}

fn forearmMesh(seed: u64) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    var rng = mathx.Rng.init(seed);
    bone(&b, &rng, v3(0.008 * H, 0, 0), v3(0.008 * H, -SEG_FOREARM * H, 0), 0.013 * H, BONE);
    b.addCylinder(v3(-0.012 * H, -0.004 * H, 0.004 * H), v3(-0.006 * H, -SEG_FOREARM * H, 0.002 * H), 0.011 * H, 0.008 * H, 6, STAIN);
    return b.toMesh();
}

fn handMesh(seed: u64) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    var rng = mathx.Rng.init(seed);
    b.addCube(v3(0, -0.03 * H, 0.005 * H), v3(0.034 * H, 0.048 * H, 0.028 * H), BONE_DK);
    for ([_]f32{ -1.5, -0.5, 0.5, 1.5 }) |fgr| {
        const fl = rng.range(0.068, 0.082);
        b.addCylinder(v3(fgr * 0.012 * H, -0.055 * H, 0.01 * H), v3(fgr * 0.014 * H, -fl * H, 0.030 * H), 0.0065 * H, 0.0035 * H, 4, BONE);
    }
    return b.toMesh();
}

pub fn bowMesh() rl.Mesh {
    var b = Builder.figure();
    const fy = BOW_FY;
    const fz = BOW_FZ;
    b.setMat(.leather);
    b.addCylinder(v3(0, fy + 0.055 * H, fz), v3(0, fy - 0.055 * H, fz), 0.019 * H, 0.019 * H, 7, GRIP_WRAP);
    b.addCylinder(v3(0, fy + 0.012 * H, fz), v3(0, fy - 0.012 * H, fz), 0.021 * H, 0.021 * H, 7, BOWWOOD_LT);
    b.setMat(.wood);
    for ([_]f32{ 1, -1 }) |side| {
        const reach: f32 = if (side > 0) 0.40 else 0.37;
        var prev = v3(0, fy + side * 0.055 * H, fz);
        var rad: f32 = 0.016 * H;
        for (1..8) |seg| {
            const t = @as(f32, @floatFromInt(seg)) / 7;
            const bend = -0.10 * t + 0.16 * t * t;
            const next = v3(0.002 * H * mathx.sinf(t * std.math.pi) * side, fy + side * mathx.lerpF(0.055, reach, t) * H, fz + bend * H);
            const nr = mathx.lerpF(0.016, 0.005, t) * H;
            b.addCapsule(prev, next, rad, nr, 9, BOWWOOD);
            prev = next;
            rad = nr;
        }
    }

    b.setMat(.plain);
    b.addCylinder(v3(0, fy + 0.385 * H, fz + 0.054 * H), v3(0, fy + 0.406 * H, fz + 0.062 * H), 0.008 * H, 0.004 * H, 5, TEETH);
    b.addCylinder(v3(0, fy - 0.352 * H, fz + 0.054 * H), v3(0, fy - 0.376 * H, fz + 0.062 * H), 0.008 * H, 0.004 * H, 5, TEETH);
    return b.toMesh();
}

pub fn stringMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addCylinder(v3(0, 0, 0), v3(0, 0, 1), 0.0032 * H, 0.0032 * H, 4, STRINGCOL);
    return b.toMesh();
}

// The nocked arrow — tail AT the origin (it rides the string nock), head out +Z, ~0.72 long, matching the loosed projectile's gauge so the hand-off is seamless.
pub fn nockArrowMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.wood);
    b.addCylinder(v3(0, 0, 0.01), v3(0, 0, 0.63), 0.00825, 0.00825, 5, ARROW_SHAFT);
    b.setMat(.steel);
    b.addCylinder(v3(0, 0, 0.63), v3(0, 0, 0.73), 0.01875, 0.001, 5, ARROW_HEAD);
    b.setMat(.cloth);
    b.addBox(v3(0, 0.021, 0.07), v3(0.0009, 0, 0), v3(0, 0.033, 0), v3(0, 0, 0.075), ARROW_FLETCH);
    b.addBox(v3(0.01875, -0.0128, 0.07), v3(0.0009, 0, 0), v3(0.0285, -0.01875, 0), v3(0, 0, 0.075), ARROW_FLETCH);
    b.addBox(v3(-0.01875, -0.0128, 0.07), v3(0.0009, 0, 0), v3(-0.0285, -0.01875, 0), v3(0, 0, 0.075), ARROW_FLETCH);
    return b.toMesh();
}

pub fn arrowMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    // Authored along +Z (the flight axis); game.zig orients it to the velocity. ~0.74 m long.
    b.setMat(.wood);
    b.addCylinder(v3(0, 0, -0.3525), v3(0, 0, 0.285), 0.0128, 0.0113, 5, ARROW_SHAFT);
    b.setMat(.steel);
    b.addCylinder(v3(0, 0, 0.285), v3(0, 0, 0.39), 0.0255, 0.001, 5, ARROW_HEAD);
    b.setMat(.cloth);
    b.addBox(v3(0, 0.0285, -0.2925), v3(0.0012, 0, 0), v3(0, 0.045, 0), v3(0, 0, 0.075), ARROW_FLETCH);
    b.addBox(v3(0.0255, -0.0173, -0.2925), v3(0.0012, 0, 0), v3(0.039, -0.0255, 0), v3(0, 0, 0.075), ARROW_FLETCH);
    b.addBox(v3(-0.0255, -0.0173, -0.2925), v3(0.0012, 0, 0), v3(-0.039, -0.0255, 0), v3(0, 0, 0.075), ARROW_FLETCH);
    return b.toModel(shader);
}

const FIRE_TONGUES = 7;
pub fn crockMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xC70C);
    const clay = rgba(96, 62, 40, 255);
    const clayDk = rgba(64, 42, 28, 255);
    const spark = rgba(198, 228, 252, 30);
    b.setMat(.stone);
    b.addBlob(mathx.zero3, v3(0.060 * rng.range(0.92, 1.1), 0.052, 0.058 * rng.range(0.92, 1.1)), 4, 8, clay);
    b.addBlob(v3(0, 0.048, 0), v3(0.023, 0.017, 0.023), 3, 6, clayDk);
    b.addCapsule(v3(-0.048, 0.010, 0.018), v3(-0.004, -0.012, 0.052), 0.006, 0.005, 5, spark);
    b.addCapsule(v3(-0.004, -0.012, 0.052), v3(0.040, 0.004, 0.030), 0.005, 0.004, 5, spark);
    return b.toModel(shader);
}

pub fn powderMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x9A5D);
    const paper = rgba(206, 192, 156, 255);
    const paperDk = rgba(168, 152, 118, 255);
    const dust = rgba(186, 208, 96, 120);
    b.setMat(.cloth);
    var i: i32 = 0;
    while (i < 3) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) - 1.0;
        const w = 0.036 * rng.range(0.86, 1.14);
        b.addBox(
            v3(t * 0.012, 0, 0),
            v3(0.011, 0, 0),
            v3(rng.signed() * 0.006, w, 0),
            v3(0, rng.signed() * 0.005, 0.044 * rng.range(0.9, 1.1)),
            if (i == 1) paper else paperDk,
        );
    }
    b.addCapsule(v3(0.004, 0.006, 0.042), v3(-0.006, -0.010, 0.070), 0.011, 0.006, 5, paperDk);
    b.addCapsule(v3(-0.003, -0.005, -0.042), v3(0.008, 0.009, -0.066), 0.011, 0.006, 5, paperDk);
    b.setMat(.flame);
    b.setAnimY(0);
    b.addBlob(v3(0.010, -0.012, 0.020), v3(0.020, 0.014, 0.022), 3, 6, dust);
    return b.toModel(shader);
}

pub fn fireArrowMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    var rng = mathx.Rng.init(80421);
    b.setMat(.wood);
    b.addCylinder(v3(0, 0, -0.3525), v3(0, 0, 0.285), 0.0128, 0.0113, 5, PITCH_SHAFT);
    b.setMat(.steel);
    b.addCylinder(v3(0, 0, 0.285), v3(0, 0, 0.39), 0.0255, 0.001, 5, HEAT_IRON);
    b.setMat(.flame);
    b.setAnimY(0);
    b.addBlob(v3(0, 0, 0.243), v3(0.030, 0.030, 0.055), 3, 9, propart.COAL);
    b.addBlob(v3(0, 0, 0.207), v3(0.020, 0.020, 0.038), 3, 8, propart.FLAME_CORE);
    var t: i32 = 0;
    while (t < FIRE_TONGUES) : (t += 1) {
        const a = rng.angle();
        const off = rng.range(0.004, 0.026);
        const len = rng.range(0.085, 0.230);
        const w = rng.range(0.014, 0.026);
        const splay = rng.range(0.004, 0.020);
        const x0 = mathx.cosf(a) * off;
        const y0 = mathx.sinf(a) * off;
        const z0 = 0.255 - rng.range(0, 0.03);
        const mx = x0 + mathx.cosf(a) * splay;
        const my = y0 + mathx.sinf(a) * splay;
        b.addCapsule(v3(x0, y0, z0), v3(mx, my, z0 - len * 0.55), w, w * 0.80, 7, if (t == 0) propart.FLAME_MID else if (rng.float() < 0.55) propart.FLAME_MID else propart.FLAME_TIP);
        b.addCapsule(
            v3(mx, my, z0 - len * 0.52),
            v3(mx + mathx.cosf(a) * splay * 1.6 + rng.signed() * 0.008, my + mathx.sinf(a) * splay * 1.6 + rng.signed() * 0.008, z0 - len),
            w * 0.78,
            w * 0.22,
            6,
            propart.FLAME_TIP,
        );
    }
    b.setMat(.cloth);
    b.addBox(v3(0, 0.0285, -0.2925), v3(0.0012, 0, 0), v3(0, 0.045, 0), v3(0, 0, 0.075), FLETCH_CHAR);
    b.addBox(v3(0.0255, -0.0173, -0.2925), v3(0.0012, 0, 0), v3(0.039, -0.0255, 0), v3(0, 0, 0.075), FLETCH_CHAR);
    b.addBox(v3(-0.0255, -0.0173, -0.2925), v3(0.0012, 0, 0), v3(-0.039, -0.0255, 0), v3(0, 0, 0.075), FLETCH_CHAR);
    return b.toModel(shader);
}

test "kite AI: too close backs off, too far closes, in-band shoots when reloaded and STRAFES when not" {
    try std.testing.expectEqual(Choice.hold_ground, classify(AGGRO_R + 1, true));
    try std.testing.expectEqual(Choice.back_off, classify(RANGE_MIN - 1, true));
    try std.testing.expectEqual(Choice.close_in, classify(RANGE_MAX + 1, true));
    try std.testing.expectEqual(Choice.shoot, classify((RANGE_MIN + RANGE_MAX) * 0.5, true));
    try std.testing.expectEqual(Choice.strafe, classify((RANGE_MIN + RANGE_MAX) * 0.5, false));
}

test "RELOADING, HE DRIFTS SIDEWAYS AT HIS RANGE — the bearing sweeps while the distance holds" {
    var a = Archer.spawn(mathx.ground(0, 0), 0, 1.0, 0.3);
    a.leash.provoke();
    a.reloadCd = RELOAD_CD;
    a.backstepCd = BACKSTEP_CD;
    const hero = mathx.ground(0, 13.0);
    const d0 = mathx.distXZ(a.pos, hero);
    const b0 = mathx.headingXZ(mathx.dirXZ(hero, a.pos));
    var swept: f32 = 0;
    var was = b0;
    var t: f32 = 0;
    while (t < 0.7) : (t += 1.0 / 60.0) {
        _ = a.update(1.0 / 60.0, hero, 500.0, .{});
        const now = mathx.headingXZ(mathx.dirXZ(hero, a.pos));
        swept += @abs(mathx.wrapPi(now - was));
        was = now;
    }
    std.debug.print("\n  archer reload drift: bearing swept {d:.0} deg, range {d:.1} -> {d:.1} m\n", .{ mathx.degrees(swept), d0, mathx.distXZ(a.pos, hero) });
    try std.testing.expectEqual(State.reposition, a.state);
    try std.testing.expect(swept > mathx.radians(4.0));
    try std.testing.expectApproxEqAbs(d0, mathx.distXZ(a.pos, hero), 1.0);
}

test "range band is ordered and sits inside aggro" {
    try std.testing.expect(RANGE_MIN < RANGE_MAX and RANGE_MAX < AGGRO_R);
}

test "the backstep fires only when crowded, off cooldown, interruptible — and NOT while rooted" {
    try std.testing.expect(wantsBackstep(BACKSTEP_R - 0.5, 0, .draw, false));
    try std.testing.expect(wantsBackstep(BACKSTEP_R - 0.5, 0, .reposition, false));
    try std.testing.expect(!wantsBackstep(BACKSTEP_R + 0.5, 0, .draw, false));
    try std.testing.expect(!wantsBackstep(BACKSTEP_R - 0.5, 3.0, .draw, false));
    try std.testing.expect(!wantsBackstep(0.5, 0, .loose, false));
    try std.testing.expect(!wantsBackstep(0.5, 0, .stunheavy, false)); // staggered: it cannot
    try std.testing.expect(!wantsBackstep(0.5, 0, .dead, false));
    try std.testing.expect(!wantsBackstep(0.5, 0, .backstep, false));
    try std.testing.expect(!wantsBackstep(BACKSTEP_R - 0.5, 0, .draw, true));
    try std.testing.expect(!wantsBackstep(BACKSTEP_R - 0.5, 0, .reposition, true));
}

test "THE BUTT IS THE LEAP'S UNDERSTUDY: it covers the leap's cooldown, and a ROOT is no objection" {
    try std.testing.expect(BUTT_CD < BACKSTEP_CD * 0.5);
    try std.testing.expect(BUTT_R < BACKSTEP_R);
    try std.testing.expect(BUTT_WIND > foe.TELL_MIN);
    try std.testing.expect(BUTT_SHOVE < BACKSTEP_DIST * 0.6);
    try std.testing.expect(wantsButt(BUTT_R - 0.2, SCALE, 0, .draw));
    try std.testing.expect(!wantsButt(BUTT_R + 0.2, SCALE, 0, .draw));
    try std.testing.expect(!wantsButt(BUTT_R - 0.2, SCALE, 1.0, .draw));
    for ([_]State{ .loose, .backstep, .buttwind, .butt, .stunlight, .stunheavy, .dead }) |s| {
        try std.testing.expect(!wantsButt(0.4, SCALE, 0, s));
    }
    var a = Archer.spawn(mathx.zero3, 0, 1.0, 0.3);
    _ = a.update(1.0 / 60.0, v3(0, 0, 1.0), 500.0, .{});
    try std.testing.expectEqual(State.backstep, a.state);

    var b = Archer.spawn(mathx.zero3, 0, 1.0, 0.3);
    b.backstepCd = BACKSTEP_CD;
    _ = b.update(1.0 / 60.0, v3(0, 0, 1.0), 500.0, .{});
    try std.testing.expectEqual(State.buttwind, b.state);

    var c = Archer.spawn(mathx.zero3, 0, 1.0, 0.3);
    c.root.grab();
    _ = c.update(1.0 / 60.0, v3(0, 0, 1.0), 500.0, .{});
    try std.testing.expectEqual(State.buttwind, c.state);
    try std.testing.expect(!c.airborne());
}

test "A PARRIED JAB IS DROPPED AND PAID FOR — and there is a window to catch it in at all" {
    var a = Archer.spawn(mathx.zero3, 0, 1.0, 0.3);
    a.enterButt();
    a.t = BUTT_WIND + BUTT_STRIKE * BUTT_IMPACT_K - foe.PARRY_LEAD * 0.5;
    try std.testing.expect(a.parryable() != null);
    a.t = BUTT_WIND + BUTT_STRIKE * BUTT_IMPACT_K + 0.01;
    try std.testing.expect(a.parryable() == null); // …too late
    a.t = 0.0;
    try std.testing.expect(a.parryable() == null); // …too early

    a.t = BUTT_WIND + BUTT_STRIKE * BUTT_IMPACT_K - foe.PARRY_LEAD * 0.5;
    a.parry = .{ .live = true, .at = mathx.ground(0, 1.0), .facing = std.math.pi, .arc = combat.GUARD_ARC };
    a.takeParry(a.bowEdge());
    try std.testing.expect(!a.parried and a.parry.pending != null);
    a.enterButt();
    for (0..90) |_| {
        _ = a.update(1.0 / 60.0, a.parry.at, 200, .{});
        try std.testing.expect(a.heroHit == null);
        if (a.parried) break;
    }
    try std.testing.expect(a.parried);
    try std.testing.expect(a.state == .stunlight or a.state == .stunheavy);
    try std.testing.expect(a.buttCd > 0);
    a.state = .butt;
    a.t = BUTT_WIND;
    a.tryButt(mathx.ground(0, 0.8), a.bowEdge());
    try std.testing.expect(a.heroHit == null);
}

test "THE BUTT LANDS ONCE, IN FRONT, AND ONLY AFTER THE TELL" {
    const at = v3(0, 0, 1.1);
    var a = Archer.spawn(mathx.zero3, 0, 1.0, 0.3);
    a.backstepCd = BACKSTEP_CD;
    var lands: u32 = 0;
    var duringWind: u32 = 0;
    var t: f32 = 0;
    while (t < BUTT_WIND + BUTT_STRIKE + RECOVER_DUR) : (t += 1.0 / 60.0) {
        const wound = a.state == .buttwind;
        _ = a.update(1.0 / 60.0, at, 500.0, .{});
        if (a.heroHit != null) {
            lands += 1;
            if (wound) duringWind += 1;
        }
    }
    try std.testing.expectEqual(@as(u32, 1), lands);
    try std.testing.expectEqual(@as(u32, 0), duringWind);

    var b = Archer.spawn(mathx.zero3, 0, 1.0, 0.3);
    b.backstepCd = BACKSTEP_CD;
    b.facing = std.math.pi;
    b.enterButt();
    b.enter(.butt);
    b.tryButt(at, b.bowEdge());
    try std.testing.expect(b.heroHit == null);
    var c = Archer.spawn(mathx.zero3, 0, 1.0, 0.3);
    c.backstepCd = BACKSTEP_CD;
    c.facing = 0;
    c.enterButt();
    c.enter(.butt);
    t = 0;
    while (t < BUTT_STRIKE) : (t += 1.0 / 60.0) _ = c.update(1.0 / 60.0, at, 500.0, .{});
    try std.testing.expectApproxEqAbs(BUTT_STEP * c.scale, c.pos.z, 0.02);
}

test "THE GRIP TAKES THE PANIC LEAP, and gives it straight back when it lets go" {
    var a = Archer.spawn(mathx.zero3, 0, 1, 0.3);
    a.root.grab();
    var t: f32 = 0;
    while (t < combat.ROOT_HOLD * 0.9) : (t += 1.0 / 60.0) {
        _ = a.update(1.0 / 60.0, v3(0, 0, 1.0), 500.0, .{});
        try std.testing.expect(a.state != .backstep);
        try std.testing.expect(!a.airborne());
    }
    a.root.release();
    var leapt = false;
    t = 0;
    while (t < 0.5) : (t += 1.0 / 60.0) {
        _ = a.update(1.0 / 60.0, v3(0, 0, 1.0), 500.0, .{});
        if (a.state == .backstep) leapt = true;
    }
    try std.testing.expect(leapt);
}

test "the leap clears sword reach, lands where its curve says, and never overshoots" {
    try std.testing.expect(BACKSTEP_R + BACKSTEP_DIST > RANGE_MIN);
    try std.testing.expectApproxEqAbs(@as(f32, 0), leapTravel(0), 1e-5);
    try std.testing.expectApproxEqAbs(BACKSTEP_DIST, leapTravel(BACKSTEP_GATHER + BACKSTEP_FLIGHT), 1e-4);
    var prev: f32 = -1;
    var t: f32 = 0;
    while (t <= BACKSTEP_GATHER + BACKSTEP_FLIGHT + BACKSTEP_LAND) : (t += 0.01) {
        const d = leapTravel(t);
        try std.testing.expect(d >= prev - 1e-5 and d <= BACKSTEP_DIST + 1e-4);
        prev = d;
    }
    try std.testing.expect(BACKSTEP_CD > 4.0 * (BACKSTEP_GATHER + BACKSTEP_FLIGHT + BACKSTEP_LAND));
}

test "an arrow in flight lays a trail, and a pooled one never inherits the last shot's" {
    const dt: f32 = 1.0 / 60.0;
    var a = launchArrow(v3(0, 1.4, 0), v3(0, 1.0, 14.0));
    for (a.trailAge) |g| try std.testing.expect(g >= TRAIL_LIFE);
    var i: u32 = 0;
    while (i < 6) : (i += 1) stepArrow(&a, v3(0, 0, 14.0), 1.0, 0, false, &.{}, dt);
    try std.testing.expectApproxEqAbs(@as(f32, 0), a.trailAge[a.trailHead], 1e-6);
    var live: u32 = 0;
    for (a.trailAge) |g| {
        if (g < TRAIL_LIFE) live += 1;
    }
    try std.testing.expectEqual(@as(u32, 6), live);
    const newest = a.trail[a.trailHead];
    const prev = a.trail[(a.trailHead + TRAIL_N - 1) % TRAIL_N];
    try std.testing.expect(mathx.lenV(mathx.subV(newest, prev)) > 0.05);
    try std.testing.expect(newest.z > prev.z);

    a.stuck = true;
    const headAtStick = a.trailHead;
    stepArrow(&a, v3(0, 0, 14.0), 1.0, 0, false, &.{}, dt);
    try std.testing.expectEqual(headAtStick, a.trailHead);
}

test "arrows thunk into cover instead of piercing it; tall shots clear a LOW blocker" {
    var low = collision.circle(0, 5.0, 0.8);
    low.h = 0.9;
    var tall = low;
    tall.h = 5.0;
    const dt: f32 = 1.0 / 60.0;

    var blocked = launchArrow(v3(0, 1.3, 0), v3(0, 1.0, 12.0));
    var i: u32 = 0;
    while (i < 120 and !blocked.stuck) : (i += 1)
        stepArrow(&blocked, v3(0, 0, 12.0), 1.0, 0, false, &.{tall}, dt);
    try std.testing.expect(blocked.stuck and !blocked.hit);
    try std.testing.expect(blocked.pos.z < 5.5);

    var over = launchArrow(v3(0, 1.3, 0), v3(0, 1.0, 12.0));
    i = 0;
    while (i < 240 and !over.stuck) : (i += 1)
        stepArrow(&over, v3(0, 0, 12.0), 1.0, 0, false, &.{low}, dt);
    try std.testing.expect(over.stuck and over.pos.z > 5.5);
}

test "NOT EVERY SHOT LEAVES A BODY — wood sticks and stays, rock and light are gone the frame they land" {
    const dt: f32 = 1.0 / 60.0;
    var wood = launchShaft(v3(0, 3.0, 0), v3(0, 0, 6), 14.0, .{}, false, .arrow);
    var i: u32 = 0;
    while (i < 600 and !wood.stuck) : (i += 1) _ = stepShaft(&wood, 0, &.{}, dt);
    try std.testing.expect(wood.stuck and wood.live);
    _ = stepShaft(&wood, 0, &.{}, dt);
    try std.testing.expect(wood.live);
    inline for (.{ Shot.spark, Shot.crock, Shot.bolt, Shot.clump }) |kind| {
        var s = launchShaft(v3(0, 3.0, 0), v3(0, 0, 6), 14.0, .{}, false, kind);
        i = 0;
        while (i < 900 and !s.stuck) : (i += 1) _ = stepShaft(&s, 0, &.{}, dt);
        try std.testing.expect(s.stuck);
        _ = stepShaft(&s, 0, &.{}, dt);
        try std.testing.expect(!s.live);
    }
}

test "A SHAFT LOOSED AT THE SKY IS GONE, not planted in mid-air" {
    const dt: f32 = 1.0 / 60.0;
    var up = launchShaft(v3(0, 1.3, 0), v3(0, 400, 20), 40.0, .{ .dmg = 1 }, false, .arrow);
    var i: u32 = 0;
    while (i < 600 and up.live) : (i += 1) _ = stepShaft(&up, 0, &.{}, dt);
    try std.testing.expect(!up.live);
    try std.testing.expect(!up.stuck);
    try std.testing.expect(up.pos.y > 5.0);
    var down = launchShaft(v3(0, 6.0, 0), v3(0, 0, 8), 20.0, .{ .dmg = 1 }, false, .arrow);
    i = 0;
    while (i < 600 and !down.stuck) : (i += 1) _ = stepShaft(&down, 0, &.{}, dt);
    try std.testing.expect(down.stuck and down.live);
    try std.testing.expectApproxEqAbs(GROUND_BITE, down.pos.y, 1e-4);
}

test "a shot that is aimed at a standing hero HITS him, at every range and either weight" {
    const dt: f32 = 1.0 / 60.0;
    const heroY: f32 = 1.0;
    for ([_]f32{ 3, 8, 14, 20 }) |range| {
        const hero = v3(0, 0, range);
        const aim = v3(0, heroY, range);
        for ([_]f32{ 1.4, 2.1, 0.4 }) |fromY| {
            var shaft = launchArrow(v3(0, fromY, 0), aim);
            var clump = launchShaft(v3(0, fromY, 0), aim, 11.0, .{ .dmg = 7 }, true, .clump);
            var i: u32 = 0;
            while (i < 600 and !shaft.stuck) : (i += 1) stepArrow(&shaft, hero, heroY, 0, false, &.{}, dt);
            i = 0;
            while (i < 600 and !clump.stuck) : (i += 1) stepArrow(&clump, hero, heroY, 0, false, &.{}, dt);
            try std.testing.expect(shaft.hit);
            try std.testing.expect(clump.hit);
        }
    }
}

test "COVER IS SAMPLED BY LENGTH, so a fast shaft cannot tunnel a thin post" {
    var post = [_]collision.Solid{collision.circle(-0.5, 0, 0.09)};
    post[0].h = 4.0;
    const prev = v3(-1, 1, 0);
    const to = v3(1, 1, 0);
    const c = coverHit(prev, to, &post);
    try std.testing.expect(c != null);
    try std.testing.expectEqual(collision.Surface.stone, c.?.surf);
    try std.testing.expect(c.?.at.x > -0.7 and c.?.at.x < -0.35);
    try std.testing.expect(collision.blockerAt(mathx.lerpV(prev, to, 0.5), ARROW_COVER_MARGIN, &post) == null);
    try std.testing.expect(collision.blockerAt(to, ARROW_COVER_MARGIN, &post) == null);
    try std.testing.expect(coverHit(v3(-1, 5.0, 0), v3(1, 5.0, 0), &post) == null);
    try std.testing.expect(coverHit(prev, prev, &post) == null);
}

test "a FLAT launch adds no loft, so a reticle-aimed shaft goes where the reticle is" {
    const from = v3(0, 1.5, 0);
    const far = v3(0, 1.5, 60);
    const flat = launchShaft(from, far, 40.0, .{}, false, .arrow);
    try std.testing.expectApproxEqAbs(@as(f32, 0), flat.vel.y, 1e-5);
    const lofted = launchShaft(from, far, 40.0, .{}, true, .arrow);
    try std.testing.expect(lofted.vel.y > 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 40), mathx.lenXZ(flat.vel), 1e-4);
    try std.testing.expectApproxEqAbs(mathx.lenXZ(flat.vel), mathx.lenXZ(lofted.vel), 1e-4);
    try std.testing.expectEqual(ARROW_HIT.dmg, launchArrow(from, far).blow.dmg);
    try std.testing.expectEqual(@as(f32, 9), launchShaft(from, far, 11.0, .{ .dmg = 9 }, true, .clump).blow.dmg);
    const pitched = launchShaft(from, far, 40.0, .{}, true, .firearrow);
    try std.testing.expectApproxEqAbs(lofted.vel.y, pitched.vel.y, 1e-5);
    try std.testing.expectApproxEqAbs(dropOf(.arrow), dropOf(.firearrow), 1e-6);
}

test "the CLUMP LOBS and the shaft does not — the arc is the slinger's tell" {
    const dt: f32 = 1.0 / 60.0;
    const aim = v3(0, 1.0, 14.0);
    var shaft = launchArrow(v3(0, 1.4, 0), aim);
    var clump = launchShaft(v3(0, 1.4, 0), aim, 11.0, .{ .dmg = 7 }, true, .clump);
    var peakShaft: f32 = 0;
    var peakClump: f32 = 0;
    var i: u32 = 0;
    while (i < 600 and !shaft.stuck) : (i += 1) {
        stepArrow(&shaft, v3(0, 0, 14.0), 1.0, 0, false, &.{}, dt);
        peakShaft = @max(peakShaft, shaft.pos.y - 1.4);
    }
    i = 0;
    while (i < 600 and !clump.stuck) : (i += 1) {
        stepArrow(&clump, v3(0, 0, 14.0), 1.0, 0, false, &.{}, dt);
        peakClump = @max(peakClump, clump.pos.y - 1.4);
    }
    try std.testing.expect(peakClump > peakShaft * 2.0);
}

test "a SIDESTEP beats an arrow: the homing is a launch nudge, not a lock" {
    const dt: f32 = 1.0 / 60.0;
    var shot = launchArrow(v3(0, 1.3, 0), v3(0, 1.0, 12.0));
    const dodged = v3(2.6, 0, 12.0);
    var i: u32 = 0;
    while (i < 300 and !shot.stuck) : (i += 1) stepArrow(&shot, dodged, 1.0, 0, false, &.{}, dt);
    try std.testing.expect(shot.stuck and !shot.hit);
    try std.testing.expect(shot.pos.x < 1.6);

    var lead = launchArrow(v3(0, 1.3, 0), v3(0, 1.0, 12.0));
    i = 0;
    while (i < 300 and !lead.stuck) : (i += 1) stepArrow(&lead, v3(0.5, 0, 12.0), 1.0, 0, false, &.{}, dt);
    try std.testing.expect(lead.hit);
}

test "A FIREBALL BOUNCES, AND EACH ARC IS SHORTER THAN THE ONE BEFORE IT" {
    const dt: f32 = 1.0 / 60.0;
    const speed: f32 = 8.0;
    var a = launchShaft(v3(0, 1.15, 0), v3(0, 1.0, 11.0), speed, .{}, true, .emberball);

    var touches = [_]f32{0} ** 8;
    var n: usize = 0;
    var i: usize = 0;
    while (i < 900 and !a.stuck) : (i += 1) {
        _ = stepShaft(&a, 0, &.{}, dt);
        if (a.bounced) {
            a.bounced = false;
            if (n < touches.len) {
                touches[n] = a.pos.z;
                n += 1;
            }
        }
    }
    std.debug.print("\n  fireball: {d} touches at {d:.1} {d:.1} {d:.1}, rests at {d:.1} m\n", .{ n, touches[0], touches[1], touches[2], a.pos.z });
    try std.testing.expect(n >= 2 and n <= bouncesOf(.emberball));
    try std.testing.expect(a.stuck);

    try std.testing.expect(touches[0] < 11.0 * 0.85);
    try std.testing.expect(touches[0] > 11.0 * EMBER_LOFT * 0.7);
    try std.testing.expect(a.pos.z > touches[0] + 2.0);
    var prev = touches[0];
    var span = touches[0];
    var k: usize = 1;
    while (k < n) : (k += 1) {
        const gap = touches[k] - prev;
        try std.testing.expect(gap > 0 and gap < span);
        span = gap;
        prev = touches[k];
    }
    std.debug.print("\n  fireball: aimed 11.00 m, touches at", .{});
    for (touches[0..n]) |z| std.debug.print(" {d:.2}", .{z});
    std.debug.print(", rests at {d:.2} m\n", .{a.pos.z});
}

test "AND NOTHING ELSE IN THE POOL GAINED A BOUNCE — a shaft still plants where it first lands" {
    const dt: f32 = 1.0 / 60.0;
    var a = launchShaft(v3(0, 1.3, 0), v3(0, 1.0, 14.0), ARROW_SPEED, .{}, true, .arrow);
    var i: usize = 0;
    while (i < 900 and !a.stuck) : (i += 1) {
        _ = stepShaft(&a, 0, &.{}, dt);
        try std.testing.expect(!a.bounced);
    }
    try std.testing.expect(a.stuck);
    try std.testing.expectEqual(@as(u8, 0), a.bounces);
}

test "archer draws the string with the fingers, flexes the limbs and rebounds after release" {
    var a = Archer.spawn(mathx.zero3, 0, 1, 0.37);
    a.reloadCd = 0;
    var drawn: f32 = 2;
    var rebound: f32 = 0;
    var contact: usize = 0;
    for (0..240) |_| {
        _ = a.update(1.0 / 120.0, v3(0, 0, 12), 200, .{});
        const tips = a.bowEdge();
        const span = mathx.lenV(mathx.subV(tips[0], tips[1])) / ((TIP_UP + TIP_DN) * a.scale);
        if (a.nockVis) {
            try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(a.xf[WRL], FIST_L), a.nockWorld())) < 0.001);
            drawn = @min(drawn, span);
            contact += 1;
        } else if (a.looseFired) rebound = @max(rebound, span);
    }
    try std.testing.expect(contact > 20 and drawn < 0.95 and rebound > 1.005);
}

test "archer release keeps its arrow until the projectile takes over" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        var a = Archer.spawn(mathx.zero3, 0, 1, 0.37);
        const target = v3(0, 0, 12);
        a.reloadCd = 0;
        var seen = false;
        var fired = false;
        for (0..400) |_| {
            const visible = a.nockVis;
            if (a.update(1 / hz, target, 200, .{})) {
                try std.testing.expect(visible);
                try std.testing.expect(!a.nockVis);
                const arrow = launchArrow(a.nockWorld(), mathx.addV(target, v3(0, HERO_CENTER_Y, 0)));
                const axis = mathx.normV(mathx.subV(foe.markOn(a.nockXf, v3(0, 0, 1)), a.nockWorld()));
                try std.testing.expect(mathx.dotV(axis, mathx.normV(arrow.vel)) > 0.999);
                fired = true;
                break;
            }
            seen = seen or a.nockVis;
            if (seen) try std.testing.expect(a.nockVis);
        }
        try std.testing.expect(fired);
    }
}

test "A BLOW ON THE LOOSE FRAME KEEPS THE ARROW ON THE STRING — the shot is let go after the blade is billed" {
    for ([_]bool{ false, true }) |struck| {
        var a = Archer.spawn(mathx.zero3, 0, 1, 0.37);
        a.enter(.loose);
        const blade: foe.Blade = if (struck) foe.shaftThrough(a.centerWorld(), .{ .dmg = 40 }) else .{};
        try std.testing.expectEqual(!struck, a.update(1.0 / 60.0, v3(0, 0, 12), 200, blade));
        try std.testing.expectEqual(struck, a.staggered());
    }
}

test "archer aim keeps bone lengths and the shaft aligned across body sizes and elevations" {
    for ([_]f32{ 0.5, 1, 1.8 }) |size| {
        for ([_]f32{ 8, 12, 20 }) |range| {
            for ([_]f32{ -1, 0, 2 }) |height| {
                var a = Archer.spawn(mathx.zero3, 0.7, size, 0.37);
                a.state = .hold;
                a.armT = 1;
                a.drawAmt = 1;
                a.aimAt = mathx.scaleV(mathx.headingDir(a.facing), range);
                a.aimAt.y = height;
                a.pose();
                const arrow = launchArrow(a.nockWorld(), a.aimAt);
                const axis = mathx.normV(mathx.subV(foe.markOn(a.nockXf, v3(0, 0, 1)), a.nockWorld()));
                const dot = mathx.dotV(axis, mathx.normV(arrow.vel));
                try std.testing.expect(dot > 0.995);
                for ([_][3]usize{ .{ SHR, ELR, WRR }, .{ SHL, ELL, WRL } }) |arm| {
                    const upper = mathx.lenV(mathx.subV(foe.markOn(a.xf[arm[1]], mathx.zero3), foe.markOn(a.xf[arm[0]], mathx.zero3)));
                    const fore = mathx.lenV(mathx.subV(foe.markOn(a.xf[arm[2]], mathx.zero3), foe.markOn(a.xf[arm[1]], mathx.zero3)));
                    try std.testing.expectApproxEqAbs(SEG_UPARM * H * a.scale, upper, 0.001);
                    try std.testing.expectApproxEqAbs(SEG_FOREARM * H * a.scale, fore, 0.001);
                }
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(a.xf[WRL], FIST_L), a.nockWorld())) < 0.001);
            }
        }
    }
}

test "archer jab only damages swept wood and a parry wins its impact frame" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]rl.Vector3{ v3(0, 0, 1.1), v3(0, 0, 2.3), v3(0, 3, 1.1), v3(1.7, 0, 1.1) }, 0..) |at, case| {
            var a = Archer.spawn(mathx.zero3, 0, 1, 0.37);
            a.backstepCd = 10;
            a.enterButt();
            var hits: usize = 0;
            var clock: f32 = 0;
            while (clock < 1) : (clock += 1 / hz) {
                const old = a.bowEdge();
                const target = if (a.state == .buttwind) v3(0, 0, 1.1) else at;
                _ = a.update(1 / hz, target, 200, .{});
                if (a.heroHit != null) {
                    hits += 1;
                    try std.testing.expect(foe.weaponReaches(old, a.bowEdge(), target, foe.hurtReach(BOW_EDGE_R, a.scale)));
                }
            }
            try std.testing.expectEqual(@as(usize, if (case == 0) 1 else 0), hits);
        }
    }
    var a = Archer.spawn(mathx.zero3, 0, 1, 0.37);
    a.backstepCd = 10;
    a.enterButt();
    a.state = .butt;
    a.t = BUTT_STRIKE * BUTT_IMPACT_K - 1.0 / 60.0;
    a.parry = .{ .live = true, .at = v3(0, 0, 1.1), .facing = std.math.pi, .arc = combat.GUARD_ARC };
    _ = a.update(1.0 / 60.0, a.parry.at, 200, .{});
    try std.testing.expect(a.parried);
    try std.testing.expect(a.heroHit == null);
}
test "archer landing supports its pelvis without inverted knees or buried soles" {
    for ([_]f32{ 0.5, 1, 1.8 }) |size| {
        var a = Archer.spawn(mathx.zero3, 0, size, 0.37);
        a.state = .backstep;
        for (0..101) |frame| {
            a.t = BACKSTEP_GATHER + (BACKSTEP_FLIGHT + BACKSTEP_LAND) * @as(f32, @floatFromInt(frame)) / 100;
            a.hop = BACKSTEP_RISE * mathx.sinf(leapU(a.t) * std.math.pi);
            a.pose();
            for ([_][3]usize{ .{ HIPL, KNEEL, ANKL }, .{ HIPR, KNEER, ANKR } }, solePatches) |leg, sole| {
                const shin = foe.markOn(mul(a.xf[leg[2]], rl.math.matrixInvert(a.xf[leg[1]])), mathx.zero3);
                try std.testing.expect(shin.y < 0);
                const ank = foe.markOn(mul(a.xf[leg[2]], rl.math.matrixInvert(a.xf[leg[0]])), mathx.zero3);
                try std.testing.expect(ank.z <= 0.002);
                if (a.t >= BACKSTEP_GATHER + BACKSTEP_FLIGHT) {
                    for ([_]f32{ -sole.halfW, sole.halfW }) |x| {
                        for ([_]f32{ -sole.heel, sole.toe }) |z| {
                            const point = foe.markOn(a.xf[sole.bone], v3(x, -sole.drop, z));
                            try std.testing.expect(point.y > -0.015 * a.scale);
                        }
                    }
                }
            }
        }
    }
}
