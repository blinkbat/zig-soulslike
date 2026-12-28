const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");
const caves = @import("../world/caves.zig");
const sfx = @import("../core/audio.zig");
const heromod = @import("../play/hero.zig");
const anim = @import("../core/anim.zig");

const v3 = mathx.v3;
const rgba = mathx.rgba;
const Builder = gfx.Builder;

const rx = mathx.rx;
const ry = mathx.ry;
const rz = mathx.rz;
const tr = mathx.tr;
const scaleM = mathx.scaleM;
const mul = mathx.mul;
const mul3 = mathx.mul3;

const place = mathx.placeAt;


const CHITIN = rgba(19, 20, 22, 255);
const CHITIN_DK = rgba(11, 12, 14, 255);
const CHITIN_LT = rgba(30, 31, 33, 255);
const ABDO = rgba(22, 23, 24, 255);
const MARK = rgba(78, 58, 22, 255);
const CLAW_H = rgba(74, 74, 66, 255);
const CLAW_EDGE = rgba(110, 112, 104, 255);
const EYE = rgba(226, 108, 40, 92);
const EYE_HOT = rgba(255, 58, 30, 58);
const VENOM = rgba(42, 104, 18, 235);
const VENOM_DARK = rgba(20, 52, 10, 200);
const VENOM_VAPOUR = rgba(96, 148, 62, 60);
const VENOM_DK = rgba(26, 62, 12, 255);
const SAC_MEM = rgba(67, 93, 62, 220);
const SAC_EGG = rgba(48, 70, 38, 255);
const SAC_VEIN = rgba(26, 22, 16, 255);
const GORE = rgba(46, 9, 7, 235);
const GORE_SPRAY = foe.Spray{
    .fanLo = 0.5,  .fanHi = 3.0,
    .upLo = 0.7,   .upHi = 3.0,
    .lifeLo = 0.42, .lifeHi = 0.78,
    .rLo = 0.025,  .rHi = 0.05,
    .r1 = 0.008,   .col = GORE, .grav = foe.BLOOD_GRAV,
    .col1 = rgba(22, 4, 3, 225), .stretch = foe.BLOOD_STRETCH, .splat = 3.2, .drag = foe.BLOOD_DRAG,
};
const GORE_LIGHT = 8;
const GORE_HEAVY = 16;
const GORE_DEATH = 12;
const GORE_SPD_LIGHT = 4.2;
const GORE_SPD_HEAVY = 5.8;
const GORE_SPD_DEATH = 5.0;
comptime {
    std.debug.assert(SPIDER_PARTS >= 21 + foe.hitParts(GORE_HEAVY) + foe.hitParts(GORE_DEATH) + foe.WOUND_PARTS);
    std.debug.assert(SAC_PARTS >= 14 + foe.WOUND_PARTS);
}

const B_CHITIN = rgba(42, 52, 54, 255);
const B_CHITIN_DK = rgba(24, 30, 32, 255);
const B_CHITIN_LT = rgba(58, 70, 70, 255);
const B_ABDO = rgba(50, 62, 52, 255);

const FANG_L = 22;
const FANG_R = 23;
const NP = 24;
const CEPHALO = 0;
const ABDOMEN = 1;
const ARM_L = 2;
const ARM_R = 3;
const BLADE_L = 4;
const BLADE_R = 5;
const FEMUR_0 = 6;
const TIBIA_0 = 14;
const NLEG = 4;

const BODY_Y = 0.52;
const P_PEDICEL = v3(0, BODY_Y + 0.12, -0.28);
const P_SHOULDER = v3(0.23, BODY_Y + 0.15, 0.34);
const P_WRIST = v3(0.26, 0.00, 0.62);
const HIP_X = 0.32;
const HIP_Z0 = 0.30;
const HIP_DZ = 0.23;

const FEMUR_OUT = 0.54;
const FEMUR_UP = 0.36;
const TIBIA_OUT = 0.40;
const TIBIA_DOWN = 0.94;

const HURT_R = 0.52;
const BODY_R = 0.62;
const BODY_CY = 0.56;
const LOCK_AT = v3(0, BODY_Y, 0.10);

const LEG_PHASE = [NLEG]f32{ 0.0, 0.5, 0.0, 0.5 };
const STEP_SWING = 26.0;
const STEP_LIFT = 20.0;
const KNEE_REST = 96.0;
const CURL_FEMUR = 70.0;
const CURL_KNEE = -95.0;
const IDLE_BOB = 0.028;

const TURN_RATE = 2.4;
const TURN_RATE_B = 7.0;

const M_SCALE = 1.55;
const M_HP = 150.0;
const M_POISE = 34.0;
const M_STANCE = 58.0;
const M_SPEED = heromod.WALK_SPEED_BANK * 0.52;
const M_AGGRO = 22.0;
const M_SPIT_MIN = 4.6;
const M_SPIT_MAX = 19.0;
const M_BITE_R = 2.3;
/// How many of her own bite bands clear of him she lays at.
const M_LAY_CLEAR = 1.6;
const M_GUARD_R = 7.5;

const SPIT_WINDUP = 1.05;
const SPIT_THROW = 0.16;
const SPIT_RECOVER = 0.52;
const SPIT_CD = 2.4;
const BITE_WINDUP = 0.52;
const BITE_SNAP = 0.13;
const BITE_RECOVER = 0.50;
const BITE_CD = 1.1;
const LAY_DUR = 1.75;
const LAY_DROP = 0.72;
const LAY_CD = 6.5;
const LAY_BACK = 0.95; // how far behind the seat the sac lands (pre-scale)

pub const MAX_SACS: usize = 3;
pub const PER_SAC: usize = 1;

const RESISTS = combat.resists(.{ .fire = -25, .cold = 35, .chaos = combat.RES_CAP });
pub const M_SPIT_HIT = combat.Hit{ .dmg = 2, .poise = 5 };
pub const M_SPIT_BUILD: f32 = 36.0;
pub const M_BITE_HIT = combat.Hit{ .dmg = 26, .poise = 22, .stance = 7 };
const PARRY_LEAD = foe.PARRY_LEAD;
pub const SPIT_SPEED: f32 = 15.0;


pub const ACID_R: f32 = 1.55;
const ACID_SPREAD: f32 = 0.22;
pub const ACID_LIFE: f32 = 7.5;
const ACID_THIN: f32 = 2.0;
pub const ACID_BUILD: f32 = 40.0;
const POOL_CAP: usize = 12;

const B_SCALE = 0.72;
const B_STAND = 1.22;
const B_HP = 18.0;
const B_POISE = 1.0;
const B_STANCE = 6.0;
const B_SPEED = heromod.RUN_SPEED_BANK * 0.95;
const B_AGGRO = 16.0;
const B_HOME_R = 1.8;
const B_BITE_R = 1.05;
const B_LEAP_MIN = 2.4;
const B_LEAP_MAX = 5.4;
/// Its rear-and-claws-wide tell — it was 0.20 s, which with a 0.09 s snap behind it is 17 frames from standing to bitten. Still the quickest thing in the game, but now over `foe.TELL_MIN`.
const B_BITE_WINDUP = 0.34;
const B_BITE_SNAP = 0.09;
const B_BITE_RECOVER = 0.26;
const B_BITE_CD = 0.75;
const B_LEAP_COIL = 0.30;
const B_LEAP_FLIGHT = 0.30;
const B_LEAP_LAND = 0.13;
const B_LEAP_APEX = 0.92;
const B_LEAP_CD = 1.9;
const B_LEAP_IMPACT_R = 1.25;
const B_LEAP_FRONT_DOT = 0.20;

/// The three reaches above are WORLD metres at each role's shipped scale — what `classifyMother`/`classifyBroodling` measure a raw `distXZ` against. A HURT BOX is the creature's OWN metres (`foe.hurtReach`), so it is those divided back out by the role's own stature.
const M_BITE_OWN = M_BITE_R / M_SCALE;
const B_BITE_OWN = B_BITE_R / B_SCALE;
/// cos 72 deg: the jaws' own half-cone, wide for a thing that turns as she winds but not the whole circle.
const BITE_FRONT_DOT: f32 = 0.30;
const B_LEAP_IMPACT_OWN = B_LEAP_IMPACT_R / B_SCALE;

pub const B_BITE_HIT = combat.Hit{ .dmg = 3, .poise = 4 };
pub const B_LEAP_HIT = combat.Hit{ .dmg = 5, .poise = 8 };

const FLASH_DUR = foe.FLASH_DUR;
const SHOVE_DECAY = 7.5;
const DEATH_DUR = 1.05;
const DISS_DUR = 0.9;
const DISSOLVE = foe.Dissolve{ .rate = 34.0, .spread = 0.60, .rise = 0.40 };

pub const M_SOULS: u32 = 240;
pub const B_SOULS: u32 = 25;
pub const SAC_SOULS: u32 = 8;

const SAC_HP = 18.0;
const SAC_R = 0.44;
const SAC_CENTER = v3(0, SAC_R * 0.94, 0);
const SAC_RADII = v3(SAC_R, SAC_R * 0.92, SAC_R * 0.94);
pub const SAC_HATCH = 11.5;
const SAC_BURST_DUR = 0.55;
const SAC_PULSE_HZ = 1.6;
const SAC_UNFLINCHING: f32 = 1e9;
const SAC_RESISTS = combat.resists(.{ .fire = -70, .chaos = 75 });

/// Each is arithmetic over its OWN worst frame (the ring law). SPIDER: a killing heavy blow while dragging — the heavy spray (24), the death spray (18) and the wound, on the ~21 `emitDrag` leaves resident (26/s at a 0.8 s life).
const SPIDER_PARTS = 68;
/// SAC: its one burst (`burstFx`, 14) plus `foe.wounded`'s 3.
const SAC_PARTS = 20;
/// POOL: nothing but its own rise, 30/s at its strongest against a 0.75 s life.
const POOL_RATE: f32 = 26.0;
const POOL_FLOOR: f32 = 4.0;
const POOL_LIFE_MAX: f32 = 0.75;
const POOL_PARTS = 26;
comptime {
    std.debug.assert(@as(f32, POOL_PARTS) >= (POOL_RATE + POOL_FLOOR) * POOL_LIFE_MAX +
        @as(f32, @floatFromInt(foe.emitCap(POOL_RATE + POOL_FLOOR))));
}
const Particle = foe.Particle;
const DUST = foe.DUST;
const MOTE = foe.MOTE;


pub const Role = enum { mother, broodling };

const ROLE_KIND = [_]wf.FoeKind{ .brood_mother, .broodling };
comptime {
    if (ROLE_KIND.len != @typeInfo(Role).@"enum".fields.len) @compileError("brood: a Role with no foe kind");
    for (ROLE_KIND, 0..) |k, i| {
        if (@intFromEnum(k) != @intFromEnum(wf.FoeKind.brood_mother) + i) {
            @compileError("brood: wf.FoeKind." ++ @tagName(k) ++ " is not in the brood's contiguous run");
        }
    }
}

pub fn roleOf(k: wf.FoeKind) ?Role {
    return foe.roleInRun(Role, .brood_mother, k);
}
pub fn kindOf(r: Role) wf.FoeKind {
    return foe.kindInRun(Role, .brood_mother, r);
}

const Spec = struct {
    scale: f32,
    hp: f32,
    poise: f32,
    stance: f32,
    speed: f32,
    aggro: f32,
    turn: f32,
    souls: u32,
};

pub const AGGRO_R = blk: {
    var w: f32 = 0;
    for (@typeInfo(Role).@"enum".fields) |f| w = @max(w, spec(@enumFromInt(f.value)).aggro);
    break :blk w;
};

fn spec(r: Role) Spec {
    return switch (r) {
        .mother => .{ .scale = M_SCALE, .hp = M_HP, .poise = M_POISE, .stance = M_STANCE, .speed = M_SPEED, .aggro = M_AGGRO, .turn = TURN_RATE, .souls = M_SOULS },
        .broodling => .{ .scale = B_SCALE, .hp = B_HP, .poise = B_POISE, .stance = B_STANCE, .speed = B_SPEED, .aggro = B_AGGRO, .turn = TURN_RATE_B, .souls = B_SOULS },
    };
}


const MChoice = enum { hold, close, spit, bite, lay, shirk };
fn classifyMother(dist: f32, scale: f32, tether: f32, spitReady: bool, biteReady: bool, layWanted: bool, shy: bool) MChoice {
    const bite = foe.triggerBand(M_BITE_R, M_SCALE, scale);
    if (dist > M_AGGRO) return .hold;
    if (dist <= bite) return if (biteReady) .bite else .hold;
    if (shy) return if (spitReady and dist >= M_SPIT_MIN) .spit else .shirk;
    // Well clear of her OWN bite, so the gate is that band and not the authored metre: past a map `scale=` of
    // 1.79 the raw 3.68 m sat INSIDE the band, and `.lay` then took every stand outside it and starved the spit.
    if (layWanted and dist > bite * M_LAY_CLEAR) return .lay;
    if (dist <= M_SPIT_MAX and dist >= M_SPIT_MIN) return if (spitReady) .spit else .hold;
    if (dist < M_SPIT_MIN) return .close;
    if (tether >= M_GUARD_R) return .hold;
    return .close;
}

const BChoice = enum { idle, chase, leap, bite, shirk };
fn classifyBroodling(dist: f32, scale: f32, leapReady: bool, biteReady: bool, shy: bool) BChoice {
    if (dist > B_AGGRO) return .idle;
    if (dist <= foe.triggerBand(B_BITE_R, B_SCALE, scale)) return if (biteReady) .bite else .idle;
    if (shy) return .shirk;
    if (leapReady and dist >= B_LEAP_MIN and dist <= B_LEAP_MAX) return .leap;
    return .chase;
}

const State = enum { idle, walk, windup, strike, recover, lay, leap, stunlight, stunheavy, dead };


const Skin = struct {
    chitin: rl.Color,
    dark: rl.Color,
    light: rl.Color,
    abdo: rl.Color,
    mark: rl.Color,
    abdoR: f32,
    clawLen: f32,
    legR: f32,
    legScale: f32,
    abdoDrop: f32,
    armLift: f32,
    stride: f32,
    marks: bool,
    matron: bool,
    fur: bool,
    seed: u64,
};

const MOTHER_SKIN = Skin{ .chitin = CHITIN, .dark = CHITIN_DK, .light = CHITIN_LT, .abdo = ABDO, .mark = MARK, .abdoR = 0.60, .clawLen = 0.62, .legR = 0.070, .legScale = 0.68, .abdoDrop = 0.26, .armLift = 6.0, .stride = 0.72, .marks = true, .matron = true, .fur = true, .seed = 20719 };
const BROOD_SKIN = Skin{ .chitin = B_CHITIN, .dark = B_CHITIN_DK, .light = B_CHITIN_LT, .abdo = B_ABDO, .mark = B_CHITIN_LT, .abdoR = 0.34, .clawLen = 0.40, .legR = 0.095, .legScale = B_STAND, .abdoDrop = 0.0, .armLift = 24.0, .stride = 1.55, .marks = false, .matron = false, .fur = true, .seed = 51413 };

fn skinOf(r: Role) Skin {
    return switch (r) {
        .mother => MOTHER_SKIN,
        .broodling => BROOD_SKIN,
    };
}

const FOOT_CLEAR = 0.07;
const DRAG_CLEAR = 0.03;
fn hipHeight(sk: Skin) f32 {
    return (TIBIA_DOWN - FEMUR_UP) * sk.legScale + FOOT_CLEAR;
}
fn rideDropSkin(sk: Skin) f32 {
    return (P_SHOULDER.y - 0.02) - hipHeight(sk);
}
fn rideDrop(r: Role) f32 {
    return rideDropSkin(skinOf(r));
}
fn deadRest(sk: Skin) f32 {
    const crown: f32 = if (sk.matron) 1.05 else 1.02;
    return rideDropSkin(sk) - (2.0 * BODY_Y - crown);
}

fn abdoHalfY(sk: Skin) f32 {
    return sk.abdoR * (if (sk.matron) @as(f32, 0.96) else 0.86);
}
fn abdoCentreY(sk: Skin) f32 {
    if (!sk.matron) return -0.02;
    return abdoHalfY(sk) + DRAG_CLEAR - (P_PEDICEL.y - rideDropSkin(sk));
}

const FLAIL_HZ = 2.3;
const FLAIL_SPREAD = 15.0;
const FLAIL_LIFT = 11.0;

pub const Model = struct {
    mesh: [ROLE_KIND.len][NP]rl.Mesh,
    eyes: [ROLE_KIND.len][2]rl.Mesh,
    sac: rl.Mesh,
    clutch: rl.Mesh,
    wreck: rl.Mesh,
    pool: rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "brood");
        var m = Model{
            .mesh = undefined,
            .eyes = undefined,
            .sac = sacMesh(false),
            .clutch = clutchMesh(),
            .wreck = sacMesh(true),
            .pool = poolMesh(),
            .mat = mat,
        };
        for (0..ROLE_KIND.len) |i| {
            const sk = skinOf(@enumFromInt(i));
            m.mesh[i] = buildMeshes(sk);
            m.eyes[i] = [2]rl.Mesh{ eyeMesh(sk, EYE), eyeMesh(sk, EYE_HOT) };
        }
        return m;
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, role: Role, xf: *const [NP]rl.Matrix, hot: bool) void {
        const ri = @intFromEnum(role);
        for (0..NP) |i| rl.drawMesh(self.mesh[ri][i], self.mat, xf[i]);
        rl.drawMesh(self.eyes[ri][@intFromBool(hot)], self.mat, xf[CEPHALO]);
    }
};

fn buildMeshes(sk: Skin) [NP]rl.Mesh {
    var mesh: [NP]rl.Mesh = undefined;
    mesh[CEPHALO] = cephaloMesh(sk);
    mesh[FANG_L] = fangMesh(sk, 0);
    mesh[FANG_R] = fangMesh(sk, 1);
    mesh[ABDOMEN] = abdomenMesh(sk);
    mesh[ARM_L] = armMesh(sk, 1.0);
    mesh[ARM_R] = armMesh(sk, -1.0);
    mesh[BLADE_L] = bladeMesh(sk, 1.0);
    mesh[BLADE_R] = bladeMesh(sk, -1.0);
    for (0..NLEG) |i| {
        mesh[FEMUR_0 + i] = femurMesh(sk, 1.0, i);
        mesh[FEMUR_0 + NLEG + i] = femurMesh(sk, -1.0, i);
        mesh[TIBIA_0 + i] = tibiaMesh(sk, 1.0, i);
        mesh[TIBIA_0 + NLEG + i] = tibiaMesh(sk, -1.0, i);
    }
    return mesh;
}

