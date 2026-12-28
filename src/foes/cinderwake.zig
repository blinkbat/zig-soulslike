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
const elemfx = @import("../gfx/elemfx.zig");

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


pub const H: f32 = 2.08;
const HIP_HALF = heromod.HIP_HALF * 0.92;
const SHOULDER_HALF = heromod.SHOULDER_HALF * 0.88;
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
/// The rake uses its own hands; the held slot is a shared-rig placeholder.
const HELD = heromod.HELD;

const solePatches = [_]heromod.SolePatch{
    .{ .bone = ANKL, .heel = 0.040 * H, .toe = 0.158 * H, .halfW = 0.048 * H, .drop = 0.032 * H },
    .{ .bone = ANKR, .heel = 0.040 * H, .toe = 0.158 * H, .halfW = 0.048 * H, .drop = 0.032 * H },
};

// screen ∝ albedo^(1/2.2) puts it well above its albedo: crust 34 -> screen ~112, seam 226 clips toward white, which is the point.
const CRUST = rgba(21, 18, 19, 255);
const CRUST_LT = rgba(52, 46, 42, 255);
const CHAR = rgba(16, 14, 13, 255);
const ASH_DUST = rgba(118, 110, 102, 190);
const SEAM = rgba(216, 58, 8, 121);
const SEAM_DK = rgba(98, 19, 4, 202);
const EYE = rgba(255, 172, 72, 255);

pub var AGGRO_R: f32 = 14.0;
const HOME_R: f32 = 2.4;
const WALK_SPEED: f32 = heromod.WALK_SPEED_BANK * 0.55;
/// Just over the hero's WALK (1.7) and half his run. Backing off on foot does not shake it; RUNNING does.
const CHASE_SPEED: f32 = heromod.WALK_SPEED_BANK * 1.02;
const ACCEL: f32 = 2.6;
const TURN_RATE: f32 = 2.4;

const BODY_R: f32 = 0.43;
const HURT_R: f32 = 0.65;
const CENTER_F: f32 = 0.56;
const TOP_F: f32 = 1.00;

const HP_MAX: f32 = 130.0;
const POISE_MAX: f32 = 22.0;
const STANCE_MAX: f32 = 34.0;
const RESISTS = combat.resists(.{ .fire = 75, .cold = -70, .chaos = 25 });
pub var SOULS: u32 = 180;

const RAKE_R: f32 = 1.95;
const RAKE_FRONT_DOT: f32 = 0.42;
const RAKE_WIND: f32 = 0.44;
const RAKE_STRIKE: f32 = 0.20;
const RAKE_IMPACT_K: f32 = foe.MELEE_IMPACT_K;
const RAKE_RECOVER: f32 = 0.72;
/// Metres pre-scale the rake carries the body in (`foe.strokeStep`); the band is widened by the share landed at impact.
const RAKE_STEP: f32 = 0.50;
const RAKE_CD: f32 = 2.4;
pub var RAKE_HIT = combat.Hit{ .dmg = 13, .poise = 12, .stance = 9, .elem = combat.elems(.{ .fire = 11 }) };

pub const EMBER_R: f32 = 0.52;
pub const EMBER_LIFE: f32 = 6.5;
const TRAIL_SPACING: f32 = 0.42;
/// PER SECOND STANDING IN IT. Burning decays at 30/s (`combat.AILS`), so this is net +28 and a stand-in fills the meter in 3.6 s. Crossing costs the entry bolus alone (`foe.ENTRY_BOLUS`) — a fifth of the bar, gone in 0.66 s.
pub const TRAIL_BUILD: f32 = 58.0;

comptime {
    std.debug.assert(H > heromod.H);
    std.debug.assert(TRAIL_SPACING < 2.0 * EMBER_R);
    std.debug.assert(RAKE_WIND >= foe.TELL_MIN);
    std.debug.assert(CHASE_SPEED > heromod.WALK_SPEED_BANK and CHASE_SPEED < heromod.RUN_SPEED_BANK);
    std.debug.assert(CHASE_SPEED * EMBER_LIFE > 8.0 and CHASE_SPEED * EMBER_LIFE < 14.0);
}

const DEATH_DUR: f32 = 1.15;
const DISS_DUR: f32 = 1.0;
const SHOVE_DECAY: f32 = 7.0;
const DISSOLVE = foe.Dissolve{ .rate = 40.0, .spread = 0.5, .rise = 0.9, .flake = ASH_DUST };

const A_PROT: f32 = 2.6;
const HUNCH: f32 = 16.0;
const PELVIS_SHARE: f32 = 1.0 / 6.0;

const SEAM_RATE: f32 = 14.0;
const SEAM_RATE_RAKE: f32 = 60.0;
const HIT_ASH_LIGHT = 4;
const HIT_ASH_HEAVY = 9;
const PARRY_ASH = 9;
const PARTS = 60;
comptime {
    std.debug.assert(@as(f32, PARTS) >= SEAM_RATE_RAKE * 0.52 +
        @as(f32, @floatFromInt(PARRY_ASH + foe.hitParts(HIT_ASH_HEAVY) + foe.WOUND_PARTS)));
}

const State = enum { idle, walk, rake, stunlight, stunheavy, dead };

const Choice = enum { rest, hold, close, rake };

fn rakeBand(scale: f32) f32 {
    return foe.stepBand(RAKE_R, RAKE_STEP, RAKE_IMPACT_K, scale);
}

/// Measured edge to edge against a centre-to-centre bill, the band ran 0.24 m past the reach at scale 1 and 1.00 m at `wf.FOE_SCALE_LO`.
fn classify(sensed: f32, homeGap: f32, scale: f32, rakeReady: bool, rooted: bool) Choice {
    if (sensed > AGGRO_R) return if (homeGap > HOME_R) .hold else .rest;
    if (sensed <= rakeBand(scale) and rakeReady) return .rake;
    if (rooted) return .rest;
    return .close;
}

pub const Model = struct {
    bone: [N]rl.Mesh,
    ribs: [2]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        return .{ .bone = buildBones(), .ribs = .{ ribMesh(-1), ribMesh(1) }, .mat = gfx.material(shader, "cinder wake") };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, c: *const Cinder) void {
        for (0..HELD) |i| rl.drawMesh(self.bone[i], self.mat, c.xf[i]);
        for (self.ribs, c.ribs) |mesh, xf| rl.drawMesh(mesh, self.mat, xf);
    }
};

