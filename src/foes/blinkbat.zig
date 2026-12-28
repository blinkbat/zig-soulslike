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


pub const H: f32 = 2.35;
const HIP_HALF = heromod.HIP_HALF * 0.86;
const SHOULDER_HALF = heromod.SHOULDER_HALF * 1.26;

/// THE ARMS ARE THE WINGS: the hero's own 18-bone scaffold.
const UPPER_LEN: f32 = 0.255;
const FORE_LEN: f32 = 0.395;

const N = heromod.N + 3;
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
/// Bone 17 is the hero's held-weapon slot. This thing carries nothing — `Model.draw` skips it.
const HELD = heromod.HELD;

const JAW = heromod.N + 0;
const EARL = heromod.N + 1;
const EARR = heromod.N + 2;

const PARENT = heromod.PARENT ++ [_]i32{ SKULL, SKULL, SKULL };

comptime {
    std.debug.assert(PARENT.len == N);
    std.debug.assert(FORE_LEN > UPPER_LEN);
}

fn restPose() [N]rl.Vector3 {
    var r: [N]rl.Vector3 = undefined;
    const base = heromod.restHumanoid(HIP_HALF, SHOULDER_HALF, H);
    for (base, 0..) |p, i| r[i] = p;
    r[ELL] = v3(base[SHL].x, base[SHL].y - UPPER_LEN * H, 0);
    r[WRL] = v3(base[SHL].x, r[ELL].y - FORE_LEN * H, 0);
    r[ELR] = v3(base[SHR].x, base[SHR].y - UPPER_LEN * H, 0);
    r[WRR] = v3(base[SHR].x, r[ELR].y - FORE_LEN * H, 0);
    r[HELD] = r[WRR];
    const sk = base[SKULL];
    r[JAW] = v3(0, sk.y - 0.030 * H, sk.z + 0.052 * H);
    r[EARL] = v3(0.046 * H, sk.y + 0.040 * H, -0.012 * H);
    r[EARR] = v3(-0.046 * H, sk.y + 0.040 * H, -0.012 * H);
    return r;
}

const REST = restPose();

fn setLocal(wx: *[N]rl.Matrix, i: usize, rest: [N]rl.Vector3, animRot: rl.Matrix) void {
    heromod.setJoint(wx, &rest, i, @intCast(PARENT[i]), animRot);
}

pub var AGGRO_R: f32 = 18.0;
const HOME_R: f32 = 3.0;

const HOVER_BITE: f32 = 1.02;
const HOVER_IDLE: f32 = 2.05;
const HOVER_WAIT: f32 = 2.60;
const HOVER_RATE: f32 = 5.4;

comptime {
    std.debug.assert(HOVER_WAIT < 3.2);
    std.debug.assert(HOVER_BITE < HOVER_IDLE and HOVER_IDLE < HOVER_WAIT);
}

const BLINK_OUT: f32 = 0.20;
const BLINK_IN: f32 = 0.30;
/// **THE BLINK IS RARE, AND THAT IS WHAT MAKES IT THE MOVE.** At 2.40 it vanished after every single pass.
const BLINK_CD: f32 = 5.60;
/// Where it puts itself down for a pass, and where it withdraws to. **BOTH ARE MEASURED FROM THE QUARRY'S HIDE**
const BLINK_NEAR: f32 = 1.62;
const BLINK_FAR: f32 = 6.40;
const BLINK_ARC_MIN: f32 = 88.0;
const BLINK_ARC_MAX: f32 = 168.0;

const BITE_WIND: f32 = 0.44;
const BITE_STRIKE: f32 = 0.13;
const BITE_IMPACT_K: f32 = foe.MELEE_IMPACT_K;
const BITE_RECOVER: f32 = 0.46;
const BITE_R: f32 = 2.05;
const BITE_FRONT_DOT: f32 = 0.34;

const RETREAT_CHANCE: f32 = 0.62;
const RETREAT_SPEED: f32 = DRIFT_SPEED * 1.7;
const RETREAT_MAX: f32 = 1.70;
const RETREAT_R: f32 = BLINK_FAR * 0.82;

/// Its own name so the roost can be retuned off the horizon.
const ROOST_NIGHT: f32 = foe.NIGHTFALL;
/// Hung by its feet the anatomy is upside down, so the hover is RE-SOLVED to put the body back in the band it bites from — a roost nobody can strike cannot wake the rest.
const ROOST_HOVER: f32 = HOVER_BITE + TOP_F * H - 2.0 * REST[ROOT].y;
/// Seconds^-1 of the fold and the barrel-roll back upright — the 180 degrees are lerped, so waking IS the roll.
const ROOST_FURL: f32 = 2.6;
const ROOST_CALL_R: f32 = 9.0;
const ROOST_R: f32 = HOME_R;

comptime {
    std.debug.assert(ROOST_HOVER > 0.2);
}

const WAIT_MIN: f32 = 0.55;
const WAIT_MAX: f32 = 1.15;

const FEED_DUR: f32 = 1.50;
const DRAIN_SHARE: f32 = 0.90;
const FEED_BLINK_LOCK: f32 = 0.85;

const HP_MAX: f32 = 138;
const POISE_MAX: f32 = 13;
const STANCE_MAX: f32 = 30;
const RESISTS = combat.resists(.{ .fire = -55, .cold = 20, .lightning = -15, .chaos = 15 });
pub var SOULS: u32 = 265;

const BITE_BLEED: f32 = combat.ailBank(.bleed).max / 5.0;

pub var BITE_HIT = combat.Hit{
    .dmg = 22,
    .poise = 13,
    .stance = 15,
    .dose = combat.Doses.one(.bleed, BITE_BLEED),
};

const SHOVE = foe.Push{ .light = 0.80, .heavy = 1.75 };
const TURN_RATE: f32 = 2.6;
const DRIFT_SPEED: f32 = 1.35;
const ACCEL: f32 = 5.0;
const SHOVE_DECAY: f32 = 7.0;

const DEATH_DUR: f32 = 1.05;
const DISS_DUR: f32 = 1.00;

const BODY_R: f32 = 0.52;
const HURT_R: f32 = 0.86;
const CENTER_F: f32 = 0.40;
const TOP_F: f32 = 0.96;

const WING_HZ_HOVER: f32 = 3.4;
const WING_HZ_BEAT: f32 = 7.2;

comptime {
    std.debug.assert(BITE_WIND > foe.TELL_MIN);
    std.debug.assert(BLINK_FAR > BITE_R + 2.0);
    std.debug.assert(BLINK_NEAR + foe.HERO_R < BITE_R);
    std.debug.assert(BLINK_OUT + BLINK_IN + BITE_WIND + BITE_STRIKE + BITE_RECOVER > FEED_DUR);
}

// Screen goes as albedo^(1/2.2) through a x1.72 key: at (46, 34, 40) the lit torso SAMPLED 135,108,102 against a
// field of 99,102,64. Wanted ~85 on screen, i.e. (85/135)^2.2 = 0.36 of the albedo.
const HIDE = rgba(13, 11, 17, 255);
const HIDE_DK = rgba(8, 7, 11, 255);
const MEMBRANE = rgba(26, 14, 16, 255);
const MEMBRANE_DK = rgba(17, 9, 11, 255);
const SNOUT = rgba(30, 19, 19, 255);
const FANG = rgba(138, 132, 118, 255);
const CLAW = rgba(96, 90, 82, 255);
const EYE = rgba(228, 74, 62, 255);
const EYE_SOCKET = v3(0.032 * H, 0.015 * H, 0.051 * H);
const MOTE = rgba(150, 92, 128, 255);
const RIFT = rgba(126, 78, 150, 255);

const DISSOLVE = foe.Dissolve{ .rate = 48.0, .spread = 0.95, .rise = 0.82, .flake = MEMBRANE_DK };
const CHIP_SPRAY = foe.Spray{
    .fanLo = 0.20,
    .fanHi = 0.95,
    .upLo = 0.10,
    .upHi = 0.80,
    .lifeLo = 0.24,
    .lifeHi = 0.52,
    .rLo = 0.022,
    .rHi = 0.050,
    .r1 = 0.014,
    .col = MEMBRANE,
    .col1 = MEMBRANE_DK,
    .grav = 5.0,
};
const CHIP_LIGHT: i32 = 9;
const CHIP_HEAVY: i32 = 18;
const CHIP_DEATH: i32 = 26;
const PARRY_CHIPS: i32 = 9;
const RIFT_MOTES: i32 = 16;
const DRINK_RATE: f32 = 26.0;
const DRINK_LIFE_HI: f32 = 0.46;
const PARTS: usize = 96;
comptime {
    std.debug.assert(@as(f32, PARTS) >= DRINK_RATE * DRINK_LIFE_HI +
        @as(f32, @floatFromInt(RIFT_MOTES + CHIP_HEAVY + CHIP_DEATH + PARRY_CHIPS + foe.WOUND_PARTS)));
}

const State = enum { roost, hang, wait, retreat, blinkout, blinkin, wind, strike, recover, feed, repelled, stunlight, stunheavy, dead };

