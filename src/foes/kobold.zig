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
const anim = @import("../core/anim.zig");
const propart = @import("../props/propart.zig");

const v3 = mathx.v3;
const rgba = mathx.rgba;
const Builder = gfx.Builder;


const FUR = rgba(29, 24, 17, 255);
const FUR_DK = rgba(14, 11, 8, 255);
const FUR_LT = rgba(46, 38, 26, 255);
const MUZZLE = rgba(18, 15, 12, 255);
const NOSE = rgba(10, 9, 8, 255);
const EYE = rgba(250, 196, 74, 105);
const TOOTH = rgba(150, 143, 126, 255);
const HIDE = rgba(24, 18, 14, 255);
const HIDE_LT = rgba(36, 28, 20, 255);

const ZERK_CLOTH = rgba(101, 57, 51, 255);
const ZERK_CLOTH_DK = rgba(63, 35, 32, 255);
const SLING_CLOTH = rgba(62, 88, 46, 255);
const SLING_CLOTH_DK = rgba(38, 55, 29, 255);
const PRIEST_CLOTH = rgba(105, 95, 74, 255);
const PRIEST_CLOTH_DK = rgba(43, 34, 21, 255);

fn fabric(r: Role) [2]rl.Color {
    return switch (r) {
        .berserker => .{ ZERK_CLOTH, ZERK_CLOTH_DK },
        .priest => .{ PRIEST_CLOTH, PRIEST_CLOTH_DK },
        .slinger => .{ SLING_CLOTH, SLING_CLOTH_DK },
    };
}
const IRON = propart.IRON;
const IRON_LT = rgba(46, 44, 41, 255);
const HAFT = rgba(46, 33, 21, 255);
const CLAW = rgba(150, 142, 122, 255);
const BONE_CHARM = rgba(140, 130, 106, 255);
const HEAL_GLOW = rgba(196, 156, 60, 150);
const SLING_CORD = rgba(92, 78, 58, 255);
const CLUMP_CHAR = rgba(38, 32, 28, 255);
const EMBER = rgba(238, 122, 30, 205);
const EMBER_HOT = rgba(255, 214, 132, 225);
const EMBER_CORE = rgba(255, 168, 52, 255);
const EMBER_COOL = rgba(150, 46, 14, 170);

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
const KIT = heromod.HELD;


const H: f32 = heromod.H;
// The LEGS and ARMS take the hero's fractions from the shared source: `legChain`'s strafe geometry is measured off the leg pair, and a local copy that drifted would make planted feet skate.
const SEG_THIGH = heromod.SEG_THIGH;
const SEG_SHANK = heromod.SEG_SHANK;
const SEG_UPARM = heromod.SEG_UPARM;
const SEG_FOREARM = heromod.SEG_FOREARM;

pub const SCALE: f32 = 1.12;
/// HIS FIST IN THE WRIST'S OWN FRAME, as a share of stature: the bone family's drop (`foe.FIST_YF`) on a shorter reach forward, since every haft he holds is gripped closer in than a skeleton's.
const GRIP_ZF: f32 = 0.006;
fn gripAt(s: f32) rl.Vector3 {
    return v3(0, foe.FIST_YF * s, GRIP_ZF * s);
}
const HIP_HALF = 0.096;
const SHOULDER_HALF = 0.168;
const RIB_HALF = SHOULDER_HALF - 0.018;

const REST = heromod.restHumanoid(HIP_HALF, SHOULDER_HALF, H);

const rx = mathx.rx;
const ry = mathx.ry;
const rz = mathx.rz;
const tr = mathx.tr;
const mul = mathx.mul;
const mul3 = mathx.mul3;
const scaleM = mathx.scaleM;

const setLocal = heromod.setHumanoid;

const LOCK_AT = v3(0, 0.02 * H, 0.05 * H);

/// The kobold's PAW footprint, measured off `footMesh` below: the pad spans z −0.041·H…+0.206·H and x ±0.052·H, its underside on the ankle plane.
const solePatches = [_]heromod.SolePatch{
    .{ .bone = ANKL, .heel = 0.064 * H, .toe = 0.224 * H, .halfW = 0.052 * H, .drop = 0.052 * H },
    .{ .bone = ANKR, .heel = 0.064 * H, .toe = 0.224 * H, .halfW = 0.052 * H, .drop = 0.052 * H },
};

const A_PROT = 4.6;

pub const Role = enum { berserker, priest, slinger };

const Spec = struct {
    role: Role,
    hp: f32,
    poise: f32,
    stance: f32,
    speed: f32,
    bodyR: f32,
    hurtR: f32,
    souls: u32,
    wantMin: f32,
    wantMax: f32,
};

const SPEC = [_]Spec{
    .{ .role = .berserker, .hp = 76, .poise = 11, .stance = 34, .speed = 1.22, .bodyR = 0.40, .hurtR = 0.60, .souls = 120, .wantMin = 0.0, .wantMax = 1.5 },
    .{ .role = .priest, .hp = 54, .poise = 10, .stance = 24, .speed = 0.86, .bodyR = 0.38, .hurtR = 0.58, .souls = 210, .wantMin = 7.5, .wantMax = 12.0 },
    .{ .role = .slinger, .hp = 62, .poise = 12, .stance = 28, .speed = 1.0, .bodyR = 0.38, .hurtR = 0.58, .souls = 140, .wantMin = 5.0, .wantMax = 10.5 },
};

fn spec(r: Role) *const Spec {
    return &SPEC[@intFromEnum(r)];
}

comptime {
    foe.pinSpecOrder("kobold", Role, SPEC, "spec");
    foe.pinRun("kobold", Role, .berserker, 0);
}

pub fn roleOf(k: wf.FoeKind) ?Role {
    return foe.roleInRun(Role, .berserker, k);
}

pub fn kindOf(r: Role) wf.FoeKind {
    return foe.kindInRun(Role, .berserker, r);
}

pub var AGGRO_R: f32 = 16.0;
const HOME_R = 1.5;
const TURN_RATE = 5.2;
const WALK_SPEED = heromod.WALK_SPEED_BANK;
/// …and what the BERSERKER closes at, which is the hero's own run scaled by his spec (`approachSpeed`). At 1.22 of it that is 4.15 m/s: past the hero's run (3.4) so backing off on foot does not shake him, and under the sprint (5.1) so the sprint still does.
const RUN_SPEED = heromod.RUN_SPEED_BANK;
const ZERK_WALK_IN = 0.9;
const DEATH_DUR = 1.0;
const DISS_DUR = 0.85;
const DISSOLVE = foe.Dissolve{ .rate = 26.0, .spread = 0.42, .rise = 0.55 };
const SHOVE_DECAY = 8.0;

const ZERK_SWINGS_LO: u32 = 3;
const ZERK_SWINGS_HI: u32 = 5;
pub const CHOP_DUR = 0.58;
pub const CHOP_HIT_A = 0.53;
const ZERK_CHOP = CHOP_DUR;
const ZERK_HIT_A = CHOP_HIT_A;
const ZERK_HIT_B = 0.78;
const ZERK_STEP = 0.62;

const DASH_CD = 6.5;
const DASH_R_MIN = 2.3;
const DASH_R_MAX = 7.5;
const DASH_GATHER = 0.14;
const DASH_FLIGHT = 0.30;
const DASH_LAND = 0.22;
const DASH_DIST = 3.9;
const DASH_RISE = 0.28;

fn dashU(t: f32) f32 {
    return mathx.clampF((t - DASH_GATHER) / DASH_FLIGHT, 0, 1);
}
fn dashTravel(t: f32) f32 {
    const u = dashU(t);
    return DASH_DIST * (1.0 - (1.0 - u) * (1.0 - u));
}
const ZERK_RECOVER = 1.75;
const ZERK_REACH = 0.95;
pub const ZERK_HIT = combat.Hit{ .dmg = 11, .poise = 9 };

const CAST_DUR = 1.25;
const CAST_CD = 9.0;
const HEAL_AMT = 30.0;
const RITE_ZERK = combat.ailBank(.berserk).max;
const HEAL_SLACK = 4.0;
const HEAL_RANGE = 14.0;
const HEAL_BLOOM: u32 = 34;

const WHIRL_DUR = 0.70;
const SLING_CD = 1.9;
const BITE_R = 0.45;
const BITE_PREFER_R = BITE_R;
/// The jaws arrive at `BITE_DUR * BITE_HIT_A` = 0.34 s — over `foe.TELL_MIN`. At the old 0.52 x 0.30 the snap landed at 0.156 s, and the fairness test never caught it because it compared the FRACTION against the SECONDS.
const BITE_DUR = 0.62;
const BITE_HIT_A = 0.55;
const BITE_HIT_B = 0.76;
const BITE_CD = 1.15;
const BITE_ARCH = 14.0;
// Degrees through the lumbar; the chest adds 0.65 of it again and the pelvis its small share.
const BITE_FOLD = 42.0;
const BITE_GAZE = 26.0;
const BITE_ARM_BACK = 30.0;
const BITE_ARM_TUCK = 14.0;
pub const BITE_HIT = combat.Hit{ .dmg = 9, .poise = 7 };
const RESISTS = combat.resists(.{ .fire = -45, .cold = 20 });
pub const CLUMP_SPEED = 11.0;
const SLING_SPARKS: u32 = 12;
const CLUMP_SPARKS: u32 = 18;
pub const CLUMP_HIT = combat.Hit{ .poise = 8, .elem = combat.elems(.{ .fire = 10 }) };

const REPOSITION_DUR = 1.3;

const PELVIS_SHARE: f32 = 0.12;

const CROUCH_HEAVE: f32 = 32.0;
const CROUCH_STUN: f32 = 20.0;

const DASH_COIL: f32 = 30.0;
const DASH_ABSORB: f32 = 24.0;
const DASH_LEAN: f32 = 20.0;
const DASH_ARM_BACK: f32 = 44.0;

fn legSink(crouch: f32) f32 {
    return (SEG_THIGH + SEG_SHANK) * H * (1.0 - mathx.cosf(mathx.radians(crouch)));
}

/// ARITHMETIC over the worst frame (the ring law): the bloom's 34 on the ~14 `emitCastMotes` leaves resident (34/s at a 0.42 s life), with a blow landing the same frame for `emitBlood`'s 14 and the wound — 65.
const NPART = 68;
comptime {
    std.debug.assert(NPART >= HEAL_BLOOM + 14 + foe.hitParts(9) + foe.WOUND_PARTS);
}
const BLOOD = rgba(104, 26, 22, 200);
const BLOOD_DRY = rgba(48, 11, 9, 190);

const State = enum {
    idle,
    approach,
    reposition,
    chop,
    dash,
    heave,
    cast,
    whirl,
    bite,
    stunlight,
    stunheavy,
    dead,
};

pub const Act = union(enum) {
    none: void,
    sling: rl.Vector3,
    healed: void,
};

/// HIS OWN SHAPE, in the stun's time — one rebound whatever caught him, where the bone family's hangs longer on a heavy.
fn recoil(t: f32, heavy: bool) f32 {
    return anim.keyAt(&.{
        .{ .t = 0, .v = 0 },
        .{ .t = 0.12, .v = 1, .ease = .decel },
        .{ .t = 0.48, .v = 0.92 },
        .{ .t = 0.84, .v = -0.12 },
        .{ .t = 1, .v = 0 },
    }, t / combat.foeStunDur(heavy));
}

