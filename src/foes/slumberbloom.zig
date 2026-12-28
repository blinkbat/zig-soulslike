const art = @import("foeart.zig");
const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const foe = @import("foe.zig");
const wf = @import("../world/worldfmt.zig");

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
const placeAt = mathx.placeAt;


// SOLVED, NOT PICKED (AGENTS.md): `albedo = screen^2.2 / 1.72`. Cap 0.42 screen -> 21, crown 0.58 -> 45, gill 0.72 -> 72, deep 0.38 -> 18, mat 0.42 -> 22. HUE separates these as much as value.
const CAP_SKIN = rgba(20, 21, 38, 255);
const CAP_SKIN_DK = rgba(9, 10, 20, 255);
const CAP_BLOOM = rgba(42, 45, 66, 255);
const GILL_PALE = rgba(76, 73, 64, 255);
const GILL_DEEP = rgba(19, 18, 18, 255);
const STIPE = rgba(38, 35, 28, 255);
const STIPE_DK = rgba(22, 20, 16, 255);
const MYCEL = rgba(26, 24, 20, 255);
const HAZE = rgba(158, 166, 214, 96);
const HAZE_THIN = rgba(196, 200, 226, 30);

pub const H: f32 = 1.35;

/// The ring as authored — what the comptime pin below is asked of, since the ring itself is live now.
pub const AGGRO_R_BANK: f32 = 9.0;
pub var AGGRO_R: f32 = AGGRO_R_BANK;
const WAKE_R: f32 = 7.6;

const BODY_R: f32 = 0.52;
const HURT_R: f32 = 0.72;
const CENTER_F: f32 = 0.56;
const TOP_F: f32 = 1.02;

const HP_MAX: f32 = 58.0;
const POISE_MAX: f32 = 18.0;
const STANCE_MAX: f32 = 30.0;
const RESISTS = combat.resists(.{ .fire = -60, .cold = 10, .lightning = -15, .chaos = 70 });
pub var SOULS: u32 = 130;

pub const POUR_R: f32 = 5.0;
pub const POUR_DUR: f32 = 2.0;
/// AT THE THROAT, WHICH IS NOT WHAT A WHOLE POUR DELIVERS: the pressure tails off (`POUR_TAIL`), so what lands is the AREA under that curve. A pin over the PEAK read 110 against a 100 meter while the thing was really handing out 80.
pub const POUR_BUILD: f32 = 70.0;
/// The pressure lost by the far end, as `1 - POUR_TAIL*u^2`: a pour that comes out flat and stops dead is a switch.
const POUR_TAIL: f32 = 0.65;
/// The area under it, solved: the integral of `1 - k*u^2` on [0,1] is `1 - k/3`.
const POUR_SHAPE: f32 = 1.0 - POUR_TAIL / 3.0;

const SWELL_DUR: f32 = 0.90;
const RECOVER_DUR: f32 = 1.30;
const POUR_CD: f32 = 6.5;
const WAKE_DUR: f32 = 0.65;

comptime {
    std.debug.assert(SWELL_DUR >= foe.TELL_MIN);
    const row = combat.ailBank(.sleep);
    std.debug.assert(POUR_DUR * POUR_BUILD * POUR_SHAPE > row.max);
    const halfArea = 0.5 - POUR_TAIL * 0.125 / 3.0;
    std.debug.assert(POUR_DUR * POUR_BUILD * halfArea < row.max);
    std.debug.assert(POUR_R < WAKE_R and WAKE_R < AGGRO_R_BANK);
}

const DEATH_DUR: f32 = 0.75;
const DISS_DUR: f32 = 0.85;
const DISSOLVE = foe.Dissolve{ .rate = 54.0, .spread = 0.75, .rise = 0.9, .flake = GILL_PALE };

const SWAY_HZ: f32 = 0.21;
const SWAY_DEG: f32 = 2.6;
const BREATHE_HZ: f32 = 0.34;

const VENT_RATE: f32 = 96.0;
const VENT_LIFE_HI: f32 = 1.4;
const SWELL_MOTES = 10;
const HIT_PUFF_LIGHT = 4;
const HIT_PUFF_HEAVY = 9;
const PARTS = 176;
comptime {
    std.debug.assert(@as(f32, PARTS) >= VENT_RATE * VENT_LIFE_HI +
        @as(f32, @floatFromInt(SWELL_MOTES + foe.hitParts(HIT_PUFF_HEAVY) + foe.WOUND_PARTS)));
}

const N = PETAL_0 + PETALS;
const ROOT = 0;
const STIPE_B = 1;
const BULB = 2;
const GILL_0 = 3;
const GILL_N = 6;
const PETAL_0 = GILL_0 + GILL_N;
const PETALS = 9;
const PETAL_TIP = v3(0, 0.322 * H, -0.054 * H);

fn petalAngle(i: usize) f32 {
    const x: f32 = @floatFromInt(i);
    return x * std.math.tau / PETALS + 0.042 * @sin(x * 3.8);
}

