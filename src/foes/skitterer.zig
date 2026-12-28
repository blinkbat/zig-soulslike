const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");
const heromod = @import("../play/hero.zig");
const archermod = @import("archer.zig");
const wolf = @import("wolf.zig");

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


pub const W: f32 = 0.62;

pub var AGGRO_R: f32 = 15.0;
const HOME_R: f32 = 1.0;

const BODY_R: f32 = 0.42;
/// THE SPHERE IS THE CAGE, AND THE BLADE IS DELIBERATELY OUTSIDE IT. Measured: the cage runs 0 to 1.06 W and the
/// spine's base to 1.8 W, while the reared tip stands at 3.5 W. Centre 0.90 W, radius 1.00 W spans -0.10 W to 1.90 W.
const HURT_R: f32 = 1.00;
const CENTER_F: f32 = 0.90;
const TOP_F: f32 = 3.60;

/// Half the ravager's HP, poise under the hero's LIGHT poke (10), so every single connection interrupts the slice.
const HP_MAX: f32 = 46.0;
const POISE_MAX: f32 = 7.0;
const STANCE_MAX: f32 = 22.0;
/// Dry bone and marrow: nothing to freeze (the skeleton family's own 60-75 cold), nothing to poison, and no wet mass or metal for lightning to find.
const RESISTS = combat.resists(.{ .fire = -55, .cold = 70, .lightning = 0, .chaos = 50 });

pub var SOULS: u32 = 120;
pub var SOULS_RAISED: u32 = 30;

const DEATH_DUR = archermod.DEATH_DUR;
const DISS_DUR = archermod.DISS_DUR;
const DISSOLVE = archermod.DISSOLVE;

const CHIP_SPRAY = archermod.boneChips(0.85);
const CHIP_LIGHT = 8;
const CHIP_HEAVY = 13;
const CHIP_DEATH = 15;
const NPART = 48;
comptime {
    std.debug.assert(NPART >= foe.hitParts(CHIP_HEAVY) + foe.hitParts(CHIP_DEATH) + foe.WOUND_PARTS);
}

const SLICE_WIND: f32 = 0.52;
const SLICE_STRIKE: f32 = 0.16;
const SLICE_RECOVER: f32 = 0.54;
const SLICE_COOL: f32 = 1.30;
/// Where the tip arrives, measured off the posed rig rather than argued (the ogre's club law) — the test prints it. The trigger ring is shorter, so it commits with him already inside.
const SLICE_R: f32 = 1.62;
const SLICE_TRIGGER_R: f32 = 1.35;
/// A share of the trigger ring, not a distance of its own. Under 1, so a creature that has arrived is already committed rather than shuffling on the boundary.
const STOP_FRAC: f32 = 0.72;
const TIP_R: f32 = 0.19;
const SLICE_HIT = combat.Hit{ .dmg = 27, .poise = 18, .stance = 9 };

comptime {
    std.debug.assert(SLICE_WIND >= foe.TELL_MIN);
    std.debug.assert(SLICE_TRIGGER_R < SLICE_R);
    std.debug.assert(SLICE_COOL > SLICE_STRIKE + SLICE_RECOVER);
}

/// Degrees the spine chain lays BACK across the wind. Huge because the creature is small: at 34 the blade moved less than the hero's own shoulder does walking.
const REAR_BACK: f32 = 62.0;
const SLICE_THROUGH: f32 = 158.0;
const SLICE_SETTLE: f32 = 0.62;

/// IT WILL NOT WALK INTO A FLAME — and a blow breaks that outright (`foe.shyOfFlame`). The share is the standard's, one number for every light-shy body.
const SHY_SPEED: f32 = RUN_SPEED * foe.SHY_SHARE;

const RUN_SPEED: f32 = 6.4;
const IDLE_SPEED: f32 = 1.6;
const ACCEL: f32 = 16.0;
const TURN_RATE: f32 = 7.2;
const GAIT_BLEND: f32 = 11.0;

/// `RUN_SPEED / STRIDE` and nothing else: at 0.52 m that was 12.3 waves a second under a body travelling 6.4 m/s. At 1.10 m it is 5.8 a second.
const STRIDE: f32 = 1.10;
/// Fraction of the wave each rib is DOWN. Over 0.5 by a wide margin — with six legs and a metachronal wave most are always planted, which is what stops it hopping.
const RIB_DUTY: f32 = 0.68;
/// 0.5 is a trot; a third, with the side lag, spreads SIX phases evenly — the alternating-tripod stagger every real hexapod walks on.
const RIB_LAG: f32 = 1.0 / 3.0;
const RIB_SIDE_LAG: f32 = 0.5;

pub const SHOVE = foe.Push{ .light = 1.05, .heavy = 2.40 };
const SHOVE_DECAY: f32 = 8.0;

const PAIRS = 3;
const LEGS = PAIRS * 2;
const FALSE_RIBS = 5;

pub const KEEL = 0;
pub const SP0 = 1;
pub const SP1 = 2;
pub const SP2 = 3;
pub const SP3 = 4;
pub const BLADE = 5;
const LEG0 = 6;
pub const N = LEG0 + LEGS * 2;

/// `2 * i` is the rib's upper bone (on the keel) and `2 * i + 1` its lower (the one that plants).
fn ribUp(i: usize) usize {
    return LEG0 + i * 2;
}
fn ribLo(i: usize) usize {
    return LEG0 + i * 2 + 1;
}
/// +1 its left, -1 its right.
fn ribSide(i: usize) f32 {
    return if (i < PAIRS) 1.0 else -1.0;
}
fn ribPair(i: usize) usize {
    return if (i < PAIRS) i else i - PAIRS;
}

const CAGE_Z = [PAIRS]f32{ 0.58, 0.04, -0.54 };
const RIB_ROOT_X: f32 = 0.11;
const RIB_KNEE_X: f32 = 0.83;
const RIB_KNEE_Y: f32 = 0.91;
const RIB_FOOT_X: f32 = 0.80;
const PAIR_REACH = [PAIRS]f32{ 1.06, 0.90, 0.98 };

const SPINE_AT = [5]rl.Vector3{
    v3(0, 1.06, -0.62),
    v3(0, 1.78, -0.78),
    v3(0, 2.48, -0.58),
    v3(0, 2.96, -0.16),
    v3(0, 3.15, 0.38),
};

fn restPose() [N]rl.Vector3 {
    var r: [N]rl.Vector3 = undefined;
    r[KEEL] = v3(0, 1.0, 0);
    inline for (.{ SP0, SP1, SP2, SP3, BLADE }, 0..) |b, i| r[b] = SPINE_AT[i];
    for (0..LEGS) |i| {
        const side = ribSide(i);
        const p = ribPair(i);
        const z = CAGE_Z[p];
        r[ribUp(i)] = v3(side * RIB_ROOT_X, 1.0, z);
        r[ribLo(i)] = v3(side * RIB_KNEE_X * PAIR_REACH[p], RIB_KNEE_Y, z * 1.06);
    }
    for (&r) |*p| p.* = v3(p.x * W, p.y * W, p.z * W);
    return r;
}