pub const Kobold = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,
    role: Role = .berserker,

    state: State = .idle,
    t: f32 = 0,
    elapsed: f32 = 0,
    chopsLeft: u32 = 0,
    chopLeftHand: bool = false,
    castCd: f32 = 0,
    slingCd: f32 = 0,
    biteCd: f32 = 0,
    dashCd: f32 = 0,
    dashDone: f32 = 0,
    dashPhase: f32 = 0,
    hop: f32 = 0,
    cutFall: foe.Fall = .{},
    healWanted: bool = false,
    whirlPh: f32 = 0,
    moveDir: rl.Vector3 = mathx.zero3,

    vit: combat.Vitals = combat.Vitals.initFoe(76, 13, 34).withRes(RESISTS),
    hits: u32 = 0,
    justDied: bool = false,
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    hitLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    fade: f32 = 0,
    gone: bool = false,
    dealt: bool = false,
    parry: foe.Parry = .{},
    parried: bool = false,
    deflect: foe.Deflect = .{},

    phase: f32 = 0,
    moving: f32 = 0,
    fwdB: f32 = 1,
    latB: f32 = 0,
    speedS: f32 = 0,

    parts: [NPART]foe.Particle = [_]foe.Particle{.{}} ** NPART,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    wade: foe.Wade = .{},

    poseStep: f32 = 0,
    poseSeated: bool = false,
    bodyPose: [7]f32 = .{ 0, 0, 0, 0, 0, 0, 0 },
    bodySpring: anim.SpringBank(7) = .{},
    priestCast: anim.Spring = .{},
    slingArmSpring: anim.SpringBank(5) = .{},
    slingSpin: anim.Spring = .{ .v = -90 },
    slingTurn: f32 = -90,
    mouthWas: [2]rl.Vector3 = undefined,
    mouthIs: ?[2]rl.Vector3 = null,
    zerkArms: [8]f32 = .{ 0, 0, 24, 24, 0, 0, 13, 13 },
    zerkArmSpring: anim.SpringBank(8) = .{},
    axeWas: [2][2]rl.Vector3 = .{ .{ mathx.zero3, mathx.zero3 }, .{ mathx.zero3, mathx.zero3 } },
    axeIs: ?[2][2]rl.Vector3 = null,
    xf: [N]rl.Matrix = undefined,
    jawXf: rl.Matrix = undefined,
    earXf: [2]rl.Matrix = undefined,
    tailXf: [TAIL_N]rl.Matrix = undefined,
    tailWhip: f32 = 0,
    rest: [N]rl.Vector3 = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Kobold {
        return spawnAs(.berserker, home, faceYaw, scale, seed);
    }

    pub fn spawnAs(role: Role, home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Kobold {
        const s = spec(role);
        var k = Kobold{
            .pos = home,
            .home = home,
            .facing = faceYaw,
            .scale = scale * SCALE,
            .seed = seed,
            .role = role,
            .vit = combat.Vitals.initFoe(s.hp, s.poise, s.stance).withRes(RESISTS),
        };
        k.rest = REST;
        k.fxRng = foe.fxStream(seed, 96337.0, 11);
        k.slingCd = 0.3 + seed;
        k.castCd = seed * 2.0;
        k.whirlPh = seed;
        k.pose();
        return k;
    }

    pub fn alive(self: *const Kobold) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Kobold) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Kobold) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    /// OFF THE GROUND for the FLIGHT of the berserker's dash, and for the fall a stagger cuts out of it — measured off the same `hop` the pelvis rides, against the threshold the toad and the archer share.
    pub fn airborne(self: *const Kobold) bool {
        return self.hop > foe.AIRBORNE_LIFT;
    }
    pub fn bodyR(self: *const Kobold) f32 {
        return spec(self.role).bodyR * self.scale;
    }
    pub fn hurtRadius(self: *const Kobold) f32 {
        return spec(self.role).hurtR * self.scale;
    }
    pub fn centerWorld(self: *const Kobold) rl.Vector3 {
        return foe.bodyPoint(self.pos, 0.80 * H, self.scale, 0);
    }
    /// THE MARK RIDES THE SKULL: a kobold is HUNCHED, so its head sits well below the 0.885·H the shared rest puts the joint at.
    pub fn lockPoint(self: *const Kobold) rl.Vector3 {
        return foe.markOn(self.xf[SKULL], LOCK_AT);
    }
    pub fn topWorld(self: *const Kobold) rl.Vector3 {
        return foe.bodyPoint(self.pos, 1.06 * H, self.scale, 0);
    }
    pub fn flashFrac(self: *const Kobold) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn soulValue(self: *const Kobold) u32 {
        return spec(self.role).souls;
    }
    pub fn kind(self: *const Kobold) wf.FoeKind {
        return kindOf(self.role);
    }

    fn faceToward(self: *Kobold, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    pub fn navWant(self: *const Kobold, hero: rl.Vector3) ?rl.Vector3 {
        _ = hero;
        return switch (self.state) {
            .approach, .reposition => mathx.addV(self.pos, self.moveDir),
            else => null,
        };
    }

    pub fn slingPoint(self: *const Kobold) rl.Vector3 {
        return foe.markOn(self.xf[KIT], slingPouch());
    }

    fn slingFrame(self: *const Kobold) rl.Matrix {
        const grip = gripAt(H);
        const held = foe.markOn(self.xf[WRR], grip);
        const fs = foe.rigScale(self.scale, self.fade);
        const turn = mul3(scaleM(fs, fs, fs), rx(-self.slingSpin.v), ry(mathx.degrees(self.facing)));
        return mul3(tr(-grip.x, -grip.y, -grip.z), turn, tr(held.x, held.y, held.z));
    }

    fn mouthEdge(self: *const Kobold) [2]rl.Vector3 {
        return .{
            foe.markOn(self.xf[SKULL], v3(-0.026 * H, 0.010 * H, (0.040 + SNOUT_LEN) * H)),
            foe.markOn(self.xf[SKULL], v3(0.026 * H, 0.010 * H, (0.040 + SNOUT_LEN) * H)),
        };
    }
    pub fn hurtOpen(self: *const Kobold) bool {
        if (self.dealt) return false;
        const u = switch (self.state) {
            .chop => self.t / ZERK_CHOP,
            .bite => self.t / BITE_DUR,
            else => return false,
        };
        return switch (self.state) {
            .chop => u >= ZERK_HIT_A and u < ZERK_HIT_B,
            .bite => u >= BITE_HIT_A and u < BITE_HIT_B,
            else => false,
        };
    }

    pub fn hurtReach(self: *const Kobold) f32 {
        return switch (self.state) {
            .chop => foe.hurtReach(ZERK_REACH, self.scale),
            .bite => BITE_R * self.scale + foe.HERO_R,
            else => 0,
        };
    }
    pub fn hurtBlow(self: *const Kobold) combat.Hit {
        const base: combat.Hit = switch (self.state) {
            .chop => ZERK_HIT,
            else => BITE_HIT,
        };
        return base.scaled(self.vit.dmgMult());
    }
    pub fn markDealt(self: *Kobold) void {
        self.dealt = true;
        self.leash.noteCombat();
    }

    pub fn update(self: *Kobold, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) Act {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return .none;
        }
        self.justDied = false;
        self.parried = false;
        self.deflect.tick(dt);
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer if (!self.airborne()) grip.hold(&self.pos);
        self.elapsed += dt;
        self.t += dt * self.vit.hasteMult();
        self.vit.tick(dt);
        // `dying`, not `gone`: a corpse's meters still run out, and staggered it stands back up at 0 HP.
        if (self.vit.ailEnded(.berserk) and !self.dying()) foe.staggerFrom(self, true);
        foe.tickBody(self, dt, hero, bounds, AGGRO_R, SHOVE_DECAY);
        self.castCd = mathx.maxF(0, self.castCd - dt);
        self.slingCd = mathx.maxF(0, self.slingCd - dt);
        self.biteCd = mathx.maxF(0, self.biteCd - dt);
        self.dashCd = mathx.maxF(0, self.dashCd - dt);
        self.tailWhip = mathx.approach(self.tailWhip, 0, dt * TAIL_WHIP_DECAY);
        var act: Act = .none;
        var releaseSling = false;
        var movedDist: f32 = 0;
        var moveYaw: ?f32 = null;
        var moveSpeed: f32 = 0;

        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        switch (self.state) {
            .idle => {
                if (d <= AGGRO_R) self.faceToward(hero, dt);
                _ = foe.postDrive(self, dt, bounds, WALK_SPEED, d, AGGRO_R, TURN_RATE, &movedDist, &moveSpeed, &moveYaw);
                if (self.t >= 0.25) self.decide(d);
            },
            .approach, .reposition => {
                if (d <= AGGRO_R) self.faceToward(hero, dt);
                moveSpeed = self.approachSpeed(d);
                const moved = moveSpeed * dt;
                const go = self.nav.along(self.moveDir);
                mathx.stepXZ(&self.pos, go, moved, bounds);
                movedDist = moved;
                moveYaw = mathx.headingXZ(go);
                if (self.t >= REPOSITION_DUR) self.decide(d);
            },
            .chop => {
                self.faceToward(hero, dt * 0.35);
                const u = self.t / ZERK_CHOP;
                const before = @max(0, self.t - dt * self.vit.hasteMult()) / ZERK_CHOP;
                const travel = mathx.sliceIn(u, u - before, ZERK_HIT_A, ZERK_HIT_B);
                mathx.stepXZ(&self.pos, mathx.headingDir(self.facing), ZERK_STEP * travel / (ZERK_HIT_B - ZERK_HIT_A), bounds);
                if (self.t >= ZERK_CHOP) {
                    if (self.chopsLeft > 0) {
                        self.chopsLeft -= 1;
                        self.chopLeftHand = !self.chopLeftHand;
                        self.enter(.chop);
                    } else self.enter(.heave);
                }
            },
            .heave => {
                if (self.t >= ZERK_RECOVER) self.decide(d);
            },
            .dash => {
                self.faceToward(hero, dt * 0.5);
                // Hasted, as `t` is: on the plain `dt` a berserk's crossing frame slipped past the re-ask one time in five.
                if (foe.launchRefused(self, DASH_GATHER, dt * self.vit.hasteMult())) {
                    self.hop = 0;
                    self.decide(d);
                } else {
                    const want = dashTravel(self.t);
                    mathx.stepXZ(&self.pos, self.moveDir, want - self.dashDone, bounds);
                    self.dashDone = want;
                    self.hop = DASH_RISE * mathx.sinf(dashU(self.t) * std.math.pi);
                    if (self.t >= DASH_GATHER + DASH_FLIGHT + DASH_LAND) {
                        self.hop = 0;
                        // RE-MEASURED (it moved), BUT STILL THROUGH THE LEASH: on the raw distance a dash was the one exit that re-engaged a foe walking home, or one that cannot see him.
                        self.decide(foe.senseHero(&self.leash, self.pos, hero, AGGRO_R));
                    }
                }
            },
            .cast => {
                self.faceToward(hero, dt * 0.2);
                self.emitCastMotes(dt);
                if (self.t >= CAST_DUR) {
                    act = .healed;
                    self.castCd = CAST_CD;
                    self.decide(d);
                }
            },
            .whirl => {
                self.faceToward(hero, dt);
                self.whirlPh += dt * 3.4;

                if (self.t >= WHIRL_DUR) {
                    releaseSling = true;
                }
            },
            .bite => {
                self.faceToward(hero, dt * 0.8);
                if (self.t >= BITE_DUR) {
                    self.biteCd = BITE_CD;
                    self.decide(d);
                }
            },
            // `t` runs hasted under a berserk: the reel can end before `Vitals`'s does.
            .stunlight => if (foe.stunOver(self, false)) self.standUp(),
            .stunheavy => if (foe.stunOver(self, true)) self.standUp(),
            .dead => foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE),
        }

        const gaitSpeed: f32 = if (movedDist > 0) moveSpeed else 0;
        heromod.advanceGait(&self.phase, &self.moving, &self.fwdB, &self.latB, &self.speedS, dt, movedDist / self.scale, gaitSpeed, moveYaw, self.facing);
        if (self.state != .dash and self.cutFall.lift > 0) self.hop = self.cutFall.step(dt);
        self.poseStep = dt;
        self.pose();
        if (self.state == .whirl) self.emitWhirlEmbers(dt);
        self.takeParry();
        self.tryHit(blade);
        // The sling's rule: the release is billed after the blade, so a stroke on that frame cancels the rite.
        if (act == .healed and (self.staggered() or !foe.corporeal(self))) act = .none;
        if (releaseSling and self.state == .whirl) {
            act = .{ .sling = self.slingPoint() };
            self.slingCd = SLING_CD;
            sfx.world(.kobold_sling, self.pos);
            self.releaseSparks();
            self.decide(d);
        }
        return act;
    }

    fn standUp(self: *Kobold) void {
        self.vit.endStun();
        self.enter(.idle);
    }

    /// WORLD seconds (`shade.toImpact`'s rule): `t` runs hasted under a berserk, and `foe.PARRY_LEAD` is not.
    fn toImpact(self: *const Kobold) ?f32 {
        const left: f32 = switch (self.state) {
            .chop => ZERK_CHOP * ZERK_HIT_A - self.t,
            .bite => BITE_DUR * BITE_HIT_A - self.t,
            .idle, .approach, .reposition, .dash, .heave, .cast, .whirl, .stunlight, .stunheavy, .dead => return null,
        };
        return left / self.vit.hasteMult();
    }

    fn parryable(self: *const Kobold) ?f32 {
        if (self.dealt) return null;
        _ = foe.parryOpen(self, self.toImpact()) orelse return null;
        return self.hurtReach();
    }

    fn takeParry(self: *Kobold) void {
        const touching = !self.dealt and self.hurtOpen() and self.weaponTouches(self.parry.at);
        if (!foe.caught(self, self.hurtReach(), self.toImpact(), touching)) return;
        if (self.state == .bite) self.biteCd = BITE_CD;
        self.enterStun(if (foe.parryBroke(self)) .stunheavy else .stunlight);
    }

    /// THE BERSERKER RUNS. At `WALK_SPEED * 1.22` he closed at 2.07 m/s against a shieldman charging at 2.92 and a greatsword at 2.52. `warrior.approachSpeed`'s shape: run at distance, walk the last stride in.
    pub fn approachSpeed(self: *const Kobold, dist: f32) f32 {
        const base = spec(self.role).speed * self.vit.foeTravelMult();
        if (self.role != .berserker or dist > AGGRO_R or dist <= self.walkInR()) return WALK_SPEED * base;
        return RUN_SPEED * base;
    }
    fn walkInR(self: *const Kobold) f32 {
        return foe.hurtReach(ZERK_REACH, self.scale) + ZERK_WALK_IN * self.scale;
    }

    fn enter(self: *Kobold, s: State) void {
        if (s == .whirl or self.state == .whirl) {
            self.slingTurn = -90 + 360 * @round((self.slingSpin.v + 90) / 360);
        }
        self.state = s;
        self.t = 0;
        self.dealt = false;
        switch (s) {
            .cast => sfx.world(.kobold_cast, self.pos),
            .whirl => sfx.world(.kobold_whirl, self.pos),
            .bite => sfx.world(.kobold_bite, self.pos),
            .heave => sfx.world(.kobold_heave, self.pos),
            .chop => {
                sfx.world(.kobold_chop, self.pos);
                self.tailWhip = TAIL_WHIP_CHOP * (if (self.chopLeftHand) @as(f32, -1.0) else 1.0);
            },
            .dash => {
                self.dashDone = 0;
                self.dashCd = DASH_CD;
                self.dashPhase = self.phase;
                sfx.world(.kobold_snarl, self.pos);
                self.tailWhip = TAIL_WHIP_CHOP;
            },
            else => {},
        }
    }

    fn decide(self: *Kobold, d: f32) void {
        if (d > AGGRO_R) {
            const back = mathx.distXZ(self.pos, foe.homeFor(self));
            if (back > HOME_R) {
                self.moveDir = mathx.dirXZ(self.pos, foe.tetherFor(self));
                return self.enter(.reposition);
            }
            return self.enter(.idle);
        }
        const s = spec(self.role);
        switch (self.role) {
            .berserker => {
                if (d <= foe.hurtReach(ZERK_REACH, self.scale)) {
                    self.chopsLeft = ZERK_SWINGS_LO + @as(u32, @intCast(self.fxRng.intn(@intCast(ZERK_SWINGS_HI - ZERK_SWINGS_LO + 1))));
                    self.chopLeftHand = false;
                    sfx.world(.kobold_snarl, self.pos);
                    self.enter(.chop);
                    return;
                }
                self.moveDir = mathx.dirXZ(self.pos, heroAt(self));
                if (self.dashCd <= 0 and foe.canLeap(&self.root) and d > DASH_R_MIN * self.scale and d <= DASH_R_MAX) return self.enter(.dash);
                return self.enter(.approach);
            },
            .priest => {
                if (self.healWanted and self.castCd <= 0) return self.enter(.cast);
                if (d < s.wantMin) {
                    self.moveDir = self.awayDir();
                    return self.enter(.reposition);
                }
                if (d > s.wantMax) {
                    self.moveDir = mathx.scaleV(self.awayDir(), -1);
                    return self.enter(.approach);
                }
                return self.enter(.idle);
            },
            .slinger => {
                if (d <= BITE_PREFER_R * self.scale + foe.HERO_R and self.biteCd <= 0) return self.enter(.bite);
                if (d < s.wantMin) {
                    self.moveDir = self.awayDir();
                    return self.enter(.reposition);
                }
                if (d > s.wantMax) {
                    self.moveDir = mathx.scaleV(self.awayDir(), -1);
                    return self.enter(.approach);
                }
                if (self.slingCd <= 0) return self.enter(.whirl);
                self.moveDir = mathx.headingDir(self.facing + (if (self.seed < 0.5) @as(f32, 1) else -1) * std.math.pi * 0.5);
                return self.enter(.reposition);
            },
        }
    }

    fn heroAt(self: *const Kobold) rl.Vector3 {
        const f = mathx.headingDir(self.facing);
        return v3(self.pos.x + f.x * 4.0, self.pos.y, self.pos.z + f.z * 4.0);
    }

    fn awayDir(self: *const Kobold) rl.Vector3 {
        return mathx.headingDir(self.facing + std.math.pi + (self.seed - 0.5) * 0.8);
    }

    fn emitCastMotes(self: *Kobold, dt: f32) void {
        if (self.fxRng.float() > dt * 34.0) return;
        const head = self.staffTop();
        const a = self.fxRng.angle();
        const r = self.fxRng.range(0.16, 0.42);
        foe.emitPart(&self.parts, &self.fxHead, .{
            .p = v3(head.x + mathx.cosf(a) * r, head.y + self.fxRng.range(-0.2, 0.2), head.z + mathx.sinf(a) * r),
            .v = mathx.scaleV(mathx.dirXZ(v3(head.x + mathx.cosf(a) * r, 0, head.z + mathx.sinf(a) * r), head), 0.9),
            .life = 0.42,
            .r0 = 0.028,
            .r1 = 0.006,
            .col = HEAL_GLOW,
            .grav = -0.4,
            .add = true,
        });
    }

    fn emitWhirlEmbers(self: *Kobold, dt: f32) void {
        const at = self.slingPoint();
        const tangent = mathx.addV(mathx.scaleV(mathx.headingDir(self.facing), -mathx.sinf(mathx.radians(self.slingSpin.v))), v3(0, mathx.cosf(mathx.radians(self.slingSpin.v)), 0));
        var n: u32 = 0;
        while (n < 2) : (n += 1) {
            if (self.fxRng.float() > dt * 26.0) continue;
            const sp = self.fxRng.range(1.4, 3.2);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x + self.fxRng.signed() * 0.05, at.y + self.fxRng.signed() * 0.05, at.z + self.fxRng.signed() * 0.05),
                .v = v3(tangent.x * sp, self.fxRng.range(0.2, 1.1), tangent.z * sp),
                .life = self.fxRng.range(0.30, 0.62),
                .r0 = self.fxRng.range(0.020, 0.036),
                .r1 = 0.004,
                .col = if (self.fxRng.float() < 0.4) EMBER_HOT else EMBER,
                .col1 = EMBER_COOL,
                .grav = 5.5,
                .stretch = 0.040,
                .add = true,
            });
        }
    }

    fn releaseSparks(self: *Kobold) void {
        const at = self.slingPoint();
        const away = mathx.headingDir(self.facing);
        var i: u32 = 0;
        while (i < SLING_SPARKS) : (i += 1) {
            const a = self.fxRng.angle();
            const spread = self.fxRng.range(0.6, 2.4);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x + mathx.cosf(a) * 0.06, at.y + self.fxRng.signed() * 0.06, at.z + mathx.sinf(a) * 0.06),
                .v = v3(
                    away.x * self.fxRng.range(0.8, 3.4) + mathx.cosf(a) * spread,
                    self.fxRng.range(0.4, 2.2),
                    away.z * self.fxRng.range(0.8, 3.4) + mathx.sinf(a) * spread,
                ),
                .life = self.fxRng.range(0.26, 0.60),
                .r0 = self.fxRng.range(0.024, 0.044),
                .r1 = 0.004,
                .col = if (self.fxRng.float() < 0.5) EMBER_HOT else EMBER,
                .col1 = EMBER_COOL,
                .grav = 6.5,
                .stretch = 0.045,
                .add = true,
            });
        }
    }

    pub fn impactSparks(self: *Kobold, at: rl.Vector3) void {
        var i: u32 = 0;
        while (i < CLUMP_SPARKS) : (i += 1) {
            const a = self.fxRng.angle();
            const out = self.fxRng.range(1.2, 4.6);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x + mathx.cosf(a) * 0.08, at.y + self.fxRng.range(0, 0.12), at.z + mathx.sinf(a) * 0.08),
                .v = v3(mathx.cosf(a) * out, self.fxRng.range(1.2, 4.0), mathx.sinf(a) * out),
                .life = self.fxRng.range(0.34, 0.78),
                .r0 = self.fxRng.range(0.026, 0.050),
                .r1 = 0.004,
                .col = if (self.fxRng.float() < 0.55) EMBER_HOT else EMBER,
                .col1 = EMBER_COOL,
                .grav = 7.5,
                .stretch = 0.045,
                .bounce = 0.40,
                .add = true,
            });
        }
    }

    pub fn staffTop(self: *const Kobold) rl.Vector3 {
        return rl.math.vector3Transform(staffCrown(), self.xf[KIT]);
    }

    pub fn healBloom(self: *Kobold, at: rl.Vector3, spread: f32) void {
        var i: u32 = 0;
        while (i < HEAL_BLOOM) : (i += 1) {
            const a = self.fxRng.angle();
            const r = self.fxRng.range(0.05, spread);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x + mathx.cosf(a) * r, at.y + self.fxRng.signed() * spread * 0.7, at.z + mathx.sinf(a) * r),
                .v = v3(mathx.cosf(a) * self.fxRng.range(0.3, 1.1), self.fxRng.range(0.7, 2.0), mathx.sinf(a) * self.fxRng.range(0.3, 1.1)),
                .life = self.fxRng.range(0.55, 1.05),
                .r0 = 0.052,
                .r1 = 0.006,
                .col = HEAL_GLOW,
                .grav = -0.9,
                .add = true,
            });
        }
    }


    fn emitBlood(self: *Kobold, at: rl.Vector3, dir: rl.Vector3) void {
        const parts: u32 = @intCast(@max(0, foe.hitParts(9)));
        var i: u32 = 0;
        while (i < parts) : (i += 1) {
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = at,
                .v = v3(dir.x * self.fxRng.range(2.2, 5.4) + self.fxRng.signed() * 2.8, self.fxRng.range(0.8, 3.2), dir.z * self.fxRng.range(2.2, 5.4) + self.fxRng.signed() * 2.8),
                .life = self.fxRng.range(0.45, 0.80),
                .r0 = 0.036,
                .r1 = 0.012,
                .col = BLOOD,
                .col1 = BLOOD_DRY,
                .grav = foe.BLOOD_GRAV,
                .stretch = foe.BLOOD_STRETCH,
                .splat = if (foe.onDryGround(self)) 3.0 else 0,
                .drag = foe.BLOOD_DRAG,
            });
        }
    }

    pub fn drawFx(self: *const Kobold) void {
        foe.drawParticles(&self.parts);
    }

    pub fn tryHit(self: *Kobold, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        _ = foe.wounded(self, s, blade, .{ .light = 1.35, .heavy = 2.1 });
        self.tailWhip = TAIL_WHIP_HURT * (if (self.fxRng.float() < 0.5) @as(f32, -1.0) else 1.0);
        self.emitBlood(s.contact, s.dir);
        sfx.world(.kobold_hurt, self.pos);
        switch (s.reaction) {
            .death => {
                sfx.world(.kobold_die, self.pos);
                self.enterDeath();
            },
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn catchFall(self: *Kobold) void {
        if (self.state == .dash) self.cutFall.carry(self.hop, dashU(self.t), DASH_RISE, DASH_FLIGHT);
        self.hop = self.cutFall.lift;
    }

    fn enterStun(self: *Kobold, s: State) void {
        self.catchFall();
        if (self.state == .cast) self.castCd = CAST_CD;
        self.state = s;
        self.t = 0;
        self.dealt = true;
        self.chopsLeft = 0;
    }

    pub fn stagger(self: *Kobold, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugKill(self: *Kobold) void {
        self.enterDeath();
    }

    fn enterDeath(self: *Kobold) void {
        self.catchFall();
        self.state = .dead;
        self.t = 0;
        self.dealt = true;
        self.chopsLeft = 0;
        self.justDied = true;
    }

    fn idleSway(self: *const Kobold, m: f32, dk: f32) struct { br: f32, brLag: f32, rock: f32, deal: f32 } {
        const s1 = 0.5 + 0.5 * mathx.sinf(self.seed * 12.98);
        const s2 = 0.5 + 0.5 * mathx.sinf(self.seed * 78.23);
        const amt = (1.0 - mathx.clampF(m * 2.0, 0, 1)) * (1.0 - dk);
        const arg = self.elapsed * (1.05 + 0.4 * s1) + self.seed * 6.28;
        return .{
            .br = mathx.sinf(arg) * amt,
            .brLag = mathx.sinf(arg - 0.7) * amt,
            .rock = mathx.sinf(self.elapsed * (0.42 + 0.2 * s2) + self.seed * 9.4) * amt,
            .deal = s1,
        };
    }

    pub fn pose(self: *Kobold) void {
        if (!foe.posed(self)) return;
        defer self.poseStep = 0;
        var target = [7]f32{ self.heaveAmtTarget(), self.stunAmountTarget(), self.chopTwistTarget(), self.chopThrowTarget(), self.biteLungeTarget(), self.biteCoilTarget(), self.biteGapeTarget() };
        if (!self.poseSeated) self.bodySpring.seat(target);
        self.bodySpring.chase(&target, 12000, 0.76, 0.96, self.poseStep);
        self.bodyPose = target;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(0.4, self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const hipY = self.rest[ROOT].y;

        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.5);
        const stunAmt = self.stunAmount();

        const m = self.moving * (1.0 - dk);
        const pel = heromod.pelvisChannels(self.phase, m, self.fwdB, self.latB, A_PROT);
        const bob = pel.bob;
        const sway = pel.sway;
        const prot = pel.prot;
        const dip = pel.dip;

        var wx: [N]rl.Matrix = undefined;
        const collapse = mathx.lerpF(hipY, 0.16 * H, dk);
        const heave = self.heaveAmt();
        const gather = self.dashGather();
        const fly = self.dashFly();
        const landAbs = self.dashLand();
        const dashLoad = DASH_COIL * gather + DASH_ABSORB * landAbs;
        const crouch = CROUCH_HEAVE * heave + CROUCH_STUN * stunAmt + dashLoad + 40 * self.biteLunge();
        const o = self.idleSway(m, dk);
        // The base skulk is DEALT, not authored (5..9.5 deg): three of one warband stand three ways.
        const slouch = (5.0 + 4.5 * o.deal) + 1.8 * o.br + 4.0 * m + PELVIS_SHARE * (46.0 * heave + BITE_FOLD * self.biteLunge()) +
            16.0 * dk;
        const sag = legSink(crouch);
        const pelvY = if (dead) collapse else hipY + bob + 0.006 * H * o.br - dip - sag;
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = 8.0 * dk + 1.6 * o.rock,
            .pitch = slouch,
            .prot = prot,
            .sway = sway,
            .pelvY = pelvY,
            .lift = sink + self.hop,
        }, facingDeg, self.pos);

        if (dead) {
            heromod.deadLegs(&wx, self.rest, solePatches, self.pos.y + sink + self.hop, self.facing, dk);
        } else if (self.state == .dash or crouch > 0.5 or self.moving < 0.25) {
            self.plantedLegs(&wx, fly);
        } else {
            heromod.foeLegPair(&wx, &self.rest, self.pos.y, self.phase, m, 0, self.fwdB, self.latB, solePatches);
        }
        self.poseUpper(&wx, dk, stunAmt, prot, o);
        heromod.deflectUpper(&wx, self.deflect.spring.v, self.facing, self.chopLeftHand);
        self.xf = wx;
        self.poseJaw();
        self.poseEars(dk, stunAmt);
        self.poseTail(dk, stunAmt);
        if (self.role == .berserker) {
            self.xf[KIT] = self.axeFrame(false);
            const edges = [2][2]rl.Vector3{ self.axeEdge(true), self.axeEdge(false) };
            self.axeWas = self.axeIs orelse edges;
            self.axeIs = edges;
        } else if (self.role == .priest) {
            const grip = gripAt(H);
            const turn = mul3(tr(-grip.x, -grip.y, -grip.z), rx(mathx.lerpF(72, 156, self.priestCast.v)), tr(grip.x, grip.y, grip.z));
            self.xf[KIT] = mul(turn, self.xf[WRR]);
            if (dead) self.xf[KIT] = foe.restOnFloor(self.xf[KIT], grip, v3(grip.x, grip.y - 0.115 * H, grip.z), self.pos.y + sink + 0.018 * H * fs);
        }
        if (self.role == .slinger) {
            self.xf[KIT] = self.slingFrame();
            if (dead) self.xf[KIT] = foe.restOnFloor(self.xf[KIT], gripAt(H), slingPouch(), self.pos.y + sink + 0.023 * H * fs);
            const edge = self.mouthEdge();
            self.mouthWas = self.mouthIs orelse edge;
            self.mouthIs = edge;
        }
        self.poseSeated = true;
    }

    fn plantedLegs(self: *const Kobold, wx: *[N]rl.Matrix, fly: f32) void {
        const fs = foe.rigScale(self.scale, self.fade);
        const body = mul3(scaleM(fs, fs, fs), ry(mathx.degrees(self.facing)), heromod.rootAt(self.pos));
        const forward = mathx.headingDir(self.facing);
        for ([_][3]usize{ .{ HIPL, KNEEL, ANKL }, .{ HIPR, KNEER, ANKR } }, 0..) |leg, side| {
            const lead = (side == 0) == self.dashLeadIsLeft();
            const ankle = foe.markOn(body, v3(self.rest[leg[0]].x, solePatches[side].drop + self.hop / @max(fs, 0.001) + 0.12 * H * fly, (if (lead) @as(f32, 0.22) else -0.20) * H * fly));
            heromod.legTo(wx, self.rest, leg[0], leg[1], leg[2], ankle, forward, v3(0, -1, 0), forward);
        }
    }

    fn poseJaw(self: *Kobold) void {
        const a = GAPE_DEG * self.gape();
        self.jawXf = mul(mul3(
            tr(-JAW_PIVOT.x, -JAW_PIVOT.y, -JAW_PIVOT.z),
            rx(a),
            tr(JAW_PIVOT.x, JAW_PIVOT.y, JAW_PIVOT.z),
        ), self.xf[SKULL]);
    }

    fn poseEars(self: *Kobold, dk: f32, stunAmt: f32) void {
        const m = self.moving;
        const pin = @max(stunAmt, self.heaveAmt(), self.biteLunge(), self.dashFly(), dk);
        for (earSides, 0..) |side, i| {
            const root = earRoot(side);
            const listen = art.glance(self.elapsed * 0.85, self.seed + side * 0.16);
            const tick = self.elapsed * 1.83 + self.seed * 8.1 + side * 1.9;
            const flick = mathx.smoothstep(0.978, 1, mathx.sinf(tick)) - 0.41 * mathx.smoothstep(0.964, 1, mathx.sinf(tick - 0.33));
            const bounce = mathx.sinf(2 * std.math.tau * self.phase - 0.63 + side * 0.23);
            const carry = switch (self.role) {
                .berserker => -8 + 5 * side - 0.55 * self.chopThrow(),
                .priest => 3 + 11 * self.priestCast.v,
                .slinger => 9 * side + 4 - 19 * self.slingArmSpring.s[4].v,
            };
            const tilt = mathx.lerpF(carry + 6 * bounce * m + (7 * listen - 19 * flick) * (1 - m), -42, pin);
            const sweep = mathx.lerpF(8 + 10 * listen, 38, pin);
            self.earXf[i] = mul(mul3(rz(side * tilt), ry(side * sweep), tr(root.x, root.y, root.z)), self.xf[SKULL]);
        }
    }

    fn poseTail(self: *Kobold, dk: f32, stunAmt: f32) void {
        const twoPi = std.math.tau;
        const m = self.moving * (1.0 - dk);
        const clamp = (34.0 * stunAmt + 26.0 * dk + 22.0 * self.heaveAmt()) / TAIL_N;
        const swayAmp = (6.0 + 12.0 * m) + self.tailWhip;
        var acc = mul(tr(TAIL_ROOT.x, TAIL_ROOT.y, TAIL_ROOT.z), self.xf[ROOT]);
        for (0..TAIL_N) |i| {
            const fi = @as(f32, @floatFromInt(i));
            const lagPh = self.phase - fi * 0.085;
            const flick = art.glance(self.elapsed * 1.4 - fi * 0.17, self.seed);
            const yaw = 2.2 * fi * flick * (1 - m) * (1 - dk) + swayAmp * mathx.sinf(twoPi * lagPh) * (0.45 + 0.16 * fi);
            const pitch = (if (i == 0) TAIL_SET else TAIL_CURL) + clamp + 3.0 * mathx.sinf(twoPi * 2.0 * lagPh) * m;
            acc = mul(mul(rx(-pitch), ry(yaw)), acc);
            self.tailXf[i] = acc;
            acc = mul(tr(0, 0, -TAIL_SEG * H), acc);
        }
    }

    fn stunAmount(self: *const Kobold) f32 {
        return self.bodyPose[1];
    }
    fn heaveAmt(self: *const Kobold) f32 {
        return self.bodyPose[0];
    }
    fn chopTwist(self: *const Kobold) f32 {
        return self.bodyPose[2];
    }
    fn chopThrow(self: *const Kobold) f32 {
        return self.bodyPose[3];
    }

    fn axeFrame(self: *const Kobold, left: bool) rl.Matrix {
        const grip = gripAt(H);
        const tilt = self.zerkArms[if (left) 4 else 5];
        const turn = mul3(tr(-grip.x, -grip.y, -grip.z), rx(tilt), tr(grip.x, grip.y, grip.z));
        const axe = mul(turn, self.xf[if (left) WRL else WRR]);
        if (self.state != .dead) return axe;
        const floor = self.pos.y + foe.rigSink(0.4, self.scale, self.fade);
        return foe.restOnFloor(axe, grip, v3(0, grip.y + AXE_HAFT * H, grip.z), floor + 0.084 * H * self.scale);
    }

    fn axeEdge(self: *const Kobold, left: bool) [2]rl.Vector3 {
        const xf = self.axeFrame(left);
        const x = (if (left) @as(f32, -0.125) else 0.125) * H;
        const y = (AXE_HAFT - 0.056) * H;
        return .{ foe.markOn(xf, v3(x, y - 0.068 * H, 0.028 * H)), foe.markOn(xf, v3(x, y + 0.068 * H, 0.028 * H)) };
    }

    fn weaponTouches(self: *const Kobold, hero: rl.Vector3) bool {
        if (self.role == .slinger) return foe.weaponReaches(self.mouthWas, self.mouthEdge(), hero, 0.027 * H * self.scale + foe.HERO_R);
        if (self.role != .berserker) return false;
        return foe.weaponReaches(self.axeWas[if (self.chopLeftHand) 0 else 1], self.axeEdge(self.chopLeftHand), hero, 0.025 * H * self.scale + foe.HERO_R);
    }

    fn stunAmountTarget(self: *const Kobold) f32 {
        return foe.stunShape(self, recoil);
    }
    fn heaveAmtTarget(self: *const Kobold) f32 {
        if (self.state != .heave) return 0;
        const u = mathx.clampF(self.t / ZERK_RECOVER, 0, 1);
        return mathx.pulse(u, 0, 0.16, 0.78, 1.0);
    }

    /// THE CHOP'S TRUNK COIL, in degrees of yaw: −1 wound AWAY from the live hand, +1 whipped through past it.
    fn chopTwistTarget(self: *const Kobold) f32 {
        if (self.state != .chop) return 0;
        const sign: f32 = if (self.chopLeftHand) -1 else 1;
        return sign * anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.36, .v = 28 }, .{ .t = 0.51, .v = 28, .ease = .hold }, .{ .t = 0.69, .v = -22, .ease = .accel }, .{ .t = 0.85, .v = -26, .ease = .decel }, .{ .t = 1, .v = 0 } }, self.t / ZERK_CHOP);
    }

    fn chopThrowTarget(self: *const Kobold) f32 {
        if (self.state != .chop) return 0;
        return anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.36, .v = -9 }, .{ .t = 0.51, .v = -9, .ease = .hold }, .{ .t = 0.70, .v = 22, .ease = .accel }, .{ .t = 0.86, .v = 25, .ease = .decel }, .{ .t = 1, .v = 0 } }, self.t / ZERK_CHOP);
    }

    fn biteLunge(self: *const Kobold) f32 {
        return self.bodyPose[4];
    }

    fn biteLungeTarget(self: *const Kobold) f32 {
        if (self.state != .bite) return 0;
        return anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.51, .v = 0, .ease = .hold }, .{ .t = 0.65, .v = 1, .ease = .accel }, .{ .t = 0.76, .v = 1.08 }, .{ .t = 0.94, .v = -0.06 }, .{ .t = 1, .v = 0 } }, self.t / BITE_DUR);
    }

    fn biteGapeTarget(self: *const Kobold) f32 {
        if (self.state != .bite) return 0;
        return anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.35, .v = 0.9 }, .{ .t = 0.53, .v = 1, .ease = .hold }, .{ .t = 0.68, .v = 0, .ease = .accel }, .{ .t = 1, .v = 0 } }, self.t / BITE_DUR);
    }
    fn dashGather(self: *const Kobold) f32 {
        if (self.state != .dash) return 0;
        return mathx.pulse(self.t, 0, DASH_GATHER * 0.8, DASH_GATHER, DASH_GATHER + DASH_FLIGHT * 0.22);
    }
    fn dashFly(self: *const Kobold) f32 {
        if (self.state != .dash) return 0;
        return mathx.pulse(dashU(self.t), 0, 0.22, 0.74, 1.0);
    }
    fn dashLand(self: *const Kobold) f32 {
        if (self.state != .dash) return 0;
        const a = DASH_GATHER + DASH_FLIGHT;
        return mathx.pulse(self.t, a - DASH_FLIGHT * 0.18, a + DASH_LAND * 0.25, a + DASH_LAND * 0.45, a + DASH_LAND);
    }
    fn dashLeadIsLeft(self: *const Kobold) bool {
        return heromod.leftLeads(self.dashPhase);
    }

    fn biteCoil(self: *const Kobold) f32 {
        return self.bodyPose[5];
    }

    fn biteCoilTarget(self: *const Kobold) f32 {
        if (self.state != .bite) return 0;
        return anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.26, .v = 1 }, .{ .t = 0.51, .v = 1, .ease = .hold }, .{ .t = 0.64, .v = 0, .ease = .accel }, .{ .t = 1, .v = 0 } }, self.t / BITE_DUR);
    }
    fn poseUpper(self: *Kobold, wx: *[N]rl.Matrix, dk: f32, stunAmt: f32, prot: f32, o: anytype) void {
        const twoPi = std.math.tau;
        const ph = self.phase;
        const m = self.moving * (1.0 - dk);
        const heave = self.heaveAmt();

        const nod = 3.6 * mathx.sinf(2.0 * twoPi * ph) * m;
        const counter = -0.62 * prot;
        const lunge = self.biteLunge();
        const coil = self.biteCoil();
        const fold = 46.0 * heave + BITE_FOLD * lunge - BITE_ARCH * coil + DASH_LEAN * self.dashFly();
        const gasp = 9.0 * heave * mathx.sinf(twoPi * 2.4 * self.t);
        const spineExtra = 14.0 * dk - 30.0 * stunAmt;
        const twist = self.chopTwist();
        const throwF = self.chopThrow();
        setLocal(wx, SPINE, self.rest, mul3(
            rx(nod + fold + gasp + 1.7 * o.br + spineExtra * 0.5 + throwF * 0.45),
            ry(counter * 0.45 + twist * 0.40),
            rz(1.4 * mathx.sinf(twoPi * ph) * m + 0.9 * o.rock),
        ));
        setLocal(wx, CHEST, self.rest, mul3(
            rx(nod * 0.6 + 0.65 * fold + gasp * 0.7 + 1.2 * o.brLag + spineExtra * 0.5 + throwF * 0.55),
            ry(counter * 0.55 + twist * 0.60),
            rz(-1.0 * mathx.sinf(twoPi * ph) * m - 0.7 * o.rock),
        ));

        const headYaw = -counter * 0.5 + 6.0 * mathx.sinf(self.elapsed * 0.7 + self.seed * 6.0) * (1.0 - m);
        const headPitch = -3.0 - nod * 0.8 + 34.0 * heave - 52.0 * stunAmt + 26.0 * dk - BITE_GAZE * lunge + 10.0 * coil - throwF * 0.3;
        setLocal(wx, NECK, self.rest, mul(rx(headPitch * 0.45), ry(headYaw * 0.4)));
        setLocal(wx, SKULL, self.rest, mul3(rx(headPitch * 0.55), ry(headYaw * 0.6), rz(-1.8 * mathx.sinf(twoPi * ph) * m + (if (self.role == .slinger) @as(f32, 8) else 3) * art.glance(self.elapsed, self.seed) * (1 - m) * (1 - dk))));

        const swing = 22.0 * m;
        const lag = 0.125;
        const shL = -swing * mathx.cosf(twoPi * ph) + 3.0 * o.brLag + 1.2 * o.rock;
        const shR = -swing * mathx.cosf(twoPi * (ph + 0.5)) - 2.4 * o.brLag + 1.5 * o.rock;
        const elL = 24.0 + 24.0 * mathx.maxF(0, -mathx.cosf(twoPi * (ph - lag))) * m + 4.5 * mathx.maxF(0, o.br);
        const elR = 24.0 + 24.0 * mathx.maxF(0, -mathx.cosf(twoPi * (ph + 0.5 - lag))) * m + 3.2 * mathx.maxF(0, -o.br);
        const abd = 13.0;

        switch (self.role) {
            .berserker => self.poseZerk(wx, shL, shR, elL, elR, abd, heave, dk, stunAmt),
            .priest => self.posePriest(wx, shL, shR, elL, elR, abd, dk, stunAmt),
            .slinger => self.poseSlinger(wx, shL, shR, elL, elR, abd, dk, stunAmt),
        }
    }

    fn poseZerk(self: *Kobold, wx: *[N]rl.Matrix, shL: f32, shR: f32, elL: f32, elR: f32, abd: f32, heave: f32, dk: f32, stunAmt: f32) void {
        var aL = shL;
        var aR = shR;
        var eL = elL;
        var eR = elR;
        var abdL = abd;
        var abdR = abd;
        const carry = 134.0 + 6.0 * mathx.sinf(self.phase * std.math.tau - 0.7) * self.moving;
        var tiltL = carry;
        var tiltR = 266.0 - carry;
        if (self.state == .chop) {
            const u = mathx.clampF(self.t / ZERK_CHOP, 0, 1);
            const active = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.36, .v = -145 }, .{ .t = 0.51, .v = -145, .ease = .hold }, .{ .t = 0.69, .v = -60, .ease = .accel }, .{ .t = 0.85, .v = -48, .ease = .decel }, .{ .t = 1, .v = 0 } }, u);
            const elbow = anim.keyAt(&.{ .{ .t = 0, .v = 24 }, .{ .t = 0.36, .v = 95 }, .{ .t = 0.51, .v = 95, .ease = .hold }, .{ .t = 0.69, .v = 18, .ease = .accel }, .{ .t = 0.85, .v = 16, .ease = .decel }, .{ .t = 1, .v = 24 } }, u);
            const ready = if (self.chopLeftHand) tiltL else tiltR;
            const tilt = anim.keyAt(&.{ .{ .t = 0, .v = ready }, .{ .t = 0.36, .v = 180 }, .{ .t = 0.51, .v = 180, .ease = .hold }, .{ .t = 0.69, .v = 200, .ease = .accel }, .{ .t = 0.85, .v = 214, .ease = .decel }, .{ .t = 1, .v = ready } }, u);
            const cross = anim.keyAt(&.{ .{ .t = 0, .v = abd }, .{ .t = 0.51, .v = abd, .ease = .hold }, .{ .t = 0.69, .v = -20, .ease = .accel }, .{ .t = 0.85, .v = -16, .ease = .decel }, .{ .t = 1, .v = abd } }, u);
            const off = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.42, .v = -65 }, .{ .t = 0.77, .v = -100 }, .{ .t = 1, .v = 0 } }, u);
            if (self.chopLeftHand) {
                aL = active; eL = elbow; tiltL = tilt; abdL = cross; aR = off; eR = 65;
            } else {
                aR = active; eR = elbow; tiltR = tilt; abdR = cross; aL = off; eL = 65;
            }        } else if (heave > 0.01) {
            const swingLoose = 9.0 * heave * mathx.sinf(std.math.tau * 1.2 * self.t);
            aL = 30.0 * heave + swingLoose;
            aR = 30.0 * heave - swingLoose;
            eL = 18.0 + 14.0 * heave;
            eR = 18.0 + 14.0 * heave;
        } else if (self.state == .dash) {
            const f = self.dashFly();
            aL = 26.0 + DASH_ARM_BACK * f;
            aR = 26.0 + DASH_ARM_BACK * f * 0.82;
            eL = 30.0 + 46.0 * f;
            eR = 30.0 + 38.0 * f;
        }
        var arms = [8]f32{ aL, aR, eL, eR, tiltL, tiltR, abdL, abdR };
        if (!self.poseSeated) self.zerkArmSpring.seat(arms);
        self.zerkArmSpring.chase(&arms, if (self.state == .chop) 16000 else 7500, 0.76, 0.96, self.poseStep);
        self.zerkArms = arms;
        aL = arms[0]; aR = arms[1]; eL = arms[2]; eR = arms[3]; abdL = arms[6]; abdR = arms[7];
        const flail = 52.0 * stunAmt + 40.0 * dk;
        setLocal(wx, SHL, self.rest, mul3(rx(aL - flail * 0.78), ry(-8.0 - 14.0 * stunAmt), rz(abdL + 20.0 * stunAmt)));
        setLocal(wx, ELL, self.rest, rx(-eL - 18.0 * stunAmt));
        setLocal(wx, WRL, self.rest, rx(-8.0));
        setLocal(wx, SHR, self.rest, mul3(rx(aR - flail), ry(8.0 + 18.0 * stunAmt), rz(-abdR - 26.0 * stunAmt)));
        setLocal(wx, ELR, self.rest, rx(-eR - 26.0 * stunAmt));
        setLocal(wx, WRR, self.rest, rx(-8.0));
        setLocal(wx, KIT, self.rest, rl.math.matrixIdentity());
    }

    fn posePriest(self: *Kobold, wx: *[N]rl.Matrix, shL: f32, shR: f32, elL: f32, elR: f32, abd: f32, dk: f32, stunAmt: f32) void {
        const target = if (self.state == .cast) anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.34, .v = 0.88 }, .{ .t = 0.52, .v = 1.04 }, .{ .t = 0.66, .v = 1 }, .{ .t = 1, .v = 1, .ease = .hold } }, self.t / CAST_DUR) else 0;
        if (!self.poseSeated) self.priestCast.set(target);
        const c = self.priestCast.step(target, 6500, 0.76, self.poseStep);
        const flail = 28.0 * stunAmt + 20.0 * dk;
        const aR = mathx.lerpF(shR - 14.0, -112.0, c);
        const eR = mathx.lerpF(elR, 34.0, c);
        const aL = mathx.lerpF(shL, -74.0, c);
        const eL = mathx.lerpF(elL, 82.0, c);
        setLocal(wx, SHL, self.rest, mul3(rx(aL - flail * 0.78), ry(mathx.lerpF(-6.0, -34.0, c)), rz(abd * (1.0 - 0.5 * c) + 18.0 * stunAmt)));
        setLocal(wx, ELL, self.rest, rx(-eL - 16.0 * stunAmt));
        setLocal(wx, WRL, self.rest, rx(-6.0));
        setLocal(wx, SHR, self.rest, mul3(rx(aR - flail), ry(mathx.lerpF(6.0, 16.0, c)), rz(-abd * (1.0 - 0.4 * c) - 24.0 * stunAmt)));
        setLocal(wx, ELR, self.rest, rx(-eR - 22.0 * stunAmt));
        setLocal(wx, WRR, self.rest, rx(-10.0 - 16.0 * c));
        setLocal(wx, KIT, self.rest, rl.math.matrixIdentity());
    }

    fn poseSlinger(self: *Kobold, wx: *[N]rl.Matrix, shL: f32, shR: f32, elL: f32, elR: f32, abd: f32, dk: f32, stunAmt: f32) void {
        const u = self.t / WHIRL_DUR;
        const lift = if (self.state == .whirl) anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.26, .v = 1 }, .{ .t = 0.88, .v = 1, .ease = .hold }, .{ .t = 1, .v = 0.8 } }, u) else 0;
        var arms = [5]f32{ mathx.lerpF(shR, -116, lift), mathx.lerpF(elR, 28, lift), mathx.lerpF(shL, -26, lift), mathx.lerpF(elL, 68, lift), lift };
        if (!self.poseSeated) self.slingArmSpring.seat(arms);
        self.slingArmSpring.chase(&arms, 6500, 0.76, 0.95, self.poseStep);
        const spin = if (self.state == .whirl) self.slingTurn + 720 * mathx.smoothstep(0.16, 0.97, u) else self.slingTurn;
        _ = self.slingSpin.step(spin, 16000, 0.82, self.poseStep);
        const snap = self.biteLunge();
        const flail = 46.0 * stunAmt + 36.0 * dk;
        setLocal(wx, SHL, self.rest, mul3(rx(arms[2] + BITE_ARM_BACK * snap - flail * 0.78), ry(-6.0 - 12.0 * stunAmt), rz(abd + 18.0 * stunAmt - BITE_ARM_TUCK * snap)));
        setLocal(wx, ELL, self.rest, rx(-arms[3] - 34 * snap - 16.0 * stunAmt));
        setLocal(wx, WRL, self.rest, rx(-6.0));
        setLocal(wx, SHR, self.rest, mul3(rx(arms[0] + BITE_ARM_BACK * snap - flail), ry(8.0 + 16.0 * stunAmt), rz(-abd - 20 * arms[4] - 24.0 * stunAmt + BITE_ARM_TUCK * snap)));
        setLocal(wx, ELR, self.rest, rx(-arms[1] - 34 * snap - 22.0 * stunAmt));
        setLocal(wx, WRR, self.rest, rx(-8.0));
        setLocal(wx, KIT, self.rest, rl.math.matrixIdentity());
    }
    pub fn gape(self: *const Kobold) f32 {
        if (self.role == .slinger) return @max(0, self.bodyPose[6]) + @max(0, self.stunAmount()) * 0.7;
        if (self.state == .chop) {
            const u = mathx.clampF(self.t / ZERK_CHOP, 0, 1);
            return 0.62 * mathx.pulse(u, 0, ZERK_HIT_A, ZERK_HIT_B, 1.0);
        }
        if (self.state == .dash) return 0.75 * mathx.sinf(dashU(self.t) * std.math.pi);
        if (self.state == .heave) return 0.85 * self.heaveAmt();
        if (self.state == .stunlight or self.state == .stunheavy) return 0.7 * self.stunAmount();
        if (self.state == .dead) return 0.55 * mathx.smoothstep(0, 0.3, self.t / DEATH_DUR);
        return 0;
    }

    pub fn draw(self: *const Kobold, model: *const Model) void {
        model.draw(self);
    }
};