const STIPE_Y: f32 = 0.06 * H;
const BULB_Y: f32 = 0.62 * H;
/// UNDER THE BULB, NOT INSIDE IT: at 0.50 against a bulb spanning 0.42 to 0.82, six lobes were posed and drawn entirely within the mass. The underside is 0.62 - 0.085 - 0.100 = 0.435.
const GILL_Y: f32 = 0.40 * H;
const GILL_R: f32 = 0.155 * H;

comptime {
    std.debug.assert(GILL_Y < BULB_Y - 0.085 * H - 0.100 * H);
    std.debug.assert(GILL_R < 0.235 * H);
}

const REST = blk: {
    var r: [N]rl.Vector3 = undefined;
    r[ROOT] = v3(0, 0, 0);
    r[STIPE_B] = v3(0, STIPE_Y, 0);
    r[BULB] = v3(0, BULB_Y, 0);
    for (0..GILL_N) |i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / GILL_N;
        r[GILL_0 + i] = v3(@cos(a) * GILL_R, GILL_Y, @sin(a) * GILL_R * 0.9);
    }
    for (0..PETALS) |i| {
        const a = petalAngle(i);
        r[PETAL_0 + i] = v3(@sin(a) * 0.189 * H, -0.068 * H, @cos(a) * 0.189 * H);
    }
    break :blk r;
};

// AND A GILL IS UNDER THE CAP, NOT PAST IT: at 0.28..0.46 these ran to 0.62 m against a rim 0.317 m out. Off the rim instead, a 0.209 m collar plus 0.16..0.24 puts the tips at 0.42 m.
const GILL_LEN = [GILL_N]f32{ 0.22, 0.16, 0.24, 0.18, 0.20, 0.155 };
const GILL_DROOP = [GILL_N]f32{ 20.0, 32.0, 16.0, 27.0, 23.0, 35.0 };

pub const State = enum { dormant, wake, idle, swell, pour, recover, stunlight, stunheavy, dead };

pub const Model = struct {
    mesh: [N]rl.Mesh,
    mat: rl.Material,

    pub fn init(shader: rl.Shader) Model {
        return .{ .mesh = buildMeshes(), .mat = gfx.material(shader, "slumber bloom") };
    }
    pub fn setShader(self: *Model, sh: rl.Shader) void {
        self.mat.shader = sh;
    }
    pub fn draw(self: *const Model, b: *const Bloom) void {
        for (0..N) |i| rl.drawMesh(self.mesh[i], self.mat, b.xf[i]);
    }
};

