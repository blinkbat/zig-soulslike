const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const anim = @import("../core/anim.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");
const sfx = @import("../core/audio.zig");

const v3 = mathx.v3;
const rgba = mathx.rgba;
const Builder = gfx.Builder;


const rx = mathx.rx;
const ry = mathx.ry;
const tr = mathx.tr;
const scaleM = mathx.scaleM;
const mul = mathx.mul;
const mul3 = mathx.mul3;
const place = mathx.placeAt;

const HIDE = rgba(19, 35, 23, 255);
const HIDE_DK = rgba(8, 18, 14, 255);
const HIDE_LT = rgba(56, 63, 25, 255);
const BELLY = rgba(64, 62, 42, 255);
const SAC = rgba(80, 74, 48, 255);
const MAW = rgba(104, 34, 28, 255);
const TONGUE = rgba(126, 56, 48, 255);
const TOOTH = rgba(166, 156, 126, 255);
const TOOTH_DK = rgba(126, 116, 90, 255);
const EYE = rgba(252, 196, 84, 96);
const EYE_HOT = rgba(255, 62, 34, 62);
const PUPIL = rgba(10, 8, 6, 255);
const CLAW = rgba(28, 26, 20, 255);

const NP = 15;
const BODY = 0;
const LJAW = 1;
const THROAT = 2;
const HIND = 3;
const FORE = 9;
const Limb = struct { upper: f32, lower: f32, pad: f32 };
const HIND_LEN = Limb{ .upper = 0.295, .lower = 0.365, .pad = 0.048 };
const FORE_LEN = Limb{ .upper = 0.168, .lower = 0.202, .pad = 0.036 };

const P_JAW = v3(0, 0.24, 0.02);
const P_SAC = v3(0, 0.12, 0.24);
const SAC_CENTER = v3(0, -0.009, 0.028);
const SAC_RADII = v3(0.235, 0.116, 0.216);
const HAUNCH_CENTER = v3(0, 0.26, -0.02);
const HAUNCH_RADII = v3(0.42, 0.27, 0.45);
const BELLY_CENTER = v3(0, 0.13, 0.10);
const BELLY_RADII = v3(0.27, 0.13, 0.27);
const P_HIP = v3(0.40, 0.24, -0.06);

const LOCK_AT = v3(0, 0.30, 0.06);
const BODY_CY = 0.34;
const HURT_R = 0.46;
const BODY_R = 0.55;

pub const SCALE = 1.4;

pub var AGGRO_R: f32 = 11.0;
const HOME_R = 2.2;
const LUNGE_R = 5.6;
const BITE_R = 1.45;
const HOP_REACH = 1.95;
const HOP_APEX = 0.62;
const LUNGE_APEX = 1.28;
const KEEP_OFF = BITE_R - 0.25;

const HOP_COIL = 0.16;
const HOP_FLIGHT = 0.40;
const HOP_LAND = 0.16;
const HOP_SETTLE_AGGRO = 0.07;
const LUNGE_COIL = 0.82;
const LUNGE_FLIGHT = 0.34;
const LUNGE_LAND = 0.12;
const RECOVER_DUR = 0.78;
const CHOMP_GAPE = 0.42;
const CHOMP_SNAP = 0.11;
/// cos 63 deg: the jaws' own half-cone.
const CHOMP_FRONT_DOT: f32 = 0.45;
const CHOMP_RECOVER = 0.42;
const CHOMP_JAW = 48.0;
const CHOMP_SAC = 1.50;
const CHOMP_CONTACT_JAW = 8.0;
const BITE_EDGE_Z = 0.54;
const BITE_PAD = 0.11;
const LUNGE_CD = 2.1;
const CHOMP_CD = 0.7;
const TURN_RATE = 5.0;

const REST_EXT = 0.34;
const SHOVE_DECAY = 7.0;
const DISS_DUR = 0.95;
const DISSOLVE = foe.Dissolve{ .rate = 44.0, .spread = 0.55, .rise = 0.35 };

/// Sized by ARITHMETIC over the worst frame (the ring law): a KILLING HEAVY BLOW landing on the frame a lunge impacts. The lunge lays 32 dust; `tryHit` then fires the heavy spray (27), the death spray (21) and `foe.wounded`'s 3. That is 83, and a ring that overwrites its oldest does it SILENTLY.
const FX_MAX = 84;
const DUST = foe.DUST;
const EMBER = rgba(252, 196, 84, 150);
const EMBER_COOL = rgba(214, 92, 26, 90);
const SPIT = rgba(176, 190, 150, 140);
const SPIT_DRY = rgba(120, 138, 104, 110);
const BLOOD = foe.BLOOD;
/// **THE FAN IS WHAT OPENS A WOUND, NOT THE THROW.** At 0.8 m/s of fan against 2.6 of throw every drop went the same way and five frames on it was still one blob (`shots/29b`); the parry's shower reads because its tangential spread is the BIGGER number. Drag pays for the speed — 3.6/s, so it dies down inside a body-length.
const BLOOD_SPRAY = foe.Spray{
    .fanLo = 0.6,  .fanHi = 3.8,
    .upLo = 0.8,   .upHi = 3.6,
    .lifeLo = 0.45, .lifeHi = 0.85,
    .rLo = 0.028,  .rHi = 0.055,
    .r1 = 0.008,   .col = BLOOD, .grav = foe.BLOOD_GRAV,
    .col1 = foe.BLOOD_DEEP, .stretch = foe.BLOOD_STRETCH, .splat = 3.0, .drag = foe.BLOOD_DRAG,
};
const BLOOD_LIGHT = 9;
const BLOOD_HEAVY = 18;
const BLOOD_DEATH = 14;
const BLOOD_SPD_LIGHT = 4.6;
const BLOOD_SPD_HEAVY = 6.4;
const BLOOD_SPD_DEATH = 5.4;
comptime {
    std.debug.assert(FX_MAX >= 32 + foe.hitParts(BLOOD_HEAVY) + foe.hitParts(BLOOD_DEATH) + foe.WOUND_PARTS);
}

const HP_MAX = 46.0;
const POISE_MAX = 8.0;
const STANCE_MAX = 26.0;
const RESISTS = combat.resists(.{ .fire = 40, .cold = -30, .lightning = -25 });
const CHOMP_HIT = combat.Hit{ .dmg = 13, .poise = 15 };
pub var LUNGE_HIT = combat.Hit{ .dmg = 19, .poise = 26, .stance = 8 };
const PARRY_LEAD = foe.PARRY_LEAD;


const LUNGE_FRONT_DOT = 0.25;
const LUNGE_IMPACT_FWD = 0.6; // dust-burst / impact-zone centre, this far ahead of the seat (pre-scale)
const LUNGE_IMPACT_OWN = BITE_EDGE_Z + BITE_PAD;
const TRAIL_RATE: f32 = 150.0;
const DEATH_DUR = 1.25;
pub var SOULS: u32 = 60;

const State = enum { idle, hop, lunge, recover, chomp, stunlight, stunheavy, dead };

const PANIC_AT = 0.28;

const Choice = enum { rest, hop, lunge, chomp, scatter, wait };
fn classify(dist: f32, scale: f32, lungeReady: bool, chompReady: bool, rooted: bool, pressed: bool) Choice {
    if (dist <= foe.hurtReach(BITE_EDGE_Z + BITE_PAD - 0.02, scale)) return if (chompReady) .chomp else .wait;
    if (rooted) return .wait;
    if (dist > AGGRO_R) return .rest;
    if (dist <= LUNGE_R and lungeReady) return .lunge;
    if (pressed) return .scatter;
    return .hop;
}

pub fn chompClock() foe.Clock {
    return .{ .wind = CHOMP_GAPE, .strike = CHOMP_SNAP, .recover = CHOMP_RECOVER };
}

const Particle = foe.Particle;

const Posture = struct {
    pitch: f32 = 0,
    sy: f32 = 1,
    sxz: f32 = 1,
    legExt: f32 = REST_EXT,
    arm: f32 = 0,
    jaw: f32 = 0,
    sac: f32 = 1,

    pub fn chan(p: Posture) [7]f32 {
        return .{ p.pitch, p.sy, p.sxz, p.legExt, p.arm, p.jaw, p.sac };
    }
};
const Pose = anim.Pose(Posture);
const GAPE = Posture{ .pitch = -24, .sy = 0.96, .sxz = 1.04, .legExt = 0.28, .arm = 0.06, .jaw = CHOMP_JAW, .sac = CHOMP_SAC };
const CHOMP_KEYS = [_]Pose.PoseKey{
    .{ .t = 0, .p = .{} },
    .{ .t = CHOMP_GAPE * 0.62, .p = GAPE },
    .{ .t = CHOMP_GAPE, .p = GAPE, .ease = .hold },
    .{ .t = CHOMP_GAPE + CHOMP_SNAP * 0.50, .p = .{ .pitch = 6, .sy = 1.03, .sxz = 1.02, .arm = 0.1, .sac = 0.90 }, .ease = .accel },
    .{ .t = CHOMP_GAPE + CHOMP_SNAP, .p = .{ .pitch = 12, .sy = 1.05, .sxz = 0.98, .arm = 0.1, .sac = 0.92 }, .ease = .decel },
    .{ .t = CHOMP_GAPE + CHOMP_SNAP + CHOMP_RECOVER * 0.24, .p = .{ .pitch = -5, .sy = 0.98, .sxz = 1.015, .jaw = 3, .sac = 1.05 } },
    .{ .t = CHOMP_GAPE + CHOMP_SNAP + CHOMP_RECOVER * 0.58, .p = .{ .pitch = 2, .sy = 1.008, .sac = 0.98 } },
    .{ .t = CHOMP_GAPE + CHOMP_SNAP + CHOMP_RECOVER, .p = .{} },
};