pub const Cinder = struct {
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
    rakeCd: f32 = 0,
    speed: f32 = 0,
    lift: f32 = 0,

    phase: f32 = 0,
    moving: f32 = 0,
    fwdB: f32 = 1,
    latB: f32 = 0,
    speedS: f32 = 0,

    laid: f32 = 0,
    dropAt: ?rl.Vector3 = null,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    heroLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    heroHit: ?combat.Hit = null,
    justDied: bool = false,
    parried: bool = false,
    parry: foe.Parry = .{},
    motion: foe.StrokeMotion = .{},
    deflect: foe.Deflect = .{},
    fade: f32 = 0,
    gone: bool = false,

    parts: [PARTS]foe.Particle = [_]foe.Particle{.{}} ** PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    aiRng: mathx.Rng = mathx.Rng.init(2),

    xf: [N]rl.Matrix = undefined,
    ribs: [2]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = REST,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Cinder {
        var c = Cinder{ .pos = home, .home = home, .facing = faceYaw, .scale = scale, .seed = seed };
        c.fxRng = foe.fxStream(seed, 51217.0, 0xC1AD);
        c.aiRng = foe.fxStream(seed, 28879.0, 7);
        c.rakeCd = seed * 0.8;
        c.pose();
        return c;
    }

    pub fn centerWorld(self: *const Cinder) rl.Vector3 {
        return foe.bodyPoint(self.pos, CENTER_F * H, self.scale, self.lift);
    }
    pub fn lockPoint(self: *const Cinder) rl.Vector3 {
        return foe.markOn(self.xf[CHEST], v3(0, 0.03 * H, 0));
    }
    pub fn topWorld(self: *const Cinder) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * H, self.scale, self.lift);
    }
    pub fn hurtRadius(self: *const Cinder) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Cinder) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Cinder) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Cinder) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Cinder) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn airborne(_: *const Cinder) bool {
        return false;
    }
    pub fn flashFrac(self: *const Cinder) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn kind(self: *const Cinder) wf.FoeKind {
        _ = self;
        return .cinder_wake;
    }

    pub fn navWant(self: *const Cinder, quarry: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle and self.state != .walk) return null;
        return foe.navChase(self, quarry, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Cinder, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    fn strokeTarget(self: *const Cinder) foe.StrokePose {
        if (self.state != .rake) return .{};
        return foe.strokePose(self.t, .{ .wind = RAKE_WIND, .strike = RAKE_STRIKE, .recover = RAKE_RECOVER });
    }

    fn stunAmount(self: *const Cinder) f32 {
        return foe.stunShape(self, foe.recoilPose);
    }

    pub fn update(self: *Cinder, dt: f32, quarry: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.heroHit = null;
        self.parried = false;
        self.deflect.tick(dt);
        self.dropAt = null;
        self.justDied = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.t += dt;
        self.rakeCd = mathx.maxF(0, self.rakeCd - dt);
        foe.tickBody(self, dt, quarry, bounds, AGGRO_R, SHOVE_DECAY);

        var movedDist: f32 = 0;
        var moveSpeed: f32 = 0;
        var moveYaw: ?f32 = null;

        switch (self.state) {
            .dead => {
                self.speed = 0;
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
            .stunlight, .stunheavy => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (foe.stunOver(self, self.state == .stunheavy)) self.enter(.idle);
            },
            .rake => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (self.t < RAKE_WIND) self.faceToward(quarry, dt);
                _ = foe.strokeStep(self, bounds, RAKE_STEP * self.scale, self.t, self.t - dt, RAKE_WIND, RAKE_STRIKE);

                if (self.t >= RAKE_WIND + RAKE_STRIKE + RAKE_RECOVER) {
                    self.heroLatch = false;
                    self.enter(.idle);
                }
            },
            .idle, .walk => {
                const sensed = foe.senseHero(&self.leash, self.pos, quarry, AGGRO_R);
                const homeGap = mathx.distXZ(self.pos, foe.homeFor(self));
                switch (classify(sensed, homeGap, self.scale, self.rakeCd <= 0, self.root.held())) {
                    .rest => {
                        if (sensed <= AGGRO_R) self.faceToward(quarry, dt);
                        self.state = if (foe.postAmble(self, dt, bounds, WALK_SPEED, ACCEL, sensed, AGGRO_R, TURN_RATE, &movedDist, &moveSpeed, &moveYaw)) .walk else .idle;
                    },
                    .rake => {
                        self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                        self.rakeCd = RAKE_CD * self.aiRng.range(0.85, 1.25);
                        self.heroLatch = false;
                        self.enter(.rake);
                        sfx.world(.shroom_coo, self.pos);
                    },
                    .hold, .close => |ch| {
                        foe.chaseOrHold(self, ch == .hold, quarry, dt, bounds, WALK_SPEED, CHASE_SPEED, ACCEL, TURN_RATE, &movedDist, &moveSpeed, &moveYaw);
                        self.state = .walk;
                        self.layTrail(movedDist);
                    },
                }
            },
        }

        heromod.advanceGait(&self.phase, &self.moving, &self.fwdB, &self.latB, &self.speedS, dt, movedDist / self.scale, moveSpeed, moveYaw, self.facing);
        self.emitSeams(dt);
        if (self.state == .rake and self.t >= RAKE_WIND and self.t - dt < RAKE_WIND) sfx.world(.swing_heavy, self.pos);
        self.motion.tick(self.strokeTarget(), self.stunAmount(), dt);
        self.pose();
        const at = RAKE_WIND + RAKE_STRIKE * RAKE_IMPACT_K;
        const until: ?f32 = if (self.state == .rake) at - self.t else null;
        if (foe.catchMelee(self, foe.hurtReach(RAKE_R, self.scale), RAKE_FRONT_DOT, until)) {
            self.ashBurst(foe.markOn(self.xf[WRR], mathx.zero3), PARRY_ASH);
        } else if (self.state == .rake and self.t >= at and self.t < RAKE_WIND + RAKE_STRIKE) {
            self.tryRake(quarry);
        }
        self.tryHit(blade);
        return self.heroHit;
    }

    fn layTrail(self: *Cinder, moved: f32) void {
        if (self.state == .dead) return;
        const step = TRAIL_SPACING * self.scale;
        self.laid += moved;
        if (self.laid < step) return;
        self.laid -= step;
        self.dropAt = v3(self.pos.x, self.pos.y, self.pos.z);
    }

    fn tryRake(self: *Cinder, quarry: rl.Vector3) void {
        _ = foe.billFront(self, quarry, foe.hurtReach(RAKE_R, self.scale), RAKE_FRONT_DOT, RAKE_HIT);
    }

    pub fn tryHit(self: *Cinder, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, .{ .light = 0.60, .heavy = 1.30 });
        self.ashBurst(s.contact, foe.hitParts(if (heavy) HIT_ASH_HEAVY else HIT_ASH_LIGHT));
        sfx.world(.shroom_hurt, self.pos);
        switch (s.reaction) {
            .death => self.enterDeath(),
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn enter(self: *Cinder, s: State) void {
        self.state = s;
        self.t = 0;
    }
    fn enterStun(self: *Cinder, s: State) void {
        self.heroLatch = false;
        self.enter(s);
    }
    fn enterDeath(self: *Cinder) void {
        if (self.state == .dead) return;
        self.heroLatch = false;
        self.enter(.dead);
        self.justDied = true;
        sfx.world(.shroom_die, self.pos);
    }
    pub fn stagger(self: *Cinder, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugRake(self: *Cinder) void {
        self.heroLatch = false;
        self.enter(.rake);
    }
    pub fn debugKill(self: *Cinder) void {
        self.enterDeath();
    }

    fn emitSeams(self: *Cinder, dt: f32) void {
        if (self.state == .dead) return;
        const raking = self.state == .rake;
        var owed = foe.emitDue(&self.fxAccum, dt, if (raking) SEAM_RATE_RAKE else SEAM_RATE);
        const sig = elemfx.sig(.fire);
        while (owed > 0) : (owed -= 1) {
            const from = if (raking and self.fxRng.float() < 0.6)
                foe.markOn(self.xf[if (self.fxRng.float() < 0.5) WRL else WRR], mathx.zero3)
            else
                foe.markOn(self.xf[CHEST], v3(self.fxRng.signed() * 0.05 * H, self.fxRng.range(-0.03, 0.06) * H, 0.05 * H));
            const a = self.fxRng.angle();
            const sp = self.fxRng.range(0.2, 0.7);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = from,
                .v = v3(mathx.cosf(a) * sp, self.fxRng.range(0.5, 1.4), mathx.sinf(a) * sp),
                .life = self.fxRng.range(0.24, 0.52),
                .r0 = sig.r0,
                .r1 = sig.r1,
                .style = .flame,
                .col = sig.core,
                .col1 = sig.cool,
                .grav = sig.grav,
                .drag = sig.drag,
            });
        }
    }

    const ASH_PUFF = foe.Puff{
        .blast = foe.Blast.of(foe.DUST_DRAG, 0.30, 0.55),
        .spdLo = 0.4,
        .upLo = 0.4,
        .upHi = 1.5,
        .rLo = 0.026,
        .rHi = 0.052,
        .col = ASH_DUST,
        .col1 = foe.DUST_THIN,
    };
    fn ashBurst(self: *Cinder, at: rl.Vector3, n: i32) void {
        foe.dustPuff(self, at, n, 2.0, 0.18, ASH_PUFF);
    }

    pub fn drawFx(self: *const Cinder) void {
        foe.drawParticles(&self.parts);
    }
    pub fn draw(self: *const Cinder, model: *const Model) void {
        model.draw(self);
    }

    pub fn pose(self: *Cinder) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(foe.SINK_HUMANOID, self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const hipY = self.rest[ROOT].y;
        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.55);
        const stun = self.motion.reaction;
        const m = self.moving * (1.0 - dk);
        const pel = heromod.pelvisChannels(self.phase, m, self.fwdB, self.latB, A_PROT);
        const rake = self.motion.body;

        const bodyPitch = HUNCH + 14.0 * rake - 24.0 * stun + 44.0 * dk;
        const leanX = PELVIS_SHARE * bodyPitch;
        const waist = (1.0 - PELVIS_SHARE) * bodyPitch;
        const lumber = 3.6 * mathx.sinf(std.math.tau * self.phase) * m;
        const bellows = mathx.sinf(self.elapsed * 0.9 + self.seed * 6.28) * (1.0 - m) * (1 - dk);

        var wx: [N]rl.Matrix = undefined;
        const collapse = lerpF(hipY, 0.22 * H, dk);
        const pelvY = if (dead) collapse else hipY + pel.bob - pel.dip;
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = 9.0 * dk + lumber * 0.5,
            .pitch = leanX,
            .prot = pel.prot,
            .sway = pel.sway,
            .pelvY = pelvY,
            .lift = sink,
        }, facingDeg, self.pos);
        if (!dead) {
            heromod.legPair(&wx, &self.rest, self.pos.y, self.phase, m, 0, self.fwdB, self.latB, solePatches);
        } else {
            heromod.deadLegs(&wx, self.rest, solePatches, self.pos.y + sink, self.facing, dk);
        }
        self.poseUpper(&wx, waist, rake, stun, dk, pel.prot, lumber, bellows);
        wx[HELD] = wx[WRR];
        heromod.deflectUpper(&wx, self.deflect.spring.v, self.facing, false);
        const heat = (1 - dk) * (5 + 4 * bellows + 18 * self.motion.load - 6 * self.motion.drive + 9 * stun);
        for (&self.ribs, [_]f32{ -1, 1 }) |*rib, side|
            rib.* = mathx.placeAt(ribHinge(side), ry(side * heat), wx[CHEST]);
        self.xf = wx;
    }

    fn poseUpper(self: *Cinder, wx: *[N]rl.Matrix, waist: f32, rake: f32, stun: f32, dk: f32, prot: f32, lumber: f32, bellows: f32) void {
        const rest = self.rest;
        const twoPi = std.math.tau;
        const m = self.moving * (1.0 - dk);
        const wonk = (self.seed - 0.5) * 6.0;
        const nod = 1.6 * mathx.cosf(2.0 * twoPi * self.phase) * m;

        setLocal(wx, SPINE, rest, mul3(rx(waist * 0.42 + nod), ry(-0.32 * prot + 6.0 * self.motion.body), rz(wonk * 0.5 - 0.3 * lumber)));
        setLocal(wx, CHEST, rest, mul3(rx(waist * 0.58 + nod * 0.6 + 1.0 * bellows), ry(-0.48 * prot + 8.0 * self.motion.body), rz(-wonk * 0.3 - 0.2 * lumber)));
        setLocal(wx, NECK, rest, rx(-10.0 * rake + 7.0 * dk - 5.0 * stun));
        setLocal(wx, SKULL, rest, mul3(rx(-18.0 * rake + 14.0 * dk - 22.0 * stun + 2.5 * bellows), ry(-0.4 * prot + 7 * art.glance(self.elapsed * 0.78, self.seed) * (1 - dk)), rz(wonk + 2 * bellows + 1.9 * lumber - 5.0 * rake)));

        const armStun = -44.0 * stun;
        const swing = -12.0 * heromod.armSwing(self.phase) * m * @abs(self.fwdB);
        const haul = -96.0 * self.motion.load;
        const drive = 62.0 * self.motion.drive;
        inline for (.{ SHL, SHR }, .{ ELL, ELR }, .{ WRL, WRR }, .{ 1.0, -1.0 }) |sh, el, wr, side| {
            const s = if (side > 0) swing else -swing;
            setLocal(wx, sh, rest, mul3(rx(-(6.0 + s) + (haul - drive) * (if (side > 0) @as(f32, 0.22) else 1.0) + armStun - 20.0 * dk), ry(if (side < 0) 26.0 * self.motion.body else -10.0 * self.motion.drive), rz(side * (12.0 + 3.0 * @abs(wonk)))));
            setLocal(wx, el, rest, rx(-(24.0 + 40.0 * self.motion.load - 10.0 * self.motion.drive)));
            setLocal(wx, wr, rest, rz(side * (5.0 + 14.0 * self.motion.drive)));
        }
    }
};