pub const Bloom = struct {
    pos: rl.Vector3 = mathx.zero3,
    home: rl.Vector3 = mathx.zero3,
    leash: foe.Leash = .{},
    root: combat.Root = .{},
    chill: combat.Chill = .{},
    facing: f32 = 0,
    scale: f32 = 1.0,
    seed: f32 = 0,

    state: State = .dormant,
    t: f32 = 0,
    elapsed: f32 = 0,
    cd: f32 = 0,

    open: f32 = 0,
    swell: f32 = 0,
    vent: f32 = 0,
    breathe: f32 = 0,
    sway: f32 = 0,
    swelled: bool = false,
    vented: bool = false,

    vit: combat.Vitals = combat.Vitals.initFoe(HP_MAX, POISE_MAX, STANCE_MAX).withRes(RESISTS),
    hits: u32 = 0,
    hitLatch: bool = false,
    flash: f32 = 0,
    shove: rl.Vector3 = mathx.zero3,
    justDied: bool = false,
    yelped: bool = false,
    threat: foe.Threat = .{},
    fade: f32 = 0,
    gone: bool = false,

    parts: [PARTS]foe.Particle = [_]foe.Particle{.{}} ** PARTS,
    fxHead: usize = 0,
    fxAccum: f32 = 0,
    fxRng: mathx.Rng = mathx.Rng.init(1),

    xf: [N]rl.Matrix = undefined,

    pub fn spawn(home: rl.Vector3, faceYaw: f32, scale: f32, seed: f32) Bloom {
        var b = Bloom{ .pos = home, .home = home, .facing = faceYaw, .scale = scale, .seed = seed };
        b.fxRng = foe.fxStream(seed, 5171.0, 0x8B00D);
        b.cd = seed * POUR_CD;
        b.pose();
        return b;
    }

    pub fn centerWorld(self: *const Bloom) rl.Vector3 {
        return foe.bodyPoint(self.pos, CENTER_F * H, self.scale, 0);
    }
    pub fn lockPoint(self: *const Bloom) rl.Vector3 {
        return foe.markOn(self.xf[BULB], mathx.zero3);
    }
    pub fn topWorld(self: *const Bloom) rl.Vector3 {
        return foe.bodyPoint(self.pos, TOP_F * H, self.scale, 0);
    }
    pub fn hurtRadius(self: *const Bloom) f32 {
        return HURT_R * self.scale;
    }
    pub fn bodyR(self: *const Bloom) f32 {
        return BODY_R * self.scale;
    }
    pub fn alive(self: *const Bloom) bool {
        return !self.gone;
    }
    pub fn dying(self: *const Bloom) bool {
        return self.state == .dead;
    }
    pub fn staggered(self: *const Bloom) bool {
        return foe.inStun(self) or self.state == .dead;
    }
    pub fn airborne(self: *const Bloom) bool {
        _ = self;
        return false;
    }
    pub fn flashFrac(self: *const Bloom) f32 {
        return foe.flashFrac(self.flash);
    }
    pub fn hidden(self: *const Bloom) bool {
        return self.state == .dormant;
    }
    pub fn ventWorld(self: *const Bloom) rl.Vector3 {
        return foe.markOn(self.xf[BULB], v3(0, 0.10 * H, 0));
    }

    pub fn breath(self: *const Bloom, hero: rl.Vector3) f32 {
        if (self.gone or self.vent <= 0.01) return 0;
        if (mathx.distXZ(self.pos, hero) > POUR_R * self.scale) return 0;
        return POUR_BUILD * self.vent;
    }

    pub fn update(self: *Bloom, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) void {
        _ = bounds;
        self.swelled = false;
        self.vented = false;
        self.yelped = false;
        if (self.gone) {
            foe.tickParticles(&self.parts, dt, self.pos.y);
            return;
        }
        self.justDied = false;
        const grip = foe.gripAndReact(self, dt, enterDeath);
        defer grip.hold(&self.pos);
        self.elapsed += dt;
        self.t += dt;
        self.vit.tick(dt);
        foe.fadeFlash(&self.flash, dt);
        self.cd = mathx.maxF(0, self.cd - dt);
        foe.tickFixedLeash(&self.leash, dt, self.home, hero, AGGRO_R);
        foe.tickParticles(&self.parts, dt, self.pos.y);

        // Every DECISION reads the bent range; `breath` keeps the raw metres, because the gas is a place and not a choice.
        const d = foe.senseHero(&self.leash, self.pos, hero, AGGRO_R);
        var wantVent: f32 = 0;
        const was = self.state;

        switch (self.state) {
            .dormant => {
                self.open = mathx.approach(self.open, 0, dt * 1.5);
                self.swell = mathx.approach(self.swell, 0, dt * 2.0);
                if (d <= WAKE_R) self.beginWake();
            },
            .wake => {
                self.open = mathx.maxF(self.open, mathx.smoothstep(0, WAKE_DUR, self.t));
                if (self.t >= WAKE_DUR) self.enter(.idle);
            },
            .idle => {
                self.open = mathx.approach(self.open, 1.0, dt * 2.6);
                self.swell = mathx.approach(self.swell, 0, dt * 1.8);
                if (d > WAKE_R) {
                    self.enter(.dormant);
                } else if (self.cd <= 0 and d <= POUR_R * self.scale) {
                    self.enter(.swell);
                }
            },
            .swell => {
                const u = mathx.clampF(self.t / SWELL_DUR, 0, 1);
                self.swell = mathx.smoothstep(0, 1, u);
                self.open = mathx.approach(self.open, 1.0 - 0.45 * self.swell, dt * 3.0);
                if (self.t >= SWELL_DUR) {
                    self.enter(.pour);
                    self.vented = true;
                    wantVent = 1;
                }
            },
            .pour => {
                const u = mathx.clampF(self.t / POUR_DUR, 0, 1);
                self.open = mathx.approach(self.open, 1.0 + 0.28 * (1.0 - u), dt * 7.0);
                self.swell = mathx.approach(self.swell, 0, dt * 1.6);
                wantVent = mathx.clampF(1.0 - u * u * POUR_TAIL, 0, 1);
                if (self.t >= POUR_DUR) {
                    self.cd = POUR_CD;
                    self.enter(.recover);
                }
            },
            .recover => {
                self.open = mathx.approach(self.open, 0.72, dt * 2.2);
                self.swell = mathx.approach(self.swell, 0, dt * 2.4);
                if (self.t >= RECOVER_DUR) self.enter(.idle);
            },
            .stunlight, .stunheavy => {
                self.open = mathx.approach(self.open, 0.35, dt * 5.0);
                self.swell = mathx.approach(self.swell, 0, dt * 6.0);
                if (!self.vit.stunned()) self.enter(.idle);
            },
            .dead => {
                self.open = mathx.approach(self.open, 0, dt * 1.2);
                self.swell = mathx.approach(self.swell, 0, dt * 3.0);
                foe.dissipate(self, dt, DEATH_DUR, DISS_DUR, DISSOLVE);
            },
        }

        self.vent = if (wantVent > self.vent) wantVent else mathx.approach(self.vent, wantVent, dt * 9.0);
        if (self.state == .swell and was != .swell) self.swelled = true;
        self.breathe = mathx.sinf((self.elapsed + self.seed * 5.0) * BREATHE_HZ * std.math.tau);
        self.sway = mathx.sinf((self.elapsed + self.seed * 7.0) * SWAY_HZ * std.math.tau) * SWAY_DEG * self.open;
        self.emitVent(dt);
        if (self.state == .swell) self.emitDraw(dt);
        self.pose();
        self.tryHit(blade);
    }

    fn enter(self: *Bloom, s: State) void {
        self.state = s;
        self.t = 0;
    }

    /// `swelled` is the puff's voice: `game` plays it.
    fn beginWake(self: *Bloom) void {
        self.enter(.wake);
        self.swelled = true;
    }

    fn enterStun(self: *Bloom, s: State) void {
        self.enter(s);
        self.vit.beginStun(if (s == .stunheavy) .heavy else .light);
    }

    fn enterDeath(self: *Bloom) void {
        self.state = .dead;
        self.t = 0;
        self.justDied = true;
    }

    pub fn debugKill(self: *Bloom) void {
        self.enterDeath();
    }
    pub fn stagger(self: *Bloom, heavy: bool) void {
        if (self.state == .pour) self.cd = POUR_CD;
        self.vent = 0;
        self.enterStun(if (heavy) .stunheavy else .stunlight);
    }
    pub fn debugWake(self: *Bloom) void {
        if (self.state == .dormant) self.beginWake();
    }
    pub fn debugPour(self: *Bloom) void {
        self.open = 1;
        self.cd = 0;
        self.enter(.swell);
    }

    pub fn tryHit(self: *Bloom, blade: foe.Blade) void {
        if (self.state == .dead) return;
        const s = foe.reached(self, blade) orelse return;
        if (self.state == .dormant) self.beginWake();
        const heavy = foe.wounded(self, s, blade, .{ .light = 0, .heavy = 0 });
        self.puff(s.contact, foe.hitParts(if (heavy) HIT_PUFF_HEAVY else HIT_PUFF_LIGHT));
        self.yelped = true;
        switch (s.reaction) {
            .death => self.enterDeath(),
            .heavy => self.stagger(true),
            .light => self.stagger(false),
            .none => {},
        }
    }

    fn puff(self: *Bloom, at: rl.Vector3, motes: i32) void {
        var i: i32 = 0;
        while (i < motes) : (i += 1) {
            const a = self.fxRng.angle();
            const sp = self.fxRng.range(0.5, 1.0) * 2.1;
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(at.x + self.fxRng.signed() * 0.08, at.y + self.fxRng.signed() * 0.08, at.z + self.fxRng.signed() * 0.08),
                .v = v3(mathx.cosf(a) * sp, self.fxRng.range(0.4, 1.5), mathx.sinf(a) * sp),
                .life = self.fxRng.range(0.5, 1.1),
                .r0 = self.fxRng.range(0.030, 0.070) * self.scale,
                .r1 = self.fxRng.range(0.010, 0.026) * self.scale,
                .col = if (self.fxRng.float() < 0.45) GILL_PALE else HAZE,
                .col1 = HAZE_THIN,
                .grav = 0.5,
                .drag = 3.4,
            });
        }
    }

    fn emitVent(self: *Bloom, dt: f32) void {
        if (self.vent <= 0.01) return;
        const from = self.ventWorld();
        const r = POUR_R * self.scale;
        self.fxAccum += VENT_RATE * self.vent * dt;
        while (self.fxAccum >= 1.0) : (self.fxAccum -= 1.0) {
            const a = self.fxRng.angle();
            const rad = r * @sqrt(self.fxRng.float());
            const out = v3(mathx.cosf(a), 0, mathx.sinf(a));
            foe.emitPart(&self.parts, &self.fxHead, .{
                .p = v3(from.x + out.x * rad * 0.12, from.y - self.fxRng.range(0, 0.35) * H * self.scale, from.z + out.z * rad * 0.12),
                .v = v3(out.x * rad * 0.9, self.fxRng.range(-0.05, 0.55), out.z * rad * 0.9),
                .life = self.fxRng.range(0.7, VENT_LIFE_HI),
                .r0 = self.fxRng.range(0.17, 0.30) * self.scale,
                .r1 = self.fxRng.range(0.34, 0.62) * self.scale,
                .col = HAZE,
                .col1 = HAZE_THIN,
                .grav = 0.22,
                .drag = 1.5,
                .style = .spore,
            });
        }
    }

    fn emitDraw(self: *Bloom, dt: f32) void {
        if (self.fxRng.float() > dt * @as(f32, SWELL_MOTES)) return;
        const to = self.ventWorld();
        const a = self.fxRng.angle();
        const rad = self.fxRng.range(0.9, 2.2) * self.scale;
        const p = v3(to.x + mathx.cosf(a) * rad, to.y - self.fxRng.range(0, 0.5), to.z + mathx.sinf(a) * rad);
        const pull = 2.4;
        foe.emitPart(&self.parts, &self.fxHead, .{
            .p = p,
            .v = mathx.scaleV(mathx.normV(mathx.subV(to, p)), pull),
            .life = rad / pull,
            .r0 = self.fxRng.range(0.030, 0.062) * self.scale,
            .r1 = 0.008,
            .col = HAZE,
            .col1 = CAP_BLOOM,
            .drag = 0,
        });
    }

    pub fn drawFx(self: *const Bloom) void {
        if (self.vent > 0.01) foe.drawCloud(.{
            .at = self.pos, .radius = POUR_R * self.scale, .height = H * self.scale * 0.55,
            .time = self.elapsed, .amount = self.vent * 0.7,
            .col = mathx.withAlpha(HAZE, 120), .shade = mathx.withAlpha(HAZE_THIN, 105),
        });
        foe.drawParticles(&self.parts);
    }

    pub fn draw(self: *const Bloom, model: *const Model) void {
        model.draw(self);
    }

    pub fn pose(self: *Bloom) void {
        if (!foe.posed(self)) return;
        const fs = foe.rigScale(self.scale, self.fade);
        const root = mul3(
            scaleM(fs, fs, fs),
            ry(mathx.degrees(self.facing)),
            tr(self.pos.x, self.pos.y, self.pos.z),
        );
        self.xf[ROOT] = root;

        self.xf[STIPE_B] = placeAt(REST[STIPE_B], mul(rx(self.sway), rz(self.sway * 0.6)), root);

        const fat = 1.0 + 0.30 * self.swell + 0.020 * self.breathe;
        const tall = 1.0 + 0.13 * self.swell + 0.014 * self.breathe;
        self.xf[BULB] = placeAt(REST[BULB], mul(
            scaleM(fat, tall, fat),
            rx(self.sway * 1.4),
        ), self.xf[STIPE_B]);

        for (0..PETALS) |i| {
            const a = petalAngle(i);
            const lag = mathx.sinf(a * 2 + self.seed);
            const open = self.open * (1 + 0.22 * lag * (1 - self.open));
            const tremor = 4 * self.vent * mathx.sinf(self.elapsed * 14 - a);
            const lift = 3 + lag * 2 + open * (22 + lag * 5) + tremor;
            const b = PETAL_0 + i;
            self.xf[b] = placeAt(REST[b], mul(rx(lift), ry(mathx.degrees(a))), self.xf[BULB]);
        }

        for (0..GILL_N) |i| {
            const b = GILL_0 + i;
            const fi: f32 = @floatFromInt(i);
            const ripple = mathx.sinf(self.elapsed * 1.87 - fi * std.math.tau / GILL_N);
            const bloom = mathx.clampF(self.open, 0, 1.3);
            const offset = 0.19 * mathx.sinf(fi * 2.4 + self.seed);
            const unfurl = bloom + offset * bloom * (1 - bloom);
            const droop = lerpF(-74.0, GILL_DROOP[i] + 6.0 * ripple, unfurl);
            const flutter = mathx.sinf((self.elapsed + self.seed * 4.0) * (1.7 + 0.29 * fi) * std.math.tau) * 3.2 * self.vent;
            const a = std.math.tau * fi / GILL_N;
            self.xf[b] = placeAt(REST[b], mul3(
                scaleM(1, 1, 1.0 + 0.10 * self.swell),
                rx(droop + flutter + 4.5 * ripple * self.breathe),
                ry(90 - mathx.degrees(a)),
            ), self.xf[STIPE_B]);
        }
    }
};

