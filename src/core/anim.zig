
const std = @import("std");
const mathx = @import("mathx.zig");

pub const Ease = enum {
    linear,
    smooth,
    accel,
    decel,
    snap,
    hold,
};

/// ONE KEY on one channel: `t` is the fraction of the MOVE (0..1, ascending), `v` the channel's own unit (degrees, or a 0..1 fraction), `ease` how the track gets here from the key before it.
pub const Key = struct { t: f32, v: f32, ease: Ease = .smooth };

pub fn easeAt(e: Ease, f: f32) f32 {
    return switch (e) {
        .linear => f,
        .smooth => f * f * (3.0 - 2.0 * f),
        .accel => f * f,
        .decel => 1.0 - (1.0 - f) * (1.0 - f),
        .snap => 1.0 - std.math.pow(f32, 1.0 - f, 5.0),
        .hold => if (f >= 1.0) 1.0 else 0.0,
    };
}

const Seg = union(enum) {
    at: usize,
    into: struct { i: usize, f: f32 },
};

/// Which key `u` sits on, or how far into the segment ending at key `i`; `keys` is not empty.
fn locate(keys: anytype, u: f32) Seg {
    if (u <= keys[0].t) return .{ .at = 0 };
    if (u >= keys[keys.len - 1].t) return .{ .at = keys.len - 1 };
    var i: usize = 1;
    while (i < keys.len) : (i += 1) {
        if (u > keys[i].t) continue;
        const span = keys[i].t - keys[i - 1].t;
        return .{ .into = .{ .i = i, .f = if (span > 1e-6) mathx.clampF((u - keys[i - 1].t) / span, 0, 1) else 1.0 } };
    }
    return .{ .at = keys.len - 1 };
}

pub fn keyAt(keys: []const Key, u: f32) f32 {
    if (keys.len == 0) return 0;
    return switch (locate(keys, u)) {
        .at => |i| keys[i].v,
        .into => |s| keys[s.i - 1].v + (keys[s.i].v - keys[s.i - 1].v) * easeAt(keys[s.i].ease, s.f),
    };
}

pub fn Pose(comptime P: type) type {
    return struct {
        pub const Chan = @TypeOf((P{}).chan());
        pub const PoseKey = struct { t: f32, p: P, ease: Ease = .smooth };

        pub fn sample(keys: []const PoseKey, u: f32) Chan {
            if (keys.len == 0) return (P{}).chan();
            switch (locate(keys, u)) {
                .at => |i| return keys[i].p.chan(),
                .into => |s| {
                    const b = keys[s.i];
                    const blend = easeAt(b.ease, s.f);
                    var out: Chan = undefined;
                    for (&out, keys[s.i - 1].p.chan(), b.p.chan()) |*o, va, vb| o.* = va + (vb - va) * blend;
                    return out;
                },
            }
        }
    };
}

pub const Spring = struct {
    v: f32 = 0,
    vel: f32 = 0,

    /// `stiff` is how hard it is pulled (1/s^2-ish); `zeta` is the DAMPING RATIO — 1.0 is critical (arrives fast, never overshoots), below 1 overshoots and rings, above 1 is sluggish. Weight lives just under 1.
    pub fn step(self: *Spring, target: f32, stiff: f32, zeta: f32, dt: f32) f32 {
        const damp = 2.0 * zeta * @sqrt(mathx.maxF(stiff, 0));
        // **SUBSTEPPED**: a spring tracking a 200 ms strike has a natural period near 0.1 s, and integrating that in one frame-sized step lags visibly or detonates. `dt` is clamped, then walked in pieces small enough that 30 fps and 144 agree.
        const total = mathx.minF(dt, 1.0 / 30.0);
        const steps: u32 = @intFromFloat(@max(1.0, @ceil(total * 240.0)));
        const h = total / @as(f32, @floatFromInt(steps));
        var i: u32 = 0;
        while (i < steps) : (i += 1) {
            self.vel += (stiff * (target - self.v) - damp * self.vel) * h;
            self.v += self.vel * h;
        }
        return self.v;
    }
    pub fn stepAt(self: *Spring, target: f32, r: Rate, dt: f32) f32 {
        return self.step(target, r.stiff, r.zeta, dt);
    }
    pub fn set(self: *Spring, value: f32) void {
        self.v = value;
        self.vel = 0;
    }
};

/// THE PAIR A HAND-ROLLED `ease`/`settle` DAMPER MEANT, converted in ONE place: `stiff` is their product and `zeta` the damping ratio that follows.
pub const Rate = struct {
    stiff: f32,
    zeta: f32,

    pub fn eased(ease: f32, settle: f32) Rate {
        const stiff = ease * settle;
        return .{ .stiff = stiff, .zeta = ease / (2.0 * @sqrt(stiff)) };
    }
};

