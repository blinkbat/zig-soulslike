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

pub const CAP_COL = rgba(52, 18, 14, 255);
pub const CAP_DK = rgba(34, 12, 10, 255);
pub const WART = rgba(122, 112, 84, 186);
const STALK = rgba(72, 62, 45, 255);
const STALK_DK = rgba(52, 44, 32, 255);
const MOUTH = rgba(10, 8, 7, 255);
const SPORE = rgba(192, 172, 136, 215);
const SPORE_VIO = rgba(134, 92, 172, 210);
const SPORE_THIN = rgba(196, 186, 176, 70);
const SPORE_DRAG: f32 = 6.0;
const SPORE_VIO_SHARE: f32 = 0.48;

pub const H: f32 = 0.92;

pub var AGGRO_R: f32 = 9.0;
const KEEP_R: f32 = 1.25;
const HOME_R: f32 = 2.0;

const BODY_R: f32 = 0.40;
const HURT_R: f32 = 0.55;
const CENTER_F: f32 = 0.42;

const HP_MAX: f32 = 34.0;
const POISE_MAX: f32 = 12.0;
const STANCE_MAX: f32 = 26.0;
const RESISTS = combat.resists(.{ .fire = -50, .cold = 15, .chaos = 75 });
pub var SOULS: u32 = 70;

pub var FLING_HIT = combat.Hit{ .dmg = 12, .poise = 20, .stance = 8 };
/// POISON PER SECOND STANDING IN IT. Nearly double: at 24 a sporeling's cloud was something you could walk through while reading the room.
pub const SPORE_BUILD: f32 = 42.0;

const HOP_REACH: f32 = 1.05;
const HOP_APEX: f32 = 0.42;
const HOP_COIL: f32 = 0.16;
const HOP_FLIGHT: f32 = 0.34;
const HOP_LAND: f32 = 0.14;
const HOP_SETTLE: f32 = 0.10;

const FLING_MAX: f32 = 5.4;
const GATHER_DUR: f32 = 0.62;
const FLING_FLIGHT: f32 = 0.55;
const FLING_APEX: f32 = 1.7;
const FLING_LAND: f32 = 0.16;
const FLING_CD: f32 = 4.6;
const RECOVER_DUR: f32 = 0.95;

const TRIP_CHANCE: f32 = 0.28;
const TRIP_FALL: f32 = 0.24;
const TRIP_SPRAWL: f32 = 1.15;
const TRIP_RISE: f32 = 0.50;

pub const CLOUD_LIFE: f32 = 3.4;
pub const CLOUD_R: f32 = 1.9;
const CLOUD_GROW: f32 = 0.5;
const CLOUD_CAP: usize = 8;

const DEATH_DUR: f32 = 0.9;
const DISS_DUR: f32 = 0.9;
const SHOVE_DECAY: f32 = 8.0;
const DISSOLVE = foe.Dissolve{ .rate = 46.0, .spread = 0.6, .rise = 0.8, .flake = SPORE };

const TRAIL_RATE: f32 = 26.0;
const TRAIL_LIFE_HI: f32 = 0.55;
const TREMBLE_RATE: f32 = 9.0;
const FLING_DUST = 14;
const FLING_PUFF = 24;
const TRIP_PUFF = 6;
const HIT_PUFF_LIGHT = 3;
const HIT_PUFF_HEAVY = 6;
/// Sized by ARITHMETIC over the emitters' worst frame (the ring law), and WRITTEN AS ARITHMETIC because at 48 the prose got it wrong: the fling's puff is `hitParts`-scaled, so it is 24 motes and not the 16 asked for, and the landing already stacked 24 + 14 dust + the flight trail's ≈ 14 before a blow was in it.
const PARTS = 68;
comptime {
    std.debug.assert(@as(f32, PARTS) >= TRAIL_RATE * TRAIL_LIFE_HI +
        @as(f32, @floatFromInt(FLING_DUST + FLING_PUFF + foe.hitParts(HIT_PUFF_HEAVY) + foe.WOUND_PARTS)));
}

const N = 8;
const BODY = 0;
const CAP = 1;
const FOOTL = 2;
const FOOTR = 3;
const ARML = 4;
const ARMR = 5;
const EYES = 6;
const MOUTH_BONE = 7;

const REST = [N]rl.Vector3{
    v3(0, 0, 0),
    v3(0, 0.56 * H, 0.02),
    v3(0.13, 0.05, 0.04),
    v3(-0.13, 0.05, 0.04),
    v3(0.24, 0.36 * H, 0.03),
    v3(-0.24, 0.36 * H, 0.03),
    v3(0, 0.338 * H, 0.208),
    v3(0.01, 0.25 * H, 0.231),
};

const Hull = foe.Hull;
const HULLS = [_]Hull{
    .{ .bone = BODY, .center = v3(0, 0.26 * H, 0), .radii = v3(0.27, 0.24 * H, 0.25) },
    .{ .bone = CAP, .center = v3(0.02, 0.055, 0), .radii = v3(0.46, 0.225, 0.43) },
};
const BELLY = Hull{ .bone = BODY, .center = v3(0, 0.12 * H, 0.04), .radii = v3(0.23, 0.12 * H, 0.21) };
const LIPS = Hull{ .bone = MOUTH_BONE, .center = mathx.zero3, .radii = v3(0.083, 0.048, 0.033) };
const State = enum { idle, hop, gather, fling, trip, recover, stunlight, stunheavy, dead };

const Choice = enum { rest, wait, hop, fling };
fn classify(dist: f32, flingReady: bool, rooted: bool) Choice {
    if (rooted) return .wait;
    if (dist > AGGRO_R) return .rest;
    if (dist <= FLING_MAX and flingReady) return .fling;
    if (dist > KEEP_R) return .hop;
    return .wait;
}

pub const Act = union(enum) {
    none,
    burst: struct { at: rl.Vector3, hit: ?combat.Hit },
};

pub const Model = struct {
    mesh: [N]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "shroom");
        return .{ .mesh = buildMeshes(), .mat = mat };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, t: *const Shroom) void {
        for (0..N) |i| rl.drawMesh(self.mesh[i], self.mat, t.xf[i]);
    }
};