const Rib = struct {
    upper: rl.Vector3,
    lower: rl.Vector3,
    foot: rl.Vector3,
    upperLen: f32,
    lowerLen: f32,
    thick: f32,
};

const RIB = blk: {
    @setEvalBranchQuota(5000);
    const rest = restPose();
    var ribs: [LEGS]Rib = undefined;
    for (&ribs, 0..) |*rib, i| {
        const pair = ribPair(i);
        const thick = mathx.lerpF(0.058, 0.044, @as(f32, @floatFromInt(pair)) / (PAIRS - 1)) * W;
        const foot = v3(RIB_FOOT_X * PAIR_REACH[pair] * ribSide(i) * W, thick * 0.44, CAGE_Z[pair] * 1.12 * W);
        const upper = mathx.subV(rest[ribLo(i)], rest[ribUp(i)]);
        const lower = mathx.subV(foot, rest[ribLo(i)]);
        rib.* = .{ .upper = upper, .lower = lower, .foot = foot, .upperLen = mathx.lenV(upper), .lowerLen = mathx.lenV(lower), .thick = thick };
    }
    break :blk ribs;
};

const BONE = archermod.BONE;
const BONE_DK = archermod.BONE_DK;
const BONE_LT = archermod.BONE_LT;
const EYE_GREEN = rgba(98, 190, 96, 96);
const PUPIL = rgba(14, 18, 12, 255);
const EYE_TRAIL = rgba(150, 212, 142, 255);
const MARROW = rgba(58, 46, 38, 255);
const SINEW = rgba(96, 82, 62, 220);

pub const State = enum { idle, move, slice, hurt, dead };

pub const Model = struct {
    mesh: [N]rl.Mesh,
    headShut: rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "skitterer");
        return .{ .mesh = buildMeshes(), .headShut = headShutMesh(), .mat = mat };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, s: *const Skitterer) void {
        const shut = s.eyeShut();
        for (0..N) |i| rl.drawMesh(if (i == BLADE and shut) self.headShut else self.mesh[i], self.mat, s.xf[i]);
    }
};