const STAND_PELT: f32 = 0.04;
const STAND_MANE: f32 = 0.085;

fn furInto(b: *Builder, a: rl.Vector3, bb: rl.Vector3, r: f32, n: i32, rng: *mathx.Rng, col: rl.Color, stand: f32) void {
    const axis = mathx.normV(mathx.subV(bb, a));
    const seed = if (@abs(axis.y) < 0.99) v3(0, 1, 0) else v3(1, 0, 0);
    const u = mathx.normV(mathx.crossV(axis, seed));
    const w = mathx.normV(mathx.crossV(axis, u));
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const t = rng.range(0.10, 0.94);
        const p = mathx.lerpV(a, bb, t);
        const ang = rng.angle();
        const dir = mathx.addV(mathx.scaleV(u, mathx.cosf(ang)), mathx.scaleV(w, mathx.sinf(ang)));
        const thick = r * rng.range(0.20, 0.32);
        const c = mathx.addV(p, mathx.scaleV(dir, r * (1.0 + stand) - thick));
        const half = r * rng.range(0.30, 0.62) * (1.0 + stand);
        const lie = mathx.normV(mathx.addV(mathx.scaleV(axis, rng.range(0.6, 1.0)), mathx.scaleV(dir, rng.signed() * 0.45)));
        const root = mathx.addV(c, mathx.scaleV(lie, -half));
        const end = mathx.addV(c, mathx.scaleV(lie, half * 1.45));
        const across = mathx.crossV(dir, axis);
        art.plume(b, root, mathx.addV(c, mathx.scaleV(dir, thick * 1.3)), end, mathx.scaleV(across, thick * 1.4), col, mathx.lerpColor(col, FUR_LT, rng.range(0.2, 0.7)));
    }
}

