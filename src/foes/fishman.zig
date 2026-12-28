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
const propart = @import("../props/propart.zig");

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


pub const H: f32 = 2.05;
const HIP_HALF = heromod.HIP_HALF * 1.04;
const SHOULDER_HALF = heromod.SHOULDER_HALF * 0.98;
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
    .{ .bone = ANKL, .heel = 0.046 * H, .toe = 0.196 * H, .halfW = 0.062 * H, .drop = 0.030 * H },
    .{ .bone = ANKR, .heel = 0.046 * H, .toe = 0.196 * H, .halfW = 0.062 * H, .drop = 0.030 * H },
};

const A_PROT: f32 = 4.0;

const ROLL_DUR: f32 = 0.60;
const ROLL_DIST: f32 = 3.30;
const ROLL_IFRAME_IN: f32 = 0.15;
const ROLL_IFRAME_OUT: f32 = 0.38;
const ROLL_CD: f32 = 3.40;
const ROLL_TRIGGER_R: f32 = 2.55;
comptime {
    std.debug.assert(ROLL_IFRAME_IN > 0 and ROLL_IFRAME_OUT < ROLL_DUR);
    std.debug.assert((ROLL_IFRAME_OUT - ROLL_IFRAME_IN) < ROLL_DUR * 0.45);
    std.debug.assert(ROLL_DIST > ROLL_TRIGGER_R);
}

fn rollEase(u: f32) f32 {
    const k = 1.0 - mathx.clampF(u, 0, 1);
    return 1.0 - k * k;
}

const TRIDENT_YAW: f32 = 30;

const SCALE = rgba(23, 51, 46, 255);
const SCALE_LT = rgba(78, 96, 82, 255);
const SCALE_DK = rgba(7, 21, 24, 255);
const BELLY = rgba(83, 94, 67, 255);
const FIN = rgba(96, 112, 108, 220);
const FIN_DK = rgba(46, 58, 56, 230);
const EYE = rgba(214, 206, 92, 255);
const EYE_RIM = rgba(16, 18, 16, 255);
const GILL = rgba(112, 44, 44, 255);
const BONE = rgba(150, 142, 120, 255);
const CORD = rgba(112, 104, 78, 255);
const SALT = rgba(214, 214, 204, 255);
const TOTEM = rgba(84, 62, 44, 255);
/// The shaman's robe. SOLVED OFF A SAMPLED RENDER, NOT PICKED (AGENTS.md): at (46, 62, 66) the cloth came back at 128,138,125 against the fishman hide's 111,116,97. Wanted ~85, i.e. (85/130)^2.2 = 0.39 of it.
const ROBE = rgba(16, 22, 28, 255);
const ROBE_DK = rgba(10, 14, 19, 255);

pub const Role = enum { spearman, netter, shaman };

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
    size: f32,
    rolls: bool,
};

const SPEC = [_]Spec{
    .{ .role = .spearman, .hp = 168, .poise = 24, .stance = 44, .speed = 1.34, .bodyR = 0.47, .hurtR = 0.71, .souls = 215, .wantMin = 0.0, .wantMax = 2.8, .size = 1.16, .rolls = true },
    .{ .role = .netter, .hp = 126, .poise = 16, .stance = 34, .speed = 1.48, .bodyR = 0.45, .hurtR = 0.68, .souls = 240, .wantMin = 4.8, .wantMax = 8.5, .size = 1.12, .rolls = true },
    .{ .role = .shaman, .hp = 106, .poise = 14, .stance = 30, .speed = 0.88, .bodyR = 0.60, .hurtR = 0.82, .souls = 365, .wantMin = 8.0, .wantMax = 13.0, .size = 1.00, .rolls = false },
};

fn spec(r: Role) *const Spec {
    return &SPEC[@intFromEnum(r)];
}

comptime {
    foe.pinSpecOrder("fishman", Role, SPEC, "spec");
    foe.pinRun("fishman", Role, .fish_spearman, "fish_".len);
    // Read through `spec` and not by ordinal: the run above pins the ORDER, and a bare `SPEC[2]` names no role.
    std.debug.assert(spec(.shaman).souls > spec(.spearman).souls and spec(.shaman).hp < spec(.spearman).hp);
    std.debug.assert(spec(.spearman).size > spec(.shaman).size and spec(.netter).size > spec(.shaman).size);
    std.debug.assert(spec(.spearman).rolls and spec(.netter).rolls and !spec(.shaman).rolls);
    std.debug.assert(spec(.shaman).bodyR > spec(.spearman).bodyR and spec(.shaman).bodyR > spec(.netter).bodyR);
    for (SPEC) |s| std.debug.assert(s.speed * WALK_BASE < heromod.RUN_SPEED_BANK);
}

pub fn roleOf(k: wf.FoeKind) ?Role {
    return foe.roleInRun(Role, .fish_spearman, k);
}

pub fn kindOf(r: Role) wf.FoeKind {
    return foe.kindInRun(Role, .fish_spearman, r);
}

pub var AGGRO_R: f32 = 16.0;
const HOME_R: f32 = 2.0;
const TURN_RATE: f32 = 4.4;
const ACCEL: f32 = 4.0;
const WALK_BASE: f32 = heromod.WALK_SPEED_BANK;

const CENTER_F: f32 = 0.56;
const TOP_F: f32 = 1.02;

const RESISTS = combat.resists(.{ .cold = -40, .lightning = -30, .fire = 20, .chaos = 25 });

const THRUST_R: f32 = 3.18;
/// (`knight.SWING_BEARING`'s law.) At 0.62 this was a 103-degree cone on the LONGEST reach in the game — 12.6 m2 of floor answering one forward stab. Solved back to the prongs plus the man's own footprint it is 1.16 m and 4.4 m2.
const THRUST_FRONT_DOT: f32 = 0.95;
const THRUST_HALF_W: f32 = (THRUST_R + foe.HERO_REACH) * @sqrt(1.0 - THRUST_FRONT_DOT * THRUST_FRONT_DOT);
const THRUST_WIND: f32 = 0.52;
const THRUST_STRIKE: f32 = 0.16;
const THRUST_IMPACT_K: f32 = foe.MELEE_IMPACT_K;
const THRUST_RECOVER: f32 = 0.86;
/// Metres pre-size the thrust carries the body in (`foe.strokeStep`); the band is widened by the share landed at impact.
const THRUST_STEP: f32 = 0.55;
const THRUST_CD: f32 = 2.6;
pub const THRUST_HIT = combat.Hit{ .dmg = 32, .poise = 26, .stance = 16 };

const NET_R: f32 = 8.5;
const NET_MIN: f32 = 2.2;
const NET_WIND: f32 = 0.58;
const NET_LOOSE: f32 = NET_WIND + 0.068;
const NET_RECOVER: f32 = 0.74;
const NET_CD: f32 = 7.5;
const NET_SPEED: f32 = 12.0;
const NET_HIT_R: f32 = 0.95;
const NET_HIT_H: f32 = 1.4;
const NET_LIFE: f32 = 2.0;
const NET_GRAV: f32 = 6.0;
pub const NET_HOLD: f32 = 1.35;
pub const NET_HIT = combat.Hit{ .dmg = 8, .poise = 10 };

const RITE_WIND: f32 = 0.68;
const RITE_DUR: f32 = 0.55;
const RITE_RECOVER: f32 = 0.80;
const RITE_CD: f32 = 9.0;
const RITE_RANGE: f32 = 14.0;
pub const RITE_HEAL_FRAC: f32 = 0.22;
const RITE_SLACK: f32 = 0.80;

comptime {
    std.debug.assert(THRUST_WIND >= foe.TELL_MIN);
    std.debug.assert(THRUST_HALF_W < 1.25);
    std.debug.assert(THRUST_HALF_W > foe.HERO_R);
    std.debug.assert(NET_WIND >= foe.TELL_MIN);
    std.debug.assert(RITE_WIND >= foe.TELL_MIN);
    std.debug.assert(NET_HOLD > THRUST_WIND + THRUST_STRIKE);
    std.debug.assert(NET_HOLD < THRUST_WIND + THRUST_STRIKE + THRUST_RECOVER);
    std.debug.assert(spec(.netter).wantMin > THRUST_R);
}

const DEATH_DUR: f32 = 1.05;
const DISS_DUR: f32 = 0.9;
const SHOVE_DECAY: f32 = 7.5;
const DISSOLVE = foe.Dissolve{ .rate = 42.0, .spread = 0.5, .rise = 0.7, .flake = SALT };

const HIT_SPRAY_LIGHT = 5;
const HIT_SPRAY_HEAVY = 11;
const RITE_MOTES: u32 = 26;
const PARRY_SPRAY = 9;
const PARTS = 64;
comptime {
    std.debug.assert(@as(f32, PARTS) >= @as(f32, @floatFromInt(RITE_MOTES + PARRY_SPRAY + foe.hitParts(HIT_SPRAY_HEAVY) + foe.WOUND_PARTS)));
}

const State = enum { idle, walk, roll, thrust, cast, rite, stunlight, stunheavy, dead };

const Choice = enum { rest, hold, close, back, roll, thrust, net, rite };

fn thrustBand(size: f32) f32 {
    return foe.stepBand(THRUST_R, THRUST_STEP, THRUST_IMPACT_K, size);
}

fn classify(role: Role, gap: f32, sensed: f32, homeGap: f32, scale: f32, ready: bool, wounded: bool, rooted: bool, rollReady: bool) Choice {
    if (sensed > AGGRO_R) return if (homeGap > HOME_R) .hold else .rest;
    const s = spec(role);
    switch (role) {
        .spearman => if (sensed <= thrustBand(scale * s.size) and ready) return .thrust,
        .netter => if (ready and gap <= NET_R and gap >= NET_MIN) return .net,
        .shaman => if (ready and wounded) return .rite,
    }
    if (rooted) return .rest;
    if (s.rolls and rollReady and gap <= ROLL_TRIGGER_R) return .roll;
    if (sensed < s.wantMin) return .back;
    if (sensed > s.wantMax) return .close;
    return .rest;
}

pub const Net = struct {
    at: rl.Vector3 = mathx.zero3,
    vel: rl.Vector3 = mathx.zero3,
    live: bool = false,
    t: f32 = 0,
    spin: f32 = 0,
    floor: f32 = 0,

    pub fn step(self: *Net, dt: f32, target: rl.Vector3) bool {
        if (!self.live) return false;
        self.t += dt;
        self.spin += dt * 5.0;
        self.at = v3(self.at.x + self.vel.x * dt, self.at.y + self.vel.y * dt, self.at.z + self.vel.z * dt);
        self.vel.y -= NET_GRAV * dt;
        if (foe.landed(self.at.y, self.floor, target.y) or self.t > NET_LIFE) {
            self.live = false;
            return false;
        }
        if (mathx.distXZ(self.at, target) <= NET_HIT_R and @abs(self.at.y - (target.y + foe.HERO_CHEST)) < NET_HIT_H) {
            self.live = false;
            return true;
        }
        return false;
    }
};

