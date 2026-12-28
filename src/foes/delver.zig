const alongBone = foe.alongBone;
const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const anim = @import("../core/anim.zig");
const combat = @import("../play/combat.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");
const sfx = @import("../core/audio.zig");
const heromod = @import("../play/hero.zig");
const archermod = @import("archer.zig");

const v3 = mathx.v3;
const rgba = mathx.rgba;
const Builder = gfx.Builder;

const rx = mathx.rx;
const ry = mathx.ry;
const rz = mathx.rz;
const tr = mathx.tr;
const mul = mathx.mul;
const mul3 = mathx.mul3;
const scaleM = mathx.scaleM;
const lerpF = mathx.lerpF;

const HIDE = rgba(8, 8, 11, 255);
const HIDE_LO = rgba(12, 11, 15, 255);
const PLATE = rgba(17, 16, 21, 255);
const CLAW = rgba(44, 40, 32, 255);
const CLAW_LT = rgba(96, 88, 70, 255);
const SNOUT = rgba(20, 17, 14, 255);
const EYE = rgba(70, 66, 54, 255);
const SOIL = rgba(24, 19, 14, 255);
const SOIL_DK = rgba(15, 12, 9, 255);
const CLOD = rgba(148, 120, 84, 220);
const CLOD_DK = rgba(106, 84, 58, 210);
const CLOD_DRY = rgba(84, 68, 48, 180);
const CLOD_DRAG: f32 = 1.5;

pub const H: f32 = 1.55;

pub var AGGRO_R: f32 = 14.0;
const HOME_R: f32 = 2.5;

const BODY_R: f32 = 0.62;
const HURT_R: f32 = 0.95;
const CENTER_F: f32 = 0.42;
const BODY_HALF: f32 = 0.80;

const HP_MAX: f32 = 118.0;
const POISE_MAX: f32 = 26.0;
const STANCE_MAX: f32 = 58.0;
const RESISTS = combat.resists(.{ .fire = 20, .cold = -30, .lightning = -40 });
pub var SOULS: u32 = 155;

const CLAW_HIT_BANK = combat.Hit{ .dmg = 15, .poise = 20, .stance = 6 };
pub var CLAW_HIT = CLAW_HIT_BANK;
const BURST_HIT_BANK = combat.Hit{ .dmg = 28, .poise = 42, .stance = 18 };
pub var BURST_HIT = BURST_HIT_BANK;
pub const BURST_R: f32 = 1.9;

const WALK_SPEED: f32 = 2.2;
const CHASE_SPEED: f32 = 3.9;
const TURN_RATE: f32 = 4.2;
/// MEASURED, not argued: a test walks the stroke frame by frame and brackets it, which caught a first pass declaring 2.9 m off a limb that arrived at 1.19.
const CLAW_REACH: f32 = 2.02;
const CLAW_SWEEP_R: f32 = 0.34;
/// WHAT A BAND PROMISES IS THAT THE ARC CROSSES HIM, NOT HOW FAR THE TIP GETS: `CLAW_REACH + CLAW_SWEEP_R` is the tip's RADIAL reach, achieved out to the SIDE, so at 2.09 the outer fifth of the trigger band could not land by construction.
const CLAW_BAND: f32 = 1.65;
const CLAW_KEEP: f32 = CLAW_BAND - 0.5;
/// `foe.triggerBand`'s law: the arc is the rig's, so it scales. Held at the authored metre the stand-off lands outside the band at `wf.FOE_SCALE_LO`.
const CLAW_KEEP_SHARE: f32 = CLAW_KEEP / CLAW_BAND;
fn clawBand(scale: f32) f32 {
    return foe.triggerBand(CLAW_BAND, 1.0, scale);
}
fn clawKeep(scale: f32) f32 {
    return clawBand(scale) * CLAW_KEEP_SHARE;
}
pub const CLAW_WIND: f32 = 0.48;
const CLAW_STRIKE: f32 = 0.20;
const CLAW_RECOVER: f32 = 0.40;
const CLAW_CD: f32 = 1.05;

pub const DIVE_WIND: f32 = 0.62;
const DIVE_DUR: f32 = 0.42;
const UNDER_MIN: f32 = 2.6;
const UNDER_MAX: f32 = 7.0;
const UNDER_SPEED: f32 = 4.8;
const UNDER_TURN: f32 = 2.6;
pub const UNDER_DEPTH: f32 = 2.6;
const SURGE_LOCK_R: f32 = 1.0;
const MOUND_TRAVEL_R: f32 = 1.05;
const MOUND_TRAVEL_H: f32 = 0.28;

const MOUND_SWELL_R: f32 = MOUND_TRAVEL_R;
const MOUND_SWELL_H: f32 = MOUND_TRAVEL_H;
const SURGE_SPRAY_0: f32 = 14.0;
const SURGE_SPRAY_1: f32 = 190.0;
const SURGE_SPRAY_CURVE: f32 = 2.4;
const SURGE_SPRAY_LIFT: f32 = 2.6;
pub const SURGE_DUR: f32 = 1.15;
pub const BURST_RISE: f32 = 0.28;
const BURST_RECOVER: f32 = 0.95;
const DIVE_CD: f32 = 6.5;
/// **A RETRIGGER, NOT A LOOP** (raylib cannot loop a synthesized take), and the voice is cut a hair longer than this so consecutive ones overlap.
pub const CHURN_EVERY: f32 = 0.72;
/// The stride the limb phase is measured in — one number, read by the surface walk and the swim under it.
const STRIDE: f32 = 0.92;

comptime {
    // **`depth` IS IN SCALE-1 METRES** and `ride()` multiplies it (`-depth * scale`), so every term here is the same multiple of `scale`. Scaling `depth` at its writers to "fix" that double-scales the burrow and surfaces a small delver.
    std.debug.assert(UNDER_DEPTH - CENTER_F * H - HURT_R > 0.8);
    std.debug.assert(SURGE_DUR > DIVE_WIND and DIVE_WIND >= foe.TELL_MIN and CLAW_WIND >= foe.TELL_MIN);
    // He starts at the CENTRE, so he must clear the radius plus his own footprint. A RUN and a ROLL do it; a WALK covers 1.96 m of the 2.26 and is deliberately not enough.
    std.debug.assert(SURGE_DUR * heromod.RUN_SPEED_BANK > BURST_R + foe.HERO_R);
    std.debug.assert(SURGE_DUR > 0.70 + 0.30);
}

const PLOUGH_HIT_BANK = combat.Hit{ .dmg = 20, .poise = 30, .stance = 12 };
pub var PLOUGH_HIT = PLOUGH_HIT_BANK;
pub const PLOUGH_R: f32 = 1.15;
pub const PLOUGH_WIND: f32 = 0.55;
const PLOUGH_DUR: f32 = 0.85;
const PLOUGH_SPEED: f32 = 9.2;
const PLOUGH_R_MIN: f32 = 3.0;
const PLOUGH_R_MAX: f32 = PLOUGH_SPEED * PLOUGH_DUR * 0.8;
const PLOUGH_ARC: f32 = 38.0;
const MOUND_PLOUGH_R: f32 = MOUND_TRAVEL_R * 1.1;
const MOUND_PLOUGH_H: f32 = MOUND_TRAVEL_H * 1.45;
const MOUND_PLOUGH_LONG: f32 = 2.8;

pub const ROCK_MIN: f32 = 6.5;
pub const DIG_DUR: f32 = 0.95;
pub const HEAVE_DUR: f32 = 0.40;
pub const THROW_DUR: f32 = 0.32;
pub const THROW_RELEASE: f32 = 0.38;
const ROCK_RECOVER: f32 = 0.75;
pub const ROCK_CD: f32 = 16.0;
pub const ROCK_SPEED: f32 = 13.0;
pub const ROCK_SPLASH_R: f32 = 1.8;
pub const ROCK_R: f32 = 0.34;
const ROCK_HIT_BANK = combat.Hit{ .dmg = 30, .poise = 44, .stance = 14, .launch = 1.2 };
pub var ROCK_HIT = ROCK_HIT_BANK;
const STONE = rgba(72, 66, 58, 255);
const STONE_DK = rgba(44, 40, 36, 255);
const STONE_LT = rgba(98, 90, 78, 255);

comptime {
    std.debug.assert(DIG_DUR + HEAVE_DUR >= foe.TELL_MIN * 3.0);
    std.debug.assert(ROCK_MIN > CLAW_BAND * 2.0);
    std.debug.assert(ROCK_CD > DIVE_CD * 2.0);
}

const RAKE_HIT_BANK = combat.Hit{ .dmg = 12, .poise = 16, .stance = 5 };
pub var RAKE_HIT = RAKE_HIT_BANK;
/// LONG ENOUGH TO BE CAUGHT ON, WHICH IS WHAT SIZES IT FROM BELOW — `foe.PARRY_LEAD` brackets every wind from above.
pub const RAKE_WIND: f32 = 0.40;
const RAKE_STRIKE: f32 = 0.18;
const RAKE_CHANCE: f32 = 0.55;

comptime {
    std.debug.assert(PLOUGH_WIND >= foe.TELL_MIN and RAKE_WIND >= foe.TELL_MIN);
    std.debug.assert(RAKE_WIND < CLAW_WIND);
    std.debug.assert(foe.PARRY_LEAD < RAKE_WIND * 0.5 and foe.PARRY_LEAD < CLAW_WIND * 0.5);
    std.debug.assert(PLOUGH_R_MIN > SURGE_LOCK_R and PLOUGH_R_MAX > PLOUGH_R_MIN);
    std.debug.assert(PLOUGH_HIT_BANK.stance < BURST_HIT_BANK.stance and RAKE_HIT_BANK.stance < BURST_HIT_BANK.stance);
    std.debug.assert(RAKE_HIT_BANK.dmg < CLAW_HIT_BANK.dmg);
}

const DEATH_DUR: f32 = 1.15;
const DISS_DUR: f32 = 1.05;
const SHOVE_DECAY: f32 = 7.0;
const DISSOLVE = foe.Dissolve{ .rate = 58.0, .spread = 0.9, .rise = 0.75, .flake = CLOD };

const HIT_CHIP_LIGHT = 5;
const HIT_CHIP_HEAVY = 9;
const PLOUGH_CLODS: i32 = 18;
const HEAVE_CLODS: i32 = 21;
const BURST_CLODS: i32 = 26;

/// ARITHMETIC over the worst frame, and it is the PLOUGH'S LAST: all three clod bursts go in together, over the one mote `emitWake`/`emitSpray` share, under a heavy landing on the same frame.
const PARTS = 96;
comptime {
    std.debug.assert(PARTS >= 1 + PLOUGH_CLODS + BURST_CLODS + HEAVE_CLODS +
        foe.hitParts(HIT_CHIP_HEAVY) + foe.WOUND_PARTS);
}

const N = 19;
const BODY = 0;
const HEAD = 1;
const ARML = 2;
const ARMR = 3;
const CLAWL = 4;
const CLAWR = 5;
const HINDL = 6;
const HINDR = 7;
const TAIL = 8;
const MOUND = 9;
/// The held stone: posed between the claw tips, drawn only while `rockHeld`.
const ROCK = 10;
const CHEST = 11;
const KNEEL = 12;
const KNEER = 13;
const FOOTL = 14;
const FOOTR = 15;
const MUZZLE = 16;
const FAN_L = 17;
const FAN_R = 18;
const WAIST = v3(0, 0.34, -0.04);
const HIND_UPPER = v3(0, -0.19, -0.015);
const HIND_LOWER = v3(0, -0.17, 0.04);

const Hull = foe.Hull;
const HULLS = [_]Hull{
    .{ .bone = BODY, .center = v3(0, 0.26 * H, -0.28), .radii = v3(0.42, 0.17 * H, 0.59) },
    .{ .bone = CHEST, .center = mathx.subV(v3(0, 0.30 * H, 0.28), WAIST), .radii = v3(0.40, 0.15 * H, 0.42) },
    .{ .bone = BODY, .center = WAIST, .radii = v3(0.36, 0.23, 0.32) },
    .{ .bone = HEAD, .center = v3(0, 0, 0.04), .radii = v3(0.22, 0.16, 0.26) },
    .{ .bone = HEAD, .center = v3(0, -0.04, 0.29), .radii = v3(0.14, 0.10, 0.20) },
    .{ .bone = BODY, .center = v3(0, 0.22 * H, -0.66), .radii = v3(0.30, 0.13 * H, 0.28) },
};
const REST = [N]rl.Vector3{
    v3(0, 0, 0),
    v3(0, 0.30 * H, 0.66),
    v3(0.34, 0.26 * H, 0.34),
    v3(-0.34, 0.26 * H, 0.34),
    v3(0.12, -0.14, 0.44),
    v3(-0.12, -0.14, 0.44),
    v3(0.30, 0.21 * H, -0.48),
    v3(-0.30, 0.21 * H, -0.48),
    v3(0, 0.26 * H, -0.82),
    v3(0, 0, 0),
    v3(0, 0, 0),
    WAIST,
    HIND_UPPER,
    HIND_UPPER,
    HIND_LOWER,
    HIND_LOWER,
    v3(0, -0.02, 0.18),
    v3(0.070, -0.04, 0.216),
    v3(-0.070, -0.04, 0.216),
};

