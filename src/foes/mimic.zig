const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const anim = @import("../core/anim.zig");
const combat = @import("../play/combat.zig");
const heromod = @import("../play/hero.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");
const village = @import("../props/propvillage.zig");
const chestmod = @import("../play/chest.zig");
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
const approach = mathx.approach;

const ROOT = 0;
const HIP_FL = 1;
const KNEE_FL = 2;
const HIP_FR = 3;
const KNEE_FR = 4;
const HIP_BL = 5;
const KNEE_BL = 6;
const HIP_BR = 7;
const KNEE_BR = 8;
const NECK0 = 9;
const NECK1 = 10;
const NECK2 = 11;
const NECK3 = 12;
const HEAD = 13;
const LID = 14;
const FANGS = 15;
const LIDFANGS = 16;
const FOOT0 = 17;
const N = FOOT0 + LEGS.len;

const LEGS = [4]struct { hip: usize, knee: usize, side: f32, fore: f32 }{
    .{ .hip = HIP_FL, .knee = KNEE_FL, .side = 1.0, .fore = 1.0 },
    .{ .hip = HIP_FR, .knee = KNEE_FR, .side = -1.0, .fore = 1.0 },
    .{ .hip = HIP_BL, .knee = KNEE_BL, .side = 1.0, .fore = -1.0 },
    .{ .hip = HIP_BR, .knee = KNEE_BR, .side = -1.0, .fore = -1.0 },
};

const ROOT_Y: f32 = 0.56;
const LEG_X: f32 = 0.30;
const LEG_Z: f32 = 0.28;
const KNEE_Y: f32 = 0.25;
const THIGH: f32 = 0.29;
const SHIN: f32 = 0.285;
const TOE_Y: f32 = 0.034;
const NECK_STEP: f32 = 0.32;
/// Where the chest's base sits off the last vertebra: the neck comes up UNDER it.
const HEAD_LIFT: f32 = 0.30;

const REST = blk: {
    var r: [N]rl.Vector3 = undefined;
    r[ROOT] = v3(0, ROOT_Y, 0);
    r[HIP_FL] = v3(LEG_X, ROOT_Y - 0.06, LEG_Z);
    r[KNEE_FL] = v3(LEG_X + 0.04, KNEE_Y, LEG_Z + 0.02);
    r[HIP_FR] = v3(-LEG_X, ROOT_Y - 0.06, LEG_Z);
    r[KNEE_FR] = v3(-LEG_X - 0.04, KNEE_Y, LEG_Z + 0.02);
    r[HIP_BL] = v3(LEG_X, ROOT_Y - 0.06, -LEG_Z);
    r[KNEE_BL] = v3(LEG_X + 0.04, KNEE_Y, -LEG_Z - 0.02);
    r[HIP_BR] = v3(-LEG_X, ROOT_Y - 0.06, -LEG_Z);
    r[KNEE_BR] = v3(-LEG_X - 0.04, KNEE_Y, -LEG_Z - 0.02);
    r[NECK0] = v3(0, ROOT_Y + 0.14, 0.10);
    r[NECK1] = v3(0, r[NECK0].y + NECK_STEP, 0.18);
    r[NECK2] = v3(0, r[NECK1].y + NECK_STEP, 0.24);
    r[NECK3] = v3(0, r[NECK2].y + NECK_STEP, 0.28);
    r[HEAD] = v3(0, r[NECK3].y + HEAD_LIFT, 0.30);
    r[LID] = v3(r[HEAD].x, r[HEAD].y + village.CHEST_HINGE_Y, r[HEAD].z + village.CHEST_HINGE_Z);
    r[FANGS] = v3(r[HEAD].x, r[HEAD].y + village.CHEST_HINGE_Y, r[HEAD].z);
    r[LIDFANGS] = r[LID];
    for (LEGS, 0..) |leg, i| r[FOOT0 + i] = v3(leg.side * (LEG_X + 0.088), TOE_Y, leg.fore * LEG_Z);
    break :blk r;
};

const BONE = archermod.BONE;
const BONE_DK = archermod.BONE_DK;
const BONE_LT = archermod.BONE_LT;
const TOOTH = rgba(178, 168, 140, 255);
const TOOTH_DK = rgba(128, 118, 92, 255);
const GUM = rgba(58, 22, 26, 255);
/// The blue in the seam, emissive like the real chest's gold (`propvillage.CHEST_GLOW_EMISSIVE`): alpha is inverse emissive in this shader.
const GLOW = rgba(92, 148, 255, 26);
const GLOW_HOT = rgba(168, 204, 255, 26);
const CHIP_SPRAY = archermod.boneChips(1.05);

pub var AGGRO_R: f32 = 14.0;
const HOME_R: f32 = 2.0;
const TURN_RATE: f32 = 3.0;
const WALK_SPEED: f32 = 1.5;
const CHASE_SPEED: f32 = 2.3;
const ACCEL: f32 = 5.0;
const BODY_R: f32 = 0.55;
const HEAD_R: f32 = 0.62;
const BODY_HURT_R: f32 = 0.55;
pub var SOULS: u32 = 480;

const HP_MAX: f32 = 210.0;
const POISE_MAX: f32 = 22.0;
const STANCE_MAX: f32 = 60.0;
const RESISTS = combat.resists(.{ .fire = -20, .cold = 30, .lightning = -30, .chaos = 40 });

pub var BITE_HIT = combat.Hit{ .dmg = 30, .poise = 40, .stance = 16 };
pub var SWING_HIT = combat.Hit{ .dmg = 22, .poise = 34, .stance = 12 };

pub const RISE_DUR: f32 = 0.90;
const BITE_WIND: f32 = 0.50;
const BITE_STRIKE: f32 = 0.22;
const BITE_RECOVER: f32 = 0.70;
const BITE_CD: f32 = 2.2;
const BITE_LUNGE: f32 = 1.0;
/// Share of the wind gone before the body starts forward; the lunge is spread over the rest of it and the strike.
const BITE_LUNGE_FROM: f32 = 0.6;
const BITE_R: f32 = 2.3;
const BITE_FRONT_DOT: f32 = 0.50;
const BITE_IMPACT_K: f32 = 0.45;

const SWING_WIND: f32 = 0.55;
const SWING_DUR: f32 = 0.55;
const SWING_RECOVER: f32 = 0.60;
const SWING_CD: f32 = 3.2;
const SWING_R: f32 = 2.5;
/// Degrees off her facing past which the head goes ROUND rather than out — the bite cannot be brought to a man on the flank.
const SWING_BEARING: f32 = 55.0;
/// The head passes the man once; this is the half-width of the sweep's bill about its own bearing.
const SWING_SLOT: f32 = 32.0;
const SWEEP_ARC: f32 = 200;
const CHEEK_X: f32 = village.CHEST_HALF_X - 0.059;
const CHEEK_Z: f32 = 0.061;

fn cheekBase(side: f32) rl.Vector3 {
    return v3(side * CHEEK_X, village.CHEST_HINGE_Y - 0.051, CHEEK_Z);
}

fn cheekTop(side: f32) rl.Vector3 {
    return v3(side * CHEEK_X, 0.019, CHEEK_Z - village.CHEST_HINGE_Z);
}

