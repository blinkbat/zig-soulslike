const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const heromod = @import("../play/hero.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");
const sfx = @import("../core/audio.zig");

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
const approach = mathx.approach;
const setLocal = heromod.setHumanoid;


pub const H: f32 = 2.00;
const HIP_HALF = heromod.HIP_HALF * 0.88;
const SHOULDER_HALF = heromod.SHOULDER_HALF * 0.92;
const REST = heromod.restHumanoid(HIP_HALF, SHOULDER_HALF, H);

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
const HELD = heromod.HELD;

const solePatches = [_]heromod.SolePatch{
    .{ .bone = ANKL, .heel = 0.040 * H, .toe = 0.156 * H, .halfW = 0.041 * H, .drop = heromod.ANKLE_Y * H },
    .{ .bone = ANKR, .heel = 0.040 * H, .toe = 0.156 * H, .halfW = 0.041 * H, .drop = heromod.ANKLE_Y * H },
};

const CRUST = rgba(196, 194, 186, 255);
const CRUST_LT = rgba(224, 223, 216, 255);
const RIME = rgba(238, 240, 236, 255);
const FLESH = rgba(58, 48, 38, 255);
const FLESH_DK = rgba(34, 28, 22, 255);
const SOCKET = rgba(12, 11, 10, 255);
const BRINE = rgba(206, 210, 198, 210);
const BRINE_THIN = rgba(228, 230, 224, 70);
const SALT_BEDS = [_]rl.Vector3{ v3(0.100 * H, 0.066 * H, -0.006 * H), v3(-0.069 * H, 0.050 * H, 0.034 * H) };

pub var AGGRO_R: f32 = 12.0;
const HOME_R: f32 = 2.2;
const WALK_SPEED: f32 = heromod.WALK_SPEED_BANK * 0.50;
const CHASE_SPEED: f32 = heromod.WALK_SPEED_BANK * 0.88;
const ACCEL: f32 = 2.4;
const TURN_RATE: f32 = 2.0;

const BODY_R: f32 = 0.40;
const HURT_R: f32 = 0.60;
const CENTER_F: f32 = 0.56;
const TOP_F: f32 = 1.00;

const HP_MAX: f32 = 70.0;
const POISE_MAX: f32 = 10.0;
const STANCE_MAX: f32 = 20.0;
const RESISTS = combat.resists(.{ .chaos = 60, .cold = 30, .fire = 15, .lightning = -35 });
pub var SOULS: u32 = 95;

const CLOUT_R: f32 = 1.72;
const CLOUT_FRONT_DOT: f32 = 0.45;
const CLOUT_WIND: f32 = 0.42;
const CLOUT_STRIKE: f32 = 0.18;
const CLOUT_IMPACT_K: f32 = foe.MELEE_IMPACT_K;
const CLOUT_RECOVER: f32 = 0.66;
/// Metres pre-scale the clout carries the body in (`foe.strokeStep`); the band is widened by the share landed at impact.
const CLOUT_STEP: f32 = 0.45;
const CLOUT_CD: f32 = 2.2;
pub var CLOUT_HIT = combat.Hit{ .dmg = 9, .poise = 8 };

pub const SHATTER_R: f32 = 3.20;
pub const BURST_FUSE: f32 = 0.85;
pub const FUSE_LO: f32 = 0.85;
pub const FUSE_HI: f32 = 1.30;
pub const SHATTER_BLEED: f32 = 34.0;
pub var SHATTER_HIT = combat.Hit{
    .dmg = 26,
    .poise = 20,
    .stance = 12,
    .dose = combat.Doses.one(.bleed, SHATTER_BLEED),
};

comptime {
    std.debug.assert(H > heromod.H);
    std.debug.assert(CLOUT_WIND >= foe.TELL_MIN);
    std.debug.assert(BURST_FUSE * FUSE_LO >= foe.TELL_MIN * 2.0);
    std.debug.assert(SHATTER_R > BODY_R * 4.0);
}

const DEATH_DUR: f32 = 0.30;
const DISS_DUR: f32 = 0.55;
const SHOVE_DECAY: f32 = 8.0;
const DISSOLVE = foe.Dissolve{ .rate = 52.0, .spread = 0.7, .rise = 0.5, .flake = CRUST };

const A_PROT: f32 = 2.8;
const HUNCH: f32 = 11.0;
const PELVIS_SHARE: f32 = 1.0 / 6.0;

const FUSE_RATE: f32 = 90.0;
const SHARD_PARTS = 46;
const HIT_GRIT_LIGHT = 4;
const HIT_GRIT_HEAVY = 9;
const PARRY_GRIT = 9;
const PARTS = 128;
comptime {
    std.debug.assert(@as(f32, PARTS) >= FUSE_RATE * 0.5 +
        @as(f32, @floatFromInt(SHARD_PARTS + PARRY_GRIT + foe.hitParts(HIT_GRIT_HEAVY) + foe.WOUND_PARTS)));
}

const State = enum { idle, walk, clout, bursting, stunlight, stunheavy, dead };

const Choice = enum { rest, hold, close, clout };

fn cloutBand(scale: f32) f32 {
    return foe.stepBand(CLOUT_R, CLOUT_STEP, CLOUT_IMPACT_K, scale);
}

/// Measured edge to edge against a centre-to-centre bill, the band ran 0.21 m past the reach at scale 1 and 0.87 m at `wf.FOE_SCALE_LO`.
fn classify(sensed: f32, homeGap: f32, scale: f32, cloutReady: bool, rooted: bool) Choice {
    if (sensed > AGGRO_R) return if (homeGap > HOME_R) .hold else .rest;
    if (sensed <= cloutBand(scale) and cloutReady) return .clout;
    if (rooted) return .rest;
    return .close;
}

pub const Model = struct {
    bone: [N]rl.Mesh,
    fans: [2]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        return .{ .bone = buildBones(), .fans = .{ saltFan(0), saltFan(1) }, .mat = gfx.material(shader, "salt husk") };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, h: *const Husk) void {
        for (0..HELD) |i| rl.drawMesh(self.bone[i], self.mat, h.xf[i]);
        for (self.fans, h.fanXf) |mesh, xf| rl.drawMesh(mesh, self.mat, xf);
    }
};