/// The far end of the middle digging claw, in the CLAW BONE'S own frame — what the stroke swings and what `parryable` hands over. MEASURED off the mesh (the ogre's club law).
const NAILS = [_][8]f32{
    .{ 0.11, -0.12, 0.50, 0.13, -0.30, 0.92, 0.056, 0.020 },
    .{ 0.00, -0.13, 0.51, 0.00, -0.33, 1.02, 0.062, 0.022 },
    .{ -0.09, -0.12, 0.49, -0.12, -0.28, 0.87, 0.050, 0.019 },
};
const CLAW_TIP = v3(NAILS[1][3], NAILS[1][4], NAILS[1][5]);
fn nailLine(side: f32, i: usize) [3]rl.Vector3 {
    const c = NAILS[i];
    return .{ v3(side * c[0], c[1], c[2]), v3(side * (c[0] + c[3]) * 0.5, (c[1] + c[4]) * 0.5 + 0.075, (c[2] + c[5]) * 0.5), v3(side * c[3], c[4], c[5]) };
}

/// DEGREES at the shoulder — the lateral half of `swing`. The shoulder sits 0.34 m off the axis and the claw rides ~1.2 m out, so this is SOLVED against the crossing: the tip must pass THROUGH the body's own forward line inside the strike window.
const SWING_YAW: f32 = 46.0;

const State = enum { idle, walk, claw, rake, recover, dig, throw, dive, under, surge, plough, burst, heave, stunlight, stunheavy, dead };

const Choice = enum { rest, wait, walk, claw, dive, dig };
fn classify(dist: f32, scale: f32, clawReady: bool, diveReady: bool, rooted: bool, rockReady: bool) Choice {
    if (dist > AGGRO_R) return .rest;
    if (diveReady and !rooted) return .dive;
    if (rockReady and dist >= ROCK_MIN) return .dig;
    if (dist <= clawBand(scale) and clawReady) return .claw;
    if (dist > clawKeep(scale)) return .walk;
    return .wait;
}

pub const Model = struct {
    mesh: [N]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "delver");
        return .{ .mesh = buildMeshes(), .mat = mat };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, d: *const Delver) void {
        const buried = d.deep();
        for (0..N) |i| {
            if (i == MOUND) {
                if (!d.mounded()) continue;
            } else if (i == ROCK) {
                if (!d.rockHeld or buried) continue;
            } else if (buried) continue;
            rl.drawMesh(self.mesh[i], self.mat, d.xf[i]);
        }
    }
};