pub const Shroom = struct {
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
    elapsed: f32 = 0,
    idleWait: f32 = 0.4,
    flingCd: f32 = 0,
    tripping: bool = false,
    homing: bool = false,

    hopFrom: rl.Vector3 = mathx.zero3,
    hopTo: rl.Vector3 = mathx.zero3,
    hopAim: rl.Vector3 = mathx.zero3,
    hopReach: f32 = 0,
    hopDur: f32 = 0,
    hopApex: f32 = 0,
    launched: bool = false,
    lift: f32 = 0,

    squash: f32 = 1,
    pitch: f32 = 0,
    armUp: f32 = 0,
    kick: f32 = 0,
    capLagX: f32 = 0,
    posed: [4]f32 = .{ 1, 0, 0, 0 },
    springs: anim.SpringBank(4) = .{},
    capSpring: anim.Spring = .{},
    footSpring: anim.Spring = .{},
    footPitch: f32 = 0,
    falling: bool = false,
    liftVel: f32 = 0,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    heroHit: ?combat.Hit = null,
    burstAt: ?rl.Vector3 = null, // one-frame, like `justDied`: the cluster reads it after update
    justDied: bool = false,
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    fade: f32 = 0,
    gone: bool = false,

    parts: [PARTS]foe.Particle = [_]foe.Particle{.{}} ** PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    aiRng: mathx.Rng = mathx.Rng.init(2),

    xf: [N]rl.Matrix = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Shroom {
        var s = Shroom{ .pos = home, .home = home, .facing = faceYaw, .scale = scale, .seed = seed };
        s.fxRng = foe.fxStream(seed, 60013.0, 0x5B00);
        s.aiRng = foe.fxStream(seed, 35317.0, 3);
        s.idleWait = 0.2 + seed * 0.5;
        s.springs.seat(s.posed);
        s.pose();
        return s;
    }

    pub fn centerWorld(self: *const Shroom) rl.Vector3 {
        return foe.markOn(self.xf[BODY], v3(0, CENTER_F * H, 0));
    }
    pub fn lockPoint(self: *const Shroom) rl.Vector3 {
        return foe.markOn(self.xf[CAP], v3(0, 0.04, 0));
    }
    pub fn topWorld(self: *const Shroom) rl.Vector3 {
        return foe.markOn(self.xf[CAP], v3(0.02, 0.28, 0));
    }
    pub fn hurtRadius(self: *const Shroom) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Shroom) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Shroom) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Shroom) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Shroom) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn airborne(self: *const Shroom) bool {
        return self.lift > foe.AIRBORNE_LIFT;
    }
    pub fn flashFrac(self: *const Shroom) f32 {
        return foe.flashFrac(self.flash);
    }

    fn fdir(self: *const Shroom) rl.Vector3 {
        return mathx.headingDir(self.facing);
    }
    pub fn navWant(self: *const Shroom, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle) return null;
        return foe.navChase(self, hero, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Shroom, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, 5.2, dt);
    }

    pub fn update(self: *Shroom, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) Act {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return .none;
        }
        self.heroHit = null;
        self.burstAt = null;
        self.justDied = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer if (!self.airborne()) grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.t += dt;
        self.flingCd = mathx.maxF(0, self.flingCd - dt);
        foe.tickBody(self, dt, hero, bounds, AGGRO_R, SHOVE_DECAY);

        switch (self.state) {
            .idle => self.updateIdle(dt, hero, bounds),
            .hop => self.updateArc(dt, bounds, HOP_COIL, self.hopDur, HOP_LAND, false),
            .gather => {
                self.faceToward(self.hopAim, dt);
                const k = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.65, .v = 1, .ease = .decel }, .{ .t = 1, .v = 1, .ease = .hold } }, self.t / GATHER_DUR);
                self.squash = lerpF(1.0, 0.62, k);
                self.pitch = lerpF(0, -14.0, k);
                self.armUp = 0.25 * k;
                self.kick = 0;
                if (self.t >= GATHER_DUR * 0.7) self.emitTremble(dt);
                if (self.t >= GATHER_DUR) {
                    if (self.tripping or !foe.canLeap(&self.root)) {
                        sfx.world(.shroom_hurt, self.pos);
                        self.enter(.trip);
                    } else {
                        sfx.world(.shroom_fling, self.pos);
                        self.launched = false;
                        self.enter(.fling);
                    }
                }
            },
            .fling => self.updateArc(dt, bounds, 0, FLING_FLIGHT, FLING_LAND, true),
            .trip => {
                const fall = mathx.smoothstep(0, TRIP_FALL, self.t);
                const rise = mathx.smoothstep(TRIP_FALL + TRIP_SPRAWL, TRIP_FALL + TRIP_SPRAWL + TRIP_RISE, self.t);
                self.pitch = anim.keyAt(&.{ .{ .t = 0, .v = -14 }, .{ .t = 0.72, .v = 88, .ease = .accel }, .{ .t = 1, .v = 78, .ease = .decel } }, self.t / TRIP_FALL) - 78 * rise;
                self.squash = lerpF(0.62, 0.86, fall) + 0.14 * rise;
                self.armUp = fall * (1.0 - rise);
                self.kick = mathx.sinf(self.elapsed * 16.0) * fall * (1.0 - rise);
                if ((self.t - dt) < TRIP_FALL and self.t >= TRIP_FALL) {
                    self.dustBurst(self.pos, 7, 1.3, 0.12);
                    self.emitPuff(self.pos, TRIP_PUFF);
                }
                if (self.t >= TRIP_FALL + TRIP_SPRAWL + TRIP_RISE) {
                    self.flingCd = FLING_CD * 0.55 * self.aiRng.range(0.9, 1.2);
                    self.enterIdle(0.1);
                }
            },
            .recover => {
                self.pitch = anim.keyAt(&.{ .{ .t = 0, .v = 34 }, .{ .t = 0.65, .v = -6, .ease = .decel }, .{ .t = 1, .v = 0 } }, self.t / RECOVER_DUR);
                self.squash = anim.keyAt(&.{ .{ .t = 0, .v = 0.74 }, .{ .t = 0.62, .v = 1.07, .ease = .decel }, .{ .t = 1, .v = 1 } }, self.t / RECOVER_DUR);
                self.armUp = mathx.approach(self.armUp, 0, dt * 3.0);
                self.kick = mathx.approach(self.kick, 0, dt * 6.0);
                if (self.t >= RECOVER_DUR) self.enterIdle(0.15);
            },
            .stunlight, .stunheavy => {
                const heavy = self.state == .stunheavy;
                const recoil = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.16, .v = 1, .ease = .decel }, .{ .t = 0.68, .v = -0.22, .ease = .decel }, .{ .t = 1, .v = 0 } }, self.t / combat.foeStunDur(heavy)) * (if (heavy) @as(f32, 1) else 0.62);
                self.squash = 1 - 0.16 * recoil;
                self.pitch = -38 * recoil;
                self.armUp = 1.1 * recoil;
                self.kick = 0;
                if (foe.stunOver(self, self.state == .stunheavy)) self.enterIdle(0.1);
            },
            .dead => {
                self.pitch = mathx.approach(self.pitch, 84.0, dt * 140.0);
                self.squash = mathx.approach(self.squash, 0.7, dt * 2.0);
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
        }

        if (self.falling) {
            const gravity = 8 * self.hopApex * self.scale / (self.hopDur * self.hopDur);
            self.lift = @max(0, self.lift + self.liftVel * dt - 0.5 * gravity * dt * dt);
            self.liftVel -= gravity * dt;
            if (self.lift <= 0) {
                self.falling = false;
                self.liftVel = 0;
            }
        }
        self.posed = .{ self.squash, self.pitch, self.armUp, self.kick };
        self.springs.chase(&self.posed, 1900, 0.70, 0.78, dt);
        self.capLagX = self.capSpring.step(self.posed[1] * 0.5, 210, 0.54, dt);
        self.footPitch = self.footSpring.step(if (self.lift > 0.001 or @abs(self.posed[1]) > 48) self.posed[1] else 0, 1400, 0.8, dt);
        self.pose();
        self.tryHit(blade);
        if (self.staggered()) {
            self.burstAt = null;
            return .none;
        }
        if (self.burstAt) |at| {
            if (self.hullTouches(v3(hero.x, hero.y + foe.HERO_LOW, hero.z), v3(hero.x, hero.y + foe.HERO_HIGH, hero.z), foe.HERO_R)) {
                self.heroHit = FLING_HIT;
                self.leash.noteCombat();
            }
            return .{ .burst = .{ .at = at, .hit = self.heroHit } };
        }
        return .none;
    }

    fn updateIdle(self: *Shroom, dt: f32, hero: rl.Vector3, bounds: f32) void {
        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        if (d <= AGGRO_R) self.faceToward(hero, dt);
        const br = mathx.sinf(self.elapsed * (1.7 + 0.4 * self.seed) + self.seed * 6.28);
        self.squash = mathx.approach(self.squash, 1.0 + 0.03 * br, dt * 3.0);
        self.pitch = mathx.approach(self.pitch, 2.0 * mathx.sinf(self.elapsed * 0.7 + self.seed * 9.0), dt * 30.0);
        self.armUp = mathx.approach(self.armUp, 0.06 + 0.05 * br, dt * 2.0);
        self.kick = mathx.approach(self.kick, 0, dt * 4.0);
        const wait = if (d <= AGGRO_R) mathx.minF(self.idleWait, 0.14) else self.idleWait;
        if (self.t < wait) return;
        if (foe.postWant(self, dt, d, AGGRO_R)) |go| {
            if (mathx.distXZ(self.pos, go) > 0.3) {
                self.beginHop(go, bounds);
                return;
            }
        }
        self.decide(hero, bounds);
    }

    fn decide(self: *Shroom, hero: rl.Vector3, bounds: f32) void {
        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        switch (classify(d, self.flingCd <= 0, !foe.canLeap(&self.root))) {
            .rest => {
                if (mathx.distXZ(self.pos, foe.homeFor(self)) > HOME_R) {
                    self.homing = true;
                    self.beginHop(foe.tetherFor(self), bounds);
                } else self.enterIdle(0.5 + self.seed * 0.4);
            },
            .wait => self.enterIdle(0.25),
            .hop => {
                self.homing = false;
                self.beginHop(hero, bounds);
            },
            .fling => self.beginFling(hero),
        }
    }

    fn beginHop(self: *Shroom, to: rl.Vector3, bounds: f32) void {
        const d = mathx.distXZ(self.pos, to);
        const reach = mathx.minF(HOP_REACH, mathx.maxF(0.3, d - KEEP_R * 0.8));
        const dir = self.nav.along(mathx.dirXZ(self.pos, to));
        self.hopAim = mathx.clampXZ(v3(self.pos.x + dir.x * reach, 0, self.pos.z + dir.z * reach), bounds);
        self.hopReach = mathx.distXZ(self.pos, self.hopAim);
        self.hopDur = HOP_FLIGHT;
        self.hopApex = HOP_APEX;
        self.launched = false;
        self.enter(.hop);
        sfx.world(.shroom_hop, self.pos);
    }

    fn beginFling(self: *Shroom, hero: rl.Vector3) void {
        self.hopAim = hero;
        self.hopReach = mathx.clampF(mathx.distXZ(self.pos, hero), 0.8, FLING_MAX);
        self.hopDur = FLING_FLIGHT;
        self.hopApex = FLING_APEX;
        self.tripping = self.aiRng.float() < TRIP_CHANCE;
        self.flingCd = FLING_CD * self.aiRng.range(0.85, 1.4);
        sfx.world(.shroom_coo, self.pos);
        self.enter(.gather);
    }

    fn updateArc(self: *Shroom, dt: f32, bounds: f32, coil: f32, flight: f32, land: f32, fling: bool) void {
        // A root cast through the coil still refuses the leave; the fling re-asks at the end of its own gather.
        if (!fling and foe.launchRefused(self, coil, dt)) return self.enterIdle(HOP_SETTLE);
        const total = coil + flight + land;
        const travelDt = mathx.sliceIn(self.t, dt, coil, coil + flight);
        if (travelDt > 0) foe.hopStep(self, travelDt, bounds, self.fdir(), flight);
        if (self.t < coil) {
            self.faceToward(self.hopAim, dt);
            const k = mathx.smoothstep(0, coil, self.t);
            self.squash = lerpF(1.0, 0.78, k);
        } else if (self.t < coil + flight) {
            const s = (self.t - coil) / flight;
            self.liftVel = self.hopApex * self.scale * std.math.pi * @cos(std.math.pi * s) / flight;
            self.lift = self.hopApex * mathx.sinf(std.math.pi * mathx.clampF(s, 0, 1)) * self.scale;
            self.squash = 1.0 + @as(f32, if (fling) 0.18 else 0.10) * mathx.sinf(std.math.pi * s);
            self.pitch = if (fling) lerpF(-14.0, 42.0, s) else lerpF(-6.0, 18.0, s);
            self.armUp = if (fling) 1.0 else 0.4;
            self.kick = mathx.sinf(self.elapsed * 22.0) * 0.7;
            if (fling) self.emitTrail(dt);
        } else {
            self.lift = 0;
            self.liftVel = 0;
            const k = mathx.smoothstep(0, land, self.t - coil - flight);
            self.squash = lerpF(0.55, 0.74, k);
            self.pitch = if (fling) 34.0 else lerpF(18.0, 0, k);
            self.kick = 0;
            if ((self.t - dt) < coil + flight) {
                if (fling) {
                    self.dustBurst(self.pos, FLING_DUST, 2.6, 0.20);
                    self.emitPuff(self.pos, FLING_PUFF);
                    sfx.world(.shroom_puff, self.pos);
                    self.burstAt = self.pos;
                } else {
                    self.dustBurst(self.pos, 4, 1.2, 0.10);
                }
            }
        }
        mathx.holdXZ(&self.pos, bounds);
        if (self.t >= total) {
            if (fling) {
                self.enter(.recover);
            } else if (self.homing and mathx.distXZ(self.pos, foe.tetherFor(self)) <= HOME_R) {
                self.homing = false;
                self.enterIdle(0.4);
            } else {
                self.enterIdle(HOP_SETTLE);
            }
        }
    }

    fn enter(self: *Shroom, s: State) void {
        self.state = s;
        self.t = 0;
    }
    fn enterIdle(self: *Shroom, wait: f32) void {
        self.state = .idle;
        self.t = 0;
        self.idleWait = wait;
        if (!self.falling) self.lift = 0;
    }
    fn enterStun(self: *Shroom, s: State) void {
        self.enter(s);
        self.falling = self.lift > 0;
        self.tripping = false;
    }
    fn enterDeath(self: *Shroom) void {
        self.falling = self.lift > 0;
        self.state = .dead;
        self.t = 0;
        self.justDied = true;
    }

    pub fn debugFling(self: *Shroom, hero: rl.Vector3) void {
        self.beginFling(hero);
        self.tripping = false;
    }
    pub fn debugTrip(self: *Shroom, hero: rl.Vector3) void {
        self.beginFling(hero);
        self.tripping = true;
    }
    pub fn debugKill(self: *Shroom) void {
        self.enterDeath();
    }
    pub fn stagger(self: *Shroom, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }

    pub fn tryHit(self: *Shroom, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, .{ .light = 0.9, .heavy = 1.4 });
        self.emitPuff(s.contact, foe.hitParts(if (heavy) HIT_PUFF_HEAVY else HIT_PUFF_LIGHT));
        sfx.world(.shroom_hurt, self.pos);
        switch (s.reaction) {
            .death => {
                sfx.world(.shroom_die, self.pos);
                self.enterDeath();
            },
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    const PUFF = foe.Puff{
        .blast = foe.Blast.of(foe.DUST_DRAG, 0.3, 0.5),
        .spdLo = 0.5,
        .upLo = 0.5,
        .upHi = 1.6,
        .rLo = 0.04,
        .rHi = 0.08,
        .bigJit = null,
    };
    fn dustBurst(self: *Shroom, c: rl.Vector3, n: i32, spd: f32, big: f32) void {
        foe.dustPuff(self, v3(c.x, self.pos.y + 0.04, c.z), n, spd, big, PUFF);
    }
    fn emitPuff(self: *Shroom, at: rl.Vector3, motes: i32) void {
        var i: i32 = 0;
        while (i < motes) : (i += 1) {
            const a = self.fxRng.angle();
            const B = comptime foe.Blast.of(SPORE_DRAG, 0.45, 0.7);
            const sp = self.fxRng.range(0.3, 1.1) * B.boost;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x, at.y + 0.2, at.z),
                .v = v3(mathx.cosf(a) * sp, self.fxRng.range(0.4, 1.3) * B.boost, mathx.sinf(a) * sp),
                .life = B.life(&self.fxRng),
                .r0 = self.fxRng.range(0.05, 0.09),
                .r1 = self.fxRng.range(0.11, 0.17),
                .col = if (self.fxRng.float() < SPORE_VIO_SHARE) SPORE_VIO else SPORE,
                .col1 = SPORE_THIN,
                .grav = 0.6,
                .drag = SPORE_DRAG,
            });
        }
    }
    fn emitTremble(self: *Shroom, dt: f32) void {
        const emitRate = TREMBLE_RATE;
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const rr = 0.4 * self.scale;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + mathx.cosf(a) * rr, self.pos.y + (0.5 + self.lift) * self.scale, self.pos.z + mathx.sinf(a) * rr),
                .v = v3(0, self.fxRng.range(0.1, 0.4), 0),
                .life = self.fxRng.range(0.3, 0.6),
                .r0 = self.fxRng.range(0.03, 0.06),
                .r1 = 0.10,
                .col = SPORE,
                .col1 = SPORE_THIN,
                .grav = 1.2,
            });
        }
    }
    fn emitTrail(self: *Shroom, dt: f32) void {
        const emitRate = TRAIL_RATE;
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const c = self.centerWorld();
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = c,
                .v = v3(self.fxRng.signed() * 0.4, self.fxRng.range(-0.2, 0.4), self.fxRng.signed() * 0.4),
                .life = self.fxRng.range(0.3, TRAIL_LIFE_HI),
                .r0 = 0.06,
                .r1 = 0.14,
                .col = SPORE,
                .col1 = SPORE_THIN,
                .grav = 0.8,
                .drag = SPORE_DRAG,
            });
        }
    }
    pub fn drawFx(self: *const Shroom) void {
        foe.drawParticles(&self.parts);
    }

    pub fn draw(self: *const Shroom, model: *const Model) void {
        model.draw(self);
    }

    pub fn hullTouches(self: *const Shroom, a: rl.Vector3, b: rl.Vector3, radius: f32) bool {
        return foe.hullsTouch(&self.xf, &HULLS, a, b, radius);
    }

    fn lowest(self: *const Shroom) f32 {
        var low: f32 = 1e9;
        for (HULLS ++ [_]Hull{ BELLY, LIPS }) |hull| {
            const xf = self.xf[hull.bone];
            const c = foe.markOn(xf, hull.center);
            const r = hull.radii;
            low = @min(low, c.y - foe.hullHalfY(xf, r));
        }
        for ([_]usize{ ARML, ARMR, FOOTL, FOOTR }) |bone| {
            const xf = self.xf[bone];
            const foot = bone == FOOTL or bone == FOOTR;
            const side: f32 = if (bone == ARML or bone == FOOTL) 1 else -1;
            const tip = if (foot) v3(side * 0.02, -0.01, 0.10) else v3(side * 0.12, -0.055, 0.02);
            low = @min(low, @min(foe.markOn(xf, mathx.zero3).y, foe.markOn(xf, tip).y) - 0.05 * foe.rigScale(self.scale, self.fade));
        }
        return low;
    }
    pub fn pose(self: *Shroom) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sy = self.posed[0];
        const sxz = 1.0 / @sqrt(mathx.maxF(0.5, sy));
        const root = mul3(
            mul(scaleM(sxz * fs, sy * fs, sxz * fs), rx(self.posed[1])),
            ry(mathx.degrees(self.facing)),
            tr(self.pos.x, self.pos.y + self.lift, self.pos.z),
        );
        self.xf[BODY] = root;
        const capTip = self.capLagX - self.posed[1] * 0.5 + 2.7 * art.glance(self.elapsed * 0.82, self.seed);
        const wob = 2.4 * mathx.sinf(self.elapsed * (2.1 + 0.5 * self.seed) + self.seed * 12.0);
        self.xf[CAP] = mul(mul3(rz(wob), rx(capTip), tr(REST[CAP].x, REST[CAP].y, REST[CAP].z)), root);
        const free: f32 = if (self.lift > 0.001) 1 else mathx.smoothstep(30, 70, @abs(self.footPitch));
        const kickA = 34 * self.posed[3] * free;
        const feet = mul3(mul(scaleM(fs, fs, fs), rx(self.footPitch)), ry(mathx.degrees(self.facing)), tr(self.pos.x, self.pos.y + self.lift, self.pos.z));
        self.xf[FOOTL] = mul(mul(rx(kickA), tr(REST[FOOTL].x, REST[FOOTL].y, REST[FOOTL].z)), feet);
        self.xf[FOOTR] = mul(mul(rx(-kickA), tr(REST[FOOTR].x, REST[FOOTR].y, REST[FOOTR].z)), feet);
        const reach = mathx.clampF(self.posed[2], 0, 1);
        for ([_]usize{ ARML, ARMR }, [_]f32{ 1, -1 }) |arm, side| {
            const swing = side * lerpF(-18, 8, reach) + wob * (1.4 - reach);
            self.xf[arm] = mathx.placeAt(REST[arm], mul(rz(swing), ry(-side * (9 + 52 * reach))), root);
        }
        const phase = @mod(self.elapsed + 3.2 * self.seed, 3.2);
        const blink = mathx.smoothstep(0, 0.085, @abs(phase - 0.16));
        const brace = mathx.smoothstep(0.66, 0.94, sy);
        const gasp = @max(reach, 1 - brace);
        self.xf[EYES] = mathx.placeAt(REST[EYES], scaleM(1, 0.16 + 0.84 * blink * brace, 1), root);
        self.xf[MOUTH_BONE] = mathx.placeAt(REST[MOUTH_BONE], scaleM(1 - 0.29 * gasp, 0.55 + 0.68 * gasp, 1), root);
        const raise = @max(0, self.pos.y + self.lift - self.lowest());
        for (&self.xf, 0..) |*xf, i| {
            if (i == FOOTL or i == FOOTR) {
                xf.m13 += raise * free;
                const side: f32 = if (i == FOOTL) 1 else -1;
                const low = @min(foe.markOn(xf.*, mathx.zero3).y, foe.markOn(xf.*, v3(side * 0.02, -0.01, 0.10)).y) - 0.05 * fs;
                xf.m13 += @max(0, self.pos.y + self.lift - low);
            } else xf.m13 += raise;
        }
    }
};