pub const Husk = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},

    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,

    state: State = .idle,
    t: f32 = 0,
    elapsed: f32 = 0,
    cloutCd: f32 = 0,
    speed: f32 = 0,

    phase: f32 = 0,
    moving: f32 = 0,
    fwdB: f32 = 1,
    latB: f32 = 0,
    speedS: f32 = 0,

    burstAt: ?rl.Vector3 = null,
    fuse: f32 = 0,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    heroLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    heroHit: ?combat.Hit = null,
    justDied: bool = false,
    parry: foe.Parry = .{},
    motion: foe.StrokeMotion = .{},
    deflect: foe.Deflect = .{},
    parried: bool = false,
    fade: f32 = 0,
    gone: bool = false,

    parts: [PARTS]foe.Particle = [_]foe.Particle{.{}} ** PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    aiRng: mathx.Rng = mathx.Rng.init(2),

    xf: [N]rl.Matrix = undefined,
    fanXf: [2]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = REST,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Husk {
        var h = Husk{ .pos = home, .home = home, .facing = faceYaw, .scale = scale, .seed = seed };
        h.fxRng = foe.fxStream(seed, 39371.0, 0x5A17);
        h.aiRng = foe.fxStream(seed, 22307.0, 17);
        h.cloutCd = seed * 0.7;
        h.pose();
        return h;
    }

    pub fn centerWorld(self: *const Husk) rl.Vector3 {
        return foe.bodyPoint(self.pos, CENTER_F * H, self.scale, 0);
    }
    pub fn lockPoint(self: *const Husk) rl.Vector3 {
        return foe.markOn(self.xf[CHEST], v3(0, 0.03 * H, 0));
    }
    pub fn topWorld(self: *const Husk) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * H, self.scale, 0);
    }
    pub fn hurtRadius(self: *const Husk) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Husk) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Husk) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Husk) bool {
        return self.state == .bursting or self.state == .dead;
    }
    pub fn staggered(self: *const Husk) bool {
        return foe.inStun(self) or self.dying();
    }
    pub fn airborne(_: *const Husk) bool {
        return false;
    }
    pub fn flashFrac(self: *const Husk) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn kind(_: *const Husk) wf.FoeKind {
        return .salt_husk;
    }
    pub fn fusing(self: *const Husk) bool {
        return self.state == .bursting;
    }
    /// 0 at the killing blow, 1 the instant it goes.
    pub fn fuseAmt(self: *const Husk) f32 {
        if (self.state != .bursting or self.fuse <= 0) return 0;
        return mathx.clampF(self.t / self.fuse, 0, 1);
    }

    pub fn navWant(self: *const Husk, quarry: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle and self.state != .walk) return null;
        return foe.navChase(self, quarry, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Husk, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    fn strokeTarget(self: *const Husk) foe.StrokePose {
        if (self.state != .clout) return .{};
        return foe.strokePose(self.t, .{ .wind = CLOUT_WIND, .strike = CLOUT_STRIKE, .recover = CLOUT_RECOVER });
    }

    fn stunAmount(self: *const Husk) f32 {
        return foe.stunShape(self, foe.recoilPose);
    }

    pub fn update(self: *Husk, dt: f32, quarry: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.heroHit = null;
        self.parried = false;
        self.deflect.tick(dt);
        self.burstAt = null;
        self.justDied = false;
        const grip = foe.gripAndReact(self, dt, enterBurst);
        defer grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.t += dt;
        self.cloutCd = mathx.maxF(0, self.cloutCd - dt);
        foe.tickBody(self, dt, quarry, bounds, AGGRO_R, SHOVE_DECAY);

        var movedDist: f32 = 0;
        var moveSpeed: f32 = 0;
        var moveYaw: ?f32 = null;

        switch (self.state) {
            .bursting => {
                self.speed = 0;
                self.emitFuse(dt);
                if (self.t >= self.fuse) self.blow();
            },
            .dead => {
                self.speed = 0;
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
            .stunlight, .stunheavy => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (foe.stunOver(self, self.state == .stunheavy)) self.enter(.idle);
            },
            .clout => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (self.t < CLOUT_WIND) self.faceToward(quarry, dt);
                _ = foe.strokeStep(self, bounds, CLOUT_STEP * self.scale, self.t, self.t - dt, CLOUT_WIND, CLOUT_STRIKE);

                if (self.t >= CLOUT_WIND + CLOUT_STRIKE + CLOUT_RECOVER) {
                    self.heroLatch = false;
                    self.enter(.idle);
                }
            },
            .idle, .walk => {
                const sensed = foe.senseHero(&self.leash, self.pos, quarry, AGGRO_R);
                const homeGap = mathx.distXZ(self.pos, foe.homeFor(self));
                switch (classify(sensed, homeGap, self.scale, self.cloutCd <= 0, self.root.held())) {
                    .rest => {
                        if (sensed <= AGGRO_R) self.faceToward(quarry, dt);
                        self.state = if (foe.postAmble(self, dt, bounds, WALK_SPEED, ACCEL, sensed, AGGRO_R, TURN_RATE, &movedDist, &moveSpeed, &moveYaw)) .walk else .idle;
                    },
                    .clout => {
                        self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                        self.cloutCd = CLOUT_CD * self.aiRng.range(0.85, 1.25);
                        self.heroLatch = false;
                        self.enter(.clout);
                    },
                    .hold, .close => |ch| {
                        foe.chaseOrHold(self, ch == .hold, quarry, dt, bounds, WALK_SPEED, CHASE_SPEED, ACCEL, TURN_RATE, &movedDist, &moveSpeed, &moveYaw);
                        self.state = .walk;
                    },
                }
            },
        }

        heromod.advanceGait(&self.phase, &self.moving, &self.fwdB, &self.latB, &self.speedS, dt, movedDist / self.scale, moveSpeed, moveYaw, self.facing);
        if (self.state == .clout and self.t >= CLOUT_WIND and self.t - dt < CLOUT_WIND) sfx.world(.swing_light, self.pos);
        self.motion.tick(self.strokeTarget(), self.stunAmount(), dt);
        self.pose();
        const at = CLOUT_WIND + CLOUT_STRIKE * CLOUT_IMPACT_K;
        const until: ?f32 = if (self.state == .clout) at - self.t else null;
        if (foe.catchMelee(self, foe.hurtReach(CLOUT_R, self.scale), CLOUT_FRONT_DOT, until)) {
            self.grit(foe.markOn(self.xf[WRR], mathx.zero3), mathx.dirXZ(self.pos, self.parry.at), PARRY_GRIT);
        } else if (self.state == .clout and self.t >= at and self.t < CLOUT_WIND + CLOUT_STRIKE) {
            self.tryClout(quarry);
        }
        self.tryHit(blade);
        return self.heroHit;
    }

    fn tryClout(self: *Husk, quarry: rl.Vector3) void {
        _ = foe.billFront(self, quarry, foe.hurtReach(CLOUT_R, self.scale), CLOUT_FRONT_DOT, CLOUT_HIT);
    }

    pub fn tryHit(self: *Husk, blade: foe.Blade) void {
        if (self.dying()) return;
        const s = foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, .{ .light = 1.0, .heavy = 1.7 });
        self.grit(s.contact, s.dir, foe.hitParts(if (heavy) HIT_GRIT_HEAVY else HIT_GRIT_LIGHT));
        switch (s.reaction) {
            .death => self.enterBurst(),
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    pub fn enterBurst(self: *Husk) void {
        if (self.dying()) return;
        self.heroLatch = false;
        self.vit.dead = true;
        self.fuse = BURST_FUSE * self.aiRng.range(FUSE_LO, FUSE_HI);
        self.enter(.bursting);
        self.justDied = true;
        sfx.world(.bone_hurt, self.pos);
    }

    fn blow(self: *Husk) void {
        self.burstAt = self.centerWorld();
        self.shards();
        sfx.world(.shroom_puff, self.pos);
        self.enter(.dead);
    }

    fn enter(self: *Husk, s: State) void {
        self.state = s;
        self.t = 0;
    }
    fn enterStun(self: *Husk, s: State) void {
        self.heroLatch = false;
        self.enter(s);
    }
    pub fn stagger(self: *Husk, heavy: bool) void {
        if (self.dying()) return;
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugBurst(self: *Husk) void {
        self.enterBurst();
    }
    pub fn debugKill(self: *Husk) void {
        self.enterBurst();
    }

    const GRIT_SPRAY = foe.Spray{
        .fanLo = 0.20,
        .fanHi = 0.90,
        .upLo = 0.3,
        .upHi = 1.4,
        .lifeLo = 0.30,
        .lifeHi = 0.62,
        .rLo = 0.012,
        .rHi = 0.028,
        .r1 = 0.008,
        .col = CRUST,
        .col1 = BRINE_THIN,
        .grav = foe.DUST_GRAV,
        .bounce = 0.3,
    };
    fn grit(self: *Husk, at: rl.Vector3, dir: rl.Vector3, n: i32) void {
        foe.ownSpray(self, at, dir, n, 2.2, self.scale, GRIT_SPRAY);
    }

    fn shards(self: *Husk) void {
        const c = self.centerWorld();
        var i: i32 = 0;
        while (i < SHARD_PARTS) : (i += 1) {
            const a = self.fxRng.angle();
            const sp = self.fxRng.range(0.55, 1.0) * SHATTER_R * self.scale * 1.6;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = c,
                .v = v3(mathx.cosf(a) * sp, self.fxRng.range(0.4, 2.2), mathx.sinf(a) * sp),
                .life = self.fxRng.range(0.45, 0.85),
                .r0 = self.fxRng.range(0.018, 0.040),
                .r1 = 0.008,
                .col = RIME,
                .col1 = BRINE_THIN,
                .grav = foe.DUST_GRAV * 1.4,
                .stretch = 0.03,
            });
        }
    }

    fn emitFuse(self: *Husk, dt: f32) void {
        const u = self.fuseAmt();
        var owed = foe.emitDue(&self.fxAccum, dt, FUSE_RATE * (0.25 + 0.75 * u * u));
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.range(0.05, 0.22) * H * self.scale;
            const y = self.fxRng.float() * TOP_F * H * self.scale;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + mathx.cosf(a) * rr, self.pos.y + y, self.pos.z + mathx.sinf(a) * rr),
                .v = v3(mathx.cosf(a) * (0.4 + 1.6 * u), self.fxRng.range(0.3, 1.1), mathx.sinf(a) * (0.4 + 1.6 * u)),
                .life = self.fxRng.range(0.20, 0.46),
                .r0 = self.fxRng.range(0.020, 0.042),
                .r1 = 0.010,
                .col = BRINE,
                .col1 = BRINE_THIN,
                .grav = 0.6,
                .drag = 3.0,
            });
        }
    }

    pub fn drawFx(self: *const Husk) void {
        foe.drawParticles(&self.parts);
    }
    pub fn draw(self: *const Husk, model: *const Model) void {
        model.draw(self);
    }

    pub fn pose(self: *Husk) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(foe.SINK_HUMANOID, self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const hipY = self.rest[ROOT].y;
        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.4);
        const stun = self.motion.reaction;
        const m = self.moving * (1.0 - dk);
        const pel = heromod.pelvisChannels(self.phase, m, self.fwdB, self.latB, A_PROT);
        const clout = self.motion.body;
        const fuse = self.fuseAmt();
        const swell = 1.0 + 0.26 * fuse * fuse;

        var wx: [N]rl.Matrix = undefined;
        const pelvY = if (dead) lerpF(hipY, 0.30 * H, dk) else hipY + pel.bob - pel.dip + 0.10 * H * fuse * fuse;
        wx[ROOT] = mul(scaleM(fs * swell, fs * swell, fs * swell), mul3(
            mul3(rz(8.0 * dk), rx(PELVIS_SHARE * (HUNCH + 12.0 * self.motion.drive - 20.0 * stun - 26.0 * fuse + 40.0 * dk)), ry(pel.prot)),
            mul(tr(pel.sway * fs, pelvY * fs + sink, 0), ry(facingDeg)),
            heromod.rootAt(self.pos),
        ));
        if (!dead) {
            heromod.foeLegPair(&wx, &self.rest, self.pos.y, self.phase, m, 0, self.fwdB, self.latB, solePatches);
        } else {
            heromod.deadLegs(&wx, self.rest, solePatches, self.pos.y + sink, self.facing, dk);
        }
        const waist = (1.0 - PELVIS_SHARE) * (HUNCH + 12.0 * self.motion.drive - 20.0 * stun - 26.0 * fuse + 40.0 * dk);
        self.poseUpper(&wx, waist, clout, stun, dk, fuse, pel.prot);
        wx[HELD] = wx[WRR];
        heromod.deflectUpper(&wx, self.deflect.spring.v, self.facing, false);
        for (SALT_BEDS, [_]f32{ 1, -1 }, 0..) |bed, side, i| {
            const rise = mathx.smoothstep(if (i == 0) 0 else 0.23, 1, fuse);
            const tremor = mathx.sinf(14 * fuse + 32 * fuse * fuse + side) * rise;
            const growth = 1 + 0.72 * rise + 0.045 * tremor;
            const split = 23 * rise + 3 * tremor + 7 * self.motion.load - 5 * stun;
            const turn = mul(rx(6 * self.motion.drive + 11 * rise), rz(-side * split));
            self.fanXf[i] = mathx.placeAt(bed, mul(scaleM(1, growth, 1), turn), wx[CHEST]);
        }
        self.xf = wx;
    }

    fn poseUpper(self: *Husk, wx: *[N]rl.Matrix, waist: f32, clout: f32, stun: f32, dk: f32, fuse: f32, prot: f32) void {
        const rest = self.rest;
        const m = self.moving * (1.0 - dk);
        const wonk = (self.seed - 0.5) * 5.0;
        const idleAmt = (1.0 - mathx.clampF(self.moving * 2.0, 0, 1)) * (1.0 - dk);
        const settle = mathx.gutter(self.elapsed * 0.30 + self.seed * 8.1, self.seed * 3.7) * idleAmt;
        const settleLag = mathx.gutter(self.elapsed * 0.30 - 0.7 + self.seed * 8.1, self.seed * 3.7) * idleAmt;

        setLocal(wx, SPINE, rest, mul3(rx(waist * 0.44), ry(-0.3 * prot + 5.0 * self.motion.body), rz(wonk * 0.5 + 1.7 * settle)));
        setLocal(wx, CHEST, rest, mul3(rx(waist * 0.56 + 0.6 * settleLag), ry(-0.45 * prot + 7.0 * self.motion.body), rz(-wonk * 0.3 - 1.2 * settleLag)));
        setLocal(wx, NECK, rest, rx(-8.0 * clout + 6.0 * dk - 4.0 * stun - 18.0 * fuse));
        setLocal(wx, SKULL, rest, mul3(rx(-14.0 * clout + 12.0 * dk - 20.0 * stun - 26.0 * fuse + 0.9 * settle), ry(-0.4 * prot + fuse * 9 * mathx.sinf(29 * self.elapsed)), rz(wonk + 1.5 * settleLag + 6 * art.glance(self.elapsed * 0.57, self.seed) * (1 - dk))));

        const armStun = -40.0 * stun;
        const swing = -10.0 * heromod.armSwing(self.phase) * m * @abs(self.fwdB);
        const haul = -70.0 * self.motion.load;
        const drive = 48.0 * self.motion.drive;
        inline for (.{ SHL, SHR }, .{ ELL, ELR }, .{ WRL, WRR }, .{ 1.0, -1.0 }) |sh, el, wr, side| {
            const s = if (side > 0) swing else -swing;
            setLocal(wx, sh, rest, mul3(
                rx(-(5.0 + s) + (haul - drive) * (if (side > 0) @as(f32, 0.18) else 1.0) + armStun - 26.0 * fuse - 18.0 * dk),
                ry(if (side < 0) 32.0 * self.motion.body else -14.0 * self.motion.drive),
                rz(side * (10.0 + 3.0 * @abs(wonk) + 44.0 * fuse)),
            ));
            setLocal(wx, el, rest, rx(-(28.0 + 34.0 * self.motion.load - 14.0 * self.motion.drive) * (1.0 - 0.7 * fuse)));
            setLocal(wx, wr, rest, rz(side * 5.0));
        }
    }
};