const DEATH_DUR: f32 = 1.35;
const DISS_DUR: f32 = 1.0;
const SHOVE_DECAY: f32 = 7.0;
const GAIT_RATE: f32 = 1.9;

comptime {
    std.debug.assert(BITE_WIND >= foe.TELL_MIN and SWING_WIND >= foe.TELL_MIN);
    std.debug.assert(BITE_CD > BITE_WIND + BITE_STRIKE + BITE_RECOVER);
    std.debug.assert(SWING_CD > SWING_WIND + SWING_DUR + SWING_RECOVER);
    std.debug.assert(SWING_R > BITE_R * 0.8);
    std.debug.assert(chestmod.REACH > BODY_R + foe.HERO_R); // …or the prompt never comes up against the box's own footprint
}

const NPART = 72;
const CHIP_LIGHT = 9;
const CHIP_HEAVY = 15;
const CHIP_DEATH = 20;
const CHIP_RISE = 14;
comptime {
    std.debug.assert(NPART >= foe.hitParts(CHIP_HEAVY) + foe.hitParts(CHIP_DEATH) + foe.WOUND_PARTS);
}

const State = enum { chest, rise, idle, walk, bite, swing, stunlight, stunheavy, dead };

const Choice = enum { bite, swing, close, hold };
fn classify(dist: f32, bearingDeg: f32, biteR: f32, swingR: f32, biteReady: bool, swingReady: bool) Choice {
    if (dist > AGGRO_R) return .hold;
    if (dist <= swingR and swingReady and (@abs(bearingDeg) > SWING_BEARING or !biteReady)) return .swing;
    if (dist <= biteR and biteReady and @abs(bearingDeg) <= SWING_BEARING) return .bite;
    return .close;
}

pub const Model = struct {
    bone: [N]rl.Mesh,
    cheek: rl.Mesh,
    chest: rl.Model,
    lid: rl.Model,
    glow: rl.Model,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        // A slot nothing draws still holds a mesh: `gfx.uploadAll` walks every one.
        var bone = [_]rl.Mesh{std.mem.zeroes(rl.Mesh)} ** N;
        bone[ROOT] = pelvisMesh();
        inline for (LEGS, 0..) |L, i| {
            bone[L.hip] = thighMesh();
            bone[L.knee] = shinMesh();
            bone[FOOT0 + i] = toeMesh(L.side, L.fore);
        }
        bone[NECK0] = vertebraMesh(0);
        bone[NECK1] = vertebraMesh(1);
        bone[NECK2] = vertebraMesh(2);
        bone[NECK3] = vertebraMesh(3);
        bone[HEAD] = throatMesh();
        bone[FANGS] = fangsMesh(1.0);
        bone[LIDFANGS] = fangsMesh(-1.0);
        return .{ .bone = bone, .cheek = cheekMesh(), .chest = village.chestMesh(shader), .lid = village.chestLidMesh(shader), .glow = glowMesh(shader), .mat = gfx.material(shader, "bone mimic") };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
        self.chest.materials[0].shader = sh;
        self.lid.materials[0].shader = sh;
        self.glow.materials[0].shader = sh;
    }
    pub fn draw(self: *const Model, m: *const Mimic) void {
        rl.drawMesh(self.chest.meshes[0], self.chest.materials[0], m.xf[HEAD]);
        rl.drawMesh(self.lid.meshes[0], self.lid.materials[0], m.xf[LID]);
        if (m.rise <= 0.001) return;
        for (m.cheeks) |xf| rl.drawMesh(self.cheek, self.mat, xf);
        for (0..N) |i| {
            if (i == LID) continue;
            rl.drawMesh(self.bone[i], self.mat, m.xf[i]);
        }
    }
};