pub const Skitterer = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    parry: foe.Parry = .{},
    glare: foe.Glare = .{},

    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,
    state: State = .idle,
    t: f32 = 0,
    phase: f32 = 0,
    elapsed: f32 = 0,
    speed: f32 = 0,
    speedS: f32 = 0,
    sliceCool: f32 = 0,
    bornRaised: bool = false,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    dealt: bool = false,
    heroHit: ?combat.Hit = null,
    heavyStun: bool = false,
    parried: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    justDied: bool = false,
    reared: bool = false,
    sliced: bool = false,
    yelped: bool = false,

    fade: f32 = 0,
    gone: bool = false,

    parts: [NPART]foe.Particle = [_]foe.Particle{.{}} ** NPART,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),

    tipWas: [2]rl.Vector3 = .{ mathx.zero3, mathx.zero3 },
    trail: foe.Trail(18) = .{},

    rest: [N]rl.Vector3 = undefined,
    xf: [N]rl.Matrix = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Skitterer {
        var s = Skitterer{
            .pos = home,
            .home = home,
            .facing = faceYaw,
            .scale = scale,
            .seed = seed,
            .rest = restPose(),
        };
        s.fxRng = foe.fxStream(seed, 44851.0, 0x5C17);
        s.phase = mathx.wrap01(seed * 7.31);
        s.pose();
        s.tipWas = s.tipSeg();
        return s;
    }

    pub fn kind(_: *const Skitterer) wf.FoeKind {
        return .bone_skitterer;
    }

    pub fn centerWorld(self: *const Skitterer) rl.Vector3 {
        return foe.bodyPoint(self.pos, CENTER_F * W, self.scale, 0);
    }
    /// **THE MARK RIDES THE CAGE, NOT THE BLADE**: the tip travels 158 degrees of arc in 0.16 s, and a reticle on it would be unaimable. Off `KEEL` so it still rides the POSE.
    pub fn lockPoint(self: *const Skitterer) rl.Vector3 {
        return foe.markOn(self.xf[KEEL], v3(0, 0.10 * W, 0));
    }
    pub fn topWorld(self: *const Skitterer) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * W, self.scale, 0);
    }
    pub fn hurtRadius(self: *const Skitterer) f32 {
        return HURT_R * W * self.scale;
    }
    pub fn bodyR(self: *const Skitterer) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Skitterer) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Skitterer) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Skitterer) bool {
        return self.state == .hurt or self.state == .dead;
    }
    pub fn airborne(_: *const Skitterer) bool {
        return false;
    }
    pub fn flashFrac(self: *const Skitterer) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn soulValue(self: *const Skitterer) u32 {
        return if (self.bornRaised) SOULS_RAISED else SOULS;
    }
    pub fn stature(self: *const Skitterer) f32 {
        return W * self.scale;
    }

    pub fn tipSeg(self: *const Skitterer) [2]rl.Vector3 {
        const base = foe.markOn(self.xf[BLADE], v3(0, EYE_C.y, EYE_C.z - 0.26 * W));
        const tip = foe.markOn(self.xf[BLADE], v3(0, EYE_C.y, EYE_C.z + 0.24 * W));
        return .{ base, tip };
    }

    pub fn eyeShut(self: *const Skitterer) bool {
        return self.state == .slice and self.t < SLICE_WIND + SLICE_STRIKE;
    }

    /// -1 fully reared back to +1 fully through, zero outside the move, so the same channel poses the settle back to a standing spine. No second timer for either to read.
    pub fn sliceAmt(self: *const Skitterer) f32 {
        if (self.state != .slice) return 0;
        return foe.strokeAmt(self.t, SLICE_WIND, 0.88, SLICE_STRIKE, SLICE_RECOVER, SLICE_SETTLE);
    }

    pub fn navWant(self: *const Skitterer, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle and self.state != .move) return null;
        return foe.navChase(self, hero, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Skitterer, at: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, at, TURN_RATE, dt);
    }

    fn toImpact(self: *const Skitterer) ?f32 {
        if (self.state != .slice) return null;
        return SLICE_WIND + SLICE_STRIKE * 0.5 - self.t;
    }

    fn parryable(self: *const Skitterer) ?f32 {
        _ = foe.parryOpen(self, self.toImpact()) orelse return null;
        return foe.hurtReach(SLICE_R, self.scale);
    }

    fn takeParry(self: *Skitterer) void {
        const reach = self.parryable() orelse self.parry.reach() orelse return;
        const touching = self.state == .slice and self.t >= SLICE_WIND and self.t < SLICE_WIND + SLICE_STRIKE and
            foe.weaponReaches(self.tipWas, self.tipSeg(), self.parry.at, TIP_R * self.scale + foe.HERO_R);
        if (!foe.caught(self, reach, self.toImpact(), touching)) return;
        self.sliceCool = SLICE_COOL;
        self.chips(self.tipSeg()[1], mathx.dirXZ(self.pos, self.parry.at), 9, 3.0);
        self.enterStun(foe.parryBroke(self));
    }

    pub fn update(self: *Skitterer, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        self.justDied = false;
        self.heroHit = null;
        self.parried = false;
        self.reared = false;
        self.sliced = false;
        self.yelped = false;
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.tipWas = self.tipSeg();
        self.stateStep(dt, hero, bounds);
        if (self.state == .slice and self.t >= SLICE_WIND and self.t < SLICE_WIND + SLICE_STRIKE) {
            if (self.t - dt < SLICE_WIND) self.sliced = true;
            const seg = self.tipSeg();
            self.trail.push(seg[0], seg[1], self.tipWas[1], 0.25);
            self.tryReach(hero);
        }
        self.trail.age(dt);
        self.takeParry();
        self.tryHit(blade);
        return self.heroHit;
    }

    fn stateStep(self: *Skitterer, dt: f32, hero: rl.Vector3, bounds: f32) void {
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer grip.hold(&self.pos);

        self.t += dt;
        self.elapsed += dt;
        self.vit.tick(dt);
        self.sliceCool = mathx.maxF(0, self.sliceCool - dt);
        foe.tickBody(self, dt, hero, bounds, AGGRO_R, SHOVE_DECAY);

        if (self.state == .dead) {
            foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            self.speed = 0;
            self.settle(dt);
            return self.pose();
        }
        if (self.state == .hurt) {
            if (foe.stunOver(self, self.heavyStun)) self.state = .idle;
            self.speed = 0;
            self.settle(dt);
            return self.pose();
        }
        if (self.state == .slice) {
            if (self.t < SLICE_WIND) self.faceToward(hero, dt);
            self.speed = 0;
            if (self.t >= SLICE_WIND + SLICE_STRIKE + SLICE_RECOVER) {
                self.state = .idle;
                self.t = 0;
                self.sliceCool = SLICE_COOL;
                self.dealt = false;
            }
            self.settle(dt);
            return self.pose();
        }

        const sensed = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        const hunting = sensed <= AGGRO_R;
        const round = foe.postWant(self, dt, sensed, AGGRO_R);
        const want = if (hunting) hero else (round orelse foe.homeFor(self));
        const gap = mathx.distXZ(self.pos, want);
        const stop: f32 = if (hunting) stopR(foe.HERO_R, self.scale) else if (round != null) foe.ARRIVE else HOME_R;

        if (hunting and gap <= triggerR(foe.HERO_R, self.scale) and self.sliceCool <= 0) {
            self.state = .slice;
            self.t = 0;
            self.dealt = false;
            self.speed = 0;
            self.reared = true;
        } else if (foe.shyOfFlame(self)) {
            self.faceToward(hero, dt);
            self.speed = mathx.approach(self.speed, SHY_SPEED, ACCEL * dt);
            const back = foe.shyStep(self, dt, bounds, self.speed);
            self.phase = mathx.wrap01(self.phase - back / (STRIDE * self.scale));
            self.state = if (back > 0) .move else .idle;
        } else if (gap > stop) {
            self.faceToward(self.nav.aim(self.pos, want), dt);
            const wantSpeed: f32 = if (hunting) RUN_SPEED else IDLE_SPEED;
            self.speed = mathx.approach(self.speed, wantSpeed, ACCEL * dt);
            const step = self.speed * dt;
            mathx.stepXZ(&self.pos, mathx.headingDir(self.facing), step, bounds);
            self.phase = mathx.wrap01(self.phase + step / (STRIDE * self.scale));
            self.state = .move;
        } else {
            self.faceToward(want, dt);
            self.speed = mathx.approach(self.speed, 0, ACCEL * dt);
            self.state = .idle;
        }
        self.settle(dt);
        self.pose();
    }

    fn settle(self: *Skitterer, dt: f32) void {
        self.speedS = mathx.approach(self.speedS, self.speed, GAIT_BLEND * dt);
    }

    fn tryReach(self: *Skitterer, hero: rl.Vector3) void {
        if (self.dealt) return;
        if (!foe.weaponReaches(self.tipWas, self.tipSeg(), hero, TIP_R * self.scale + foe.HERO_R)) return;
        self.heroHit = SLICE_HIT;
        self.dealt = true;
        self.leash.noteCombat();
    }

    pub fn tryHit(self: *Skitterer, blade_: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade_) orelse return;
        const heavy = foe.wounded(self, s, blade_, SHOVE);
        self.chips(s.contact, s.dir, if (heavy) CHIP_HEAVY else CHIP_LIGHT, if (heavy) 3.0 else 2.1);
        switch (s.reaction) {
            .death => {
                self.chips(s.contact, s.dir, CHIP_DEATH, 2.6);
                self.enterDeath();
            },
            .heavy => self.enterStun(true),
            .light => self.enterStun(false),
            .none => {},
        }
    }

    fn chips(self: *Skitterer, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32) void {
        foe.ownSpray(self, at, dir, n, spd, self.scale, CHIP_SPRAY);
    }

    fn enterStun(self: *Skitterer, heavy: bool) void {
        self.state = .hurt;
        self.t = 0;
        self.heavyStun = heavy;
        self.dealt = false;
        self.trail.reset();
        self.yelped = true;
    }

    fn enterDeath(self: *Skitterer) void {
        if (self.state == .dead) return;
        self.state = .dead;
        self.t = 0;
        self.justDied = true;
        self.trail.reset();
    }

    pub fn stagger(self: *Skitterer, heavy: bool) void {
        self.enterStun(heavy);
    }

    pub fn stageGather(self: *Skitterer, u: f32) void {
        self.state = .slice;
        self.t = mathx.clampF(u, 0, 1) * (SLICE_WIND + SLICE_STRIKE);
        self.pose();
        self.tipWas = self.tipSeg();
    }

    pub fn drawFx(self: *const Skitterer) void {
        foe.drawParticles(&self.parts);
        if (self.state == .slice) self.trail.draw(0.16, EYE_TRAIL, 0.55);
    }

    pub fn draw(self: *const Skitterer, model: *const Model) void {
        if (self.gone) return;
        model.draw(self);
    }

    pub fn pose(self: *Skitterer) void {
        if (!foe.posed(self)) return;
        const s = foe.rigScale(self.scale, self.fade);
        const m = mathx.clampF(self.speedS / RUN_SPEED, 0, 1);
        const react: f32 = if (self.state == .hurt) foe.stunCurve(self.t, self.heavyStun) else 0;
        const fall: f32 = if (self.state == .dead) mathx.clampF(self.t / (DEATH_DUR * 0.7), 0, 1) else 0;
        const k = self.sliceAmt();

        const roll = mathx.sinf(self.phase * std.math.tau) * 5.0 * m;
        const heave = mathx.sinf(self.phase * std.math.tau) * 0.030 * W * m;
        const pitch = 16.0 * k - 22.0 * react;
        const sink = (0.34 * W * fall) + (0.05 * W * react);

        var wx: [N]rl.Matrix = undefined;
        wx[KEEL] = mul3(
            mul(scaleM(s, s, s), mul(rx(-pitch), rz(roll + 74.0 * mathx.smoothstep(0, 1, fall)))),
            mul(tr(0, (self.rest[KEEL].y + heave - sink) * s, 0), ry(mathx.degrees(self.facing))),
            heromod.rootAt(self.pos),
        );

        const drive = SLICE_THROUGH * 0.5 * (k + 1.0) - REAR_BACK;
        const bend = [4]f32{ 0.42, 0.28, 0.19, 0.11 };
        const stepPhase = self.phase * std.math.tau + 0.7;
        inline for (.{ SP0, SP1, SP2, SP3 }, 0..) |b, i| {
            const parent = if (i == 0) KEEL else b - 1;
            const lag = @as(f32, @floatFromInt(i)) * 0.42;
            const sway = mathx.sinf(stepPhase - lag) * 5.5 * m;
            heromod.setJoint(&wx, &self.rest, b, parent, mul(
                rx(-drive * bend[i] - 12.0 * react * bend[i] / bend[0]),
                ry(sway * bend[i] / bend[0]),
            ));
        }
        const cant = 9.0 * art.glance(self.elapsed * 0.87, self.seed) * (1 - m) * (1 - fall) * (1 - @abs(k));
        heromod.setJoint(&wx, &self.rest, BLADE, SP3, mul(rx(-drive * 0.10), rz(cant)));

        self.poseRibs(&wx, s, m, react, fall);
        self.xf = wx;
    }

    fn poseRibs(self: *const Skitterer, wx: *[N]rl.Matrix, s: f32, m: f32, react: f32, fall: f32) void {
        const base = mul3(scaleM(s, s, s), ry(mathx.degrees(self.facing)), heromod.rootAt(self.pos));
        const travel = mathx.smoothstep(0, IDLE_SPEED, self.speedS);
        for (RIB, 0..) |rib, i| {
            const side = ribSide(i);
            const ph = mathx.wrap01(self.phase + RIB_LAG * @as(f32, @floatFromInt(ribPair(i))) + (if (side < 0) RIB_SIDE_LAG else 0));
            const u = @max(0, (ph - RIB_DUTY) / (1 - RIB_DUTY));
            const lift = mathx.sinf(std.math.pi * u);
            const along = 0.5 * RIB_DUTY - ph + u * u * (3 - 2 * u);
            const toe = foe.markOn(base, v3(
                rib.foot.x * (1 - 0.64 * fall + 0.10 * react),
                rib.foot.y + W * (0.22 * lift * lift * m + 0.35 * fall),
                rib.foot.z + STRIDE * along * travel,
            ));
            const root = foe.markOn(wx[KEEL], mathx.subV(self.rest[ribUp(i)], self.rest[KEEL]));
            const pole = mathx.subV(foe.markOn(base, v3(side, 0.3, CAGE_Z[ribPair(i)] * 0.36)), self.pos);
            const chain = mathx.twoBone(root, toe, rib.upperLen * s, rib.lowerLen * s, pole);
            wx[ribUp(i)] = foe.alongBone(base, rib.upper, mathx.subV(chain.joint, root), root);
            wx[ribLo(i)] = foe.alongBone(base, rib.lower, mathx.subV(chain.end, chain.joint), chain.joint);
        }
    }
};