const CAP_N = wf.MAX_PER_KIND;

pub const Pan = struct {
    model: Model,
    husks: [CAP_N]Husk = undefined,
    n: usize = 0,
    burstsThisFrame: u32 = 0,

    pub fn init(shader: rl.Shader) Pan {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Pan) []Husk {
        return self.husks[0..self.n];
    }
    pub fn liveConst(self: *const Pan) []const Husk {
        return self.husks[0..self.n];
    }
    pub fn reset(self: *Pan, m: *const wf.Map) void {
        self.burstsThisFrame = 0;
        foe.resetGroup(Husk, &self.husks, &self.n, m, .salt_husk);
    }
    pub fn clear(self: *Pan) void {
        self.n = 0;
        self.burstsThisFrame = 0;
    }
    pub fn setShader(self: *Pan, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Pan, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }

    pub fn update(self: *Pan, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        self.burstsThisFrame = 0;
        var worst: ?foe.Blow = null;
        var shattered = [_]bool{false} ** CAP_N;
        var i: usize = 0;
        while (i < self.n) : (i += 1) {
            const h = &self.husks[i];
            if (h.update(dt, h.threat.aim(hero), bounds, blade)) |hit| foe.worseBlow(&worst, hit, h.pos, &h.threat);
            if (h.burstAt) |at| {
                self.burstsThisFrame += 1;
                const r = foe.hurtReach(SHATTER_R, h.scale);
                if (mathx.distXZ(at, h.threat.aim(hero)) <= r) foe.worseBlow(&worst, SHATTER_HIT, at, &h.threat);
                self.splash(i, at, r, &shattered);
            }
        }
        // A husk the shatter killed LATER in the walk ran its own update after the kill, and that cleared the one-frame flag it set.
        for (self.husks[0..self.n], shattered[0..self.n]) |*h, s| {
            if (s) h.justDied = true;
        }
        return worst;
    }

    fn splash(self: *Pan, from: usize, at: rl.Vector3, r: f32, shattered: *[CAP_N]bool) void {
        var j: usize = 0;
        while (j < self.n) : (j += 1) {
            if (j == from) continue;
            const o = &self.husks[j];
            if (!foe.present(o)) continue;
            if (mathx.distXZ(at, o.centerWorld()) > r + o.hurtRadius()) continue;
            // `Vitals` latches the stun on a flinch, so the husk staggers on it too.
            switch (o.vit.hit(SHATTER_HIT)) {
                .death => {
                    o.enterBurst();
                    shattered[j] = true;
                },
                .heavy => o.stagger(true),
                .light => o.stagger(false),
                .none => {},
            }
        }
    }

    pub fn draw(self: *const Pan, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Pan) void {
        for (self.liveConst()) |*h| h.drawFx();
    }
    pub fn pierce(self: *Pan, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Pan) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn anyParried(self: *const Pan) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn soulsDropped(self: *const Pan) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Pan) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Pan) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn buildBones() [N]rl.Mesh {
    // A slot nothing draws still holds a mesh: `gfx.uploadAll` walks every one.
    var mesh = [_]rl.Mesh{std.mem.zeroes(rl.Mesh)} ** N;
    mesh[ROOT] = pelvisMesh();
    mesh[SPINE] = lumbarMesh();
    mesh[CHEST] = chestMesh();
    mesh[NECK] = neckMesh();
    mesh[SKULL] = skullMesh();
    mesh[HIPL] = thighMesh(1.0);
    mesh[KNEEL] = shinMesh(1.0);
    mesh[ANKL] = footMesh(1.0);
    mesh[HIPR] = thighMesh(-1.0);
    mesh[KNEER] = shinMesh(-1.0);
    mesh[ANKR] = footMesh(-1.0);
    mesh[SHL] = upperArmMesh(1.0);
    mesh[ELL] = forearmMesh(1.0);
    mesh[WRL] = handMesh(1.0);
    mesh[SHR] = upperArmMesh(-1.0);
    mesh[ELR] = forearmMesh(-1.0);
    mesh[WRR] = handMesh(-1.0);
    return mesh;
}