const Choice = enum { blink, retreat, bite, drift, hold, rest };

fn classify(sensed: f32, homeGap: f32, scale: f32, blinkReady: bool, rooted: bool, spent: bool, runs: bool) Choice {
    if (sensed > AGGRO_R) return if (homeGap > HOME_R) .hold else .rest;
    // **IT DOES NOT TAKE TWO BITES FROM ONE SPOT.** Measured before this existed: 20 s stood in its face was 6
    if (spent and !rooted) return if (blinkReady and !runs) .blink else .retreat;
    // edge against a centre-to-centre bill, the bite was handed out to 2.93 m and landed to 2.60.
    if (sensed <= foe.hurtReach(BITE_R, scale)) return .bite;
    if (!blinkReady or rooted) return .drift;
    return .blink;
}


pub const Model = struct {
    bone: [N]rl.Mesh,
    web: [2]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        return .{ .bone = buildBones(), .web = .{ webMesh(false), webMesh(true) }, .mat = gfx.material(shader, "blinkbat") };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, b: *const Bat) void {
        if (b.thin >= 0.999) return;
        for (0..N) |i| {
            if (i == HELD) continue;
            rl.drawMesh(self.bone[i], self.mat, b.xf[i]);
        }
        for (b.webs) |wing| {
            for (wing, 0..) |panel, i| rl.drawMesh(self.web[@intFromBool(i == 2)], self.mat, panel);
        }
    }
};

