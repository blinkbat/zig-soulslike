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


/// OWNER: BIGGER. 1.75 of the hero; the halves below ride the same 1.21 over the 2.60 m it was authored at.
pub const H: f32 = 3.15;

const HIP_HALF = heromod.HIP_HALF * 1.50;
const SHOULDER_HALF = heromod.SHOULDER_HALF * 1.60;
const REST = heromod.restHumanoid(HIP_HALF, SHOULDER_HALF, H);

const N = heromod.N;
const ROOT = heromod.ROOT;
const SPINE = heromod.SPINE;
const CHEST = heromod.CHEST;
const NECK = heromod.NECK;
const CROWN = heromod.HEAD;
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
/// The wings are the arms; the held slot is a shared-rig placeholder.
const HELD = heromod.HELD;

const solePatches = [_]heromod.SolePatch{
    .{ .bone = ANKL, .heel = 0.064 * H, .toe = 0.139 * H, .halfW = 0.062 * H, .drop = 0.044 * H },
    .{ .bone = ANKR, .heel = 0.064 * H, .toe = 0.139 * H, .halfW = 0.062 * H, .drop = 0.044 * H },
};

const STONE = rgba(74, 72, 69, 255);
const STONE_LT = rgba(98, 96, 92, 255);
const STONE_DK = rgba(38, 37, 35, 255);
const GRANITE = rgba(58, 57, 55, 255);
const LICHEN = rgba(52, 62, 40, 255);
const LICHEN_LT = rgba(72, 84, 54, 255);
const BEAK = rgba(88, 78, 58, 255);
const BEAK_LT = rgba(116, 104, 78, 255);
const SOCKET = rgba(18, 17, 16, 255);
const EYE_COLD = rgba(30, 32, 34, 255);
const EYE_LIT = rgba(255, 196, 86, 255);
const DUST = rgba(96, 92, 86, 235);
const CHIP = rgba(66, 64, 61, 240);

pub var AGGRO_R: f32 = 12.0;
const HOME_R: f32 = 2.2;
const WAKE_R: f32 = 4.6;

const WALK_SPEED: f32 = heromod.WALK_SPEED_BANK * 0.62;
const CHASE_SPEED: f32 = heromod.WALK_SPEED_BANK * 1.02;
const ACCEL: f32 = 3.2;
const TURN_RATE: f32 = 2.1;

const BODY_R: f32 = 0.63;
const HURT_R: f32 = 1.06;
const CENTER_F: f32 = 0.54;
const TOP_F: f32 = 1.04;
const LOCK_AT = v3(0, 0.06 * H, 0);

/// TOUGH IS HP AND POISE, NOT SPEED. Over the birchwight's 180, well under the mastodon's 560.
const HP_MAX: f32 = 300.0;
/// Over two of the hero's heavies (22 each).
const POISE_MAX: f32 = 48.0;
const STANCE_MAX: f32 = 72.0;
const RESISTS = combat.resists(.{ .fire = 55, .cold = -45, .lightning = -30, .chaos = 25 });
pub var SOULS: u32 = 380;

const DEATH_DUR: f32 = 1.45;
const DISS_DUR: f32 = 1.05;
const SHOVE_DECAY: f32 = 7.0;
const DISSOLVE = foe.Dissolve{ .rate = 54.0, .spread = 0.75, .rise = 0.45, .flake = CHIP };

pub const SHOVE = foe.Push{ .light = 0.55, .heavy = 1.35 };


/// Its own name so it can be retuned deeper into the night than the horizon.
const WAKE_NIGHT: f32 = foe.NIGHTFALL;
/// How lit a SLEEPING one's eyes are once night is full, and the share of the night the catch starts at.
const STONE_EYE: f32 = 0.55;
const STONE_EYE_FROM: f32 = 0.18;

const WAKE_DUR: f32 = 1.25;
const EYE_LEAD: f32 = 0.50;
const SEAT_DUR: f32 = 1.60;
const SEAT_R: f32 = 0.85;

comptime {
    std.debug.assert(WAKE_DUR * EYE_LEAD >= foe.TELL_MIN * 2.0);
}


const Attack = struct {
    windDur: f32,
    strikeDur: f32,
    recoverDur: f32,
    cd: f32,
    minR: f32,
    maxR: f32,
    frontDot: f32,
    hit: combat.Hit,
};

pub const RAKE: usize = 0;
pub const SLAM: usize = 1;

pub const RAKE_HIT = combat.Hit{ .dmg = 19, .poise = 20, .stance = 8 };
pub const SLAM_HIT = combat.Hit{ .dmg = 33, .poise = 32, .stance = 16, .launch = combat.SLAM_LAUNCH };

const MOVES_BANK = [_]Attack{
    .{ .windDur = 0.58, .strikeDur = 0.20, .recoverDur = 0.52, .cd = 2.3, .minR = 0, .maxR = 2.95, .frontDot = 0.40, .hit = RAKE_HIT },
    .{ .windDur = 0.94, .strikeDur = 0.24, .recoverDur = 0.98, .cd = 5.2, .minR = 0, .maxR = 2.65, .frontDot = 0.52, .hit = SLAM_HIT },
};
pub var MOVES = MOVES_BANK;

const IMPACT_K: f32 = foe.MELEE_IMPACT_K;

comptime {
    const named = .{ .{ RAKE, RAKE_HIT }, .{ SLAM, SLAM_HIT } };
    if (named.len != MOVES.len) @compileError("owlbear: MOVES and the named indices disagree on how many strikes there are");
    for (named) |row| {
        if (!std.meta.eql(MOVES_BANK[row[0]].hit, row[1])) @compileError("owlbear: a named index no longer points at its own row of MOVES");
    }
    for (MOVES_BANK) |mv| std.debug.assert(mv.windDur >= foe.TELL_MIN);
}

pub fn moveClock(which: usize) foe.Clock {
    return foe.moveClock(MOVES[@min(which, MOVES.len - 1)]);
}


const BURST_R: f32 = 1.55;
const BURST_CD: f32 = 7.5;
const BURST_GATHER: f32 = 0.22;
const BURST_FLIGHT: f32 = 0.52;
const BURST_LAND: f32 = 0.38;
const BURST_DIST: f32 = 5.4;
const BURST_RISE: f32 = 0.58;
const BURST_LOOSE_K: f32 = 0.45;

comptime {
    std.debug.assert(BURST_GATHER >= foe.TELL_MIN * 0.6);
    std.debug.assert(BURST_DIST > BURST_R * 3.0);
}

pub const QUILLS_PER_BURST: usize = 5;
const QUILL_FAN: f32 = 62.0;
pub const QUILL_R: f32 = 0.075;
/// **UNDER A SPRINT AND OVER A WALK.** `hero.SPRINT_SPEED` is 5.1, so a quill at 12.5 cannot be outrun.
pub const QUILL_SPEED: f32 = 12.5;
/// Seconds in the air. At 12.5 m/s this is 16 m of reach, past `AGGRO_R` — the fan is spent by distance.
pub const QUILL_LIFE: f32 = 1.3;
/// Its gravity, in m/s² — a tenth of the world's, so a full `QUILL_LIFE` of flight drops it 1.35 m.
const QUILL_FALL: f32 = 1.6;
pub const QUILL_HIT = combat.Hit{ .dmg = 11, .poise = 10, .stance = 4 };

const SWAY_HZ: f32 = 0.26;
const SWAY_DEG: f32 = 2.1;
const A_PROT: f32 = 1.2;
const PELVIS_SHARE: f32 = 1.0 / 6.0;

const HIT_CHIP_LIGHT = 6;
const HIT_CHIP_HEAVY = 13;
const WAKE_GRIT: usize = 22;
const PARRY_CHIPS = 12;
const PARTS = 74;
comptime {
    std.debug.assert(@as(f32, PARTS) >= @as(f32, @floatFromInt(WAKE_GRIT + PARRY_CHIPS + foe.hitParts(HIT_CHIP_HEAVY) + foe.WOUND_PARTS)));
}

const State = enum { stone, wake, seat, idle, walk, rake, slam, burst, stunlight, stunheavy, dead };

const Choice = enum { rest, hold, close, rake, slam, burst };

/// Measured EDGE TO EDGE against a centre-to-centre bill: the rake was handed out to 3.33 m and landed to 3.00, the slam to 3.08 and 2.75.
fn classify(gap: f32, sensed: f32, homeGap: f32, scale: f32, rakeReady: bool, slamReady: bool, burstReady: bool, rooted: bool) Choice {
    if (sensed > AGGRO_R) return if (homeGap > HOME_R) .hold else .rest;
    if (gap <= BURST_R and burstReady and !rooted) return .burst;
    if (sensed <= foe.hurtReach(MOVES[SLAM].maxR, scale) and slamReady) return .slam;
    if (sensed <= foe.hurtReach(MOVES[RAKE].maxR, scale) and rakeReady) return .rake;
    if (rooted) return .rest;
    return .close;
}