fn crustOn(b: *Builder, rng: *mathx.Rng, c: rl.Vector3, r: rl.Vector3, n: u32) void {
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const a = rng.angle();
        const up = rng.range(-1.0, 1.0);
        const sz = rng.range(0.16, 0.40);
        const ring = 0.89 * @sqrt(1 - 0.64 * up * up);
        b.addBlob(
            v3(c.x + mathx.cosf(a) * r.x * ring, c.y + up * r.y * 0.8, c.z + mathx.sinf(a) * r.z * ring),
            v3(r.x * sz, r.y * sz * 0.7, r.z * sz),
            5,
            5,
            if (rng.float() < 0.35) RIME else CRUST,
        );
    }
}

fn pelvisMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x5A00);
    b.setMat(.skin);
    b.addBlob(v3(0, 0, 0), v3(0.082 * H, 0.066 * H, 0.072 * H), 9, 6, FLESH);
    crustOn(&b, &rng, v3(0, 0, 0), v3(0.082 * H, 0.066 * H, 0.072 * H), 5);
    return b.toMesh();
}

fn lumbarMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x5A01);
    b.setMat(.skin);
    b.addCapsule(v3(0, -0.035 * H, 0), v3(0, 0.074 * H, 0), 0.058 * H, 0.070 * H, 9, FLESH_DK);
    crustOn(&b, &rng, v3(0, 0.036 * H, 0), v3(0.064 * H, 0.038 * H, 0.058 * H), 5);
    return b.toMesh();
}