pub const Model = struct {
    mesh: [NP]rl.Mesh,
    eyes: [2]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        const mat = gfx.material(shader, "frog");
        return .{ .mesh = buildMeshes(), .eyes = [2]rl.Mesh{ eyeMesh(EYE), eyeMesh(EYE_HOT) }, .mat = mat };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, xf: *const [NP]rl.Matrix, hot: bool, blink: f32) void {
        for (0..NP) |i| rl.drawMesh(self.mesh[i], self.mat, xf[i]);
        const lid = mul3(tr(0, -0.585, 0), scaleM(1, 1 - blink * 0.94, 1), tr(0, 0.585 - blink * 0.024, 0));
        rl.drawMesh(self.eyes[@intFromBool(hot)], self.mat, mul(lid, xf[BODY]));
    }
};

pub const Frog = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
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
    lungeCd: f32 = 0,
    chompCd: f32 = 0,
    elapsed: f32 = 0,
    hopFrom: rl.Vector3 = mathx.zero3,
    hopTo: rl.Vector3 = mathx.zero3,
    hopAim: rl.Vector3 = mathx.zero3,
    hopReach: f32 = 0,
    launched: bool = false,
    hopApex: f32 = 0,
    hopDur: f32 = 0,
    isLunge: bool = false,

    sy: f32 = 1,
    sxz: f32 = 1,
    lift: f32 = 0,
    pitch: f32 = 0,
    legExt: f32 = REST_EXT,
    arm: f32 = 0,
    jaw: f32 = 0,
    sac: f32 = 1,
    springs: anim.SpringBank(7) = .{},

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    heroHit: ?combat.Hit = null,
    heroLatch: bool = false,
    justDied: bool = false,
    threat: foe.Threat = .{},
    nav: foe.Nav = .{},
    sense: foe.Sense = .{},
    panicSide: f32 = 1,
    fade: f32 = 0,
    gone: bool = false,

    parts: [FX_MAX]Particle = [_]Particle{.{}} ** FX_MAX,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),
    wade: foe.Wade = .{},

    xf: [NP]rl.Matrix = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Frog {
        var f = Frog{ .pos = home, .home = home, .facing = faceYaw, .scale = scale * SCALE, .seed = seed };
        f.fxRng = foe.fxStream(seed, 104729.0, 1);
        f.panicSide = if (f.fxRng.float() < 0.5) 1 else -1;
        f.idleWait = 1.0 + seed * 2.0;
        f.resolveIdle();
        f.springs.seat(f.channels());
        f.pose();
        return f;
    }

    pub fn centerWorld(self: *const Frog) rl.Vector3 {
        return foe.markOn(self.xf[BODY], v3(0, BODY_CY, 0));
    }
    pub fn hurtRadius(self: *const Frog) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Frog) f32 {
        return BODY_R * self.scale;
    }
    pub fn lockPoint(self: *const Frog) rl.Vector3 {
        return foe.markOn(self.xf[BODY], LOCK_AT);
    }
    pub fn airborne(self: *const Frog) bool {
        return self.lift > foe.AIRBORNE_LIFT;
    }
    pub fn topWorld(self: *const Frog) rl.Vector3 {
        return foe.bodyPoint(self.pos, 0.80, self.scale, self.lift);
    }
    pub fn alive(self: *const Frog) bool {
        return !self.gone;
    }
    pub fn staggered(self: *const Frog) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn dying(self: *const Frog) bool {
        return self.state == .dead;
    }
    pub fn flashFrac(self: *const Frog) f32 {
        return foe.flashFrac(self.flash);
    }

    fn faceToward(self: *Frog, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }

    pub fn navWant(self: *const Frog, hero: rl.Vector3) ?rl.Vector3 {
        if (self.state != .idle) return null;
        return foe.navChase(self, hero, AGGRO_R, HOME_R);
    }

    pub fn startHop(self: *Frog, to: rl.Vector3, bounds: f32, lunge: bool) void {
        self.hopAim = mathx.clampXZ(v3(to.x, 0, to.z), bounds);
        self.hopReach = mathx.distXZ(self.pos, self.hopAim);
        self.hopFrom = self.pos;
        self.hopTo = self.hopAim;
        self.launched = false;
        self.isLunge = lunge;
        self.hopApex = if (lunge) LUNGE_APEX else HOP_APEX;
        self.hopDur = if (lunge) LUNGE_FLIGHT else HOP_FLIGHT * mathx.clampF(0.5 + self.hopReach / HOP_REACH, 0.6, 1.5);
        self.state = if (lunge) .lunge else .hop;
        self.t = 0;
        self.heroLatch = false;
        sfx.world(if (lunge) .toad_lunge else .toad_hop, self.pos);
    }
    pub fn hopClock(self: *const Frog) foe.Clock {
        return .{
            .wind = if (self.isLunge) LUNGE_COIL else HOP_COIL,
            .strike = self.hopDur,
            .recover = if (self.isLunge) LUNGE_LAND else HOP_LAND,
        };
    }

    pub fn startChomp(self: *Frog) void {
        self.state = .chomp;
        self.t = 0;
        self.heroLatch = false;
        sfx.world(.toad_gape, self.pos);
    }
    fn enterStun(self: *Frog, s: State) void {
        self.state = s;
        self.t = 0;
        self.heroLatch = false;
    }

    fn toImpact(self: *const Frog) ?f32 {
        return switch (self.state) {
            .lunge => (LUNGE_COIL + self.hopDur) - self.t,
            .idle, .hop, .recover, .chomp, .stunlight, .stunheavy, .dead => null,
        };
    }

    fn parryable(self: *const Frog) ?f32 {
        _ = foe.parryOpen(self, self.toImpact()) orelse return null;
        return foe.hurtReach(LUNGE_IMPACT_OWN, self.scale);
    }

    fn takeParry(self: *Frog) void {
        const reach = self.parryable() orelse self.parry.reach() orelse return;
        if (!foe.caught(self, reach, self.toImpact(), null)) return;
        self.lungeCd = LUNGE_CD;
        self.dustBurst(self.pos, 14, 2.2, 0.20);
        sfx.world(.toad_hurt, self.pos);
        self.enterStun(if (foe.parryBroke(self)) .stunheavy else .stunlight);
    }
    fn enterDeath(self: *Frog) void {
        self.state = .dead;
        self.t = 0;
        self.heroLatch = false;
        self.justDied = true;
    }
    pub fn stagger(self: *Frog, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugKill(self: *Frog) void {
        self.enterDeath();
    }
    /// The mouth is at the FRONT: the gape turns to follow him, the snap does not, so a man who rolled round it is not bitten.
    fn biteEdge(self: *const Frog) [2]rl.Vector3 {
        return .{
            foe.markOn(self.xf[LJAW], v3(-0.26, 0.235 - P_JAW.y, BITE_EDGE_Z - P_JAW.z)),
            foe.markOn(self.xf[LJAW], v3(0.26, 0.235 - P_JAW.y, BITE_EDGE_Z - P_JAW.z)),
        };
    }

    fn tryBite(self: *Frog, hero: rl.Vector3, was: [2]rl.Vector3) void {
        if (self.heroLatch) return;
        if (!foe.inFront(self.pos, self.facing, hero, foe.hurtReach(BITE_EDGE_Z + BITE_PAD, self.scale), CHOMP_FRONT_DOT)) return;
        if (!foe.weaponReaches(was, self.biteEdge(), hero, foe.hurtReach(BITE_PAD, self.scale))) return;
        foe.bill(self, CHOMP_HIT);
    }

    fn tryImpact(self: *Frog, hero: rl.Vector3, h: combat.Hit) void {
        _ = foe.billFront(self, hero, foe.hurtReach(LUNGE_IMPACT_OWN, self.scale), LUNGE_FRONT_DOT, h);
    }

    pub fn update(self: *Frog, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        if (self.gone) {
            self.updateFx(dt);
            return null;
        }
        self.heroHit = null;
        const jawWas = self.jaw;
        const edgeWas = self.biteEdge();
        self.justDied = false;
        self.parried = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer if (!self.airborne()) grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.lungeCd = mathx.maxF(0, self.lungeCd - dt);
        self.chompCd = mathx.maxF(0, self.chompCd - dt);
        foe.fadeFlash(&self.flash, dt);
        self.t += dt;
        foe.tickLeash(&self.leash, dt, self.pos, foe.tetherFor(self), hero, AGGRO_R);
        const bearing = mathx.wrapPi(mathx.headingXZ(mathx.dirXZ(self.pos, hero)) - self.facing);
        self.sense.tick(dt, self.pos, bearing, self.bodyR(), switch (self.state) {
            .hop, .lunge => false,
            else => true,
        });
        self.updateFx(dt);
        foe.applyShove(&self.pos, &self.shove, SHOVE_DECAY, bounds, dt);
        self.takeParry();

        switch (self.state) {
            .idle => self.updateIdle(dt, hero, bounds),
            .hop => self.updateHop(dt, hero, bounds, HOP_COIL, self.hopDur, HOP_LAND),
            .lunge => self.updateHop(dt, hero, bounds, LUNGE_COIL, self.hopDur, LUNGE_LAND),
            .recover => {
                self.resolveRecover();
                if (self.t >= RECOVER_DUR) self.enterIdle(0.02);
            },
            .chomp => self.updateChomp(dt, hero),
            .stunlight => {
                self.resolveStunLight();
                if (foe.stunOver(self, false)) self.enterIdle(0.02);
            },
            .stunheavy => {
                self.resolveStunHeavy();
                if (foe.stunOver(self, true)) self.enterIdle(0.06);
            },
            .dead => {
                self.resolveDeath();
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
        }

        var target = self.channels();
        self.springs.chase(&target, if (self.state == .chomp) 6500 else 1800, 0.74, 0.94, dt);
        self.setChannels(target);
        self.jaw = mathx.maxF(self.jaw, 0);
        self.pose();
        if (self.state == .chomp and self.t >= CHOMP_GAPE and jawWas > CHOMP_CONTACT_JAW and self.jaw <= CHOMP_CONTACT_JAW) {
            self.spitSpray();
            sfx.world(.toad_chomp, self.pos);
            self.tryBite(hero, edgeWas);
        }
        self.tryHit(blade);
        return self.heroHit;
    }

    fn enterIdle(self: *Frog, wait: f32) void {
        self.state = .idle;
        self.t = 0;
        self.idleWait = wait;
    }

    fn keepOff(self: *const Frog) f32 {
        return mathx.maxF(self.bodyR() + foe.HERO_R, foe.hurtReach(BITE_EDGE_Z + BITE_PAD - 0.02, self.scale) * (KEEP_OFF / BITE_R));
    }

    fn decide(self: *Frog, hero: rl.Vector3, bounds: f32) void {
        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        switch (classify(d, self.scale, self.lungeCd <= 0, self.chompCd <= 0, !foe.canLeap(&self.root), self.sense.pressed(self.vit.hpMax, PANIC_AT))) {
            .chomp => {
                self.chompCd = CHOMP_CD;
                self.startChomp();
            },
            .lunge => {
                self.lungeCd = LUNGE_CD;
                const dir = mathx.dirXZ(self.pos, hero);
                const reach = mathx.minF(mathx.maxF(0, d - self.keepOff()), LUNGE_R);
                self.startHop(v3(self.pos.x + dir.x * reach, 0, self.pos.z + dir.z * reach), bounds, true);
            },
            .hop => {
                const dir = self.nav.along(mathx.dirXZ(self.pos, hero));
                const reach = mathx.minF(HOP_REACH, mathx.maxF(0, d - self.keepOff()));
                self.startHop(v3(self.pos.x + dir.x * reach, 0, self.pos.z + dir.z * reach), bounds, false);
            },
            .scatter => {
                const to = mathx.dirXZ(self.pos, hero);
                const dir = self.nav.along(mathx.scaleV(mathx.perpXZ(to), self.panicSide));
                self.panicSide = -self.panicSide;
                self.startHop(v3(self.pos.x + dir.x * HOP_REACH, 0, self.pos.z + dir.z * HOP_REACH), bounds, false);
            },
            .wait => self.enterIdle(0.12),
            .rest => {
                if (mathx.distXZ(self.pos, foe.homeFor(self)) > HOME_R) {
                    const dir = self.nav.along(mathx.dirXZ(self.pos, foe.tetherFor(self)));
                    self.startHop(v3(self.pos.x + dir.x * HOP_REACH, 0, self.pos.z + dir.z * HOP_REACH), bounds, false);
                } else self.enterIdle(1.4 + self.seed * 2.2);
            },
        }
    }

    fn updateIdle(self: *Frog, dt: f32, hero: rl.Vector3, bounds: f32) void {
        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        if (d <= AGGRO_R) self.faceToward(hero, dt);
        self.resolveIdle();
        const wait = if (d <= AGGRO_R) mathx.minF(self.idleWait, 0.16) else self.idleWait;
        if (self.t < wait) return;
        if (foe.postWant(self, dt, d, AGGRO_R)) |go| {
            const dir = self.nav.along(mathx.dirXZ(self.pos, go));
            const reach = mathx.minF(HOP_REACH, mathx.distXZ(self.pos, go));
            if (reach > 0.2) {
                self.startHop(v3(self.pos.x + dir.x * reach, 0, self.pos.z + dir.z * reach), bounds, false);
                return;
            }
        }
        self.decide(hero, bounds);
    }

    fn updateHop(self: *Frog, dt: f32, hero: rl.Vector3, bounds: f32, coil: f32, flight: f32, land: f32) void {
        if (foe.launchRefused(self, coil, dt)) return self.enterIdle(HOP_SETTLE_AGGRO);
        const total = coil + flight + land;
        const travelDt = mathx.maxF(0, mathx.minF(self.t, coil + flight) - mathx.maxF(self.t - dt, coil));
        if (travelDt > 0) foe.hopStep(self, travelDt, bounds, self.fdir(), flight);
        if (self.t < coil) {
            self.faceToward(self.hopAim, dt);
            const k = mathx.smoothstep(0, coil, self.t);
            self.resolveCoil(k, self.isLunge);
            if (self.isLunge) self.emitCoil(dt, k);
        } else if (self.t < coil + flight) {
            const s = (self.t - coil) / flight;
            self.resolveFlight(s);
            if (self.isLunge) self.emitLungeTrail(dt, s);
        } else {
            const k = mathx.smoothstep(0, land, self.t - coil - flight);
            self.resolveLand(k);
            if ((self.t - dt) < coil + flight) {
                if (self.isLunge) self.dustBurst(self.impactWorld(), 32, 4.4, 0.30) else self.dustBurst(self.pos, 8, 1.8, 0.16);
                if (self.isLunge) self.tryImpact(hero, LUNGE_HIT);
            }
        }
        mathx.holdXZ(&self.pos, bounds);
        if (self.t >= total) {
            if (self.isLunge) {
                self.state = .recover;
                self.t = 0;
            } else {
                self.enterIdle(HOP_SETTLE_AGGRO);
            }
        }
    }

    fn updateChomp(self: *Frog, dt: f32, hero: rl.Vector3) void {
        self.setChannels(Pose.sample(&CHOMP_KEYS, self.t));
        self.lift = 0;
        if (self.t < CHOMP_GAPE) {
            self.faceToward(hero, dt);
            self.emitGape(dt, mathx.clampF(self.t / CHOMP_GAPE, 0, 1));
        }
        if (self.t >= CHOMP_GAPE + CHOMP_SNAP + CHOMP_RECOVER) self.enterIdle(0.1);
    }

    fn channels(self: *const Frog) [7]f32 {
        return .{ self.pitch, self.sy, self.sxz, self.legExt, self.arm, self.jaw, self.sac };
    }

    fn setChannels(self: *Frog, p: [7]f32) void {
        self.pitch = p[0];
        self.sy = p[1];
        self.sxz = p[2];
        self.legExt = p[3];
        self.arm = p[4];
        self.jaw = p[5];
        self.sac = p[6];
    }

    fn base(self: *Frog) void {
        self.sy = 1;
        self.sxz = 1;
        self.lift = 0;
        self.pitch = 0;
        self.legExt = REST_EXT;
        self.arm = 0;
        self.jaw = 0;
        self.sac = 1;
    }
    fn resolveIdle(self: *Frog) void {
        self.base();
        const br = mathx.sinf(self.elapsed * 1.8 + self.seed * 6.28);
        self.sy = 1.0 + 0.03 * br;
        self.sxz = 1.0 - 0.02 * br;
        self.sac = 1.0 + 0.06 * mathx.sinf(self.elapsed * 2.3 + self.seed * 3.0);
        self.jaw = 1.5 + 1.5 * mathx.maxF(0, br);
                // …and every ~17 s a GULP, on a slow clock incommensurate with the breath so the idle never reads as a loop.
        const gulp = mathx.smoothstep(0.90, 0.995, mathx.sinf(self.elapsed * 0.37 + self.seed * 9.1));
        const swallow = mathx.smoothstep(0.90, 0.995, mathx.sinf((self.elapsed - 0.23) * 0.37 + self.seed * 9.1));
        self.sac += 0.55 * swallow;
        self.jaw += 7.0 * gulp;
        self.sy -= 0.03 * gulp;
    }
    fn resolveCoil(self: *Frog, k: f32, lunge: bool) void {
        self.base();
        const deep: f32 = if (lunge) 1.75 else 1.0;
        self.sy = 1.0 - 0.30 * k * deep;
        self.sxz = 1.0 + 0.18 * k * deep;
        self.legExt = mathx.lerpF(REST_EXT, 0.05, k);
        self.pitch = -6.0 * k * deep;
        self.arm = 0.15 * k;
        const sacGain: f32 = if (lunge) 0.28 else 0.10;
        self.sac = 1.0 + sacGain * k;
        self.jaw = if (lunge) 12.0 * k else 0.0;
    }
    fn resolveFlight(self: *Frog, s: f32) void {
        self.resolveCoil(1, self.isLunge);
        const coiled = self.channels();
        self.lift = self.hopApex * 4.0 * s * (1.0 - s);
        const launch = 1.0 - mathx.smoothstep(0.18, 0.42, s);
        const preland = mathx.smoothstep(0.65, 1.0, s);
        self.legExt = mathx.lerpF(1.0, 0.2, preland);
        self.sy = 1.0 + 0.20 * launch - 0.10 * preland;
        self.sxz = 1.0 - 0.12 * launch + 0.06 * preland;
        self.pitch = mathx.lerpF(-14.0, 16.0, s);
        self.arm = mathx.smoothstep(0.55, 1.0, s);
        self.jaw = 2.0;
        self.sac = 1.0;
        var flying = self.channels();
        const push = mathx.smoothstep(0, 0.18, s);
        for (&flying, coiled) |*v, from| v.* = mathx.lerpF(from, v.*, push);
        self.setChannels(flying);
    }
    fn resolveLand(self: *Frog, k: f32) void {
        const splat = mathx.pulse(k, 0, 0.45, 0.45, 1.0);
        const reb = mathx.pulse(k, 0.72, 0.92, 0.92, 1.0);
        const restY: f32 = if (self.isLunge) 0.80 else 1.0;
        const restXZ: f32 = if (self.isLunge) 1.14 else 1.0;
        self.lift = 0;
        self.sy = mathx.lerpF(0.90, restY, k) - 0.26 * splat + 0.08 * reb;
        self.sxz = mathx.lerpF(1.06, restXZ, k) + 0.16 * splat - 0.055 * reb;
        self.legExt = mathx.lerpF(0.2, if (self.isLunge) 0.12 else REST_EXT, k);
        self.arm = mathx.lerpF(1.0, if (self.isLunge) 0.5 else 0, k);
        self.pitch = mathx.lerpF(16.0, if (self.isLunge) 7.0 else 0, k);
        self.jaw = mathx.lerpF(2.0, if (self.isLunge) 8.0 else 2.0, k);
        self.sac = mathx.lerpF(1.0, if (self.isLunge) 1.18 else 1.0, k);
    }

    fn resolveRecover(self: *Frog) void {
        const u = mathx.clampF(self.t / RECOVER_DUR, 0, 1);
        const out = 1.0 - mathx.smoothstep(0.7, 1.0, u);
        const pant = mathx.sinf(self.elapsed * 9.0);
        self.lift = 0;
        self.sy = mathx.lerpF(1.0, 0.80, out);
        self.sxz = mathx.lerpF(1.0, 1.14, out);
        self.legExt = mathx.lerpF(REST_EXT, 0.12, out);
        self.pitch = 7.0 * out;
        self.arm = 0.5 * out;
        self.jaw = 8.0 * out + 3.0 * pant * out;
        self.sac = 1.0 + (0.18 + 0.10 * pant) * out;
    }


    fn resolveStunLight(self: *Frog) void {
        self.base();
        const u = mathx.clampF(self.t / combat.FOE_LIGHT_STUN_DUR, 0, 1);
        const j = foe.stunCurve(self.t, false) - 0.16 * mathx.pulse(u, 0.70, 0.88, 0.88, 1.0);
        self.pitch = -30.0 * j;
        self.sy = 1.0 - 0.22 * j;
        self.sxz = 1.0 + 0.15 * j;
        self.jaw = 30.0 * j;
        self.legExt = mathx.lerpF(REST_EXT, 0.66, j);
        self.lift = 0.16 * mathx.maxF(j, 0);
        self.sac = 1.0 + 0.14 * j;
    }
    fn resolveStunHeavy(self: *Frog) void {
        self.base();
        const u = mathx.clampF(self.t / combat.FOE_HEAVY_STUN_DUR, 0, 1);
        const down = foe.stunCurve(self.t, true) - 0.10 * mathx.pulse(u, 0.78, 0.94, 0.94, 1.0);
        const reel = mathx.sinf(self.elapsed * 8.0);
        self.lift = 0;
        self.sy = mathx.lerpF(1.0, 0.56, down);
        self.sxz = mathx.lerpF(1.0, 1.32, down);
        self.legExt = mathx.lerpF(REST_EXT, 0.05, down);
        self.pitch = 13.0 * down;
        self.jaw = 20.0 * down + 4.0 * reel * down;
        self.sac = 1.0 + 0.22 * down;
        self.arm = 0.7 * down;
    }
    fn resolveDeath(self: *Frog) void {
        self.base();
        const k = foe.deathK(true, self.t, DEATH_DUR, 0.4);
        self.lift = 0;
        self.sy = mathx.lerpF(1.0, 0.30, k);
        self.sxz = mathx.lerpF(1.0, 1.40, k);
        self.legExt = mathx.lerpF(REST_EXT, 0.02, k);
        self.pitch = 15.0 * k;
        self.jaw = 15.0 * k;
        self.sac = mathx.lerpF(1.0, 0.85, k);
    }

    pub fn tryHit(self: *Frog, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        self.sense.hurt(blade.hit.dmg);
        const heavyBlow = foe.wounded(self, s, blade, .{ .light = 1.25, .heavy = 1.9 });
        self.bloodBurst(s.contact, s.dir, if (heavyBlow) BLOOD_HEAVY else BLOOD_LIGHT, if (heavyBlow) BLOOD_SPD_HEAVY else BLOOD_SPD_LIGHT);
        sfx.world(.toad_hurt, self.pos);
        switch (s.reaction) {
            .death => {
                self.bloodBurst(s.contact, s.dir, BLOOD_DEATH, BLOOD_SPD_DEATH);
                sfx.world(.toad_die, self.pos);
                self.enterDeath();
            },
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn emitLungeTrail(self: *Frog, dt: f32, s: f32) void {
        const c = self.centerWorld();
        const back = mathx.scaleV(self.fdir(), -1);
        const heavy = 1.0 - 0.55 * s;
        var owed = foe.emitDue(&self.fxAccum, dt, TRAIL_RATE * heavy);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const r = self.fxRng.range(0.05, 0.42) * self.scale;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(c.x + mathx.cosf(a) * r, c.y + self.fxRng.signed() * 0.30 * self.scale, c.z + mathx.sinf(a) * r),
                .v = v3(back.x * self.fxRng.range(0.5, 2.2), self.fxRng.range(-0.1, 0.7), back.z * self.fxRng.range(0.5, 2.2)),
                .life = self.fxRng.range(0.26, 0.58),
                .r0 = self.fxRng.range(0.030, 0.075) * self.scale,
                .r1 = 0.004,
                .col = EMBER,
                .col1 = EMBER_COOL,
                .grav = -0.55,
                .stretch = 0.030,
                .add = true,
            });
        }
        if (self.fxRng.float() < dt * 44.0 * heavy) {
            const B = comptime foe.Blast.of(foe.DUST_DRAG, 0.3, 0.62);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(self.pos.x + self.fxRng.signed() * 0.3 * self.scale, self.pos.y + 0.05, self.pos.z + self.fxRng.signed() * 0.3 * self.scale),
                .v = v3(back.x * self.fxRng.range(1.0, 2.6) * B.boost, self.fxRng.range(0.5, 1.6) * B.boost, back.z * self.fxRng.range(1.0, 2.6) * B.boost),
                .life = B.life(&self.fxRng),
                .r0 = self.fxRng.range(0.05, 0.12) * self.scale,
                .r1 = 0.01,
                .col = foe.DUST,
                .col1 = foe.DUST_THIN,
                .grav = foe.DUST_GRAV,
                .drag = foe.DUST_DRAG,
            });
        }
    }

    fn bloodBurst(self: *Frog, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32) void {
        foe.bloodSpray(self, at, dir, n, spd, BLOOD_SPRAY);
    }

    fn fdir(self: *const Frog) rl.Vector3 {
        return mathx.headingDir(self.facing);
    }
    fn impactWorld(self: *const Frog) rl.Vector3 {
        const d = self.fdir();
        return v3(self.pos.x + d.x * LUNGE_IMPACT_FWD * self.scale, self.pos.y + 0.04, self.pos.z + d.z * LUNGE_IMPACT_FWD * self.scale);
    }
    fn mouthWorld(self: *const Frog) rl.Vector3 {
        const d = self.fdir();
        return v3(self.pos.x + d.x * 0.52 * self.scale, self.pos.y + 0.32 * self.scale + self.lift, self.pos.z + d.z * 0.52 * self.scale);
    }
    fn updateFx(self: *Frog, dt: f32) void {
        foe.tickParticles(&self.parts, dt, self.pos.y);
    }
    const PUFF = foe.Puff{
        .blast = foe.Blast.of(foe.DUST_DRAG, 0.35, 0.62),
        .spdLo = 0.5,
        .upLo = 0.6,
        .upHi = 2.2,
        .rLo = 0.06,
        .rHi = 0.12,
    };
    fn dustBurst(self: *Frog, c: rl.Vector3, n: i32, spd: f32, big: f32) void {
        foe.dustPuff(self, v3(c.x, self.pos.y + 0.05, c.z), n, spd, big, PUFF);
    }
    fn emitCoil(self: *Frog, dt: f32, k: f32) void {
        const emitRate = (12.0 + 40.0 * k);
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.range(0.18, 0.5) * self.scale;
            const bp = v3(self.pos.x + mathx.cosf(a) * rr, self.pos.y + 0.04, self.pos.z + mathx.sinf(a) * rr);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = bp,
                .v = v3(self.fxRng.signed() * 0.4, self.fxRng.range(0.5, 1.5), self.fxRng.signed() * 0.4),
                .life = self.fxRng.range(0.3, 0.5),
                .r0 = self.fxRng.range(0.05, 0.10) * self.scale,
                .r1 = self.fxRng.range(0.14, 0.24) * self.scale,
                .col = DUST,
                .col1 = foe.DUST_THIN,
                .grav = foe.DUST_GRAV,
                .drag = foe.DUST_DRAG,
            });
            if (self.fxRng.float() < 0.6) {
                const m = self.mouthWorld();
                foe.emitPart(&self.parts, &self.fxHead, .{
                    .p = v3(m.x + self.fxRng.signed() * 0.22, m.y + self.fxRng.range(-0.08, 0.24), m.z + self.fxRng.signed() * 0.22),
                    .v = v3(self.fxRng.signed() * 0.22, self.fxRng.range(0.35, 0.95), self.fxRng.signed() * 0.22),
                    .life = self.fxRng.range(0.3, 0.55) + 0.4 * k,
                    .r0 = self.fxRng.range(0.03, 0.06) * self.scale,
                    .r1 = 0.004,
                    .col = EMBER,
                    .col1 = EMBER_COOL,
                    .grav = -0.6,
                    .add = true,
                });
            }
        }
    }
    fn emitGape(self: *Frog, dt: f32, k: f32) void {
        const emitRate = (10.0 + 30.0 * k);
        var owed = foe.emitDue(&self.fxAccum, dt, emitRate);
        while (owed > 0) : (owed -= 1) {
            const m = self.mouthWorld();
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(m.x + self.fxRng.signed() * 0.22, m.y + self.fxRng.range(-0.05, 0.22), m.z + self.fxRng.signed() * 0.22),
                .v = v3(self.fxRng.signed() * 0.2, self.fxRng.range(0.3, 0.8), self.fxRng.signed() * 0.2),
                .life = self.fxRng.range(0.3, 0.55),
                .r0 = self.fxRng.range(0.03, 0.06) * self.scale,
                .r1 = 0.004,
                .col = EMBER,
                .col1 = EMBER_COOL,
                .grav = -0.5,
                .add = true,
            });
            if (self.fxRng.float() < 0.5) {
                const d = self.fdir();
                foe.emitPart(&self.parts, &self.fxHead, .{
                    .p = v3(m.x, m.y - 0.06, m.z),
                    .v = v3(d.x * 0.5 + self.fxRng.signed() * 0.2, -0.2, d.z * 0.5 + self.fxRng.signed() * 0.2),
                    .life = self.fxRng.range(0.35, 0.6),
                    .r0 = self.fxRng.range(0.03, 0.05) * self.scale,
                    .r1 = 0.015 * self.scale,
                    .col = SPIT,
                    .col1 = SPIT_DRY,
                    .grav = 5.0,
                });
            }
        }
    }
    fn spitSpray(self: *Frog) void {
        const m = self.mouthWorld();
        const d = self.fdir();
        var i: i32 = 0;
        while (i < 12) : (i += 1) {
            const spd = self.fxRng.range(1.6, 3.4);
            const vel = v3(d.x * spd + self.fxRng.signed() * 0.7, self.fxRng.range(0.2, 1.1), d.z * spd + self.fxRng.signed() * 0.7);
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = m,
                .v = vel,
                .life = self.fxRng.range(0.32, 0.58),
                .r0 = self.fxRng.range(0.03, 0.05) * self.scale,
                .r1 = 0.012 * self.scale,
                .col = SPIT,
                .grav = 6.0,
                .stretch = 0.040,
                .splat = 2.6,
            });
        }
    }
    pub fn drawFx(self: *const Frog) void {
        foe.drawParticles(&self.parts);
    }

    pub fn pose(self: *Frog) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const sink = foe.rigSink(0.30, self.scale, self.fade);
        const bframe = mul(
            scaleM(fs, fs, fs),
            mul(ry(mathx.degrees(self.facing)), tr(self.pos.x, self.pos.y + self.lift + sink, self.pos.z)),
        );
        const squash = scaleM(self.sxz, self.sy, self.sxz);

        var wx: [NP]rl.Matrix = undefined;
        const hinge = mul3(tr(0, -P_HIP.y, -P_HIP.z), rx(self.pitch), tr(0, P_HIP.y, P_HIP.z));
        wx[BODY] = mul3(squash, hinge, bframe);
        const underside = @min(
            foe.markOn(wx[BODY], HAUNCH_CENTER).y - foe.hullHalfY(wx[BODY], HAUNCH_RADII),
            foe.markOn(wx[BODY], BELLY_CENTER).y - foe.hullHalfY(wx[BODY], BELLY_RADII),
        );
        wx[BODY].m13 += @max(0, self.pos.y + sink - underside);
        wx[LJAW] = place(P_JAW, rx(self.jaw), wx[BODY]);
        const sacY = 1.0 + (self.sac - 1.0) * 0.45;
        const sacAt = v3(P_SAC.x, P_SAC.y + 0.125 * (sacY - 1.0), P_SAC.z - 0.20 * mathx.smoothstep(6, 32, self.jaw));
        wx[THROAT] = place(sacAt, scaleM(self.sac, sacY, self.sac), wx[BODY]);
        const low = foe.markOn(wx[THROAT], SAC_CENTER).y - foe.hullHalfY(wx[THROAT], SAC_RADII);
        wx[THROAT].m13 += @max(0, self.pos.y + sink - low);

        const air = mathx.smoothstep(0, 0.32, self.lift / fs);
        const kick = air * mathx.smoothstep(REST_EXT, 1, self.legExt);
        const heelY = HIND_LEN.pad + 0.126 * mathx.sinf(kick * std.math.pi) - 0.085 * kick;
        const tuck = air * (1 - self.arm);
        for ([_]f32{ 1, -1 }, 0..) |side, i| {
            const hip = v3(side * 0.33 * self.sxz, 0.23 * self.sy, -0.165);
            const heel = v3(side * (0.445 - 0.08 * kick), heelY, 0.055 - 0.80 * kick);
            limbPose(wx[HIND + 3 * i ..][0..3], bframe, HIND_LEN, hip, heel, v3(side, 0.94, 0.85), 18 * side, 118 * kick);
            const shoulder = v3(side * 0.255 * self.sxz, 0.238 * self.sy, 0.215 + 0.045 * self.arm);
            const palm = v3(side * (0.297 + 0.045 * tuck), FORE_LEN.pad + 0.145 * tuck, 0.443 + 0.078 * air - 0.189 * tuck);
            limbPose(wx[FORE + 3 * i ..][0..3], bframe, FORE_LEN, shoulder, palm, v3(side, 0.45, -0.8), 12 * side, 49 * tuck);
        }
        self.xf = wx;
    }

    pub fn eyesHot(self: *const Frog) bool {
        return self.state == .lunge;
    }

    pub fn draw(self: *const Frog, model: *const Model) void {
        const blink = mathx.smoothstep(0.993, 1, mathx.sinf(self.elapsed * 1.47 + self.seed * 13));
        model.draw(&self.xf, self.eyesHot(), if (self.state == .idle) blink else 0);
    }
};