pub const Bat = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    post: foe.Post = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    threat: foe.Threat = .{},
    sky: foe.Sky = .{},
    /// TRUE FOR THE FRAME THE BODY WAS SET RATHER THAN STEPPED. `game.gateChill` bills a frame's travel, and a blink is not travel: chilled, the arrival was dragged back to 0.55 of the way to a flank it had already solved.
    warp: bool = false,

    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,

    state: State = .hang,
    t: f32 = 0,
    elapsed: f32 = 0,
    blinkCd: f32 = 0,
    waitFor: f32 = 0,
    speed: f32 = 0,

    hover: f32 = HOVER_IDLE,
    hoverTo: f32 = HOVER_IDLE,
    /// 0 solid, 1 gone. The blink's own fade, and what `Model.draw` reads.
    thin: f32 = 0,
    /// 0 on the wing, 1 hung up and wrapped.
    roostK: f32 = 0,
    /// TRUE FOR THE FRAME A HANGING ONE WAS STRUCK — the group turns it into a call over `ROOST_CALL_R`.
    startled: bool = false,
    blinkTo: rl.Vector3 = mathx.zero3,
    blinkNear: bool = false,
    arcSign: f32 = 1,
    spent: bool = false,
    wantRun: bool = false,
    wingPhase: f32 = 0,
    jawOpen: f32 = 0,

    drinkLeft: f32 = 0,
    /// 0 empty, 1 gorged. Cosmetic only — the belly fills and the eyes come up.
    gorge: f32 = 0,
    bit: bool = false,
    drank: bool = false,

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
    biteDip: f32 = 0,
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
    webs: [2][3]rl.Matrix = undefined,
    rest: [N]rl.Vector3 = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Bat {
        var b = Bat{ .pos = home, .home = home, .facing = faceYaw, .scale = scale, .seed = seed };
        b.rest = REST;
        b.fxRng = foe.fxStream(seed, 51217.0, 0xBA7);
        b.aiRng = foe.fxStream(seed, 27361.0, 17);
        b.blinkCd = seed * BLINK_CD;
        b.arcSign = if (seed < 0.5) 1 else -1;
        b.wingPhase = seed;
        b.pose();
        return b;
    }

    fn lift(self: *const Bat) f32 {
        return (self.hover - 0.55 * H * self.biteDip) * self.scale;
    }
    pub fn centerWorld(self: *const Bat) rl.Vector3 {
        return foe.bodyPoint(self.pos, CENTER_F * H, self.scale, self.lift());
    }
    pub fn lockPoint(self: *const Bat) rl.Vector3 {
        return foe.markOn(self.xf[CHEST], v3(0, 0, 0));
    }
    pub fn topWorld(self: *const Bat) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * H, self.scale, self.lift());
    }
    pub fn hurtRadius(self: *const Bat) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Bat) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Bat) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Bat) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Bat) bool {
        return foe.inStun(self) or self.state == .repelled or self.state == .dead;
    }
    pub fn warped(self: *const Bat) bool {
        return self.warp;
    }
    pub fn airborne(self: *const Bat) bool {
        return !self.gone;
    }
    pub fn flashFrac(self: *const Bat) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn kind(_: *const Bat) wf.FoeKind {
        return .blinkbat;
    }

    pub fn hidden(self: *const Bat) bool {
        return self.thin >= 0.5;
    }

    pub fn feeding(self: *const Bat) bool {
        return self.state == .feed;
    }

    /// HUNG UP UNTIL DARK — `foe.dozing`'s rules, so a struck roost is a fight whatever the hour.
    pub fn dozing(self: *const Bat) bool {
        return foe.dozing(self, ROOST_NIGHT);
    }

    pub fn roosting(self: *const Bat) bool {
        return self.state == .roost;
    }

    pub fn update(self: *Bat, dt: f32, quarry: rl.Vector3, bounds: f32, blade: foe.Blade) ?combat.Hit {
        self.warp = false;
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return null;
        }
        self.heroHit = null;
        self.parried = false;
        self.deflect.tick(dt);
        self.bit = false;
        self.drank = false;
        self.startled = false;
        self.justDied = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer if (!self.warp) grip.hold(&self.pos);
        self.vit.tick(dt);
        self.elapsed += dt;
        self.t += dt;
        self.blinkCd = mathx.maxF(0, self.blinkCd - dt);
        foe.tickBody(self, dt, quarry, bounds, AGGRO_R, SHOVE_DECAY);

        switch (self.state) {
            .dead => {
                self.speed = 0;
                self.hoverTo = 0;
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
            .stunlight, .stunheavy => {
                self.hoverTo = HOVER_BITE * 0.72;
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                if (foe.stunOver(self, self.state == .stunheavy)) self.enter(.hang);
            },
            .repelled => {
                self.hoverTo = HOVER_IDLE;
                self.speed = approach(self.speed, 0, ACCEL * 2.4 * dt);
                self.driftAway(quarry, dt, bounds, DRIFT_SPEED * 0.9);
                if (self.t >= BITE_WIND) self.enter(.hang);
            },
            .blinkout => {
                self.thin = mathx.clampF(self.t / BLINK_OUT, 0, 1);
                self.hoverTo = HOVER_IDLE;
                if (self.t >= BLINK_OUT) {
                    // A TELEPORT IS A JUMP: a root closed in the fade keeps it where it stood, and it comes back in there.
                    const free = foe.canLeap(&self.root);
                    if (free) {
                        self.pos.x = self.blinkTo.x;
                        self.pos.z = self.blinkTo.z;
                        self.warp = true;
                        mathx.holdXZ(&self.pos, bounds);
                    }
                    self.faceNow(quarry);
                    self.enter(.blinkin);
                    if (free) self.rift();
                }
            },
            .blinkin => {
                self.thin = 1.0 - mathx.clampF(self.t / BLINK_IN, 0, 1);
                self.hoverTo = if (self.wantsPass()) HOVER_BITE else HOVER_WAIT;
                self.faceToward(quarry, dt);
                if (self.t >= BLINK_IN) {
                    self.thin = 0;
                    if (self.wantsPass()) {
                        self.enter(.wind);
                        sfx.world(.shade_gather, self.pos);
                    } else {
                        self.waitFor = self.aiRng.range(WAIT_MIN, WAIT_MAX);
                        self.enter(.wait);
                    }
                }
            },
            .retreat => {
                self.hoverTo = HOVER_WAIT;
                self.faceToward(quarry, dt);
                self.speed = approach(self.speed, RETREAT_SPEED, ACCEL * dt);
                self.driftAway(quarry, dt, bounds, self.speed);
                if (self.t >= RETREAT_MAX or mathx.distXZ(self.pos, quarry) >= RETREAT_R) {
                    self.spent = false;
                    self.waitFor = self.aiRng.range(WAIT_MIN, WAIT_MAX);
                    self.enter(.wait);
                }
            },
            .wait => {
                self.hoverTo = HOVER_WAIT;
                self.speed = approach(self.speed, 0, ACCEL * dt);
                self.faceToward(quarry, dt);
                if (self.t >= self.waitFor) self.enter(.hang);
            },
            .wind => {
                self.hoverTo = HOVER_BITE;
                self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                self.faceToward(quarry, dt);
                self.jawOpen = mathx.smoothstep(0, BITE_WIND, self.t);
                if (self.t >= BITE_WIND) {
                    self.heroLatch = false;
                    self.enter(.strike);
                    sfx.world(.leech_stab, self.pos);
                }
            },
            .strike => {
                self.hoverTo = HOVER_BITE;
                self.jawOpen = 1.0 - foe.swingCurve(mathx.clampF(self.t / BITE_STRIKE, 0, 1));

                if (self.t >= BITE_STRIKE) self.enter(.recover);
            },
            .recover => {
                self.hoverTo = HOVER_IDLE;
                self.speed = approach(self.speed, 0, ACCEL * dt);
                if (self.t >= BITE_RECOVER) {
                    self.markSpent();
                    self.enter(.hang);
                }
            },
            .feed => {
                self.hoverTo = HOVER_BITE;
                self.speed = 0;
                const sip = mathx.minF(self.drinkLeft, (DRAIN_SHARE * BITE_HIT.dmg / FEED_DUR) * dt);
                if (sip > 0) {
                    _ = self.vit.heal(sip);
                    self.drinkLeft -= sip;
                    self.gorge = mathx.minF(1.0, self.gorge + dt / FEED_DUR);
                }
                self.emitDrink(dt);
                if (self.t >= FEED_DUR or self.drinkLeft <= 0) {
                    self.markSpent();
                    self.enter(.hang);
                }
            },
            .roost => {
                self.hoverTo = ROOST_HOVER;
                self.speed = approach(self.speed, 0, ACCEL * dt);
                self.jawOpen = 0;
                if (!self.dozing()) {
                    self.enter(.hang);
                    sfx.world(.leech_wing, self.pos);
                }
            },
            .hang => {
                const sensed = if (self.dozing()) mathx.LONG_AGO else foe.senseHero(&self.leash, self.pos, quarry, AGGRO_R);
                const homeGap = mathx.distXZ(self.pos, foe.homeFor(self));
                self.hoverTo = HOVER_IDLE;
                if (self.dozing() and homeGap <= ROOST_R) {
                    self.speed = approach(self.speed, 0, ACCEL * dt);
                    self.enter(.roost);
                } else switch (classify(sensed, homeGap, self.scale, self.blinkCd <= 0, !foe.canLeap(&self.root), self.spent, self.wantRun)) {
                    .rest => {
                        if (foe.postWant(self, dt, sensed, AGGRO_R)) |go| {
                            self.faceToward(go, dt);
                            self.speed = approach(self.speed, DRIFT_SPEED, ACCEL * dt);
                            self.travel(dt, bounds);
                        } else {
                            self.speed = approach(self.speed, 0, ACCEL * dt);
                            if (sensed <= AGGRO_R) self.faceToward(quarry, dt);
                        }
                    },
                    .hold => {
                        self.faceToward(foe.tetherFor(self), dt);
                        self.speed = approach(self.speed, DRIFT_SPEED, ACCEL * dt);
                        self.travel(dt, bounds);
                    },
                    .drift => {
                        self.faceToward(quarry, dt);
                        self.speed = approach(self.speed, DRIFT_SPEED, ACCEL * dt);
                        self.travel(dt, bounds);
                    },
                    .bite => {
                        self.speed = approach(self.speed, 0, ACCEL * 2.0 * dt);
                        self.enter(.wind);
                        sfx.world(.shade_gather, self.pos);
                    },
                    .retreat => self.enter(.retreat),
                    .blink => self.enterBlink(quarry),
                }
            },
        }

        self.hover = approach(self.hover, self.hoverTo, HOVER_RATE * dt);
        // Seated on the first frame, or a level loaded in daylight watches every bat right itself and fold back up.
        const furled: f32 = if (self.state == .roost) 1 else 0;
        self.roostK = if (self.elapsed <= dt) furled else approach(self.roostK, furled, ROOST_FURL * dt);
        const beating = self.state == .blinkin or self.state == .wind or self.speed > 0.1;
        self.wingPhase += dt * (if (beating) WING_HZ_BEAT else WING_HZ_HOVER);
        self.wingPhase -= @floor(self.wingPhase);
        if (self.state != .wind and self.state != .strike) self.jawOpen = approach(self.jawOpen, 0, 5.0 * dt);
        self.motion.tick(self.strokeTarget(), self.stunAmount(), dt);
        self.biteDip = approach(self.biteDip, if (self.state == .feed) 1 else self.motion.drive, 8.0 * dt);
        self.pose();
        const at = BITE_STRIKE * BITE_IMPACT_K;
        const until: ?f32 = switch (self.state) {
            .wind => BITE_WIND - self.t + at,
            .strike => at - self.t,
            else => null,
        };
        if (foe.catchMelee(self, foe.hurtReach(BITE_R, self.scale), BITE_FRONT_DOT, until)) {
            self.chips(foe.markOn(self.xf[JAW], mathx.zero3), mathx.dirXZ(self.pos, self.parry.at), PARRY_CHIPS, 2.4);
        } else if (self.state == .strike and self.t >= at) {
            self.tryBite(quarry);
        }
        self.tryHit(blade);
        return self.heroHit;
    }

    fn wantsPass(self: *const Bat) bool {
        return self.blinkNear;
    }

    fn travel(self: *Bat, dt: f32, bounds: f32) void {
        const step = self.speed * dt;
        mathx.stepXZ(&self.pos, mathx.headingDir(self.facing), step, bounds);
    }

    fn driftAway(self: *Bat, quarry: rl.Vector3, dt: f32, bounds: f32, speed: f32) void {
        const away = mathx.dirXZ(quarry, self.pos);
        if (mathx.lenXZ(away) < 1e-4) return;
        mathx.stepXZ(&self.pos, mathx.normV(away), speed * dt, bounds);
    }

    fn markSpent(self: *Bat) void {
        self.spent = true;
        self.wantRun = self.aiRng.float() < RETREAT_CHANCE;
    }

    fn faceToward(self: *Bat, target: rl.Vector3, dt: f32) void {
        foe.faceToward(self.pos, &self.facing, target, TURN_RATE, dt);
    }
    fn faceNow(self: *Bat, target: rl.Vector3) void {
        const d = mathx.dirXZ(self.pos, target);
        if (mathx.lenXZ(d) > 1e-4) self.facing = mathx.headingXZ(d);
    }

    fn tryBite(self: *Bat, quarry: rl.Vector3) void {
        if (!foe.billFront(self, quarry, foe.hurtReach(BITE_R, self.scale), BITE_FRONT_DOT, BITE_HIT)) return;
        self.bit = true;
    }

    pub fn fedOn(self: *Bat, landed: bool) void {
        if (self.state == .dead or self.staggered()) return;
        if (!landed) {
            self.enter(.repelled);
            self.blinkCd = mathx.maxF(self.blinkCd, FEED_BLINK_LOCK);
            sfx.world(.foe_guarded, self.pos);
            return;
        }
        self.drinkLeft = DRAIN_SHARE * BITE_HIT.dmg;
        self.drank = true;
        self.blinkCd = mathx.maxF(self.blinkCd, FEED_DUR + FEED_BLINK_LOCK);
        self.enter(.feed);
        sfx.world(.leech_drink, self.pos);
    }

    pub fn tryHit(self: *Bat, blade: foe.Blade) void {
        foe.idleLatch(self, blade);
        if (self.state == .dead or self.hidden()) return;
        const hung = self.roosting();
        const s = foe.reached(self, blade) orelse return;
        self.startled = hung;
        const heavy = foe.wounded(self, s, blade, SHOVE);
        self.chips(s.contact, s.dir, if (heavy) CHIP_HEAVY else CHIP_LIGHT, if (heavy) 3.0 else 2.1);
        sfx.world(.leech_hurt, self.pos);
        switch (s.reaction) {
            .death => {
                self.chips(s.contact, s.dir, CHIP_DEATH, 3.4);
                self.enterDeath();
            },
            .heavy => self.enterStun(.stunheavy),
            .light => self.enterStun(.stunlight),
            .none => {},
        }
    }

    fn chips(self: *Bat, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32) void {
        foe.ownSpray(self, at, dir, n, spd, self.scale, CHIP_SPRAY);
    }

    fn enter(self: *Bat, s: State) void {
        self.state = s;
        self.t = 0;
    }

    fn enterStun(self: *Bat, s: State) void {
        self.heroLatch = false;
        self.drinkLeft = 0;
        self.thin = 0;
        self.spent = false;
        self.wantRun = false;
        self.enter(s);
    }

    fn enterDeath(self: *Bat) void {
        if (self.state == .dead) return;
        self.heroLatch = false;
        self.drinkLeft = 0;
        self.thin = 0;
        self.enter(.dead);
        self.justDied = true;
        sfx.world(.leech_die, self.pos);
    }

    pub fn stagger(self: *Bat, heavy: bool) void {
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }

    fn enterBlink(self: *Bat, quarry: rl.Vector3) void {
        const near = self.aiRng.float() < 0.72;
        // The pass lands inside the bite it throws next, and that bite is billed at `hurtReach(BITE_R, scale)`: a flat 1.98 m fell outside it under x0.70.
        const outR = if (near) BLINK_NEAR * self.scale + foe.HERO_R else BLINK_FAR;
        const bear = mathx.headingXZ(mathx.dirXZ(quarry, self.pos));
        const swing = mathx.radians(lerpF(BLINK_ARC_MIN, BLINK_ARC_MAX, self.aiRng.float())) * self.arcSign;
        const dir = mathx.headingDir(bear + swing);
        self.blinkTo = v3(quarry.x + dir.x * outR, self.pos.y, quarry.z + dir.z * outR);
        self.blinkNear = near;
        self.spent = false;
        self.wantRun = false;
        self.blinkCd = BLINK_CD * self.aiRng.range(0.85, 1.25);
        if (self.aiRng.float() < 0.22) self.arcSign = -self.arcSign;
        self.enter(.blinkout);
        self.rift();
        sfx.world(.shade_blink, self.pos);
    }

    pub fn debugBite(self: *Bat) void {
        self.heroLatch = false;
        self.enter(.wind);
    }
    pub fn debugKill(self: *Bat) void {
        self.enterDeath();
    }
    pub fn stageGather(self: *Bat, u: f32) void {
        self.state = .wind;
        self.t = BITE_WIND * mathx.clampF(u, 0, 1);
        self.jawOpen = mathx.smoothstep(0, BITE_WIND, self.t);
        self.hover = HOVER_BITE;
        self.hoverTo = HOVER_BITE;
        self.biteDip = 0;
        self.motion.seat(self.strokeTarget(), 0);
        self.pose();
    }

    fn rift(self: *Bat) void {
        var i: i32 = 0;
        while (i < RIFT_MOTES) : (i += 1) {
            const a = self.fxRng.angle();
            const rr = self.fxRng.range(0.15, 0.62) * self.scale;
            const c = self.centerWorld();
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(c.x + mathx.cosf(a) * rr, c.y + self.fxRng.signed() * 0.45 * self.scale, c.z + mathx.sinf(a) * rr),
                .v = v3(mathx.cosf(a) * 0.9, self.fxRng.range(-0.3, 0.9), mathx.sinf(a) * 0.9),
                .life = self.fxRng.range(0.20, 0.42),
                .r0 = self.fxRng.range(0.05, 0.10),
                .r1 = 0.012,
                .col = RIFT,
                .col1 = MOTE,
                .grav = -0.5,
                .drag = 3.0,
            });
        }
    }

    fn emitDrink(self: *Bat, dt: f32) void {
        var owed = foe.emitDue(&self.fxAccum, dt, DRINK_RATE);
        while (owed > 0) : (owed -= 1) {
            const m = foe.markOn(self.xf[JAW], v3(0, -0.04 * H, 0.10 * H));
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = m,
                .v = v3(self.fxRng.signed() * 0.35, self.fxRng.range(-1.4, -0.2), self.fxRng.signed() * 0.35),
                .life = self.fxRng.range(0.22, DRINK_LIFE_HI),
                .r0 = self.fxRng.range(0.018, 0.038),
                .r1 = 0.010,
                .col = EYE,
                .col1 = MOTE,
                .grav = 7.0,
                .drag = 1.4,
            });
        }
    }

    pub fn draw(self: *const Bat, model: *const Model) void {
        model.draw(self);
    }

    pub fn drawFx(self: *const Bat) void {
        foe.drawParticles(&self.parts);
        if (self.gone or self.hidden()) return;
        const glow = (0.34 + 0.66 * self.gorge) * (1.0 - self.roostK);
        const r = (0.015 + 0.008 * self.gorge) * H * self.scale * (1.0 - self.fade);
        if (r <= 0) return;
        inline for (.{ 1.0, -1.0 }) |side| {
            const at = foe.markOn(self.xf[SKULL], v3(side * EYE_SOCKET.x, EYE_SOCKET.y, EYE_SOCKET.z + 0.011 * H));
            rl.drawSphereEx(at, r, 6, 6, mathx.withAlpha(EYE, mathx.u8f(235.0 * glow)));
        }
    }

    pub fn pose(self: *Bat) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const facingDeg = mathx.degrees(self.facing);
        const dead = self.state == .dead;
        const dk = foe.deathK(dead, self.t, DEATH_DUR, 0.62);
        const stun = self.motion.reaction;
        const hipY = self.rest[ROOT].y;

        const bite = self.motion.body;
        const feed = if (self.state == .feed) mathx.smoothstep(0, 0.18, self.t) else 0;
        const run = self.retreatAmt();
        const beat = mathx.sinf(self.wingPhase * std.math.tau);
        const furl = self.roostK;
        const wing = beat * (1.0 - dk) * (1.0 - furl);
        const recoil = mathx.sinf((self.wingPhase - 0.095) * std.math.tau);
        const bob = (0.045 * mathx.sinf((self.elapsed + self.seed) * 1.6) - 0.017 * recoil) * H * (1 - dk) * (1 - furl);

        const bodyPitch = 16.0 + 30.0 * bite + 46.0 * feed - 34.0 * stun - 30.0 * run + 74.0 * dk;
        const leanX = 0.28 * bodyPitch;
        const waist = bodyPitch - leanX;

        var wx: [N]rl.Matrix = undefined;
        wx[ROOT] = heromod.rootChain(fs, .{
            .roll = 24.0 * dk,
            .pitch = leanX * (1.0 - furl) + 180.0 * furl,
            .pelvY = hipY + bob,
        }, facingDeg, v3(self.pos.x, self.pos.y + self.lift(), self.pos.z));

        setLocal(&wx, SPINE, self.rest, rx(waist * 0.55));
        const deflect = self.deflect.spring.v;
        setLocal(&wx, CHEST, self.rest, mul(rx(waist * 0.45 - 18.0 * @abs(deflect)), ry(24.0 * deflect)));
        const neckPitch = -6.0 + 34.0 * bite + 48.0 * feed - 16.0 * stun + 22.0 * run;
        setLocal(&wx, NECK, self.rest, rx(neckPitch * 0.45));
        setLocal(&wx, SKULL, self.rest, mul3(rx(neckPitch * 0.55 - 20.0 * @abs(deflect)), ry(24.0 * deflect), rz(4.0 * mathx.sinf(self.elapsed * 0.7 + self.seed))));

        const gape = mathx.clampF(self.jawOpen + 0.09 * self.motion.load, 0, 1);
        setLocal(&wx, JAW, self.rest, rx((5 + 44 * gape + 24 * @abs(deflect) - 6 * feed) * (1 - furl)));
        const flick = mathx.sinf(self.elapsed * 2.3 + self.seed * 6.28) * 5.0;
        const listen = 22 * (1 - furl) * (1 - dk) * art.glance(self.elapsed * 1.24, self.seed);
        setLocal(&wx, EARL, self.rest, mul(rz(-16.0 - 10.0 * bite + flick), rx(-10.0)));
        setLocal(&wx, EARR, self.rest, mul(rz(16.0 + 10.0 * bite - flick), rx(-10.0 + listen)));

        const sweep = 62.0 + 26.0 * wing - 34.0 * bite + 18.0 * dk - 46.0 * furl + 32.0 * @abs(deflect);
        const fold = 34.0 - 22.0 * wing + 40.0 * bite + 30.0 * feed - 44.0 * dk + 62.0 * furl;
        const cam = 12.0 + 16.0 * wing;
        inline for (.{ .{ SHL, ELL, WRL, 1.0 }, .{ SHR, ELR, WRR, -1.0 } }) |w| {
            const side: f32 = w[3];
            const lagE = mathx.sinf((self.wingPhase - 0.08) * std.math.tau) * (1.0 - dk) * (1.0 - furl);
            const lagW = mathx.sinf((self.wingPhase - 0.17) * std.math.tau) * (1.0 - dk) * (1.0 - furl);
            setLocal(&wx, w[0], self.rest, mul3(rz(side * sweep), rx(-cam), ry(side * (10.0 + 8.0 * wing))));
            setLocal(&wx, w[1], self.rest, mul(rz(side * (fold + 14.0 * lagE)), rx(-8.0 - 10.0 * lagE)));
            setLocal(&wx, w[2], self.rest, mul(rz(side * (fold * 0.7 + 18.0 * lagW - 44.0 * (1.0 - furl))), rx(-6.0 - 12.0 * lagW)));
        }

        const tuck = (46.0 + 16.0 * bite + 26.0 * feed - 30.0 * dk) * (1.0 - furl);
        const curl = 9 * art.glance(self.elapsed * 1.42, self.seed) * (1 - dk) * (1 - furl);
        const swayL = mathx.sinf((self.elapsed * 1.1 + self.seed) * std.math.tau) * 4.0;
        inline for (.{ .{ HIPL, KNEEL, ANKL, 1.0 }, .{ HIPR, KNEER, ANKR, -1.0 } }) |l| {
            const side: f32 = l[3];
            setLocal(&wx, l[0], self.rest, mul(rx(tuck + side * swayL), rz(side * 6.0)));
            setLocal(&wx, l[1], self.rest, rx(-(tuck * 1.5) - 10.0 * dk));
            setLocal(&wx, l[2], self.rest, mul(rx(18.0 + 10.0 * bite + side * curl), ry(side * 12 + curl)));
        }

        wx[HELD] = wx[WRR];
        wx[SPINE] = mul(scaleM(1 + 0.27 * self.gorge, 1, 1 + 0.52 * self.gorge), wx[SPINE]);
        self.xf = wx;
        inline for (.{ .{ SHL, ELL, WRL, HIPL }, .{ SHR, ELR, WRR, HIPR } }, 0..) |bones, i| {
            const shoulder = foe.markOn(wx[bones[0]], mathx.zero3);
            const elbow = foe.markOn(wx[bones[1]], mathx.zero3);
            const wrist = foe.markOn(wx[bones[2]], mathx.zero3);
            const hip = foe.markOn(wx[bones[3]], mathx.zero3);
            const tip = foe.markOn(wx[bones[2]], WING_TIPS[i][0]);
            self.webs[i] = .{
                webFrame(hip, shoulder, elbow),
                webFrame(hip, elbow, wrist),
                webFrame(wrist, tip, hip),
            };
        }
    }

    fn retreatAmt(self: *const Bat) f32 {
        if (self.state != .retreat) return 0;
        return mathx.smoothstep(0, 0.16, self.t) * (1.0 - mathx.smoothstep(RETREAT_MAX - 0.30, RETREAT_MAX, self.t));
    }

    fn strokeTarget(self: *const Bat) foe.StrokePose {
        const t = switch (self.state) {
            .wind => self.t,
            .strike => BITE_WIND + self.t,
            .recover => BITE_WIND + BITE_STRIKE + self.t,
            else => return .{},
        };
        return foe.strokePose(t, .{ .wind = BITE_WIND, .strike = BITE_STRIKE, .recover = BITE_RECOVER });
    }

    fn stunAmount(self: *const Bat) f32 {
        if (self.state == .repelled) return 0.6 * (1.0 - mathx.smoothstep(0, BITE_WIND, self.t));
        return foe.stunShape(self, foe.recoilPose);
    }
};