pub const Model = struct {
    bone: [N]rl.Mesh,
    head: [SPEC.len]rl.Mesh,
    fan: [SPEC.len][2]rl.Mesh,
    hand: [SPEC.len]rl.Mesh,
    hips: [SPEC.len]rl.Mesh,
    trunk: [SPEC.len]rl.Mesh,
    net: rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const head = [SPEC.len]rl.Mesh{ headMesh(.spearman), headMesh(.netter), headMesh(.shaman) };
        var fan: [SPEC.len][2]rl.Mesh = undefined;
        for (&fan, SPEC) |*pair, row| pair.* = .{ fanMesh(row.role, 1), fanMesh(row.role, -1) };
        const hand = [SPEC.len]rl.Mesh{ tridentMesh(), netBundleMesh(), rattleMesh() };
        const hips = [SPEC.len]rl.Mesh{ pelvisMesh(.spearman), pelvisMesh(.netter), pelvisMesh(.shaman) };
        const trunk = [SPEC.len]rl.Mesh{ lumbarMesh(.spearman), lumbarMesh(.netter), lumbarMesh(.shaman) };
        var bone = buildBones();
        bone[SKULL] = head[0];
        bone[HELD] = hand[0];
        return .{
            .bone = bone,
            .head = head,
            .fan = fan,
            .hand = hand,
            .hips = hips,
            .trunk = trunk,
            .net = netFlightMesh(),
            .mat = gfx.material(shader, "fishman"),
        };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, f: *const Fishman) void {
        const r = @intFromEnum(f.role);
        for (0..SKULL) |i| {
            const m = if (i == ROOT) self.hips[r] else if (i == SPINE) self.trunk[r] else self.bone[i];
            const xf = if (i == ROOT and f.role == .shaman)
                foe.floorDrape(f.xf[i], f.pos.y + foe.rigSink(foe.SINK_HUMANOID, f.rigSize(), f.fade), 0.328 * H, 0.23 * H)
            else
                f.xf[i];
            rl.drawMesh(m, self.mat, xf);
        }
        rl.drawMesh(self.head[r], self.mat, f.xf[SKULL]);
        for (self.fan[r], f.fanXf) |m, xf| rl.drawMesh(m, self.mat, xf);
        for (SKULL + 1..HELD) |i| rl.drawMesh(self.bone[i], self.mat, f.xf[i]);
        if (!(f.role == .netter and f.net.live)) rl.drawMesh(self.hand[r], self.mat, f.xf[HELD]);
        if (f.net.live) rl.drawMesh(self.net, self.mat, f.netMat());
    }
};

