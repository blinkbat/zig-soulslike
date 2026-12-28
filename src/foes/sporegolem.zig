const anim = @import("../core/anim.zig");
const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");
const sfx = @import("../core/audio.zig");
const propart = @import("../props/propart.zig");

const v3 = mathx.v3;
const rgba = mathx.rgba;
const Builder = gfx.Builder;

const rx = mathx.rx;
const ry = mathx.ry;
const tr = mathx.tr;
const mul = mathx.mul;
const mul3 = mathx.mul3;
const lerpF = mathx.lerpF;


pub const H: f32 = 3.15;
pub const SCALE: f32 = 1.0;

/// The ring as authored — what the comptime pin below is asked of, since the ring itself is live now.
pub const AGGRO_R_BANK: f32 = 15.0;
pub var AGGRO_R: f32 = AGGRO_R_BANK;
const TURN_RATE: f32 = 1.5;
const WALK_SPEED: f32 = 1.05;

const BODY_R: f32 = 0.86;
const HURT_R: f32 = 1.30;
const CENTER_F: f32 = 0.52;
const TOP_F: f32 = 0.98;

/// `combat.armourTaken` turns aside `A/(A + 5*dmg)` — at 220 a 27-damage heavy lost 62% and a 13-damage light 77%. Armour is PHYSICAL ONLY.
const ARMOUR: f32 = 80.0;
const HP_MAX: f32 = 210.0;
const POISE_MAX: f32 = 46.0;
const STANCE_MAX: f32 = 70.0;
const RESISTS = combat.resists(.{ .fire = -85, .cold = 55, .lightning = -40, .chaos = 70 });
pub var SOULS: u32 = 900;

const DEATH_DUR: f32 = 1.7;
const DISS_DUR: f32 = 1.2;
const SHOVE_DECAY: f32 = 4.0;
pub const SHOVE = foe.Push{ .light = 0.55, .heavy = 1.35 };

const CAP_COL = rgba(58, 34, 42, 255);
const CAP_DK = rgba(34, 20, 26, 255);
const GILL = rgba(150, 132, 128, 255);
const FLESH = rgba(52, 42, 40, 255);
const FLESH_DK = rgba(31, 25, 25, 255);
// The warm half of the Mycelian light, the Bloom's own (`propart`): a retune there has to move the golem with it.
const MOTE = propart.BLOOM_GLOW;
const CORE = propart.BLOOM_CORE;
const DISSOLVE = foe.Dissolve{ .rate = 54.0, .spread = 1.25, .rise = 0.70, .flake = MOTE };


pub const SMASH_WIND: f32 = 0.92;
const SMASH_FALL: f32 = 0.16;
const SMASH_IMPACT = SMASH_FALL * 0.5;
const SMASH_RECOVER: f32 = 0.86;
const SMASH_CD: f32 = 2.6;
pub const SMASH_R: f32 = 2.35;
const SMASH_HIT_BANK = combat.Hit{ .dmg = 58, .poise = 40, .stance = 22 };
pub var SMASH_HIT = SMASH_HIT_BANK;

pub const SLAM_WIND: f32 = 0.44;
const SLAM_AIR: f32 = 0.46;
const SLAM_RECOVER: f32 = 1.05;
const SLAM_CD: f32 = 4.4;
pub const SLAM_REACH: f32 = 5.6;
const SLAM_UP: f32 = 1.30;
pub const SLAM_R: f32 = 2.05;
const SLAM_HIT_BANK = combat.Hit{ .dmg = 48, .poise = 44, .stance = 26, .launch = combat.SLAM_LAUNCH };
pub var SLAM_HIT = SLAM_HIT_BANK;

pub const SAC_WIND: f32 = 1.55;
const SAC_THROW: f32 = 0.24;
const SAC_RECOVER: f32 = 1.30;
const SAC_CD: f32 = 8.0;
const SAC_MIN: f32 = 7.60;
const SAC_MAX: f32 = 13.0;
pub const SAC_SPEED: f32 = 12.0;
const SAC_HIT_BANK = combat.Hit{ .dmg = 15, .poise = 14 };
pub var SAC_HIT = SAC_HIT_BANK;
const SAC_FROM_Y: f32 = 0.86;

const SMASH_AT: f32 = 3.10;
const SLAM_MIN: f32 = 3.40;
const SLAM_MAX: f32 = 7.20;

comptime {
    std.debug.assert(SMASH_WIND >= foe.TELL_MIN);
    std.debug.assert(SLAM_WIND >= foe.TELL_MIN);
    std.debug.assert(SLAM_WIND < SMASH_WIND * 0.6);
    std.debug.assert(SMASH_AT < SLAM_MIN);
    std.debug.assert(SLAM_MIN < SLAM_MAX);
    std.debug.assert(SLAM_REACH + SLAM_R > SLAM_MIN);
    std.debug.assert(SLAM_REACH < SLAM_MAX);
    std.debug.assert(SMASH_HIT_BANK.dmg > SLAM_HIT_BANK.dmg);
    std.debug.assert(SLAM_HIT_BANK.poise > SMASH_HIT_BANK.poise);
    std.debug.assert(SLAM_MAX < SAC_MIN);
    std.debug.assert(SAC_MIN < SAC_MAX and SAC_MAX <= AGGRO_R_BANK);
    std.debug.assert(SAC_WIND > SMASH_WIND);
    std.debug.assert(SAC_HIT_BANK.dmg < SLAM_HIT_BANK.dmg and SAC_HIT_BANK.stance == 0);
}


const PARTS = 60;
const RING_RATE: f32 = 30.0;
comptime {
    std.debug.assert(@as(f32, PARTS) >= RING_RATE * 0.55 + DISSOLVE.rate * 0.7 + @as(f32, foe.WOUND_PARTS));
}

const N = 7;
const BODY = 0;
const CAP = 1;
const ARML = 2;
const ARMR = 3;
const LEGL = 4;
const LEGR = 5;
const VENT = 6;

const CAP_Y: f32 = 0.70 * H;
/// WIDER THAN THE BODY, NOT WIDER THAN THE CREATURE IS TALL — 0.62 of H on a 3.15 m creature is a 3.9 m brim (`shroommage.RIM`'s ceiling).
const CAP_R: f32 = 0.33 * H;
const ARM_Y: f32 = 0.52 * H;
const ARM_X: f32 = 0.205 * H;
const LEG_X: f32 = 0.13 * H;
const STRIDE = 0.42 * H;
const FIST_Y = -0.37 * H;
const FIST_Z = 0.02 * H;