const CAP: usize = wf.MAX_PER_KIND;

pub const Knot = struct {
    model: Model,
    frogs: [CAP]Frog = undefined,
    n: usize = 0,

    pub fn init(shader: rl.Shader) Knot {
        return .{ .model = Model.init(shader) };
    }
    pub fn reset(self: *Knot, m: *const wf.Map) void {
        foe.resetGroup(Frog, &self.frogs, &self.n, m, .toad);
    }
    pub fn summon(self: *Knot, at: rl.Vector3, faceYaw: f32, seed: f32) void {
        foe.summonInto(Frog, &self.frogs, &self.n, .toad, Frog.spawn(at, faceYaw, 1.0, seed));
    }
    pub fn live(self: *Knot) []Frog {
        return self.frogs[0..self.n];
    }
    pub fn liveConst(self: *const Knot) []const Frog {
        return self.frogs[0..self.n];
    }
    pub fn setShader(self: *Knot, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Knot, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }
    pub fn anyParried(self: *const Knot) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn update(self: *Knot, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        return foe.groupBlow(self.live(), dt, hero, bounds, blade);
    }
    pub fn draw(self: *const Knot, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Knot) void {
        for (self.liveConst()) |*f| f.drawFx();
    }
    pub fn pierce(self: *Knot, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Knot) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Knot) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Knot) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Knot) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

