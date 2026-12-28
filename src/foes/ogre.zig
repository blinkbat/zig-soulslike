const propart = @import("../props/propart.zig");
const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const heromod = @import("../play/hero.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");
const anim = @import("../core/anim.zig");
const sfx = @import("../core/audio.zig");

const v3 = mathx.v3;
const rgba = mathx.rgba;
const Builder = gfx.Builder;


const HIDE = rgba(44, 27, 21, 255);
const HIDE_DK = rgba(25, 15, 12, 255);
const HIDE_LT = rgba(63, 38, 29, 255);
const BELLY = rgba(58, 44, 31, 255);
const SCAR = rgba(82, 62, 46, 255);
const EYE = rgba(242, 192, 96, 58);
const EYE_RIM = rgba(20, 16, 13, 255);
const PUPIL = rgba(8, 6, 5, 255);
const TUSK = rgba(140, 130, 106, 255);
const TUSK_DK = rgba(104, 96, 78, 255);
const RAG = rgba(38, 32, 26, 255);
const ROPE = rgba(52, 42, 29, 255);
const CLUB_WOOD = rgba(30, 21, 13, 255);
const CLUB_WOOD_LT = rgba(44, 32, 20, 255);
const CLUB_STONE = rgba(45, 43, 40, 255);
const CLUB_IRON = rgba(50, 46, 42, 255);
const IRON_RUST = rgba(72, 46, 26, 255);
const MAW = rgba(14, 8, 7, 255);
const TONGUE = rgba(58, 25, 23, 255);
const PARRY_SPARK = rgba(236, 170, 84, 230);
const PARRY_SPARK_COOL = rgba(206, 96, 30, 190);

// THE SHARED SCAFFOLD, ALIASED NOT TRANSCRIBED — he walks on `hero.advanceGait` + `legChain`, which read 5..10.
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
const CLUB = heromod.HELD;
const JAW = heromod.N + 0;
const TOEL = heromod.N + 1;
const TOER = heromod.N + 2;
const HUMP = heromod.N + 3;
const CLAVL = heromod.N + 4;
const CLAVR = heromod.N + 5;
const LID = CLAVR + 1;
const N = LID + 1;
const EYE_CENTER = v3(0, 0.032 * H, 0.121 * H);

const parent = [N]i32{ -1, ROOT, SPINE, HUMP, NECK, ROOT, HIPL, KNEEL, ROOT, HIPR, KNEER, CLAVL, SHL, ELL, CLAVR, SHR, ELR, WRR, SKULL, ANKL, ANKR, CHEST, CHEST, CHEST, SKULL };

// Where this giant carries his weight, MEASURED off `footMesh`: the fat pad under each ankle, which `hero.legChain` levels every frame so the sole cannot rake through the ground.
const solePatches = [_]heromod.SolePatch{
    .{ .bone = ANKL, .heel = 0.094 * H, .toe = 0.144 * H, .halfW = 0.082 * H, .drop = 0.039 * H },
    .{ .bone = ANKR, .heel = 0.094 * H, .toe = 0.144 * H, .halfW = 0.082 * H, .drop = 0.039 * H },
};

const H: f32 = heromod.H;
const SEG_THIGH = heromod.SEG_THIGH; // shared with the hero — legChain's geometry is measured off
const SEG_SHANK = heromod.SEG_SHANK;
const SEG_UPARM = 0.235;
const SEG_FOREARM = 0.195;

const REST = restPositions();

fn restPositions() [N]rl.Vector3 {
    const hx = 0.135;
    const sx = 0.235;
    var r: [N]rl.Vector3 = undefined;
    r[ROOT] = v3(0, heromod.HIP_Y, 0);
    r[SPINE] = v3(0, 0.645, 0);
    r[CHEST] = v3(0, 0.775, 0);
    r[NECK] = v3(0, 0.842, 0.048);
    r[SKULL] = v3(0, 0.925, 0.104); // MEASURED against the chest barrel's top: at 0.070 the whole head sat
    r[HIPL] = v3(hx, heromod.HIP_Y, 0);
    r[KNEEL] = v3(hx, heromod.KNEE_Y, 0);
    r[ANKL] = v3(hx, heromod.ANKLE_Y, 0);
    r[HIPR] = v3(-hx, heromod.HIP_Y, 0);
    r[KNEER] = v3(-hx, heromod.KNEE_Y, 0);
    r[ANKR] = v3(-hx, heromod.ANKLE_Y, 0);
    r[SHL] = v3(sx, 0.791, 0);
    r[ELL] = v3(sx, 0.556, 0);
    r[WRL] = v3(sx, 0.361, 0);
    r[SHR] = v3(-sx, 0.809, 0);
    r[ELR] = v3(-sx, 0.574, 0);
    r[WRR] = v3(-sx, 0.379, 0);
    r[CLUB] = v3(-sx, 0.379, 0);
    r[JAW] = v3(0, 0.905, 0.124); // = SKULL + (0, −0.020, +0.020); jawMesh is authored to that offset
    r[TOEL] = v3(hx, 0.026, 0.095);
    r[TOER] = v3(-hx, 0.026, 0.095);
    r[HUMP] = v3(0, 0.792, -0.020);
    r[CLAVL] = v3(0.075, 0.803, 0);
    r[CLAVR] = v3(-0.075, 0.812, 0);
    r[LID] = mathx.addV(r[SKULL], mathx.scaleV(EYE_CENTER, 1 / H));
    for (&r) |*p| p.* = v3(p.x * H, p.y * H, p.z * H);
    return r;
}

const rx = mathx.rx;
const ry = mathx.ry;
const rz = mathx.rz;
const tr = mathx.tr;
const mul = mathx.mul;
const mul3 = mathx.mul3;
const scaleM = mathx.scaleM;
const lerpF = mathx.lerpF;

fn stridePulse(x: f32, a: f32, b: f32) f32 {
    if (x <= a or x >= b) return 0;
    return mathx.sinf(std.math.pi * (x - a) / (b - a));
}

fn setLocal(wx: *[N]rl.Matrix, i: usize, rest: [N]rl.Vector3, animRot: rl.Matrix) void {
    heromod.setJoint(wx, &rest, i, @intCast(parent[i]), animRot);
}

// A hulking giant — ~4.1 m to the crown, a shade over twice the hero.
pub const SCALE = 2.3;
const WALK_SPEED = heromod.WALK_SPEED_BANK * 0.72;
pub var AGGRO_R: f32 = 18.0;
const SLAM_R = 2.3;
const SWIPE_R = 3.55;
/// THE REFERENCE FOR HOW HARD A BIG BODY FOLLOWS YOU — PUBLIC because the bone knight is pinned into this class rather than tuned against nothing. rad/s; ~195 deg/s.
pub const TURN_RATE = 3.4;
pub const SWIPE_TURN = 5.4;
/// DOWN off the CHEST joint (which sits at the top of the barrel, 0.775·H), so ~0.715·H — 2.9 m of a 4.1 m creature, inside the hurt sphere (0.8..4.1 m) and clear of the skull at 0.925·H. It still HINGES with the chest through the slam.
const LOCK_AT = v3(0, -0.06 * H, 0);
/// THE HEAD IS THE PART THAT FLINCHES: its own sphere about the cranium, tested before the body's, pouring twice the poise. An aimed arrow (23 dmg → 18.9 poise, doubled 37.7) flinches a 30-poise giant off the head and not off the chest; a quick shot (10) flinches him nowhere.
const HEAD_AT = v3(0, CRANIUM_Y, 0);
const HEAD_R = 0.12 * H;
pub const HEAD_POISE_K: f32 = 2.0;
const BODY_R = 0.55; // ground footprint (pre-scale) — broad
const HURT_R = 0.72; // hurt-sphere radius the hero's blade tests against (pre-scale) — a big target
const A_BOB = 0.030 * H;
const A_SWAY = 0.014 * H;
const A_LUMBER = 6.5;
const A_PROT = 6.0; // deg of pelvic TRANSVERSE rotation — the swagger (the hero walks on 3.5)
const TRUNK_NOD = 5.5;

const WINDUP_DUR = 1.35;
const SLAM_DUR = 0.22;
const SLAM_IMPACT_K = 0.85;
// MEASURED off the posed club's arc, which first touches the earth at ~0.19 s of the 0.22 s crash
const RECOVER_DUR = 1.20;
const SLAM_CD = 1.3;

const SWIPE_WIND_DUR = 0.52;
const SWIPE_DUR = 0.20;
const SWIPE_IMPACT_K = 0.42;
const SWIPE_REC_DUR = 0.52;
const SWIPE_CD = 1.05;

const BACK_WIND_DUR = 0.44;
const BACK_DUR = 0.24;
const BACK_IMPACT_K = 0.45;
const BACK_CHANCE = 0.55;
const BACK_ARC_MID = -65.0; // deg — the return's own swept sector (MEASURED off the posed bone, like the
const BACK_ARC = 175.0;

const DRIVE_WIND_DUR = 0.72;
const DRIVE_DUR = 0.62;
const DRIVE_IMPACT_K = 0.78;
const DRIVE_SPEED = 9.0; // m/s through the surge (~4.3 m covered)
const DRIVE_REC_DUR = 0.95;
const DRIVE_CD = 5.0;
const DRIVE_MIN = 4.5;
const DRIVE_MAX = 6.10;
const SHOVE_DECAY = 6.0;

const HP_MAX = 300.0;
const POISE_MAX = 30.0;
const STANCE_MAX = 90.0;
const RESISTS = combat.resists(.{ .fire = 30, .cold = 30, .lightning = -15, .chaos = 20 });
pub var SLAM_HIT = combat.Hit{ .dmg = 36, .poise = 44, .stance = 20, .launch = combat.SLAM_LAUNCH };
pub var SWIPE_HIT = combat.Hit{ .dmg = 23, .poise = 30, .stance = 11 };
pub var DRIVE_HIT = combat.Hit{ .dmg = 31, .poise = 40, .stance = 20 };
const DEATH_DUR = 1.7;
const DEATH_LAND = 0.62;
pub var SOULS: u32 = 900;
const DISS_DUR = 1.1;
const DISSOLVE = foe.Dissolve{ .rate = 70.0, .spread = 1.0, .rise = 0.70 };

const HERO_REACH = foe.HERO_REACH;
const SLAM_LEN = 1.05; // crush strip length ahead of the seat (pre-scale).
const SLAM_HALF_W = 0.45; // crush strip HALF-width (pre-scale) — about the club head + shock
const SWIPE_INNER = 1.18; // pre-scale: nearer than this and the club passes over you.
const SWIPE_SLACK_MIN_D = 0.5;
const SWIPE_OUTER = 1.95;
// past his left, so the swept bearings run ~−119..+22 (MEASURED off the posed bone, height 2.37 → 1.07).
const SWIPE_ARC_MID = -48.0;
const SWIPE_ARC = 144.0;

const PARRY_LEAD = foe.PARRY_LEAD;

const HUNCH = 9.0;
// HE HINGES AT THE WAIST (owner's law): the fraction of any body pitch the PELVIS may take. **PUBLIC because it is the LAW and not his own number** (`AGENTS.md` names it `ogre.PELVIS_SHARE`) — a second copy of 0.16 is a second thing to forget when the law is retuned.
pub const PELVIS_SHARE = 0.16;
const CARRY_SH = 5.0;
const CARRY_EL = -13.0;
const CARRY_TILT = 44.0;
const WIND_TILT = 30.0;
const SLAM_TILT = -14.0;
// REACH against DEPTH along one arc: raked further ahead the head lands further out but higher — at −30 the crater sat 2.1 out and 0.66 in the air, a slam that missed the earth.
const OVER_SH = -158.0;
const WIND_EL = -78.0;
const SLAM_SH = -56.0;
const SLAM_EL = -6.0;
const OFF_SH = -14.0;
const OFF_EL = -18.0;
const HEAD_DROOP = 8.0;
const HEAD_YAW_MAX = 55.0;
const HEAD_TRACK_RATE = 220.0;
const HEAD_SCAN = 26.0;
const HEAD_LOOK_DOWN = 16.0;

const OFF_ARM_SWING = 26.0;
const OFF_ELBOW_SWING = 22.0;
const CLUB_ARM_SWING = 9.0;
const CLUB_ELBOW_SWING = 6.0;
const CLUB_LAG = 0.6;
const CLUB_PEND = 7.0;
const PEND_LAG = 1.0;
const CLUB_ABD = 22.0;
const WIND_ABD = 16.0;
const SLAM_ABD = -14.0; // NEGATIVE = adducted ACROSS the body: the shoulder sits ~0.9 out to his
const OFF_ABD = 14.0;
const ARM_ABD_SWING = 0.35;
const WRIST_FLOP = 0.30;
const CLUB_HOLD = 0.6;

const JAW_REST = 5.0; // deg ajar at rest — a heavy underbite never quite closes
const JAW_BREATHE = 4.5;
const JAW_STALK = 7.0;
const JAW_ROAR = 36.0;
const JAW_GRIT = 6.0;
const JAW_PANT = 24.0;
const JAW_FLINCH = 26.0;
const JAW_DEATH = 32.0;
const JAW_JOSTLE = 5.0;

const GIRDLE_HEAVE = 3.6;
const GIRDLE_SWING = 0.30;
const GIRDLE_LAG = 0.85;
const GIRDLE_PROT = 0.40;
const GIRDLE_WIND = 15.0;
const GIRDLE_SPENT = -10.0;
const CLAV_DROOP = 6.0;
const CLAV_LOAD = 0.30;

const TOE_PUSH = 26.0;
const TOE_LIFT = 15.0;
const TOE_GRIP = 22.0;
const TOE_CURL = 24.0;

const IDLE_RATE = 1.5; // rad/s of the slow weight-shift cycle (~4.2 s period — heavy, unhurried)
const BREATHE_RATE = 1.05;
const A_IDLE_SWAY = 0.020 * H;
const IDLE_ROLL = 3.2;
const BRACE_SINK = 0.011 * H;

/// Sized by ARITHMETIC over the worst frame (the ring law): a KILLING HEAVY BLOW landing on the frame the DRIVE hits. The drive lays 42 dust; `tryHit` then fires the heavy spray (30), the death spray (24) and `foe.wounded`'s 3. That is 99.
const FX_MAX = 100;
const DUST = foe.DUST;
const BLOOD_SPRAY = foe.Spray{
    .fanLo = 0.8,  .fanHi = 4.6,
    .upLo = 1.0,   .upHi = 4.2,
    .lifeLo = 0.70, .lifeHi = 1.15,
    .rLo = 0.04,   .rHi = 0.08,
    .r1 = 0.01,    .col = BLOOD, .grav = foe.BLOOD_GRAV,
    .col1 = rgba(40, 9, 7, 225), .stretch = foe.BLOOD_STRETCH, .splat = 3.0, .drag = foe.BLOOD_DRAG,
};
const BLOOD_LIGHT = 10;
const BLOOD_HEAVY = 20;
const BLOOD_DEATH = 16;
const BLOOD_SPD_LIGHT = 5.4;
const BLOOD_SPD_HEAVY = 7.6;
const BLOOD_SPD_DEATH = 6.4;
comptime {
    std.debug.assert(FX_MAX >= 42 + foe.hitParts(BLOOD_HEAVY) + foe.hitParts(BLOOD_DEATH) + foe.WOUND_PARTS);
}
const BLOOD = rgba(84, 20, 16, 235);

const Particle = foe.Particle;

const State = enum { idle, approach, windup, slam, swipewind, swipe, backwind, backswipe, drivewind, drive, recover, stunlight, stunheavy, dead };

/// THE FOUR STATES THAT ARE A BLOW, named ONCE (`knight.STROKE`'s rule): the same four were listed at the enter, at the bill, at the parry and again
/// inside a `switch` whose `else` was `unreachable`.
const Blow = enum { slam, swipe, backswipe, drive };

fn blowOf(s: State) ?Blow {
    return switch (s) {
        .slam => .slam,
        .swipe => .swipe,
        .backswipe => .backswipe,
        .drive => .drive,
        else => null,
    };
}

const Choice = enum { slam, swipe, drive, approach, wait, idle };
const SWIPE_BEARING = 32.0;
/// UP IN HIS FACE THE QUICK ONE WINS. Fraction of the sweep band, out from its inner edge, inside which the swipe beats the slam even squared up with the slam ready — the 0.52 s cock-back rather than the 1.35 s rear.
const SWIPE_NEAR_K = 0.5;

const WIND_TURN_SHARE: f32 = 0.4;

/// The drop turns not at all, so all the aiming the slam gets is the rear-back's, and its floor is the wind with no hang on it.
fn slamBearing(dist: f32, _: f32) f32 {
    return mathx.degrees(TURN_RATE * WIND_TURN_SHARE * WINDUP_DUR) +
        combat.subtendedArc(foe.HERO_R, dist);
}

fn swipeInnerAt(scale: f32) f32 {
    return SWIPE_INNER * scale - HERO_REACH;
}

/// `SWIPE_R`/`SLAM_R` are the bands measured on the SHIPPED body; the hurt boxes they feed (`swipeReach`, `slamReach`) scale with it, so the bands have to as well or a re-scaled placement swings where it cannot land.
fn swipeTriggerR(scale: f32) f32 {
    return foe.triggerBand(SWIPE_R, SCALE, scale);
}
fn slamTriggerR(scale: f32) f32 {
    return foe.triggerBand(SLAM_R, SCALE, scale);
}