/// Both rings ride the body (`foe.triggerBand`, shipped at 1): the slice is swept off a scaled tip.
pub fn triggerR(quarryR: f32, scale: f32) f32 {
    return foe.triggerBand(SLICE_TRIGGER_R + quarryR, 1.0, scale);
}
fn stopR(quarryR: f32, scale: f32) f32 {
    return foe.triggerBand(SLICE_TRIGGER_R * STOP_FRAC + quarryR, 1.0, scale);
}
comptime {
    std.debug.assert(stopR(foe.HERO_R, 1.0) < triggerR(foe.HERO_R, 1.0));
}

const EYE_C = v3(0, 0.05 * W, 0.10 * W);

const CAP_N = wf.MAX_PER_KIND;

pub const Clatter = struct {
    model: Model,
    band: [CAP_N]Skitterer = undefined,
    n: usize = 0,
    raised: u32 = 0,
    raiseRng: mathx.Rng = mathx.Rng.init(0x5C17),

    pub fn init(shader: rl.Shader) Clatter {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Clatter) []Skitterer {
        return self.band[0..self.n];
    }
    pub fn liveConst(self: *const Clatter) []const Skitterer {
        return self.band[0..self.n];
    }
    pub fn reset(self: *Clatter, m: *const wf.Map) void {
        foe.resetGroup(Skitterer, &self.band, &self.n, m, .bone_skitterer);
        self.raised = 0;
        self.raiseRng = mathx.Rng.init(0x5C17);
    }
    pub fn clear(self: *Clatter) void {
        self.n = 0;
        self.raised = 0;
    }
    pub fn setShader(self: *Clatter, sh: rl.Shader) void {
        self.model.setShader(sh);
    }

    pub fn raise(self: *Clatter, at: rl.Vector3, faceYaw: f32) void {
        const seed = self.raiseRng.float() * 64.0;
        for (self.live()) |*sk| {
            if (!sk.gone) continue;
            sk.* = Skitterer.spawn(at, faceYaw, 1.0, seed);
            foe.armStats(sk, .bone_skitterer);
            sk.bornRaised = true;
            self.raised += 1;
            return;
        }
        if (self.n >= CAP_N) return;
        self.band[self.n] = Skitterer.spawn(at, faceYaw, 1.0, seed);
        foe.armStats(&self.band[self.n], .bone_skitterer);
        self.band[self.n].bornRaised = true;
        self.n += 1;
        self.raised += 1;
    }

    pub fn update(self: *Clatter, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        return foe.groupBlow(self.live(), dt, hero, bounds, blade);
    }
    pub fn draw(self: *const Clatter, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Clatter) void {
        for (self.liveConst()) |*sk| sk.drawFx();
    }
    pub fn pierce(self: *Clatter, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn setParry(self: *Clatter, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Clatter) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn anyDied(self: *const Clatter) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Clatter) u32 {
        return foe.soulsEach(self.liveConst());
    }
    pub fn totalHits(self: *const Clatter) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Clatter) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn buildMeshes() [N]rl.Mesh {
    return foe.boneMeshes(N, restPose(), buildBone);
}