const CAP_N = wf.MAX_PER_KIND;

pub const Roost = struct {
    model: Model,
    bats: [CAP_N]Bat = undefined,
    n: usize = 0,
    bitter: ?usize = null,

    pub fn init(shader: rl.Shader) Roost {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Roost) []Bat {
        return self.bats[0..self.n];
    }
    pub fn liveConst(self: *const Roost) []const Bat {
        return self.bats[0..self.n];
    }
    pub fn reset(self: *Roost, m: *const wf.Map) void {
        self.bitter = null;
        foe.resetGroup(Bat, &self.bats, &self.n, m, .blinkbat);
    }
    pub fn clear(self: *Roost) void {
        self.n = 0;
        self.bitter = null;
    }
    pub fn setShader(self: *Roost, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn setParry(self: *Roost, p: foe.Parry) void {
        foe.setParry(self.live(), p);
    }

    pub fn update(self: *Roost, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) ?foe.Blow {
        var worst: ?foe.Blow = null;
        self.bitter = null;
        var shrieked: ?rl.Vector3 = null;
        for (self.live(), 0..) |*b, i| {
            if (b.update(dt, b.threat.aim(hero), bounds, blade)) |h| {
                foe.worseBlow(&worst, h, b.pos, &b.threat);
                if (worst) |w| {
                    if (w.from.x == b.pos.x and w.from.y == b.pos.y and w.from.z == b.pos.z) self.bitter = i;
                }
            }
            if (b.startled) shrieked = b.pos;
        }
                // A `call` and not a `provoke`: the shriek is a sound, so it is measured from where the blow landed.
        if (shrieked) |at| {
            if (foe.rouseWithin(self.live(), at, ROOST_CALL_R) > 0) sfx.world(.leech_wing, at);
        }
        return worst;
    }

    pub fn fedOn(self: *Roost, landed: bool) void {
        const i = self.bitter orelse return;
        self.bitter = null;
        self.bats[i].fedOn(landed);
    }

    pub fn anyDrank(self: *const Roost) bool {
        for (self.liveConst()) |*b| {
            if (b.drank) return true;
        }
        return false;
    }

    pub fn draw(self: *const Roost, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Roost) void {
        for (self.liveConst()) |*b| b.drawFx();
    }
    pub fn pierce(self: *Roost, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Roost) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn anyParried(self: *const Roost) bool {
        return foe.anyParried(self.liveConst());
    }
    pub fn soulsDropped(self: *const Roost) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Roost) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Roost) u32 {
        return foe.aliveCount(self.liveConst());
    }
};