pub const Ember = struct {
    pos: rl.Vector3 = mathx.zero3,
    t: f32 = 0,
    live: bool = false,

    pub fn radius(self: *const Ember) f32 {
        const grow = mathx.smoothstep(0, 0.35, self.t);
        const spend = 1.0 - mathx.smoothstep(EMBER_LIFE - 1.2, EMBER_LIFE, self.t);
        return EMBER_R * grow * (0.55 + 0.45 * spend);
    }
    pub fn covers(self: *const Ember, p: rl.Vector3) bool {
        return self.live and self.t < EMBER_LIFE and mathx.distXZ(self.pos, p) <= self.radius();
    }
};

/// THE WHOLE FIELD'S TRAIL IN ONE RING. The pace is world metres and the spacing is the body's, so the smallest post keeps the most alive: 54 a wake.
const TRAIL_CAP: usize = 512;
const PER_WAKE = @as(usize, @intFromFloat(@ceil(CHASE_SPEED * EMBER_LIFE / (TRAIL_SPACING * wf.FOE_SCALE_LO))));
comptime {
    std.debug.assert(TRAIL_CAP >= PER_WAKE * 9);
}

const FLAME_RATE: f32 = 46.0;
const FLAME_PARTS = 128;
comptime {
    std.debug.assert(@as(f32, @floatFromInt(FLAME_PARTS)) >= FLAME_RATE * 0.52 * 2.0);
}