fn classify(dist: f32, bearingDeg: f32, slamReady: bool, swipeReady: bool, driveReady: bool, scale: f32) Choice {
    if (dist > AGGRO_R) return .idle;
    const offFront = @abs(bearingDeg) > SWIPE_BEARING;
    const swipeInner = swipeInnerAt(scale);
    const swipeOuter = swipeTriggerR(scale);
    const inSweep = dist >= swipeInner and dist <= swipeOuter;
    const near = swipeInner + (swipeOuter - swipeInner) * SWIPE_NEAR_K;
    if (inSweep and swipeReady and (offFront or !slamReady or dist <= near)) return .swipe;
    if (dist <= slamTriggerR(scale)) return if (slamReady and @abs(bearingDeg) <= slamBearing(dist, scale)) .slam else .wait;
    if (dist >= DRIVE_MIN and dist <= DRIVE_MAX and driveReady) return .drive;
    return .approach;
}

pub const Model = struct {
    mesh: [N]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "ogre");
        return .{ .mesh = buildMeshes(), .mat = mat };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, xf: *const [N]rl.Matrix) void {
        for (0..N) |i| rl.drawMesh(self.mesh[i], self.mat, xf[i]);
    }
};

/// HIS OWN SHAPE, in the stun's time — one rebound whatever caught him, where the bone family's hangs longer on a heavy.
fn recoil(t: f32, heavy: bool) f32 {
    return anim.keyAt(&.{
        .{ .t = 0, .v = 0 },
        .{ .t = 0.14, .v = 1, .ease = .decel },
        .{ .t = 0.48, .v = 0.94 },
        .{ .t = 0.86, .v = -0.12 },
        .{ .t = 1, .v = 0 },
    }, t / combat.foeStunDur(heavy));
}