fn restPose() [N]rl.Vector3 {
    var r: [N]rl.Vector3 = undefined;
    r[BODY] = v3(0, 0.30 * H, 0);
    r[CAP] = v3(0, CAP_Y, 0);
    r[ARML] = v3(ARM_X, ARM_Y, 0.02 * H);
    r[ARMR] = v3(-ARM_X, ARM_Y, 0.02 * H);
    r[LEGL] = v3(LEG_X, 0.20 * H, 0);
    r[LEGR] = v3(-LEG_X, 0.20 * H, 0);
    r[VENT] = mathx.addV(r[CAP], v3(0, -0.058 * H, 0.264 * H));
    return r;
}

const State = enum { idle, walk, smash_wind, smash_fall, smash_rec, slam_wind, slam_air, slam_rec, sac_wind, sac_throw, sac_rec, stunlight, stunheavy, dead };

pub const Golem = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    facing: f32 = 0,
    seed: f32 = 0,
    scale: f32 = SCALE,
    gone: bool = false,
    state: State = .idle,
    t: f32 = 0,
    elapsed: f32 = 0,
    phase: f32 = 0,
    moving: f32 = 0,
    speed: f32 = 0,
    fade: f32 = 0,
    flash: f32 = 0,
    hits: u32 = 0,
    hitLatch: bool = false,
    justDied: bool = false,
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    shove: rl.Vector3 = mathx.zero3,
    smashCd: f32 = 0,
    slamCd: f32 = 0,
    sacCd: f32 = 0,
    lobFrom: ?rl.Vector3 = null,
    lift: f32 = 0,
    launch: rl.Vector3 = mathx.zero3,
    landAt: rl.Vector3 = mathx.zero3,
    struck: bool = false,
    burst: ?rl.Vector3 = null,
    fxAccum: f32 = 0,
    fxHead: usize = 0,
    parts: [PARTS]foe.Particle = [_]foe.Particle{.{}} ** PARTS,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    xf: [N]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = restPose(),
    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS).withArmour(ARMOUR),

    pub fn spawn(at: rl.Vector3, yaw: f32, scale: f32, seed: f32) Golem {
        var g = Golem{
            .pos = at,
            .home = at,
            .facing = yaw,
            .seed = seed,
            .scale = scale * SCALE,
            .fxRng = foe.fxStream(seed, 51413.0, 0x60_1E),
            .vit = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS).withArmour(ARMOUR),
        };
        g.pose();
        return g;
    }

    pub fn kind(self: *const Golem) wf.FoeKind {
        _ = self;
        return .spore_golem;
    }
    pub fn hurtRadius(self: *const Golem) f32 {
        return HURT_R * self.scale;
    }
    pub fn alive(self: *const Golem) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Golem) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Golem) bool {
        return foe.inStun(self);
    }
    pub fn draw(self: *const Golem, model: *const Model) void {
        model.draw(self);
    }
    pub fn drawFx(self: *const Golem) void {
        foe.drawParticles(&self.parts);
    }

    fn discTell(self: *Golem, dt: f32, at: rl.Vector3, r: f32) void {
        var owed = foe.emitDue(&self.fxAccum, dt, RING_RATE);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x + mathx.cosf(a) * r, self.pos.y + 0.04, at.z + mathx.sinf(a) * r),
                .v = v3(self.fxRng.signed() * 0.2, self.fxRng.range(0.3, 0.8), self.fxRng.signed() * 0.2),
                .life = self.fxRng.range(0.38, 0.55),
                .r0 = 0.055 * self.scale,
                .r1 = 0.13 * self.scale,
                .col = MOTE,
                .add = true,
            });
        }
    }
    pub fn flashFrac(self: *const Golem) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn navWant(self: *const Golem, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .walk) return null;
        return if (self.leash.goingHome()) foe.tetherFor(self) else hero;
    }
    pub fn bodyR(self: *const Golem) f32 {
        return BODY_R * self.scale;
    }
    pub fn centerWorld(self: *const Golem) rl.Vector3 {
        return foe.bodyPoint(self.pos, CENTER_F * H, self.scale, self.lift);
    }
    pub fn topWorld(self: *const Golem) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * H, self.scale, self.lift);
    }
    pub fn lockPoint(self: *const Golem) rl.Vector3 {
        return foe.markOn(self.xf[CAP], v3(0, 0.04 * H, 0));
    }
    pub fn souls(self: *const Golem) u32 {
        _ = self;
        return SOULS;
    }
    pub fn airborne(self: *const Golem) bool {
        return self.state == .slam_air and self.lift > foe.AIRBORNE_LIFT;
    }

    /// **AND IT PUTS THE BODY BACK ON THE GROUND** (`frog.base`, `shroom.enterStun`): `.slam_air` is the only thing that writes `lift`, so a stagger or a death in mid-flight left the whole creature 1.3 m up for good.
    fn enter(self: *Golem, s: State) void {
        self.state = s;
        self.t = 0;
        self.struck = false;
        self.lift = 0;
        if (s == .stunlight or s == .stunheavy or s == .dead) self.lobFrom = null;
    }

    fn enterDeath(self: *Golem) void {
        if (self.state == .dead) return;
        sfx.world(.shroom_die, self.pos);
        self.enter(.dead);
        self.justDied = true;
    }

    fn decide(self: *Golem, dist: f32) void {
        if (self.leash.goingHome()) return self.enter(.walk);
        // The smash disc is laid `SMASH_R * 0.62` ahead and billed at `SMASH_R`, both in the body's own metres, so the band that commits to it takes the same scale back off.
        if (dist <= foe.triggerBand(SMASH_AT, 1.0, self.scale) and self.smashCd <= 0) {
            self.smashCd = SMASH_CD;
            return self.enter(.smash_wind);
        }
        // The landing is `SLAM_REACH` out and bills its disc at the body's scale: past that the band chose a slam that falls short (x0.5: 6.99 m against 7.20).
        const slamFar = @min(SLAM_MAX, SLAM_REACH + SLAM_R * self.scale + foe.HERO_R);
        if (dist >= SLAM_MIN and dist <= slamFar and self.slamCd <= 0 and foe.canLeap(&self.root)) {
            self.slamCd = SLAM_CD;
            return self.enter(.slam_wind);
        }
        if (dist >= SAC_MIN and dist <= SAC_MAX and self.sacCd <= 0) {
            self.sacCd = SAC_CD;
            return self.enter(.sac_wind);
        }
        if (dist <= AGGRO_R) return self.enter(.walk);
        self.enter(.idle);
    }

    pub fn sacPoint(self: *const Golem) rl.Vector3 {
        return foe.bodyPoint(self.pos, SAC_FROM_Y * H, self.scale, self.lift);
    }

    pub fn update(self: *Golem, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        const held = foe.grip(&self.root, &self.chill, &self.vit, dt, self.pos);
        defer if (!self.airborne()) held.hold(&self.pos);
        self.vit.tick(dt);
        if (held.downed) self.vit.beginStun(.heavy);
        foe.tickBody(self, dt, hero, bounds, AGGRO_R, SHOVE_DECAY);
        self.smashCd = mathx.maxF(0, self.smashCd - dt);
        self.slamCd = mathx.maxF(0, self.slamCd - dt);
        self.sacCd = mathx.maxF(0, self.sacCd - dt);
        self.t += dt;
        self.elapsed += dt;
        self.burst = null;
        self.lobFrom = null;
        self.justDied = false;

        if (self.state == .dead) {
            foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            self.speed = 0;
            self.pose();
            return null;
        }
        if (self.vit.dead) {
            self.enterDeath();
            self.pose();
            return null;
        }
        if (self.vit.stunned() and !self.staggered()) {
            self.enter(if (self.vit.stunHeavy()) .stunheavy else .stunlight);
        }

        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        var blow: ?combat.Hit = null;
        var moved: f32 = 0;

        switch (self.state) {
            .idle => {
                if (d <= AGGRO_R) self.face(hero, dt);
                const ps = foe.postStep(self, dt, bounds, WALK_SPEED, d, AGGRO_R);
                if (ps.yaw) |w| {
                    moved = ps.moved;
                    self.facing = mathx.approachAngle(self.facing, w, TURN_RATE * dt);
                }
                if (self.t >= 0.35) self.decide(d);
            },
            .walk => {
                const tgt = if (self.leash.goingHome()) foe.tetherFor(self) else hero;
                self.face(self.nav.aim(self.pos, tgt), dt);
                const step = WALK_SPEED * dt;
                mathx.stepXZ(&self.pos, mathx.headingDir(self.facing), step, bounds);
                moved = step;
                if (self.t >= 0.40) self.decide(d);
            },
            .smash_wind => {
                self.face(hero, dt);
                self.discTell(dt, self.reachPoint(SMASH_R * 0.62), SMASH_R * self.scale);
                if (self.t >= SMASH_WIND) self.enter(.smash_fall);
            },
            .smash_fall => {
                if (!self.struck and self.t >= SMASH_IMPACT) {
                    self.struck = true;
                    const at = self.reachPoint(SMASH_R * 0.62);
                    self.burst = at;
                    if (mathx.distXZ(at, hero) <= SMASH_R * self.scale + foe.HERO_R) {
                        blow = SMASH_HIT;
                    }
                }
                if (self.t >= SMASH_FALL) self.enter(.smash_rec);
            },
            .smash_rec => if (self.t >= SMASH_RECOVER) self.decide(d),
            .slam_wind => {
                self.face(hero, dt);
                if (foe.launchRefused(self, SLAM_WIND, dt)) {
                    self.decide(d);
                } else if (self.t >= SLAM_WIND) {
                    const way = mathx.dirXZ(self.pos, hero);
                    const gap = mathx.minF(mathx.distXZ(self.pos, hero), SLAM_REACH);
                    self.launch = mathx.scaleV(way, gap);
                    self.landAt = mathx.addV(self.pos, self.launch);
                    self.enter(.slam_air);
                }
            },
            .slam_air => {
                const u = mathx.clampF(self.t / SLAM_AIR, 0, 1);
                const step = mathx.lenV(self.launch) * (u - mathx.clampF((self.t - dt) / SLAM_AIR, 0, 1));
                mathx.stepXZ(&self.pos, mathx.normV(self.launch), step, bounds);
                moved = step;
                self.discTell(dt, self.landAt, SLAM_R * self.scale);
                self.lift = SLAM_UP * mathx.sinf(std.math.pi * u) * self.scale;
                if (u >= 1.0) {
                    self.lift = 0;
                    self.burst = self.pos;
                    if (mathx.distXZ(self.pos, hero) <= SLAM_R * self.scale + foe.HERO_R) {
                        blow = SLAM_HIT;
                    }
                    self.enter(.slam_rec);
                }
            },
            .slam_rec => if (self.t >= SLAM_RECOVER) self.decide(d),
            .sac_wind => {
                self.face(hero, dt);
                if (self.t >= SAC_WIND) self.enter(.sac_throw);
            },
            .sac_throw => {
                if (!self.struck) {
                    self.struck = true;
                    self.lobFrom = self.sacPoint();
                }
                if (self.t >= SAC_THROW) self.enter(.sac_rec);
            },
            .sac_rec => if (self.t >= SAC_RECOVER) self.decide(d),
            .stunlight, .stunheavy => if (!self.vit.stunned()) self.decide(d),
            .dead => {},
        }

        self.speed = if (dt > 0) moved / dt else 0;
        self.moving = mathx.approach(self.moving, if (moved > 0) 1 else 0, 4.0 * dt);
        if (self.lift <= 0) self.phase = @mod(self.phase + moved / (STRIDE * self.scale), 1);
        self.pose();
        self.tryHit(blade);
        return blow;
    }

    fn face(self: *Golem, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    fn reachPoint(self: *const Golem, out: f32) rl.Vector3 {
        const d = mathx.headingDir(self.facing);
        return v3(self.pos.x + d.x * out * self.scale, self.pos.y, self.pos.z + d.z * out * self.scale);
    }


    pub fn tryHit(self: *Golem, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, SHOVE);
        sfx.world(.shroom_hurt, self.pos);
        switch (s.reaction) {
            .death => self.enterDeath(),
            .heavy => self.enter(.stunheavy),
            .light => self.enter(.stunlight),
            .none => {},
        }
        _ = heavy;
    }

    pub fn pose(self: *Golem) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const dk = if (self.state == .dead) mathx.smoothstep(0, 0.5, mathx.clampF(self.t / DEATH_DUR, 0, 1)) else 0;

        const fold = self.foldAmt();
        const rear = self.rearAmt(fold);
        const recoil = foe.stunShape(self, foe.recoilPose);
        const lob = self.lobAmt();
        const bob = mathx.sinf(self.phase * std.math.tau * 2) * 0.014 * H * self.moving;
        const still = (1.0 - self.moving) * (1.0 - dk);
        const breathe = (mathx.sinf(self.elapsed * 0.9 + self.seed * 5.0) * 0.9 + mathx.sinf(self.elapsed * 0.43 + self.seed * 8.3) * 0.7) * still;
        const trunk = -34.0 * rear + 66.0 * fold - 74.0 * dk + 30.0 * lob + 1.4 * breathe - 31 * recoil;

        var wx: [N]rl.Matrix = undefined;
        const rootY = self.rest[BODY].y + bob - 0.30 * H * dk;
        const base = mul3(mathx.scaleM(fs, fs, fs), ry(facingDeg), tr(self.pos.x, self.pos.y + self.lift, self.pos.z));
        wx[BODY] = mul3(rx(trunk), tr(0, rootY, 0), base);
        const swing = mathx.cosf(self.phase * std.math.tau - 0.31) * 16.0 * self.moving * (1 - dk);
        const breatheLate = (mathx.sinf(self.elapsed * 0.9 - 0.8 + self.seed * 5.0) * 0.9 + mathx.sinf(self.elapsed * 0.43 - 0.5 + self.seed * 8.3) * 0.7) * still;
        self.limb(&wx, CAP, mul(rx(-12.0 * rear + 24.0 * fold + 16.0 * lob + 2.1 * breatheLate - 17 * recoil), mathx.rz(4.5 * breatheLate - 3.0 * breathe)));
        const swell = 1 + 0.085 * breatheLate + 0.50 * @max(0, -lob) - 0.36 * fold;
        const vent = mathx.scaleM(1 + (swell - 1) * 0.35, swell, swell);
        wx[VENT] = mathx.placeAt(mathx.subV(self.rest[VENT], self.rest[CAP]), vent, wx[CAP]);
        const raise = if (self.state == .slam_air) 1 - fold else rear;
        const arm = -111 * raise - 108 * fold + 74 * lob;
        const spread = 13 * raise + 6 * fold + 49 * recoil;
        self.limb(&wx, ARML, mul(rx(arm + swing), mathx.rz(spread)));
        self.limb(&wx, ARMR, mul(rx(arm - swing), mathx.rz(-spread)));
        for ([_]usize{ LEGL, LEGR }, 0..) |leg, i| {
            const phase = self.phase + 0.5 * @as(f32, @floatFromInt(i));
            const step = mathx.scaleV(foe.strideOffset(phase, STRIDE, 0.048 * H), self.moving * (1 - dk));
            const foot = tr(self.rest[leg].x, 0.25 * H + step.y - 0.14 * H * dk, step.z);
            wx[leg] = mul3(rx(57 * dk), foot, base);
        }
        self.xf = wx;
    }

    fn limb(self: *const Golem, wx: *[N]rl.Matrix, i: usize, local: rl.Matrix) void {
        const off = mathx.subV(self.rest[i], self.rest[BODY]);
        wx[i] = mul(mul(local, tr(off.x, off.y, off.z)), wx[BODY]);
    }

    fn rearAmt(self: *const Golem, fold: f32) f32 {
        return switch (self.state) {
            .smash_wind => mathx.smoothstep(0, SMASH_WIND * 0.66, self.t),
            .slam_wind => mathx.smoothstep(0, SLAM_WIND * 0.80, self.t),
            .smash_fall => @max(0, 1 - fold),
            .slam_air => 1.0 - mathx.smoothstep(0, SLAM_AIR * 0.48, self.t),
            else => 0,
        };
    }
    /// -1 wound right back over itself, +1 thrown through — the LOB's one signed channel, on its own clock. Outside `rearAmt`/`foldAmt` on purpose: those are the vertical blows, and borrowing their curves would tell the player a smash was coming.
    fn lobAmt(self: *const Golem) f32 {
        return switch (self.state) {
            .sac_wind => anim.keyAt(&.{
                .{ .t = 0, .v = 0 },
                .{ .t = 0.59, .v = -1, .ease = .decel },
                .{ .t = 0.84, .v = -1, .ease = .hold },
                .{ .t = 1, .v = 0, .ease = .accel },
            }, self.t / SAC_WIND),
            .sac_throw => anim.keyAt(&.{
                .{ .t = 0, .v = 0 },
                .{ .t = 0.78, .v = 1.09, .ease = .decel },
                .{ .t = 1, .v = 1 },
            }, self.t / SAC_THROW),
            .sac_rec => anim.keyAt(&.{
                .{ .t = 0, .v = 1 },
                .{ .t = 0.53, .v = -0.11 },
                .{ .t = 0.82, .v = 0 },
            }, self.t / SAC_RECOVER),
            else => 0,
        };
    }
    fn foldAmt(self: *const Golem) f32 {
        return switch (self.state) {
            .smash_fall => anim.keyAt(&.{
                .{ .t = 0, .v = 0 },
                .{ .t = SMASH_IMPACT, .v = 1, .ease = .accel },
                .{ .t = SMASH_IMPACT + 0.025, .v = 1.035, .ease = .decel },
                .{ .t = SMASH_FALL, .v = 0.97 },
            }, self.t),
            .smash_rec => anim.keyAt(&.{
                .{ .t = 0, .v = 0.97 },
                .{ .t = 0.17, .v = 1 },
                .{ .t = 0.68, .v = -0.07 },
                .{ .t = 1, .v = 0 },
            }, self.t / SMASH_RECOVER),
            .slam_air => mathx.smoothstep(SLAM_AIR * 0.45, SLAM_AIR, self.t),
            .slam_rec => 1.0 - mathx.smoothstep(0, SLAM_RECOVER * 0.5, self.t),
            else => 0,
        };
    }
};


