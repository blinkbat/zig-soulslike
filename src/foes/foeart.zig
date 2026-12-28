const std = @import("std");
const rl = @import("raylib");
const m = @import("../core/mathx.zig");
const Builder = @import("../gfx/gfx.zig").Builder;
const V = rl.Vector3;
const C = rl.Color;
const v3 = m.v3;
const add = m.addV;
const sub = m.subV;
const scale = m.scaleV;

pub fn staffPalm(h: f32, grip: V, color: C) rl.Mesh {
    var b = Builder.figure();
    b.setMat(.plain);
    b.addCapsule(m.zero3, add(grip, v3(0.011 * h, 0, -0.010 * h)), 0.012 * h, 0.018 * h, 10, color);
    return b.toMesh();
}

pub fn curledFingers(b: *Builder, h: f32, grip: V, color: C, light: C) void {
    b.setMat(.plain);
    for (0..4) |i| {
        const y = (0.016 - 0.010 * @as(f32, @floatFromInt(i))) * h;
        const base = add(grip, v3(-0.012 * h, y, 0.010 * h));
        const joint = add(grip, v3(-0.016 * h, y, -0.012 * h));
        const tip = add(grip, v3(0.006 * h, y - 0.002 * h, -0.017 * h));
        b.addCapsule(base, joint, 0.006 * h, 0.0056 * h, 8, color);
        b.addCapsule(joint, tip, 0.0056 * h, 0.004 * h, 8, light);
    }
    b.addCapsule(add(grip, v3(0, 0.014 * h, 0.016 * h)), add(grip, v3(0.016 * h, -0.004 * h, 0)), 0.007 * h, 0.005 * h, 8, color);
}

pub fn glance(t: f32, seed: f32) f32 {
    const a = t + seed * 17.3;
    const signal = m.sinf(a * 1.7) + 0.53 * m.sinf(a * 2.61);
    return m.smoothstep(0.41, 0.93, signal) - 0.78 * m.smoothstep(0.46, 1.1, -signal);
}

pub fn plume(b: *Builder, root: V, bend: V, tip: V, half: V, base: C, edge: C) void {
    const ridge = scale(m.normVOr(m.crossV(half, sub(tip, root)), v3(0, 0, 1)), m.lenV(half) * 0.34);
    const axes = [_]V{ half, ridge, scale(half, -0.83), scale(ridge, -1) };
    var last: [4]V = undefined;
    var previous = base;
    for ([_]f32{ 0.38, 1.0, 0.78, 0.08 }, 0..) |width, j| {
        const t = @as(f32, @floatFromInt(j)) / 3.0;
        const at = m.lerpV(m.lerpV(root, bend, t), m.lerpV(bend, tip, t), t);
        const tint = m.lerpColor(base, edge, t * t);
        var row: [4]V = undefined;
        for (axes, 0..) |axis, i| row[i] = add(at, scale(axis, width));
        if (j > 0) {
            for (0..4) |i| {
                const k = (i + 1) % 4;
                const n = m.normVOr(m.crossV(sub(last[i], last[k]), sub(row[i], last[i])), axes[i]);
                b.quadFade(last[k], last[i], row[i], row[k], n, previous, tint);
            }
        }
        last = row;
        previous = tint;
    }
    const n = m.normVOr(sub(tip, bend), v3(0, 1, 0));
    b.quad(last[3], last[2], last[1], last[0], n, edge);
}

pub const Ruff = struct {
    count: usize,
    seed: u64,
    reach: f32,
    fall: f32,
    width: f32,
    sweep: f32 = 0,
};

pub fn ruff(b: *Builder, at: V, rx: f32, rz: f32, base: C, edge: C, cfg: Ruff) void {
    var rng = m.Rng.init(cfg.seed);
    const step = std.math.tau / @as(f32, @floatFromInt(cfg.count));
    for (0..cfg.count) |i| {
        const a = (@as(f32, @floatFromInt(i)) + rng.range(-0.24, 0.24)) * step;
        const x = m.sinf(a);
        const z = m.cosf(a);
        const root = add(at, v3(x * rx, 0, z * rz));
        const length = cfg.fall * rng.range(0.68, 1.25);
        const spread = cfg.reach * rng.range(0.72, 1.17);
        const half = scale(v3(z, rng.signed() * 0.21, -x), cfg.width * rng.range(0.71, 1.16));
        const bend = add(root, v3(x * spread * 0.96, -length * 0.18, z * spread * 0.96));
        const end = add(add(root, v3(x * spread, -length, z * spread)), scale(half, cfg.sweep + rng.signed() * 0.55));
        plume(b, root, bend, end, half, base, m.lerpColor(base, edge, rng.range(0.54, 1)));
    }
}

pub fn mottled(b: *Builder, at: V, radius: V, rings: i32, sides: i32, base: C, crest: C, frequency: f32) void {
    const start = b.vertCount();
    b.addBlob(at, radius, rings, sides, base);
    for (start..b.vertCount()) |i| {
        const p = b.pos.items[i * 3 ..][0..3];
        const x = (p[0] - at.x) / radius.x;
        const y = (p[1] - at.y) / radius.y;
        const z = (p[2] - at.z) / radius.z;
        const wave = m.sinf(frequency * x + 2.7 * z) * m.cosf(frequency * z - 3.1 * y);
        const mask = m.smoothstep(-0.94, 1.04, y + 0.58 * wave + 0.19 * m.sinf(13 * y + 9 * x));
        const tint = m.lerpColor(base, crest, mask);
        b.col.items[i * 4 ..][0..4].* = .{ tint.r, tint.g, tint.b, tint.a };
    }
}

test "plumage and skin hold their colour and silhouette between builds" {
    var a = Builder.figure();
    defer a.deinit();
    var b = Builder.figure();
    defer b.deinit();
    for ([_]*Builder{ &a, &b }) |mesh| {
        mottled(mesh, m.zero3, v3(1, 0.7, 1), 8, 11, rl.Color.black, rl.Color.white, 6);
        ruff(mesh, m.zero3, 0.89, 0.89, rl.Color.black, rl.Color.white, .{ .count = 17, .seed = 174, .reach = 0.35, .fall = 0.5, .width = 0.17 });
    }
    try std.testing.expectEqualSlices(f32, a.pos.items, b.pos.items);
    try std.testing.expectEqualSlices(u8, a.col.items, b.col.items);
    for (0..a.vertCount()) |i| {
        const n = a.nrm.items[i * 3 ..][0..3];
        try std.testing.expectApproxEqAbs(@as(f32, 1), m.lenV(v3(n[0], n[1], n[2])), 0.0001);
    }
}