fn buildMeshes() [NP]rl.Mesh {
    var mesh: [NP]rl.Mesh = undefined;
    mesh[BODY] = bodyMesh();
    mesh[LJAW] = lowerJawMesh();
    mesh[THROAT] = throatMesh();
    for (0..2) |i| {
        limbMeshes(mesh[HIND + 3 * i ..][0..3], HIND_LEN, true, 0xF60601 + i);
        limbMeshes(mesh[FORE + 3 * i ..][0..3], FORE_LEN, false, 0xA2601 + i);
    }
    return mesh;
}

fn tooth(b: *Builder, bpos: rl.Vector3, dir: rl.Vector3, len: f32, r: f32, col: rl.Color) void {
    const bend = mathx.addV(bpos, mathx.scaleV(v3(dir.x, dir.y, dir.z + 0.20), len * 0.48));
    const tip = mathx.addV(bpos, mathx.scaleV(dir, len));
    b.addCapsule(bpos, bend, r, r * 0.66, 9, col);
    b.addCapsule(bend, tip, r * 0.66, 0.004, 8, col);
}

const ToothRow = struct {
    seed: u64,
    tuskLen: f32,
    toothLen: f32,
    tuskRad: f32,
    toothRad: f32,
    dirY: f32,
    zlean: f32,
    z0: f32,
    zCurve: f32 = 0,
    shift: rl.Vector3 = mathx.zero3,
};
fn toothRow(b: *Builder, cfg: ToothRow) void {
    var trng = mathx.Rng.init(cfg.seed);
    var i: i32 = -4;
    while (i <= 4) : (i += 1) {
        if (trng.float() < 0.14) continue;
        const fx = @as(f32, @floatFromInt(i)) * 0.064 + trng.range(-0.016, 0.016);
        const tusk = @abs(i) >= 3 and trng.float() < 0.8;
        const broken = trng.float() < 0.15;
        const len = (if (tusk) cfg.tuskLen else cfg.toothLen) * (if (broken) trng.range(0.3, 0.5) else trng.range(0.72, 1.25));
        const rad = (if (tusk) cfg.tuskRad else cfg.toothRad) * trng.range(0.8, 1.2);
        const dir = v3(trng.range(-0.13, 0.13), cfg.dirY, cfg.zlean + trng.range(-0.05, 0.10));
        const y = 0.235 - cfg.dirY * 0.022 + trng.range(-0.008, 0.012);
        const z = cfg.z0 - cfg.zCurve * fx * fx;
        tooth(b, v3(fx - cfg.shift.x, y - cfg.shift.y, z - cfg.shift.z), dir, len, rad, if (trng.float() < 0.5) TOOTH else TOOTH_DK);
    }
}