const SNOUT_LEN = 0.070;
const SNOUT_DROP = 0.014;
const JAW_PIVOT = v3(0, 0.020 * H, -0.006 * H);
const GAPE_DEG: f32 = 34.0;

const earSides = [_]f32{ -1, 1 };

fn earRoot(side: f32) rl.Vector3 {
    return v3(side * 0.041 * H, 0.028 * H, 0);
}

fn earTip(side: f32) rl.Vector3 {
    return v3(side * 0.103 * H, (0.086 + side * 0.013) * H, -0.055 * H);
}

fn earMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    const tip = earTip(side);
    const bend = v3(side * 0.069 * H, 0.026 * H, 0.004 * H);
    const width = v3(-side * 0.024 * H, 0.043 * H, 0);
    art.plume(&b, mathx.zero3, bend, tip, width, FUR_LT, FUR_DK);
    art.plume(&b, v3(0, 0, 0.010 * H), mathx.addV(bend, v3(0, 0, 0.012 * H)), v3(tip.x * 0.86, tip.y * 0.84, tip.z * 0.54), mathx.scaleV(width, 0.58), MUZZLE, FUR_DK);
    b.addBlob(v3(side * 0.014 * H, 0.005 * H, -0.002 * H), v3(0.023 * H, 0.019 * H, 0.017 * H), 5, 8, FUR);
    art.plume(&b, v3(side * 0.006 * H, 0, 0), v3(side * 0.048 * H, -0.012 * H, 0), v3(side * 0.077 * H, -0.010 * H, -0.024 * H), v3(0, 0.011 * H, 0), FUR, FUR_LT);
    return b.toMesh();
}