pub const Mimic = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    parry: foe.Parry = .{},

    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,

    state: State = .chest,
    t: f32 = 0,
    elapsed: f32 = 0,
    biteCd: f32 = 0,
    swingCd: f32 = 0,
    /// 0 IS THE CHEST AND 1 IS THE CREATURE, and every dial on the wake is a share of it.
    rise: f32 = 0,
    justWoke: bool = false,
    snapped: bool = false,
    swept: bool = false,
    speed: f32 = 0,
    speedS: f32 = 0,
    phase: f32 = 0,
    moving: f32 = 0,
    swingDir: f32 = 1,
    neckPitch: anim.Spring = .{},
    neckTurn: anim.Spring = .{},
    cheeks: [2]rl.Matrix = undefined,
    lid: f32 = 0,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    heroLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    heroHit: ?combat.Hit = null,
    justDied: bool = false,
    parried: bool = false,
    fade: f32 = 0,
    gone: bool = false,

    parts: [NPART]foe.Particle = [_]foe.Particle{.{}} ** NPART,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    aiRng: mathx.Rng = mathx.Rng.init(2),

    xf: [N]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = REST,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Mimic {
        var m = Mimic{ .pos = home, .home = home, .facing = faceYaw, .scale = scale, .seed = seed };
        m.fxRng = foe.fxStream(seed, 70123.0, 0x1C);
        m.aiRng = foe.fxStream(seed, 24601.0, 0x1D);
        m.pose();
        return m;
    }

    pub fn kind(_: *const Mimic) wf.FoeKind {
        return .bone_mimic;
    }
    pub fn lockPoint(self: *const Mimic) rl.Vector3 {
        return foe.markOn(self.xf[HEAD], v3(0, village.CHEST_HINGE_Y * 0.7, 0));
    }
    pub fn headWorld(self: *const Mimic) rl.Vector3 {
        return foe.markOn(self.xf[HEAD], v3(0, village.CHEST_HINGE_Y * 0.6, 0));
    }
    pub fn centerWorld(self: *const Mimic) rl.Vector3 {
        return foe.markOn(self.xf[ROOT], mathx.zero3);
    }
    pub fn topWorld(self: *const Mimic) rl.Vector3 {
        return foe.markOn(self.xf[HEAD], v3(0, village.CHEST_TOP, 0));
    }
    pub fn hurtRadius(self: *const Mimic) f32 {
        return BODY_HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Mimic) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Mimic) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Mimic) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Mimic) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn airborne(_: *const Mimic) bool {
        return false;
    }
    pub fn flashFrac(self: *const Mimic) f32 {
        return foe.flashFrac(self.flash);
    }
    /// ASLEEP IT IS A CHEST: no lock, no aim, nothing thrown converges on it. It still stands in your way like a box does.
    pub fn hidden(self: *const Mimic) bool {
        return self.state == .chest;
    }
    pub fn asleep(self: *const Mimic) bool {
        return self.state == .chest;
    }
    pub fn glowAmt(self: *const Mimic) f32 {
        if (foe.offField(self)) return 0;
        if (self.state == .dead) return mathx.maxF(0, 1.0 - self.t / (DEATH_DUR * 0.5));
        if (self.state == .chest) return 0.75 + 0.10 * mathx.sinf(self.elapsed * 1.6 + self.seed * 6.28);
        return 0.85 + 0.15 * mathx.sinf(self.elapsed * 7.0) + 0.6 * self.lid;
    }

    pub fn navWant(self: *const Mimic, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle and self.state != .walk) return null;
        return foe.navChase(self, hero, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Mimic, at: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, at, TURN_RATE, dt);
    }
    fn bearingTo(self: *const Mimic, hero: rl.Vector3) f32 {
        return foe.bearingDeg(self.pos, self.facing, hero);
    }

    pub fn canWake(self: *const Mimic) bool {
        return self.asleep() and foe.present(self);
    }

    /// The man tried to open it, or hit it. `justWoke` stays up until `game` plays the beat: Y and an arrow both wake it outside `update`.
    pub fn wake(self: *Mimic) void {
        if (!self.canWake()) return;
        self.justWoke = true;
        self.leash.provoke();
        self.chips(foe.markOn(self.xf[HEAD], v3(0, 0.1, 0)), v3(0, 1, 0), CHIP_RISE, 2.6);
        self.enter(.rise);
    }

    fn toImpact(self: *const Mimic) ?f32 {
        if (self.state != .bite) return null;
        return BITE_WIND + BITE_STRIKE * BITE_IMPACT_K - self.t;
    }
    fn parryable(self: *const Mimic) ?f32 {
        _ = foe.parryOpen(self, self.toImpact()) orelse return null;
        return foe.hurtReach(BITE_R, self.scale) + BITE_LUNGE * self.scale;
    }
    fn takeParry(self: *Mimic) void {
        const reach = self.parryable() orelse self.parry.reach() orelse return;
        if (!foe.caught(self, reach, self.toImpact(), null)) return;
        self.biteCd = BITE_CD;
        self.chips(self.headWorld(), mathx.dirXZ(self.pos, self.parry.at), 10, 3.0);
        self.enterStun(if (foe.parryBroke(self)) .stunheavy else .stunlight);
    }

    pub fn update(self: *Mimic, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        self.heroHit = null;
        self.snapped = false;
        self.swept = false;
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.justDied = false;
        self.parried = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer grip.hold(&self.pos);
        self.t += dt;
        self.elapsed += dt;
        self.vit.tick(dt);
        foe.fadeFlash(&self.flash, dt);
        self.biteCd = mathx.maxF(0, self.biteCd - dt);
        self.swingCd = mathx.maxF(0, self.swingCd - dt);
        if (self.state != .chest) foe.tickLeash(&self.leash, dt, self.pos, foe.tetherFor(self), hero, AGGRO_R);
        foe.tickParticles(&self.parts, dt, self.pos.y);
        foe.applyShove(&self.pos, &self.shove, SHOVE_DECAY, bounds, dt);

        var moved: f32 = 0;
        switch (self.state) {
            .chest => {
                self.speed = 0;
                self.rise = 0;
                self.lid = 0;
                                // AN ORDERED ONE IS AWAKE FROM THE FIRST FRAME (the owlbear's rule): a box cannot walk a route, and `ai=` on it used to be swallowed by the sleep.
                if (self.post.idles()) {
                    self.rise = 1.0;
                    self.enter(.idle);
                }
            },
            .rise => {
                self.speed = 0;
                self.rise = mathx.smoothstep(0, 1, mathx.clampF(self.t / RISE_DUR, 0, 1));
                self.lid = mathx.smoothstep(0.2, 0.9, self.rise) * 0.8;
                if (self.rise > 0.5) self.faceToward(hero, dt);
                if (self.t >= RISE_DUR) {
                    self.rise = 1;
                    self.enter(.idle);
                }
            },
            .dead => {
                self.speed = 0;
                self.lid = approach(self.lid, 0.9, dt * 3.0);
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, archermod.DISSOLVE);
            },
            .stunlight, .stunheavy => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                self.lid = approach(self.lid, 0.25, dt * 4.0);
                if (foe.stunOver(self, self.state == .stunheavy)) self.enter(.idle);
            },
            .bite => {
                if (self.t < BITE_WIND) self.faceToward(hero, dt);
                self.speed = 0;
                self.lid = self.gapeAmt();
                const span = BITE_WIND * (1.0 - BITE_LUNGE_FROM) + BITE_STRIKE;
                const lunge = mathx.sliceIn(self.t, dt, BITE_WIND * BITE_LUNGE_FROM, BITE_WIND + BITE_STRIKE);
                if (lunge > 0) {
                    const step = BITE_LUNGE * self.scale * (lunge / span);
                    mathx.stepXZ(&self.pos, mathx.headingDir(self.facing), step, bounds);
                    moved = step;
                }
                if (self.t >= BITE_WIND + BITE_STRIKE * BITE_IMPACT_K and self.t < BITE_WIND + BITE_STRIKE) self.tryBite(hero);
                if (self.t >= BITE_WIND + BITE_STRIKE + BITE_RECOVER) {
                    self.heroLatch = false;
                    self.enter(.idle);
                }
            },
            .swing => {
                self.speed = 0;
                self.lid = 0.35 + 0.25 * mathx.maxF(0, self.swingAmt());
                if (self.t >= SWING_WIND and self.t < SWING_WIND + SWING_DUR) self.trySweep(hero);
                if (self.t >= SWING_WIND + SWING_DUR + SWING_RECOVER) {
                    self.heroLatch = false;
                    self.enter(.idle);
                }
            },
            .idle, .walk => {
                self.lid = approach(self.lid, 0.12 + 0.06 * mathx.sinf(self.elapsed * 2.2), dt * 3.0);
                const sensed = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
                const bearing = self.bearingTo(hero);
                switch (classify(sensed, bearing, self.biteReach(), self.swingReach(), self.biteCd <= 0, self.swingCd <= 0)) {
                    .bite => {
                        self.speed = 0;
                        self.heroLatch = false;
                        self.biteCd = BITE_CD * self.aiRng.range(0.85, 1.25);
                        self.enter(.bite);
                    },
                    .swing => {
                        self.speed = 0;
                        self.heroLatch = false;
                        self.swingDir = if (bearing >= 0) 1.0 else -1.0;
                        self.swingCd = SWING_CD * self.aiRng.range(0.85, 1.2);
                        self.enter(.swing);
                    },
                    .close => {
                        self.faceToward(self.nav.aim(self.pos, hero), dt);
                        const stop = foe.hurtReach(BITE_R, self.scale) * 0.75 + foe.HERO_R;
                        if (mathx.distXZ(self.pos, hero) > stop) {
                            self.speed = approach(self.speed, CHASE_SPEED, ACCEL * dt);
                            moved = foe.strideBy(self, dt, bounds);
                            self.state = .walk;
                        } else {
                            self.speed = approach(self.speed, 0, ACCEL * dt);
                            self.state = .idle;
                        }
                    },
                    .hold => {
                        if (foe.postWant(self, dt, sensed, AGGRO_R)) |go| {
                            self.faceToward(self.nav.aim(self.pos, go), dt);
                            self.speed = approach(self.speed, WALK_SPEED, ACCEL * dt);
                            moved = foe.strideBy(self, dt, bounds);
                            self.state = .walk;
                        } else if (mathx.distXZ(self.pos, foe.homeFor(self)) > HOME_R) {
                            self.faceToward(self.nav.aim(self.pos, foe.tetherFor(self)), dt);
                            self.speed = approach(self.speed, WALK_SPEED, ACCEL * dt);
                            moved = foe.strideBy(self, dt, bounds);
                            self.state = .walk;
                        } else {
                            self.speed = approach(self.speed, 0, ACCEL * dt);
                            self.state = .idle;
                        }
                    },
                }
            },
        }

        self.speedS = approach(self.speedS, self.speed, 6.0 * dt);
        self.moving = approach(self.moving, if (moved > 0) 1.0 else 0.0, 5.0 * dt);
        if (moved > 0) self.phase = self.phase + moved * GAIT_RATE / self.scale;
        self.takeParry();
        self.turnNeck(dt);
        self.pose();
        self.tryHit(blade);
        return self.heroHit;
    }

    fn biteReach(self: *const Mimic) f32 {
        return foe.hurtReach(BITE_R, self.scale) + BITE_LUNGE * self.scale * 0.6;
    }
    fn swingReach(self: *const Mimic) f32 {
        return foe.hurtReach(SWING_R, self.scale);
    }

    fn tryBite(self: *Mimic, hero: rl.Vector3) void {
        if (!foe.billFront(self, hero, foe.hurtReach(BITE_R, self.scale), BITE_FRONT_DOT, BITE_HIT)) return;
        self.snapped = true;
    }

    /// The head goes ROUND: one full turn of the sweep over `SWING_DUR`, and it bills the man once as it passes his bearing.
    fn trySweep(self: *Mimic, hero: rl.Vector3) void {
        if (self.heroLatch or foe.acrossDrop(self.pos, hero)) return;
        if (mathx.distXZ(self.pos, hero) > foe.hurtReach(SWING_R, self.scale)) return;
        const sweep = self.sweepBearing();
        const bearing = self.bearingTo(hero);
        if (@abs(mathx.degrees(mathx.wrapPi(mathx.radians(sweep - bearing)))) > SWING_SLOT) return;
        foe.bill(self, SWING_HIT);
        self.swept = true;
    }

    /// Degrees off her facing the head is at through the swing: starts behind her on the side he is NOT on, comes round the front and on past.
    fn sweepBearing(self: *const Mimic) f32 {
        const u = mathx.clampF((self.t - SWING_WIND) / SWING_DUR, 0, 1);
        return self.swingDir * SWEEP_ARC * (2 * foe.swingCurve(u) - 1);
    }

    fn turnNeck(self: *Mimic, dt: f32) void {
        if (self.state != .swing) {
            _ = self.neckTurn.step(0, 196, 0.79, dt);
            _ = self.neckPitch.step(0, 256, 0.65, dt);
            return;
        }
        const release = SWING_WIND + SWING_DUR;
        const extension = anim.keyAt(&.{
            .{ .t = 0, .v = 0 },
            .{ .t = SWING_WIND * 0.28, .v = -9, .ease = .decel },
            .{ .t = SWING_WIND * 0.9, .v = 57, .ease = .accel },
            .{ .t = SWING_WIND, .v = 57, .ease = .hold },
            .{ .t = release, .v = 60, .ease = .decel },
            .{ .t = release + 0.4 * SWING_RECOVER, .v = -5, .ease = .decel },
            .{ .t = release + SWING_RECOVER, .v = 0 },
        }, self.t);
        _ = self.neckPitch.step(extension, 720, 0.68, dt);
        if (self.t < SWING_WIND) {
            const u = mathx.smoothstep(0, SWING_WIND * 0.86, self.t);
            self.neckTurn.set(-self.swingDir * SWEEP_ARC * u);
        } else if (self.t < release) {
            self.neckTurn.set(self.sweepBearing());
        } else {
            const u = mathx.smoothstep(0, 0.78 * SWING_RECOVER, self.t - release);
            self.neckTurn.set(self.swingDir * (SWEEP_ARC - 360) * (1 - u));
        }
    }

    pub fn tryHit(self: *Mimic, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const poiseWas = self.vit.poise;
        const s = foe.reachedPart(self, &self.vit, blade, .{ .center = self.headWorld(), .r = HEAD_R * self.scale }) orelse
            foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, .{ .light = 0.5, .heavy = 1.1 });
        self.chips(s.contact, s.dir, if (heavy) CHIP_HEAVY else CHIP_LIGHT, if (heavy) 3.0 else 2.0);
        if (self.state == .chest) self.wake();
        switch (s.reaction) {
            .death => {
                self.chips(s.contact, s.dir, CHIP_DEATH, 2.8);
                self.enterDeath();
            },
            .heavy => if (self.state == .rise) self.vit.refuseFlinch(poiseWas) else self.enterStun(.stunheavy),
            .light => if (self.state == .rise) self.vit.refuseFlinch(poiseWas) else self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn chips(self: *Mimic, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32) void {
        foe.ownSpray(self, at, dir, n, spd, self.scale, CHIP_SPRAY);
    }

    fn enter(self: *Mimic, s: State) void {
        self.state = s;
        self.t = 0;
    }
    fn enterStun(self: *Mimic, s: State) void {
        self.heroLatch = false;
        self.enter(s);
    }
    fn enterDeath(self: *Mimic) void {
        if (self.state == .dead) return;
        self.heroLatch = false;
        self.rise = mathx.maxF(self.rise, 0.001);
        self.enter(.dead);
        self.justDied = true;
    }
    pub fn stagger(self: *Mimic, heavy: bool) void {
        if (self.state == .dead or self.state == .chest or self.state == .rise) return;
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugKill(self: *Mimic) void {
        self.enterDeath();
    }
    pub fn debugWake(self: *Mimic) void {
        self.wake();
        self.rise = 1;
        self.enter(.idle);
        self.pose();
    }
    pub fn debugBite(self: *Mimic) void {
        self.heroLatch = false;
        self.biteCd = BITE_CD;
        self.enter(.bite);
    }
    pub fn debugSwing(self: *Mimic, dir: f32) void {
        self.heroLatch = false;
        self.swingDir = dir;
        self.swingCd = SWING_CD;
        self.enter(.swing);
    }
    pub fn stageGather(self: *Mimic, u: f32) void {
        self.rise = 1;
        self.state = .bite;
        self.t = mathx.clampF(u, 0, 1) * BITE_WIND;
        self.lid = self.gapeAmt();
        self.pose();
    }

    /// -1 reared back, 0 rest, +1 driven down and out: the bite's one clock, and the lid reads off it.
    fn biteAmt(self: *const Mimic) f32 {
        if (self.state != .bite) return 0;
        return foe.strokeAmt(self.t, BITE_WIND, 0.85, BITE_STRIKE, BITE_RECOVER, 0.7);
    }
    fn gapeAmt(self: *const Mimic) f32 {
        if (self.state != .bite) return 0;
        if (self.t < BITE_WIND) return 0.15 + 0.85 * mathx.smoothstep(0, BITE_WIND * 0.8, self.t);
        const s = self.t - BITE_WIND;
        if (s < BITE_STRIKE) return 1.0 - foe.swingCurve(s / BITE_STRIKE);
        return 0.15 * mathx.smoothstep(BITE_STRIKE, BITE_STRIKE + 0.3, s);
    }
    /// -1 coiled back the other way, +1 swung through.
    fn swingAmt(self: *const Mimic) f32 {
        if (self.state != .swing) return 0;
        return foe.strokeAmt(self.t, SWING_WIND, 0.85, SWING_DUR, SWING_RECOVER, 0.8);
    }
    fn stunAmount(self: *const Mimic) f32 {
        return foe.stunShape(self, foe.stunCurve);
    }

    pub fn drawFx(self: *const Mimic) void {
        foe.drawParticles(&self.parts);
    }
    pub fn draw(self: *const Mimic, model: *const Model) void {
        model.draw(self);
    }

    pub fn pose(self: *Mimic) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(0.3, self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const up = self.rise;
        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.5);
        const stun = self.stunAmount();
        const bite = self.biteAmt();
        const m = self.moving * (1.0 - dk);
        const bob = 0.02 * mathx.sinf(self.phase * 2.0 * std.math.tau) * m;
        const breathe = mathx.sinf(self.elapsed * 1.3 + self.seed * 6.28) * 0.008 * up;

        var wx: [N]rl.Matrix = undefined;
        const rootY = lerpF(0.0, ROOT_Y, up) * (1.0 - 0.7 * dk) + bob + breathe;
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = 4.0 * mathx.sinf(self.phase * std.math.tau) * m + 26.0 * dk,
            .pitch = -6.0 * stun + 14.0 * dk,
            .pelvY = rootY,
            .lift = sink,
        }, facingDeg, self.pos);

        const base = mul3(scaleM(fs, fs, fs), ry(facingDeg), heromod.rootAt(self.pos));
        for (LEGS, 0..) |leg, i| {
            const pairPhase = if (i == 0 or i == 3) self.phase else self.phase + 0.5;
            const step = mathx.scaleV(foe.strideOffset(pairPhase, 1 / GAIT_RATE, 0.091), m);
            const hip = foe.markOn(wx[ROOT], mathx.subV(self.rest[leg.hip], self.rest[ROOT]));
            const target = mathx.addV(self.rest[FOOT0 + i], step);
            const fold = (1 - up) + 0.54 * dk;
            const toe = foe.markOn(base, v3(target.x + leg.side * fold * 0.22, target.y, target.z + leg.fore * fold * 0.12));
            const pole = mathx.subV(foe.markOn(base, v3(leg.side, 0.3, leg.fore * 0.45)), self.pos);
            const solved = mathx.twoBone(hip, toe, THIGH * fs, SHIN * fs, pole);
            const down = v3(0, -1, 0);
            wx[leg.hip] = foe.alongBone(base, down, mathx.subV(solved.joint, hip), hip);
            wx[leg.knee] = foe.alongBone(base, down, mathx.subV(solved.end, solved.joint), solved.joint);
            wx[FOOT0 + i] = mul3(scaleM(fs, fs, fs), ry(facingDeg), heromod.rootAt(solved.end));
        }

        const rear = mathx.maxF(0, -bite);
        const drive = mathx.maxF(0, bite);
        const pitch = -26.0 * rear + 34.0 * drive - 18.0 * stun + 40.0 * dk;
        const reach = self.neckPitch.v;
        const idleSway = mathx.sinf(self.elapsed * 0.9 + self.seed * 3.0) * 5.0 * up * (1.0 - dk);
        const grow = up;
        inline for (.{ NECK0, NECK1, NECK2, NECK3 }, 0..) |b, i| {
            const share: f32 = @floatFromInt(i + 1);
            const parent: usize = if (i == 0) ROOT else b - 1;
            const off = mathx.scaleV(mathx.subV(self.rest[b], self.rest[parent]), grow);
            const arc = reach * ([_]f32{ 0.68, 0.32, 0.16, -0.19 })[i];
            const rot = mul3(rx(arc + pitch * 0.28 + 10.0 * drive * share * 0.25 - 4.0 * rear), ry((if (i == 0) self.neckTurn.v else 0) + idleSway * 0.3), rz(mathx.sinf(self.elapsed * 1.7 + share) * 1.5 * up));
            wx[b] = mul(mul(rot, tr(off.x, off.y, off.z)), wx[parent]);
        }
        {
            const off = mathx.scaleV(mathx.subV(self.rest[HEAD], self.rest[NECK3]), grow);
            const headRot = mul(rx(pitch * 0.4 - 0.41 * reach), rz(7 * art.glance(self.elapsed * 0.9, self.seed) * up * (1 - dk)));
            wx[HEAD] = mul(mul(headRot, tr(off.x, off.y, off.z)), wx[NECK3]);
        }
                // THE CHEST ON THE GROUND IS EXACTLY THE PROP: the box's own frame, on the ground, facing the way it was posted.
        if (up <= 0.001 and !dead) {
            wx[HEAD] = mul(scaleM(fs, fs, fs), mul(ry(facingDeg), heromod.rootAt(self.pos)));
        }
        const open = mathx.clampF(self.lid, 0, 1);
        heromod.setJoint(&wx, &self.rest, LID, HEAD, rx(-chestmod.OPEN_DEG * 0.75 * open));
        const teeth = mathx.smoothstep(0.15, 0.85, up) * (0.34 + 0.66 * mathx.smoothstep(0.04, 0.47, open));
        wx[FANGS] = mul(mul(scaleM(1.0, teeth, 1.0), tr(0, village.CHEST_HINGE_Y, 0)), wx[HEAD]);
        wx[LIDFANGS] = mul(scaleM(1.0, teeth, 1.0), wx[LID]);
        for (&self.cheeks, [_]f32{ -1, 1 }) |*cheek, side| {
            const baseAt = foe.markOn(wx[HEAD], cheekBase(side));
            const top = foe.markOn(wx[LID], cheekTop(side));
            const axis = mathx.subV(top, baseAt);
            const thick = lerpF(1, 0.58, open);
            cheek.* = mul(scaleM(thick, mathx.lenV(axis) / fs, thick), foe.alongBone(wx[HEAD], v3(0, 1, 0), axis, baseAt));
        }
        if (up < 1) {
            for (NECK0..HEAD) |b| wx[b] = mul(scaleM(1, up, up), wx[b]);
        }
        self.xf = wx;
    }
};