pub const Delver = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    parry: foe.Parry = .{},
    parried: bool = false,
    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,

    state: State = .idle,
    t: f32 = 0,
    elapsed: f32 = 0,
    idleWait: f32 = 0.3,
    clawCd: f32 = 0,
    diveCd: f32 = 0,
        /// Never a rock in the first breath of a fight.
    rockCd: f32 = 5.0,
    heroLatch: bool = false,
    raked: bool = false,
    homing: bool = false,
    surged: bool = false,
    /// ONE FRAME: the stone left the claws this frame, from `throwFrom` — the game lobs it (`game.spawnRock`).
    threw: bool = false,
    throwFrom: rl.Vector3 = mathx.zero3,
    rockHeld: bool = false,
    /// -1 both claws driven into the earth, +1 both raised overhead with the stone.
    arms: f32 = 0,

    /// HOW FAR UNDER ITS OWN GROUND THE BODY IS RIDING, metres. 0 at the surface; every world point on it is measured with this as a NEGATIVE lift, so the whole creature goes down together.
    depth: f32 = 0,
    moundR: f32 = 0,
    moundH: f32 = 0,
    surgeK: f32 = 0,
    moundLong: f32 = 1,
    churn: f32 = 0,

    rear: f32 = 0,
    drill: f32 = 0,
    swing: f32 = 0,
    crouch: f32 = 0,
    gait: f32 = 0,
    shudder: f32 = 0,
    posed: [7]f32 = [_]f32{0} ** 7,
    springs: anim.SpringBank(7) = .{},
    recoverFrom: f32 = 0,
    gaitLast: f32 = 0,
    strideWeight: f32 = 0,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    heroHit: ?combat.Hit = null,
    justDied: bool = false,
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    fade: f32 = 0,
    gone: bool = false,

    clawWas: [4][3]rl.Vector3 = undefined,

    parts: [PARTS]foe.Particle = [_]foe.Particle{.{}} ** PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    aiRng: mathx.Rng = mathx.Rng.init(2),

    xf: [N]rl.Matrix = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Delver {
        var d = Delver{ .pos = home, .home = home, .facing = faceYaw, .scale = scale, .seed = seed };
        d.fxRng = foe.fxStream(seed, 51473.0, 0xD31E);
        d.aiRng = foe.fxStream(seed, 29399.0, 7);
        d.idleWait = 0.2 + seed * 0.5;
        d.diveCd = DIVE_CD * (0.25 + seed * 0.5);
        d.springs.seat(d.posed);
        d.pose();
        d.clawWas = d.clawContacts();
        return d;
    }

    fn ride(self: *const Delver) f32 {
        return -self.depth * self.scale;
    }
    pub fn centerWorld(self: *const Delver) rl.Vector3 {
        return mathx.lerpV(foe.markOn(self.xf[BODY], HULLS[0].center), foe.markOn(self.xf[CHEST], HULLS[1].center), 0.5);
    }
    pub fn lockPoint(self: *const Delver) rl.Vector3 {
        return foe.markOn(self.xf[HEAD], v3(0, 0.06, 0.10));
    }
    pub fn topWorld(self: *const Delver) rl.Vector3 {
        return foe.hullsTop(self.centerWorld(), &self.xf, &HULLS);
    }
    pub fn hurtRadius(self: *const Delver) f32 {
        const center = self.centerWorld();
        var radius: f32 = 0;
        for (HULLS) |hull| radius = @max(radius, mathx.lenV(mathx.subV(foe.markOn(self.xf[hull.bone], hull.center), center)) + @max(hull.radii.x, @max(hull.radii.y, hull.radii.z)) * self.scale);
        return radius;
    }
    pub fn bodyR(self: *const Delver) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Delver) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Delver) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Delver) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn airborne(self: *const Delver) bool {
        return self.depth > foe.AIRBORNE_LIFT;
    }
    pub fn deep(self: *const Delver) bool {
        return self.depth >= UNDER_DEPTH - 1e-3;
    }
    pub fn mounded(self: *const Delver) bool {
        return self.moundR > 1e-3;
    }
    pub fn hidden(self: *const Delver) bool {
        return self.deep();
    }
    pub fn flashFrac(self: *const Delver) f32 {
        return foe.flashFrac(self.flash);
    }

    fn fdir(self: *const Delver) rl.Vector3 {
        return mathx.headingDir(self.facing);
    }
    fn clawSeg(self: *const Delver) [2]rl.Vector3 {
        return .{ foe.markOn(self.xf[CLAWR], mathx.zero3), foe.markOn(self.xf[CLAWR], CLAW_TIP) };
    }
    fn clawContacts(self: *const Delver) [4][3]rl.Vector3 {
        var points: [4][3]rl.Vector3 = undefined;
        points[0] = .{ mathx.zero3, v3(-0.05, -0.09, 0.40), v3(0, -0.13, 0.51) };
        for (0..3) |i| points[i + 1] = nailLine(-1, i);
        for (&points) |*row| for (row) |*point| {
            point.* = foe.markOn(self.xf[CLAWR], point.*);
        };
        return points;
    }

    fn clawTouches(self: *const Delver, was: [4][3]rl.Vector3, hero: rl.Vector3) bool {
        const now = self.clawContacts();
        for (was, now, 0..) |old, row, i| {
            for (0..2) |piece| {
                const radius = if (i == 0) @as(f32, 0.125) else NAILS[i - 1][6] * (if (piece == 0) @as(f32, 1) else 0.72);
                if (foe.sweptWeaponReaches(.{ old[piece], old[piece + 1] }, .{ row[piece], row[piece + 1] }, hero, foe.HERO_R + radius * self.scale)) return true;
            }
        }
        return false;
    }
    pub fn navWant(self: *const Delver, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .walk and self.state != .idle) return null;
        if (self.airborne()) return null;
        return foe.navChase(self, hero, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Delver, target: rl.Vector3, rate: f32, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, rate, dt);
    }

    fn goingFor(self: *const Delver, hero: rl.Vector3) rl.Vector3 {
        return if (self.homing or self.leash.goingHome()) foe.tetherFor(self) else hero;
    }

    pub fn update(self: *Delver, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.heroHit = null;
        self.justDied = false;
        self.parried = false;
        self.surged = false;
        self.threw = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer if (!self.airborne()) grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.t += dt;
        self.clawCd = mathx.maxF(0, self.clawCd - dt);
        self.diveCd = mathx.maxF(0, self.diveCd - dt);
        self.rockCd = mathx.maxF(0, self.rockCd - dt);
        foe.tickBody(self, dt, hero, bounds, AGGRO_R, SHOVE_DECAY);

        switch (self.state) {
            .idle => self.updateIdle(dt, hero, bounds),
            .walk => self.updateWalk(dt, hero, bounds),
            .claw => self.updateClaw(dt, hero),
            .rake => self.updateRake(dt, hero),
            .recover => {
                self.swing = self.recoverFrom * anim.keyAt(&.{ .{ .t = 0, .v = 1 }, .{ .t = 0.78, .v = -0.10, .ease = .decel }, .{ .t = 1, .v = 0 } }, self.t / CLAW_RECOVER);
                self.crouch = mathx.approach(self.crouch, 0.05, dt * 1.4);
                self.rear = mathx.approach(self.rear, 0, dt * 2.2);
                if (self.t >= CLAW_RECOVER) self.enterIdle(0.12);
            },
            .heave => {
                self.depth = mathx.approach(self.depth, 0, dt * 9.0);
                const k = mathx.smoothstep(0, BURST_RECOVER, self.t);
                self.rear = lerpF(0.58, 0, k);
                self.swing = lerpF(0.45, 0, k) + 0.09 * mathx.sinf(self.t * 21.0) * (1.0 - k);
                self.crouch = lerpF(0.30, 0.05, k);
                if (self.t < BURST_RECOVER * 0.4) self.emitScuff(dt);
                if (self.t >= BURST_RECOVER) self.enterIdle(0.12);
            },
            .dig => self.updateDig(dt, hero),
            .throw => self.updateThrow(dt, hero),
            .dive => self.updateDive(dt, hero),
            .under => self.updateUnder(dt, hero, bounds),
            .surge => self.updateSurge(dt),
            .plough => self.updatePlough(dt, hero, bounds),
            .burst => self.updateBurst(dt, hero),
            .stunlight, .stunheavy => {
                const heavy = self.state == .stunheavy;
                self.rear = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.16, .v = 1.1, .ease = .decel }, .{ .t = 0.7, .v = -0.22, .ease = .decel }, .{ .t = 1, .v = 0 } }, self.t / combat.foeStunDur(heavy)) * (if (heavy) @as(f32, 1) else 0.55);
                self.crouch = mathx.approach(self.crouch, 0.16, dt * 5.0);
                self.swing = mathx.approach(self.swing, 0, dt * 4.0);
                self.depth = mathx.approach(self.depth, 0, dt * 5.0);
                if (foe.stunOver(self, self.state == .stunheavy)) self.enterIdle(0.14);
            },
            .dead => {
                self.rear = mathx.approach(self.rear, 0, dt * 3.0);
                self.crouch = mathx.approach(self.crouch, 0.62, dt * 1.6);
                self.drill = mathx.approach(self.drill, 0, dt * 40.0);
                self.depth = mathx.approach(self.depth, 0, dt * 3.4);
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
        }

        self.settleMound(dt);
        self.poseStep(dt);
        self.pose();
        const now = self.clawContacts();
        const swung: ?combat.Hit = switch (self.state) {
            .claw => if (self.t >= CLAW_WIND and self.t < CLAW_WIND + CLAW_STRIKE) CLAW_HIT else null,
            .rake => if (self.t >= RAKE_WIND and self.t < RAKE_WIND + RAKE_STRIKE) RAKE_HIT else null,
            else => null,
        };
        if (swung) |h| {
            if (!self.heroLatch and self.clawTouches(self.clawWas, hero)) foe.bill(self, h);
        }
        self.takeParry(swung != null and self.clawTouches(self.clawWas, self.parry.at));
        self.clawWas = now;
        self.tryHit(blade);
        if (self.staggered()) {
            self.heroHit = null;
            self.threw = false;
        } else if (self.threw) {
            self.throwFrom = self.rockWorld();
            self.rockHeld = false;
        }
        return self.heroHit;
    }

    fn updateIdle(self: *Delver, dt: f32, hero: rl.Vector3, bounds: f32) void {
        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        if (d <= AGGRO_R) self.faceToward(self.goingFor(hero), TURN_RATE, dt);
        const ps = foe.postStep(self, dt, bounds, WALK_SPEED * self.scale, d, AGGRO_R);
        if (ps.yaw) |w| {
            self.gait += ps.moved / (STRIDE * self.scale);
            self.facing = mathx.approachAngle(self.facing, w, TURN_RATE * dt);
            self.swing = 0.24 * mathx.sinf(self.gait * std.math.tau);
            self.emitScuff(dt);
        }
        const br = mathx.sinf(self.elapsed * (1.5 + 0.3 * self.seed) + self.seed * 6.28);
        self.crouch = mathx.approach(self.crouch, 0.05 + 0.025 * br, dt * 3.0);
        self.rear = mathx.approach(self.rear, 0.04 + 0.03 * mathx.sinf(self.elapsed * 0.9 + self.seed * 4.0), dt * 2.0);
        self.swing = mathx.approach(self.swing, 0.06 * mathx.sinf(self.elapsed * 1.3 + self.seed * 11.0), dt * 2.0);
        self.drill = mathx.approach(self.drill, 0, dt * 60.0);
        if (self.t >= self.idleWait) self.decide(d);
    }

    fn updateWalk(self: *Delver, dt: f32, hero: rl.Vector3, bounds: f32) void {
        const to = self.goingFor(hero);
        self.faceToward(self.nav.aim(self.pos, to), TURN_RATE, dt);
        const moved = (if (self.homing) WALK_SPEED else CHASE_SPEED) * self.scale * dt;
        mathx.stepXZ(&self.pos, self.fdir(), moved, bounds);
        self.gait += moved / (STRIDE * self.scale);
        self.crouch = 0.10 + 0.035 * mathx.sinf(self.gait * std.math.tau * 2.0);
        self.rear = mathx.approach(self.rear, 0, dt * 3.0);
        self.swing = 0.24 * mathx.sinf(self.gait * std.math.tau);
        self.emitScuff(dt);
        if (self.homing and mathx.distXZ(self.pos, foe.tetherFor(self)) <= HOME_R) {
            self.homing = false;
            self.enterIdle(0.4);
            return;
        }
        if (self.t >= 0.22) self.decide(foe.senseHero(&self.leash, self.pos, hero, AGGRO_R));
    }

    fn updateClaw(self: *Delver, dt: f32, hero: rl.Vector3) void {
        if (self.t < CLAW_WIND) {
            self.faceToward(hero, TURN_RATE * 0.6, dt);
            const u = anim.keyAt(&LOAD_KEYS, self.t / CLAW_WIND);
            self.swing = lerpF(0, -1.0, u);
            self.rear = lerpF(0, 0.72, u);
            self.crouch = lerpF(0.05, -0.10, u);
        } else if (self.t < CLAW_WIND + CLAW_STRIKE) {
            const u = (self.t - CLAW_WIND) / CLAW_STRIKE;
            self.swing = anim.keyAt(&STROKE_KEYS, u);
            self.rear = lerpF(0.72, 0.24, u);
            self.crouch = lerpF(-0.10, 0.16, u);
        } else if (self.wantsRake(hero)) {
            self.raked = true;
            self.heroLatch = false;
            sfx.world(.delver_claw, self.pos);
            self.enter(.rake);
        } else {
            self.enter(.recover);
        }
    }

    fn updateDig(self: *Delver, dt: f32, hero: rl.Vector3) void {
        self.faceToward(hero, TURN_RATE * 0.8, dt);
        const u = mathx.smoothstep(0, DIG_DUR * 0.35, self.t);
        self.crouch = lerpF(0.05, 0.34, u);
        self.rear = lerpF(0.04, -0.18, u);
        self.arms = lerpF(0, -0.6, u);
        self.swing = 0.30 * mathx.sinf(self.t * 24.0) * u;
        self.emitClods(dt, 26.0);
        if (self.t >= DIG_DUR) {
            self.rockHeld = true;
            sfx.world(.delver_burst, self.pos);
            self.enter(.throw);
        }
    }

    fn updateThrow(self: *Delver, dt: f32, hero: rl.Vector3) void {
        if (self.t < HEAVE_DUR) {
            const u = mathx.smoothstep(0, HEAVE_DUR, self.t);
            self.faceToward(hero, TURN_RATE * 0.5, dt);
            self.crouch = lerpF(0.34, -0.06, u);
            self.rear = lerpF(-0.18, 0.62, u);
            self.arms = lerpF(-0.6, 1.0, u);
            self.swing = lerpF(0.30 * mathx.sinf(self.t * 24.0), 0, u);
            if (self.t < HEAVE_DUR * 0.5) self.emitClods(dt, 14.0);
        } else if (self.t < HEAVE_DUR + THROW_DUR) {
            const u = (self.t - HEAVE_DUR) / THROW_DUR;
            const k = foe.swingCurve(mathx.clampF(u, 0, 1));
            self.rear = lerpF(0.62, 0.10, k);
            self.crouch = lerpF(-0.06, 0.22, k);
            self.arms = lerpF(1.0, -0.2, k);
            if (u >= THROW_RELEASE and self.rockHeld) {
                self.threw = true;
                self.rockCd = ROCK_CD * self.aiRng.range(0.9, 1.2);
            }
        } else {
            self.arms = mathx.approach(self.arms, 0, dt * 4.0);
            self.rear = mathx.approach(self.rear, 0, dt * 2.5);
            self.crouch = mathx.approach(self.crouch, 0.05, dt * 1.6);
            if (self.t >= HEAVE_DUR + THROW_DUR + ROCK_RECOVER) self.enterIdle(0.15);
        }
    }

    pub fn rockWorld(self: *const Delver) rl.Vector3 {
        return foe.markOn(self.xf[ROCK], mathx.zero3);
    }

    fn emitClods(self: *Delver, dt: f32, rate: f32) void {
        var owed = foe.emitDue(&self.fxAccum, dt, rate);
        const at = self.clawSeg()[1];
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const B = comptime foe.Blast.of(CLOD_DRAG, 0.5, 0.9);
            const out = self.fxRng.range(0.6, 1.6) * B.boost;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x + mathx.cosf(a) * 0.25, self.pos.y + 0.05, at.z + mathx.sinf(a) * 0.25),
                .v = v3(mathx.cosf(a) * out, self.fxRng.range(1.4, 3.2) * B.boost, mathx.sinf(a) * out),
                .life = B.life(&self.fxRng),
                .r0 = 0.05,
                .r1 = 0.09,
                .col = if (self.fxRng.float() < 0.5) CLOD else CLOD_DK,
                .col1 = CLOD_DRY,
                .grav = 7.5,
                .drag = CLOD_DRAG,
            });
        }
    }

    fn wantsRake(self: *Delver, hero: rl.Vector3) bool {
        if (self.raked) return false;
        if (mathx.distXZ(self.pos, hero) > clawBand(self.scale)) return false;
        return self.aiRng.float() < RAKE_CHANCE;
    }

    fn updateRake(self: *Delver, dt: f32, hero: rl.Vector3) void {
        if (self.t < RAKE_WIND) {
            self.faceToward(hero, TURN_RATE * 0.9, dt);
            const u = anim.keyAt(&LOAD_KEYS, self.t / RAKE_WIND);
            self.swing = lerpF(1.08, 1.16, u);
            self.rear = lerpF(0.24, 0.54, u);
            self.crouch = lerpF(0.16, -0.04, u);
        } else if (self.t < RAKE_WIND + RAKE_STRIKE) {
            const u = (self.t - RAKE_WIND) / RAKE_STRIKE;
            self.swing = -anim.keyAt(&STROKE_KEYS, u);
            self.rear = lerpF(0.54, 0.18, u);
            self.crouch = lerpF(-0.04, 0.14, u);
        } else {
            self.enter(.recover);
        }
    }

    fn aheadOf(self: *const Delver, to: rl.Vector3) bool {
        if (mathx.distXZ(self.pos, to) < PLOUGH_R_MIN * self.scale) return false;
        const dir = mathx.dirXZ(self.pos, to);
        if (mathx.lenXZ(dir) < 1e-4) return false;
        return combat.withinArc(mathx.headingXZ(dir), self.facing, PLOUGH_ARC);
    }

    fn linedUp(self: *const Delver, to: rl.Vector3) bool {
        return self.aheadOf(to) and mathx.distXZ(self.pos, to) <= PLOUGH_R_MAX * self.scale;
    }

    fn updatePlough(self: *Delver, dt: f32, hero: rl.Vector3, bounds: f32) void {
        self.depth = UNDER_DEPTH;
        const before = @max(0, self.t - dt);
        const windStep = mathx.sliceIn(self.t, dt, 0, PLOUGH_WIND) * UNDER_SPEED * 0.45 * self.scale;
        mathx.stepXZ(&self.pos, self.fdir(), windStep, bounds);
        self.gait += windStep / (STRIDE * self.scale);
        if (self.t < PLOUGH_WIND) {
            const u = mathx.smoothstep(0, PLOUGH_WIND, self.t);

            self.moundR = lerpF(MOUND_TRAVEL_R, MOUND_PLOUGH_R, u);
            self.moundH = lerpF(MOUND_TRAVEL_H, MOUND_PLOUGH_H, u);
            self.moundLong = lerpF(1.0, MOUND_PLOUGH_LONG, u);

            self.shudder = u * 0.6;
            self.emitSpray(dt, 10.0 + 22.0 * u);
            return;
        }
        const u = mathx.clampF((self.t - PLOUGH_WIND) / PLOUGH_DUR, 0, 1);
        const prior = mathx.clampF((before - PLOUGH_WIND) / PLOUGH_DUR, 0, 1);
        const moved = PLOUGH_SPEED * PLOUGH_DUR * (ploughIntegral(u) - ploughIntegral(prior)) * self.scale;
        const was = self.pos;
        mathx.stepXZ(&self.pos, self.fdir(), moved, bounds);
        self.gait += moved / (STRIDE * self.scale);
        self.emitWake(dt);
        self.emitSpray(dt, 24.0);
        // **THE FURROW IS A SWEPT SEGMENT.** At nine metres a second it covers fifteen centimetres a frame, and a point test against a body 0.36 m across steps straight over him about half the time.
        if (!self.heroLatch and self.furrowed(was, hero)) {
            foe.bill(self, PLOUGH_HIT);
            self.dirtBurst(v3(hero.x, self.pos.y + 0.08, hero.z), PLOUGH_CLODS, 3.0, 0.20);
        }
        if (u >= 1.0) {
            sfx.world(.delver_burst, self.pos);
            self.burstDirt();
            self.armDive();
            self.enter(.heave);
        }
    }

    fn furrowed(self: *const Delver, was: rl.Vector3, hero: rl.Vector3) bool {
        if (hero.y + foe.HERO_HIGH < self.pos.y or hero.y + foe.HERO_LOW > self.pos.y + MOUND_PLOUGH_H * self.scale) return false;
        const q = mathx.closestOnSegXZ(hero, was, self.pos);
        return mathx.distXZ(hero, q) <= PLOUGH_R * self.scale + foe.HERO_R;
    }

    fn updateDive(self: *Delver, dt: f32, hero: rl.Vector3) void {
        if (self.t < DIVE_WIND) {
            self.faceToward(self.goingFor(hero), TURN_RATE, dt);
            const u = mathx.smoothstep(0, DIVE_WIND, self.t);
            self.rear = lerpF(0, 1.0, u);
            self.swing = lerpF(0, -0.7, u);
            self.crouch = lerpF(0.05, -0.22, u);
            self.drill = lerpF(0, -18.0, u);
            if (self.t >= DIVE_WIND * 0.6) self.emitScrape(dt);
            return;
        }
        if (!foe.canLeap(&self.root)) {
            sfx.world(.delver_hurt, self.pos);
            self.enter(.recover);
            return;
        }
        const u = mathx.clampF((self.t - DIVE_WIND) / DIVE_DUR, 0, 1);
        self.rear = lerpF(1.0, 0, u);
        self.drill = lerpF(-18.0, 62.0, u);
        self.swing = lerpF(-0.7, 0.8, u);
        self.depth = UNDER_DEPTH * u;
        self.emitSpray(dt, 26.0);
        if (u >= 1.0) self.enter(.under);
    }

    fn updateUnder(self: *Delver, dt: f32, hero: rl.Vector3, bounds: f32) void {
        const to = self.goingFor(hero);
        self.depth = UNDER_DEPTH;
        self.faceToward(to, UNDER_TURN, dt);
        mathx.stepXZ(&self.pos, self.fdir(), UNDER_SPEED * self.scale * dt, bounds);
        self.gait += UNDER_SPEED * dt / STRIDE;
        self.drill = 0;
        self.emitWake(dt);
        self.churn += dt;
        if (self.churn >= CHURN_EVERY) {
            self.churn -= CHURN_EVERY;
            sfx.world(.delver_churn, self.pos);
        }
        if (self.t < UNDER_MIN) return;
        if (mathx.distXZ(self.pos, to) <= SURGE_LOCK_R + self.bodyR()) return self.enterSurge();
        if (self.linedUp(to)) return self.enterPlough();
        if (self.t >= UNDER_MAX) {
            if (self.aheadOf(to)) return self.enterPlough();
            return self.enterSurge();
        }
    }

    fn enterSurge(self: *Delver) void {
        sfx.world(.delver_surge, self.pos);
        self.surged = true;
        self.enter(.surge);
    }

    fn enterPlough(self: *Delver) void {
        sfx.world(.delver_churn, self.pos);
        self.surged = true;
        self.heroLatch = false;
        self.enter(.plough);
    }

    fn updateSurge(self: *Delver, dt: f32) void {
        self.depth = UNDER_DEPTH;
        const u = mathx.smoothstep(0, SURGE_DUR, self.t);
        self.moundR = MOUND_SWELL_R;
        self.moundH = MOUND_SWELL_H;
        self.shudder = u;
        self.surgeK = std.math.pow(f32, u, SURGE_SPRAY_CURVE);
        self.emitSpray(dt, lerpF(SURGE_SPRAY_0, SURGE_SPRAY_1, self.surgeK));
        if (self.t >= SURGE_DUR) {
            sfx.world(.delver_burst, self.pos);
            self.enter(.burst);
        }
    }

    fn updateBurst(self: *Delver, dt: f32, hero: rl.Vector3) void {
        const u = mathx.clampF(self.t / BURST_RISE, 0, 1);
        self.depth = UNDER_DEPTH * (1.0 - u);
        self.rear = lerpF(1.0, 0.58, u);
        self.swing = lerpF(-0.85, 0.45, u);
        self.drill = lerpF(-52.0, -14.0, u);
        self.shudder = 0;
        self.moundR = lerpF(MOUND_SWELL_R, 0, u);
        self.moundH = lerpF(MOUND_SWELL_H, 0, u * u);
        if ((self.t - dt) <= 0 and self.t > 0) {
            self.burstDirt();
            if (hero.y + foe.HERO_HIGH >= self.pos.y and hero.y + foe.HERO_LOW <= self.pos.y + BURST_R * self.scale and mathx.distXZ(self.pos, hero) <= BURST_R * self.scale + foe.HERO_R) {
                self.heroHit = BURST_HIT;
                self.leash.noteCombat();
            }
        }
        if (self.t >= BURST_RISE) {
            self.depth = 0;
            self.moundR = 0;
            self.moundH = 0;
            self.surgeK = 0;
            self.armDive();
            self.enter(.heave);
        }
    }

    fn armDive(self: *Delver) void {
        self.diveCd = DIVE_CD * self.aiRng.range(0.85, 1.25);
    }

    fn decide(self: *Delver, d: f32) void {
        const pick = classify(d, self.scale, self.clawCd <= 0, self.diveCd <= 0, !foe.canLeap(&self.root), self.rockCd <= 0);
        if (pick != .rest) self.homing = false;
        switch (pick) {
            .rest => {
                if (mathx.distXZ(self.pos, foe.homeFor(self)) > HOME_R) {
                    self.homing = true;
                    self.enter(.walk);
                } else self.enterIdle(0.5 + self.seed * 0.5);
            },
            .wait => self.enterIdle(0.24),
            .walk => self.enter(.walk),
            .claw => {
                self.clawCd = CLAW_CD * self.aiRng.range(0.85, 1.3);
                self.heroLatch = false;
                self.raked = false;
                sfx.world(.delver_claw, self.pos);
                self.enter(.claw);
            },
            .dive => {
                sfx.world(.delver_dig, self.pos);
                self.enter(.dive);
            },
            .dig => {
                self.heroLatch = false;
                self.rockHeld = false;
                sfx.world(.delver_dig, self.pos);
                self.enter(.dig);
            },
        }
    }

    fn settleMound(self: *Delver, dt: f32) void {
        const wantR: f32 = switch (self.state) {
            .dive => MOUND_TRAVEL_R * mathx.clampF(self.depth / UNDER_DEPTH, 0, 1),
            .under => MOUND_TRAVEL_R,
            .surge, .plough, .burst => self.moundR,
            else => 0,
        };
        const wantH: f32 = switch (self.state) {
            .dive => MOUND_TRAVEL_H * mathx.clampF(self.depth / UNDER_DEPTH, 0, 1),
            .under => MOUND_TRAVEL_H + 0.05 * mathx.sinf(self.gait * std.math.tau),
            .surge, .plough, .burst => self.moundH,
            else => 0,
        };
        const wantLong: f32 = if (self.state == .plough) self.moundLong else 1.0;
        self.moundR = mathx.approach(self.moundR, wantR, dt * 5.0);
        self.moundH = mathx.approach(self.moundH, wantH, dt * 5.0);
        self.moundLong = mathx.approach(self.moundLong, wantLong, dt * 6.0);
        if (self.state != .surge and self.state != .plough) self.shudder = mathx.approach(self.shudder, 0, dt * 4.0);
    }

    fn enter(self: *Delver, s: State) void {
        if (s == .recover) self.recoverFrom = self.swing;
        self.state = s;
        self.t = 0;
    }
    fn enterIdle(self: *Delver, wait: f32) void {
        self.state = .idle;
        self.t = 0;
        self.idleWait = wait;
        self.surgeK = 0;
    }
    fn enterStun(self: *Delver, s: State) void {
        self.enter(s);
        self.moundR = 0;
        self.moundH = 0;
        self.heroLatch = false;
        self.rockHeld = false;
    }
    fn enterDeath(self: *Delver) void {
        self.state = .dead;
        self.t = 0;
        self.justDied = true;
        self.rockHeld = false;
    }

    pub fn debugDive(self: *Delver) void {
        self.diveCd = 0;
        self.enter(.dive);
    }
    pub fn debugClaw(self: *Delver) void {
        self.heroLatch = false;
        self.raked = false;
        self.enter(.claw);
    }
    pub fn debugRake(self: *Delver) void {
        self.heroLatch = false;
        self.raked = true;
        self.enter(.rake);
    }
    pub fn debugPlough(self: *Delver) void {
        self.heroLatch = false;
        self.depth = UNDER_DEPTH;
        self.moundR = MOUND_TRAVEL_R;
        self.moundH = MOUND_TRAVEL_H;
        self.enter(.plough);
    }
    pub fn debugKill(self: *Delver) void {
        self.enterDeath();
    }
    pub fn stagger(self: *Delver, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }

    fn toImpact(self: *const Delver) ?f32 {
        return switch (self.state) {
            .claw => CLAW_WIND - self.t,
            .rake => RAKE_WIND - self.t,
            .idle, .walk, .recover, .dig, .throw, .dive, .under, .surge, .plough, .burst, .heave, .stunlight, .stunheavy, .dead => null,
        };
    }

    fn parryable(self: *const Delver) ?f32 {
        _ = foe.parryOpen(self, self.toImpact()) orelse return null;
        return foe.hurtReach(CLAW_BAND, self.scale);
    }

    fn takeParry(self: *Delver, touching: bool) void {
        const reach = self.parryable() orelse self.parry.reach() orelse if (touching) foe.hurtReach(CLAW_BAND, self.scale) else return;
        if (!foe.caught(self, reach, self.toImpact(), touching)) return;
        self.clawCd = CLAW_CD;
        self.heroLatch = false;
        sfx.world(.delver_hurt, self.pos);
        self.enterStun(if (foe.parryBroke(self)) .stunheavy else .stunlight);
    }

    pub fn hullTouches(self: *const Delver, a: rl.Vector3, b: rl.Vector3, radius: f32) bool {
        return foe.hullsTouch(&self.xf, &HULLS, a, b, radius);
    }
    pub fn tryHit(self: *Delver, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, .{ .light = 0.7, .heavy = 1.15 });
        self.dirtBurst(s.contact, foe.hitParts(if (heavy) HIT_CHIP_HEAVY else HIT_CHIP_LIGHT), 2.0, 0.13);
        sfx.world(.delver_hurt, self.pos);
        switch (s.reaction) {
            .death => {
                sfx.world(.delver_die, self.pos);
                self.enterDeath();
            },
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    const DIRT_PUFF = foe.Puff{
        .blast = foe.Blast.of(foe.DUST_DRAG, 0.3, 0.6),
        .spdLo = 0.4,
        .upLo = 0.6,
        .upHi = 2.0,
        .rLo = 0.05,
        .rHi = 0.10,
        .bigJit = null,
    };
    fn dirtBurst(self: *Delver, c: rl.Vector3, motes: i32, spd: f32, big: f32) void {
        foe.dustPuff(self, c, motes, spd, big, DIRT_PUFF);
    }
    fn burstDirt(self: *Delver) void {
        var i: i32 = 0;
        while (i < BURST_CLODS) : (i += 1) {
            const a = self.fxRng.angle();
            const sp = self.fxRng.range(0.5, 1.0) * 4.2;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + mathx.cosf(a) * 0.4, self.pos.y + 0.10, self.pos.z + mathx.sinf(a) * 0.4),
                .v = v3(mathx.cosf(a) * sp, self.fxRng.range(2.4, 5.2), mathx.sinf(a) * sp),
                .life = self.fxRng.range(0.55, 0.9),
                .r0 = self.fxRng.range(0.07, 0.15),
                .r1 = 0.03,
                .col = if (self.fxRng.float() < 0.35) CLOD_DK else CLOD,
                .col1 = CLOD_DRY,
                .grav = 9.0,
                .stretch = 0.030,
                .bounce = 0.35,
                .drag = CLOD_DRAG,
            });
        }
        self.dirtBurst(v3(self.pos.x, self.pos.y + 0.06, self.pos.z), HEAVE_CLODS, 3.4, 0.24);
    }
    fn emitWake(self: *Delver, dt: f32) void {
        const emitRate = 22.0;
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.range(0.3, 1.0) * self.moundR * self.scale;
            const back = mathx.scaleV(self.fdir(), -self.fxRng.range(0.1, 0.7));
            const B = comptime foe.Blast.of(CLOD_DRAG, 0.35, 0.7);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + back.x + mathx.cosf(a) * rr, self.pos.y + 0.08, self.pos.z + back.z + mathx.sinf(a) * rr),
                .v = v3(mathx.cosf(a) * 0.5 * B.boost, self.fxRng.range(0.5, 1.5) * B.boost, mathx.sinf(a) * 0.5 * B.boost),
                .life = B.life(&self.fxRng),
                .r0 = self.fxRng.range(0.05, 0.11),
                .r1 = 0.03,
                .col = if (self.fxRng.float() < 0.4) CLOD_DK else CLOD,
                .col1 = CLOD_DRY,
                .grav = 6.0,
                .stretch = 0.025,
                .bounce = 0.30,
                .drag = CLOD_DRAG,
            });
        }
    }
    fn emitSpray(self: *Delver, dt: f32, rate: f32) void {
        if (rate <= 0) return;
        const kick = 1.0 + (SURGE_SPRAY_LIFT - 1.0) * self.surgeK;
        const emitRate = rate;
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.range(0.2, 1.0) * mathx.maxF(0.5, self.moundR) * self.scale;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + mathx.cosf(a) * rr, self.pos.y + 0.06, self.pos.z + mathx.sinf(a) * rr),
                .v = v3(mathx.cosf(a) * 0.8 * kick, self.fxRng.range(1.2, 3.0) * kick, mathx.sinf(a) * 0.8 * kick),
                .life = self.fxRng.range(0.3, 0.6) * (1.0 + 0.5 * self.surgeK),
                .r0 = self.fxRng.range(0.05, 0.11),
                .r1 = 0.03,
                .col = if (self.fxRng.float() < 0.4) CLOD_DK else CLOD,
                .col1 = CLOD_DRY,
                .grav = 7.5,
                .stretch = 0.030,
                .bounce = 0.30,
                .drag = CLOD_DRAG,
            });
        }
    }
    fn emitScrape(self: *Delver, dt: f32) void {
        const emitRate = 14.0;
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const f = self.fdir();
            const a = self.fxRng.angle();
            const B = comptime foe.Blast.of(CLOD_DRAG, 0.25, 0.5);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + f.x * 0.5 + mathx.cosf(a) * 0.3, self.pos.y + 0.05, self.pos.z + f.z * 0.5 + mathx.sinf(a) * 0.3),
                .v = v3(-f.x * 1.6 * B.boost, self.fxRng.range(0.4, 1.2) * B.boost, -f.z * 1.6 * B.boost),
                .life = B.life(&self.fxRng),
                .r0 = self.fxRng.range(0.04, 0.08),
                .r1 = 0.02,
                .col = CLOD_DK,
                .col1 = CLOD_DRY,
                .grav = 6.0,
                .stretch = 0.025,
                .bounce = 0.30,
                .drag = CLOD_DRAG,
            });
        }
    }
    fn emitScuff(self: *Delver, dt: f32) void {
        const emitRate = 5.0;
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const B = comptime foe.Blast.of(foe.DUST_DRAG, 0.2, 0.4);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + mathx.cosf(a) * 0.4, self.pos.y + 0.03, self.pos.z + mathx.sinf(a) * 0.4),
                .v = v3(mathx.cosf(a) * 0.3 * B.boost, self.fxRng.range(0.2, 0.6) * B.boost, mathx.sinf(a) * 0.3 * B.boost),
                .life = B.life(&self.fxRng),
                .r0 = 0.05,
                .r1 = 0.10,
                .col = foe.DUST,
                .col1 = foe.DUST_THIN,
                .grav = foe.DUST_GRAV,
                .drag = foe.DUST_DRAG,
            });
        }
    }
    pub fn drawFx(self: *const Delver) void {
        foe.drawParticles(&self.parts);
    }

    pub fn draw(self: *const Delver, model: *const Model) void {
        model.draw(self);
    }

    fn poseStep(self: *Delver, dt: f32) void {
        const moving = @abs(self.gait - self.gaitLast) > dt * 0.05;
        self.gaitLast = self.gait;
        self.strideWeight = mathx.approach(self.strideWeight, if (moving) 1 else 0, dt * 12);
        const holding = self.state == .dig or self.state == .throw;
        self.posed = .{ self.drill, self.rear, self.crouch, self.swing, if (holding) self.arms else 0, if (holding) 1 else 0, if (self.state == .claw or self.state == .rake or self.state == .recover) @max(0, 1 - 1 / self.scale) * 30 else 0 };
        self.springs.chase(&self.posed, 2400, 0.72, 0.86, dt);
    }

    fn rockTarget(self: *const Delver) rl.Vector3 {
        const lift = mathx.clampF((self.posed[4] + 0.6) / 1.6, 0, 1);
        return foe.markOn(self.xf[BODY], v3(0, lerpF(0.20, 1.45, lift), lerpF(1.15, 0.65, lift)));
    }

    fn stride(self: *const Delver, side: f32, front: bool) rl.Vector3 {
        const phase = @mod(self.gait + (if (side < 0) @as(f32, 0.5) else 0) + (if (front) @as(f32, 0.5) else 0), 1);
        const stance: f32 = 0.56;
        const swing = mathx.clampF((phase - stance) / (1 - stance), 0, 1);
        const z = if (phase < stance) (stance * 0.5 - phase) * STRIDE else lerpF(-stance * STRIDE * 0.5, stance * STRIDE * 0.5, mathx.smoothstep(0, 1, swing));
        return v3(0, mathx.sinf(swing * std.math.pi) * 0.09 * self.strideWeight, z * self.strideWeight);
    }

    fn placeArm(self: *Delver, ai: usize, ci: usize, side: f32, root: rl.Matrix, fs: f32, target: rl.Vector3, grip: rl.Vector3, blend: f32) void {
        if (blend <= 0.0001) return;
        const shoulder = foe.markOn(self.xf[ai], mathx.zero3);
        const hint = mathx.normV(mathx.subV(foe.markOn(root, v3(side, 0.4, -0.2)), foe.markOn(root, mathx.zero3)));
        const solved = mathx.twoBone(shoulder, target, mathx.lenV(REST[ci]) * fs, mathx.lenV(grip) * fs, hint);
        const upperAim = alongBone(root, REST[ci], mathx.subV(solved.joint, shoulder), shoulder);
        self.xf[ai] = blendBone(self.xf[ai], upperAim, blend, shoulder, fs);
        const elbow = foe.markOn(self.xf[ai], REST[ci]);
        const clawAim = alongBone(root, grip, mathx.subV(solved.end, solved.joint), elbow);
        self.xf[ci] = blendBone(self.xf[ci], clawAim, blend, elbow, fs);
    }

    fn clearClaw(self: *Delver, ci: usize, side: f32, fs: f32) void {
        const at = foe.markOn(self.xf[ci], mathx.zero3);
        for (0..6) |_| {
            var lowest: f32 = 1e9;
            for (NAILS, 0..) |c, i| {
                const line = nailLine(side, i);
                for (line, 0..) |p, j| lowest = @min(lowest, foe.markOn(self.xf[ci], p).y - (if (j == 2) c[7] else c[6]) * fs);
            }
            const deficit = self.pos.y + 0.006 * fs - lowest;
            if (deficit <= 0.0001) break;
            var tip = mathx.subV(foe.markOn(self.xf[ci], CLAW_TIP), at);
            tip.y += deficit * 1.15;
            self.xf[ci] = alongBone(self.xf[ci], CLAW_TIP, tip, at);
        }
    }
    fn holdRock(self: *Delver, ai: usize, ci: usize, side: f32, root: rl.Matrix, fs: f32) void {
        const blend = mathx.clampF(self.posed[5], 0, 1);
        if (blend <= 0.0001) return;
        const center = self.rockTarget();
        const right = mathx.normV(mathx.subV(foe.markOn(root, v3(1, 0, 0)), foe.markOn(root, mathx.zero3)));
        const target = mathx.addV(center, mathx.addV(mathx.scaleV(right, side * ROCK_R * 0.86 * fs), v3(0, -ROCK_R * 0.50 * fs, 0)));
        self.placeArm(ai, ci, side, root, fs, target, nailLine(side, 1)[1], blend);
    }
    pub fn pose(self: *Delver) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = mathx.sinf(mathx.radians(@abs(self.posed[0]))) * BODY_HALF;
        const clear = sink * (1.0 - mathx.clampF(self.depth / UNDER_DEPTH, 0, 1)) * fs;
        const root = mul3(
            mul(scaleM(fs, fs, fs), rx(self.posed[0])),
            ry(mathx.degrees(self.facing)),
            tr(self.pos.x, self.pos.y + self.ride() + clear - 0.08 * self.posed[2] * fs, self.pos.z),
        );
        self.xf[BODY] = root;
        const chestPitch = -36 * self.posed[1] + 14 * self.posed[2];
        self.xf[CHEST] = mul(mul(rx(chestPitch), tr(WAIST.x, WAIST.y, WAIST.z)), root);
        const headAt = mathx.subV(REST[HEAD], WAIST);

        const headPitch = -22.0 * self.posed[1] + 16.0 * self.posed[2] + 10.0 * self.posed[3];
        const aliveK = 1 - foe.deathK(self.state == .dead, self.t, DEATH_DUR, 0.42);
        const headYaw = 12.0 * self.posed[3] + 6.0 * art.glance(self.elapsed * 1.1, self.seed) * (1 - self.posed[1]) * aliveK;
        self.xf[HEAD] = mul(mul3(ry(headYaw), rx(headPitch), tr(headAt.x, headAt.y + 0.04 * self.posed[1], headAt.z)), self.xf[CHEST]);
        const phase = self.elapsed * (15 + 2 * self.seed) + self.seed * 9;
        const fold = mathx.smoothstep(0.01, 0.48, self.depth) * 0.94 + 0.06 * self.posed[2];
        const sniff = aliveK * (1 - fold) * (0.53 + 0.47 * mathx.sinf(phase * 0.21));
        self.xf[MUZZLE] = mathx.placeAt(REST[MUZZLE], mul(rx(-8 * sniff * mathx.sinf(phase)), ry(5 * sniff * mathx.sinf(phase * 0.45))), self.xf[HEAD]);
        for ([_]usize{ FAN_L, FAN_R }, [_]f32{ 1, -1 }) |fan, side| {
            const sweep = 55 * fold - 18 * self.posed[1] + sniff * 12 * mathx.sinf(phase - 0.7 + side * 0.28);
            self.xf[fan] = mathx.placeAt(REST[fan], ry(side * sweep), self.xf[MUZZLE]);
        }

        for ([_]usize{ ARML, ARMR }, [_]usize{ CLAWL, CLAWR }, [_]f32{ 1, -1 }) |ai, ci, sgn| {
            const own = if (sgn < 0) self.posed[3] else self.posed[3] * 0.45;
            const up = mathx.maxF(0, self.posed[4]);
            const shoulder = self.posed[6] - 74.0 * self.posed[1] - 34.0 * own - 96.0 * up + 40.0 * mathx.maxF(0, -self.posed[4]);
            const abd = 16.0 + 26.0 * self.posed[1] + 10.0 * @abs(own) - 9.0 * up;
            const hip = foe.markOn(self.xf[CHEST], mathx.subV(REST[ai], WAIST));
            // THE STROKE NEEDS A LATERAL CHANNEL. Spent entirely on `rx` — a SAGITTAL rake — with `abd` on `@abs(own)`, the claw ran x −0.51 to −1.07 and back and never crossed the body's own axis, which RADIAL reach tests satisfy perfectly.
            const cross = SWING_YAW * own * -sgn;
            var armRoot = root;
            armRoot.m12 = 0;
            armRoot.m13 = 0;
            armRoot.m14 = 0;
            self.xf[ai] = mul3(mul3(rz(sgn * abd), rx(shoulder), ry(cross)), armRoot, tr(hip.x, hip.y, hip.z));
            const elbow = 40.0 - 46.0 * own - 26.0 * self.posed[1] - 30.0 * up;
            self.xf[ci] = mul(mul(rx(elbow), tr(REST[ci].x, REST[ci].y, REST[ci].z)), self.xf[ai]);
            const free = mathx.clampF(@abs(self.posed[1]) * 2.0 + @abs(self.posed[3]) * 1.2 + @abs(self.posed[0]) / 18 + self.depth, 0, 1);
            const walk = self.stride(sgn, true);
            const footAt = foe.markOn(mul(scaleM(fs, fs, fs), mul(ry(mathx.degrees(self.facing)), tr(self.pos.x, self.pos.y, self.pos.z))), mathx.addV(v3(sgn * 0.62, 0.038, 1.20), walk));
            self.placeArm(ai, ci, sgn, root, fs, footAt, CLAW_TIP, (1 - free) * (1 - mathx.clampF(self.posed[5], 0, 1)));
            self.holdRock(ai, ci, sgn, root, fs);
            if (self.depth <= 0 and self.posed[5] < 0.02) self.clearClaw(ci, sgn, fs);
        }
        const held = self.rockTarget();
        self.xf[ROCK] = mul3(scaleM(fs, fs, fs), ry(mathx.degrees(self.facing) + 37 * self.posed[4]), tr(held.x, held.y, held.z));
        const groundFrame = mul3(scaleM(fs, fs, fs), ry(mathx.degrees(self.facing)), tr(self.pos.x, self.pos.y, self.pos.z));
        for ([_]usize{ HINDL, HINDR }, [_]usize{ KNEEL, KNEER }, [_]usize{ FOOTL, FOOTR }, [_]f32{ 1, -1 }) |bi, ki, fi, sgn| {
            const hip = foe.markOn(root, REST[bi]);
            const step = self.stride(sgn, false);
            const floorAt = foe.markOn(groundFrame, mathx.addV(v3(sgn * 0.36, 0.071, -0.43), step));
            const free = mathx.clampF(@abs(self.posed[0]) / 22 + self.depth / 0.5, 0, 1);
            const swimAt = foe.markOn(root, mathx.addV(REST[bi], v3(sgn * 0.04, -0.23, step.z)));
            const at = mathx.lerpV(floorAt, swimAt, free);
            const hint = mathx.normV(mathx.subV(foe.markOn(root, v3(sgn * 0.3, 0, -1)), foe.markOn(root, mathx.zero3)));
            const solved = mathx.twoBone(hip, at, mathx.lenV(HIND_UPPER) * fs, mathx.lenV(HIND_LOWER) * fs, hint);
            self.xf[bi] = alongBone(root, HIND_UPPER, mathx.subV(solved.joint, hip), hip);
            self.xf[ki] = alongBone(root, HIND_LOWER, mathx.subV(solved.end, solved.joint), solved.joint);
            self.xf[fi] = mul3(scaleM(fs, fs, fs), ry(mathx.degrees(self.facing) + sgn * 8), tr(solved.end.x, solved.end.y, solved.end.z));
        }
        const tailA = 34.0 * self.posed[1] - 20.0 * self.posed[3];
        self.xf[TAIL] = mul(mul3(ry(-14.0 * self.posed[3] - 9.0 * art.glance(self.elapsed * 0.76 - 0.28, self.seed) * (1 - self.posed[1]) * aliveK), rx(tailA), tr(REST[TAIL].x, REST[TAIL].y, REST[TAIL].z)), root);

        const sh = self.shudder;
        const throb = 1.0 + 0.06 * sh * mathx.sinf(self.elapsed * 26.0);
        const mr = self.moundR * self.scale * throb;
        const mh = self.moundH * self.scale * throb;
        self.xf[MOUND] = mul3(
            mul(scaleM(mr, mh, mr * self.moundLong), rz(2.6 * sh * mathx.sinf(self.elapsed * 31.0))),
            ry(mathx.degrees(self.facing)),
            tr(self.pos.x, self.pos.y + 0.02, self.pos.z),
        );
    }
};