fn saltFan(i: usize) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    var salt = mathx.Rng.init(0x5A12 + @as(u64, i));
    const side: f32 = if (i == 0) 1 else -1;
    const size = H * (if (i == 0) @as(f32, 1) else 0.61);
    const count: usize = if (i == 0) 13 else 8;
    for (0..count) |j| {
        const u = salt.signed();
        const len = (if (j == 0) @as(f32, 0.142) else salt.range(0.052, 0.121)) * size;
        const width = salt.range(0.009, 0.018) * size;
        const foot = v3(u * 0.029 * size, -0.009 * size, salt.signed() * 0.023 * size);
        const axis = mathx.normV(v3(side * 0.39 + 0.39 * u, 1, salt.signed() * 0.38));
        const x = mathx.normV(v3(axis.y, -axis.x, 0));
        const z = mathx.crossV(x, axis);
        const half = mathx.scaleV(axis, len * 0.5);
        const col = if (salt.float() > 0.4) CRUST else rgba(96, 122, 120, 255);
        b.addBox(mathx.addV(foot, half), mathx.scaleV(x, width), half, mathx.scaleV(z, width), col);
        const rim = mathx.addV(foot, mathx.scaleV(axis, len));
        b.addBox(rim, mathx.scaleV(x, width * 0.94), mathx.scaleV(axis, width * 0.16), mathx.scaleV(z, width * 0.94), RIME);
    }
    return b.toMesh();
}

fn chestMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x5A02);
    b.setMat(.skin);
    inline for (.{ -1.0, 1.0 }) |side| {
        b.addCapsule(v3(side * 0.042 * H, 0.058 * H, 0), v3(side * SHOULDER_HALF * H, 0.058 * H, 0), 0.042 * H, 0.034 * H, 12, FLESH);
    }
    art.mottled(&b, v3(0, 0.038 * H, 0), v3(0.098 * H, 0.080 * H, 0.080 * H), 12, 17, FLESH_DK, FLESH, 6);
    for (SALT_BEDS) |bed| b.addBlob(bed, v3(0.044 * H, 0.024 * H, 0.033 * H), 7, 10, CRUST);
    b.addBlob(v3(0, -0.004 * H, 0.008 * H), v3(0.086 * H, 0.050 * H, 0.072 * H), 9, 6, FLESH_DK);
    var i: u32 = 0;
    while (i < 4) : (i += 1) {
        const y = 0.004 * H + @as(f32, @floatFromInt(i)) * 0.020 * H;
        b.addCapsule(v3(-0.048 * H, y, 0.056 * H), v3(0.048 * H, y, 0.054 * H), 0.008 * H, 0.008 * H, 5, CRUST_LT);
    }
    crustOn(&b, &rng, v3(0, 0.038 * H, 0), v3(0.098 * H, 0.080 * H, 0.080 * H), 9);
    return b.toMesh();
}

fn neckMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, 0, 0), v3(0, 0.044 * H, -0.004 * H), 0.022 * H, 0.024 * H, 7, FLESH_DK);
    return b.toMesh();
}