const WING_TIPS = [2][3]rl.Vector3{ fingers(WRL), fingers(WRR) };

fn fingers(i: usize) [3]rl.Vector3 {
    const side: f32 = if (i == WRL) 1.0 else -1.0;
    var rng = mathx.Rng.init(0x8A7 + @as(u64, @intCast(i)) * 7919);
    const spokes = [3][2]f32{ .{ 0.560, -26.0 }, .{ 0.640, 6.0 }, .{ 0.470, 40.0 } };
    var tips: [3]rl.Vector3 = undefined;
    for (spokes, 0..) |sp, k| {
        const length = sp[0] * H * (1.0 + rng.range(-0.035, 0.035));
        const a = mathx.radians(sp[1] + rng.range(-3.0, 3.0));
        tips[k] = v3(side * length * (0.84 * mathx.sinf(a) - 0.39), -length * mathx.cosf(a) * 0.76, length * mathx.sinf(a));
    }
    return tips;
}

fn webFrame(at: rl.Vector3, a: rl.Vector3, b: rl.Vector3) rl.Matrix {
    const x = mathx.subV(a, at);
    const y = mathx.subV(b, at);
    const z = mathx.normVOr(mathx.crossV(x, y), v3(0, 0, 1));
    return .{
        .m0 = x.x, .m4 = y.x, .m8 = z.x, .m12 = at.x,
        .m1 = x.y, .m5 = y.y, .m9 = z.y, .m13 = at.y,
        .m2 = x.z, .m6 = y.z, .m10 = z.z, .m14 = at.z,
        .m3 = 0, .m7 = 0, .m11 = 0, .m15 = 1,
    };
}

fn webMesh(scallop: bool) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.cloth);
    const steps: usize = if (scallop) 24 else 12;
    var prev = v3(1, 0, 0);
    for (1..steps + 1) |i| {
        const u = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
        const width = if (scallop) 1.0 - 0.23 * @sin(std.math.pi * u) else 1.0;
        const p = v3((1 - u) * width, u * width, 0);
        const n = v3(0, 0, 1);
        const back = v3(0, 0, -1);
        const rib = i % 6 == 0;
        const edge = if (rib) MEMBRANE_DK else if (scallop) rgba(68, 18, 24, 255) else MEMBRANE;
        const last = if ((i - 1) % 6 == 0) MEMBRANE_DK else if (scallop) rgba(68, 18, 24, 255) else MEMBRANE;
        b.triColored(.{ mathx.zero3, prev, p }, .{ n, n, n }, .{ MEMBRANE_DK, last, edge });
        b.triColored(.{ mathx.zero3, p, prev }, .{ back, back, back }, .{ MEMBRANE_DK, edge, last });
        prev = p;
    }
    return b.toMesh();
}

fn membrane(b: *Builder, root: rl.Vector3, a: rl.Vector3, z: rl.Vector3, col: rl.Color) void {
    const normal = mathx.normV(mathx.crossV(mathx.subV(a, root), mathx.subV(z, root)));
    var prev = a;
    for (1..9) |i| {
        const u = @as(f32, @floatFromInt(i)) / 8.0;
        const notch = @sin(u * std.math.pi);
        const edge = mathx.lerpV(mathx.lerpV(a, z, u), root, 0.19 * notch);
        const p = mathx.addV(edge, mathx.scaleV(normal, 0.012 * H * notch));
        b.triSmooth(root, prev, p, normal, normal, normal, col);
        const back = mathx.scaleV(normal, -1);
        b.triSmooth(root, p, prev, back, back, back, col);
        prev = p;
    }
}

fn buildBones() [N]rl.Mesh {
    var out: [N]rl.Mesh = undefined;
    for (0..N) |i| out[i] = boneMesh(i);
    return out;
}