fn headBase(b: *Builder, rng: *mathx.Rng) void {
    for ([_]f32{ -1, 1 }) |s| {
        const spur = v3(s * 0.31 * W, 0.046 * W, -0.12 * W);
        b.addCapsule(v3(s * 0.15 * W, 0, 0), spur, 0.045 * W, 0.029 * W, 8, BONE_DK);
        b.addCapsule(spur, v3(s * 0.267 * W, 0.148 * W, -0.25 * W), 0.031 * W, 0.007 * W, 8, BONE);
    }
    b.addBlob(v3(0, 0.005 * W, -0.055 * W), v3(0.195 * W, 0.150 * W, 0.130 * W), 6, 9, BONE);
    b.addBlob(v3(EYE_C.x, EYE_C.y, EYE_C.z - 0.058 * W), v3(0.268 * W, 0.158 * W, 0.085 * W), 6, 10, BONE_LT);
    inline for (.{ 1.0, -1.0 }) |sgn| {
        const rr = 0.040 * W * rng.range(0.90, 1.10);
        b.addCapsule(
            v3(-0.250 * W, EYE_C.y + sgn * 0.030 * W, EYE_C.z + 0.012 * W),
            v3(-0.012 * W, EYE_C.y + sgn * 0.152 * W, EYE_C.z + 0.048 * W),
            rr,
            rr * 0.85,
            6,
            if (sgn > 0) BONE else BONE_DK,
        );
        b.addCapsule(
            v3(-0.012 * W, EYE_C.y + sgn * 0.152 * W, EYE_C.z + 0.048 * W),
            v3(0.250 * W, EYE_C.y + sgn * 0.030 * W, EYE_C.z + 0.012 * W),
            rr * 0.85,
            rr,
            6,
            if (sgn > 0) BONE else BONE_DK,
        );
    }
}

fn headShutMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x5C17 + @as(u64, BLADE));
    b.setMat(.plain);
    headBase(&b, &rng);
    b.addBlob(EYE_C, v3(0.238 * W, 0.132 * W, 0.096 * W), 6, 10, BONE_LT);
    b.addCapsule(
        v3(-0.195 * W, EYE_C.y + 0.012 * W, EYE_C.z + 0.086 * W),
        v3(0.195 * W, EYE_C.y - 0.012 * W, EYE_C.z + 0.086 * W),
        0.014 * W,
        0.011 * W,
        5,
        MARROW,
    );
    return b.toMesh();
}

fn vertebra(b: *Builder, rng: *mathx.Rng, at: rl.Vector3, dir: rl.Vector3, len: f32, r: f32, fins: bool) void {
    const to = v3(at.x + dir.x * len, at.y + dir.y * len, at.z + dir.z * len);
    b.addCapsule(at, to, r, r * 0.86, 8, BONE);
    const n: i32 = @max(2, @as(i32, @intFromFloat(len / (r * 2.4))));
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const u = (@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(n));
        const c = v3(at.x + dir.x * len * u, at.y + dir.y * len * u, at.z + dir.z * len * u);
        const wobble = rng.range(0.82, 1.22);
        b.addBlob(c, v3(r * 1.28 * wobble, r * 0.84, r * 1.04 * wobble), 6, 10, BONE_LT);
        for ([_]f32{ -1, 1 }) |side| {
            const root = mathx.addV(c, v3(side * r * 0.73, 0, 0));
            const end = mathx.addV(c, v3(side * r * 1.92 * wobble, -r * 0.51, -r * 0.85));
            b.addCapsule(root, end, r * 0.42, r * 0.18, 7, BONE_DK);
        }
        if (fins) b.addCapsule(
            c,
            v3(c.x + rng.signed() * r * 0.30, c.y + r * 1.55 * rng.range(0.72, 1.25), c.z - r * 0.55),
            r * 0.34,
            r * 0.12,
            5,
            BONE_DK,
        );
    }
}

fn buildBone(b: *Builder, i: usize, rest: [N]rl.Vector3) void {
    var rng = mathx.Rng.init(0x5C17 + @as(u64, @intCast(i)));
    b.setMat(.plain);
    switch (i) {
        KEEL => {
            b.addCapsule(v3(0, 0, CAGE_Z[PAIRS - 1] * W * 1.05), v3(0, 0, CAGE_Z[0] * W * 1.05), 0.115 * W, 0.135 * W, 9, BONE);
            b.addBlob(v3(0, -0.055 * W, 0.05 * W), v3(0.150 * W, 0.085 * W, 0.62 * W), 7, 8, BONE_DK);
            b.addBlob(v3(0, -0.010 * W, -0.30 * W), v3(0.100 * W, 0.060 * W, 0.28 * W), 6, 7, MARROW);
            for (0..PAIRS) |p| {
                const z = CAGE_Z[p] * W;
                b.addBlob(v3(0, 0.055 * W, z), v3(0.135 * W * rng.range(0.86, 1.14), 0.070 * W, 0.085 * W), 5, 7, BONE_LT);
            }
            var f: u32 = 0;
            while (f < FALSE_RIBS) : (f += 1) {
                const t = (@as(f32, @floatFromInt(f)) + 0.5) / @as(f32, FALSE_RIBS);
                const z = mathx.lerpF(CAGE_Z[0] + 0.10, CAGE_Z[PAIRS - 1] - 0.06, t) * W;
                const drop = (0.40 + 0.13 * mathx.sinf(t * std.math.pi)) * W * rng.range(0.94, 1.06);
                const out = (0.36 + 0.14 * mathx.sinf(t * std.math.pi)) * W * rng.range(0.92, 1.08);
                const r = mathx.lerpF(0.042, 0.030, t) * W;
                inline for (.{ 1.0, -1.0 }) |side| {
                    const knee = v3(side * out * 0.86, -drop * 0.42, z + 0.02 * W * rng.signed());
                    const foot = v3(side * out, -drop, z + 0.03 * W * rng.signed());
                    b.addCapsule(v3(side * 0.075 * W, 0.010 * W, z), knee, r, r * 0.86, 6, BONE);
                    b.addCapsule(knee, foot, r * 0.86, r * 0.52, 6, BONE_LT);
                    b.addBlob(foot, v3(r * 0.80, r * 0.66, r * 0.80), 4, 6, BONE_DK);
                }
            }
        },
        SP0, SP1, SP2, SP3 => {
            const nextAt = rest[i + 1];
            const off = mathx.subV(nextAt, rest[i]);
            const len = mathx.lenV(off);
            const dir = if (len > 1e-5) mathx.scaleV(off, 1.0 / len) else v3(0, 1, 0);
            const r: f32 = switch (i) {
                SP0 => 0.105 * W,
                SP1 => 0.092 * W,
                SP2 => 0.078 * W,
                else => 0.062 * W,
            };
            vertebra(b, &rng, mathx.zero3, dir, len * 0.98, r, i != SP3);
            if (i != SP0) {
                for ([_]f32{ -1, 1 }) |side| {
                    const tendon = v3(side * 0.82 * r, 0, 0.45 * r);
                    b.addCapsule(tendon, mathx.addV(off, mathx.scaleV(tendon, 0.72)), r * 0.19, r * 0.14, 7, SINEW);
                }
            }
            if (i == SP0) {
                b.addBlob(v3(0, 0.02 * W, 0.05 * W), v3(0.155 * W, 0.130 * W, 0.150 * W), 6, 8, BONE);
                b.addBlob(v3(0.075 * W, -0.02 * W, 0.02 * W), v3(0.060 * W, 0.090 * W, 0.075 * W), 5, 6, SINEW);
                b.addBlob(v3(-0.075 * W, -0.02 * W, 0.02 * W), v3(0.060 * W, 0.090 * W, 0.075 * W), 5, 6, SINEW);
            }
        },
        BLADE => {
            headBase(b, &rng);
            b.addBlob(EYE_C, v3(0.245 * W, 0.140 * W, 0.100 * W), 7, 12, EYE_GREEN);
            b.addBlob(v3(EYE_C.x, EYE_C.y + 0.005 * W, EYE_C.z + 0.088 * W), v3(0.051 * W, 0.111 * W, 0.038 * W), 9, 14, PUPIL);
            b.addBlob(mathx.addV(EYE_C, v3(-0.027 * W, 0.058 * W, 0.120 * W)), v3(0.022 * W, 0.021 * W, 0.012 * W), 5, 8, BONE_LT);
        },
        else => {
            const leg = (i - LEG0) / 2;
            const lower = ((i - LEG0) % 2) == 1;
            const side = ribSide(leg);
            const rib = RIB[leg];
            const thick = rib.thick;
            if (!lower) {
                const off = rib.upper;
                const mid = v3(off.x * 0.52 + side * 0.10 * W, off.y * 0.60, off.z);
                b.addCapsule(mathx.zero3, mid, thick, thick * 0.92, 7, BONE);
                b.addCapsule(mid, off, thick * 0.92, thick * 0.80, 7, BONE_LT);
                b.addBlob(mathx.zero3, v3(thick * 1.5, thick * 1.4, thick * 1.7), 5, 6, BONE_DK);
            } else {
                const tip = rib.lower;
                b.addBlob(mathx.zero3, v3(thick, thick * 1.11, thick), 6, 9, BONE_LT);
                const spur = v3(side * thick * 2.2, thick * 1.6, -thick * 1.5);
                b.addCapsule(mathx.zero3, spur, thick * 0.7, thick * 0.24, 7, BONE_DK);
                const mid = v3(tip.x * 0.55 + side * 0.06 * W, tip.y * 0.42, tip.z * 0.55);
                b.addCapsule(mathx.zero3, mid, thick * 0.80, thick * 0.62, 7, BONE);
                b.addCapsule(mid, tip, thick * 0.62, thick * 0.30, 6, BONE_LT);
                b.addBlob(tip, v3(thick * 0.52, thick * 0.44, thick * 0.52), 4, 6, BONE_DK);
            }
        },
    }
}