const CLOUD_RATE: f32 = 38.0;
const CLOUD_RATE_FRESH: f32 = 26.0;
const CLOUD_PUFF_MIN: f32 = 1.1;
const CLOUD_PUFF_MAX: f32 = 1.7;
const CLOUD_PARTS = 112;
// WHAT THE CLOUDS COST, MEASURED: worst case is `CLOUD_CAP` live clouds of `CLOUD_PARTS` motes. Eight at once needs eight flings inside one `CLOUD_LIFE` against a `FLING_CD` of 4.6 s.
comptime {
    std.debug.assert(@as(f32, @floatFromInt(CLOUD_PARTS)) >= (CLOUD_RATE + CLOUD_RATE_FRESH) * CLOUD_PUFF_MAX);
}

pub const Cloud = struct {
    pos: rl.Vector3 = mathx.zero3,
    t: f32 = 0,
    live: bool = false,
    parts: [CLOUD_PARTS]foe.Particle = [_]foe.Particle{.{}} ** CLOUD_PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
        /// Which puff this is over the cloud's WHOLE LIFE, not an index within the frame: the emitter lays about one puff a frame at 60, so a per-frame counter never reached the third.
    rimTick: u32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(0x0C10),

    pub fn radius(self: *const Cloud) f32 {
        const grow = mathx.smoothstep(0, CLOUD_GROW, self.t);
        const fade = 1.0 - mathx.smoothstep(CLOUD_LIFE - 0.6, CLOUD_LIFE, self.t);
        return CLOUD_R * grow * (0.55 + 0.45 * fade);
    }
    pub fn covers(self: *const Cloud, p: rl.Vector3) bool {
        return self.live and self.t < CLOUD_LIFE and p.y <= self.pos.y + 1.75 and p.y + foe.HERO_HIGH >= self.pos.y and mathx.distXZ(self.pos, p) <= self.radius();
    }
    pub fn update(self: *Cloud, dt: f32) void {
        foe.tickParticles(&self.parts, dt, self.pos.y);
        if (!self.live) return;
        self.t += dt;
        if (self.t >= CLOUD_LIFE) {
            self.live = false;
            return;
        }
        const emitRate = (CLOUD_RATE + CLOUD_RATE_FRESH * (1.0 - self.t / CLOUD_LIFE));
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            self.rimTick +%= 1;
            const a = self.fxRng.angle();
            const rim = self.rimTick % 3 == 0;
            const rr = if (rim) self.radius() * self.fxRng.range(0.88, 1.0) else self.fxRng.float() * self.radius() * 0.86;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + mathx.cosf(a) * rr, self.pos.y + self.fxRng.range(0.08, 1.45), self.pos.z + mathx.sinf(a) * rr),
                .v = v3(self.fxRng.signed() * 0.15, self.fxRng.range(0.05, 0.3), self.fxRng.signed() * 0.15),
                .life = self.fxRng.range(CLOUD_PUFF_MIN, CLOUD_PUFF_MAX),
                .r0 = self.fxRng.range(0.13, 0.22),
                .r1 = self.fxRng.range(0.26, 0.40),
                .col = if (self.fxRng.float() < SPORE_VIO_SHARE) SPORE_VIO else SPORE,
                .col1 = SPORE_THIN,
                .grav = 0.25,
            });
        }
    }
    pub fn drawFx(self: *const Cloud) void {
        if (!foe.motesVisible(self.pos, self.radius() + CLOUD_PUFF_MAX)) return;
        if (self.live) foe.drawCloud(.{
            .at = self.pos, .radius = self.radius(), .height = 1.45, .time = self.t,
            .amount = mathx.smoothstep(0, 0.24, self.t) * (1 - mathx.smoothstep(CLOUD_LIFE - 0.6, CLOUD_LIFE, self.t)),
            .col = mathx.withAlpha(SPORE, 142), .shade = mathx.withAlpha(SPORE_VIO, 125),
        });
        foe.drawParticles(&self.parts);
    }
};