pub const Fishman = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},

    role: Role = .spearman,
    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,

    state: State = .idle,
    t: f32 = 0,
    elapsed: f32 = 0,
    cd: f32 = 0,
    speed: f32 = 0,

    phase: f32 = 0,
    moving: f32 = 0,
    fwdB: f32 = 1,
    latB: f32 = 0,
    speedS: f32 = 0,

    net: Net = .{},
    threw: bool = false,
    rang: bool = false,
    snared: f32 = 0,

    vit: combat.Vitals = combat.Vitals.initFoe(1, 1, 1),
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
    rollCd: f32 = 0,
    rollDir: rl.Vector3 = mathx.zero3,
    fade: f32 = 0,
    gone: bool = false,

    parts: [PARTS]foe.Particle = [_]foe.Particle{.{}} ** PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    aiRng: mathx.Rng = mathx.Rng.init(2),
    wade: foe.Wade = .{},

    xf: [N]rl.Matrix = undefined,
    fanXf: [2]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = REST,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Fishman {
        return spawnAs(.spearman, home, faceYaw, scale, seed);
    }

    pub fn spawnAs(role: Role, home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Fishman {
        const s = spec(role);
        var f = Fishman{ .pos = home, .home = home, .facing = faceYaw, .scale = scale, .seed = seed, .role = role };
        f.vit = combat.Vitals.initFoe(s.hp, s.poise, s.stance).withRes(RESISTS);
        f.fxRng = foe.fxStream(seed, 47713.0, 0xF15A);
        f.aiRng = foe.fxStream(seed, 33301.0, 19);
        f.cd = seed * 1.2;
        f.pose();
        return f;
    }

    pub fn kind(self: *const Fishman) wf.FoeKind {
        return kindOf(self.role);
    }

    pub fn rigSize(self: *const Fishman) f32 {
        return self.scale * spec(self.role).size;
    }
    pub fn soulValue(self: *const Fishman) u32 {
        return spec(self.role).souls;
    }

    pub fn centerWorld(self: *const Fishman) rl.Vector3 {
        return foe.bodyPoint(self.pos, CENTER_F * H, self.rigSize(), 0);
    }
    pub fn lockPoint(self: *const Fishman) rl.Vector3 {
        return foe.markOn(self.xf[CHEST], v3(0, 0.03 * H, 0));
    }
    pub fn topWorld(self: *const Fishman) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * H, self.rigSize(), 0);
    }
    pub fn hurtRadius(self: *const Fishman) f32 {
        return spec(self.role).hurtR * self.rigSize();
    }
    pub fn bodyR(self: *const Fishman) f32 {
        return spec(self.role).bodyR * self.rigSize();
    }
    pub fn alive(self: *const Fishman) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Fishman) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Fishman) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn airborne(_: *const Fishman) bool {
        return false;
    }
    pub fn flashFrac(self: *const Fishman) f32 {
        return foe.flashFrac(self.flash);
    }

    pub fn navWant(self: *const Fishman, quarry: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle and self.state != .walk) return null;
        return foe.navChase(self, quarry, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Fishman, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    /// -1 gathered, +1 driven through, easing home across the recovery.


    fn strokeTarget(self: *const Fishman) foe.StrokePose {
        const clock: foe.Clock = switch (self.state) {
            .thrust => .{ .wind = THRUST_WIND, .strike = THRUST_STRIKE, .recover = THRUST_RECOVER },
            .cast => .{ .wind = NET_WIND, .strike = 0.10, .recover = NET_RECOVER },
            .rite => .{ .wind = RITE_WIND - 0.14, .strike = 0.20, .recover = RITE_DUR + RITE_RECOVER - 0.06 },
            else => return .{},
        };
        return foe.strokePose(self.t, clock);
    }

    fn stunAmount(self: *const Fishman) f32 {
        return foe.stunShape(self, foe.recoilPose);
    }

    pub fn netMat(self: *const Fishman) rl.Matrix {
        // THE NET IS THE NETTER'S SIZE: asked at the raw placement, a role scaled to 1.12 threw a mesh still built for 1.00.
        const s = self.rigSize();
        return mul3(
            mul(scaleM(s, s, s), rx(mathx.degrees(self.net.spin))),
            ry(mathx.degrees(self.net.spin * 0.7)),
            tr(self.net.at.x, self.net.at.y, self.net.at.z),
        );
    }

    pub fn update(self: *Fishman, dt: f32, quarry: rl.Vector3, bounds: f32, blade: foe.Blade, bandHurt: bool) ?combat.Hit {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.heroHit = null;
        self.parried = false;
        self.deflect.tick(dt);
        self.threw = false;
        self.rang = false;
        self.snared = 0;
        self.justDied = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.t += dt;
        self.cd = mathx.maxF(0, self.cd - dt);
        foe.tickBody(self, dt, quarry, bounds, AGGRO_R, SHOVE_DECAY);

        if (self.net.step(dt, quarry)) self.snared = NET_HOLD;

        var movedDist: f32 = 0;
        var moveSpeed: f32 = 0;
        var moveYaw: ?f32 = null;

        self.rollCd = mathx.maxF(0, self.rollCd - dt);

        switch (self.state) {
            .dead => {
                self.speed = 0;
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
            .stunlight, .stunheavy => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (foe.stunOver(self, self.state == .stunheavy)) self.enter(.idle);
            },
            .roll => {
                // A ROLL IS A DISTANCE, SO IT IS BILLED OFF THE PROFILE'S OWN INTEGRAL AND NOT PER FRAME: written as a rate the arc came out at 2.33 m of an advertised 3.30.
                const u = mathx.clampF(self.t / ROLL_DUR, 0, 1);
                const was = mathx.clampF((self.t - dt) / ROLL_DUR, 0, 1);
                movedDist = ROLL_DIST * (rollEase(u) - rollEase(was));
                mathx.stepXZ(&self.pos, self.rollDir, movedDist, bounds);
                moveYaw = mathx.headingXZ(self.rollDir);
                moveSpeed = if (dt > 1e-5) movedDist / dt else 0;
                self.speed = moveSpeed;
                if (self.t >= ROLL_DUR) {
                    self.speed = 0;
                    self.enter(.idle);
                }
            },
            .thrust => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (self.t < THRUST_WIND) self.faceToward(quarry, dt);
                _ = foe.strokeStep(self, bounds, THRUST_STEP * self.rigSize(), self.t, self.t - dt, THRUST_WIND, THRUST_STRIKE);

                if (self.t >= THRUST_WIND + THRUST_STRIKE + THRUST_RECOVER) {
                    self.heroLatch = false;
                    self.enter(.idle);
                }
            },
            .cast => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (self.t < NET_WIND) self.faceToward(quarry, dt);
                if (self.t >= NET_WIND + NET_RECOVER) self.enter(.idle);
            },
            .rite => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (self.t >= RITE_WIND and (self.t - dt) < RITE_WIND) {
                    self.rang = true;
                    self.riteMotes();
                    sfx.world(.priest_call, self.pos);
                }
                if (self.t >= RITE_WIND + RITE_DUR + RITE_RECOVER) self.enter(.idle);
            },
            .idle, .walk => {
                const sensed = foe.senseHero(&self.leash, self.pos, quarry, AGGRO_R);
                const gap = mathx.maxF(0, sensed - foe.closestApproach(self.bodyR()));
                const homeGap = mathx.distXZ(self.pos, foe.homeFor(self));
                switch (classify(self.role, gap, sensed, homeGap, self.scale, self.cd <= 0, bandHurt, self.root.held(), self.rollCd <= 0 and foe.canLeap(&self.root))) {
                    .rest => {
                        if (sensed <= AGGRO_R) self.faceToward(quarry, dt);
                        self.state = if (foe.postAmble(self, dt, bounds, WALK_BASE, ACCEL, sensed, AGGRO_R, TURN_RATE, &movedDist, &moveSpeed, &moveYaw)) .walk else .idle;
                    },
                    .roll => self.enterRoll(quarry),
                    .thrust => {
                        self.cd = THRUST_CD * self.aiRng.range(0.85, 1.25);
                        self.heroLatch = false;
                        self.enter(.thrust);
                    },
                    .net => {
                        self.cd = NET_CD * self.aiRng.range(0.9, 1.25);
                        self.enter(.cast);
                    },
                    .rite => {
                        self.cd = RITE_CD * self.aiRng.range(0.9, 1.2);
                        self.enter(.rite);
                    },
                    .hold, .close, .back => |ch| {
                        const want = spec(self.role).speed * WALK_BASE;
                        const to = if (ch == .hold) foe.tetherFor(self) else quarry;
                        self.faceToward(self.nav.aim(self.pos, to), dt);
                        self.speed = approach(self.speed, want, ACCEL * dt);
                        moveSpeed = self.speed;
                        const moved = moveSpeed * dt;
                        const face = self.nav.along(mathx.headingDir(self.facing));
                        const way = if (ch == .back) v3(-face.x, 0, -face.z) else face;
                        mathx.stepXZ(&self.pos, way, moved, bounds);
                        movedDist = moved;
                        moveYaw = mathx.headingXZ(way);
                        self.state = .walk;
                    },
                }
            },
        }

        heromod.advanceGait(&self.phase, &self.moving, &self.fwdB, &self.latB, &self.speedS, dt, movedDist / self.rigSize(), moveSpeed, moveYaw, self.facing);
        if (self.state == .thrust and self.t >= THRUST_WIND and self.t - dt < THRUST_WIND) sfx.world(.swing_light, self.pos);
        self.motion.tick(self.strokeTarget(), self.stunAmount(), dt);
        self.pose();
        const loosing = self.state == .cast and self.t >= NET_LOOSE and self.t - dt < NET_LOOSE;
        const at = THRUST_WIND + THRUST_STRIKE * THRUST_IMPACT_K;
        const until: ?f32 = if (self.state == .thrust) at - self.t else null;
        if (foe.catchMelee(self, foe.hurtReach(THRUST_R, self.rigSize()), THRUST_FRONT_DOT, until)) {
            self.spray(foe.markOn(self.xf[HELD], mathx.zero3), mathx.dirXZ(self.pos, self.parry.at), PARRY_SPRAY, false);
        } else if (self.state == .thrust and self.t >= at and self.t < THRUST_WIND + THRUST_STRIKE) {
            self.tryThrust(quarry);
        }
        self.tryHit(blade);
        // After the blade is billed: a stagger on the release frame keeps the net.
        if (loosing and !self.staggered()) self.loose(quarry);
        return self.heroHit;
    }

    fn tryThrust(self: *Fishman, quarry: rl.Vector3) void {
        _ = foe.billFront(self, quarry, foe.hurtReach(THRUST_R, self.rigSize()), THRUST_FRONT_DOT, THRUST_HIT);
    }

    fn loose(self: *Fishman, quarry: rl.Vector3) void {
        const from = foe.markOn(self.xf[HELD], mathx.zero3);
        const to = foe.heroChest(quarry);
        const d = mathx.subV(to, from);
        const flat = mathx.lenXZ(d);
        const tof = mathx.maxF(0.05, flat / NET_SPEED);
        self.net = .{
            .at = from,
            .floor = self.pos.y,
            .vel = v3(d.x / tof, d.y / tof + 0.5 * NET_GRAV * tof, d.z / tof),
            .live = true,
        };
        self.threw = true;
        self.leash.noteCombat();
        sfx.world(.shroom_fling, self.pos);
    }

    pub fn invulnerable(self: *const Fishman) bool {
        return self.state == .roll and self.t >= ROLL_IFRAME_IN and self.t < ROLL_IFRAME_OUT;
    }

    pub fn tryHit(self: *Fishman, blade: foe.Blade) void {
        if (self.state == .dead) return;
        foe.idleLatch(self, blade);
        if (self.invulnerable()) return;
        const s = foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, .{ .light = 0.75, .heavy = 1.45 });
        self.spray(s.contact, s.dir, foe.hitParts(if (heavy) HIT_SPRAY_HEAVY else HIT_SPRAY_LIGHT), true);
        sfx.world(.lurker_hurt, self.pos);
        switch (s.reaction) {
            .death => self.enterDeath(),
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn enterRoll(self: *Fishman, quarry: rl.Vector3) void {
        var away = mathx.dirXZ(quarry, self.pos);
        if (mathx.lenXZ(away) < 1e-4) away = mathx.headingDir(self.facing);
        const yaw = mathx.headingXZ(away) + mathx.radians(self.aiRng.range(-46.0, 46.0));
        self.rollDir = mathx.headingDir(yaw);
        self.rollCd = ROLL_CD * self.aiRng.range(0.85, 1.25);
        self.heroLatch = false;
        self.enter(.roll);
        sfx.world(.lurker_sink, self.pos);
    }

    fn enter(self: *Fishman, s: State) void {
        self.state = s;
        self.t = 0;
    }
    fn enterStun(self: *Fishman, s: State) void {
        self.heroLatch = false;
        self.rang = false;
        self.enter(s);
    }
    fn enterDeath(self: *Fishman) void {
        if (self.state == .dead) return;
        self.heroLatch = false;
        self.rang = false;
        self.enter(.dead);
        self.justDied = true;
        sfx.world(.lurker_die, self.pos);
    }
    pub fn stagger(self: *Fishman, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugAct(self: *Fishman) void {
        self.heroLatch = false;
        self.enter(switch (self.role) {
            .spearman => .thrust,
            .netter => .cast,
            .shaman => .rite,
        });
    }
    pub fn debugKill(self: *Fishman) void {
        self.enterDeath();
    }

    const SPRAY = foe.Spray{
        .fanLo = 0.25,
        .fanHi = 0.95,
        .upLo = 0.3,
        .upHi = 1.4,
        .lifeLo = 0.28,
        .lifeHi = 0.55,
        .rLo = 0.014,
        .rHi = 0.030,
        .r1 = 0.008,
        .col = GILL,
        .col1 = foe.DUST_THIN,
        .grav = foe.BLOOD_GRAV,
        .stretch = foe.BLOOD_STRETCH,
        .style = .blood,
        .splat = 3.0,
        .drag = foe.BLOOD_DRAG,
    };
    fn spray(self: *Fishman, at: rl.Vector3, dir: rl.Vector3, n: i32, bleeding: bool) void {
        var blood = SPRAY;
        if (!foe.onDryGround(self) or !bleeding) blood.splat = 0;
        if (!bleeding) {
            blood.style = .spark;
            blood.col = foe.HIT_FLASH;
            blood.col1 = rgba(218, 147, 71, 180);
        }
        foe.ownSpray(self, at, dir, n, 2.4, self.rigSize(), blood);
    }

    fn riteMotes(self: *Fishman) void {
        var i: u32 = 0;
        while (i < RITE_MOTES) : (i += 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.range(0.1, 0.7) * self.rigSize();
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + mathx.cosf(a) * rr, self.pos.y + self.fxRng.range(0.1, 1.5) * self.rigSize(), self.pos.z + mathx.sinf(a) * rr),
                .v = v3(0, self.fxRng.range(0.5, 1.5), 0),
                .life = self.fxRng.range(0.5, 1.0),
                .r0 = 0.03,
                .r1 = 0.10,
                .col = SALT,
                .col1 = foe.DUST_THIN,
                .grav = -0.4,
                .drag = 2.4,
            });
        }
    }

    pub fn drawFx(self: *const Fishman) void {
        foe.drawParticles(&self.parts);
    }
    pub fn draw(self: *const Fishman, model: *const Model) void {
        model.draw(self);
    }

    pub fn pose(self: *Fishman) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.rigSize(), self.fade);
        const sink = foe.rigSink(foe.SINK_HUMANOID, self.rigSize(), self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const hipY = self.rest[ROOT].y;
        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.5);
        const stun = self.motion.reaction;
        const progress = if (self.state == .roll) self.t / ROLL_DUR else 0;
        const tuck = mathx.pulse(progress, 0, 0.19, 0.70, 1);
        const m = self.moving * (1.0 - dk) * (1 - tuck);
        const pel = heromod.pelvisChannels(self.phase, m, self.fwdB, self.latB, A_PROT);
        const act = self.motion.body;

        const bodyPitch = 9.0 + 14.0 * self.motion.drive - 8.0 * self.motion.load - 22.0 * stun + 42.0 * dk;
        const leanX = bodyPitch / 6.0;
        const waist = bodyPitch - leanX;
        const lumber = 3.0 * mathx.sinf(std.math.tau * self.phase) * m;
        const gulp = mathx.sinf(self.elapsed * 2.6 + self.seed * 6.28) * (1.0 - m);

        var wx: [N]rl.Matrix = undefined;
        const pelvY = if (dead) lerpF(hipY, 0.26 * H, dk) else hipY + pel.bob - pel.dip;
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = 10.0 * dk + lumber * 0.5,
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
        self.poseUpper(&wx, waist + 51 * tuck, act, stun, dk, pel.prot, lumber, gulp, tuck);
        if (dead and self.role == .netter)
            wx[HELD] = foe.restOnFloor(wx[HELD], mathx.zero3, v3(0, -0.35 * H, 0), self.pos.y + sink + 0.052 * H * fs);
        heromod.deflectUpper(&wx, self.deflect.spring.v, self.facing, false);
        if (self.role == .spearman and fs > 0.0001) {
            const held = wx[HELD];
            const origin = foe.markOn(held, mathx.zero3);
            const target = foe.markOn(held, v3(0, 0.14 * H, 0));
            const down = mathx.subV(foe.markOn(held, v3(0, -1, 0)), origin);
            const palm = mathx.subV(foe.markOn(held, v3(0, 0, 1)), origin);
            const hint = foe.markOn(ry(facingDeg), v3(1, -0.3, -0.2));
            const rearHint = foe.markOn(ry(facingDeg), v3(-0.45, -1, -0.55));
            const shoulders = [2]rl.Vector3{ foe.markOn(wx[SHR], mathx.zero3), foe.markOn(wx[SHL], mathx.zero3) };
            const low = @min(foe.markOn(held, v3(0, -0.60 * H, 0)).y, foe.markOn(held, v3(0, 0.50 * H, 0)).y);
            const shift = heromod.gripShift(.{ origin, target }, shoulders, @abs(heromod.SEG_UPARM - heromod.SEG_FOREARM) * H * fs + 0.002,
                (heromod.SEG_UPARM + heromod.SEG_FOREARM) * H * fs * 0.985, if (dead) -std.math.inf(f32) else self.pos.y + 0.035 - low);
            heromod.armTo(&wx, self.rest, SHR, ELR, WRR, mathx.addV(origin, shift), rearHint, down, palm);
            heromod.armTo(&wx, self.rest, SHL, ELL, WRL, mathx.addV(target, shift), hint, down, palm);
            wx[HELD] = mul(held, tr(shift.x, shift.y, shift.z));
        }
        if (tuck > 0) self.tumble(&wx, progress, tuck, fs);
        self.xf = wx;
        const flare = 28 * self.motion.load + 12 * self.motion.drive + 14 * stun;
        for ([_]f32{ 1, -1 }, 0..) |side, i| {
            const pulse = mathx.sinf(self.elapsed * 2.6 + self.seed * std.math.tau + side * 0.37);
            const fold = 28 * tuck + 24 * dk - (flare + 6 * pulse) * (1 - dk) * (1 - tuck);
            const close = 1 - 0.64 * tuck;
            self.fanXf[i] = mathx.placeAt(fanRoot(side), mul3(scaleM(close, close, close), rx(-0.45 * fold), ry(side * fold)), wx[SKULL]);
        }
    }

    fn tumble(self: *const Fishman, wx: *[N]rl.Matrix, u: f32, tuck: f32, fs: f32) void {
        const turn = mathx.wrapPi(mathx.headingXZ(self.rollDir) + std.math.pi - self.facing);
        const lead: f32 = if (turn < 0) 1 else -1;
        inline for (.{ HIPL, HIPR }, .{ KNEEL, KNEER }, .{ ANKL, ANKR }, .{ 1.0, -1.0 }) |hip, knee, ankle, side| {
            var parent = wx[ROOT];
            const thigh = mul(rx(-(109 + 8 * side * lead)), rz(8 * side));
            for ([_]usize{ hip, knee, ankle }, [_]rl.Matrix{ thigh, rx(135), rx(-24) }) |joint, curled| {
                const gait = wx[joint];
                const local = if (tuck >= 1) curled else blk: {
                    const from = rl.math.quaternionFromMatrix(mul(gait, rl.math.matrixInvert(parent)));
                    const to = rl.math.quaternionFromMatrix(curled);
                    break :blk rl.math.quaternionToMatrix(rl.math.quaternionSlerp(from, to, tuck));
                };
                setLocal(wx, joint, self.rest, local);
                parent = gait;
            }
        }
        const spin = -360 * mathx.smoothstep(0.075, 0.813, u);
        const frame = mul3(ry(-mathx.degrees(self.facing)), rx(spin), ry(mathx.degrees(self.facing + turn * tuck)));
        const pivot = foe.markOn(wx[ROOT], v3(0, 0, 0.122 * H * tuck));
        const rotation = mul3(tr(-pivot.x, -pivot.y, -pivot.z), frame, tr(pivot.x, pivot.y, pivot.z));
        for (wx) |*joint| joint.* = mul(joint.*, rotation);
        const h = H * fs;
        var low = wx[ROOT].m13 - 0.088 * h;
        for ([_]usize{ SPINE, CHEST, SKULL, ELL, ELR, WRL, WRR, KNEEL, KNEER, ANKL, ANKR }, [_]f32{ 0.082, 0.084, 0.10, 0.035, 0.035, 0.052, 0.052, 0.04, 0.04, 0.03, 0.03 }) |b, radius|
            low = @min(low, wx[b].m13 - radius * h);
        low = @min(low, foe.markOn(wx[CHEST], v3(0, 0.04 * H, 0)).y - 0.09 * h);
        for ([_]usize{ ANKL, ANKR }, [_]f32{ 1, -1 }) |b, side| {
            for ([_]f32{ 0, 0.5, 1 }) |k| low = @min(low, foe.markOn(wx[ROOT], hipFinTip(side, k, 1)).y - 0.002 * h);
            for ([_]f32{ -1, 0, 1 }) |toe| low = @min(low, foe.markOn(wx[b], toeTip(side, toe)).y - 0.012 * h);
            low = @min(low, foe.markOn(wx[b], v3(0, 0, -0.046 * H)).y - 0.003 * h);
        }
        if (self.role == .spearman) {
            low = @min(low, foe.markOn(wx[HELD], v3(0, -0.60 * H, 0)).y - 0.012 * h, foe.markOn(wx[HELD], v3(0, 0.50 * H, 0)).y - 0.05 * h);
        } else if (!self.net.live) {
            wx[HELD] = foe.restOnFloor(wx[HELD], mathx.zero3, v3(0, -0.35 * H, 0), low + 0.067 * h);
        }
        for (wx) |*joint| joint.m13 += self.pos.y - low;
    }

    fn poseUpper(self: *Fishman, wx: *[N]rl.Matrix, waist: f32, act: f32, stun: f32, dk: f32, prot: f32, lumber: f32, gulp: f32, tuck: f32) void {
        const rest = self.rest;
        const m = self.moving * (1.0 - dk);
        const wonk = (self.seed - 0.5) * 5.0;
        const nod = 1.6 * mathx.cosf(2.0 * std.math.tau * self.phase) * m;
        const headTilt: f32 = switch (self.role) {
            .spearman => -4.5,
            .netter => 6.0,
            .shaman => 9.0,
        };
        const twist: f32 = switch (self.role) {
            .spearman => -16.0 * act,
            .netter => 30.0 * act,
            else => 0,
        };

        setLocal(wx, SPINE, rest, mul3(rx(waist * 0.42 + nod), ry(-0.3 * prot + twist * 0.45), rz(wonk * 0.5 - 0.3 * lumber)));
        setLocal(wx, CHEST, rest, mul3(rx(waist * 0.58 + nod * 0.6 + 1.4 * gulp), ry(-0.45 * prot + twist * 0.55), rz(-wonk * 0.3 - 0.2 * lumber)));
        setLocal(wx, NECK, rest, rx(-8.0 * act + 6.0 * dk - 5.0 * stun + 31 * tuck));
        setLocal(wx, SKULL, rest, mul3(
            rx(-12.0 * act + 12.0 * dk - 22.0 * stun + 2.0 * gulp - (if (self.state == .rite) 26.0 * self.motion.drive else 0)),
            ry(-0.4 * prot - twist * 0.2 + (1 - dk) * (1 - act) * 8 * art.glance(self.elapsed * 0.96, self.seed)),
            rz(wonk + headTilt * (1 - dk) * (1 - act) * art.glance(self.elapsed * 0.96 - 0.24, self.seed)),
        ));

        const armStun = -44.0 * stun;
        const swing = -11.0 * heromod.armSwing(self.phase) * m * @abs(self.fwdB);
        switch (self.role) {
            .spearman => {
                const drive = self.motion.drive;
                const haul = self.motion.load;
                const x = -0.154 + 0.052 * drive - 0.018 * haul;
                const y = -0.042 + 0.073 * drive + 0.057 * stun - 0.014 * haul;
                const z = 0.092 + 0.068 * drive - 0.049 * haul;
                const shaftTilt = lerpF(77 - 6 * drive - 9 * stun, 90, tuck);
                wx[HELD] = mul3(mul(rx(shaftTilt), ry(lerpF(TRIDENT_YAW, 90, tuck))), tr(lerpF(x, -0.07, tuck) * H, y * H, lerpF(z, 0.159, tuck) * H), wx[CHEST]);
                inline for (.{ SHR, SHL }) |sh| setLocal(wx, sh, rest, ry(0));
                inline for (.{ ELR, WRR, ELL, WRL }) |joint| wx[joint] = wx[HELD];
            },
            .netter => {
                const throw_ = 96.0 * self.motion.drive;
                const haul = -74.0 * self.motion.load;
                setLocal(wx, SHR, rest, mul3(rx(-14.0 + haul - throw_ + armStun - 18.0 * dk), ry(0), rz(-10.0 - 18.0 * self.motion.load)));
                setLocal(wx, ELR, rest, rx(-(40.0 + 40.0 * self.motion.load - 30.0 * self.motion.drive + 72 * tuck)));
                setLocal(wx, WRR, rest, rz(-6.0));
                setLocal(wx, SHL, rest, mul3(rx(-(8.0 + swing) + armStun - 18.0 * dk), ry(0), rz(14.0)));
                setLocal(wx, ELL, rest, rx(-26.0 - 86 * tuck));
                setLocal(wx, WRL, rest, rz(6.0));
            },
            .shaman => {
                const up = 128.0 * self.motion.drive + 40.0 * self.motion.load;
                setLocal(wx, SHR, rest, mul3(rx(-(10.0 - swing) - up + armStun - 18.0 * dk), ry(0), rz(-12.0 - 20.0 * self.motion.drive)));
                setLocal(wx, ELR, rest, rx(-(30.0 - 22.0 * self.motion.drive)));
                setLocal(wx, WRR, rest, rz(-6.0));
                setLocal(wx, SHL, rest, mul3(rx(-(8.0 + swing) - up * 0.35 + armStun - 18.0 * dk), ry(0), rz(12.0)));
                setLocal(wx, ELL, rest, rx(-(34.0 - 10.0 * self.motion.drive)));
                setLocal(wx, WRL, rest, rz(6.0));
            },
        }
        if (self.role != .spearman) heromod.setJoint(wx, &rest, HELD, WRR, ry(0));
    }
};