pub const Ogre = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    parry: foe.Parry = .{},
    facing: f32 = 0,
    scale: f32 = SCALE,
    seed: f32 = 0,

    state: State = .idle,
    t: f32 = 0,
    slamCd: f32 = 0,
    swipeCd: f32 = 0,
    driveCd: f32 = 0,
    windHold: f32 = 0,
    elapsed: f32 = 0,
    slammed: bool = false,
    blowKind: Blow = .slam,
    homing: bool = false,

    clubShoulder: f32 = CARRY_SH,
    clubElbow: f32 = CARRY_EL,
    offShoulder: f32 = OFF_SH,
    offElbow: f32 = OFF_EL,
    bodyLean: f32 = HUNCH,
    headPitch: f32 = HEAD_DROOP,
    twist: f32 = 0,
    clubTilt: f32 = CARRY_TILT,
    clubAbd: f32 = CLUB_ABD,
    clubSweep: f32 = 0,
    jawOpen: f32 = JAW_REST,
    girdle: f32 = 0,
    legBrace: f32 = 0,
    jolt: f32 = 0,
    judder: f32 = 0,
    headYaw: f32 = 0,
    headLook: f32 = 0,

    phase: f32 = 0,
    moving: f32 = 0,
    fwdB: f32 = 1,
    latB: f32 = 0,
    speedS: f32 = 0,
    prevPhase: f32 = 0,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    heroHit: ?combat.Hit = null,
    heroLatch: bool = false,
    parried: bool = false,
    justDied: bool = false,
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    fade: f32 = 0,
    gone: bool = false,

    parts: [FX_MAX]Particle = [_]Particle{.{}} ** FX_MAX,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    wade: foe.Wade = .{},
    aiRng: mathx.Rng = mathx.Rng.init(2),

    poseSprings: anim.SpringBank(14) = .{},
    carryHang: f32 = 1,
    clubWas: [2]rl.Vector3 = .{ mathx.zero3, mathx.zero3 },
    clubIs: ?[2]rl.Vector3 = null,
    xf: [N]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Ogre {
        var o = Ogre{ .pos = home, .home = home, .facing = faceYaw, .scale = scale * SCALE, .seed = seed };
        o.rest = REST;
        o.poseSprings.seat(o.poseChannels());
        o.fxRng = foe.fxStream(seed, 88883.0, 7);
        o.aiRng = foe.fxStream(seed, 51707.0, 5);
        o.pose();
        return o;
    }

    // …and all measured from `pos.y`, THE GROUND UNDER HIM.
    pub fn centerWorld(self: *const Ogre) rl.Vector3 {
        return foe.bodyPoint(self.pos, 0.60 * H, self.scale, 0);
    }
    pub fn hurtRadius(self: *const Ogre) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Ogre) f32 {
        return BODY_R * self.scale;
    }
    /// HIS MARK RIDES THE CHEST, NOT THE SKULL — his crown is 4.4 m up, and a reticle bolted to it would sit at the top of the frame through every exchange. It still HINGES: he folds at the waist through the slam.
    pub fn lockPoint(self: *const Ogre) rl.Vector3 {
        return foe.markOn(self.xf[CHEST], LOCK_AT);
    }
    pub fn topWorld(self: *const Ogre) rl.Vector3 {
        return foe.bodyPoint(self.pos, 1.02 * H, self.scale, 0);
    }
    pub fn headWorld(self: *const Ogre) rl.Vector3 {
        return foe.markOn(self.xf[SKULL], HEAD_AT);
    }
    pub fn lockParts(_: *const Ogre) u8 {
        return 2;
    }
    pub fn lockPointAt(self: *const Ogre, i: u8) rl.Vector3 {
        return if (i == 1) self.headWorld() else self.lockPoint();
    }
    fn headPart(self: *const Ogre) foe.Part {
        return .{ .center = self.headWorld(), .r = HEAD_R * self.scale, .poiseK = HEAD_POISE_K };
    }
    pub fn clubLowWorld(self: *const Ogre) rl.Vector3 {
        return rl.math.vector3Transform(CLUB_LOW, self.xf[CLUB]);
    }
    pub fn alive(self: *const Ogre) bool {
        return !self.gone;
    }
    pub fn staggered(self: *const Ogre) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn dying(self: *const Ogre) bool {
        return self.state == .dead;
    }
    pub fn flashFrac(self: *const Ogre) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn airborne(self: *const Ogre) bool {
        _ = self;
        return false;
    }

    fn fdir(self: *const Ogre) rl.Vector3 {
        return mathx.headingDir(self.facing);
    }
    fn faceToward(self: *Ogre, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    pub fn navWant(self: *const Ogre, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .approach) return null;
        return if (self.homing) foe.tetherFor(self) else hero;
    }

    pub fn update(self: *Ogre, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        if (self.gone) {
            self.updateFx(dt);
            return null;
        }
        self.heroHit = null;
        self.justDied = false;
        self.parried = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.slamCd = mathx.maxF(0, self.slamCd - dt);
        self.swipeCd = mathx.maxF(0, self.swipeCd - dt);
        self.driveCd = mathx.maxF(0, self.driveCd - dt);
        foe.tickBody(self, dt, hero, bounds, AGGRO_R, SHOVE_DECAY);
        self.t += dt;
        var movedDist: f32 = 0;
        var moveYaw: ?f32 = null;

        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        const bearing = self.bearingTo(hero);
        self.trackHead(hero, d, dt);
        var live: ?combat.Hit = null;
        switch (self.state) {
            .idle => {
                if (d <= AGGRO_R) self.faceToward(hero, dt);
                self.setCarry(dt);
                _ = foe.postDrive(self, dt, bounds, WALK_SPEED, d, AGGRO_R, TURN_RATE, &movedDist, null, &moveYaw);
                if (self.t >= 0.2) self.decide(d, bearing);
            },
            .approach => {
                const tgt = if (self.homing) foe.tetherFor(self) else hero;
                self.faceToward(self.nav.aim(self.pos, tgt), dt);
                const f = self.fdir();
                const moved = WALK_SPEED * dt;
                mathx.stepXZ(&self.pos, f, moved, bounds);
                movedDist = moved;
                moveYaw = mathx.headingXZ(f);
                self.setCarry(dt);
                if (self.homing) {
                    if (d <= AGGRO_R) {
                        self.homing = false;
                        self.decide(d, bearing);
                    } else if (mathx.distXZ(self.pos, foe.tetherFor(self)) <= foe.LEASH_HOME_R) self.enterIdle();
                } else if (d <= swipeTriggerR(self.scale) or d > AGGRO_R or
                    (d >= DRIVE_MIN and d <= DRIVE_MAX and self.driveCd <= 0 and foe.canLeap(&self.root)))
                    self.decide(d, bearing);
            },
            .windup => {
                self.faceToward(hero, dt * WIND_TURN_SHARE);
                const k = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.82, .v = 1 }, .{ .t = 1, .v = 1, .ease = .hold } }, self.t / WINDUP_DUR);
                self.setWindup(k);
                self.emitStrain(dt, k);
                if (self.t >= WINDUP_DUR + self.windHold) self.enter(.slam);
            },
            .slam => {
                const k = foe.swingCurve(self.t / SLAM_DUR);
                self.setSlam(k);
                if (self.t >= SLAM_DUR * SLAM_IMPACT_K) {
                    live = SLAM_HIT;
                    if (!self.slammed) {
                        self.slammed = true;
                        self.judder = 1.0;
                        self.dustBurst(self.impactWorld(), 36, 3.8, 0.38);
                        sfx.world(.ogre_slam, self.impactWorld());
                    }
                }
                if (self.t >= SLAM_DUR) {
                    self.slamCd = SLAM_CD * self.aiRng.range(0.85, 1.45);
                    self.enter(.recover);
                }
            },
            .swipewind => {
                self.faceToward(hero, dt * 1.4);
                self.setSwipeWind(mathx.smoothstep(0, SWIPE_WIND_DUR * 0.9, self.t));
                if (self.t >= SWIPE_WIND_DUR) self.enter(.swipe);
            },
            .swipe => {
                foe.faceToward(self.pos, &self.facing, hero, SWIPE_TURN, dt);
                const k = foe.swingCurve(self.t / SWIPE_DUR);
                self.setSwipe(k);
                if (self.t >= SWIPE_DUR * SWIPE_IMPACT_K) {
                    live = SWIPE_HIT;
                    if (!self.slammed) {
                        self.slammed = true;
                        const low = self.clubLowWorld();
                        self.dustBurst(v3(low.x, self.pos.y + 0.05, low.z), 12, 2.2, 0.20);
                    }
                }
                if (self.t >= SWIPE_DUR) {
                    if (d >= self.swipeInner() and d <= self.swipeReach() and self.aiRng.float() < BACK_CHANCE) {
                        self.enter(.backwind);
                    } else {
                        self.swipeCd = SWIPE_CD * self.aiRng.range(0.8, 1.5);
                        self.enter(.recover);
                    }
                }
            },
            .backwind => {
                foe.faceToward(self.pos, &self.facing, hero, SWIPE_TURN, dt);
                self.setBackwind(mathx.smoothstep(0, 1, self.t / BACK_WIND_DUR));
                if (self.t >= BACK_WIND_DUR) self.enter(.backswipe);
            },
            .backswipe => {
                foe.faceToward(self.pos, &self.facing, hero, SWIPE_TURN, dt);
                const k = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.25, .v = 0, .ease = .hold }, .{ .t = 0.76, .v = 0.92, .ease = .accel }, .{ .t = 1, .v = 1, .ease = .decel } }, self.t / BACK_DUR);
                self.setBackswipe(k);
                if (self.t >= BACK_DUR * BACK_IMPACT_K) {
                    live = SWIPE_HIT;
                    if (!self.slammed) {
                        self.slammed = true;
                        const low = self.clubLowWorld();
                        self.dustBurst(v3(low.x, self.pos.y + 0.05, low.z), 12, 2.2, 0.20);
                    }
                }
                if (self.t >= BACK_DUR) {
                    self.swipeCd = SWIPE_CD * self.aiRng.range(1.0, 1.7);
                    self.enter(.recover);
                }
            },
            .drivewind => {
                self.faceToward(hero, dt * 1.6);
                self.setDrivewind(mathx.smoothstep(0, DRIVE_WIND_DUR * 0.9, self.t));
                self.emitStrain(dt, mathx.clampF(self.t / DRIVE_WIND_DUR, 0, 1));
                if (self.t >= DRIVE_WIND_DUR) self.enter(.drive);
            },
            .drive => {
                self.faceToward(hero, dt * 0.5);
                const surge = DRIVE_DUR * DRIVE_IMPACT_K;
                self.setDrive(foe.swingCurve(self.t / DRIVE_DUR));
                const travelDt = mathx.sliceIn(self.t, dt, 0, surge);
                if (travelDt > 0) {
                    const f = self.fdir();
                    const moved = DRIVE_SPEED * travelDt;
                    mathx.stepXZ(&self.pos, f, moved, bounds);
                    movedDist = moved;
                    moveYaw = mathx.headingXZ(f);
                }
                if (self.t >= surge) {
                    live = DRIVE_HIT;
                    if (!self.slammed) {
                        self.slammed = true;
                        self.judder = 1.0;
                        self.dustBurst(self.impactWorld(), 42, 4.2, 0.42);
                        sfx.world(.ogre_slam, self.impactWorld());
                    }
                }
                if (self.t >= DRIVE_DUR) {
                    self.driveCd = DRIVE_CD * self.aiRng.range(0.75, 1.6);
                    self.enter(.recover);
                }
            },
            .recover => {
                const dur: f32 = switch (self.blowKind) {
                    .slam => RECOVER_DUR,
                    .drive => DRIVE_REC_DUR,
                    .swipe, .backswipe => SWIPE_REC_DUR,
                };
                self.setRecover(mathx.clampF(self.t / dur, 0, 1));
                if (self.t >= dur) self.enterIdle();
            },
            .stunlight => {
                self.easeChannelsNeutral(dt);
                if (foe.stunOver(self, false)) self.enterIdle();
            },
            .stunheavy => {
                self.easeChannelsNeutral(dt);
                if (foe.stunOver(self, true)) self.enterIdle();
            },
            .dead => {
                self.easeChannelsNeutral(dt);
                const land = DEATH_DUR * DEATH_LAND;
                if (self.t >= land and self.t - dt < land) {
                    const f = self.fdir();
                    self.dustBurst(v3(self.pos.x + f.x * 0.5 * self.scale, self.pos.y, self.pos.z + f.z * 0.5 * self.scale), 10, 2.6, 0.30);
                    self.dustBurst(v3(self.pos.x + f.x * 1.1 * self.scale, self.pos.y, self.pos.z + f.z * 1.1 * self.scale), 8, 2.2, 0.26);
                    self.judder = 1.0;
                    sfx.world(.ogre_slam, self.pos);
                }
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
        }
        self.jolt = mathx.maxF(0, self.jolt - dt * 7.0);
        self.judder = mathx.maxF(0, self.judder - dt * 3.2); // the club-bounce rings ~0.3 s

        const gaitSpeed: f32 = if (movedDist <= 0) 0 else if (self.state == .drive) DRIVE_SPEED else WALK_SPEED;
        heromod.advanceGait(&self.phase, &self.moving, &self.fwdB, &self.latB, &self.speedS, dt, movedDist / self.scale, gaitSpeed, moveYaw, self.facing);
        self.footfalls();
        self.carryHang = switch (self.state) {
            .windup, .slam, .swipewind, .swipe, .backwind, .backswipe, .drivewind, .drive, .recover => 0,
            else => 1,
        };
        var target = self.poseChannels();
        const striking = blowOf(self.state) != null;
        self.poseSprings.chase(&target, if (striking or live != null) 18000 else 6500, 0.78, 0.97, dt);
        self.applyPoseChannels(target);
        self.pose();
        self.takeParry();
        if (if (self.parried) null else live) |hit| {
            switch (self.blowKind) {
                .slam, .drive => self.tryImpact(hero, hit),
                .swipe => self.trySwipe(hero, hit),
                .backswipe => self.trySweep(hero, hit, BACK_ARC_MID, BACK_ARC),
            }
        }
        self.tryHit(blade);
        return self.heroHit;
    }

    fn enter(self: *Ogre, s: State) void {
        self.state = s;
        self.t = 0;
        if (blowOf(s)) |bk| {
            self.slammed = false;
            self.heroLatch = false;
            self.blowKind = bk;
            sfx.world(.ogre_heave, self.pos);
            self.plantBurst();
        }
        if (s == .windup) {
            self.windHold = if (self.aiRng.float() < 0.4) 0 else self.aiRng.range(0.12, 0.55);
            sfx.world(.ogre_roar, self.pos);
        }
        if (s == .drivewind) sfx.world(.ogre_roar, self.pos);
        if (s == .swipewind or s == .backwind) sfx.world(.ogre_swipe, self.pos);
    }
    fn enterIdle(self: *Ogre) void {
        self.state = .idle;
        self.t = 0;
        self.homing = false;
    }
    fn enterStun(self: *Ogre, s: State) void {
        self.state = s;
        self.t = 0;
        self.slammed = false;
        self.homing = false;
    }
    fn enterDeath(self: *Ogre) void {
        self.state = .dead;
        self.t = 0;
        self.justDied = true;
        self.homing = false;
    }

        // The hero's bearing off his facing, in degrees (0 = dead ahead, ±180 = behind).
    fn bearingTo(self: *const Ogre, hero: rl.Vector3) f32 {
        return foe.bearingDeg(self.pos, self.facing, hero);
    }

    fn decide(self: *Ogre, dist: f32, bearingDeg: f32) void {
        const driveReady = self.driveCd <= 0 and foe.canLeap(&self.root);
        switch (classify(dist, bearingDeg, self.slamCd <= 0, self.swipeCd <= 0, driveReady, self.scale)) {
            .slam => self.enter(.windup),
            .swipe => self.enter(.swipewind),
            .drive => self.enter(.drivewind),
            .approach => {
                self.homing = false;
                self.enter(.approach);
            },
            .wait => self.enterIdle(),
            .idle => {
                                // ONE RADIUS DECIDES "AM I AT MY POST", and it is the LEASH's own (`foe.LEASH_HOME_R`): setting off at 3 m and arriving at 2 m leaves him trudging a metre past the boundary that sent him.
                if (foe.headHome(self)) self.enter(.approach) else self.enterIdle();
            },
        }
    }

    pub fn tryHit(self: *Ogre, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reachedPart(self, &self.vit, blade, self.headPart()) orelse foe.reached(self, blade) orelse return;
        const heavyBlow = foe.wounded(self, s, blade, .{ .light = 0.4, .heavy = 0.7 });
        self.bloodBurst(s.contact, s.dir, if (heavyBlow) BLOOD_HEAVY else BLOOD_LIGHT, if (heavyBlow) BLOOD_SPD_HEAVY else BLOOD_SPD_LIGHT);
        sfx.world(.ogre_hurt, self.pos);
        switch (s.reaction) {
            .death => {
                self.bloodBurst(s.contact, s.dir, BLOOD_DEATH, BLOOD_SPD_DEATH);
                sfx.world(.ogre_die, self.pos);
                self.enterDeath();
            },
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn slamReach(self: *const Ogre) f32 {
        return foe.hurtReach(SLAM_LEN, self.scale);
    }
    fn swipeReach(self: *const Ogre) f32 {
        return foe.hurtReach(SWIPE_OUTER, self.scale);
    }
    fn swipeInner(self: *const Ogre) f32 {
        return swipeInnerAt(self.scale);
    }

    fn tryImpact(self: *Ogre, hero: rl.Vector3, h: combat.Hit) void {
        if (self.heroLatch or foe.acrossDrop(self.pos, hero)) return;
        const to = v3(hero.x - self.pos.x, 0, hero.z - self.pos.z);
        const fwd = self.fdir();
        const axial = to.x * fwd.x + to.z * fwd.z;
        const lateral = @abs(to.x * fwd.z - to.z * fwd.x);
        if (axial < -0.2 or axial > self.slamReach()) return;
        if (lateral > foe.hurtReach(SLAM_HALF_W, self.scale)) return;
        if (!self.clubReaches(hero)) return;
        foe.bill(self, h);
    }

    /// The swipe's hurt test, shared with the RETURN — each passes its own measured sector.
    fn trySweep(self: *Ogre, hero: rl.Vector3, h: combat.Hit, mid: f32, arc: f32) void {
        if (self.heroLatch or foe.acrossDrop(self.pos, hero)) return;
        const d = mathx.distXZ(self.pos, hero);
        if (d < self.swipeInner() or d > self.swipeReach()) return;
        const slack = combat.subtendedArc(HERO_REACH, mathx.maxF(SWIPE_SLACK_MIN_D, d));
        if (@abs(mathx.wrapDeg(self.bearingTo(hero) - mid)) > arc * 0.5 + slack) return;
        if (!self.clubReaches(hero)) return;
        foe.bill(self, h);
    }
    fn trySwipe(self: *Ogre, hero: rl.Vector3, h: combat.Hit) void {
        self.trySweep(hero, h, SWIPE_ARC_MID, SWIPE_ARC);
    }

    fn slamMove(self: *const Ogre) bool {
        return self.state == .windup or self.state == .slam;
    }
    fn driveMove(self: *const Ogre) bool {
        return self.state == .drivewind or self.state == .drive;
    }

    fn toImpact(self: *const Ogre) ?f32 {
        return switch (self.state) {
            .windup => (WINDUP_DUR + self.windHold - self.t) + SLAM_DUR * SLAM_IMPACT_K,
            .slam => SLAM_DUR * SLAM_IMPACT_K - self.t,
            .swipewind => (SWIPE_WIND_DUR - self.t) + SWIPE_DUR * SWIPE_IMPACT_K,
            .swipe => SWIPE_DUR * SWIPE_IMPACT_K - self.t,
            .backwind => (BACK_WIND_DUR - self.t) + BACK_DUR * BACK_IMPACT_K,
            .backswipe => BACK_DUR * BACK_IMPACT_K - self.t,
            .drivewind => (DRIVE_WIND_DUR - self.t) + DRIVE_DUR * DRIVE_IMPACT_K,
            .drive => DRIVE_DUR * DRIVE_IMPACT_K - self.t,
            .idle, .approach, .recover, .stunlight, .stunheavy, .dead => null,
        };
    }

    fn parryable(self: *const Ogre) ?f32 {
        const left = foe.parryOpen(self, self.toImpact()) orelse return null;
        if (self.driveMove()) return self.slamReach() + DRIVE_SPEED * left;
        return if (self.slamMove()) self.slamReach() else self.swipeReach();
    }

    fn takeParry(self: *Ogre) void {
        const reach = self.parryable() orelse self.parry.reach() orelse return;
        const swinging = blowOf(self.state) != null;
        if (!foe.caught(self, reach, self.toImpact(), swinging and self.t > 0.03 and self.clubReaches(self.parry.at))) return;
        self.judder = 1.0;
        if (self.slamMove()) {
            self.slamCd = SLAM_CD;
        } else if (self.driveMove()) {
            self.driveCd = DRIVE_CD;
        } else {
            self.swipeCd = SWIPE_CD;
        }
        const low = self.clubLowWorld();
        self.dustBurst(v3(low.x, self.pos.y + 0.05, low.z), 10, 1.8, 0.18);
        const back = mathx.dirXZ(self.parry.at, self.pos);
        var sp: i32 = 0;
        while (sp < 12) : (sp += 1) {
            const a = self.fxRng.angle();
            const fan = self.fxRng.range(0.5, 1.0);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = low,
                .v = v3(back.x * 3.4 * fan + mathx.cosf(a) * 1.5, self.fxRng.range(1.2, 3.2), back.z * 3.4 * fan + mathx.sinf(a) * 1.5),
                .life = self.fxRng.range(0.16, 0.30),
                .r0 = 0.05,
                .r1 = 0.01,
                .col = PARRY_SPARK,
                .col1 = PARRY_SPARK_COOL,
                .grav = 2.4,
                .stretch = 0.055,
                .bounce = 0.45,
                .add = true,
            });
        }
        sfx.world(.ogre_hurt, self.pos);
        self.enterStun(if (foe.parryBroke(self)) .stunheavy else .stunlight);
    }

    pub fn debugSlam(self: *Ogre) void {
        self.enter(.windup);
        self.windHold = 0;
    }
    pub fn debugSwipe(self: *Ogre) void {
        self.enter(.swipewind);
    }
    pub fn debugBackswipe(self: *Ogre) void {
        self.enter(.backwind);
    }
    pub fn debugDrive(self: *Ogre) void {
        self.enter(.drivewind);
    }
    pub fn stagger(self: *Ogre, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugKill(self: *Ogre) void {
        self.enterDeath();
    }

    fn trackHead(self: *Ogre, hero: rl.Vector3, d: f32, dt: f32) void {
        if (self.staggered()) {
            self.headYaw = mathx.approach(self.headYaw, 0, dt * 120.0);
            self.headLook = mathx.approach(self.headLook, 0, dt * 60.0);
            return;
        }
        if (d > AGGRO_R) {
            self.headYaw = mathx.approach(self.headYaw, HEAD_SCAN * mathx.sinf(self.elapsed * 0.33 + self.seed * 7.0), dt * 30.0);
            self.headLook = mathx.approach(self.headLook, 0, dt * 30.0);
            return;
        }
        const bearing = self.bearingTo(hero);
        self.headYaw = mathx.approach(self.headYaw, mathx.clampF(bearing, -HEAD_YAW_MAX, HEAD_YAW_MAX), dt * HEAD_TRACK_RATE);
        const near = 1.0 - mathx.smoothstep(SLAM_R, AGGRO_R * 0.6, d);
        self.headLook = mathx.approach(self.headLook, HEAD_LOOK_DOWN * near, dt * 40.0);
    }

    const POSE_FIELDS = .{ "bodyLean", "twist", "legBrace", "girdle", "carryHang", "headPitch", "jawOpen", "offShoulder", "offElbow", "clubShoulder", "clubAbd", "clubSweep", "clubElbow", "clubTilt" };

    fn poseChannels(self: *const Ogre) [POSE_FIELDS.len]f32 {
        return foe.poseChannels(self, POSE_FIELDS);
    }

    fn applyPoseChannels(self: *Ogre, values: [POSE_FIELDS.len]f32) void {
        foe.applyPoseChannels(self, POSE_FIELDS, values);
    }

    fn clubSeg(self: *const Ogre) [2]rl.Vector3 {
        const center = v3(0, gy - CLUB_DROP + CLUB_HEAD_HH, gz + 0.022 * H);
        return .{
            foe.markOn(self.xf[CLUB], mathx.addV(center, v3(0, -0.025 * H, 0))),
            foe.markOn(self.xf[CLUB], mathx.addV(center, v3(0, 0.025 * H, 0))),
        };
    }

    fn clubReaches(self: *const Ogre, hero: rl.Vector3) bool {
        return foe.weaponReaches(self.clubWas, self.clubSeg(), hero, CLUB_HEAD_R * 1.06 * self.scale + foe.HERO_R);
    }

    fn setCarry(self: *Ogre, _: f32) void {
        const breathe = mathx.sinf(self.elapsed * BREATHE_RATE + self.seed * 6.28);
        const rock = mathx.sinf(self.elapsed * IDLE_RATE + self.seed * 6.28);
        const sigh = mathx.smoothstep(0.80, 1.0, mathx.sinf(self.elapsed * 0.42 + self.seed * 11.0)); // a slow swell every ~15 s
        const stalk = self.moving;
        self.clubShoulder = CARRY_SH + 3.0 * rock + 2.0 * sigh;
        self.clubElbow = CARRY_EL + 2.5 * breathe;
        self.offShoulder = OFF_SH - 2.5 * rock;
        self.offElbow = OFF_EL;
        self.bodyLean = HUNCH + 1.5 * breathe + 4.0 * sigh + 4.0 * stalk;
        self.headPitch = HEAD_DROOP + 2.0 * breathe + 2.5 * rock + 5.0 * sigh - 12.0 * stalk;
        self.twist = 0;
        self.clubTilt = CARRY_TILT - (self.bodyLean - HUNCH) + 3.0 * rock;
        self.clubAbd = CLUB_ABD + 2.0 * breathe;
        self.clubSweep = 0;
        self.legBrace = 0;
        self.jawOpen = JAW_REST + JAW_BREATHE * breathe + 6.0 * sigh + JAW_STALK * stalk;
        self.girdle = GIRDLE_HEAVE * mathx.sinf(self.elapsed * BREATHE_RATE + self.seed * 6.28 - 0.7) - 2.0 * sigh;
    }
    fn easeChannelsNeutral(self: *Ogre, _: f32) void {
        self.clubShoulder = CARRY_SH;
        self.clubElbow = CARRY_EL;
        self.offShoulder = OFF_SH;
        self.offElbow = OFF_EL;
        self.bodyLean = HUNCH;
        self.headPitch = HEAD_DROOP;
        self.twist = 0;
        self.clubTilt = CARRY_TILT;
        self.clubAbd = CLUB_ABD;
        self.clubSweep = 0;
        self.legBrace = 0;
        self.jawOpen = JAW_REST;
        self.girdle = 0;
    }
    fn setWindup(self: *Ogre, k: f32) void {
        const kBody = mathx.smoothstep(0, 0.7, k);
        const kArm = k * @sqrt(k);
        self.clubShoulder = lerpF(CARRY_SH, OVER_SH, kArm);
        self.clubElbow = lerpF(CARRY_EL, WIND_EL, kArm);
        self.offShoulder = lerpF(OFF_SH, -74.0, kBody);
        self.offElbow = lerpF(OFF_EL, -44.0, kBody);
        self.bodyLean = lerpF(HUNCH, -24.0, kBody);
        self.headPitch = lerpF(HEAD_DROOP, -20.0, kBody);
        self.twist = lerpF(0, -26.0, k);
        self.clubTilt = lerpF(CARRY_TILT, WIND_TILT, kArm);
        self.clubAbd = lerpF(CLUB_ABD, WIND_ABD, kArm);
        self.clubSweep = lerpF(self.clubSweep, 0, kArm);
        self.legBrace = lerpF(0, 0.55, kBody);
        self.jawOpen = lerpF(JAW_REST, JAW_ROAR, mathx.smoothstep(0, 0.45, k));
        self.girdle = lerpF(0, GIRDLE_WIND, kArm);
    }
    fn setSlam(self: *Ogre, k: f32) void {
        const kArm = 1.0 - (1.0 - k) * (1.0 - k);
        self.clubShoulder = lerpF(OVER_SH, SLAM_SH + 6.0, kArm);
        self.clubElbow = lerpF(WIND_EL, SLAM_EL, kArm);
        self.offShoulder = lerpF(-74.0, 8.0, kArm);
        self.offElbow = lerpF(-44.0, -22.0, kArm);
                        // …and the trunk drives DEEP: with the legs planted and the club shortened, only the waist fold can carry the head to the earth (a straight arm leaves it 0.46 m short).
        self.bodyLean = lerpF(-24.0, 62.0, k);
        self.headPitch = lerpF(-20.0, 24.0, kArm);
        self.twist = lerpF(-26.0, 12.0, kArm);
        self.clubTilt = lerpF(WIND_TILT, SLAM_TILT, kArm);
        self.clubAbd = lerpF(WIND_ABD, SLAM_ABD, kArm);
        self.clubSweep = lerpF(self.clubSweep, 0, kArm);
        self.legBrace = lerpF(0.55, 0.95, k);
        self.jawOpen = lerpF(JAW_ROAR, JAW_GRIT, mathx.smoothstep(0.15, 0.8, k));
        self.girdle = lerpF(GIRDLE_WIND, -6.0, kArm);
    }
    fn setSwipeWind(self: *Ogre, k: f32) void {
        const kArm = mathx.smoothstep(0, 1, k);
        self.twist = lerpF(0, -46.0, k);
        self.clubShoulder = lerpF(CARRY_SH, -26.0, kArm);
        self.clubElbow = lerpF(CARRY_EL, -38.0, kArm);
        self.clubAbd = lerpF(CLUB_ABD, 58.0, kArm);
        self.clubSweep = lerpF(0, -20.0, kArm);
        self.clubTilt = lerpF(CARRY_TILT, 34.0, kArm);
        self.offShoulder = lerpF(OFF_SH, -28.0, kArm);
        self.offElbow = lerpF(OFF_EL, -52.0, kArm);
        self.bodyLean = lerpF(HUNCH, HUNCH - 5.0, k);
        self.headPitch = lerpF(HEAD_DROOP, -6.0, k);
        self.legBrace = lerpF(0, 0.30, k);
        self.jawOpen = lerpF(JAW_REST, JAW_ROAR * 0.55, k);
        self.girdle = lerpF(0, 9.0, kArm);
    }
    fn setSwipe(self: *Ogre, k: f32) void {
        const kW = k;
        self.twist = lerpF(-46.0, 52.0, kW);
        self.clubShoulder = lerpF(-26.0, -6.0, kW);
        self.clubElbow = lerpF(-38.0, -8.0, kW);
        self.clubAbd = lerpF(58.0, 66.0, kW);
        self.clubSweep = lerpF(-20.0, 52.0, kW);
        self.clubTilt = lerpF(34.0, -18.0, kW);
        self.offShoulder = lerpF(-28.0, 22.0, kW);
        self.offElbow = lerpF(-52.0, -20.0, kW);
        self.bodyLean = lerpF(HUNCH - 5.0, HUNCH + 8.0, k);
        self.headPitch = lerpF(-6.0, 12.0, kW);
        self.legBrace = lerpF(0.30, 0.42, k);
        self.jawOpen = lerpF(JAW_ROAR * 0.55, JAW_GRIT, mathx.smoothstep(0.1, 0.7, k));
        self.girdle = lerpF(9.0, -2.0, kW);
    }
    // FROM THE OVERSWING, NOT THE CARRY: the swipe ends slung across him (twist 52, sweep 52, kW = 1), so these lerps start there and the chain is continuous. The re-cock is a DRAG, not a lift.
    fn setBackwind(self: *Ogre, k: f32) void {
        self.twist = lerpF(52.0, 52.0, k);
        self.clubShoulder = lerpF(-6.0, -6.0, k);
        self.clubElbow = lerpF(-8.0, -8.0, k);
        self.clubAbd = lerpF(66.0, 66.0, k);
        self.clubSweep = lerpF(52.0, 56.0, k);
        self.clubTilt = lerpF(-18.0, -18.0, k);
        self.offShoulder = lerpF(22.0, -18.0, k);
        self.offElbow = lerpF(-20.0, -44.0, k);
        self.bodyLean = lerpF(HUNCH + 8.0, HUNCH + 10.0, k);
        self.headPitch = lerpF(12.0, -2.0, k);
        self.legBrace = lerpF(0.42, 0.38, k);
        self.jawOpen = lerpF(JAW_GRIT, JAW_ROAR * 0.5, k);
        self.girdle = lerpF(-2.0, 7.0, k);
    }
    fn setBackswipe(self: *Ogre, k: f32) void {
        const kW = k;
        self.twist = lerpF(52.0, -48.0, kW);
        self.clubShoulder = lerpF(-6.0, -8.0, kW);
        self.clubElbow = lerpF(-8.0, -12.0, kW);
        self.clubAbd = lerpF(66.0, 60.0, kW);
        self.clubSweep = lerpF(56.0, -24.0, kW);
        self.clubTilt = lerpF(-18.0, 26.0, kW * kW);
        self.offShoulder = lerpF(-18.0, 14.0, kW);
        self.offElbow = lerpF(-44.0, -24.0, kW);
        self.bodyLean = lerpF(HUNCH + 10.0, HUNCH + 2.0, k);
        self.headPitch = lerpF(-2.0, 8.0, kW);
        self.legBrace = lerpF(0.38, 0.44, k);
        self.jawOpen = lerpF(JAW_ROAR * 0.5, JAW_GRIT, mathx.smoothstep(0.1, 0.7, k));
        self.girdle = lerpF(7.0, -3.0, kW);
    }
    fn setDrivewind(self: *Ogre, k: f32) void {
        const kArm = k * @sqrt(k);
        self.clubShoulder = lerpF(CARRY_SH, -118.0, kArm);
        self.clubElbow = lerpF(CARRY_EL, -66.0, kArm);
        self.offShoulder = lerpF(OFF_SH, -52.0, k);
        self.offElbow = lerpF(OFF_EL, -48.0, k);
        self.bodyLean = lerpF(HUNCH, 30.0, k);
        self.headPitch = lerpF(HEAD_DROOP, -26.0, k);
        self.twist = lerpF(0, -18.0, k);
        self.clubTilt = lerpF(CARRY_TILT, WIND_TILT, kArm);
        self.clubAbd = lerpF(CLUB_ABD, WIND_ABD, kArm);
        self.clubSweep = lerpF(self.clubSweep, 0, kArm);
        self.legBrace = lerpF(0, 0.8, k);
        self.jawOpen = lerpF(JAW_REST, JAW_ROAR, mathx.smoothstep(0, 0.5, k));
        self.girdle = lerpF(0, GIRDLE_WIND * 0.7, kArm);
    }
    fn setDrive(self: *Ogre, k: f32) void {
        const kArm = 1.0 - (1.0 - k) * (1.0 - k);
        self.clubShoulder = lerpF(-118.0, SLAM_SH + 4.0, kArm);
        self.clubElbow = lerpF(-66.0, SLAM_EL, kArm);
        self.offShoulder = lerpF(-52.0, 12.0, kArm);
        self.offElbow = lerpF(-48.0, -20.0, kArm);
        self.bodyLean = lerpF(30.0, 60.0, k);
        self.headPitch = lerpF(-26.0, 20.0, kArm);
        self.twist = lerpF(-18.0, 10.0, kArm);
        self.clubTilt = lerpF(WIND_TILT, SLAM_TILT, kArm);
        self.clubAbd = lerpF(WIND_ABD, SLAM_ABD, kArm);
        self.clubSweep = 0;
        self.legBrace = 0;
        self.jawOpen = lerpF(JAW_ROAR, JAW_GRIT, mathx.smoothstep(0.3, 0.9, k));
        self.girdle = lerpF(GIRDLE_WIND * 0.7, -6.0, kArm);
    }
    fn setRecover(self: *Ogre, u: f32) void {
        switch (self.blowKind) {
            .swipe => return self.setSwipeRecover(u),
            .backswipe => return self.setBackswipeRecover(u),
            .slam, .drive => {},
        }
        const spent = anim.keyAt(&.{ .{ .t = 0, .v = 1 }, .{ .t = 0.50, .v = 1, .ease = .hold }, .{ .t = 0.90, .v = -0.035 }, .{ .t = 1, .v = 0 } }, u);
        const heave = 3.0 * mathx.sinf(self.elapsed * 7.0) * spent;
        const ring = self.judder * mathx.sinf(self.t * 44.0);
        self.clubShoulder = lerpF(CARRY_SH, SLAM_SH, spent) + heave * 0.4 + 6.5 * ring;
        self.clubElbow = lerpF(CARRY_EL, SLAM_EL, spent) + 3.0 * ring;
        self.offShoulder = lerpF(OFF_SH, -8.0, spent);
        self.offElbow = lerpF(OFF_EL, -34.0, spent);
        self.bodyLean = lerpF(HUNCH, 58.0, spent) + 2.2 * ring;
        self.headPitch = lerpF(HEAD_DROOP, 34.0 + heave, spent);
        self.twist = lerpF(0, 6.0, spent);
        self.clubTilt = lerpF(CARRY_TILT, SLAM_TILT, spent) + 4.0 * ring;
        self.clubAbd = lerpF(CLUB_ABD, SLAM_ABD, spent);
        self.clubSweep = 0;
        self.legBrace = lerpF(0, 1.0, spent);
        self.jawOpen = lerpF(JAW_REST, JAW_PANT + 3.0 * heave, spent) + 2.0 * ring;
        self.girdle = lerpF(0, GIRDLE_SPENT, spent) + heave * 0.5;
    }

    fn setSwipeRecover(self: *Ogre, u: f32) void {
        const over = anim.keyAt(&.{ .{ .t = 0, .v = 1 }, .{ .t = 0.20, .v = 1.035, .ease = .decel }, .{ .t = 0.84, .v = -0.065 }, .{ .t = 1, .v = 0 } }, u);
        const settle = mathx.sinf(u * std.math.pi * 2.0) * (1.0 - u) * 2.5;
        self.twist = lerpF(0, 52.0, over) + settle;
        self.clubShoulder = lerpF(CARRY_SH, -4.0, over);
        self.clubElbow = lerpF(CARRY_EL, -30.0, over);
        self.clubAbd = lerpF(CLUB_ABD, 40.0, over);
        self.clubSweep = lerpF(0, 52.0, over);
        self.clubTilt = lerpF(CARRY_TILT, -14.0, over);
        self.offShoulder = lerpF(OFF_SH, 20.0, over);
        self.offElbow = lerpF(OFF_EL, -22.0, over);
        self.bodyLean = lerpF(HUNCH, HUNCH + 8.0, over) + settle * 0.4;
        self.headPitch = lerpF(HEAD_DROOP, 10.0, over);
        self.legBrace = lerpF(0, 0.42, over);
        self.jawOpen = lerpF(JAW_REST, JAW_PANT * 0.6, over);
        self.girdle = lerpF(0, -4.0, over);
    }

    fn setBackswipeRecover(self: *Ogre, u: f32) void {
        const over = anim.keyAt(&.{ .{ .t = 0, .v = 1 }, .{ .t = 0.20, .v = 1.035, .ease = .decel }, .{ .t = 0.84, .v = -0.065 }, .{ .t = 1, .v = 0 } }, u);
        const settle = mathx.sinf(u * std.math.pi * 2.0) * (1.0 - u) * 2.5;
        self.twist = lerpF(0, -44.0, over) - settle;
        self.clubShoulder = lerpF(CARRY_SH, -8.0, over);
        self.clubElbow = lerpF(CARRY_EL, -26.0, over);
        self.clubAbd = lerpF(CLUB_ABD, 46.0, over);
        self.clubSweep = lerpF(0, -14.0, over);
        self.clubTilt = lerpF(CARRY_TILT, -12.0, over);
        self.offShoulder = lerpF(OFF_SH, 16.0, over);
        self.offElbow = lerpF(OFF_EL, -24.0, over);
        self.bodyLean = lerpF(HUNCH, HUNCH + 7.0, over) + settle * 0.4;
        self.headPitch = lerpF(HEAD_DROOP, 9.0, over);
        self.legBrace = lerpF(0, 0.40, over);
        self.jawOpen = lerpF(JAW_REST, JAW_PANT * 0.55, over);
        self.girdle = lerpF(0, -4.0, over);
    }

    fn stunAmount(self: *const Ogre) f32 {
        return foe.stunShape(self, recoil);
    }

    pub fn pose(self: *Ogre) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(0.95, self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const hipY = self.rest[ROOT].y;

        const dead = self.state == .dead;
        const du = if (dead) mathx.clampF(self.t / DEATH_DUR, 0, 1) else 0;
        const dk1 = mathx.smoothstep(0, 0.32, du);
        const fall = mathx.clampF((du - 0.22) / (DEATH_LAND - 0.22), 0, 1);
        const dk2 = fall * fall;
        const settle = mathx.pulse(du, DEATH_LAND, 0.72, 0.72, 0.88);
        const stun = self.stunAmount();
        const light = self.state == .stunlight;
        const heavy = self.state == .stunheavy;
        const lstun: f32 = if (light) stun else 0;
        const hstun: f32 = if (heavy) stun else 0;

        const m = self.moving * (1.0 - dk1);
        const twoPi = std.math.tau;
        const bob = -0.5 * A_BOB * mathx.cosf(2.0 * twoPi * self.phase) * m;
        const catchDip = -0.020 * H * self.jolt * m;
        const braceSink = -BRACE_SINK * self.legBrace;
        const sway = A_SWAY * mathx.sinf(twoPi * self.phase) * m +
            A_SWAY * self.latB * mathx.cosf(twoPi * self.phase) * m;

        const idleAmt = (1.0 - mathx.clampF(self.moving * 2.0, 0, 1)) * (1.0 - dk1);
        const wshift = mathx.sinf(self.elapsed * IDLE_RATE + self.seed * 6.28);
        const idleSway = A_IDLE_SWAY * wshift * idleAmt;

        var wx: [N]rl.Matrix = undefined;
        const bodyPitch = self.bodyLean * (1.0 - dk2) - 40.0 * lstun + 34.0 * hstun;
        const leanX = PELVIS_SHARE * bodyPitch + 2.2 * self.jolt * m + 84.0 * dk2 + 5.0 * settle;
        const waist = (1.0 - PELVIS_SHARE) * bodyPitch;
        const lumber = A_LUMBER * mathx.sinf(twoPi * self.phase) * m;
        const prot = A_PROT * mathx.sinf(twoPi * self.phase + 0.5) * m;
        const rollZ = 16.0 * dk2 + IDLE_ROLL * wshift * idleAmt + lumber + 1.5 * self.judder * mathx.sinf(self.elapsed * 44.0);
        const drop = -0.24 * H * hstun;
        const collapse = lerpF(hipY, 0.32 * H, dk1);
        const pelvY = if (dead) collapse else hipY + bob + catchDip + braceSink + drop;
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = rollZ,
            .pitch = leanX,
            .prot = prot,
            .sway = sway + idleSway,
            .pelvY = pelvY,
            .lift = sink,
        }, facingDeg, self.pos);

        if (dead) {
            heromod.deadLegs(&wx, self.rest, solePatches, self.pos.y + sink, self.facing, dk1);
        } else {
            if (self.moving > 0.25) {
                heromod.legPair(&wx, &self.rest, self.pos.y, self.phase, m, 0, self.fwdB, 0, solePatches);
            } else {
                const body = mul3(scaleM(fs, fs, fs), ry(facingDeg), heromod.rootAt(self.pos));
                const forward = self.fdir();
                for ([_][3]usize{ .{ HIPL, KNEEL, ANKL }, .{ HIPR, KNEER, ANKR } }) |leg| {
                    const ankle = foe.markOn(body, v3(self.rest[leg[0]].x, self.rest[leg[2]].y, 0));
                    heromod.legTo(&wx, self.rest, leg[0], leg[1], leg[2], ankle, forward, v3(0, -1, 0), forward);
                }
            }
        }
        self.poseUpper(&wx, dk1, dk2, lstun, hstun, lumber, prot, waist);
        if (dead) {
            const lift = @max(0, self.pos.y + sink - skullBottom(wx[SKULL]));
            wx[NECK].m13 += lift * 0.5;
            for ([_]usize{ SKULL, JAW, LID }) |i| wx[i].m13 += lift;
        }
        const curl = lerpF(0.6 * hstun, -0.5, dk1);
        self.toePose(&wx, self.phase, m, curl, TOEL);
        self.toePose(&wx, self.phase + 0.5, m, curl, TOER);
        self.xf = wx;
        const club = self.clubSeg();
        self.clubWas = self.clubIs orelse club;
        self.clubIs = club;
    }

    fn toePose(self: *const Ogre, wx: *[N]rl.Matrix, ph: f32, m: f32, curl: f32, toe: usize) void {
        const p = ph - @floor(ph);
        const roll = (TOE_PUSH * stridePulse(p, 0.28, 0.62) - TOE_LIFT * stridePulse(p, 0.62, 1.0)) * m;
        const angle = roll + TOE_GRIP * self.legBrace + TOE_CURL * curl + 2.0 * self.jolt * m;
        const ankle = wx[@intCast(parent[toe])];
        const pivot = foe.markOn(ankle, mathx.subV(self.rest[toe], self.rest[@intCast(parent[toe])]));
        const floor = self.pos.y + foe.rigSink(0.95, self.scale, self.fade);
        const fs = foe.rigScale(self.scale, self.fade);
        const drop = pivot.y - floor - H * (0.026 * fs + 0.048 * @abs(ankle.m1));
        const room = mathx.clampF(drop / (0.082 * H * fs), -1, 1);
        const limit = mathx.degrees(std.math.atan2(ankle.m9, ankle.m5) + std.math.asin(room));
        setLocal(wx, toe, self.rest, rx(@min(angle, limit)));
    }

    fn poseUpper(self: *Ogre, wx: *[N]rl.Matrix, dk1: f32, dk2: f32, lstun: f32, hstun: f32, lumber: f32, prot: f32, waist: f32) void {
        const rest = self.rest;
        const m = self.moving * (1.0 - dk1);
        const armPh = std.math.tau * self.phase;
        const hung = self.carryHang;
        const nod = TRUNK_NOD * (0.5 - 0.5 * mathx.cosf(2.0 * armPh)) * m + 1.6 * self.jolt * m;
        const spineFlex = 6.0 + 26.0 * dk1 + 12.0 * hstun - 14.0 * lstun;
        setLocal(wx, SPINE, rest, mul3(rx(spineFlex * 0.40 + waist * 0.46 + nod * 0.45), ry(self.twist * 0.4 - 0.45 * prot), rz(-0.30 * lumber)));
        setLocal(wx, CHEST, rest, mul3(rx(spineFlex * 0.32 + waist * 0.34 + nod * 0.55), ry(self.twist * 0.6 - 0.75 * prot), rz(-0.45 * lumber + 9.0 * hstun)));
        const humpBreathe = mathx.sinf(self.elapsed * BREATHE_RATE + self.seed * 6.28) * (1.0 - m) * (1 - dk1);
        setLocal(wx, HUMP, rest, mul3(
            rx(spineFlex * 0.26 + waist * 0.20 + nod * 0.30 + 7.0 * hstun - 9.0 * lstun + 5.0 * dk2 + 1.3 * humpBreathe),
            ry(self.twist * 0.2 - 0.25 * prot),
            rz(-0.22 * lumber),
        ));
        const level = 0.6 * hung * mathx.maxF(0, waist - (1.0 - PELVIS_SHARE) * HUNCH);
        setLocal(wx, NECK, rest, mul3(rx(self.headPitch * 0.35 + self.headLook * 0.3 + 8.0 * dk1 - 0.55 * nod - level * 0.45), ry(0.55 * prot + 0.30 * self.headYaw), rz(-lumber * 0.5)));
        setLocal(wx, SKULL, rest, mul3(
            rx(self.headPitch * 0.6 + self.headLook * 0.7 + 14.0 * dk2 + 16.0 * hstun - 26.0 * lstun - 0.45 * nod - level * 0.55),
            ry(0.70 * self.headYaw + 0.65 * prot), // the crane is SHARED with the neck above (0.30 there)
            rz(-lumber * 0.35 + 18.0 * dk2 - 4.0 * self.jolt * m),
        ));
        const blink = mathx.smoothstep(0.989, 0.999, mathx.sinf(self.elapsed * 1.39 + self.seed * 13));
        const shut = @min(1, @max(blink, dk1, lstun, hstun));
        setLocal(wx, LID, rest, rx(lerpF(-37 + 12 * self.legBrace, 79, shut)));
        const jaw = self.jawOpen + 3.7 * (1 - m) * (1 - dk1) * mathx.maxF(0, mathx.sinf(self.elapsed * BREATHE_RATE + self.seed * 6.28 - 0.72)) + JAW_FLINCH * lstun + 16.0 * hstun + JAW_DEATH * mathx.maxF(dk1, dk2) +
            JAW_JOSTLE * (0.8 * self.jolt * m + 0.6 * self.judder * mathx.sinf(self.elapsed * 31.0));
        setLocal(wx, JAW, rest, mul(rx(mathx.maxF(0, jaw)), rz(3.5 * art.glance(self.elapsed * 0.62, self.seed) * (1 - mathx.maxF(dk1, dk2)))));


        const freeSwing = OFF_ARM_SWING * mathx.cosf(armPh) * m;
        const clubSwing = CLUB_ARM_SWING * mathx.cosf(armPh - CLUB_LAG) * m;
        const clubPend = CLUB_PEND * (0.5 - 0.5 * mathx.cosf(armPh - CLUB_LAG - PEND_LAG)) * m;
        const freeFlex = OFF_ELBOW_SWING * (0.5 - 0.5 * mathx.cosf(armPh - 0.5)) * m;
        const clubFlex = CLUB_ELBOW_SWING * (0.5 - 0.5 * mathx.cosf(armPh - CLUB_LAG - 0.5)) * m;
        const hitchL = GIRDLE_SWING * OFF_ARM_SWING * mathx.cosf(armPh - GIRDLE_LAG) * m;
        const hitchR = GIRDLE_SWING * CLUB_ARM_SWING * mathx.cosf(armPh - CLUB_LAG - GIRDLE_LAG) * m;
        const shrugL = self.girdle + hitchL + 5.0 * lstun - 8.0 * dk2;
        const shrugR = (self.girdle + hitchR) * lerpF(1.0, CLAV_LOAD, hung) - CLAV_DROOP * hung + 4.0 * lstun - 10.0 * dk2;
        setLocal(wx, CLAVL, rest, mul(rz(shrugL), ry(-GIRDLE_PROT * prot)));
        setLocal(wx, CLAVR, rest, mul(rz(-shrugR), ry(GIRDLE_PROT * prot)));
        const armFly = -66.0 * lstun;
        setLocal(wx, SHL, rest, mul(rx(self.offShoulder + armFly * 0.6 - 18.0 * dk2 + freeSwing), rz(OFF_ABD + ARM_ABD_SWING * freeSwing)));
        setLocal(wx, ELL, rest, rx(self.offElbow - freeFlex));
        setLocal(wx, WRL, rest, rx(-WRIST_FLOP * freeSwing));
        setLocal(wx, SHR, rest, mul3(rx(self.clubShoulder + armFly - 22.0 * dk2 - clubSwing), rz(-self.clubAbd - ARM_ABD_SWING * clubSwing), ry(self.clubSweep)));
        setLocal(wx, ELR, rest, rx(self.clubElbow - clubFlex));
        setLocal(wx, WRR, rest, rl.math.matrixIdentity());
        const clubHold = CLUB_HOLD * mathx.maxF(0, clubSwing + clubFlex);
        setLocal(wx, CLUB, rest, rx(self.clubTilt + clubPend + clubHold - nod));
    }

    fn impactWorld(self: *const Ogre) rl.Vector3 {
        const low = self.clubLowWorld();
        return v3(low.x, self.pos.y + 0.05, low.z);
    }
    fn updateFx(self: *Ogre, dt: f32) void {
        foe.tickParticles(&self.parts, dt, self.pos.y);
    }
    const PUFF = foe.Puff{
        .blast = foe.Blast.of(foe.DUST_DRAG, 0.4, 0.7),
        .spdLo = 0.5,
        .upLo = 0.8,
        .upHi = 3.0,
        .rLo = 0.08,
        .rHi = 0.16,
    };
    fn dustBurst(self: *Ogre, c: rl.Vector3, n: i32, spd: f32, big: f32) void {
        foe.dustPuff(self, v3(c.x, self.pos.y + 0.06, c.z), n, spd, big, PUFF);
    }
    fn plantBurst(self: *Ogre) void {
        const f = mathx.headingDir(self.facing);
        for ([_]f32{ -1, 1 }) |side| {
            const at = foe.asidePoint(self.pos, f, side * 0.42 * self.scale, 0.05);
            self.dustBurst(at, 9, 2.0, 0.20);
        }
    }

    fn emitStrain(self: *Ogre, dt: f32, k: f32) void {
        const emitRate = (6.0 + 22.0 * k);
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.range(0.3, 0.9) * self.scale;
            const bp = v3(self.pos.x + mathx.cosf(a) * rr, self.pos.y + 0.05, self.pos.z + mathx.sinf(a) * rr);
            const B = comptime foe.Blast.of(foe.DUST_DRAG, 0.3, 0.5);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = bp,
                .v = v3(self.fxRng.signed() * 0.3 * B.boost, self.fxRng.range(0.3, 1.0) * B.boost, self.fxRng.signed() * 0.3 * B.boost),
                .life = B.life(&self.fxRng),
                .r0 = self.fxRng.range(0.05, 0.11) * self.scale,
                .r1 = self.fxRng.range(0.1, 0.18) * self.scale,
                .col = DUST,
                .col1 = foe.DUST_THIN,
                .grav = foe.DUST_GRAV,
                .drag = foe.DUST_DRAG,
            });
        }
    }
    fn footfalls(self: *Ogre) void {
        if (self.moving < 0.4) {
            self.prevPhase = self.phase;
            return;
        }
        if (foe.halfCycleCrossed(self.prevPhase, self.phase)) {
            self.jolt = 1.0;
            const side: f32 = if (self.phase < 0.5) 1.0 else -1.0;
            const foot = foe.asidePoint(self.pos, self.fdir(), side * 0.13 * H * self.scale, 0.05);
            self.dustBurst(foot, 6, 1.4, 0.14);
            sfx.world(.ogre_step, foot);
        }
        self.prevPhase = self.phase;
    }
    fn bloodBurst(self: *Ogre, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32) void {
        foe.bloodSpray(self, at, dir, n, spd, BLOOD_SPRAY);
    }
    pub fn drawFx(self: *const Ogre) void {
        foe.drawParticles(&self.parts);
    }

    pub fn draw(self: *const Ogre, model: *const Model) void {
        model.draw(&self.xf);
    }
};