fn boneMesh(i: usize) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0x8A7 + @as(u64, @intCast(i)) * 7919);
    const len = struct {
        fn to(child: usize, parent: usize) f32 {
            return mathx.lenV(mathx.subV(REST[child], REST[parent]));
        }
    }.to;
    switch (i) {
        ROOT => {
            b.setMat(.hide);
            b.addBlob(v3(0, 0.020 * H, 0), v3(0.088 * H, 0.072 * H, 0.078 * H), 6, 9, HIDE);
            b.addBlob(v3(0, -0.030 * H, 0.012 * H), v3(0.062 * H, 0.048 * H, 0.058 * H), 5, 8, HIDE_DK);
        },
        SPINE => {
            b.setMat(.hide);
            const up: f32 = len(CHEST, SPINE);
            b.addCapsule(v3(0, 0, 0), v3(0, up, 0), 0.086 * H, 0.104 * H, 10, HIDE);
            art.mottled(&b, v3(0, up * 0.24, 0.064 * H), v3(0.079 * H, 0.091 * H, 0.066 * H), 10, 14, HIDE_DK, rgba(62, 16, 20, 255), 5);
        },
        CHEST => {
            b.setMat(.hide);
            const up: f32 = len(NECK, CHEST);
            for ([_]usize{ SHL, SHR }) |shoulder| {
                const joint = mathx.subV(REST[shoulder], REST[CHEST]);
                b.addCapsule(v3(0, joint.y * 0.57, 0), joint, 0.074 * H, 0.049 * H, 10, HIDE);
            }
            b.addBlob(v3(0, up * 0.10, 0.020 * H), v3(0.128 * H, 0.104 * H, 0.094 * H), 6, 10, HIDE);
            b.addBlob(v3(0, up * 0.05, 0.088 * H), v3(0.050 * H, 0.086 * H, 0.038 * H), 5, 8, HIDE_DK);
            var k: i32 = 0;
            while (k < 3) : (k += 1) {
                const y = up * (0.10 + 0.22 * @as(f32, @floatFromInt(k)));
                const rr = (0.020 + rng.range(-0.004, 0.006)) * H;
                b.addCapsule(v3(-0.104 * H, y, 0.010 * H), v3(0.104 * H, y, 0.010 * H), rr, rr, 6, HIDE_DK);
            }
            art.ruff(&b, v3(0, up * 0.73, 0), 0.084 * H, 0.070 * H, HIDE_DK, rgba(69, 36, 42, 255), .{ .count = 18, .seed = 980, .reach = 0.083 * H, .fall = 0.13 * H, .width = 0.030 * H });
        },
        NECK => {
            b.setMat(.hide);
            b.addCapsule(v3(0, 0, 0), v3(0, len(SKULL, NECK), 0.010 * H), 0.054 * H, 0.048 * H, 9, HIDE);
        },
        SKULL => {
            b.setMat(.hide);
            b.addBlob(v3(0, 0.006 * H, 0.004 * H), v3(0.062 * H, 0.058 * H, 0.062 * H), 10, 16, HIDE);
            b.setMat(.skin);
            b.addCapsule(v3(0, -0.004 * H, 0.048 * H), v3(0, -0.014 * H, 0.092 * H), 0.030 * H, 0.022 * H, 8, SNOUT);
            b.addBlob(v3(0, 0.004 * H, 0.086 * H), v3(0.020 * H, 0.016 * H, 0.014 * H), 4, 7, SNOUT);
            b.setMat(.plain);
            inline for (.{ 1.0, -1.0 }) |s| {
                const sx: f32 = s;
                const socket = v3(sx * EYE_SOCKET.x, EYE_SOCKET.y, EYE_SOCKET.z);
                b.addBlob(socket, v3(0.021 * H, 0.017 * H, 0.014 * H), 7, 12, HIDE_DK);
                b.addBlob(mathx.addV(socket, v3(0, 0, 0.011 * H)), v3(0.012 * H, 0.009 * H, 0.006 * H), 6, 10, rgba(87, 15, 16, 255));
                b.addCapsule(v3(sx * 0.014 * H, 0.024 * H, 0.057 * H), v3(sx * 0.052 * H, 0.036 * H, 0.026 * H), 0.008 * H, 0.012 * H, 8, HIDE);
                b.addBlob(v3(sx * 0.01 * H, -0.005 * H, 0.108 * H), v3(0.006 * H, 0.006 * H, 0.004 * H), 6, 9, HIDE_DK);
                b.addCapsule(
                    v3(sx * 0.017 * H, -0.020 * H, 0.078 * H),
                    v3(sx * 0.019 * H, -0.052 * H, 0.074 * H),
                    0.0075 * H,
                    0.0018 * H,
                    6,
                    FANG,
                );
            }
        },
        JAW => {
            b.setMat(.skin);
            b.addCapsule(v3(0, 0, 0), v3(0, -0.012 * H, 0.062 * H), 0.026 * H, 0.018 * H, 8, SNOUT);
            b.setMat(.plain);
            inline for (.{ 1.0, -1.0 }) |s| {
                const sx: f32 = s;
                b.addCapsule(
                    v3(sx * 0.014 * H, -0.004 * H, 0.052 * H),
                    v3(sx * 0.015 * H, 0.020 * H, 0.056 * H),
                    0.0060 * H,
                    0.0015 * H,
                    6,
                    FANG,
                );
            }
        },
        EARL, EARR => {
            const side: f32 = if (i == EARL) 1.0 else -1.0;
            b.setMat(.hide);
            b.addCapsule(v3(0, 0, 0), v3(side * 0.030 * H, 0.150 * H, -0.006 * H), 0.013 * H, 0.005 * H, 7, HIDE);
            b.setMat(.cloth);
            const tip = v3(side * 0.030 * H, 0.150 * H, -0.006 * H);
            const rim = v3(side * 0.055 * H, 0.078 * H, 0.013 * H);
            membrane(&b, mathx.zero3, rim, tip, MEMBRANE);
            membrane(&b, mathx.zero3, tip, v3(-side * 0.019 * H, 0.067 * H, 0.016 * H), MEMBRANE);
            b.addCapsule(rim, tip, 0.007 * H, 0.004 * H, 7, HIDE_DK);
        },
        SHL, SHR => {
            const side: f32 = if (i == SHL) 1.0 else -1.0;
            b.setMat(.hide);
            const down: f32 = -len(if (i == SHL) @as(usize, ELL) else @as(usize, ELR), i);
            b.addCapsule(v3(0, 0, 0), v3(0, down, 0), 0.052 * H, 0.040 * H, 9, HIDE);
            b.addBlob(v3(side * 0.014 * H, -0.012 * H, 0), v3(0.048 * H, 0.044 * H, 0.044 * H), 5, 8, HIDE_DK);
        },
        ELL, ELR => {
            const down: f32 = -len(if (i == ELL) @as(usize, WRL) else @as(usize, WRR), i);
            b.setMat(.hide);
            b.addCapsule(v3(0, 0, 0), v3(0, down, 0), 0.040 * H, 0.028 * H, 9, HIDE);
        },
        WRL, WRR => {
            const side: f32 = if (i == WRL) 1.0 else -1.0;
            var prev: ?rl.Vector3 = null;
            for (WING_TIPS[@intFromBool(i == WRR)], 0..) |tip, k| {
                b.setMat(.hide);
                const r0 = (0.020 - 0.0035 * @as(f32, @floatFromInt(k))) * H;
                b.addCapsule(v3(0, 0, 0), tip, r0, r0 * 0.24, 7, HIDE_DK);
                b.setMat(.plain);
                b.addCapsule(
                    tip,
                    v3(tip.x * 1.06, tip.y - 0.020 * H, tip.z * 1.06),
                    0.0060 * H,
                    0.0015 * H,
                    5,
                    CLAW,
                );
                if (prev) |p| {
                    b.setMat(.cloth);
                    membrane(&b, mathx.zero3, p, tip, if (side > 0) MEMBRANE else MEMBRANE_DK);
                }
                prev = tip;
            }
        },
        HIPL, HIPR => {
            const child: usize = if (i == HIPL) KNEEL else KNEER;
            b.setMat(.hide);
            b.addCapsule(v3(0, 0, 0), v3(0, -len(child, i), 0), 0.040 * H, 0.030 * H, 8, HIDE);
        },
        KNEEL, KNEER => {
            const child: usize = if (i == KNEEL) ANKL else ANKR;
            b.setMat(.hide);
            b.addCapsule(v3(0, 0, 0), v3(0, -len(child, i), 0), 0.030 * H, 0.021 * H, 8, HIDE_DK);
        },
        ANKL, ANKR => {
            const side: f32 = if (i == ANKL) 1.0 else -1.0;
            b.setMat(.hide);
            b.addBlob(v3(0, -0.008 * H, 0), v3(0.024 * H, 0.020 * H, 0.024 * H), 4, 7, HIDE_DK);
            b.setMat(.plain);
            var k: i32 = 0;
            while (k < 4) : (k += 1) {
                const a = mathx.radians(-42.0 + 32.0 * @as(f32, @floatFromInt(k)) + rng.range(-5.0, 5.0));
                const L = (0.052 + rng.range(-0.008, 0.010)) * H;
                b.addCapsule(
                    v3(0, -0.014 * H, 0),
                    v3(side * mathx.sinf(a) * L * 0.5, -0.014 * H - L * 0.7, mathx.cosf(a) * L),
                    0.0070 * H,
                    0.0018 * H,
                    5,
                    CLAW,
                );
            }
        },
        else => {},
    }
    return b.toMesh();
}


fn testBat() Bat {
    var b = Bat.spawn(mathx.ground(0, 0), 0, 1.0, 0.31);
    b.sky.night = 1.0;
    return b;
}

test "IT ARRIVES INSIDE ITS OWN REACH AND WITHDRAWS OUT OF IT — hit and run is a distance, not a mood" {
    try std.testing.expect(BLINK_NEAR + foe.HERO_R < BITE_R);
    try std.testing.expect(BLINK_FAR > BITE_R + 2.0);
    std.debug.print("\n  blinkbat: pass lands {d:.2} m out (bite reaches {d:.2}), withdraws to {d:.2} m\n", .{ BLINK_NEAR + foe.HERO_R, BITE_R, BLINK_FAR });
}