fn furOver(b: *Builder, rng: *mathx.Rng, c: rl.Vector3, r: rl.Vector3, n: u32, len: f32, col: rl.Color) void {
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const a = rng.angle();
        const e = rng.range(-1.0, 1.0);
        const s = @sqrt(mathx.maxF(0, 1.0 - e * e));
        const d = v3(mathx.cosf(a) * s, e, mathx.sinf(a) * s);
        const p = v3(c.x + d.x * r.x, c.y + d.y * r.y, c.z + d.z * r.z);
        const l = len * rng.range(0.55, 1.45);
        b.addCapsule(
            v3(p.x - d.x * l * 0.3, p.y - d.y * l * 0.3, p.z - d.z * l * 0.3),
            v3(p.x + d.x * l + rng.signed() * l * 0.4, p.y + d.y * l + rng.range(-0.1, 0.5) * l, p.z + d.z * l + rng.signed() * l * 0.4),
            rng.range(0.010, 0.019),
            0.002,
            4,
            col,
        );
    }
}

const M_HEAD_CENTER = v3(0, BODY_Y + 0.10, 0.46);
const M_HEAD_RADII = v3(0.44, 0.42, 0.42);

/// A pure function of `MOTHER_SKIN.seed`, solved ONCE: `pose` walked it per frame per mother, rebuilding a PRNG and 12 draws to get the same table back.
const FANG_PATHS = [2][2][4]rl.Vector3{
    .{ fangPath(true, 1), fangPath(true, -1) },
    .{ fangPath(false, 1), fangPath(false, -1) },
};

fn fangPath(matron: bool, side: f32) [4]rl.Vector3 {
    return if (matron) .{
        v3(side * 0.17, BODY_Y - 0.105, 0.74),
        v3(side * 0.205, BODY_Y - 0.152, 0.832),
        v3(side * 0.175, BODY_Y - 0.224, 0.889),
        v3(side * 0.096, BODY_Y - 0.262, 0.860),
    } else .{
        v3(side * 0.105, BODY_Y - 0.126, 0.563),
        v3(side * 0.135, BODY_Y - 0.175, 0.644),
        v3(side * 0.127, BODY_Y - 0.245, 0.675),
        v3(side * 0.061, BODY_Y - 0.293, 0.64),
    };
}

fn fangMesh(sk: Skin, hand: usize) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    const path = FANG_PATHS[@intFromBool(!sk.matron)][hand];
    const r: f32 = if (sk.matron) 0.073 else 0.052;
    b.addCapsule(path[0], path[1], r, r * 0.91, 11, sk.light);
    b.addCapsule(path[1], path[2], r * 0.92, r * 0.56, 10, sk.chitin);
    b.addCapsule(path[2], path[3], r * 0.56, 0.007, 9, CLAW_EDGE);
    return b.toMesh();
}

fn fangPose(path: [4]rl.Vector3, side: f32, open: f32) rl.Matrix {
    const p = path[0];
    return mul3(tr(-p.x, -p.y, -p.z), mul(rx(-17 * open), ry(side * 24 * open)), tr(p.x, p.y, p.z));
}

fn shellBottom(xf: rl.Matrix, center: rl.Vector3, radii: rl.Vector3) f32 {
    return foe.markOn(xf, center).y - foe.hullHalfY(xf, radii);
}
fn cephaloMesh(sk: Skin) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    var rng = mathx.Rng.init(sk.seed);
    if (sk.matron) {
        const hz = 0.46;
        b.addBlob(M_HEAD_CENTER, M_HEAD_RADII, 11, 18, sk.chitin);
        b.addBlob(v3(0, BODY_Y - 0.02, hz - 0.30), v3(0.34, 0.28, 0.28), 8, 11, sk.dark);
        b.addBlob(v3(0, BODY_Y - 0.06, 0.02), v3(0.34, 0.24, 0.34), 8, 11, sk.dark);
        if (sk.fur) {
            furOver(&b, &rng, v3(0, BODY_Y + 0.10, hz), v3(0.44, 0.42, 0.42), 22, 0.026, sk.dark);
            furOver(&b, &rng, v3(0, BODY_Y - 0.06, 0.02), v3(0.34, 0.24, 0.34), 14, 0.024, sk.dark);
        }
        return b.toMesh();
    }
    b.addBlob(v3(0, BODY_Y + 0.02, 0.02), v3(0.44, 0.26, 0.50), 9, 14, sk.chitin);
    b.addBlob(v3(0, BODY_Y - 0.10, 0.06), v3(0.38, 0.16, 0.42), 7, 12, sk.dark);
    b.addBlob(v3(0, BODY_Y + 0.02, 0.40), v3(0.30, 0.20, 0.22), 7, 12, sk.chitin);
    b.addBlob(v3(0, BODY_Y - 0.12, 0.44), v3(0.24, 0.15, 0.20), 6, 10, sk.dark);
    b.addBlob(v3(0, BODY_Y + 0.20, 0.02), v3(0.09, 0.05, 0.40), 6, 8, sk.light);
    var i: u32 = 0;
    while (i < 9) : (i += 1) {
        const a = rng.angle();
        const rr = rng.range(0.16, 0.36);
        b.addBlob(
            v3(mathx.cosf(a) * rr, BODY_Y + rng.range(0.10, 0.20), 0.02 + mathx.sinf(a) * rr * 1.1),
            v3(rng.range(0.05, 0.09), rng.range(0.015, 0.03), rng.range(0.05, 0.09)),
            5,
            8,
            if (rng.float() < 0.5) sk.dark else sk.light,
        );
    }
    if (sk.fur) furOver(&b, &rng, v3(0, BODY_Y + 0.02, 0.02), v3(0.44, 0.26, 0.50), 12, 0.022, sk.dark);
    return b.toMesh();
}

fn eyeMesh(sk: Skin, col: rl.Color) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    const center = if (sk.matron) M_HEAD_CENTER else v3(0, BODY_Y + 0.02, 0.40);
    const axes = if (sk.matron) M_HEAD_RADII else v3(0.30, 0.20, 0.22);
    const row = [_][3]f32{
        .{ 0.226, 0.17, 0.191 }, .{ 0.60, 0.32, 0.118 },
        .{ 0.34, 0.58, 0.090 }, .{ 0.77, 0.04, 0.081 },
    };
    var rng = mathx.Rng.init(sk.seed +% 313);
    for ([_]f32{ -1, 1 }) |sgn| {
        for (row) |e| {
            const x = sgn * e[0];
            const y = e[1] + rng.range(-0.025, 0.025);
            const z = @sqrt(1 - x * x - y * y);
            const r = axes.x * e[2] * rng.range(0.94, 1.04);
            const socket = mathx.addV(center, v3(x * axes.x, y * axes.y, z * axes.z));
            const eye = mathx.addV(socket, v3(x * r * 0.35, y * r * 0.4, z * r * 0.41));
            b.setMat(.hide);
            b.addBlob(socket, mathx.scaleV(v3(1.21, 1.21, 0.94), r), 6, 10, sk.dark);
            b.setMat(.plain);
            b.addBlob(eye, mathx.scaleV(v3(0.94, 0.94, 0.80), r), 7, 12, col);
            b.addBlob(mathx.addV(eye, mathx.scaleV(v3(-0.24, 0.38, 0.65), r)), mathx.scaleV(v3(0.20, 0.20, 0.13), r), 4, 7, rgba(255, 225, 148, 110));
        }
    }
    return b.toMesh();
}

fn abdomenMesh(sk: Skin) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    const r = sk.abdoR;
    const dy = abdoCentreY(sk);
    const ax: rl.Vector3 = if (sk.matron) v3(r * 0.98, abdoHalfY(sk), r * 0.98) else v3(r * 0.92, abdoHalfY(sk), r);
    art.mottled(&b, v3(0, dy, -r * 0.72), ax, 18, 30, sk.dark, sk.abdo, 8);
    if (sk.fur) {
        var frng = mathx.Rng.init(sk.seed +% 5501);
        furOver(&b, &frng, v3(0, dy, -r * 0.72), ax, if (sk.matron) 46 else 16, r * 0.04, sk.dark);
    }
    b.addBlob(v3(0, dy * 0.5, -r * 0.18), v3(r * 0.42, r * 0.44, r * 0.40), 7, 10, sk.dark);
    const pigment = if (sk.marks) rgba(122, 33, 9, 255) else sk.mark;
    for (0..5) |i| {
        const z = 0.49 - 0.273 * @as(f32, @floatFromInt(i));
        for ([_]f32{ -1, 1 }) |side| {
            var last = v3(0, dy + ax.y * @sqrt(1 - z * z), -r * 0.72 + ax.z * z);
            for (1..6) |j| {
                const x = @as(f32, @floatFromInt(j)) * (0.134 - 0.009 * @as(f32, @floatFromInt(i)));
                const zz = z + 0.29 * x;
                const next = v3(side * ax.x * x, dy + ax.y * @sqrt(1 - x * x - zz * zz), -r * 0.72 + ax.z * zz);
                b.addCapsule(last, next, r * (0.060 - x * 0.059), r * (0.052 - x * 0.059), 6, pigment);
                last = next;
            }
        }
    }
    b.addBlob(v3(0, dy - 0.20 * abdoHalfY(sk), -r * 1.42), v3(0.10 * r, 0.09 * r, 0.10 * r), 5, 8, sk.dark);
    b.addBlob(v3(0, dy - 0.62 * abdoHalfY(sk), -r * 0.70), v3(r * 0.62, r * 0.24, r * 0.68), 7, 10, sk.light);
    return b.toMesh();
}

fn armMesh(sk: Skin, sgn: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    if (sk.matron) {
        const el = v3(sgn * 0.62, 0.74, 0.10);
        b.addCapsule(v3(0, 0, 0), el, 0.075, 0.055, 8, sk.chitin);
        b.addCapsule(el, v3(sgn * P_WRIST.x, P_WRIST.y, P_WRIST.z), 0.055, 0.044, 8, sk.chitin);
        b.addBlob(el, v3(0.085, 0.085, 0.085), 6, 9, sk.light);
        if (sk.fur) {
            var rng = mathx.Rng.init(sk.seed +% 811 +% (if (sgn > 0) @as(u64, 3) else 9));
            var i: u32 = 0;
            while (i < 7) : (i += 1) {
                const u = rng.range(0.1, 0.9);
                const p = mathx.lerpV(mathx.zero3, el, u);
                b.addCapsule(p, v3(p.x + rng.signed() * 0.10, p.y + rng.range(0.03, 0.13), p.z + rng.signed() * 0.10), 0.014, 0.002, 4, sk.dark);
            }
        }
        return b.toMesh();
    }
    b.addCapsule(v3(0, 0, 0), v3(sgn * 0.26, 0.02, 0.24), 0.115, 0.092, 9, sk.chitin);
    b.addCapsule(v3(sgn * 0.26, 0.02, 0.24), v3(sgn * P_WRIST.x, P_WRIST.y, P_WRIST.z), 0.092, 0.074, 9, sk.chitin);
    b.addBlob(v3(sgn * 0.26, 0.02, 0.24), v3(0.10, 0.085, 0.10), 6, 9, sk.light);
    return b.toMesh();
}

fn clawProfile(sk: Skin, side: f32) [5]rl.Vector3 {
    const len = sk.clawLen;
    return .{
        v3(0, 0, 0), v3(-side * 0.02 * len, 0.02 * len, 0.26 * len),
        v3(-side * 0.10 * len, 0.03 * len, 0.50 * len),
        v3(-side * 0.24 * len, 0, 0.68 * len), v3(-side * 0.40 * len, -0.05 * len, 0.78 * len),
    };
}

fn bladeMesh(sk: Skin, side: f32) rl.Mesh {

    var b = Builder.figure();
    b.setMat(.hide);
    const points = clawProfile(sk, side);
    const depths = [_]f32{ 0.085, 0.080, 0.060, 0.035, 0.010 };
    var rings: [5][8]rl.Vector3 = undefined;
    for (points, 0..) |p, i| {
        const d = mathx.normV(mathx.subV(points[@min(i + 1, 4)], points[if (i == 0) 0 else i - 1]));
        const across = mathx.normV(mathx.perpXZNeg(d));
        for (0..8) |j| {
            const angle = std.math.tau * @as(f32, @floatFromInt(j)) / 8;
            rings[i][j] = mathx.addV(p, mathx.addV(mathx.scaleV(across, 0.0275 * sk.clawLen * mathx.cosf(angle)), v3(0, depths[i] * sk.clawLen * mathx.sinf(angle), 0)));
        }
    }
    for (0..4) |i| {
        for (0..8) |j| {
            const next = (j + 1) % 8;
            const a = rings[i][j];
            const bb = rings[i + 1][j];
            const c = rings[i + 1][next];
            const normal = mathx.normV(mathx.crossV(mathx.subV(bb, a), mathx.subV(c, a)));
            b.quad(a, bb, c, rings[i][next], normal, if (j >= 4) CLAW_EDGE else CLAW_H);
        }
    }
    b.addBlob(points[0], mathx.scaleV(v3(0.09, 0.085, 0.09), sk.clawLen), 6, 10, sk.light);
    b.addBlob(points[4], v3(0.023, 0.011, 0.012), 4, 8, CLAW_EDGE);
    var rng = mathx.Rng.init(sk.seed +% 4441);
    for (0..6) |i| {
        const u = 0.16 + @as(f32, @floatFromInt(i)) * 0.13 + rng.range(-0.015, 0.015);
        const segment: usize = @min(3, @as(usize, @intFromFloat(u * 4)));
        const f = u * 4 - @as(f32, @floatFromInt(segment));
        var at = mathx.lerpV(points[segment], points[segment + 1], f);
        at.y -= mathx.lerpF(depths[segment], depths[segment + 1], f) * sk.clawLen;
        const len = rng.range(0.030, 0.055) * sk.clawLen;
        b.addCapsule(at, mathx.addV(at, v3(-side * 0.2 * len, -len, 0.35 * len)), 0.010 * sk.clawLen, 0.004, 5, CLAW_EDGE);
    }
    return b.toMesh();
}
const LegShape = struct { knee: rl.Vector3, mid: rl.Vector3, foot: rl.Vector3 };

fn legShape(sk: Skin, side: f32, i: usize) LegShape {
    var upper = mathx.Rng.init(sk.seed +% @as(u64, @intCast(i)) *% 131 +% (if (side > 0) @as(u64, 7) else 19));
    var lower = mathx.Rng.init(sk.seed +% @as(u64, @intCast(i)) *% 271 +% (if (side > 0) @as(u64, 23) else 41));
    const out = TIBIA_OUT * sk.legScale * lower.range(0.90, 1.10);
    const down = TIBIA_DOWN * sk.legScale * lower.range(0.94, 1.06);
    return .{
        .knee = v3(side * FEMUR_OUT * sk.legScale * upper.range(0.93, 1.08), FEMUR_UP * sk.legScale * upper.range(0.90, 1.12), upper.range(-0.05, 0.05)),
        .mid = v3(side * out * 0.5, -down * 0.45, lower.range(-0.04, 0.04)),
        .foot = v3(side * out, -down, lower.range(-0.05, 0.05)),
    };
}
fn femurMesh(sk: Skin, sgn: f32, i: usize) rl.Mesh {
    const shape = legShape(sk, sgn, i);
    var b = Builder.figure();
    b.setMat(.hide);
    b.addCapsule(v3(0, 0, 0), shape.knee, sk.legR * 1.15, sk.legR * 0.82, 8, sk.chitin);
    b.addBlob(v3(0, 0, 0), v3(sk.legR * 1.5, sk.legR * 1.4, sk.legR * 1.5), 5, 8, sk.dark);
    const r = sk.legR;
    const cap = mathx.lerpV(mathx.zero3, shape.knee, 0.90);
    b.addCapsule(cap, shape.knee, r * 1.16, r * 1.24, 10, sk.dark);
    art.plume(&b, mathx.lerpV(mathx.zero3, shape.knee, 0.68), mathx.addV(shape.knee, v3(0, r * 1.65, 0)), mathx.addV(shape.knee, v3(sgn * r * 1.85, r * 1.47, -r)), v3(0, 0, r * 1.41), sk.chitin, sk.light);
    return b.toMesh();
}

fn tibiaMesh(sk: Skin, sgn: f32, i: usize) rl.Mesh {
    var rng = mathx.Rng.init(sk.seed +% @as(u64, @intCast(i)) *% 271 +% (if (sgn > 0) @as(u64, 23) else 41));
    const shape = legShape(sk, sgn, i);
    var b = Builder.figure();
    b.setMat(.hide);
    const knee = v3(0, 0, 0);
    const mid = shape.mid;
    const foot = shape.foot;
    b.addCapsule(knee, mid, sk.legR * 0.82, sk.legR * 0.60, 8, sk.chitin);
    b.addCapsule(mid, foot, sk.legR * 0.60, 0.008, 8, sk.dark);
    var k: u32 = 0;
    while (k < 3) : (k += 1) {
        const u = rng.range(0.2, 0.8);
        const p = mathx.lerpV(knee, mid, u);
        b.addCapsule(p, v3(p.x + rng.signed() * 0.05, p.y + rng.range(0.02, 0.07), p.z + rng.signed() * 0.05), sk.legR * 0.22, 0.004, 4, sk.dark);
    }
    return b.toMesh();
}