fn eyeMesh(col: rl.Color) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    for ([_]f32{ -1, 1 }) |sgn| {
        const k: f32 = if (sgn < 0) 1.0 else 0.92;
        const ex = 0.19 * sgn;
        const cy = mathx.lerpF(0.525, 0.585, k);
        b.addBlob(v3(ex, cy, 0.34), v3(0.10 * k, 0.055 * k, 0.095 * k), 9, 16, col);
        const front = 0.34 + 0.095 * k;
        b.addBlob(v3(ex, cy, front - 0.010), v3(0.056, 0.017, 0.014), 7, 14, PUPIL);
        b.addBlob(v3(ex - 0.020, cy + 0.009, front + 0.002), v3(0.009, 0.007, 0.006), 4, 7, rgba(249, 239, 183, 40));
    }
    return b.toMesh();
}

fn bodyMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(4207);
    b.setMat(.hide);
    art.mottled(&b, HAUNCH_CENTER, HAUNCH_RADII, 18, 30, HIDE_DK, HIDE_LT, 9);
    art.mottled(&b, v3(0.02, 0.404, -0.13), v3(0.343, 0.196, 0.322), 14, 23, HIDE_DK, HIDE_LT, 15);
    for ([_]f32{ -1, 1 }) |side| {
        const gland = v3(side * 0.253, 0.478, 0.036);
        b.addCapsule(v3(side * 0.228, 0.533, 0.258), gland, 0.064, 0.075, 12, HIDE_LT);
        b.addCapsule(gland, v3(side * 0.168, 0.472, -0.302), 0.074, 0.039, 12, HIDE);
    }
    b.addBlob(v3(-0.03, 0.28, -0.36), v3(0.19, 0.15, 0.15), 7, 12, HIDE_DK);
    b.setMat(.skin);
    b.addBlob(BELLY_CENTER, BELLY_RADII, 8, 13, BELLY);
    b.setMat(.hide);

    art.mottled(&b, v3(0, 0.345, 0.30), v3(0.33, 0.13, 0.22), 12, 24, HIDE_DK, HIDE_LT, 7);
    for ([_]f32{ -1, 1 }) |sgn| {
        const k: f32 = if (sgn < 0) 1.06 else 0.96;
        b.addBlob(v3(sgn * 0.215, 0.315, 0.34), v3(0.145 * k, 0.10 * k, 0.15 * k), 7, 12, HIDE);
    }
    b.addBlob(v3(0, 0.26, 0.44), v3(0.32, 0.05, 0.10), 8, 14, HIDE_DK);
    b.setMat(.skin);
    b.addBlob(v3(0, 0.30, 0.30), v3(0.24, 0.035, 0.17), 6, 12, MAW);
    b.addBlob(v3(0, 0.235, 0.39), v3(0.245, 0.15, 0.065), 9, 17, MAW);
    b.setMat(.hide);

    for ([_]f32{ -1, 1 }) |sgn| {
        const k: f32 = if (sgn < 0) 1.0 else 0.92;
        const ex = 0.19 * sgn;
        b.addBlob(v3(ex, 0.45, 0.30), v3(0.135 * k, 0.075, 0.125), 7, 12, HIDE_DK);
        b.addBlob(v3(ex, mathx.lerpF(0.44, 0.50, k), 0.31), v3(0.125 * k, 0.115 * k, 0.115 * k), 8, 13, HIDE_LT);
        b.addCapsule(v3(ex - sgn * 0.076, 0.591, 0.375), v3(ex + sgn * 0.052, 0.634, 0.34), 0.030, 0.042, 10, HIDE);
        b.addCapsule(v3(ex + sgn * 0.052, 0.634, 0.34), v3(ex + sgn * 0.114, 0.484, 0.239), 0.042, 0.066, 11, HIDE);
        b.addBlob(v3(ex, mathx.lerpF(0.515, 0.575, k), 0.285), v3(0.115 * k, 0.055, 0.095 * k), 7, 12, HIDE_LT);
    }
    b.addBlob(v3(0.085, 0.395, 0.495), v3(0.023, 0.018, 0.023), 5, 8, HIDE_DK);
    b.addBlob(v3(-0.072, 0.402, 0.50), v3(0.019, 0.016, 0.020), 5, 8, HIDE_DK);

    toothRow(&b, .{ .seed = 9173, .tuskLen = 0.119, .toothLen = 0.087, .tuskRad = 0.033, .toothRad = 0.020, .dirY = -1, .zlean = 0.26, .z0 = 0.525, .zCurve = 0.80 });

    for ([_]f32{ -1, 1 }) |side| {
        for (0..12) |_| {
            const x = rng.range(0.056, 0.228) * side;
            const z = rng.range(-0.345, 0.038);
            const dx = (x - 0.02) / 0.343;
            const dz = (z + 0.13) / 0.322;
            const y = 0.404 + 0.196 * @sqrt(@max(0, 1 - dx * dx - dz * dz));
            const r = rng.range(0.012, 0.031);
            b.addBlob(v3(x, y - r * 0.28, z), v3(r, 0.65 * r, 1.15 * r), 5, 9, if (rng.float() < 0.65) HIDE else HIDE_LT);
        }
    }
    var w: i32 = 0;
    while (w < 17) : (w += 1) {
        const a = rng.angle();
        const h = rng.range(0.18, 0.82);
        const ring = @sqrt(1.0 - h * h);
        const ws = rng.range(0.016, 0.026);
        const wx = mathx.cosf(a) * ring * (0.42 - ws * 0.65);
        const wy = 0.26 + h * (0.27 - ws * 0.40);
        const wz = -0.02 + mathx.sinf(a) * ring * (0.45 - ws * 0.65);
        b.addBlob(v3(wx, wy, wz), v3(ws, ws * rng.range(0.45, 0.7), ws * rng.range(0.8, 1.25)), 5, 9, if (rng.float() < 0.5) HIDE_DK else HIDE_LT);
    }

    return b.toMesh();
}

