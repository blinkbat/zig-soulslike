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
const archermod = @import("archer.zig");
const ogremod = @import("ogre.zig");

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
const CLAPPER = heromod.HELD;

const H: f32 = heromod.H;

pub const SCALE = (H + 1.45) / H;
const HIP_HALF = heromod.HIP_HALF * 1.55;
const SHOULDER_HALF = heromod.SHOULDER_HALF * 1.62;
/// `restHumanoid` gives a man a 0.07 H neck, and on a chest this heavy the skull sat INSIDE the ribcage mass.
const REST = blk: {
    var r = heromod.restHumanoid(HIP_HALF, SHOULDER_HALF, H);
    r[heromod.NECK] = v3(0, 0.828 * H, 0.022 * H);
    r[heromod.HEAD] = v3(0, 0.862 * H, 0.098 * H);
    break :blk r;
};
const solePatches = [_]heromod.SolePatch{
    .{ .bone = ANKL, .heel = 0.05 * H, .toe = 0.255 * H, .halfW = 0.075 * H, .drop = 0.036 * H },
    .{ .bone = ANKR, .heel = 0.05 * H, .toe = 0.255 * H, .halfW = 0.075 * H, .drop = 0.036 * H },
};

/// The ring as authored — what the comptime pin below is asked of, since the ring itself is live now.
pub const AGGRO_R_BANK: f32 = 20.0;
pub var AGGRO_R: f32 = AGGRO_R_BANK;
const HOME_R: f32 = 1.4;
const TURN_RATE: f32 = 2.6;
const WALK_SPEED: f32 = heromod.WALK_SPEED_BANK * 0.72;
const CHASE_SPEED: f32 = heromod.WALK_SPEED_BANK * 1.05;
const ACCEL: f32 = 3.2;
const BODY_R: f32 = 0.62;
const HURT_R: f32 = 0.78;
pub var SOULS: u32 = 420;

const HP_MAX: f32 = 340.0;
const POISE_MAX: f32 = 34.0;
const STANCE_MAX: f32 = 62.0;
const RESISTS = combat.resists(.{ .fire = -30, .cold = 55, .lightning = -70, .chaos = 40 });

const DEATH_DUR: f32 = 1.55;
const DISS_DUR: f32 = 1.10;
const SHOVE_DECAY: f32 = 6.0;
const A_PROT: f32 = 3.0;
const PELVIS_SHARE = ogremod.PELVIS_SHARE;
const HUNCH: f32 = 52.0;

const CHIP_SPRAY = archermod.boneChips(1.25);
const CHIP_LIGHT = 12;
const CHIP_HEAVY = 18;
const CHIP_DEATH = 22;
const NPART = 84;

const BITE_WIND: f32 = 0.46;
const BITE_STRIKE: f32 = 0.20;
/// Where in the strike the jaws arrive: the bill and the parry window read the same number.
const BITE_IMPACT_K: f32 = 0.45;
const BITE_RECOVER: f32 = 0.62;
const BITE_COOL: f32 = 1.55;
const BITE_LUNGE: f32 = 0.62;
/// Share of the wind gone before the body starts forward; the lunge is spread over the rest of it and the strike.
const BITE_LUNGE_FROM: f32 = 0.55;
/// MEASURED off the posed jaws: they arrive 1.55 m out, so 1.10 promises 2.11 m against that plus the hero's own 0.55 m footprint. The test prints both.
const BITE_R: f32 = 1.10;
const BITE_TRIGGER_R: f32 = BITE_R + BITE_LUNGE * 0.7;
const STOP_FRAC: f32 = 0.8;
/// cos 66 degrees. A head on a neck this short cannot reach its own flank, which is what makes its hip safe ground.
const BITE_FRONT_DOT: f32 = 0.40;
const BITE_HIT = combat.Hit{ .dmg = 13, .poise = 26, .stance = 9 };

const TOLL_WIND: f32 = 1.10;
const TOLL_SWING: f32 = 0.42;
const TOLL_RECOVER: f32 = 1.25;
const TOLL_COOL: f32 = 12.0;
pub const TOLL_R: f32 = 34.0;
const TOLL_HIT_AT: f32 = 0.38;

const SPARK_WIND: f32 = 0.72;
pub const SPARK_N: u8 = 3;
/// Longer than the hero's roll i-frames (`hero.ROLL_IFRAME_END`, 0.46 s) and not merely than its own animation: two sparks inside one set of i-frames are one blow with a fatter shape.
const SPARK_GAP: f32 = 0.58;
const SPARK_RECOVER: f32 = 0.70;
const SPARK_CD: f32 = 5.5;
pub const SPARK_MAX: f32 = 16.0;
pub const SPARK_SPEED: f32 = 17.0;
pub var SPARK_HIT = combat.Hit{ .poise = 8, .elem = combat.elems(.{ .lightning = 15 }) };

fn volleySpan() f32 {
    return @as(f32, @floatFromInt(SPARK_N - 1)) * SPARK_GAP;
}

comptime {
    std.debug.assert(BITE_WIND >= foe.TELL_MIN and TOLL_WIND >= foe.TELL_MIN);
    std.debug.assert(BITE_COOL > BITE_STRIKE + BITE_RECOVER);
    std.debug.assert(TOLL_R > AGGRO_R_BANK * 1.5);
    std.debug.assert(TOLL_WIND + TOLL_SWING + TOLL_RECOVER > BITE_WIND + BITE_STRIKE + BITE_RECOVER);
    std.debug.assert(TOLL_HIT_AT > 0 and TOLL_HIT_AT < 1);
    std.debug.assert(SPARK_WIND >= foe.TELL_MIN);
    std.debug.assert(SPARK_GAP > heromod.ROLL_IFRAME_END_BANK); // …or two arrive inside one set of i-frames
    std.debug.assert(SPARK_CD > SPARK_WIND + volleySpan() + SPARK_RECOVER);
    std.debug.assert(BITE_TRIGGER_R + foe.HERO_R < SPARK_MAX);
    std.debug.assert(SPARK_MAX < AGGRO_R_BANK);
    std.debug.assert(SPARK_N >= 2);
    std.debug.assert(NPART >= foe.hitParts(CHIP_HEAVY) + foe.hitParts(CHIP_DEATH) + foe.WOUND_PARTS);
    std.debug.assert(NPART >= foe.hitParts(G_CHIP) + foe.hitParts(G_SPARK_N)); // a frame lands on the rider OR the host, never both
    std.debug.assert(HP_MAX > 300.0); // over the cyclops: the sponge IS the creature
}

const HIDE = rgba(52, 46, 42, 255);
const HIDE_LT = rgba(70, 62, 56, 255);
const HIDE_DK = rgba(30, 27, 25, 255);
const GUT = rgba(22, 18, 17, 255);
const BONE = archermod.BONE;
const BONE_DK = archermod.BONE_DK;
/// Wanted ~140 luma, i.e. 0.77 on screen, and screen goes as albedo^(1/2.2), so 0.77^2.2 = 0.56 on the albedo.
const BRONZE = rgba(58, 49, 26, 255);
const BRONZE_DK = rgba(35, 30, 17, 255);
const BRONZE_LIP = rgba(74, 65, 37, 255);
const STRAP = rgba(46, 34, 24, 255);
const EYE = rgba(196, 168, 96, 90);

const State = enum { idle, walk, bite, toll, spark, stunlight, stunheavy, dead };

const Choice = enum { bite, toll, spark, walk, hold };
fn classify(dist: f32, biteR: f32, biteReady: bool, tollReady: bool, sparkReady: bool) Choice {
    if (dist > AGGRO_R) return .hold;
    if (dist <= biteR) return if (biteReady) .bite else .walk;
    if (tollReady) return .toll;
    if (sparkReady and dist <= SPARK_MAX) return .spark;
    return .walk;
}

/// `zeta` under 1 so it RINGS on rather than arriving (AGENTS.md). SOLVED: natural frequency is sqrt(stiff) rad/s, so 165 gives 12.8 rad/s and a 0.49 s period — the mass arrives inside the drive and carries PAST it.
const BELL_STIFF: f32 = 165.0;
const BELL_ZETA: f32 = 0.30;
const BELL_DRAG: f32 = 5.2;
/// Degrees the toll drives it through.
const BELL_HAUL: f32 = 52.0;
/// CLEAR OF THE BACK, OR IT IS A LUMP: -0.215 H hangs the crown a hand's breadth off the spine.
const BELL_AT = v3(0, 0.052 * H, -0.215 * H);
const BELL_R: f32 = 0.150 * H;
const BELL_DROP: f32 = 0.235 * H;
const CLAPPER_PIN = v3(0, -BELL_DROP * 0.20, 0);
const CLAPPER_END = v3(0, -BELL_DROP * 0.78, 0);
const JAW_PIN = v3(0, -0.016 * H, 0.025 * H);
const JAW_TIP = v3(0, -0.036 * H, 0.066 * H);


/// Stature in shares of the hero's; 0.20 H is 0.65 m.
const G_H: f32 = 0.20 * H;
const G_RUMP = 0;
const G_TORSO = 1;
const G_HEAD = 2;
const G_ARML = 3;
const G_ARMR = 4;
const G_LEGL = 5;
const G_LEGR = 6;
const G_SCARF = 7;
const G_N = 8;

/// In the BELL's own frame: the crown blob rises `BELL_R * 0.30` off the bell's origin, and `G_REST[G_RUMP]` lifted the whole thing 0.3 m clear of the bronze.
const G_SEAT: f32 = BELL_R * 0.30 + 0.008 * H;
/// Degrees per degree the bell moves. Well under 1: mounted rigidly in the bell's frame it lay on its side the moment `HUNCH` went past forty.
const G_BRACE: f32 = 0.34;
const G_STOOP: f32 = 22.0;

const G_REST = [G_N]rl.Vector3{
    v3(0, 0, 0), // rump — the seat
    v3(0, 0.22 * G_H, -0.01 * G_H), // torso, close over it
    v3(0, 0.50 * G_H, 0.05 * G_H), // head, thrust forward off a neckless shoulder line
    v3(0.15 * G_H, 0.34 * G_H, 0.03 * G_H),
    v3(-0.15 * G_H, 0.34 * G_H, 0.03 * G_H),
    v3(0.11 * G_H, -0.04 * G_H, 0.05 * G_H),
    v3(-0.11 * G_H, -0.04 * G_H, 0.05 * G_H),
    v3(0.11 * G_H, 0.39 * G_H, -0.091 * G_H),
};

/// In the arm bone's own frame. THREE things read it — the fist mesh, the glow sunk into it, and `sparkWorld`; a muzzle that disagrees with the picture is a bolt out of clear air.
const G_FIST = v3(0.05 * G_H, -0.30 * G_H, 0.06 * G_H);

// IT HAS TO SILHOUETTE AGAINST THE BELL IT SITS ON. Wanted ~100 luma, i.e. 0.70 on screen, and 0.70^2.2 = 0.45 on the albedo. Separated on HUE too: the one COOL grey.
const G_HIDE = rgba(28, 26, 27, 255);
const G_HIDE_LT = rgba(41, 38, 39, 255);
const G_HIDE_DK = rgba(17, 15, 16, 255);
const G_SPARK = rgba(196, 214, 255, 255);
const G_EYE = rgba(226, 236, 255, 110);