pub const Model = struct {
    bone: [N]rl.Mesh,
    fans: [2]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        return .{ .bone = buildBones(), .fans = .{ quillFan(1), quillFan(-1) }, .mat = gfx.material(shader, "owlbear") };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, o: *const Owlbear) void {
        for (0..HELD) |i| rl.drawMesh(self.bone[i], self.mat, o.xf[i]);
        for (self.fans, o.fans) |fan, frame| rl.drawMesh(fan, self.mat, frame);
    }
};

pub const Owlbear = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    sky: foe.Sky = .{},

    facing: f32 = 0,
    perchYaw: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,

    state: State = .stone,
    t: f32 = 0,
    elapsed: f32 = 0,
    speed: f32 = 0,

/// **0 IS THE STATUE AND 1 IS THE CREATURE**, and every dial on the wake is a share of it.
    rouse: f32 = 0,
    justWoke: bool = false,

    rakeCd: f32 = 0,
    slamCd: f32 = 0,
    burstCd: f32 = 0,
    hop: f32 = 0,
    cutFall: foe.Fall = .{},
    burstYaw: f32 = 0,
    loosed: bool = false,
    threw: bool = false,
    threwFrom: rl.Vector3 = mathx.zero3,

    phase: f32 = 0,
    moving: f32 = 0,
    fwdB: f32 = 1,
    latB: f32 = 0,
    speedS: f32 = 0,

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
    strokeSlam: bool = false,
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
    fans: [2]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = REST,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Owlbear {
        var o = Owlbear{ .pos = home, .home = home, .facing = faceYaw, .perchYaw = faceYaw, .scale = scale, .seed = seed };
        o.fxRng = foe.fxStream(seed, 51407.0, 0x0B1B);
        o.aiRng = foe.fxStream(seed, 33119.0, 17);
        o.rakeCd = seed * 0.8;
        o.pose();
        return o;
    }

    pub fn centerWorld(self: *const Owlbear) rl.Vector3 {
        return foe.bodyPoint(self.pos, CENTER_F * H, self.scale, self.hop);
    }
    pub fn lockPoint(self: *const Owlbear) rl.Vector3 {
        return foe.markOn(self.xf[CHEST], LOCK_AT);
    }
    pub fn topWorld(self: *const Owlbear) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * H, self.scale, self.hop);
    }
    pub fn hurtRadius(self: *const Owlbear) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Owlbear) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Owlbear) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Owlbear) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Owlbear) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn airborne(self: *const Owlbear) bool {
        return self.hop > foe.AIRBORNE_LIFT;
    }
    pub fn flashFrac(self: *const Owlbear) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn kind(_: *const Owlbear) wf.FoeKind {
        return .owlbear;
    }

    pub fn hidden(self: *const Owlbear) bool {
        return self.rouse < 1.0 and self.state != .dead;
    }
    pub fn phased(_: *const Owlbear) bool {
        return false;
    }

    /// **HOW LIT THE EYES ARE**, 0..1 — the first half of the wake has them to itself.
    pub fn eyeGlow(self: *const Owlbear) f32 {
        if (self.state == .dead) return 0;
        const stirring = if (self.state == .stone)
            STONE_EYE * mathx.smoothstep(STONE_EYE_FROM, WAKE_NIGHT, self.sky.night)
        else
            0;
        return mathx.maxF(stirring, mathx.clampF(self.rouse / EYE_LEAD, 0, 1));
    }

    /// STONE UNTIL DARK — `foe.dozing`'s rules, and orders take a body out of the stone here for the same reason.
    pub fn dozing(self: *const Owlbear) bool {
        return foe.dozing(self, WAKE_NIGHT);
    }
    fn woke(self: *const Owlbear) f32 {
        return mathx.smoothstep(EYE_LEAD, 1.0, self.rouse);
    }

    pub fn navWant(self: *const Owlbear, quarry: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle and self.state != .walk) return null;
        return foe.navChase(self, quarry, AGGRO_R, HOME_R);
    }

    fn faceToward(self: *Owlbear, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    fn row(self: *const Owlbear) Attack {
        return MOVES[if (self.state == .slam) SLAM else RAKE];
    }

    fn strokeTarget(self: *const Owlbear) foe.StrokePose {
        if (self.state != .rake and self.state != .slam) return .{};
        return foe.strokePose(self.t, foe.moveClock(self.row()));
    }

    /// 0..1 of the hop's own flight, which is what the lift and the loose are both read off.
    fn leapU(self: *const Owlbear) f32 {
        if (self.state != .burst) return 0;
        return mathx.clampF((self.t - BURST_GATHER) / BURST_FLIGHT, 0, 1);
    }

    fn stunAmount(self: *const Owlbear) f32 {
        return foe.stunShape(self, foe.recoilPose);
    }

    fn toImpact(self: *const Owlbear) ?f32 {
        const mv = self.row();
        const at = mv.strikeDur * IMPACT_K;
        return switch (self.state) {
            .rake, .slam => if (self.t < mv.windDur) (mv.windDur - self.t) + at else at - (self.t - mv.windDur),
            else => null,
        };
    }



    pub fn update(self: *Owlbear, dt: f32, quarry: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.heroHit = null;
        self.parried = false;
        self.deflect.tick(dt);
        self.justDied = false;
        self.justWoke = false;
        self.threw = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer if (!self.airborne()) grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.t += dt;
        self.rakeCd = mathx.maxF(0, self.rakeCd - dt);
        self.slamCd = mathx.maxF(0, self.slamCd - dt);
        self.burstCd = mathx.maxF(0, self.burstCd - dt);
        foe.fadeFlash(&self.flash, dt);
        foe.tickParticles(&self.parts, dt, self.pos.y);
        foe.applyShove(&self.pos, &self.shove, SHOVE_DECAY, bounds, dt);
        if (self.rouse >= 1.0) foe.tickLeash(&self.leash, dt, self.pos, foe.tetherFor(self), quarry, AGGRO_R);

        var movedDist: f32 = 0;
        var moveSpeed: f32 = 0;
        var moveYaw: ?f32 = null;
        if (self.state != .burst and self.cutFall.lift > 0) self.hop = self.cutFall.step(dt);

        switch (self.state) {
            .dead => {
                self.speed = 0;
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
            .stone => self.tickStone(dt, quarry),
            .wake => {
                self.speed = 0;
                self.rouse = mathx.clampF(self.t / WAKE_DUR, 0, 1);
                self.shedGrit(dt);
                if (self.rouse > EYE_LEAD) self.faceToward(quarry, dt * self.woke());
                if (self.rouse >= 1.0) self.enter(.idle);
            },
            .seat => {
                self.speed = 0;
                self.rouse = mathx.clampF(1.0 - self.t / SEAT_DUR, 0, 1);
                foe.faceToward(self.pos, &self.facing, mathx.addV(self.pos, mathx.headingDir(self.perchYaw)), TURN_RATE, dt);
                if (self.rouse <= 0) {
                    _ = self.vit.heal(self.vit.hpMax);
                    self.enter(.stone);
                }
            },
            .stunlight, .stunheavy => {
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (foe.stunOver(self, self.state == .stunheavy)) self.enter(.idle);
            },
            .rake, .slam => {
                const mv = self.row();
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (self.t < mv.windDur) self.faceToward(quarry, dt);

                if (self.t >= mv.windDur + mv.strikeDur + mv.recoverDur) {
                    self.heroLatch = false;
                    self.enter(.idle);
                }
            },
            .burst => self.tickBurst(dt, bounds, &movedDist, &moveSpeed, &moveYaw),
            .idle, .walk => {
                const sensed = if (self.dozing()) mathx.LONG_AGO else foe.senseHero(&self.leash, self.pos, quarry, AGGRO_R);
                const gap = mathx.maxF(0, sensed - foe.closestApproach(self.bodyR()));
                const homeGap = mathx.distXZ(self.pos, foe.homeFor(self));
                                // A CARVING PUTS ITSELF BACK ON ITS OWN PLINTH, and it has to be WALKED there: `classify` stops a walk home at `HOME_R`, which is wider than the plinth, so a woken one stalled at 2.20 m for 90 s.
                const seating = !self.post.idles() and sensed > AGGRO_R and (self.leash.goingHome() or self.dozing());
                if (seating and homeGap <= SEAT_R) {
                    self.enter(.seat);
                } else if (seating) {
                    const back = foe.homeFor(self);
                    self.faceToward(self.nav.aim(self.pos, back), dt);
                    self.speed = approach(self.speed, WALK_SPEED, ACCEL * dt);
                    foe.stride(self, dt, bounds, &movedDist, &moveSpeed, &moveYaw);
                    self.state = .walk;
                } else switch (classify(gap, sensed, homeGap, self.scale, self.rakeCd <= 0, self.slamCd <= 0, self.burstCd <= 0 and foe.canLeap(&self.root), self.root.held())) {
                    .rest => {
                        if (sensed <= AGGRO_R) self.faceToward(quarry, dt);
                        self.state = if (foe.postAmble(self, dt, bounds, WALK_SPEED, ACCEL, sensed, AGGRO_R, TURN_RATE, &movedDist, &moveSpeed, &moveYaw)) .walk else .idle;
                    },
                    .rake, .slam => |ch| {
                        self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                        self.heroLatch = false;
                        if (ch == .slam) {
                            self.slamCd = MOVES[SLAM].cd * self.aiRng.range(0.86, 1.2);
                            self.enter(.slam);
                        } else {
                            self.rakeCd = MOVES[RAKE].cd * self.aiRng.range(0.86, 1.2);
                            self.enter(.rake);
                        }
                    },
                    .burst => {
                        self.speed = 0;
                        self.burstCd = BURST_CD * self.aiRng.range(0.9, 1.15);
                        self.heroLatch = false;
                        self.loosed = false;
                        self.faceToward(quarry, dt);
                        self.burstYaw = mathx.headingXZ(mathx.dirXZ(quarry, self.pos));
                        self.enter(.burst);
                    },
                    .hold, .close => |ch| {
                        foe.chaseOrHold(self, ch == .hold, quarry, dt, bounds, WALK_SPEED, CHASE_SPEED, ACCEL, TURN_RATE, &movedDist, &moveSpeed, &moveYaw);
                        self.state = .walk;
                    },
                }
            },
        }

        heromod.advanceGait(&self.phase, &self.moving, &self.fwdB, &self.latB, &self.speedS, dt, movedDist / self.scale, moveSpeed, moveYaw, self.facing);
        const mv = self.row();
        const striking = self.state == .rake or self.state == .slam;
        if (striking and self.t >= mv.windDur and self.t - dt < mv.windDur) sfx.world(.stone_grind, self.pos);
        self.motion.tick(self.strokeTarget(), self.stunAmount(), dt);
        self.pose();
        if (foe.catchMelee(self, foe.hurtReach(mv.maxR, self.scale), mv.frontDot, self.toImpact())) {
            self.chips(foe.markOn(self.xf[WRR], mathx.zero3), mathx.dirXZ(self.pos, self.parry.at), PARRY_CHIPS);
        } else if (striking and self.t >= mv.windDur + mv.strikeDur * IMPACT_K and self.t < mv.windDur + mv.strikeDur) {
            self.tryStroke(quarry, mv);
        }
        self.tryHit(blade);
        return self.heroHit;
    }

    fn tickStone(self: *Owlbear, dt: f32, quarry: rl.Vector3) void {
        self.speed = 0;
        self.hop = 0;
        self.rouse = 0;
        _ = dt;
        if (self.post.idles()) {
            self.rouse = 1.0;
            self.enter(.idle);
            return;
        }
        if (self.dozing()) return;
        if (mathx.distXZ(self.pos, quarry) > WAKE_R * self.scale) return;
        self.justWoke = true;
        self.leash.provoke();
        sfx.world(.stone_grind, self.pos);
        self.enter(.wake);
    }

    fn tickBurst(self: *Owlbear, dt: f32, bounds: f32, movedDist: *f32, moveSpeed: *f32, moveYaw: *?f32) void {
        if (foe.launchRefused(self, BURST_GATHER, dt)) {
            self.hop = 0;
            return self.enter(.idle);
        }
        const u = self.leapU();
        // World metres, scaled HERE: the pose multiplied it by `scale` while the hurt sphere, the crown and `airborne()` read it raw.
        self.hop = BURST_RISE * mathx.sinf(u * std.math.pi) * self.scale;
        const uWas = mathx.clampF((self.t - dt - BURST_GATHER) / BURST_FLIGHT, 0, 1);
        if (self.t > BURST_GATHER and uWas < 1.0) {
            const way = mathx.headingDir(self.burstYaw);
            const rate = BURST_DIST / BURST_FLIGHT * mathx.sinf(u * std.math.pi) * (std.math.pi / 2.0);
            const moved = BURST_DIST * 0.5 * (mathx.cosf(uWas * std.math.pi) - mathx.cosf(u * std.math.pi));
            mathx.stepXZ(&self.pos, way, moved, bounds);
            movedDist.* = moved;
            moveSpeed.* = rate;
            moveYaw.* = self.burstYaw;
        }
        if (!self.loosed and u >= BURST_LOOSE_K) {
            self.loosed = true;
            self.threw = true;
            self.threwFrom = foe.markOn(self.xf[CHEST], v3(0, 0, 0.10 * H));
            sfx.world(.stone_loose, self.pos);
        }
        if (self.t >= BURST_GATHER + BURST_FLIGHT + BURST_LAND) {
            self.hop = 0;
            self.enter(.idle);
        }
    }

    pub fn burstBearing(self: *const Owlbear) f32 {
        return mathx.headingXZ(mathx.scaleV(mathx.headingDir(self.burstYaw), -1));
    }

    fn tryStroke(self: *Owlbear, quarry: rl.Vector3, mv: Attack) void {
        _ = foe.billFront(self, quarry, foe.hurtReach(mv.maxR, self.scale), mv.frontDot, mv.hit);
    }

    pub fn tryHit(self: *Owlbear, blade: foe.Blade) void {
        foe.idleLatch(self, blade);
        if (self.state == .dead or self.hidden()) return;
        const s = foe.reached(self, blade) orelse return;
        const heavy = foe.wounded(self, s, blade, SHOVE);
        self.chips(s.contact, s.dir, foe.hitParts(if (heavy) HIT_CHIP_HEAVY else HIT_CHIP_LIGHT));
        switch (s.reaction) {
            .death => self.enterDeath(),
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn enter(self: *Owlbear, s: State) void {
        if (s == .rake or s == .slam) self.strokeSlam = s == .slam;
        self.state = s;
        self.t = 0;
    }
    fn cutBurst(self: *Owlbear) void {
        if (self.state == .burst) self.cutFall.carry(self.hop, self.leapU(), BURST_RISE * self.scale, BURST_FLIGHT);
        self.hop = self.cutFall.lift;
    }
    fn enterStun(self: *Owlbear, s: State) void {
        self.heroLatch = false;
        self.cutBurst();
        self.threw = false;
        self.enter(s);
    }
    fn enterDeath(self: *Owlbear) void {
        if (self.state == .dead) return;
        self.heroLatch = false;
        self.cutBurst();
        self.threw = false;
        self.rouse = 1.0;
        self.enter(.dead);
        self.justDied = true;
    }
    pub fn stagger(self: *Owlbear, heavy: bool) void {
        if (self.hidden()) return;
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }

    pub fn debugWake(self: *Owlbear) void {
        self.rouse = 1.0;
        self.enter(.idle);
    }
    pub fn debugRake(self: *Owlbear) void {
        self.debugWake();
        self.heroLatch = false;
        self.enter(.rake);
    }
    pub fn debugSlam(self: *Owlbear) void {
        self.debugWake();
        self.heroLatch = false;
        self.enter(.slam);
    }
    pub fn stageGather(self: *Owlbear, u: f32) void {
        self.debugWake();
        self.heroLatch = false;
        self.loosed = false;
        self.burstYaw = self.facing;
        self.enter(.burst);
        self.t = (BURST_GATHER + BURST_FLIGHT * BURST_LOOSE_K) * mathx.clampF(u, 0, 1);
        self.motion.seat(self.strokeTarget(), 0);
        self.pose();
    }
    pub fn debugKill(self: *Owlbear) void {
        self.enterDeath();
    }

    const CHIP_SPRAY = foe.Spray{
        .fanLo = 0.22,
        .fanHi = 0.90,
        .upLo = 0.35,
        .upHi = 1.7,
        .lifeLo = 0.30,
        .lifeHi = 0.70,
        .rLo = 0.014,
        .rHi = 0.030,
        .r1 = 0.006,
        .col = CHIP,
        .col1 = STONE_DK,
        .grav = foe.DUST_GRAV,
        .bounce = 0.22,
    };
    fn chips(self: *Owlbear, at: rl.Vector3, dir: rl.Vector3, n: i32) void {
        foe.ownSpray(self, at, dir, n, 2.4, self.scale, CHIP_SPRAY);
    }

    fn shedGrit(self: *Owlbear, dt: f32) void {
        const w = self.woke();
        if (w <= 0.01) return;
        var owed = foe.emitDue(&self.fxAccum, dt, 46.0 * w);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.range(0.10, 0.30) * H * self.scale;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(
                    self.pos.x + mathx.cosf(a) * rr,
                    self.pos.y + self.fxRng.float() * TOP_F * H * self.scale,
                    self.pos.z + mathx.sinf(a) * rr,
                ),
                .v = v3(self.fxRng.signed() * 0.25, self.fxRng.range(-0.2, 0.35), self.fxRng.signed() * 0.25),
                .life = self.fxRng.range(0.35, 0.85),
                .r0 = self.fxRng.range(0.012, 0.030),
                .r1 = 0.004,
                .col = DUST,
                .col1 = foe.DUST_THIN,
                .grav = foe.DUST_GRAV * 0.7,
                .drag = 2.4,
            });
        }
    }

    pub fn drawFx(self: *const Owlbear) void {
        foe.drawParticles(&self.parts);
        const g = self.eyeGlow();
        if (g <= 0.02 or self.state == .dead) return;
        for ([_]f32{ 1.0, -1.0 }) |side| {
            const at = foe.markOn(self.xf[CROWN], v3(side * 0.062 * H, 0.030 * H, 0.086 * H));
            rl.drawSphereEx(at, 0.030 * H * self.scale * (0.7 + 0.3 * g), 7, 6, mathx.lerpColor(EYE_COLD, EYE_LIT, g));
            rl.drawSphereEx(at, 0.058 * H * self.scale * g, 8, 6, mathx.withAlpha(EYE_LIT, mathx.u8f(96.0 * g)));
        }
    }
    pub fn draw(self: *const Owlbear, model: *const Model) void {
        model.draw(self);
    }

    pub fn pose(self: *Owlbear) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(foe.SINK_HUMANOID, self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const hipY = self.rest[ROOT].y;
        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.6);
        const stun = self.motion.reaction;
        const w = self.woke();
        const m = self.moving * (1.0 - dk) * w;
        const pel = heromod.pelvisChannels(self.phase, m, self.fwdB, self.latB, A_PROT);
        const stroke = self.motion.body;
        const u = self.leapU();
        const tuck = if (self.state == .burst) mathx.sinf(u * std.math.pi) else 0;

        const settle = (1.0 - w) * (1.0 - dk);
        const sway = SWAY_DEG * mathx.gutter(self.elapsed * SWAY_HZ + self.seed * 6.28, self.seed * 3.7) * (1.0 - m) * w;
        const bodyPitch = 26.0 * self.motion.drive - 15.0 * self.motion.load - 20.0 * stun + 68.0 * dk + 30.0 * settle - 22.0 * tuck;
        const leanX = PELVIS_SHARE * bodyPitch;
        const waist = (1.0 - PELVIS_SHARE) * bodyPitch;

        var wx: [N]rl.Matrix = undefined;
        const crouch = 0.16 * H * settle;
        const pelvY = if (dead) lerpF(hipY, hipY * 0.60, dk) else hipY + pel.bob - pel.dip - crouch;
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = sway * 0.5,
            .pitch = leanX,
            .prot = pel.prot,
            .sway = pel.sway,
            .pelvY = pelvY,
            .lift = sink + self.hop,
        }, facingDeg, self.pos);
        if (!dead) {
            heromod.foeLegPair(&wx, &self.rest, self.pos.y + self.hop, self.phase, m, 0, self.fwdB, self.latB, solePatches);
        } else {
            heromod.deadLegs(&wx, self.rest, solePatches, self.pos.y + sink + self.hop, self.facing, dk);
        }
        self.poseUpper(&wx, waist, stroke, stun, dk, pel.prot, sway, settle, tuck);
        wx[HELD] = wx[WRR];
        heromod.deflectUpper(&wx, self.deflect.spring.v * 0.72, self.facing, false);
        for (&self.fans, [_]usize{ ELL, ELR }, [_]f32{ 1, -1 }) |*fan, elbow, side| {
            const beat = mathx.sinf(std.math.tau * self.phase - 0.52) * side * m;
            const load = (if (self.strokeSlam or side < 0) @as(f32, 27) else 10) * self.motion.load;
            const fanOut = w * (1 - dk) * (13 + 5 * beat + load + 56 * tuck - 9 * self.motion.drive);
            fan.* = mathx.placeAt(fanPin(side), mul(rx(12 + 9 * tuck), rz(side * fanOut)), wx[elbow]);
        }
        self.xf = wx;
    }

    fn poseUpper(self: *Owlbear, wx: *[N]rl.Matrix, waist: f32, stroke: f32, stun: f32, dk: f32, prot: f32, sway: f32, settle: f32, tuck: f32) void {
        const rest = self.rest;
        const m = self.moving * (1.0 - dk);
        const slam = self.strokeSlam;

        setLocal(wx, SPINE, rest, mul3(rx(waist * 0.38), ry(-0.25 * prot), rz(sway * 0.5)));
        setLocal(wx, CHEST, rest, mul3(rx(waist * 0.62), ry(-0.4 * prot), rz(sway * 0.4)));
        setLocal(wx, NECK, rest, rx(-waist * 0.42 - 8.0 * stroke + 6.0 * dk - 6.0 * stun + 16.0 * settle));
        setLocal(wx, CROWN, rest, mul3(rx(-waist * 0.30 - 10.0 * stroke + 12.0 * dk - 18.0 * stun + 8.0 * settle), ry(-0.3 * prot + 19 * art.glance(self.elapsed * 0.79, self.seed) * self.woke() * (1 - dk)), rz(sway - 8 * art.glance(self.elapsed * 0.79 - 0.19, self.seed) * self.woke() * (1 - dk))));

        const armStun = -30.0 * stun;
        const swing = -9.0 * heromod.armSwing(self.phase) * m * @abs(self.fwdB);
        const gainUp: f32 = if (slam) 140.0 else 96.0;
        const gainDown: f32 = if (slam) 54.0 else 68.0;
        const haul = -gainUp * self.motion.load;
        const drive = gainDown * self.motion.drive;
        const late = std.math.pow(f32, @abs(stroke), 1.5);
        const fold = 26.0 * settle;
        const flare = 44.0 * tuck;
        inline for (.{ SHL, SHR }, .{ ELL, ELR }, .{ WRL, WRR }, .{ 1.0, -1.0 }) |sh, el, wr, side| {
            const s = if (side > 0) swing else -swing;
            const gain: f32 = if (side > 0) (if (slam) @as(f32, 0.96) else 0.22) else 1.04;
            setLocal(wx, sh, rest, mul3(
                rx(-(8.0 + s) + (haul - drive) * gain + armStun - 12.0 * dk + 10.0 * settle),
                ry(if (!slam and side < 0) 46.0 * stroke else 0),
                rz(side * (14.0 - fold + flare)),
            ));
            setLocal(wx, el, rest, rx(-(18.0 + 20.0 * late * (if (side > 0) @as(f32, 0.92) else @as(f32, 1.1))) - 16.0 * settle));
            setLocal(wx, wr, rest, rz(side * 5.0 + 2.0 * sway));
        }
    }
};