fn sacSurface(a: f32, polar: f32, inset: f32) rl.Vector3 {
    return mathx.addV(SAC_CENTER, v3(
        SAC_RADII.x * mathx.cosf(a) * mathx.sinf(polar) * inset,
        SAC_RADII.y * mathx.cosf(polar) * inset,
        SAC_RADII.z * mathx.sinf(a) * mathx.sinf(polar) * inset,
    ));
}
fn clutchMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.hide);
    var rng = mathx.Rng.init(7283);
    for (0..9) |i| {
        const a = @as(f32, @floatFromInt(i)) * 2.40 + rng.range(-0.16, 0.16);
        const polar = 0.50 + @as(f32, @floatFromInt(i)) * 0.18;
        const r = rng.range(0.091, 0.119);
        const p = sacSurface(a, polar, 0.80);
        b.addBlob(p, v3(r, r * rng.range(0.89, 1.12), r), 8, 12, SAC_EGG);
        const pearl = sacSurface(a, polar, 0.80 + 1.86 * r);
        b.addBlob(pearl, v3(0.44 * r, 0.51 * r, 0.44 * r), 6, 9, SAC_MEM);
    }
    return b.toMesh();
}

fn sacMesh(wrecked: bool) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    var rng = mathx.Rng.init(if (wrecked) 8831 else 3307);
    if (wrecked) {
        b.addBlob(v3(0, SAC_R * 0.30, 0), v3(SAC_R * 1.15, SAC_R * 0.34, SAC_R * 1.05), 8, 12, SAC_MEM);
        var i: u32 = 0;
        while (i < 7) : (i += 1) {
            const a = rng.angle();
            const rr = rng.range(0.2, 1.0) * SAC_R;
            b.addBlob(v3(mathx.cosf(a) * rr, SAC_R * rng.range(0.10, 0.30), mathx.sinf(a) * rr), v3(rng.range(0.06, 0.12), rng.range(0.05, 0.09), rng.range(0.06, 0.12)), 5, 8, GORE);
        }
        return b.toMesh();
    }
    art.mottled(&b, SAC_CENTER, SAC_RADII, 20, 32, rgba(14, 31, 22, 255), rgba(128, 151, 54, 202), 12);
    for (0..6) |i| {
        const a = @as(f32, @floatFromInt(i)) * std.math.tau / 6.0 + rng.range(-0.25, 0.25);
        const bend = rng.range(-0.45, 0.45);
        const top = rng.range(0.38, 0.75);
        const bottom = rng.range(2.08, 2.48);
        var prev = sacSurface(a, top, 1.002);
        for (1..10) |j| {
            const u = @as(f32, @floatFromInt(j)) / 9.0;
            const polar = mathx.lerpF(top, bottom, u);
            const angle = a + bend * mathx.sinf(u * std.math.pi);
            const p = sacSurface(angle, polar, 1.002);
            b.addCapsule(prev, p, 0.009 - 0.004 * u, 0.008 - 0.004 * u, 6, SAC_VEIN);
            if (j == 3 or j == 6) {
                const side: f32 = if (j == 3) -1 else 1;
                var fork = p;
                for (1..5) |k| {
                    const t = @as(f32, @floatFromInt(k)) * 0.25;
                    const next = sacSurface(angle + side * t * 0.46, polar + 0.31 * t * t, 1.001);
                    b.addCapsule(fork, next, 0.005 - 0.003 * t, 0.004 - 0.003 * t, 5, SAC_VEIN);
                    fork = next;
                }
            }
            if (j == 4 or j == 7) {
                const side = if (j == 4) @as(f32, 1) else -1;
                const fork = sacSurface(angle + side * 0.15, polar + 0.16, 1.002);
                const tip = sacSurface(angle + side * 0.28, polar + 0.34, 1.002);
                b.addCapsule(p, fork, 0.004, 0.0035, 5, SAC_VEIN);
                b.addCapsule(fork, tip, 0.0035, 0.0025, 5, SAC_VEIN);
            }
            prev = p;
        }
        var silk = sacSurface(a, 1.86, 0.986);
        for (1..9) |j| {
            const u = @as(f32, @floatFromInt(j)) / 8;
            const next = sacSurface(a + u * (1.12 + bend), 1.86 + u * 0.51 - 0.12 * @sin(u * std.math.pi), 1.002);
            b.addCapsule(silk, next, 0.008, 0.006, 6, SAC_MEM);
            silk = next;
        }
        const root = sacSurface(a, 2.10, 0.98);
        const spread = SAC_R * rng.range(1.35, 1.85);
        const tip = v3(mathx.cosf(a + bend) * spread, 0.008, mathx.sinf(a + bend) * spread);
        const elbow = mathx.lerpV(root, tip, 0.55);
        const mid = v3(elbow.x, elbow.y * 0.35, elbow.z);
        b.addCapsule(root, mid, 0.024, 0.009, 7, SAC_MEM);
        b.addCapsule(silk, mid, 0.012, 0.006, 6, SAC_MEM);
        b.addCapsule(mid, tip, 0.009, 0.005, 6, SAC_MEM);
    }
    return b.toMesh();
}

pub fn venomMesh(shader: rl.Shader) rl.Model {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addBlob(mathx.zero3, v3(0.11, 0.10, 0.13), 7, 10, VENOM);
    b.addBlob(v3(0, 0, -0.04), v3(0.07, 0.06, 0.09), 6, 8, VENOM_DK);
    return b.toModel(shader);
}

fn poolMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    var rng = mathx.Rng.init(2683);
    b.addBlob(v3(0, 0.012, 0), v3(0.82, 0.030, 0.86), 9, 14, VENOM_DK);
    var i: u32 = 0;
    while (i < 7) : (i += 1) {
        const a = rng.angle();
        const rr = rng.range(0.30, 0.72);
        const s = rng.range(0.22, 0.46);
        b.addBlob(v3(mathx.cosf(a) * rr, 0.014, mathx.sinf(a) * rr), v3(s, rng.range(0.022, 0.040), s * rng.range(0.8, 1.3)), 7, 10, if (rng.float() < 0.5) VENOM else VENOM_DK);
    }
    while (i < 13) : (i += 1) {
        const a = rng.angle();
        const rr = rng.range(0.85, 1.05);
        b.addBlob(v3(mathx.cosf(a) * rr, 0.010, mathx.sinf(a) * rr), v3(rng.range(0.06, 0.13), 0.018, rng.range(0.06, 0.13)), 5, 8, VENOM);
    }
    return b.toMesh();
}

pub const Pool = struct {
    pos: rl.Vector3 = mathx.zero3,
    t: f32 = 0,
    seed: f32 = 0,
    live: bool = false,
    parts: [POOL_PARTS]Particle = [_]Particle{.{}} ** POOL_PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),

    pub fn splash(at: rl.Vector3, seed: f32) Pool {
        return .{ .pos = at, .seed = seed, .live = true, .fxRng = foe.fxStream(seed, 58067.0, 11) };
    }
    pub fn radius(self: *const Pool) f32 {
        return ACID_R * mathx.smoothstep(0, ACID_SPREAD, self.t);
    }
    pub fn strength(self: *const Pool) f32 {
        return 1.0 - mathx.smoothstep(ACID_LIFE - ACID_THIN, ACID_LIFE, self.t);
    }
    pub fn burning(self: *const Pool) bool {
        return self.live and self.t < ACID_LIFE;
    }
    pub fn covers(self: *const Pool, p: rl.Vector3) bool {
        return self.burning() and mathx.distXZ(self.pos, p) <= self.radius();
    }

    pub fn update(self: *Pool, dt: f32) void {
        foe.tickParticles(&self.parts, dt, self.pos.y);
        if (!self.live) return;
        self.t += dt;
        if (self.t >= ACID_LIFE) {
            self.live = false;
            return;
        }
        const emitRate = POOL_RATE * self.strength() + POOL_FLOOR;
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.float() * self.radius();
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + mathx.cosf(a) * rr, self.pos.y + 0.02, self.pos.z + mathx.sinf(a) * rr),
                .v = v3(self.fxRng.signed() * 0.14, self.fxRng.range(0.25, 0.85), self.fxRng.signed() * 0.14),
                .life = self.fxRng.range(0.35, POOL_LIFE_MAX),
                .r0 = self.fxRng.range(0.03, 0.07),
                .r1 = 0.004,
                .col = VENOM,
                .col1 = VENOM_VAPOUR,
                .grav = -0.35,
            });
        }
    }

    pub fn drawFx(self: *const Pool) void {
        if (self.live) foe.drawCloud(.{
            .at = self.pos, .radius = self.radius(), .height = 0.45, .time = self.t,
            .amount = self.strength() * 0.5, .style = .smoke,
            .col = mathx.withAlpha(VENOM, 105), .shade = mathx.withAlpha(VENOM_VAPOUR, 85),
        });
        foe.drawParticles(&self.parts);
    }
    pub fn xform(self: *const Pool) rl.Matrix {
        const r = self.radius();
        const s = self.strength();
        return mul(scaleM(r, 0.4 + 0.6 * s, r), tr(self.pos.x, self.pos.y, self.pos.z));
    }
};


pub const Sac = struct {
    pos: rl.Vector3 = mathx.zero3,
    win: foe.Win = .{},
    seed: f32 = 0,
    scale: f32 = 1,
    vit: combat.Vitals = combat.Vitals.initFoe(SAC_HP, SAC_UNFLINCHING, SAC_UNFLINCHING).withRes(SAC_RESISTS),
    t: f32 = 0,
    recoil: anim.Spring = .{},
    burstScale: rl.Vector3 = v3(1, 1, 1),
    burstClutch: f32 = 1,
    hits: u32 = 0,
    hitLatch: bool = false,
    flash: f32 = 0,
    killed: bool = false,
    /// A flag, not an edge: a shaft kills a sac through `Brood.pierce`, outside the update that watches `killed`.
    counted: bool = false,
    hatched: bool = false,
    gone: bool = false,
    parts: [SAC_PARTS]Particle = [_]Particle{.{}} ** SAC_PARTS,
    fxHead: usize = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),

    pub fn lay(at: rl.Vector3, seed: f32, scale: f32) Sac {
        return .{
            .pos = at,
            .seed = seed,
            .scale = scale,
            .vit = combat.Vitals.initFoe(SAC_HP, SAC_UNFLINCHING, SAC_UNFLINCHING).withRes(SAC_RESISTS),
            .fxRng = foe.fxStream(seed, 74209.0, 5),
        };
    }

    pub fn alive(self: *const Sac) bool {
        return !self.gone;
    }
    pub fn standing(self: *const Sac) bool {
        return foe.present(self);
    }
    pub fn centerWorld(self: *const Sac) rl.Vector3 {
        return rl.math.vector3Transform(SAC_CENTER, self.xform());
    }
    pub fn hurtRadius(self: *const Sac) f32 {
        const r = self.shellRadii();
        return @max(r.x, @max(r.y, r.z));
    }
    pub fn dying(self: *const Sac) bool {
        return self.killed or self.hatched;
    }
    pub fn staggered(_: *const Sac) bool {
        return false;
    }
    pub fn lockPoint(self: *const Sac) rl.Vector3 {
        return self.centerWorld();
    }
    pub fn topWorld(self: *const Sac) rl.Vector3 {
        return rl.math.vector3Transform(v3(0, SAC_CENTER.y + SAC_RADII.y, 0), self.xform());
    }
    pub fn bodyR(self: *const Sac) f32 {
        return SAC_R * self.scale;
    }
    pub fn kind(self: *const Sac) wf.FoeKind {
        _ = self;
        return .brood_sac;
    }
    pub fn flashFrac(self: *const Sac) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn swell(self: *const Sac) f32 {
        return mathx.clampF(self.t / SAC_HATCH, 0, 1);
    }

    pub fn update(self: *Sac, dt: f32, blade: foe.Blade) bool {
        if (self.gone or (self.win.shut() and !self.dying())) {
            foe.idleLatch(self, blade);
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return false;
        }
        foe.fadeFlash(&self.flash, dt);
                // A SAC IS A TARGET, so its vitals run like one: left frozen at 0, `sinceHurt` never closes and the bar never goes away.
        self.vit.tick(dt);
        self.t += dt;
        _ = self.recoil.step(0, 1600, 0.34, dt);
        foe.tickParticles(&self.parts, dt, self.pos.y);
        if (self.killed or self.hatched) {
            if (self.t >= SAC_BURST_DUR) self.gone = true;
            return false;
        }
        self.tryHit(blade);
        if (self.killed or self.gone) return false;
        if (self.t >= SAC_HATCH) {
            self.burstScale = self.liveScale();
            self.burstClutch = self.clutchSpread();
            self.hatched = true;
            self.t = 0;
            self.burstFx(MOTE, 16, 2.1);
            sfx.world(.sac_hatch, self.pos);
            return true;
        }
        return false;
    }

    pub fn tryHit(self: *Sac, blade: foe.Blade) void {
        if (!self.standing()) return;
        if (blade.active and !self.shellTouches(blade)) return;
        const s = foe.strike(&self.vit, &self.hitLatch, self.centerWorld(), self.hurtRadius(), blade) orelse return;
        self.hits += 1;
        self.flash = FLASH_DUR;
        self.burstFx(VENOM, 7, 1.5);
        if (s.reaction == .death) {
            self.burstScale = self.liveScale();
            self.burstClutch = self.clutchSpread();
            self.killed = true;
            self.t = 0;
            self.burstFx(GORE, 14, 2.4);
            self.burstFx(VENOM, 10, 2.0);
            sfx.world(.sac_burst, self.pos);
        } else {
            self.recoil.vel = @min(self.recoil.vel + 24, 28);
            sfx.world(.sac_hit, self.pos);
        }
    }

    fn burstFx(self: *Sac, col: rl.Color, n: i32, spd: f32) void {
        const c = self.centerWorld();
        var i: i32 = 0;
        while (i < n) : (i += 1) {
            const a = self.fxRng.angle();
            const s = self.fxRng.range(0.4, 1.0) * spd;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = c,
                .v = v3(mathx.cosf(a) * s, self.fxRng.range(0.4, 2.1), mathx.sinf(a) * s),
                .life = self.fxRng.range(0.38, 0.72),
                .r0 = self.fxRng.range(0.03, 0.07) * self.scale,
                .r1 = 0.01,
                .col = col,
                .grav = 6.0,
                .stretch = 0.040,
                .splat = 2.8,
            });
        }
    }

    pub fn drawFx(self: *const Sac) void {
        foe.drawParticles(&self.parts);
    }

    pub fn draw(self: *const Sac, model: *const Model) void {
        if (self.gone) return;
        if (!self.dying() or self.t < SAC_BURST_DUR * 0.65) {
            const shell = self.xform();
            rl.drawMesh(model.sac, model.mat, shell);
            rl.drawMesh(model.clutch, model.mat, mul(self.clutchPose(), shell));
        }
        if (self.dying()) {
            const u = mathx.clampF(self.t / SAC_BURST_DUR, 0, 1);
            const spread = anim.keyAt(&.{
                .{ .t = 0, .v = 0 },
                .{ .t = 0.20, .v = 1.10, .ease = .decel },
                .{ .t = 0.36, .v = 0.97 },
                .{ .t = 0.50, .v = 1 },
                .{ .t = 1, .v = 0 },
            }, u);
            const b = self.burstScale;
            rl.drawMesh(model.wreck, model.mat, mul(scaleM(b.x * spread, b.y * spread, b.z * spread), tr(self.pos.x, self.pos.y, self.pos.z)));
        }
    }

    fn clutchSpread(self: *const Sac) f32 {
        const ripe = mathx.smoothstep(0, 0.95, self.swell());
        const beat = (self.t * SAC_PULSE_HZ + self.seed) * std.math.tau;
        return 0.93 + ripe * (0.08 + 0.025 * mathx.sinf(beat - 1.25));
    }

    fn clutchPose(self: *const Sac) rl.Matrix {
        const k = if (self.dying()) self.burstClutch else self.clutchSpread();
        return mul3(tr(0, -SAC_CENTER.y, 0), scaleM(k, k, k), tr(0, SAC_CENTER.y, 0));
    }

    fn liveScale(self: *const Sac) rl.Vector3 {
        const k = self.swell();
        const beat = (self.t * SAC_PULSE_HZ + self.seed) * std.math.tau;
        const pulse = 0.055 * k * (0.72 * mathx.sinf(beat) + 0.28 * mathx.sinf(2 * beat - 0.6));
        const squash = mathx.clampF(self.recoil.v, -0.20, 0.48);
        const grow = self.scale * (0.72 + 0.28 * k);
        return v3(grow * (1 - pulse * 0.5 + squash * 0.42), grow * (1 + pulse - squash), grow * (1 - pulse * 0.5 + squash * 0.42));
    }

    fn shellRadii(self: *const Sac) rl.Vector3 {
        const m = self.xform();
        return v3(SAC_RADII.x * m.m0, SAC_RADII.y * m.m5, SAC_RADII.z * m.m10);
    }

    fn shellTouches(self: *const Sac, blade: foe.Blade) bool {
        const center = self.centerWorld();
        const radii = self.shellRadii();
        const r = mathx.addV(radii, v3(blade.r, blade.r, blade.r));
        const points = [_]rl.Vector3{ blade.a, blade.b, blade.a0, blade.b0 };
        var local: [4]rl.Vector3 = undefined;
        for (&local, points) |*p, q| {
            const d = mathx.subV(q, center);
            p.* = v3(d.x / r.x, d.y / r.y, d.z / r.z);
        }
        return mathx.lenV(mathx.closestOnSegV(mathx.zero3, local[0], local[1])) <= 1 or
            mathx.lenV(mathx.closestOnSegV(mathx.zero3, local[2], local[3])) <= 1;
    }

    pub fn xform(self: *const Sac) rl.Matrix {
        var size = self.liveScale();
        if (self.dying()) {
            const u = mathx.clampF(self.t / SAC_BURST_DUR, 0, 1);
            const wide = anim.keyAt(&.{
                .{ .t = 0, .v = 1 },
                .{ .t = 0.20, .v = 1.23, .ease = .decel },
                .{ .t = 0.34, .v = 1.10 },
                .{ .t = 0.50, .v = 1.14 },
                .{ .t = 1, .v = 0 },
            }, u);
            const flat = anim.keyAt(&.{
                .{ .t = 0, .v = 1 },
                .{ .t = 0.20, .v = 0.12, .ease = .accel },
                .{ .t = 0.34, .v = 0.21 },
                .{ .t = 0.50, .v = 0.08 },
                .{ .t = 0.65, .v = 0 },
            }, u);
            size = v3(self.burstScale.x * wide, self.burstScale.y * flat, self.burstScale.z * wide);
        }
        return mul(scaleM(size.x, size.y, size.z), tr(self.pos.x, self.pos.y, self.pos.z));
    }
};