fn buildMeshes() [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    mesh[ROOT] = emptyMesh();
    mesh[STIPE_B] = stipeMesh();
    mesh[BULB] = bulbMesh();
    for (0..PETALS) |i| mesh[PETAL_0 + i] = petalMesh(i);
    for (0..GILL_N) |i| mesh[GILL_0 + i] = gillMesh(GILL_LEN[i], 611 + @as(u64, i));
    return mesh;
}

fn emptyMesh() rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plant);
    b.addBlob(mathx.zero3, v3(0.004, 0.004, 0.004), 3, 4, STIPE_DK);
    return b.toMesh();
}

fn stipeMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB100);
    b.setMat(.plant);
    for (REST[GILL_0..][0..GILL_N]) |joint| {
        const rib = v3(joint.x * 0.57, joint.y + 0.079 * H, joint.z * 0.57);
        b.addCapsule(v3(0, GILL_Y, 0), joint, 0.063 * H, 0.036 * H, 10, STIPE_DK);
        b.addCapsule(rib, joint, 0.065 * H, 0.034 * H, 10, CAP_SKIN_DK);
    }
    art.mottled(&b, v3(0, 0.006 * H, 0), v3(0.205 * H, STIPE_Y, 0.186 * H), 7, 15, MYCEL, STIPE, 5);
    art.ruff(&b, v3(0, 0.065 * H, 0), 0.092 * H, 0.088 * H, STIPE_DK, CAP_SKIN_DK, .{ .count = 13, .seed = 517, .reach = 0.18 * H, .fall = 0.097 * H, .width = 0.064 * H });
    const segs: f32 = 4;
    var y: f32 = 0;
    var cx: f32 = 0;
    var cz: f32 = 0;
    const lean = rng.angle();
    for (0..9) |j| {
        const angle = @as(f32, @floatFromInt(j)) * std.math.tau / 9 + rng.signed() * 0.14;
        const height = H * rng.range(0.215, 0.389);
        const at = v3(@cos(angle) * 0.10 * H, 0.033 * H, @sin(angle) * 0.10 * H);
        const mid = v3(@cos(angle + 0.18) * 0.126 * H, height * 0.61, @sin(angle + 0.18) * 0.126 * H);
        const tip = v3(@cos(angle + 0.47) * 0.092 * H + 0.07 * height * @cos(lean), height, @sin(angle + 0.47) * 0.092 * H + 0.07 * height * @sin(lean));
        art.plume(&b, at, mid, tip, v3(-@sin(angle) * 0.036 * H, 0, @cos(angle) * 0.036 * H), STIPE_DK, CAP_SKIN_DK);
    }
    var i: f32 = 0;
    while (i < segs) : (i += 1) {
        const t = i / segs;
        const h = 0.56 * H / segs;
        const r0 = lerpF(0.115, 0.082, t) * H;
        const r1 = lerpF(0.115, 0.082, t + 1.0 / segs) * H;
        b.addCylinder(
            v3(cx, y, cz),
            v3(cx + mathx.cosf(lean) * 0.010 * H, y + h, cz + mathx.sinf(lean) * 0.010 * H),
            r0,
            r1,
            11,
            STIPE,
        );
        y += h;
        cx += mathx.cosf(lean) * 0.010 * H;
        cz += mathx.sinf(lean) * 0.010 * H;
    }
    b.addBlob(v3(0, 0.014 * H, 0), v3(0.26 * H, 0.028 * H, 0.23 * H), 3, 11, MYCEL);
    var m: usize = 0;
    while (m < 3) : (m += 1) {
        const a = rng.angle();
        const d = rng.range(0.08, 0.19) * H;
        b.addBlob(
            v3(mathx.cosf(a) * d, 0.010 * H, mathx.sinf(a) * d),
            v3(rng.range(0.10, 0.19) * H, 0.022 * H, rng.range(0.09, 0.17) * H),
            3,
            9,
            if (m == 1) STIPE_DK else MYCEL,
        );
    }
    var c: usize = 0;
    while (c < 5) : (c += 1) {
        const a = rng.angle();
        const d = rng.range(0.16, 0.34) * H;
        b.addCapsule(
            v3(0, 0.016 * H, 0),
            v3(mathx.cosf(a) * d, 0.008 * H, mathx.sinf(a) * d),
            0.020 * H,
            0.006 * H,
            5,
            MYCEL,
        );
    }
    return b.toMesh();
}