test "THE CLOSE PASS LANDS INSIDE THE BITE AT EVERY SIZE THE EDITOR POSTS" {
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, wf.FOE_SCALE_HI }) |s| {
        var b = Bat.spawn(mathx.ground(0, 0), 0, s, 0.31);
        const quarry = mathx.ground(6, 0);
        var near: usize = 0;
        for (0..64) |_| {
            b.enterBlink(quarry);
            if (!b.blinkNear) continue;
            near += 1;
            try std.testing.expect(mathx.distXZ(b.blinkTo, quarry) < foe.hurtReach(BITE_R, s));
        }
        try std.testing.expect(near > 0);
    }
}

test "THE ARRIVAL IS THE TELL, and it clears the floor every attack in the game has to" {
    try std.testing.expect(BITE_WIND > foe.TELL_MIN);
    const warned = BLINK_IN + BITE_WIND;
    try std.testing.expect(warned > 0.70);
    std.debug.print("  a pass shows itself for {d:.2} s before the jaws move ({d:.2} fading in, {d:.2} gathering)\n", .{ warned, BLINK_IN, BITE_WIND });
}

test "A SHIELD DENIES THE HEAL OUTRIGHT — no blood, no feed" {
    var b = testBat();
    b.vit.hp = 60;
    b.state = .strike;
    b.fedOn(false);
    try std.testing.expectEqual(State.repelled, b.state);
    try std.testing.expectApproxEqAbs(@as(f32, 60), b.vit.hp, 1e-4);
    try std.testing.expect(b.drinkLeft == 0);
}

test "A BITE THAT DRAWS BLOOD FEEDS IT, and the drink is paid by the SECOND rather than banked" {
    var b = testBat();
    b.vit.hp = 60;
    b.fedOn(true);
    try std.testing.expectEqual(State.feed, b.state);
    const owed = b.drinkLeft;
    try std.testing.expect(owed > 0);

    const dt = 1.0 / 60.0;
    var t: f32 = 0;
    while (t < FEED_DUR * 0.5) : (t += dt) _ = b.update(dt, mathx.ground(0, 3), 400, .{});
    const half = b.vit.hp;
    try std.testing.expect(half > 60 and half < 60 + owed);
    b.stagger(false);
    try std.testing.expectApproxEqAbs(@as(f32, 0), b.drinkLeft, 1e-6);
    t = 0;
    while (t < FEED_DUR) : (t += dt) _ = b.update(dt, mathx.ground(0, 3), 400, .{});
    try std.testing.expectApproxEqAbs(half, b.vit.hp, 0.51);
    std.debug.print("  drink owed {d:.1} hp; interrupted at half it kept {d:.1} and the rest was forfeit\n", .{ owed, half - 60 });
}

test "THE FEED CANNOT BE BLINKED OUT OF — it is bought with the escape" {
    var b = testBat();
    b.blinkCd = 0;
    b.fedOn(true);
    try std.testing.expect(b.blinkCd >= FEED_DUR);
}

test "MIDWAY THROUGH A BLINK IT IS NOWHERE: no body to hit and no body to lock" {
    var b = testBat();
    b.enterBlink(mathx.ground(0, 4));
    try std.testing.expectEqual(State.blinkout, b.state);
    const dt = 1.0 / 60.0;
    var t: f32 = 0;
    var everHidden = false;
    while (t < BLINK_OUT + BLINK_IN) : (t += dt) {
        _ = b.update(dt, mathx.ground(0, 4), 400, .{});
        if (b.hidden()) everHidden = true;
    }
    try std.testing.expect(everHidden);
    try std.testing.expect(!b.hidden());
}