/// THE RIDER IS ITS OWN BODY ON THE HOST'S SWING LATCH (`foe.reachedPart`): a sphere about its torso, tested before the host's, with its own pool. 20 HP is one aimed arrow (23) or two quick ones (10).
const G_HP: f32 = 20.0;
const G_HURT_R: f32 = 0.55 * G_H;
/// Flung off the seat DOWN THE BLOW, m/s along the blade and up, under a gravity heavier than the world's — a 0.65 m body on the world's 9.8 floats.
const G_FLING: f32 = 2.8;
const G_FLING_UP: f32 = 2.4;
const G_GRAV: f32 = 12.0;
const G_TUMBLE: f32 = 420.0;
const G_BOUNCE: f32 = 0.25;
/// How far the rump root lies over the ground once it is down — the body's own half-thickness, or the corpse is buried to the waist.
const G_LIE: f32 = 0.16 * G_H;
const G_CHIP = 8;
const G_SPARK_N = 12;
const G_CHIP_SPRAY = foe.Spray{
    .fanLo = 0.3,  .fanHi = 1.3,
    .upLo = 0.6,   .upHi = 2.4,
    .lifeLo = 0.28, .lifeHi = 0.50,
    .rLo = 0.016,  .rHi = 0.034,
    .r1 = 0.006,   .col = G_HIDE_LT, .grav = 8.0,
    .stretch = 0.02, .bounce = 0.35,
};
/// Its lightning going out: the one cold-blue thing in the air (`archer.zig`'s law on the spark).
const G_BURST = foe.Spray{
    .fanLo = 0.8,  .fanHi = 3.0,
    .upLo = 0.4,   .upHi = 2.6,
    .lifeLo = 0.10, .lifeHi = 0.28,
    .rLo = 0.018,  .rHi = 0.040,
    .r1 = 0.004,   .col = G_SPARK, .grav = 0.0,
    .col1 = rgba(120, 140, 220, 0), .drag = 4.0,
};

const RiderState = enum { seated, flung, down };
const Rider = struct {
    vit: combat.Vitals = combat.Vitals.initFoe(G_HP, 999, 999),
    state: RiderState = .seated,
    at: rl.Vector3 = mathx.zero3,
    vel: rl.Vector3 = mathx.zero3,
    yaw: f32 = 0,
    tumble: f32 = 0,
    spin: f32 = 0,
    restTumble: f32 = 90.0,
    landings: u8 = 0,
    flungFor: f32 = 0,
};

pub const Model = struct {
    bone: [N]rl.Mesh,
    bell: rl.Mesh,
    jaw: rl.Mesh,
    gremlin: [G_N]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "tolling hollow");
        var bone: [N]rl.Mesh = undefined;
        bone[ROOT] = pelvisMesh();
        bone[SPINE] = abdomenMesh();
        bone[CHEST] = chestMesh();
        bone[NECK] = neckMesh();
        bone[SKULL] = skullMesh();
        bone[HIPL] = thighMesh();
        bone[KNEEL] = shankMesh();
        bone[ANKL] = footMesh(1.0);
        bone[HIPR] = thighMesh();
        bone[KNEER] = shankMesh();
        bone[ANKR] = footMesh(-1.0);
        bone[SHL] = upperArmMesh();
        bone[ELL] = forearmMesh();
        bone[WRL] = handMesh();
        bone[SHR] = upperArmMesh();
        bone[ELR] = forearmMesh();
        bone[WRR] = handMesh();
        bone[CLAPPER] = clapperMesh();
        var gremlin: [G_N]rl.Mesh = undefined;
        gremlin[G_RUMP] = gRumpMesh();
        gremlin[G_TORSO] = gTorsoMesh();
        gremlin[G_HEAD] = gHeadMesh();
        gremlin[G_ARML] = gArmMesh(1.0);
        gremlin[G_ARMR] = gArmMesh(-1.0);
        gremlin[G_LEGL] = gLegMesh(1.0);
        gremlin[G_LEGR] = gLegMesh(-1.0);
        gremlin[G_SCARF] = gScarfMesh();
        return .{ .bone = bone, .bell = bellMesh(), .jaw = jawMesh(), .gremlin = gremlin, .mat = mat };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, h: *const Hollow) void {
        for (0..N) |i| rl.drawMesh(self.bone[i], self.mat, h.xf[i]);
        rl.drawMesh(self.bell, self.mat, h.bellXf());
        rl.drawMesh(self.jaw, self.mat, h.jawXf);
        for (0..G_N) |i| rl.drawMesh(self.gremlin[i], self.mat, h.gxf[i]);
    }
};