pub const Spider = struct {
    role: Role = .mother,
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    guard: ?rl.Vector3 = null,
    layWanted: bool = false,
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
    idleWait: f32 = 0,
    spitCd: f32 = 0,
    biteCd: f32 = 0,
    layCd: f32 = 0,
    elapsed: f32 = 0,
    fired: bool = false,
    throwing: bool = false,
    moveDir: rl.Vector3 = mathx.zero3,

    leapFrom: rl.Vector3 = mathx.zero3,
    leapTo: rl.Vector3 = mathx.zero3,

    gait: f32 = 0,
    poseStep: f32 = 0,
    poseSeated: bool = false,
    poseSpring: anim.SpringBank(8) = .{},
    walkBlend: anim.Spring = .{},
    gaitMoving: bool = false,
    clawWas: [2][5]rl.Vector3 = undefined,
    clawIs: ?[2][5]rl.Vector3 = null,
    lift: f32 = 0,
    cutFall: foe.Fall = .{},
    bodyWas: [2]rl.Vector3 = undefined,
    bodyIs: ?[2]rl.Vector3 = null,
    crouch: f32 = 0,
    rear: f32 = 0,
    pitch: f32 = 0,
    armSpread: f32 = 0,
    armDrive: f32 = 0,
    bladeOpen: f32 = 0,
    abdoPump: f32 = 0,
    fangs: f32 = 0,
    roll: f32 = 0, // the death KEEL — degrees about the body's long axis, hinged at BODY_Y
    settle: f32 = 0,
    legCurl: f32 = 0,

    vit: combat.Vitals = combat.Vitals.initFoe(M_HP, M_POISE, M_STANCE).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    heroHit: ?combat.Hit = null,
    heroLatch: bool = false,
    justDied: bool = false,
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    fade: f32 = 0,
    gone: bool = false,

    parts: [SPIDER_PARTS]Particle = [_]Particle{.{}} ** SPIDER_PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    wade: foe.Wade = .{},
    glare: foe.Glare = .{},
    shirking: bool = false,
    homing: bool = false,

    xf: [NP]rl.Matrix = undefined,

    pub fn spawnAs(role: Role, home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Spider {
        const sp = spec(role);
        var s = Spider{
            .role = role,
            .pos = home,
            .home = home,
            .facing = faceYaw,
            .scale = scale * sp.scale,
            .seed = seed,
            .vit = combat.Vitals.initFoe(sp.hp, sp.poise, sp.stance).withRes(RESISTS),
        };
        s.fxRng = foe.fxStream(seed, 92821.0, @as(u64, @intFromEnum(role)) + 3);
        s.idleWait = 0.4 + seed * 1.4;
        s.layCd = 1.2;
        s.resolveIdle();
        s.pose();
        return s;
    }

    pub fn kind(self: *const Spider) wf.FoeKind {
        return kindOf(self.role);
    }
    pub fn soulValue(self: *const Spider) u32 {
        return spec(self.role).souls;
    }
    pub fn centerWorld(self: *const Spider) rl.Vector3 {
        return foe.bodyPoint(self.pos, BODY_CY, self.scale, self.lift);
    }
    pub fn hurtRadius(self: *const Spider) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Spider) f32 {
        return BODY_R * self.scale;
    }
    pub fn lockPoint(self: *const Spider) rl.Vector3 {
        return foe.markOn(self.xf[CEPHALO], LOCK_AT);
    }
    pub fn topWorld(self: *const Spider) rl.Vector3 {
        return foe.bodyPoint(self.pos, BODY_Y + 0.42, self.scale, self.lift);
    }
    pub fn airborne(self: *const Spider) bool {
        return self.lift > foe.AIRBORNE_LIFT;
    }
    pub fn alive(self: *const Spider) bool {
        return !self.gone;
    }
    pub fn staggered(self: *const Spider) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn dying(self: *const Spider) bool {
        return self.state == .dead;
    }
    pub fn flashFrac(self: *const Spider) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn eyesHot(self: *const Spider) bool {
        return self.state == .windup or self.state == .strike or self.state == .leap;
    }

    fn fdir(self: *const Spider) rl.Vector3 {
        return mathx.headingDir(self.facing);
    }
    /// Straight back down the flame's bearing, and its own facing if it is standing in the wick.
    fn offFlame(self: *const Spider) rl.Vector3 {
        return foe.shyAway(self) orelse self.fdir();
    }
    pub fn navWant(self: *const Spider, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .walk) return null;
        if (self.role == .mother) return mathx.addV(self.pos, self.moveDir);
        return if (self.homing) foe.tetherFor(self) else hero;
    }

    fn faceToward(self: *Spider, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, spec(self.role).turn, dt);
    }
    pub fn mouthWorld(self: *const Spider) rl.Vector3 {
        if (self.role == .mother) return foe.markOn(self.xf[CEPHALO], v3(0, BODY_Y - 0.14, 0.82));
        const d = self.fdir();
        return v3(
            self.pos.x + d.x * 0.52 * self.scale,
            self.pos.y + (BODY_Y - 0.10) * self.scale + self.lift + self.rear * 0.30 * self.scale,
            self.pos.z + d.z * 0.52 * self.scale,
        );
    }
    fn layWorld(self: *const Spider) rl.Vector3 {
        const d = self.fdir();
        return v3(self.pos.x - d.x * LAY_BACK * self.scale, self.pos.y, self.pos.z - d.z * LAY_BACK * self.scale);
    }
    fn tetherOut(self: *const Spider) f32 {
        return mathx.distXZ(self.pos, self.guard orelse foe.tetherFor(self));
    }

    fn enter(self: *Spider, s: State) void {
        if (self.state == .leap and s != .leap) self.cutFall.carry(self.lift, (self.t - B_LEAP_COIL) / B_LEAP_FLIGHT, B_LEAP_APEX * self.scale, B_LEAP_FLIGHT);
        self.state = s;
        self.t = 0;
        self.fired = false;
        self.heroLatch = false;
    }
    fn enterIdle(self: *Spider, wait: f32) void {
        self.enter(.idle);
        self.idleWait = wait;
    }
    fn enterDeath(self: *Spider) void {
        self.enter(.dead);
        self.justDied = true;
        sfx.world(if (self.role == .mother) .spider_die else .brood_die, self.pos);
    }
    pub fn stagger(self: *Spider, heavy: bool) void {
        self.enter(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugKill(self: *Spider) void {
        self.enterDeath();
    }

    pub const Act = union(enum) {
        none,
        spit: rl.Vector3,
        lay: rl.Vector3,
    };

    pub fn update(self: *Spider, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) Act {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return .none;
        }
        const gaitWas = self.gait;
        self.heroHit = null;
        self.justDied = false;
        self.parried = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer if (!self.airborne()) grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.t += dt;
        self.spitCd = mathx.maxF(0, self.spitCd - dt);
        self.biteCd = mathx.maxF(0, self.biteCd - dt);
        self.layCd = mathx.maxF(0, self.layCd - dt);
        foe.tickBody(self, dt, hero, bounds, spec(self.role).aggro, SHOVE_DECAY);

        const d = foe.senseHero(&self.leash, self.pos, hero, spec(self.role).aggro);
        var act: Act = .none;
        switch (self.role) {
            .mother => act = self.updateMother(dt, hero, bounds, d),
            .broodling => self.updateBroodling(dt, hero, bounds, d),
        }
        if (self.state != .leap and self.cutFall.lift > 0) self.lift = self.cutFall.step(dt);
        self.gaitMoving = self.gait != gaitWas;
        self.poseStep = dt;
        self.pose();
        self.takeParry();
        const snap: f32 = if (self.role == .mother) BITE_SNAP else B_BITE_SNAP;
        if (self.state == .strike and !self.throwing and self.t >= snap * 0.18) self.tryReach(hero, if (self.role == .mother) M_BITE_OWN else B_BITE_OWN, if (self.role == .mother) M_BITE_HIT else B_BITE_HIT);
        if (self.role == .broodling and self.state == .leap and self.t >= B_LEAP_COIL) self.tryImpact(hero, B_LEAP_HIT);
        self.tryHit(blade);
        if (self.role == .mother) {
            switch (act) {
                .spit => act = if (self.staggered()) .none else .{ .spit = self.mouthWorld() },
                .lay => if (self.staggered()) {
                    act = .none;
                },
                else => {},
            }

        }
        if (self.staggered()) self.heroHit = null;
        return act;
    }


    fn updateMother(self: *Spider, dt: f32, hero: rl.Vector3, bounds: f32, d: f32) Act {
        var act: Act = .none;
        switch (self.state) {
            .idle => {
                if (d <= M_AGGRO) self.faceToward(hero, dt);
                const ps = foe.postStep(self, dt, bounds, M_SPEED, d, M_AGGRO);
                if (ps.yaw) |w| {
                    self.gait += ps.moved / (skinOf(self.role).stride * self.scale);
                    self.facing = mathx.approachAngle(self.facing, w, TURN_RATE * dt);
                    self.emitDrag(dt);
                    self.resolveWalk();
                } else self.resolveIdle();
                const wait = if (d <= M_AGGRO) mathx.minF(self.idleWait, 0.14) else self.idleWait;
                if (self.t >= wait) self.decideMother(d, bounds);
            },
            .walk => {
                self.faceToward(if (self.homing) foe.tetherFor(self) else hero, dt);
                const moved = M_SPEED * (if (self.shirking) foe.SHY_SHARE else 1.0) * dt;
                mathx.stepXZ(&self.pos, self.nav.along(self.moveDir), moved, bounds);
                self.gait += moved / (skinOf(self.role).stride * self.scale);
                self.emitDrag(dt);
                self.resolveWalk();
                if (self.t >= 0.28) self.decideMother(d, bounds);
            },
            .windup => {
                self.faceToward(hero, dt * (if (self.spitting()) @as(f32, 1.0) else 0.5));
                if (self.throwing) self.resolveSpitWind(dt) else self.resolveBiteWind(dt);
                if (self.t >= self.windupDur()) self.enter(.strike);
            },
            .strike => {
                if (self.spitting()) {
                    self.resolveSpitThrow();
                    if (!self.fired) {
                        self.fired = true;
                        act = .{ .spit = self.mouthWorld() };
                        self.spitBurst();
                        sfx.world(.spider_spit, self.pos);
                    }
                    if (self.t >= SPIT_THROW) self.enter(.recover);
                } else {
                    self.resolveBiteSnap();
                    if (!self.fired) {
                        self.fired = true;
                        sfx.world(.spider_bite, self.pos);
                    }

                    if (self.t >= BITE_SNAP) self.enter(.recover);
                }
            },
            .recover => {
                self.faceToward(hero, dt * 0.6);
                self.resolveRecover();
                if (self.t >= self.recoverDur()) self.enterIdle(0.05);
            },
            .lay => {
                self.resolveLay();
                // The cooldown is spent at the DROP: a stagger in the tail would otherwise hand her another sac the moment it ended.
                if (!self.fired and self.t >= LAY_DUR * LAY_DROP) {
                    self.fired = true;
                    self.layCd = LAY_CD;
                    act = .{ .lay = self.layWorld() };
                    sfx.world(.sac_lay, self.pos);
                }
                if (self.t >= LAY_DUR) self.enterIdle(0.08);
            },
            .stunlight => {
                self.resolveStun(false);
                if (foe.stunOver(self, false)) self.enterIdle(0.02);
            },
            .stunheavy => {
                self.resolveStun(true);
                if (foe.stunOver(self, true)) self.enterIdle(0.05);
            },
            .leap => self.enterIdle(0.05),
            .dead => self.resolveDeath(dt),
        }
        return act;
    }

    fn spitting(self: *const Spider) bool {
        return self.throwing;
    }
    fn windupDur(self: *const Spider) f32 {
        return if (self.throwing) SPIT_WINDUP else BITE_WINDUP;
    }
    fn recoverDur(self: *const Spider) f32 {
        if (self.role == .broodling) return B_BITE_RECOVER;
        return if (self.throwing) SPIT_RECOVER else BITE_RECOVER;
    }

    fn decideMother(self: *Spider, d: f32, bounds: f32) void {
        _ = bounds;
        self.shirking = false;
        self.homing = false;
        switch (classifyMother(d, self.scale, self.tetherOut(), self.spitCd <= 0, self.biteCd <= 0, self.layWanted and self.layCd <= 0, foe.shyOfFlame(self))) {
            // Out past her ring she walks home (`foe.headHome`), or the leash that sent her there never clears and she stands blind.
            .hold => if (d > M_AGGRO and foe.headHome(self)) self.enter(.walk) else self.enterIdle(0.16 + self.seed * 0.5),
            .close => {
                self.moveDir = self.fdir();
                self.enter(.walk);
            },
            .shirk => {
                self.shirking = true;
                self.moveDir = self.offFlame();
                self.enter(.walk);
            },
            .spit => {
                self.spitCd = SPIT_CD;
                self.throwing = true;
                self.enter(.windup);
                sfx.world(.spider_hiss, self.pos);
            },
            .bite => {
                self.biteCd = BITE_CD;
                self.throwing = false;
                self.enter(.windup);
            },
            .lay => self.enter(.lay),
        }
    }


    fn updateBroodling(self: *Spider, dt: f32, hero: rl.Vector3, bounds: f32, d: f32) void {
        switch (self.state) {
            .idle => {
                if (d <= B_AGGRO) self.faceToward(hero, dt);
                const ps = foe.postStep(self, dt, bounds, B_SPEED, d, B_AGGRO);
                if (ps.yaw) |w| {
                    self.gait += ps.moved / (skinOf(self.role).stride * self.scale);
                    self.facing = mathx.approachAngle(self.facing, w, TURN_RATE_B * dt);
                    self.resolveWalk();
                } else self.resolveIdle();
                const wait = if (d <= B_AGGRO) mathx.minF(self.idleWait, 0.08) else self.idleWait;
                if (self.t >= wait) self.decideBroodling(d, hero);
            },
            .walk => {
                const moved = B_SPEED * (if (self.shirking) foe.SHY_SHARE else 1.0) * dt;
                if (self.shirking) {
                    self.faceToward(hero, dt);
                    mathx.stepXZ(&self.pos, self.moveDir, moved, bounds);
                } else if (self.homing) {
                    self.faceToward(self.nav.aim(self.pos, foe.tetherFor(self)), dt);
                    mathx.stepXZ(&self.pos, self.fdir(), moved, bounds);
                } else {
                    self.faceToward(self.nav.aim(self.pos, hero), dt);
                    mathx.stepXZ(&self.pos, self.fdir(), moved, bounds);
                }
                self.gait += moved / (skinOf(self.role).stride * self.scale);
                self.resolveWalk();
                if (self.t >= 0.18) self.decideBroodling(d, hero);
            },
            .windup => {
                self.faceToward(hero, dt * 0.7);
                self.resolveBiteWind(dt);
                if (self.t >= B_BITE_WINDUP) self.enter(.strike);
            },
            .strike => {
                self.resolveBiteSnap();
                if (!self.fired) {
                    self.fired = true;
                    sfx.world(.brood_bite, self.pos);
                }

                if (self.t >= B_BITE_SNAP) self.enter(.recover);
            },
            .recover => {
                self.faceToward(hero, dt);
                self.resolveRecover();
                if (self.t >= self.recoverDur()) self.enterIdle(0.02);
            },
            .leap => self.updateLeap(dt, hero, bounds),
            .stunlight => {
                self.resolveStun(false);
                if (foe.stunOver(self, false)) self.enterIdle(0.02);
            },
            .stunheavy => {
                self.resolveStun(true);
                if (foe.stunOver(self, true)) self.enterIdle(0.02);
            },
            .lay => self.enterIdle(0.05),
            .dead => self.resolveDeath(dt),
        }
    }

    fn decideBroodling(self: *Spider, d: f32, hero: rl.Vector3) void {
        self.shirking = false;
        self.homing = false;
        switch (classifyBroodling(d, self.scale, self.leapCdReady() and foe.canLeap(&self.root), self.biteCd <= 0, foe.shyOfFlame(self))) {
            .shirk => {
                self.shirking = true;
                self.moveDir = self.offFlame();
                self.enter(.walk);
            },
            .idle => {
                // `homeFor`/`tetherFor`, never the spawn pin.
                if (mathx.distXZ(self.pos, foe.homeFor(self)) > B_HOME_R) {
                    self.homing = true;
                    self.moveDir = mathx.dirXZ(self.pos, foe.tetherFor(self));
                    self.facing = mathx.headingXZ(self.moveDir);
                    self.enter(.walk);
                } else self.enterIdle(0.7 + self.seed * 1.1);
            },
            .chase => self.enter(.walk),
            .bite => {
                self.biteCd = B_BITE_CD;
                self.enter(.windup);
            },
            .leap => self.startLeap(hero),
        }
    }
    fn leapCdReady(self: *const Spider) bool {
        return self.spitCd <= 0;
    }

    fn startLeap(self: *Spider, hero: rl.Vector3) void {
        self.spitCd = B_LEAP_CD;
        self.enter(.leap);
        self.dustBurst(self.pos, 9, 1.9, 0.17);
        self.leapFrom = self.pos;
        const dir = mathx.dirXZ(self.pos, hero);
        const reach = mathx.minF(mathx.distXZ(self.pos, hero) - B_BITE_R * 0.5, B_LEAP_MAX);
        self.leapTo = v3(self.pos.x + dir.x * reach, self.pos.y, self.pos.z + dir.z * reach);
        self.facing = mathx.headingXZ(dir);
        sfx.world(.brood_leap, self.pos);
    }

    fn updateLeap(self: *Spider, dt: f32, hero: rl.Vector3, bounds: f32) void {
        const total = B_LEAP_COIL + B_LEAP_FLIGHT + B_LEAP_LAND;
        if (self.t < B_LEAP_COIL) {
            const u = self.t / B_LEAP_COIL;
            self.faceToward(hero, dt * 0.6);
            self.crouch = mathx.smoothstep(0, 1, u);
            self.rear = 0;
            self.lift = 0;
            self.armSpread = 34.0 * self.crouch;
            self.bladeOpen = 0.5 * self.crouch;
            self.fangs = self.crouch;
            self.resolvePlanted();
            return;
        }
        if (foe.launchRefused(self, B_LEAP_COIL, dt)) return self.enterIdle(0.05);
        if (self.t < B_LEAP_COIL + B_LEAP_FLIGHT) {
            const u = (self.t - B_LEAP_COIL) / B_LEAP_FLIGHT;
            const p = mathx.clampXZ(mathx.lerpV(self.leapFrom, self.leapTo, u), bounds);
            self.pos.x = p.x;
            self.pos.z = p.z;
            self.lift = B_LEAP_APEX * self.scale * 4.0 * u * (1.0 - u);
            self.crouch = -0.35;
            self.armSpread = 46.0;
            self.bladeOpen = 1.0;
            self.fangs = 1.0;
            self.pitch = -14.0;
            self.resolveFlung(u);

            return;
        }
        const landing = mathx.clampXZ(self.leapTo, bounds);
        self.pos.x = landing.x;
        self.pos.z = landing.z;
        const u = mathx.clampF((self.t - B_LEAP_COIL - B_LEAP_FLIGHT) / B_LEAP_LAND, 0, 1);
        self.lift = 0;
        self.crouch = 0.5 * (1.0 - u);
        self.pitch = -14.0 * (1.0 - u);
        self.armSpread = 46.0 * (1.0 - u);
        self.bladeOpen = 1.0 - u;
        self.resolvePlanted();
        if (self.t >= total) {
            if (!self.fired) {
                self.fired = true;
                self.dustBurst(self.pos, 12, 2.4, 0.20);
            }
            self.biteCd = mathx.minF(self.biteCd, 0.12);
            self.enterIdle(0.02);
        }
    }


    fn toImpact(self: *const Spider) ?f32 {
        if (self.role != .mother or self.throwing) return null;
        return switch (self.state) {
            .windup => BITE_WINDUP - self.t + BITE_SNAP * 0.18,
            .strike => BITE_SNAP * 0.18 - self.t,
            .idle, .walk, .recover, .lay, .leap, .stunlight, .stunheavy, .dead => null,
        };
    }

    fn parryable(self: *const Spider) ?f32 {
        _ = foe.parryOpen(self, self.toImpact()) orelse return null;
        return foe.hurtReach(M_BITE_OWN, self.scale);
    }

    fn takeParry(self: *Spider) void {
        const reach = self.parryable() orelse self.parry.reach() orelse return;
        if (!foe.caught(self, reach, self.toImpact(), null)) return;
        self.biteCd = BITE_CD;
        sfx.world(.spider_hurt, self.pos);
        self.enter(if (foe.parryBroke(self)) .stunheavy else .stunlight);
    }

        /// The fangs are at the FRONT: a man who got round behind her through the windup is not bitten.
    fn tryReach(self: *Spider, hero: rl.Vector3, range: f32, h: combat.Hit) void {
        if (self.heroLatch) return;
        if (!foe.inFront(self.pos, self.facing, hero, foe.hurtReach(range, self.scale), BITE_FRONT_DOT)) return;
        if (!self.clawsTouch(hero)) return;
        foe.bill(self, h);
    }

    fn tryImpact(self: *Spider, hero: rl.Vector3, h: combat.Hit) void {
        if (self.heroLatch) return;
        if (!foe.inFront(self.pos, self.facing, hero, foe.hurtReach(B_LEAP_IMPACT_OWN, self.scale), B_LEAP_FRONT_DOT)) return;
        if (!self.clawsTouch(hero) and !foe.weaponReaches(self.bodyWas, self.bodyIs orelse return, hero, foe.HERO_R + 0.26 * self.scale)) return;
        foe.bill(self, h);
    }

    pub fn tryHit(self: *Spider, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        const d = mathx.maxF(0.5, self.scale);
        const heavy = foe.wounded(self, s, blade, .{ .light = 1.35 / d, .heavy = 2.1 / d });
        self.bloodBurst(s.contact, s.dir, if (heavy) GORE_HEAVY else GORE_LIGHT, if (heavy) GORE_SPD_HEAVY else GORE_SPD_LIGHT);
        sfx.world(if (self.role == .mother) .spider_hurt else .brood_hurt, self.pos);
        switch (s.reaction) {
            .death => {
                self.bloodBurst(s.contact, s.dir, GORE_DEATH, GORE_SPD_DEATH);
                self.enterDeath();
            },
            .heavy => self.enter(.stunheavy),
            .light => self.enter(.stunlight),
            .none => {},
        }
    }


    fn bloodBurst(self: *Spider, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32) void {
        foe.bloodSpray(self, at, dir, n, spd, GORE_SPRAY);
    }
    fn emitDrag(self: *Spider, dt: f32) void {
        if (self.role != .mother) return;
        const back = mathx.scaleV(self.fdir(), -1);
        const at = v3(self.pos.x + back.x * 0.9 * self.scale, self.pos.y + 0.03, self.pos.z + back.z * 0.9 * self.scale);
        const emitRate = 26.0;
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const B = comptime foe.Blast.of(foe.DUST_DRAG, 0.4, 0.8);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x + mathx.cosf(a) * 0.3 * self.scale, at.y, at.z + mathx.sinf(a) * 0.3 * self.scale),
                .v = v3((back.x * self.fxRng.range(0.2, 0.9) + self.fxRng.signed() * 0.3) * B.boost, self.fxRng.range(0.15, 0.7) * B.boost, (back.z * self.fxRng.range(0.2, 0.9) + self.fxRng.signed() * 0.3) * B.boost),
                .life = B.life(&self.fxRng),
                .r0 = self.fxRng.range(0.05, 0.11) * self.scale,
                .r1 = self.fxRng.range(0.16, 0.30) * self.scale,
                .col = DUST,
                .col1 = foe.DUST_THIN,
                .grav = foe.DUST_GRAV,
                .drag = foe.DUST_DRAG,
            });
        }
    }

    const PUFF = foe.Puff{
        .blast = foe.Blast.of(foe.DUST_DRAG, 0.32, 0.6),
        .spdLo = 0.5,
        .upLo = 0.5,
        .upHi = 2.0,
        .rLo = 0.05,
        .rHi = 0.11,
    };
    fn dustBurst(self: *Spider, c: rl.Vector3, n: i32, spd: f32, big: f32) void {
        foe.dustPuff(self, v3(c.x, c.y + 0.04, c.z), n, spd, big, PUFF);
    }

    fn emitDrool(self: *Spider, dt: f32, k: f32) void {
        const emitRate = (8.0 + 26.0 * k);
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const m = self.mouthWorld();
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(m.x + self.fxRng.signed() * 0.14 * self.scale, m.y + self.fxRng.range(-0.06, 0.16) * self.scale, m.z + self.fxRng.signed() * 0.14 * self.scale),
                .v = v3(self.fxRng.signed() * 0.2, self.fxRng.range(-0.4, 0.3), self.fxRng.signed() * 0.2),
                .life = self.fxRng.range(0.28, 0.5),
                .r0 = self.fxRng.range(0.025, 0.05) * self.scale,
                .r1 = 0.006,
                .col = VENOM,
                .col1 = VENOM_DARK,
                .grav = 5.0,
                .stretch = 0.035,
            });
        }
    }
    fn spitBurst(self: *Spider) void {
        const m = self.mouthWorld();
        const d = self.fdir();
        var i: i32 = 0;
        while (i < 10) : (i += 1) {
            const sp = self.fxRng.range(1.4, 3.2);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = m,
                .v = v3(d.x * sp + self.fxRng.signed() * 0.6, self.fxRng.range(0.2, 1.0), d.z * sp + self.fxRng.signed() * 0.6),
                .life = self.fxRng.range(0.24, 0.44),
                .r0 = self.fxRng.range(0.025, 0.045) * self.scale,
                .r1 = 0.01,
                .col = VENOM,
                .col1 = VENOM_DARK,
                .grav = 6.5,
                .stretch = 0.040,
                .splat = 2.6,
            });
        }
    }
    pub fn drawFx(self: *const Spider) void {
        foe.drawParticles(&self.parts);
    }


    fn resolveIdle(self: *Spider) void {
        const breathe = mathx.sinf(self.elapsed * 1.3 + self.seed * 6.0);
        self.crouch = -IDLE_BOB * breathe;
        self.rear = 0;
        self.pitch = 0;
        self.lift = 0;
        self.armSpread = 20.0 + 4.0 * breathe;
        self.armDrive = 0;
        const twitch = art.glance(self.elapsed * (if (self.role == .mother) @as(f32, 0.81) else 1.71), self.seed);
        self.bladeOpen = 0.12 + 0.09 * twitch;
        self.abdoPump = 0.055 * mathx.sinf(self.elapsed * 1.3 + self.seed * 6.0 - 0.72);
        self.fangs = 0.14 * @max(0, twitch);
    }
    fn resolveWalk(self: *Spider) void {
        self.crouch = 0.03 * mathx.sinf(self.gait * std.math.tau * 2.0);
        self.rear = 0;
        self.pitch = 0;
        self.lift = 0;
        self.armSpread = 14.0;
        self.armDrive = 0;
        self.bladeOpen = 0.2;
        self.abdoPump = 0.05 * mathx.sinf(self.gait * std.math.tau);
        self.fangs = 0;
    }
    fn resolveSpitWind(self: *Spider, dt: f32) void {
        const u = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.68, .v = 1 }, .{ .t = 1, .v = 1, .ease = .hold } }, self.t / SPIT_WINDUP);
        self.rear = u;
        self.crouch = -0.10 * u;
        self.pitch = -16.0 * u;
        self.armSpread = 12.0 + 52.0 * u;
        self.armDrive = 0;
        self.bladeOpen = 0.2 + 0.7 * u;
        self.abdoPump = 0.13 * u + 0.07 * u * mathx.sinf(self.t * 22.0);
        self.fangs = u;
        self.emitDrool(dt, u);
        if (self.fxRng.float() < dt * 34.0 * u) self.dustBurst(self.pos, 2, 1.0, 0.12);
    }
    fn resolveSpitThrow(self: *Spider) void {
        const u = mathx.clampF(self.t / SPIT_THROW, 0, 1);
        self.rear = 1.0 - 0.75 * u;
        self.crouch = -0.10 + 0.22 * u;
        self.pitch = -16.0 + 34.0 * u;
        self.armSpread = 64.0 - 18.0 * u;
        self.bladeOpen = 0.9;
        self.abdoPump = 0.13 * (1.0 - u);
        self.fangs = 1.0;
    }
    fn resolveBiteWind(self: *Spider, dt: f32) void {
        const dur: f32 = if (self.role == .mother) BITE_WINDUP else B_BITE_WINDUP;
        const u = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.68, .v = 1 }, .{ .t = 1, .v = 1, .ease = .hold } }, self.t / dur);
        self.rear = 0.45 * u;
        self.crouch = -0.06 * u;
        self.pitch = -8.0 * u;
        self.armSpread = 12.0 + 62.0 * u;
        self.armDrive = -0.35 * u;
        self.bladeOpen = 0.2 + 0.8 * u;
        self.abdoPump = 0.10 * u;
        self.fangs = u;
        if (self.role == .mother) self.emitDrool(dt, u * 0.6);
    }
    fn resolveBiteSnap(self: *Spider) void {
        const dur: f32 = if (self.role == .mother) BITE_SNAP else B_BITE_SNAP;
        const u = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.18, .v = 0, .ease = .hold }, .{ .t = 0.76, .v = 1, .ease = .accel }, .{ .t = 1, .v = 1.10, .ease = .decel } }, self.t / dur);
        self.rear = 0.45 * (1.0 - u);
        self.crouch = 0.14 * u;
        self.pitch = -8.0 + 22.0 * u;
        self.armSpread = 74.0 - 66.0 * u;
        self.armDrive = -0.35 + 1.35 * u;
        self.bladeOpen = 1.0 - 0.95 * u;
        self.fangs = 1.0;
        self.abdoPump = 0;
    }
    fn resolveRecover(self: *Spider) void {
        const dur = self.recoverDur();
        const u = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.16, .v = -0.10 }, .{ .t = 0.73, .v = 1.10 }, .{ .t = 1, .v = 1 } }, self.t / dur);
        self.rear = 0;
        self.crouch = 0.14 * (1.0 - u);
        self.pitch = 14.0 * (1.0 - u);
        self.armSpread = 8.0 + 12.0 * u;
        self.armDrive = 1.0 * (1.0 - u);
        self.bladeOpen = 0.05 + 0.2 * u;
        self.fangs = 1.0 - u;
        self.abdoPump = 0;
    }
    fn resolveLay(self: *Spider) void {
        const u = mathx.clampF(self.t / LAY_DUR, 0, 1);
        const swell = mathx.smoothstep(0, LAY_DROP, u);
        const after = mathx.smoothstep(LAY_DROP, 1.0, u);
        self.crouch = 0.42 * swell * (1.0 - 0.7 * after);
        self.rear = 0;
        self.pitch = 6.0 * swell;
        self.armSpread = 10.0 + 22.0 * swell;
        self.armDrive = 0;
        self.bladeOpen = 0.15;
        self.fangs = 0.2 * swell;
        self.abdoPump = 0.14 * swell + 0.09 * swell * mathx.sinf(self.t * 13.0) - 0.14 * after;
    }
    fn resolveStun(self: *Spider, heavy: bool) void {
        const u = mathx.clampF(self.t / combat.foeStunDur(heavy), 0, 1);
        const k = anim.keyAt(&.{ .{ .t = 0, .v = 0 }, .{ .t = 0.12, .v = 1, .ease = .decel }, .{ .t = 0.45, .v = 0.92 }, .{ .t = 0.82, .v = -0.10 }, .{ .t = 1, .v = 0 } }, u);
        const shake = mathx.sinf(self.t * (if (heavy) @as(f32, 26.0) else 34.0));
        self.crouch = (if (heavy) @as(f32, 0.62) else 0.34) * k;
        self.rear = 0;
        self.pitch = (if (heavy) @as(f32, 26.0) else 13.0) * k * (0.6 + 0.4 * shake);
        self.armSpread = (if (heavy) @as(f32, 78.0) else 52.0) * k;
        self.armDrive = -0.5 * k;
        self.bladeOpen = 0.9 * k;
        self.abdoPump = -0.25 * k;
        self.fangs = k;
        self.lift = 0;
    }
    fn resolveDeath(self: *Spider, dt: f32) void {
        const u = mathx.clampF(self.t / DEATH_DUR, 0, 1);
        const rearK = mathx.smoothstep(0, 0.10, u) * (1.0 - mathx.smoothstep(0.10, 0.30, u));
        const cramp = mathx.smoothstep(0.03, 0.30, u);
        const clench = mathx.smoothstep(0.55, 0.85, u);
        const f = mathx.clampF((u - 0.20) / 0.35, 0, 1);
        const fall = f * f;
        const sk = skinOf(self.role);
        const dir: f32 = if (self.seed > 0.5) 1.0 else -1.0;
        const rollMax = 186.0 + 10.0 * self.seed;
        const rollRest = 168.0 + 14.0 * self.seed;
        self.roll = dir * (rollMax * fall - (rollMax - rollRest) * mathx.smoothstep(0.55, 0.74, u));
        self.pitch = 26.0 * rearK + 5.0 * clench;
        self.rear = 0;
        self.crouch = 0.35 * cramp;
        self.legCurl = 0.55 * cramp + 0.45 * clench;
        // The ground arrives WITH the fall, not eased under it — and bodyDrop inverts with the frame, so the cramp's -0.30·crouch lifts the flipped body; the settle pays it back.
        self.settle = (deadRest(sk) * mathx.smoothstep(0.30, 0.54, u) - 0.30 * 0.35 * cramp * fall) * self.scale;
        self.armSpread = 46.0 * rearK - 30.0 * clench;
        self.armDrive = -0.4 * cramp - 0.5 * clench;
        self.bladeOpen = 0.9 * rearK - 0.6 * clench;
        self.abdoPump = 0.25 * rearK - 0.3 * clench;
        self.fangs = rearK;
        self.lift = 0;
        foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
    }
    fn resolvePlanted(self: *Spider) void {
        self.armDrive = 0;
    }
    fn resolveFlung(self: *Spider, u: f32) void {
        _ = u;
        self.armDrive = 0.6;
    }


    fn clawPoints(self: *const Spider, left: bool) [5]rl.Vector3 {
        var points = clawProfile(skinOf(self.role), if (left) 1 else -1);
        for (&points) |*point| point.* = foe.markOn(self.xf[if (left) BLADE_L else BLADE_R], point.*);
        return points;
    }

    fn clawsTouch(self: *const Spider, hero: rl.Vector3) bool {
        const now = self.clawIs orelse return false;
        for (0..2) |hand| {
            for (0..4) |i| {
                if (foe.weaponReaches(.{ self.clawWas[hand][i], self.clawWas[hand][i + 1] }, .{ now[hand][i], now[hand][i + 1] }, hero, foe.HERO_R + 0.085 * skinOf(self.role).clawLen * self.scale)) return true;
            }
        }
        return false;
    }

    fn plantedLeg(self: *const Spider, wx: *[NP]rl.Matrix, frame: rl.Matrix, hip: rl.Vector3, side: f32, i: usize, base: usize, fs: f32) void {
        const sk = skinOf(self.role);
        const shape = legShape(sk, side, i);
        const phase = @mod(self.gait + LEG_PHASE[i] + (if (side < 0) @as(f32, 0.5) else 0), 1);
        const swing = if (phase < 0.5) @as(f32, 0) else mathx.sinf((phase - 0.5) * std.math.tau);
        const stride = 0.25 - phase + mathx.smoothstep(0.5, 1, phase);
        const fan = mathx.radians(34.0 - @as(f32, @floatFromInt(i)) * 22.0);
        const tuck = if (self.role == .broodling) mathx.clampF(self.lift / (B_LEAP_APEX * self.scale), 0, 1) else 0;
        const out = @abs(shape.knee.x + shape.foot.x) * (0.90 - 0.20 * tuck);
        const foot = v3(side * (HIP_X + out * mathx.cosf(fan)), 0.010 + self.lift / @max(fs, 0.001) + 0.18 * sk.legScale * tuck + 0.16 * sk.legScale * swing * swing * self.walkBlend.v, hip.z + out * mathx.sinf(fan) + sk.stride * stride * self.walkBlend.v);
        const ground = mul3(scaleM(fs, fs, fs), ry(mathx.degrees(self.facing)), tr(self.pos.x, self.pos.y, self.pos.z));
        const root = foe.markOn(frame, hip);
        const target = foe.markOn(ground, foot);
        const hint = mathx.normV(foe.markOn(ry(mathx.degrees(self.facing)), v3(side, 2, 0)));
        const solved = mathx.twoBone(root, target, mathx.lenV(shape.knee) * fs, mathx.lenV(shape.foot) * fs, hint);
        const upper = rl.math.quaternionToMatrix(rl.math.quaternionFromVector3ToVector3(mathx.normV(shape.knee), mathx.normV(mathx.subV(solved.joint, root))));
        const lower = rl.math.quaternionToMatrix(rl.math.quaternionFromVector3ToVector3(mathx.normV(shape.foot), mathx.normV(mathx.subV(solved.end, solved.joint))));
        wx[FEMUR_0 + base + i] = mul3(scaleM(fs, fs, fs), upper, tr(root.x, root.y, root.z));
        wx[TIBIA_0 + base + i] = mul3(scaleM(fs, fs, fs), lower, tr(solved.joint.x, solved.joint.y, solved.joint.z));
    }
    pub fn pose(self: *Spider) void {
        if (!foe.posed(self)) return;
        defer self.poseStep = 0;
        {
            var target = [8]f32{ self.crouch, self.rear, self.pitch, self.abdoPump, self.armSpread, self.armDrive, self.bladeOpen, self.fangs };
            if (!self.poseSeated) self.poseSpring.seat(target);
            self.poseSpring.chase(&target, if (self.role == .mother) 12000 else 16000, 0.74, 0.94, self.poseStep);
            self.crouch = target[0]; self.rear = target[1]; self.pitch = target[2]; self.abdoPump = target[3];
            self.armSpread = target[4]; self.armDrive = target[5]; self.bladeOpen = target[6]; self.fangs = target[7];
            _ = self.walkBlend.step(if (self.gaitMoving) 1 else 0, 2500, 1, self.poseStep);
            self.poseSeated = true;
        }
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(0.24, self.scale, self.fade);
        const bodyDrop = -self.crouch * 0.30;
        const ride = self.pos.y + self.lift + sink + self.settle - rideDrop(self.role) * fs;
        const keel = mul3(tr(0, -BODY_Y, 0), rz(self.roll), tr(0, BODY_Y, 0));
        var frame = mul(
            mul(keel, scaleM(fs, fs, fs)),
            mul3(
                rx(self.pitch - self.rear * 22.0),
                ry(mathx.degrees(self.facing)),
                tr(self.pos.x, ride, self.pos.z),
            ),
        );
        const paths = FANG_PATHS[@intFromBool(self.role != .mother)];
        const jaws = [2]rl.Matrix{ fangPose(paths[0], 1, self.fangs), fangPose(paths[1], -1, self.fangs) };
        if (self.role == .mother and self.state != .dead) {
            const head = mul(tr(0, bodyDrop, 0), frame);
            var bottom = shellBottom(head, M_HEAD_CENTER, M_HEAD_RADII);
            for (paths, jaws) |points, jaw| {
                const xf = mul(jaw, head);
                for (points, [_]f32{ 0.073, 0.067, 0.041, 0.007 }) |point, radius| {
                    bottom = @min(bottom, foe.markOn(xf, point).y - radius * fs);
                }
            }
            frame.m13 += @max(0, self.pos.y + 0.012 * fs - bottom);
        }
        const legFrame = mul(
            mul(keel, scaleM(fs, fs, fs)),
            mul3(ry(mathx.degrees(self.facing)), tr(0, 0, 0), tr(self.pos.x, ride, self.pos.z)),
        );

        const sk = skinOf(self.role);
        var wx: [NP]rl.Matrix = undefined;
        wx[CEPHALO] = mul(tr(0, bodyDrop, 0), frame);
        wx[FANG_L] = mul(jaws[0], wx[CEPHALO]);
        wx[FANG_R] = mul(jaws[1], wx[CEPHALO]);
        const pump = 1.0 + self.abdoPump;
        const sway = self.walkBlend.v * mathx.sinf(self.gait * std.math.tau - 0.76) * (if (sk.matron) @as(f32, 8) else 5);
        wx[ABDOMEN] = place(v3(P_PEDICEL.x, P_PEDICEL.y + bodyDrop, P_PEDICEL.z), mul3(scaleM(pump, pump, pump), rx(-10.0 - 14.0 * self.abdoPump), ry(sway)), frame);
        if (self.state != .dead) {
            const bottom = shellBottom(wx[ABDOMEN], v3(0, abdoCentreY(sk), -sk.abdoR * 0.72), v3(sk.abdoR * 0.98, abdoHalfY(sk), sk.abdoR * 0.98));
            wx[ABDOMEN].m13 += @max(0, self.pos.y + DRAG_CLEAR * fs - bottom);
        }

        for ([_]f32{ 1, -1 }, [_]usize{ ARM_L, ARM_R }, [_]usize{ BLADE_L, BLADE_R }) |sgn, ai, bi| {
            const sh = v3(sgn * P_SHOULDER.x, P_SHOULDER.y + bodyDrop, P_SHOULDER.z);
            const ph = self.elapsed * FLAIL_HZ + (if (sgn > 0) @as(f32, 0.0) else 1.9) + self.seed * 5.0;
            const wave = mathx.sinf(ph);
            const wave2 = mathx.sinf(ph * 1.37 + 0.7);
            const motion: f32 = if (self.state == .dead) 0 else if (sk.matron) 0.18 else 0.30;
            const spread = self.armSpread + FLAIL_SPREAD * wave * motion;
            const lift = sk.armLift + 0.55 * spread - 34.0 * self.armDrive + FLAIL_LIFT * wave2 * motion;
            wx[ai] = place(sh, mul3(rz(sgn * lift), ry(-sgn * spread * 0.7), rx(-14.0 * self.armDrive)), frame);
            wx[bi] = place(v3(sgn * P_WRIST.x, P_WRIST.y, P_WRIST.z), ry(sgn * (-8.0 + 46.0 * self.bladeOpen)), wx[ai]);
        }

        for ([_]f32{ 1, -1 }, [_]usize{ 0, NLEG }) |sgn, base| {
            for (0..NLEG) |i| {
                const ph = self.gait + LEG_PHASE[i] + (if (sgn < 0) @as(f32, 0.5) else 0.0);
                const c = mathx.cosf(ph * std.math.tau);
                const s = mathx.sinf(ph * std.math.tau);
                const lift = mathx.maxF(0, s);
                const hip = v3(sgn * HIP_X, P_SHOULDER.y - 0.02 + bodyDrop, HIP_Z0 - @as(f32, @floatFromInt(i)) * HIP_DZ);
                if (self.state != .dead) {
                    self.plantedLeg(&wx, frame, hip, sgn, i, base, fs);
                    continue;
                }
                const fan = 34.0 - @as(f32, @floatFromInt(i)) * 22.0;
                const swing = fan + c * STEP_SWING;
                const knee = KNEE_REST - 26.0 * lift - 16.0 * self.crouch;
                wx[FEMUR_0 + base + i] = place(hip, mul(ry(-sgn * swing), rz(-sgn * (STEP_LIFT * lift - 26.0 * self.crouch + CURL_FEMUR * self.legCurl))), legFrame);
                const kneeOff = legShape(sk, sgn, i).knee;
                wx[TIBIA_0 + base + i] = place(kneeOff, rz(sgn * (knee * 0.42 + CURL_KNEE * self.legCurl)), wx[FEMUR_0 + base + i]);
            }
        }
        self.xf = wx;
        {
            const points = [2][5]rl.Vector3{ self.clawPoints(true), self.clawPoints(false) };
            self.clawWas = self.clawIs orelse points;
            self.clawIs = points;
            const body = [2]rl.Vector3{
                foe.markOn(self.xf[CEPHALO], v3(0, BODY_Y + 0.02, -0.12)),
                foe.markOn(self.xf[CEPHALO], v3(0, BODY_Y + 0.02, 0.50)),
            };
            self.bodyWas = self.bodyIs orelse body;
            self.bodyIs = body;
        }
    }

    pub fn draw(self: *const Spider, model: *const Model) void {
        model.draw(self.role, &self.xf, self.eyesHot());
    }
};