fn buildBone(b: *Builder, i: usize) void {
    var rng = mathx.Rng.init(0x60_1E33 + @as(u64, @intCast(i)));
    switch (i) {
        BODY => {
            b.setMat(.skin);
            b.addBlob(v3(0, 0.12 * H, 0), v3(0.24 * H, 0.26 * H, 0.22 * H), 11, 9, FLESH);
            b.addBlob(v3(0, -0.08 * H, 0), v3(0.20 * H, 0.14 * H, 0.19 * H), 9, 8, FLESH_DK);
            var k: u32 = 0;
            while (k < 9) : (k += 1) {
                const a = rng.angle();
                const y = rng.range(-0.035, 0.27);
                const u = (y - 0.12) / 0.26;
                const rr = 0.219 * H * @sqrt(1 - u * u);
                const s = rng.range(0.030, 0.062) * H;
                b.addBlob(
                    v3(mathx.cosf(a) * rr * 1.08, y * H, mathx.sinf(a) * rr),
                    v3(s, s * rng.range(0.7, 1.2), s),
                    5,
                    5,
                    if (rng.float() < 0.35) FLESH else FLESH_DK,
                );
            }
        },
        CAP => {
            b.setMat(.skin);
            art.mottled(b, v3(0, 0.04 * H, 0), v3(CAP_R, 0.20 * H, CAP_R * 0.95), 17, 30, CAP_DK, CAP_COL, 9);
            art.ruff(b, v3(0, 0.025 * H, 0), CAP_R * 0.81, CAP_R * 0.76, CAP_DK, GILL, .{ .count = 33, .seed = 19, .reach = CAP_R * 0.16, .fall = 0.158 * H, .width = 0.029 * H });
            b.addBlob(v3(0, 0.15 * H, 0), v3(CAP_R * 0.66, 0.12 * H, CAP_R * 0.64), 10, 8, CAP_DK);
            b.addBlob(v3(0, -0.04 * H, 0), v3(CAP_R * 0.88, 0.030 * H, CAP_R * 0.84), 10, 9, GILL);
            var k: u32 = 0;
            while (k < 14) : (k += 1) {
                const a = @as(f32, @floatFromInt(k)) / 14.0 * std.math.tau + rng.range(-0.12, 0.12);
                const rr = CAP_R * rng.range(0.55, 0.92);
                const s = rng.range(0.020, 0.048) * H;
                b.addBlob(v3(mathx.cosf(a) * rr, (0.037 + 0.195 * @sqrt(1 - (rr / CAP_R) * (rr / CAP_R))) * H, mathx.sinf(a) * rr * 0.95), v3(s, s * 0.49, s), 6, 9, GILL);
            }
        },
        VENT => {
            b.setMat(.skin);
            b.addBlob(mathx.zero3, v3(0.094 * H, 0.065 * H, 0.046 * H), 10, 17, CAP_DK);
            b.setMat(.plain);
            for ([_]f32{ -1, 0, 1 }) |i_pore| {
                const p = v3(i_pore * 0.048 * H, -0.012 * H, (0.042 - 0.008 * @abs(i_pore)) * H);
                const h = (0.035 - 0.013 * @abs(i_pore)) * H;
                b.addBlob(p, v3(0.015 * H, h, 0.009 * H), 7, 12, MOTE);
                b.addBlob(mathx.addV(p, v3(0, 0, 0.007 * H)), v3(0.007 * H, h * 0.74, 0.005 * H), 6, 10, CORE);
            }
        },
        ARML, ARMR => {
            b.setMat(.skin);
            const side: f32 = if (i == ARML) 1.0 else -1.0;
            b.addCapsule(
                v3(0, 0, 0),
                v3(side * 0.075 * H, -0.34 * H, 0.02 * H),
                0.105 * H,
                0.125 * H,
                9,
                FLESH,
            );
            art.mottled(b, v3(side * 0.075 * H, FIST_Y, FIST_Z), v3(0.13 * H, 0.10 * H, 0.126 * H), 12, 17, FLESH_DK, FLESH, 7);
            const thumb = v3(-side * 0.031 * H, FIST_Y + 0.016 * H, 0.072 * H);
            b.addCapsule(thumb, mathx.addV(thumb, v3(side * 0.050 * H, -0.028 * H, 0.066 * H)), 0.048 * H, 0.036 * H, 10, FLESH);
            for ([_]f32{ -1, 0, 1 }) |knuckle| {
                const at = v3((side * 0.075 + knuckle * 0.069) * H, FIST_Y - 0.031 * H, (0.116 - 0.021 * @abs(knuckle)) * H);
                b.addBlob(at, v3(0.044 * H, 0.062 * H, 0.054 * H), 7, 10, FLESH_DK);
            }
        },
        LEGL, LEGR => {
            b.setMat(.skin);
            b.addCapsule(v3(0, 0, 0), v3(0, -0.15 * H, 0), 0.085 * H, 0.094 * H, 11, FLESH_DK);
            b.addBlob(v3(0, -0.20 * H, 0.02 * H), v3(0.11 * H, 0.05 * H, 0.14 * H), 9, 15, FLESH_DK);
            for ([_]f32{ -1, 0, 1 }) |toe| {
                b.addBlob(v3(toe * 0.054 * H, -0.219 * H, (0.139 - 0.019 * @abs(toe)) * H), v3(0.037 * H, 0.031 * H, 0.049 * H), 7, 10, FLESH);
            }
        },
        else => {},
    }
}