const CAP_N = wf.MAX_PER_KIND;

pub const Cluster = struct {
    model: Model,
    shrooms: [CAP_N]Shroom = undefined,
    n: usize = 0,
    clouds: [CLOUD_CAP]Cloud = [_]Cloud{.{}} ** CLOUD_CAP,
    cloudHead: usize = 0,
    soak: foe.Soak = .{},

    pub fn init(shader: rl.Shader) Cluster {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Cluster) []Shroom {
        return self.shrooms[0..self.n];
    }
    pub fn liveConst(self: *const Cluster) []const Shroom {
        return self.shrooms[0..self.n];
    }
    pub fn reset(self: *Cluster, m: *const wf.Map) void {
        self.clearClouds();
        foe.resetGroup(Shroom, &self.shrooms, &self.n, m, .shroom);
    }
    pub fn summon(self: *Cluster, at: rl.Vector3, faceYaw: f32, seed: f32) void {
        foe.summonInto(Shroom, &self.shrooms, &self.n, .shroom, Shroom.spawn(at, faceYaw, 1.0, seed));
    }
    pub fn clear(self: *Cluster) void {
        self.n = 0;
        self.clearClouds();
    }
    fn clearClouds(self: *Cluster) void {
        for (&self.clouds) |*c| c.* = .{};
        self.cloudHead = 0;
    }
    pub fn setShader(self: *Cluster, sh: rl.Shader) void {
        self.model.setShader(sh);
    }

    pub fn spawnCloud(self: *Cluster, at: rl.Vector3) void {
        self.clouds[self.cloudHead] = .{ .pos = at, .live = true, .fxRng = foe.fxStream(at.x + at.z, 977.0, 0xC10D) };
        self.cloudHead = (self.cloudHead + 1) % CLOUD_CAP;
    }

    pub fn update(self: *Cluster, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        var blow: ?foe.Blow = null;
        for (self.live()) |*s| {
            switch (s.update(dt, s.threat.aim(hero), bounds, blade)) {
                .none => {},
                .burst => |b| {
                    self.spawnCloud(b.at);
                    if (b.hit) |h| foe.worseBlow(&blow, h, s.pos, &s.threat);
                },
            }
        }
        for (&self.clouds) |*c| c.update(dt);
        return blow;
    }

    pub fn spores(self: *Cluster, dt: f32, hero: rl.Vector3) f32 {
        return self.soak.step(self.fuming(hero), dt, SPORE_BUILD);
    }
    pub fn fuming(self: *const Cluster, hero: rl.Vector3) bool {
        for (&self.clouds) |*c| {
            if (c.covers(hero)) return true;
        }
        return false;
    }

    pub fn draw(self: *const Cluster, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Cluster) void {
        for (self.liveConst()) |*s| s.drawFx();
        for (&self.clouds) |*c| c.drawFx();
    }
    pub fn pierce(self: *Cluster, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Cluster) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Cluster) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Cluster) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Cluster) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn buildMeshes() [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    mesh[BODY] = bodyMesh();
    mesh[CAP] = capMesh();
    mesh[FOOTL] = footMesh(1);
    mesh[FOOTR] = footMesh(-1);
    mesh[ARML] = armMesh(1);
    mesh[ARMR] = armMesh(-1);
    mesh[EYES] = eyesMesh();
    mesh[MOUTH_BONE] = mouthMesh();
    return mesh;
}