fn skullMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x4B0B01D);
    const s = H;
    b.addBlob(v3(0, 0.032 * s, 0.004 * s), v3(0.066 * s, 0.058 * s, 0.070 * s), 8, 14, FUR);
    b.addBlob(v3(0, 0.020 * s, -0.040 * s), v3(0.054 * s, 0.048 * s, 0.040 * s), 7, 12, FUR_DK);
    b.addCapsule(v3(-0.050 * s, 0.044 * s, 0.044 * s), v3(0.050 * s, 0.044 * s, 0.044 * s), 0.017 * s, 0.017 * s, 7, FUR_LT);
    for ([_]f32{ -1, 1 }) |side| {
        b.addBlob(v3(side * 0.044 * s, 0.016 * s, 0.022 * s), v3(0.024 * s, 0.026 * s, 0.030 * s), 6, 11, FUR);
    }
    const noseZ = (0.040 + SNOUT_LEN) * s;
    b.addCapsule(v3(0, 0.024 * s, 0.040 * s), v3(0, 0.024 * s - SNOUT_DROP * s, noseZ), 0.040 * s, 0.030 * s, 9, MUZZLE);
    b.addCapsule(v3(0, 0.042 * s, 0.046 * s), v3(0, 0.036 * s - SNOUT_DROP * s, noseZ - 0.004 * s), 0.024 * s, 0.017 * s, 7, FUR_DK);
    b.addBlob(v3(0, 0.028 * s - SNOUT_DROP * s, noseZ + 0.006 * s), v3(0.022 * s, 0.018 * s, 0.014 * s), 7, 12, NOSE);
    for ([_]f32{ -1, 1 }) |side| {
        b.addBlob(v3(side * 0.020 * s, 0.008 * s - SNOUT_DROP * s * 0.5, noseZ - 0.030 * s), v3(0.0062 * s, 0.015 * s, 0.0062 * s), 2, 5, TOOTH);
        b.addBlob(v3(side * 0.015 * s, 0.012 * s - SNOUT_DROP * s * 0.5, noseZ - 0.014 * s), v3(0.0042 * s, 0.009 * s, 0.0042 * s), 2, 4, TOOTH);
    }
    for ([_]f32{ -1, 1 }) |side| {
        b.addBlob(v3(side * 0.037 * s, 0.037 * s, 0.054 * s), v3(0.018 * s, 0.014 * s, 0.015 * s), 7, 12, EYE);
        b.addBlob(v3(side * 0.035 * s, 0.036 * s, 0.067 * s), v3(0.005 * s, 0.010 * s, 0.004 * s), 5, 8, NOSE);
    }
    for ([_]f32{ -1, 1 }) |side| {
        const cheek = v3(side * 0.045 * s, 0.014 * s, 0.038 * s);
        art.plume(&b, cheek, v3(side * 0.068 * s, 0.006 * s, 0.021 * s), v3(side * 0.090 * s, -0.016 * s, 0.003 * s), v3(0, 0.015 * s, 0), FUR_LT, FUR);
        b.addCapsule(v3(side * 0.022 * s, 0.045 * s, 0.063 * s), v3(side * 0.055 * s, (0.056 + side * 0.003) * s, 0.045 * s), 0.006 * s, 0.010 * s, 8, FUR_DK);
        b.addBlob(v3(side * 0.012 * s, 0.029 * s - SNOUT_DROP * s, noseZ + 0.016 * s), v3(0.006 * s, 0.004 * s, 0.004 * s), 5, 8, NOSE);
        b.addCapsule(v3(side * 0.026 * s, 0.015 * s - SNOUT_DROP * s, noseZ - 0.016 * s), v3(side * 0.032 * s, -0.009 * s - SNOUT_DROP * s, noseZ - 0.011 * s), 0.006 * s, 0.0018 * s, 7, TOOTH);
    }
    furInto(&b, v3(-0.036 * s, 0.004 * s, -0.026 * s), v3(0.036 * s, 0.004 * s, -0.026 * s), 0.040 * s, 16, &rng, FUR, STAND_MANE);
    for ([_]f32{ -1, 1 }) |side| {
        furInto(&b, v3(side * 0.040 * s, 0.030 * s, 0.010 * s), v3(side * 0.050 * s, 0.000 * s, -0.030 * s), 0.026 * s, 9, &rng, FUR_DK, STAND_MANE);
    }
    return b.toMesh();
}

fn jawMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x9A4);
    const s = H;
    const noseZ = (0.040 + SNOUT_LEN) * s;
    b.addCapsule(v3(0, 0.004 * s, 0.036 * s), v3(0, 0.002 * s - SNOUT_DROP * s * 0.7, noseZ - 0.018 * s), 0.028 * s, 0.019 * s, 8, MUZZLE);
    b.addBlob(v3(0, 0.010 * s, 0.006 * s), v3(0.030 * s, 0.020 * s, 0.026 * s), 4, 7, FUR_DK);
    for ([_]f32{ -1, 1 }) |side| {
        b.addBlob(v3(side * 0.018 * s, 0.016 * s, noseZ - 0.034 * s), v3(0.0058 * s, 0.014 * s, 0.0058 * s), 2, 5, TOOTH);
        b.addBlob(v3(side * 0.013 * s, 0.014 * s, noseZ - 0.020 * s), v3(0.0040 * s, 0.008 * s, 0.0040 * s), 2, 4, TOOTH);
    }
    furInto(&b, v3(-0.020 * s, 0.000 * s, 0.010 * s), v3(0.020 * s, 0.000 * s, 0.010 * s), 0.022 * s, 6, &rng, FUR_DK, STAND_PELT);
    return b.toMesh();
}

fn neckMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x4EC0);
    const s = H;
    b.addCapsule(v3(0, 0, 0), v3(0, 0.048 * s, 0.010 * s), 0.050 * s, 0.044 * s, 8, FUR);
    furInto(&b, v3(0, 0.004 * s, -0.006 * s), v3(0, 0.046 * s, -0.006 * s), 0.058 * s, 34, &rng, FUR, STAND_MANE);
    furInto(&b, v3(0, 0.010 * s, -0.016 * s), v3(0, 0.040 * s, -0.016 * s), 0.062 * s, 26, &rng, FUR_DK, STAND_MANE);
    furInto(&b, v3(-0.062 * s, 0.006 * s, -0.010 * s), v3(0.062 * s, 0.006 * s, -0.010 * s), 0.034 * s, 22, &rng, FUR_LT, STAND_MANE);
    return b.toMesh();
}

fn pelvisMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xBE17);
    const s = H;
    b.addBlob(v3(0, 0.014 * s, 0), v3(0.092 * s, 0.066 * s, 0.076 * s), 5, 9, FUR);
    b.addCube(v3(0, 0.030 * s, 0), v3(0.170 * s, 0.026 * s, 0.132 * s), HIDE);
    b.addCube(v3(0, 0.030 * s, 0.070 * s), v3(0.044 * s, 0.034 * s, 0.014 * s), HIDE_LT);
    furInto(&b, v3(-0.062 * s, 0.006 * s, -0.028 * s), v3(0.062 * s, 0.006 * s, -0.028 * s), 0.050 * s, 14, &rng, FUR_DK, STAND_PELT);
    return b.toMesh();
}

fn loinMesh(r: Role) rl.Mesh {
    var b = Builder.figure();
    const col = fabric(r);
    b.setMat(.cloth);
    propart.clothInto(&b, &.{
        .{ -0.008, -0.135, 0.004, 0.207, 0.147 },
        .{ 0, -0.065, 0, 0.199, 0.140 },
        .{ 0, 0.004, 0, 0.183, 0.127 },
        .{ 0, 0.030, 0, 0.131, 0.108 },
    }, 0xBE17, col[1], col[0], .{ .ragged = true, .hemLo = -0.034, .hemHi = 0.031, .scale = H, .sides = 27, .fold = 0.057, .mix = 0.8 });
    b.addBlob(v3(0, 0.019 * H, 0), v3(0.177 * H, 0.020 * H, 0.133 * H), 6, 19, HIDE);
    b.setMat(.leather);
    b.addCapsule(v3(-0.077 * H, 0.023 * H, 0.113 * H), v3(-0.093 * H, -0.115 * H, 0.136 * H), 0.014 * H, 0.011 * H, 7, HIDE);
    b.addBlob(v3(-0.076 * H, 0.021 * H, 0.119 * H), v3(0.026 * H, 0.020 * H, 0.012 * H), 6, 10, HIDE_LT);
    for (0..3) |j| {
        const u = @as(f32, @floatFromInt(j));
        const x = 0.026 + 0.033 * u;
        b.addCapsule(v3(x * H, 0.018 * H, (0.128 - 0.009 * u) * H), v3((x + 0.013) * H, (-0.062 + 0.014 * u) * H, (0.154 - 0.008 * u) * H), 0.013 * H, 0.005 * H, 7, TOOTH);
    }
    return b.toMesh();
}

fn clothLoft(b: *Builder, rings: []const [5]f32, seed: u64, ragged: bool) void {
    propart.clothInto(b, rings, seed, fabric(.priest)[0], fabric(.priest)[1], .{ .ragged = ragged, .scale = H });
}

fn hatMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.cloth);
    b.addBlob(v3(0, 0.060 * H, 0.006 * H), v3(0.073 * H, 0.013 * H, 0.073 * H), 5, 16, fabric(.priest)[1]);
    clothLoft(&b, &.{
        .{ 0, 0.059, 0.006, 0.061, 0.061 },
        .{ 0.003, 0.091, 0.007, 0.052, 0.049 },
        .{ 0.014, 0.128, 0.011, 0.037, 0.036 },
        .{ 0.038, 0.161, 0.018, 0.024, 0.023 },
        .{ 0.066, 0.179, 0.024, 0.013, 0.014 },
        .{ 0.082, 0.170, 0.030, 0.006, 0.007 },
    }, 0x4A7, false);
    b.addBlob(v3(0.082 * H, 0.170 * H, 0.030 * H), v3(0.007 * H, 0.008 * H, 0.008 * H), 4, 8, fabric(.priest)[0]);
    b.addBlob(v3(-0.058 * H, 0.030 * H, 0.020 * H), v3(0.008 * H, 0.016 * H, 0.008 * H), 3, 5, TOOTH);
    return b.toMesh();
}