fn skullMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x5A03);
    b.setMat(.skin);
    b.addBlob(v3(0, 0.018 * H, 0.002 * H), v3(0.044 * H, 0.050 * H, 0.050 * H), 12, 15, FLESH);
    b.addBlob(v3(0, -0.012 * H, 0.024 * H), v3(0.030 * H, 0.024 * H, 0.030 * H), 7, 5, FLESH_DK);
    b.setMat(.plain);
    b.addBlob(v3(0.018 * H, 0.022 * H, 0.040 * H), v3(0.012 * H, 0.012 * H, 0.008 * H), 5, 5, SOCKET);
    b.addBlob(v3(-0.018 * H, 0.022 * H, 0.040 * H), v3(0.012 * H, 0.012 * H, 0.008 * H), 5, 5, SOCKET);
    b.setMat(.skin);
    crustOn(&b, &rng, v3(0, 0.018 * H, 0.002 * H), v3(0.044 * H, 0.050 * H, 0.050 * H), 6);
    for (0..7) |i| {
        const x = (0.002 + 0.006 * @as(f32, @floatFromInt(i))) * H;
        const y = 0.058 * H - x * 0.38;
        const h = rng.range(0.010, 0.029) * H;
        const w = rng.range(0.003, 0.007) * H;
        b.addBox(v3(x + 0.32 * h, y + h * 0.54, 0.021 * H), v3(w, -0.48 * w, 0), v3(0.48 * h, h, 0.15 * h), v3(0, 0, w), if (i % 3 == 0) CRUST_LT else CRUST);
    }
    b.addBlob(v3(-0.014 * H, 0.023 * H, 0.047 * H), v3(0.012 * H, 0.007 * H, 0.006 * H), 6, 10, SOCKET);
    b.addBlob(v3(-0.014 * H, 0.023 * H, 0.052 * H), v3(0.004 * H, 0.004 * H, 0.003 * H), 5, 8, CRUST_LT);
    return b.toMesh();
}

fn thighMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(if (side > 0) 0x5A04 else 0x5A05);
    b.setMat(.skin);
    const len = heromod.SEG_THIGH * H;
    b.addBlob(v3(side * 0.008 * H, -len * 0.42, 0.006 * H), v3(0.039 * H, 0.11 * H, 0.045 * H), 10, 11, FLESH_DK);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.008 * H, -len, 0), 0.038 * H, 0.028 * H, 8, FLESH);
    b.addBlob(v3(0, 0.004 * H, 0), v3(0.042 * H, 0.040 * H, 0.042 * H), 7, 5, FLESH);
    crustOn(&b, &rng, v3(0, -len * 0.5, 0), v3(0.038 * H, 0.104 * H, 0.034 * H), 4);
    return b.toMesh();
}

fn shinMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(if (side > 0) 0x5A06 else 0x5A07);
    b.setMat(.skin);
    const len = heromod.SEG_SHANK * H;
    art.mottled(&b, v3(0, -len * 0.38, -0.012 * H), v3(0.030 * H, len * 0.39, 0.032 * H), 7, 11, FLESH_DK, FLESH, 5);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.004 * H, -len, 0.004 * H), 0.028 * H, 0.018 * H, 8, FLESH_DK);
    b.addBlob(v3(0, 0.002 * H, 0), v3(0.032 * H, 0.030 * H, 0.032 * H), 6, 5, FLESH);
    crustOn(&b, &rng, v3(0, -len * 0.45, 0), v3(0.028 * H, 0.100 * H, 0.026 * H), 3);
    return b.toMesh();
}

fn footMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, -0.004 * H, 0.042 * H), v3(0.034 * H, (heromod.ANKLE_Y - 0.004) * H, 0.082 * H), 10, 16, FLESH);
    for ([_]f32{ -1, 0, 1 }) |toe| {
        const x = side * toe * 0.028 * H;
        b.addCapsule(v3(x * 0.62, -0.014 * H, 0.064 * H), v3(x, (0.013 - heromod.ANKLE_Y) * H, (0.131 - 0.012 * toe) * H), 0.017 * H, 0.013 * H, 8, CRUST);
    }
    return b.toMesh();
}

fn upperArmMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(if (side > 0) 0x5A08 else 0x5A09);
    b.setMat(.skin);
    const len = heromod.SEG_UPARM * H;
    art.mottled(&b, v3(0, -len * 0.38, 0.007 * H), v3(0.029 * H, len * 0.39, 0.032 * H), 7, 11, FLESH_DK, FLESH, 5);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.010 * H, -len, 0), 0.028 * H, 0.020 * H, 7, FLESH);
    b.addBlob(v3(0, 0.004 * H, 0), v3(0.032 * H, 0.030 * H, 0.032 * H), 6, 5, FLESH);
    crustOn(&b, &rng, v3(0, -len * 0.5, 0), v3(0.028 * H, 0.082 * H, 0.026 * H), 3);
    return b.toMesh();
}

fn forearmMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const len = heromod.SEG_FOREARM * H;
    art.mottled(&b, v3(0, -len * 0.38, -0.005 * H), v3(0.024 * H, len * 0.39, 0.026 * H), 7, 11, FLESH_DK, FLESH, 5);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.008 * H, -len, 0), 0.021 * H, 0.014 * H, 7, FLESH_DK);
    b.addBlob(v3(0, 0.002 * H, 0), v3(0.024 * H, 0.023 * H, 0.024 * H), 6, 5, FLESH);
    return b.toMesh();
}

fn handMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, -0.014 * H, 0.004 * H), v3(0.018 * H, 0.020 * H, 0.016 * H), 6, 5, CRUST);
    var i: i32 = 0;
    while (i < 3) : (i += 1) {
        const f = @as(f32, @floatFromInt(i)) - 1.0;
        b.addCapsule(
            v3(side * f * 0.010 * H, -0.024 * H, 0.006 * H),
            v3(side * f * 0.015 * H, -0.050 * H, 0.016 * H),
            0.006 * H,
            0.003 * H,
            5,
            CRUST_LT,
        );
    }
    return b.toMesh();
}


test "salt fans grow from the shoulders while the swelling body keeps its footing" {
    for ([_]f32{ 0.6, 1, 1.7 }) |fs| {
        var h = Husk.spawn(mathx.zero3, 1.3, fs, 0.5);
        h.enterBurst();
        for (0..65) |j| {
            h.t = h.fuse * @as(f32, @floatFromInt(j)) / 64;
            h.pose();
            try std.testing.expect(@abs(heromod.soleDepth(&h.xf, &solePatches)) < 0.012 * fs);
            for (h.fanXf, SALT_BEDS) |xf, bed| {
                const at = foe.markOn(h.xf[CHEST], bed);
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(xf, mathx.zero3), at)) < 0.0001);
                if (j == 64) try std.testing.expect(mathx.lenV(v3(xf.m4, xf.m5, xf.m6)) > 2 * fs);
            }
        }
    }
}

test "shatter checks the range of the selected victim" {
    const near = v3(0, 0, 1);
    const far = v3(0, 0, SHATTER_R * 2);
    for ([_]bool{ false, true }) |inside| {
        var p = Pan{ .model = undefined, .n = 1 };
        const h = &p.husks[0];
        h.* = Husk.spawn(mathx.zero3, 0, 1, 0.3);
        h.debugBurst();
        h.threat = .{ .on = .spirit, .hasSpirit = true, .at = if (inside) near else far };
        var t: f32 = 0;
        var hit = false;
        while (t < BURST_FUSE * FUSE_HI + 0.2) : (t += 0.01) {
            if (p.update(0.01, if (inside) far else near, 400, .{})) |b| {
                try std.testing.expectEqual(foe.Victim.spirit, b.on);
                hit = true;
            }
        }
        try std.testing.expectEqual(inside, hit);
    }
}