fn petalMesh(i: usize) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plant);
    var rng = mathx.Rng.init(0x5710 + i);
    const width = rng.range(0.081, 0.108) * H;
    const mid = v3(rng.signed() * 0.034 * H, 0.155 * H, 0.116 * H);
    const tip = PETAL_TIP;
    var prev: [5]rl.Vector3 = undefined;
    for (0..11) |j| {
        const t = @as(f32, @floatFromInt(j)) / 10;
        const center = mathx.lerpV(mathx.scaleV(mid, t), mathx.lerpV(mid, tip, t), t);
        const spread = width * (0.45 * (1 - t) + 0.76 * @sin(t * std.math.pi) + 0.037);
        var row: [5]rl.Vector3 = undefined;
        for (&row, 0..) |*p, k| {
            const u = @as(f32, @floatFromInt(k)) * 0.5 - 1;
            p.* = mathx.addV(center, v3(u * spread, u * spread * 0.19, -0.23 * spread * u * u));
        }
        if (j > 0) {
            const col = mathx.lerpColor(CAP_SKIN, rgba(103, 86, 151, 225), t * t);
            for (0..4) |k| {
                const p = prev[k];
                const q = prev[k + 1];
                const n = mathx.normV(mathx.crossV(mathx.subV(q, p), mathx.subV(row[k], p)));
                b.quad(p, q, row[k + 1], row[k], n, col);
                b.quad(row[k], row[k + 1], q, p, mathx.scaleV(n, -1), mathx.lerpColor(col, HAZE, 0.21));
            }
            b.addCapsule(prev[2], row[2], 0.003 * H, 0.0028 * H, 5, mathx.lerpColor(CAP_BLOOM, HAZE, t * t));
        }
        prev = row;
    }
    return b.toMesh();
}