const CAP_N = wf.MAX_PER_KIND;

pub const Shoal = struct {
    model: Model,
    band: [CAP_N]Fishman = undefined,
    n: usize = 0,
    /// One-frame: seconds of net the hero is owed, or 0. `game` reads it after the group's update.
    pendingSnare: f32 = 0,

    pub fn init(shader: rl.Shader) Shoal {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Shoal) []Fishman {
        return self.band[0..self.n];
    }
    pub fn liveConst(self: *const Shoal) []const Fishman {
        return self.band[0..self.n];
    }
    pub fn reset(self: *Shoal, m: *const wf.Map) void {
        foe.resetRoles(Fishman, Role, &self.band, &self.n, m, roleOf);
    }
    pub fn clear(self: *Shoal) void {
        self.n = 0;
    }
    pub fn setShader(self: *Shoal, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Shoal, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }

    fn hurt(self: *const Shoal) bool {
        for (self.liveConst()) |*f| {
            if (!foe.present(f)) continue;
            if (f.vit.hpFrac() < RITE_SLACK) return true;
        }
        return false;
    }

    pub fn update(self: *Shoal, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        const bandHurt = self.hurt();
        var worst: ?foe.Blow = null;
        var snare: f32 = 0;
        var i: usize = 0;
        while (i < self.n) : (i += 1) {
            const f = &self.band[i];
            if (f.update(dt, f.threat.aim(hero), bounds, blade, bandHurt)) |h| foe.worseBlow(&worst, h, f.pos, &f.threat);
            if (f.snared > 0) {
                // The net flew at `threat.aim`: one that landed on the spirit or a turned foe holds nobody's feet but theirs.
                if (f.threat.on == .hero) snare = @max(snare, f.snared);
                foe.worseBlow(&worst, NET_HIT, f.pos, &f.threat);
            }
            if (f.rang) self.mend(f.pos);
        }
        self.pendingSnare = snare;
        return worst;
    }

    pub fn takeSnare(self: *Shoal) f32 {
        const s = self.pendingSnare;
        self.pendingSnare = 0;
        return s;
    }

    fn mend(self: *Shoal, from: rl.Vector3) void {
        for (self.live()) |*f| {
            if (!foe.present(f)) continue;
            if (mathx.distXZ(from, f.pos) > RITE_RANGE) continue;
            _ = f.vit.heal(f.vit.hpMax * RITE_HEAL_FRAC);
        }
    }

    pub fn draw(self: *const Shoal, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Shoal) void {
        for (self.liveConst()) |*f| f.drawFx();
    }
    pub fn pierce(self: *Shoal, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Shoal) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn anyParried(self: *const Shoal) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn soulsDropped(self: *const Shoal) u32 {
        return foe.soulsEach(self.liveConst());
    }
    pub fn totalHits(self: *const Shoal) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Shoal) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