fn bodyMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    art.mottled(&b, HULLS[0].center, HULLS[0].radii, 14, 23, STALK_DK, rgba(107, 86, 54, 255), 7);
    b.addBlob(BELLY.center, BELLY.radii, 9, 16, STALK);
    b.addCapsule(v3(0, 0.29 * H, 0), v3(0.01, 0.54 * H, 0), 0.21, 0.16, 14, STALK);
    for ([_]f32{ -1, 1 }) |s| {
        b.addBlob(v3(s * 0.16, 0.267 * H, 0.168), v3(0.046, 0.022, 0.028), 7, 12, rgba(94, 52, 28, 255));
    }
    return b.toMesh();
}

fn mouthMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addBlob(LIPS.center, LIPS.radii, 9, 17, MOUTH);
    b.addBlob(v3(0, -0.021, 0.024), v3(0.044, 0.013, 0.009), 6, 12, rgba(66, 21, 13, 255));
    return b.toMesh();
}

fn eyesMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    for ([_]f32{ -1, 1 }) |s| {
        const eye = v3(s * 0.121, s * 0.009 * H, 0);
        b.addBlob(eye, v3(0.034, 0.024, 0.017), 7, 12, STALK_DK);
        b.addBlob(mathx.addV(eye, v3(0, -0.003, 0.010)), v3(0.024, 0.018, 0.015), 7, 12, MOUTH);
        b.addBlob(mathx.addV(eye, v3(-0.006, 0.003, 0.024)), v3(0.005, 0.004, 0.003), 4, 7, WART);
    }
    return b.toMesh();
}