fn robeMesh(skirt: bool) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.cloth);
    if (skirt) {
        clothLoft(&b, &.{
            .{ 0.004, -0.208, 0.004, 0.218, 0.204 },
            .{ 0.002, -0.106, 0, 0.205, 0.191 },
            .{ 0, 0.014, 0, 0.188, 0.168 },
            .{ 0, 0.172, 0, 0.148, 0.144 },
        }, 0x0BE, true);
    } else {
        clothLoft(&b, &.{
            .{ 0, -0.194, -0.004, 0.180, 0.162 },
            .{ 0, -0.104, -0.002, 0.168, 0.157 },
            .{ 0, 0.013, 0.002, 0.165, 0.176 },
            .{ -0.003, 0.082, 0.002, 0.138, 0.143 },
            .{ -0.002, 0.118, -0.004, 0.081, 0.088 },
        }, 0x0BE, false);
        art.ruff(&b, v3(0, 0.110 * H, 0), 0.080 * H, 0.081 * H, rgba(32, 16, 12, 255), rgba(145, 85, 24, 255), .{ .count = 17, .seed = 178, .reach = 0.119 * H, .fall = 0.153 * H, .width = 0.038 * H });
        b.addBlob(v3(0, -0.013 * H, 0.179 * H), v3(0.031 * H, 0.045 * H, 0.017 * H), 6, 9, rgba(146, 85, 31, 255));
    }
    return b.toMesh();
}
fn lumbarMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x10BA);
    const s = H;
    b.addCapsule(v3(0, -0.030 * s, -0.004 * s), v3(0, 0.058 * s, -0.004 * s), 0.109 * s, 0.128 * s, 16, FUR);
    art.mottled(&b, v3(0, 0.008 * s, 0.065 * s), v3(0.083 * s, 0.114 * s, 0.062 * s), 11, 17, FUR, FUR_LT, 6);
    furInto(&b, v3(0, 0.014 * s, -0.062 * s), v3(0, 0.100 * s, -0.062 * s), 0.064 * s, 22, &rng, FUR_DK, STAND_PELT);
    return b.toMesh();
}

fn ribcageMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x21BC);
    const s = H;
    const rib = RIB_HALF;
    art.ruff(&b, v3(0, 0.080 * s, 0), 0.095 * s, 0.103 * s, FUR_DK, FUR_LT, .{ .count = 23, .seed = 79, .reach = 0.090 * s, .fall = 0.123 * s, .width = 0.037 * s });
    b.addBlob(v3(0, 0.020 * s, 0.002 * s), v3(rib * s, 0.100 * s, 0.158 * s), 5, 9, FUR);
    b.addBlob(v3(0, -0.030 * s, 0.004 * s), v3((rib - 0.014) * s, 0.058 * s, 0.140 * s), 4, 8, FUR_DK);
    b.addBox(v3(0.042 * s, 0.020 * s, 0.074 * s), v3(0.034 * s, 0.104 * s, 0.007 * s), v3(-0.038 * s, 0.012 * s, 0), v3(0, 0, 0.012 * s), HIDE);
    furInto(&b, v3(-0.150 * s, 0.086 * s, -0.040 * s), v3(0.150 * s, 0.086 * s, -0.040 * s), 0.064 * s, 26, &rng, FUR_LT, STAND_MANE);
    furInto(&b, v3(0, -0.020 * s, -0.078 * s), v3(0, 0.076 * s, -0.078 * s), 0.058 * s, 16, &rng, FUR_DK, STAND_PELT);
    return b.toMesh();
}

const TAIL_N = 5;
const TAIL_SEG = 0.062;
const TAIL_ROOT = v3(0, 0.026 * H, -0.062 * H);
const TAIL_SET: f32 = 20.0;
const TAIL_CURL: f32 = 15.0;
const TAIL_R0 = 0.034;
const TAIL_R1 = 0.011;
const TAIL_WHIP_DECAY = 90.0;
const TAIL_WHIP_CHOP = 34.0;
const TAIL_WHIP_HURT = 52.0;

fn tailMesh(i: usize) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x7A11 + i * 977);
    const s = H;
    const k0 = @as(f32, @floatFromInt(i)) / TAIL_N;
    const k1 = @as(f32, @floatFromInt(i + 1)) / TAIL_N;
    const r0 = mathx.lerpF(TAIL_R0, TAIL_R1, k0) * s;
    const r1 = mathx.lerpF(TAIL_R0, TAIL_R1, k1) * s;
    const a = mathx.zero3;
    const bb = v3(rng.signed() * 0.004 * s, rng.signed() * 0.003 * s, -TAIL_SEG * s);
    b.addCapsule(a, bb, r0, r1, 8, if (i % 2 == 0) FUR else FUR_DK);
    furInto(&b, a, bb, r0, 7 + @as(i32, @intCast(i)), &rng, if (i >= TAIL_N - 2) FUR else FUR_DK, STAND_MANE);
    return b.toMesh();
}

fn limbMesh(seed: u64, len: f32, r0: f32, r1: f32, col: rl.Color, tufts: i32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(seed);
    const s = H;
    const kink = rng.signed() * 0.006 * s;
    const a = v3(0, 0, 0);
    const bb = v3(kink, -len * s, rng.signed() * 0.005 * s);
    b.addCapsule(a, bb, r0 * s, r1 * s, 8, col);
    furInto(&b, a, bb, r0 * s, tufts, &rng, if (rng.float() < 0.4) col else FUR_DK, STAND_PELT);
    return b.toMesh();
}

fn handMesh(seed: u64) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(seed);
    const s = H;
    b.addBlob(v3(0, -0.020 * s, 0.004 * s), v3(0.025 * s, 0.028 * s, 0.019 * s), 3, 7, FUR);
    var i: i32 = 0;
    while (i < 4) : (i += 1) {
        const fx = (@as(f32, @floatFromInt(i)) - 1.5) * 0.0125 * s;
        const fl = 0.024 * s * rng.range(0.85, 1.15);
        const tip = v3(fx, -0.044 * s - fl, 0.012 * s);
        b.addCapsule(v3(fx, -0.038 * s, 0.008 * s), tip, 0.0060 * s, 0.0046 * s, 5, MUZZLE);
        b.addBlob(v3(tip.x, tip.y - 0.004 * s, tip.z + 0.004 * s), v3(0.0038 * s, 0.007 * s, 0.0038 * s), 2, 4, CLAW);
    }
    return b.toMesh();
}

fn footMesh(seed: u64) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(seed);
    const s = H;
    b.addBlob(v3(0, -0.031 * s, 0.073 * s), v3(0.047 * s, 0.017 * s, 0.116 * s), 4, 8, FUR_DK);
    b.addCapsule(v3(0, -0.017 * s, -0.033 * s), v3(0, -0.017 * s, 0.035 * s), 0.031 * s, 0.035 * s, 7, FUR);
    var i: i32 = 0;
    while (i < 3) : (i += 1) {
        const fx = (@as(f32, @floatFromInt(i)) - 1.0) * 0.028 * s;
        const tipZ = (0.177 + rng.range(0.0, 0.026)) * s;
        b.addCapsule(v3(fx, -0.035 * s, 0.118 * s), v3(fx, -0.038 * s, tipZ), 0.014 * s, 0.011 * s, 6, FUR_DK);
        b.addBlob(v3(fx, -0.038 * s, tipZ + 0.009 * s), v3(0.006 * s, 0.006 * s, 0.012 * s), 2, 5, CLAW);
    }
    b.addBlob(v3(0, -0.033 * s, -0.031 * s), v3(0.035 * s, 0.014 * s, 0.024 * s), 3, 6, MUZZLE);
    b.addCube(v3(0, 0.007 * s, 0.007 * s), v3(0.066 * s, 0.019 * s, 0.059 * s), HIDE);
    return b.toMesh();
}


const AXE_HAFT = 0.250;
const STAFF_TOP = 0.340;

fn staffCrown() rl.Vector3 {
    return v3(mathx.sinf(2.6) * 0.012 * H, (STAFF_TOP - 0.020) * H, (0.012 + mathx.sinf(2.7) * 0.008) * H);
}
const SLING_LEN = 0.190;

fn axeMesh(seed: u64, side: f32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(seed);
    const s = H;
    const grip = gripAt(s);
    const headY = grip.y + AXE_HAFT * s;
    b.addCylinder(v3(grip.x, grip.y - 0.048 * s, grip.z), v3(grip.x, headY, grip.z + 0.020 * s), 0.0145 * s, 0.0120 * s, 8, HAFT);
    b.addDome(v3(grip.x, grip.y - 0.048 * s, grip.z), v3(0, -1, 0), 0.0145 * s, 8, HAFT);
    b.addCube(v3(grip.x, grip.y - 0.006 * s, grip.z), v3(0.032 * s, 0.042 * s, 0.032 * s), HIDE);
    const width = rng.range(0.95, 1.05);
    const outline = [_][2]f32{ .{ -0.012, -0.065 }, .{ 0.028, -0.052 }, .{ 0.086, -0.100 }, .{ 0.115, -0.082 }, .{ 0.131, -0.014 }, .{ 0.117, 0.075 }, .{ 0.090, 0.102 }, .{ 0.040, 0.058 }, .{ -0.014, 0.055 } };
    const emit = struct {
        fn tri(builder: *Builder, a: rl.Vector3, bb: rl.Vector3, c: rl.Vector3, mirror: f32, col: rl.Color) void {
            const p = if (mirror > 0) bb else c;
            const q = if (mirror > 0) c else bb;
            const normal = mathx.normV(mathx.crossV(mathx.subV(p, a), mathx.subV(q, a)));
            builder.triSmooth(a, p, q, normal, normal, normal, col);
        }
    }.tri;
    b.setMat(.steel);
    for ([_]f32{ -1, 1 }) |face| {
        const center = v3(side * 0.038 * s, headY, grip.z + (0.022 + face * 0.014) * s);
        for (outline, 0..) |p0, i| {
            const p1 = outline[(i + 1) % outline.len];
            const outer0 = v3(side * p0[0] * width * s, headY + p0[1] * s, grip.z + 0.022 * s);
            const outer1 = v3(side * p1[0] * width * s, headY + p1[1] * s, grip.z + 0.022 * s);
            const inner0 = v3(side * (0.038 + (p0[0] * width - 0.038) * 0.88) * s, headY + p0[1] * 0.90 * s, center.z);
            const inner1 = v3(side * (0.038 + (p1[0] * width - 0.038) * 0.88) * s, headY + p1[1] * 0.90 * s, center.z);
            emit(&b, center, inner0, inner1, side * face, IRON);
            emit(&b, inner0, outer0, outer1, side * face, IRON_LT);
            emit(&b, inner0, outer1, inner1, side * face, IRON_LT);
        }
    }
    b.setMat(.leather);
    b.addCapsule(v3(side * -0.006 * s, headY - 0.024 * s, grip.z + 0.014 * s), v3(side * 0.010 * s, headY + 0.034 * s, grip.z + 0.026 * s), 0.0115 * s, 0.0115 * s, 7, HIDE_LT);
    return b.toMesh();
}

fn staffMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x57AFF);
    const s = H;
    const grip = gripAt(s);
    var prev = v3(grip.x, grip.y - 0.115 * s, grip.z);
    var i: i32 = 0;
    while (i < 6) : (i += 1) {
        const k = (@as(f32, @floatFromInt(i)) + 1.0) / 6.0;
        const nxt = v3(
            grip.x + mathx.sinf(k * 2.6) * 0.012 * s,
            grip.y - 0.115 * s + (STAFF_TOP + 0.115) * s * k,
            grip.z + mathx.sinf(k * 1.7 + 1.0) * 0.008 * s,
        );
        b.addCapsule(prev, nxt, (0.0140 - 0.0026 * k) * s, (0.0137 - 0.0026 * k) * s, 8, HAFT);
        prev = nxt;
    }
    b.addDome(v3(grip.x, grip.y - 0.115 * s, grip.z), v3(0, -1, 0), 0.0140 * s, 8, HAFT);
    for ([_]f32{ -1, 1 }) |side| {
        b.addCapsule(prev, v3(prev.x + side * 0.032 * s, prev.y + 0.042 * s, prev.z + 0.010 * s), 0.0095 * s, 0.0062 * s, 6, HAFT);
    }
    b.addBlob(staffCrown(), v3(0.021 * s, 0.025 * s, 0.021 * s), 4, 8, HEAL_GLOW);
    var k: i32 = 0;
    while (k < 4) : (k += 1) {
        const hy = prev.y - rng.range(0.03, 0.10) * s;
        const hx = prev.x + rng.signed() * 0.016 * s;
        b.addCapsule(v3(hx, hy, prev.z), v3(hx + rng.signed() * 0.008 * s, hy - 0.030 * s, prev.z + rng.signed() * 0.006 * s), 0.0026 * s, 0.0022 * s, 4, HIDE_LT);
        b.addBlob(v3(hx, hy - 0.036 * s, prev.z), v3(0.0078 * s, 0.0135 * s, 0.0058 * s), 2, 5, BONE_CHARM);
    }
    b.addCube(v3(grip.x, grip.y, grip.z), v3(0.030 * s, 0.044 * s, 0.030 * s), HIDE);
    return b.toMesh();
}

fn slingPouch() rl.Vector3 {
    return v3(0, foe.FIST_YF * H, (GRIP_ZF + SLING_LEN) * H);
}

fn slingMesh(loaded: bool) rl.Mesh {
    var b = Builder.figure();
    const s = H;
    const grip = gripAt(s);
    const pouch = slingPouch();
    for ([_]f32{ -1, 1 }) |side| {
        b.addCapsule(
            v3(grip.x + side * 0.009 * s, grip.y, grip.z),
            v3(pouch.x + side * 0.015 * s, pouch.y, pouch.z - 0.022 * s),
            0.0032 * s,
            0.0028 * s,
            5,
            SLING_CORD,
        );
    }
    b.addBlob(pouch, v3(0.024 * s, 0.015 * s, 0.021 * s), 4, 7, HIDE);
    if (loaded) {
    const lump = v3(pouch.x, pouch.y + 0.008 * s, pouch.z);
    b.addBlob(lump, v3(0.014 * s, 0.013 * s, 0.014 * s), 3, 6, CLUMP_CHAR);
    b.addBlob(lump, v3(0.017 * s, 0.017 * s, 0.017 * s), 3, 8, EMBER_CORE);
    b.setMat(.flame);
    b.setAnimY(lump.y);
    b.addBlob(v3(lump.x, lump.y + 0.016 * s, lump.z), v3(0.014 * s, 0.026 * s, 0.014 * s), 3, 7, propart.FLAME_MID);
    }
    b.setMat(.plain);
    b.addCube(grip, v3(0.030 * s, 0.038 * s, 0.030 * s), HIDE_LT);
    return b.toMesh();
}