/// The body every role shares. `SKULL` and `HELD` are left undefined here and filled by `Model.init`.
fn buildBones() [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    mesh[ROOT] = pelvisMesh(.spearman);
    mesh[SPINE] = lumbarMesh(.spearman);
    mesh[CHEST] = chestMesh();
    mesh[NECK] = neckMesh();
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

const FAT: f32 = 1.62;

fn fatOf(role: Role) f32 {
    return if (role == .shaman) FAT else 1.0;
}

fn hipFinTip(side: f32, u: f32, fat: f32) rl.Vector3 {
    return v3(side * (0.136 + 0.014 * u) * H * fat, (-0.061 + 0.051 * u) * H, (-0.026 - 0.101 * u) * H);
}

fn pelvisMesh(role: Role) rl.Mesh {
    var b = Builder.figure();

    const fat = fatOf(role);
    b.setMat(.skin);
    art.mottled(&b, v3(0, 0.011 * H, 0), v3(0.105 * H * fat, 0.075 * H, 0.078 * H * fat), 10, 16, SCALE, SCALE_DK, 5);
    for ([_]f32{ -1, 1 }) |side| {
        const root = v3(side * 0.080 * H * fat, 0.032 * H, -0.018 * H);
        for (0..3) |j| {
            const u = @as(f32, @floatFromInt(j)) * 0.5;
            const bend = v3(side * (0.107 + 0.013 * u) * H * fat, 0.004 * H, -0.061 * H * u);
            const tip = hipFinTip(side, u, fat);
            art.plume(&b, root, bend, tip, v3(0, 0.013 * H, 0.021 * H), SCALE_DK, FIN);
        }
    }
    b.setMat(.leather);
    propart.clothInto(&b, &.{
        .{ 0, -0.006, 0, 0.111 * fat, 0.084 * fat },
        .{ 0, 0.026, 0, 0.109 * fat, 0.082 * fat },
        .{ 0, 0.046, 0, 0.097 * fat, 0.076 * fat },
    }, 0xBA17, TOTEM, CORD, .{ .scale = H, .ragged = true, .hemLo = -0.011, .hemHi = 0.006 });
    for (0..5) |j| {
        const a = -0.94 + @as(f32, @floatFromInt(j)) * 0.23;
        const size: f32 = if (j == 2) 0.014 else 0.009;
        b.addBlob(v3(@sin(a) * 0.108 * H * fat, (0.007 - 0.015 * @cos(3 * a)) * H, @cos(a) * 0.084 * H * fat), v3(size * H, 1.4 * size * H, size * H), 5, 8, BONE);
    }
    if (role != .shaman) return b.toMesh();
    b.setMat(.cloth);
    propart.clothInto(&b, &.{
        .{ 0.004, -0.300, 0, 0.211, 0.19 },
        .{ -0.003, -0.156, 0, 0.183, 0.165 },
        .{ 0, -0.082, 0, 0.171, 0.143 },
        .{ 0, 0.019, 0, 0.162, 0.123 },
    }, 0x5A17, ROBE_DK, ROBE, .{ .scale = H, .ragged = true, .sides = 22 });
    b.setMat(.plain);
    b.addCapsule(v3(-0.088 * H, 0.012 * H, 0), v3(0.088 * H, 0.012 * H, 0), 0.011 * H, 0.011 * H, 6, CORD);
    b.addBlob(v3(0, 0.010 * H, 0.086 * H), v3(0.022 * H, 0.020 * H, 0.018 * H), 5, 5, SALT);
    return b.toMesh();
}

fn lumbarMesh(role: Role) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB311 + @as(u64, @intFromEnum(role)));
    const fat = fatOf(role);
    b.setMat(.skin);
    b.addCapsule(v3(0, -0.035 * H, 0), v3(0, 0.076 * H, 0), 0.070 * H * fat, 0.083 * H * fat, 14, SCALE);
    art.mottled(&b, v3(0, 0.036 * H, 0.049 * H * fat), v3(0.056 * H * fat, 0.088 * H, 0.038 * H * fat), 12, 16, SCALE_LT, BELLY, 5);
    if (role != .shaman) return b.toMesh();
    b.addBlob(v3(0, 0.014 * H, 0.052 * H), v3(0.106 * H, 0.078 * H, 0.086 * H), 9, 7, BELLY);
    b.addBlob(v3(rng.range(-0.012, 0.012) * H, -0.014 * H, 0.058 * H), v3(0.092 * H, 0.052 * H, 0.070 * H), 8, 6, BELLY);
    b.setMat(.cloth);
    propart.clothInto(&b, &.{
        .{ 0, -0.028, 0, 0.104, 0.094 },
        .{ 0.002, 0.036, 0, 0.096, 0.086 },
        .{ 0, 0.070, 0, 0.086, 0.076 },
    }, 0xB311, ROBE_DK, ROBE, .{ .scale = H, .sides = 22 });
    return b.toMesh();
}

fn chestMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    inline for (.{ -1.0, 1.0 }) |side| {
        b.addCapsule(v3(side * 0.042 * H, 0.058 * H, 0), v3(side * SHOULDER_HALF * H, 0.058 * H, 0), 0.042 * H, 0.034 * H, 12, SCALE);
    }
    art.mottled(&b, v3(0, 0.040 * H, 0), v3(0.108 * H, 0.085 * H, 0.083 * H), 12, 19, SCALE, SCALE_LT, 6);
    b.addBlob(v3(0, -0.004 * H, 0.020 * H), v3(0.079 * H, 0.072 * H, 0.068 * H), 11, 17, BELLY);
    b.addBlob(v3(0, 0.086 * H, -0.008 * H), v3(0.090 * H, 0.034 * H, 0.076 * H), 8, 6, SCALE_DK);
    b.setMat(.plain);
    var i: u32 = 0;
    while (i < 5) : (i += 1) {
        const f = @as(f32, @floatFromInt(i)) / 4.0;
        const hgt = (0.030 + 0.026 * mathx.sinf(f * std.math.pi)) * H;
        // 0.116·H seats the sail's roots inside the chest's own crown (top 0.122·H) with the crest proud.
        b.addBlob(
            v3(0, 0.116 * H + hgt * 0.45, (-0.040 + 0.060 * f) * H),
            v3(0.006 * H, hgt, 0.016 * H),
            5,
            5,
            if (i % 2 == 0) FIN else FIN_DK,
        );
    }
    return b.toMesh();
}

fn neckMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addCapsule(v3(0, 0, 0), v3(0, 0.042 * H, -0.004 * H), 0.030 * H, 0.032 * H, 7, SCALE);
    b.setMat(.plain);
    inline for (.{ 1.0, -1.0 }) |side| {
        var i: u32 = 0;
        while (i < 3) : (i += 1) {
            const y = 0.006 * H + @as(f32, @floatFromInt(i)) * 0.013 * H;
            b.addBlob(v3(side * 0.028 * H, y, 0.006 * H), v3(0.008 * H, 0.005 * H, 0.014 * H), 5, 4, GILL);
        }
    }
    return b.toMesh();
}

fn fanColor(role: Role) rl.Color {
    return switch (role) {
        .spearman => rgba(149, 55, 19, 255),
        .netter => rgba(39, 125, 112, 255),
        .shaman => rgba(166, 134, 65, 255),
    };
}

fn fanRoot(side: f32) rl.Vector3 {
    return v3(side * 0.042 * H, 0.015 * H, 0.004 * H);
}

fn fanMesh(role: Role, side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const edge = fanColor(role);
    const count: usize = switch (role) {
        .spearman => 5,
        .netter => 6,
        .shaman => 7,
    };
    var rng = mathx.Rng.init(0xAEA + @as(u64, @intCast(count)) + @as(u64, @intFromBool(side < 0)));
    var prev = mathx.zero3;
    for (0..count) |i| {
        const f = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(count - 1));
        const sweep = mathx.sinf(f * std.math.pi);
        const r = rng.range(0.94, 1.05) * H;
        const height: f32 = switch (role) {
            .spearman => -0.048 + 0.172 * f,
            .netter => -0.061 + 0.137 * f,
            .shaman => -0.087 + 0.194 * f,
        };
        const end = v3(side * (0.058 + 0.027 * sweep - 0.026 * f) * r, height * r, (-0.063 - 0.047 * f) * r);
        b.addCapsule(mathx.zero3, end, 0.006 * H, 0.0016 * H, 6, SCALE_DK);
        if (i > 0) {
            const mid = mathx.scaleV(mathx.lerpV(prev, end, 0.5), if (role == .spearman) 0.64 else 0.84);
            for ([_]rl.Vector3{ prev, mid }, [_]rl.Vector3{ mid, end }) |a, z| {
                const n = mathx.normV(mathx.crossV(a, z));
                const back = mathx.scaleV(n, -1);
                b.triColored(.{ mathx.zero3, a, z }, .{ n, n, n }, .{ SCALE_DK, edge, edge });
                b.triColored(.{ mathx.zero3, z, a }, .{ back, back, back }, .{ SCALE_DK, edge, edge });
            }
        }
        prev = end;
    }
    return b.toMesh();
}

fn headMesh(role: Role) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    art.mottled(&b, v3(0, 0.014 * H, 0.014 * H), v3(0.053 * H, 0.049 * H, 0.060 * H), 11, 18, SCALE, SCALE_LT, 7);
    const edge = fanColor(role);
    for ([_]f32{ -1, 1 }) |s| {
        b.addCapsule(v3(s * 0.047 * H, 0.012 * H, 0.022 * H), v3(s * 0.042 * H, -0.014 * H, -0.004 * H), 0.006 * H, 0.004 * H, 7, GILL);
    }
    b.addBlob(v3(0, -0.010 * H, 0.044 * H), v3(0.034 * H, 0.026 * H, 0.036 * H), 9, 15, BELLY);
    b.setMat(.plain);
    b.addBlob(v3(0, -0.006 * H, 0.077 * H), v3(0.025 * H, 0.006 * H, 0.005 * H), 7, 13, EYE_RIM);
    for ([_]f32{ -1, 1 }) |s| {
        const eye = v3(s * 0.039 * H, 0.030 * H, 0.044 * H);
        b.addBlob(eye, v3(0.018 * H, 0.018 * H, 0.016 * H), 9, 14, EYE);
        b.addBlob(mathx.addV(eye, v3(s * 0.003 * H, 0, 0.014 * H)), v3(0.009 * H, 0.010 * H, 0.006 * H), 7, 11, EYE_RIM);
        b.addBlob(mathx.addV(eye, v3(0, 0.005 * H, 0.019 * H)), v3(0.003 * H, 0.003 * H, 0.002 * H), 4, 7, BELLY);
        const mouth = v3(0, -0.012 * H, 0.078 * H);
        const corner = v3(s * 0.027 * H, -0.007 * H, 0.066 * H);
        b.addCapsule(mouth, corner, 0.005 * H, 0.003 * H, 8, BELLY);
        if (role != .spearman) {
            const length: f32 = if (role == .shaman) 0.088 else 0.043;
            const bend = v3(s * 0.044 * H, -0.020 * H, 0.072 * H);
            b.addCapsule(corner, bend, 0.003 * H, 0.002 * H, 7, edge);
            b.addCapsule(bend, v3(s * 0.050 * H, -length * H, 0.053 * H), 0.002 * H, 0.001 * H, 6, edge);
        }
    }
    switch (role) {
        .spearman => {},
        .netter => {
            var i: u32 = 0;
            while (i < 5) : (i += 1) {
                const f = @as(f32, @floatFromInt(i)) / 4.0;
                b.addBlob(
                    v3(0, (0.052 + 0.020 * mathx.sinf(f * std.math.pi)) * H, (0.020 - 0.052 * f) * H),
                    v3(0.005 * H, 0.022 * H, 0.012 * H),
                    5,
                    4,
                    FIN,
                );
            }
        },
        .shaman => {
            b.addBlob(v3(0, 0.044 * H, 0.006 * H), v3(0.050 * H, 0.030 * H, 0.056 * H), 8, 6, BONE);
            b.addCapsule(v3(0, 0.040 * H, 0.040 * H), v3(0, 0.020 * H, 0.098 * H), 0.020 * H, 0.009 * H, 7, BONE);
            var i: u32 = 0;
            while (i < 4) : (i += 1) {
                const f = @as(f32, @floatFromInt(i)) / 3.0;
                b.addCapsule(
                    v3(0.014 * H, (0.036 - 0.008 * f) * H, (0.050 + 0.036 * f) * H),
                    v3(0.018 * H, (0.020 - 0.008 * f) * H, (0.052 + 0.036 * f) * H),
                    0.004 * H,
                    0.002 * H,
                    4,
                    SALT,
                );
            }
        },
    }
    return b.toMesh();
}