const CAP_N = wf.MAX_PER_KIND;

pub const Scorch = struct {
    model: Model,
    wakes: [CAP_N]Cinder = undefined,
    n: usize = 0,
    embers: [TRAIL_CAP]Ember = [_]Ember{.{}} ** TRAIL_CAP,
    head: usize = 0,
    soak: foe.Soak = .{},
    flame: [FLAME_PARTS]foe.Particle = [_]foe.Particle{.{}} ** FLAME_PARTS,
    flameHead: usize = 0,
    flameAccum: f32 = 0,
    flameRng: mathx.Rng = mathx.Rng.init(0xF1A3),

    pub fn init(shader: rl.Shader) Scorch {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Scorch) []Cinder {
        return self.wakes[0..self.n];
    }
    pub fn liveConst(self: *const Scorch) []const Cinder {
        return self.wakes[0..self.n];
    }
    pub fn reset(self: *Scorch, m: *const wf.Map) void {
        self.clearTrail();
        foe.resetGroup(Cinder, &self.wakes, &self.n, m, .cinder_wake);
    }
    pub fn clear(self: *Scorch) void {
        self.n = 0;
        self.clearTrail();
    }
    fn clearTrail(self: *Scorch) void {
        for (&self.embers) |*e| e.* = .{};
        self.head = 0;
    }
    pub fn setShader(self: *Scorch, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Scorch, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }

    pub fn lay(self: *Scorch, at: rl.Vector3) void {
        self.embers[self.head] = .{ .pos = at, .live = true };
        self.head = (self.head + 1) % TRAIL_CAP;
    }

    pub fn update(self: *Scorch, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        var worst: ?foe.Blow = null;
        for (self.live()) |*c| {
            if (c.update(dt, c.threat.aim(hero), bounds, blade)) |h| foe.worseBlow(&worst, h, c.pos, &c.threat);
            if (c.dropAt) |at| self.lay(at);
        }
        self.tickTrail(dt);
        return worst;
    }

    fn tickTrail(self: *Scorch, dt: f32) void {
        foe.tickParticles(&self.flame, dt, 0);
        var liveN: usize = 0;
        for (&self.embers) |*e| {
            if (!e.live) continue;
            e.t += dt;
            if (e.t >= EMBER_LIFE) {
                e.live = false;
                continue;
            }
            liveN += 1;
        }
        if (liveN == 0) return;
        var owed = foe.emitDue(&self.flameAccum, dt, FLAME_RATE);
        const sig = elemfx.sig(.fire);
        while (owed > 0) : (owed -= 1) {
            const pick = self.pickLive(liveN) orelse break;
            const e = &self.embers[pick];
            const a = self.flameRng.angle();
            const rr = self.flameRng.float() * e.radius();
            const cold = e.t / EMBER_LIFE;
            foe.emitPart(&self.flame, &self.flameHead, .{
                .p = v3(e.pos.x + mathx.cosf(a) * rr, e.pos.y + 0.02, e.pos.z + mathx.sinf(a) * rr),
                .v = v3(self.flameRng.signed() * 0.12, self.flameRng.range(0.35, 1.05) * (1.0 - 0.45 * cold), self.flameRng.signed() * 0.12),
                .life = self.flameRng.range(0.28, 0.52),
                .r0 = sig.r0 * 1.4,
                .r1 = sig.r1 * 1.6,
                .style = .flame,
                .col = if (cold > 0.7) sig.cool.? else sig.core,
                .col1 = sig.ash,
                .grav = sig.grav * 0.7,
                .drag = sig.drag,
            });
        }
    }

    fn pickLive(self: *Scorch, liveN: usize) ?usize {
        if (liveN == 0) return null;
        var want: usize = @intFromFloat(self.flameRng.float() * @as(f32, @floatFromInt(liveN)));
        if (want >= liveN) want = liveN - 1;
        for (&self.embers, 0..) |*e, i| {
            if (!e.live) continue;
            if (want == 0) return i;
            want -= 1;
        }
        return null;
    }

    pub fn scorching(self: *Scorch, dt: f32, hero: rl.Vector3) f32 {
        return self.soak.step(self.burning(hero), dt, TRAIL_BUILD);
    }
    pub fn burning(self: *const Scorch, at: rl.Vector3) bool {
        for (&self.embers) |*e| {
            if (e.covers(at)) return true;
        }
        return false;
    }
    pub fn emberCount(self: *const Scorch) u32 {
        var n: u32 = 0;
        for (&self.embers) |*e| {
            if (e.live and e.t < EMBER_LIFE) n += 1;
        }
        return n;
    }

    pub fn draw(self: *const Scorch, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Scorch) void {
        for (self.liveConst()) |*c| c.drawFx();
        foe.drawParticles(&self.flame);
    }
    pub fn pierce(self: *Scorch, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Scorch) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn anyParried(self: *const Scorch) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn soulsDropped(self: *const Scorch) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Scorch) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Scorch) u32 {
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
    mesh[HIPL] = thighMesh(311);
    mesh[KNEEL] = shinMesh();
    mesh[ANKL] = footMesh(1.0);
    mesh[HIPR] = thighMesh(313);
    mesh[KNEER] = shinMesh();
    mesh[ANKR] = footMesh(-1.0);
    mesh[SHL] = upperArmMesh(1.0);
    mesh[ELL] = forearmMesh(1.0);
    mesh[WRL] = clawMesh(1.0);
    mesh[SHR] = upperArmMesh(-1.0);
    mesh[ELR] = forearmMesh(-1.0);
    mesh[WRR] = clawMesh(-1.0);
    return mesh;
}