pub const Quill = struct {
    live: bool = false,
    at: rl.Vector3 = mathx.zero3,
    vel: rl.Vector3 = mathx.zero3,
    t: f32 = 0,
    spin: f32 = 0,
    floor: f32 = 0,
};

pub const QUILL_N: usize = 30;

const CAP_N = wf.MAX_PER_KIND;
/// What a quill shatters into on him, and what it shatters into hitting the ground.
const SHATTER_HIT: usize = 7;
const SHATTER_SPENT: usize = 5;
const PERCH_PARTS: usize = 64;
comptime {
    std.debug.assert(PERCH_PARTS >= QUILLS_PER_BURST * SHATTER_HIT);
}

const AIR_THREAT = foe.Threat{};

pub const Perch = struct {
    model: Model,
    birds: [CAP_N]Owlbear = undefined,
    n: usize = 0,

    quills: [QUILL_N]Quill = [_]Quill{.{}} ** QUILL_N,

    parts: [PERCH_PARTS]foe.Particle = [_]foe.Particle{.{}} ** PERCH_PARTS,
    fxHead: usize = 0,
    fxRng: mathx.Rng = mathx.Rng.init(0x0B1C),

    pub fn init(shader: rl.Shader) Perch {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Perch) []Owlbear {
        return self.birds[0..self.n];
    }
    pub fn liveConst(self: *const Perch) []const Owlbear {
        return self.birds[0..self.n];
    }
    pub fn reset(self: *Perch, m: *const wf.Map) void {
        self.clearAir();
        foe.resetGroup(Owlbear, &self.birds, &self.n, m, .owlbear);
    }
    pub fn clear(self: *Perch) void {
        self.n = 0;
        self.clearAir();
    }
    fn clearAir(self: *Perch) void {
        self.quills = [_]Quill{.{}} ** QUILL_N;
    }
    pub fn setShader(self: *Perch, sh: rl.Shader) void {
        self.model.setShader(sh);
    }

    pub fn update(self: *Perch, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        var worst: ?foe.Blow = null;
        for (self.live()) |*o| {
            if (o.update(dt, o.threat.aim(hero), bounds, blade)) |h| foe.worseBlow(&worst, h, o.pos, &o.threat);
            if (o.threw) self.fan(o.threwFrom, o.burstBearing(), o.pos.y);
        }
        self.tickQuills(dt, hero, &worst);
        foe.tickParticles(&self.parts, dt, hero.y);
        return worst;
    }

    fn fan(self: *Perch, from: rl.Vector3, bearing: f32, floor: f32) void {
        var placed: usize = 0;
        for (&self.quills) |*q| {
            if (placed >= QUILLS_PER_BURST) break;
            if (q.live) continue;
            const half = @as(f32, @floatFromInt(QUILLS_PER_BURST - 1)) * 0.5;
            const step = QUILL_FAN / @as(f32, @floatFromInt(QUILLS_PER_BURST - 1));
            const off = (@as(f32, @floatFromInt(placed)) - half) * step;
            const dir = mathx.headingDir(bearing + mathx.radians(off));
            q.* = .{
                .live = true,
                .at = from,
                .vel = mathx.scaleV(v3(dir.x, 0, dir.z), QUILL_SPEED),
                .spin = self.fxRng.float(),
                .floor = floor,
            };
            placed += 1;
        }
    }

    fn tickQuills(self: *Perch, dt: f32, hero: rl.Vector3, worst: *?foe.Blow) void {
        const chest = foe.heroChest(hero);
        for (&self.quills) |*q| {
            if (!q.live) continue;
            q.t += dt;
            q.vel.y -= QUILL_FALL * dt;
            const was = q.at;
            q.at = mathx.addV(q.at, mathx.scaleV(q.vel, dt));
            // MIDPOINT TOO (`archer.stepArrow`'s rule): at `game.DT_MAX` the step is 0.42 m against a 0.435 m sphere, so an endpoint sample alone stepped clean through 23% of the disc he presents.
            const reach = QUILL_R + foe.HERO_R;
            if (foe.struckSweep(was, q.at, chest, reach)) {
                q.live = false;
                self.shatter(q.at, SHATTER_HIT);
                foe.worseBlow(worst, QUILL_HIT, q.at, &AIR_THREAT);
                continue;
            }
            if (q.t >= QUILL_LIFE or foe.landed(q.at.y, q.floor, hero.y)) {
                q.live = false;
                self.shatter(q.at, SHATTER_SPENT);
            }
        }
    }

    fn shatter(self: *Perch, at: rl.Vector3, n: usize) void {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const a = self.fxRng.angle();
            const sp = self.fxRng.range(0.5, 1.6);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = at,
                .v = v3(mathx.cosf(a) * sp, self.fxRng.range(0.2, 1.1), mathx.sinf(a) * sp),
                .life = self.fxRng.range(0.24, 0.55),
                .r0 = self.fxRng.range(0.014, 0.030),
                .r1 = 0.004,
                .col = if (self.fxRng.float() < 0.5) CHIP else STONE_LT,
                .grav = foe.DUST_GRAV,
                .drag = 2.8,
            });
        }
    }

    pub fn draw(self: *const Perch, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }

    pub fn drawFx(self: *const Perch) void {
        for (self.liveConst()) |*o| o.drawFx();
        for (&self.quills) |*q| {
            if (!q.live) continue;
            const back = mathx.scaleV(mathx.normV(q.vel), -QUILL_R * 2.6);
            rl.drawCylinderEx(mathx.addV(q.at, back), q.at, QUILL_R * 0.5, QUILL_R * 0.14, 5, STONE_LT);
            rl.drawSphereEx(q.at, QUILL_R * (0.9 + 0.1 * mathx.sinf((q.t + q.spin) * 22.0)), 6, 5, STONE);
        }
        foe.drawParticles(&self.parts);
    }

    pub fn setParry(self: *Perch, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Perch) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn pierce(self: *Perch, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Perch) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn anyWoke(self: *const Perch) bool {
        for (self.liveConst()) |*o| {
            if (o.justWoke) return true;
        }
        return false;
    }
    pub fn soulsDropped(self: *const Perch) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Perch) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Perch) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn buildBones() [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    var rng = mathx.Rng.init(0x0B1D);
    mesh[ROOT] = blockMesh(0.132, 0.108, 0.116, &rng);
    mesh[SPINE] = blockMesh(0.126, 0.098, 0.132, &rng);
    mesh[CHEST] = chestMesh(&rng);
    mesh[NECK] = blockMesh(0.070, 0.050, 0.072, &rng);
    mesh[CROWN] = skullMesh(&rng);
    mesh[HIPL] = limbMesh(0.062, 0.052, REST[KNEEL].y - REST[HIPL].y, &rng);
    mesh[KNEEL] = limbMesh(0.052, 0.044, REST[ANKL].y - REST[KNEEL].y, &rng);
    mesh[ANKL] = talonMesh(&rng);
    mesh[HIPR] = limbMesh(0.062, 0.052, REST[KNEER].y - REST[HIPR].y, &rng);
    mesh[KNEER] = limbMesh(0.052, 0.044, REST[ANKR].y - REST[KNEER].y, &rng);
    mesh[ANKR] = talonMesh(&rng);
    mesh[SHL] = wingMesh(1.0, &rng);
    mesh[ELL] = foreMesh(1.0, &rng);
    mesh[WRL] = clawMesh(1.0, &rng);
    mesh[SHR] = wingMesh(-1.0, &rng);
    mesh[ELR] = foreMesh(-1.0, &rng);
    mesh[WRR] = clawMesh(-1.0, &rng);
    var empty = Builder.figure();
    mesh[HELD] = empty.toMesh();
    return mesh;
}