const CAP_N = wf.MAX_PER_KIND;

pub const Hoard = struct {
    model: Model,
    band: [CAP_N]Mimic = undefined,
    n: usize = 0,
        /// The SLEEPING one inside `chest.REACH` of the man, if any — what the prompt asks about and what Y wakes.
    near: ?usize = null,

    pub fn init(shader: rl.Shader) Hoard {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Hoard) []Mimic {
        return self.band[0..self.n];
    }
    pub fn liveConst(self: *const Hoard) []const Mimic {
        return self.band[0..self.n];
    }
    pub fn reset(self: *Hoard, m: *const wf.Map) void {
        self.near = null;
        foe.resetGroup(Mimic, &self.band, &self.n, m, .bone_mimic);
    }
    pub fn clear(self: *Hoard) void {
        self.n = 0;
        self.near = null;
    }
    pub fn setShader(self: *Hoard, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Hoard, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Hoard) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn update(self: *Hoard, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        const blow = foe.groupBlow(self.live(), dt, hero, bounds, blade);
        var nearest = mathx.Nearest.within(chestmod.REACH);
        for (self.live(), 0..) |*m, i| {
            if (m.canWake()) nearest.offer(i, m.pos, hero);
        }
        self.near = nearest.best;
        return blow;
    }
    /// Y on the box: it comes up. True if there was one to wake.
    pub fn wakeNear(self: *Hoard) bool {
        const i = self.near orelse return false;
        self.near = null;
        if (!self.band[i].canWake()) return false;
        self.band[i].wake();
        return true;
    }
    pub fn draw(self: *const Hoard, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
        const sc = scene orelse return;
        rl.gl.rlDisableDepthMask();
        for (self.liveConst()) |*m| {
            if (!m.alive()) continue;
            const a = m.glowAmt();
            if (a <= 0.01) continue;
            sc.beginFade(mathx.clampF(a, 0, 1));
            rl.drawMesh(self.model.glow.meshes[0], self.model.glow.materials[0], m.xf[HEAD]);
            sc.endFade();
        }
        rl.gl.rlEnableDepthMask();
    }
    pub fn drawFx(self: *const Hoard) void {
        for (self.liveConst()) |*m| m.drawFx();
    }
    pub fn pierce(self: *Hoard, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Hoard) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn anyWoke(self: *const Hoard) bool {
        for (self.liveConst()) |*m| {
            if (m.justWoke) return true;
        }
        return false;
    }
    pub fn soulsDropped(self: *const Hoard) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Hoard) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Hoard) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn glowMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    const hx = village.CHEST_HALF_X + 0.010;
    const hz = village.CHEST_HALF_Z + 0.010;
    b.setMat(.plain);
    b.addCube(v3(0, village.CHEST_HINGE_Y, 0), v3(hx * 2.0, 0.034, hz * 2.0), GLOW);
    const inX = village.CHEST_HALF_X - 0.09;
    const inZ = village.CHEST_HALF_Z - 0.09;
    b.addBlob(v3(0, village.CHEST_HINGE_Y - 0.13, 0), v3(inX, 0.10, inZ), 3, 8, GLOW_HOT);
    return b.toModel(shader);
}