fn bulbMesh() rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(0xB101);
    b.setMat(.plant);
    art.mottled(&b, mathx.zero3, v3(0.235 * H, 0.200 * H, 0.222 * H), 18, 30, CAP_SKIN_DK, rgba(57, 49, 98, 255), 7);
    b.addBlob(v3(rng.signed() * 0.012 * H, 0.070 * H, rng.signed() * 0.010 * H), v3(0.185 * H, 0.135 * H, 0.176 * H), 5, 12, CAP_BLOOM);
    b.addBlob(v3(0, -0.085 * H, 0.010 * H), v3(0.196 * H, 0.100 * H, 0.186 * H), 5, 11, CAP_SKIN_DK);
    for (0..11) |i| {
        const a = @as(f32, @floatFromInt(i)) * 2.4;
        const radius = rng.range(0.034, 0.119) * H;
        const tip = v3(@cos(a) * radius, (0.259 - radius / H * 0.54 + rng.signed() * 0.023) * H, @sin(a) * radius);
        b.addCapsule(v3(tip.x * 0.61, 0.154 * H, tip.z * 0.61), tip, 0.008 * H, 0.004 * H, 6, GILL_DEEP);
        b.addBlob(tip, v3(0.014 * H, 0.019 * H, 0.014 * H), 5, 8, HAZE);
    }
    // A FEW PERCENT OF THE MASS, not a tenth (the relief law): halved and seated INSIDE the 0.235 bulb, a couple of cm of a thirty-cm mass stays proud.
    var w: usize = 0;
    while (w < 11) : (w += 1) {
        const a = rng.angle();
        const el = rng.range(-0.5, 0.9);
        const rr = rng.range(0.010, 0.018) * H;
        const d = 0.208 * H;
        b.addBlob(
            v3(mathx.cosf(a) * d * @cos(el), 0.200 * H * @sin(el), mathx.sinf(a) * d * @cos(el)),
            v3(rr, rr * 0.7, rr),
            2,
            7,
            if (rng.float() < 0.5) CAP_BLOOM else GILL_PALE,
        );
    }
    return b.toMesh();
}