fn lowerJawMesh() rl.Mesh {
    var b = Builder.figure();
    const j = struct {
        fn at(bx: f32, by: f32, bz: f32) rl.Vector3 {
            return v3(bx - P_JAW.x, by - P_JAW.y, bz - P_JAW.z);
        }
    }.at;
    b.setMat(.hide);
    b.addBlob(j(0, 0.18, 0.26), v3(0.31, 0.055, 0.25), 8, 14, HIDE);
    for ([_]f32{ -1, 1 }) |sgn| {
        const k: f32 = if (sgn < 0) 1.05 else 0.95;
        b.addBlob(j(sgn * 0.20, 0.19, 0.18), v3(0.12 * k, 0.05, 0.16 * k), 6, 11, HIDE);
    }
    b.setMat(.skin);
    b.addBlob(j(0, 0.145, 0.26), v3(0.28, 0.05, 0.22), 7, 12, BELLY);
    b.addBlob(j(0, 0.225, 0.30), v3(0.24, 0.025, 0.16), 6, 12, TONGUE);
    b.addBlob(j(0, 0.235, 0.36), v3(0.10, 0.022, 0.09), 5, 9, TONGUE);
    b.setMat(.hide);
    b.addBlob(j(0, 0.235, 0.47), v3(0.30, 0.032, 0.062), 8, 14, HIDE_DK);
    toothRow(&b, .{ .seed = 6421, .tuskLen = 0.136, .toothLen = 0.075, .tuskRad = 0.030, .toothRad = 0.018, .dirY = 1, .zlean = 0.16, .z0 = 0.495, .zCurve = 0.65, .shift = P_JAW });
    return b.toMesh();
}

fn throatMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.skin);
    art.mottled(&b, SAC_CENTER, SAC_RADII, 15, 26, SAC, BELLY, 16);
    return b.toMesh();
}

fn limbPose(out: *[3]rl.Matrix, frame: rl.Matrix, len: Limb, root: rl.Vector3, foot: rl.Vector3, hint: rl.Vector3, yaw: f32, curl: f32) void {
    const chain = mathx.twoBone(root, foot, len.upper, len.lower, hint);
    const down = v3(0, -1, 0);
    const identity = rl.math.matrixIdentity();
    out[0] = mul(foe.alongBone(identity, down, mathx.subV(chain.joint, root), root), frame);
    out[1] = mul(foe.alongBone(identity, down, mathx.subV(chain.end, chain.joint), chain.joint), frame);
    out[2] = place(chain.end, mul(rx(curl), ry(yaw)), frame);
}

fn limbMeshes(out: *[3]rl.Mesh, len: Limb, hind: bool, seed: u64) void {
    var rng = mathx.Rng.init(seed);
    const r = len.pad;
    const girth = if (hind) 3.45 * r else 1.84 * r;
    var thigh = Builder.figure();
    thigh.setMat(.hide);
    const end = v3(0, -len.upper, 0);
    thigh.addCapsule(mathx.zero3, end, girth, 0.68 * girth, 12, HIDE);
    if (hind) {
        art.mottled(&thigh, v3(0, -0.117, -0.018), v3(0.181, 0.215, 0.182), 12, 19, HIDE, HIDE_LT, rng.range(8, 12));
    }
    thigh.addBlob(end, v3(0.70 * girth, 0.68 * girth, 0.71 * girth), 8, 13, HIDE);
    out[0] = thigh.toMesh();

    var shin = Builder.figure();
    shin.setMat(.hide);
    shin.addCapsule(mathx.zero3, v3(0, -len.lower, 0), 0.58 * girth, 0.79 * r, 11, HIDE);
    const muscle = 0.48 * girth + 0.27 * r;
    shin.addBlob(v3(0, -0.38 * len.lower, 0.27 * r), v3(muscle, 0.41 * len.lower, muscle), 8, 12, HIDE);
    out[1] = shin.toMesh();

    var pad = Builder.figure();
    pad.setMat(.hide);
    pad.addBlob(v3(0, -0.11 * r, r * 0.72), v3(1.68 * r, 0.89 * r, 1.96 * r), 7, 12, HIDE_DK);
    const count: usize = if (hind) 5 else 4;
    var prev: rl.Vector3 = undefined;
    for (0..count) |i| {
        const t = @as(f32, @floatFromInt(i)) - (if (hind) @as(f32, 2) else 1.5);
        const base = v3(t * r * 0.59, -0.41 * r, r * 1.46);
        const z = (rng.range(4.82, 5.30) - 0.42 * t * t) * r;
        const tip = v3(t * r * 1.55, -0.66 * r, z);
        const bend = mathx.lerpV(base, tip, 0.72);
        if (hind and i > 0) pad.quad(v3(base.x - 0.59 * r, base.y, base.z), prev, bend, base, v3(0, 1, 0), HIDE);
        prev = bend;
        pad.addCapsule(base, bend, r * 0.40, r * 0.27, 7, HIDE_DK);
        pad.addCapsule(bend, tip, r * 0.27, r * 0.20, 7, HIDE_DK);
        pad.addBlob(tip, v3(0.33 * r, 0.32 * r, 0.46 * r), 5, 8, CLAW);
    }
    out[2] = pad.toMesh();
}