fn capMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x5B0C);
    b.setMat(.skin);
    art.mottled(&b, HULLS[1].center, HULLS[1].radii, 18, 32, rgba(21, 4, 8, 255), rgba(123, 27, 12, 255), 8);
    b.addBlob(v3(0.02, -0.066, 0), v3(0.405, 0.035, 0.377), 7, 22, STALK_DK);
    for (0..19) |i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / 19 + rng.signed() * 0.07;
        const inner = rng.range(0.18, 0.24);
        const outer = rng.range(0.34, 0.39);
        const start = v3(0.02 + @cos(a) * inner, 0.051 - 0.225 * @sqrt(1 - (inner / 0.46) * (inner / 0.46)), @sin(a) * inner * 0.93);
        const end = v3(0.02 + @cos(a + 0.03) * outer, 0.051 - 0.225 * @sqrt(1 - (outer / 0.46) * (outer / 0.46)), @sin(a + 0.03) * outer * 0.93);
        b.addCapsule(start, end, 0.007, 0.004, 6, STALK);
    }
    var w: i32 = 0;
    while (w < 9) : (w += 1) {
        const a = rng.angle();
        const rr = rng.range(0.14, 0.40);
        const sz = rng.range(0.026, 0.063);
        b.addBlob(
            v3(0.02 + mathx.cosf(a) * rr, 0.055 + 0.225 * @sqrt(1 - (rr / 0.46) * (rr / 0.46)) - sz * 0.15, mathx.sinf(a) * rr * (0.43 / 0.46)),
            v3(sz, sz * 0.23, sz * rng.range(0.65, 1.2)),
            4,
            8,
            WART,
        );
    }
    b.addBlob(v3(0.34, 0.055, -0.22), v3(0.06, 0.023, 0.055), 5, 10, CAP_DK);
    return b.toMesh();
}

fn footMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, 0, -0.02), v3(side * 0.02, -0.01, 0.10), 0.05, 0.045, 7, STALK_DK);
    return b.toMesh();
}

fn armMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.11, -0.05, 0.02), 0.045, 0.038, 7, STALK);
    b.addBlob(v3(side * 0.12, -0.055, 0.02), v3(0.043, 0.038, 0.04), 7, 10, STALK);
    for ([_]f32{ -1, 0, 1 }) |finger| {
        b.addCapsule(v3(side * 0.129, -0.059, 0.02 + 0.019 * finger), v3(side * (0.17 - 0.01 * @abs(finger)), -0.087 + 0.008 * finger, 0.018 + 0.031 * finger), 0.017, 0.013, 7, STALK_DK);
    }
    return b.toMesh();
}