pub const CAP = ROLE_KIND.len * wf.MAX_PER_KIND;
const SAC_REUSE: usize = 8;
pub const SAC_CAP = wf.MAX_PER_KIND + MAX_SACS * SAC_REUSE;

comptime {
    std.debug.assert(MAX_SACS >= 1 and SAC_REUSE >= 1);
}

pub const Brood = struct {
    model: Model,
    band: [CAP]Spider = undefined,
    n: usize = 0,
    sacs: [SAC_CAP]Sac = undefined,
    nsacs: usize = 0,
    pools: [POOL_CAP]Pool = [_]Pool{.{}} ** POOL_CAP,
    soak: foe.Soak = .{},
    hatches: u32 = 0,
    bursts: u32 = 0,
    burstsFrame: u32 = 0,
    hatchRng: mathx.Rng = mathx.Rng.init(6113),

    pub fn init(shader: rl.Shader) Brood {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Brood) []Spider {
        return self.band[0..self.n];
    }
    pub fn liveConst(self: *const Brood) []const Spider {
        return self.band[0..self.n];
    }
    pub fn liveSacs(self: *Brood) []Sac {
        return self.sacs[0..self.nsacs];
    }
    pub fn liveSacsConst(self: *const Brood) []const Sac {
        return self.sacs[0..self.nsacs];
    }
    pub fn liveExtraConst(self: *const Brood) []const Sac {
        return self.liveSacsConst();
    }

    pub fn reset(self: *Brood, m: *const wf.Map) void {
        self.clearSacs();
        for (m.foes[0..m.nfoes]) |h| {
            if (h.kind != .brood_sac or self.nsacs >= SAC_CAP) continue;
            self.sacs[self.nsacs] = Sac.lay(v3(h.x, caves.homeY(m, h.x, h.z, h.under), h.z), h.seed, h.scale);
            self.sacs[self.nsacs].win.when = h.window();
            self.nsacs += 1;
        }
        foe.resetRoles(Spider, Role, &self.band, &self.n, m, roleOf);
    }
    fn clearSacs(self: *Brood) void {
        self.nsacs = 0;
        self.hatches = 0;
        self.bursts = 0;
        self.burstsFrame = 0;
        self.pools = [_]Pool{.{}} ** POOL_CAP;
        self.hatchRng = mathx.Rng.init(6113);
    }
    pub fn clear(self: *Brood) void {
        self.n = 0;
        self.clearSacs();
    }

    pub fn splash(self: *Brood, at: rl.Vector3) void {
        var oldest: usize = 0;
        for (&self.pools, 0..) |*p, i| {
            if (!p.live) {
                p.* = Pool.splash(at, @as(f32, @floatFromInt(i)) * 0.37 + at.x * 0.11);
                sfx.world(.acid_splash, at);
                return;
            }
            if (p.t > self.pools[oldest].t) oldest = i;
        }
        self.pools[oldest] = Pool.splash(at, at.x * 0.11 + at.z * 0.07);
        sfx.world(.acid_splash, at);
    }

    pub fn burn(self: *Brood, dt: f32, hero: rl.Vector3) f32 {
        return self.soak.step(self.burning(hero), dt, ACID_BUILD);
    }
    pub fn burning(self: *const Brood, hero: rl.Vector3) bool {
        for (&self.pools) |*p| {
            if (p.covers(hero)) return true;
        }
        return false;
    }

    pub fn setShader(self: *Brood, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Brood, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Brood) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn draw(self: *const Brood, scene: ?*gfx.Scene) void {
        for (&self.pools) |*p| {
            if (p.live) rl.drawMesh(self.model.pool, self.model.mat, p.xform());
        }
        foe.drawGroup(self.liveSacsConst(), &self.model, scene);
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Brood) void {
        for (self.liveConst()) |*s| s.drawFx();
        for (self.liveSacsConst()) |*s| s.drawFx();
        for (&self.pools) |*p| p.drawFx();
    }

    pub fn pierce(self: *Brood, blade: foe.Blade) bool {
        var hit = false;
        for (self.liveSacs()) |*s| {
            if (!s.standing()) continue;
            const before = s.hits;
            s.tryHit(blade);
            if (s.hits == before) continue;
            hit = true;
            if (!blade.through) return true;
        }
        return foe.pierceGroup(self.live(), blade) or hit;
    }
    pub fn anyDied(self: *const Brood) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn totalHits(self: *const Brood) u32 {
        var n: u32 = 0;
        for (self.liveConst()) |*s| n += s.hits;
        for (self.liveSacsConst()) |*s| n += s.hits;
        return n;
    }
    pub fn aliveCount(self: *const Brood) u32 {
        return foe.aliveCount(self.liveConst());
    }
    pub fn soulsDropped(self: *const Brood) u32 {
        return foe.soulsEach(self.liveConst()) + self.burstsFrame * SAC_SOULS;
    }

    fn standingFor(self: *const Brood, at: rl.Vector3) usize {
        var n: usize = 0;
        for (self.liveSacsConst()) |*s| {
            if (s.standing() and mathx.distXZ(s.pos, at) <= M_GUARD_R * 2.0) n += 1;
        }
        return n;
    }
    fn clutchOf(self: *const Brood, at: rl.Vector3) ?rl.Vector3 {
        var sum = mathx.zero3;
        var n: f32 = 0;
        for (self.liveSacsConst()) |*s| {
            if (!s.standing() or mathx.distXZ(s.pos, at) > M_GUARD_R * 2.0) continue;
            sum = mathx.addV(sum, s.pos);
            n += 1;
        }
        if (n == 0) return null;
        return mathx.scaleV(sum, 1.0 / n);
    }

    fn addSac(self: *Brood, at: rl.Vector3, seed: f32, scale: f32) void {
        foe.seatInto(Sac, &self.sacs, &self.nsacs, Sac.lay(at, seed, scale));
    }

    /// NOT `summonInto`: a hatched broodling is not roused, so it meets him on its own senses like anything else
    /// already standing on the field.
    fn addBroodling(self: *Brood, at: rl.Vector3, faceYaw: f32, seed: f32) void {
        var b = Spider.spawnAs(.broodling, at, faceYaw, 1.0, seed);
        foe.armStats(&b, .broodling);
        foe.seatInto(Spider, &self.band, &self.n, b);
    }

    pub fn update(
        self: *Brood,
        dt: f32,
        hero: rl.Vector3,
        bounds: f32,
        blade: foe.Blade,
        ctx: anytype,
        comptime spit: fn (@TypeOf(ctx), rl.Vector3, *const foe.Threat) void,
    ) ?foe.Blow {
        for (&self.pools) |*p| p.update(dt);
        self.burstsFrame = 0; // the one-frame half of `bursts`, cleared at the TOP (`justDied`'s law)
        var s: usize = 0;
        while (s < self.nsacs) : (s += 1) {
            const sac = &self.sacs[s];
            const at = sac.pos;
            const seed = sac.seed;
            const split = sac.update(dt, blade);
            if (sac.killed and !sac.counted) {
                sac.counted = true;
                self.bursts += 1;
                self.burstsFrame += 1;
            }
            if (!split) continue;
            self.hatches += 1;
            var k: usize = 0;
            while (k < PER_SAC) : (k += 1) {
                const a = self.hatchRng.angle();
                const rr = self.hatchRng.range(0.35, 0.8);
                const born = v3(at.x + mathx.cosf(a) * rr, at.y, at.z + mathx.sinf(a) * rr);
                self.addBroodling(born, a, seed + @as(f32, @floatFromInt(k)) * 0.137);
                sfx.world(.brood_screech, born);
            }
        }

        for (self.live()) |*m| {
            if (m.role != .mother) continue;
            m.guard = self.clutchOf(m.pos);
            m.layWanted = self.standingFor(m.pos) < MAX_SACS;
        }

        var blow: ?foe.Blow = null;
        var i: usize = 0;
        while (i < self.n) : (i += 1) {
            const sp = &self.band[i];
            switch (sp.update(dt, sp.threat.aim(hero), bounds, blade)) {
                .none => {},
                .spit => |from| spit(ctx, from, &sp.threat),
                .lay => |at| self.addSac(at, sp.seed + sp.elapsed, sp.scale / M_SCALE),
            }
            if (sp.heroHit) |h| foe.worseBlow(&blow, h, sp.pos, &sp.threat);
        }
        return blow;
    }
};