pub const Hollow = struct {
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
    scale: f32 = SCALE,
    seed: f32 = 0,
    state: State = .idle,
    t: f32 = 0,
    elapsed: f32 = 0,
    biteCool: f32 = 0,
    tollCool: f32 = 0,
    sparkCool: f32 = 0,
    sparksOut: u8 = 0,

    bell: anim.Spring = .{},
    jaw: anim.Spring = .{},
    bellAng: f32 = 0,
    rider: Rider = .{},

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    heroLatch: bool = false,
    heroHit: ?combat.Hit = null,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    justDied: bool = false,
    parried: bool = false,
    tolled: bool = false,
    gaped: bool = false,
    snapped: bool = false,
    /// The creature says WHEN and `game.zig` puts the shot in the pool — the projectile is another array of another type.
    sparked: bool = false,
    heaved: bool = false,
    clanked: bool = false,
    yelped: bool = false,
    unseated: bool = false,

    phase: f32 = 0,
    moving: f32 = 0,
    fwdB: f32 = 1,
    latB: f32 = 0,
    speed: f32 = 0,
    speedS: f32 = 0,
    knockWas: f32 = 0,

    fade: f32 = 0,
    gone: bool = false,

    parts: [NPART]foe.Particle = [_]foe.Particle{.{}} ** NPART,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),

    xf: [N]rl.Matrix = undefined,
    bellMat: rl.Matrix = undefined,
    jawXf: rl.Matrix = undefined,
    gxf: [G_N]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Hollow {
        var h = Hollow{
            .pos = home,
            .home = home,
            .facing = faceYaw,
            .scale = scale * SCALE,
            .seed = seed,
        };
        h.rest = REST;
        h.fxRng = foe.fxStream(seed, 63311.0, 0xB311);
        h.tollCool = 1.2 + seed * 2.4;
        h.pose();
        return h;
    }

    pub fn kind(_: *const Hollow) wf.FoeKind {
        return .tolling_hollow;
    }

    pub fn centerWorld(self: *const Hollow) rl.Vector3 {
        return foe.bodyPoint(self.pos, 0.62 * H, self.scale, 0);
    }
    pub fn topWorld(self: *const Hollow) rl.Vector3 {
        return foe.bodyPoint(self.pos, 1.05 * H, self.scale, 0);
    }
    pub fn lockPoint(self: *const Hollow) rl.Vector3 {
        return foe.markOn(self.xf[SKULL], archermod.LOCK_AT);
    }
    pub fn hurtRadius(self: *const Hollow) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Hollow) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Hollow) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Hollow) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Hollow) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn airborne(_: *const Hollow) bool {
        return false;
    }
    pub fn flashFrac(self: *const Hollow) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn soulValue(_: *const Hollow) u32 {
        return SOULS;
    }
    pub fn stature(self: *const Hollow) f32 {
        return H * self.scale;
    }
    pub fn jawWorld(self: *const Hollow) rl.Vector3 {
        return foe.markOn(self.xf[SKULL], v3(0, -0.020 * H, 0.075 * H));
    }
    pub fn bellXf(self: *const Hollow) rl.Matrix {
        return self.bellMat;
    }
    /// The bell, not the body — that is what the radius is measured from (`foe.rouseWithin`).
    pub fn bellWorld(self: *const Hollow) rl.Vector3 {
        return foe.markOn(self.xf[CHEST], BELL_AT);
    }
    pub fn riderSeated(self: *const Hollow) bool {
        return self.rider.state == .seated;
    }
    /// The rider's torso off the POSE: the point its mark rides and the centre of the sphere a blade is tested against.
    pub fn riderWorld(self: *const Hollow) rl.Vector3 {
        return foe.markOn(self.gxf[G_TORSO], mathx.zero3);
    }
    pub fn lockParts(self: *const Hollow) u8 {
        return if (self.riderSeated()) 2 else 1;
    }
    pub fn lockPointAt(self: *const Hollow, i: u8) rl.Vector3 {
        return if (i == 1) self.riderWorld() else self.lockPoint();
    }
    fn riderPart(self: *const Hollow) foe.Part {
        return .{ .center = self.riderWorld(), .r = G_HURT_R * self.scale };
    }

    pub fn navWant(self: *const Hollow, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle and self.state != .walk) return null;
        return foe.navChase(self, hero, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Hollow, at: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, at, TURN_RATE, dt);
    }

    fn toImpact(self: *const Hollow) ?f32 {
        if (self.state != .bite) return null;
        return BITE_WIND + BITE_STRIKE * BITE_IMPACT_K - self.t;
    }

    fn parryable(self: *const Hollow) ?f32 {
        _ = foe.parryOpen(self, self.toImpact()) orelse return null;
        return foe.hurtReach(BITE_R, self.scale);
    }

    fn takeParry(self: *Hollow) void {
        const reach = self.parryable() orelse self.parry.reach() orelse return;
        if (!foe.caught(self, reach, self.toImpact(), null)) return;
        self.biteCool = BITE_COOL;
        self.chips(self.jawWorld(), mathx.dirXZ(self.pos, self.parry.at), 10, 3.0);
        self.enterStun(if (foe.parryBroke(self)) .stunheavy else .stunlight);
    }

    pub fn update(self: *Hollow, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        self.heroHit = null;
        self.tolled = false;
        self.gaped = false;
        self.snapped = false;
        self.sparked = false;
        self.heaved = false;
        self.clanked = false;
        self.yelped = false;
        self.unseated = false;
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.justDied = false;
        self.parried = false;
        self.stateStep(dt, hero, bounds);
        self.takeParry();
        self.tryHit(blade);
        return self.heroHit;
    }

    fn stateStep(self: *Hollow, dt: f32, hero: rl.Vector3, bounds: f32) void {
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer grip.hold(&self.pos);

        self.t += dt;
        self.elapsed += dt;
        self.vit.tick(dt);
        self.biteCool = mathx.maxF(0, self.biteCool - dt);
        self.tollCool = mathx.maxF(0, self.tollCool - dt);
        self.sparkCool = mathx.maxF(0, self.sparkCool - dt);
        foe.tickBody(self, dt, hero, bounds, AGGRO_R, SHOVE_DECAY);

        var moveSpeed: f32 = 0;
        var movedDist: f32 = 0;
        var moveYaw: ?f32 = null;

        switch (self.state) {
            .dead => {
                self.speed = 0;
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, archermod.DISSOLVE);
            },
            .stunlight, .stunheavy => {
                self.speed = 0;
                if (foe.stunOver(self, self.state == .stunheavy)) self.enter(.idle);
            },
            .bite => {
                if (self.t < BITE_WIND) self.faceToward(hero, dt);
                self.speed = 0;
                const span = BITE_WIND * (1.0 - BITE_LUNGE_FROM) + BITE_STRIKE;
                const lunge = mathx.sliceIn(self.t, dt, BITE_WIND * BITE_LUNGE_FROM, BITE_WIND + BITE_STRIKE);
                if (lunge > 0) mathx.stepXZ(&self.pos, mathx.headingDir(self.facing), BITE_LUNGE * self.scale * (lunge / span), bounds);
                if (self.t >= BITE_WIND + BITE_STRIKE * BITE_IMPACT_K and self.t < BITE_WIND + BITE_STRIKE) self.tryBite(hero);
                if (self.t >= BITE_WIND + BITE_STRIKE + BITE_RECOVER) {
                    self.biteCool = BITE_COOL;
                    self.heroLatch = false;
                    self.enter(.idle);
                }
            },
            .toll => {
                self.faceToward(hero, dt * 0.3);
                self.speed = 0;
                const swingT = self.t - TOLL_WIND;
                if (swingT >= 0) {
                    const at = TOLL_SWING * TOLL_HIT_AT;
                    if (swingT - dt < at and swingT >= at) {
                        self.tolled = true;
                        self.tollCool = TOLL_COOL;
                    }
                }
                if (self.t >= TOLL_WIND + TOLL_SWING + TOLL_RECOVER) self.enter(.idle);
            },
            .spark => {
                self.faceToward(hero, dt * 0.5);
                self.speed = 0;
                const since = self.t - SPARK_WIND;
                if (since >= 0 and self.sparksOut < SPARK_N and self.riderSeated() and
                    since >= @as(f32, @floatFromInt(self.sparksOut)) * SPARK_GAP)
                {
                    self.sparksOut += 1;
                    self.sparked = true;
                }
                if (self.t >= SPARK_WIND + volleySpan() + SPARK_RECOVER) {
                    self.sparkCool = SPARK_CD;
                    self.enter(.idle);
                }
            },
            .idle, .walk => {
                const sensed = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
                switch (classify(sensed, triggerR(foe.HERO_R, self.scale), self.biteCool <= 0, self.tollCool <= 0, self.sparkCool <= 0 and self.riderSeated())) {
                    .bite => {
                        self.speed = 0;
                        self.heroLatch = false;
                        self.enter(.bite);
                    },
                    .toll => {
                        self.speed = 0;
                        self.enter(.toll);
                    },
                    .spark => {
                        self.speed = 0;
                        self.enter(.spark);
                    },
                    .walk => {
                        const want = hero;
                        const gap = mathx.distXZ(self.pos, want);
                        const stop = stopR(foe.HERO_R, self.scale);
                        self.faceToward(self.nav.aim(self.pos, want), dt);
                        if (gap > stop) {
                            self.speed = approach(self.speed, CHASE_SPEED, ACCEL * dt);
                            foe.stride(self, dt, bounds, &movedDist, &moveSpeed, &moveYaw);
                            self.state = .walk;
                        } else {
                            self.speed = approach(self.speed, 0, ACCEL * dt);
                            self.state = .idle;
                        }
                    },
                    .hold => {
                        const ps = foe.postStep(self, dt, bounds, WALK_SPEED, sensed, AGGRO_R);
                        if (ps.yaw) |w| {
                            self.speed = approach(self.speed, ps.speed, ACCEL * dt);
                            moveSpeed = self.speed;
                            movedDist = ps.moved;
                            moveYaw = w;
                            self.facing = mathx.approachAngle(self.facing, w, TURN_RATE * dt);
                            self.state = .walk;
                        } else if (mathx.distXZ(self.pos, foe.homeFor(self)) > HOME_R) {
                            self.faceToward(self.nav.aim(self.pos, foe.tetherFor(self)), dt);
                            self.speed = approach(self.speed, WALK_SPEED, ACCEL * dt);
                            foe.stride(self, dt, bounds, &movedDist, &moveSpeed, &moveYaw);
                            self.state = .walk;
                        } else {
                            self.speed = approach(self.speed, 0, ACCEL * dt);
                            self.state = .idle;
                        }
                    },
                }
            },
        }

        heromod.advanceGait(&self.phase, &self.moving, &self.fwdB, &self.latB, &self.speedS, dt, movedDist / self.scale, moveSpeed, moveYaw, self.facing);
        self.tickBell(dt);
        _ = self.jaw.step(self.jawTarget(), 2900, 0.67, dt);
        self.tickRider(dt);
        self.pose();
    }

    fn tickRider(self: *Hollow, dt: f32) void {
        const r = &self.rider;
        const floor = self.pos.y + G_LIE * self.scale;
        switch (r.state) {
            .seated => {},
            .flung => {
                r.flungFor += dt;
                r.vel.y -= G_GRAV * dt;
                r.at = mathx.addV(r.at, mathx.scaleV(r.vel, dt));
                r.tumble += r.spin * dt;
                if (r.at.y > floor) return;
                r.at.y = floor;
                r.landings += 1;
                if (r.landings == 1 and -r.vel.y > 1.2) {
                    r.vel = v3(r.vel.x * 0.5, -r.vel.y * G_BOUNCE, r.vel.z * 0.5);
                    r.spin *= 0.35;
                } else {
                    r.vel = mathx.zero3;
                    r.spin = 0;
                    r.restTumble = 90.0 + 180.0 * @round((r.tumble - 90.0) / 180.0);
                    r.state = .down;
                }
            },
            .down => r.tumble = approach(r.tumble, r.restTumble, dt * 300.0),
        }
    }

    fn unseat(self: *Hollow, dir: rl.Vector3) void {
        const seat = foe.markOn(self.gxf[G_RUMP], mathx.zero3);
        self.rider = .{
            .vit = self.rider.vit,
            .state = .flung,
            .at = seat,
            .vel = v3(dir.x * G_FLING, G_FLING_UP, dir.z * G_FLING),
            .yaw = mathx.headingXZ(dir),
            .spin = G_TUMBLE,
        };
        self.unseated = true;
        foe.ownSpray(self, seat, dir, G_SPARK_N, 3.2, self.scale, G_BURST);
        if (self.state == .spark) self.enter(.idle);
    }

    fn tickBell(self: *Hollow, dt: f32) void {
        var want = -BELL_DRAG * self.speedS;
        if (self.state == .toll) {
            const swingT = self.t - TOLL_WIND;
            want = if (swingT < 0)
                BELL_HAUL * 0.42 * mathx.smoothstep(0, TOLL_WIND * 0.9, self.t)
            else
                -BELL_HAUL * foe.swingCurve(mathx.clampF(swingT / TOLL_SWING, 0, 1));
        }
        self.bellAng = self.bell.step(want, BELL_STIFF, BELL_ZETA, dt);
        const crossed = (self.knockWas < 0) != (self.bellAng < 0);
        if (crossed and self.state != .toll and @abs(self.bell.vel) > 6.0) self.clanked = true;
        self.knockWas = self.bellAng;
    }

    fn tryBite(self: *Hollow, hero: rl.Vector3) void {
        if (!foe.billFront(self, hero, foe.hurtReach(BITE_R, self.scale), BITE_FRONT_DOT, BITE_HIT)) return;
        self.snapped = true;
    }

    pub fn tryHit(self: *Hollow, blade: foe.Blade) void {
        if (self.state == .dead) return;
        if (self.riderSeated()) {
            if (foe.reachedPart(self, &self.rider.vit, blade, self.riderPart())) |s| {
                self.hits += 1;
                foe.ownSpray(self, s.contact, s.dir, G_CHIP, 2.4, self.scale, G_CHIP_SPRAY);
                if (s.reaction == .death) self.unseat(s.dir);
                return;
            }
        }
        const s = foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, .{ .light = 0.55, .heavy = 1.30 });
        self.chips(s.contact, s.dir, if (heavy) CHIP_HEAVY else CHIP_LIGHT, if (heavy) 3.0 else 2.0);
        self.yelped = true;
        switch (s.reaction) {
            .death => {
                self.chips(s.contact, s.dir, CHIP_DEATH, 2.8);
                self.enterDeath();
            },
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn chips(self: *Hollow, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32) void {
        foe.ownSpray(self, at, dir, n, spd, self.scale, CHIP_SPRAY);
    }

    fn enter(self: *Hollow, s: State) void {
        self.state = s;
        self.t = 0;
        switch (s) {
            .bite => self.gaped = true,
            .toll => self.heaved = true,
            .spark => {
                self.sparksOut = 0;
                self.heaved = true;
            },
            else => {},
        }
    }
    fn enterStun(self: *Hollow, s: State) void {
        self.state = s;
        self.t = 0;
        self.heroLatch = false;
        self.sparked = false;
        self.tolled = false;
    }
    fn enterDeath(self: *Hollow) void {
        if (self.state == .dead) return;
        self.enterStun(.dead);
        self.justDied = true;
    }

    pub fn stagger(self: *Hollow, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugKill(self: *Hollow) void {
        self.enterDeath();
    }
    pub fn debugToll(self: *Hollow) void {
        self.tollCool = 0;
        self.enter(.toll);
    }
    pub fn debugBite(self: *Hollow) void {
        self.biteCool = 0;
        self.heroLatch = false;
        self.enter(.bite);
    }
    pub fn stageGather(self: *Hollow, u: f32) void {
        self.state = .toll;
        self.t = mathx.clampF(u, 0, 1) * (TOLL_WIND + TOLL_SWING);
        self.pose();
    }

    pub fn drawFx(self: *const Hollow) void {
        foe.drawParticles(&self.parts);
    }

    pub fn draw(self: *const Hollow, model: *const Model) void {
        if (self.gone) return;
        model.draw(self);
    }

    fn stunAmount(self: *const Hollow) f32 {
        return foe.stunShape(self, foe.stunCurve);
    }

    /// -1 fully cocked back, +1 fully through: the bite's ONE clock, so the gape and the snap cannot tell different stories. Zero outside the move.
    fn biteAmt(self: *const Hollow) f32 {
        if (self.state != .bite) return 0;
        return foe.strokeAmt(self.t, BITE_WIND, 0.85, BITE_STRIKE, BITE_RECOVER, 0.7);
    }

    /// How far round its shoulders are hauled for the toll, -1 gathered to +1 driven through.
    fn tollAmt(self: *const Hollow) f32 {
        if (self.state != .toll) return 0;
        return foe.strokeAmt(self.t, TOLL_WIND, 0.92, TOLL_SWING, TOLL_RECOVER, 0.75);
    }

    fn jawTarget(self: *const Hollow) f32 {
        if (self.state != .bite) return if (self.state == .dead) 19 else 0;
        const hit = BITE_WIND + BITE_STRIKE * BITE_IMPACT_K;
        return anim.keyAt(&.{
            .{ .t = 0, .v = 0 },
            .{ .t = 0.72 * BITE_WIND, .v = 44, .ease = .decel },
            .{ .t = BITE_WIND, .v = 44, .ease = .hold },
            .{ .t = hit - 0.038, .v = 0, .ease = .accel },
            .{ .t = hit + 0.068, .v = 9, .ease = .decel },
            .{ .t = hit + 0.32, .v = 0 },
        }, self.t);
    }

    pub fn pose(self: *Hollow) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(foe.SINK_HUMANOID, self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const hipY = self.rest[ROOT].y;
        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.5);
        const stun = self.stunAmount();
        const m = self.moving * (1.0 - dk);
        const pel = heromod.pelvisChannels(self.phase, m, self.fwdB, self.latB, A_PROT);
        const bite = self.biteAmt();
        const toll = self.tollAmt();

        const bodyPitch = HUNCH + 9.0 * bite + 6.0 * toll - 26.0 * stun + 40.0 * dk;
        const leanX = PELVIS_SHARE * bodyPitch;
        const waist = (1.0 - PELVIS_SHARE) * bodyPitch;
        const lumber = 4.2 * mathx.sinf(std.math.tau * self.phase) * m;
        const breathe = mathx.sinf(self.elapsed * 1.15 + self.seed * 6.28) * (1.0 - m);

        var wx: [N]rl.Matrix = undefined;
        const collapse = lerpF(hipY, 0.26 * H, dk);
        const pelvY = if (dead) collapse else hipY + pel.bob - pel.dip + 0.004 * H * breathe;
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = 11.0 * dk + lumber * 0.5,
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
        self.poseUpper(&wx, waist, bite, toll, stun, dk, pel.prot, lumber, breathe);
        self.xf = wx;
        self.jawXf = mathx.placeAt(JAW_PIN, mul(tr(0, -JAW_PIN.y, -JAW_PIN.z), rx(self.jaw.v)), wx[SKULL]);
        self.bellMat = mathx.placeAt(BELL_AT, rx(-0.42 * self.bellAng), wx[CHEST]);
        const lag = mathx.clampF(self.bell.vel * 0.09, -23, 23);
        self.xf[CLAPPER] = mathx.placeAt(CLAPPER_PIN, mul(tr(0, -CLAPPER_PIN.y, 0), rx(lag)), self.bellMat);
        self.poseGremlin(fs, dead, dk);
    }

    fn poseGremlin(self: *Hollow, fs: f32, dead: bool, dk: f32) void {
        const gs = fs;
        const seated = self.riderSeated();
        // -1..+1 of the bell's own haul, so the lean is the SWING and never a second clock.
        const swing = if (seated) mathx.clampF(self.bellAng / BELL_HAUL, -1, 1) else 0;
        const haul = if (seated) self.haulAmt() else 0;
        const aim = if (seated) self.aimAmt() else 0;
        const flung: f32 = if (self.rider.state == .flung) mathx.smoothstep(0, 0.12, self.rider.flungFor) else 0;
        const limp: f32 = if (self.rider.state == .down) 1 else 0;
        const dead_k = mathx.maxF(dk, limp);
        const stoop = G_STOOP + 34.0 * haul - 16.0 * aim + 40.0 * dead_k - 30.0 * flung;
        const fidget = if (dead or !seated) 0 else mathx.sinf(self.elapsed * 5.4 + self.seed * 6.28) * 3.4;

        var g: [G_N]rl.Matrix = undefined;
        if (seated) {
            const seat = foe.markOn(self.bellMat, v3(0, G_SEAT, 0));
            g[G_RUMP] = mul(
                mul(scaleM(gs, gs, gs), mul3(
                    rz(-18.0 * swing + fidget * 0.4 + 26.0 * dk),
                    rx(-G_BRACE * swing * BELL_HAUL * 0.5),
                    ry(mathx.degrees(self.facing)),
                )),
                heromod.rootAt(seat),
            );
        } else {
            g[G_RUMP] = mul(
                mul(scaleM(gs, gs, gs), mul(rx(self.rider.tumble), ry(mathx.degrees(self.rider.yaw)))),
                heromod.rootAt(self.rider.at),
            );
        }
        heromod.setJoint(&g, &G_REST, G_TORSO, G_RUMP, mul(rx(stoop * 0.55), rz(fidget * 0.5)));
        heromod.setJoint(&g, &G_REST, G_SCARF, G_TORSO, mul(
            rx(8 + 16 * swing - 21 * flung + fidget * 1.9),
            ry(-16 - 26 * swing + fidget * 2.7),
        ));
        heromod.setJoint(&g, &G_REST, G_HEAD, G_TORSO, mul3(
            rx(stoop * 0.45 - 30.0 * aim + 24.0 * dead_k),
            ry(fidget * 1.6 + (if (dead or !seated) 0 else 18 * art.glance(self.elapsed * 1.2, self.seed)) * (1 - aim)),
            rz(fidget),
        ));
        inline for (.{ G_ARML, G_ARMR }, .{ 1.0, -1.0 }) |arm, side| {
            const lift = -86.0 * haul - 62.0 * aim + 14.0 * side * fidget - 110.0 * flung;
            heromod.setJoint(&g, &G_REST, arm, G_TORSO, mul(
                rx(lift + 40.0 * dead_k),
                rz(side * (26.0 - 14.0 * aim - 10.0 * haul + 30.0 * flung)),
            ));
        }
        inline for (.{ G_LEGL, G_LEGR }, .{ 1.0, -1.0 }) |leg, side| {
            heromod.setJoint(&g, &G_REST, leg, G_RUMP, mul(
                rx(38.0 + 12.0 * haul - 24.0 * dead_k - 26.0 * flung),
                rz(side * (30.0 + 6.0 * @abs(swing) + 18.0 * flung)),
            ));
        }
        self.gxf = g;
    }

    /// 0..1, HELD flat across all three sparks — the arms do not re-cock between them, which is what "staggered volley" means.
    fn aimAmt(self: *const Hollow) f32 {
        if (self.state != .spark) return 0;
        if (self.t < SPARK_WIND) return mathx.smoothstep(0, SPARK_WIND * 0.9, self.t);
        const after = self.t - SPARK_WIND - volleySpan();
        if (after <= 0) return 1.0;
        return 1.0 - mathx.smoothstep(0, SPARK_RECOVER * 0.6, after);
    }

    /// Between the rider's two fists, off the POSED arms. `G_FIST` is the mesh's own hand position, so the glow you can see and the point the shot leaves cannot part company.
    pub fn sparkWorld(self: *const Hollow) rl.Vector3 {
        const l = foe.markOn(self.gxf[G_ARML], G_FIST);
        const r = foe.markOn(self.gxf[G_ARMR], v3(-G_FIST.x, G_FIST.y, G_FIST.z));
        return mathx.scaleV(mathx.addV(l, r), 0.5);
    }

        /// 0..1 off the toll's own clock and nothing else.
    fn haulAmt(self: *const Hollow) f32 {
        if (self.state != .toll) return 0;
        if (self.t < TOLL_WIND) return mathx.smoothstep(0, TOLL_WIND * 0.92, self.t);
        const swingT = self.t - TOLL_WIND;
        if (swingT < TOLL_SWING) return 1.0 - mathx.smoothstep(0, TOLL_SWING * 0.7, swingT);
        return 0;
    }

    fn poseUpper(
        self: *Hollow,
        wx: *[N]rl.Matrix,
        waist: f32,
        bite: f32,
        toll: f32,
        stun: f32,
        dk: f32,
        prot: f32,
        lumber: f32,
        breathe: f32,
    ) void {
        const rest = self.rest;
        const twoPi = std.math.tau;
        const m = self.moving * (1.0 - dk);
        const wonk = (self.seed - 0.5) * 7.0;
        const nod = 1.8 * mathx.cosf(2.0 * twoPi * self.phase) * m;
        const twist = 26.0 * toll;

        setLocal(wx, SPINE, rest, mul3(rx(waist * 0.44 + nod), ry(-0.35 * prot + twist * 0.45), rz(wonk * 0.5 - 0.3 * lumber)));
        setLocal(wx, CHEST, rest, mul3(rx(waist * 0.56 + nod * 0.6 + 1.2 * breathe), ry(-0.5 * prot + twist * 0.55), rz(-wonk * 0.3 - 0.2 * lumber)));
        setLocal(wx, NECK, rest, rx(-14.0 * bite + 8.0 * dk - 6.0 * stun));
        setLocal(wx, SKULL, rest, mul3(
            rx(-22.0 * bite + 16.0 * dk - 24.0 * stun + 3.0 * breathe),
            ry(-0.5 * prot - twist * 0.25 + 7 * art.glance(self.elapsed * 0.42, self.seed) * (1 - bite) * (1 - dk)),
            rz(wonk),
        ));

        const armStun = -48.0 * stun;
        const swing = -14.0 * heromod.armSwing(self.phase) * m * @abs(self.fwdB);
        const reach = 34.0 * mathx.maxF(bite, 0);
        inline for (.{ SHL, SHR }, .{ ELL, ELR }, .{ WRL, WRR }, .{ 1.0, -1.0 }) |sh, el, wr, side| {
            const s = if (side > 0) swing else -swing;
            setLocal(wx, sh, rest, mul3(rx(-(4.0 + s - reach) + armStun - 22.0 * dk), ry(0), rz(side * (14.0 + 4.0 * @abs(wonk)))));
            setLocal(wx, el, rest, rx(-(26.0 + 10.0 * @abs(s) * 0.1)));
            setLocal(wx, wr, rest, rz(side * 6.0));
        }
    }
};