fn gillMesh(len: f32, seed: u64) rl.Mesh {
    var b = Builder.figure();
    var rng = mathx.Rng.init(seed);
    b.setMat(.plant);
    const L = len * H;
    const bend = v3(rng.signed() * 0.024 * H, -0.045 * H, L * 0.55);
    const end = v3(0, 0, L);
    art.plume(&b, mathx.zero3, bend, end, v3(rng.range(0.064, 0.091) * H, 0, 0), CAP_SKIN_DK, HAZE);
    art.plume(&b, mathx.zero3, bend, end, v3(0, -0.056 * H, 0), GILL_DEEP, GILL_PALE);
    return b.toMesh();
}

const CAP = wf.MAX_PER_KIND;

pub const Bed = struct {
    model: Model,
    blooms: [CAP]Bloom = undefined,
    n: usize = 0,

    pub fn init(shader: rl.Shader) Bed {
        return .{ .model = Model.init(shader) };
    }
    pub fn live(self: *Bed) []Bloom {
        return self.blooms[0..self.n];
    }
    pub fn liveConst(self: *const Bed) []const Bloom {
        return self.blooms[0..self.n];
    }
    pub fn reset(self: *Bed, m: *const wf.Map) void {
        foe.resetGroup(Bloom, &self.blooms, &self.n, m, .slumber_bloom);
    }
    pub fn setShader(self: *Bed, sh: rl.Shader) void {
        self.model.setShader(sh);
    }
    pub fn draw(self: *const Bed, scene: ?*gfx.Scene) void {
        foe.drawGroup(self.liveConst(), &self.model, scene);
    }
    pub fn drawFx(self: *const Bed) void {
        for (self.liveConst()) |*b| b.drawFx();
    }

    pub fn update(self: *Bed, dt: f32, hero: rl.Vector3, bounds: f32, blade: foe.Blade) void {
        for (self.live()) |*b| b.update(dt, hero, bounds, blade);
    }

    pub fn breath(self: *const Bed, hero: rl.Vector3) f32 {
        var worst: f32 = 0;
        for (self.liveConst()) |*b| worst = mathx.maxF(worst, b.breath(hero));
        return worst;
    }

    pub fn pierce(self: *Bed, blade: foe.Blade) bool {
        return foe.pierceGroup(self.live(), blade);
    }
    pub fn anyDied(self: *const Bed) bool {
        return foe.anyDied(self.liveConst());
    }
    pub fn soulsDropped(self: *const Bed) u32 {
        return foe.soulsDropped(self.liveConst(), SOULS);
    }
    pub fn totalHits(self: *const Bed) u32 {
        return foe.totalHits(self.liveConst());
    }
    pub fn aliveCount(self: *const Bed) u32 {
        return foe.aliveCount(self.liveConst());
    }
};

test "it is scenery until you walk up on it, and scenery again when you leave" {
    var b = Bloom.spawn(mathx.zero3, 0, 1.0, 0.3);
    try std.testing.expect(b.hidden());
    try std.testing.expectApproxEqAbs(@as(f32, 0), b.open, 1e-4);

    const dt = 1.0 / 60.0;
    const near = v3(0, 0, WAKE_R - 0.5);
    var t: f32 = 0;
    while (t < WAKE_DUR + 0.2) : (t += dt) b.update(dt, near, 400, .{});
    try std.testing.expect(!b.hidden());
    try std.testing.expect(b.open > 0.9);

    const far = v3(0, 0, WAKE_R + 6.0);
    t = 0;
    while (t < 3.0) : (t += dt) b.update(dt, far, 400, .{});
    try std.testing.expect(b.hidden());
}