const CAP = wf.MAX_PER_KIND;

pub const Grief = struct {
    model: Model,
    ogres: [CAP]Ogre = undefined,
    n: usize = 0,

    pub fn init(shader: rl.Shader) Grief {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Grief) []Ogre {
        return self.ogres[0..self.n];
    }
    pub fn liveConst(self: *const Grief) []const Ogre {
        return self.ogres[0..self.n];
    }
    pub fn reset(self: *Grief, m: *const wf.Map) void {
        foe.resetGroup(Ogre, &self.ogres, &self.n, m, .ogre);
    }
    pub fn setShader(self: *Grief, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Grief, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Grief) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn update(self: *Grief, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        return foe.groupBlow(self.live(), dt, hero, bounds, blade);
    }
    pub fn draw(self: *const Grief, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Grief) void {
        for (self.liveConst()) |*o| o.drawFx();
    }
    pub fn pierce(self: *Grief, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Grief) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Grief) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Grief) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Grief) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn buildMeshes() [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    mesh[ROOT] = pelvisMesh();
    mesh[SPINE] = lumbarMesh();
    mesh[CHEST] = torsoMesh();
    mesh[NECK] = neckMesh();
    mesh[SKULL] = headMesh();
    mesh[LID] = lidMesh();
    mesh[HIPL] = thighMesh();
    mesh[KNEEL] = shinMesh();
    mesh[ANKL] = footMesh(1.0);
    mesh[HIPR] = thighMesh();
    mesh[KNEER] = shinMesh();
    mesh[ANKR] = footMesh(-1.0);
    mesh[SHL] = upperArmMesh(0.94);
    mesh[ELL] = forearmMesh(31, false, 0.94);
    mesh[WRL] = fistMesh(true);
    mesh[SHR] = upperArmMesh(1.12);
    mesh[ELR] = forearmMesh(77, true, 1.10);
    mesh[WRR] = fistMesh(false);
    mesh[CLUB] = clubMesh();
    mesh[JAW] = jawMesh();
    mesh[TOEL] = toeMesh(1.0);
    mesh[TOER] = toeMesh(-1.0);
    mesh[HUMP] = humpMesh();
    mesh[CLAVL] = clavicleMesh(1.0, false);
    mesh[CLAVR] = clavicleMesh(-1.0, true);
    return mesh;
}