pub fn SpringBank(comptime CH: usize) type {
    return struct {
        const Self = @This();
        s: [CH]Spring = [_]Spring{.{}} ** CH,

        pub fn chase(self: *Self, target: *[CH]f32, stiff: f32, zeta: f32, comptime falloff: f32, dt: f32) void {
            const weights = comptime blk: {
                @setEvalBranchQuota(10000);
                var out: [CH]f32 = undefined;
                for (&out, 0..) |*w, i| w.* = std.math.pow(f32, falloff, @floatFromInt(i));
                break :blk out;
            };
            for (&self.s, 0..) |*sp, i| {
                target[i] = sp.step(target[i], stiff * weights[i], zeta, dt);
            }
        }
        pub fn seat(self: *Self, at: [CH]f32) void {
            for (&self.s, at) |*sp, v| sp.set(v);
        }
    };
}

test "A KEYED TRACK HOLDS AT BOTH ENDS, and a track that stops early holds its last pose" {
    const k = [_]Key{
        .{ .t = 0.0, .v = 10 },
        .{ .t = 0.4, .v = 90, .ease = .accel },
        .{ .t = 0.6, .v = 90, .ease = .hold },
        .{ .t = 0.7, .v = -40, .ease = .snap },
    };
    try std.testing.expectApproxEqAbs(@as(f32, 10), keyAt(&k, -1.0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 10), keyAt(&k, 0.0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 90), keyAt(&k, 0.4), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 90), keyAt(&k, 0.55), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -40), keyAt(&k, 0.7), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -40), keyAt(&k, 1.0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -40), keyAt(&k, 9.0), 1e-5);
    const quarter = keyAt(&k, 0.6 + (0.7 - 0.6) * 0.25);
    try std.testing.expect(quarter < 90 - (90 - -40) * 0.6);
    var prev = keyAt(&k, 0.0);
    var u: f32 = 0;
    while (u <= 0.4) : (u += 0.01) {
        const now = keyAt(&k, u);
        try std.testing.expect(now >= prev - 1e-4);
        prev = now;
    }
}

test "A SPRING ARRIVES, OVERSHOOTS AND SETTLES — the weight law, as a type rather than a reminder" {
    var s = Spring{};
    s.set(0);
    var peak: f32 = 0;
    var t: f32 = 0;
    const dt = 1.0 / 60.0;
    while (t < 2.0) : (t += dt) peak = @max(peak, s.step(100, 220, 0.55, dt));
    try std.testing.expect(peak > 104);
    try std.testing.expect(peak < 160);
    try std.testing.expectApproxEqAbs(@as(f32, 100), s.v, 2.0);

    var c = Spring{};
    c.set(0);
    var cpeak: f32 = 0;
    t = 0;
    while (t < 2.0) : (t += dt) cpeak = @max(cpeak, c.step(100, 220, 1.0, dt));
    try std.testing.expect(cpeak <= 100.5);

    var h = Spring{};
    h.set(0);
    _ = h.step(100, 900, 0.5, 0.5);
    try std.testing.expect(std.math.isFinite(h.v) and @abs(h.v) < 1000);
}

test "spring bank falloff matches runtime powers through a change of stiffness and direction" {
    const n = 20;
    inline for ([_]f32{ 0.78, 0.945, 0.98, 1.0 }) |falloff| {
        var bank = SpringBank(n){};
        var reference = [_]Spring{.{}} ** n;
        for ([_]f32{ 1.0 / 60.0, 1.0 / 144.0, 1.0 / 30.0, 0.1, 1.0 / 60.0 }, 0..) |dt, frame| {
            const stiff: f32 = if (frame < 2) 6500 else 1800;
            const goal: f32 = if (frame < 2) 90 else -30;
            var target = [_]f32{goal} ** n;
            bank.chase(&target, stiff, 0.74, falloff, dt);
            for (&reference, 0..) |*sp, i| {
                const k = stiff * std.math.pow(f32, falloff, @floatFromInt(i));
                try std.testing.expectEqual(sp.step(goal, k, 0.74, dt), target[i]);
                try std.testing.expectEqual(sp.vel, bank.s[i].vel);
            }
        }
    }
}

test "THE CHAIN LAGS OUTWARD — the tip arrives after the root, without anyone authoring the stagger" {
    var bank = SpringBank(3){};
    bank.seat(.{ 0, 0, 0 });
    const dt = 1.0 / 240.0;
    var reached = [_]f32{ -1, -1, -1 };
    var t: f32 = 0;
    while (t < 1.5) : (t += dt) {
        var target = [_]f32{ 100, 100, 100 };
        bank.chase(&target, 260, 0.62, 0.55, dt);
        for (target, 0..) |v, i| {
            if (reached[i] < 0 and v >= 60) reached[i] = t;
        }
    }
    for (reached) |r| try std.testing.expect(r > 0);
    try std.testing.expect(reached[0] < reached[1]);
    try std.testing.expect(reached[1] < reached[2]);
}