fn seamStripe(b: *Builder, from: rl.Vector3, to: rl.Vector3, w: f32, col: rl.Color) void {
    b.addCapsule(from, to, w, w * 0.7, 5, col);
}

fn pelvisMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, 0, 0), v3(0.088 * H, 0.070 * H, 0.076 * H), 9, 6, CRUST);
    b.addBlob(v3(0, -0.030 * H, 0.006 * H), v3(0.078 * H, 0.040 * H, 0.068 * H), 8, 5, CHAR);
    b.setMat(.plain);
    seamStripe(&b, v3(0.020 * H, -0.020 * H, 0.062 * H), v3(-0.014 * H, 0.026 * H, 0.058 * H), 0.007 * H, SEAM_DK);
    return b.toMesh();
}

fn lumbarMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, -0.035 * H, 0), v3(0, 0.078 * H, 0), 0.070 * H, 0.082 * H, 9, CRUST);
    b.addBlob(v3(0, 0.030 * H, -0.020 * H), v3(0.072 * H, 0.063 * H, 0.057 * H), 10, 14, CHAR);
    b.setMat(.plain);
    const split = v3(-0.013 * H, 0.046 * H, 0.078 * H);
    seamStripe(&b, v3(0.008 * H, -0.015 * H, 0.073 * H), split, 0.005 * H, SEAM);
    seamStripe(&b, split, v3(0.014 * H, 0.091 * H, 0.079 * H), 0.004 * H, SEAM);
    seamStripe(&b, split, v3(-0.047 * H, 0.071 * H, 0.065 * H), 0.003 * H, SEAM_DK);
    for ([_]f32{ -1, 1 }) |side| {
        const shoulder = v3(side * 0.056 * H, (0.071 + side * 0.009) * H, 0.054 * H);
        b.addCapsule(shoulder, v3(side * 0.026 * H, 0.015 * H, 0.058 * H), 0.017 * H, 0.014 * H, 10, CHAR);
    }
    return b.toMesh();
}

fn ribHinge(side: f32) rl.Vector3 {
    return v3(side * 0.094 * H, 0.041 * H, 0.04 * H);
}

fn ribMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    const hinge = ribHinge(side);
    b.setMat(.skin);
    for (0..4) |j| {
        const u: f32 = @floatFromInt(j);
        const y = (0.034 - 0.022 * u) * H;
        const root = v3(-side * 0.009 * H, y - 0.009 * H, -0.005 * H);
        const bend = v3(-side * 0.037 * H, y + 0.006 * H, (0.044 - 0.002 * u) * H);
        const end = v3(-side * (0.08 - 0.003 * u) * H, y, (0.057 - 0.003 * (u - 1) * (u - 1)) * H);
        b.addCapsule(root, bend, 0.015 * H, 0.012 * H, 9, CRUST_LT);
        b.addCapsule(bend, end, 0.012 * H, 0.008 * H, 9, CHAR);
        const edge = v3(0, -0.007 * H, 0.006 * H);
        seamStripe(&b, mathx.addV(end, edge), mathx.addV(bend, edge), 0.003 * H, SEAM);
    }
    b.addCapsule(v3(0, -0.033 * H, 0), v3(-0.2 * hinge.x, 0.034 * H, 0), 0.016 * H, 0.019 * H, 8, CHAR);
    return b.toMesh();
}

fn chestMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    inline for (.{ -1.0, 1.0 }) |side| {
        b.addCapsule(v3(side * 0.042 * H, 0.058 * H, 0), v3(side * SHOULDER_HALF * H, 0.058 * H, 0), 0.042 * H, 0.034 * H, 12, CRUST);
    }
    art.mottled(&b, v3(0, 0.040 * H, 0), v3(0.108 * H, 0.086 * H, 0.088 * H), 12, 18, CHAR, CRUST_LT, 9);
    b.addBlob(v3(0, -0.006 * H, 0.010 * H), v3(0.096 * H, 0.054 * H, 0.080 * H), 9, 6, CRUST_LT);
    b.addBlob(v3(0, 0.086 * H, -0.008 * H), v3(0.092 * H, 0.036 * H, 0.080 * H), 8, 6, CHAR);
    b.setMat(.plain);
    b.addBlob(v3(0, 0.039 * H, 0.074 * H), v3(0.050 * H, 0.048 * H, 0.024 * H), 9, 13, SEAM);
    b.addBlob(v3(0, 0.039 * H, 0.085 * H), v3(0.018 * H, 0.032 * H, 0.016 * H), 8, 10, EYE);
    return b.toMesh();
}