fn smoothIntegral(x: f32) f32 {
    if (x <= 0) return 0;
    if (x >= 1) return x - 0.5;
    return x * x * x * (1 - 0.5 * x);
}

fn ploughIntegral(u: f32) f32 {
    return 0.55 * u + 0.45 * 0.30 * smoothIntegral(u / 0.30) - 0.50 * 0.25 * smoothIntegral((u - 0.75) / 0.25);
}
const LOAD_KEYS = [_]anim.Key{
    .{ .t = 0, .v = 0 },
    .{ .t = 0.66, .v = 1, .ease = .decel },
    .{ .t = 1, .v = 1, .ease = .hold },
};
const STROKE_KEYS = [_]anim.Key{
    .{ .t = 0, .v = -1 },
    .{ .t = 0.78, .v = 1, .ease = .accel },
    .{ .t = 1, .v = 1.08, .ease = .decel },
};

fn blendBone(from: rl.Matrix, to: rl.Matrix, blend: f32, at: rl.Vector3, fs: f32) rl.Matrix {
    const inv = scaleM(1 / fs, 1 / fs, 1 / fs);
    const a = rl.math.quaternionFromMatrix(mul(from, inv));
    const b = rl.math.quaternionFromMatrix(mul(to, inv));
    const rot = rl.math.quaternionToMatrix(rl.math.quaternionSlerp(a, b, blend));
    return mul3(scaleM(fs, fs, fs), rot, tr(at.x, at.y, at.z));
}
const CAP_N = wf.MAX_PER_KIND;