const CLUMP_TONGUES = 8;
pub fn clumpMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x570E);
    b.addBlob(mathx.zero3, v3(0.055 * rng.range(0.9, 1.2), 0.050 * rng.range(0.9, 1.2), 0.058), 4, 7, CLUMP_CHAR);
    b.addBlob(mathx.zero3, v3(0.062, 0.058, 0.065), 3, 8, EMBER_CORE);
    b.setMat(.flame);
    b.setAnimY(0);
    b.addBlob(mathx.zero3, v3(0.082, 0.078, 0.086), 3, 9, propart.COAL);
    var t: i32 = 0;
    while (t < CLUMP_TONGUES) : (t += 1) {
        const a = rng.angle();
        const p = rng.range(-0.9, 0.9);
        const len = rng.range(0.055, 0.135);
        const w = rng.range(0.016, 0.028);
        const dir = v3(mathx.cosf(a) * (1.0 - @abs(p)), p, mathx.sinf(a) * (1.0 - @abs(p)));
        const root = mathx.scaleV(dir, 0.045);
        b.addCapsule(root, mathx.scaleV(dir, 0.045 + len * 0.55), w, w * 0.80, 7, if (rng.float() < 0.5) propart.FLAME_MID else propart.FLAME_TIP);
        b.addCapsule(mathx.scaleV(dir, 0.045 + len * 0.52), mathx.scaleV(dir, 0.045 + len), w * 0.78, w * 0.22, 6, propart.FLAME_TIP);
    }
    return b.toModel(shader);
}

fn buildMeshes() [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    mesh[ROOT] = pelvisMesh();
    mesh[SPINE] = lumbarMesh();
    mesh[CHEST] = ribcageMesh();
    mesh[NECK] = neckMesh();
    mesh[SKULL] = skullMesh();
    mesh[HIPL] = limbMesh(0x7401, SEG_THIGH, 0.076, 0.058, FUR, 22);
    mesh[KNEEL] = limbMesh(0x7402, SEG_SHANK, 0.056, 0.039, FUR, 19);
    mesh[ANKL] = footMesh(0x7403);
    mesh[HIPR] = limbMesh(0x7404, SEG_THIGH, 0.076, 0.058, FUR, 22);
    mesh[KNEER] = limbMesh(0x7405, SEG_SHANK, 0.056, 0.039, FUR, 19);
    mesh[ANKR] = footMesh(0x7406);
    mesh[SHL] = limbMesh(0x7407, SEG_UPARM, 0.055, 0.044, FUR, 19);
    mesh[ELL] = limbMesh(0x7408, SEG_FOREARM, 0.044, 0.033, FUR, 20);
    mesh[WRL] = handMesh(0x7409);
    mesh[SHR] = limbMesh(0x740A, SEG_UPARM, 0.055, 0.044, FUR, 19);
    mesh[ELR] = limbMesh(0x740B, SEG_FOREARM, 0.044, 0.033, FUR, 20);
    mesh[WRR] = handMesh(0x740C);
    var empty = Builder.figure();
    empty.addBlob(mathx.zero3, v3(0.0001, 0.0001, 0.0001), 2, 3, FUR);
    mesh[KIT] = empty.toMesh();
    return mesh;
}

pub const Model = struct {
    mesh: [N]rl.Mesh,
    kit: [SPEC.len]rl.Mesh,
    offAxe: rl.Mesh,
    emptySling: rl.Mesh,
    jaw: rl.Mesh,
    ear: [2]rl.Mesh,
    robe: rl.Mesh,
    skirt: rl.Mesh,
    hat: rl.Mesh,
    loin: [SPEC.len]rl.Mesh,
    tail: [TAIL_N]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "kobold");
        var tail: [TAIL_N]rl.Mesh = undefined;
        for (0..TAIL_N) |i| tail[i] = tailMesh(i);
        return .{
            .mesh = buildMeshes(),
            .kit = [SPEC.len]rl.Mesh{ axeMesh(0xA7E1, 1), staffMesh(), slingMesh(true) },
            .offAxe = axeMesh(0xA7E2, -1),
            .emptySling = slingMesh(false),
            .jaw = jawMesh(),
            .ear = .{ earMesh(earSides[0]), earMesh(earSides[1]) },
            .robe = robeMesh(false),
            .skirt = robeMesh(true),
            .hat = hatMesh(),
            .loin = [SPEC.len]rl.Mesh{ loinMesh(.berserker), loinMesh(.priest), loinMesh(.slinger) },
            .tail = tail,
            .mat = mat,
        };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, k: *const Kobold) void {
        for (0..N) |i| {
            if (i == KIT) continue;
            rl.drawMesh(self.mesh[i], self.mat, k.xf[i]);
        }
        rl.drawMesh(self.jaw, self.mat, k.jawXf);
        for (self.ear, k.earXf) |mesh, xf| rl.drawMesh(mesh, self.mat, xf);
        for (0..TAIL_N) |i| rl.drawMesh(self.tail[i], self.mat, k.tailXf[i]);
        const floor = k.pos.y + foe.rigSink(0.4, k.scale, k.fade);
        const loin = foe.floorDrape(k.xf[ROOT], floor, 0.169 * H, 0.22 * H);
        rl.drawMesh(self.loin[@intFromEnum(k.role)], self.mat, loin);
        if (k.role == .priest) {
            rl.drawMesh(self.robe, self.mat, k.xf[CHEST]);
            rl.drawMesh(self.skirt, self.mat, foe.floorDrape(k.xf[ROOT], floor, 0.237 * H, 0.23 * H));
            rl.drawMesh(self.hat, self.mat, k.xf[SKULL]);
        }
        rl.drawMesh(if (k.role == .slinger and k.state != .whirl) self.emptySling else self.kit[@intFromEnum(k.role)], self.mat, k.xf[KIT]);
        if (k.role == .berserker) {
            rl.drawMesh(self.offAxe, self.mat, k.axeFrame(true));
        }
    }
};


pub const CAP = SPEC.len * wf.MAX_PER_KIND;

pub const Warband = struct {
    model: Model,
    band: [CAP]Kobold = undefined,
    n: usize = 0,

    pub fn init(shader: rl.Shader) Warband {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Warband) []Kobold {
        return self.band[0..self.n];
    }
    pub fn liveConst(self: *const Warband) []const Kobold {
        return self.band[0..self.n];
    }

    pub fn reset(self: *Warband, m: *const wf.Map) void {
        foe.resetRoles(Kobold, Role, &self.band, &self.n, m, roleOf);
    }

    pub fn setShader(self: *Warband, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn draw(self: *const Warband, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Warband) void {
        for (self.liveConst()) |*k| k.drawFx();
    }

    pub fn setParry(self: *Warband, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Warband) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn pierce(self: *Warband, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Warband) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn totalHits(self: *const Warband) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Warband) u32 {
        return foe.aliveCount(self.liveConst());
    }
    pub fn splash(self: *Warband, at: rl.Vector3) void {
        var best: ?*Kobold = null;
        var bestD: f32 = 1e9;
        for (self.live()) |*k| {
            if (k.gone) continue;
            const d = mathx.distXZ(k.pos, at);
            if (d < bestD) {
                bestD = d;
                best = k;
            }
        }
        if (best) |k| k.impactSparks(at);
    }

    pub fn soulsDropped(self: *const Warband) u32 {
        return foe.soulsEach(self.liveConst());
    }

    pub fn update(
        self: *Warband,
        dt: f32,
        hero: rl.Vector3,
        bounds: f32,
        blade: foe.Blade,
        ctx: anytype,
        comptime loose: fn (@TypeOf(ctx), rl.Vector3, *const foe.Threat) void,
    ) ?foe.Blow {
        for (self.live()) |*k| {
            if (k.role != .priest) continue;
            k.healWanted = self.neediest(k.pos) != null or self.unrousedIdx(k.pos) != null;
        }
        var blow: ?foe.Blow = null;
        for (self.live()) |*k| {
            const aim = k.threat.aim(hero);
            switch (k.update(dt, aim, bounds, blade)) {
                .none => {},
                .sling => |from| loose(ctx, from, &k.threat),
                .healed => {
                    if (self.neediestIdx(k.pos)) |ti| {
                        if (self.band[ti].vit.heal(HEAL_AMT) > 0) {
                            sfx.world(.kobold_heal, self.band[ti].pos);
                            k.healBloom(k.staffTop(), 0.26);
                            self.band[ti].healBloom(self.band[ti].centerWorld(), 0.46);
                        }
                    } else if (self.unrousedIdx(k.pos)) |ti| {
                        self.band[ti].vit.build(.berserk, RITE_ZERK);
                        sfx.world(.kobold_snarl, self.band[ti].pos);
                        k.healBloom(k.staffTop(), 0.26);
                        self.band[ti].healBloom(self.band[ti].centerWorld(), 0.52);
                    }
                },
            }
            if (k.hurtOpen() and mathx.distXZ(k.pos, aim) <= k.hurtReach() and k.weaponTouches(aim)) {
                k.markDealt();
                foe.worseBlow(&blow, k.hurtBlow(), k.pos, &k.threat);
            }
        }
        return blow;
    }

    fn neediestIdx(self: *const Warband, from: rl.Vector3) ?usize {
        var best: ?usize = null;
        var worst: f32 = 1.0;
        for (self.liveConst(), 0..) |*k, i| {
            if (!foe.present(k)) continue;
            if (!k.vit.needsHeal(HEAL_SLACK)) continue;
            if (mathx.distXZ(from, k.pos) > HEAL_RANGE) continue;
            const f = k.vit.hpFrac();
            if (f < worst) {
                worst = f;
                best = i;
            }
        }
        return best;
    }
    fn unrousedIdx(self: *const Warband, from: rl.Vector3) ?usize {
        var best: ?usize = null;
        var near: f32 = HEAL_RANGE;
        for (self.liveConst(), 0..) |*k, i| {
            if (!foe.present(k)) continue;
            if (k.role == .priest) continue;
            if (k.vit.ail(.berserk).meter > 0 or k.vit.ailOn(.berserk)) continue;
            const d = mathx.distXZ(from, k.pos);
            if (d > near) continue;
            near = d;
            best = i;
        }
        return best;
    }

    fn neediest(self: *const Warband, from: rl.Vector3) ?*const Kobold {
        const i = self.neediestIdx(from) orelse return null;
        return &self.band[i];
    }
};


test "kobold ears swivel independently on the skull and fold back under strain" {
    for (SPEC) |row| {
        var k = Kobold.spawnAs(row.role, v3(2, 1, -3), 1.25, 1.4, 0.73);
        var lo: f32 = 1;
        var hi: f32 = -1;
        for (0..121) |frame| {
            k.elapsed = @as(f32, @floatFromInt(frame)) / 30;
            k.pose();
            const inverse = rl.math.matrixInvert(k.xf[SKULL]);
            var heights: [2]f32 = undefined;
            for (earSides, k.earXf, 0..) |side, xf, i| {
                const local = mul(xf, inverse);
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(local, mathx.zero3), earRoot(side))) < 0.0001);
                heights[i] = foe.markOn(local, earTip(side)).y;
            }
            lo = @min(lo, heights[0] - heights[1]);
            hi = @max(hi, heights[0] - heights[1]);
        }
        try std.testing.expect(hi - lo > 0.03 * H);
        k.poseEars(0, 1);
        for (earSides, k.earXf) |side, xf| {
            const local = mul(xf, rl.math.matrixInvert(k.xf[SKULL]));
            try std.testing.expect(foe.markOn(local, earTip(side)).z < -0.105 * H);
        }
    }
}

test "the role table, the enum and the map's foe kinds agree" {
    try std.testing.expectEqual(Role.berserker, roleOf(.berserker).?);
    try std.testing.expectEqual(Role.priest, roleOf(.priest).?);
    try std.testing.expectEqual(Role.slinger, roleOf(.slinger).?);
    try std.testing.expect(roleOf(.toad) == null);
    try std.testing.expect(roleOf(.archer) == null);
    try std.testing.expect(roleOf(.ogre) == null);
    for (0..SPEC.len) |i| {
        const r: Role = @enumFromInt(i);
        try std.testing.expectEqual(r, roleOf(kindOf(r)).?);
    }
}

test "a kobold is a man's height and BROADER than he is" {
    try std.testing.expect(SCALE > 0.95 and SCALE < 1.15);
    try std.testing.expect(SHOULDER_HALF > heromod.SHOULDER_HALF);
    try std.testing.expect(HIP_HALF > heromod.HIP_HALF);
}

test "the berserker's recovery is a REAL opening, and his poise is glass" {
    const flurry = @as(f32, @floatFromInt(ZERK_SWINGS_LO)) * ZERK_CHOP;
    try std.testing.expect(ZERK_RECOVER > flurry * 0.8);
    try std.testing.expect(ZERK_RECOVER > combat.FOE_HEAVY_STUN_DUR * 0.5);
    try std.testing.expect(spec(.berserker).poise < spec(.slinger).poise);
}

test "the priest skips absent allies for both rites" {
    const w = try std.testing.allocator.create(Warband);
    defer std.testing.allocator.destroy(w);
    w.* = .{ .model = undefined, .n = 1 };
    const k = &w.band[0];
    k.* = Kobold.spawnAs(.berserker, mathx.zero3, 0, 1, 0.3);
    k.vit.hp = 1;
    k.leash.win.in = 0;
    try std.testing.expect(w.neediestIdx(mathx.zero3) == null);
    try std.testing.expect(w.unrousedIdx(mathx.zero3) == null);
    k.leash.win.in = 1;
    try std.testing.expect(w.neediestIdx(mathx.zero3) != null);
    try std.testing.expect(w.unrousedIdx(mathx.zero3) != null);
}

test "the priest is the priority target, and the numbers say so" {
    try std.testing.expect(spec(.priest).hp < spec(.berserker).hp);
    try std.testing.expect(spec(.priest).souls > spec(.berserker).souls);
    try std.testing.expect(spec(.priest).souls > spec(.slinger).souls);
    try std.testing.expect(spec(.priest).wantMin > spec(.slinger).wantMin);
    try std.testing.expect(CAST_DUR > 1.0 and CAST_CD > 6.0);
    try std.testing.expect(HEAL_AMT > spec(.priest).hp * 0.4);
}

test "the slinger has exactly two answers, and they do not overlap" {
    try std.testing.expect(BITE_R < spec(.slinger).wantMin);
    try std.testing.expect(CLUMP_SPEED < 15.0);
    try std.testing.expectApproxEqAbs(@as(f32, 0), CLUMP_HIT.dmg, 1e-6);
    try std.testing.expectApproxEqAbs(CLUMP_HIT.raw(), CLUMP_HIT.elem.at(.fire), 1e-6);
    try std.testing.expect(CLUMP_HIT.raw() < ZERK_HIT.raw() + BITE_HIT.raw());
}

test "a hurt window latches, so one swing lands once" {
    var k = Kobold.spawnAs(.berserker, mathx.zero3, 0, 1.0, 0.5);
    k.state = .chop;
    k.t = ZERK_CHOP * (ZERK_HIT_A + ZERK_HIT_B) * 0.5;
    k.dealt = false;
    try std.testing.expect(k.hurtOpen());
    k.markDealt();
    try std.testing.expect(!k.hurtOpen());
    k.dealt = false;
    k.enterStun(.stunlight);
    try std.testing.expect(!k.hurtOpen());
    try std.testing.expectEqual(@as(u32, 0), k.chopsLeft);
}