fn limb(b: *Builder, a: rl.Vector3, e: rl.Vector3, r0: f32, r1: f32, col: rl.Color) void {
    const mid = mathx.lerpV(a, e, 0.42);
    b.addCapsule(a, mid, r0, r0 * 1.09, 16, col);
    b.addCapsule(mid, e, r0 * 1.09, r1, 16, col);
    b.addBlob(e, v3(r1 * 1.16, r1 * 1.02, r1 * 1.16), 6, 16, col);
}

fn pelvisMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, 0.002 * H, 0.005 * H), v3(0.152 * H, 0.086 * H, 0.132 * H), 8, 14, HIDE);
    b.addBlob(v3(0.070 * H, -0.010 * H, -0.080 * H), v3(0.082 * H, 0.070 * H, 0.072 * H), 7, 12, HIDE);
    b.addBlob(v3(-0.067 * H, -0.002 * H, -0.074 * H), v3(0.077 * H, 0.066 * H, 0.068 * H), 7, 12, HIDE);
    b.addBlob(v3(0, -0.072 * H, 0.042 * H), v3(0.084 * H, 0.050 * H, 0.070 * H), 7, 12, BELLY);
    b.addBlob(v3(0.095 * H, 0.048 * H, 0.020 * H), v3(0.050 * H, 0.032 * H, 0.048 * H), 5, 10, HIDE_LT);
    b.addBlob(v3(-0.092 * H, 0.052 * H, 0.016 * H), v3(0.046 * H, 0.030 * H, 0.046 * H), 5, 10, HIDE_LT);
    b.setMat(.leather);
    for (0..24) |i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / 24;
        const next = std.math.tau * @as(f32, @floatFromInt(i + 1)) / 24;
        const p0 = v3(@cos(a) * 0.164 * H, (0.040 + @cos(a) * 0.016) * H, @sin(a) * 0.142 * H);
        const p1 = v3(@cos(next) * 0.164 * H, (0.040 + @cos(next) * 0.016) * H, @sin(next) * 0.142 * H);
        b.addCapsule(p0, p1, 0.010 * H, 0.010 * H, 7, ROPE);
    }
    b.addBlob(v3(-0.045 * H, 0.032 * H, 0.137 * H), v3(0.024 * H, 0.017 * H, 0.018 * H), 6, 10, ROPE);
    b.addCapsule(v3(-0.040 * H, 0.030 * H, 0.143 * H), v3(-0.030 * H, -0.038 * H, 0.151 * H), 0.009 * H, 0.008 * H, 7, ROPE);
    b.setMat(.cloth);
    propart.clothInto(&b, &.{
        .{ 0.008, -0.167, -0.002, 0.266, 0.197 },
        .{ 0.003, -0.082, -0.001, 0.262, 0.190 },
        .{ 0, -0.025, 0, 0.250, 0.176 },
        .{ 0, 0.038, 0, 0.161, 0.138 },
    }, 0xACA4, rgba(22, 11, 8, 255), RAG, .{ .scale = H, .sides = 34, .fold = 0.067, .ragged = true, .hemLo = -0.047, .hemHi = 0.041, .mix = 0.88 });
    return b.toMesh();
}

fn lumbarMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, 0.008 * H, 0), v3(0, 0.120 * H, -0.004 * H), 0.150 * H, 0.186 * H, 16, HIDE);
    art.mottled(&b, v3(0, 0.057 * H, 0.058 * H), v3(0.187 * H, 0.129 * H, 0.146 * H), 15, 24, HIDE, BELLY, 6);
    b.addBlob(v3(0, -0.008 * H, 0.058 * H), v3(0.144 * H, 0.036 * H, 0.094 * H), 6, 13, HIDE_DK);
    b.addBlob(v3(0, 0.046 * H, 0.152 * H), v3(0.032 * H, 0.020 * H, 0.018 * H), 5, 9, HIDE_DK);
    b.addBlob(v3(0.088 * H, 0.020 * H, -0.062 * H), v3(0.062 * H, 0.058 * H, 0.056 * H), 6, 11, HIDE);
    b.addBlob(v3(-0.084 * H, 0.028 * H, -0.058 * H), v3(0.058 * H, 0.062 * H, 0.052 * H), 6, 11, HIDE);
    return b.toMesh();
}

const BARREL_Y = 0.022 * H;
const BARREL_HALF_H = 0.080 * H;
const BARREL_TOP = BARREL_Y + BARREL_HALF_H;

fn torsoMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    art.mottled(&b, v3(0, BARREL_Y, -0.012 * H), v3(0.232 * H, BARREL_HALF_H, 0.166 * H), 16, 26, HIDE_DK, HIDE_LT, 9);
    b.addBlob(v3(0, -0.036 * H, -0.005 * H), v3(0.206 * H, 0.062 * H, 0.150 * H), 8, 15, HIDE);
    b.addBlob(v3(0.070 * H, 0.012 * H, 0.108 * H), v3(0.090 * H, 0.070 * H, 0.078 * H), 8, 13, HIDE);
    b.addBlob(v3(-0.072 * H, 0.016 * H, 0.112 * H), v3(0.098 * H, 0.076 * H, 0.082 * H), 8, 13, HIDE);
    b.addBlob(v3(0, 0.000 * H, 0.140 * H), v3(0.030 * H, 0.088 * H, 0.030 * H), 6, 10, BELLY);
    b.addBlob(v3(0.010 * H, -0.060 * H, 0.126 * H), v3(0.098 * H, 0.026 * H, 0.040 * H), 6, 11, SCAR);
    var rng = mathx.Rng.init(7321);
    var w: i32 = 0;
    while (w < 16) : (w += 1) {
        const a = rng.angle();
        const yy = rng.range(-0.05, 0.10) * H;
        const rr = (0.208 - (yy / H + 0.02) * 0.34) * H;
        const sz = rng.range(0.010, 0.021) * H;
        b.addBlob(v3(mathx.cosf(a) * rr, yy, mathx.sinf(a) * rr * 0.72 - 0.012 * H), v3(sz, sz * rng.range(0.6, 1.1), sz * rng.range(0.7, 1.2)), 5, 9, if (rng.float() < 0.5) HIDE_DK else HIDE_LT);
    }
    return b.toMesh();
}

fn humpMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, -0.008 * H, -0.090 * H), v3(0.146 * H, 0.088 * H, 0.092 * H), 10, 15, HIDE_DK);
    b.addBlob(v3(0.004 * H, 0.040 * H, -0.064 * H), v3(0.116 * H, 0.056 * H, 0.074 * H), 8, 14, HIDE);
    b.addBlob(v3(-0.058 * H, -0.048 * H, -0.104 * H), v3(0.058 * H, 0.044 * H, 0.044 * H), 6, 10, HIDE_DK);
    b.setMat(.steel);
    b.addBox(v3(0.055 * H, 0.050 * H, -0.118 * H), v3(0.028 * H, 0.007 * H, 0.0), v3(-0.006 * H, 0.052 * H, -0.024 * H), v3(0, 0, 0.006 * H), CLUB_IRON);
    b.setMat(.skin);
    b.addBlob(v3(0.055 * H, -0.020 * H, -0.138 * H), v3(0.020 * H, 0.052 * H, 0.014 * H), 6, 9, IRON_RUST);
    return b.toMesh();
}

fn clavicleMesh(side: f32, load: bool) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const r0: f32 = if (load) 0.118 else 0.100;
    const r1: f32 = if (load) 0.088 else 0.076;
    const outer: f32 = if (load) 0.198 else 0.188;
    b.addCapsule(v3(side * 0.070 * H, 0.020 * H, -0.004 * H), v3(side * outer * H, -0.046 * H, 0), r0 * H, r1 * H, 13, HIDE);
    b.addBlob(v3(side * 0.162 * H, -0.026 * H, 0.006 * H), v3(r1 * 1.22 * H, r1 * 1.28 * H, r1 * 1.18 * H), 10, 18, HIDE);
    b.addBlob(v3(side * 0.112 * H, 0.030 * H, -0.030 * H), v3(0.060 * H, 0.030 * H, 0.050 * H), 6, 10, if (load) HIDE_LT else HIDE_DK);
    return b.toMesh();
}

fn neckMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, -0.016 * H, -0.020 * H), v3(0, 0.050 * H, 0.058 * H), 0.102 * H, 0.086 * H, 13, HIDE);
    b.addBlob(v3(0, 0.008 * H, -0.052 * H), v3(0.104 * H, 0.038 * H, 0.042 * H), 7, 12, HIDE_DK);
    b.addBlob(v3(0.062 * H, 0.014 * H, 0.026 * H), v3(0.034 * H, 0.044 * H, 0.030 * H), 6, 10, HIDE);
    b.addBlob(v3(-0.058 * H, 0.020 * H, 0.030 * H), v3(0.030 * H, 0.048 * H, 0.028 * H), 6, 10, HIDE);
    return b.toMesh();
}

const CRANIUM_Y = 0.058 * H;
const CRANIUM_HALF_H = 0.092 * H;
const CRANIUM_TOP = CRANIUM_Y + CRANIUM_HALF_H;
const CRANIUM_CENTER = v3(0, CRANIUM_Y, -0.002 * H);
const CRANIUM_RADII = v3(0.130 * H, CRANIUM_HALF_H, 0.116 * H);

fn skullBottom(xf: rl.Matrix) f32 {
    return foe.markOn(xf, CRANIUM_CENTER).y - foe.hullHalfY(xf, CRANIUM_RADII);
}