pub const Warrens = struct {
    model: Model,
    delvers: [CAP_N]Delver = undefined,
    n: usize = 0,

    pub fn init(shader: rl.Shader) Warrens {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Warrens) []Delver {
        return self.delvers[0..self.n];
    }
    pub fn liveConst(self: *const Warrens) []const Delver {
        return self.delvers[0..self.n];
    }
    pub fn reset(self: *Warrens, m: *const wf.Map) void {
        foe.resetGroup(Delver, &self.delvers, &self.n, m, .delver);
    }
    pub fn setShader(self: *Warrens, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Warrens, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Warrens) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn anySurged(self: *const Warrens) bool {
        for (self.liveConst()) |*d| {
            if (d.surged) return true;
        }
        return false;
    }
    pub fn update(self: *Warrens, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        return foe.groupBlow(self.live(), dt, hero, bounds, blade);
    }
    pub fn draw(self: *const Warrens, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Warrens) void {
        for (self.liveConst()) |*d| d.drawFx();
    }
    pub fn pierce(self: *Warrens, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Warrens) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Warrens) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Warrens) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Warrens) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn buildMeshes() [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    mesh[BODY] = bodyMesh(false);
    mesh[HEAD] = headMesh();
    mesh[MUZZLE] = muzzleMesh();
    mesh[FAN_L] = whiskerMesh(1);
    mesh[FAN_R] = whiskerMesh(-1);
    mesh[ARML] = armMesh(1);
    mesh[ARMR] = armMesh(-1);
    mesh[CLAWL] = clawMesh(1);
    mesh[CLAWR] = clawMesh(-1);
    mesh[HINDL] = hindMesh(false);
    mesh[HINDR] = hindMesh(false);
    mesh[KNEEL] = hindMesh(true);
    mesh[KNEER] = hindMesh(true);
    mesh[FOOTL] = footMesh();
    mesh[FOOTR] = footMesh();
    mesh[CHEST] = bodyMesh(true);
    mesh[TAIL] = tailMesh();
    mesh[MOUND] = moundMesh();
    mesh[ROCK] = rockMesh();
    return mesh;
}