test "sporeling braces with a squint and throws the hands forward below the cap" {
    var s = Shroom.spawn(mathx.zero3, 0, 1, 0.4);
    const open = s.xf[EYES].m5;
    s.posed[0] = 0.62;
    s.pose();
    try std.testing.expect(s.xf[EYES].m5 < 0.2 * open);
    s.posed = .{ 1, 0, 1, 0 };
    s.pose();
    for ([_]usize{ ARML, ARMR }, [_]f32{ 1, -1 }) |arm, side| {
        const hand = foe.markOn(s.xf[arm], v3(0.12 * side, -0.055, 0.02));
        try std.testing.expect(hand.z > 0.13);
        try std.testing.expect(hand.y + 0.038 < s.xf[CAP].m13 + HULLS[1].center.y - HULLS[1].radii.y);
    }
}

test "the fling is only chosen where it can land, and rooted it can only tremble" {
    try std.testing.expectEqual(Choice.fling, classify(FLING_MAX - 0.5, true, false));
    try std.testing.expectEqual(Choice.hop, classify(FLING_MAX + 0.5, true, false));
    try std.testing.expectEqual(Choice.hop, classify(4.0, false, false));
    try std.testing.expectEqual(Choice.wait, classify(1.0, false, false));
    try std.testing.expectEqual(Choice.rest, classify(AGGRO_R + 1.0, true, false));
    try std.testing.expectEqual(Choice.wait, classify(4.0, true, true));
    try std.testing.expect(GATHER_DUR >= foe.TELL_MIN);
}

test "SOMETIMES IT TRIPS: same gather, two endings — and a trip throws no cloud and no blow" {
    var flung: u32 = 0;
    var tripped: u32 = 0;
    var s: u32 = 0;
    while (s < 16) : (s += 1) {
        var m = Shroom.spawn(mathx.zero3, 0, 1.0, @as(f32, @floatFromInt(s)) * 0.41 + 0.05);
        const hero = v3(0, 0, 3.5);
        var sawCloud = false;
        var sawTrip = false;
        var fr: u32 = 0;
        while (fr < 60 * 5) : (fr += 1) {
            switch (m.update(1.0 / 60.0, hero, 400, .{})) {
                .burst => sawCloud = true,
                .none => {},
            }
            if (m.state == .trip) sawTrip = true;
            if (sawCloud or (sawTrip and m.state == .idle)) break;
        }
        if (sawTrip) {
            tripped += 1;
            try std.testing.expect(!sawCloud);
        } else if (sawCloud) flung += 1;
    }
    try std.testing.expect(flung > 0);
    try std.testing.expect(tripped > 0);
    try std.testing.expect(TRIP_FALL + TRIP_SPRAWL + TRIP_RISE > RECOVER_DUR);
}

test "the fling actually arrives: it closes on a hero in band and pops the cloud at its own feet" {
    var m = Shroom.spawn(mathx.zero3, 0, 1.0, 0.13); // seed 0.13: first roll is a fling (pinned by the expects below)
    m.debugFling(v3(0, 0, 4.0));
    var burst: ?rl.Vector3 = null;
    var fr: u32 = 0;
    while (fr < 60 * 3) : (fr += 1) {
        switch (m.update(1.0 / 60.0, v3(0, 0, 4.0), 400, .{})) {
            .burst => |b| {
                burst = b.at;
                break;
            },
            .none => {},
        }
    }
    try std.testing.expect(burst != null);
    try std.testing.expect(mathx.distXZ(burst.?, v3(0, 0, 4.0)) < 1.2);
    try std.testing.expect(mathx.distXZ(m.pos, mathx.zero3) > 2.5);
}

test "THE CLOUD POISONS, IT DOES NOT BURN: linger and the meter fills, step out and it decays" {
    var c = Cluster{ .model = undefined };
    c.spawnCloud(mathx.zero3);
    const inside = v3(0.4, 0, 0.2);
    const outside = v3(9, 0, 9);
    const P = combat.ailRow(.poison);
    var psn = combat.Status{};
    var broke = false;
    var t: f32 = 0;
    while (t < CLOUD_LIFE) : (t += 1.0 / 60.0) {
        for (&c.clouds) |*cl| cl.update(1.0 / 60.0);
        psn.add(P, c.spores(1.0 / 60.0, inside));
        _ = psn.tick(P, 1.0 / 60.0, 70);
        if (psn.active()) broke = true;
    }
    std.debug.print("  sporeling cloud: {d:.0}/s over {d:.1} s of cloud -> poison {s}\n", .{ SPORE_BUILD, CLOUD_LIFE, if (broke) "BROKE" else "held" });
    try std.testing.expect(broke);
    try std.testing.expectApproxEqAbs(@as(f32, 0), c.spores(1.0 / 60.0, outside), 1e-6);
    var k: u32 = 0;
    while (k < 60 * 5) : (k += 1) {
        for (&c.clouds) |*cl| cl.update(1.0 / 60.0);
    }
    try std.testing.expect(!c.fuming(inside));
    try std.testing.expectApproxEqAbs(@as(f32, 0), c.spores(1.0 / 60.0, inside), 1e-6);

    var pair = Cluster{ .model = undefined };
    var p2 = combat.Status{};
    pair.spawnCloud(mathx.zero3);
    t = 0;
    while (t < CLOUD_LIFE * 2.0) : (t += 1.0 / 60.0) {
        if (t > CLOUD_LIFE - 0.5 and !pair.clouds[1].live) pair.spawnCloud(mathx.zero3);
        for (&pair.clouds) |*cl| cl.update(1.0 / 60.0);
        p2.add(P, pair.spores(1.0 / 60.0, inside));
        _ = p2.tick(P, 1.0 / 60.0, 70);
    }
    try std.testing.expect(p2.active());
}

test "CLEAR EMPTIES THE FIELD — the members as well as the clouds" {
    var c = Cluster{ .model = undefined };
    c.shrooms[0] = Shroom.spawn(mathx.zero3, 0, 1.0, 0.3);
    c.n = 1;
    c.spawnCloud(mathx.zero3);
    try std.testing.expect(c.fuming(mathx.zero3));
    c.clear();
    try std.testing.expectEqual(@as(usize, 0), c.n);
    try std.testing.expect(!c.fuming(mathx.zero3));
}