fn lidMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    var last: [17]rl.Vector3 = undefined;
    for (0..11) |j| {
        const a = mathx.radians(15 * @as(f32, @floatFromInt(j)));
        var row: [last.len]rl.Vector3 = undefined;
        for (&row, 0..) |*p, i| {
            const u = mathx.radians(-86 + 10.75 * @as(f32, @floatFromInt(i)));
            const r = 0.052 * H * mathx.cosf(u);
            p.* = v3(0.058 * H * mathx.sinf(u), r * mathx.sinf(a), r * mathx.cosf(a));
            if (j > 0 and i > 0) {
                const n = mathx.normV(mathx.addV(last[i - 1], p.*));
                b.quad(last[i - 1], last[i], p.*, row[i - 1], n, if (j == 1) HIDE_DK else HIDE);
            }
        }
        last = row;
    }
    return b.toMesh();
}

fn headMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    art.mottled(&b, CRANIUM_CENTER, CRANIUM_RADII, 14, 22, HIDE_DK, HIDE_LT, 9);
    b.addBlob(v3(0, 0.006 * H, 0.050 * H), v3(0.118 * H, 0.074 * H, 0.100 * H), 9, 15, HIDE);
    b.addBlob(v3(0.014 * H, 0.104 * H, 0.014 * H), v3(0.052 * H, 0.018 * H, 0.064 * H), 6, 11, SCAR);
    b.addBlob(v3(0.004 * H, 0.070 * H, 0.088 * H), v3(0.098 * H, 0.028 * H, 0.044 * H), 8, 14, HIDE);
    b.addBlob(v3(-0.062 * H, 0.060 * H, 0.090 * H), v3(0.046 * H, 0.022 * H, 0.032 * H), 6, 11, HIDE_DK);
    b.addBlob(v3(0, 0.030 * H, 0.086 * H), v3(0.084 * H, 0.058 * H, 0.030 * H), 7, 13, EYE_RIM);
    b.setMat(.plain);
    b.addBlob(EYE_CENTER, v3(0.055 * H, 0.041 * H, 0.043 * H), 11, 18, EYE);
    b.addBlob(v3(0, 0.030 * H, 0.153 * H), v3(0.032 * H, 0.032 * H, 0.014 * H), 9, 16, rgba(125, 57, 12, 255));
    b.addBlob(v3(0, 0.028 * H, 0.158 * H), v3(0.021 * H, 0.024 * H, 0.011 * H), 7, 13, PUPIL);
    b.addBlob(v3(-0.010 * H, 0.038 * H, 0.167 * H), v3(0.006 * H, 0.006 * H, 0.004 * H), 5, 8, rgba(253, 242, 193, 30));
    b.setMat(.skin);
    b.addBlob(v3(0, 0.063 * H, 0.126 * H), v3(0.050 * H, 0.015 * H, 0.028 * H), 7, 12, HIDE);
    b.addBlob(v3(0.032 * H, 0.044 * H, 0.116 * H), v3(0.028 * H, 0.013 * H, 0.020 * H), 6, 10, HIDE_DK);
    b.addBlob(v3(0, -0.012 * H, 0.106 * H), v3(0.090 * H, 0.020 * H, 0.026 * H), 6, 12, HIDE_DK);
    b.addBlob(v3(0.005 * H, -0.028 * H, 0.120 * H), v3(0.050 * H, 0.030 * H, 0.036 * H), 7, 12, HIDE_DK);
    b.addBlob(v3(0.014 * H, -0.012 * H, 0.124 * H), v3(0.024 * H, 0.020 * H, 0.020 * H), 6, 10, HIDE_LT);
    for ([_]f32{ -1, 1 }) |side| {
        b.addBlob(v3((0.005 + side * 0.020) * H, -0.035 * H, 0.151 * H), v3(0.010 * H, 0.006 * H, 0.005 * H), 6, 10, MAW);
        b.addCapsule(v3(side * 0.046 * H, 0.055 * H, 0.129 * H), v3(side * 0.082 * H, (0.065 + side * 0.009) * H, 0.104 * H), 0.014 * H, 0.020 * H, 10, HIDE_DK);
    }
    b.addBlob(v3(0.074 * H, -0.012 * H, 0.072 * H), v3(0.032 * H, 0.038 * H, 0.040 * H), 6, 11, HIDE_DK);
    b.addBlob(v3(-0.074 * H, -0.018 * H, 0.070 * H), v3(0.032 * H, 0.042 * H, 0.040 * H), 6, 11, HIDE_DK);
    b.addBlob(v3(0, -0.050 * H, 0.070 * H), v3(0.088 * H, 0.030 * H, 0.064 * H), 7, 12, MAW);
    b.addBlob(v3(0, -0.036 * H, 0.106 * H), v3(0.086 * H, 0.016 * H, 0.026 * H), 6, 12, HIDE);
    b.setMat(.stone);
    for ([_]f32{ -1.2, -0.45, 0.45, 1.2 }) |t| {
        const tl: f32 = if (t < 0) 0.028 else 0.021;
        b.addCapsule(v3(t * 0.030 * H, -0.046 * H, 0.098 * H), v3(t * 0.032 * H, (-0.046 - tl) * H, 0.100 * H), 0.013 * H, 0.006 * H, 8, if (t < 0) TUSK else TUSK_DK);
    }
    b.setMat(.skin);
    b.addBlob(v3(0.134 * H, 0.014 * H, -0.012 * H), v3(0.020 * H, 0.058 * H, 0.042 * H), 7, 11, HIDE);
    b.addBlob(v3(0.142 * H, 0.052 * H, -0.024 * H), v3(0.012 * H, 0.030 * H, 0.024 * H), 6, 9, HIDE_DK);
    b.addBlob(v3(-0.132 * H, 0.002 * H, -0.010 * H), v3(0.018 * H, 0.038 * H, 0.032 * H), 7, 10, HIDE);
    b.addBlob(v3(-0.136 * H, 0.028 * H, -0.014 * H), v3(0.012 * H, 0.012 * H, 0.018 * H), 5, 9, SCAR);
    return b.toMesh();
}

fn jawMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, -0.040 * H, 0.060 * H), v3(0.100 * H, 0.038 * H, 0.076 * H), 9, 14, HIDE);
    art.ruff(&b, v3(0, -0.052 * H, 0.073 * H), 0.075 * H, 0.046 * H, rgba(10, 6, 5, 255), rgba(43, 23, 14, 255), .{ .count = 23, .seed = 385, .reach = 0.030 * H, .fall = 0.122 * H, .width = 0.025 * H, .sweep = 0.35 });
    b.addBlob(v3(0, -0.056 * H, 0.020 * H), v3(0.086 * H, 0.030 * H, 0.056 * H), 7, 12, HIDE);
    b.addBlob(v3(0, -0.019 * H, 0.100 * H), v3(0.066 * H, 0.014 * H, 0.020 * H), 6, 12, HIDE_DK);
    b.addBlob(v3(0.052 * H, -0.028 * H, 0.096 * H), v3(0.024 * H, 0.012 * H, 0.015 * H), 5, 10, HIDE_DK);
    b.addBlob(v3(-0.050 * H, -0.031 * H, 0.094 * H), v3(0.026 * H, 0.012 * H, 0.015 * H), 5, 10, HIDE_DK);
    b.setMat(.plain);
    b.addBlob(v3(0, -0.026 * H, 0.050 * H), v3(0.052 * H, 0.013 * H, 0.050 * H), 7, 12, TONGUE);
    b.setMat(.stone);
    b.addCapsule(v3(0.050 * H, -0.030 * H, 0.106 * H), v3(0.078 * H, 0.036 * H, 0.126 * H), 0.024 * H, 0.015 * H, 9, TUSK);
    b.addCapsule(v3(0.078 * H, 0.036 * H, 0.126 * H), v3(0.074 * H, 0.096 * H, 0.116 * H), 0.015 * H, 0.008 * H, 8, TUSK);
    b.addCapsule(v3(-0.054 * H, -0.034 * H, 0.104 * H), v3(-0.082 * H, 0.028 * H, 0.122 * H), 0.026 * H, 0.014 * H, 9, TUSK_DK);
    b.addBlob(v3(-0.082 * H, 0.032 * H, 0.122 * H), v3(0.015 * H, 0.010 * H, 0.014 * H), 6, 9, PUPIL);
    for ([_]f32{ -0.6, 0.6 }) |t| {
        b.addCapsule(v3(t * 0.032 * H, -0.022 * H, 0.098 * H), v3(t * 0.034 * H, 0.006 * H, 0.100 * H), 0.012 * H, 0.006 * H, 7, TUSK_DK);
    }
    return b.toMesh();
}

fn thighMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    limb(&b, v3(0, 0, 0), v3(0, -SEG_THIGH * H, 0), 0.10 * H, 0.075 * H, HIDE);
    b.addBlob(v3(0.058 * H, -0.100 * H, 0.048 * H), v3(0.044 * H, 0.042 * H, 0.030 * H), 6, 11, SCAR);
    b.addBlob(v3(-0.010 * H, -0.062 * H, -0.062 * H), v3(0.060 * H, 0.070 * H, 0.040 * H), 7, 12, HIDE);
    return b.toMesh();
}

fn shinMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    limb(&b, v3(0, 0, 0), v3(0, -(SEG_SHANK - 0.032) * H, 0), 0.072 * H, 0.053 * H, HIDE);
    b.addBlob(v3(0, -0.070 * H, -0.048 * H), v3(0.062 * H, 0.070 * H, 0.038 * H), 7, 12, HIDE);
    b.addBlob(v3(0, -0.190 * H, -0.030 * H), v3(0.036 * H, 0.052 * H, 0.024 * H), 6, 11, HIDE_DK);
    return b.toMesh();
}

fn footMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const ay = 0.039 * H;
    const PAD_UP = 0.036 * H;
    b.addCapsule(v3(0, -ay + 0.032 * H + PAD_UP, -0.026 * H), v3(0, -ay + 0.026 * H + PAD_UP, 0.086 * H), 0.068 * H, 0.058 * H, 13, HIDE);
    b.addBlob(v3(0, -ay + 0.044 * H + PAD_UP, -0.030 * H), v3(0.062 * H, 0.052 * H, 0.058 * H), 8, 13, HIDE_DK);
    b.addBlob(v3(side * 0.020 * H, -ay + 0.020 * H + PAD_UP, 0.030 * H), v3(0.062 * H, 0.034 * H, 0.062 * H), 7, 12, HIDE);
    return b.toMesh();
}

fn toeMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    for ([_]f32{ -1, 0, 1 }) |t| {
        const tl: f32 = if (t == 0) 0.082 else 0.066;
        b.addCapsule(v3(t * 0.040 * H * side, 0.006 * H, 0.002 * H), v3(t * 0.048 * H * side, -0.002 * H, tl * H), 0.031 * H, 0.024 * H, 11, HIDE);
    }
    b.setMat(.stone);
    for ([_]f32{ -1, 0, 1 }) |t| {
        const nl: f32 = if (t * side > 0.5) 0.010 else 0.016;
        const tz: f32 = if (t == 0) 0.084 else 0.069;
        b.addBlob(v3(t * 0.048 * H * side, -0.004 * H, tz * H), v3(0.021 * H, 0.015 * H, nl * H), 6, 10, TUSK_DK);
    }
    return b.toMesh();
}

fn upperArmMesh(girth: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    limb(&b, v3(0, 0, 0), v3(0, -SEG_UPARM * H, 0), 0.077 * H * girth, 0.063 * H * girth, HIDE);
    b.addBlob(v3(0, -0.064 * H, 0.046 * H), v3(0.055 * H * girth, 0.064 * H, 0.036 * H * girth), 7, 12, HIDE);
    b.addBlob(v3(0, -0.078 * H, -0.043 * H), v3(0.050 * H * girth, 0.070 * H, 0.032 * H * girth), 7, 12, HIDE);
    b.addBlob(v3(-0.018 * H, -0.082 * H, 0.062 * H), v3(0.030 * H, 0.047 * H, 0.018 * H), 6, 11, SCAR);
    return b.toMesh();
}

fn forearmMesh(seed: u64, corded: bool, girth: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    limb(&b, v3(0, 0, 0), v3(0, -SEG_FOREARM * H, 0), 0.066 * H * girth, 0.053 * H * girth, HIDE);
    b.addBlob(v3(0, -0.043 * H, 0.018 * H), v3(0.062 * H * girth, 0.050 * H, 0.051 * H * girth), 7, 12, HIDE);
    var rng = mathx.Rng.init(seed);
    b.addBlob(v3(rng.range(-0.027, 0.027) * H, -rng.range(0.055, 0.11) * H, 0.046 * H), v3(0.027 * H, 0.023 * H, 0.018 * H), 6, 10, if (rng.float() < 0.5) SCAR else HIDE_DK);
    if (corded) {
        b.setMat(.leather);
        b.addCylinder(v3(0, -0.066 * H, 0), v3(0, -0.093 * H, 0), 0.066 * H * girth, 0.064 * H * girth, 8, ROPE);
        b.addCylinder(v3(0, -0.111 * H, 0), v3(0, -0.129 * H, 0), 0.061 * H * girth, 0.059 * H * girth, 8, ROPE);
    }
    return b.toMesh();
}

fn fistMesh(shackled: bool) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, -0.032 * H, 0.009 * H), v3(0.078 * H, 0.073 * H, 0.070 * H), 9, 13, HIDE);
    b.addBlob(v3(0, -0.054 * H, 0.023 * H), v3(0.066 * H, 0.038 * H, 0.060 * H), 7, 12, HIDE);
    b.setMat(.skin);
    for ([_]f32{ -1.5, -0.5, 0.5, 1.5 }) |k| {
        b.addBlob(v3(k * 0.034 * H, -0.010 * H, 0.050 * H), v3(0.022 * H, 0.020 * H, 0.020 * H), 6, 10, HIDE_LT);
    }
    b.setMat(.stone);
    for ([_]f32{ -1.5, -0.5, 0.5, 1.5 }) |k| {
        const nl: f32 = if (k > 1.0) 0.013 else 0.019;
        b.addBlob(v3(k * 0.034 * H, -0.015 * H, 0.070 * H), v3(0.016 * H, 0.020 * H, nl * H), 6, 10, TUSK_DK);
    }
    if (shackled) {
        b.setMat(.steel);
        b.addCylinder(v3(0, 0.040 * H, 0.005 * H), v3(0, 0.012 * H, 0.005 * H), 0.057 * H, 0.055 * H, 8, CLUB_IRON);
        b.addCube(v3(0, 0.026 * H, 0.064 * H), v3(0.020 * H, 0.024 * H, 0.014 * H), IRON_RUST);
        var li: i32 = 0;
        while (li < 3) : (li += 1) {
            const fi = @as(f32, @floatFromInt(li));
            b.addCube(
                v3(0.005 * H * fi, (-0.005 - 0.036 * fi) * H, (0.066 + 0.007 * fi) * H),
                v3(0.013 * H, 0.026 * H, 0.009 * H),
                if (li == 1) IRON_RUST else CLUB_IRON,
            );
        }
    }
    return b.toMesh();
}

const CLUB_DROP = 0.30 * H;
const CLUB_HEAD_R = 0.118 * H;
const CLUB_HEAD_HH = 0.082 * H;
const gy = -0.03 * H;
const gz = 0.02 * H;
const CLUB_LOW = v3(0, gy - CLUB_DROP - 0.014 * H, gz + 0.022 * H);
fn clubMesh() rl.Mesh {
    var b = Builder.figure();
    const headY = gy - CLUB_DROP + CLUB_HEAD_HH;
    const drumTop = headY + CLUB_HEAD_HH;
    b.setMat(.leather);
    b.addCapsule(v3(0, gy + 0.19 * H, gz), v3(0, gy + 0.11 * H, gz), 0.038 * H, 0.042 * H, 10, ROPE);
    b.setMat(.wood);
    b.addCylinder(v3(0, gy + 0.11 * H, gz), v3(0, gy, gz), 0.042 * H, 0.048 * H, 10, CLUB_WOOD_LT);
    b.addCylinder(v3(0, gy, gz), v3(0, drumTop + 0.055 * H, gz + 0.010 * H), 0.052 * H, 0.070 * H, 10, CLUB_WOOD);
    b.addCylinder(v3(0, drumTop + 0.055 * H, gz + 0.010 * H), v3(0, drumTop - 0.012 * H, gz + 0.022 * H), 0.070 * H, 0.104 * H, 10, CLUB_WOOD);
    b.setMat(.steel);
    b.addCylinder(v3(0, gy - 0.062 * H, gz + 0.005 * H), v3(0, gy - 0.086 * H, gz + 0.006 * H), 0.072 * H, 0.072 * H, 8, CLUB_IRON);
    b.addCylinder(v3(0, drumTop + 0.022 * H, gz + 0.013 * H), v3(0, drumTop - 0.004 * H, gz + 0.015 * H), 0.092 * H, 0.094 * H, 8, IRON_RUST);
    b.setMat(.stone);
    b.addBlob(v3(0, headY, gz + 0.022 * H), v3(CLUB_HEAD_R * 1.06, CLUB_HEAD_HH, CLUB_HEAD_R * 1.06), 10, 14, CLUB_STONE);
    b.addBlob(v3(0.034 * H, headY + 0.022 * H, gz + 0.004 * H), v3(CLUB_HEAD_R * 0.80, CLUB_HEAD_HH * 0.92, CLUB_HEAD_R * 0.86), 8, 12, CLUB_STONE);
    b.setMat(.steel);
    var rng = mathx.Rng.init(5119);
    var i: i32 = 0;
    while (i < 16) : (i += 1) {
        const a = rng.angle();
        const yy = headY + rng.range(-0.03, 0.085) * H;
        const rr = CLUB_HEAD_R;
        const cx = mathx.cosf(a) * rr;
        const cz = gz + 0.022 * H + mathx.sinf(a) * rr;
        const sz = rng.range(0.020, 0.036) * H;
        const roll = rng.float();
        b.addBlob(v3(cx, yy, cz), v3(sz, sz * rng.range(0.7, 1.25), sz), 6, 10, if (roll < 0.35) CLUB_IRON else if (roll < 0.5) IRON_RUST else CLUB_STONE);
        if (rng.float() < 0.5) {
            const sl = rng.range(1.35, 1.70);
            b.addCylinder(v3(cx, yy, cz), v3(cx * sl, yy + rng.range(-0.02, 0.03) * H, gz + 0.022 * H + (cz - (gz + 0.022 * H)) * sl), 0.027 * H, 0.006 * H, 7, CLUB_IRON);
        }
    }
    b.addBox(v3(0.12 * H, headY + 0.055 * H, gz + 0.10 * H), v3(0.05 * H, 0.014 * H, 0.03 * H), v3(-0.004 * H, 0.05 * H, -0.01 * H), v3(0, 0, 0.006 * H), CLUB_IRON);
    b.addBox(v3(-0.097 * H, headY - 0.025 * H, gz - 0.045 * H), v3(0.048 * H, 0.010 * H, -0.035 * H), v3(0.004 * H, 0.012 * H, 0.0), v3(0, 0, 0.005 * H), IRON_RUST);
    return b.toMesh();
}