test "A BERSERK THAT RUNS OUT ON A CORPSE LEAVES IT A CORPSE — it dissolves, it does not stand up" {
    const dt: f32 = 1.0 / 60.0;
    var k = Kobold.spawnAs(.berserker, mathx.zero3, 0, 1.0, 0.5);
    k.vit.build(.berserk, RITE_ZERK);
    _ = k.update(dt, mathx.ground(0, 40), 400.0, .{});
    try std.testing.expect(k.vit.ailOn(.berserk));
    var guard: usize = 0;
    while (k.vit.ailFrac(.berserk) * combat.ailRow(.berserk).dur > 0.2 and guard < 4000) : (guard += 1) _ = k.update(dt, mathx.ground(0, 40), 400.0, .{});
    try std.testing.expect(k.vit.ailOn(.berserk));
    k.vit.hp = 0;
    k.vit.dead = true;
    k.enterDeath();
    var ended = false;
    var t: f32 = 0;
    while (!k.gone and t < 30.0) : (t += dt) {
        _ = k.update(dt, mathx.ground(0, 40), 400.0, .{});
        ended = ended or k.vit.ailEnded(.berserk);
        try std.testing.expect(k.gone or k.state == .dead);
    }
    try std.testing.expect(k.gone);
    std.debug.print("\n  kobold: berserk ran out on the corpse {s}, and it dissolved {d:.2} s after it fell\n", .{ if (ended) "inside the dissolve" else "after it", t });
}

test "the priest never reaches for an attack window" {
    var p = Kobold.spawnAs(.priest, mathx.zero3, 0, 1.0, 0.2);
    for ([_]State{ .idle, .approach, .cast, .heave, .whirl, .bite }) |s| {
        p.state = s;
        p.dealt = false;
        p.t = 0.4;
        if (s == .bite or s == .heave or s == .whirl) continue; // states it cannot enter
        try std.testing.expect(!p.hurtOpen());
    }
}

test "BOTH KOBOLD STROKES CAN BE CAUGHT, and the DASH cannot — a leap is not a stroke" {
    const cases = [_]struct { st: State, at: f32, reach: f32 }{
        .{ .st = .chop, .at = ZERK_CHOP * ZERK_HIT_A, .reach = ZERK_REACH },
        .{ .st = .bite, .at = BITE_DUR * BITE_HIT_A, .reach = BITE_R },
    };
    for (cases) |c| {
        var k = Kobold.spawnAs(if (c.st == .chop) .berserker else .slinger, mathx.zero3, 0, 1.0, 0.3);
        k.state = c.st;
        k.dealt = false;
        k.t = c.at - foe.PARRY_LEAD * 0.5;
        const reach = k.parryable() orelse return error.TestUnexpectedResult;
        try std.testing.expectApproxEqAbs(c.reach * k.scale + (if (c.st == .bite) foe.HERO_R else foe.HERO_REACH), reach, 1e-5);
        k.parry = .{ .live = true, .at = mathx.ground(0, k.hurtReach() - 0.03), .facing = std.math.pi, .arc = combat.GUARD_ARC };
        k.takeParry();
        try std.testing.expect(!k.parried and k.parry.pending != null);
        k.t = 0;
        for (0..90) |_| {
            _ = k.update(1.0 / 60.0, k.parry.at, 200, .{});
            if (k.parried) break;
        }
        try std.testing.expect(k.parried);
        try std.testing.expect(k.state == .stunlight or k.state == .stunheavy);
        try std.testing.expect(!k.hurtOpen());
    }
    var d = Kobold.spawnAs(.berserker, mathx.zero3, 0, 1.0, 0.3);
    d.state = .dash;
    d.dealt = false;
    var t: f32 = 0;
    while (t < DASH_GATHER + DASH_FLIGHT + DASH_LAND) : (t += 1.0 / 240.0) {
        d.t = t;
        try std.testing.expect(d.parryable() == null);
    }
}

test "NO ATTACK COMES OUT OF NOWHERE: every kobold move is visible before it can hurt" {
    try std.testing.expect(ZERK_CHOP * ZERK_HIT_A >= foe.TELL_MIN);
    try std.testing.expect(ZERK_CHOP * (ZERK_HIT_B - ZERK_HIT_A) > 0.10);
    try std.testing.expect(BITE_DUR * BITE_HIT_A >= foe.TELL_MIN);
    try std.testing.expect(BITE_DUR * BITE_HIT_A > foe.PARRY_LEAD * 1.5);
    try std.testing.expect(WHIRL_DUR >= foe.TELL_MIN);
    try std.testing.expect(CAST_DUR >= foe.TELL_MIN);
    try std.testing.expect(DASH_GATHER + DASH_FLIGHT >= foe.TELL_MIN);
}

test "THE SLINGER DRIFTS WHILE THE SLING COOLS — the bearing sweeps and the band holds" {
    var k = Kobold.spawnAs(.slinger, mathx.ground(0, 0), 0, 1.0, 0.3);
    k.leash.noteSeen();
    k.slingCd = 99.0;
    k.biteCd = 99.0;
    const hero = mathx.ground(0, 7.5);
    var swept: f32 = 0;
    var was = mathx.headingXZ(mathx.dirXZ(hero, k.pos));
    var t: f32 = 0;
    while (t < 1.2) : (t += 1.0 / 60.0) {
        _ = k.update(1.0 / 60.0, hero, 500.0, .{});
        const now = mathx.headingXZ(mathx.dirXZ(hero, k.pos));
        swept += @abs(mathx.wrapPi(now - was));
        was = now;
    }
    const d = mathx.distXZ(k.pos, hero);
    std.debug.print("\n  slinger drift: bearing swept {d:.0} deg, range {d:.1} m (band {d:.1}..{d:.1})\n", .{ mathx.degrees(swept), d, spec(.slinger).wantMin, spec(.slinger).wantMax });
    try std.testing.expect(swept > mathx.radians(12.0));
    try std.testing.expect(d > spec(.slinger).wantMin and d < spec(.slinger).wantMax + 1.0);
}

test "berserker axes reach the chosen range and the step is stable across frame rates and scales" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1, 1.8 }) |size| {
            for ([_]bool{ false, true }) |left| {
                var k = Kobold.spawnAs(.berserker, mathx.zero3, 0, size, 0.15);
                k.enter(.chop);
                k.chopLeftHand = left;
                k.chopsLeft = 0;
                const target = v3(0, 0, k.hurtReach() - 0.05);
                var hit = false;
                for (0..240) |_| {
                    _ = k.update(1 / hz, target, 200, .{});
                    if (k.hurtOpen() and k.weaponTouches(target)) hit = true;
                    try std.testing.expect(!k.weaponTouches(v3(0, 10, target.z)));
                    try std.testing.expect(!k.weaponTouches(v3(0, 0, -4 * size)));
                    if (k.state != .chop) break;
                }
                if (!hit) std.debug.print("axe range miss Hz {d} size {d} left {} target {d:.3}\n", .{ hz, size, left, target.z });
                try std.testing.expect(hit);
                try std.testing.expectApproxEqAbs(ZERK_STEP, k.pos.z, 0.002);
            }
        }
    }
}

test "carried axes and staff project forward clear of the forearms" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1, wf.FOE_SCALE_HI }) |size| {
        const k = Kobold.spawnAs(.berserker, mathx.zero3, 0, size, 0.35);
        for ([_]bool{ true, false }) |left| {
            const hand = foe.markOn(k.xf[if (left) WRL else WRR], gripAt(H));
            for (k.axeEdge(left)) |p| try std.testing.expect(p.z > hand.z + 0.06 * H * size);
        }
        const priest = Kobold.spawnAs(.priest, mathx.zero3, 0, size, 0.35);
        const palm = foe.markOn(priest.xf[WRR], gripAt(H));
        try std.testing.expect(priest.staffTop().z > palm.z + 0.07 * H * size);
    }
}

test "berserker interrupts keep both axe grips continuous" {
    var k = Kobold.spawnAs(.berserker, mathx.zero3, 0, 1, 0.15);
    k.enter(.chop);
    for (0..17) |_| _ = k.update(1.0 / 60.0, v3(0, 0, 1.7), 200, .{});
    const before = [2][2]rl.Vector3{ k.axeEdge(true), k.axeEdge(false) };
    k.stagger(true);
    _ = k.update(0, v3(0, 0, 1.7), 200, .{});
    for (before, [_]bool{ true, false }) |edge, left| {
        for (edge, k.axeEdge(left)) |a, b| try std.testing.expect(mathx.lenV(mathx.subV(a, b)) < 0.001);
        const grip = gripAt(H);
        try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(k.axeFrame(left), grip), foe.markOn(k.xf[if (left) WRL else WRR], grip))) < 0.001);
    }
}

test "berserker planted recovery and stagger paws clear the floor" {
    for ([_]f32{ 0.5, 1, 1.8 }) |size| {
        for ([_]State{ .stunheavy, .heave, .dash }) |state| {
            var k = Kobold.spawnAs(.berserker, v3(0, 2, 0), 0, size, 0.15);
            k.enter(state);
            for (0..140) |_| {
                _ = k.update(1.0 / 60.0, v3(0, 2, 90), 200, .{});
                for (solePatches) |sole| {
                    for ([_]f32{ -sole.halfW, sole.halfW }) |x| {
                        for ([_]f32{ -sole.heel, sole.toe }) |z| {
                            const at = foe.markOn(k.xf[sole.bone], v3(x, -sole.drop, z));
                            if (at.y < k.pos.y - 0.01) std.debug.print("paw below floor state {s} size {d} t {d:.3} depth {d:.3}\n", .{ @tagName(k.state), size, k.t, k.pos.y - at.y });
                            try std.testing.expect(at.y >= k.pos.y - 0.01);
                        }
                    }
                }
                if (k.state != state) break;
            }
        }
    }
}
test "priest staff stays seated and upright through cast and interrupts" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1, 1.8 }) |size| {
            var k = Kobold.spawnAs(.priest, mathx.zero3, 0, size, 0.55);
            k.enter(.cast);
            k.castCd = 10;
            for (0..@as(usize, @intFromFloat(hz * 1.6))) |_| {
                _ = k.update(1 / hz, v3(0, 0, 90), 200, .{});
                const grip = gripAt(H);
                const held = foe.markOn(k.xf[KIT], grip);
                const hand = foe.markOn(k.xf[WRR], grip);
                try std.testing.expect(mathx.lenV(mathx.subV(held, hand)) < 0.001);
                try std.testing.expect(k.staffTop().y > held.y + 0.35 * size);
            }
            k.enter(.cast);
            for (0..@as(usize, @intFromFloat(hz * 0.65))) |_| _ = k.update(1 / hz, v3(0, 0, 90), 200, .{});
            const before = k.staffTop();
            k.stagger(true);
            _ = k.update(0, v3(0, 0, 90), 200, .{});
            try std.testing.expect(mathx.lenV(mathx.subV(before, k.staffTop())) < 0.001);
            for (0..@as(usize, @intFromFloat(hz * 2.5))) |_| {
                _ = k.update(1 / hz, v3(0, 0, 90), 200, .{});
                for (solePatches) |sole| {
                    for ([_]f32{ -sole.halfW, sole.halfW }) |x| {
                        for ([_]f32{ -sole.heel, sole.toe }) |z| {
                            try std.testing.expect(foe.markOn(k.xf[sole.bone], v3(x, -sole.drop, z)).y >= -0.01);
                        }
                    }
                }
            }
        }
    }
}
test "slinger bite contact follows the jaws across frame rates and scales" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1, 1.8 }) |size| {
            var k = Kobold.spawnAs(.slinger, mathx.zero3, 0, size, 0.55);
            k.enter(.bite);
            const target = v3(0, 0, k.hurtReach() - 0.03);
            var hit = false;
            var closest: f32 = 100;
            for (0..200) |_| {
                _ = k.update(1 / hz, target, 200, .{});
                if (k.hurtOpen()) {
                    if (k.weaponTouches(target)) hit = true;
                    closest = @min(closest, mathx.lenV(mathx.subV(k.mouthEdge()[0], v3(0, 1, target.z))));
                    try std.testing.expect(!k.weaponTouches(v3(0, 8, target.z)));
                    try std.testing.expect(!k.weaponTouches(v3(0, 0, -2 * size)));
                }
                if (k.state != .bite) break;
            }
            if (!hit) std.debug.print("bite missed Hz {d} size {d} range {d:.3} closest {d:.3}\n", .{ hz, size, target.z, closest });
            try std.testing.expect(hit);
            k.enter(.idle);
            k.decide(4);
            try std.testing.expect(k.state != .bite);
        }
    }
}

test "slinger release comes from the held pouch and interrupts stay continuous" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1, 1.8 }) |size| {
            var k = Kobold.spawnAs(.slinger, mathx.zero3, 0, size, 0.55);
            k.enter(.whirl);
            var released = false;
            for (0..200) |_| {
                const act = k.update(1 / hz, v3(0, 0, 8), 200, .{});
                const grip = gripAt(H);
                try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(k.xf[KIT], grip), foe.markOn(k.xf[WRR], grip))) < 0.001);
                switch (act) {
                    .sling => |from| {
                        try std.testing.expect(mathx.lenV(mathx.subV(from, k.slingPoint())) < 0.001);
                        const forward = mathx.headingDir(k.facing);
                        const tangent = mathx.addV(mathx.scaleV(forward, -mathx.sinf(mathx.radians(k.slingSpin.v))), v3(0, mathx.cosf(mathx.radians(k.slingSpin.v)), 0));
                        try std.testing.expect(mathx.dotV(forward, tangent) > 0.95);
                        released = true;
                    },
                    else => {},
                }
                if (released) break;
            }
            try std.testing.expect(released);
            k.enter(.whirl);
            for (0..@as(usize, @intFromFloat(hz * 0.4))) |_| _ = k.update(1 / hz, v3(0, 0, 8), 200, .{});
            const before = k.slingPoint();
            k.stagger(true);
            _ = k.update(0, v3(0, 0, 8), 200, .{});
            try std.testing.expect(mathx.lenV(mathx.subV(before, k.slingPoint())) < 0.001);
        }
    }
}

test "A ROOT CAST INTO THE DASH'S GATHER REFUSES THE LEAP — re-asked at the launch, never carried off the spot" {
    const dt: f32 = 1.0 / 240.0;
    var k = Kobold.spawnAs(.berserker, mathx.zero3, 0, 1.0, 0.5);
    const hero = mathx.ground(0, 5.0);
    k.moveDir = mathx.dirXZ(k.pos, hero);
    k.dashDone = 0;
    k.enter(.dash);
    var t: f32 = 0;
    while (t < DASH_GATHER + DASH_FLIGHT + 0.1) : (t += dt) {
        if (k.state == .dash and k.t > DASH_GATHER * 0.5) k.root.grab();
        _ = k.update(dt, hero, 400.0, .{});
        try std.testing.expect(!k.airborne());
    }
    try std.testing.expect(mathx.lenXZ(k.pos) < 0.05);
}

test "A BERSERK HASTES THE KOBOLD, NOT THE WORLD — it stands up unreeling, and its window is `PARRY_LEAD` world seconds" {
    const dt: f32 = 1.0 / 60.0;
    var k = Kobold.spawnAs(.berserker, mathx.zero3, 0, 1.0, 0.5);
    k.vit.build(.berserk, RITE_ZERK);
    _ = k.update(dt, mathx.ground(0, 40), 400.0, .{});
    try std.testing.expectApproxEqAbs(combat.BERSERK_HASTE, k.vit.hasteMult(), 1e-6);
    k.enter(.chop);
    try std.testing.expectApproxEqAbs(ZERK_CHOP * ZERK_HIT_A / combat.BERSERK_HASTE, k.toImpact().?, 1e-5);

    k.enter(.idle);
    k.tryHit(foe.shaftThrough(k.centerWorld(), .{ .dmg = 40 }));
    try std.testing.expect(foe.inStun(&k) and k.vit.stunned());
    var guard: usize = 0;
    while (foe.inStun(&k) and guard < 600) : (guard += 1) _ = k.update(dt, mathx.ground(0, 40), 400.0, .{});
    try std.testing.expect(!foe.inStun(&k));
    try std.testing.expect(!k.vit.stunned());
}