/// Both rings ride the body (`foe.triggerBand`): the bite is `hurtReach` off a scaled jaw.
pub fn triggerR(quarryR: f32, scale: f32) f32 {
    return foe.triggerBand(BITE_TRIGGER_R + quarryR, SCALE, scale);
}
fn stopR(quarryR: f32, scale: f32) f32 {
    return foe.triggerBand(BITE_R * STOP_FRAC + quarryR, SCALE, scale);
}
comptime {
    std.debug.assert(stopR(foe.HERO_R, SCALE) < triggerR(foe.HERO_R, SCALE));
}

const CAP_N = wf.MAX_PER_KIND;

pub const Belfry = struct {
    model: Model,
    band: [CAP_N]Hollow = undefined,
    n: usize = 0,

    pub fn init(shader: rl.Shader) Belfry {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Belfry) []Hollow {
        return self.band[0..self.n];
    }
    pub fn liveConst(self: *const Belfry) []const Hollow {
        return self.band[0..self.n];
    }
    pub fn reset(self: *Belfry, m: *const wf.Map) void {
        foe.resetGroup(Hollow, &self.band, &self.n, m, .tolling_hollow);
    }
    pub fn clear(self: *Belfry) void {
        self.n = 0;
    }
    pub fn setShader(self: *Belfry, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn update(self: *Belfry, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        return foe.groupBlow(self.live(), dt, hero, bounds, blade);
    }
    pub fn draw(self: *const Belfry, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Belfry) void {
        for (self.liveConst()) |*h| h.drawFx();
    }
    pub fn pierce(self: *Belfry, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn setParry(self: *Belfry, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Belfry) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn anyDied(self: *const Belfry) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Belfry) u32 {
        return foe.soulsEach(self.liveConst());
    }
    pub fn totalHits(self: *const Belfry) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Belfry) u32 {
        return foe.aliveCount(self.liveConst());
    }
};


pub fn sparkMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x5AA7);
    b.setMat(.plain);
    b.addBlob(mathx.zero3, v3(0.062, 0.058, 0.088), 6, 9, rgba(140, 164, 230, 96));
    b.addBlob(v3(0, 0, 0.012), v3(0.034, 0.032, 0.052), 5, 8, rgba(250, 252, 255, 18));
    var arm: u32 = 0;
    while (arm < 4) : (arm += 1) {
        const a = rng.range(0, std.math.tau);
        const out = rng.range(0.055, 0.085);
        const along = rng.range(-0.06, 0.05);
        const elbow = v3(mathx.cosf(a) * out, mathx.sinf(a) * out, along);
        const kinkA = a + rng.range(0.5, 1.4) * (if (rng.float() < 0.5) @as(f32, 1) else -1);
        const tip = v3(
            elbow.x + mathx.cosf(kinkA) * rng.range(0.04, 0.07),
            elbow.y + mathx.sinf(kinkA) * rng.range(0.04, 0.07),
            elbow.z + rng.range(-0.05, 0.03),
        );
        b.addCapsule(v3(0, 0, 0.01), elbow, 0.011, 0.008, 4, rgba(236, 242, 255, 30));
        b.addCapsule(elbow, tip, 0.008, 0.005, 4, rgba(170, 192, 240, 70));
    }
    return b.toModel(shader);
}