pub const Model = struct {
    mesh: [N]rl.Mesh,
    mat: rl.Material,

    pub fn draw(self: *const Model, t: *const Golem) void {
        for (0..N) |i| rl.drawMesh(self.mesh[i], self.mat, t.xf[i]);
    }

    pub fn build(shader: rl.Shader) Model {
        var mesh: [N]rl.Mesh = undefined;
        for (0..N) |i| {
            var b = Builder.figure();
            buildBone(&b, i);
            mesh[i] = b.toMesh();
        }
        return .{ .mesh = mesh, .mat = gfx.material(shader, "spore golem") };
    }
};

/// **THE MAP'S OWN PER-KIND CAP** — it was a bare 8, so a map placing a ninth golem got eight and `foe.resetGroup` dropped the rest in silence.
pub const CAP_N: usize = wf.MAX_PER_KIND;

pub fn sacMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(mathx.zero3, v3(0.20, 0.17, 0.22), 8, 10, CAP_COL);
    b.addBlob(v3(0, -0.05, -0.03), v3(0.13, 0.10, 0.14), 7, 8, CAP_DK);
    b.setMat(.plain);
    b.addBlob(v3(0, 0.06, 0.02), v3(0.11, 0.07, 0.11), 7, 8, MOTE);
    return b.toModel(shader);
}