fn thighMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const len = heromod.SEG_THIGH * H;
    b.addBlob(v3(side * 0.01 * H, -len * 0.40, 0.007 * H), v3(0.046 * H, 0.105 * H, 0.048 * H), 10, 13, SCALE);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.008 * H, -len, 0), 0.040 * H, 0.030 * H, 8, SCALE);
    b.addBlob(v3(0, 0.004 * H, 0), v3(0.045 * H, 0.042 * H, 0.044 * H), 7, 5, SCALE);
    return b.toMesh();
}

fn shinMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const len = heromod.SEG_SHANK * H;
    art.mottled(&b, v3(0, -len * 0.38, -0.014 * H), v3(0.035 * H, len * 0.39, 0.038 * H), 7, 11, SCALE_DK, SCALE, 5);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.004 * H, -len, 0.004 * H), 0.030 * H, 0.020 * H, 8, SCALE_DK);
    b.addBlob(v3(0, 0.002 * H, 0), v3(0.034 * H, 0.032 * H, 0.034 * H), 6, 5, SCALE);
    b.setMat(.plain);
    b.addBlob(v3(side * 0.024 * H, -len * 0.48, -0.016 * H), v3(0.005 * H, 0.052 * H, 0.022 * H), 5, 4, FIN_DK);
    return b.toMesh();
}

fn toeTip(side: f32, toe: f32) rl.Vector3 {
    return v3(side * toe * 0.052 * H, -0.020 * H, (0.183 - 0.020 * @abs(toe) - 0.006 * toe) * H);
}

fn footMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    art.mottled(&b, v3(0, 0.002 * H, 0.046 * H), v3(0.037 * H, 0.032 * H, 0.092 * H), 7, 13, SCALE_DK, SCALE, 6);
    b.addBlob(v3(0, -0.015 * H, 0.108 * H), v3(0.055 * H, 0.014 * H, 0.048 * H), 6, 13, FIN_DK);
    for ([_]f32{ -1, 0, 1 }) |toe| {
        const root = v3(side * toe * 0.022 * H, -0.009 * H, 0.080 * H);
        const tip = toeTip(side, toe);
        b.addCapsule(root, tip, 0.016 * H, 0.009 * H, 8, SCALE);
        b.addBlob(tip, v3(0.010 * H, 0.008 * H, 0.013 * H), 5, 8, FIN);
    }
    return b.toMesh();
}

fn upperArmMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const len = heromod.SEG_UPARM * H;
    art.mottled(&b, v3(0, -len * 0.38, 0.009 * H), v3(0.034 * H, len * 0.39, 0.037 * H), 7, 11, SCALE_DK, SCALE, 5);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.010 * H, -len, 0), 0.030 * H, 0.022 * H, 7, SCALE);
    b.addBlob(v3(0, 0.004 * H, 0), v3(0.034 * H, 0.032 * H, 0.034 * H), 6, 5, SCALE);
    return b.toMesh();
}

fn forearmMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    const len = heromod.SEG_FOREARM * H;
    art.mottled(&b, v3(0, -len * 0.38, -0.005 * H), v3(0.028 * H, len * 0.39, 0.030 * H), 7, 11, SCALE_DK, SCALE, 5);
    b.addCapsule(v3(0, 0, 0), v3(side * 0.008 * H, -len, 0), 0.023 * H, 0.016 * H, 7, SCALE_LT);
    b.addBlob(v3(0, 0.002 * H, 0), v3(0.026 * H, 0.025 * H, 0.026 * H), 6, 5, SCALE);
    b.setMat(.plain);
    b.addBlob(v3(side * 0.020 * H, -len * 0.5, -0.010 * H), v3(0.004 * H, 0.046 * H, 0.016 * H), 5, 4, FIN_DK);
    return b.toMesh();
}

fn handMesh(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    b.addBlob(v3(0, -0.016 * H, 0.004 * H), v3(0.020 * H, 0.022 * H, 0.018 * H), 6, 5, SCALE_LT);
    b.setMat(.plain);
    for ([_]f32{ -1, 0, 1 }) |digit| {
        const x = digit * 0.012 * H;
        const knuckle = v3(x, -(0.047 - 0.004 * @abs(digit)) * H, 0.014 * H);
        b.addCapsule(v3(x, -0.021 * H, 0.006 * H), knuckle, 0.008 * H, 0.006 * H, 7, SCALE_LT);
        b.addCapsule(knuckle, v3(x - side * 0.008 * H, -0.058 * H, 0.026 * H), 0.006 * H, 0.003 * H, 6, FIN);
    }
    return b.toMesh();
}

fn tridentMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addCapsule(v3(0, 0.34 * H, 0), v3(0, -0.60 * H, 0), 0.012 * H, 0.010 * H, 7, TOTEM);
    b.addCapsule(v3(0, 0.30 * H, 0), v3(0, 0.36 * H, 0), 0.016 * H, 0.014 * H, 6, CORD);
    b.addCapsule(v3(-0.026 * H, 0.360 * H, 0), v3(0.026 * H, 0.360 * H, 0), 0.010 * H, 0.010 * H, 8, BONE);
    var i: i32 = 0;
    while (i < 3) : (i += 1) {
        const f = @as(f32, @floatFromInt(i)) - 1.0;
        const tipY = 0.50 * H;
        b.addCapsule(v3(f * 0.026 * H, 0.36 * H, 0), v3(f * 0.030 * H, tipY, 0), 0.008 * H, 0.002 * H, 6, BONE);
        b.addCapsule(v3(f * 0.030 * H, tipY - 0.030 * H, 0), v3(f * 0.048 * H, tipY - 0.058 * H, 0), 0.004 * H, 0.001 * H, 4, BONE);
    }
    return b.toMesh();
}

fn netBundleMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xF15E);
    b.setMat(.plain);
    b.addBlob(v3(0, -0.020 * H, 0.006 * H), v3(0.040 * H, 0.034 * H, 0.038 * H), 7, 6, CORD);
    var i: u32 = 0;
    var knees: [7]rl.Vector3 = undefined;
    var tips: [7]rl.Vector3 = undefined;
    while (i < tips.len) : (i += 1) {
        const a = @as(f32, @floatFromInt(i)) * std.math.tau / tips.len + rng.signed() * 0.23;
        const spread = rng.range(0.041, 0.063) * H;
        const drop = rng.range(0.16, 0.30) * H;
        const kx = mathx.cosf(a) * spread;
        const kz = mathx.sinf(a) * spread * 0.7 + 0.010 * H;
        const knee = v3(kx, -0.060 * H - drop * 0.45, kz);
        const tip = v3(kx * rng.range(0.5, 1.4), -0.050 * H - drop, kz * rng.range(0.4, 1.2));
        b.addCapsule(v3(0, -0.036 * H, 0.006 * H), knee, 0.009 * H, 0.007 * H, 5, CORD);
        b.addCapsule(knee, tip, 0.007 * H, 0.004 * H, 4, CORD);
        knees[i] = knee;
        tips[i] = tip;
        b.addBlob(tip, v3(0.012 * H, 0.009 * H, 0.012 * H), 5, 8, SALT);
    }
    for (knees, 0..) |point, j| {
        const next = (j + 1) % tips.len;
        b.addCapsule(point, tips[next], 0.003 * H, 0.003 * H, 5, CORD);
        b.addCapsule(knees[next], tips[j], 0.003 * H, 0.003 * H, 5, CORD);
    }
    return b.toMesh();
}

fn netFlightMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    const R = 0.46 * H;
    var i: u32 = 0;
    while (i < 12) : (i += 1) {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / 12.0;
        const nxt = std.math.tau * @as(f32, @floatFromInt(i + 1)) / 12.0;
        b.addCapsule(
            v3(mathx.cosf(a) * R, 0, mathx.sinf(a) * R),
            v3(mathx.cosf(nxt) * R, 0, mathx.sinf(nxt) * R),
            0.008 * H,
            0.008 * H,
            4,
            CORD,
        );
        b.addBlob(v3(mathx.cosf(a) * R, -0.010 * H, mathx.sinf(a) * R), v3(0.014 * H, 0.012 * H, 0.014 * H), 5, 4, SALT);
        if (i < 6) {
            const opp = a + std.math.pi;
            b.addCapsule(
                v3(mathx.cosf(a) * R, 0, mathx.sinf(a) * R),
                v3(mathx.cosf(opp) * R, 0, mathx.sinf(opp) * R),
                0.004 * H,
                0.004 * H,
                4,
                CORD,
            );
        }
    }
    return b.toMesh();
}

fn rattleMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addCapsule(v3(0, 0.18 * H, 0), v3(0, -0.10 * H, 0), 0.011 * H, 0.009 * H, 6, TOTEM);
    b.addCapsule(v3(0, 0.16 * H, -0.020 * H), v3(0, 0.26 * H, 0.030 * H), 0.016 * H, 0.010 * H, 7, BONE);
    var i: u32 = 0;
    while (i < 5) : (i += 1) {
        const f = @as(f32, @floatFromInt(i)) / 4.0;
        b.addCapsule(
            v3(0.008 * H, (0.18 + 0.070 * f) * H, (-0.014 + 0.038 * f) * H),
            v3(0.014 * H, (0.16 + 0.070 * f) * H, (-0.010 + 0.038 * f) * H),
            0.003 * H,
            0.0015 * H,
            4,
            SALT,
        );
    }
    var j: u32 = 0;
    while (j < 3) : (j += 1) {
        b.addBlob(v3(0, (0.06 + 0.036 * @as(f32, @floatFromInt(j))) * H, 0), v3(0.020 * H, 0.005 * H, 0.020 * H), 6, 4, SALT);
    }
    return b.toMesh();
}