test "THE DEATH IS THE ATTACK — and it is a FUSE, so it can be walked out of" {
    var p = Pan{ .model = undefined };
    p.husks[0] = Husk.spawn(mathx.zero3, 0, 1.0, 0.3);
    p.n = 1;
    const inside = v3(0, 0, SHATTER_R * 0.5);
    p.husks[0].debugBurst();
    try std.testing.expect(p.husks[0].fusing());
    var took: ?foe.Blow = null;
    var t: f32 = 0;
    while (t < BURST_FUSE * FUSE_HI + 0.2) : (t += 1.0 / 60.0) {
        if (p.update(1.0 / 60.0, inside, 400, .{})) |b| took = b;
    }
    try std.testing.expect(took != null);
    try std.testing.expectApproxEqAbs(SHATTER_HIT.dmg, took.?.hit.dmg, 1e-4);
    std.debug.print("\n  salt husk: {d:.2} s of fuse, {d:.1} m of burst, {d:.0} dmg + {d:.0} bleed\n", .{ BURST_FUSE, SHATTER_R, SHATTER_HIT.dmg, SHATTER_BLEED });

    const reach = foe.hurtReach(SHATTER_R, 1.0);
    const from: f32 = 1.5; // melee range — where the blow that killed it came from
    const owed = reach - from;
    const worst = BURST_FUSE * FUSE_LO;
    const best = BURST_FUSE * FUSE_HI;
    std.debug.print("  burst bills at {d:.2} m; from {d:.1} m that is {d:.2} m — {d:.2} m/s on the short fuse, {d:.2} on the long\n", .{ reach, from, owed, owed / worst, owed / best });
    try std.testing.expect(owed / worst < heromod.RUN_SPEED_BANK);
    try std.testing.expect(owed / best > heromod.WALK_SPEED_BANK);

    for ([_]struct { name: []const u8, speed: f32, fuse: f32, clears: bool }{
        .{ .name = "walk, long fuse ", .speed = heromod.WALK_SPEED_BANK, .fuse = best, .clears = false },
        .{ .name = "run,  short fuse", .speed = heromod.RUN_SPEED_BANK, .fuse = worst, .clears = true },
    }) |leg| {
        var q = Pan{ .model = undefined };
        q.husks[0] = Husk.spawn(mathx.zero3, 0, 1.0, 0.3);
        q.n = 1;
        q.husks[0].debugBurst();
        q.husks[0].fuse = leg.fuse;
        var hit: ?foe.Blow = null;
        var at = v3(0, 0, from);
        t = 0;
        while (t < best + 0.2) : (t += 1.0 / 60.0) {
            at.z += leg.speed * (1.0 / 60.0);
            if (q.update(1.0 / 60.0, at, 400, .{})) |b| hit = b;
        }
        std.debug.print("  {s} out from {d:.1} m reaches {d:.2} m: {s}\n", .{ leg.name, from, at.z, if (hit == null) "CLEAR" else "caught" });
        try std.testing.expectEqual(leg.clears, hit == null);
    }
}

test "A LIT FUSE CANNOT BE PUT OUT, AND IT IS NOT A SECOND HEALTH BAR" {
    var h = Husk.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.debugBurst();
    try std.testing.expect(h.dying());
    try std.testing.expect(!foe.corporeal(&h));
    const hitsBefore = h.hits;
    const blade = foe.Blade{
        .active = true,
        .r = 0.4,
        .a = h.centerWorld(),
        .b = h.centerWorld(),
        .a0 = h.centerWorld(),
        .b0 = h.centerWorld(),
        .hit = .{ .dmg = 60 },
    };
    h.tryHit(blade);
    try std.testing.expectEqual(hitsBefore, h.hits);
    try std.testing.expect(h.fusing());
    h.stagger(true);
    try std.testing.expect(h.fusing());
}

test "THE KILL IS BILLED AT THE KILLING BLOW, NOT AT THE BURST" {
    var h = Husk.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.debugBurst();
    try std.testing.expect(h.justDied);
    var fired: u32 = 0;
    var t: f32 = 0;
    while (t < BURST_FUSE * FUSE_HI + 0.4) : (t += 1.0 / 60.0) {
        _ = h.update(1.0 / 60.0, v3(0, 0, 40), 400, .{});
        if (h.justDied) fired += 1;
    }
    try std.testing.expectEqual(@as(u32, 0), fired);
}

test "A BURST DOES NOT HARVEST THE CLUSTER — a whole neighbour survives it, and that is the exploit gate" {
    var p = Pan{ .model = undefined };
    p.husks[0] = Husk.spawn(mathx.zero3, 0, 1.0, 0.3);
    p.husks[1] = Husk.spawn(v3(0, 0, SHATTER_R * 0.6), 0, 1.0, 0.5);
    p.husks[2] = Husk.spawn(v3(0, 0, -SHATTER_R * 0.6), 0, 1.0, 0.7);
    p.husks[2].leash.win.in = 0;
    p.n = 3;
    p.husks[0].debugBurst();
    const away = v3(400, 0, 400);
    var t: f32 = 0;
    while (t < BURST_FUSE * FUSE_HI * 2.0) : (t += 1.0 / 60.0) _ = p.update(1.0 / 60.0, away, 400, .{});
    try std.testing.expect(!p.husks[1].dying());
    try std.testing.expect(p.husks[1].vit.hp < HP_MAX);
    try std.testing.expectEqual(HP_MAX, p.husks[2].vit.hp);
    std.debug.print("  a burst leaves a whole neighbour on {d:.0}/{d:.0} hp — hurt, not harvested\n", .{ p.husks[1].vit.hp, HP_MAX });
    try std.testing.expect(SHATTER_HIT.dmg < HP_MAX);
}