fn pelvisMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x1C01);
    b.setMat(.plain);
    b.addBlob(v3(0, 0, 0), v3(0.26, 0.16, 0.30), 8, 14, BONE);
    for (LEGS) |leg| {
        const socket = mathx.subV(REST[leg.hip], REST[ROOT]);
        b.addCapsule(v3(0.095 * leg.side, 0.022, 0.108 * leg.fore), socket, 0.090, 0.053, 10, BONE_DK);
    }
    b.addBlob(v3(0, 0.08, -0.02), v3(0.14, 0.10, 0.22), 4, 8, BONE_DK);
    var i: u32 = 0;
    while (i < 5) : (i += 1) {
        const z = -0.20 + 0.10 * @as(f32, @floatFromInt(i));
        inline for (.{ 1.0, -1.0 }) |side| {
            const r = 0.22 * rng.range(0.9, 1.1);
            b.addCapsule(v3(0, 0.10, z), v3(side * r, -0.04, z + 0.02), 0.022, 0.016, 5, if (i % 2 == 0) BONE else BONE_LT);
            b.addCapsule(v3(side * r, -0.04, z + 0.02), v3(side * r * 0.7, -0.15, z + 0.03), 0.016, 0.012, 5, BONE_DK);
        }
    }
    return b.toMesh();
}