pub const Host = struct {
    model: Model,
    ones: [CAP_N]Golem = undefined,
    n: usize = 0,

    pub fn init(shader: rl.Shader) Host {
        return .{ .model = Model.build(shader) };
    }
    pub fn live(self: *Host) []Golem {
        return self.ones[0..self.n];
    }
    pub fn liveConst(self: *const Host) []const Golem {
        return self.ones[0..self.n];
    }
    pub fn reset(self: *Host, m: *const wf.Map) void {
        foe.resetGroup(Golem, &self.ones, &self.n, m, .spore_golem);
    }
    pub fn update(self: *Host, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        return foe.groupBlow(self.live(), dt, hero, bounds, blade);
    }
    pub fn setShader(self: *Host, sh: rl.Shader) void {
        self.model.mat.shader = sh;
    }
    pub fn draw(self: *const Host, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn pierce(self: *Host, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Host) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Host) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Host) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn drawFx(self: *const Host) void {
        for (self.liveConst()) |*h| h.drawFx();
    }
    pub fn aliveCount(self: *const Host) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

test "THE HOMUNCULUS IS ANSWERED WITH FIRE, NOT WITH A SWORD" {
    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    const light = combat.Hit{ .dmg = 13 };
    const heavy = combat.Hit{ .dmg = 27 };
    const fire = combat.Hit{ .elem = combat.elems(.{ .fire = 27 }) };
    const took_l = g.vit.damageFrom(light);
    const took_h = g.vit.damageFrom(heavy);
    const took_f = g.vit.damageFrom(fire);
    std.debug.print("\n  spore golem: armour {d:.0} — a 13 light lands {d:.1} ({d:.0} swings), a 27 heavy lands {d:.1} ({d:.0}), 27 fire lands {d:.1} ({d:.0})\n", .{ ARMOUR, took_l, HP_MAX / took_l, took_h, HP_MAX / took_h, took_f, HP_MAX / took_f });
    try std.testing.expect(took_l < 13.0 * 0.55);
    try std.testing.expect(took_h < 27.0 * 0.70);
    try std.testing.expect(took_f > 27.0 * 1.5);
    const margin = took_f / took_h;
    try std.testing.expect(margin > 2.0 and margin < 3.5);
    try std.testing.expect(HP_MAX / took_h < 300.0 / 27.0 * 1.25);
    try std.testing.expect(took_l > 0 and took_h > 0);
}