test "IT IS A FOE, NOT A SPIRIT — its own tether, its own souls, and it answers for its own kind" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    try std.testing.expectEqual(wf.FoeKind.bone_skitterer, s.kind());
    try std.testing.expectEqual(foe.Nature.undead, foe.traitsOf(s.kind()).nature);
    try std.testing.expect(s.alive() and !s.dying() and !s.staggered());
    try std.testing.expect(s.hurtRadius() > s.bodyR());
    try std.testing.expect(s.topWorld().y > s.centerWorld().y);
    const markOut = mathx.lenV(mathx.subV(s.centerWorld(), s.lockPoint()));
    std.debug.print("\n  skitterer mark stands {d:.2} m off the hurt centre (sphere r {d:.2}, body r {d:.2})\n", .{ markOut, s.hurtRadius(), s.bodyR() });
    try std.testing.expect(markOut < s.hurtRadius());
    s.vit.hp = 0;
    s.enterDeath();
    try std.testing.expect(s.dying() and s.justDied);
}

test "THE HURT SPHERE IS THE CAGE — you hit the body, and the blade over it is only ever a threat" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    const c = s.centerWorld();
    const r = s.hurtRadius();
    const restTip = s.tipSeg()[1];
    std.debug.print("\n  cage centre {d:.2} m, sphere r {d:.2} m ({d:.2}..{d:.2}); blade tip {d:.2} m up\n", .{ c.y, r, c.y - r, c.y + r, restTip.y });
    // THE GAIT'S OWN FREQUENCY, WHICH IS WHAT READ AS FREAKY — `RUN_SPEED / STRIDE` and nothing else. Under 7 a second, or the cage buzzes instead of loping.
    const waveHz = RUN_SPEED / STRIDE;
    try std.testing.expect(waveHz < 7.0);
    try std.testing.expect(c.y - r <= 0.02);
    try std.testing.expect(c.y + r > s.rest[SP1].y);
    s.stageGather(1.0);
    try std.testing.expect(mathx.lenV(mathx.subV(s.tipSeg()[1], s.centerWorld())) > r);
    try std.testing.expect(r > s.bodyR());
}

test "DRY BONE: fire is the answer to it, cold is not, and lightning finds nothing to run down" {
    var burnt = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    const fire = combat.Hit{ .elem = combat.elems(.{ .fire = 20 }) };
    const cold = combat.Hit{ .elem = combat.elems(.{ .cold = 20 }) };
    const levin = combat.Hit{ .elem = combat.elems(.{ .lightning = 20 }) };
    try std.testing.expect(burnt.vit.damageFrom(fire) > 20.0 * 1.4);
    try std.testing.expect(burnt.vit.damageFrom(cold) < 20.0 * 0.4);
    try std.testing.expectApproxEqAbs(@as(f32, 20.0), burnt.vit.damageFrom(levin), 1e-4);
}

test "ANY CONNECTION INTERRUPTS IT — poise under the hero's lightest swing" {
    var light = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    try std.testing.expect(POISE_MAX < heromod.ATK_LIGHT_HIT.poise);
    try std.testing.expect(light.vit.hit(heromod.ATK_LIGHT_HIT) != .none);
}

test "six planted rib tips hold still through a stride of keel roll and heave" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1, wf.FOE_SCALE_HI }) |size| {
        var s = Skitterer.spawn(v3(2, 1, 3), 0.7, size, 0.3);
        for ([_]f32{ IDLE_SPEED, RUN_SPEED }) |speed| {
            s.speedS = speed;
            var last = [_]?rl.Vector3{null} ** LEGS;
            for (0..144) |tick| {
                s.phase = @as(f32, @floatFromInt(tick)) / 144;
                s.pos = mathx.addV(s.home, mathx.scaleV(mathx.headingDir(s.facing), STRIDE * size * s.phase));
                s.pose();
                for (RIB, 0..) |rib, i| {
                    const ph = mathx.wrap01(s.phase + RIB_LAG * @as(f32, @floatFromInt(ribPair(i))) + (if (ribSide(i) < 0) RIB_SIDE_LAG else 0));
                    const tip = foe.markOn(s.xf[ribLo(i)], rib.lower);
                    const knee = foe.markOn(s.xf[ribUp(i)], rib.upper);
                    try std.testing.expect(mathx.lenV(mathx.subV(knee, foe.markOn(s.xf[ribLo(i)], mathx.zero3))) < 0.0001);
                    if (ph < RIB_DUTY) {
                        try std.testing.expectApproxEqAbs(s.pos.y + rib.foot.y * size, tip.y, 0.0001);
                        if (last[i]) |prev| try std.testing.expect(mathx.lenV(mathx.subV(tip, prev)) < 0.0001);
                        last[i] = tip;
                    } else last[i] = null;
                }
            }
        }
    }
}