test "toad folds its knees and elbows while all four pads stay planted through compression" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1, wf.FOE_SCALE_HI }) |scale| {
        var f = Frog.spawn(v3(2, 1, -3), 0.65, scale, 0);
        const rest = f.xf;
        for (0..33) |i| {
            const k = @as(f32, @floatFromInt(i)) / 32;
            f.resolveCoil(k, true);
            f.pose();
            const throat = f.xf[THROAT];
            try std.testing.expect(foe.markOn(throat, SAC_CENTER).y - foe.hullHalfY(throat, SAC_RADII) >= f.pos.y - 0.0001);
            for ([_]usize{ HIND, FORE }, [_]Limb{ HIND_LEN, FORE_LEN }) |start, len| {
                for ([_]usize{ start, start + 3 }) |j| {
                    const heel = foe.markOn(f.xf[j + 2], mathx.zero3);
                    try std.testing.expect(mathx.lenV(mathx.subV(heel, foe.markOn(rest[j + 2], mathx.zero3))) < 1e-5);
                    try std.testing.expectApproxEqAbs(f.pos.y, foe.markOn(f.xf[j + 2], v3(0, -len.pad, 0)).y, 1e-5);
                    try std.testing.expect(mathx.lenV(mathx.subV(heel, foe.markOn(f.xf[j + 1], v3(0, -len.lower, 0)))) < 1e-5);
                }
            }
        }
    }
}


test "THE LEAP IS AN INSTANT FROM BEING SWATTED, and nothing else the toad does is catchable" {
    try std.testing.expect(PARRY_LEAD > 0);
    try std.testing.expect(PARRY_LEAD < LUNGE_COIL * 0.25);
    try std.testing.expect(PARRY_LEAD < LUNGE_FLIGHT);

    var f = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    f.startHop(mathx.ground(0, 4), 60.0, true);
    const impact = LUNGE_COIL + f.hopDur;
    const step = 1.0 / 600.0;
    var open: f32 = -1;
    var shut: f32 = -1;
    var elapsed: f32 = 0;
    while (elapsed <= impact) : (elapsed += step) {
        f.t = elapsed;
        if (f.parryable() != null) {
            if (open < 0) open = elapsed;
            shut = elapsed;
        }
    }
    try std.testing.expect(open > 0);
    try std.testing.expectApproxEqAbs(impact, shut, 2.0 * step);
    try std.testing.expectApproxEqAbs(PARRY_LEAD, shut - open, 3.0 * step);
    try std.testing.expectApproxEqAbs(LUNGE_IMPACT_OWN * f.scale + foe.HERO_REACH, f.parryable().?, 1e-5);

    for ([_]State{ .idle, .hop, .recover, .chomp, .stunlight, .stunheavy, .dead }) |s| {
        f.state = s;
        f.t = 0;
        try std.testing.expect(f.parryable() == null);
        f.t = CHOMP_GAPE - PARRY_LEAD * 0.5;
        try std.testing.expect(f.parryable() == null);
    }
}

test "A CAUGHT LEAP NEVER ARRIVES, and the toad comes straight down out of the air" {
    var f = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    const hero = v3(0, 0, 1.2);
    f.startHop(hero, 60.0, true);
    f.facing = 0;
    f.t = LUNGE_COIL + f.hopDur - PARRY_LEAD * 0.5;
    f.lift = 0.9;
    f.parry = .{ .live = true, .at = hero, .facing = 0 };
    f.takeParry();
    try std.testing.expect(!f.parried and f.state == .lunge);
    f.parry = .{ .live = true, .at = hero, .facing = std.math.pi };
    f.takeParry();
    try std.testing.expect(!f.parried and f.parry.pending != null);
    for (0..20) |_| {
        _ = f.update(1.0 / 60.0, hero, 60, .{});
        try std.testing.expect(f.heroHit == null);
        if (f.parried) break;
    }
    try std.testing.expect(f.parried);
    try std.testing.expect(f.state == .stunlight or f.state == .stunheavy);
    try std.testing.expect(!f.heroLatch);
    try std.testing.expect(f.lungeCd > 0); // …and it cannot pounce straight back out of the sprawl
    _ = f.update(1.0 / 60.0, hero, 60.0, .{});
    try std.testing.expect(!f.airborne());
}

test "classify: ranges pick chomp < lunge < hop < rest, and cooldowns gate" {
    try std.testing.expectEqual(Choice.rest, classify(AGGRO_R + 1, SCALE, true, true, false, false));
    try std.testing.expectEqual(Choice.hop, classify((LUNGE_R + AGGRO_R) * 0.5, SCALE, true, true, false, false));
    try std.testing.expectEqual(Choice.lunge, classify(LUNGE_R - 0.5, SCALE, true, true, false, false));
    try std.testing.expectEqual(Choice.hop, classify(LUNGE_R - 0.5, SCALE, false, true, false, false));
    try std.testing.expectEqual(Choice.chomp, classify(BITE_R - 0.2, SCALE, true, true, false, false));
    try std.testing.expectEqual(Choice.wait, classify(BITE_R - 0.2, SCALE, true, false, false, false));
}

test "ROOTED, A TOAD HAS ONLY ITS JAWS — every other move it owns leaves the ground" {
    try std.testing.expectEqual(Choice.wait, classify(LUNGE_R - 0.5, SCALE, true, true, true, false));
    try std.testing.expectEqual(Choice.wait, classify((LUNGE_R + AGGRO_R) * 0.5, SCALE, true, true, true, false));
    try std.testing.expectEqual(Choice.wait, classify(AGGRO_R + 1, SCALE, true, true, true, false));
    try std.testing.expectEqual(Choice.chomp, classify(BITE_R - 0.2, SCALE, true, true, true, false));
    try std.testing.expectEqual(Choice.wait, classify(LUNGE_R - 0.5, SCALE, false, true, true, true));
}

test "THE STARTLE SCATTERS IT SIDEWAYS, AND ONLY WHEN IT CANNOT ANSWER — the lunge still outranks panic" {
    try std.testing.expectEqual(Choice.lunge, classify(LUNGE_R - 0.5, SCALE, true, true, false, true));
    try std.testing.expectEqual(Choice.scatter, classify(LUNGE_R - 0.5, SCALE, false, true, false, true));
    try std.testing.expectEqual(Choice.scatter, classify(AGGRO_R - 1.0, SCALE, true, true, false, true));
    try std.testing.expectEqual(Choice.chomp, classify(BITE_R - 0.2, SCALE, true, true, false, true));

    var f = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    f.leash.provoke();
    f.lungeCd = LUNGE_CD;
    f.sense.hurt(HP_MAX * PANIC_AT + 1.0);
    const hero = mathx.ground(0, 4.0);
    f.decide(hero, 200.0);
    try std.testing.expectEqual(State.hop, f.state);
    const aim = mathx.dirXZ(f.pos, f.hopAim);
    const to = mathx.dirXZ(f.pos, hero);
    try std.testing.expect(@abs(aim.x * to.x + aim.z * to.z) < 0.15);
    std.debug.print("\n  toad startle: banked {d:.0} dmg at the spot, hop aimed {d:.0} deg off the hero line\n", .{ HP_MAX * PANIC_AT + 1.0, mathx.degrees(std.math.acos(mathx.clampF(aim.x * to.x + aim.z * to.z, -1, 1))) });

    try std.testing.expect(f.hopReach > f.bodyR());
}

test "THE LANDING REBOUNDS PAST REST AND SETTLES — the overshoot law on the squash" {
    var f = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    var lo: f32 = 99;
    var hi: f32 = 0;
    var k: f32 = 0;
    while (k <= 1.0) : (k += 0.02) {
        f.resolveLand(k);
        lo = mathx.minF(lo, f.sy);
        hi = mathx.maxF(hi, f.sy);
    }
    f.resolveLand(1.0);
    std.debug.print("\n  toad landing: squash bottoms at {d:.2}, rebounds to {d:.2}, ends at {d:.2}\n", .{ lo, hi, f.sy });
    try std.testing.expect(lo < 0.80);
    try std.testing.expect(hi > 1.02);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), f.sy, 0.01);
}

test "a held toad never leaves the earth, and pounces again the moment it is let go" {
    var f = Frog.spawn(mathx.zero3, 0, 1, 0.4);
    f.root.grab();
    var t: f32 = 0;
    while (t < combat.ROOT_HOLD * 0.9) : (t += 1.0 / 60.0) {
        _ = f.update(1.0 / 60.0, v3(0, 0, LUNGE_R - 0.5), 500.0, .{});
        try std.testing.expect(!f.airborne());
        try std.testing.expect(f.lift <= 0.0001);
    }
    f.root.release();
    var left = false;
    t = 0;
    while (t < 3.0) : (t += 1.0 / 60.0) {
        _ = f.update(1.0 / 60.0, v3(0, 0, LUNGE_R - 0.5), 500.0, .{});
        if (f.airborne()) left = true;
    }
    try std.testing.expect(left);
}

test "range thresholds are ordered and inside senses" {
    try std.testing.expect(BITE_R < LUNGE_R and LUNGE_R < AGGRO_R);
    try std.testing.expect(KEEP_OFF < BITE_R);
}