test "the roles ARE the map's foe kinds, by name" {
    try std.testing.expectEqual(Role.mother, roleOf(.brood_mother).?);
    try std.testing.expectEqual(Role.broodling, roleOf(.broodling).?);
    try std.testing.expectEqual(wf.FoeKind.brood_mother, kindOf(.mother));
    try std.testing.expect(roleOf(.toad) == null);
    try std.testing.expect(roleOf(.slinger) == null);
}

test "HER BITE IS AN INSTANT FROM BEING CAUGHT, and nothing else of hers is catchable at all" {
    try std.testing.expect(PARRY_LEAD > 0);
    try std.testing.expect(PARRY_LEAD < BITE_WINDUP * 0.4);

    var m = Spider.spawnAs(.mother, mathx.ground(0, 0), 0, 1.0, 0.0);
    const step = 1.0 / 600.0;
    var open: f32 = -1;
    var shut: f32 = -1;
    var elapsed: f32 = 0;
    m.throwing = false;
    while (elapsed <= BITE_WINDUP + BITE_SNAP) : (elapsed += step) {
        if (elapsed > BITE_WINDUP) {
            m.state = .strike;
            m.t = elapsed - BITE_WINDUP;
        } else {
            m.state = .windup;
            m.t = elapsed;
        }
        if (m.parryable() != null) {
            if (open < 0) open = elapsed;
            shut = elapsed;
        }
    }
    try std.testing.expect(open > 0);
    try std.testing.expectApproxEqAbs(BITE_WINDUP + BITE_SNAP * 0.18, shut, 2.0 * step);
    try std.testing.expectApproxEqAbs(PARRY_LEAD, shut - open, 3.0 * step);

    m.throwing = true;
    m.state = .windup;
    m.t = SPIT_WINDUP - PARRY_LEAD * 0.5;
    try std.testing.expect(m.parryable() == null);
    m.throwing = false;
    for ([_]State{ .idle, .walk, .recover, .lay, .leap, .stunlight, .stunheavy, .dead }) |s| {
        m.state = s;
        m.t = 0;
        try std.testing.expect(m.parryable() == null);
    }
    var b = Spider.spawnAs(.broodling, mathx.ground(0, 0), 0, 1.0, 0.0);
    for ([_]State{ .windup, .strike, .leap }) |s| {
        b.state = s;
        b.t = B_BITE_WINDUP - PARRY_LEAD * 0.5;
        try std.testing.expect(b.parryable() == null);
    }
}