fn neckMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, 0, 0), v3(0, 0.048 * H, -0.004 * H), 0.026 * H, 0.028 * H, 7, CHAR);
    return b.toMesh();
}

fn skullMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    art.mottled(&b, v3(0, 0.020 * H, 0.002 * H), v3(0.048 * H, 0.052 * H, 0.052 * H), 11, 17, CHAR, CRUST_LT, 8);
    for ([_]f32{ -1, 1 }) |s| {
        const temple = v3(s * 0.037 * H, 0.036 * H, 0.032 * H);
        const cheek = v3(s * 0.035 * H, 0.005 * H, 0.042 * H);
        b.addCapsule(v3(s * 0.005 * H, 0.028 * H, 0.050 * H), temple, 0.007 * H, 0.010 * H, 8, CHAR);
        b.addCapsule(cheek, v3(s * 0.022 * H, -0.026 * H, 0.044 * H), 0.012 * H, 0.008 * H, 9, CRUST_LT);
        seamStripe(&b, temple, cheek, 0.004 * H, SEAM);
        art.plume(&b, temple, v3(s * 0.059 * H, 0.057 * H, -0.012 * H), v3(s * 0.042 * H, (0.099 + s * 0.014) * H, -0.064 * H), v3(0, 0.021 * H, 0.009 * H), CHAR, CRUST_LT);
    }
    b.addBlob(v3(0, -0.010 * H, 0.020 * H), v3(0.034 * H, 0.026 * H, 0.034 * H), 7, 5, CHAR);
    b.setMat(.plain);
    b.addBlob(v3(0.019 * H, 0.024 * H, 0.042 * H), v3(0.012 * H, 0.011 * H, 0.008 * H), 5, 5, EYE);
    b.addBlob(v3(-0.019 * H, 0.024 * H, 0.042 * H), v3(0.012 * H, 0.011 * H, 0.008 * H), 5, 5, EYE);
    seamStripe(&b, v3(0.004 * H, 0.062 * H, 0.020 * H), v3(-0.008 * H, 0.040 * H, -0.030 * H), 0.005 * H, SEAM_DK);
    return b.toMesh();
}

fn thighMesh(seed: u64) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(seed);
    b.setMat(.skin);
    const len = heromod.SEG_THIGH * H;
    b.addCapsule(v3(0, 0, 0), v3(0, -len, 0), 0.040 * H, 0.032 * H, 8, CRUST);
    b.addBlob(v3(0, 0.004 * H, 0), v3(0.045 * H, 0.042 * H, 0.044 * H), 7, 5, CRUST);
    b.addBlob(v3(rng.signed() * 0.010 * H, -len * 0.5, 0.006 * H), v3(0.036 * H, 0.062 * H, 0.034 * H), 6, 5, CHAR);
    b.setMat(.plain);
    seamStripe(&b, v3(0.026 * H, -len * 0.18, 0.020 * H), v3(0.020 * H, -len * 0.82, 0.014 * H), 0.005 * H, SEAM_DK);
    return b.toMesh();
}

fn shinMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const len = heromod.SEG_SHANK * H;
    art.mottled(&b, v3(0, -len * 0.38, -0.012 * H), v3(0.032 * H, len * 0.39, 0.035 * H), 7, 11, CHAR, CRUST_LT, 5);
    b.addCapsule(v3(0, 0, 0), v3(0, -len, 0.004 * H), 0.030 * H, 0.020 * H, 8, CRUST);
    b.addBlob(v3(0, 0.002 * H, 0), v3(0.034 * H, 0.032 * H, 0.034 * H), 6, 5, CRUST);
    b.addBlob(v3(0, -len * 0.27, -0.006 * H), v3(0.028 * H, 0.052 * H, 0.026 * H), 6, 5, CHAR);
    return b.toMesh();
}

fn footMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, 0, 0.042 * H), v3(0.034 * H, 0.032 * H, 0.082 * H), 7, 12, CHAR);
    for ([_]f32{ -1, 0, 1 }) |toe| {
        const x = side * toe * 0.028 * H;
        b.addCapsule(v3(x * 0.62, -0.010 * H, 0.064 * H), v3(x, -0.019 * H, (0.131 - 0.012 * toe) * H), 0.017 * H, 0.013 * H, 8, CRUST_LT);
    }
    b.setMat(.plain);
    b.addBlob(v3(side * 0.004 * H, -0.014 * H, 0.030 * H), v3(0.020 * H, 0.006 * H, 0.052 * H), 6, 4, SEAM);
    return b.toMesh();
}

fn upperArmMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const len = heromod.SEG_UPARM * H;
    art.mottled(&b, v3(0, -len * 0.38, 0.008 * H), v3(0.031 * H, len * 0.39, 0.034 * H), 7, 11, CHAR, CRUST_LT, 5);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.010 * H, -len, 0), 0.028 * H, 0.022 * H, 7, CRUST);
    b.addBlob(v3(0, 0.002 * H, 0), v3(0.033 * H, 0.032 * H, 0.032 * H), 6, 5, CRUST_LT);
    b.setMat(.plain);
    seamStripe(&b, v3(side * 0.020 * H, -len * 0.13, 0.010 * H), v3(side * 0.014 * H, -len * 0.86, 0.008 * H), 0.004 * H, SEAM_DK);
    return b.toMesh();
}

fn forearmMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const len = heromod.SEG_FOREARM * H;
    art.mottled(&b, v3(0, -len * 0.38, -0.005 * H), v3(0.025 * H, len * 0.39, 0.027 * H), 7, 11, CHAR, CRUST_LT, 5);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.008 * H, -len, 0), 0.023 * H, 0.016 * H, 7, CRUST);
    b.addBlob(v3(0, 0.002 * H, 0), v3(0.026 * H, 0.025 * H, 0.026 * H), 6, 5, CRUST);
    b.setMat(.plain);
    seamStripe(&b, v3(side * 0.014 * H, -len * 0.10, 0.008 * H), v3(side * 0.010 * H, -len * 0.85, 0.006 * H), 0.004 * H, SEAM);
    return b.toMesh();
}