test "lunge impact catches the front zone, not the sides or behind" {
    var front = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    front.tryImpact(v3(0, 0, 1.0), LUNGE_HIT);
    try std.testing.expect(front.heroHit != null);

    var behind = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    behind.tryImpact(v3(0, 0, -1.0), LUNGE_HIT);
    try std.testing.expect(behind.heroHit == null);

    var beside = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    beside.tryImpact(v3(1.0, 0, 0), LUNGE_HIT);
    try std.testing.expect(beside.heroHit == null);

    var onTop = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    onTop.tryImpact(v3(0.1, 0, 0), LUNGE_HIT);
    try std.testing.expect(onTop.heroHit != null);

    var far = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    far.tryImpact(v3(0, 0, 99), LUNGE_HIT);
    try std.testing.expect(far.heroHit == null);
}

test "AN ARROW AGGROS IT FROM OUTSIDE ITS OWN SENSES, and it comes for him" {
    var f = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    const hero = mathx.ground(0, AGGRO_R + 30);
    var k: u32 = 0;
    while (k < 120) : (k += 1) _ = f.update(1.0 / 60.0, hero, 200, .{});
    try std.testing.expect(!f.leash.roused());
    try std.testing.expect(mathx.distXZ(f.pos, hero) > AGGRO_R);
    try std.testing.expect(foe.sensedDist(&f.leash, mathx.distXZ(f.pos, hero), AGGRO_R) > AGGRO_R);

    const shaftAt = f.centerWorld();
    const blade = foe.Blade{
        .active = true,
        .pierce = true,
        .r = 0.4,
        .a = mathx.addV(shaftAt, mathx.v3(0, 0, 2)),
        .b = mathx.addV(shaftAt, mathx.v3(0, 0, -0.2)),
        .a0 = mathx.addV(shaftAt, mathx.v3(0, 0, 2)),
        .b0 = mathx.addV(shaftAt, mathx.v3(0, 0, -0.2)),
        .hit = .{ .dmg = 5, .poise = 1 },
    };
    const before = f.hits;
    f.tryHit(blade);
    try std.testing.expect(f.hits > before);
    try std.testing.expect(f.leash.roused());
    try std.testing.expect(foe.sensedDist(&f.leash, mathx.distXZ(f.pos, hero), AGGRO_R) <= AGGRO_R);
    try std.testing.expect(@abs(mathx.wrapPi(f.facing - mathx.headingXZ(mathx.v3(0, 0, 1)))) < 0.2);
    const startD = mathx.distXZ(f.pos, hero);
    k = 0;
    while (k < 240) : (k += 1) _ = f.update(1.0 / 60.0, hero, 200, .{});
    try std.testing.expect(f.leash.roused());
    try std.testing.expect(mathx.distXZ(f.pos, hero) < startD - 5.0);
}

test "a hop's flight parabola starts and ends on the ground and peaks at the apex" {
    var f = Frog.spawn(mathx.ground(0, 0), 0, 1.0, 0.0);
    f.hopApex = HOP_APEX;
    f.resolveFlight(0.0);
    try std.testing.expectApproxEqAbs(@as(f32, 0), f.lift, 1e-5);
    f.resolveFlight(1.0);
    try std.testing.expectApproxEqAbs(@as(f32, 0), f.lift, 1e-5);
    f.resolveFlight(0.5);
    try std.testing.expectApproxEqAbs(HOP_APEX, f.lift, 1e-5);
}

test "NO ATTACK COMES OUT OF NOWHERE: the gape and the coil are both real tells" {
    try std.testing.expect(CHOMP_GAPE >= foe.TELL_MIN);
    try std.testing.expect(LUNGE_COIL >= foe.TELL_MIN);
    try std.testing.expect(LUNGE_COIL > CHOMP_GAPE);
}

test "THE WOUND OPENS: five frames on, the blood is a spray across the throw and not one blob" {
    var pool = [_]Particle{.{}} ** FX_MAX;
    const at = v3(0, 0.55, 0);
    const dir = v3(1, 0, 0);
    for ([_]struct { name: []const u8, n: i32, spd: f32 }{
        .{ .name = "light", .n = BLOOD_LIGHT, .spd = BLOOD_SPD_LIGHT },
        .{ .name = "heavy", .n = BLOOD_HEAVY, .spd = BLOOD_SPD_HEAVY },
    }) |b| {
        const m = foe.measureSpray(&pool, BLOOD_SPRAY, at, dir, b.n, b.spd, 1.0, 0xB10D, 5.0 / 60.0, 0);
        std.debug.print("\n  toad {s}: {d} motes, opens {d:.2} m across the throw, reaches {d:.2} m, {d} stains, all down by {d:.2} s\n", .{ b.name, m.motes, m.open, m.reach, m.splats, m.sink });
        try std.testing.expect(m.open > 0.38);
        try std.testing.expect(m.splats * 2 >= m.motes);
    }
}

test "toad chomp: the closing jaws bill once, on contact, across frame rates and scales" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1.0, 1.8 }) |scale| {
            var f = Frog.spawn(mathx.zero3, 0, scale, 0.0);
            const reach = foe.hurtReach(BITE_EDGE_Z + BITE_PAD - 0.02, f.scale);
            const hero = v3(0, 0, reach - 0.03);
            f.startChomp();
            var hits: usize = 0;
            var clock: f32 = 0;
            var contact: f32 = 0;
            while (clock < CHOMP_GAPE + CHOMP_SNAP + CHOMP_RECOVER - 1.0 / hz) : (clock += 1.0 / hz) {
                if (f.update(1.0 / hz, hero, 200, .{}) != null) {
                    hits += 1;
                    contact = f.t;
                    try std.testing.expect(f.t > CHOMP_GAPE);
                    try std.testing.expect(f.jaw <= CHOMP_CONTACT_JAW);
                    try std.testing.expect(f.jaw >= 0);
                }
            }
            std.debug.print("\n  toad chomp {d:.0} Hz x{d:.1}: {d} hits at {d:.3}s, reach {d:.3}m\n", .{ hz, scale, hits, contact, reach });
            try std.testing.expectEqual(@as(usize, 1), hits);
        }
    }
}

test "toad chomp: a dodge behind, beside, above or past the mouth is safe" {
    for ([_]rl.Vector3{ v3(0, 0, -1.1), v3(1.1, 0, 0), v3(0, 2.0, 1.0), v3(0, 0, 2.0) }) |escape| {
        var f = Frog.spawn(mathx.zero3, 0, 1, 0);
        f.startChomp();
        var clock: f32 = 0;
        while (clock < CHOMP_GAPE + CHOMP_SNAP + CHOMP_RECOVER) : (clock += 1.0 / 60.0) {
            const at = if (f.t + 1.0 / 60.0 < CHOMP_GAPE) v3(0, 0, 1.0) else escape;
            try std.testing.expect(f.update(1.0 / 60.0, at, 200, .{}) == null);
        }
        try std.testing.expectApproxEqAbs(@as(f32, 0), f.facing, 1e-5);
    }
}

test "toad posture: an interrupted gape stays continuous, and torso lean leaves the legs planted" {
    var f = Frog.spawn(mathx.zero3, 0, 1, 0);
    f.startChomp();
    for (0..22) |_| _ = f.update(1.0 / 60.0, v3(0, 0, 1), 200, .{});
    const jaw = f.jaw;
    const before = f.lockPoint();
    f.stagger(true);
    _ = f.update(0.001, v3(0, 0, 1), 200, .{});
    try std.testing.expect(@abs(f.jaw - jaw) < 1.0);
    try std.testing.expect(mathx.lenV(mathx.subV(f.lockPoint(), before)) < 0.01);
    f.pitch = -30;
    f.pose();
    const foot = foe.markOn(f.xf[HIND + 1], v3(0, -HIND_LEN.lower, 0));
    f.pitch = 20;
    f.pose();
    const after = foe.markOn(f.xf[HIND + 1], v3(0, -HIND_LEN.lower, 0));
    try std.testing.expect(mathx.lenV(mathx.subV(foot, after)) < 1e-5);
}
test "toad lunge: the landing hits its body-length zone and leaves distant ground safe" {
    var f = Frog.spawn(mathx.zero3, 0, 1, 0);
    f.tryImpact(v3(0, 0, 2.0), LUNGE_HIT);
    try std.testing.expect(f.heroHit == null);
    for ([_]f32{ 30, 60, 144 }) |hz| {
        for ([_]f32{ 0.5, 1.0, 1.8 }) |scale| {
            f = Frog.spawn(mathx.zero3, 0, scale, 0);
            const hero = v3(0, 0, 4.5);
            f.decide(hero, 200);
            var hits: usize = 0;
            var clock: f32 = 0;
            while (clock < LUNGE_COIL + LUNGE_FLIGHT + LUNGE_LAND + 0.1) : (clock += 1.0 / hz) {
                if (f.update(1.0 / hz, hero, 200, .{}) != null) {
                    hits += 1;
                    try std.testing.expect(f.lift == 0);
                }
            }
            std.debug.print("\n  toad lunge {d:.0} Hz x{d:.1}: {d} hits, landing {d:.3}m from quarry\n", .{ hz, scale, hits, mathx.distXZ(f.pos, hero) });
            try std.testing.expectEqual(@as(usize, 1), hits);
            try std.testing.expectApproxEqAbs(f.keepOff(), mathx.distXZ(f.pos, hero), 0.0001);
        }
    }
}

test "A ROOT CAST INTO THE LUNGE'S COIL REFUSES THE LEAP — re-asked at the launch, never carried off the spot" {
    const dt: f32 = 1.0 / 60.0;
    var f = Frog.spawn(mathx.zero3, 0, 1.0, 0.3);
    f.startHop(mathx.ground(0, 4.0), 400.0, true);
    var t: f32 = 0;
    while (t < LUNGE_COIL + LUNGE_FLIGHT + 0.2) : (t += dt) {
        if (f.state == .lunge and f.t > LUNGE_COIL * 0.5) f.root.grab();
        _ = f.update(dt, mathx.ground(0, 5.0), 400.0, .{});
        try std.testing.expect(!f.airborne());
    }
    try std.testing.expect(mathx.lenXZ(f.pos) < 0.05);
}