fn blockMesh(rx0: f32, rz0: f32, ry0: f32, rng: *mathx.Rng) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    b.addBlob(v3(0, 0, 0), v3(rx0 * H, ry0 * H, rz0 * H), 4, 6, STONE);
    b.addBlob(v3(0, ry0 * H * 0.42, 0), v3(rx0 * H * 0.86, ry0 * H * 0.44, rz0 * H * 0.88), 4, 6, STONE_LT);
    lichen(&b, rx0 * H, ry0 * H, rng, 3);
    return b.toMesh();
}

fn chestMesh(rng: *mathx.Rng) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    inline for (.{ -1.0, 1.0 }) |side| {
        b.addCapsule(v3(side * 0.11 * H, 0.058 * H, 0), v3(side * SHOULDER_HALF * H, 0.058 * H, 0), 0.076 * H, 0.064 * H, 10, STONE);
    }
    b.addBlob(v3(0, 0.010 * H, 0), v3(0.176 * H, 0.150 * H, 0.140 * H), 11, 18, STONE);
    b.addBlob(v3(0, 0.086 * H, -0.018 * H), v3(0.166 * H, 0.062 * H, 0.120 * H), 8, 14, STONE_DK);
    for (0..4) |i| {
        const u = @as(f32, @floatFromInt(i)) / 3;
        for ([_]f32{ -1, 1 }) |s| {
            const base = v3(s * 0.008 * H, (0.099 - 0.12 * u) * H, 0.090 * H);
            const bend = v3(s * (0.062 - u * 0.019) * H, base.y - 0.026 * H, (0.150 + 0.008 * u) * H);
            const tip = v3(s * (0.124 - u * 0.046) * H, base.y - (0.055 + 0.004 * s) * H, 0.117 * H);
            art.plume(&b, base, bend, tip, v3(0.008 * H, 0.026 * H, 0.006 * H), GRANITE, STONE_LT);
        }
    }
    b.setMat(.marble);
    b.addBlob(v3(0.164 * H, 0.070 * H, 0), v3(0.052 * H, 0.062 * H, 0.062 * H), 4, 7, STONE_LT);
    b.addBlob(v3(-0.164 * H, 0.070 * H, 0), v3(0.052 * H, 0.062 * H, 0.062 * H), 4, 7, STONE_LT);
    b.setMat(.stone);
    lichen(&b, 0.176 * H, 0.150 * H, rng, 5);
    return b.toMesh();
}