test "HIS SWORD CAN ACTUALLY REACH IT — the blade is taken on every live state, not discarded" {
    const swing = foe.Blade{
        .active = true,
        .r = 0.35,
        .a = v3(0, 0.8, -1.2),
        .b = v3(0, 0.8, 1.2),
        .a0 = v3(0, 0.8, -1.2),
        .b0 = v3(0, 0.8, 1.2),
        .hit = .{ .dmg = 13, .poise = 6 },
    };
    for ([_]State{ .idle, .walk, .smash_wind, .smash_fall, .smash_rec, .slam_wind, .slam_air, .slam_rec, .stunlight, .stunheavy }) |st| {
        var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
        g.state = st;
        _ = g.update(1.0 / 60.0, v3(0, 0, 30), 200, swing);
        try std.testing.expectEqual(@as(u32, 1), g.hits);
        try std.testing.expect(g.vit.hp < HP_MAX);
    }
}

test "A DEATH IS ONE FRAME LONG, and the flakes outlive the body that threw them" {
    const dt: f32 = 1.0 / 60.0;
    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    const hero = v3(0, 0, 4.0);
    _ = g.update(dt, hero, 200, .{});
    try std.testing.expect(!g.justDied);

    g.vit.hp = 0;
    g.vit.dead = true;
    const Live = struct {
        fn count(ps: []const foe.Particle) usize {
            var n: usize = 0;
            for (ps) |q| {
                if (q.life > 0) n += 1;
            }
            return n;
        }
    };

    var claims: u32 = 0;
    var frames: u32 = 0;
    var atGone: usize = 0;
    var goneAt: ?u32 = null;
    while (frames < 900) : (frames += 1) {
        _ = g.update(dt, hero, 200, .{});
        if (g.justDied) claims += 1;
        if (g.gone and goneAt == null) {
            goneAt = frames;
            atGone = Live.count(&g.parts);
        }
    }
    std.debug.print("\n  spore golem: {d} frame(s) claimed a death over {d}; gone at frame {d} with {d} flakes still up, {d} left now\n", .{ claims, frames, goneAt orelse 0, atGone, Live.count(&g.parts) });
    try std.testing.expectEqual(@as(u32, 1), claims);
    try std.testing.expect(goneAt != null);
    try std.testing.expect(atGone > 0);
    try std.testing.expectEqual(@as(usize, 0), Live.count(&g.parts));
}

test "the homunculus vents swell on the hang and the cap meets the sac at release" {
    var g = Golem.spawn(mathx.zero3, 0, 1, 0);
    g.state = .sac_wind;
    g.t = 0.73 * SAC_WIND;
    g.pose();
    const pore = v3(0, 0.035 * H, 0);
    const full = mathx.lenV(mathx.subV(foe.markOn(g.xf[VENT], pore), foe.markOn(g.xf[VENT], mathx.zero3)));
    g.t = SAC_WIND;
    g.pose();
    const empty = mathx.lenV(mathx.subV(foe.markOn(g.xf[VENT], pore), foe.markOn(g.xf[VENT], mathx.zero3)));
    try std.testing.expect(full > empty * 1.37);
    try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(g.xf[CAP], v3(0, 0.16 * H, 0)), g.sacPoint())) < 0.04 * H);
    const release = g.lobAmt();
    g.state = .sac_throw;
    g.t = 0;
    try std.testing.expectApproxEqAbs(release, g.lobAmt(), 0.0001);
}

test "homunculus roots both feet and drives its fists down over the smash disc at every scale" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1, wf.FOE_SCALE_HI }) |size| {
        var g = Golem.spawn(v3(3, 2, 1), 0.7, size, 0);
        g.state = .smash_wind;
        g.t = SMASH_WIND;
        g.pose();
        const foot = foe.markOn(g.xf[LEGL], v3(0, -0.25 * H, 0.02 * H));
        try std.testing.expectApproxEqAbs(g.pos.y, foot.y, 0.0001);
        const cap = foe.markOn(g.xf[CAP], mathx.zero3);
        try std.testing.expectApproxEqAbs((CAP_Y - g.rest[BODY].y) * size, mathx.lenV(mathx.subV(cap, foe.markOn(g.xf[BODY], mathx.zero3))), 0.0001);
        g.state = .smash_fall;
        g.t = SMASH_IMPACT;
        g.pose();
        try std.testing.expect(mathx.lenV(mathx.subV(foot, foe.markOn(g.xf[LEGL], v3(0, -0.25 * H, 0.02 * H)))) < 0.0001);
        for ([_]usize{ ARML, ARMR }, [_]f32{ 1, -1 }) |arm, side| {
            const fist = foe.markOn(g.xf[arm], v3(side * 0.075 * H, FIST_Y, FIST_Z));
            try std.testing.expectApproxEqAbs(g.pos.y + 0.12 * H * size, fist.y, 0.02 * H * size);
            try std.testing.expect(mathx.distXZ(g.reachPoint(SMASH_R * 0.62), fist) < SMASH_R * size);
        }
    }
}

test "THE FIRST TWO BANDS COVER EACH OTHER: the smash owns its feet, the slam owns where you back off to" {
    std.debug.print("  spore golem: smash {d:.2} m at a {d:.2} s tell | slam {d:.1} m from {d:.1}..{d:.1} at a {d:.2} s tell\n", .{ SMASH_R, SMASH_WIND, SLAM_REACH, SLAM_MIN, SLAM_MAX, SLAM_WIND });
    try std.testing.expect(SLAM_WIND * 2.0 < SMASH_WIND);
    try std.testing.expect(SMASH_R < SLAM_MIN);
    try std.testing.expect(SLAM_MIN < SMASH_R + 2.0);
    try std.testing.expect(WALK_SPEED < 1.2);
}