fn clawMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, -0.014 * H, 0.004 * H), v3(0.020 * H, 0.022 * H, 0.018 * H), 6, 5, CHAR);
    b.setMat(.plain);
    var i: i32 = 0;
    while (i < 3) : (i += 1) {
        const f = @as(f32, @floatFromInt(i)) - 1.0;
        b.addCapsule(
            v3(side * f * 0.012 * H, -0.024 * H, 0.006 * H),
            v3(side * f * 0.018 * H, -0.058 * H, 0.020 * H),
            0.007 * H,
            0.002 * H,
            5,
            if (i == 1) SEAM else SEAM_DK,
        );
    }
    return b.toMesh();
}


test "the cinder ribs open around a fixed hinge as the rake loads" {
    var c = Cinder.spawn(mathx.zero3, 0, 1, 0.4);
    const rest = c.ribs;
    c.motion.load = 1;
    c.pose();
    for ([_]f32{ -1, 1 }, 0..) |s, i| {
        const p = v3(-s * 0.077 * H, 0.012 * H, 0.057 * H);
        const pivot = foe.markOn(c.xf[CHEST], ribHinge(s));
        try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(c.ribs[i], mathx.zero3), pivot)) < 0.0001);
        try std.testing.expect(s * (foe.markOn(c.ribs[i], p).x - foe.markOn(rest[i], p).x) > 0.035);
    }
}

test "THE TRAIL IS LAID BY TRAVEL, NOT BY THE CLOCK — a standing wake burns no ground" {
    var c = Cinder.spawn(mathx.zero3, 0, 1.0, 0.3);
    var laid: u32 = 0;
    var t: f32 = 0;
    while (t < 6.0) : (t += 1.0 / 60.0) {
        _ = c.update(1.0 / 60.0, v3(0, 0, 40), 400, .{});
        if (c.dropAt != null) laid += 1;
    }
    try std.testing.expectEqual(@as(u32, 0), laid);
    try std.testing.expectApproxEqAbs(@as(f32, 0), mathx.distXZ(c.pos, c.home), 1e-4);
}

test "A WALKING WAKE LAYS ONE EMBER EVERY `TRAIL_SPACING` OF GROUND, and the line has no gap in it" {
    var s = Scorch{ .model = undefined };
    s.wakes[0] = Cinder.spawn(mathx.zero3, 0, 1.0, 0.3);
    s.n = 1;
    const hero = v3(0, 0, AGGRO_R - 1.0);
    var t: f32 = 0;
    while (t < 4.0) : (t += 1.0 / 60.0) _ = s.update(1.0 / 60.0, hero, 400, .{});

    const travelled = mathx.distXZ(s.wakes[0].pos, mathx.zero3);
    const expect = travelled / TRAIL_SPACING;
    const got: f32 = @floatFromInt(s.emberCount());
    std.debug.print("\n  cinder wake: walked {d:.2} m, laid {d:.0} embers (one per {d:.2} m)\n", .{ travelled, got, TRAIL_SPACING });
    try std.testing.expect(got >= expect - 2.0 and got <= expect + 2.0);

    var d: f32 = 0.1;
    while (d < travelled - 0.1) : (d += 0.05) {
        try std.testing.expect(s.burning(v3(0, 0, d)));
    }
}

test "THE TRAIL BURNS AND THEN GOES OUT — stand in it and the meter breaks, step off and it decays" {
    var s = Scorch{ .model = undefined };
    s.lay(mathx.zero3);
    const B = combat.ailRow(.burning);
    var burn = combat.Status{};
    var broke = false;
    var t: f32 = 0;
    while (t < EMBER_LIFE) : (t += 1.0 / 60.0) {
        s.tickTrail(1.0 / 60.0);
        burn.add(B, s.scorching(1.0 / 60.0, v3(0.1, 0, 0.1)));
        _ = burn.tick(B, 1.0 / 60.0, 100);
        if (burn.active()) broke = true;
    }
    std.debug.print("  trail: {d:.0}/s against a {d:.0}/s decay -> burning {s}\n", .{ TRAIL_BUILD, B.decay, if (broke) "BROKE" else "held" });
    try std.testing.expect(broke);
    try std.testing.expectApproxEqAbs(@as(f32, 0), s.scorching(1.0 / 60.0, v3(20, 0, 20)), 1e-6);

    s.tickTrail(0.5);
    try std.testing.expect(!s.burning(mathx.zero3));
    try std.testing.expectEqual(@as(u32, 0), s.emberCount());
}

test "ONE CROSSING IS A BILL, NOT A BURN — the entry bolus alone never breaks the meter" {
    var s = Scorch{ .model = undefined };
    s.lay(mathx.zero3);
    s.tickTrail(0.4); // grown to full radius
    const B = combat.ailRow(.burning);
    var burn = combat.Status{};
    const inside = v3(0.1, 0, 0);
    const outside = v3(20, 0, 20);

    var t: f32 = 0;
    while (t < 0.31) : (t += 1.0 / 60.0) {
        burn.add(B, s.scorching(1.0 / 60.0, inside));
        _ = burn.tick(B, 1.0 / 60.0, 100);
    }
    const afterOne = burn.meter;
    try std.testing.expect(!burn.active());
    std.debug.print("  one crossing costs {d:.0} of the {d:.0} burning meter\n", .{ afterOne, B.max });
    try std.testing.expect(afterOne > B.max * 0.15 and afterOne < B.max * 0.6);

    _ = s.scorching(1.0 / 60.0, outside);
    const clears = B.decayDelay + afterOne / B.decay;
    t = 0;
    while (t < clears + 0.1) : (t += 1.0 / 60.0) _ = burn.tick(B, 1.0 / 60.0, 100);
    std.debug.print("  ...and it clears in {d:.2} s off the body ({d:.2} s quiet, then {d:.0}/s)\n", .{ clears, B.decayDelay, B.decay });
    try std.testing.expectApproxEqAbs(@as(f32, 0), burn.meter, 1e-4);
}