test "THE THREE PICK DIFFERENT THINGS FROM THE SAME PLACE — that is what makes them a band" {
    const near = 1.8;
    const mid = 6.0;
    try std.testing.expectEqual(Choice.thrust, classify(.spearman, near, near, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.back, classify(.netter, near, near, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.back, classify(.shaman, near, near, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.net, classify(.netter, mid, mid, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.close, classify(.spearman, mid, mid, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.back, classify(.shaman, mid, mid, 0, 1.0, true, false, false, false));
}

test "THE NET IS NOT A MELEE MOVE — inside `NET_MIN` he cannot throw it and has to give ground" {
    try std.testing.expectEqual(Choice.back, classify(.netter, NET_MIN - 0.2, NET_MIN - 0.2, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.net, classify(.netter, NET_MIN + 0.2, NET_MIN + 0.2, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.close, classify(.netter, NET_R + 1.0, NET_R + 1.0, 0, 1.0, true, false, false, false));
}

test "THE SHAMAN SPENDS THE RITE ON WOUNDS AND NOT ON SCRATCHES" {
    try std.testing.expectEqual(Choice.rest, classify(.shaman, 10.0, 10.0, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.rite, classify(.shaman, 10.0, 10.0, 0, 1.0, true, true, false, false));
    try std.testing.expectEqual(Choice.rest, classify(.shaman, 10.0, 10.0, 0, 1.0, false, true, false, false));
}

test "THE NET TAKES HIS FEET AND BUYS EXACTLY ONE THRUST" {
    std.debug.print("\n  fishmen: net holds {d:.2} s; a thrust lands at {d:.2} s and the next at {d:.2} s\n", .{
        NET_HOLD,
        THRUST_WIND + THRUST_STRIKE,
        THRUST_WIND + THRUST_STRIKE + THRUST_RECOVER,
    });
    try std.testing.expect(NET_HOLD > THRUST_WIND + THRUST_STRIKE);
    try std.testing.expect(NET_HOLD < THRUST_WIND + THRUST_STRIKE + THRUST_RECOVER);

        // The hero's own half of this — held feet, live sword — is pinned in `hero.zig`, where his test rig is.
}

test "A NET IN THE AIR OUTLIVES THE THROWER, AND IT CAN BE STEPPED OUT OF" {
    var f = Fishman.spawnAs(.netter, mathx.zero3, 0, 1.0, 0.3);
    const hero = v3(0, 0, 6.0);
    f.facing = mathx.headingXZ(mathx.dirXZ(f.pos, hero));
    f.debugAct();
    var caught = false;
    var flew = false;
    var t: f32 = 0;
    while (t < 3.0) : (t += 1.0 / 60.0) {
        _ = f.update(1.0 / 60.0, hero, 400, .{}, false);
        if (f.net.live) flew = true;
        if (f.snared > 0) caught = true;
    }
    try std.testing.expect(flew);
    try std.testing.expect(caught);

    var g = Fishman.spawnAs(.netter, mathx.zero3, 0, 1.0, 0.3);
    g.facing = mathx.headingXZ(mathx.dirXZ(g.pos, hero));
    g.debugAct();
    var dodged = true;
    var at = hero;
    t = 0;
    while (t < 3.0) : (t += 1.0 / 60.0) {
        at.x += heromod.RUN_SPEED_BANK * (1.0 / 60.0);
        _ = g.update(1.0 / 60.0, at, 400, .{}, false);
        if (g.snared > 0) dodged = false;
    }
    std.debug.print("  the net travels: standing still it lands, running sideways it does not\n", .{});
    try std.testing.expect(dodged);
}

test "A STROKE ON THE RELEASE FRAME KEEPS THE NET IN HIS HANDS — it is thrown after the blade is billed" {
    const dt: f32 = 1.0 / 60.0;
    const hero = v3(0, 0, 6.0);
    for ([_]bool{ false, true }) |struck| {
        var f = Fishman.spawnAs(.netter, mathx.zero3, 0, 1.0, 0.3);
        f.facing = mathx.headingXZ(mathx.dirXZ(f.pos, hero));
        f.debugAct();
        var guard: usize = 0;
        while (f.state == .cast and f.t + dt < NET_LOOSE and guard < 600) : (guard += 1) _ = f.update(dt, hero, 400, .{}, false);
        const blade: foe.Blade = if (struck) foe.shaftThrough(f.centerWorld(), .{ .dmg = 40 }) else .{};
        _ = f.update(dt, hero, 400, blade, false);
        try std.testing.expectEqual(!struck, f.net.live);
        try std.testing.expectEqual(struck, f.staggered());
    }
}

test "an absent fishman neither calls for nor receives a rite" {
    var s = Shoal{ .model = undefined, .n = 1 };
    const f = &s.band[0];
    f.* = Fishman.spawnAs(.spearman, mathx.zero3, 0, 1, 0.5);
    f.vit.hp = f.vit.hpMax * 0.25;
    const before = f.vit.hp;
    f.leash.win.in = 0;
    try std.testing.expect(!s.hurt());
    s.mend(mathx.zero3);
    try std.testing.expectEqual(before, f.vit.hp);
    f.leash.win.in = foe.WIN_SOLID;
    try std.testing.expect(s.hurt());
    s.mend(mathx.zero3);
    try std.testing.expect(f.vit.hp > before);
}

test "THE RITE PUTS BACK A SHARE OF EACH BODY'S OWN BAR — and it reaches the whole band" {
    var s = Shoal{ .model = undefined };
    s.band[0] = Fishman.spawnAs(.shaman, mathx.zero3, 0, 1.0, 0.3);
    s.band[1] = Fishman.spawnAs(.spearman, v3(0, 0, 3.0), 0, 1.0, 0.5);
    s.band[2] = Fishman.spawnAs(.netter, v3(0, 0, 6.0), 0, 1.0, 0.7);
    s.band[3] = Fishman.spawnAs(.spearman, v3(0, 0, -(RITE_RANGE + 6.0)), 0, 1.0, 0.9);
    s.n = 4;
    for (s.live()) |*f| f.vit.hp = f.vit.hpMax * 0.5;
    const before = [_]f32{ s.band[0].vit.hp, s.band[1].vit.hp, s.band[2].vit.hp, s.band[3].vit.hp };

    const hero = v3(0, 0, 12.0);
    var rang = false;
    var t: f32 = 0;
    while (t < 12.0) : (t += 1.0 / 60.0) {
        _ = s.update(1.0 / 60.0, hero, 400, .{});
        if (s.band[0].rang) {
            rang = true;
            break;
        }
    }
    try std.testing.expect(rang);
    for (0..3) |i| {
        const want = before[i] + s.band[i].vit.hpMax * RITE_HEAL_FRAC;
        try std.testing.expectApproxEqAbs(want, s.band[i].vit.hp, 1e-3);
    }
    try std.testing.expectApproxEqAbs(before[3], s.band[3].vit.hp, 1e-4);
    std.debug.print("  rite: +{d:.0}% of each body's own bar over {d:.0} m — the one outside it got nothing\n", .{ RITE_HEAL_FRAC * 100.0, RITE_RANGE });
}

test "KILL THE SHAMAN FIRST: it is worth the most and it is the softest thing there" {
    try std.testing.expect(spec(.shaman).souls > spec(.spearman).souls);
    try std.testing.expect(spec(.shaman).souls > spec(.netter).souls);
    try std.testing.expect(spec(.shaman).hp < spec(.spearman).hp);
    try std.testing.expect(spec(.shaman).hp < spec(.netter).hp);
    try std.testing.expect(spec(.shaman).wantMin > spec(.netter).wantMin);
    try std.testing.expect(spec(.netter).wantMin > spec(.spearman).wantMin);
    std.debug.print("  souls {d}/{d}/{d}, hp {d:.0}/{d:.0}/{d:.0}, band {d:.1}/{d:.1}/{d:.1} m\n", .{
        spec(.spearman).souls,   spec(.netter).souls,   spec(.shaman).souls,
        spec(.spearman).hp,      spec(.netter).hp,      spec(.shaman).hp,
        spec(.spearman).wantMin, spec(.netter).wantMin, spec(.shaman).wantMin,
    });
}

test "the roles are a contiguous run and the map can post each of them" {
    try std.testing.expectEqual(Role.spearman, roleOf(.fish_spearman).?);
    try std.testing.expectEqual(Role.netter, roleOf(.fish_netter).?);
    try std.testing.expectEqual(Role.shaman, roleOf(.fish_shaman).?);
    try std.testing.expect(roleOf(.toad) == null);
    inline for (.{ Role.spearman, Role.netter, Role.shaman }) |r| {
        try std.testing.expectEqual(r, roleOf(kindOf(r)).?);
    }
}

test "the trident is the longest common reach in the game, and it is telegraphed" {
    try std.testing.expect(THRUST_R > 2.5);
    var f = Fishman.spawnAs(.spearman, mathx.zero3, 0, 1.0, 0.3);
    const hero = v3(0, 0, 2.3);
    f.facing = mathx.headingXZ(mathx.dirXZ(f.pos, hero));
    f.debugAct();
    var landed: u32 = 0;
    var firstAt: f32 = 0;
    var t: f32 = 0;
    while (t < THRUST_WIND + THRUST_STRIKE + THRUST_RECOVER + 0.1) : (t += 1.0 / 60.0) {
        if (f.update(1.0 / 60.0, hero, 400, .{}, false) != null) {
            if (landed == 0) firstAt = t;
            landed += 1;
        }
    }
    try std.testing.expectEqual(@as(u32, 1), landed);
    try std.testing.expect(firstAt >= foe.TELL_MIN);
    std.debug.print("  trident: {d:.1} m of reach, arriving at {d:.2} s\n", .{ THRUST_R, firstAt });
}

/// The shaft runs -0.60 H to +0.50 H, so this is butt-to-point.
fn tridentAxis(f: *const Fishman) rl.Vector3 {
    const butt = foe.markOn(f.xf[HELD], v3(0, -0.60 * H, 0));
    const tip = foe.markOn(f.xf[HELD], v3(0, 0.50 * H, 0));
    return mathx.normV(mathx.subV(tip, butt));
}

test "THE TRIDENT IS CARRIED POINT-FIRST — measured off the posed bone, never reasoned from the matrix" {
    var f = Fishman.spawnAs(.spearman, mathx.ground(0, 0), 0, 1.0, 0.4);
    f.pose();
    const ax = tridentAxis(&f);
    const fwd = mathx.headingDir(f.facing);
    const lead = ax.x * fwd.x + ax.z * fwd.z;
    const pitch = mathx.degrees(std.math.asin(mathx.clampF(ax.y, -1, 1)));
    std.debug.print("\n  trident at yaw {d:.0}: leads {d:.2} along his facing, pitch {d:.0} deg\n", .{ TRIDENT_YAW, lead, pitch });
    try std.testing.expect(lead > 0.55);
    try std.testing.expect(pitch > -30.0 and pitch < 45.0);
}

test "THE SUPPORT HAND HOLDS THE TRIDENT THROUGH THE THRUST" {
    for ([_]f32{ 0.75, 1, 1.5 }) |scale| {
        var f = Fishman.spawnAs(.spearman, mathx.zero3, 0, scale, 0.37);
        f.debugAct();
        var t: f32 = 0;
        var worst: f32 = 0;
        while (t < THRUST_WIND + THRUST_STRIKE + THRUST_RECOVER) : (t += 1.0 / 60.0) {
            _ = f.update(1.0 / 60.0, v3(0, 0, 1.2 * scale), 200, .{}, false);
            const target = foe.markOn(f.xf[HELD], v3(0, 0.14 * H, 0));
            const wrist = foe.markOn(f.xf[WRL], mathx.zero3);
            const butt = foe.markOn(f.xf[HELD], v3(0, -0.60 * H, 0));
            const tip = foe.markOn(f.xf[HELD], v3(0, 0.50 * H, 0));
            for ([_]usize{ SPINE, CHEST }) |bone| {
                const center = foe.markOn(f.xf[bone], mathx.zero3);
                const gap = mathx.lenV(mathx.subV(center, mathx.closestOnSegV(center, butt, tip)));
                try std.testing.expect(gap > 0.12 * H * f.rigSize());
            }
            worst = @max(worst, mathx.lenV(mathx.subV(target, wrist)));
        }
        std.debug.print("\n  trident support hand scale {d:.2}: {d:.3} m\n", .{ scale, worst });
        try std.testing.expect(worst < 0.04 * scale);
    }
}

test "the thrust is a LINE down his facing, not a fan across his front" {
    try std.testing.expect(THRUST_HALF_W < 1.25);
    try std.testing.expect(THRUST_HALF_W > foe.HERO_R);
    const was = (THRUST_R + foe.HERO_REACH) * @sqrt(1.0 - 0.62 * 0.62);
    std.debug.print("  thrust bills {d:.2} m either side of the drive (was {d:.2} m)\n", .{ THRUST_HALF_W, was });

    var f = Fishman.spawnAs(.spearman, mathx.ground(0, 0), 0, 1.0, 0.4);
    const reach = foe.hurtReach(THRUST_R, 1.0);
    const fwd = mathx.headingDir(f.facing);
    const onLine = v3(fwd.x * (reach - 0.4), 0, fwd.z * (reach - 0.4));
    try std.testing.expect(foe.inFront(f.pos, f.facing, onLine, reach, THRUST_FRONT_DOT));
    const side = v3(onLine.x - fwd.z * 2.4, 0, onLine.z + fwd.x * 2.4);
    try std.testing.expect(!foe.inFront(f.pos, f.facing, side, reach, THRUST_FRONT_DOT));
    f.pose();
}

test "THE TWO THAT FIGHT THROW THEMSELVES OUT OF THE WAY — and the one in the robe cannot" {
    const close = ROLL_TRIGGER_R - 0.2;
    try std.testing.expectEqual(Choice.roll, classify(.spearman, close, close, 0, 1.0, false, false, false, true));
    try std.testing.expectEqual(Choice.roll, classify(.netter, close, close, 0, 1.0, false, false, false, true));
    try std.testing.expectEqual(Choice.back, classify(.shaman, close, close, 0, 1.0, false, false, false, true));
    try std.testing.expectEqual(Choice.thrust, classify(.spearman, close, close, 0, 1.0, true, false, false, true));
    const far = ROLL_TRIGGER_R + 2.0;
    try std.testing.expectEqual(Choice.close, classify(.spearman, far, far, 0, 1.0, false, false, false, true));
}

test "the rolling fish turn over once with the feet clear and both hands on the spear" {
    for ([_]Role{ .spearman, .netter }) |role| {
        for ([_]f32{ wf.FOE_SCALE_LO, 1, wf.FOE_SCALE_HI }) |size| {
            var f = Fishman.spawnAs(role, mathx.zero3, 0, size, 0.25);
            f.enterRoll(v3(0, 0, 2));
            var turns: usize = 0;
            var inverted = false;
            for (0..97) |i| {
                f.t = @as(f32, @floatFromInt(i)) * ROLL_DUR / 96;
                f.pose();
                const upside = f.xf[SKULL].m13 < f.xf[ROOT].m13;
                if (upside and !inverted) turns += 1;
                inverted = upside;
                for ([_]usize{ ANKL, ANKR }) |ankle| {
                    const toe = foe.markOn(f.xf[ankle], v3(0, -0.02 * H, 0.183 * H));
                    try std.testing.expect(toe.y > -0.001);
                }
                if (role == .spearman) {
                    for ([_]usize{ WRL, WRR }, [_]f32{ 0.14, 0 }) |wrist, distance| {
                        const grip = foe.markOn(f.xf[HELD], v3(0, distance * H, 0));
                        try std.testing.expect(mathx.lenV(mathx.subV(grip, foe.markOn(f.xf[wrist], mathx.zero3))) < 0.04 * size);
                    }
                }
            }
            try std.testing.expectEqual(@as(usize, 1), turns);
            try std.testing.expect(!inverted);
        }
    }
}

test "the shoal's gill fans flare without leaving the skull" {
    for (SPEC) |row| {
        var f = Fishman.spawnAs(row.role, mathx.zero3, 0, 1, 0.25);
        const before = f.fanXf;
        const restHead = rl.math.matrixInvert(f.xf[SKULL]);
        f.motion.load = 1;
        f.pose();
        const loadedHead = rl.math.matrixInvert(f.xf[SKULL]);
        for ([_]f32{ 1, -1 }, 0..) |side, i| {
            const base = foe.markOn(f.xf[SKULL], fanRoot(side));
            const tip = v3(side * 0.06 * H, 0, -0.09 * H);
            try std.testing.expect(mathx.lenV(mathx.subV(base, foe.markOn(f.fanXf[i], mathx.zero3))) < 0.0001);
            const rest = foe.markOn(mul(before[i], restHead), tip);
            const flare = foe.markOn(mul(f.fanXf[i], loadedHead), tip);
            try std.testing.expect(side * (flare.x - rest.x) > 0.02 * H);
            try std.testing.expect(mathx.lenV(mathx.subV(flare, rest)) > 0.04 * H);
        }
    }
}

test "THE ROLL HAS I-FRAMES, AND FRAMES AT BOTH ENDS THAT ARE NOT" {
    var f = Fishman.spawnAs(.spearman, mathx.ground(0, 0), 0, 1.0, 0.4);
    f.enterRoll(mathx.ground(0, 3));
    const dt = 1.0 / 60.0;
    var t: f32 = 0;
    var open: u32 = 0;
    var shut: u32 = 0;
    const from = f.pos;
    while (t < ROLL_DUR) : (t += dt) {
        _ = f.update(dt, mathx.ground(0, 3), 400, .{}, false);
        if (f.invulnerable()) shut += 1 else open += 1;
    }
    const went = mathx.distXZ(from, f.pos);
    std.debug.print("\n  fishman roll: {d:.2} m in {d:.2} s, {d} frames gone of {d} ({d:.0}% vulnerable)\n", .{ went, ROLL_DUR, shut, shut + open, 100.0 * @as(f32, @floatFromInt(open)) / @as(f32, @floatFromInt(shut + open)) });
    try std.testing.expect(shut > 0 and open > shut);
    try std.testing.expect(went > ROLL_TRIGGER_R);
    try std.testing.expect(!f.invulnerable());
}

test "a blow thrown into the i-frames passes through, and the one that leads it does not" {
    const dt = 1.0 / 60.0;
    const swing = foe.Blade{ .active = true, .r = 1.2, .a = mathx.ground(0, 0), .b = mathx.ground(0, 0), .hit = .{ .dmg = 40 } };
    var gone = Fishman.spawnAs(.spearman, mathx.ground(0, 0), 0, 1.0, 0.4);
    gone.enterRoll(mathx.ground(0, 3));
    gone.t = (ROLL_IFRAME_IN + ROLL_IFRAME_OUT) * 0.5;
    const hp0 = gone.vit.hp;
    gone.tryHit(swing);
    try std.testing.expectApproxEqAbs(hp0, gone.vit.hp, 1e-4);
    var late = Fishman.spawnAs(.spearman, mathx.ground(0, 0), 0, 1.0, 0.4);
    late.enterRoll(mathx.ground(0, 3));
    late.t = ROLL_IFRAME_OUT + dt;
    late.pose();
    late.tryHit(.{ .active = true, .r = 1.2, .a = late.centerWorld(), .b = late.centerWorld(), .hit = .{ .dmg = 40 } });
    try std.testing.expect(late.vit.hp < hp0);
}

test "BIGGER: the two that fight out-measure the one that hides behind them" {
    var spear = Fishman.spawnAs(.spearman, mathx.ground(0, 0), 0, 1.0, 0.4);
    var net = Fishman.spawnAs(.netter, mathx.ground(0, 0), 0, 1.0, 0.4);
    var sham = Fishman.spawnAs(.shaman, mathx.ground(0, 0), 0, 1.0, 0.4);
    spear.pose();
    net.pose();
    sham.pose();
    std.debug.print("  fishmen: spearman {d:.2} m tall / {d:.2} m wide, netter {d:.2}/{d:.2}, shaman {d:.2}/{d:.2}\n", .{
        spear.topWorld().y, spear.bodyR() * 2, net.topWorld().y, net.bodyR() * 2, sham.topWorld().y, sham.bodyR() * 2,
    });
    try std.testing.expect(spear.topWorld().y > sham.topWorld().y);
    try std.testing.expect(net.topWorld().y > sham.topWorld().y);
    try std.testing.expect(sham.bodyR() > spear.bodyR() and sham.bodyR() > net.bodyR());
}

test "THE TRIDENT LANDS ON THE MAN WHERE HE STANDS — thrown for real, anywhere its own band picks it" {
    const dt: f32 = 1.0 / 120.0;
    var misses: usize = 0;
    var thrown: usize = 0;
    var widest: f32 = 0;
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, wf.FOE_SCALE_HI }) |scale| {
        const probe = Fishman.spawnAs(.spearman, mathx.ground(0, 0), 0, scale, 0.31);
        const apart = foe.closestApproach(probe.bodyR());
        var lo: f32 = apart;
        var hi: f32 = AGGRO_R;
        for (0..48) |_| {
            const mid = (lo + hi) * 0.5;
            const g = mathx.maxF(0, mid - foe.HERO_R - probe.bodyR());
            if (classify(.spearman, g, mid, 0, scale, true, false, false, false) == Choice.thrust) lo = mid else hi = mid;
        }
        const far = lo;
        widest = @max(widest, far - thrustBand(probe.rigSize()));
        for ([_]f32{ 0, 30, 55 }) |deg| {
            for ([_]f32{ 0.0, 0.34, 0.67, 0.92, 1.0 }) |u| {
                const stand = lerpF(apart + 0.05, far - 0.002, u);
                const gap = mathx.maxF(0, stand - foe.HERO_R - probe.bodyR());
                if (classify(.spearman, gap, stand, 0, scale, true, false, false, false) != Choice.thrust) continue;
                thrown += 1;
                const a = mathx.radians(deg);
                var c = Fishman.spawnAs(.spearman, mathx.ground(0, 0), 0, scale, 0.31);
                const hero = v3(@sin(a) * stand, 0, @cos(a) * stand);
                c.enter(.thrust);
                var hit = false;
                var guard: usize = 0;
                while (guard < 2000) : (guard += 1) {
                    if (c.update(dt, hero, 400.0, .{}, false) != null) {
                        hit = true;
                        break;
                    }
                    if (c.state != .thrust) break;
                }
                if (!hit) {
                    misses += 1;
                    std.debug.print("\n  x{d:.2} at {d:.2} m, {d:.0} deg off: MISSED — the band runs to {d:.2} m, the thrust bills to {d:.2}\n", .{ scale, stand, deg, far, foe.hurtReach(THRUST_R, probe.rigSize()) });
                }
            }
        }
    }
    std.debug.print("\n  fishman spearman: {d} stands thrown across three scales, {d} billed nothing; band overruns its reach by at most {d:.2} m\n", .{ thrown, misses, widest });
    try std.testing.expectEqual(@as(usize, 0), misses);
    try std.testing.expect(widest <= 0.001);
}