test "A SHATTER THAT FLINCHES A NEIGHBOUR STAGGERS IT — the reel `Vitals` latched is the one the body plays" {
    var p = Pan{ .model = undefined };
    p.husks[0] = Husk.spawn(mathx.zero3, 0, 1.0, 0.3);
    p.husks[1] = Husk.spawn(v3(0, 0, SHATTER_R * 0.6), 0, 1.0, 0.5);
    p.n = 2;
    p.husks[0].debugBurst();
    const away = v3(400, 0, 400);
    var reeled = false;
    var t: f32 = 0;
    while (t < BURST_FUSE * FUSE_HI * 2.0 and !reeled) : (t += 1.0 / 60.0) {
        _ = p.update(1.0 / 60.0, away, 400, .{});
        if (!p.husks[1].vit.stunned()) continue;
        reeled = true;
        try std.testing.expect(foe.inStun(&p.husks[1]));
    }
    try std.testing.expect(reeled);
}

test "…BUT THEY DO CHAIN OFF A HURT ONE, and each keeps its OWN fuse so a line goes as a run" {
    var p = Pan{ .model = undefined };
    p.husks[0] = Husk.spawn(mathx.zero3, 0, 1.0, 0.3);
    p.husks[1] = Husk.spawn(v3(0, 0, SHATTER_R * 0.6), 0, 1.0, 0.5);
    p.husks[2] = Husk.spawn(v3(0, 0, SHATTER_R * 1.2), 0, 1.0, 0.7);
    p.husks[3] = Husk.spawn(v3(0, 0, SHATTER_R * 9.0), 0, 1.0, 0.9);
    p.n = 4;
    p.husks[1].vit.hp = SHATTER_HIT.dmg * 0.8;
    p.husks[2].vit.hp = SHATTER_HIT.dmg * 0.8;
    p.husks[3].vit.hp = SHATTER_HIT.dmg * 0.8;
    p.husks[0].debugBurst();

    const away = v3(400, 0, 400);
    var everSimultaneous: u32 = 0;
    var t: f32 = 0;
    while (t < BURST_FUSE * 5.0) : (t += 1.0 / 60.0) {
        _ = p.update(1.0 / 60.0, away, 400, .{});
        if (p.burstsThisFrame > 1) everSimultaneous += 1;
    }
    try std.testing.expect(p.husks[1].state == .dead);
    try std.testing.expect(p.husks[2].state == .dead);
    try std.testing.expect(!p.husks[3].dying());
    try std.testing.expectEqual(@as(u32, 0), everSimultaneous);
    std.debug.print("  chain: husks {d:.1} m apart go in a run, never on one frame; one at {d:.1} m stays cold\n", .{ SHATTER_R * 0.6, SHATTER_R * 9.0 });
}

test "IT DIES EASILY AND IT HITS FEEBLY — everything it is worth is in the burst" {
    try std.testing.expect(HP_MAX < 100.0);
    try std.testing.expect(SHATTER_HIT.dmg > CLOUT_HIT.dmg * 2.5);
    std.debug.print("  clout {d:.0} dmg against a burst of {d:.0}\n", .{ CLOUT_HIT.dmg, SHATTER_HIT.dmg });
    try std.testing.expect(combat.ailRow(.bleed).elem == null);
    try std.testing.expect(SHATTER_HIT.dose.at(.bleed) > 0);
}

test "the pick is positional and the clout lands once per swing" {
    try std.testing.expectEqual(Choice.clout, classify(1.6, 0, 1.0, true, false));
    try std.testing.expectEqual(Choice.close, classify(3.0, 0, 1.0, true, false));
    try std.testing.expectEqual(Choice.rest, classify(AGGRO_R + 1.0, 0, 1.0, true, false));
    try std.testing.expectEqual(Choice.hold, classify(AGGRO_R + 1.0, HOME_R + 1.0, 1.0, true, false));

    var h = Husk.spawn(mathx.zero3, 0, 1.0, 0.3);
    const hero = v3(0, 0, 1.1);
    h.facing = mathx.headingXZ(mathx.dirXZ(h.pos, hero));
    h.enter(.clout);
    var landed: u32 = 0;
    var t: f32 = 0;
    while (t < CLOUT_WIND + CLOUT_STRIKE + CLOUT_RECOVER + 0.1) : (t += 1.0 / 60.0) {
        if (h.update(1.0 / 60.0, hero, 400, .{}) != null) landed += 1;
    }
    try std.testing.expectEqual(@as(u32, 1), landed);
}

test "THE BLOW LANDS ON THE MAN WHERE HE STANDS — thrown for real, anywhere its own band picks it" {
    const dt: f32 = 1.0 / 120.0;
    var misses: usize = 0;
    var thrown: usize = 0;
    var widest: f32 = 0;
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, wf.FOE_SCALE_HI }) |scale| {
        const probe = Husk.spawn(mathx.ground(0, 0), 0, scale, 0.31);
        const apart = foe.closestApproach(probe.bodyR());
        var lo: f32 = apart;
        var hi: f32 = AGGRO_R;
        for (0..48) |_| {
            const mid = (lo + hi) * 0.5;
            if (classify(mid, 0, scale, true, false) == Choice.clout) lo = mid else hi = mid;
        }
        const far = lo;
        widest = @max(widest, far - cloutBand(scale));
        for ([_]f32{ 0, 30, 55 }) |deg| {
            for ([_]f32{ 0.0, 0.34, 0.67, 0.92, 1.0 }) |u| {
                const stand = lerpF(apart + 0.05, far - 0.002, u);
                if (classify(stand, 0, scale, true, false) != Choice.clout) continue;
                thrown += 1;
                const a = mathx.radians(deg);
                var c = Husk.spawn(mathx.ground(0, 0), 0, scale, 0.31);
                const hero = v3(@sin(a) * stand, 0, @cos(a) * stand);
                c.enter(.clout);
                var hit = false;
                var guard: usize = 0;
                while (guard < 2000) : (guard += 1) {
                    if (c.update(dt, hero, 400.0, .{}) != null) {
                        hit = true;
                        break;
                    }
                    if (c.state != .clout) break;
                }
                if (!hit) {
                    misses += 1;
                    std.debug.print("\n  x{d:.2} at {d:.2} m, {d:.0} deg off: MISSED — the band runs to {d:.2} m, the stroke bills to {d:.2}\n", .{ scale, stand, deg, far, foe.hurtReach(CLOUT_R, scale) });
                }
            }
        }
    }
    std.debug.print("\n  salthusk: {d} stands thrown across three scales, {d} billed nothing; band overruns its reach by at most {d:.2} m\n", .{ thrown, misses, widest });
    try std.testing.expectEqual(@as(usize, 0), misses);
    try std.testing.expect(widest <= 0.001);
}