test "THE TRAIL OUTLIVES THE BODY — killing it late leaves you standing in what it made" {
    var s = Scorch{ .model = undefined };
    s.wakes[0] = Cinder.spawn(mathx.zero3, 0, 1.0, 0.3);
    s.n = 1;
    const hero = v3(0, 0, AGGRO_R - 1.0);
    var t: f32 = 0;
    while (t < 2.0) : (t += 1.0 / 60.0) _ = s.update(1.0 / 60.0, hero, 400, .{});
    const before = s.emberCount();
    try std.testing.expect(before > 0);
    s.wakes[0].debugKill();
    t = 0;
    while (t < 0.5) : (t += 1.0 / 60.0) _ = s.update(1.0 / 60.0, hero, 400, .{});
    try std.testing.expect(s.emberCount() >= before - 2);
    const held = s.emberCount();
    t = 0;
    while (t < 1.0) : (t += 1.0 / 60.0) _ = s.update(1.0 / 60.0, hero, 400, .{});
    try std.testing.expect(s.emberCount() <= held);
}

test "IT CANNOT OUTRUN YOU, AND IT DOES NOT LET GO EITHER" {
    try std.testing.expect(CHASE_SPEED > heromod.WALK_SPEED_BANK);
    try std.testing.expect(CHASE_SPEED < heromod.RUN_SPEED_BANK * 0.6);
    const perWake: f32 = CHASE_SPEED * EMBER_LIFE;
    std.debug.print("  live trail behind one wake: {d:.1} m at {d:.2} m/s over {d:.1} s\n", .{ perWake, CHASE_SPEED, EMBER_LIFE });
    try std.testing.expect(perWake > 8.0 and perWake < 14.0);
}

test "the pick is positional: rake in reach, close outside it, and it goes home when he leaves" {
    try std.testing.expectEqual(Choice.rake, classify(2.0, 0, 1.0, true, false));
    try std.testing.expectEqual(Choice.close, classify(2.0, 0, 1.0, false, false));
    try std.testing.expectEqual(Choice.close, classify(4.0, 0, 1.0, true, false));
    try std.testing.expectEqual(Choice.rest, classify(AGGRO_R + 1.0, 0, 1.0, true, false));
    try std.testing.expectEqual(Choice.hold, classify(AGGRO_R + 1.0, HOME_R + 1.0, 1.0, true, false));
    try std.testing.expectEqual(Choice.rake, classify(2.0, 0, 1.0, true, true));
    try std.testing.expectEqual(Choice.rest, classify(4.0, 0, 1.0, true, true));
}

test "FIRE IS NOTHING TO IT AND COLD IS THE ANSWER" {
    const fire = combat.Hit{ .elem = combat.elems(.{ .fire = 40 }) };
    const cold = combat.Hit{ .elem = combat.elems(.{ .cold = 40 }) };
    var hot = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS);
    var iced = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS);
    _ = hot.hit(fire);
    _ = iced.hit(cold);
    const tookFire = HP_MAX - hot.hp;
    const tookCold = HP_MAX - iced.hp;
    std.debug.print("  40 fire takes {d:.0} hp, 40 cold takes {d:.0}\n", .{ tookFire, tookCold });
    try std.testing.expect(tookCold > tookFire * 5.0);
}

test "the rake is telegraphed and it only lands once per swing" {
    var c = Cinder.spawn(mathx.zero3, 0, 1.0, 0.3);
    const hero = v3(0, 0, 1.2);
    c.facing = mathx.headingXZ(mathx.dirXZ(c.pos, hero));
    c.debugRake();
    var landed: u32 = 0;
    var firstAt: f32 = 0;
    var t: f32 = 0;
    while (t < RAKE_WIND + RAKE_STRIKE + RAKE_RECOVER + 0.1) : (t += 1.0 / 60.0) {
        if (c.update(1.0 / 60.0, hero, 400, .{}) != null) {
            if (landed == 0) firstAt = t;
            landed += 1;
        }
    }
    try std.testing.expectEqual(@as(u32, 1), landed);
    try std.testing.expect(firstAt >= foe.TELL_MIN);
}

test "THE BLOW LANDS ON THE MAN WHERE HE STANDS — thrown for real, anywhere its own band picks it" {
    const dt: f32 = 1.0 / 120.0;
    var misses: usize = 0;
    var thrown: usize = 0;
    var widest: f32 = 0;
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, wf.FOE_SCALE_HI }) |scale| {
        const probe = Cinder.spawn(mathx.ground(0, 0), 0, scale, 0.31);
        const apart = foe.closestApproach(probe.bodyR());
        var lo: f32 = apart;
        var hi: f32 = AGGRO_R;
        for (0..48) |_| {
            const mid = (lo + hi) * 0.5;
            if (classify(mid, 0, scale, true, false) == Choice.rake) lo = mid else hi = mid;
        }
        const far = lo;
        widest = @max(widest, far - rakeBand(scale));
        for ([_]f32{ 0, 30, 55 }) |deg| {
            for ([_]f32{ 0.0, 0.34, 0.67, 0.92, 1.0 }) |u| {
                const stand = lerpF(apart + 0.05, far - 0.002, u);
                if (classify(stand, 0, scale, true, false) != Choice.rake) continue;
                thrown += 1;
                const a = mathx.radians(deg);
                var c = Cinder.spawn(mathx.ground(0, 0), 0, scale, 0.31);
                const hero = v3(@sin(a) * stand, 0, @cos(a) * stand);
                c.enter(.rake);
                var hit = false;
                var guard: usize = 0;
                while (guard < 2000) : (guard += 1) {
                    if (c.update(dt, hero, 400.0, .{}) != null) {
                        hit = true;
                        break;
                    }
                    if (c.state != .rake) break;
                }
                if (!hit) {
                    misses += 1;
                    std.debug.print("\n  x{d:.2} at {d:.2} m, {d:.0} deg off: MISSED — the band runs to {d:.2} m, the stroke bills to {d:.2}\n", .{ scale, stand, deg, far, foe.hurtReach(RAKE_R, scale) });
                }
            }
        }
    }
    std.debug.print("\n  cinderwake: {d} stands thrown across three scales, {d} billed nothing; band overruns its reach by at most {d:.2} m\n", .{ thrown, misses, widest });
    try std.testing.expectEqual(@as(usize, 0), misses);
    try std.testing.expect(widest <= 0.001);
}