test "AND A THIRD BAND PAST BOTH: WALKING AWAY IS NOT AN ANSWER ANY MORE" {
    std.debug.print("  spore golem: sac {d:.1}..{d:.1} m at a {d:.2} s tell, {d:.0} s apart | walks {d:.2} m/s against a hero's 3.40 run\n", .{ SAC_MIN, SAC_MAX, SAC_WIND, SAC_CD, WALK_SPEED });
    try std.testing.expect(SLAM_MAX < SAC_MIN);
    try std.testing.expect(SAC_MAX > SLAM_MAX + 4.0);
    try std.testing.expect(SAC_WIND > SMASH_WIND and SAC_WIND > SLAM_WIND * 3.0);
    try std.testing.expect(SAC_HIT.dmg * 3.0 < SMASH_HIT.dmg);

    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.5);
    const hero = v3(0, 0, (SAC_MIN + SAC_MAX) * 0.5);
    var t: f32 = 0;
    var from: ?rl.Vector3 = null;
    while (t < 8.0 and from == null) : (t += 1.0 / 60.0) {
        _ = g.update(1.0 / 60.0, hero, 400, .{});
        from = g.lobFrom;
    }
    const at = from orelse return error.TestUnexpectedResult;
    try std.testing.expect(at.y > g.pos.y + CAP_Y * 0.9);
    var more: u32 = 0;
    var k: u32 = 0;
    while (k < 30) : (k += 1) {
        _ = g.update(1.0 / 60.0, hero, 400, .{});
        if (g.lobFrom != null) more += 1;
    }
    try std.testing.expectEqual(@as(u32, 0), more);
    try std.testing.expect(!g.airborne());
}

test "A ROOTED GOLEM CAN STILL THROW — the roots take the leap, not the arm" {
    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.5);
    g.root.grab();
    const hero = v3(0, 0, (SAC_MIN + SAC_MAX) * 0.5);
    var lobbed = false;
    var t: f32 = 0;
    while (t < combat.ROOT_HOLD * 0.9) : (t += 1.0 / 60.0) {
        _ = g.update(1.0 / 60.0, hero, 400, .{});
        if (g.lobFrom != null) lobbed = true;
        try std.testing.expect(g.state != .slam_air);
    }
    try std.testing.expect(lobbed);
}

test "IT COMMITS TO A SPOT AND CANNOT STEER ONTO HIM IN THE AIR" {
    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.5);
    const hero = v3(0, 0, 5.0);
    var t: f32 = 0;
    while (t < 6.0 and g.state != .slam_air) : (t += 1.0 / 60.0) _ = g.update(1.0 / 60.0, hero, 400, .{});
    try std.testing.expect(g.state == .slam_air);
    const aimed = g.launch;
    const moved = v3(6.0, 0, 5.0);
    var k: u32 = 0;
    while (k < 4) : (k += 1) _ = g.update(1.0 / 60.0, moved, 400, .{});
    try std.testing.expectApproxEqAbs(aimed.x, g.launch.x, 1e-5);
    try std.testing.expectApproxEqAbs(aimed.z, g.launch.z, 1e-5);
    try std.testing.expect(g.airborne());
}

test "THE STAMPED WAY IS ACTUALLY READ, and a slam broken in the air comes down" {
    const dt: f32 = 1.0 / 60.0;
    const hero = v3(0, 0, SAC_MAX + 1.2);

    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.5);
    while (g.state != .walk) _ = g.update(dt, hero, 400, .{});
    try std.testing.expect(g.navWant(hero) != null);
    var bent = g;
    bent.nav.dir = v3(1, 0, 0);
    var k: u32 = 0;
    while (k < 30) : (k += 1) {
        _ = g.update(dt, hero, 400, .{});
        _ = bent.update(dt, hero, 400, .{});
        bent.nav.dir = v3(1, 0, 0);
    }
    try std.testing.expect(bent.pos.x > g.pos.x + 0.1);

    var away = Golem.spawn(mathx.zero3, std.math.pi, 1.0, 0.5);
    while (away.state != .walk) _ = away.update(dt, hero, 400, .{});
    const from = away.pos;
    k = 0;
    while (k < 12) : (k += 1) _ = away.update(dt, hero, 400, .{});
    try std.testing.expect(away.pos.z < from.z);

    var air = Golem.spawn(mathx.zero3, 0, 1.0, 0.5);
    var t: f32 = 0;
    while (t < 6.0 and air.state != .slam_air) : (t += dt) _ = air.update(dt, v3(0, 0, 5.0), 400, .{});
    try std.testing.expect(air.state == .slam_air);
    while (air.lift <= foe.AIRBORNE_LIFT) _ = air.update(dt, v3(0, 0, 5.0), 400, .{});
    try std.testing.expect(air.airborne());
    air.enter(.stunheavy);
    try std.testing.expectApproxEqAbs(@as(f32, 0), air.lift, 1e-6);
    try std.testing.expect(!air.airborne());
    try std.testing.expectApproxEqAbs(air.pos.y, air.centerWorld().y - CENTER_F * H, 1e-5);

    var plinked = Golem.spawn(mathx.zero3, 0, 1.0, 0.5);
    const far = v3(0, 0, AGGRO_R + 1.5);
    k = 0;
    while (k < 60) : (k += 1) _ = plinked.update(dt, far, 400, .{});
    try std.testing.expect(plinked.state == .idle);
    plinked.leash.provoke();
    k = 0;
    while (k < 60) : (k += 1) _ = plinked.update(dt, far, 400, .{});
    try std.testing.expect(plinked.state != .idle);
}

test "THE WAND REACHES IT: the grip bills and lets go, and the rime's cone does too" {
    const dt: f32 = 1.0 / 60.0;
    const hero = v3(0, 0, 4.0);

    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    const before = g.vit.hp;
    g.root.grab();
    try std.testing.expect(g.root.held());
    var t: f32 = 0;
    while (t < combat.ROOT_HOLD + 0.2) : (t += dt) _ = g.update(dt, hero, 400, .{});
    try std.testing.expect(!g.root.held());
    const paid = before - g.vit.hp;
    std.debug.print("\n  spore golem: the roots bill {d:.1} of a {d:.0} bar over {d:.1} s\n", .{ paid, HP_MAX, combat.ROOT_HOLD });
    try std.testing.expect(paid > 0);
    try std.testing.expect(paid < combat.ROOT_HOLD * combat.ROOT_DPS);

    var pinned = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    while (pinned.state != .walk) _ = pinned.update(dt, v3(0, 0, 9.0), 400, .{});
    pinned.root.grab();
    const stood = pinned.pos;
    var k: u32 = 0;
    while (k < 20) : (k += 1) _ = pinned.update(dt, v3(0, 0, 9.0), 400, .{});
    try std.testing.expectApproxEqAbs(stood.x, pinned.pos.x, 1e-5);
    try std.testing.expectApproxEqAbs(stood.z, pinned.pos.z, 1e-5);

    var cold = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    const hp0 = cold.vit.hp;
    t = 0;
    while (t < combat.RIME_DUR) : (t += dt) {
        cold.chill.breathe(dt);
        _ = cold.update(dt, hero, 400, .{});
    }
    try std.testing.expect(cold.vit.hp < hp0);
    try std.testing.expect(cold.chill.held());
    t = 0;
    while (t < combat.CHILL_HOLD + 0.2) : (t += dt) _ = cold.update(dt, hero, 400, .{});
    try std.testing.expect(!cold.chill.held());
}