fn skullMesh(rng: *mathx.Rng) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    b.addBlob(v3(0, 0.014 * H, 0.006 * H), v3(0.122 * H, 0.118 * H, 0.106 * H), 6, 9, STONE);
    b.addBlob(v3(0, 0.006 * H, 0.070 * H), v3(0.110 * H, 0.108 * H, 0.032 * H), 8, 16, STONE_LT);
    for ([_]f32{ -1, 1 }) |s| {
        for (0..7) |j| {
            const a = -1.84 + 0.45 * @as(f32, @floatFromInt(j));
            const eye = v3(s * 0.062 * H, 0.030 * H, 0.091 * H);
            const ray = v3(s * @cos(a), @sin(a), 0);
            const start = mathx.addV(eye, mathx.scaleV(ray, 0.034 * H));
            const end = mathx.addV(eye, mathx.scaleV(ray, 0.073 * H));
            art.plume(&b, start, mathx.addV(start, v3(0, 0, 0.030 * H)), end, v3(-s * @sin(a) * 0.015 * H, @cos(a) * 0.015 * H, 0), GRANITE, STONE_LT);
        }
    }
    var k: u32 = 0;
    while (k < 10) : (k += 1) {
        const a = std.math.tau * @as(f32, @floatFromInt(k)) / 10.0;
        b.addBlob(
            v3(mathx.cosf(a) * 0.104 * H, 0.006 * H + mathx.sinf(a) * 0.100 * H, 0.062 * H),
            v3(0.022 * H, 0.022 * H, 0.018 * H),
            4,
            6,
            GRANITE,
        );
    }
    for ([_]f32{ 1.0, -1.0 }) |side| {
        for (0..6) |j| {
            const u = @as(f32, @floatFromInt(j)) / 5;
            const root = v3(side * 0.061 * H, (0.083 - 0.116 * u) * H, 0.063 * H);
            const end = v3(side * (0.147 - 0.041 * u) * H, (0.121 - 0.226 * u) * H, 0.014 * H);
            art.plume(&b, root, v3(side * 0.113 * H, root.y, 0.082 * H), end, v3(0, 0.026 * H, 0.009 * H), STONE_LT, GRANITE);
        }
        b.addCapsule(v3(side * 0.009 * H, 0.048 * H, 0.108 * H), v3(side * 0.092 * H, 0.084 * H, 0.081 * H), 0.012 * H, 0.022 * H, 9, GRANITE);
        b.addBlob(v3(side * 0.062 * H, 0.030 * H, 0.088 * H), v3(0.040 * H, 0.040 * H, 0.020 * H), 9, 16, SOCKET);
    }
    for ([_]f32{ 1.0, -1.0 }, [_]f32{ 1.0, 0.88 }) |side, share| {
        for (0..3) |i| {
            const tuft: f32 = @floatFromInt(i);
            const root = v3(side * 0.057 * H, 0.079 * H, (0.038 - 0.023 * tuft) * H);
            const bend = v3(side * 0.099 * H, 0.117 * H, root.z + 0.026 * H);
            const tip = v3(side * (0.124 + 0.009 * tuft) * H, (0.085 + 0.103 * share - 0.023 * tuft) * H, root.z - 0.064 * H);
            art.plume(&b, root, bend, tip, v3(side * 0.025 * H, -0.011 * H, 0), GRANITE, STONE_LT);
        }
    }
    b.setMat(.marble);
    const bridge = v3(0, 0.017 * H, 0.102 * H);
    const hook = v3(0, -0.020 * H, 0.153 * H);
    const point = v3(0, -0.058 * H, 0.119 * H);
    b.addBlob(bridge, v3(0.033 * H, 0.024 * H, 0.026 * H), 8, 13, BEAK);
    art.plume(&b, bridge, v3(0, 0.012 * H, 0.176 * H), point, v3(0.026 * H, 0, 0), BEAK_LT, BEAK);
    b.addCapsule(bridge, hook, 0.024 * H, 0.012 * H, 10, BEAK);
    b.addCapsule(hook, point, 0.012 * H, 0.003 * H, 9, BEAK);
    for ([_]f32{ -1, 1 }) |s|
        b.addBlob(v3(s * 0.018 * H, 0.015 * H, 0.124 * H), v3(0.005 * H, 0.003 * H, 0.004 * H), 5, 8, SOCKET);
    b.setMat(.stone);
    lichen(&b, 0.122 * H, 0.118 * H, rng, 3);
    return b.toMesh();
}