test "NO BLOW AT ALL — the gas is the whole weapon, and it only runs while the thing is venting" {
    var b = Bloom.spawn(mathx.zero3, 0, 1.0, 0.2);
    const dt = 1.0 / 60.0;
    const at = v3(0, 0, 2.0);

    try std.testing.expectApproxEqAbs(@as(f32, 0), b.breath(at), 1e-6);

    var t: f32 = 0;
    var swellFrames: u32 = 0;
    var pourFrames: u32 = 0;
    var dosed: f32 = 0;
    while (t < WAKE_DUR + SWELL_DUR + POUR_DUR + 0.5) : (t += dt) {
        b.update(dt, at, 400, .{});
        if (b.state == .swell) {
            swellFrames += 1;
            try std.testing.expectApproxEqAbs(@as(f32, 0), b.breath(at), 1e-6);
        }
        if (b.state == .pour) pourFrames += 1;
        dosed += b.breath(at) * dt;
    }
    const swellSecs = @as(f32, @floatFromInt(swellFrames)) * dt;
    std.debug.print("\n  bloom: {d:.2} s of tell, then {d:.0} sleep over the pour against a {d:.0} meter\n", .{
        swellSecs, dosed, combat.ailRow(.sleep).max,
    });
    try std.testing.expect(swellSecs >= foe.TELL_MIN);
    try std.testing.expect(pourFrames > 0);
    try std.testing.expect(dosed > combat.ailRow(.sleep).max);
}

test "STEPPING OUT OF THE RING IS THE ANSWER, and it is not a small margin" {
    var b = Bloom.spawn(mathx.zero3, 0, 1.0, 0.4);
    const dt = 1.0 / 60.0;
    const inside = v3(0, 0, POUR_R - 0.6);
    const outside = v3(0, 0, POUR_R + 0.6);
    var t: f32 = 0;
    while (t < 20.0 and b.state != .pour) : (t += dt) b.update(dt, inside, 400, .{});
    try std.testing.expectEqual(State.pour, b.state);
    try std.testing.expect(b.breath(inside) > 0);
    try std.testing.expectApproxEqAbs(@as(f32, 0), b.breath(outside), 1e-6);

    var v = combat.Vitals.init(100, 50, 50);
    t = 0;
    while (t < POUR_DUR * 0.5) : (t += dt) {
        b.update(dt, inside, 400, .{});
        v.build(.sleep, b.breath(inside) * dt);
    }
    const half = v.ail(.sleep).meter;
    try std.testing.expect(!v.ailOn(.sleep));
    t = 0;
    while (t < 6.0) : (t += dt) _ = v.tickAils(dt);
    std.debug.print("  half a pour is {d:.0} sleep, and six seconds later {d:.0}\n", .{ half, v.ail(.sleep).meter });
    try std.testing.expect(half > 20);
    try std.testing.expectApproxEqAbs(@as(f32, 0), v.ail(.sleep).meter, 1e-4);
}

test "HITTING IT MID-POUR SHUTS THE GAS OFF — the one reward for going in after it" {
    var b = Bloom.spawn(mathx.zero3, 0, 1.0, 0.1);
    const dt = 1.0 / 60.0;
    const at = v3(0, 0, 1.5);
    b.debugPour();
    var t: f32 = 0;
    while (t < SWELL_DUR + 0.2) : (t += dt) b.update(dt, at, 400, .{});
    try std.testing.expectEqual(State.pour, b.state);
    try std.testing.expect(b.breath(at) > 0);

    b.stagger(true);
    b.update(dt, at, 400, .{});
    try std.testing.expectApproxEqAbs(@as(f32, 0), b.breath(at), 1e-6);
    try std.testing.expect(b.cd > POUR_CD * 0.9);
}

test "the bloom opens every petal away from the stamens without detaching from the swelling bulb" {
    var b = Bloom.spawn(mathx.zero3, 0, 1, 0.3);
    const bud = b.xf;
    b.open = 1;
    b.swell = 0.5;
    b.pose();
    for (PETAL_0..N) |i| {
        const hinge = foe.markOn(b.xf[BULB], REST[i]);
        try std.testing.expect(mathx.lenV(mathx.subV(hinge, foe.markOn(b.xf[i], mathx.zero3))) < 0.0001);
        try std.testing.expect(mathx.lenXZ(foe.markOn(b.xf[i], PETAL_TIP)) > mathx.lenXZ(foe.markOn(bud[i], PETAL_TIP)) + 0.1);
    }
}

test "the six lobes are SIX, not one plate — no two the same length or droop" {
    for (0..GILL_N) |i| {
        for (GILL_LEN[i + 1 ..]) |other| try std.testing.expect(GILL_LEN[i] != other);
        for (GILL_DROOP[i + 1 ..]) |other| try std.testing.expect(GILL_DROOP[i] != other);
    }
    var b = Bloom.spawn(mathx.zero3, 0, 1.0, 0.5);
    b.open = 1;
    b.pose();
    var lo: f32 = 1e9;
    var hi: f32 = -1e9;
    for (0..GILL_N) |i| {
        const tip = rl.math.vector3Transform(v3(0, 0, GILL_LEN[i] * H), b.xf[GILL_0 + i]);
        const joint = foe.markOn(b.xf[GILL_0 + i], mathx.zero3);
        const radial = mathx.subV(joint, foe.markOn(b.xf[STIPE_B], v3(0, GILL_Y, 0)));
        const arm = mathx.subV(tip, joint);
        try std.testing.expect(arm.y < 0 and arm.x * radial.x + arm.z * radial.z > 0);
        lo = mathx.minF(lo, tip.y);
        hi = mathx.maxF(hi, tip.y);
    }
    std.debug.print("  gill tips span {d:.3} m of height\n", .{hi - lo});
    try std.testing.expect(hi - lo > 0.05);
}