fn rockInto(b: *Builder) void {
    b.setMat(.stone);
    b.addBlob(mathx.zero3, v3(ROCK_R, ROCK_R * 0.82, ROCK_R * 0.92), 6, 7, STONE);
    b.addBlob(v3(ROCK_R * 0.25, ROCK_R * 0.2, -ROCK_R * 0.15), v3(ROCK_R * 0.55, ROCK_R * 0.5, ROCK_R * 0.5), 5, 6, STONE_DK);
    b.addBlob(v3(-ROCK_R * 0.3, -ROCK_R * 0.1, ROCK_R * 0.2), v3(ROCK_R * 0.45, ROCK_R * 0.4, ROCK_R * 0.42), 5, 6, STONE_LT);
}

fn rockMesh() rl.Mesh {
    var b = Builder.figure();
    rockInto(&b);
    return b.toMesh();
}

pub fn rockModel(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    rockInto(&b);
    return b.toModel(shader);
}

fn bodyMesh(chest: bool) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xD31E);
    b.setMat(.skin);
    if (chest) {
        b.addBlob(HULLS[1].center, HULLS[1].radii, 12, 20, HIDE);
        b.addCapsule(mathx.subV(v3(0, 0.30 * H, 0.36), WAIST), mathx.subV(REST[HEAD], WAIST), 0.25, 0.20, 14, HIDE);
    } else {
        b.addBlob(HULLS[0].center, HULLS[0].radii, 12, 20, HIDE);
        b.addBlob(v3(0, 0.14 * H, -0.14), v3(0.36, 0.09 * H, 0.48), 10, 18, HIDE_LO);
        b.addBlob(HULLS[5].center, HULLS[5].radii, 10, 18, HIDE_LO);
        b.addBlob(HULLS[2].center, HULLS[2].radii, 12, 18, HIDE);
    }
    for (0..8) |i| {
        const u = @as(f32, @floatFromInt(i)) / 7;
        const z = 0.50 - u * 1.24 + rng.signed() * 0.025;
        const x = rng.signed() * 0.04;
        const thick = rng.range(0.024, 0.042);
        const radii = v3(rng.range(0.16, 0.26) * (1 - 0.45 * u), thick, rng.range(0.08, 0.12));
        if ((z > 0.02) != chest) continue;
        const c = if (chest) v3(0, 0.30 * H, 0.28) else v3(0, 0.26 * H, -0.28);
        const r = if (chest) v3(0.40, 0.15 * H, 0.42) else v3(0.42, 0.17 * H, 0.59);
        const y = c.y + r.y * @sqrt(@max(0, 1 - (x / r.x) * (x / r.x) - ((z - c.z) / r.z) * ((z - c.z) / r.z)));
        b.addBlob(mathx.subV(v3(x, y - thick * 0.72, z), if (chest) WAIST else mathx.zero3), radii, 7, 14, PLATE);
    }
    return b.toMesh();
}
fn headMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(HULLS[3].center, HULLS[3].radii, 10, 18, HIDE);
    b.addBlob(v3(0, 0.09, 0.12), v3(0.185, 0.042, 0.18), 7, 15, PLATE);
    for ([_]f32{ -1, 1 }) |side| {
        b.addBlob(v3(side * 0.151, 0.012, 0.211), v3(0.043, 0.036, 0.043), 7, 11, SOIL_DK);
        b.addCapsule(v3(side * 0.117, 0.035, 0.251), v3(side * 0.205, 0.053, 0.124), 0.024, 0.035, 9, PLATE);
        b.addBlob(v3(side * 0.172, 0.009, 0.235), v3(0.023, 0.021, 0.022), 6, 9, EYE);
    }
    return b.toMesh();
}

fn muzzleMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(mathx.zero3, v3(0, -0.04, 0.20), 0.14, 0.09, 13, SNOUT);
    art.mottled(&b, v3(0, -0.04, 0.23), v3(0.10, 0.075, 0.07), 9, 15, HIDE, rgba(54, 23, 19, 255), 5);
    for ([_]f32{ -1, 1 }) |side| {
        b.addBlob(v3(side * 0.038, -0.03, 0.291), v3(0.017, 0.023, 0.009), 6, 9, HIDE);
        b.addBlob(v3(side * 0.077, -0.043, 0.205), v3(0.034, 0.054, 0.039), 7, 11, SNOUT);
    }
    return b.toMesh();
}

fn whiskerMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(if (side > 0) 1247 else 1249);
    for (0..5) |i| {
        const a = @as(f32, @floatFromInt(i)) - 2;
        const origin = v3(0, a * 0.016, 0);
        const mid = v3(side * 0.102, 0.008 + a * 0.042, 0.010);
        const tip = v3(side * (0.26 - a * a * 0.019) * rng.range(0.91, 1.09), -0.034 + a * 0.068, -0.066 + a * 0.035);
        b.addCapsule(origin, mid, 0.009, 0.005, 6, CLAW);
        b.addCapsule(mid, tip, 0.005, 0.002, 5, CLAW_LT);
    }
    return b.toMesh();
}

test "delver sniffs at rest and folds the whiskers against the muzzle on descent" {
    for ([_]f32{ 0.6, 1, 1.8 }) |scale| {
        var d = Delver.spawn(mathx.zero3, 0.72, scale, 0.35);
        const tip = v3(0, -0.04, 0.30);
        d.elapsed = 0.10;
        d.pose();
        const neutral = foe.markOn(d.xf[HEAD], mathx.addV(REST[MUZZLE], tip));
        try std.testing.expect(mathx.lenV(mathx.subV(neutral, foe.markOn(d.xf[MUZZLE], tip))) > 0.025 * scale);
        d.depth = 0.6;
        d.pose();
        for ([_]usize{ FAN_L, FAN_R }, [_]f32{ 1, -1 }) |fan, side| {
            const hinge = foe.markOn(d.xf[MUZZLE], REST[fan]);
            try std.testing.expect(mathx.lenV(mathx.subV(hinge, foe.markOn(d.xf[fan], mathx.zero3))) < 1e-5);
            const end = foe.markOn(d.xf[fan], v3(side * 0.25, 0, 0));
            const forward = mathx.normV(v3(d.xf[MUZZLE].m8, d.xf[MUZZLE].m9, d.xf[MUZZLE].m10));
            try std.testing.expect(mathx.dotV(mathx.subV(end, hinge), forward) < -0.175 * scale);
        }
    }
}

fn armMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, -0.02, 0.02), v3(side * 0.12, -0.14, 0.44), 0.19, 0.125, 16, HIDE_LO);
    return b.toMesh();
}

fn clawMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.05, -0.09, 0.40), 0.125, 0.10, 12, HIDE_LO);
    art.mottled(&b, v3(side * 0.05, -0.10, 0.42), v3(0.172, 0.12, 0.158), 10, 16, HIDE_LO, SNOUT, 7);
    for (0..NAILS.len) |i| {
        const base = nailLine(side, i)[0];
        b.addCapsule(v3(side * 0.035, -0.007, 0.23), base, 0.038, 0.057, 9, HIDE);
    }
    b.setMat(.plain);
    // **NONE ENDS IN A POINT** — a blunt capsule cap; what reads as sharp is the TAPER (0.062 to 0.020) and the hook.
    for (NAILS, 0..) |c, i| {
        const line = nailLine(side, i);
        b.addBlob(v3(line[0].x, line[0].y + 0.01, line[0].z - 0.02), v3(c[6] * 1.13, c[6] * 1.08, c[6] * 1.16), 7, 14, HIDE_LO);
        b.addCapsule(line[0], line[1], c[6], c[6] * 0.72, 11, CLAW);
        const ridge = v3(0, c[6] * 0.88, 0);
        b.addCapsule(mathx.addV(line[0], ridge), mathx.addV(line[1], mathx.scaleV(ridge, 0.76)), c[6] * 0.16, c[6] * 0.10, 7, CLAW_LT);
        b.addCapsule(line[1], line[2], c[6] * 0.72, c[7], 11, CLAW);
        b.addBlob(line[2], v3(c[7] * 1.03, c[7] * 1.03, c[7] * 1.05), 5, 9, CLAW_LT);
    }
    return b.toMesh();
}

fn hindMesh(lower: bool) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(mathx.zero3, if (lower) HIND_LOWER else HIND_UPPER, if (lower) 0.105 else 0.15, if (lower) 0.075 else 0.105, 12, HIDE_LO);
    return b.toMesh();
}

fn footMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, 0, 0.055), v3(0.13, 0.07, 0.17), 9, 16, HIDE_LO);
    for ([_]f32{ -1, 0, 1 }) |s| {
        const end = v3(s * 0.077, -0.031, 0.235 - 0.033 * @abs(s));
        b.addCapsule(v3(s * 0.055, -0.012, 0.14), end, 0.044, 0.033, 8, SNOUT);
        b.addCapsule(end, mathx.addV(end, v3(0.01 * s, -0.023, 0.05)), 0.022, 0.010, 7, CLAW);
    }
    return b.toMesh();
}
fn tailMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, 0, 0), v3(0, -0.06, -0.34), 0.17, 0.10, 12, HIDE_LO);
    b.addBlob(v3(0, -0.08, -0.40), v3(0.10, 0.09, 0.10), 7, 14, HIDE_LO);
    return b.toMesh();
}

fn moundMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x50110);
    b.setMat(.stone);
    b.addBlob(v3(0, -0.62, 0.08), v3(0.74, 1.30, 1.06), 6, 14, SOIL);
    b.addBlob(v3(0.10, -0.60, -0.32), v3(0.50, 1.12, 0.56), 5, 11, SOIL_DK);
    b.addBlob(v3(-0.08, -0.62, 0.48), v3(0.42, 1.16, 0.42), 5, 11, SOIL);
    var i: i32 = 0;
    while (i < 11) : (i += 1) {
        const a = rng.angle();
        const rr = rng.range(0.30, 0.80);
        const sz = rng.range(0.09, 0.19);
        b.addBlob(
            v3(mathx.cosf(a) * rr * 0.62, rng.range(0.16, 0.52), mathx.sinf(a) * rr * 1.05),
            v3(sz, sz * 1.5, sz),
            4,
            9,
            if (rng.float() < 0.5) SOIL_DK else SOIL,
        );
    }
    return b.toMesh();
}

test "IT STAYS DOWN, and it comes up under him" {
    var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    const hero = v3(0, 0, 9.0);
    d.debugDive();
    var under: f32 = 0;
    var burst = false;
    var fr: u32 = 0;
    while (fr < 60 * 20) : (fr += 1) {
        _ = d.update(1.0 / 60.0, hero, 400, .{});
        if (d.state == .under) under += 1.0 / 60.0;
        if (d.state == .burst) {
            burst = true;
            break;
        }
    }
    try std.testing.expect(burst);
    try std.testing.expect(under >= UNDER_MIN);
    try std.testing.expect(mathx.distXZ(d.pos, hero) < BURST_R);
    try std.testing.expect(mathx.distXZ(d.pos, mathx.zero3) > 4.0);
}

test "TWO WAYS OUT OF THE BURROW: under him it BURSTS, out in front of him it PLOUGHS" {
    {
        var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
        const hero = v3(0, 0, 6.0);
        d.debugDive();
        var fr: u32 = 0;
        while (fr < 60 * 20 and d.state != .surge and d.state != .plough) : (fr += 1) {
            _ = d.update(1.0 / 60.0, hero, 400, .{});
        }
        try std.testing.expectEqual(State.surge, d.state);
    }
    {
        var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
        var hero = v3(0, 0, 4.5);
        d.debugDive();
        var fr: u32 = 0;
        while (fr < 60 * 20 and d.state != .surge and d.state != .plough) : (fr += 1) {
            hero.z += heromod.SPRINT_SPEED_BANK * (1.0 / 60.0);
            _ = d.update(1.0 / 60.0, hero, 400, .{});
        }
        try std.testing.expectEqual(State.plough, d.state);
        try std.testing.expect(d.depth >= UNDER_DEPTH - 1e-3);
    }
}

test "SUBMERGED IT IS UNDER THE GROUND AT EVERY SCALE THE MAP CAN POST, not just at 1" {
        // Scale-invariant (`depth` is scale-1 metres, `ride()` scales it): this walks the band, so a reader who "fixes" the apparent gap by scaling `depth` at its writers is told a 0.5 delver surfaces.
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, 1.4, wf.FOE_SCALE_HI }) |sc| {
        var d = Delver.spawn(mathx.zero3, 0, sc, 0.3);
        d.debugDive();
        var fr: u32 = 0;
        while (fr < 60 * 6 and !d.deep()) : (fr += 1) _ = d.update(1.0 / 60.0, v3(0, 0, 1.2), 400, .{});
        try std.testing.expect(d.deep());
        const c = d.centerWorld();
        try std.testing.expect(c.y + d.hurtRadius() < d.pos.y);
    }
}

test "THE PLOUGH IS A LINE, and stepping off it is the whole counter" {
    const struck = struct {
        fn at(off: f32) bool {
            var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
            const hero = v3(off, 0, 6.0);
            d.debugPlough();
            var fr: u32 = 0;
            while (fr < 60 * 4) : (fr += 1) {
                if (d.update(1.0 / 60.0, hero, 400, .{})) |h| return h.dmg == PLOUGH_HIT.dmg;
                if (d.state == .heave) return false;
            }
            return false;
        }
    }.at;
    try std.testing.expect(struck(0));
    try std.testing.expect(struck(PLOUGH_R * 0.5));
    try std.testing.expect(!struck(PLOUGH_R + foe.HERO_R + 1.0));
    try std.testing.expect(PLOUGH_HIT.stance < BURST_HIT.stance);
}