fn limbMesh(r0: f32, r1: f32, len: f32, rng: *mathx.Rng) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    const l = @abs(len);
    b.addCapsule(v3(0, 0, 0), v3(0, -l, 0), r0 * H, r1 * H, 7, STONE);
    b.addBlob(v3(0, -l * 0.06, 0.006 * H), v3(r0 * H * 1.10, r0 * H * 0.80, r0 * H * 1.06), 4, 7, STONE_LT);
    b.addBlob(v3(0, -l * 0.94, 0.006 * H), v3(r1 * H * 1.14, r1 * H * 0.82, r1 * H * 1.10), 4, 7, GRANITE);
    lichen(&b, r0 * H, l * 0.4, rng, 2);
    return b.toMesh();
}

fn talonMesh(rng: *mathx.Rng) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    b.addBlob(v3(0, -0.014 * H, 0.026 * H), v3(0.062 * H, 0.030 * H, 0.070 * H), 4, 8, STONE);
    for ([_]f32{ -1.0, 0.0, 1.0 }) |lat| {
        const tip = v3(lat * 0.048 * H, -0.030 * H, 0.126 * H);
        b.addCapsule(v3(lat * 0.024 * H, -0.014 * H, 0.050 * H), tip, 0.022 * H, 0.011 * H, 5, STONE);
        b.addBlob(tip, v3(0.012 * H, 0.011 * H, 0.013 * H), 4, 6, GRANITE);
    }
    const heel = v3(0, -0.028 * H, -0.052 * H);
    b.addCapsule(v3(0, -0.014 * H, -0.006 * H), heel, 0.020 * H, 0.010 * H, 5, STONE);
    b.addBlob(heel, v3(0.011 * H, 0.010 * H, 0.012 * H), 4, 6, GRANITE);
    lichen(&b, 0.062 * H, 0.030 * H, rng, 2);
    return b.toMesh();
}

fn wingMesh(side: f32, rng: *mathx.Rng) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    const len = REST[ELL].y - REST[SHL].y;
    const l = @abs(len);
    b.addCapsule(v3(0, 0, 0), v3(0, -l, 0), 0.070 * H, 0.056 * H, 7, STONE);
    var k: u32 = 0;
    while (k < 4) : (k += 1) {
        const u = (@as(f32, @floatFromInt(k)) + 0.5) / 4.0;
        b.addBlob(
            v3(side * 0.048 * H, -l * u, 0.006 * H),
            v3(0.030 * H, 0.052 * H, 0.058 * H),
            4,
            7,
            if (k & 1 == 0) STONE_LT else GRANITE,
        );
    }
    lichen(&b, 0.070 * H, l * 0.4, rng, 3);
    return b.toMesh();
}

fn fanPin(side: f32) rl.Vector3 {
    return v3(side * 0.036 * H, -0.036 * H, -0.013 * H);
}

fn quillFan(side: f32) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    var rng = mathx.Rng.init(if (side > 0) 1832 else 3946);
    for (0..7) |j| {
        const u = @as(f32, @floatFromInt(j)) / 6;
        const root = v3(0, -0.065 * u * H, 0);
        const bend = v3(side * (0.052 - 0.023 * u) * H, -0.082 * H, -0.014 * H);
        const end = v3(side * (0.092 - 0.081 * u) * H, -(0.091 + 0.1 * u + rng.signed() * 0.007) * H, (-0.103 + 0.078 * u) * H);
        const width = v3(side * 0.018 * H, -0.012 * H, 0.012 * H);
        art.plume(&b, root, bend, end, width, GRANITE, mathx.lerpColor(STONE, STONE_LT, rng.float()));
    }
    return b.toMesh();
}

fn foreMesh(_: f32, rng: *mathx.Rng) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    const len = REST[WRL].y - REST[ELL].y;
    const l = @abs(len);
    b.addCapsule(v3(0, 0, 0), v3(0, -l, 0), 0.054 * H, 0.042 * H, 7, STONE);
    lichen(&b, 0.054 * H, l * 0.4, rng, 2);
    return b.toMesh();
}