fn thighMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addBlob(v3(0, 0.01, 0), v3(0.07, 0.06, 0.07), 4, 8, BONE);
    b.addCapsule(v3(0, 0, 0), v3(0, -THIGH, 0), 0.036, 0.028, 7, BONE);
    return b.toMesh();
}

fn shinMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addBlob(v3(0, 0.01, 0), v3(0.05, 0.045, 0.05), 4, 7, BONE_DK);
    b.addCapsule(v3(0, 0, 0), v3(0, -SHIN, 0), 0.028, 0.020, 8, BONE);
    return b.toMesh();
}

fn toeMesh(side: f32, fore: f32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(if (side > 0) 0x1C05 else 0x1C06);
    b.setMat(.plain);
    var i: u32 = 0;
    while (i < 3) : (i += 1) {
        const a = -0.6 + 0.6 * @as(f32, @floatFromInt(i));
        const len = 0.10 * rng.range(0.85, 1.15);
        b.addCapsule(mathx.zero3, v3(mathx.sinf(a) * len, -TOE_Y + 0.009, fore * mathx.cosf(a) * len), 0.016, 0.009, 5, BONE_DK);
    }
    return b.toMesh();
}

fn vertebraMesh(i: u32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x1C10 + i);
    b.setMat(.plain);
    const r = 0.085 - 0.008 * @as(f32, @floatFromInt(i));
    b.addBlob(v3(0, 0, 0), v3(r, r * 0.8, r * 0.9), 5, 9, BONE);
    const joint = NECK0 + i;
    const tip = mathx.subV(REST[joint + 1], REST[joint]);
    b.addCapsule(mathx.zero3, tip, r * 0.65, r * 0.54, 9, BONE_DK);
    b.addBlob(mathx.scaleV(tip, 0.72), v3(r * 0.94, r * 0.52, r * 0.81), 6, 10, BONE);
    for ([_]f32{ -1, 1 }) |side| {
        const root = v3(side * r * 0.56, 0, r * 0.49);
        b.addCapsule(root, mathx.addV(root, tip), 0.013, 0.010, 7, GUM);
    }
    inline for (.{ 1.0, -1.0 }) |side| {
        const out = (0.10 + rng.range(-0.02, 0.03));
        b.addCapsule(v3(0, NECK_STEP * 0.3, 0), v3(side * out, NECK_STEP * 0.36, -0.03), 0.018, 0.010, 5, BONE_LT);
    }
    b.addCapsule(v3(0, NECK_STEP * 0.3, -0.02), v3(0, NECK_STEP * 0.42, -0.10 - rng.range(0, 0.03)), 0.016, 0.009, 5, BONE_LT);
    return b.toMesh();
}

fn cheekMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const mid = v3(0, 0.41, -0.039);
    b.addCapsule(mathx.zero3, mid, 0.044, 0.026, 9, GUM);
    b.addCapsule(mid, v3(0, 1, 0), 0.026, 0.043, 9, GUM);
    b.addCapsule(v3(0, 0, 0.024), v3(0, 1, 0.025), 0.014, 0.011, 7, rgba(108, 44, 39, 255));
    return b.toMesh();
}

fn throatMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addBlob(v3(0, -HEAD_LIFT * 0.5, 0.02), v3(0.16, HEAD_LIFT * 0.55, 0.16), 5, 9, BONE_DK);
    b.addCapsule(v3(0, -HEAD_LIFT, 0), v3(0, 0.04, 0), 0.09, 0.14, 8, BONE);
    b.setMat(.skin);
    b.addBlob(v3(0, village.CHEST_HINGE_Y - 0.14, 0), v3(0.42, 0.154, 0.243), 9, 17, GUM);
    b.addBlob(v3(0, village.CHEST_HINGE_Y - 0.097, -0.013), v3(0.261, 0.131, 0.154), 9, 16, rgba(8, 3, 4, 255));
    b.addBlob(v3(0, village.CHEST_HINGE_Y - 0.059, 0.146), v3(0.174, 0.095, 0.092), 9, 15, rgba(104, 33, 37, 255));
    inline for (.{ 1.0, -1.0 }) |side| {
        b.addCapsule(v3(side * 0.10, -HEAD_LIFT * 0.6, -0.06), v3(side * 0.30, 0.06, -0.10), 0.02, 0.014, 5, GUM);
        b.addCapsule(v3(side * 0.08, -HEAD_LIFT * 0.6, 0.06), v3(side * 0.28, 0.06, 0.14), 0.02, 0.014, 5, GUM);
    }
    return b.toMesh();
}