test "THE CLAW COMES BACK — the surfaced window is a trade now, not a free hit" {
    try std.testing.expect(RAKE_WIND < CLAW_WIND);
    var seen = false;
    var s: u32 = 0;
    while (s < 24 and !seen) : (s += 1) {
        var d = Delver.spawn(mathx.zero3, 0, 1.0, @as(f32, @floatFromInt(s)) / 24.0);
        const hero = v3(0, 0, 1.4);
        d.debugClaw();
        var fr: u32 = 0;
        while (fr < 60 * 3) : (fr += 1) {
            _ = d.update(1.0 / 60.0, hero, 400, .{});
            if (d.state == .rake) seen = true;
            if (d.state == .rake or d.state == .recover) break;
        }
    }
    try std.testing.expect(seen);

    var far = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    const gone = v3(0, 0, CLAW_BAND + 4.0);
    far.debugClaw();
    var fr: u32 = 0;
    while (fr < 60 * 3) : (fr += 1) {
        _ = far.update(1.0 / 60.0, gone, 400, .{});
        try std.testing.expect(far.state != .rake);
        if (far.state == .recover) break;
    }
}

test "THE COOLDOWN IS SURFACE TIME — the burrow does not spend the dial that gates it" {
    try std.testing.expect(UNDER_MIN + SURGE_DUR + BURST_RISE + BURST_RECOVER > DIVE_CD * 0.5);
    var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    const hero = v3(0, 0, 3.0);
    d.debugDive();
    var fr: u32 = 0;
    while (fr < 60 * 30 and d.state != .heave) : (fr += 1) _ = d.update(1.0 / 60.0, hero, 400, .{});
    try std.testing.expectEqual(State.heave, d.state);
    try std.testing.expect(d.diveCd > DIVE_CD * 0.8);
}

test "A BLOW ON THE RISE DOES NOT HAUL IT OUT OF THE GROUND" {
    var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    d.state = .burst;
    d.t = 0;
    d.depth = UNDER_DEPTH * 0.6;
    const was = d.depth;
    d.stagger(true);
    try std.testing.expectApproxEqAbs(was, d.depth, 1e-5);
    _ = d.update(1.0 / 60.0, v3(0, 0, 3), 400, .{});
    try std.testing.expect(d.depth < was);
    try std.testing.expect(d.depth > was - 0.4);
}

test "SUBMERGED IT CANNOT BE STRUCK, and the sword answers it the moment it breaks the surface" {
    var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    const hero = v3(0, 0, 3.0);
    const sword = foe.Blade{
        .active = true,
        .r = 0.2,
        .a = v3(-1.2, 0.9, 0),
        .b = v3(1.2, 0.2, 0),
        .a0 = v3(-1.2, 0.9, 0),
        .b0 = v3(1.2, 0.2, 0),
        .hit = .{ .dmg = 20, .poise = 30 },
    };
    d.debugDive();
    var fr: u32 = 0;
    while (fr < 60 * 8 and d.state != .under) : (fr += 1) _ = d.update(1.0 / 60.0, hero, 400, .{});
    try std.testing.expectEqual(State.under, d.state);
    const hitsWhenDown = d.hits;
    fr = 0;
    while (fr < 60) : (fr += 1) {
        d.hitLatch = false;
        _ = d.update(1.0 / 60.0, hero, 400, sword);
    }
    try std.testing.expectEqual(hitsWhenDown, d.hits);
    d.depth = 0;
    d.state = .idle;
    d.hitLatch = false;
    d.pos = mathx.zero3;
    d.pose();
    d.tryHit(sword);
    try std.testing.expect(d.hits > hitsWhenDown);
}

test "THE DIVE IS A LEAP AND THE ROOTS REFUSE IT — at the choose AND at the launch" {
    try std.testing.expectEqual(Choice.dive, classify(6.0, 1.0, true, true, false, false));
    try std.testing.expectEqual(Choice.walk, classify(6.0, 1.0, true, true, true, false));
    try std.testing.expectEqual(Choice.claw, classify(CLAW_BAND - 0.2, 1.0, true, false, true, false));
    try std.testing.expectEqual(Choice.rest, classify(AGGRO_R + 1.0, 1.0, true, true, false, false));

    var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    d.debugDive();
    var fr: u32 = 0;
    while (fr < 60 * 2 and d.state == .dive and d.t < DIVE_WIND * 0.5) : (fr += 1) {
        _ = d.update(1.0 / 60.0, v3(0, 0, 5), 400, .{});
    }
    d.root.grab();
    fr = 0;
    while (fr < 60 * 2 and d.state == .dive) : (fr += 1) _ = d.update(1.0 / 60.0, v3(0, 0, 5), 400, .{});
    try std.testing.expect(d.state != .under);
    try std.testing.expectApproxEqAbs(@as(f32, 0), d.depth, 1e-5);
}

test "THE BURST IS A RING ROUND THE HOLE, and standing off it is the whole counter" {
    var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    d.state = .surge;
    d.t = SURGE_DUR;
    d.depth = UNDER_DEPTH;
    var on = d;
    var hit: ?combat.Hit = null;
    var fr: u32 = 0;
    while (fr < 30 and hit == null) : (fr += 1) hit = on.update(1.0 / 60.0, v3(0.4, 0, 0.3), 400, .{});
    try std.testing.expect(hit != null);
    try std.testing.expectEqual(BURST_HIT.dmg, hit.?.dmg);
    var off = d;
    hit = null;
    fr = 0;
    while (fr < 30 and hit == null) : (fr += 1) hit = off.update(1.0 / 60.0, v3(0, 0, BURST_R + 1.2), 400, .{});
    try std.testing.expect(hit == null);
}

test "BOTH STROKES ARE PARRYABLE AND THE BURST IS NOT, and the window is the game's own lead" {
    try std.testing.expect(foe.PARRY_LEAD < CLAW_WIND * 0.5);
    try std.testing.expect(foe.PARRY_LEAD < RAKE_WIND * 0.5);
    var d = Delver.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    const step = 1.0 / 600.0;
    const Stroke = struct { state: State, wind: f32, strike: f32 };
    for ([_]Stroke{
        .{ .state = .claw, .wind = CLAW_WIND, .strike = CLAW_STRIKE },
        .{ .state = .rake, .wind = RAKE_WIND, .strike = RAKE_STRIKE },
    }) |a| {
        var open: f32 = -1;
        var shut: f32 = -1;
        var elapsed: f32 = 0;
        d.state = a.state;
        while (elapsed <= a.wind + a.strike) : (elapsed += step) {
            d.t = elapsed;
            if (d.parryable() != null) {
                if (open < 0) open = elapsed;
                shut = elapsed;
            }
        }
        try std.testing.expect(open > 0);
        try std.testing.expectApproxEqAbs(a.wind, shut, 3.0 * step);
        try std.testing.expectApproxEqAbs(foe.PARRY_LEAD, shut - open, 3.0 * step);
    }
    for ([_]State{ .idle, .walk, .recover, .dive, .under, .surge, .plough, .burst, .heave, .stunlight, .stunheavy, .dead }) |s| {
        d.state = s;
        d.t = 0;
        try std.testing.expect(d.parryable() == null);
        d.t = SURGE_DUR - foe.PARRY_LEAD * 0.5;
        try std.testing.expect(d.parryable() == null);
    }
}

test "A CAUGHT CLAW NEVER ARRIVES" {
    var d = Delver.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    const hero = v3(0, 0, 2.0);
    d.state = .claw;
    d.t = CLAW_WIND - foe.PARRY_LEAD * 0.5;
    d.parry = .{ .live = true, .at = hero, .facing = 0 };
    d.takeParry(false);
    try std.testing.expect(!d.parried and d.state == .claw);
    d.parry = .{ .live = true, .at = hero, .facing = std.math.pi };
    d.takeParry(false);
    try std.testing.expect(!d.parried and d.parry.pending != null);
    d.t = CLAW_WIND + CLAW_STRIKE * 0.5;
    d.takeParry(true);
    try std.testing.expect(d.parried);
    try std.testing.expect(d.state == .stunlight or d.state == .stunheavy);
    try std.testing.expect(d.clawCd > 0);
}

test "EVERY REACH IS MEASURED, NOT ARGUED — the claw arrives inside what `parryable` promises" {
    var d = Delver.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    d.state = .claw;
    var far: f32 = 0;
    var elapsed: f32 = 0;
    while (elapsed <= CLAW_WIND + CLAW_STRIKE) : (elapsed += 1.0 / 240.0) {
        d.t = elapsed;
        d.updateClaw(1.0 / 240.0, v3(0, 0, 3));
        d.poseStep(1.0 / 240.0);
        d.pose();
        const seg = d.clawSeg();
        far = mathx.maxF(far, mathx.distXZ(d.pos, seg[1]));
    }
    std.debug.print("\n  delver claw arrives at {d:.2} m against a declared {d:.2}; band {d:.2}, hero held {d:.2} out\n", .{ far, CLAW_REACH, CLAW_BAND, BODY_R + foe.HERO_R });
    try std.testing.expect(far <= CLAW_REACH);
    try std.testing.expect(far > CLAW_REACH * 0.9);
    try std.testing.expect(CLAW_BAND > BODY_R + foe.HERO_R + 0.3);
    var high: f32 = 0;
    var rise: f32 = CLAW_WIND;
    while (rise <= CLAW_WIND + CLAW_STRIKE) : (rise += 1.0 / 240.0) {
        d.t = rise;
        d.updateClaw(1.0 / 240.0, v3(0, 0, 3));
        d.poseStep(1.0 / 240.0);
        d.pose();
        for (d.clawSeg()) |q| high = mathx.maxF(high, q.y - d.pos.y);
    }
    std.debug.print("  …and the rake tops out at {d:.2} m (his knee is ~0.50, his chest 1.12)\n", .{high});
    try std.testing.expect(high > 0.60);
}

test "IT WALKS ITS LIMBS OFF DISTANCE, and a wandered one goes home" {
    var d = Delver.spawn(mathx.ground(6, 0), 0, 1.0, 0.3);
    d.home = mathx.zero3;
    d.diveCd = 999;
    var fr: u32 = 0;
    while (fr < 60 * 20) : (fr += 1) {
        _ = d.update(1.0 / 60.0, v3(0, 0, 60), 400, .{});
        d.diveCd = 999;
    }
    try std.testing.expect(mathx.distXZ(d.pos, d.home) < HOME_R + 0.6);
    try std.testing.expect(d.gait > 1.0);
}

test "hurt in its own coin: a bolt earths through it, the cold stiffens it, fire smoulders" {
    const bolt = combat.Hit{ .elem = combat.elems(.{ .lightning = 20 }) };
    var v = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS);
    _ = v.hit(bolt);
    try std.testing.expect(v.hp < HP_MAX - 26.0);
    var f = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS);
    _ = f.hit(combat.Hit{ .elem = combat.elems(.{ .fire = 20 }) });
    try std.testing.expect(f.hp > HP_MAX - 17.0);
}

test "THE SURFACE TELL IS A BUILDING SPRAY, NOT A SWELLING DOME — the mound holds and the earth escalates" {
    var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    d.enter(.surge);
    var rates: [3]f32 = undefined;
    for ([_]f32{ 0.1, 0.5, 0.95 }, 0..) |frac, i| {
        d.t = SURGE_DUR * frac;
        d.updateSurge(0);
        try std.testing.expectApproxEqAbs(MOUND_TRAVEL_R, d.moundR, 1e-5);
        try std.testing.expectApproxEqAbs(MOUND_TRAVEL_H, d.moundH, 1e-5);
        rates[i] = lerpF(SURGE_SPRAY_0, SURGE_SPRAY_1, d.surgeK);
    }
    try std.testing.expect(rates[1] > rates[0] * 2.0);
    try std.testing.expect(rates[2] > rates[1] * 3.0);
    try std.testing.expect(rates[2] > SURGE_SPRAY_1 * 0.85);
    std.debug.print("\n  delver surge: spray {d:.0} -> {d:.0} -> {d:.0} clods/s, mound held at r {d:.2}\n", .{ rates[0], rates[1], rates[2], d.moundR });
    d.enterIdle(0.2);
    try std.testing.expectApproxEqAbs(@as(f32, 0), d.surgeK, 1e-6);
}

test "IT IS VICIOUS ON ITS FEET TOO — it runs him down and its stroke comes round again quickly" {
    try std.testing.expect(CHASE_SPEED > heromod.RUN_SPEED_BANK);
    try std.testing.expect(CHASE_SPEED < heromod.SPRINT_SPEED_BANK);
    try std.testing.expect(WALK_SPEED < heromod.RUN_SPEED_BANK);
    const cycle = CLAW_WIND + CLAW_STRIKE + CLAW_RECOVER + CLAW_CD;
    try std.testing.expect(cycle < 2.2);
    try std.testing.expect(CLAW_WIND >= foe.TELL_MIN);
    try std.testing.expect(foe.PARRY_LEAD < CLAW_WIND * 0.5);
    std.debug.print("  delver surface: chases {d:.2} m/s (hero runs {d:.2}, sprints {d:.2}), claw cycle {d:.2} s\n", .{
        CHASE_SPEED, heromod.RUN_SPEED_BANK, heromod.SPRINT_SPEED_BANK, cycle,
    });
}