test "A DEAD CLOUD'S LAST PUFFS STILL GO OUT — `drawFx` does not ask whether the cloud is live" {
    var c = Cluster{ .model = undefined };
    c.spawnCloud(mathx.zero3);
    var t: f32 = 0;
    while (t < CLOUD_LIFE + 0.05) : (t += 1.0 / 60.0) {
        for (&c.clouds) |*cl| cl.update(1.0 / 60.0);
    }
    try std.testing.expect(!c.fuming(mathx.zero3));
    t = 0;
    while (t < CLOUD_PUFF_MAX + 0.05) : (t += 1.0 / 60.0) {
        for (&c.clouds) |*cl| cl.update(1.0 / 60.0);
    }
    for (&c.clouds) |*cl| {
        for (cl.parts) |p| try std.testing.expect(p.life <= 0);
    }
}

test "a wandered sporeling hops HOME, not at a hero forty metres off" {
    var m = Shroom.spawn(mathx.zero3, 0, 1.0, 0.3);
    m.pos = v3(6, 0, 0);
    var fr: u32 = 0;
    while (fr < 60 * 10) : (fr += 1) _ = m.update(1.0 / 60.0, v3(0, 0, 40), 400, .{});
    try std.testing.expect(mathx.distXZ(m.pos, m.home) < HOME_R + 0.5);
}

test "hurt in the CLOUD's own coin: chaos barely touches it, fire is the answer" {
    var v = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS);
    const chaosBolt = combat.Hit{ .elem = combat.elems(.{ .chaos = 24 }) };
    _ = v.hit(chaosBolt);
    try std.testing.expect(v.hp > HP_MAX - 8.0);
    const fire = combat.Hit{ .dmg = 16, .elem = combat.elems(.{ .fire = 8 }) };
    var v2 = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS);
    var shots: u32 = 0;
    while (!v2.dead and shots < 9) : (shots += 1) _ = v2.hit(fire);
    try std.testing.expect(v2.dead);
}

test "sporeling lands exactly at its committed point at every scale and frame rate" {
    for ([_]f32{ 0.5, 1, 2 }) |size| {
        for ([_]f32{ 30, 60, 144 }) |fps| {
            for ([_]f32{ 1, 3.2, FLING_MAX - 0.01 }) |distance| {
                const target = v3(0, 2, distance);
                var body = Shroom.spawn(v3(0, 2, 0), 0, size, 0.3);
                body.debugFling(target);
                var bursts: usize = 0;
                for (0..@as(usize, @intFromFloat(fps * 2))) |_| {
                    const act = body.update(1 / fps, target, 400, .{});
                    if (act == .burst) {
                        bursts += 1;
                        try std.testing.expectApproxEqAbs(distance, body.pos.z, 0.0001);
                        try std.testing.expectApproxEqAbs(@as(f32, 2), body.pos.y, 0.0001);
                        try std.testing.expect(act.burst.hit != null);
                    }
                }
                try std.testing.expectEqual(@as(usize, 1), bursts);
            }
        }
    }
}

test "sporeling contact and poison respect height and an escaped landing" {
    for ([_]f32{ 0, 4 }) |height| {
        var body = Shroom.spawn(mathx.zero3, 0, 1, 0.3);
        const aimed = v3(0, 0, 4);
        body.debugFling(aimed);
        var burst = false;
        for (0..100) |frame| {
            const hero = if (frame < 40) aimed else v3(if (height == 0) @as(f32, 3) else 0, height, 4);
            const act = body.update(1.0 / 60.0, hero, 400, .{});
            if (act == .burst) {
                burst = true;
                try std.testing.expectApproxEqAbs(@as(f32, 4), body.pos.z, 0.0001);
                try std.testing.expectApproxEqAbs(@as(f32, 0), body.pos.x, 0.0001);
                try std.testing.expect(act.burst.hit == null);
            }
        }
        try std.testing.expect(burst);
    }
    var cloud = Cloud{ .live = true, .t = 0.8 };
    try std.testing.expect(cloud.covers(mathx.zero3));
    try std.testing.expect(!cloud.covers(v3(0, 4, 0)));
    try std.testing.expect(!cloud.covers(v3(0, -4, 0)));
}

test "sporeling midair interruption preserves height and falls without a landing attack" {
    for ([_]f32{ 30, 60, 144 }) |fps| {
        var body = Shroom.spawn(mathx.zero3, 0, 1, 0.3);
        const target = v3(0, 0, 4);
        body.debugFling(target);
        while (body.state != .fling or body.t < 0.20) _ = body.update(1 / fps, target, 400, .{});
        const lift = body.lift;
        const center = body.centerWorld();
        body.stagger(true);
        body.pose();
        try std.testing.expectApproxEqAbs(lift, body.lift, 0.0001);
        try std.testing.expect(mathx.lenV(mathx.subV(center, body.centerWorld())) < 0.0001);
        _ = body.update(1 / fps, target, 400, .{});
        try std.testing.expect(body.lift > lift - 0.25);
        var fallen = false;
        for (0..@as(usize, @intFromFloat(fps))) |_| {
            try std.testing.expect(body.update(1 / fps, target, 400, .{}) == .none);
            if (body.lift <= 0) {
                fallen = true;
                break;
            }
        }
        try std.testing.expect(fallen);
    }
}

test "sporeling recoil rebounds and its posed body clears the floor through trip and death" {
    for ([_]f32{ 0.5, 1, 2 }) |size| {
        for (0..3) |mode| {
            var body = Shroom.spawn(mathx.zero3, 0, size, 0.3);
            switch (mode) {
                0 => body.debugTrip(v3(0, 0, 3)),
                1 => body.stagger(true),
                else => body.debugKill(),
            }
            var back: f32 = 0;
            var rebound: f32 = 0;
            for (0..180) |_| {
                _ = body.update(1.0 / 60.0, v3(0, 0, 90), 400, .{});
                if (body.fade > 0.01) break;
                const low = body.lowest() - body.pos.y - body.lift;
                if (low < -0.011) std.debug.print("\n sporeling floor: mode {d}, x{d:.1}, {s} {d:.3}s, low {d:.4}\n", .{ mode, size, @tagName(body.state), body.t, low });
                try std.testing.expect(low >= -0.011);
                if (mode == 1) {
                    back = @min(back, body.posed[1]);
                    rebound = @max(rebound, body.posed[1]);
                }
            }
            if (mode == 1) {
                try std.testing.expect(back < -25);
                try std.testing.expect(rebound > 3);
            }
        }
    }
}

test "sporeling interrupted landing cancels both blow and fresh cloud" {
    var body = Shroom.spawn(mathx.zero3, 0, 1, 0.3);
    const target = v3(0, 0, 3);
    body.debugFling(target);
    for (0..120) |_| {
        var probe = body;
        if (probe.update(1.0 / 60.0, target, 400, .{}) == .burst) {
            const at = probe.centerWorld();
            const act = body.update(1.0 / 60.0, target, 400, foe.shaftThrough(at, .{ .dmg = 1, .stance = 100 }));
            try std.testing.expect(body.staggered());
            try std.testing.expect(act == .none);
            return;
        }
        body = probe;
    }
    return error.TestUnexpectedResult;
}