fn clawMesh(side: f32, rng: *mathx.Rng) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.stone);
    b.addBlob(v3(0, -0.036 * H, 0.010 * H), v3(0.052 * H, 0.048 * H, 0.050 * H), 5, 8, STONE);
    for ([_]f32{ -1.0, -0.34, 0.34, 1.0 }) |lat| {
        const tip = v3(side * 0.014 * H + lat * 0.040 * H, -0.106 * H, 0.044 * H);
        b.addCapsule(v3(lat * 0.030 * H, -0.058 * H, 0.014 * H), tip, 0.017 * H, 0.008 * H, 5, STONE);
        b.addBlob(tip, v3(0.009 * H, 0.008 * H, 0.009 * H), 4, 6, GRANITE);
    }
    lichen(&b, 0.052 * H, 0.048 * H, rng, 2);
    return b.toMesh();
}

fn lichen(b: *Builder, rx0: f32, ry0: f32, rng: *mathx.Rng, n: u32) void {
    b.setMat(.plant);
    const stone = b.vertCount();
    var k: u32 = 0;
    while (k < n) : (k += 1) {
        const a = rng.angle();
        const rr = rng.range(0.12, 0.24) * rx0;
        const want = v3(mathx.cosf(a) * rx0, rng.signed() * ry0 * 0.62, mathx.sinf(a) * rx0);
        var at = mathx.zero3;
        var near: f32 = std.math.inf(f32);
        for (0..stone) |i| {
            const xyz = b.pos.items[i * 3 ..][0..3];
            const p = v3(xyz[0], xyz[1], xyz[2]);
            const delta = mathx.subV(p, want);
            const d = delta.x * delta.x + delta.y * delta.y + delta.z * delta.z;
            if (d >= near) continue;
            near = d;
            const normal = b.nrm.items[i * 3 ..][0..3];
            at = mathx.subV(p, v3(normal[0] * rr * 0.78, normal[1] * rr * 0.14, normal[2] * rr * 0.78));
        }
        b.addBlob(
            at,
            v3(rr, rr * 0.28, rr),
            3,
            6,
            if (rng.float() < 0.45) LICHEN_LT else LICHEN,
        );
    }
    b.setMat(.stone);
}

fn testBear() Owlbear {
    var o = Owlbear.spawn(mathx.ground(0, 0), 0, 1.0, 0.31);
    o.sky.night = 1.0;
    return o;
}

fn offBy(a: f32, b: f32) f32 {
    return @abs(mathx.degrees(mathx.wrapPi(a - b)));
}

test "stone quills stay folded until the carving wakes and flare off both forearms at release" {
    var o = testBear();
    const folded = o.fans;
    o.rouse = EYE_LEAD;
    o.elapsed = 1.7;
    o.pose();
    try std.testing.expectEqualDeep(folded, o.fans);
    o.stageGather(1);
    for (o.fans, [_]usize{ ELL, ELR }, [_]f32{ 1, -1 }) |frame, elbow, side| {
        const pivot = foe.markOn(o.xf[elbow], fanPin(side));
        try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(frame, mathx.zero3), pivot)) < 0.0001);
        const tip = foe.markOn(frame, v3(0, -0.18 * H, 0));
        const alongArm = foe.markOn(o.xf[elbow], mathx.addV(fanPin(side), v3(0, -0.18 * H, 0)));
        try std.testing.expect(mathx.lenV(mathx.subV(tip, alongArm)) > 0.16 * H);
    }
}

test "IT IS STONE WHILE THE SUN IS UP, and the eyes catch before any of them has moved" {
    const dt: f32 = 1.0 / 60.0;
    const under = mathx.ground(0, WAKE_R - 0.5);
    var day = testBear();
    day.sky.night = 0;
    var t: f32 = 0;
    while (t < 6.0) : (t += dt) _ = day.update(dt, under, 400, .{});
    try std.testing.expectEqual(State.stone, day.state);
    try std.testing.expectEqual(@as(f32, 0), day.eyeGlow());

    day.sky.night = 1.0;
    try std.testing.expectApproxEqAbs(STONE_EYE, day.eyeGlow(), 1e-4);
    try std.testing.expectEqual(State.stone, day.state);
    _ = day.update(dt, under, 400, .{});
    try std.testing.expectEqual(State.wake, day.state);

    var struck = testBear();
    struck.rouse = 1.0;
    struck.state = .idle;
    struck.leash.provoke();
    struck.sky.night = 0;
    try std.testing.expect(!struck.dozing());
    struck.leash = .{};
    try std.testing.expect(struck.dozing());
    std.debug.print("\n  owlbear: wakes past night {d:.2} (the horizon), sleeping eyes to {d:.2} of full\n", .{ WAKE_NIGHT, STONE_EYE });
}

test "THE WAKE ASKS ABOUT DISTANCE AND THE HOUR, and it shows the eyes before it shows the body" {
    const dt: f32 = 1.0 / 60.0;
    var far = testBear();
    var t: f32 = 0;
    while (t < 6.0) : (t += dt) _ = far.update(dt, mathx.ground(0, WAKE_R + 1.0), 400, .{});
    try std.testing.expectEqual(State.stone, far.state);
    try std.testing.expectApproxEqAbs(@as(f32, 0), far.rouse, 1e-6);

    var near = testBear();
    _ = near.update(dt, mathx.ground(0, WAKE_R - 0.5), 400, .{});
    try std.testing.expectEqual(State.wake, near.state);
    const eyesOnly = WAKE_DUR * EYE_LEAD;
    try std.testing.expect(eyesOnly >= foe.TELL_MIN * 2.0);
    t = 0;
    while (t < eyesOnly * 0.9) : (t += dt) _ = near.update(dt, mathx.ground(0, WAKE_R - 0.5), 400, .{});
    try std.testing.expect(near.eyeGlow() > STONE_EYE);
    try std.testing.expectApproxEqAbs(@as(f32, 0), near.woke(), 1e-6);
    std.debug.print("\n  owlbear: wakes inside {d:.2} m, eyes lit {d:.2} s before the body moves (tell floor {d:.2})\n", .{ WAKE_R, eyesOnly, foe.TELL_MIN });
}

test "A CARVING IS NOT A THING TO LOCK ON TO, but it is a thing you walk into" {
    var o = testBear();
    try std.testing.expect(o.hidden());
    try std.testing.expect(!o.phased());
    o.rouse = 1.0;
    try std.testing.expect(!o.hidden());
}

test "AN ORDERED CARVING IS NOT A CARVING — a post that idles takes the body out of the stone with nobody in sight" {
    const dt: f32 = 1.0 / 60.0;
    const home = mathx.ground(0, 0);
    const away = mathx.ground(0, AGGRO_R * 6);

    var held = testBear();
    held.post.arm(.hold, home, &.{}, 0.37);
    var t: f32 = 0;
    while (t < 4.0) : (t += dt) _ = held.update(dt, away, 400, .{});
    try std.testing.expectEqual(State.stone, held.state);

    var roamer = testBear();
    roamer.post.arm(.roam, home, &.{}, 0.37);
    _ = roamer.update(dt, away, 400, .{});
    try std.testing.expect(roamer.state != .stone);
    try std.testing.expectApproxEqAbs(@as(f32, 1), roamer.rouse, 1e-6);
    var strayed: f32 = 0;
    t = 0;
    while (t < 90.0) : (t += dt) {
        _ = roamer.update(dt, away, 400, .{});
        strayed = @max(strayed, mathx.distXZ(roamer.pos, home));
        try std.testing.expect(roamer.state != .stone and roamer.state != .seat);
    }
    try std.testing.expect(strayed > foe.ROAM_R * 0.5);
    std.debug.print("  ordered roam strays {d:.1} m of a {d:.1} m leash; an unordered one holds its perch\n", .{ strayed, foe.ROAM_R });
}

test "THE FAN IS EVEN AND SYMMETRIC ABOUT THE BEARING IT LEFT ON — a spread you can read and cross" {
    var p: Perch = .{ .model = undefined };
    p.fan(mathx.ground(0, 0), 0, 0);
    var offs: [QUILLS_PER_BURST]f32 = undefined;
    var live: usize = 0;
    for (&p.quills) |*q| {
        if (!q.live) continue;
        try std.testing.expect(live < QUILLS_PER_BURST);
        offs[live] = mathx.degrees(mathx.headingXZ(mathx.normV(q.vel)));
        live += 1;
    }
    try std.testing.expectEqual(QUILLS_PER_BURST, live);
    std.mem.sort(f32, &offs, {}, std.sort.asc(f32));
    try std.testing.expectApproxEqAbs(-QUILL_FAN * 0.5, offs[0], 1e-3);
    try std.testing.expectApproxEqAbs(QUILL_FAN * 0.5, offs[live - 1], 1e-3);
    const step = QUILL_FAN / @as(f32, @floatFromInt(QUILLS_PER_BURST - 1));
    for (1..live) |i| try std.testing.expectApproxEqAbs(step, offs[i] - offs[i - 1], 1e-3);
    std.debug.print("  fan: {d} quills over {d:.0} deg, {d:.1} deg apart\n", .{ live, QUILL_FAN, step });
}