test "A STAGGER FROM ANYWHERE PICKS THE RIGHT SEVERITY — `stance <= 0` never was true" {
    const dt: f32 = 1.0 / 60.0;
    const hero = v3(0, 0, 4.0);
    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    _ = g.update(dt, hero, 400, .{});
    g.vit.stance = 1;
    try std.testing.expectEqual(combat.HitResult.heavy, g.vit.hit(.{ .stance = 40 }));
    try std.testing.expect(g.vit.stunHeavy());
    _ = g.update(dt, hero, 400, .{});
    try std.testing.expectEqual(State.stunheavy, g.state);

    var lit = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    _ = lit.update(dt, hero, 400, .{});
    lit.vit.poise = 0.5;
    try std.testing.expectEqual(combat.HitResult.light, lit.vit.hit(.{ .dmg = 20 }));
    try std.testing.expect(!lit.vit.stunHeavy());
    _ = lit.update(dt, hero, 400, .{});
    try std.testing.expectEqual(State.stunlight, lit.state);
}

test "IT CANNOT SLAM ITS WAY OUT OF THE ROOTS — the leap is gated where the move is chosen" {
    const dt: f32 = 1.0 / 60.0;
    const hero = v3(0, 0, (SLAM_MIN + SLAM_MAX) * 0.5);
    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    g.root.grab();
    var t: f32 = 0;
    while (t < combat.ROOT_HOLD * 0.8) : (t += dt) {
        _ = g.update(dt, hero, 400, .{});
        try std.testing.expect(g.state != .slam_wind and g.state != .slam_air);
    }
    var free = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    t = 0;
    var leapt = false;
    while (t < 6.0 and !leapt) : (t += dt) {
        _ = free.update(dt, hero, 400, .{});
        if (free.state == .slam_wind or free.state == .slam_air) leapt = true;
    }
    try std.testing.expect(leapt);
}

test "THE DISC IS DRAWN BEFORE IT IS BILLED — the smash walks its own rim through the whole wind" {
    var g = Golem.spawn(mathx.ground(0, 0), 0, 1.0, 0.3);
    g.leash.noteSeen();
    const hero = mathx.ground(0, 2.0);
    const dt: f32 = 1.0 / 60.0;
    var emitted: usize = 0;
    var wound = false;
    var t: f32 = 0;
    while (t < 4.0) : (t += dt) {
        const before = g.fxHead;
        _ = g.update(dt, hero, 500.0, .{});
        if (g.state == .smash_wind) {
            wound = true;
            emitted += (g.fxHead + PARTS - before) % PARTS;
        }
        if (g.struck) break;
    }
    try std.testing.expect(wound);
    try std.testing.expect(g.struck);
    const centre = g.reachPoint(SMASH_R * 0.62);
    const rim = SMASH_R * g.scale;
    var on: usize = 0;
    var off: usize = 0;
    for (&g.parts) |*q| {
        if (q.life <= 0 or !q.add) continue;
        const d = mathx.distXZ(q.p, centre);
        if (@abs(d - rim) < 0.30) on += 1 else off += 1;
    }
    std.debug.print("\n  golem smash tell: {d} motes over the wind, {d} on the rim / {d} off it (rim {d:.2} m)\n", .{ emitted, on, off, rim });
    try std.testing.expect(emitted >= 20);
    try std.testing.expect(on >= 8);
    try std.testing.expect(off <= on / 2);
}

test "A FULL STUN METER PUTS IT DOWN — the one creature that reads `vit.stunned()` and not `grip.downed`" {
    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    const dt: f32 = 1.0 / 60.0;
    g.vit.build(.stun, combat.ailRow(.stun).max);
    _ = g.update(dt, v3(0, 0, 30), 200, .{});
    std.debug.print("\n  stun proc: state {s}, {d:.2} s of hold left\n", .{ @tagName(g.state), g.vit.stunLeft });
    try std.testing.expectEqual(State.stunheavy, g.state);
    try std.testing.expect(g.staggered());

    var lit = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    _ = lit.vit.hit(combat.Hit{ .elem = combat.elems(.{ .lightning = 20 }) });
    try std.testing.expect(lit.vit.ailFrac(.stun) > 0);

    var corpse = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    corpse.vit.dead = true;
    corpse.vit.build(.stun, combat.ailRow(.stun).max);
    _ = corpse.update(dt, v3(0, 0, 30), 200, .{});
    try std.testing.expectEqual(State.dead, corpse.state);
}

test "a stun or sleep proc interrupts the homunculus before impact" {
    const dt: f32 = 1.0 / 60.0;
    for ([_]State{ .smash_fall, .slam_air }, [_]f32{ SMASH_IMPACT, SLAM_AIR }) |state, impact| {
        for ([_]combat.Ail{ .stun, .sleep }) |ail| {
            var g = Golem.spawn(mathx.zero3, 0, 1, 0.3);
            g.enter(state);
            g.t = impact - dt * 0.5;
            if (state == .slam_air) {
                g.lift = 0.1;
                g.launch = v3(0, 0, 3);
            }
            g.vit.build(ail, combat.ailRow(ail).max);
            try std.testing.expect(g.update(dt, v3(0, 0, 1), 200, .{}) == null);
            try std.testing.expect(g.burst == null);
            try std.testing.expectEqual(State.stunheavy, g.state);
            try std.testing.expectEqual(@as(f32, 0), g.lift);
            try std.testing.expectEqual(@as(f32, 0), g.pos.z);
        }
    }
}

test "A ROOT CAST INTO THE SLAM'S WIND REFUSES THE LEAP — re-asked at the launch, never carried off the spot" {
    const dt: f32 = 1.0 / 60.0;
    var g = Golem.spawn(mathx.zero3, 0, 1.0, 0.3);
    g.enter(.slam_wind);
    var t: f32 = 0;
    while (t < SLAM_WIND + SLAM_AIR + 0.2) : (t += dt) {
        if (g.state == .slam_wind and g.t > SLAM_WIND * 0.5) g.root.grab();
        _ = g.update(dt, mathx.ground(0, 5.0), 400.0, .{});
        try std.testing.expect(g.state != .slam_air and !g.airborne());
    }
    try std.testing.expect(mathx.lenXZ(g.pos) < 0.05);
}