test "THE WAVE IS METACHRONAL — most of the six are always down, and never all at once" {
    const g = wolf.Gait{ .duty = RIB_DUTY, .lag = RIB_LAG };
    var minDown: usize = LEGS;
    var maxDown: usize = 0;
    var p: f32 = 0;
    while (p < 1.0) : (p += 1.0 / 120.0) {
        var down: usize = 0;
        for (0..LEGS) |i| {
            const ph = mathx.wrap01(p + RIB_LAG * @as(f32, @floatFromInt(ribPair(i))) + (if (ribSide(i) < 0) RIB_SIDE_LAG else 0));
            if (wolf.planted(ph, g)) down += 1;
        }
        minDown = @min(minDown, down);
        maxDown = @max(maxDown, down);
    }
    std.debug.print("\n  ribs down across one wave: {d}..{d} of {d}\n", .{ minDown, maxDown, LEGS });
    try std.testing.expect(minDown >= 4);
    try std.testing.expect(maxDown < LEGS);
}

test "IT IS THE FASTEST THING ON FOOT AND THE SLOWEST TO SWING" {
    try std.testing.expect(RUN_SPEED > wolf.GALLOP_SPEED);
    try std.testing.expect(SLICE_WIND > foe.TELL_MIN);
    std.debug.print("\n  skitterer: {d:.1} m/s chase against the wolf's {d:.1}; a {d:.2} s wind on a {d:.2} s strike\n", .{ RUN_SPEED, wolf.GALLOP_SPEED, SLICE_WIND, SLICE_STRIKE });
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    s.state = .slice;
    s.t = 0;
    try std.testing.expect(s.sliceAmt() <= 0);
    s.t = SLICE_WIND;
    try std.testing.expectApproxEqAbs(@as(f32, -1.0), s.sliceAmt(), 1e-3);
    s.t = SLICE_WIND + SLICE_STRIKE;
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), s.sliceAmt(), 1e-3);
}

test "THE SLICE IS COMMITTED AT THE END OF THE REAR — it aims while the spine lays back and not after" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    s.state = .slice;
    s.t = 0;
    const side = mathx.ground(5, 0);
    var t: f32 = 0;
    while (t < SLICE_WIND + 0.01) : (t += 1.0 / 60.0) _ = s.update(1.0 / 60.0, side, 200.0, .{});
    const aimed = s.facing;
    try std.testing.expect(@abs(mathx.wrapPi(aimed - mathx.headingXZ(mathx.dirXZ(s.pos, side)))) < 0.5);
    const behind = mathx.ground(-8, -6);
    while (t < SLICE_WIND + SLICE_STRIKE) : (t += 1.0 / 60.0) {
        _ = s.update(1.0 / 60.0, behind, 200.0, .{});
        try std.testing.expectApproxEqAbs(aimed, s.facing, 1e-5);
    }
}

test "IT CAN ACTUALLY HURT HIM — one slice lands exactly one blow, and the tip is what lands it" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    const hero = mathx.ground(0, 1.1);
    s.leash.noteSeen();
    var landed: usize = 0;
    var reared = false;
    var t: f32 = 0;
    while (t < 4.0) : (t += 1.0 / 60.0) {
        if (s.update(1.0 / 60.0, hero, 200.0, .{})) |h| {
            landed += 1;
            try std.testing.expectApproxEqAbs(SLICE_HIT.dmg, h.dmg, 1e-4);
        }
        if (s.reared) reared = true;
        if (landed > 0 and s.state != .slice) break;
    }
    try std.testing.expect(reared);
    try std.testing.expectEqual(@as(usize, 1), landed);
}

test "A SLICE AIMED PAST HIM MISSES — the swept tip is the hurt shape, not a yaw sector" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    const behind = mathx.ground(0, -1.2);
    s.stageGather(0.5);
    var t: f32 = 0;
    while (t < SLICE_STRIKE) : (t += 1.0 / 60.0) _ = s.update(1.0 / 60.0, behind, 200.0, .{});
    try std.testing.expect(s.heroHit == null);
    try std.testing.expect(!s.dealt);
}

test "THE BLADE ARRIVES INSIDE WHAT THE PARRY WINDOW PROMISES — measured off the pose, never argued" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    var worst: f32 = 0;
    var u: f32 = 0;
    while (u <= 1.0) : (u += 1.0 / 32.0) {
        s.stageGather(u);
        const seg = s.tipSeg();
        worst = mathx.maxF(worst, mathx.distXZ(s.pos, seg[1]));
    }
    const promised = foe.hurtReach(SLICE_R, s.scale);
    std.debug.print("\n  skitterer tip reaches {d:.2} m of ground; the parry promises {d:.2} m\n", .{ worst, promised });
    try std.testing.expect(worst <= promised);
    try std.testing.expect(worst > promised * 0.55);
}

test "A PARRIED SLICE IS DROPPED AND PAID FOR" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    s.stageGather(0.0);
    s.t = SLICE_WIND + SLICE_STRIKE * 0.5 - foe.PARRY_LEAD * 0.5;
    try std.testing.expect(s.parryable() != null);
    s.parry = .{ .live = true, .at = mathx.ground(0, 1.0), .facing = std.math.pi, .arc = combat.GUARD_ARC };
    s.takeParry();
    try std.testing.expect(!s.parried and s.parry.pending != null);
    for (0..20) |_| {
        try std.testing.expect(s.update(1.0 / 60.0, s.parry.at, 200, .{}) == null);
        if (s.parried) break;
    }
    try std.testing.expect(s.parried);
    try std.testing.expect(s.staggered());
    try std.testing.expect(s.sliceCool > 0);
}

test "THE INCOMING LATCH IS NOT THE OUTGOING ONE — one swing of his may not wound the same body twice" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    const swing = foe.Blade{
        .active = true,
        .r = 0.3,
        .a = v3(0, 0.6, -1.0),
        .b = v3(0, 0.6, 1.0),
        .a0 = v3(0, 0.6, -1.0),
        .b0 = v3(0, 0.6, 1.0),
        .hit = .{ .dmg = 4, .poise = 1 },
    };
    s.tryHit(swing);
    try std.testing.expectEqual(@as(u32, 1), s.hits);
    s.tryHit(swing);
    try std.testing.expectEqual(@as(u32, 1), s.hits);
}