test "THE STROKE CROSSES A MAN STANDING IN FRONT — every range inside its own band lands" {
    var dist: f32 = BODY_R + foe.HERO_R;
    var worst: f32 = 0;
    while (dist <= CLAW_BAND + 1e-3) : (dist += 0.05) {
        var d = Delver.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
        const hero = v3(0, 0, dist);
        d.clawCd = 0;
        d.decide(dist);
        try std.testing.expectEqual(State.claw, d.state);
        var landed = false;
        var closest: f32 = 1e9;
        var el: f32 = 0;
        while (el < CLAW_WIND + CLAW_STRIKE + RAKE_WIND + RAKE_STRIKE) : (el += 1.0 / 60.0) {
            if (d.update(1.0 / 60.0, hero, 400, .{}) != null) landed = true;
            for (d.clawSeg()) |q| {
                const lo = v3(hero.x, hero.y + foe.HERO_LOW, hero.z);
                const hi = v3(hero.x, hero.y + foe.HERO_HIGH, hero.z);
                closest = @min(closest, mathx.lenV(mathx.subV(q, mathx.closestOnSegV(q, lo, hi))));
            }
        }
        worst = mathx.maxF(worst, closest);
        try std.testing.expect(landed);
    }
    std.debug.print("\n  delver claw crosses him at every range out to {d:.2} m (worst pass {d:.2} against a {d:.2} m blade)\n", .{ CLAW_BAND, worst, CLAW_SWEEP_R });
    try std.testing.expect(worst <= CLAW_SWEEP_R);

    var d = Delver.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    d.state = .claw;
    var lo: f32 = 1e9;
    var hi: f32 = -1e9;
    var t: f32 = CLAW_WIND;
    while (t <= CLAW_WIND + CLAW_STRIKE) : (t += 1.0 / 240.0) {
        d.t = t;
        d.updateClaw(1.0 / 240.0, v3(0, 0, 3));
        d.poseStep(1.0 / 240.0);
        d.pose();
        const tip = d.clawSeg()[1];
        lo = @min(lo, tip.x);
        hi = @max(hi, tip.x);
    }
    std.debug.print("  ...and the tip sweeps x {d:.2} -> {d:.2}, through its own axis\n", .{ lo, hi });
    try std.testing.expect(lo < 0 and hi > 0);
}

test "IT DIGS UP A ROCK AND THROWS IT FROM RANGE — a long tell, a long clock, never inside its own claw, and the lob lands where the man stood" {
    const dt: f32 = 1.0 / 120.0;
    try std.testing.expectEqual(Choice.claw, classify(CLAW_BAND - 0.2, 1.0, true, false, false, true));
    try std.testing.expectEqual(Choice.dive, classify(ROCK_MIN + 1.0, 1.0, true, true, false, true));
    try std.testing.expectEqual(Choice.dig, classify(ROCK_MIN + 1.0, 1.0, true, false, false, true));
    try std.testing.expectEqual(Choice.walk, classify(ROCK_MIN - 0.5, 1.0, true, false, false, true));
    try std.testing.expectEqual(Choice.rest, classify(AGGRO_R + 1.0, 1.0, true, false, false, true));

    var d = Delver.spawn(mathx.zero3, 0, 1.0, 0.3);
    d.leash.noteSeen();
    d.diveCd = 99;
    d.rockCd = 0;
    const hero = mathx.ground(0, 10.0);
    var t: f32 = 0;
    var dug: ?f32 = null;
    var threwAt: f32 = 0;
    var threw: u32 = 0;
    var from = mathx.zero3;
    while (t < 6.0) : (t += dt) {
        _ = d.update(dt, hero, 400.0, .{});
        if (d.state == .dig and dug == null) dug = t;
        if (d.threw) {
            threw += 1;
            threwAt = t;
            from = d.throwFrom;
        }
    }
    try std.testing.expectEqual(@as(u32, 1), threw);
    try std.testing.expect(threwAt - dug.? >= foe.TELL_MIN * 3.0);
    try std.testing.expect(d.rockCd > ROCK_CD * 0.8);
    try std.testing.expect(from.y > d.pos.y + 0.6);

    var a = archermod.launchShaft(from, v3(hero.x, hero.y + 0.3, hero.z), ROCK_SPEED, ROCK_HIT, true, .rock);
    var flight: f32 = 0;
    while (a.live and !a.stuck and flight < 5.0) : (flight += dt) _ = archermod.stepShaft(&a, 0, &.{}, dt);
    const miss = mathx.distXZ(a.pos, hero);
    std.debug.print("\n  delver rock: dug at {d:.2} s, threw at {d:.2} s from {d:.2} m up, {d:.2} s in the air, landed {d:.2} m off the man (ring {d:.1} m)\n", .{ dug.?, threwAt, from.y, flight, miss, ROCK_SPLASH_R });
    try std.testing.expect(a.stuck);
    try std.testing.expect(miss < ROCK_SPLASH_R);
}

test "delver rock sits in both claws without stretching either arm" {
    for ([_]f32{ 0.5, 1, 1.8, 2 }) |size| {
        for ([_]f32{ 30, 60, 144 }) |fps| {
            var d = Delver.spawn(v3(3, 0, -4), 0.8, size, 0.3);
            d.diveCd = 100;
            d.rockCd = 100;
            d.enter(.dig);
            var releases: usize = 0;
            for (0..@intFromFloat(fps * 2.8)) |_| {
                _ = d.update(1 / fps, v3(3, 0, 7), 400, .{});
                if (!d.rockHeld and !d.threw) continue;
                for ([_]usize{ ARML, ARMR }, [_]usize{ CLAWL, CLAWR }, [_]f32{ 1, -1 }) |ai, ci, side| {
                    const shoulder = foe.markOn(d.xf[ai], mathx.zero3);
                    const elbow = foe.markOn(d.xf[ci], mathx.zero3);
                    const palm = foe.markOn(d.xf[ci], nailLine(side, 1)[1]);
                    try std.testing.expectApproxEqAbs(mathx.lenV(REST[ci]) * size, mathx.lenV(mathx.subV(elbow, shoulder)), 0.001);
                    try std.testing.expectApproxEqAbs(mathx.lenV(nailLine(side, 1)[1]) * size, mathx.lenV(mathx.subV(palm, elbow)), 0.001);
                    const gap = mathx.lenV(mathx.subV(palm, d.rockWorld()));
                    if (@abs(gap - ROCK_R * size) > 0.025 * size) std.debug.print("rock grip size {d} fps {d} t {d:.3} gap {d:.3} expected {d:.3}\n", .{ size, fps, d.t, gap, ROCK_R * size });
                    try std.testing.expectApproxEqAbs(ROCK_R * size, gap, 0.025 * size);
                }
                if (d.threw) {
                    releases += 1;
                    try std.testing.expect(!d.rockHeld);
                    try std.testing.expect(mathx.lenV(mathx.subV(d.throwFrom, d.rockWorld())) < 0.0001);
                }
            }
            try std.testing.expectEqual(@as(usize, 1), releases);
        }
    }
}

test "delver both claw strokes cross their whole choice band at all sizes and frame rates" {
    for ([_]f32{ 0.5, 1, 1.8, 2 }) |size| {
        for ([_]f32{ 30, 60, 144 }) |fps| {
            for ([_]bool{ false, true }) |rake| {
                for (0..9) |i| {
                    const dist = lerpF(BODY_R * size + foe.HERO_R, clawBand(size), @as(f32, @floatFromInt(i)) / 8);
                    var d = Delver.spawn(mathx.zero3, 0, size, 0.3);
                    if (rake) d.debugRake() else d.debugClaw();
                    d.raked = true;
                    var hit = false;
                    const hero = v3(0, 0, dist);
                    for (0..@intFromFloat(fps * 1.2)) |_| {
                        if (d.state == .recover) break;
                        if (d.update(1 / fps, hero, 400, .{}) != null) hit = true;
                    }
                    if (!hit) std.debug.print("claw miss size {d} fps {d} rake {} range {d:.2}\n", .{ size, fps, rake, dist });
                    try std.testing.expect(hit);
                }
            }
        }
    }
}

test "delver surfaced paws and claws stay above the floor" {
    for ([_]f32{ 0.5, 1, 2 }) |size| {
        for (0..7) |mode| {
            var d = Delver.spawn(mathx.zero3, 0, size, 0.3);
            d.diveCd = 100;
            d.rockCd = 100;
            switch (mode) {
                0 => d.debugClaw(),
                1 => d.debugRake(),
                2 => d.stagger(true),
                3 => d.debugKill(),
                4 => d.enter(.walk),
                else => {},
            }
            d.raked = true;
            var low: f32 = 1e9;
            for (0..240) |_| {
                const hero = if (mode == 4) v3(0, 0, 12) else v3(0, 0, 90);
                _ = d.update(1.0 / 120.0, hero, 400, .{});
                if (d.gone) break;
                const fs = foe.rigScale(d.scale, d.fade);
                for ([_]usize{ FOOTL, FOOTR }) |bi| low = @min(low, foe.markOn(d.xf[bi], mathx.zero3).y - 0.07 * fs);
                for ([_]usize{ CLAWL, CLAWR }, [_]f32{ 1, -1 }) |bi, side| {
                    for (NAILS, 0..) |c, i| {
                        const line = nailLine(side, i);
                        for (line, 0..) |point, j| low = @min(low, foe.markOn(d.xf[bi], point).y - (if (j == 2) c[7] else c[6]) * fs);
                    }
                }
            }
            if (low < -0.025 * size) std.debug.print("floor mode {d} size {d} lowest {d:.3}\n", .{ mode, size, low });
            try std.testing.expect(low >= -0.025 * size);
        }
    }
}
test "delver plough travels the authored curve exactly and cannot hit another floor" {
    const travel = UNDER_SPEED * 0.45 * PLOUGH_WIND + PLOUGH_SPEED * PLOUGH_DUR * ploughIntegral(1);
    for ([_]f32{ 0.5, 1, 2 }) |size| {
        for ([_]f32{ 30, 60, 144 }) |fps| {
            var d = Delver.spawn(mathx.zero3, 0, size, 0.3);
            d.debugPlough();
            while (d.state == .plough) _ = d.update(1 / fps, v3(0, 0, 90), 400, .{});
            try std.testing.expectApproxEqAbs(travel * size, d.pos.z, 0.001);
            try std.testing.expectApproxEqAbs(travel / STRIDE, d.gait, 0.002);
        }
        var d = Delver.spawn(mathx.zero3, 0, size, 0.3);
        d.pos.z = 2;
        try std.testing.expect(d.furrowed(mathx.zero3, v3(0, 0, 1)));
        try std.testing.expect(!d.furrowed(mathx.zero3, v3(0, 3, 1)));
        try std.testing.expect(!d.furrowed(mathx.zero3, v3(0, -3, 1)));
        d.enter(.burst);
        d.updateBurst(1.0 / 60.0, v3(0, BURST_R * size + 1, 2));
        try std.testing.expect(d.heroHit == null);
    }
}

test "delver interrupts stay continuous and cancel the outgoing blow or stone" {
    const dt: f32 = 1.0 / 120.0;
    for ([_]bool{ false, true }) |rock| {
        var d = Delver.spawn(mathx.zero3, 0, 1, 0.3);
        if (rock) d.enter(.dig) else d.debugClaw();
        const hero = if (rock) v3(0, 0, 10) else v3(0, 0, 1.4);
        var contacted = false;
        for (0..300) |_| {
            var probe = d;
            const hit = probe.update(dt, hero, 400, .{});
            if ((rock and probe.threw) or (!rock and hit != null)) {
                const center = probe.centerWorld();
                const blade = foe.Blade{ .active = true, .a = center, .b = center, .a0 = center, .b0 = center, .r = 0.2, .hit = .{ .dmg = 1, .stance = 100 } };
                const old = d.posed;
                const predicted = foe.markOn(probe.xf[CLAWR], CLAW_TIP);
                try std.testing.expect(d.update(dt, hero, 400, blade) == null);
                try std.testing.expect(d.staggered());
                try std.testing.expect(!d.threw and !d.rockHeld);
                for (d.posed, old) |now, was| try std.testing.expect(@abs(now - was) < 0.45);
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(d.xf[CLAWR], CLAW_TIP), predicted)) < 0.0001);
                _ = d.update(0.0001, v3(0, 0, 90), 400, .{});
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(d.xf[CLAWR], CLAW_TIP), predicted)) < 0.02);
                for (d.posed, old) |now, was| try std.testing.expect(@abs(now - was) < 0.7);
                contacted = true;
                break;
            }
            d = probe;
        }
        try std.testing.expect(contacted);
    }
}

test "delver hurt volume follows the rearing body and excludes empty side space" {
    var d = Delver.spawn(mathx.zero3, 0, 1, 0.3);
    d.stagger(true);
    for (0..40) |_| _ = d.update(1.0 / 120.0, v3(0, 0, 90), 400, .{});
    for (HULLS) |hull| {
        const at = foe.markOn(d.xf[hull.bone], hull.center);
        try std.testing.expect(d.hullTouches(at, at, 0.01));
        try std.testing.expect(mathx.lenV(mathx.subV(at, d.centerWorld())) < d.hurtRadius());
    }
    const side = v3(0.8, 0.45, 0);
    try std.testing.expect(!d.hullTouches(side, side, 0.05));
    const blade = foe.Blade{ .active = true, .a = side, .b = side, .a0 = side, .b0 = side, .r = 0.05, .hit = .{ .dmg = 1 } };
    d.tryHit(blade);
    try std.testing.expectEqual(@as(u32, 0), d.hits);
}