/// The teeth round the box's mouth, with the gum they grow from. Authored at full height; the wake scales them up out of nothing.
fn fangsMesh(dir: f32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(if (dir > 0) 0x1C20 else 0x1C21);
    const hx = village.CHEST_HALF_X;
    const hz = village.CHEST_HALF_Z;
    // On the LID bone the fangs hang off the lid's front edge, which is at +2 hz along its own frame; on the carcase they stand on the front and side rims.
    const rimZ: f32 = if (dir > 0) hz else hz * 2.0;
    b.setMat(.skin);
    b.addCapsule(v3(-hx + 0.06, dir * 0.02, rimZ - 0.04), v3(hx - 0.06, dir * 0.02, rimZ - 0.04), 0.035, 0.030, 10, GUM);
    b.setMat(.plain);
    var i: u32 = 0;
    while (i < 9) : (i += 1) {
        const x = -hx + 0.10 + (hx * 2.0 - 0.20) * @as(f32, @floatFromInt(i)) / 8.0 + rng.range(-0.02, 0.02);
        const len = rng.range(0.11, 0.174) + (if (i == 1 or i == 7) @as(f32, 0.059) else 0);
        const base = v3(x, dir * 0.03, rimZ - 0.05);
        const tip = v3(x + rng.range(-0.02, 0.02), dir * (0.03 + len), rimZ - 0.05 + rng.range(-0.02, 0.02));
        const belly = mathx.addV(mathx.lerpV(base, tip, 0.48), v3(0, 0, 0.024));
        const tint = if (i % 3 == 0) TOOTH_DK else TOOTH;
        const r = 0.030 * rng.range(0.8, 1.2);
        b.addCapsule(base, belly, r, r * 0.64, 9, tint);
        b.addCapsule(belly, tip, r * 0.64, 0.005, 8, tint);
    }
    if (dir > 0) {
        inline for (.{ 1.0, -1.0 }) |side| {
            var k: u32 = 0;
            while (k < 3) : (k += 1) {
                const z = hz - 0.16 - 0.16 * @as(f32, @floatFromInt(k));
                const len = rng.range(0.08, 0.14);
                b.addCapsule(v3(side * (hx - 0.05), 0.03, z), v3(side * (hx - 0.05), 0.03 + len, z), 0.024, 0.005, 5, TOOTH);
            }
        }
    }
    return b.toMesh();
}


test "mimic cheek tendons bridge the lid and lower jaw at every opening" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1, wf.FOE_SCALE_HI }) |scale| {
        var m = Mimic.spawn(v3(-2, 3, 1), 0.8, scale, 0.3);
        m.debugWake();
        for (0..33) |i| {
            m.lid = @as(f32, @floatFromInt(i)) / 32;
            m.pose();
            for (m.cheeks, [_]f32{ -1, 1 }) |xf, side| {
                const base = foe.markOn(m.xf[HEAD], cheekBase(side));
                const top = foe.markOn(m.xf[LID], cheekTop(side));
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(xf, mathx.zero3), base)) < 0.0001);
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(xf, v3(0, 1, 0)), top)) < 0.0001);
            }
        }
    }
}

test "mimic head circles outside the legs through the contact sector, then returns without snapping" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ -1, 1 }) |side| {
            var m = Mimic.spawn(v3(-1, 0, 2), 0.7, 1, 0.3);
            m.debugWake();
            m.debugSwing(side);
            var samples: usize = 0;
            while (m.state == .swing) {
                const prev = m.headWorld();
                _ = m.update(1 / hz, v3(0, 0, 4), 400, .{});
                const head = m.headWorld();
                try std.testing.expect(mathx.lenV(mathx.subV(head, prev)) * hz < 43);
                if (m.state != .swing or m.t < SWING_WIND or m.t >= SWING_WIND + SWING_DUR) continue;
                const delta = mathx.wrapPi(mathx.radians(m.bearingTo(head) - m.sweepBearing()));
                try std.testing.expect(@abs(mathx.degrees(delta)) < SWING_SLOT * 0.6);
                try std.testing.expect(mathx.distXZ(head, m.pos) > 0.95 * m.scale);
                samples += 1;
            }
            try std.testing.expect(samples > 12);
        }
    }
}

test "a chest outside its hour neither glows nor offers to open" {
    var h = Hoard{ .model = undefined, .n = 1 };
    const m = &h.band[0];
    m.* = Mimic.spawn(mathx.zero3, 0, 1, 0.3);
    const hero = mathx.ground(0, 1);
    _ = h.update(1.0 / 60.0, hero, 400, .{});
    try std.testing.expect(h.near != null);
    m.leash.win.in = 0;
    try std.testing.expect(!h.wakeNear());
    _ = h.update(1.0 / 60.0, hero, 400, .{});
    try std.testing.expect(h.near == null and m.asleep());
    try std.testing.expectEqual(@as(f32, 0), m.glowAmt());
}

test "mimic diagonal pairs plant across scales without changing limb lengths" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1, wf.FOE_SCALE_HI }) |size| {
        var body = Mimic.spawn(v3(3, 2, -6), 0.7, size, 0);
        body.stageGather(0.5);
        body.moving = 1;
        for (0..64) |j| {
            body.phase = @as(f32, @floatFromInt(j)) / 64;
            body.pose();
            for (LEGS, 0..) |leg, i| {
                const hip = body.xf[leg.hip];
                const shin = body.xf[leg.knee];
                const foot = body.xf[FOOT0 + i];
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(hip, v3(0, -THIGH, 0)), foe.markOn(shin, mathx.zero3))) < 0.0001);
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(shin, v3(0, -SHIN, 0)), foe.markOn(foot, mathx.zero3))) < 0.0001);
                const y = foe.markOn(foot, v3(0, -TOE_Y, 0)).y;
                try std.testing.expect(y >= body.pos.y - 0.0001);
                if ((i == 0 or i == 3) == (j < 32)) try std.testing.expectApproxEqAbs(body.pos.y, y, 0.0001);
            }
        }
    }
}

test "ASLEEP IT IS A CHEST: on the ground, hidden from the lock, glowing, and the prompt is a chest's" {
    var h = Hoard{ .model = undefined };
    h.band[0] = Mimic.spawn(mathx.ground(0, 0), 0, 1.0, 0.3);
    h.n = 1;
    const m = &h.band[0];
    try std.testing.expect(m.asleep() and m.hidden() and m.alive() and !m.staggered());
    try std.testing.expect(m.glowAmt() > 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 0), foe.markOn(m.xf[HEAD], mathx.zero3).y, 1e-4);
    try std.testing.expectApproxEqAbs(village.CHEST_TOP, m.topWorld().y, 1e-4);
    _ = h.update(1.0 / 60.0, mathx.ground(0, chestmod.REACH - 0.2), 400.0, .{});
    try std.testing.expectEqual(@as(?usize, 0), h.near);
    _ = h.update(1.0 / 60.0, mathx.ground(0, chestmod.REACH + 0.5), 400.0, .{});
    try std.testing.expect(h.near == null);
    std.debug.print("\n  bone mimic: a {d:.2} m box, prompt inside {d:.1} m, glow {d:.2}\n", .{ village.CHEST_TOP, chestmod.REACH, m.glowAmt() });
}