fn gRumpMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB401);
    b.setMat(.hide);
    b.addBlob(v3(0, 0.02 * G_H, 0), v3(0.22 * G_H, 0.18 * G_H, 0.21 * G_H), 5, 8, G_HIDE);
    b.addBlob(v3(0, -0.06 * G_H, -0.03 * G_H), v3(0.17 * G_H, 0.10 * G_H, 0.15 * G_H), 4, 7, G_HIDE_DK);
    b.addCapsule(
        v3(0, -0.02 * G_H, -0.14 * G_H),
        v3(0.03 * G_H * rng.signed(), -0.16 * G_H, -0.30 * G_H),
        0.045 * G_H,
        0.028 * G_H,
        6,
        G_HIDE_DK,
    );
    b.addBlob(v3(0.02 * G_H * rng.signed(), -0.17 * G_H, -0.31 * G_H), v3(0.035 * G_H, 0.030 * G_H, 0.035 * G_H), 4, 6, G_HIDE_LT);
    return b.toMesh();
}

const G_RED = rgba(91, 24, 13, 255);
const G_HEM = rgba(53, 10, 6, 255);

fn gScarfMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.cloth);
    b.addBlob(mathx.zero3, v3(0.063 * G_H, 0.05 * G_H, 0.052 * G_H), 6, 10, G_RED);
    art.plume(&b, mathx.zero3, v3(0.13 * G_H, 0.07 * G_H, -0.24 * G_H), v3(0.04 * G_H, -0.22 * G_H, -0.49 * G_H), v3(0.052 * G_H, 0.016 * G_H, 0), G_RED, G_HEM);
    art.plume(&b, mathx.zero3, v3(-0.02 * G_H, -0.03 * G_H, -0.19 * G_H), v3(-0.13 * G_H, -0.20 * G_H, -0.34 * G_H), v3(0.041 * G_H, 0.024 * G_H, 0), G_HEM, G_RED);
    return b.toMesh();
}

fn gTorsoMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB402);
    b.setMat(.hide);
    b.addCapsule(v3(0, -0.10 * G_H, 0), v3(0, 0.16 * G_H, 0.02 * G_H), 0.17 * G_H, 0.18 * G_H, 9, G_HIDE);
    var i: u32 = 0;
    while (i < 3) : (i += 1) {
        const y = -0.02 * G_H + 0.06 * G_H * @as(f32, @floatFromInt(i));
        b.addCapsule(
            v3(-0.12 * G_H, y, 0.07 * G_H),
            v3(0.12 * G_H, y + 0.012 * G_H * rng.signed(), 0.07 * G_H),
            0.016 * G_H,
            0.016 * G_H,
            5,
            G_HIDE_DK,
        );
    }
    b.setMat(.cloth);
    b.addBlob(v3(0, 0.161 * G_H, 0.015 * G_H), v3(0.203 * G_H, 0.079 * G_H, 0.19 * G_H), 8, 14, G_RED);
    b.addBlob(v3(0, 0.123 * G_H, 0.025 * G_H), v3(0.185 * G_H, 0.056 * G_H, 0.181 * G_H), 7, 14, G_HEM);
    b.setMat(.gilt);
    b.addBlob(v3(-0.065 * G_H, 0.129 * G_H, 0.191 * G_H), v3(0.041 * G_H, 0.048 * G_H, 0.024 * G_H), 6, 9, BRONZE_LIP);
    return b.toMesh();
}

fn gHeadMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB403);
    b.setMat(.hide);
    art.mottled(&b, v3(0, 0.04 * G_H, 0), v3(0.17 * G_H, 0.15 * G_H, 0.18 * G_H), 9, 14, G_HIDE_DK, G_HIDE_LT, 4);
    b.addBlob(v3(0, -0.02 * G_H, 0.12 * G_H), v3(0.10 * G_H, 0.075 * G_H, 0.08 * G_H), 5, 8, G_HIDE_LT);
    inline for (.{ 1.0, -1.0 }, .{ 1.0, 0.82 }) |side, grade| {
        const tip = v3(side * 0.20 * G_H * grade, (0.24 + 0.06 * grade) * G_H, -0.05 * G_H + 0.02 * G_H * rng.signed());
        b.addCapsule(v3(side * 0.11 * G_H, 0.11 * G_H, -0.01 * G_H), tip, 0.055 * G_H * grade, 0.022 * G_H, 6, G_HIDE);
        b.addBlob(tip, v3(0.030 * G_H, 0.026 * G_H, 0.030 * G_H), 4, 6, G_HIDE_LT);
    }
    b.setMat(.flame);
    inline for (.{ 1.0, -1.0 }) |side| {
        b.addBlob(v3(side * 0.075 * G_H, 0.055 * G_H, 0.145 * G_H), v3(0.033 * G_H, 0.030 * G_H, 0.020 * G_H), 4, 6, G_EYE);
    }
    return b.toMesh();
}

fn gArmMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(if (side > 0) 0xB404 else 0xB405);
    b.setMat(.hide);
    const drop = v3(side * G_FIST.x, G_FIST.y, G_FIST.z);
    const elbow = v3(side * 0.04 * G_H, -0.15 * G_H, 0.01 * G_H);
    b.addCapsule(mathx.zero3, elbow, 0.058 * G_H, 0.046 * G_H, 7, G_HIDE);
    b.addCapsule(elbow, drop, 0.046 * G_H, 0.036 * G_H, 7, G_HIDE);
    b.addBlob(elbow, v3(0.055 * G_H, 0.050 * G_H, 0.055 * G_H), 4, 7, G_HIDE_LT);
    b.addBlob(drop, v3(0.070 * G_H * rng.range(0.94, 1.08), 0.062 * G_H, 0.066 * G_H), 5, 8, G_HIDE);
    b.setMat(.flame);
    b.addBlob(v3(drop.x, drop.y + 0.02 * G_H, drop.z + 0.045 * G_H), v3(0.036 * G_H, 0.036 * G_H, 0.030 * G_H), 4, 7, G_SPARK);
    return b.toMesh();
}

fn gLegMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    const knee = v3(side * 0.10 * G_H, 0.04 * G_H, 0.20 * G_H);
    const foot = v3(side * 0.12 * G_H, -0.24 * G_H, 0.14 * G_H);
    b.addCapsule(mathx.zero3, knee, 0.062 * G_H, 0.050 * G_H, 7, G_HIDE);
    b.addCapsule(knee, foot, 0.048 * G_H, 0.038 * G_H, 6, G_HIDE);
    b.addBlob(foot, v3(0.070 * G_H, 0.040 * G_H, 0.085 * G_H), 5, 8, G_HIDE_LT);
    return b.toMesh();
}

fn pelvisMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB301);
    b.setMat(.hide);
    b.addBlob(v3(0, 0.010 * H, 0), v3(0.142 * H, 0.094 * H, 0.114 * H), 6, 10, HIDE);
    b.addBlob(v3(0, -0.030 * H, 0.008 * H), v3(0.122 * H, 0.064 * H, 0.094 * H), 5, 9, HIDE_DK);
    inline for (.{ 1.0, -1.0 }) |side| {
        b.addBlob(v3(side * 0.070 * H, -0.030 * H, -0.062 * H), v3(0.062 * H, 0.056 * H * rng.range(0.92, 1.08), 0.058 * H), 5, 8, HIDE);
        b.addBlob(v3(side * 0.108 * H, 0.030 * H, 0), v3(0.036 * H, 0.030 * H * rng.range(0.9, 1.1), 0.042 * H), 4, 7, HIDE_LT);
    }
    return b.toMesh();
}

fn abdomenMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB302);
    b.setMat(.hide);
    b.addCapsule(v3(0, -0.012 * H, 0), v3(0, 0.070 * H, -0.004 * H), 0.124 * H, 0.132 * H, 11, HIDE);
    b.addBlob(v3(0, 0.008 * H, 0.062 * H), v3(0.108 * H, 0.088 * H, 0.070 * H), 6, 10, HIDE);
    inline for (.{ 1.0, -1.0 }) |side| {
        b.addBlob(v3(side * 0.105 * H, -0.020 * H, 0.010 * H), v3(0.050 * H, 0.056 * H * rng.range(0.9, 1.1), 0.062 * H), 5, 8, HIDE_DK);
    }
    b.addBlob(v3(0, 0.026 * H, 0.128 * H), v3(0.046 * H, 0.038 * H, 0.020 * H), 5, 8, GUT);
    b.addBlob(v3(0, 0.020 * H, 0.136 * H), v3(0.030 * H, 0.026 * H, 0.013 * H), 4, 7, rgba(12, 10, 10, 255));
    return b.toMesh();
}

fn chestMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB303);
    b.setMat(.hide);
    b.addCapsule(v3(0, -0.006 * H, -0.004 * H), v3(0, 0.058 * H, -0.008 * H), 0.112 * H, 0.120 * H, 12, HIDE);
    b.addBlob(v3(0.128 * H, 0.052 * H, -0.006 * H), v3(0.068 * H, 0.056 * H, 0.060 * H), 5, 9, HIDE_LT);
    b.addBlob(v3(-0.128 * H, 0.038 * H, -0.002 * H), v3(0.062 * H, 0.050 * H, 0.056 * H), 5, 9, HIDE_LT);
    inline for (.{ 1.0, -1.0 }, .{ 0.0, -0.008 }) |side, sag| {
        b.addBlob(v3(side * 0.058 * H, (0.012 + sag) * H, 0.084 * H), v3(0.058 * H, 0.048 * H * rng.range(0.92, 1.1), 0.040 * H), 5, 8, HIDE);
    }
    b.setMat(.leather);
    for ([_]f32{ 1, -1 }) |side| {
        const path = [_][3]f32{
            .{ 0.045, 0.091, -0.172 }, .{ 0.078, 0.115, -0.078 },
            .{ 0.104, 0.105, -0.010 }, .{ 0.092, 0.088, 0.060 },
            .{ 0.082, 0.049, 0.119 }, .{ 0.061, 0.009, 0.134 },
            .{ 0.027, -0.051, 0.109 }, .{ 0, -0.071, 0.079 },
        };
        var p = v3(side * path[0][0] * H, path[0][1] * H, path[0][2] * H);
        for (path[1..], 1..) |pt, k| {
            const q = v3(side * pt[0] * H, pt[1] * H, pt[2] * H);
            b.addCapsule(p, q, 0.018 * H, 0.018 * H, 9, STRAP);
            if (k == 2 or k == 4 or k == 6) b.addBlob(q, v3(0.023 * H, 0.021 * H, 0.023 * H), 6, 10, BRONZE_LIP);
            p = q;
        }
    }
    return b.toMesh();
}

fn neckMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    b.addCapsule(v3(0, -0.012 * H, -0.004 * H), v3(0, 0.030 * H, 0.070 * H), 0.062 * H, 0.050 * H, 10, HIDE);
    b.addBlob(v3(0, -0.008 * H, -0.024 * H), v3(0.066 * H, 0.042 * H, 0.040 * H), 5, 8, HIDE_DK);
    return b.toMesh();
}