test "THE ROOTS REFUSE THE BLINK — the one time this creature is chaseable" {
    try std.testing.expectEqual(Choice.blink, classify(9.0, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.drift, classify(9.0, 0, 1.0, true, true, false, false));
    try std.testing.expectEqual(Choice.drift, classify(9.0, 0, 1.0, false, false, false, false));
    try std.testing.expectEqual(Choice.bite, classify(2.0, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.rest, classify(AGGRO_R + 1, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.hold, classify(AGGRO_R + 1, HOME_R + 1, 1.0, true, false, false, false));
}

test "IT IS NOT THE LEECHFLY: it never climbs out of a swing" {
    try std.testing.expect(HOVER_WAIT < 3.2);
    var b = testBat();
    const dt = 1.0 / 60.0;
    var t: f32 = 0;
    var high: f32 = 0;
    while (t < 12.0) : (t += dt) {
        _ = b.update(dt, mathx.ground(0, 3.5), 400, .{});
        high = mathx.maxF(high, b.hover);
    }
    try std.testing.expect(high < 3.2);
    std.debug.print("  over 12 s of fighting it never flew higher than {d:.2} m\n", .{high});
}

test "THE BODY IS LARGE, and every world point it owns rides the hover" {
    var b = testBat();
    b.hover = 2.0;
    b.pos = mathx.ground(0, 0);
    b.pos.y = 5.0; // a bank
    b.pose();
    try std.testing.expectApproxEqAbs(@as(f32, 5.0) + CENTER_F * H + 2.0, b.centerWorld().y, 1e-4);
    try std.testing.expect(b.topWorld().y > b.centerWorld().y);
    try std.testing.expect(H > heromod.H);
    std.debug.print("  blinkbat stands {d:.2} m to the hero's {d:.2}, and hangs {d:.2}-{d:.2} m up\n", .{ H, heromod.H, HOVER_BITE, HOVER_WAIT });
}

test "a meal expands the bat's abdomen without stretching its wings or jaw" {
    var b = testBat();
    b.pose();
    const before = b.xf;
    b.gorge = 1;
    b.pose();
    const belly = v3(0, 0.03 * H, 0.13 * H);
    try std.testing.expect(mathx.lenV(mathx.subV(foe.markOn(before[SPINE], belly), foe.markOn(b.xf[SPINE], belly))) > 0.06 * H);
    for ([_]usize{ WRL, WRR, JAW }) |bone| try std.testing.expectEqual(before[bone], b.xf[bone]);
}

test "the wingspan is a wing, not a pair of arms" {
    const r = REST;
    const spar = mathx.lenV(mathx.subV(r[WRL], r[SHL]));
    var bat = testBat();
    var span: f32 = 0;
    for ([_]f32{ 0, 0.5, 1 }) |fold| {
        bat.roostK = fold;
        for (0..32) |j| {
            bat.wingPhase = @as(f32, @floatFromInt(j)) / 32;
            bat.pose();
            for (bat.webs, [_]usize{ WRL, WRR }, 0..) |panels, wrist, i| {
                const tip = foe.markOn(bat.xf[wrist], WING_TIPS[i][0]);
                const edge = foe.markOn(panels[2], v3(1, 0, 0));
                try std.testing.expect(mathx.lenV(mathx.subV(tip, edge)) < 0.00001);
                const seam = foe.markOn(panels[1], v3(0, 1, 0));
                try std.testing.expect(mathx.lenV(mathx.subV(seam, foe.markOn(panels[2], mathx.zero3))) < 0.00001);
            }
            if (fold == 0) {
                const left = foe.markOn(bat.xf[WRL], WING_TIPS[0][1]);
                const right = foe.markOn(bat.xf[WRR], WING_TIPS[1][1]);
                span = @max(span, @abs(left.x - right.x));
            }
        }
    }
    try std.testing.expect(spar > mathx.lenV(mathx.subV(r[KNEEL], r[HIPL])));
    try std.testing.expect(span > H * 1.6);
}

test "a body goes out the one way every body goes out" {
    var b = testBat();
    b.enterDeath();
    try std.testing.expect(b.justDied and b.dying());
    const dt = 1.0 / 60.0;
    var t: f32 = 0;
    while (t < DEATH_DUR + DISS_DUR + 0.2) : (t += dt) _ = b.update(dt, mathx.ground(0, 6), 400, .{});
    try std.testing.expect(b.gone);
    try std.testing.expect(!foe.corporeal(&b));
}

test "`justDied` is a ONE-FRAME flag" {
    var b = testBat();
    b.enterDeath();
    var fired: u32 = 0;
    const dt = 1.0 / 60.0;
    var t: f32 = 0;
    while (t < 1.0) : (t += dt) {
        _ = b.update(dt, mathx.ground(0, 6), 400, .{});
        if (b.justDied) fired += 1;
    }
    try std.testing.expectEqual(@as(u32, 0), fired);
}

test "IT DOES NOT TAKE TWO BITES FROM ONE SPOT — hit and RUN" {
    var b = testBat();
    const hero = mathx.ground(0, 1.2);
    const dt = 1.0 / 60.0;
    var t: f32 = 0;
    var bites: u32 = 0;
    var blinks: u32 = 0;
    var runs: u32 = 0;
    var sinceLeft: u32 = 0;
    var worst: u32 = 0;
    var wasBlink = false;
    var wasRun = false;
    while (t < 20.0) : (t += dt) {
        b.leash.noteSeen();
        _ = b.update(dt, hero, 400, .{});
        if (b.bit) {
            bites += 1;
            sinceLeft += 1;
            worst = @max(worst, sinceLeft);
        }
        const nowBlink = b.state == .blinkout;
        const nowRun = b.state == .retreat;
        if (nowBlink and !wasBlink) {
            blinks += 1;
            sinceLeft = 0;
        }
        if (nowRun and !wasRun) {
            runs += 1;
            sinceLeft = 0;
        }
        wasBlink = nowBlink;
        wasRun = nowRun;
    }
    std.debug.print("\n  20 s stood in its face: {d} bites, {d} blinks, {d} flown retreats, never more than {d} from one spot\n", .{ bites, blinks, runs, worst });
    try std.testing.expect(bites > 0);
    try std.testing.expect(runs > blinks);
    try std.testing.expectEqual(@as(u32, 1), worst);
}

test "THE JAWS SHUT ON THE STRIKE — the closing IS the bite, not something that happens afterwards" {
    var b = testBat();
    const hero = mathx.ground(0, 1.2);
    const dt = 1.0 / 240.0;
    b.debugBite();
    var t: f32 = 0;
    var gapeAtCommit: f32 = 0;
    while (t < BITE_WIND) : (t += dt) {
        _ = b.update(dt, hero, 400, .{});
        gapeAtCommit = b.jawOpen;
    }
    try std.testing.expect(gapeAtCommit > 0.9);
    var t2: f32 = 0;
    while (t2 < BITE_STRIKE) : (t2 += dt) _ = b.update(dt, hero, 400, .{});
    std.debug.print("\n  gape {d:.2} at the commit, {d:.2} once the {d:.2} s blow is over\n", .{ gapeAtCommit, b.jawOpen, BITE_STRIKE });
    try std.testing.expect(b.jawOpen < 0.08);
}

test "IT FLIES ITS WITHDRAWAL, AND THE WITHDRAWAL OPENS REAL DISTANCE" {
    var b = testBat();
    const hero = mathx.ground(0, 1.2);
    b.pos = mathx.ground(0, 2.6);
    b.markSpent();
    b.wantRun = true;
    b.blinkCd = BLINK_CD;
    const dt = 1.0 / 240.0;
    const from = mathx.distXZ(b.pos, hero);
    var t: f32 = 0;
    var everRetreated = false;
    while (t < RETREAT_MAX + 0.4) : (t += dt) {
        _ = b.update(dt, hero, 400, .{});
        if (b.state == .retreat) everRetreated = true;
        try std.testing.expect(!b.hidden());
    }
    const to = mathx.distXZ(b.pos, hero);
    std.debug.print("  flew from {d:.2} m out to {d:.2} m inside {d:.2} s, in the open the whole way\n", .{ from, to, RETREAT_MAX });
    try std.testing.expect(everRetreated);
    try std.testing.expect(to > from + 1.5);
    try std.testing.expect(!b.spent);
}

test "A SPENT PASS ALWAYS LEAVES — by teleport or on the wing, and rooted not at all" {
    try std.testing.expectEqual(Choice.bite, classify(2.0, 0, 1.0, true, false, false, false));
    try std.testing.expectEqual(Choice.blink, classify(2.0, 0, 1.0, true, false, true, false));
    try std.testing.expectEqual(Choice.retreat, classify(2.0, 0, 1.0, true, false, true, true));
    try std.testing.expectEqual(Choice.retreat, classify(2.0, 0, 1.0, false, false, true, false));
    try std.testing.expectEqual(Choice.retreat, classify(2.0, 0, 1.0, false, false, true, true));
    try std.testing.expectEqual(Choice.bite, classify(2.0, 0, 1.0, true, true, true, false));
}

test "THE JAWS SHUT ON THE MAN WHERE HE STANDS — thrown for real, anywhere its own band picks it" {
    const dt: f32 = 1.0 / 120.0;
    var misses: usize = 0;
    var thrown: usize = 0;
    var widest: f32 = 0;
    for ([_]f32{ wf.FOE_SCALE_LO, 1.0, wf.FOE_SCALE_HI }) |scale| {
        const probe = Bat.spawn(mathx.ground(0, 0), 0, scale, 0.31);
        const apart = foe.closestApproach(probe.bodyR());
        var lo: f32 = apart;
        var hi: f32 = AGGRO_R;
        for (0..48) |_| {
            const mid = (lo + hi) * 0.5;
            if (classify(mid, 0, scale, false, true, false, false) == Choice.bite) lo = mid else hi = mid;
        }
        const far = lo;
        widest = @max(widest, far - foe.hurtReach(BITE_R, scale));
        for ([_]f32{ 0, 30, 55 }) |deg| {
            for ([_]f32{ 0.0, 0.34, 0.67, 0.92, 1.0 }) |u| {
                const stand = lerpF(apart + 0.05, far - 0.002, u);
                if (classify(stand, 0, scale, false, true, false, false) != Choice.bite) continue;
                thrown += 1;
                const a = mathx.radians(deg);
                var c = Bat.spawn(mathx.ground(0, 0), 0, scale, 0.31);
                c.sky.night = 1.0;
                const hero = v3(@sin(a) * stand, 0, @cos(a) * stand);
                c.enter(.wind);
                var hit = false;
                var guard: usize = 0;
                while (guard < 2000) : (guard += 1) {
                    if (c.update(dt, hero, 400.0, .{}) != null) {
                        hit = true;
                        break;
                    }
                    if (c.state != .wind and c.state != .strike) break;
                }
                if (!hit) {
                    misses += 1;
                    std.debug.print("\n  x{d:.2} at {d:.2} m, {d:.0} deg off: MISSED — the band runs to {d:.2} m, the bite bills to {d:.2}\n", .{ scale, stand, deg, far, foe.hurtReach(BITE_R, scale) });
                }
            }
        }
    }
    std.debug.print("\n  blinkbat: {d} stands thrown across three scales, {d} billed nothing; band overruns its reach by at most {d:.2} m\n", .{ thrown, misses, widest });
    try std.testing.expectEqual(@as(usize, 0), misses);
    try std.testing.expect(widest <= 0.001);
}

test "IT HANGS THROUGH THE DAY, AND STRIKING ONE PUTS THE WHOLE ROOST ON THE WING" {
    const dt: f32 = 1.0 / 60.0;
    const hero = mathx.ground(0, 3.0);
    var b = testBat();
    b.sky.night = 0;
    var t: f32 = 0;
    while (t < 3.0) : (t += dt) _ = b.update(dt, hero, 400, .{});
    try std.testing.expect(b.roosting());
    try std.testing.expectApproxEqAbs(@as(f32, 1), b.roostK, 1e-3);
    try std.testing.expect(b.heroHit == null);

    const hung = b.centerWorld().y;
    const biting = foe.bodyPoint(b.pos, CENTER_F * H, b.scale, HOVER_BITE * b.scale).y;
    std.debug.print("\n  blinkbat: roosts at hover {d:.2} m, hurt sphere at {d:.2} m against {d:.2} m coming in to bite (r {d:.2})\n", .{ ROOST_HOVER, hung, biting, b.hurtRadius() });
    try std.testing.expect(hung <= biting);

    b.sky.night = 1.0;
    _ = b.update(dt, hero, 400, .{});
    try std.testing.expect(!b.roosting());
    t = 0;
    while (t < 1.0) : (t += dt) _ = b.update(dt, hero, 400, .{});
    try std.testing.expect(b.roostK < 0.05);
}

test "A STRUCK ROOST CALLS EVERY BAT INSIDE ITS OWN SHRIEK, and one further off sleeps on" {
    const dt: f32 = 1.0 / 60.0;
    var roost = Roost{ .model = undefined };
    roost.n = 3;
    roost.bats[0] = Bat.spawn(mathx.ground(0, 0), 0, 1.0, 0.11);
    roost.bats[1] = Bat.spawn(mathx.ground(ROOST_CALL_R - 1.0, 0), 0, 1.0, 0.37);
    roost.bats[2] = Bat.spawn(mathx.ground(ROOST_CALL_R + 4.0, 0), 0, 1.0, 0.63);
    const hero = mathx.ground(0, 60);
    var t: f32 = 0;
    while (t < 2.0) : (t += dt) _ = roost.update(dt, hero, 400, .{});
    for (roost.live()) |*b| try std.testing.expect(b.roosting());

    const at = roost.bats[0].centerWorld();
    _ = roost.update(dt, hero, 400, .{
        .active = true,
        .r = 0.4,
        .a = at,
        .b = at,
        .a0 = at,
        .b0 = at,
        .hit = .{ .dmg = 4, .poise = 1, .stance = 1 },
    });
    try std.testing.expect(roost.bats[0].leash.roused());
    try std.testing.expect(roost.bats[1].leash.roused());
    try std.testing.expect(!roost.bats[2].leash.roused());
    _ = roost.update(dt, hero, 400, .{});
    try std.testing.expect(!roost.bats[0].roosting() and !roost.bats[1].roosting());
    try std.testing.expect(roost.bats[2].roosting());
    std.debug.print("  ...the shriek carries {d:.1} m: 2 of 3 on the wing, the third still hung up\n", .{ROOST_CALL_R});
}