test "Y ON THE BOX AND IT COMES UP ON ITS STALK — the head rises off the ground, the teeth grow in, and it is a body from then on" {
    var h = Hoard{ .model = undefined };
    h.band[0] = Mimic.spawn(mathx.ground(0, 0), 0, 1.0, 0.3);
    h.n = 1;
    const hero = mathx.ground(0, 1.6);
    _ = h.update(1.0 / 60.0, hero, 400.0, .{});
    try std.testing.expect(h.wakeNear());
    try std.testing.expect(h.band[0].justWoke);
    try std.testing.expect(!h.band[0].hidden());
    var t: f32 = 0;
    var headY: f32 = 0;
    var teeth: f32 = 0;
    while (t < RISE_DUR + 0.1) : (t += 1.0 / 60.0) {
        _ = h.update(1.0 / 60.0, hero, 400.0, .{});
        headY = @max(headY, h.band[0].headWorld().y);
        const scaleY = h.band[0].xf[FANGS].m5;
        teeth = @max(teeth, scaleY);
    }
    std.debug.print("\n  bone mimic risen: head {d:.2} m up, crown {d:.2} m, teeth at {d:.2} of their height, {d:.2} s of wake\n", .{ headY, h.band[0].topWorld().y, teeth, RISE_DUR });
    try std.testing.expect(h.band[0].rise >= 1.0);
    try std.testing.expect(headY > 1.8);
    try std.testing.expect(teeth > 0.95);
    try std.testing.expect(h.near == null);
    try std.testing.expect(!h.wakeNear());
}

test "A BLOW ON THE BOX WAKES IT TOO, AND COUNTS" {
    var m = Mimic.spawn(mathx.ground(0, 0), 0, 1.0, 0.3);
    const at = m.lockPoint();
    const shaft = foe.shaftThrough(at, heromod.BOW_AIMED_HIT);
    m.tryHit(shaft);
    try std.testing.expectEqual(@as(u32, 1), m.hits);
    try std.testing.expect(m.vit.hp < HP_MAX);
    try std.testing.expect(!m.asleep() and m.justWoke);
}

test "THE BITE LANDS ON THE MAN WHERE HE STANDS — thrown for real at every stand in its band, once per snap, after a tell" {
    const dt: f32 = 1.0 / 120.0;
    var thrown: usize = 0;
    var misses: usize = 0;
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, wf.FOE_SCALE_HI }) |scale| {
        const probe = Mimic.spawn(mathx.ground(0, 0), 0, scale, 0.3);
        const near = foe.closestApproach(probe.bodyR()) + 0.05;
        const far = probe.biteReach() - 0.02;
        for ([_]f32{ 0, 25, 48 }) |deg| {
            for ([_]f32{ 0.0, 0.35, 0.7, 1.0 }) |u| {
                const stand = lerpF(near, far, u);
                var m = Mimic.spawn(mathx.ground(0, 0), 0, scale, 0.3);
                m.debugWake();
                const a = mathx.radians(deg);
                const hero = v3(@sin(a) * stand, 0, @cos(a) * stand);
                m.debugBite();
                thrown += 1;
                var hit = false;
                var firstAt: f32 = 0;
                var t: f32 = 0;
                while (t < BITE_WIND + BITE_STRIKE + BITE_RECOVER) : (t += dt) {
                    if (m.update(dt, hero, 400.0, .{})) |_| {
                        if (!hit) firstAt = t;
                        hit = true;
                    }
                }
                if (!hit) {
                    misses += 1;
                    std.debug.print("\n  mimic x{d:.2} at {d:.2} m, {d:.0} deg off: MISSED (band to {d:.2})\n", .{ scale, stand, deg, far });
                } else try std.testing.expect(firstAt >= foe.TELL_MIN);
            }
        }
    }
    std.debug.print("\n  bone mimic: {d} bites thrown across three scales, {d} billed nothing\n", .{ thrown, misses });
    try std.testing.expectEqual(@as(usize, 0), misses);
}

test "THE HEAD GOES ROUND: the swing bills a man on the flank and one behind, once, and a bite would not have reached them" {
    const dt: f32 = 1.0 / 120.0;
    for ([_]f32{ 90.0, 150.0, -120.0 }) |deg| {
        var m = Mimic.spawn(mathx.ground(0, 0), 0, 1.0, 0.3);
        m.debugWake();
        const a = mathx.radians(deg);
        const stand = m.swingReach() - 0.3;
        const hero = v3(@sin(a) * stand, 0, @cos(a) * stand);
        try std.testing.expectEqual(Choice.swing, classify(stand, deg, m.biteReach(), m.swingReach(), true, true));
        m.debugSwing(if (deg >= 0) 1.0 else -1.0);
        var hits: u32 = 0;
        var t: f32 = 0;
        while (t < SWING_WIND + SWING_DUR + SWING_RECOVER) : (t += dt) {
            if (m.update(dt, hero, 400.0, .{})) |b| {
                hits += 1;
                try std.testing.expectApproxEqAbs(SWING_HIT.dmg, b.dmg, 1e-4);
            }
        }
        std.debug.print("\n  mimic swing at {d:.0} deg, {d:.2} m: {d} hit(s)\n", .{ deg, stand, hits });
        try std.testing.expectEqual(@as(u32, 1), hits);
    }
    try std.testing.expectEqual(Choice.bite, classify(1.8, 10.0, 2.9, 3.05, true, true));
    try std.testing.expectEqual(Choice.close, classify(6.0, 10.0, 2.9, 3.05, true, true));
    try std.testing.expectEqual(Choice.hold, classify(AGGRO_R + 1.0, 0.0, 2.9, 3.05, true, true));
}

test "IT IS DANGEROUS — the bite out-hits the ogre's swipe, and a parry drops it" {
    const ogremod = @import("ogre.zig");
    try std.testing.expect(BITE_HIT.dmg > ogremod.SWIPE_HIT.dmg);
    var m = Mimic.spawn(mathx.zero3, 0, 1.0, 0.3);
    m.debugWake();
    m.debugBite();
    m.t = BITE_WIND + BITE_STRIKE * BITE_IMPACT_K - foe.PARRY_LEAD * 0.5;
    try std.testing.expect(m.parryable() != null);
    m.parry = .{ .live = true, .at = mathx.ground(0, 1.6), .facing = std.math.pi, .arc = combat.GUARD_ARC };
    m.takeParry();
    try std.testing.expect(!m.parried and m.parry.pending != null);
    for (0..20) |_| {
        try std.testing.expect(m.update(1.0 / 60.0, m.parry.at, 200, .{}) == null);
        if (m.parried) break;
    }
    try std.testing.expect(m.parried and m.staggered());
}