fn skullMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB305);
    b.setMat(.hide);
    b.addBlob(v3(0, 0.006 * H, 0), v3(0.052 * H, 0.050 * H, 0.056 * H), 6, 10, HIDE);
    b.addBlob(v3(0, 0.030 * H, 0.026 * H), v3(0.048 * H, 0.014 * H, 0.026 * H), 4, 8, HIDE_LT);
    b.addBlob(v3(0.040 * H, -0.010 * H, 0.030 * H), v3(0.026 * H, 0.024 * H, 0.024 * H), 4, 7, HIDE);
    b.addBlob(v3(-0.038 * H, -0.012 * H, 0.032 * H), v3(0.023 * H, 0.021 * H, 0.022 * H), 4, 7, HIDE);
    b.addBlob(v3(0, -0.011 * H, 0.054 * H), v3(0.039 * H, 0.016 * H, 0.021 * H), 8, 13, HIDE_DK);
    var i: u32 = 0;
    while (i < 6) : (i += 1) {
        const x = -0.026 * H + 0.0104 * H * @as(f32, @floatFromInt(i));
        const len = 0.014 * H * rng.range(0.6, 1.25);
        b.addCapsule(v3(x, -0.012 * H, 0.069 * H), v3(x, -0.012 * H - len, 0.078 * H), 0.0042 * H, 0.0022 * H, 4, BONE);
    }
    for ([_]f32{ -1, 1 }) |side| {
        const socket = v3(side * 0.026 * H, 0.014 * H, 0.044 * H);
        b.addBlob(socket, v3(0.017 * H, 0.013 * H, 0.010 * H), 7, 12, HIDE_DK);
        b.addBlob(mathx.addV(socket, v3(0, 0, 0.008 * H)), v3(0.009 * H, 0.006 * H, 0.005 * H), 6, 10, EYE);
        b.addCapsule(v3(side * 0.010 * H, 0.020 * H, 0.048 * H), v3(side * 0.041 * H, 0.030 * H, 0.035 * H), 0.009 * H, 0.011 * H, 9, HIDE_LT);
    }
    return b.toMesh();
}

fn jawMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    for ([_]f32{ -1, 1 }) |side| {
        const at = v3(0.029 * side * H, 0, 0);
        b.addCapsule(mathx.addV(at, JAW_PIN), mathx.addV(at, JAW_TIP), 0.016 * H, 0.009 * H, 9, HIDE_DK);
    }
    b.addBlob(JAW_TIP, v3(0.037 * H, 0.015 * H, 0.014 * H), 7, 11, HIDE_LT);
    b.addCapsule(JAW_PIN, JAW_TIP, 0.019 * H, 0.011 * H, 9, rgba(35, 12, 12, 255));
    var rng = mathx.Rng.init(0xC17);
    for (0..5) |i| {
        const at = mathx.addV(JAW_TIP, v3((@as(f32, @floatFromInt(i)) - 2) * 0.011 * H, 0.007 * H, 0));
        b.addCapsule(at, mathx.addV(at, v3(0, rng.range(0.008, 0.014) * H, -0.002 * H)), 0.004 * H, 0.002 * H, 6, BONE_DK);
    }
    return b.toMesh();
}

fn thighMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    const len = heromod.SEG_THIGH * H;
    b.addCapsule(v3(0, 0, 0), v3(0, -len, 0), 0.076 * H, 0.056 * H, 10, HIDE);
    b.addBlob(v3(0, 0.014 * H, -0.006 * H), v3(0.082 * H, 0.068 * H, 0.078 * H), 5, 8, HIDE);
    b.addBlob(v3(0, -len * 0.41, 0.018 * H), v3(0.072 * H, 0.103 * H, 0.068 * H), 8, 12, HIDE);
    return b.toMesh();
}

fn shankMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    const len = heromod.SEG_SHANK * H;
    art.mottled(&b, v3(0, -len * 0.38, -0.023 * H), v3(0.059 * H, len * 0.39, 0.064 * H), 7, 11, HIDE_DK, HIDE_LT, 5);
    b.addCapsule(v3(0, 0, 0), v3(0, -len, 0), 0.058 * H, 0.038 * H, 9, HIDE);
    b.addBlob(v3(0, 0.008 * H, -0.004 * H), v3(0.062 * H, 0.056 * H, 0.058 * H), 5, 8, HIDE);
    b.addBlob(v3(0, -len * 0.25, -0.016 * H), v3(0.048 * H, 0.056 * H, 0.044 * H), 4, 7, HIDE_LT);
    return b.toMesh();
}

fn footMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    const ay = 0.036 * H;
    b.addBlob(v3(0, -ay + 0.033 * H, 0.051 * H), v3(0.066 * H, 0.033 * H, 0.101 * H), 7, 12, HIDE);
    b.addBlob(v3(side * 0.005 * H, -ay + 0.021 * H, 0.129 * H), v3(0.067 * H, 0.021 * H, 0.056 * H), 6, 11, HIDE_DK);
    for ([_]f32{ -1, 0, 1 }) |toe| {
        const x = side * toe * 0.045 * H;
        b.addBlob(v3(x, -0.015 * H, (0.173 - 0.018 * toe) * H), v3(0.026 * H, 0.021 * H, 0.047 * H), 6, 9, HIDE);
    }
    return b.toMesh();
}

fn upperArmMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    const len = heromod.SEG_UPARM * H;
    art.mottled(&b, v3(0, -len * 0.38, 0.014 * H), v3(0.058 * H, len * 0.39, 0.062 * H), 7, 11, HIDE_DK, HIDE_LT, 5);
    b.addCapsule(v3(0, 0, 0), v3(0, -len, 0), 0.048 * H, 0.038 * H, 9, HIDE);
    b.addBlob(v3(0, 0.010 * H, 0), v3(0.056 * H, 0.052 * H, 0.054 * H), 5, 8, HIDE);
    return b.toMesh();
}

fn forearmMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    const len = heromod.SEG_FOREARM * H;
    art.mottled(&b, v3(0, -len * 0.38, -0.009 * H), v3(0.047 * H, len * 0.39, 0.050 * H), 7, 11, HIDE_DK, HIDE_LT, 5);
    b.addCapsule(v3(0, 0, 0), v3(0, -len, 0), 0.040 * H, 0.030 * H, 9, HIDE);
    b.addBlob(v3(0, 0.006 * H, 0), v3(0.046 * H, 0.044 * H, 0.045 * H), 4, 7, HIDE);
    return b.toMesh();
}

fn handMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB30A);
    b.setMat(.hide);
    b.addBlob(v3(0, -0.024 * H, 0.004 * H), v3(0.028 * H, 0.034 * H, 0.024 * H), 4, 8, HIDE);
    var i: u32 = 0;
    while (i < 4) : (i += 1) {
        const x = -0.016 * H + 0.0107 * H * @as(f32, @floatFromInt(i));
        const drop = 0.040 * H * rng.range(0.74, 1.12);
        b.addCapsule(v3(x, -0.048 * H, 0.006 * H), v3(x, -0.048 * H - drop, 0.014 * H), 0.0075 * H, 0.0045 * H, 5, HIDE_DK);
    }
    return b.toMesh();
}

fn bellMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.gilt);
    const r = BELL_R;
    const profile = [_][2]f32{
        .{ 0.02, 0.24 }, .{ 0.64, 0.40 }, .{ 0.74, 0.72 }, .{ 0.95, 1.0 },
        .{ 1.0, 1.0 }, .{ 1.0, 0.94 }, .{ 0.86, 0.86 }, .{ 0.80, 0.76 },
        .{ 0.75, 0.58 }, .{ 0.73, 0.39 }, .{ 0.74, 0.36 }, .{ 0.70, 0.34 },
        .{ 0.65, 0.20 }, .{ 0.49, 0.10 }, .{ 0.22, 0.04 },
    };
    for (0..28) |j| {
        const a = std.math.tau * @as(f32, @floatFromInt(j)) / 28;
        const t = a + std.math.tau / 28.0;
        const p = v3(@sin(a) * r, 0, @cos(a) * r);
        const q = v3(@sin(t) * r, 0, @cos(t) * r);
        if (j % 4 == 0) {
            const top = v3(p.x * 0.73, -0.39 * BELL_DROP, p.z * 0.73);
            const lip = v3(p.x * 0.80, -0.75 * BELL_DROP, p.z * 0.80);
            b.addCapsule(top, lip, 0.026 * r, 0.018 * r, 7, BRONZE_LIP);
            b.addBlob(lip, v3(0.055 * r, 0.082 * r, 0.055 * r), 7, 9, BRONZE_DK);
        }
        var lo: [2]rl.Vector3 = undefined;
        for (profile, 0..) |row, i| {
            const y = -row[1] * BELL_DROP;
            const hi = [2]rl.Vector3{ v3(p.x * row[0], y, p.z * row[0]), v3(q.x * row[0], y, q.z * row[0]) };
            if (i != 0) {
                const n = mathx.normV(mathx.crossV(mathx.subV(lo[1], lo[0]), mathx.subV(hi[0], lo[0])));
                const col = switch (i) {
                    1, 2, 3 => BRONZE_DK,
                    4, 5, 10, 11 => BRONZE_LIP,
                    else => BRONZE,
                };
                b.quad(lo[0], lo[1], hi[1], hi[0], n, col);
            }
            lo = hi;
        }
    }
    b.addBlob(v3(0, 0, 0), v3(r * 0.34, r * 0.22, r * 0.34), 6, 14, BRONZE_DK);
    b.setMat(.leather);
    b.addBox(v3(0, r * 0.20, 0), v3(r * 0.34, 0, 0), v3(0, r * 0.16, 0), v3(0, 0, r * 0.10), STRAP);
    return b.toMesh();
}

fn clapperMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.gilt);
    b.addCapsule(CLAPPER_PIN, CLAPPER_END, 0.010 * H, 0.014 * H, 8, BRONZE_DK);
    b.addBlob(CLAPPER_END, v3(BELL_R * 0.30, BELL_R * 0.30, BELL_R * 0.30), 7, 12, BRONZE_LIP);
    return b.toMesh();
}

test "IT IS A FOE — its own tether, its own souls, and it answers for its own kind" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    try std.testing.expectEqual(wf.FoeKind.tolling_hollow, h.kind());
    try std.testing.expectEqual(foe.Nature.undead, foe.traitsOf(h.kind()).nature);
    try std.testing.expect(h.alive() and !h.dying() and !h.staggered());
    try std.testing.expect(h.hurtRadius() > h.bodyR());
    try std.testing.expect(h.topWorld().y > h.centerWorld().y);
    const markOut = mathx.lenV(mathx.subV(h.centerWorld(), h.lockPoint()));
    std.debug.print("\n  hollow mark stands {d:.2} m off the hurt centre (sphere r {d:.2}, body r {d:.2})\n", .{ markOut, h.hurtRadius(), h.bodyR() });
    try std.testing.expect(markOut < h.hurtRadius());
}

test "HIGH HP, LOW DEF, LOW DAMAGE — the three numbers the creature IS" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    try std.testing.expect(HP_MAX > 300.0);
    try std.testing.expectApproxEqAbs(@as(f32, 0), h.vit.armour, 1e-6);
    const raw = combat.Hit{ .dmg = 40 };
    try std.testing.expectApproxEqAbs(@as(f32, 40), h.vit.damageFrom(raw), 1e-4);
    std.debug.print("\n  hollow: {d:.0} HP, {d:.0} armour, bite {d:.0} dmg / {d:.0} poise\n", .{ HP_MAX, h.vit.armour, BITE_HIT.dmg, BITE_HIT.poise });
    try std.testing.expect(BITE_HIT.dmg < 16.0);
    try std.testing.expect(BITE_HIT.poise > 20.0);
}