test "A RAISED BODY IS A BODY — same spawn, and a dead slot is reused before the roster grows" {
    var c = Clatter{ .model = undefined };
    c.raise(mathx.ground(3, 4), 0.5);
    try std.testing.expectEqual(@as(usize, 1), c.n);
    try std.testing.expectEqual(@as(u32, 1), c.raised);
    try std.testing.expectEqual(wf.FoeKind.bone_skitterer, c.live()[0].kind());
    try std.testing.expectApproxEqAbs(@as(f32, 3), c.live()[0].home.x, 1e-5);
    c.band[0].gone = true;
    c.raise(mathx.ground(9, 9), 0);
    try std.testing.expectEqual(@as(usize, 1), c.n);
    try std.testing.expect(!c.live()[0].gone);
    try std.testing.expectApproxEqAbs(@as(f32, 9), c.live()[0].home.x, 1e-5);
    c.raise(mathx.ground(1, 1), 0);
    try std.testing.expectEqual(@as(usize, 2), c.n);
    try std.testing.expectEqual(@as(u32, 3), c.raised);
    for (c.live()) |*sk| try std.testing.expectEqual(SOULS_RAISED, sk.soulValue());
    const placed = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    try std.testing.expectEqual(SOULS, placed.soulValue());
}

test "A CLAWED BODY CARRIES THE BENCH'S POOLS — the same door the map's own placements go through" {
    const foestat = @import("foestat.zig");
    const i = @intFromEnum(wf.FoeKind.bone_skitterer);
    foestat.mult[i] = .{};
    defer foestat.mult[i] = .{};
    var placed = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    foe.armStats(&placed, .bone_skitterer);
    foestat.mult[i].hp = 2.0;

    var c = Clatter{ .model = undefined };
    c.raise(mathx.ground(3, 4), 0.5);
    try std.testing.expectEqual(2.0 * HP_MAX, c.live()[0].vit.hpMax);
    try std.testing.expectEqual(c.live()[0].vit.hpMax, c.live()[0].vit.hp);
}

test "A BIG PLACEMENT STILL ATTACKS — the rings ride the body, and the slice LANDS with the body held at `closestApproach`" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, 1.4, wf.FOE_SCALE_HI }) |sc| {
        var s = Skitterer.spawn(mathx.zero3, 0, sc, 0.3);
        const hero = mathx.ground(0, 9.0);
        const apart = foe.closestApproach(s.bodyR());
        var cut = false;
        var t: f32 = 0;
        while (t < 6.0 and !cut) : (t += 1.0 / 60.0) {
            s.leash.noteSeen();
            cut = s.update(1.0 / 60.0, hero, 200.0, .{}) != null;
            if (mathx.distXZ(s.pos, hero) < apart) {
                const back = mathx.dirXZ(hero, s.pos);
                s.pos = v3(hero.x + back.x * apart, s.pos.y, hero.z + back.z * apart);
            }
        }
        std.debug.print("  scale {d:.2}: held {d:.2} m off, trigger ring {d:.2} m, cut={}\n", .{ sc, mathx.distXZ(s.pos, hero), triggerR(foe.HERO_R, s.scale), cut });
        try std.testing.expect(cut);
    }
}

test "THE HEAD IS THE EYE, IT RIDES THE TOP OF THE STALK, AND THE BLINK IS THE TELL" {
    var s = Skitterer.spawn(mathx.zero3, 0, 1.0, 0.3);
    const standing = foe.markOn(s.xf[BLADE], EYE_C);
    try std.testing.expect(standing.y > s.rest[SP2].y);
    try std.testing.expect(standing.y > 2.6 * W);
    try std.testing.expect(!s.eyeShut());
    s.stageGather(SLICE_WIND / (SLICE_WIND + SLICE_STRIKE));
    try std.testing.expect(s.eyeShut());
    const reared = foe.markOn(s.xf[BLADE], EYE_C);
    const travel = mathx.lenV(mathx.subV(reared, standing));
    std.debug.print("\n  skitterer eye-head: {d:.2} m up standing, travels {d:.2} m shut through the wind; {d} legs\n", .{ standing.y, travel, LEGS });
    try std.testing.expect(travel > 0.5);
    s.state = .slice;
    s.t = SLICE_WIND + SLICE_STRIKE + 0.01;
    try std.testing.expect(!s.eyeShut());
    try std.testing.expectEqual(@as(usize, 6), LEGS);
}

test "THE CAGE IS LONGER THAN IT IS TALL AND WIDER THAN IT IS DEEP — a frame, not a barrel" {
    const rest = restPose();
    const long = (CAGE_Z[0] - CAGE_Z[PAIRS - 1]) * W;
    const wide = RIB_FOOT_X * 2.0 * W;
    const tall = rest[KEEL].y;
    std.debug.print("\n  skitterer cage: {d:.2} m long, {d:.2} m across the tips, keel at {d:.2} m; blade tip {d:.2} m\n", .{ long, wide, tall, rest[BLADE].y });
    try std.testing.expect(long > tall);
    try std.testing.expect(wide > long);
    try std.testing.expect(rest[BLADE].y > tall * 2.5);
    var same: usize = 0;
    for (PAIR_REACH, 0..) |a, i| {
        for (PAIR_REACH[i + 1 ..]) |c| {
            if (@abs(a - c) < 1e-4) same += 1;
        }
    }
    try std.testing.expect(same == 0);
}

test "A LIT TORCH HOLDS IT OFF, AND ONE BLOW UNDOES THAT" {
    const dt: f32 = 1.0 / 60.0;
    const hero = mathx.ground(0, 0);
    const flame = mathx.ground(0, 1.6);
    var s = Skitterer.spawn(mathx.ground(0, 7.0), 0, 1.0, 0.3);

    var t: f32 = 0;
    while (t < 1.5) : (t += dt) _ = s.update(dt, hero, 400, .{});
    try std.testing.expect(mathx.distXZ(s.pos, hero) < 7.0);

    const was = mathx.distXZ(s.pos, flame);
    s.glare = .{ .k = foe.SHY_ON + 0.05, .at = flame, .shy = true };
    t = 0;
    while (t < 1.5) : (t += dt) {
        _ = s.update(dt, hero, 400, .{});
        s.glare.at = flame;
    }
    const off = mathx.distXZ(s.pos, flame);
    std.debug.print("\n  skitterer: backs off {d:.2} m of flame in 1.5 s ({d:.2} -> {d:.2} m), at {d:.1} m/s against a run of {d:.1}\n", .{ off - was, was, off, SHY_SPEED, RUN_SPEED });
    try std.testing.expect(off > was);
    try std.testing.expect(SHY_SPEED < RUN_SPEED);

    s.leash.provoke();
    const before = mathx.distXZ(s.pos, hero);
    t = 0;
    while (t < 1.5) : (t += dt) {
        _ = s.update(dt, hero, 400, .{});
        s.glare.at = flame;
    }
    std.debug.print("  ...and struck it closes anyway: {d:.2} -> {d:.2} m\n", .{ before, mathx.distXZ(s.pos, hero) });
    try std.testing.expect(mathx.distXZ(s.pos, hero) < before);
}