test "the swipe leaves a REACHABLE pocket at his feet — the counter has to exist" {
    const o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    const closest = foe.closestApproach(o.bodyR());
    const sectorInner = SWIPE_INNER * o.scale - HERO_REACH;
    try std.testing.expect(sectorInner > closest + 0.2);
    try std.testing.expect(sectorInner < SWIPE_OUTER * o.scale);
}

test "the carried club NEVER touches the ground — standing or lumbering (owner's law)" {
    var idle = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    var k: i32 = 0;
    while (k < 90) : (k += 1) {
        _ = idle.update(1.0 / 60.0, v3(0, 0, 80), 60, .{});
        try std.testing.expect(idle.clubLowWorld().y > 0.15);
    }
    var walk = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    var j: i32 = 0;
    var minY: f32 = 99;
    while (j < 160) : (j += 1) {
        _ = walk.update(1.0 / 60.0, v3(0, 0, 15), 60, .{});
        if (walk.state == .approach) minY = mathx.minF(minY, walk.clubLowWorld().y);
    }
    try std.testing.expect(minY > 0.15);
}

test "the SLAM reaches the earth, and the crush strip ends where the club does" {
    var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    o.debugSlam();
    var deepest: f32 = 99;
    var axialAtEarth: f32 = 0;
    var k: i32 = 0;
    while (k < 600 and (o.state == .windup or o.state == .slam)) : (k += 1) {
        _ = o.update(1.0 / 60.0, v3(0, 0, 2), 60, .{});
        if (o.state != .slam) continue;
        const c = o.clubLowWorld();
        if (c.y < 0.25 and axialAtEarth == 0) axialAtEarth = mathx.distXZ(o.pos, c);
        deepest = mathx.minF(deepest, c.y);
    }
    try std.testing.expect(deepest < 0.12);
    const stripEnd = SLAM_LEN * o.scale;
    try std.testing.expect(stripEnd > axialAtEarth and stripEnd < axialAtEarth + 1.2);
    try std.testing.expect(SLAM_R < stripEnd + HERO_REACH);
}

test "the head clears the chest barrel — a giant with no visible head is the fail this guards" {
    var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    var worst: f32 = 99;
    var k: i32 = 0;
    while (k < 400) : (k += 1) {
        _ = o.update(1.0 / 60.0, v3(0, 0, 15), 60, .{});
        if (k < 60) continue;
        const chest = rl.math.vector3Transform(mathx.zero3, o.xf[CHEST]);
        const skull = rl.math.vector3Transform(mathx.zero3, o.xf[SKULL]);
        worst = @min(worst, (skull.y - chest.y) / (H * o.scale));
    }
    const shows = worst + CRANIUM_TOP / H - BARREL_TOP / H;
    try std.testing.expect(shows > 0.10);
    try std.testing.expect(worst > 0.06);
}

test "the swipe's hurt SECTOR matches where the club actually goes (band + arc, measured)" {
    var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    o.debugSwipe();
    var lowest: f32 = 99;
    var highest: f32 = -99;
    var frames: u32 = 0;
    var fr: i32 = 0;
    while (fr < 600 and (o.state == .swipewind or o.state == .swipe)) : (fr += 1) {
        _ = o.update(1.0 / 60.0, v3(3.6, 0, -1.2), 60, .{});
        if (o.state != .swipe) continue;
        frames += 1;
        const club = o.clubLowWorld();
        const rad = mathx.distXZ(o.pos, club);
        try std.testing.expect(rad >= SWIPE_INNER * o.scale and rad <= SWIPE_OUTER * o.scale);
        const bearing = mathx.degrees(mathx.wrapPi(mathx.headingXZ(mathx.dirXZ(o.pos, club)) - o.facing));
        try std.testing.expect(@abs(mathx.wrapDeg(bearing - SWIPE_ARC_MID)) <= SWIPE_ARC * 0.5);
        lowest = mathx.minF(lowest, club.y);
        highest = mathx.maxF(highest, club.y);
    }
    try std.testing.expect(frames > 6);
    try std.testing.expect(highest > 1.6 and lowest < 1.3);
}

test "attack choice: squared up crushes, flanked SWIPES, cooling looms, far closes, out of aggro idles" {
    const o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    const inner = o.swipeInner(); // where the sweep starts biting — 2.16 m on a full-size one
    const mid = (inner + SWIPE_R) * 0.5;
    try std.testing.expectEqual(Choice.idle, classify(AGGRO_R + 1, 0, true, true, true, o.scale));
    try std.testing.expectEqual(Choice.slam, classify(SLAM_R - 0.5, 0, true, true, true, o.scale));
    try std.testing.expectEqual(Choice.swipe, classify(mid, 80, true, true, false, o.scale));
    try std.testing.expectEqual(Choice.swipe, classify(SWIPE_R - 0.2, -120, true, true, false, o.scale));
    try std.testing.expectEqual(Choice.swipe, classify(mid, 0, false, true, false, o.scale));
    try std.testing.expectEqual(Choice.wait, classify(SLAM_R - 0.5, 0, false, false, false, o.scale));

    const near = inner + (SWIPE_R - inner) * SWIPE_NEAR_K;
    try std.testing.expectEqual(Choice.swipe, classify(inner + 0.05, 0, true, true, true, o.scale));
    try std.testing.expectEqual(Choice.swipe, classify(near - 0.05, 0, true, true, true, o.scale));
    try std.testing.expectEqual(Choice.approach, classify(near + 0.05, 0, true, true, true, o.scale));
    try std.testing.expect(near < SWIPE_R);
    try std.testing.expectEqual(Choice.approach, classify(SWIPE_R + 1.0, 90, true, true, false, o.scale));
    try std.testing.expectEqual(Choice.approach, classify((SWIPE_R + AGGRO_R) * 0.5, 0, true, true, true, o.scale));

    try std.testing.expectEqual(Choice.drive, classify((DRIVE_MIN + DRIVE_MAX) * 0.5, 0, true, true, true, o.scale));
    try std.testing.expectEqual(Choice.drive, classify(DRIVE_MAX - 0.1, 140, true, true, true, o.scale));
    try std.testing.expectEqual(Choice.approach, classify((DRIVE_MIN + DRIVE_MAX) * 0.5, 0, true, true, false, o.scale));
    try std.testing.expectEqual(Choice.approach, classify(DRIVE_MAX + 0.5, 0, true, true, true, o.scale));
    try std.testing.expect(DRIVE_MIN > SWIPE_R);

    const hugging = inner - 0.3;
    try std.testing.expectEqual(Choice.slam, classify(hugging, 80, true, true, false, o.scale));
    try std.testing.expectEqual(Choice.wait, classify(hugging, 80, false, true, false, o.scale));
    const toeToToe = o.bodyR() + foe.HERO_R;
    try std.testing.expect(toeToToe < inner);
    try std.testing.expectEqual(Choice.wait, classify(toeToToe, 0, false, true, false, o.scale));

    const gate = slamBearing(hugging, o.scale);
    try std.testing.expect(gate > 90 and gate < 180);
    try std.testing.expectEqual(Choice.slam, classify(hugging, gate - 5, true, false, false, o.scale));
    try std.testing.expectEqual(Choice.wait, classify(hugging, gate + 5, true, false, false, o.scale));
    try std.testing.expectEqual(Choice.wait, classify(hugging, 180, true, false, false, o.scale));
    try std.testing.expect(slamBearing(toeToToe, o.scale) > slamBearing(SLAM_R, o.scale));
}

test "range bands are ordered and sit inside aggro — and each is INSIDE the bill it is chosen against" {
    try std.testing.expect(SLAM_R < SWIPE_R);
    try std.testing.expect(SWIPE_R < DRIVE_MIN);
    try std.testing.expect(DRIVE_MAX < AGGRO_R);

    const o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    std.debug.print("\n  bands vs bills: slam {d:.2}/{d:.2} m, swipe {d:.2}-{d:.2}/{d:.2}-{d:.2}, drive {d:.2}/{d:.2}\n", .{ SLAM_R, o.slamReach(), swipeInnerAt(o.scale), SWIPE_R, o.swipeInner(), o.swipeReach(), DRIVE_MAX, DRIVE_SPEED * DRIVE_DUR * DRIVE_IMPACT_K + o.slamReach() });
    try std.testing.expect(SLAM_R <= o.slamReach());
    try std.testing.expect(SWIPE_R <= o.swipeReach());
    try std.testing.expect(foe.closestApproach(o.bodyR()) < SLAM_R);
}

test "THE DRIVE ALWAYS REACHES: surge travel + the crush strip covers its own band's far edge" {
    const travel = DRIVE_SPEED * DRIVE_DUR * DRIVE_IMPACT_K;
    const o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    try std.testing.expect(travel + o.slamReach() >= DRIVE_MAX);
    try std.testing.expect(DRIVE_MIN > SLAM_R);

    var g = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    const hero = v3(0, 0, DRIVE_MAX);
    var landed = false;
    var drove = false;
    var frames: i32 = 0;
    while (frames < 60 * 4) : (frames += 1) {
        if (g.update(1.0 / 60.0, hero, 60, .{}) != null) landed = true;
        if (g.state == .drive) drove = true;
        if (landed) break;
    }
    try std.testing.expect(drove);
    try std.testing.expect(landed);
    try std.testing.expect(mathx.distXZ(g.pos, mathx.zero3) > 2.0);
}

test "THE CLUB LANDS ON THE MAN WHERE HE STANDS — every move thrown for real, anywhere its own band picks it" {
    const dt = 1.0 / 120.0;
    const probe = Ogre.spawn(mathx.zero3, 0, 1.0, 0.0);
    const apart = foe.closestApproach(probe.bodyR());
    const rows = [_]struct { name: []const u8, wind: State, strike: State, pick: ?Choice, near: f32, far: f32 }{
        .{ .name = "slam", .wind = .windup, .strike = .slam, .pick = .slam, .near = apart, .far = SLAM_R },
        .{ .name = "swipe", .wind = .swipewind, .strike = .swipe, .pick = .swipe, .near = probe.swipeInner(), .far = SWIPE_R },
        .{ .name = "return", .wind = .backwind, .strike = .backswipe, .pick = null, .near = probe.swipeInner(), .far = SWIPE_R },
        .{ .name = "drive", .wind = .drivewind, .strike = .drive, .pick = .drive, .near = DRIVE_MIN, .far = DRIVE_MAX },
    };
    var misses: usize = 0;
    var thrown: usize = 0;
    var refused: usize = 0;
    for (rows) |row| {
        for ([_]f32{ 0, 60, 120, 170 }) |deg| {
            for ([_]f32{ 0.0, 0.34, 0.67, 1.0 }) |u| {
                const stand = lerpF(mathx.maxF(row.near, apart) + 0.05, row.far * 0.97, u);
                if (row.pick) |want| {
                    if (classify(stand, deg, want == .slam, want == .swipe, want == .drive, probe.scale) != want) {
                        refused += 1;
                        continue;
                    }
                }
                thrown += 1;
                const a = mathx.radians(deg);
                var o = Ogre.spawn(mathx.zero3, 0, 1.0, 0.0);
                var hero = v3(@sin(a) * stand, 0, @cos(a) * stand);
                o.enter(row.wind);
                o.windHold = 0;
                var hit = false;
                var squared: f32 = 1e9;
                var relAt: f32 = 0;
                var guard: usize = 0;
                while (guard < 2000) : (guard += 1) {
                    if (o.update(dt, hero, 400.0, .{}) != null) {
                        hit = true;
                        break;
                    }
                    if (mathx.distXZ(o.pos, hero) < apart) {
                        const out = mathx.dirXZ(o.pos, hero);
                        hero = v3(o.pos.x + out.x * apart, 0, o.pos.z + out.z * apart);
                    }
                    const off = @abs(o.bearingTo(hero));
                    if (off < squared) {
                        squared = off;
                        relAt = mathx.distXZ(o.pos, hero);
                    }
                    if (o.state != row.wind and o.state != row.strike) break;
                }
                if (!hit) {
                    misses += 1;
                    std.debug.print("\n  {s} at {d:.2} m, {d:.0} deg off: MISSED — came round to {d:.0} deg at best, man {d:.2} m off him then\n", .{ row.name, stand, deg, squared, relAt });
                }
            }
        }
    }
    std.debug.print("\n  club: {d} stands thrown for real and landed, {d} refused by a bearing gate\n", .{ thrown, refused });
    try std.testing.expectEqual(@as(usize, 0), misses);
    try std.testing.expect(thrown >= 48);
}

test "THE DRIVE IS A LEAP as far as the roots go: held feet choose the trudge instead" {
    var g = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    g.root.grab();
    var frames: i32 = 0;
    while (frames < 30) : (frames += 1) _ = g.update(1.0 / 60.0, v3(0, 0, (DRIVE_MIN + DRIVE_MAX) * 0.5), 60, .{});
    try std.testing.expect(g.state != .drivewind and g.state != .drive);
}

fn attackProbe(wind: State, target: rl.Vector3) bool {
    var o = Ogre.spawn(mathx.zero3, 0, 1, 0.4);
    o.enter(wind);
    o.windHold = 0;
    for (0..360) |_| {
        if (o.update(1.0 / 120.0, target, 200, .{}) != null) return true;
        if (o.state == .recover) break;
    }
    return false;
}

test "ogre swipe hits with the club and clears its pocket and targets above or below it" {
    try std.testing.expect(attackProbe(.swipewind, v3(0, 0, 3.2)));
    try std.testing.expect(attackProbe(.backwind, v3(0, 0, 3.2)));
    for ([_]rl.Vector3{ v3(0, 0, 0.35), v3(0, 0, 6), v3(0, 4, 3.2), v3(0, -4, 3.2) }) |target| {
        try std.testing.expect(!attackProbe(.swipewind, target));
        try std.testing.expect(!attackProbe(.backwind, target));
    }
}

test "the RETURN's hurt sector matches where the club actually goes (band + arc, measured)" {
    var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    o.debugBackswipe();
    var lowest: f32 = 99;
    var highest: f32 = -99;
    var minB: f32 = 999;
    var maxB: f32 = -999;
    var frames: u32 = 0;
    var fr: i32 = 0;
    while (fr < 60) : (fr += 1) {
        _ = o.update(1.0 / 60.0, v3(0, 0, 3.4), 60, .{});
        if (o.state != .backswipe) continue;
        frames += 1;
        const club = o.clubLowWorld();
        const rad = mathx.distXZ(o.pos, club);
        try std.testing.expect(rad >= SWIPE_INNER * o.scale and rad <= SWIPE_OUTER * o.scale);
        const bearing = mathx.degrees(mathx.wrapPi(mathx.headingXZ(mathx.dirXZ(o.pos, club)) - o.facing));
        minB = mathx.minF(minB, bearing);
        maxB = mathx.maxF(maxB, bearing);
        try std.testing.expect(@abs(mathx.wrapDeg(bearing - BACK_ARC_MID)) <= BACK_ARC * 0.5);
        lowest = mathx.minF(lowest, club.y);
        highest = mathx.maxF(highest, club.y);
    }
    try std.testing.expect(frames > 6);
    try std.testing.expect(maxB - minB > 100.0);
    try std.testing.expect(lowest < 1.5 and highest > 1.6);
}