test "A CAUGHT BITE NEVER REACHES HIM, and the second catch is the punish window" {
    var m = Spider.spawnAs(.mother, mathx.ground(0, 0), 0, 1.0, 0.0);
    const hero = v3(0, 0, 1.4);
    m.throwing = false;
    m.state = .windup;
    m.t = BITE_WINDUP - PARRY_LEAD * 0.5;
    m.parry = .{ .live = true, .at = hero, .facing = 0 };
    m.takeParry();
    try std.testing.expect(!m.parried and m.state == .windup);
    m.parry = .{ .live = true, .at = hero, .facing = std.math.pi };
    m.takeParry();
    try std.testing.expect(!m.parried and m.parry.pending != null);
    for (0..20) |_| {
        _ = m.update(1.0 / 60.0, hero, 200, .{});
        try std.testing.expect(m.heroHit == null);
        if (m.parried) break;
    }
    try std.testing.expect(m.parried);
    try std.testing.expect(m.state == .stunlight or m.state == .stunheavy);
    try std.testing.expect(!m.heroLatch);
    try std.testing.expect(m.biteCd > 0);
}

test "SHE HOLDS THE CLUTCH: past her guard radius she stops closing and spits" {
    try std.testing.expect(M_SPIT_MAX + 2 < M_AGGRO);
    try std.testing.expectEqual(MChoice.hold, classifyMother(M_SPIT_MAX + 2, M_SCALE, M_GUARD_R + 1, true, true, false, false));
    try std.testing.expectEqual(MChoice.spit, classifyMother(M_SPIT_MAX - 1, M_SCALE, M_GUARD_R + 1, true, true, false, false));
    try std.testing.expectEqual(MChoice.close, classifyMother(M_SPIT_MAX + 2, M_SCALE, 1.0, true, true, false, false));
}

test "her order of business: teeth first, then eggs, then the spit" {
    try std.testing.expectEqual(MChoice.bite, classifyMother(M_BITE_R - 0.2, M_SCALE, 0, true, true, true, false));
    try std.testing.expectEqual(MChoice.close, classifyMother(M_BITE_R * 1.2, M_SCALE, 0, false, false, true, false));
    try std.testing.expectEqual(MChoice.lay, classifyMother(8.0, M_SCALE, 0, true, true, true, false));
    try std.testing.expectEqual(MChoice.spit, classifyMother(8.0, M_SCALE, 0, true, true, false, false));
    try std.testing.expectEqual(MChoice.close, classifyMother(M_SPIT_MIN - 0.5, M_SCALE, 0, true, true, false, false));
    try std.testing.expectEqual(MChoice.hold, classifyMother(M_AGGRO + 1, M_SCALE, 0, true, true, true, false));
}

test "range bands are ordered and sit inside her senses" {
    try std.testing.expect(M_BITE_R < M_SPIT_MIN);
    try std.testing.expect(M_SPIT_MIN < M_SPIT_MAX);
    try std.testing.expect(M_SPIT_MAX < M_AGGRO);
    try std.testing.expect(B_BITE_R < B_LEAP_MIN);
    try std.testing.expect(B_LEAP_MIN < B_LEAP_MAX);
    try std.testing.expect(B_LEAP_MAX < B_AGGRO);
}

test "A HATCHLING IS WIMPY AND FAST, and she is neither" {
    const light = heromod.ATK_LIGHT_HIT;
    try std.testing.expect(B_HP > light.dmg and B_HP <= light.dmg * 2);
    try std.testing.expect(B_HP < heromod.ATK_HEAVY_HIT.dmg);
    try std.testing.expect(B_POISE < light.poise);
    try std.testing.expect(M_POISE > light.poise);
    try std.testing.expect(B_LEAP_HIT.dmg > B_BITE_HIT.dmg);
    try std.testing.expect(B_LEAP_HIT.dmg < heromod.HP_MAX * 0.1);
    try std.testing.expect(M_SPEED < heromod.WALK_SPEED_BANK);
    try std.testing.expect(B_SPEED > heromod.WALK_SPEED_BANK);
    try std.testing.expect(B_SPEED > M_SPEED * 2.0);
}

test "the broodling pounces only from its band, and bites what is on top of it" {
    try std.testing.expectEqual(BChoice.leap, classifyBroodling((B_LEAP_MIN + B_LEAP_MAX) * 0.5, B_SCALE, true, true, false));
    try std.testing.expectEqual(BChoice.chase, classifyBroodling((B_LEAP_MIN + B_LEAP_MAX) * 0.5, B_SCALE, false, true, false));
    try std.testing.expectEqual(BChoice.chase, classifyBroodling(B_LEAP_MAX + 2, B_SCALE, true, true, false));
    try std.testing.expectEqual(BChoice.bite, classifyBroodling(B_BITE_R - 0.1, B_SCALE, true, true, false));
    try std.testing.expectEqual(BChoice.idle, classifyBroodling(B_AGGRO + 1, B_SCALE, true, true, false));
}

test "A SAC RIPENS, THEN SPLITS — and a cut one never does" {
    var s = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    try std.testing.expect(s.standing());
    try std.testing.expectApproxEqAbs(@as(f32, 0), s.swell(), 1e-5);
    var t: f32 = 0;
    var split = false;
    while (t < SAC_HATCH - 0.1) : (t += 1.0 / 60.0) {
        if (s.update(1.0 / 60.0, .{})) split = true;
    }
    try std.testing.expect(!split);
    try std.testing.expect(s.swell() > 0.95);
    while (t < SAC_HATCH + 0.2) : (t += 1.0 / 60.0) {
        if (s.update(1.0 / 60.0, .{})) split = true;
    }
    try std.testing.expect(split);
    try std.testing.expect(!s.standing());

    var k = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    const shaft = foe.Blade{
        .active = true,
        .pierce = true,
        .r = 0.3,
        .a = mathx.addV(k.centerWorld(), v3(0, 0, 1)),
        .b = mathx.addV(k.centerWorld(), v3(0, 0, -0.1)),
        .hit = .{ .dmg = SAC_HP + 1 },
    };
    k.tryHit(shaft);
    try std.testing.expect(k.killed);
    try std.testing.expect(!k.standing());
    t = 0;
    while (t < SAC_HATCH * 2) : (t += 1.0 / 60.0) {
        try std.testing.expect(!k.update(1.0 / 60.0, .{}));
    }
    try std.testing.expect(!k.hatched);
}

test "a placed sac waits for its hour before it can hatch or take a blow" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    m.blank("hours");
    m.foes[0] = .{ .kind = .brood_sac, .x = 0, .z = 0, .when = .night };
    m.nfoes = 1;
    const b = try std.testing.allocator.create(Brood);
    defer std.testing.allocator.destroy(b);
    b.* = .{ .model = undefined };
    b.reset(m);
    const s = &b.liveSacs()[0];
    s.win.in = foe.Win.shareOf(s.win.when, 1);
    try std.testing.expect(!s.standing() and foe.corporeal(s));
    try std.testing.expect(b.clutchOf(s.pos) == null);
    const at = s.centerWorld();
    const blade = foe.Blade{ .active = true, .pierce = true, .a = at, .b = at, .hit = .{ .dmg = SAC_HP + 1 } };
    try std.testing.expect(!b.pierce(blade));
    s.t = SAC_HATCH - 0.01;
    try std.testing.expect(!s.update(0.02, blade));
    s.win.in = foe.Win.shareOf(s.win.when, 0);
    try std.testing.expect(s.standing());
    try std.testing.expect(s.update(0.02, .{}));
    try std.testing.expect(Sac.lay(at, 0, 1).standing());
}

test "A SAC IS A TARGET, and answers everything a target has to answer" {
    var s = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    try std.testing.expectEqual(wf.FoeKind.brood_sac, s.kind());
    try std.testing.expect(s.alive() and !s.dying() and !s.staggered());
    try std.testing.expect(s.lockPoint().y > s.pos.y);
    try std.testing.expect(s.topWorld().y > s.lockPoint().y);
    try std.testing.expect(s.bodyR() > 0);
    try std.testing.expectApproxEqAbs(@as(f32, SAC_R * 0.72), s.hurtRadius(), 1e-5);
    s.killed = true;
    try std.testing.expect(s.dying());
}

test "A STRUCK SAC'S BAR GOES AWAY AGAIN — its vitals actually run" {
    var s = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    try std.testing.expect(s.vit.sinceHurt > 100.0);
    s.tryHit(.{
        .active = true,
        .pierce = true,
        .r = 0.3,
        .a = mathx.addV(s.centerWorld(), v3(0, 0, 1)),
        .b = mathx.addV(s.centerWorld(), v3(0, 0, -0.1)),
        .hit = heromod.ATK_LIGHT_HIT,
    });
    try std.testing.expect(s.standing() and s.vit.sinceHurt == 0);
    var t: f32 = 0;
    while (t < 1.0) : (t += 1.0 / 60.0) _ = s.update(1.0 / 60.0, .{});
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), s.vit.sinceHurt, 0.05);
}

test "a hatchling's recovery is its OWN length, not its mother's" {
    var b = Spider.spawnAs(.broodling, mathx.ground(0, 0), 0, 1.0, 0.4);
    try std.testing.expectApproxEqAbs(B_BITE_RECOVER, b.recoverDur(), 1e-6);
    var m = Spider.spawnAs(.mother, mathx.ground(0, 0), 0, 1.0, 0.4);
    try std.testing.expectApproxEqAbs(BITE_RECOVER, m.recoverDur(), 1e-6);
    m.throwing = true;
    try std.testing.expectApproxEqAbs(SPIT_RECOVER, m.recoverDur(), 1e-6);
}

test "a sac takes a few blows, not one — it is a target, not a balloon" {
    var s = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    const light = foe.Blade{
        .active = true,
        .pierce = true,
        .r = 0.3,
        .a = mathx.addV(s.centerWorld(), v3(0, 0, 1)),
        .b = mathx.addV(s.centerWorld(), v3(0, 0, -0.1)),
        .hit = heromod.ATK_LIGHT_HIT,
    };
    s.tryHit(light);
    try std.testing.expect(!s.killed);
    try std.testing.expect(s.standing());
    s.tryHit(light);
    try std.testing.expect(s.killed);
}

test "THE GLOB IS NOT THE WEAPON, THE METER IS: a hit is cheap, standing in it is not" {
    try std.testing.expect(M_SPIT_HIT.raw() < M_BITE_HIT.raw() * 0.15);
    try std.testing.expect(M_SPIT_HIT.stance == 0);
    try std.testing.expect(M_SPIT_BUILD * 3.0 >= combat.POISON_MAX);
    try std.testing.expect(M_SPIT_BUILD * 2.0 < combat.POISON_MAX);
    try std.testing.expect(ACID_BUILD > M_SPIT_BUILD * 0.8);
    try std.testing.expect(combat.POISON_MAX / ACID_BUILD < 3.0);
}

test "HER VENOM IS ONE FLUID: the spit and the puddle fill the SAME meter" {
    const P = combat.ailRow(.poison);
    var psn = combat.Status{};
    psn.add(P, M_SPIT_BUILD);
    const oneGlob = psn.frac(P);
    try std.testing.expect(oneGlob > 0.3 and !psn.active());
    psn.add(P, M_SPIT_BUILD);
    psn.add(P, M_SPIT_BUILD);
    _ = psn.tick(P, 1.0 / 60.0, 70);
    try std.testing.expect(psn.active());

    const b = try std.testing.allocator.create(Brood);
    defer std.testing.allocator.destroy(b);
    b.* = .{ .model = undefined };
    b.clear();
    const at = mathx.ground(0, 0);
    b.pools[0] = Pool.splash(at, 0.5);
    var t: f32 = 0;
    while (t < ACID_SPREAD * 2) : (t += 1.0 / 60.0) b.pools[0].update(1.0 / 60.0);
    var floor = combat.Status{};
    t = 0;
    while (t < 3.0 and !floor.active()) : (t += 1.0 / 60.0) {
        floor.add(P, b.burn(1.0 / 60.0, at));
        _ = floor.tick(P, 1.0 / 60.0, 70);
    }
    try std.testing.expect(floor.active());
    try std.testing.expect(t < 3.0);
}

test "A FIRE ARROW IS FOR THE CLUTCH: silk burns where the mother mostly shrugs it off" {
    const tipped = heromod.fireTipped(heromod.BOW_AIMED_HIT);
    var sac = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    var mother = Spider.spawnAs(.mother, mathx.ground(0, 0), 0, 1.0, 0.5);
    try std.testing.expect(sac.vit.damageFrom(tipped) > mother.vit.damageFrom(tipped));
    try std.testing.expectApproxEqAbs(sac.vit.damageFrom(heromod.BOW_AIMED_HIT), mother.vit.damageFrom(heromod.BOW_AIMED_HIT), 1e-5);
    try std.testing.expectApproxEqAbs(combat.RES_CAP, mother.vit.res.at(.chaos), 1e-5);
}

test "A BURST SAC PAYS, ONCE — and a sac that hatched pays nothing" {
    const Nowt = struct {
        fn spit(_: *@This(), _: rl.Vector3, _: *const foe.Threat) void {}
    };
    var ctx = Nowt{};
    const b = try std.testing.allocator.create(Brood);
    defer std.testing.allocator.destroy(b);
    b.* = .{ .model = undefined };
    b.clear();
    b.sacs[0] = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    b.nsacs = 1;
    const far = mathx.ground(400, 400);

    const cut = foe.Blade{
        .active = true,
        .r = 0.3,
        .a = mathx.addV(b.sacs[0].centerWorld(), v3(0, 0, 1)),
        .b = mathx.addV(b.sacs[0].centerWorld(), v3(0, 0, -0.1)),
        .hit = .{ .dmg = SAC_HP + 1 },
    };
    _ = b.update(1.0 / 60.0, far, 400, cut, &ctx, Nowt.spit);
    try std.testing.expect(b.sacs[0].killed);
    try std.testing.expectEqual(SAC_SOULS, b.soulsDropped());

    _ = b.update(1.0 / 60.0, far, 400, .{}, &ctx, Nowt.spit);
    try std.testing.expectEqual(@as(u32, 0), b.soulsDropped());
    try std.testing.expectEqual(@as(u32, 1), b.bursts);

    b.clear();
    b.sacs[0] = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    b.nsacs = 1;
    var t: f32 = 0;
    var paid: u32 = 0;
    while (t < SAC_HATCH + 0.2) : (t += 1.0 / 60.0) {
        _ = b.update(1.0 / 60.0, far, 400, .{}, &ctx, Nowt.spit);
        paid += b.soulsDropped();
    }
    try std.testing.expect(b.hatches > 0);
    try std.testing.expectEqual(@as(u32, 0), paid);

    b.clear();
    b.sacs[0] = Sac.lay(mathx.ground(0, 0), 0.5, 1.0);
    b.nsacs = 1;
    try std.testing.expect(b.pierce(foe.shaftThrough(b.sacs[0].centerWorld(), .{ .dmg = SAC_HP + 1 })));
    try std.testing.expect(b.sacs[0].killed);
    paid = 0;
    for (0..3) |_| {
        _ = b.update(1.0 / 60.0, far, 400, .{}, &ctx, Nowt.spit);
        paid += b.soulsDropped();
    }
    try std.testing.expectEqual(SAC_SOULS, paid);
    try std.testing.expectEqual(@as(u32, 1), b.bursts);
}

test "a pool spreads, DOSES while he stands in it, thins out and stops" {
    const b = try std.testing.allocator.create(Brood);
    defer std.testing.allocator.destroy(b);
    b.* = .{ .model = undefined };
    b.clear();
    const at = mathx.ground(0, 0);
    b.pools[0] = Pool.splash(at, 0.5);
    try std.testing.expect(b.pools[0].radius() < ACID_R);
    var t: f32 = 0;
    while (t < ACID_SPREAD * 2) : (t += 1.0 / 60.0) b.pools[0].update(1.0 / 60.0);
    try std.testing.expectApproxEqAbs(ACID_R, b.pools[0].radius(), 1e-4);
    try std.testing.expect(b.burning(at));
    try std.testing.expect(!b.burning(mathx.ground(ACID_R + 1, 0)));

    var dosed: f32 = 0;
    t = 0;
    while (t < 1.0) : (t += 1.0 / 60.0) dosed += b.burn(1.0 / 60.0, at);
    try std.testing.expectApproxEqAbs(ACID_BUILD * (1.0 + foe.ENTRY_BOLUS), dosed, 0.7);
    const fresh = try std.testing.allocator.create(Brood);
    defer std.testing.allocator.destroy(fresh);
    fresh.* = .{ .model = undefined };
    fresh.clear();
    fresh.pools[0] = b.pools[0];
    const first = fresh.burn(1.0 / 60.0, at);
    try std.testing.expect(first > ACID_BUILD / 60.0 * 5.0);
    try std.testing.expectEqual(@as(f32, 0), b.burn(1.0 / 60.0, mathx.ground(50, 50)));

    t = 0;
    while (t < ACID_LIFE + 0.2) : (t += 1.0 / 60.0) b.pools[0].update(1.0 / 60.0);
    try std.testing.expect(!b.pools[0].burning());
    try std.testing.expectEqual(@as(f32, 0), b.burn(1.0, at));
}