test "A FULL POOL DROPS RATHER THAN WRAPS — a wrap would put a quill in the air nothing had thrown" {
    var p: Perch = .{ .model = undefined };
    const bursts = QUILL_N / QUILLS_PER_BURST;
    for (0..bursts + 2) |i| p.fan(mathx.ground(@floatFromInt(i), 0), 0, 0);
    var live: usize = 0;
    for (&p.quills) |*q| {
        if (q.live) live += 1;
    }
    try std.testing.expectEqual(QUILL_N, live);
    std.debug.print("  pool holds {d} quills = {d} full fans; the next fan is dropped, not wrapped\n", .{ QUILL_N, bursts });
}

test "clear EMPTIES THE AIR AS WELL AS THE FIELD — a reload may not come up standing in a fan nothing threw" {
    var p: Perch = .{ .model = undefined };
    p.n = 1;
    p.fan(mathx.ground(0, 0), 0, 0);
    p.clear();
    try std.testing.expectEqual(@as(usize, 0), p.n);
    for (&p.quills) |*q| try std.testing.expect(!q.live);
}

test "THE BURST AIMS WHERE THE BODY CAME FROM, so crowding it is what the fan punishes" {
    var o = testBear();
    o.rouse = 1.0;
    o.state = .idle;
    o.burstCd = 0;
    o.rakeCd = 999;
    o.slamCd = 999;
    const at = mathx.ground(0, BURST_R * 0.5);
    _ = o.update(1.0 / 60.0, at, 400, .{});
    try std.testing.expectEqual(State.burst, o.state);
    try std.testing.expect(offBy(o.burstYaw, mathx.headingXZ(mathx.dirXZ(at, o.pos))) < 1.0);
    try std.testing.expect(offBy(o.burstBearing(), mathx.headingXZ(mathx.dirXZ(o.pos, at))) < 1.0);
    std.debug.print("  burst hops away down its own bearing; the fan comes back along it\n", .{});
}

test "THE HOP DOES NOT STEER INSIDE ITSELF — a man who rolls through it cannot drag the creature round" {
    const dt: f32 = 1.0 / 60.0;
    var o = testBear();
    o.rouse = 1.0;
    o.state = .idle;
    o.burstCd = 0;
    o.rakeCd = 999;
    o.slamCd = 999;
    _ = o.update(dt, mathx.ground(0, BURST_R * 0.5), 400, .{});
    try std.testing.expectEqual(State.burst, o.state);
    const committed = o.burstYaw;
    var t: f32 = 0;
    while (t < BURST_GATHER + BURST_FLIGHT * 0.9) : (t += dt) {
        _ = o.update(dt, mathx.ground(BURST_R * 0.5, 0), 400, .{});
        try std.testing.expectApproxEqAbs(committed, o.burstYaw, 1e-5);
    }
}

test "A CARVING THAT SEATS ITSELF COMES BACK TO FULL — the statue is the resting state, not a spent one" {
    const dt: f32 = 1.0 / 60.0;
    var o = testBear();
    o.rouse = 1.0;
    o.state = .seat;
    o.t = 0;
    o.vit.hp = HP_MAX * 0.25;
    var t: f32 = 0;
    while (t < SEAT_DUR + 0.2) : (t += dt) _ = o.update(dt, mathx.ground(0, AGGRO_R * 6), 400, .{});
    try std.testing.expectEqual(State.stone, o.state);
    try std.testing.expectApproxEqAbs(HP_MAX, o.vit.hp, 1e-3);
    try std.testing.expect(o.hidden());
}

test "THE SHOT HARNESS STAGE TAKES A FRACTION, and 1.0 is the instant the quills leave" {
    var half = testBear();
    half.stageGather(0.5);
    var full = testBear();
    full.stageGather(1.0);
    try std.testing.expectEqual(State.burst, full.state);
    try std.testing.expectApproxEqAbs(BURST_GATHER + BURST_FLIGHT * BURST_LOOSE_K, full.t, 1e-5);
    try std.testing.expectApproxEqAbs(full.t * 0.5, half.t, 1e-5);
    try std.testing.expect(!full.loosed);
}

test "THE TALONS LAND ON THE MAN WHERE HE STANDS — both close moves thrown for real, anywhere their band picks them" {
    const dt: f32 = 1.0 / 120.0;
    const rows = [_]struct { name: []const u8, which: usize, st: State }{
        .{ .name = "rake", .which = RAKE, .st = .rake },
        .{ .name = "slam", .which = SLAM, .st = .slam },
    };
    var misses: usize = 0;
    var thrown: usize = 0;
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, wf.FOE_SCALE_HI }) |scale| {
        const probe = Owlbear.spawn(mathx.ground(0, 0), 0, scale, 0.31);
        const apart = foe.closestApproach(probe.bodyR());
        for (rows) |row| {
            const far = foe.hurtReach(MOVES[row.which].maxR, scale);
            for ([_]f32{ 0, 30, 55 }) |deg| {
                for ([_]f32{ 0.0, 0.34, 0.67, 1.0 }) |u| {
                    const stand = lerpF(apart + 0.05, far * 0.999, u);
                    const gap = mathx.maxF(0, stand - foe.HERO_R - probe.bodyR());
                    const want: Choice = if (row.which == SLAM) .slam else .rake;
                    if (classify(gap, stand, 0, scale, row.which == RAKE, row.which == SLAM, false, false) != want) continue;
                    thrown += 1;
                    const a = mathx.radians(deg);
                    var o = Owlbear.spawn(mathx.ground(0, 0), 0, scale, 0.31);
                    o.rouse = 1.0;
                    const hero = v3(@sin(a) * stand, 0, @cos(a) * stand);
                    o.enter(row.st);
                    var hit = false;
                    var guard: usize = 0;
                    while (guard < 2000) : (guard += 1) {
                        if (o.update(dt, hero, 400.0, .{}) != null) {
                            hit = true;
                            break;
                        }
                        if (o.state != row.st) break;
                    }
                    if (!hit) {
                        misses += 1;
                        std.debug.print("\n  {s} x{d:.2} at {d:.2} m, {d:.0} deg off: MISSED — its band picks it out to {d:.2} m\n", .{ row.name, scale, stand, deg, far });
                    }
                }
            }
        }
    }
    std.debug.print("\n  owlbear: {d} stands thrown across three scales, {d} billed nothing\n", .{ thrown, misses });
    try std.testing.expectEqual(@as(usize, 0), misses);
}

test "AND DAWN PUTS IT BACK INTO THE STONE — it walks its own plinth down and seats on it" {
    const dt: f32 = 1.0 / 60.0;
    const home = mathx.ground(0, 0);
    const away = mathx.ground(0, AGGRO_R * 6);
    var o = testBear();
    o.pos = mathx.ground(0, 9.0);
    o.debugWake();
    o.sky.night = 0;

    var seated = false;
    var t: f32 = 0;
    while (t < 90.0) : (t += dt) {
        _ = o.update(dt, away, 400, .{});
        if (o.state == .stone) {
            seated = true;
            break;
        }
    }
    std.debug.print("\n  owlbear: back in the stone after {d:.1} s, {d:.2} m off its post\n", .{ t, mathx.distXZ(o.pos, home) });
    try std.testing.expect(seated);
    try std.testing.expect(mathx.distXZ(o.pos, home) <= SEAT_R);
    try std.testing.expectApproxEqAbs(HP_MAX, o.vit.hp, 1e-3);
}

test "A ROOT CAST INTO THE BURST'S GATHER REFUSES THE LEAP — re-asked at the launch, never carried off the spot" {
    const dt: f32 = 1.0 / 120.0;
    var o = Owlbear.spawn(mathx.zero3, 0, 1.0, 0.3);
    o.sky.night = 1.0;
    const hero = mathx.ground(0, 3.0);
    o.burstYaw = mathx.headingXZ(mathx.dirXZ(hero, o.pos));
    o.enter(.burst);
    var t: f32 = 0;
    while (t < BURST_GATHER + BURST_FLIGHT + 0.1) : (t += dt) {
        if (o.state == .burst and o.t > BURST_GATHER * 0.5) o.root.grab();
        _ = o.update(dt, hero, 400.0, .{});
        try std.testing.expect(!o.airborne());
    }
    try std.testing.expect(mathx.lenXZ(o.pos) < 0.05);
}