test "THE BELL IS THE HOLE — lightning is the worst weakness in the field" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    const levin = combat.Hit{ .elem = combat.elems(.{ .lightning = 20 }) };
    const fire = combat.Hit{ .elem = combat.elems(.{ .fire = 20 }) };
    const cold = combat.Hit{ .elem = combat.elems(.{ .cold = 20 }) };
    try std.testing.expectApproxEqAbs(@as(f32, 34.0), h.vit.damageFrom(levin), 1e-3);
    try std.testing.expect(h.vit.damageFrom(fire) > 20.0);
    try std.testing.expect(h.vit.damageFrom(cold) < 20.0);
    try std.testing.expect(h.vit.res.at(.lightning) < -60.0);
}

test "YOU CANNOT STUNLOCK IT — the hero's heavy swing does not flinch it" {
    var light = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    try std.testing.expectEqual(combat.HitResult.none, light.vit.hit(heromod.ATK_LIGHT_HIT));
    var heavy = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    try std.testing.expectEqual(combat.HitResult.none, heavy.vit.hit(heromod.ATK_HEAVY_HIT));
    try std.testing.expect(POISE_MAX > heromod.ATK_HEAVY_HIT.poise);
}

test "STANDING IN ITS FACE SILENCES THE BELL AND THE SPARKS BOTH" {
    const ring = triggerR(foe.HERO_R, SCALE);
    try std.testing.expectEqual(Choice.bite, classify(1.0, ring, true, true, true));
    try std.testing.expectEqual(Choice.walk, classify(1.0, ring, false, true, true));
    try std.testing.expectEqual(Choice.toll, classify(9.0, ring, true, true, true));
    try std.testing.expectEqual(Choice.spark, classify(9.0, ring, true, false, true));
    try std.testing.expectEqual(Choice.walk, classify(9.0, ring, true, false, false));
    try std.testing.expectEqual(Choice.walk, classify(SPARK_MAX + 1.0, ring, true, false, true));
    try std.testing.expectEqual(Choice.hold, classify(AGGRO_R + 1.0, ring, true, true, true));
    try std.testing.expectApproxEqAbs(BITE_TRIGGER_R + foe.HERO_R, ring, 1e-6);
}

test "A STAGGERED THREE — the volley fires exactly `SPARK_N`, one at a time, at any frame length" {
    for ([_]f32{ 1.0 / 144.0, 1.0 / 60.0, 1.0 / 24.0 }) |dt| {
        var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
        h.leash.noteSeen();
        h.state = .spark;
        h.t = 0;
        h.sparksOut = 0;
        var fired: u32 = 0;
        var gaps: [SPARK_N]f32 = undefined;
        var lastAt: f32 = -1;
        var t: f32 = 0;
        while (t < SPARK_WIND + volleySpan() + SPARK_RECOVER + 0.5) : (t += dt) {
            const wasState = h.state;
            _ = h.update(dt, mathx.ground(0, 9.0), 200.0, .{});
            if (h.sparked) {
                if (lastAt >= 0) gaps[fired - 1] = t - lastAt;
                lastAt = t;
                fired += 1;
                try std.testing.expect(fired <= SPARK_N);
            }
            if (wasState == .spark and h.state != .spark) break;
        }
        try std.testing.expectEqual(@as(u32, SPARK_N), fired);
        for (gaps[0 .. SPARK_N - 1]) |gp| {
            try std.testing.expect(gp >= SPARK_GAP - dt * 1.5 and gp <= SPARK_GAP + dt * 1.5);
        }
        std.debug.print("  spark volley at dt {d:.4}: {d} shots, gaps {d:.2} s (authored {d:.2}, roll i-frames {d:.2})\n", .{ dt, fired, gaps[0], SPARK_GAP, heromod.ROLL_IFRAME_END_BANK });
        try std.testing.expect(h.sparkCool > 0);
    }
}

test "THE RIDER SITS ON THE BELL AND THE SPARK LEAVES ITS FISTS — both measured off the pose" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.pose();
    const bell = h.bellWorld();
    const seat = foe.markOn(h.bellMat, v3(0, G_SEAT, 0));
    const rump = foe.markOn(h.gxf[G_RUMP], mathx.zero3);
    const head = foe.markOn(h.gxf[G_HEAD], mathx.zero3);
    const fists = h.sparkWorld();
    std.debug.print("\n  hollow {d:.2} m tall, hunched {d:.0} deg; bell at {d:.2} m, rider's rump {d:.2} m, its head {d:.2} m\n", .{ h.topWorld().y - h.pos.y, HUNCH, bell.y, rump.y, head.y });
    try std.testing.expectApproxEqAbs(@as(f32, 0), mathx.lenV(mathx.subV(rump, seat)), 1e-4);
    const crownTop = foe.markOn(h.bellMat, v3(0, BELL_R * 0.30, 0));
    try std.testing.expect(seat.y >= crownTop.y - 1e-4);
    const torso = foe.markOn(h.gxf[G_TORSO], mathx.zero3);
    try std.testing.expect(mathx.lenV(mathx.subV(torso, rump)) < G_H * h.scale * 0.35);
    try std.testing.expect(head.y > rump.y);
    try std.testing.expect(G_H * 3.0 < H * SCALE);
    std.debug.print("  …spark leaves the fists {d:.2} m up, {d:.2} m off the rider's own rump\n", .{ fists.y, mathx.lenV(mathx.subV(fists, rump)) });
    try std.testing.expect(mathx.lenV(mathx.subV(fists, rump)) > G_H * 0.15);
    try std.testing.expect(fists.y > h.pos.y + 1.0);
}

test "THE BELL STRIKES ONCE PER TOLL, whatever the frame length" {
    for ([_]f32{ 1.0 / 144.0, 1.0 / 60.0, 1.0 / 30.0 }) |dt| {
        var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
        h.leash.noteSeen();
        h.debugToll();
        var strikes: usize = 0;
        var t: f32 = 0;
        while (t < TOLL_WIND + TOLL_SWING + TOLL_RECOVER + 0.1) : (t += dt) {
            _ = h.update(dt, mathx.ground(0, 9.0), 200.0, .{});
            if (h.tolled) strikes += 1;
        }
        try std.testing.expectEqual(@as(usize, 1), strikes);
    }
}

test "A TOLL IS A SUMMONS, NOT A WOUND — it rouses a camp without breaking its leashes" {
    const Body = struct {
        pos: rl.Vector3,
        leash: foe.Leash = .{},
        gone: bool = false,
        down: bool = false,
        pub fn alive(self: *const @This()) bool {
            return !self.gone;
        }
        pub fn dying(self: *const @This()) bool {
            return self.down;
        }
    };
    var camp = [_]Body{
        .{ .pos = mathx.ground(0, 4) },
        .{ .pos = mathx.ground(0, TOLL_R - 1.0) },
        .{ .pos = mathx.ground(0, TOLL_R + 2.0) },
        .{ .pos = mathx.ground(0, 6), .down = true },
    };
    const heard = foe.rouseWithin(&camp, mathx.zero3, TOLL_R);
    try std.testing.expectEqual(@as(u32, 2), heard);
    try std.testing.expect(camp[0].leash.roused() and camp[1].leash.roused());
    try std.testing.expect(!camp[2].leash.roused());
    try std.testing.expect(!camp[3].leash.roused()); // a body already falling does not answer a bell
    var k: usize = 0;
    while (k < 4) : (k += 1) _ = foe.rouseWithin(&camp, mathx.zero3, TOLL_R);
    try std.testing.expectApproxEqAbs(@as(f32, 0), camp[0].leash.provoked, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0), camp[0].leash.breakLeft, 1e-6);
    try std.testing.expect(!camp[0].leash.goingHome());
}

test "THE BELL CARRIES FURTHER THAN THE CREATURE SEES — that IS the mechanic" {
    try std.testing.expect(TOLL_R > AGGRO_R);
    std.debug.print("\n  hollow: notices at {d:.0} m, its bell carries {d:.0} m\n", .{ AGGRO_R, TOLL_R });
}

test "THE BELL IS SPRUNG, NOT ASSIGNED — it overshoots the haul and settles back onto rest" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.debugToll();
    const dt: f32 = 1.0 / 120.0;
    const away = mathx.ground(0, AGGRO_R * 4.0);
    var t: f32 = 0;
    var lo: f32 = 0;
    while (t < TOLL_WIND + TOLL_SWING) : (t += dt) {
        _ = h.update(dt, away, 200.0, .{});
        lo = mathx.minF(lo, h.bellAng);
    }
    std.debug.print("\n  bell hauled to {d:.1} deg against a {d:.1} deg drive\n", .{ lo, -BELL_HAUL });
    try std.testing.expect(lo < -BELL_HAUL);
    var crossings: usize = 0;
    var was = h.bellAng;
    t = 0;
    while (t < 2.0) : (t += dt) {
        _ = h.update(dt, away, 200.0, .{});
        if ((was < 0) != (h.bellAng < 0)) crossings += 1;
        was = h.bellAng;
    }
    std.debug.print("  …and rang through rest {d} times before settling to {d:.2} deg\n", .{ crossings, h.bellAng });
    try std.testing.expect(crossings >= 2);
    try std.testing.expect(@abs(h.bellAng) < 3.0);
}

test "the bell, clapper and rider's knot stay pinned through the full toll" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.2, 0.33);
    h.debugToll();
    const knot = mathx.subV(G_REST[G_SCARF], G_REST[G_TORSO]);
    var excursion: f32 = 0;
    for (0..150) |_| {
        _ = h.update(1.0 / 60.0, v3(0, 0, 5), 200, .{});
        try std.testing.expect(mathx.lenV(mathx.subV(h.bellWorld(), foe.markOn(h.bellMat, mathx.zero3))) < 1e-4);
        try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(h.bellMat, CLAPPER_PIN), foe.markOn(h.xf[CLAPPER], CLAPPER_PIN))) < 1e-4);
        try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(h.gxf[G_TORSO], knot), foe.markOn(h.gxf[G_SCARF], mathx.zero3))) < 1e-4);
        excursion = @max(excursion, mathx.lenV(mathx.subV(foe.markOn(h.bellMat, CLAPPER_END), foe.markOn(h.xf[CLAPPER], CLAPPER_END))));
    }
    try std.testing.expect(excursion > 0.12 * BELL_R * h.scale and excursion < 0.4 * BELL_R * h.scale);
}

test "the lower jaw gapes through the wind and meets the upper teeth by impact" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
        h.debugBite();
        var gape: f32 = 0;
        while (h.t < BITE_WIND + BITE_STRIKE * BITE_IMPACT_K) {
            _ = h.update(1 / hz, v3(0, 0, 2), 200, .{});
            try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(h.xf[SKULL], JAW_PIN), foe.markOn(h.jawXf, JAW_PIN))) < 1e-4);
            gape = @max(gape, mathx.lenV(mathx.subV(foe.markOn(h.xf[SKULL], JAW_TIP), foe.markOn(h.jawXf, JAW_TIP))));
        }
        try std.testing.expect(gape > 0.029 * H * h.scale);
        try std.testing.expect(@abs(h.jaw.v) < 9);
    }
}