test "she cannot outstay her own leash, and one shaft still rouses her" {
    var m = Spider.spawnAs(.mother, mathx.ground(0, 0), 0, 1.0, 0.3);
    try std.testing.expect(!m.leash.roused());
    const shaft = foe.Blade{
        .active = true,
        .pierce = true,
        .r = 0.3,
        .a = mathx.addV(m.centerWorld(), v3(0, 0, 2)),
        .b = mathx.addV(m.centerWorld(), v3(0, 0, -0.2)),
        .hit = .{ .dmg = 5 },
    };
    m.tryHit(shaft);
    try std.testing.expect(m.hits == 1);
    try std.testing.expect(m.leash.roused());
}

test "NO ATTACK COMES OUT OF NOWHERE: both ages telegraph before they can hurt" {
    try std.testing.expect(SPIT_WINDUP >= foe.TELL_MIN);
    try std.testing.expect(BITE_WINDUP >= foe.TELL_MIN);
    try std.testing.expect(B_BITE_WINDUP >= foe.TELL_MIN);
    try std.testing.expect(B_LEAP_COIL >= foe.TELL_MIN);
    try std.testing.expect(BITE_WINDUP > B_BITE_WINDUP);
}

test "THE WOUND OPENS: five frames on, the ichor is a spray across the throw and not one blob" {
    var pool = [_]Particle{.{}} ** SPIDER_PARTS;
    const at = v3(0, 0.5, 0);
    const dir = v3(1, 0, 0);
    for ([_]struct { name: []const u8, n: i32, spd: f32 }{
        .{ .name = "light", .n = GORE_LIGHT, .spd = GORE_SPD_LIGHT },
        .{ .name = "heavy", .n = GORE_HEAVY, .spd = GORE_SPD_HEAVY },
    }) |b| {
        const m = foe.measureSpray(&pool, GORE_SPRAY, at, dir, b.n, b.spd, 1.0, 0xB10D, 5.0 / 60.0, 0);
        std.debug.print("\n  brood {s}: {d} motes, opens {d:.2} m across the throw, reaches {d:.2} m, {d} stains, all down by {d:.2} s\n", .{ b.name, m.motes, m.open, m.reach, m.splats, m.sink });
        try std.testing.expect(m.open > 0.32);
        try std.testing.expect(m.splats * 2 >= m.motes);
    }
}

test "NEITHER OF THEM WALKS INTO A FLAME: she answers at range, the young just back off, and both still bite" {
    const mid = (M_SPIT_MIN + M_SPIT_MAX) * 0.5;
    try std.testing.expectEqual(MChoice.spit, classifyMother(mid, M_SCALE, 0, true, true, false, true));
    try std.testing.expectEqual(MChoice.shirk, classifyMother(mid, M_SCALE, 0, false, true, false, true));
    try std.testing.expectEqual(MChoice.shirk, classifyMother(M_SPIT_MIN - 0.5, M_SCALE, 0, true, true, false, true));
    try std.testing.expectEqual(MChoice.bite, classifyMother(M_BITE_R - 0.2, M_SCALE, 0, true, true, false, true));

    const reach = (B_BITE_R + B_LEAP_MIN) * 0.5;
    try std.testing.expectEqual(BChoice.shirk, classifyBroodling(reach, B_SCALE, true, true, true));
    try std.testing.expectEqual(BChoice.shirk, classifyBroodling((B_LEAP_MIN + B_LEAP_MAX) * 0.5, B_SCALE, true, true, true));
    try std.testing.expectEqual(BChoice.bite, classifyBroodling(B_BITE_R - 0.1, B_SCALE, true, true, true));
    try std.testing.expect(foe.SHY_SHARE < 1.0);
}

test "mother scythes make actual contact at the chosen bite range" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1, 1.8 }) |size| {
            var m = Spider.spawnAs(.mother, mathx.zero3, 0, size, 0.3);
            m.throwing = false;
            m.enter(.windup);
            const hero = v3(0, 0, foe.triggerBand(M_BITE_R, M_SCALE, m.scale) - 0.04);
            var hit = false;
            for (0..240) |_| {
                _ = m.update(1 / hz, hero, 200, .{});
                if (m.heroHit != null) hit = true;
                try std.testing.expect(!m.clawsTouch(v3(0, 8, hero.z)));
                try std.testing.expect(!m.clawsTouch(v3(0, 0, -5 * size)));
                if (m.state == .recover) break;
            }
            if (!hit) std.debug.print("mother bite miss Hz {d} size {d} range {d:.3}\n", .{ hz, size, hero.z });
            try std.testing.expect(hit);
        }
    }
}

test "mother leg joints meet and grounded feet survive attacks and stagger" {
    for ([_]f32{ 0.5, 1, 1.8 }) |size| {
        for ([_]State{ .idle, .windup, .strike, .lay, .stunheavy }) |state| {
            var m = Spider.spawnAs(.mother, v3(0, 2, 0), 0.4, size, 0.3);
            m.enter(state);
            m.throwing = true;
            m.spitCd = 10;
            m.biteCd = 10;
            for (0..70) |_| {
                _ = m.update(1.0 / 60.0, v3(0, 2, 90), 200, .{});
                try std.testing.expect(shellBottom(m.xf[CEPHALO], M_HEAD_CENTER, M_HEAD_RADII) >= m.pos.y - 0.001);
                for ([_]f32{ 1, -1 }, [_]usize{ 0, NLEG }) |side, base| {
                    for (0..NLEG) |i| {
                        const shape = legShape(MOTHER_SKIN, side, i);
                        const knee = foe.markOn(m.xf[FEMUR_0 + base + i], shape.knee);
                        const lower = foe.markOn(m.xf[TIBIA_0 + base + i], mathx.zero3);
                        try std.testing.expect(mathx.lenV(mathx.subV(knee, lower)) < 0.001);
                        const toe = foe.markOn(m.xf[TIBIA_0 + base + i], shape.foot);
                        if (toe.y < m.pos.y - 0.005) std.debug.print("mother foot state {s} size {d} below {d:.3}\n", .{ @tagName(m.state), size, m.pos.y - toe.y });
                        try std.testing.expect(toe.y >= m.pos.y - 0.005);
                    }
                }
                if (m.state != state) break;
            }
        }
    }
}

test "mother interruption preserves the scythe positions" {
    var m = Spider.spawnAs(.mother, mathx.zero3, 0, 1, 0.3);
    m.enter(.windup);
    for (0..25) |_| _ = m.update(1.0 / 60.0, v3(0, 0, 90), 200, .{});
    const before = m.clawIs.?;
    m.stagger(true);
    _ = m.update(0, v3(0, 0, 90), 200, .{});
    for (before, m.clawIs.?) |a, b| {
        for (a, b) |p0, p1| try std.testing.expect(mathx.lenV(mathx.subV(p0, p1)) < 0.001);
    }
}
test "broodling pounce lands at its committed destination at every frame rate" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1, 1.8 }) |size| {
            var b = Spider.spawnAs(.broodling, mathx.zero3, 0, size, 0.55);
            const hero = v3(0, 0, 4.2);
            b.startLeap(hero);
            const landing = b.leapTo;
            var hit = false;
            for (0..240) |_| {
                _ = b.update(1 / hz, hero, 200, .{});
                if (b.heroHit != null) {
                    try std.testing.expect(b.t >= B_LEAP_COIL);
                    hit = true;
                }
                if (b.state != .leap) break;
            }
            try std.testing.expect(hit);
            try std.testing.expect(mathx.distXZ(b.pos, landing) < 0.0001);
            try std.testing.expectApproxEqAbs(@as(f32, 0), b.lift, 0.0001);
        }
    }
}

test "broodling melee follows its scythes and pounce cannot hit through height" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1, 1.8 }) |size| {
            var b = Spider.spawnAs(.broodling, mathx.zero3, 0, size, 0.55);
            b.enter(.windup);
            const hero = v3(0, 0, foe.triggerBand(B_BITE_R, B_SCALE, b.scale) - 0.035);
            var hit = false;
            for (0..160) |_| {
                _ = b.update(1 / hz, hero, 200, .{});
                if (b.heroHit != null) hit = true;
                if (b.state == .recover) break;
            }
            if (!hit) std.debug.print("broodling bite miss Hz {d} size {d} range {d:.3}\n", .{ hz, size, hero.z });
            try std.testing.expect(hit);
            b = Spider.spawnAs(.broodling, mathx.zero3, 0, size, 0.55);
            b.startLeap(v3(0, 0, 4.2));
            for (0..240) |_| {
                _ = b.update(1 / hz, v3(0, 8, 4.2), 200, .{});
                try std.testing.expect(b.heroHit == null);
                if (b.state != .leap) break;
            }
        }
    }
}

test "broodling hit in flight falls continuously and keeps its leg joints connected" {
    for ([_]f32{ 0.5, 1, 1.8 }) |size| {
        var b = Spider.spawnAs(.broodling, mathx.zero3, 0, size, 0.55);
        b.startLeap(v3(0, 0, 4.2));
        for (0..26) |_| _ = b.update(1.0 / 60.0, v3(0, 0, 4.2), 200, .{});
        const before = b.clawIs.?;
        const height = b.lift;
        try std.testing.expect(height > 0.1);
        b.stagger(true);
        _ = b.update(0, v3(0, 0, 4.2), 200, .{});
        try std.testing.expectApproxEqAbs(height, b.lift, 0.0001);
        for (before, b.clawIs.?) |a, c| {
            for (a, c) |p0, p1| try std.testing.expect(mathx.lenV(mathx.subV(p0, p1)) < 0.001);
        }
        for (0..120) |_| {
            _ = b.update(1.0 / 60.0, v3(0, 0, 90), 200, .{});
            for ([_]f32{ 1, -1 }, [_]usize{ 0, NLEG }) |side, base| {
                for (0..NLEG) |i| {
                    const shape = legShape(BROOD_SKIN, side, i);
                    try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(b.xf[FEMUR_0 + base + i], shape.knee), foe.markOn(b.xf[TIBIA_0 + base + i], mathx.zero3))) < 0.001);
                    try std.testing.expect(foe.markOn(b.xf[TIBIA_0 + base + i], shape.foot).y >= -0.005);
                }
            }
        }
        try std.testing.expectApproxEqAbs(@as(f32, 0), b.lift, 0.0001);
    }
}
test "brood sac hit volume follows growth and squashed shell across sizes" {
    for ([_]f32{ 0.5, 1, 1.8 }) |size| {
        for ([_]f32{ 0, 5, 11.4 }) |age| {
            for ([_]f32{ -0.12, 0, 0.38 }) |squash| {
                var sac = Sac.lay(v3(3, 2, -4), 0.3, size);
                sac.t = age;
                sac.recoil.v = squash;
                const c = sac.centerWorld();
                const r = sac.shellRadii();
                try std.testing.expect(c.y - r.y >= sac.pos.y);
                const axes = [_]rl.Vector3{ v3(r.x, 0, 0), v3(0, r.y, 0), v3(0, 0, r.z) };
                for (axes) |axis| {
                    const inside = mathx.addV(c, mathx.scaleV(axis, 0.97));
                    const outside = mathx.addV(c, mathx.scaleV(axis, 1.15));
                    const blade = foe.Blade{ .active = true, .pierce = true, .r = 0.002, .a = inside, .b = inside, .a0 = inside, .b0 = inside, .hit = .{ .dmg = 1 } };
                    try std.testing.expect(sac.shellTouches(blade));
                    var miss = blade;
                    miss.a = outside;
                    miss.b = outside;
                    miss.a0 = outside;
                    miss.b0 = outside;
                    sac.tryHit(miss);
                    try std.testing.expectEqual(@as(u32, 0), sac.hits);
                }
                sac.tryHit(foe.shaftThrough(c, .{ .dmg = 1 }));
                try std.testing.expectEqual(@as(u32, 1), sac.hits);
            }
        }
    }
}

test "brood sac hits compress then overshoot without a pose jump or a stagger" {
    for ([_]f32{ 30, 60, 144 }) |fps| {
        var sac = Sac.lay(mathx.zero3, 0.3, 1);
        sac.t = 3;
        const before = sac.xform();
        sac.tryHit(foe.shaftThrough(sac.centerWorld(), .{ .dmg = 1 }));
        try std.testing.expectApproxEqAbs(before.m5, sac.xform().m5, 1e-6);
        var low: f32 = 0;
        var high: f32 = 0;
        for (0..@as(usize, @intFromFloat(fps))) |_| {
            _ = sac.update(1 / fps, .{});
            low = @min(low, sac.recoil.v);
            high = @max(high, sac.recoil.v);
            try std.testing.expect(!sac.staggered() and sac.standing());
        }
        try std.testing.expect(high > 0.28 and high < 0.48);
        try std.testing.expect(low < -0.06);
        try std.testing.expect(@abs(sac.recoil.v) < 0.002);
    }
}

test "brood sac rupture retains the struck size and settles to nothing before removal" {
    for ([_]f32{ 0.5, 1, 1.8 }) |size| {
        for ([_]f32{ 0, 5, 11.4 }) |age| {
            var sac = Sac.lay(v3(3, 2, -4), 0.3, size);
            sac.t = age;
            sac.recoil.v = 0.24;
            const before = sac.xform();
            sac.tryHit(foe.shaftThrough(sac.centerWorld(), .{ .dmg = 100 }));
            const after = sac.xform();
            try std.testing.expectApproxEqAbs(before.m0, after.m0, 1e-6);
            try std.testing.expectApproxEqAbs(before.m5, after.m5, 1e-6);
            sac.t = SAC_BURST_DUR * 0.20;
            const crushed = sac.xform().m5;
            sac.t = SAC_BURST_DUR * 0.34;
            try std.testing.expect(sac.xform().m5 > crushed);
            sac.t = SAC_BURST_DUR * 0.999;
            try std.testing.expect(sac.xform().m0 < size * 0.0001);
            _ = sac.update(1.0 / 60.0, .{});
            try std.testing.expect(sac.gone and !sac.hatched);
        }
    }
}

test "A ROOT CAST INTO THE BROODLING'S COIL REFUSES THE LEAP — re-asked at the launch, never carried off the spot" {
    const dt: f32 = 1.0 / 60.0;
    var s = Spider.spawnAs(.broodling, mathx.zero3, 0, 1.0, 0.3);
    const hero = mathx.ground(0, 3.0);
    s.startLeap(hero);
    var t: f32 = 0;
    while (t < B_LEAP_COIL + B_LEAP_FLIGHT + 0.2) : (t += dt) {
        if (s.state == .leap and s.t > B_LEAP_COIL * 0.5) s.root.grab();
        _ = s.update(dt, hero, 400.0, .{});
        try std.testing.expect(!s.airborne());
    }
    try std.testing.expect(mathx.lenXZ(s.pos) < 0.05);
}

test "A BROODLING GOES HOME TO ITS TETHER, NOT AT HIM — and one on orders is never hauled back to its spawn pin" {
    const dt: f32 = 1.0 / 60.0;
    const far = mathx.ground(60, 0);
    var s = Spider.spawnAs(.broodling, mathx.ground(0, 0), 0, 1.0, 0.3);
    s.pos = mathx.ground(6, 0);
    const straight = (6.0 - B_HOME_R) / B_SPEED;
    var t: f32 = 0;
    while (t < 12.0 and mathx.distXZ(s.pos, s.home) > B_HOME_R) : (t += dt) _ = s.update(dt, far, 400.0, .{});
    try std.testing.expect(mathx.distXZ(s.pos, s.home) <= B_HOME_R + 0.2);
    try std.testing.expect(t < straight * 1.6 + 1.5);

    var r = Spider.spawnAs(.broodling, mathx.ground(0, 0), 0, 1.0, 0.3);
    r.post.arm(.roam, r.home, &.{}, 0.3);
    t = 0;
    while (t < 12.0) : (t += dt) {
        _ = r.update(dt, far, 400.0, .{});
        try std.testing.expect(!r.homing);
    }
}

test "both abdomens counterbalance the stride about the pedicel" {
    for ([_]Role{ .mother, .broodling }) |role| {
        var spider = Spider.spawnAs(role, mathx.zero3, 0, 1, 0.4);
        spider.walkBlend.set(1);
        var left: f32 = 0;
        var right: f32 = 0;
        for (0..48) |i| {
            spider.gait = @as(f32, @floatFromInt(i)) / 48;
            spider.pose();
            const pin = foe.markOn(spider.xf[CEPHALO], P_PEDICEL);
            const base = foe.markOn(spider.xf[ABDOMEN], mathx.zero3);
            try std.testing.expectApproxEqAbs(pin.x, base.x, 0.0001);
            try std.testing.expectApproxEqAbs(pin.z, base.z, 0.0001);
            const sweep = foe.markOn(spider.xf[ABDOMEN], v3(0, 0, -1)).x / spider.scale;
            left = @max(left, sweep);
            right = @min(right, sweep);
        }
        try std.testing.expect(left > 0.07 and right < -0.07);
    }
}

test "the clutch swells independently and keeps its last pose at rupture" {
    var sac = Sac.lay(v3(1, 2, 3), 0.37, 1.5);
    const fresh = sac.clutchSpread();
    sac.t = SAC_HATCH * 0.96;
    try std.testing.expect(sac.clutchSpread() > fresh + 0.04);
    const egg = sacSurface(0.3, 1.2, 0.8);
    const before = foe.markOn(mul(sac.clutchPose(), sac.xform()), egg);
    sac.tryHit(foe.shaftThrough(sac.centerWorld(), .{ .dmg = SAC_HP + 1 }));
    try std.testing.expect(sac.dying());
    const after = foe.markOn(mul(sac.clutchPose(), sac.xform()), egg);
    try std.testing.expect(mathx.lenV(mathx.subV(before, after)) < 0.0001);
}

test "both sizes spread their fangs from fixed sockets" {
    for (FANG_PATHS) |paths| {
        for (paths, [_]f32{ 1, -1 }) |path, side| {
            const jaw = fangPose(path, side, 1);
            try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(jaw, path[0]), path[0])) < 0.0001);
            try std.testing.expect(side * (foe.markOn(jaw, path[3]).x - path[3].x) > 0.04);
        }
    }
}