test "THE TAIL IS NEVER SAFE, ONLY USUALLY SAFE: the swipe sometimes returns, and only in the band" {
    var chains: u32 = 0;
    var recovers: u32 = 0;
    var s: u32 = 0;
    while (s < 14) : (s += 1) {
        var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, @as(f32, @floatFromInt(s)) * 0.37 + 0.1);
        o.debugSwipe();
        var fr: i32 = 0;
        while (fr < 90) : (fr += 1) {
            _ = o.update(1.0 / 60.0, v3(0, 0, 3.2), 60, .{});
            if (o.state == .backwind or o.state == .backswipe) {
                chains += 1;
                break;
            }
            if (o.state == .recover) {
                recovers += 1;
                break;
            }
        }
    }
    try std.testing.expect(chains > 0);
    try std.testing.expect(recovers > 0);

    var s2: u32 = 0;
    while (s2 < 14) : (s2 += 1) {
        var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, @as(f32, @floatFromInt(s2)) * 0.37 + 0.1);
        o.debugSwipe();
        var fr: i32 = 0;
        while (fr < 90) : (fr += 1) {
            _ = o.update(1.0 / 60.0, v3(0, 0, 12.0), 60, .{});
            try std.testing.expect(o.state != .backwind and o.state != .backswipe);
            if (o.state == .recover) break;
        }
    }
}

test "higher poise: a single hero light does NOT flinch the ogre (only sustained pressure does)" {
    var vit = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX);
    try std.testing.expectEqual(combat.HitResult.none, vit.hit(heromod.ATK_LIGHT_HIT));
    _ = vit.hit(heromod.ATK_LIGHT_HIT);
    try std.testing.expectEqual(combat.HitResult.light, vit.hit(heromod.ATK_LIGHT_HIT));
}

test "ogre slam only bills the club's physical contact" {
    try std.testing.expect(attackProbe(.windup, v3(0, 0, 2)));
    for ([_]rl.Vector3{ v3(0, 0, -2), v3(0, 0, 8), v3(0, 4, 2), v3(0, -4, 2) }) |target| {
        var o = Ogre.spawn(mathx.zero3, 0, 1, 0.4);
        o.setSlam(1);
        o.pose();
        o.tryImpact(target, SLAM_HIT);
        try std.testing.expect(o.heroHit == null);
    }
}

test "NO ATTACK COMES OUT OF NOWHERE: every one of the giant's moves rears first" {
    try std.testing.expect(WINDUP_DUR >= foe.TELL_MIN);
    try std.testing.expect(SWIPE_WIND_DUR >= foe.TELL_MIN);
    try std.testing.expect(BACK_WIND_DUR >= foe.TELL_MIN);
    try std.testing.expect(DRIVE_WIND_DUR >= foe.TELL_MIN);
    try std.testing.expect(WINDUP_DUR > SWIPE_WIND_DUR * 2.0);
}

test "THE WINDOW IS AN INSTANT BEFORE THE HIT — the same instant for both moves" {
    try std.testing.expect(PARRY_LEAD > 0);
    try std.testing.expect(PARRY_LEAD < WINDUP_DUR * 0.15);
    try std.testing.expect(PARRY_LEAD < SWIPE_WIND_DUR * 0.4);

    var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    const HOLD = 0.4;
    for ([_]struct { wind: State, swing: State, windDur: f32, impact: f32 }{
        .{ .wind = .windup, .swing = .slam, .windDur = WINDUP_DUR + HOLD, .impact = SLAM_DUR * SLAM_IMPACT_K },
        .{ .wind = .swipewind, .swing = .swipe, .windDur = SWIPE_WIND_DUR, .impact = SWIPE_DUR * SWIPE_IMPACT_K },
        .{ .wind = .backwind, .swing = .backswipe, .windDur = BACK_WIND_DUR, .impact = BACK_DUR * BACK_IMPACT_K },
        .{ .wind = .drivewind, .swing = .drive, .windDur = DRIVE_WIND_DUR, .impact = DRIVE_DUR * DRIVE_IMPACT_K },
    }) |m| {
        const step = 1.0 / 600.0;
        var open: f32 = -1;
        var shut: f32 = -1;
        var elapsed: f32 = 0;
        o.enter(m.wind);
        o.t = 0;
        o.windHold = if (m.wind == .windup) HOLD else 0;
        while (elapsed <= m.windDur + m.impact) : (elapsed += step) {
            if (elapsed > m.windDur and o.state == m.wind) {
                o.enter(m.swing);
                o.t = elapsed - m.windDur;
            } else {
                o.t = if (o.state == m.wind) elapsed else elapsed - m.windDur;
            }
            if (o.parryable() != null) {
                if (open < 0) open = elapsed;
                shut = elapsed;
            }
        }
        try std.testing.expect(open > 0);
        try std.testing.expectApproxEqAbs(m.windDur + m.impact, shut, 2.0 * step);
        try std.testing.expectApproxEqAbs(PARRY_LEAD, shut - open, 3.0 * step);
    }
    o.enter(.recover);
    o.t = 0;
    try std.testing.expect(o.parryable() == null);
}

test "ogre stagger returns the spring-driven posture to carry before it ends" {
    var o = Ogre.spawn(mathx.zero3, 0, 1, 0.4);
    o.debugSlam();
    for (0..78) |_| _ = o.update(1.0 / 60.0, v3(0, 0, 2), 200, .{});
    try std.testing.expect(@abs(o.clubShoulder - CARRY_SH) > 100);
    o.stagger(false);
    for (0..24) |_| _ = o.update(1.0 / 60.0, v3(0, 0, 2), 200, .{});
    try std.testing.expectApproxEqAbs(CARRY_SH, o.clubShoulder, 0.1);
    try std.testing.expectApproxEqAbs(CARRY_EL, o.clubElbow, 0.1);
    try std.testing.expectApproxEqAbs(HUNCH, o.bodyLean, 0.1);
    try std.testing.expectApproxEqAbs(CARRY_TILT, o.clubTilt, 0.1);
    try std.testing.expectApproxEqAbs(@as(f32, 0), o.twist, 0.1);
    try std.testing.expectApproxEqAbs(@as(f32, 0), o.legBrace, 0.01);
}

test "A CAUGHT SLAM NEVER LANDS, and the second catch is the punish window" {
    var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    const hero = v3(0, 0, 2.0);
    o.enter(.slam);
    o.t = SLAM_DUR * SLAM_IMPACT_K - PARRY_LEAD * 0.5;
    o.parry = .{ .live = true, .at = hero, .facing = 0 };
    o.takeParry();
    try std.testing.expect(!o.parried and o.state == .slam);
    o.parry = .{ .live = true, .at = hero, .facing = std.math.pi };
    o.takeParry();
    try std.testing.expect(!o.parried and o.parry.pending != null);
    for (0..20) |_| {
        try std.testing.expect(o.update(1.0 / 60.0, hero, 60, .{}) == null);
        if (o.parried) break;
    }
    try std.testing.expect(o.parried);
    try std.testing.expectEqual(State.stunlight, o.state);
    try std.testing.expect(o.slamCd > 0);
    o.parry = .{};
    var t: f32 = 0;
    while (t < combat.FOE_LIGHT_STUN_DUR - 1.0 / 60.0) : (t += 1.0 / 60.0) {
        try std.testing.expect(o.update(1.0 / 60.0, hero, 60.0, .{}) == null);
    }
    o.enter(.swipe);
    o.t = SWIPE_DUR * SWIPE_IMPACT_K - PARRY_LEAD * 0.5;
    o.parried = false;
    o.parry = .{ .live = true, .at = hero, .facing = std.math.pi };
    o.takeParry();
    for (0..20) |_| {
        try std.testing.expect(o.update(1.0 / 60.0, hero, 60, .{}) == null);
        if (o.parried) break;
    }
    try std.testing.expect(o.parried);
    try std.testing.expectEqual(State.stunheavy, o.state);
    try std.testing.expect(combat.FOE_HEAVY_STUN_DUR > combat.FOE_LIGHT_STUN_DUR);
}

test "the Cyclops blinks around the eye and the skull settles above the sinking floor" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1, wf.FOE_SCALE_HI }) |scale| {
        var o = Ogre.spawn(v3(2, -1, 3), 0.76, scale, 0);
        for ([_]f32{ 0, std.math.pi / 2.0 / 1.39 }, 0..) |t, i| {
            o.elapsed = t;
            o.pose();
            const local = mul(o.xf[LID], rl.math.matrixInvert(o.xf[SKULL]));
            try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(local, mathx.zero3), EYE_CENTER)) < 0.0001);
            const rim = foe.markOn(local, v3(0, 0, 0.052 * H));
            try std.testing.expect(if (i == 0) rim.y > EYE_CENTER.y + 0.025 * H else rim.y < EYE_CENTER.y - 0.041 * H);
        }
        o.debugKill();
        for (0..81) |i| {
            o.t = @as(f32, @floatFromInt(i)) / 64 * DEATH_DUR;
            o.fade = mathx.smoothstep(DEATH_DUR, DEATH_DUR * 1.25, o.t);
            o.pose();
            const floor = o.pos.y + foe.rigSink(0.95, o.scale, o.fade);
            try std.testing.expect(skullBottom(o.xf[SKULL]) >= floor - 0.0001);
        }
    }
}

test "HE FALLS, HE IS NOT LOWERED — the topple accelerates, overshoots flat, and the ground answers" {
    var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.2);
    o.debugKill();
    const skullAt = struct {
        fn y(og: *Ogre, du: f32) f32 {
            og.t = du * DEATH_DUR;
            og.pose();
            return foe.markOn(og.xf[SKULL], mathx.zero3).y;
        }
    }.y;
    const drop1 = skullAt(&o, 0.22) - skullAt(&o, 0.42);
    const drop2 = skullAt(&o, 0.42) - skullAt(&o, DEATH_LAND);
    std.debug.print("\n  ogre death: skull drops {d:.2} m then {d:.2} m — the fall accelerates\n", .{ drop1, drop2 });
    try std.testing.expect(drop2 > drop1 * 2.0);
    try std.testing.expect(skullAt(&o, 0.72) < skullAt(&o, 0.88));

    var g = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.2);
    g.debugKill();
    const dt: f32 = 1.0 / 60.0;
    var burst: usize = 0;
    var t: f32 = 0;
    while (t < DEATH_DUR) : (t += dt) {
        const before = g.fxHead;
        _ = g.update(dt, mathx.ground(0, 9), 500.0, .{});
        const emitted = (g.fxHead + FX_MAX - before) % FX_MAX;
        if (t < DEATH_DUR * DEATH_LAND and t + dt >= DEATH_DUR * DEATH_LAND) burst = emitted;
    }
    std.debug.print("  ogre death: the landing frame threw {d} dust\n", .{burst});
    try std.testing.expect(burst >= 15);
}

test "THE WOUND OPENS: five frames on, a giant's blood is a spray across the throw and not one blob" {
    var pool = [_]Particle{.{}} ** FX_MAX;
    const at = v3(0, 1.6, 0);
    const dir = v3(1, 0, 0);
    for ([_]struct { name: []const u8, n: i32, spd: f32 }{
        .{ .name = "light", .n = BLOOD_LIGHT, .spd = BLOOD_SPD_LIGHT },
        .{ .name = "heavy", .n = BLOOD_HEAVY, .spd = BLOOD_SPD_HEAVY },
    }) |b| {
        const m = foe.measureSpray(&pool, BLOOD_SPRAY, at, dir, b.n, b.spd, 1.0, 0xB10D, 5.0 / 60.0, 0);
        std.debug.print("\n  ogre {s}: {d} motes, opens {d:.2} m across the throw, reaches {d:.2} m, {d} stains, all down by {d:.2} s\n", .{ b.name, m.motes, m.open, m.reach, m.splats, m.sink });
        try std.testing.expect(m.open > 0.50);
        try std.testing.expect(m.splats * 2 >= m.motes);
    }
}

test "AN ARROW TO THE HEAD FLINCHES HIM WHERE ONE TO THE CHEST DOES NOT — same wound, twice the poise; a quick shot flinches nowhere" {
    var head = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    head.tryHit(foe.shaftThrough(head.headWorld(), heromod.BOW_AIMED_HIT));
    try std.testing.expectEqual(@as(u32, 1), head.hits);
    try std.testing.expect(head.staggered());

    var chest = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    chest.tryHit(foe.shaftThrough(chest.lockPoint(), heromod.BOW_AIMED_HIT));
    try std.testing.expectEqual(@as(u32, 1), chest.hits);
    try std.testing.expect(!chest.staggered());
    try std.testing.expectApproxEqAbs(head.vit.hp, chest.vit.hp, 1e-4);
    const pour = POISE_MAX - chest.vit.poise;
    std.debug.print("\n  ogre: an aimed arrow pours {d:.1} poise into the chest, {d:.1} into the head, against a pool of {d:.0}\n", .{ pour, pour * HEAD_POISE_K, POISE_MAX });
    try std.testing.expect(pour < POISE_MAX and pour * HEAD_POISE_K >= POISE_MAX);

    var quick = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    quick.tryHit(foe.shaftThrough(quick.headWorld(), heromod.BOW_QUICK_HIT));
    try std.testing.expectEqual(@as(u32, 1), quick.hits);
    try std.testing.expect(!quick.staggered());
}

test "THE HEAD IS A PART, NOT THE BODY — it rides the skull over the chest mark, and its sphere never reaches that mark" {
    var o = Ogre.spawn(mathx.ground(0, 0), 0, 1.0, 0.4);
    var gap: f32 = 1e9;
    var over: f32 = 1e9;
    var k: i32 = 0;
    while (k < 300) : (k += 1) {
        _ = o.update(1.0 / 60.0, v3(0, 0, 15), 60, .{});
        const h = o.headWorld();
        gap = @min(gap, mathx.lenV(mathx.subV(h, o.lockPoint())));
        over = @min(over, h.y - o.lockPoint().y);
        try std.testing.expect(h.y <= o.topWorld().y + HEAD_R * o.scale);
    }
    std.debug.print("\n  ogre head: sphere r {d:.2} m, {d:.2} m over the chest mark at the least, never nearer it than {d:.2} m\n", .{ HEAD_R * o.scale, over, gap });
    try std.testing.expect(over > 0);
    try std.testing.expect(gap > HEAD_R * o.scale);
    try std.testing.expectEqual(@as(u8, 2), o.lockParts());
    try std.testing.expectEqual(o.headWorld(), o.lockPointAt(1));
    try std.testing.expectEqual(o.lockPoint(), o.lockPointAt(0));
}

test "ogre contact remains physical across sizes frame rates and interruption" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1, 1.8 }) |size| {
            for ([_]State{ .windup, .swipewind, .backwind, .drivewind }) |wind| {
                var o = Ogre.spawn(v3(0, 2, 0), 0, size, 0.4);
                o.enter(wind);
                o.windHold = 0;
                const range: f32 = switch (wind) { .windup => 1.8 * size, .drivewind => DRIVE_MAX, else => 2.8 * size + 0.3 };
                const target = v3(0, 2, range);
                for (0..480) |_| {
                    if (o.update(1 / hz, target, 200, .{}) != null) try std.testing.expect(o.clubReaches(target));
                    try std.testing.expect(!o.clubReaches(v3(0, 12, range)));
                    if (o.state == .recover) break;
                }
                o.debugSlam();
                for (0..18) |_| _ = o.update(1 / hz, target, 200, .{});
                const before = o.clubSeg();
                o.stagger(true);
                _ = o.update(0, target, 200, .{});
                for (before, o.clubSeg()) |a, b| {
                    const gap = mathx.lenV(mathx.subV(a, b));
                    if (gap >= 0.001) std.debug.print("ogre interrupt Hz {d} size {d} wind {s} gap {d:.6} before {d:.3},{d:.3},{d:.3} after {d:.3},{d:.3},{d:.3}\n", .{ hz, size, @tagName(wind), gap, a.x, a.y, a.z, b.x, b.y, b.z });
                    try std.testing.expect(gap < 0.001);
                }
            }
        }
    }
}

test "ogre heavy stagger keeps its soles above the ground" {
    for ([_]f32{ 0.5, 1, 1.8 }) |size| {
        var o = Ogre.spawn(v3(0, 2, 0), 0, size, 0.4);
        o.stagger(true);
        for (0..144) |_| {
            _ = o.update(1.0 / 60.0, v3(0, 2, 90), 200, .{});
            for ([_]usize{ TOEL, TOER }) |toe| {
                const at = foe.markOn(o.xf[toe], v3(0, -0.002 * H, 0.082 * H));
                try std.testing.expect(at.y - 0.024 * H * o.scale >= o.pos.y - 0.001);
            }
            for (solePatches) |sole| {
                for ([_]f32{ -sole.halfW, sole.halfW }) |x| {
                    for ([_]f32{ -sole.heel, sole.toe }) |z| {
                        const at = foe.markOn(o.xf[sole.bone], v3(x, -sole.drop, z));
                        if (at.y < o.pos.y - 0.01) std.debug.print("ogre sole size {d} t {d:.3} depth {d:.3}\n", .{ size, o.t, o.pos.y - at.y });
                        try std.testing.expect(at.y >= o.pos.y - 0.01);
                    }
                }
            }
        }
    }
}

test "ogre drive covers the same ground and reaches its choice band at every frame rate" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        var o = Ogre.spawn(mathx.zero3, 0, 1, 0.4);
        o.debugDrive();
        var hit = false;
        for (0..400) |_| {
            if (o.update(1 / hz, v3(0, 0, DRIVE_MAX), 200, .{}) != null) hit = true;
            if (o.state == .recover) break;
        }
        try std.testing.expect(hit);
        try std.testing.expectApproxEqAbs(DRIVE_SPEED * DRIVE_DUR * DRIVE_IMPACT_K, o.pos.z, 0.002);
    }
}