test "IT BITES ONCE PER GAPE, and only what is in front of it" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.leash.noteSeen();
    const hero = mathx.ground(0, 1.4);
    var landed: usize = 0;
    var gaped = false;
    var t: f32 = 0;
    while (t < 4.0) : (t += 1.0 / 60.0) {
        if (h.update(1.0 / 60.0, hero, 200.0, .{})) |blow| {
            landed += 1;
            try std.testing.expectApproxEqAbs(BITE_HIT.dmg, blow.dmg, 1e-4);
        }
        if (h.gaped) gaped = true;
        if (landed > 0 and h.state != .bite) break;
    }
    try std.testing.expect(gaped);
    try std.testing.expectEqual(@as(usize, 1), landed);

    var back = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    back.state = .bite;
    back.t = BITE_WIND;
    back.tryBite(mathx.ground(0, -1.4));
    try std.testing.expect(back.heroHit == null);
}

test "A BIG PLACEMENT STILL BITES — the rings ride the body, and the bite LANDS with the body held at `closestApproach`" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, 1.3, wf.FOE_SCALE_HI }) |sc| {
        var h = Hollow.spawn(mathx.zero3, 0, sc, 0.3);
        h.tollCool = 99.0; // …so walking up and biting is the only answer it has left
        h.sparkCool = 99.0; // (the rider's volley is the other one, and it would hold the host at range)
        const hero = mathx.ground(0, 11.0);
        const apart = foe.closestApproach(h.bodyR());
        var bit = false;
        var t: f32 = 0;
        while (t < 9.0 and !bit) : (t += 1.0 / 60.0) {
            h.leash.noteSeen();
            bit = h.update(1.0 / 60.0, hero, 200.0, .{}) != null;
            if (mathx.distXZ(h.pos, hero) < apart) {
                const back = mathx.dirXZ(hero, h.pos);
                h.pos = v3(hero.x + back.x * apart, h.pos.y, hero.z + back.z * apart);
            }
        }
        std.debug.print("  scale {d:.2}: held {d:.2} m off, trigger ring {d:.2} m, bit={}\n", .{ sc, mathx.distXZ(h.pos, hero), triggerR(foe.HERO_R, h.scale), bit });
        try std.testing.expect(bit);
    }
}

test "A PARRIED BITE IS DROPPED AND PAID FOR" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.debugBite();
    h.t = BITE_WIND + BITE_STRIKE * 0.45 - foe.PARRY_LEAD * 0.5;
    try std.testing.expect(h.parryable() != null);
    h.parry = .{ .live = true, .at = mathx.ground(0, 1.2), .facing = std.math.pi, .arc = combat.GUARD_ARC };
    h.takeParry();
    try std.testing.expect(!h.parried and h.parry.pending != null);
    for (0..20) |_| {
        try std.testing.expect(h.update(1.0 / 60.0, h.parry.at, 200, .{}) == null);
        if (h.parried) break;
    }
    try std.testing.expect(h.parried);
    try std.testing.expect(h.staggered());
    try std.testing.expect(h.biteCool > 0);
}

test "IT PAYS FOR THE BELL — the toll costs it longer than the bite does, and it travels not at all" {
    try std.testing.expect(TOLL_WIND + TOLL_SWING + TOLL_RECOVER > BITE_WIND + BITE_STRIKE + BITE_RECOVER);
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.leash.noteSeen();
    h.debugToll();
    const was = h.pos;
    var t: f32 = 0;
    while (t < TOLL_WIND + TOLL_SWING) : (t += 1.0 / 60.0) _ = h.update(1.0 / 60.0, mathx.ground(0, 9.0), 200.0, .{});
    try std.testing.expectApproxEqAbs(@as(f32, 0), mathx.distXZ(was, h.pos), 1e-4);
}

test "IT HAS A HEAD AND A BELL YOU CAN SEE — both stand clear of the chest's own mass" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.pose();
    // The barrel `chestMesh` actually builds: a capsule of 0.092 H about a centre 0.058 H over the joint.
    const CHEST_R: f32 = 0.092 * H;
    const centre = v3(0, REST[CHEST].y + 0.058 * H, REST[CHEST].z - 0.010 * H);
    const headOut = mathx.lenV(mathx.subV(REST[SKULL], centre));
    const bellOut = mathx.lenV(mathx.subV(mathx.addV(BELL_AT, v3(0, REST[CHEST].y, REST[CHEST].z)), centre));
    std.debug.print("\n  hollow: head {d:.2} m and bell {d:.2} m off the chest centre, against a {d:.2} m barrel\n", .{ headOut, bellOut, CHEST_R });
    try std.testing.expect(headOut > CHEST_R);
    try std.testing.expect(bellOut > CHEST_R);
    const jaw = h.jawWorld();
    std.debug.print("  …jaws {d:.2} m up and {d:.2} m forward of its own feet (bite reach {d:.2} m)\n", .{ jaw.y, mathx.distXZ(h.pos, jaw), foe.hurtReach(BITE_R, h.scale) });
    try std.testing.expect(mathx.distXZ(h.pos, jaw) > 0.2);
    try std.testing.expect(jaw.y > 1.2 and jaw.y < h.topWorld().y);
}

test "THE JAWS ARRIVE INSIDE WHAT THE PARRY WINDOW PROMISES — measured off the pose, never argued" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.leash.noteSeen();
    h.debugBite();
    const from = h.pos;
    var worst: f32 = 0;
    var t: f32 = 0;
    while (t < BITE_WIND + BITE_STRIKE) : (t += 1.0 / 120.0) {
        _ = h.update(1.0 / 120.0, mathx.ground(0, 2.0), 200.0, .{});
        worst = mathx.maxF(worst, mathx.distXZ(from, h.jawWorld()));
    }
    const promised = foe.hurtReach(BITE_R, h.scale);
    std.debug.print("\n  hollow jaws arrive {d:.2} m out (lunge included); the parry promises {d:.2} m\n", .{ worst, promised });
    try std.testing.expect(worst <= promised);
    try std.testing.expect(worst > promised * 0.7);
    try std.testing.expect(BITE_HIT.dmg < ogremod.SLAM_HIT.dmg * 0.5);
}

test "IT HINGES AT THE WAIST AND ITS LEGS STAY PLANTED" {
    try std.testing.expectApproxEqAbs(@as(f32, ogremod.PELVIS_SHARE), @as(f32, PELVIS_SHARE), 1e-6);
    try std.testing.expect(PELVIS_SHARE < 0.25);
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.pose();
    const heelL = foe.markOn(h.xf[ANKL], mathx.zero3);
    const heelR = foe.markOn(h.xf[ANKR], mathx.zero3);
    std.debug.print("\n  hollow hunch {d:.0} deg: pelvis takes {d:.0} deg, the waist {d:.0}; heels at {d:.2} m / {d:.2} m\n", .{ HUNCH, PELVIS_SHARE * HUNCH, (1.0 - PELVIS_SHARE) * HUNCH, heelL.y, heelR.y });
    try std.testing.expect(heelL.y < 0.35 and heelR.y < 0.35);
}

test "THE RIDER IS SHOT OFF THE BELL — the shaft is spent on it, the host is untouched, the volley dies with it, and it lands" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.leash.noteSeen();
    const rider = h.riderWorld();
    const centre = h.centerWorld();
    std.debug.print("\n  rider torso {d:.2} m up, {d:.2} m off the host's hurt centre (host sphere r {d:.2}, rider sphere r {d:.2})\n", .{ rider.y - h.pos.y, mathx.lenV(mathx.subV(rider, centre)), h.hurtRadius(), G_HURT_R * h.scale });
    try std.testing.expectEqual(@as(u8, 2), h.lockParts());
    try std.testing.expectEqual(rider, h.lockPointAt(1));
    try std.testing.expectEqual(h.lockPoint(), h.lockPointAt(0));

    h.state = .spark;
    h.t = 0;
    h.sparksOut = 0;
    const hpWas = h.vit.hp;
    h.tryHit(foe.shaftThrough(rider, heromod.BOW_AIMED_HIT));
    try std.testing.expectEqual(@as(u32, 1), h.hits);
    try std.testing.expectApproxEqAbs(hpWas, h.vit.hp, 1e-6);
    try std.testing.expect(!h.riderSeated() and h.unseated);
    try std.testing.expectEqual(@as(u8, 1), h.lockParts());
    try std.testing.expectEqual(State.idle, h.state);
    try std.testing.expect(!h.staggered());

    const far = mathx.ground(0, AGGRO_R * 4.0);
    const seat = h.rider.at;
    var peak = seat.y;
    var landedAt: ?f32 = null;
    var t: f32 = 0;
    while (t < 3.0) : (t += 1.0 / 60.0) {
        _ = h.update(1.0 / 60.0, far, 200.0, .{});
        peak = @max(peak, h.rider.at.y);
        if (h.rider.state == .down and landedAt == null) landedAt = t;
    }
    const flew = mathx.distXZ(h.rider.at, seat);
    std.debug.print("  …flung: rose {d:.2} m over the seat, landed {d:.2} m out after {d:.2} s, lying {d:.2} m over the ground, tumbled to {d:.0} deg\n", .{ peak - seat.y, flew, landedAt orelse -1.0, h.rider.at.y - h.pos.y, h.rider.tumble });
    try std.testing.expect(landedAt != null and landedAt.? < 1.5);
    try std.testing.expect(peak > seat.y + 0.15);
    try std.testing.expect(flew > 0.8 and flew < 4.0);
    try std.testing.expect(h.rider.at.y < seat.y);
    try std.testing.expectApproxEqAbs(h.rider.restTumble, h.rider.tumble, 0.5);

    h.sparkCool = 0;
    h.tollCool = 99;
    var sparks: u32 = 0;
    t = 0;
    while (t < 3.0) : (t += 1.0 / 60.0) {
        _ = h.update(1.0 / 60.0, mathx.ground(0, 9.0), 200.0, .{});
        if (h.sparked) sparks += 1;
        try std.testing.expect(h.state != .spark);
    }
    try std.testing.expectEqual(@as(u32, 0), sparks);
}

test "A QUICK SHOT ONLY WOUNDS THE RIDER, THE SECOND TAKES IT — and a shaft past it still wounds the host" {
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.tryHit(foe.shaftThrough(h.riderWorld(), heromod.BOW_QUICK_HIT));
    try std.testing.expect(h.riderSeated() and h.hits == 1);
    try std.testing.expect(h.rider.vit.hp < G_HP and h.rider.vit.hp > 0);
    h.tryHit(foe.shaftThrough(h.riderWorld(), heromod.BOW_QUICK_HIT));
    try std.testing.expect(!h.riderSeated() and h.hits == 2);
    try std.testing.expectApproxEqAbs(@as(f32, HP_MAX), h.vit.hp, 1e-6);

    var host = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    const skull = host.lockPoint();
    std.debug.print("\n  hollow skull {d:.2} m from the rider's torso (rider sphere r {d:.2})\n", .{ mathx.lenV(mathx.subV(skull, host.riderWorld())), G_HURT_R * host.scale });
    try std.testing.expect(mathx.lenV(mathx.subV(skull, host.riderWorld())) > G_HURT_R * host.scale + 0.06);
    host.tryHit(foe.shaftThrough(skull, heromod.BOW_AIMED_HIT));
    try std.testing.expect(host.riderSeated() and host.hits == 1);
    try std.testing.expect(host.vit.hp < HP_MAX);
    try std.testing.expectApproxEqAbs(@as(f32, G_HP), host.rider.vit.hp, 1e-6);
}
