const std = @import("std");
const rl = @import("raylib");
const gfx = @import("../gfx/gfx.zig");
const glsl = @import("../gfx/shaders.zig");
const mathx = @import("../core/mathx.zig");
const collision = @import("../core/collision.zig");
const props = @import("../props/props.zig");
const propbuild = @import("../props/propbuild.zig");
const propmason = @import("../props/propmason.zig");
const propfx = @import("../props/propfx.zig");
const art = @import("../props/propart.zig");
const proprock = @import("../props/proprock.zig");
const wf = @import("worldfmt.zig");

const caves = @import("caves.zig");
const cliffseat = @import("cliffseat.zig");
const chestmod = @import("../play/chest.zig");
const pickupmod = @import("../play/pickup.zig");
const restmod = @import("../play/rest.zig");
const foemod = @import("../foes/foe.zig");

/// THIS FILE, for the tests that read their own SOURCE. A stale copy does not fail — `readForTest` turns a missing path into `error.SkipZigTest`.
const SRC = "src/world/env.zig";

const v3 = mathx.v3;
const Kind = props.Kind;

pub const PLAY_INSET: f32 = 2.0;
pub const MAX_HALF: f32 = GRID_HALF + CELL - CLIFF_BOUND;

comptime {
    std.debug.assert(MAX_HALF >= wf.MAX_DECLARED_HALF);
}
const CLIFF_BOUND: f32 = 18.0;
/// A SKIRT SO THE HORIZON IS NOT AN EDGE, and no more: floor you can see and cannot walk is the map lying about its
/// own size. At 0.80 the shipped map drew 400 m of it. The 1000 m map keeps 60 m.
const GROUND_APRON: f32 = 0.12;
const GROUND_APRON_MIN: f32 = 60.0;

pub fn groundOut(half: f32) f32 {
    return half + mathx.maxF(GROUND_APRON_MIN, half * GROUND_APRON);
}

pub const GROUND_HALF: f32 = groundOut(wf.MAX_DECLARED_HALF);

comptime {
    // The flat path draws ONE quad built at this and scaled down, so the widest map a file may declare has to fit inside it with skirt left over.
    std.debug.assert(GROUND_HALF > wf.MAX_DECLARED_HALF);
}

const MAX_PROPS = 24576;
/// PROPS AND CLIFF STAMPS SHARE THIS. `MAX_CLIFF_SOLIDS` of face rock is appended after the props, so the cap has to clear both or a heavily cut map panics in `buildSolids`.
const MAX_SOLIDS = 16384;
pub const MAX_WARDS = 64;
pub const MAX_BREACHES = 32;
/// Seconds a breach takes to thin to nothing once opened; it stops being a wall on the first frame.
pub fn breachFade(b: props.Breach) f32 {
    return switch (b) {
        .illusion => 0.7,
        .cracked => 0.45,
        .vines => 0.6,
    };
}
/// WHAT OPENS A BREACH — all of them the hero's; a foe opens nothing.
pub const Key = enum { blade, roll, arrow, bomb };
/// **WRITTEN POSITIVELY, NOT AS AN EXCLUSION** — as `key != .burst` the illusion answered every key added afterwards by
/// silence, and the bomb would have opened a wall that is supposed to answer a TOUCH.
pub fn opens(b: props.Breach, key: Key) bool {
    return switch (b) {
        .illusion => key == .blade or key == .roll or key == .arrow,
        .cracked => key == .bomb,
        .vines => key == .blade,
    };
}
/// Metres past a fog gate a crossing puts him down — clear of the sheet AND of the prompt's own reach; `game.zig` asserts the second half.
pub const WARD_CLEAR: f32 = 1.30;
const MAX_SOLID_REFS = 4 * MAX_SOLIDS;
const MAX_DECKS = 512;
const MAX_CLIFF_SOLIDS = 2048;
const MAX_DECK_REFS = 4 * MAX_DECKS;

comptime {
    // A deck holds four refs only while it fits a 2x2 block of cells: the watchtower's boards are 9.4 m across a 16 m grid.
    var widest: f32 = 0;
    for (props.INFO) |row| {
        for (row.decks) |d| {
            if (d.r > widest) widest = d.r;
        }
    }
    std.debug.assert(2.0 * widest <= CELL);
}
const MAX_LIGHTS = 512;
const MAX_DRESSED = 64;

// 66 a side = 1056 m; with the cliff bound taken off its rim that is `MAX_HALF` 526 m of map, past `wf.MAX_DECLARED_HALF`.
const CELL: f32 = 16.0;
const GRID_N: usize = 66;
const GRID_SPAN: f32 = CELL * @as(f32, @floatFromInt(GRID_N));
const GRID_HALF: f32 = GRID_SPAN * 0.5;
const NCELL: usize = GRID_N * GRID_N;
const HALF_DIAG: f32 = @sqrt(0.5);
const CELL_CIRCUM: f32 = CELL * HALF_DIAG;

fn shadowBox() f32 {
    return gfx.shadowSpan * HALF_DIAG;
}

const LIGHT_REACH: f32 = 90.0;

/// Metres of alpha ramp inside EVERY distance cull — 1.4 s of sprint; at a tuft's 85 m reach it fades 0 → 31% of the sky.
const FADE_BAND: f32 = 7.0;

/// A light's place in the queue for one of the shader's 15 slots: metres from the eye to its SPHERE plus how far that sphere sits
/// outside the frame. BOTH TERMS MOVE SMOOTHLY; an in/out frustum test frees a slot the instant a light crosses the screen edge.
fn lightKey(view: *const View, wl: WorldLight) f32 {
    return mathx.lenV(mathx.subV(wl.base.pos, view.pos)) - wl.base.radius + view.outside(wl.base.pos);
}

/// THE CULL THAT BITES IS THE SLOT COUNT, NOT THE 90 M REACH: 367 lights stand in the shipping map for 15 slots. `cut` is the key of
/// the nearest light that MISSED a slot, so a band up to it lands the newcomer at zero and takes the one it displaced out at zero.
fn slotFade(k: f32, cut: f32) f32 {
    if (cut >= std.math.floatMax(f32)) return 1;
    return 1.0 - mathx.smoothstep(cut - FADE_BAND, cut, k);
}

pub const OCCL_MAX = 64;
const OCCL_IN: f32 = 0.16;
const OCCL_OUT: f32 = 0.34;
const FADE_SOLID: f32 = 0.999;
const EASE_ENDS = 0.3;
fn easeAt(u: f64) f64 {
    return EASE_ENDS + (1.0 - EASE_ENDS) * 4.0 * u * (1.0 - u);
}
fn easeShape(fade: f32) f32 {
    return @floatCast(easeAt(mathx.clampF((fade - OCCL_FLOOR) / (1.0 - OCCL_FLOOR), 0, 1)));
}
const EASE_NORM: f32 = blk: {
    @setEvalBranchQuota(40000);
    const N = 4096;
    var acc: f64 = 0;
    for (0..N) |i| acc += 1.0 / easeAt((@as(f64, @floatFromInt(i)) + 0.5) / N);
    break :blk @floatCast(acc / N);
};
const OCCL_FLOOR: f32 = 0.28;
const OCCL_MIN: f32 = 0.15;
const OCCL_FULL: f32 = 0.55;
/// The hero's own screen box, in metres.
const HERO_HALF_W: f32 = 0.42;
const HERO_HALF_H: f32 = 0.90;
const OCCL_SKIRT: f32 = 0.9;
const OCCL_GIRTH: f32 = 0.55;
/// 0.640·H on the 1.8 m stature. TESTED ON THE INSTANCE (`top * scale`), not the kind — the cover scatter stamps 0.72..1.38.
const OCCL_TALL: f32 = 1.15;
const OCCL_REACH: f32 = CELL;
const OCCL_DEPTH_BAND: f32 = 1.6;

/// Room for a corner where four dense cells meet: the fitted cliffs stand up ten to twenty-seven solids each where the old pair stood two. The shipped map's densest 2x2 measures 215 BEFORE any cliff stamp, and the test that watches it cannot build them (they need GL), so the margin here is the only guard.
pub const MAX_NEAR = 512;

const GROUND_Y: f32 = 0.01;

// The ground is a HEIGHTFIELD (`wf.Map.height`, 2.5 m lattice, sculpted in the editor).
const TCHUNK: usize = 16;
const TILES: usize = (wf.HEIGHT_N - 2) / (TCHUNK - 1) + 1;
const NTILES: usize = TILES * TILES;

pub const MAX_SLOPE = wf.MAX_SLOPE;
pub const STEP_UP = wf.STEP_UP;
pub const STEP_PROBE: f32 = 0.5;
const STEP_TAPS: usize = 4;
/// Metres a riser's landing is judged level across.
const TREAD_READ: f32 = 0.25;
/// How far under the lowest ground its box covers a collider still stands. A `Solid.y0` left at 0 was a floor at the DATUM, and every body and look on land under -0.55 m passed through it.
const SOLID_FOOT: f32 = 1.0;
comptime {
    // A body on a chamber floor stands at least a roof and a head under the land, and a surface collider over it may not reach down to him.
    if (SOLID_FOOT + STEP_UP >= caves.ROOF_MIN + caves.HEAD_MIN) @compileError("env: SOLID_FOOT reaches a chamber floor");
}

/// Metres anything on foot may wade — chest height, the thorax at 0.760·H on the 1.8 m rig. Written out rather than read off `hero.H` because env sits BELOW hero in the import graph.
pub const WADE_MAX: f32 = 1.37;

pub const HERO_R_PIN: f32 = 0.36;

fn digTone(metres: f32) f32 {
    return mathx.clampF(metres / WADE_MAX, 0, 1);
}

/// The sheet a body at the datum stands at: 0.045 m over the flat ground, so it shows on an unsculpted map.
const WATER_Y: f32 = 0.055;
pub const WATER_SKIM: f32 = WATER_Y - GROUND_Y;

/// A BODY'S SHEET: its `wf.Map.waterBase` plus the skim. Every reader of the water's height goes through here or `waterLevelAt`.
pub fn levelOf(base: wf.Hgt) f32 {
    return GROUND_Y + wf.heightOf(base) + WATER_SKIM;
}

/// The deepest lattice height the hero still wades (`WADE_MAX`) under a body at the DATUM; `dwellerFloorAt` is the same under the body at a point. Ground > Pool digs to it.
pub fn dwellerFloor() f32 {
    return @ceil((WATER_SKIM - WADE_MAX) / wf.HEIGHT_STEP) * wf.HEIGHT_STEP;
}

pub fn dwellerDepth() f32 {
    return WATER_SKIM - dwellerFloor();
}

var scratchIn: [wf.WATER_CELLS]f32 = undefined;
var scratchOut: [wf.WATER_CELLS]f32 = undefined;
var scratchPack: [wf.WATER_CELLS]u8 = undefined;
/// The wet cell each cell's outward distance was measured from, so a dry cell knows whose level it borders.
var scratchSrc: [wf.WATER_CELLS]u32 = undefined;
var stripBuf: [Env.MAX_STRIPS]Env.Strip = undefined;

/// Two-pass chamfer distance over the water lattice; `src` follows the nearest seed along.
fn chamfer(d: *[wf.WATER_CELLS]f32, src: ?*[wf.WATER_CELLS]u32) void {
    const N = wf.WATER_N;
    const D1: f32 = 1.0;
    const D2: f32 = 1.41421356;
    const R = struct {
        fn relax(dd: *[wf.WATER_CELLS]f32, ss: ?*[wf.WATER_CELLS]u32, i: usize, j: usize, k: f32) void {
            if (dd[j] + k < dd[i]) {
                dd[i] = dd[j] + k;
                if (ss) |s| s[i] = s[j];
            }
        }
    };
    var z: usize = 0;
    while (z < N) : (z += 1) {
        var x: usize = 0;
        while (x < N) : (x += 1) {
            const i = z * N + x;
            if (z > 0) {
                R.relax(d, src, i, i - N, D1);
                if (x > 0) R.relax(d, src, i, i - N - 1, D2);
                if (x + 1 < N) R.relax(d, src, i, i - N + 1, D2);
            }
            if (x > 0) R.relax(d, src, i, i - 1, D1);
        }
    }
    var zb: usize = N;
    while (zb > 0) {
        zb -= 1;
        var xb: usize = N;
        while (xb > 0) {
            xb -= 1;
            const i = zb * N + xb;
            if (zb + 1 < N) {
                R.relax(d, src, i, i + N, D1);
                if (xb > 0) R.relax(d, src, i, i + N - 1, D2);
                if (xb + 1 < N) R.relax(d, src, i, i + N + 1, D2);
            }
            if (xb + 1 < N) R.relax(d, src, i, i + 1, D1);
        }
    }
}

pub fn packLiquid(edge: u8, kind: u8) u8 {
    const e: u8 = @min(edge, wf.Edge.N - 1) & glsl.EDGE_MASK;
    const k: u8 = @min(kind, wf.Liquid.N - 1) & glsl.LIQUID_MASK;
    return e | (k << glsl.LIQUID_SHIFT);
}

comptime {
    std.debug.assert(wf.Edge.N <= glsl.EDGE_MASK + 1);
    std.debug.assert(wf.Liquid.N <= glsl.LIQUID_MASK + 1);
    std.debug.assert((glsl.LIQUID_MASK << glsl.LIQUID_SHIFT) | glsl.EDGE_MASK <= 255);
}

fn coastBand(e: wf.Edge) f32 {
    return switch (e) {
        .blend => 3.2,
        .natural => 1.0,
        .frayed => 1.6,
        .jagged => 0.55,
        .straight => 0.3,
        .tiled => 0.3,
        .scallop => 1.2,
        .speckle => 2.2,
    };
}

pub const Site = struct {
    pos: rl.Vector3,
    yaw: f32,
    scale: f32,
    op: u16,
};

pub const Prop = struct {
    kind: Kind,
    pos: rl.Vector3,
    yaw: f32,
    scale: f32,
    lean: f32 = 0,
    leanDir: f32 = 0,
    op: u16 = 0,
    /// Its slot in `wardProps` PLUS ONE, 0 for everything else — the same number `collision.Solid.ward` carries.
    ward: u8 = 0,
    /// Its slot in `breachProps` PLUS ONE, 0 for everything else.
    breach: u8 = 0,
    fade: f32 = 1,
    fadeTo: f32 = 1,
    gone: bool = false,
    shrink: f32 = 1,
    rise: f32 = 0,
    /// 0 standing, 1 gone: the alpha an illusory wall has lost, kept apart from `shrink` so the face fades in place instead of sinking.
    dissolve: f32 = 0,
    /// Planted on a chamber floor. The editor's cutaway hides a SURFACE prop standing over an open cell.
    under: bool = false,
};

pub const WorldDeck = struct {
    x: f32,
    z: f32,
    r: f32,
    y: f32,
    hole: bool,
    /// A FLIGHT: `run` metres from (`x`,`z`) along (`ax`,`az`), rising `rise` in `treads` level steps,
    /// `halfW` wide. `run` 0 is a disc at `y`.
    run: f32 = 0,
    ax: f32 = 0,
    az: f32 = 0,
    rise: f32 = 0,
    halfW: f32 = 0,
    treads: u32 = 0,

    fn floorAt(d: WorldDeck, x: f32, z: f32) ?f32 {
        if (d.run <= 0) return if (inDisc(d, x, z)) d.y else null;
        const dx = x - d.x;
        const dz = z - d.z;
        const t = dx * d.ax + dz * d.az;
        const s = -dx * d.az + dz * d.ax;
        if (t < -0.05 or t > d.run + 0.05 or @abs(s) > d.halfW) return null;
        const n: f32 = @floatFromInt(@max(d.treads, 1));
        const k = mathx.clampF(@floor(t / (d.run / n)), 0, n - 1);
        return d.y + (k + 1) * (d.rise / n);
    }
};

pub const Rung = struct {
    foot: rl.Vector3,
    axis: rl.Vector3,
    yaw: f32,
    run: f32,
    scale: f32,
};

pub fn runOf(pr: *const Prop, nfo: *const props.Info) f32 {
    if (nfo.stack > 0 and pr.rise > 0) return pr.rise;
    return nfo.top * pr.scale;
}

pub fn flightRun(pr: *const Prop, nfo: *const props.Info) f32 {
    const fl = nfo.flight orelse return 0;
    if (nfo.stack <= 0 or pr.rise <= 0) return 0;
    return pr.rise * fl.run / nfo.stack;
}

/// The culling sphere about the prop's foot: a ladder's mesh is 2.4 m and its run can be twelve.
pub fn reachOf(pr: *const Prop, nfo: *const props.Info) f32 {
    const b = nfo.bound * pr.scale;
    if (nfo.stack > 0 and pr.rise > 0) return pr.rise + flightRun(pr, nfo) + b;
    return b;
}

pub fn pickSphere(pr: *const Prop, nfo: *const props.Info) struct { c: rl.Vector3, r: f32 } {
    const half = runOf(pr, nfo) * 0.5;
    const sw = leanSwing(pr, half);
    return .{
        .c = v3(pr.pos.x + sw.x, pr.pos.y + half, pr.pos.z + sw.z),
        .r = @max(reachOf(pr, nfo) * 0.5, 0.35),
    };
}

pub const MAX_SECTIONS: u32 = 64;
pub fn sectionsIn(rise: f32, seg: f32) u32 {
    if (seg <= 1e-3 or !std.math.isFinite(rise)) return 1;
    const n: i32 = @intFromFloat(@round(mathx.clampF(rise / seg, 1, @as(f32, MAX_SECTIONS))));
    return @intCast(@max(n, 1));
}

pub fn snapRise(kind: Kind, scale: f32, rise: f32) f32 {
    const nfo = props.info(kind);
    if (nfo.stack <= 0 or rise <= 0) return 0;
    const seg = nfo.stack * scale;
    return @as(f32, @floatFromInt(sectionsIn(rise, seg))) * seg;
}

// A prop can stand OFF PLUMB: `lean` degrees toward `leanDir`, measured like every yaw here — (cos d, −sin d).

fn leanToward(dirDeg: f32) rl.Vector3 {
    const a = mathx.radians(dirDeg);
    return v3(mathx.cosf(a), 0, -mathx.sinf(a));
}

fn leanAxis(dirDeg: f32) rl.Vector3 {
    return mathx.perpXZ(leanToward(dirDeg));
}

pub fn leanOffsetAt(lean: f32, dirDeg: f32, up: f32) rl.Vector3 {
    if (lean == 0) return mathx.zero3;
    const s = mathx.sinf(mathx.radians(lean)) * up;
    const d = leanToward(dirDeg);
    return v3(d.x * s, 0, d.z * s);
}

fn leanSwing(pr: *const Prop, up: f32) rl.Vector3 {
    return leanOffsetAt(pr.lean, pr.leanDir, up);
}

fn inDisc(d: WorldDeck, x: f32, z: f32) bool {
    const dx = x - d.x;
    const dz = z - d.z;
    return dx * dx + dz * dz < d.r * d.r;
}

pub const LADDER_GRAB: f32 = 1.2;

const STAGE_SECTIONS: f32 = 5;

pub const LADDER_PROUD: f32 = 1.00;
comptime {
    if (props.info(.ladder).stack >= LADDER_PROUD + STEP_UP) @compileError("env: the ladder's section is coarser " ++
        "than the band `ladderExit` accepts — there are lip heights no run can serve");
}

const FIELD_FLOOR: f32 = 0.35;

const SOLID_PROBE_Y: f32 = 0.2;
const SOLID_PROBE_M: f32 = 0.35;

pub fn groundY() f32 {
    return GROUND_Y;
}

const WorldLight = struct { base: gfx.Light, flicker: f32, phase: f32, prop: u32 };

const Pool = struct { pos: rl.Vector3, radius: f32 };

const Index = struct {
    start: [NCELL + 1]u32 = [_]u32{0} ** (NCELL + 1),
    items: [MAX_PROPS]u32 = undefined,
    bound: [NCELL]f32 = [_]f32{0} ** NCELL,
    view: [NCELL]f32 = [_]f32{0} ** NCELL,
    top: [NCELL]f32 = [_]f32{0} ** NCELL,
    // …and the cell's VERTICAL extent: the per-cell reject is a sphere about the cell's centre.
    ylo: [NCELL]f32 = [_]f32{0} ** NCELL,
    yhi: [NCELL]f32 = [_]f32{0} ** NCELL,

    fn cellAt(idx: *const Index, c: usize) rl.Vector3 {
        var centre = cellCentre(c);
        centre.y = (idx.ylo[c] + idx.yhi[c]) * 0.5;
        return centre;
    }

    fn cellSeen(idx: *const Index, c: usize, vw: *const View) bool {
        const vspan = (idx.yhi[c] - idx.ylo[c]) * 0.5;
        return vw.visible(idx.cellAt(c), CELL_CIRCUM + idx.bound[c] + vspan, idx.view[c]);
    }
};

/// The ceiling on `View.floor` for the flora pass. 180 m from a boom 55 m back is 125 m of carpet ahead of the subject, past anything play reaches.
pub const FLORA_FLOOR: f32 = 180.0;

pub const View = struct {
    pos: rl.Vector3,
    n: [4]rl.Vector3,
    /// Metres every per-kind view distance is lifted to, so what culls is the frustum and the far clip. 0 in play. Ground cover is capped at `FLORA_FLOOR`.
    floor: f32 = 0,

    pub fn fromCamera(cam: rl.Camera3D, aspect: f32) View {
        const fwd = mathx.normV(mathx.subV(cam.target, cam.position));
        const right = mathx.normV(cross(fwd, cam.up));
        const up = cross(right, fwd);
        const vf = mathx.radians(cam.fovy) * 0.5 + mathx.radians(2.5);
        const hf = std.math.atan(@tan(mathx.radians(cam.fovy) * 0.5) * aspect) + mathx.radians(2.5);
        const cv = mathx.cosf(vf);
        const sv = mathx.sinf(vf);
        const chz = mathx.cosf(hf);
        const shz = mathx.sinf(hf);
        const dl = mathx.addV(mathx.scaleV(fwd, chz), mathx.scaleV(right, -shz));
        const dr = mathx.addV(mathx.scaleV(fwd, chz), mathx.scaleV(right, shz));
        const dt = mathx.addV(mathx.scaleV(fwd, cv), mathx.scaleV(up, sv));
        const db = mathx.addV(mathx.scaleV(fwd, cv), mathx.scaleV(up, -sv));
        return .{ .pos = cam.position, .n = .{
            inward(up, dl, fwd),
            inward(up, dr, fwd),
            inward(right, dt, fwd),
            inward(right, db, fwd),
        } };
    }

    /// 1 solid, 0 AT THE CULL EDGE. Off the same `far` as `visible`, so it reaches zero exactly where the draw stops.
    pub fn nearness(self: *const View, c: rl.Vector3, rad: f32, maxDist: f32) f32 {
        const far = mathx.maxF(maxDist, self.floor) + rad;
        const inner = far - FADE_BAND;
        const d = mathx.subV(c, self.pos);
        const d2 = d.x * d.x + d.y * d.y + d.z * d.z;
        if (d2 <= inner * inner) return 1;
        return 1.0 - mathx.smoothstep(inner, far, @sqrt(d2));
    }

    /// Metres the point sits outside the frame, 0 anywhere inside it — `visible`'s four planes read as a distance.
    pub fn outside(self: *const View, c: rl.Vector3) f32 {
        const d = mathx.subV(c, self.pos);
        var worst: f32 = 0;
        for (self.n) |nn| worst = mathx.maxF(worst, -(nn.x * d.x + nn.y * d.y + nn.z * d.z));
        return worst;
    }

    pub fn visible(self: *const View, c: rl.Vector3, rad: f32, maxDist: f32) bool {
        const d = mathx.subV(c, self.pos);
        const far = mathx.maxF(maxDist, self.floor) + rad;
        if (d.x * d.x + d.y * d.y + d.z * d.z > far * far) return false;
        for (self.n) |nn| {
            if (nn.x * d.x + nn.y * d.y + nn.z * d.z < -rad) return false;
        }
        return true;
    }
};

pub const Cull = union(enum) {
    view: View,
    sun: rl.Vector3,

    fn propNear(self: *const Cull, pr: *const Prop, nfo: *const props.Info) ?f32 {
        const bound = reachOf(pr, nfo);
        switch (self.*) {
            .view => |*vw| {
                if (!vw.visible(pr.pos, bound, nfo.view)) return null;
                return vw.nearness(pr.pos, bound, nfo.view);
            },
            .sun => |focus| return if (castsInto(focus, pr.pos, bound, runOf(pr, nfo))) 1 else null,
        }
    }
};

var envBuilt = false;

var modelStamp: [props.NK]usize = [_]usize{0} ** props.NK;
var modelWatch = false;

var terrainBuilds: usize = 0;
var waterBuilds: usize = 0;
var soilBuilds: usize = 0;

pub fn terrainBuildCount() usize {
    return terrainBuilds;
}

pub fn soilBuildCount() usize {
    return soilBuilds;
}

pub fn waterBuildCount() usize {
    return waterBuilds;
}

/// AN `Env` WITH NO GPU IN IT: `ground` and `models` are the only two fields with no default, so a third is a compile error at every caller.
pub fn blankForTest(e: *Env) void {
    e.* = .{ .ground = undefined, .models = undefined };
}

pub const Env = struct {
    ground: rl.Model,
    models: [props.NK]rl.Model,
    veils: [props.NK]?rl.Model = [_]?rl.Model{null} ** props.NK,
    stows: [props.NK]?rl.Model = [_]?rl.Model{null} ** props.NK,
    stowed: bool = false,
    dressItems: [MAX_DRESSED]u32 = undefined,
    ndress: usize = 0,
    chestItems: [chestmod.CAP]u32 = undefined,
    nchests: usize = 0,
    pickupItems: [pickupmod.CAP]u32 = undefined,
    npickups: usize = 0,
    restItems: [restmod.CAP]u32 = undefined,
    nrests: usize = 0,
    /// THE PROPS A CUT-FACE STATION CAN BE REFUSED BY — climbs, flights and seated cliff pieces. Derived in `indexProps`: asked per
    /// station, a rebuild of the shipped map walked the whole prop list twice at each of ~4,700 stations over 729 tiles.
    faceSkip: [MAX_PROPS]u32 = undefined,
    nfaceSkip: usize = 0,
    /// What the tiles were last built against besides height and caves; false until the first full build.
    tilesKept: bool = false,
    faceSig: u64 = 0,
    tileWater: [wf.WATER_CELLS]u8 = undefined,
    tileWaterEdge: [wf.WATER_CELLS]u8 = undefined,
    tileWaterBase: [wf.WATER_CELLS]wf.Hgt = undefined,
    scene: ?*gfx.Scene = null,
    /// `spawnProtos`' batch until `adoptProtos` uploads it — which the first tile build does while its own jobs run.
    protoBake: ?*gfx.Batch = null,
    props: [MAX_PROPS]Prop = undefined,
    nprops: usize = 0,
    /// How many props each op placed, by op slot; `MAX_PROPS` fits a `u16` with room and the add saturates.
    opOwned: [wf.MAX_OPS]u16 = [_]u16{0} ** wf.MAX_OPS,
    opsCapped: usize = 0,
    lightsCapped: usize = 0,
    solid_buf: [MAX_SOLIDS]collision.Solid = undefined,
    nsolids: usize = 0,
    /// THE FOG GATES, in the order `buildSolids` met them; `collision.Solid.ward` is a slot here PLUS ONE, so 0 can mean "an ordinary solid".
    wardProps: [MAX_WARDS]u32 = undefined,
    wardSolid0: [MAX_WARDS]u32 = undefined,
    wardSolidN: [MAX_WARDS]u8 = [_]u8{0} ** MAX_WARDS,
    nwards: usize = 0,
    wardIn: [MAX_WARDS]bool = [_]bool{false} ** MAX_WARDS,
    wardShut: [MAX_WARDS]bool = [_]bool{false} ** MAX_WARDS,
    /// 1 while it stands, running to 0 once the fight it sealed is over. At 0 the gate is GONE, and `eachSolid` is where that is enforced.
    wardLife: [MAX_WARDS]f32 = [_]f32{1} ** MAX_WARDS,
    /// THE BREACHES — illusory walls, cracked walls, vine curtains — in the order `buildSolids` met them; `collision.Solid.breach` is a slot here PLUS ONE.
    breachProps: [MAX_BREACHES]u32 = undefined,
    breachSolid0: [MAX_BREACHES]u32 = undefined,
    breachSolidN: [MAX_BREACHES]u8 = [_]u8{0} ** MAX_BREACHES,
    nbreaches: usize = 0,
    /// 1 while it stands; anything under 1 is no longer a wall, and at 0 it is not drawn.
    breachLife: [MAX_BREACHES]f32 = [_]f32{1} ** MAX_BREACHES,
    stx: Index = .{},
    flx: Index = .{},
    occl: [OCCL_MAX]u32 = undefined,
    noccl: usize = 0,
    sgrid_start: [NCELL + 1]u32 = [_]u32{0} ** (NCELL + 1),
    sgrid_items: [MAX_SOLID_REFS]u32 = undefined,
    deck_buf: [MAX_DECKS]WorldDeck = undefined,
    ndecks: usize = 0,
    dgrid_start: [NCELL + 1]u32 = [_]u32{0} ** (NCELL + 1),
    dgrid_items: [MAX_DECK_REFS]u32 = undefined,
    lights: [MAX_LIGHTS]WorldLight = undefined,
    nlights: usize = 0,
    pools: [8]Pool = undefined,
    npools: usize = 0,
    waterSheet: rl.Model = undefined,
    waterField: [wf.WATER_CELLS]u8 = [_]u8{gfx.WATER_SHORE} ** wf.WATER_CELLS,
    waterEdgeField: [wf.WATER_CELLS]u8 = [_]u8{@intFromEnum(wf.Edge.natural)} ** wf.WATER_CELLS,
    waterAny: bool = false,
    waterHalf: f32 = 0,
    waterSrc: [wf.WATER_CELLS]u8 = [_]u8{0} ** wf.WATER_CELLS,
    soilSrc: [wf.SOIL_CELLS]u8 = [_]u8{0} ** wf.SOIL_CELLS,
    soilCovSrc: [wf.SOIL_CELLS]u8 = [_]u8{0} ** wf.SOIL_CELLS,
    soilEdgeSrc: [wf.SOIL_CELLS]u8 = [_]u8{0} ** wf.SOIL_CELLS,
    soilReady: bool = false,
    soilHalf: f32 = 0,
    waterEdgeSrc: [wf.WATER_CELLS]u8 = [_]u8{0} ** wf.WATER_CELLS,
    waterKindSrc: [wf.WATER_CELLS]u8 = [_]u8{0} ** wf.WATER_CELLS,
    waterHgtSrc: [wf.HEIGHT_CELLS]wf.Hgt = [_]wf.Hgt{wf.HEIGHT_ZERO} ** wf.HEIGHT_CELLS,
    /// The bake reads `heightAt`, which steps at a flagged cell.
    waterCliffSrc: [wf.HEIGHT_CELLS]u8 = [_]u8{wf.CLIFF_NONE} ** wf.HEIGHT_CELLS,
    waterBaseSrc: [wf.WATER_CELLS]wf.Hgt = [_]wf.Hgt{wf.HEIGHT_ZERO} ** wf.WATER_CELLS,
    /// Every cell's level base, dry cells taking the nearest wet cell's, so a foot on the bank and the shore fade read the pool's own sheet.
    waterBaseField: [wf.WATER_CELLS]wf.Hgt = [_]wf.Hgt{wf.HEIGHT_ZERO} ** wf.WATER_CELLS,
    waterReady: bool = false,
    waterSheetBuilt: bool = false,
    mapHalf: f32 = wf.DEFAULT_HALF,
    heightField: [wf.HEIGHT_CELLS]wf.Hgt = [_]wf.Hgt{wf.HEIGHT_ZERO} ** wf.HEIGHT_CELLS,
    cliffField: [wf.HEIGHT_CELLS]u8 = [_]u8{wf.CLIFF_NONE} ** wf.HEIGHT_CELLS,
    heightHalf: f32 = wf.DEFAULT_HALF,
    heightAny: bool = false,
    tiles: [NTILES]rl.Model = undefined,
    tileBuilt: [NTILES]bool = [_]bool{false} ** NTILES,
    /// The cliff faces of the same tile, kept APART from it: drawn with `groundMode` off and `Mat.stone`.
    faces: [NTILES]rl.Model = undefined,
    faceBuilt: [NTILES]bool = [_]bool{false} ** NTILES,
    /// What the faces CAST: a plate set `FACE_SHADOW_IN` behind each cut, depth pass only.
    casters: [NTILES]rl.Model = undefined,
    casterBuilt: [NTILES]bool = [_]bool{false} ** NTILES,
    tileMid: [NTILES]rl.Vector3 = [_]rl.Vector3{mathx.zero3} ** NTILES,
    tileRad: [NTILES]f32 = [_]f32{0} ** NTILES,
    tileH: [NTILES]f32 = [_]f32{0} ** NTILES,
    /// The stamped rock's colliders (`faceStamp`), tagged by tile; `buildSolids` appends them after the props'.
    cliffSolids: [MAX_CLIFF_SOLIDS]collision.Solid = undefined,
    cliffSolidTile: [MAX_CLIFF_SOLIDS]u16 = undefined,
    ncliffSolids: usize = 0,
    caveCovSrc: [wf.CAVE_CELLS]u8 = [_]u8{0} ** wf.CAVE_CELLS,
    caveFloorSrc: [wf.CAVE_CELLS]u8 = [_]u8{wf.CAVE_H_ZERO} ** wf.CAVE_CELLS,
    caveRoofSrc: [wf.CAVE_CELLS]u8 = [_]u8{wf.CAVE_H_ZERO} ** wf.CAVE_CELLS,
    caveRoofShade: [wf.CAVE_CELLS]u8 = [_]u8{wf.CAVE_H_ZERO} ** wf.CAVE_CELLS,
    caveHalf: f32 = wf.DEFAULT_HALF,
    caveAny: bool = false,
    shelterReady: bool = false,
    /// The roof the SHADER reads: the ceiling height where there is one, and 0 where the roof is through the hill. Cut here, because the fragment has no terrain height to test against.
    caveShelterSrc: [wf.CAVE_CELLS]u8 = [_]u8{0} ** wf.CAVE_CELLS,
    shells: [NTILES]rl.Model = undefined,
    shellBuilt: [NTILES]bool = [_]bool{false} ** NTILES,
    roofs: [NTILES]rl.Model = undefined,
    roofBuilt: [NTILES]bool = [_]bool{false} ** NTILES,
    waterfalls: [NTILES]rl.Model = undefined,
    waterfallBuilt: [NTILES]bool = [_]bool{false} ** NTILES,
    /// The same tile with the hill taken off every chamber, not just the mouths — the editor's cutaway, built only where there is a cave to look into.
    cutaways: [NTILES]rl.Model = undefined,
    cutawayBuilt: [NTILES]bool = [_]bool{false} ** NTILES,
    /// The tile's cliff plates MINUS the ones standing over a chamber. Without it a cutaway leaves a face hanging in the air over the hole it just opened.
    cutFaces: [NTILES]rl.Model = undefined,
    cutFaceBuilt: [NTILES]bool = [_]bool{false} ** NTILES,
    /// Whether the cutaway drops any plate in this tile AT ALL — a tile whose every plate stands over a chamber builds no model and must still draw nothing.
    cutFaceCut: [NTILES]bool = [_]bool{false} ** NTILES,
    skirt: rl.Model = undefined,
    skirtBuilt: bool = false,
    stat_draws: u32 = 0,
    stat_cells: u32 = 0,

    /// Every kind's meshes onto `bake`; `adoptProtos` waits and uploads. `build` and `replay` may run between, and read no prototype.
    pub fn spawnProtos(self: *Env, bake: *gfx.Batch, shader: rl.Shader) void {
        self.protoBake = bake;
        for (0..props.NK) |k| bake.spawn(buildKind, .{ self, shader, k });
    }

    pub fn adoptProtos(self: *Env) void {
        const bake = self.protoBake orelse return;
        self.protoBake = null;
        bake.wait();
        gfx.uploadAll(&self.models);
        gfx.uploadAll(&self.veils);
        gfx.uploadAll(&self.stows);
        self.watchModels();
    }

    pub fn build(self: *Env, scene: *gfx.Scene) void {
        if (envBuilt) @panic("env: build ran twice — every prototype, tile and sheet the first run made is stranded");
        envBuilt = true;
        self.scene = scene;
        const shader = scene.shader;
        self.ground = terrain(shader, GROUND_HALF);
        self.waterSheet = waterQuad(shader, GROUND_HALF);
        self.waterSheetBuilt = true;
        self.clearPlacement();
        self.ncliffSolids = 0;
        self.ndress = 0;
        self.nchests = 0;
        self.npickups = 0;
        self.nrests = 0;
        self.nfaceSkip = 0;
        self.tilesKept = false;
        self.stx = .{};
        self.flx = .{};
        self.stat_draws = 0;
        self.stat_cells = 0;
        self.stowed = false;
        self.waterAny = false;
        self.waterHalf = 0;
        self.waterReady = false;
        self.soilReady = false;
        self.ndecks = 0;
        @memset(&self.sgrid_start, 0);
        @memset(&self.dgrid_start, 0);
        // `Game` is created UNINITIALISED and `build` is the only thing that zeroes `Env`, so every array that gates an `unloadModel` is reset HERE or the first `dropTile` frees a wild pointer.
        self.tileBuilt = [_]bool{false} ** NTILES;
        self.faceBuilt = [_]bool{false} ** NTILES;
        self.casterBuilt = [_]bool{false} ** NTILES;
        self.shellBuilt = [_]bool{false} ** NTILES;
        self.roofBuilt = [_]bool{false} ** NTILES;
        self.waterfallBuilt = [_]bool{false} ** NTILES;
        // `replay` asks `caveStale` BEFORE `adoptCave` writes these, and on a flat map `heightStale` is false, so the `or` does not short-circuit past an unassigned `caveAny` read out of malloc.
        self.caveCovSrc = [_]u8{0} ** wf.CAVE_CELLS;
        self.caveFloorSrc = [_]u8{wf.CAVE_H_ZERO} ** wf.CAVE_CELLS;
        self.caveRoofSrc = [_]u8{wf.CAVE_H_ZERO} ** wf.CAVE_CELLS;
        self.caveShelterSrc = [_]u8{0} ** wf.CAVE_CELLS;
        self.caveHalf = wf.DEFAULT_HALF;
        self.caveAny = false;
        self.shelterReady = false;
        self.caveRoofShade = [_]u8{wf.CAVE_H_ZERO} ** wf.CAVE_CELLS;
        self.cutawayBuilt = [_]bool{false} ** NTILES;
        self.cutFaceBuilt = [_]bool{false} ** NTILES;
        self.cutFaceCut = [_]bool{false} ** NTILES;
        self.tileRad = [_]f32{0} ** NTILES;
        self.tileH = [_]f32{0} ** NTILES;
        self.tileMid = [_]rl.Vector3{mathx.zero3} ** NTILES;
        self.skirtBuilt = false;
        self.heightField = [_]wf.Hgt{wf.HEIGHT_ZERO} ** wf.HEIGHT_CELLS;
        self.cliffField = [_]u8{wf.CLIFF_NONE} ** wf.HEIGHT_CELLS;
        self.heightHalf = wf.DEFAULT_HALF;
        self.heightAny = false;
    }

    fn buildKind(self: *Env, shader: rl.Shader, k: usize) void {
        const row = props.INFO[k];
        self.models[k] = row.build(shader);
        self.veils[k] = if (row.veil) |mesh| mesh(shader) else null;
        self.stows[k] = if (row.stow) |mesh| mesh(shader) else null;
    }

    /// Fields first, then the props, then the tiles: `faceStamp` asks where the ladders and flights stand.
    pub fn replay(self: *Env, m: *const wf.Map) void {
        self.mapHalf = m.half;
        self.uploadSoil(m);
        self.uploadWater(m);
        const fresh = self.refreshFields(m);
        self.materialize(m);
        if (fresh or (self.tilesKept and self.faceSignature() != self.faceSig)) {
            self.rebuildTerrain();
        } else if (self.tilesKept) self.rewetTiles();
        self.checkModels("replay");
    }

    fn faceSignature(self: *const Env) u64 {
        var h = std.hash.Wyhash.init(0);
        for (self.faceSkip[0..self.nfaceSkip]) |i| {
            const pr = &self.props[i];
            h.update(std.mem.asBytes(&pr.kind));
            h.update(std.mem.asBytes(&pr.pos));
            h.update(std.mem.asBytes(&pr.yaw));
            h.update(std.mem.asBytes(&pr.scale));
            h.update(std.mem.asBytes(&pr.rise));
        }
        return h.final();
    }

    fn keepTileInputs(self: *Env) void {
        self.faceSig = self.faceSignature();
        self.tileWater = self.waterField;
        self.tileWaterEdge = self.waterEdgeField;
        self.tileWaterBase = self.waterBaseField;
        self.tilesKept = true;
    }

    /// The water cells whose painted field moved since the tiles were built, as `[x0, z0, x1, z1]`.
    fn wetBox(self: *const Env) ?[4]usize {
        const N = wf.WATER_N;
        var box = [4]usize{ N, N, 0, 0 };
        for (0..N * N) |i| {
            if (self.waterField[i] == self.tileWater[i] and self.waterEdgeField[i] == self.tileWaterEdge[i] and
                self.waterBaseField[i] == self.tileWaterBase[i]) continue;
            box = .{ @min(box[0], i % N), @min(box[1], i / N), @max(box[2], i % N), @max(box[3], i / N) };
        }
        return if (box[0] > box[2]) null else box;
    }

    fn rewetTiles(self: *Env) void {
        const box = self.wetBox() orelse return;
        self.keepTileInputs();
        if (!self.tiled()) return;
        const cw = 2 * self.waterHalf / @as(f32, @floatFromInt(wf.WATER_N));
        const step = self.lattice();
        const last: f32 = @floatFromInt(wf.HEIGHT_N - 1);
        const tile = struct {
            fn of(cell: usize, sign: f32, wcw: f32, whalf: f32, hhalf: f32, hstep: f32, hlast: f32) usize {
                const at = -whalf + (@as(f32, @floatFromInt(cell)) + 0.5 + sign) * wcw;
                return tileOf(@intFromFloat(mathx.clampF((at + hhalf) / hstep, 0, hlast)));
            }
        }.of;
        const tx0 = tile(box[0], -1, cw, self.waterHalf, self.heightHalf, step, last);
        const tz0 = tile(box[1], -1, cw, self.waterHalf, self.heightHalf, step, last);
        const tx1 = tile(box[2], 1, cw, self.waterHalf, self.heightHalf, step, last);
        const tz1 = tile(box[3], 1, cw, self.waterHalf, self.heightHalf, step, last);
        self.buildTileRect(tx0, tz0, tx1, tz1);
        buildSolids(self);
    }

    pub fn uploadSoil(self: *Env, m: *const wf.Map) void {
        const same = self.soilReady and self.soilHalf == m.half and
            std.mem.eql(u8, &self.soilSrc, &m.soil) and
            std.mem.eql(u8, &self.soilCovSrc, &m.soilCov) and
            std.mem.eql(u8, &self.soilEdgeSrc, &m.soilEdge);
        if (same) return;
        soilBuilds += 1;
        self.soilSrc = m.soil;
        self.soilCovSrc = m.soilCov;
        self.soilEdgeSrc = m.soilEdge;
        self.soilReady = true;
        self.soilHalf = m.half;
        if (self.scene) |sc| sc.setSoil(&m.soil, &m.soilCov, &m.soilEdge, m.half);
    }

    /// `groundAt` and `sampleGrad` read the CLIFF map beside the height map — take the four fields as a SET, or a painted face reads as a ramp.
    pub fn adoptHeight(self: *Env, m: *const wf.Map) void {
        self.shelterReady = false;
        self.heightField = m.height;
        self.cliffField = m.cliff;
        self.heightHalf = m.half;
        self.heightAny = m.anyHeight();
    }

    /// A FLAT MAP WITH A CAVE IN IT IS STILL TILED. The one world-spanning quad has no cell to cut a mouth out of, and no tile to hang a chamber's shell on.
    pub fn tiled(self: *const Env) bool {
        return self.heightAny or self.caveAny;
    }

    pub fn caveFields(self: *const Env) caves.Fields {
        return .{
            .cov = &self.caveCovSrc,
            .floor = &self.caveFloorSrc,
            .roof = &self.caveRoofSrc,
            .half = self.caveHalf,
            .any = self.caveAny,
            .base = GROUND_Y,
        };
    }

    pub fn adoptCave(self: *Env, m: *const wf.Map) void {
        self.adoptCaveSpan(m, .{ 0, 0, caves.N - 1, caves.N - 1 });
        self.shelterReady = true;
    }

    /// `span` is the CAVE-lattice rect whose shelter has to be recut. A stroke dirties a few dozen points, and cutting the whole field for one is 200,000 terrain samples a frame.
    pub fn adoptCaveSpan(self: *Env, m: *const wf.Map, span: [4]usize) void {
        self.shelterReady = false;
        self.caveCovSrc = m.caveCov;
        self.caveFloorSrc = m.caveFloor;
        self.caveRoofSrc = m.caveRoof;
        self.caveHalf = m.half;
        self.caveAny = m.anyCave();
        self.cutShelter(span);
        if (self.scene) |sc| sc.setCave(&self.caveShelterSrc, &self.caveRoofShade, self.caveHalf, GROUND_Y, self.caveAny);
    }

    fn cutShelter(self: *Env, span: [4]usize) void {
        if (!self.caveAny) {
            @memset(&self.caveShelterSrc, 0);
            @memset(&self.caveRoofShade, wf.CAVE_H_ZERO);
            return;
        }
        const x1 = @min(span[2], caves.N - 1);
        const z1 = @min(span[3], caves.N - 1);
        if (span[1] > z1) return;
        if (z1 - span[1] < 2 * SHELTER_BAND) return self.cutShelterRows(span[0], x1, span[1], z1);
        var batch = gfx.Batch.begin();
        var z = span[1];
        while (z <= z1) : (z += SHELTER_BAND) batch.spawn(cutShelterRows, .{ self, span[0], x1, z, @min(z + SHELTER_BAND - 1, z1) });
        batch.wait();
    }

    /// Each point writes only its own shelter and shade, off fields nothing here writes.
    fn cutShelterRows(self: *Env, x0: usize, x1: usize, z0: usize, z1: usize) void {
        var iz = z0;
        while (iz <= z1) : (iz += 1) {
            var ix = x0;
            while (ix <= x1) : (ix += 1) self.cutShelterAt(ix, iz);
        }
    }

    fn cutShelterAt(self: *Env, ix: usize, iz: usize) void {
        const i = iz * caves.N + ix;
        var cov = self.caveCovSrc[i];
        if (cov < 255) {
            for (iz -| 1..@min(iz + 2, caves.N)) |z| {
                for (ix -| 1..@min(ix + 2, caves.N)) |x| cov = @max(cov, self.caveCovSrc[z * caves.N + x]);
            }
        }
        // `ghostHeight` finding no painted corner hands back this point's own byte, and `caveByte(caveH(b))` is `b` — 638,401 second scans skipped for rock no cave is near.
        self.caveRoofShade[i] = if (cov == 0) self.caveRoofSrc[i] else wf.caveByte(caves.roofAtPoint(self.caveFields(), ix, iz) - GROUND_Y);
        if (cov < caves.EDGE) {
            self.caveShelterSrc[i] = 0;
            return;
        }
        const p = caves.pointAt(self.caveHalf, ix, iz);
        const thick = self.groundAt(p[0], p[1]) - (GROUND_Y + wf.caveH(self.caveRoofShade[i]));
        // COVERAGE TIMES HOW MUCH ROCK IS OVER IT, so the field the shader interpolates falls to nothing at a mouth instead of stepping off a sentinel.
        const roofed = mathx.clampF(thick / caves.SHELTER_FADE, 0, 1);
        self.caveShelterSrc[i] = @intFromFloat(@round(@as(f32, @floatFromInt(cov)) * roofed));
    }

    fn caveStale(self: *const Env, m: *const wf.Map) bool {
        return !(self.caveHalf == m.half and self.caveAny == m.anyCave() and
            std.mem.eql(u8, &self.caveCovSrc, &m.caveCov) and
            std.mem.eql(u8, &self.caveFloorSrc, &m.caveFloor) and
            std.mem.eql(u8, &self.caveRoofSrc, &m.caveRoof));
    }

    /// A carve stroke's rebuild. `span` is a CAVE-lattice rect; the hill over it is rebuilt too, because a mouth is a hole in the terrain.
    pub fn carveCave(self: *Env, m: *const wf.Map, span: [4]usize) void {
        const wasAny = self.caveAny;
        self.adoptCaveSpan(m, .{ span[0] -| 1, span[1] -| 1, span[2] + 1, span[3] + 1 });
        if (wasAny != self.caveAny) return self.rebuildTerrain();
        if (!self.tiled() or span[0] > span[2] or span[1] > span[3]) return;
        const lo = tileOf((span[0] -| 1) / 2);
        const hi = tileOf(@min((span[2] + 1) / 2, wf.HEIGHT_N - 1));
        const zlo = tileOf((span[1] -| 1) / 2);
        const zhi = tileOf(@min((span[3] + 1) / 2, wf.HEIGHT_N - 1));
        self.buildTileRect(lo, zlo, hi, zhi);
        buildSolids(self);
    }

    /// `rebuildTerrain` remakes all `NTILES` tiles — 729 of them since the world grew, and the lattice under them
    /// is 3.2x what the 12.5 MB / 1350 GL objects / 27.6 ms was measured against at `HEIGHT_N` 224.
    pub fn uploadHeight(self: *Env, m: *const wf.Map) void {
        if (self.refreshFields(m)) self.rebuildTerrain();
    }

    fn refreshFields(self: *Env, m: *const wf.Map) bool {
        const heightChanged = self.heightStale(m);
        const changed = heightChanged or self.caveStale(m);
        if (heightChanged) self.adoptHeight(m);
        if (changed or !self.shelterReady) self.adoptCave(m);
        return changed;
    }

    fn heightStale(self: *const Env, m: *const wf.Map) bool {
        return !(self.heightHalf == m.half and
            std.mem.eql(wf.Hgt, &self.heightField, &m.height) and
            std.mem.eql(u8, &self.cliffField, &m.cliff) and
            self.heightAny == m.anyHeight());
    }

    pub fn sculptHeight(self: *Env, m: *const wf.Map, span: [4]usize) void {
        const wasAny = self.heightAny;
        self.adoptHeight(m);
        if (self.caveAny and span[0] <= span[2] and span[1] <= span[3]) self.adoptCaveSpan(m, .{ span[0] * 2 -| 1, span[1] * 2 -| 1, span[2] * 2 + 1, span[3] * 2 + 1 });
        if (wasAny != self.heightAny) return self.rebuildTerrain();
        if (!self.heightAny) return;
        if (span[0] > span[2] or span[1] > span[3]) return;
        const lo = tileOf(if (span[0] > 0) span[0] - 1 else 0);
        const hi = tileOf(@min(span[2] + 1, wf.HEIGHT_N - 1));
        const zlo = tileOf(if (span[1] > 0) span[1] - 1 else 0);
        const zhi = tileOf(@min(span[3] + 1, wf.HEIGHT_N - 1));
        self.buildTileRect(lo, zlo, hi, zhi);
        if (span[0] == 0 or span[1] == 0 or span[2] >= wf.HEIGHT_N - 1 or span[3] >= wf.HEIGHT_N - 1) self.buildSkirt();
        buildSolids(self);
        self.checkModels("a ground stroke");
    }

    fn rebuildTerrain(self: *Env) void {
        terrainBuilds += 1;
        faceTally = .{};
        self.ncliffSolids = 0;
        if (self.tiled()) {
            self.buildTileRect(0, 0, TILES - 1, TILES - 1);
        } else for (0..NTILES) |i| self.dropTile(i);
        if (self.tiled()) {
            self.buildSkirt();
        } else if (self.skirtBuilt) {
            unloadTerrain(self.skirt);
            self.skirtBuilt = false;
        }
        buildSolids(self);
        self.keepTileInputs();
    }

    fn dropTileStamps(self: *Env, list: []const u16) void {
        if (self.ncliffSolids == 0) return;
        var dropped = [_]bool{false} ** NTILES;
        for (list) |i| dropped[i] = true;
        var k: usize = 0;
        for (0..self.ncliffSolids) |j| {
            if (dropped[self.cliffSolidTile[j]]) continue;
            if (k != j) {
                self.cliffSolids[k] = self.cliffSolids[j];
                self.cliffSolidTile[k] = self.cliffSolidTile[j];
            }
            k += 1;
        }
        self.ncliffSolids = k;
    }

    fn dropTile(self: *Env, i: usize) void {
        if (self.faceBuilt[i]) {
            unloadTerrain(self.faces[i]);
            self.faceBuilt[i] = false;
        }
        if (self.casterBuilt[i]) {
            unloadTerrain(self.casters[i]);
            self.casterBuilt[i] = false;
        }
        if (self.shellBuilt[i]) {
            unloadTerrain(self.shells[i]);
            self.shellBuilt[i] = false;
        }
        if (self.waterfallBuilt[i]) {
            unloadTerrain(self.waterfalls[i]);
            self.waterfallBuilt[i] = false;
        }
        if (self.roofBuilt[i]) {
            unloadTerrain(self.roofs[i]);
            self.roofBuilt[i] = false;
        }
        if (self.cutawayBuilt[i]) {
            unloadTerrain(self.cutaways[i]);
            self.cutawayBuilt[i] = false;
        }
        self.cutFaceCut[i] = false;
        if (self.cutFaceBuilt[i]) {
            unloadTerrain(self.cutFaces[i]);
            self.cutFaceBuilt[i] = false;
        }
        if (!self.tileBuilt[i]) return;
        unloadTerrain(self.tiles[i]);
        self.tileBuilt[i] = false;
    }

    fn caveCellOf(self: *const Env, cx: usize, cz: usize) CaveCell {
        const f = self.caveFields();
        const p = caves.pointAt(self.caveHalf, cx, cz);
        var c = CaveCell{
            .x0 = p[0],
            .z0 = p[1],
            .step = caves.cellStep(self.caveHalf),
            .cov = undefined,
            .floor = undefined,
            .roof = undefined,
            .land = undefined,
        };
        for (wf.RING_STEP, 0..) |d, k| {
            const ix = @min(cx + d[0], caves.N - 1);
            const iz = @min(cz + d[1], caves.N - 1);
            c.cov[k] = caves.covAt(f, ix, iz);
            c.floor[k] = caves.floorAtPoint(f, ix, iz);
            c.roof[k] = caves.roofAtPoint(f, ix, iz);
            const q = caves.pointAt(self.caveHalf, ix, iz);
            c.land[k] = self.groundAt(q[0], q[1]);
        }
        return c;
    }

    fn caveOpenNear(self: *const Env, cx: usize, cz: usize) bool {
        if (!self.caveAny) return false;
        const f = self.caveFields();
        for (wf.RING_STEP) |d| {
            const ix = @min(cx + d[0], caves.N - 1);
            const iz = @min(cz + d[1], caves.N - 1);
            if (caves.covAt(f, ix, iz) >= caves.EDGE_F) return true;
        }
        return false;
    }

    /// Every carve inside the tile: floor, walls, ceiling, and the cut rim of the hill at a mouth. Returns the vertical extent so the tile's cull bound reaches down into it.
    fn buildShell(self: *const Env, b: *gfx.Builder, roof: *gfx.Builder, x0: usize, z0: usize, x1: usize, z1: usize, yLo: *f32, yHi: *f32) void {
        if (!self.caveAny) return;
        const cz1 = @min(2 * z1, caves.N - 1);
        const cx1 = @min(2 * x1, caves.N - 1);
        var cz = 2 * z0;
        while (cz < cz1) : (cz += 1) {
            var cx = 2 * x0;
            while (cx < cx1) : (cx += 1) {
                if (!self.caveOpenNear(cx, cz)) continue;
                const c = self.caveCellOf(cx, cz);
                const mean = (c.cov[0] + c.cov[1] + c.cov[2] + c.cov[3]) * 0.25;
                const cell = caves.cellShapes(c.cov, mean);
                for (c.floor, c.roof) |fy, ry| {
                    yLo.* = @min(yLo.*, fy);
                    yHi.* = @max(yHi.*, ry);
                }
                for (cell.open[0..cell.nopen]) |*s| {
                    shellFan(b, &c, s, c.floor, true);
                    shellRoof(roof, &c, s);
                    shellWalls(b, &c, s, self.caveFields());
                }
            }
        }
    }

    /// COVERAGE FIRST, and under `cutAll` it is the WHOLE question. Read the other way round this built a whole `CaveCell` — four
    /// terrain samples and two ghost-fill scans a corner — for every sub-cell of every cell of all 729 tiles, and threw it away.
    fn mouthCell(self: *const Env, ix: usize, iz: usize, cutAll: bool) bool {
        if (!self.caveAny) return false;
        for (0..2) |sz| {
            for (0..2) |sx| {
                const cx = 2 * ix + sx;
                const cz = 2 * iz + sz;
                if (!self.caveOpenNear(cx, cz)) continue;
                if (cutAll or self.caveCellOf(cx, cz).hasOpening()) return true;
            }
        }
        return false;
    }

    /// The hill over a mouth, cut to the cave's own contour. A sub-cell the cave has not breached is whole; a breached one keeps only its ROCK side, on the crossing points the shell's walls stand on.
    fn mouthTerrain(self: *const Env, b: *gfx.Builder, ix: usize, iz: usize, cutAll: bool) void {
        const nrm = [4]rl.Vector3{
            self.pointNormal(ix, iz),
            self.pointNormal(ix, iz + 1),
            self.pointNormal(ix + 1, iz + 1),
            self.pointNormal(ix + 1, iz),
        };
        for (0..2) |sz| {
            for (0..2) |sx| {
                const cx = 2 * ix + sx;
                const cz = 2 * iz + sz;
                const c = self.caveCellOf(cx, cz);
                const base = [2]f32{ @floatFromInt(sx), @floatFromInt(sz) };
                if (!c.hasOpening() and !(cutAll and self.caveOpenNear(cx, cz))) {
                    var p: [4]rl.Vector3 = undefined;
                    var n: [4]rl.Vector3 = undefined;
                    for (wf.CLIFF_RING, 0..) |d, k| {
                        const u = [2]f32{ d[0], d[1] };
                        p[k] = c.world(u, c.at(u, c.land));
                        n[k] = normalAt(nrm, (base[0] + u[0]) * 0.5, (base[1] + u[1]) * 0.5);
                    }
                    b.quadSmooth(p[0], p[1], p[2], p[3], n[0], n[1], n[2], n[3], rl.Color.white);
                    continue;
                }
                const mean = (c.cov[0] + c.cov[1] + c.cov[2] + c.cov[3]) * 0.25;
                const cell = caves.cellShapes(c.cov, mean);
                if (!cutAll) {
                    for (cell.open[0..cell.nopen]) |*open| {
                        var k: usize = 1;
                        while (k + 1 < open.n) : (k += 1) {
                            const roofed = c.roofed(shapeTri(open, k));
                            landShellFan(b, &c, &roofed, nrm, base);
                        }
                    }
                }
                for (cell.rock[0..cell.nrock]) |*s| {
                    if (s.n < 3) continue;
                    var i: usize = 1;
                    while (i + 1 < s.n) : (i += 1) {
                        const tri = [3][2]f32{ s.pts[0], s.pts[i], s.pts[i + 1] };
                        var p: [3]rl.Vector3 = undefined;
                        var n: [3]rl.Vector3 = undefined;
                        for (tri, 0..) |u, k| {
                            p[k] = c.world(u, c.at(u, c.land));
                            n[k] = normalAt(nrm, (base[0] + u[0]) * 0.5, (base[1] + u[1]) * 0.5);
                        }
                        b.triSmooth(p[0], p[1], p[2], n[0], n[1], n[2], rl.Color.white);
                    }
                }
            }
        }
    }

    /// THE WHOLE CELL AS ONE QUAD, wound like `wf.CLIFF_RING`. The terrain tile and the editor's cutaway draw the same surface, so a winding or a normal cannot drift between them.
    fn landQuad(self: *const Env, bl: *gfx.Builder, ix: usize, iz: usize, a: [2]f32, c: [2]f32, h: [4]f32) void {
        bl.quadSmooth(
            v3(a[0], h[0], a[1]),
            v3(a[0], h[1], c[1]),
            v3(c[0], h[2], c[1]),
            v3(c[0], h[3], a[1]),
            self.pointNormal(ix, iz),
            self.pointNormal(ix, iz + 1),
            self.pointNormal(ix + 1, iz + 1),
            self.pointNormal(ix + 1, iz),
            rl.Color.white,
        );
    }

    fn buildTileRect(self: *Env, tx0: usize, tz0: usize, tx1: usize, tz1: usize) void {
        var list: [NTILES]u16 = undefined;
        var n: usize = 0;
        var tz = tz0;
        while (tz <= tz1) : (tz += 1) {
            var tx = tx0;
            while (tx <= tx1) : (tx += 1) {
                list[n] = @intCast(tz * TILES + tx);
                n += 1;
            }
        }
        self.buildTiles(list[0..n]);
    }

    /// Dropped and committed here, generated on the pool. Stamps are appended in LIST order, so the collider list is the one a serial build lays down.
    fn buildTiles(self: *Env, list: []const u16) void {
        if (list.len == 0) return;
        self.dropTileStamps(list);
        for (list) |i| self.dropTile(i);
        warmTileCaches();
        const outs = std.heap.page_allocator.alloc(TileOut, list.len) catch @panic("env: tile scratch");
        defer std.heap.page_allocator.free(outs);
        var batch = gfx.Batch.begin();
        for (list, outs) |i, *o| batch.spawn(genTile, .{ self, i, o });
        self.adoptProtos();
        batch.wait();
        for (list, outs) |i, *o| self.commitTile(i, o);
    }

    fn commitTile(self: *Env, i: usize, out: *const TileOut) void {
        inline for (.{
            .{ "tileBuilt", "tiles" },         .{ "waterfallBuilt", "waterfalls" }, .{ "cutawayBuilt", "cutaways" },
            .{ "shellBuilt", "shells" },       .{ "roofBuilt", "roofs" },           .{ "faceBuilt", "faces" },
            .{ "cutFaceBuilt", "cutFaces" },   .{ "casterBuilt", "casters" },
        }) |slot| {
            if (@field(self, slot[0])[i]) gfx.uploadAll(&@field(self, slot[1])[i]);
        }
        inline for (std.meta.fields(FaceTally)) |f| @field(faceTally, f.name) += @field(out.tally, f.name);
        for (out.stamps.buf[0..out.stamps.n]) |s| {
            if (self.ncliffSolids >= MAX_CLIFF_SOLIDS) @panic("env: MAX_CLIFF_SOLIDS exceeded — raise the cap");
            var stamp = s;
            stamp.arch = true;
            self.cliffSolids[self.ncliffSolids] = stamp;
            self.cliffSolidTile[self.ncliffSolids] = @intCast(i);
            self.ncliffSolids += 1;
        }
    }

    /// Reads the Env and writes only tile `i`'s own slots; `buildTiles` has already dropped it.
    fn genTile(self: *Env, i: usize, out: *TileOut) void {
        out.stamps.n = 0;
        tileTally = .{};
        defer out.tally = tileTally;
        const tx = i % TILES;
        const tz = i / TILES;
        const x0 = tx * (TCHUNK - 1);
        const z0 = tz * (TCHUNK - 1);
        if (x0 + 1 >= wf.HEIGHT_N or z0 + 1 >= wf.HEIGHT_N) return;
        const x1 = @min(x0 + TCHUNK - 1, wf.HEIGHT_N - 1);
        const z1 = @min(z0 + TCHUNK - 1, wf.HEIGHT_N - 1);
        const half = self.heightHalf;
        const step = self.lattice();
        var b = gfx.Builder.init();
        var cutb = gfx.Builder.init();
        var cutAny = false;
        var fb = gfx.Builder.init();
        fb.setMat(.rock);
        var cutfb = gfx.Builder.init();
        cutfb.setMat(.rock);
        var cutFaceDropped = false;
        var sb = gfx.Builder.init();
        var fallb = gfx.Builder.init();
        fallb.setMat(.waterfall);
        const face = Face{ .b = &fb, .sb = &sb, .env = self, .solids = &out.stamps };
        var yLo: f32 = std.math.floatMax(f32);
        var yHi: f32 = -std.math.floatMax(f32);
        const minDrop = wf.cliffMinDrop(step);
        var iz = z0;
        while (iz < z1) : (iz += 1) {
            var ix = x0;
            while (ix < x1) : (ix += 1) {
                const xa = -half + @as(f32, @floatFromInt(ix)) * step;
                const xb = xa + step;
                const za = -half + @as(f32, @floatFromInt(iz)) * step;
                const zb = za + step;
                const ha = self.pointY(ix, iz);
                const hb = self.pointY(ix + 1, iz);
                const hc = self.pointY(ix + 1, iz + 1);
                const hd = self.pointY(ix, iz + 1);
                const t = wf.cliffTiers(ha, hb, hc, hd);
                yLo = @min(yLo, t.lo);
                yHi = @max(yHi, t.hi);
                // The cut face model takes every OTHER cell's stone and none of an excavated cell's. Asked ONCE, at four sub-cell probes: the cutaway terrain and the cut faces read the same answer.
                const overCave = self.caveAny and self.mouthCell(ix, iz, true);
                if (self.caveAny) {
                    if (overCave) {
                        self.mouthTerrain(&cutb, ix, iz, true);
                        cutAny = true;
                    } else self.landQuad(&cutb, ix, iz, .{ xa, za }, .{ xb, zb }, .{ ha, hd, hc, hb });
                }
                const case = self.cliffField[iz * wf.HEIGHT_N + ix];
                const faceFrom = fb.vertCount();
                if (case == wf.CLIFF_STAIR) {
                    const tread = self.cellSurface(ix, iz);
                    yLo = @min(yLo, tread);
                    yHi = @max(yHi, tread);
                    stairCell(&b, face, .{ xa, za }, .{ xb, zb }, tread, .{
                        self.cellSurface(ix -| 1, iz),
                        self.cellSurface(ix, iz -| 1),
                        self.cellSurface(ix + 1, iz),
                        self.cellSurface(ix, iz + 1),
                    }, .{ ha, hd, hc, hb });
                    if (self.caveAny) {
                        if (overCave) cutFaceDropped = true else cutfb.copyFrom(&fb, faceFrom);
                    }
                    continue;
                }
                if (wf.cliffFace(case) and wf.cliffCuts(t, minDrop)) {
                    const ring = [4]f32{ ha, hd, hc, hb };
                    const cut = wf.cliffCut(ring, t);
                    var lv = wf.cliffLevels(&self.heightField, ix, iz, minDrop, cut);
                    for (&lv.hi, &lv.lo) |*p, *q| {
                        p.* += GROUND_Y;
                        q.* += GROUND_Y;
                        yLo = @min(yLo, q.*);
                        yHi = @max(yHi, p.*);
                    }
                    var dressed = face;
                    if (case == wf.CLIFF_FALL) dressed.fall = &fallb;
                    cliffCell(&b, dressed, .{ xa, za }, .{ xb, zb }, ring, cut, lv, .{
                        self.treadOf(ix -| 1, iz),
                        self.treadOf(ix, iz + 1),
                        self.treadOf(ix + 1, iz),
                        self.treadOf(ix, iz -| 1),
                    }, .{
                        self.faceCutsAt(ix -| 1, iz),
                        self.faceCutsAt(ix, iz + 1),
                        self.faceCutsAt(ix + 1, iz),
                        self.faceCutsAt(ix, iz -| 1),
                    });
                    if (self.caveAny) {
                        if (overCave) cutFaceDropped = true else cutfb.copyFrom(&fb, faceFrom);
                    }
                    continue;
                }
                // `overCave` is the SAME scan with `cutAll` on, so it is a superset: the gate spares the 16 coverage taps on every cell of a map whose cave is elsewhere.
                if (overCave and self.mouthCell(ix, iz, false)) {
                    self.mouthTerrain(&b, ix, iz, false);
                    continue;
                }
                self.landQuad(&b, ix, iz, .{ xa, za }, .{ xb, zb }, .{ ha, hd, hc, hb });
            }
        }
        var shb = gfx.Builder.init();
        shb.setMat(.rock);
        var roofb = gfx.Builder.init();
        roofb.setMat(.rock);
        self.buildShell(&shb, &roofb, x0, z0, x1, z1, &yLo, &yHi);
        const sh = if (self.scene) |sc| sc.shader else self.ground.materials[0].shader;
        if (fallb.vertCount() > 0) {
            self.waterfalls[i] = fallb.toModel(sh);
            self.waterfallBuilt[i] = true;
        } else fallb.deinit();
        self.tiles[i] = b.toModel(sh);
        self.tileBuilt[i] = true;
        if (cutAny and cutb.vertCount() > 0) {
            self.cutaways[i] = cutb.toModel(sh);
            self.cutawayBuilt[i] = true;
        } else cutb.deinit();
        if (shb.vertCount() > 0) {
            self.shells[i] = shb.toModel(sh);
            self.shellBuilt[i] = true;
        } else shb.deinit();
        if (roofb.vertCount() > 0) {
            self.roofs[i] = roofb.toModel(sh);
            self.roofBuilt[i] = true;
        } else roofb.deinit();
        if (fb.vertCount() > 0) {
            self.faces[i] = fb.toModel(sh);
            self.faceBuilt[i] = true;
        } else fb.deinit();
        // Nothing dropped means the cut face model would be the face model, and `drawCliffFaces` falls back to it.
        self.cutFaceCut[i] = cutFaceDropped;
        if (cutFaceDropped and cutfb.vertCount() > 0) {
            self.cutFaces[i] = cutfb.toModel(sh);
            self.cutFaceBuilt[i] = true;
        } else cutfb.deinit();
        if (sb.vertCount() > 0) {
            self.casters[i] = sb.toModel(sh);
            self.casterBuilt[i] = true;
        } else sb.deinit();
        const cx = -half + (@as(f32, @floatFromInt(x0)) + @as(f32, @floatFromInt(x1))) * 0.5 * step;
        const cz = -half + (@as(f32, @floatFromInt(z0)) + @as(f32, @floatFromInt(z1))) * 0.5 * step;
        const spanX = @as(f32, @floatFromInt(x1 - x0)) * step;
        const spanZ = @as(f32, @floatFromInt(z1 - z0)) * step;
        self.tileMid[i] = v3(cx, (yLo + yHi) * 0.5, cz);
        self.tileRad[i] = 0.5 * @sqrt(spanX * spanX + spanZ * spanZ + (yHi - yLo) * (yHi - yLo));
        self.tileH[i] = yHi - yLo;
    }

    fn buildSkirt(self: *Env) void {
        if (self.skirtBuilt) {
            unloadTerrain(self.skirt);
            self.skirtBuilt = false;
        }
        const half = self.heightHalf;
        const out = groundOut(self.mapHalf);
        if (out <= half) return;
        const n = wf.HEIGHT_N - 1;
        const step = self.lattice();
        const up = v3(0, 1, 0);
        var b = gfx.Builder.init();
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const a = -half + @as(f32, @floatFromInt(i)) * step;
            const c = a + step;
            b.quadSmooth(v3(a, self.pointY(i, 0), -half), v3(c, self.pointY(i + 1, 0), -half), v3(c, 0, -out), v3(a, 0, -out), up, up, up, up, rl.Color.white);
            b.quadSmooth(v3(a, 0, out), v3(c, 0, out), v3(c, self.pointY(i + 1, n), half), v3(a, self.pointY(i, n), half), up, up, up, up, rl.Color.white);
            b.quadSmooth(v3(-out, 0, a), v3(-out, 0, c), v3(-half, self.pointY(0, i + 1), c), v3(-half, self.pointY(0, i), a), up, up, up, up, rl.Color.white);
            b.quadSmooth(v3(half, self.pointY(n, i), a), v3(half, self.pointY(n, i + 1), c), v3(out, 0, c), v3(out, 0, a), up, up, up, up, rl.Color.white);
        }
        const cs = [_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ -1, 1 }, .{ 1, 1 } };
        for (cs) |s| {
            const ix: usize = if (s[0] < 0) 0 else n;
            const iz: usize = if (s[1] < 0) 0 else n;
            const hy = self.pointY(ix, iz);
            const xi = s[0] * half;
            const xo = s[0] * out;
            const zi = s[1] * half;
            const zo = s[1] * out;
            if (s[0] * s[1] > 0) {
                b.quadSmooth(v3(xi, hy, zi), v3(xi, 0, zo), v3(xo, 0, zo), v3(xo, 0, zi), up, up, up, up, rl.Color.white);
            } else {
                b.quadSmooth(v3(xi, hy, zi), v3(xo, 0, zi), v3(xo, 0, zo), v3(xi, 0, zo), up, up, up, up, rl.Color.white);
            }
        }
        self.skirt = b.toModel(if (self.scene) |sc| sc.shader else self.ground.materials[0].shader);
        self.skirtBuilt = true;
    }

    fn pointY(self: *const Env, ix: usize, iz: usize) f32 {
        return GROUND_Y + wf.heightOf(self.heightField[@min(iz, wf.HEIGHT_N - 1) * wf.HEIGHT_N + @min(ix, wf.HEIGHT_N - 1)]);
    }

    /// What the cell reads as at its own centre — the one height a neighbour's riser is drawn down to.
    fn cellSurface(self: *const Env, ix: usize, iz: usize) f32 {
        const last = wf.HEIGHT_N - 2;
        const half = self.heightHalf;
        const step = self.lattice();
        const x = -half + (@as(f32, @floatFromInt(@min(ix, last))) + 0.5) * step;
        const z = -half + (@as(f32, @floatFromInt(@min(iz, last))) + 0.5) * step;
        return self.groundAt(x, z);
    }

    pub fn lattice(self: *const Env) f32 {
        return wf.heightStepFor(self.heightHalf);
    }

    fn caseAt(self: *const Env, ix: usize, iz: usize) u8 {
        if (ix + 1 >= wf.HEIGHT_N or iz + 1 >= wf.HEIGHT_N) return wf.CLIFF_NONE;
        return self.cliffField[iz * wf.HEIGHT_N + ix];
    }

    /// A stair neighbour's tread, the one surface a cell edge cannot read off the shared corners.
    fn treadOf(self: *const Env, ix: usize, iz: usize) ?f32 {
        if (self.caseAt(ix, iz) != wf.CLIFF_STAIR) return null;
        return self.cellSurface(ix, iz);
    }

    /// A painted neighbour that steps: along a shared cut edge its floor is ours, not the line through the two corners.
    fn faceCutsAt(self: *const Env, ix: usize, iz: usize) bool {
        return wf.cliffFace(self.caseAt(ix, iz)) and self.cellCuts(ix, iz);
    }

    /// Clamped to the CELL range, not the point range: `caseAt` names a cell by its low corner, so `HEIGHT_N - 1` is a phantom column reading `CLIFF_NONE`.
    pub fn caseAtWorld(self: *const Env, x: f32, z: f32) u8 {
        const step = self.lattice();
        const last: f32 = @floatFromInt(wf.HEIGHT_N - 2);
        const ix: usize = @intFromFloat(mathx.clampF(@floor((x + self.heightHalf) / step), 0, last));
        const iz: usize = @intFromFloat(mathx.clampF(@floor((z + self.heightHalf) / step), 0, last));
        return self.caseAt(ix, iz);
    }

    /// Whether the cell actually steps: a stair always, a painted face only over `wf.cliffMinDrop`.
    fn cellCuts(self: *const Env, ix: usize, iz: usize) bool {
        const case = self.caseAt(ix, iz);
        if (case == wf.CLIFF_STAIR) return true;
        if (!wf.cliffFace(case)) return false;
        const t = wf.cliffTiers(self.pointY(ix, iz), self.pointY(ix + 1, iz), self.pointY(ix, iz + 1), self.pointY(ix + 1, iz + 1));
        return wf.cliffCuts(t, wf.cliffMinDrop(self.lattice()));
    }

    /// Whether the lattice step to the `+x` (or `+z`) neighbour crosses a cut; either cell stepping is enough.
    fn cutAlong(self: *const Env, ix: usize, iz: usize, alongX: bool) bool {
        const a = if (alongX)
            (if (iz > 0) self.cellCuts(ix, iz - 1) else false)
        else
            (if (ix > 0) self.cellCuts(ix - 1, iz) else false);
        return a or self.cellCuts(ix, iz);
    }

    /// A NORMAL NEVER READS ACROSS A FACE: differenced through a cut the lip shades as a black band one cell wide. A tap that crosses one falls back to the point itself.
    fn pointNormal(self: *const Env, ix: usize, iz: usize) rl.Vector3 {
        const step = self.lattice();
        const here = self.pointY(ix, iz);
        const xmCut = ix == 0 or self.cutAlong(ix - 1, iz, true);
        const xpCut = ix + 1 >= wf.HEIGHT_N or self.cutAlong(ix, iz, true);
        const zmCut = iz == 0 or self.cutAlong(ix, iz - 1, false);
        const zpCut = iz + 1 >= wf.HEIGHT_N or self.cutAlong(ix, iz, false);
        const xm = if (xmCut) here else self.pointY(ix - 1, iz);
        const xp = if (xpCut) here else self.pointY(ix + 1, iz);
        const zm = if (zmCut) here else self.pointY(ix, iz - 1);
        const zp = if (zpCut) here else self.pointY(ix, iz + 1);
        const xSpan: f32 = if (!xmCut and !xpCut) 2.0 else 1.0;
        const zSpan: f32 = if (!zmCut and !zpCut) 2.0 else 1.0;
        const dx = (xp - xm) / (step * xSpan);
        const dz = (zp - zm) / (step * zSpan);
        return mathx.normV(v3(-dx, 1.0, -dz));
    }

    pub fn uploadWater(self: *Env, m: *const wf.Map) void {
        const N = wf.WATER_N;
        const same = self.waterReady and self.waterHalf == m.half and
            std.mem.eql(u8, &self.waterSrc, &m.water) and
            std.mem.eql(u8, &self.waterEdgeSrc, &m.waterEdge) and
            std.mem.eql(u8, &self.waterKindSrc, &m.waterKind) and
            std.mem.eql(wf.Hgt, &self.waterBaseSrc, &m.waterBase) and
            std.mem.eql(wf.Hgt, &self.waterHgtSrc, &m.height) and
            std.mem.eql(u8, &self.waterCliffSrc, &m.cliff);
        if (same) return;
        waterBuilds += 1;
        self.waterSrc = m.water;
        self.waterEdgeSrc = m.waterEdge;
        self.waterKindSrc = m.waterKind;
        self.waterBaseSrc = m.waterBase;
        self.waterHgtSrc = m.height;
        self.waterCliffSrc = m.cliff;
        self.waterReady = true;
        self.waterAny = m.anyWater();
        self.waterHalf = m.half;
        if (!self.waterAny) {
            @memset(&self.waterField, 0);
            @memset(&self.waterBaseField, wf.HEIGHT_ZERO);
            self.dilateWaterEdge(m);
            if (self.scene) |sc| sc.setWater(&self.waterField, &self.waterEdgeField, m.half, false);
            return;
        }
        const cell = m.cellSize(N);
        const edge = struct {
            fn at(c: usize, half: f32, cw: f32) f32 {
                return -half + @as(f32, @floatFromInt(c)) * cw;
            }
        }.at;
        const FAR: f32 = 1e9;
        var dIn = &scratchIn;
        var dOut = &scratchOut;
        for (m.water, 0..) |wet, i| {
            dIn[i] = if (wet != 0) FAR else 0;
            dOut[i] = if (wet != 0) 0 else FAR;
            scratchSrc[i] = @intCast(i);
        }
        chamfer(dIn, null);
        chamfer(dOut, &scratchSrc);
        for (0..N * N) |i| self.waterBaseField[i] = m.waterBase[scratchSrc[i]];
        const shoreF: f32 = @floatFromInt(gfx.WATER_SHORE);
        for (0..N) |cz| {
            const ez = edge(cz, m.half, cell);
            for (0..N) |cx| {
                const i = cz * N + cx;
                const ex = edge(cx, m.half, cell);
                const wet = m.water[i];
                const shape: wf.Edge = @enumFromInt(@min(m.waterEdge[i], wf.Edge.N - 1));
                const sd = if (wet != 0)
                    @max(0.0, (dIn[i] - 0.5) * cell)
                else
                    -@max(0.0, (dOut[i] - 0.5) * cell);
                const enc: f32 = if (sd >= 0) blk: {
                    const byShore = mathx.clampF(sd / gfx.WATER_DEEP_AT, 0, 1);
                    const dug = levelOf(self.waterBaseField[i]) - (GROUND_Y + m.heightAt(ex, ez));
                    if (dug <= 0) break :blk shoreF * (1.0 - mathx.clampF(-dug / (gfx.WATER_WET_OUT * coastBand(shape)), 0, 1));
                    break :blk shoreF + @max(byShore, digTone(dug)) * (255.0 - shoreF);
                } else blk: {
                    break :blk shoreF * (1.0 - mathx.clampF(-sd / (gfx.WATER_WET_OUT * coastBand(shape)), 0, 1));
                };
                self.waterField[i] = mathx.u8f(enc);
            }
        }
        self.dilateWaterEdge(m);
        if (self.scene) |sc| {
            sc.setWater(&self.waterField, &self.waterEdgeField, m.half, true);
            self.buildSheet(sc.shader);
        }
    }

    /// ONE FLAT STRIP PER RUN OF CELLS AT ONE LEVEL: two bodies at different levels meet at a step and nowhere is the water a slope.
    pub const Strip = struct { x0: f32, x1: f32, z0: f32, z1: f32, y: f32 };
    const MAX_STRIPS = 1 << 16;

    pub fn sheetStrips(self: *const Env) []const Strip {
        const N = wf.WATER_N;
        const cell = wf.cellStepFor(self.waterHalf, N);
        var n: usize = 0;
        for (0..N) |cz| {
            var cx: usize = 0;
            while (cx < N) {
                if (!self.sheetReaches(cx, cz)) {
                    cx += 1;
                    continue;
                }
                const base = self.waterBaseField[cz * N + cx];
                var end = cx + 1;
                while (end < N and self.sheetReaches(end, cz) and self.waterBaseField[cz * N + end] == base) end += 1;
                if (n >= MAX_STRIPS) @panic("env: MAX_STRIPS exceeded — raise the cap");
                stripBuf[n] = .{
                    .x0 = -self.waterHalf + @as(f32, @floatFromInt(cx)) * cell,
                    .x1 = -self.waterHalf + @as(f32, @floatFromInt(end)) * cell,
                    .z0 = -self.waterHalf + @as(f32, @floatFromInt(cz)) * cell,
                    .z1 = -self.waterHalf + @as(f32, @floatFromInt(cz + 1)) * cell,
                    .y = levelOf(base),
                };
                n += 1;
                cx = end;
            }
        }
        return stripBuf[0..n];
    }

    /// A cell the fade touches: its own field is wet-influenced, or a neighbour's is and the bilinear read crosses into it.
    fn sheetReaches(self: *const Env, cx: usize, cz: usize) bool {
        const N = wf.WATER_N;
        const x0 = cx -| 1;
        const z0 = cz -| 1;
        var z = z0;
        while (z <= @min(cz + 1, N - 1)) : (z += 1) {
            var x = x0;
            while (x <= @min(cx + 1, N - 1)) : (x += 1) {
                if (self.waterField[z * N + x] > 0) return true;
            }
        }
        return false;
    }

    fn buildSheet(self: *Env, shader: rl.Shader) void {
        const strips = self.sheetStrips();
        if (strips.len == 0) return;
        var b = gfx.Builder.init();
        defer b.deinit();
        b.setMat(.water);
        for (strips) |s| b.quad(v3(s.x0, s.y, s.z0), v3(s.x0, s.y, s.z1), v3(s.x1, s.y, s.z1), v3(s.x1, s.y, s.z0), v3(0, 1, 0), rl.Color.white);
        if (self.waterSheetBuilt) unloadTerrain(self.waterSheet);
        self.waterSheet = b.toModel(shader);
        self.waterSheetBuilt = true;
    }

    pub fn drawWaterfalls(self: *Env, view: *const View) void {
        if (std.mem.indexOfScalar(bool, &self.waterfallBuilt, true) == null) return;
        rl.gl.rlDrawRenderBatchActive();
        rl.gl.rlDisableDepthMask();
        rl.gl.rlDisableBackfaceCulling();
        for (self.waterfalls, self.waterfallBuilt, self.tileMid, self.tileRad) |fallModel, built, mid, rad| {
            if (!built or !view.visible(mid, rad + 2, GROUND_HALF)) continue;
            self.stat_draws += 1;
            rl.drawModel(fallModel, mathx.zero3, 1, rl.Color.white);
        }
        rl.gl.rlDrawRenderBatchActive();
        rl.gl.rlEnableBackfaceCulling();
        rl.gl.rlEnableDepthMask();
    }

    pub fn drawWater(self: *Env) void {
        if (!self.waterAny or !self.waterSheetBuilt) return;
        if (self.scene) |sc| {
            sc.setWaterSheet(true, props.LIQUID_TONES);
            rl.drawModel(self.waterSheet, mathx.zero3, 1.0, rl.Color.white);
            sc.setWaterSheet(false, undefined);
        }
    }

    pub fn waterLevelAt(self: *const Env, x: f32, z: f32) f32 {
        const i = wf.gridIndex(self.waterHalf, wf.WATER_N, x, z) orelse return WATER_Y;
        return levelOf(self.waterBaseField[i]);
    }

    pub fn dwellerFloorAt(self: *const Env, x: f32, z: f32) f32 {
        const i = wf.gridIndex(self.waterHalf, wf.WATER_N, x, z) orelse return dwellerFloor();
        return wf.heightOf(self.waterBaseField[i]) + dwellerFloor();
    }

    /// Everything a placement pass fills, zeroed in ONE list: `build`, `materialize` and `stageOne` each kept their own and two had drifted.
    fn clearPlacement(self: *Env) void {
        self.nprops = 0;
        self.opsCapped = 0;
        self.lightsCapped = 0;
        self.nsolids = 0;
        self.nwards = 0;
        self.nbreaches = 0;
        self.openWards();
        self.restoreBreaches();
        self.nlights = 0;
        self.npools = 0;
        self.noccl = 0;
        @memset(&self.sgrid_start, 0);
    }

    pub fn materialize(self: *Env, m: *const wf.Map) void {
        self.mapHalf = m.half;
        self.clearPlacement();

        var p = Placer{ .e = self, .m = m, .flat = !m.anyHeight() and !m.anyCave() };
        for (m.slice(), 0..) |*o, i| {
            p.cur = @intCast(i);
            p.under = o.under;
            p.expand(o);
        }
        appendPropSolids(self, p.indexed);
        finishSolids(self);
        indexProps(self);
    }

    /// WHERE EVERY `Op` FIELD COMES FROM WHEN A GENERATOR IS BROKEN APART — `prop` off the instance placed, `src` off the op that
    /// placed it, `drop` meaning an `at` has no such thing. `under` and `gold` were each silently dropped for a release.
    const EXPLODE_FROM = [_]struct { field: []const u8, from: enum { prop, src, drop }, why: []const u8 = "" }{
        .{ .field = "op", .from = .drop, .why = "every row becomes an `at`" },
        .{ .field = "kind", .from = .prop, .why = "a `mix=` op places several, so the INSTANCE says which" },
        .{ .field = "x", .from = .prop },
        .{ .field = "z", .from = .prop },
        .{ .field = "yaw", .from = .prop },
        .{ .field = "scale", .from = .prop },
        .{ .field = "rise", .from = .prop },
        .{ .field = "lean", .from = .prop },
        .{ .field = "leanDir", .from = .prop },
        .{ .field = "under", .from = .prop },
        .{ .field = "r1", .from = .drop, .why = "the disc's outer radius; an `at` reads it as a LIFT and nothing generated is lifted" },
        .{ .field = "scat", .from = .drop, .why = "an index into `Map.scats`, and the block goes with the op" },
        .{ .field = "seed", .from = .src, .why = "salted per instance, and only a LIT prop reads it" },
        .{ .field = "loot", .from = .src },
        .{ .field = "nloot", .from = .src },
        .{ .field = "gold", .from = .src },
        .{ .field = "boss", .from = .src },
        .{ .field = "nboss", .from = .src },
    };

    comptime {
        for (@typeInfo(wf.Op).@"struct".fields) |f| {
            var named = false;
            for (EXPLODE_FROM) |row| {
                if (std.mem.eql(u8, row.field, f.name)) named = true;
            }
            if (!named) @compileError("env: `explodeOp` gained the field `Op." ++ f.name ++ "` and EXPLODE_FROM does not say where it comes from");
        }
        for (EXPLODE_FROM) |row| {
            if (!@hasField(wf.Op, row.field)) @compileError("env: EXPLODE_FROM names `" ++ row.field ++ "`, which is not an Op field");
        }
    }

    pub fn explodeOp(self: *const Env, m: *wf.Map, s: usize) !usize {
        if (s >= m.nops) return error.NoSuchOp;
        if (m.ops[s].op == .at) return 0;
        const src = m.ops[s];
        const tag: u16 = @intCast(s);
        var first: usize = 0;
        var n: usize = 0;
        for (self.props[0..self.nprops], 0..) |pr, i| {
            if (pr.op != tag) continue;
            if (n == 0) first = i;
            n += 1;
        }
        try m.splice(s, n);
        for (0..n) |k| {
            const pr = self.props[first + k];
            var o = wf.defaults(.at);
            o.kind = pr.kind;
            o.x = pr.pos.x;
            o.z = pr.pos.z;
            o.yaw = pr.yaw;
            o.scale = pr.scale;
            o.lean = pr.lean;
            o.leanDir = pr.leanDir;
            o.rise = pr.rise;
            o.under = pr.under;
            o.loot = src.loot;
            o.nloot = src.nloot;
            o.gold = src.gold;
            o.boss = src.boss;
            o.nboss = src.nboss;
            if (props.info(pr.kind).light != null) o.seed = src.seed +% k;
            m.ops[s + k] = o;
        }
        // The scatter block the exploded op held is unreferenced now that every slot it occupied is an `at`.
        m.compactScats();
        return n;
    }

    pub fn stageOne(self: *Env, kind: Kind) void {
        self.clearPlacement();
        const nfo = props.info(kind);
        self.props[0] = .{ .kind = kind, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1.0, .op = 0, .rise = nfo.stack * STAGE_SECTIONS };
        self.nprops = 1;
        if (props.info(kind).light) |ls| {
            self.lights[0] = .{ .base = .{ .pos = v3(0, ls.y, 0), .col = ls.col, .radius = ls.radius }, .flicker = ls.flicker, .phase = 0, .prop = 0 };
            self.nlights = 1;
        }
        buildSolids(self);
        self.openWards();
        self.restoreBreaches();
        indexProps(self);
    }

    pub fn markOccluders(self: *Env, eye: rl.Vector3, at: rl.Vector3, dt: f32) void {
        for (self.occl[0..self.noccl]) |pi| self.props[pi].fadeTo = 1;
        if (mathx.dist2XZ(eye, at) < 1.0) return self.easeFades(dt);
        const x0 = cellCoord(mathx.minF(eye.x, at.x) - OCCL_REACH);
        const x1 = cellCoord(mathx.maxF(eye.x, at.x) + OCCL_REACH);
        const z0 = cellCoord(mathx.minF(eye.z, at.z) - OCCL_REACH);
        const z1 = cellCoord(mathx.maxF(eye.z, at.z) + OCCL_REACH);
        var cz = z0;
        while (cz <= z1) : (cz += 1) {
            var cx = x0;
            while (cx <= x1) : (cx += 1) {
                const c = cz * GRID_N + cx;
                self.scanCell(&self.stx, c, eye, at);
                self.scanCell(&self.flx, c, eye, at);
            }
        }
        self.easeFades(dt);
    }

    fn scanCell(self: *Env, idx: *const Index, c: usize, eye: rl.Vector3, at: rl.Vector3) void {
        var k = idx.start[c];
        while (k < idx.start[c + 1]) : (k += 1) {
            const pi = idx.items[k];
            const pr = &self.props[pi];
            if (pr.gone) continue;
            const nfo = props.info(pr.kind);
            if (masonry(nfo)) continue;
            if (nfo.flora and nfo.top * pr.scale < OCCL_TALL) continue;
            const thin = thinFor(pr, nfo, eye, at);
            if (thin <= 0) continue;
            self.wantFade(pi, mathx.lerpF(1.0, OCCL_FLOOR, thin));
        }
    }

    fn wantFade(self: *Env, pi: u32, to: f32) void {
        var worst: ?usize = null;
        for (self.occl[0..self.noccl], 0..) |q, i| {
            if (q == pi) {
                self.props[pi].fadeTo = mathx.minF(self.props[pi].fadeTo, to);
                return;
            }
            if (self.props[q].fade < FADE_SOLID) continue;
            if (worst == null or self.props[q].fadeTo > self.props[self.occl[worst.?]].fadeTo) worst = i;
        }
        if (self.noccl < OCCL_MAX) {
            self.props[pi].fadeTo = to;
            self.occl[self.noccl] = pi;
            self.noccl += 1;
            return;
        }
        const w = worst orelse return;
        const victim = self.occl[w];
        if (self.props[victim].fadeTo <= to) return;
        self.props[victim].fade = 1;
        self.props[victim].fadeTo = 1;
        self.props[pi].fadeTo = to;
        self.occl[w] = pi;
    }

    fn easeFades(self: *Env, dt: f32) void {
        var i: usize = 0;
        while (i < self.noccl) {
            const pr = &self.props[self.occl[i]];
            const secs = if (pr.fadeTo < pr.fade) OCCL_IN else OCCL_OUT;
            const span = (1.0 - OCCL_FLOOR) * EASE_NORM * easeShape(pr.fade);
            const step = if (secs > 0) span * dt / secs else 1.0;
            pr.fade = mathx.approach(pr.fade, pr.fadeTo, step);
            if (pr.fade >= 1.0 and pr.fadeTo >= 1.0) {
                self.noccl -= 1;
                self.occl[i] = self.occl[self.noccl];
                continue;
            }
            i += 1;
        }
    }

    pub fn nearestFading(self: *const Env, p: rl.Vector3, within: f32) ?rl.Vector3 {
        var best = within * within;
        var out: ?rl.Vector3 = null;
        for (self.props[0..self.nprops]) |*pr| {
            if (props.info(pr.kind).occl.len == 0) continue;
            const d2 = mathx.dist2XZ(pr.pos, p);
            if (d2 >= best) continue;
            best = d2;
            out = pr.pos;
        }
        return out;
    }

    /// False to stop the walk.
    fn cellSolids(
        self: *const Env,
        c: usize,
        ctx: anytype,
        comptime visit: fn (@TypeOf(ctx), collision.Solid) bool,
    ) bool {
        var k = self.sgrid_start[c];
        while (k < self.sgrid_start[c + 1]) : (k += 1) {
            const sol = self.solid_buf[self.sgrid_items[k]];
            if (sol.ward > 0 and self.wardLife[sol.ward - 1] <= 0) continue;
            if (sol.breach > 0 and self.breachLife[sol.breach - 1] < 1) continue;
            if (!visit(ctx, sol)) return false;
        }
        return true;
    }

    fn eachSolid(
        self: *const Env,
        x0w: f32,
        z0w: f32,
        x1w: f32,
        z1w: f32,
        ctx: anytype,
        comptime visit: fn (@TypeOf(ctx), collision.Solid) bool,
    ) void {
        const x0 = cellCoord(x0w);
        const x1 = cellCoord(x1w);
        const z0 = cellCoord(z0w);
        const z1 = cellCoord(z1w);
        var cz = z0;
        while (cz <= z1) : (cz += 1) {
            var cx = x0;
            while (cx <= x1) : (cx += 1) {
                if (!self.cellSolids(cz * GRID_N + cx, ctx, visit)) return;
            }
        }
    }

    /// THE CELLS A SEGMENT CROSSES, not the box it spans: a 48 m diagonal fills sixteen and walks seven.
    /// Sufficient because a solid is indexed into every cell its OWN radius reaches (`SolidCells`), so the cell
    /// holding the point where it meets the line is a cell the line goes through.
    fn eachSolidAlong(
        self: *const Env,
        a: rl.Vector3,
        b: rl.Vector3,
        ctx: anytype,
        comptime visit: fn (@TypeOf(ctx), collision.Solid) bool,
    ) void {
        const lim = GRID_HALF - 1e-3;
        if (@abs(a.x) > lim or @abs(a.z) > lim or @abs(b.x) > lim or @abs(b.z) > lim) {
            return self.eachSolid(@min(a.x, b.x), @min(a.z, b.z), @max(a.x, b.x), @max(a.z, b.z), ctx, visit);
        }
        const ex: isize = @intCast(cellCoord(b.x));
        const ez: isize = @intCast(cellCoord(b.z));
        var cx: isize = @intCast(cellCoord(a.x));
        var cz: isize = @intCast(cellCoord(a.z));
        const dx = b.x - a.x;
        const dz = b.z - a.z;
        const far: f32 = 1e30;
        const dtx: f32 = if (@abs(dx) < 1e-6) far else CELL / @abs(dx);
        const dtz: f32 = if (@abs(dz) < 1e-6) far else CELL / @abs(dz);
        var tx: f32 = if (dtx == far) far else edgeT(a.x, dx, cx);
        var tz: f32 = if (dtz == far) far else edgeT(a.z, dz, cz);
        const stepX: isize = if (dx >= 0) 1 else -1;
        const stepZ: isize = if (dz >= 0) 1 else -1;
        // One cell a step in one axis, so a walk across the whole grid and back still ends.
        var guard: usize = 2 * GRID_N + 2;
        while (guard > 0) : (guard -= 1) {
            if (cx < 0 or cz < 0 or cx >= GRID_N or cz >= GRID_N) return;
            if (!self.cellSolids(@as(usize, @intCast(cz)) * GRID_N + @as(usize, @intCast(cx)), ctx, visit)) return;
            if (cx == ex and cz == ez) return;
            if (tx < tz) {
                cx += stepX;
                tx += dtx;
            } else {
                cz += stepZ;
                tz += dtz;
            }
        }
    }

    fn gatherSolids(self: *const Env, p: rl.Vector3, r: f32, out: []collision.Solid, comptime archOnly: bool) []const collision.Solid {
        const Take = struct {
            out: []collision.Solid,
            n: usize = 0,
            fn one(c: *@This(), s: collision.Solid) bool {
                if (archOnly and !s.arch) return true;
                if (c.n >= c.out.len) return false;
                c.out[c.n] = s;
                c.n += 1;
                return true;
            }
        };
        var take = Take{ .out = out };
        self.eachSolid(p.x - r, p.z - r, p.x + r, p.z + r, &take, Take.one);
        return out[0..take.n];
    }

    pub fn nearSolids(self: *const Env, p: rl.Vector3, r: f32, out: []collision.Solid) []const collision.Solid {
        return self.gatherSolids(p, r, out, false);
    }

    /// THE MASONRY NEAR A POINT and nothing else: a tree is in the same index but answers the lens by THINNING (`markOccluders`), and a boom that also shortened for one would fight that.
    pub fn wallsNear(self: *const Env, p: rl.Vector3, r: f32, out: []collision.Solid) []const collision.Solid {
        return self.gatherSolids(p, r, out, true);
    }

    pub fn sees(self: *const Env, from: rl.Vector3, to: rl.Vector3) bool {
        const Look = struct {
            a: rl.Vector3,
            b: rl.Vector3,
            clear: bool = true,
            fn one(c: *@This(), s: collision.Solid) bool {
                if (!collision.blocksSight(c.a, c.b, s)) return true;
                c.clear = false;
                return false;
            }
        };
        var look = Look{ .a = from, .b = to };
        self.eachSolidAlong(from, to, &look, Look.one);
        if (!look.clear) return false;
        return !self.rockBetween(from, to);
    }

    /// ROCK IS OPAQUE. Nothing on the hill sees a body in the chamber under it, and nothing shoots one through the roof.
    pub fn rockBetween(self: *const Env, from: rl.Vector3, to: rl.Vector3) bool {
        if (!self.caveAny) return false;
        const d = mathx.subV(to, from);
        const len = mathx.lenV(d);
        if (len < 1e-3) return false;
        const steps: usize = @intFromFloat(@min(@ceil(len / ROCK_PROBE), 64));
        var i: usize = 1;
        while (i < steps) : (i += 1) {
            const u = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
            const p = mathx.addV(from, mathx.scaleV(d, u));
            if (caves.spaceAt(self.caveFields(), self.groundAt(p.x, p.z), p.x, p.y, p.z) == .rock) return true;
        }
        return false;
    }

    pub fn shotHitsRock(self: *const Env, from: rl.Vector3, to: rl.Vector3) bool {
        return self.caveAny and (self.spaceOf(to) == .rock or self.rockBetween(from, to));
    }

    pub fn wardCrossed(self: *const Env, a: rl.Vector3, b: rl.Vector3) ?u8 {
        const Look = struct {
            a: rl.Vector3,
            b: rl.Vector3,
            slot: ?u8 = null,
            fn one(c: *@This(), s: collision.Solid) bool {
                if (s.ward == 0 or !collision.blocksSight(c.a, c.b, s)) return true;
                c.slot = s.ward - 1;
                return false;
            }
        };
        var look = Look{ .a = a, .b = b };
        self.eachSolidAlong(a, b, &look, Look.one);
        return look.slot;
    }

    pub fn wardSolids(self: *const Env, i: u8) []const collision.Solid {
        if (i >= self.nwards) return &.{};
        const a = self.wardSolid0[i];
        return self.solid_buf[a .. a + self.wardSolidN[i]];
    }

    /// Which ward, if any, refuses this step, shut or not. `walking` is the ward the scripted crossing (`game.enterGate`) is on and the only exemption; a spent gate never answers (`eachSolid` retires it at `wardLife` 0).
    pub fn wardRefusing(self: *const Env, a: rl.Vector3, b: rl.Vector3, walking: ?u8) ?u8 {
        const w = self.wardCrossed(a, b) orelse return null;
        if (walking) |on| {
            if (on == w) return null;
        }
        return w;
    }

    pub fn wardOpen(self: *const Env, i: u8) bool {
        return i < self.nwards and !self.wardShut[i] and self.wardLife[i] > 0;
    }

    pub fn wardClear(self: *const Env, i: u8, p: rl.Vector3, r: f32) bool {
        for (self.wardSolids(i)) |s| {
            if (collision.blocksPoint(p, r, s)) return false;
        }
        return true;
    }

    pub fn nearWard(self: *const Env, p: rl.Vector3, margin: f32) ?u8 {
        for (0..self.nwards) |wi| {
            const i: u8 = @intCast(wi);
            if (!self.wardOpen(i)) continue;
            for (self.wardSolids(i)) |s| {
                if (collision.blocksPoint(p, margin, s)) return i;
            }
        }
        return null;
    }

    pub const Crossing = struct { dir: rl.Vector3, to: rl.Vector3 };

    pub fn wardCross(self: *const Env, i: u8, p: rl.Vector3, r: f32) ?Crossing {
        const parts = self.wardSolids(i);
        if (parts.len == 0) return null;
        const s = parts[0];
        const n = mathx.perpXZ(mathx.dirXZ(s.a, s.b));
        if (mathx.lenXZ(n) < 0.5) return null;
        const q = mathx.closestOnSegXZ(p, s.a, s.b);
        const away = v3(q.x - p.x, 0, q.z - p.z);
        const dir = if (n.x * away.x + n.z * away.z >= 0) n else mathx.scaleV(n, -1);
        const span = mathx.lenXZ(away) + s.r + r + WARD_CLEAR;
        return .{ .dir = dir, .to = mathx.addV(p, mathx.scaleV(dir, span)) };
    }

    /// THE PROP A WARD IS — `breachKind`'s opposite number, so nothing outside here spells out the two-step
    /// `props[wardProps[i]]`. `game.markWards` drives its fade through this and `shots` frames off it.
    pub fn wardProp(self: *Env, i: usize) *Prop {
        return &self.props[self.wardProps[i]];
    }

    pub fn openWards(self: *Env) void {
        self.wardIn = [_]bool{false} ** MAX_WARDS;
        self.wardShut = [_]bool{false} ** MAX_WARDS;
        self.wardLife = [_]f32{1} ** MAX_WARDS;
        for (0..self.nwards) |i| {
            const pr = self.wardProp(i);
            pr.shrink = 1;
            pr.gone = false;
        }
    }

    pub fn breachSolids(self: *const Env, i: u8) []const collision.Solid {
        if (i >= self.nbreaches) return &.{};
        const a = self.breachSolid0[i];
        return self.solid_buf[a .. a + self.breachSolidN[i]];
    }

    pub fn breachStands(self: *const Env, i: u8) bool {
        return i < self.nbreaches and self.breachLife[i] >= 1;
    }

    pub fn breachKind(self: *const Env, i: u8) props.Breach {
        return props.info(self.props[self.breachProps[i]].kind).breach.?;
    }

    pub fn breachStruck(self: *const Env, a: rl.Vector3, b: rl.Vector3, r: f32, key: Key) ?u8 {
        for (0..self.nbreaches) |i| {
            if (self.breachLife[i] < 1 or !opens(self.breachKind(@intCast(i)), key)) continue;
            for (self.breachSolids(@intCast(i))) |s| {
                var wide = s;
                wide.r += r;
                if (collision.blocksSight(a, b, wide)) return @intCast(i);
            }
        }
        return null;
    }

    pub fn breachTouched(self: *const Env, p: rl.Vector3, margin: f32, key: Key) ?u8 {
        for (0..self.nbreaches) |i| {
            if (self.breachLife[i] < 1 or !opens(self.breachKind(@intCast(i)), key)) continue;
            for (self.breachSolids(@intCast(i))) |s| {
                if (collision.blocksPoint(p, margin, s)) return @intCast(i);
            }
        }
        return null;
    }

    /// Stops being a wall THIS frame; `tickBreaches` thins the face over its kind's `breachFade`. False if it was already going.
    pub fn openBreach(self: *Env, i: u8) bool {
        if (!self.breachStands(i)) return false;
        self.breachLife[i] = 1.0 - 1e-4;
        return true;
    }

    pub fn tickBreaches(self: *Env, dt: f32) void {
        for (0..self.nbreaches) |i| {
            if (self.breachLife[i] >= 1 or self.breachLife[i] <= 0) continue;
            self.breachLife[i] = mathx.maxF(0, self.breachLife[i] - dt / breachFade(self.breachKind(@intCast(i))));
            const pr = &self.props[self.breachProps[i]];
            pr.dissolve = 1.0 - self.breachLife[i];
            pr.gone = self.breachLife[i] <= 0;
        }
    }

    pub fn restoreBreaches(self: *Env) void {
        self.breachLife = [_]f32{1} ** MAX_BREACHES;
        for (self.breachProps[0..self.nbreaches]) |pi| {
            self.props[pi].dissolve = 0;
            self.props[pi].gone = false;
        }
    }

    pub fn blockedNear(self: *const Env, p: rl.Vector3, margin: f32, r: f32) bool {
        const Probe = struct {
            at: rl.Vector3,
            margin: f32,
            hit: bool = false,
            fn one(c: *@This(), s: collision.Solid) bool {
                if (!collision.blocksPoint(c.at, c.margin, s)) return true;
                c.hit = true;
                return false;
            }
        };
        var probe = Probe{ .at = p, .margin = margin };
        self.eachSolid(p.x - r, p.z - r, p.x + r, p.z + r, &probe, Probe.one);
        return probe.hit;
    }

    pub fn resolveActor(self: *const Env, p: rl.Vector3, r: f32, footY: f32) rl.Vector3 {
        return self.resolveActorPast(p, r, footY, false);
    }

    pub fn resolveHeroSide(self: *const Env, p: rl.Vector3, r: f32, footY: f32) rl.Vector3 {
        return self.resolveActorPast(p, r, footY, true);
    }

    fn resolveActorPast(self: *const Env, p: rl.Vector3, r: f32, footY: f32, crossesWards: bool) rl.Vector3 {
        const Push = struct {
            at: rl.Vector3,
            r: f32,
            footY: f32,
            open: []const bool,
            fn one(c: *@This(), s: collision.Solid) bool {
                if (s.ward > 0 and s.ward <= c.open.len and c.open[s.ward - 1]) return true;
                if (c.footY >= s.h) return true;
                if (c.footY + STEP_UP < s.y0) return true;
                c.at = collision.pushOut(c.at, c.r, s);
                return true;
            }
        };
        const q = r + 1.0;
        var passable = [_]bool{false} ** MAX_WARDS;
        if (crossesWards) {
            for (0..self.nwards) |i| passable[i] = !self.wardShut[i];
        }
        var push = Push{ .at = p, .r = r, .footY = footY, .open = passable[0..self.nwards] };
        self.eachSolid(p.x - q, p.z - q, p.x + q, p.z + q, &push, Push.one);
        if (push.at.x == p.x and push.at.z == p.z) return push.at;
        self.eachSolid(p.x - q, p.z - q, p.x + q, p.z + q, &push, Push.one);
        return push.at;
    }

    pub fn groundAt(self: *const Env, x: f32, z: f32) f32 {
        if (!self.heightAny) return GROUND_Y;
        return GROUND_Y + wf.sampleHeight(&self.heightField, &self.cliffField, self.heightHalf, x, z);
    }

    pub fn deckAt(self: *const Env, x: f32, z: f32, footY: f32) ?f32 {
        const c = cellOf(x, z);
        var best: ?f32 = null;
        var k = self.dgrid_start[c];
        while (k < self.dgrid_start[c + 1]) : (k += 1) {
            const d = self.deck_buf[self.dgrid_items[k]];
            if (d.hole) continue;
            const y = d.floorAt(x, z) orelse continue;
            if (y > footY + STEP_UP) continue;
            if (best) |b| {
                if (y <= b) continue;
            }
            if (d.run <= 0 and self.holedAt(c, d, x, z)) continue;
            best = y;
        }
        return best;
    }

    fn holedAt(self: *const Env, c: usize, floor: WorldDeck, x: f32, z: f32) bool {
        var k = self.dgrid_start[c];
        while (k < self.dgrid_start[c + 1]) : (k += 1) {
            const h = self.deck_buf[self.dgrid_items[k]];
            if (!h.hole or @abs(h.y - floor.y) > 1e-3) continue;
            if (inDisc(h, x, z)) return true;
        }
        return false;
    }

    /// THE LAND, THE CHAMBER UNDER IT, OR A DECK — and `footY` is what decides, because height alone cannot tell a hillside from the roof of a cave.
    pub fn standAt(self: *const Env, x: f32, z: f32, footY: f32) f32 {
        const s = self.supportAt(x, z, footY);
        if (self.deckAt(x, z, footY)) |d| return mathx.maxF(s.y, d);
        return s.y;
    }

    pub fn supportAt(self: *const Env, x: f32, z: f32, footY: f32) caves.Support {
        const g = self.groundAt(x, z);
        if (!self.caveAny) return .{ .y = g, .surface = .land };
        return caves.supportAt(self.caveFields(), g, x, z, footY);
    }

    pub fn underground(self: *const Env, x: f32, z: f32, footY: f32) bool {
        return self.ceilingAt(x, z, footY) != null;
    }

    /// THE FLOOR A FLYING THING WILL MEET, chosen by where it IS: an arrow loosed in a chamber plants on its floor, not on the hill over its head.
    pub fn floorUnder(self: *const Env, p: rl.Vector3) f32 {
        return self.standAt(p.x, p.z, p.y);
    }

    /// The same point put DOWN on that floor — its own height is the probe, so it keeps the chamber it was already in.
    pub fn seat(self: *const Env, p: rl.Vector3) rl.Vector3 {
        return .{ .x = p.x, .y = self.floorUnder(p), .z = p.z };
    }

    /// How covered a point is, 0 out under the sky and 1 under solid rock. The CPU's read of what the shader shades by.
    pub fn shelterAt(self: *const Env, x: f32, y: f32, z: f32) f32 {
        if (!self.caveAny) return 0;
        const f = self.caveFields();
        // `groundAt` is only an ARGUMENT here, and on a painted cliff cell it is four 3x3 level scans; every light within reach asks this once a frame.
        if (caves.openAt(f, x, z) < caves.EDGE_F) return 0;
        return caves.shelterAt(f, self.groundAt(x, z), x, y, z);
    }

    pub fn caveStandAt(self: *const Env, x: f32, z: f32) ?f32 {
        const s = caves.sampleAt(self.caveFields(), x, z);
        return if (s.hollow()) s.floor else null;
    }

    pub fn caveOpenAt(self: *const Env, x: f32, z: f32) bool {
        return self.caveAny and caves.openAt(self.caveFields(), x, z) >= caves.EDGE_F;
    }

    pub fn surfaceY(self: *const Env, x: f32, z: f32, under: bool) f32 {
        if (under and self.caveAny) {
            if (self.caveStandAt(x, z)) |y| return y;
        }
        return self.groundAt(x, z);
    }

    pub fn pickUnder(self: *const Env, origin: rl.Vector3, dir: rl.Vector3) ?caves.Pick {
        // The same slab bound `rayGround` takes: `PICK_REACH` is 400 m at a 0.35 m stride, so a ray laid off the edge of the world
        // walked 1,143 steps of `groundAt` every frame to answer null, and the steps outside read a rim-clamped height — a pick in the void.
        const out = groundOut(mathx.maxF(self.mapHalf, self.heightHalf));
        const enter = @max(slabEnter(origin.x, dir.x, out), slabEnter(origin.z, dir.z, out));
        const exit = @min(
            caves.PICK_REACH,
            @max(slabExit(origin.x, dir.x, out, caves.PICK_REACH), 0),
            @max(slabExit(origin.z, dir.z, out, caves.PICK_REACH), 0),
        );
        if (exit <= enter) return null;
        const at = mathx.addV(origin, mathx.scaleV(dir, enter));
        return caves.pickUnder(self.caveFields(), self, .{ at.x, at.y, at.z }, .{ dir.x, dir.y, dir.z }, exit - enter);
    }

    fn floats(self: *const Env, pr: *const Prop) bool {
        return cutaway() and !pr.under and self.caveOpenAt(pr.pos.x, pr.pos.z);
    }

    /// THE SAME GATE FOR A BODY, off its FEET alone: the ceiling already decides which world a body is in (`supportAt`), so one standing on the LAND over an excavated cell is the one the cutaway has left hanging.
    pub fn floatsAt(self: *const Env, x: f32, z: f32, footY: f32) bool {
        if (!cutaway() or !self.caveOpenAt(x, z)) return false;
        return !self.underground(x, z, footY);
    }

    /// A MOUTH: the ceiling has come up through the hill here, and the terrain over it is cut away for good — not only in the editor.
    pub fn caveMouthAt(self: *const Env, x: f32, z: f32) bool {
        if (!self.caveAny) return false;
        return caves.mouthAt(self.caveFields(), self.groundAt(x, z), x, z);
    }

    pub fn caveFloorAt(self: *const Env, x: f32, z: f32) f32 {
        return caves.sampleAt(self.caveFields(), x, z).floor;
    }

    pub fn caveRoofAt(self: *const Env, x: f32, z: f32) f32 {
        return caves.sampleAt(self.caveFields(), x, z).roof;
    }

    pub fn ceilingAt(self: *const Env, x: f32, z: f32, footY: f32) ?f32 {
        if (!self.caveAny) return null;
        const s = caves.chamberAt(self.caveFields(), x, z, footY) orelse return null;
        return s.roof;
    }

    pub fn ladderNear(self: *const Env, p: rl.Vector3, footY: f32, reach: f32) ?Rung {
        var best = reach * reach;
        var out: ?Rung = null;
        // Widened by the STANDOFF because the reach is measured to the climbing line.
        const box = reach + props.LADDER_STANDOFF;
        const x0 = cellCoord(p.x - box);
        const x1 = cellCoord(p.x + box);
        const z0 = cellCoord(p.z - box);
        const z1 = cellCoord(p.z + box);
        var cz = z0;
        while (cz <= z1) : (cz += 1) {
            var cx = x0;
            while (cx <= x1) : (cx += 1) {
                const c = cz * GRID_N + cx;
                var k = self.stx.start[c];
                while (k < self.stx.start[c + 1]) : (k += 1) {
                    const pr = &self.props[self.stx.items[k]];
                    if (pr.gone) continue;
                    const nfo = props.info(pr.kind);
                    if (!nfo.climb) continue;
                    const run = runOf(pr, nfo);
                    if (footY < pr.pos.y - LADDER_GRAB or footY > pr.pos.y + run + LADDER_GRAB) continue;
                    const fr = PropFrame.of(pr);
                    const axis = fr.at(0, 0, props.LADDER_STANDOFF);
                    const d2 = mathx.dist2XZ(axis, p);
                    if (d2 >= best) continue;
                    best = d2;
                    out = .{ .foot = pr.pos, .axis = axis, .yaw = pr.yaw, .run = run, .scale = pr.scale };
                }
            }
        }
        return out;
    }

    pub fn gradAt(self: *const Env, x: f32, z: f32) [2]f32 {
        if (!self.heightAny) return .{ 0, 0 };
        return wf.sampleGrad(&self.heightField, &self.cliffField, self.heightHalf, x, z);
    }

    /// How steep the ground is there, as the TANGENT of the slope angle (0 = flat, 1 = 45 deg).
    pub fn slopeAt(self: *const Env, x: f32, z: f32) f32 {
        const g = self.gradAt(x, z);
        return @sqrt(g[0] * g[0] + g[1] * g[1]);
    }

    pub fn slopeAlong(self: *const Env, x: f32, z: f32, dir: rl.Vector3) f32 {
        const g = self.gradAt(x, z);
        return g[0] * dir.x + g[1] * dir.z;
    }

    pub fn walkableAt(self: *const Env, x: f32, z: f32) bool {
        return self.slopeAt(x, z) <= MAX_SLOPE;
    }

    pub fn walkStep(self: *const Env, from: rl.Vector3, dir: rl.Vector3, dist: f32) rl.Vector3 {
        return self.walkStepPast(from, dir, dist, WADE_MAX);
    }

    pub fn walkSegmentPast(self: *const Env, from: rl.Vector3, to: rl.Vector3, wade: f32) rl.Vector3 {
        const dx = to.x - from.x;
        const dz = to.z - from.z;
        const d = @sqrt(dx * dx + dz * dz);
        if (d < 1e-5) return to;
        return self.walkStepPast(from, v3(dx / d, 0, dz / d), d, wade);
    }

    pub fn walkSegment(self: *const Env, from: rl.Vector3, to: rl.Vector3) rl.Vector3 {
        return self.walkSegmentPast(from, to, WADE_MAX);
    }

    pub fn walkStepPast(self: *const Env, from: rl.Vector3, dir: rl.Vector3, dist: f32, wade: f32) rl.Vector3 {
        const to = v3(from.x + dir.x * dist, from.y, from.z + dir.z * dist);
        if (dist <= 0) return to;
        if (self.deepRefusedPast(from.x, from.z, to.x, to.z, wade, from.y)) return v3(from.x, from.y, from.z);
        // `tiled`, not `heightAny`: a flat map with a cave has the rock's walls.
        if (!self.tiled()) return to;
        if (self.stepOk(from, dir, dist)) return to;
        const g = self.blockGrad(from);
        const gl = @sqrt(g[0] * g[0] + g[1] * g[1]);
        if (gl < 1e-5) return to;
        const ux = g[0] / gl;
        const uz = g[1] / gl;
        const along = dir.x * ux + dir.z * uz;
        if (along <= 0) return to;
        const tx = dir.x - ux * along;
        const tz = dir.z - uz * along;
        const tl = @sqrt(tx * tx + tz * tz);
        if (tl < 1e-5) return v3(from.x, from.y, from.z);
        const slide = v3(from.x + tx / tl * dist, from.y, from.z + tz / tl * dist);
        if (self.stepOk(from, v3(tx / tl, 0, tz / tl), dist)) return slide;
        return v3(from.x, from.y, from.z);
    }

    /// A wall refuses a step by its own gradient: underground that is the ROCK's, and above it the hill's.
    fn blockGrad(self: *const Env, from: rl.Vector3) [2]f32 {
        if (self.caveAny and self.underground(from.x, from.z, from.y)) {
            const g = caves.covGrad(self.caveFields(), from.x, from.z);
            return .{ -g[0], -g[1] };
        }
        return self.gradAt(from.x, from.z);
    }

    /// Only a cliff cell can make one — a ramp's descent over a frame's travel is bounded by `MAX_SLOPE`. Measured where a body STANDS (`standAt` off `from.y`), so the head of a flight is not a lip.
    pub fn brink(self: *const Env, from: rl.Vector3, to: rl.Vector3) bool {
        if (!self.tiled() and self.ndecks == 0) return false;
        return self.standAt(to.x, to.z, from.y) < self.standAt(from.x, from.z, from.y) - STEP_UP;
    }

    /// The floor under his feet on his own level (`standAt`): in a chamber `groundAt` is the hill.
    pub fn flyStep(self: *const Env, from: rl.Vector3, dir: rl.Vector3, dist: f32, footY: f32) rl.Vector3 {
        const to = v3(from.x + dir.x * dist, from.y, from.z + dir.z * dist);
        if (!self.tiled() or dist <= 0) return to;
        if (self.standAt(to.x, to.z, footY) <= footY + STEP_UP) return to;
        // Refused, so slide along the wall the way the walk does: the step's share up the gradient is removed.
        const g = self.blockGrad(from);
        const gl = @sqrt(g[0] * g[0] + g[1] * g[1]);
        if (gl < 1e-5) return v3(from.x, from.y, from.z);
        const ux = g[0] / gl;
        const uz = g[1] / gl;
        const along = dir.x * ux + dir.z * uz;
        if (along <= 0) return v3(from.x, from.y, from.z);
        const tx = dir.x - ux * along;
        const tz = dir.z - uz * along;
        const tl = @sqrt(tx * tx + tz * tz);
        if (tl < 1e-5) return v3(from.x, from.y, from.z);
        const slide = v3(from.x + tx / tl * dist, from.y, from.z + tz / tl * dist);
        if (self.standAt(slide.x, slide.z, footY) <= footY + STEP_UP) return slide;
        return v3(from.x, from.y, from.z);
    }

    /// THE RISE IS MEASURED FROM WHERE HE STANDS: `from.y` is the actor's own height, a deck's when he is on one.
    /// `STEP_UP` over the half-metre probe is a 47.7 degree climb, so it is read at the step's own end AND at four taps along it; a rise past the slope's share is a riser, and a riser must land on a TREAD.
    fn stepOk(self: *const Env, from: rl.Vector3, dir: rl.Vector3, dist: f32) bool {
        const probe = mathx.maxF(dist, STEP_PROBE);
        const h0 = self.standAt(from.x, from.z, from.y);
        var k: usize = 0;
        while (k <= STEP_TAPS) : (k += 1) {
            const d = if (k == 0) dist else probe * @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(STEP_TAPS));
            if (k != 0 and d == dist) continue;
            const x = from.x + dir.x * d;
            const z = from.z + dir.z * d;
            const rise = self.standAt(x, z, from.y) - h0;
            if (rise <= MAX_SLOPE * d) continue;
            if (rise > STEP_UP or !self.treadAt(x, z, from.y)) return false;
        }
        return true;
    }

    /// A deck, a stair cell, or terrain under `MAX_SLOPE` read over `TREAD_READ` either way.
    fn treadAt(self: *const Env, x: f32, z: f32, footY: f32) bool {
        if (self.deckAt(x, z, footY) != null) return true;
        // In a chamber the hill overhead says nothing about the floor, and a stair case is painted on the land.
        const under = self.caveAny and self.underground(x, z, footY);
        if (!under and self.caseAtWorld(x, z) == wf.CLIFF_STAIR) return true;
        const gx = (self.treadFloor(under, x + TREAD_READ, z, footY) - self.treadFloor(under, x - TREAD_READ, z, footY)) / (2 * TREAD_READ);
        const gz = (self.treadFloor(under, x, z + TREAD_READ, footY) - self.treadFloor(under, x, z - TREAD_READ, footY)) / (2 * TREAD_READ);
        return gx * gx + gz * gz <= MAX_SLOPE * MAX_SLOPE;
    }

    fn treadFloor(self: *const Env, under: bool, x: f32, z: f32, footY: f32) f32 {
        return if (under) self.standAt(x, z, footY) else self.groundAt(x, z);
    }

    /// Where a ray leaves the `±out` slab on one axis, `cap` for an axis it never crosses. NEGATIVE when the ray starts outside and is already leaving, which is what makes the march refuse to run.
    fn slabExit(o: f32, d: f32, out: f32, cap: f32) f32 {
        if (@abs(d) < 1e-6) return if (@abs(o) <= out) cap else -1;
        return @max((out - o) / d, (-out - o) / d);
    }

    fn slabEnter(o: f32, d: f32, out: f32) f32 {
        if (@abs(d) < 1e-6) return 0;
        return @max(@min((out - o) / d, (-out - o) / d), 0);
    }

    pub fn rayGround(self: *const Env, origin: rl.Vector3, dir: rl.Vector3) ?rl.Vector3 {
        if (self.caveAny and self.spaceOf(origin) == .cave) return self.rayChamber(origin, dir);
        if (!self.heightAny) {
            if (@abs(dir.y) < 1e-6) return null;
            const t = (GROUND_Y - origin.y) / dir.y;
            if (t <= 0) return null;
            return v3(origin.x + dir.x * t, GROUND_Y, origin.z + dir.z * t);
        }
        const step = self.lattice();
        const horiz = mathx.lenXZ(dir);
        const dt = if (horiz > 1e-4) step * 0.5 / horiz else step * 0.5;
        // THE MARCH RUNS ONLY WHERE THE GROUND IS. A ray laid along the horizon otherwise walked the whole 2.3 km of the cap — some
        // 1,400 heightfield taps — to answer null, and outside the field `sampleHeight` clamps to the rim, so it could report a hit in the void.
        const cap: f32 = 4.0 * GROUND_HALF;
        const out = groundOut(mathx.maxF(self.mapHalf, self.heightHalf));
        const MAX_T: f32 = @min(cap, @max(slabExit(origin.x, dir.x, out, cap), 0), @max(slabExit(origin.z, dir.z, out, cap), 0));
        var t: f32 = @max(slabEnter(origin.x, dir.x, out), slabEnter(origin.z, dir.z, out));
        if (t >= MAX_T) return null;
        var prev = (origin.y + dir.y * t) - self.groundAt(origin.x + dir.x * t, origin.z + dir.z * t);
        while (t < MAX_T) {
            const nt = t + dt;
            const p = v3(origin.x + dir.x * nt, origin.y + dir.y * nt, origin.z + dir.z * nt);
            const cur = p.y - self.groundAt(p.x, p.z);
            if (prev > 0 and cur <= 0) {
                var lo = t;
                var hi = nt;
                var k: usize = 0;
                while (k < 20) : (k += 1) {
                    const mid = (lo + hi) * 0.5;
                    const q = v3(origin.x + dir.x * mid, origin.y + dir.y * mid, origin.z + dir.z * mid);
                    if (q.y - self.groundAt(q.x, q.z) > 0) lo = mid else hi = mid;
                }
                const q = v3(origin.x + dir.x * hi, origin.y + dir.y * hi, origin.z + dir.z * hi);
                return v3(q.x, self.groundAt(q.x, q.z), q.z);
            }
            prev = cur;
            t = nt;
        }
        return null;
    }

    fn spaceOf(self: *const Env, p: rl.Vector3) caves.Space {
        return caves.spaceAt(self.caveFields(), self.groundAt(p.x, p.z), p.x, p.y, p.z);
    }

    /// From an eye in a chamber the land march cannot start (it counts a crossing from ABOVE the hill): the rock the ray meets is the hit, and a ray out of a mouth hands on to the land.
    fn rayChamber(self: *const Env, origin: rl.Vector3, dir: rl.Vector3) ?rl.Vector3 {
        const step = caves.cellStep(self.caveHalf) * 0.5;
        const len = mathx.lenV(dir);
        if (len < 1e-6) return null;
        const dt = step / len;
        const MAX_T: f32 = 4.0 * GROUND_HALF / len;
        var t: f32 = 0;
        while (t < MAX_T) {
            const nt = t + dt;
            const p = v3(origin.x + dir.x * nt, origin.y + dir.y * nt, origin.z + dir.z * nt);
            switch (self.spaceOf(p)) {
                .cave => t = nt,
                .sky => return self.rayGround(p, dir),
                .rock => {
                    var lo = t;
                    var hi = nt;
                    var k: usize = 0;
                    while (k < 16) : (k += 1) {
                        const mid = (lo + hi) * 0.5;
                        const q = v3(origin.x + dir.x * mid, origin.y + dir.y * mid, origin.z + dir.z * mid);
                        if (self.spaceOf(q) == .cave) lo = mid else hi = mid;
                    }
                    return v3(origin.x + dir.x * hi, origin.y + dir.y * hi, origin.z + dir.z * hi);
                },
            }
        }
        return null;
    }

    pub fn inWater(self: *const Env, x: f32, z: f32, inset: f32) bool {
        for (self.pools[0..self.npools]) |w| {
            const dx = x - w.pos.x;
            const dz = z - w.pos.z;
            const r = w.radius * inset;
            if (dx * dx + dz * dz < r * r) return true;
        }
        const margin = (1.0 - mathx.clampF(inset, 0, 1)) * gfx.WATER_DEEP_AT;
        return self.paintedDepth(x, z) * gfx.WATER_DEEP_AT > margin + 0.01;
    }

    fn dilateWaterEdge(self: *Env, m: *const wf.Map) void {
        for (m.waterEdge, m.waterKind, 0..) |e, k, i| scratchPack[i] = packLiquid(e, k);
        _ = gfx.Scene.dilateEdges(&self.waterEdgeField, wf.WATER_N, &m.water, &scratchPack);
    }

    fn waterEdgeAt(self: *const Env, x: f32, z: f32) usize {
        const i = wf.gridIndex(self.waterHalf, wf.WATER_N, x, z) orelse return glsl.NATURAL;
        return self.waterEdgeField[i] & glsl.EDGE_MASK;
    }

    pub fn liquidAt(self: *const Env, x: f32, z: f32) wf.Liquid {
        const i = wf.gridIndex(self.waterHalf, wf.WATER_N, x, z) orelse return .water;
        return @enumFromInt((self.waterEdgeField[i] >> glsl.LIQUID_SHIFT) & glsl.LIQUID_MASK);
    }

    /// On the shipped map's 2.50 m cell the walkable line sat 1.00 m outside the drawn one.
    fn waterFieldAt(self: *const Env, x: f32, z: f32, snap: bool) ?f32 {
        const N = wf.WATER_N;
        const cell = wf.gridIndex(self.waterHalf, N, x, z) orelse return null;
        if (snap) return @floatFromInt(self.waterField[cell]);
        const half = self.waterHalf;
        const nf: f32 = @floatFromInt(N);
        const fx = (x + half) / (2 * half) * nf - 0.5;
        const fz = (z + half) / (2 * half) * nf - 0.5;
        const x0 = @floor(fx);
        const z0 = @floor(fz);
        const tx = fx - x0;
        const tz = fz - z0;
        const hi: i32 = @intCast(N - 1);
        var acc: f32 = 0;
        for (0..2) |dz| {
            const cz: usize = @intCast(mathx.clampI(@as(i32, @intFromFloat(z0)) + @as(i32, @intCast(dz)), 0, hi));
            const wz = if (dz == 0) 1.0 - tz else tz;
            for (0..2) |dx| {
                const cx: usize = @intCast(mathx.clampI(@as(i32, @intFromFloat(x0)) + @as(i32, @intCast(dx)), 0, hi));
                const wx = if (dx == 0) 1.0 - tx else tx;
                acc += wx * wz * @as(f32, @floatFromInt(self.waterField[cz * N + cx]));
            }
        }
        return acc;
    }

    /// It warps exactly as the shader does (`glsl.warpEdge`, off the same field).
    pub fn paintedDepth(self: *const Env, x: f32, z: f32) f32 {
        if (!self.waterAny) return 0;
        const e = self.waterEdgeAt(x, z);
        const q = glsl.warpEdge(x, z, e, true);
        const v = self.waterFieldAt(q[0], q[1], e == glsl.TILED) orelse return 0;
        const shore: f32 = @floatFromInt(gfx.WATER_SHORE);
        if (v <= shore) return 0;
        return (v - shore) / (255.0 - shore);
    }

    /// Flattens every water dweller's pool floor to `dwellerFloor`, masked to the PAINTED water cells so the shore is never carved; eight passes converge the inner disc. Returns the lattice points moved (`--fix-lurkers`).
    pub const POOL_DIG_R: f32 = 5.0;

    pub fn digPools(m: *wf.Map, radius: f32) usize {
        const step = m.heightStep();
        var moved: usize = 0;
        for (m.foes[0..m.nfoes]) |f| {
            if (foemod.poolBand(f.kind) == null) continue;
            _ = m.paintWater(f.x, f.z, step, true, null, null);
            const target = wf.heightOf(m.waterBaseAt(f.x, f.z)) + dwellerFloor();
            const xs = wf.pointSpan(f.x, radius, m.half, step, wf.HEIGHT_N) orelse continue;
            const zs = wf.pointSpan(f.z, radius, m.half, step, wf.HEIGHT_N) orelse continue;
            for (0..8) |_| {
                var iz = zs[0];
                while (iz <= zs[1]) : (iz += 1) {
                    var ix = xs[0];
                    while (ix <= xs[1]) : (ix += 1) {
                        const p = m.heightPoint(ix, iz);
                        const d = @sqrt((p[0] - f.x) * (p[0] - f.x) + (p[1] - f.z) * (p[1] - f.z));
                        if (d > radius) continue;
                        const wc = wf.gridIndex(m.half, wf.WATER_N, p[0], p[1]) orelse continue;
                        if (m.water[wc] == 0) continue;
                        const i = iz * wf.HEIGHT_N + ix;
                        const cur = wf.heightOf(m.height[i]);
                        const want = mathx.lerpF(cur, target, mathx.smoothstep(radius, radius * wf.SCULPT_FEATHER, d));
                        const v = wf.heightByte(want);
                        if (m.height[i] == v) continue;
                        m.height[i] = v;
                        moved += 1;
                    }
                }
            }
        }
        return moved;
    }

    pub fn wadeDepth(self: *const Env, x: f32, z: f32) f32 {
        if (self.paintedDepth(x, z) <= 0) return 0;
        return mathx.maxF(0, self.waterLevelAt(x, z) - self.groundAt(x, z));
    }

    /// THE AIR IN A CHAMBER IS DRY even where a pool is painted over the hill above it: the sheet is the LAND's, and a body under a roof is not in it. So is a deck stood clear of the sheet.
    pub fn wadeDepthUnder(self: *const Env, x: f32, z: f32, footY: f32) f32 {
        const deep = self.wadeDepth(x, z);
        if (deep <= 0 or self.underground(x, z, footY)) return 0;
        if (self.deckAt(x, z, footY)) |d| {
            if (d >= self.waterLevelAt(x, z)) return 0;
        }
        return deep;
    }

    pub fn deepRefused(self: *const Env, fromX: f32, fromZ: f32, toX: f32, toZ: f32, footY: f32) bool {
        return self.deepRefusedPast(fromX, fromZ, toX, toZ, WADE_MAX, footY);
    }

    /// Off `wadeDepthUnder`: the air in a chamber is dry under a painted pool.
    pub fn deepRefusedPast(self: *const Env, fromX: f32, fromZ: f32, toX: f32, toZ: f32, limit: f32, footY: f32) bool {
        const deep = self.wadeDepthUnder(toX, toZ, footY);
        return deep > limit and deep > self.wadeDepthUnder(fromX, fromZ, footY);
    }

    /// The liquid a body whose FEET are at `p` stands IN — none in a chamber, whatever is painted on the hill over it, and none over the sheet: in the air, on a deck, or on a bank the level does not reach.
    pub fn liquidUnder(self: *const Env, p: rl.Vector3) ?wf.Liquid {
        if (self.caveAny and self.underground(p.x, p.z, p.y)) return null;
        if (!self.inWater(p.x, p.z, 1.0)) return null;
        if (p.y > self.waterLevelAt(p.x, p.z)) return null;
        return self.liquidAt(p.x, p.z);
    }

    /// Squared perpendicular distance off the ray; measured from the ORIGIN for anything behind it.
    fn rayPerp2(origin: rl.Vector3, dir: rl.Vector3, at: rl.Vector3) f32 {
        const oc = mathx.subV(at, origin);
        const along = mathx.maxF(oc.x * dir.x + oc.y * dir.y + oc.z * dir.z, 0);
        return mathx.maxF((oc.x * oc.x + oc.y * oc.y + oc.z * oc.z) - along * along, 0);
    }

    fn everyCell(_: void, _: *const Index, _: usize) bool {
        return true;
    }

    /// THE ONE WALK OVER BOTH INDEXES. `cellOk` is the only thing a caller may add and it is asked per CELL, before its props are touched, so the two callers cannot drift on what "visible" means.
    fn eachVisible(
        self: *const Env,
        view: *const View,
        cellCtx: anytype,
        comptime cellOk: fn (@TypeOf(cellCtx), *const Index, usize) bool,
        ctx: anytype,
        comptime visit: fn (@TypeOf(ctx), u32) void,
    ) void {
        for ([_]*const Index{ &self.stx, &self.flx }) |idx| {
            var c: usize = 0;
            while (c < NCELL) : (c += 1) {
                if (idx.start[c] == idx.start[c + 1]) continue;
                if (!cellOk(cellCtx, idx, c)) continue;
                if (!idx.cellSeen(c, view)) continue;
                var k = idx.start[c];
                while (k < idx.start[c + 1]) : (k += 1) {
                    const pi = idx.items[k];
                    const pr = &self.props[pi];
                    const nfo = props.info(pr.kind);
                    if (!view.visible(pr.pos, reachOf(pr, nfo), nfo.view)) continue;
                    visit(ctx, pi);
                }
            }
        }
    }

    /// THE CELLS THE RAY PASSES THROUGH, out of the ones the lens can see: `eachInView`'s frustum walk plus the cell's own sphere
    /// against the LINE. A DDA loses to this — a prop sits in the one cell its origin falls in, so the walk would need padding by the widest `bound`.
    fn eachPropOnRay(
        self: *const Env,
        view: *const View,
        origin: rl.Vector3,
        dir: rl.Vector3,
        ctx: anytype,
        comptime visit: fn (@TypeOf(ctx), u32) void,
    ) void {
        const Ray = struct {
            origin: rl.Vector3,
            dir: rl.Vector3,
            fn near(r: @This(), idx: *const Index, c: usize) bool {
                const vspan = (idx.yhi[c] - idx.ylo[c]) * 0.5;
                const rad = CELL_CIRCUM + idx.bound[c] + vspan;
                return rayPerp2(r.origin, r.dir, idx.cellAt(c)) <= rad * rad;
            }
        };
        self.eachVisible(view, Ray{ .origin = origin, .dir = dir }, Ray.near, ctx, visit);
    }

    pub fn pickIf(
        self: *const Env,
        view: *const View,
        origin: rl.Vector3,
        dir: rl.Vector3,
        ctx: anytype,
        comptime accept: fn (@TypeOf(ctx), u16) bool,
    ) ?usize {
        const Pick = struct {
            e: *const Env,
            origin: rl.Vector3,
            dir: rl.Vector3,
            ctx: @TypeOf(ctx),
            best: ?usize = null,
            bestT: f32 = std.math.floatMax(f32),

            fn at(p: *@This(), pi: u32) void {
                const pr = &p.e.props[pi];
                const ball = pickSphere(pr, props.info(pr.kind));
                const c = ball.c;
                const rad = ball.r;
                const oc = mathx.subV(c, p.origin);
                const along = oc.x * p.dir.x + oc.y * p.dir.y + oc.z * p.dir.z;
                if (along <= 0 or along >= p.bestT) return;
                const perp2 = (oc.x * oc.x + oc.y * oc.y + oc.z * oc.z) - along * along;
                if (perp2 > rad * rad) return;
                if (accept(p.ctx, pr.op)) {
                    p.bestT = along;
                    p.best = pi;
                }
            }
        };
        var p = Pick{ .e = self, .origin = origin, .dir = dir, .ctx = ctx };
        self.eachPropOnRay(view, origin, dir, &p, Pick.at);
        return p.best;
    }

    pub fn model(self: *const Env, kind: Kind) rl.Model {
        return self.models[@intFromEnum(kind)];
    }

    pub fn pickupModel(self: *const Env) rl.Model {
        return self.model(.pickup);
    }

    pub fn veil(self: *const Env, kind: Kind) ?rl.Model {
        return self.veils[@intFromEnum(kind)];
    }

    /// DEV SENSOR: `models` is written once, by `build`, and never again — so a prototype whose mesh has MOVED
    /// means something walked over the `Env`, and the fault that follows lands inside raylib where the cause
    /// is unreadable. Stamped at build and checked either side of every rebuild, so the panic names the stroke.
    fn stampOf(m: rl.Model) usize {
        return @intFromPtr(m.meshes) ^ (@intFromPtr(m.materials) *% 3) ^ (@intFromPtr(m.meshMaterial) *% 5) ^ @as(u32, @bitCast(m.meshCount));
    }

    fn watchModels(self: *const Env) void {
        for (self.models, 0..) |m, k| modelStamp[k] = stampOf(m);
        modelWatch = true;
    }

    pub fn checkModels(self: *const Env, where: []const u8) void {
        if (!modelWatch) return;
        for (self.models, 0..) |m, k| {
            if (stampOf(m) == modelStamp[k]) continue;
            std.debug.panic(
                "env: the model table was CLOBBERED by {s} — kind {d} now meshes 0x{x}, materials 0x{x}, meshCount {d}",
                .{ where, k, @intFromPtr(m.meshes), @intFromPtr(m.materials), m.meshCount },
            );
        }
    }

    pub fn setShader(self: *Env, sh: rl.Shader) void {
        self.ground.materials[0].shader = sh;
        for (&self.models) |*m| m.materials[0].shader = sh;
        for (&self.stows) |*m| {
            if (m.*) |*s| s.materials[0].shader = sh;
        }
        for (self.tiles[0..], self.tileBuilt[0..]) |*t, built| {
            if (built) t.materials[0].shader = sh;
        }
        // `drawGroundCasters` draws the cutaway in the tile's place.
        for (self.cutaways[0..], self.cutawayBuilt[0..]) |*t, built| {
            if (built) t.materials[0].shader = sh;
        }
        for (self.faces[0..], self.faceBuilt[0..]) |*f, built| {
            if (built) f.materials[0].shader = sh;
        }
        for (self.casters[0..], self.casterBuilt[0..]) |*f, built| {
            if (built) f.materials[0].shader = sh;
        }
        if (self.skirtBuilt) self.skirt.materials[0].shader = sh;
    }

    /// The editor's underground view: where a tile has a cutaway, the hill over its chambers is not drawn.
    /// DERIVED, never stored: a flag beside `cutOf` is a second half that can be set on its own, and a cutaway with no world behind it leaves every body on the hill in the air.
    pub fn cutaway() bool {
        return cutOf != null;
    }

    /// Takes the world it is a cutaway OF, so `bodyDrawn` — a free function with no `self` — can ask which surface a body stands on.
    pub fn setCutaway(on: bool, of: *const Env) void {
        cutOf = if (on) of else null;
    }

    pub fn drawGround(self: *Env, view: ?*const View) void {
        if (!self.tiled()) {
            const k = groundOut(self.mapHalf) / GROUND_HALF;
            rl.drawModelEx(self.ground, mathx.zero3, v3(0, 1, 0), 0, v3(k, 1, k), rl.Color.white);
            return;
        }
        for (self.tiles[0..], self.tileBuilt[0..], self.tileMid[0..], self.tileRad[0..], 0..) |t, built, mid, rad, i| {
            if (!built) continue;
            if (view) |vw| {
                if (!vw.visible(mid, rad, GROUND_HALF)) continue;
            }
            self.stat_draws += 1;
            const cut = cutaway() and self.cutawayBuilt[i];
            rl.drawModel(if (cut) self.cutaways[i] else t, mathx.zero3, 1.0, rl.Color.white);
        }
        if (self.skirtBuilt) rl.drawModel(self.skirt, mathx.zero3, 1.0, rl.Color.white);
    }

    /// Drawn OUTSIDE `drawGround`'s `groundMode`, so they take the stone albedo.
    pub fn drawCliffFaces(self: *Env, view: ?*const View) void {
        if (!self.tiled()) return;
        for (0..NTILES) |i| {
            const cut = cutaway() and self.cutFaceCut[i];
            if (if (cut) !self.cutFaceBuilt[i] else !self.faceBuilt[i]) continue;
            if (view) |vw| {
                if (!vw.visible(self.tileMid[i], self.tileRad[i], GROUND_HALF)) continue;
            }
            self.stat_draws += 1;
            rl.drawModel(if (cut) self.cutFaces[i] else self.faces[i], mathx.zero3, 1.0, rl.Color.white);
        }
    }

    pub fn drawCaveShells(self: *Env, view: ?*const View) void {
        if (!self.caveAny) return;
        for (self.shells[0..], self.shellBuilt[0..], self.tileMid[0..], self.tileRad[0..], 0..) |s, built, mid, rad, i| {
            if (!built) continue;
            if (view) |vw| {
                if (!vw.visible(mid, rad, GROUND_HALF)) continue;
            }
            self.stat_draws += 1;
            rl.drawModel(s, mathx.zero3, 1.0, rl.Color.white);
            if (!cutaway() and self.roofBuilt[i]) {
                self.stat_draws += 1;
                rl.drawModel(self.roofs[i], mathx.zero3, 1.0, rl.Color.white);
            }
        }
    }

    /// Depth pass only, and only the triangles that face AWAY from the sun (the caller culls front faces): the lit
    /// side of a hill never meets its own depth, so it cannot acne, and the far side is the silhouette that throws.
    pub fn drawGroundCasters(self: *Env, focus: rl.Vector3) void {
        if (!self.tiled()) return;
        for (self.tiles[0..], self.tileBuilt[0..], self.tileMid[0..], self.tileRad[0..], self.tileH[0..], 0..) |t, built, mid, rad, top, i| {
            if (!built) continue;
            if (!castsInto(focus, mid, rad, top)) continue;
            self.stat_draws += 1;
            // THE SAME MODEL `drawGround` PICKS: a hill the cutaway does not draw may not throw a shadow either, or the chamber under it is lit by nothing.
            const cut = cutaway() and self.cutawayBuilt[i];
            rl.drawModel(if (cut) self.cutaways[i] else t, mathx.zero3, 1.0, rl.Color.white);
        }
    }

    /// Depth pass only — the plate stands inside the rock.
    pub fn drawCliffCasters(self: *Env, focus: rl.Vector3) void {
        if (!self.tiled()) return;
        for (self.casters[0..], self.casterBuilt[0..], self.tileMid[0..], self.tileRad[0..], self.tileH[0..]) |c, built, mid, rad, top| {
            if (!built) continue;
            if (!castsInto(focus, mid, rad, top)) continue;
            self.stat_draws += 1;
            rl.drawModel(c, mathx.zero3, 1.0, rl.Color.white);
        }
    }

    pub fn drawProps(self: *Env, cull: Cull) void {
        self.checkModels("something since the last rebuild");
        self.drawIndexed(&self.stx, cull);
        self.drawStows(cull);
    }

    fn drawStows(self: *Env, cull: Cull) void {
        if (self.stowed) return;
        for (self.dressItems[0..self.ndress]) |pi| {
            const pr = &self.props[pi];
            const mdl = self.stows[@intFromEnum(pr.kind)] orelse continue;
            if (self.floats(pr)) continue;
            const nfo = props.info(pr.kind);
            const near = cull.propNear(pr, nfo) orelse continue;
            const sc = v3(pr.scale, pr.scale, pr.scale);
            const fading = near < 1.0;
            if (fading) {
                if (self.scene) |s| s.beginFade(near);
            }
            rl.drawModelEx(mdl, pr.pos, v3(0, 1, 0), pr.yaw, sc, rl.Color.white);
            if (fading) {
                if (self.scene) |s| s.endFade();
            }
        }
    }

    pub fn resetStats(self: *Env) void {
        self.stat_draws = 0;
        self.stat_cells = 0;
    }

    pub fn placed(self: *const Env) []const Prop {
        return self.props[0..self.nprops];
    }

    pub fn propCount(self: *const Env) usize {
        return self.nprops;
    }

    fn siteList(self: *const Env, items: []const u32, out: []Site) usize {
        var n: usize = 0;
        for (items) |pi| {
            if (n >= out.len) break;
            const pr = &self.props[pi];
            out[n] = .{ .pos = pr.pos, .yaw = pr.yaw, .scale = pr.scale, .op = pr.op };
            n += 1;
        }
        return n;
    }

    pub fn chestSites(self: *const Env, out: []Site) usize {
        return self.siteList(self.chestItems[0..self.nchests], out);
    }
    pub fn setPickupDraw(self: *Env, i: usize, left: f32, gone: bool) void {
        if (i >= self.npickups) return;
        const pr = &self.props[self.pickupItems[i]];
        pr.shrink = mathx.clampF(left, 0, 1);
        pr.gone = gone;
    }
    pub fn pickupSites(self: *const Env, out: []Site) usize {
        return self.siteList(self.pickupItems[0..self.npickups], out);
    }
    pub fn restSites(self: *const Env, out: []restmod.Site) usize {
        var n: usize = 0;
        for (self.restItems[0..self.nrests]) |pi| {
            if (n >= out.len) break;
            const pr = &self.props[pi];
            out[n] = restmod.siteFromProp(pr.pos, pr.yaw);
            n += 1;
        }
        return n;
    }

    pub fn solidCount(self: *const Env) usize {
        return self.nsolids;
    }
    /// The face rock's own colliders and the cap that PANICS on load past it — `--shot-land` prints the headroom, because a tile build wants a GL context.
    pub fn cliffSolidCount(self: *const Env) struct { n: usize, cap: usize } {
        return .{ .n = self.ncliffSolids, .cap = MAX_CLIFF_SOLIDS };
    }
    pub fn lightCount(self: *const Env) usize {
        return self.nlights;
    }

    /// GROUND COVER IS NOT LIFTED WITH THE REST (`FLORA_FLOOR`) — the boot screen's floor of 2600 m put 7,904 tufts on the frame against 798 in play, and past 180 m a tuft is under two pixels.
    pub fn drawFlora(self: *Env, view: *const View) void {
        var v = view.*;
        v.floor = mathx.minF(v.floor, FLORA_FLOOR);
        self.drawIndexed(&self.flx, .{ .view = v });
    }

    pub fn drawVeils(self: *Env, view: *const View) void {
        for (self.dressItems[0..self.ndress]) |pi| {
            const pr = &self.props[pi];
            if (pr.gone or self.floats(pr)) continue;
            const mdl = self.veils[@intFromEnum(pr.kind)] orelse continue;
            const nfo = props.info(pr.kind);
            const bound = reachOf(pr, nfo);
            if (!view.visible(pr.pos, bound, nfo.view)) continue;
            self.stat_draws += 1;
            const sc = v3(pr.scale, pr.scale, pr.scale);
            const alpha = pr.shrink * pr.fade * view.nearness(pr.pos, bound, nfo.view);
            const fading = alpha < 1.0;
            if (fading) {
                if (self.scene) |sn| sn.beginFade(alpha);
            }
            const tint = if (pr.ward > 0 and self.wardShut[pr.ward - 1]) propfx.FOG_SHUT_TINT else rl.Color.white;
            rl.drawModelEx(mdl, pr.pos, v3(0, 1, 0), pr.yaw, sc, tint);
            if (fading) {
                if (self.scene) |sn| sn.endFade();
            }
        }
    }

    fn drawIndexed(self: *Env, idx: *const Index, cull: Cull) void {
        const casters_only = cull == .sun;
        var c: usize = 0;
        while (c < NCELL) : (c += 1) {
            if (idx.start[c] == idx.start[c + 1]) continue;
            switch (cull) {
                .view => |*vw| {
                    if (!idx.cellSeen(c, vw)) continue;
                },
                .sun => |focus| {
                    if (!castsInto(focus, idx.cellAt(c), CELL_CIRCUM + idx.bound[c], idx.top[c])) continue;
                },
            }
            self.stat_cells += 1;
            var k = idx.start[c];
            while (k < idx.start[c + 1]) : (k += 1) {
                const pr = &self.props[idx.items[k]];
                if (pr.gone or self.floats(pr)) continue;
                const nfo = props.info(pr.kind);
                if (casters_only and !nfo.casts) continue;
                const near = cull.propNear(pr, nfo) orelse continue;
                if (!casters_only and pr.fade < FADE_SOLID and !veilThins(nfo)) continue;
                self.stat_draws += 1;
                const alpha = pr.shrink * (1.0 - pr.dissolve) * near;
                if (!casters_only and alpha < 1.0) {
                    if (self.scene) |s| s.beginFade(alpha);
                    self.drawProp(pr);
                    if (self.scene) |s| s.endFade();
                } else {
                    self.drawProp(pr);
                }
            }
        }
    }

    pub fn eachInView(
        self: *const Env,
        view: *const View,
        ctx: anytype,
        comptime visit: fn (@TypeOf(ctx), u32) void,
    ) void {
        self.eachVisible(view, {}, everyCell, ctx, visit);
    }

    pub fn ownedBy(self: *const Env, op: u16) usize {
        return if (op < self.opOwned.len) self.opOwned[op] else 0;
    }

    fn drawProp(self: *const Env, pr: *const Prop) void {
        const s = pr.scale * pr.shrink;
        const sc = v3(s, s, s);
        const nfo = props.info(pr.kind);
        if (nfo.stack > 0 and pr.rise > 0) return self.drawStack(pr, nfo, sc);
        if (pr.lean == 0) {
            rl.drawModelEx(self.models[@intFromEnum(pr.kind)], pr.pos, v3(0, 1, 0), pr.yaw, sc, rl.Color.white);
            return;
        }
        var mdl = self.models[@intFromEnum(pr.kind)];
        mdl.transform = rl.math.matrixRotateY(mathx.radians(pr.yaw));
        rl.drawModelEx(mdl, pr.pos, leanAxis(pr.leanDir), pr.lean, sc, rl.Color.white);
    }

    fn drawStack(self: *const Env, pr: *const Prop, nfo: *const props.Info, sc: rl.Vector3) void {
        const seg = nfo.stack * pr.scale;
        if (seg <= 1e-3) return;
        const n = sectionsIn(pr.rise, seg);
        const run: f32 = if (nfo.flight) |fl| fl.run * pr.scale else 0;
        const th = mathx.radians(pr.yaw);
        var i: u32 = 0;
        while (i < n) : (i += 1) {
            const k = @as(f32, @floatFromInt(i)) * pr.shrink;
            const at = v3(pr.pos.x - mathx.sinf(th) * run * k, pr.pos.y + k * seg, pr.pos.z - mathx.cosf(th) * run * k);
            // A ladder turns every other section or its wabi-sabi bands the run; a flight keeps climbing.
            const yaw = pr.yaw + if (run == 0 and i % 2 == 1) @as(f32, 180) else 0;
            rl.drawModelEx(self.models[@intFromEnum(pr.kind)], at, v3(0, 1, 0), yaw, sc, rl.Color.white);
        }
    }

    pub fn drawThinned(self: *Env, view: *const View) void {
        var order: [OCCL_MAX]u32 = undefined;
        var far: [OCCL_MAX]f32 = undefined;
        var n: usize = 0;
        for (self.occl[0..self.noccl]) |pi| {
            const pr = &self.props[pi];
            if (pr.gone) continue;
            if (pr.fade >= FADE_SOLID) continue;
            const nfo = props.info(pr.kind);
            if (veilThins(nfo)) continue;
            if (!view.visible(pr.pos, reachOf(pr, nfo), nfo.view)) continue;
            const d = mathx.dist2XZ(pr.pos, view.pos);
            var i = n;
            while (i > 0 and far[i - 1] < d) : (i -= 1) {
                order[i] = order[i - 1];
                far[i] = far[i - 1];
            }
            order[i] = pi;
            far[i] = d;
            n += 1;
        }
        if (n == 0) return;
        rl.gl.rlSetBlendFactors(gfx.GL_ZERO, gfx.GL_ONE, gfx.GL_FUNC_ADD);
        for (order[0..n]) |pi| {
            const pr = &self.props[pi];
            const windy = props.info(pr.kind).flora;
            if (windy) {
                if (self.scene) |s| s.setWind(true);
            }
            self.stat_draws += 2;
            rl.gl.rlSetBlendMode(@intFromEnum(rl.gl.rlBlendMode.rl_blend_custom));
            self.drawProp(pr);
            rl.gl.rlSetBlendMode(@intFromEnum(rl.gl.rlBlendMode.rl_blend_alpha));
            if (self.scene) |s| s.beginFade(pr.fade);
            self.drawProp(pr);
            if (self.scene) |s| s.endFade();
            if (windy) {
                if (self.scene) |s| s.setWind(false);
            }
        }
    }

    fn lightOf(self: *const Env, wl: WorldLight, t: f32) ?gfx.Light {
        const owner = &self.props[wl.prop];
        if (owner.gone) return null;
        const k = 1.0 + wl.flicker * mathx.gutter(t, wl.phase);
        return .{
            .pos = wl.base.pos,
            .col = mathx.scaleV(wl.base.col, mathx.maxF(k, 0.05) * owner.shrink),
            .radius = wl.base.radius,
            .under = self.shelterAt(wl.base.pos.x, wl.base.pos.y, wl.base.pos.z),
        };
    }

    pub fn pickLights(self: *const Env, view: *const View, t: f32, out: []gfx.Light) usize {
        var key: [gfx.MAX_LIGHTS]f32 = undefined;
        const cap = @min(out.len, key.len);
        var n: usize = 0;
        var cut: f32 = std.math.floatMax(f32);
        for (self.lights[0..self.nlights]) |wl| {
            const reach = view.nearness(wl.base.pos, wl.base.radius, LIGHT_REACH);
            if (reach <= 0) continue;
            var lit = self.lightOf(wl, t) orelse continue;
            lit.col = mathx.scaleV(lit.col, reach);
            const k = lightKey(view, wl);
            if (n < cap) {
                out[n] = lit;
                key[n] = k;
                n += 1;
                continue;
            }
            var worst: usize = 0;
            for (key[0..n], 0..) |kk, i| {
                if (kk > key[worst]) worst = i;
            }
            if (k < key[worst]) {
                cut = mathx.minF(cut, key[worst]);
                out[worst] = lit;
                key[worst] = k;
            } else {
                cut = mathx.minF(cut, k);
            }
        }
        for (out[0..n], key[0..n]) |*p, k| {
            p.col = mathx.scaleV(p.col, slotFade(k, cut));
        }
        return n;
    }

    pub fn uploadLights(self: *const Env, scene: *gfx.Scene, view: *const View, t: f32, reserved: []const gfx.Light) void {
        comptime std.debug.assert(gfx.MAX_LIGHTS > 1);
        var picked: [gfx.MAX_LIGHTS]gfx.Light = undefined;
        const keep = @min(reserved.len, gfx.MAX_LIGHTS / 2);
        var n = self.pickLights(view, t, picked[0 .. picked.len - keep]);
        for (reserved[0..keep]) |c| {
            picked[n] = c;
            n += 1;
        }
        scene.setLights(picked[0..n]);
    }
};

/// How finely a sight line is walked for rock. Half a passage's width, so a wall between two bodies is never stepped over.
const ROCK_PROBE: f32 = 1.0;

fn normalAt(n: [4]rl.Vector3, u: f32, w: f32) rl.Vector3 {
    const x = caves.bilerp(.{ n[0].x, n[1].x, n[2].x, n[3].x }, u, w);
    const y = caves.bilerp(.{ n[0].y, n[1].y, n[2].y, n[3].y }, u, w);
    const z = caves.bilerp(.{ n[0].z, n[1].z, n[2].z, n[3].z }, u, w);
    const len = @sqrt(x * x + y * y + z * z);
    if (len < 1e-5) return v3(0, 1, 0);
    return v3(x / len, y / len, z / len);
}

fn shapeCentre(s: *const caves.Shape) [2]f32 {
    var cx: f32 = 0;
    var cz: f32 = 0;
    for (s.pts[0..s.n]) |q| {
        cx += q[0];
        cz += q[1];
    }
    const n: f32 = @floatFromInt(s.n);
    return .{ cx / n, cz / n };
}

const CaveCell = struct {
    /// World position of the cell's low corner and its span.
    x0: f32,
    z0: f32,
    step: f32,
    cov: [4]f32,
    floor: [4]f32,
    roof: [4]f32,
    land: [4]f32,

    fn at(_: *const CaveCell, u: [2]f32, v: [4]f32) f32 {
        return caves.bilerp(v, u[0], u[1]);
    }

    fn world(self: *const CaveCell, u: [2]f32, y: f32) rl.Vector3 {
        return v3(self.x0 + u[0] * self.step, y, self.z0 + u[1] * self.step);
    }

    /// The ceiling in a breached cell is the sky, so its walls run up to the HILL and not to a roof that is no longer there.
    fn top(self: *const CaveCell, u: [2]f32) f32 {
        const r = self.at(u, self.roof);
        return @max(self.at(u, self.floor), @min(self.at(u, self.land), r));
    }

    fn thickness(self: *const CaveCell, u: [2]f32) f32 {
        return self.at(u, self.land) - self.at(u, self.roof);
    }

    fn hasOpening(self: *const CaveCell) bool {
        const cell = caves.cellShapes(self.cov, caves.bilerp(self.cov, 0.5, 0.5));
        for (cell.open[0..cell.nopen]) |s| {
            for (s.pts[0..s.n]) |u| {
                if (self.thickness(u) <= 0) return true;
            }
        }
        return false;
    }

    fn roofed(self: *const CaveCell, s: caves.Shape) caves.Shape {
        var out = caves.Shape{};
        for (0..s.n) |i| {
            const a = s.pts[i];
            const b = s.pts[(i + 1) % s.n];
            const ina = self.thickness(a) > 0;
            const inb = self.thickness(b) > 0;
            if (ina) {
                out.pts[out.n] = a;
                out.n += 1;
            }
            if (ina != inb) {
                var lo = a;
                var hi = b;
                for (0..18) |_| {
                    const mid = [2]f32{ (lo[0] + hi[0]) * 0.5, (lo[1] + hi[1]) * 0.5 };
                    if ((self.thickness(mid) > 0) == ina) lo = mid else hi = mid;
                }
                out.pts[out.n] = .{ (lo[0] + hi[0]) * 0.5, (lo[1] + hi[1]) * 0.5 };
                out.n += 1;
            }
        }
        return out;
    }
};

fn shapeTri(s: *const caves.Shape, k: usize) caves.Shape {
    var tri = caves.Shape{ .n = 3 };
    tri.pts[0] = s.pts[0];
    tri.pts[1] = s.pts[k];
    tri.pts[2] = s.pts[k + 1];
    return tri;
}

fn shellRoof(b: *gfx.Builder, c: *const CaveCell, s: *const caves.Shape) void {
    var i: usize = 1;
    while (i + 1 < s.n) : (i += 1) {
        const roofed = c.roofed(shapeTri(s, i));
        shellFan(b, c, &roofed, c.roof, false);
    }
}

test "short projectile steps stop when the endpoint enters cave rock" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.caveAny = true;
    @memset(&e.caveCovSrc, 255);
    @memset(&e.caveFloorSrc, wf.caveByte(-5));
    @memset(&e.caveRoofSrc, wf.caveByte(-2));
    const from = v3(0, -2.1, 0);
    try std.testing.expect(!e.shotHitsRock(from, v3(0.25, -2.1, 0)));
    try std.testing.expect(e.shotHitsRock(from, v3(0, -1.85, 0)));
}

test "terrain editor: a cave mouth clips roof and hillside to the same intersection" {
    const c = CaveCell{
        .x0 = 0,
        .z0 = 0,
        .step = 1.25,
        .cov = .{ 1, 1, 1, 1 },
        .floor = .{ -4, -4, -4, -4 },
        .roof = .{ -1, -1, -1, -1 },
        .land = .{ -2, -2, 2, 2 },
    };
    try std.testing.expect(c.hasOpening());
    const cell = caves.cellShapes(c.cov, 1);
    const s = &cell.open[0];
    var seams: usize = 0;
    for (1..s.n - 1) |i| {
        const roof = c.roofed(shapeTri(s, i));
        for (roof.pts[0..roof.n]) |u| {
            try std.testing.expect(c.thickness(u) >= -0.0001);
            if (u[0] > 0.001 and u[0] < 0.999) {
                try std.testing.expectApproxEqAbs(c.at(u, c.land), c.at(u, c.roof), 0.0001);
                seams += 1;
            }
            try std.testing.expect(c.top(u) <= c.at(u, c.land) + 0.0001);
        }
    }
    try std.testing.expect(seams >= 2);
}

fn landShellFan(b: *gfx.Builder, c: *const CaveCell, s: *const caves.Shape, nrm: [4]rl.Vector3, base: [2]f32) void {
    var i: usize = 1;
    while (i + 1 < s.n) : (i += 1) {
        const tri = shapeTri(s, i);
        var p: [3]rl.Vector3 = undefined;
        var n: [3]rl.Vector3 = undefined;
        for (tri.pts[0..3], 0..) |u, k| {
            p[k] = c.world(u, c.at(u, c.land));
            n[k] = normalAt(nrm, (base[0] + u[0]) * 0.5, (base[1] + u[1]) * 0.5);
        }
        b.triSmooth(p[0], p[1], p[2], n[0], n[1], n[2], rl.Color.white);
    }
}

fn shellFan(b: *gfx.Builder, c: *const CaveCell, s: *const caves.Shape, y: [4]f32, up: bool) void {
    if (s.n < 3) return;
    var i: usize = 1;
    while (i + 1 < s.n) : (i += 1) {
        const a = s.pts[0];
        const p = s.pts[i];
        const q = s.pts[i + 1];
        const va = c.world(a, c.at(a, y));
        const vp = c.world(p, c.at(p, y));
        const vq = c.world(q, c.at(q, y));
        const na = shellNormal(c, a, y, up);
        const np = shellNormal(c, p, y, up);
        const nq = shellNormal(c, q, y, up);
        if (up) {
            shellTri(b, .{ va, vp, vq }, .{ na, np, nq });
        } else {
            shellTri(b, .{ va, vq, vp }, .{ na, nq, np });
        }
    }
}

fn shellNormal(c: *const CaveCell, u: [2]f32, y: [4]f32, up: bool) rl.Vector3 {
    const dx = mathx.lerpF(y[3] - y[0], y[2] - y[1], u[1]) / c.step;
    const dz = mathx.lerpF(y[1] - y[0], y[2] - y[3], u[0]) / c.step;
    return mathx.scaleV(mathx.normV(v3(-dx, 1, -dz)), if (up) 1 else -1);
}

fn shellTri(b: *gfx.Builder, p: [3]rl.Vector3, n: [3]rl.Vector3) void {
    var colors: [3]rl.Color = undefined;
    for (p, 0..) |v, i| {
        const broad = vnoise2(v.x * 0.24, v.z * 0.24);
        const strata = mathx.sinf(v.y * 2.6 + broad * 1.8);
        colors[i] = mathx.lerpColor(art.CLIFF_DK, art.CLIFF_ROCK, 0.72 + broad * 0.12 + strata * 0.07);
    }
    b.triColored(p, n, colors);
}

fn shellWalls(b: *gfx.Builder, c: *const CaveCell, s: *const caves.Shape, fields: caves.Fields) void {
    if (s.n < 3) return;
    const mid = shapeCentre(s);
    for (0..s.n) |i| {
        if (!s.wall[i]) continue;
        const ua = s.pts[i];
        const ub = s.pts[(i + 1) % s.n];
        const f0 = c.at(ua, c.floor);
        const f1 = c.at(ub, c.floor);
        const t0 = c.top(ua);
        const t1 = c.top(ub);
        if (t0 - f0 < 1e-3 and t1 - f1 < 1e-3) continue;
        var nx = ub[1] - ua[1];
        var nz = ua[0] - ub[0];
        if (nx * (mid[0] - ua[0]) + nz * (mid[1] - ua[1]) < 0) {
            nx = -nx;
            nz = -nz;
        }
        const len = @sqrt(nx * nx + nz * nz);
        if (len < 1e-5) continue;
        nx /= len;
        nz /= len;
        const wa = c.world(ua, f0);
        const wb = c.world(ub, f1);
        const ga = caves.covGrad(fields, wa.x, wa.z);
        const gb = caves.covGrad(fields, wb.x, wb.z);
        const na = mathx.normV(v3(ga[0], 0, ga[1]));
        const nb = mathx.normV(v3(gb[0], 0, gb[1]));
        var left: [5]rl.Vector3 = undefined;
        var right: [5]rl.Vector3 = undefined;
        for (0..5) |j| {
            const t = @as(f32, @floatFromInt(j)) * 0.25;
            const bulge = mathx.sinf(t * std.math.pi) * 0.18;
            const da = bulge * (0.65 + 0.35 * vnoise2(wa.x * 0.4, wa.z * 0.4));
            const db = bulge * (0.65 + 0.35 * vnoise2(wb.x * 0.4, wb.z * 0.4));
            left[j] = v3(wa.x - na.x * da, mathx.lerpF(f0, t0, t), wa.z - na.z * da);
            right[j] = v3(wb.x - nb.x * db, mathx.lerpF(f1, t1, t), wb.z - nb.z * db);
        }
        for (0..4) |j| {
            const a = left[j];
            const bb = left[j + 1];
            const cc = right[j + 1];
            const d = right[j];
            const normal = mathx.normV(mathx.crossV(mathx.subV(bb, a), mathx.subV(d, a)));
            if (normal.x * nx + normal.z * nz >= 0) {
                shellTri(b, .{ a, bb, cc }, .{ na, na, nb });
                shellTri(b, .{ a, cc, d }, .{ na, nb, nb });
            } else {
                shellTri(b, .{ a, d, cc }, .{ na, nb, nb });
                shellTri(b, .{ a, cc, bb }, .{ na, nb, na });
            }
        }
    }
}

pub fn castsInto(focus: rl.Vector3, pos: rl.Vector3, bound: f32, top: f32) bool {
    const reach = shadowBox() + bound + top * gfx.sunReach;
    return mathx.dist2XZ(focus, pos) <= reach * reach;
}

/// `drawIndexed`'s per-prop test for a MOVING body, which has no cell to be culled by first.
/// THE ONE GATE EVERY BODY ANSWERS — foes, folk and chests. `at` is the body's FEET, which is what decides which world it is in.
pub fn bodyDrawn(cull: Cull, at: rl.Vector3, bound: f32, reach: f32) bool {
    if (cutOf) |e| {
        if (e.floatsAt(at.x, at.z, at.y)) return false;
    }
    return switch (cull) {
        .view => |*vw| vw.visible(at, bound, reach),
        .sun => |focus| castsInto(focus, at, bound, bound),
    };
}

var cutOf: ?*const Env = null;

const cross = mathx.crossV;

fn inward(a: rl.Vector3, b: rl.Vector3, inside: rl.Vector3) rl.Vector3 {
    const n = mathx.normV(cross(a, b));
    const d = n.x * inside.x + n.y * inside.y + n.z * inside.z;
    return if (d < 0) mathx.scaleV(n, -1) else n;
}

fn unloadTerrain(model: rl.Model) void {
    var m = model;
    m.materials[0].shader.id = rl.gl.rlGetShaderIdDefault();
    rl.unloadModel(m);
}

fn tileOf(point: usize) usize {
    return @min(point / (TCHUNK - 1), TILES - 1);
}

/// The cell's four corners in world xz, wound the way the terrain quad winds them.
fn cellRing(a: [2]f32, c: [2]f32) [4][2]f32 {
    var out: [4][2]f32 = undefined;
    for (wf.CLIFF_RING, 0..) |r, i| {
        out[i] = .{ a[0] + r[0] * (c[0] - a[0]), a[1] + r[1] * (c[1] - a[1]) };
    }
    return out;
}

fn cellWorld(uv: [2]f32, a: [2]f32, c: [2]f32) [2]f32 {
    return .{ a[0] + uv[0] * (c[0] - a[0]), a[1] + uv[1] * (c[1] - a[1]) };
}

/// A point of a cut cell's flat: on the side's own bilinear, with that surface's normal.
fn fanPoint(uv: [2]f32, a: [2]f32, c: [2]f32, vals: [4]f32) struct { p: rl.Vector3, n: rl.Vector3 } {
    const w = cellWorld(uv, a, c);
    const cellW = c[0] - a[0];
    const du = mathx.lerpF(vals[3] - vals[0], vals[2] - vals[1], uv[1]) / cellW;
    const dv = mathx.lerpF(vals[1] - vals[0], vals[2] - vals[3], uv[0]) / cellW;
    return .{ .p = v3(w[0], wf.ringLerp(vals, uv[0], uv[1]), w[1]), .n = mathx.normV(v3(-du, 1, -dv)) };
}

/// A fan over a polygon given in CELL units, every vertex on the side's bilinear — corner for corner with `wf.sampleHeight`.
fn cliffFan(b: *gfx.Builder, env: ?*const Env, poly: []const [2]f32, a: [2]f32, c: [2]f32, vals: [4]f32) void {
    if (poly.len < 3) return;
    const p0 = fanPoint(poly[0], a, c, vals);
    var i: usize = 1;
    while (i + 1 < poly.len) : (i += 1) {
        const p1 = fanPoint(poly[i], a, c, vals);
        const p2 = fanPoint(poly[i + 1], a, c, vals);
        caveClippedTri(b, env, .{ p0.p, p1.p, p2.p }, .{ p0.n, p1.n, p2.n }, rl.Color.white);
    }
}

/// The vertical strip between OUR floor and THEIRS along a shared edge, both windings, whichever stands HIGHER: dropped only downward it left the neighbour's ramp hanging over our low floor.
fn cellSkirt(b: *gfx.Builder, env: ?*const Env, q0: [2]f32, q1: [2]f32, y0: f32, y1: f32, o0: f32, o1: f32) void {
    if (@abs(y0 - o0) < 1e-4 and @abs(y1 - o1) < 1e-4) return;
    const dx = q1[0] - q0[0];
    const dz = q1[1] - q0[1];
    const l = @sqrt(dx * dx + dz * dz);
    if (l < 1e-5) return;
    const n = v3(dz / l, 0, -dx / l);
    const a0 = v3(q0[0], y0, q0[1]);
    const a1 = v3(q1[0], y1, q1[1]);
    const b0 = v3(q0[0], o0, q0[1]);
    const b1 = v3(q1[0], o1, q1[1]);
    for ([_][3]rl.Vector3{ .{ a0, a1, b1 }, .{ a0, b1, b0 }, .{ a0, b0, b1 }, .{ a0, b1, a1 } }) |tri| caveClippedTri(b, env, tri, .{ n, n, n }, rl.Color.white);
}

/// The neighbour's surface at a point of the shared edge `eg`: a stair's tread, else the line through the two corners they share.
fn edgeOther(uv: [2]f32, eg: usize, h: [4]f32, tread: ?f32) f32 {
    if (tread) |y| return y;
    const j = (eg + 1) % 4;
    const t = (uv[0] - wf.CLIFF_RING[eg][0]) * (wf.CLIFF_RING[j][0] - wf.CLIFF_RING[eg][0]) +
        (uv[1] - wf.CLIFF_RING[eg][1]) * (wf.CLIFF_RING[j][1] - wf.CLIFF_RING[eg][1]);
    return mathx.lerpF(h[eg], h[j], mathx.clampF(t, 0, 1));
}

/// A painted face is built from `proprock.CliffKind`'s vocabulary: the kind's courses set the band height, `blocky` how proud the strata stand, `cleft` the vertical grooves, `ivy` the curtains, `broken` the talus. The kind field is ~27 m wide.
/// THE WALL IS A PLANE AND THE ROCK IS SHAPES ON IT — never per-cell wander (`reliefAt` is a field of world position, so shared columns agree).
const FACE_SPAN_M: f32 = 0.7;
const FACE_SPANS_MAX: usize = 6;
const FACE_ROWS_MAX: usize = 14;
/// The geometry hugs the cut within this of the lip, so the shelf edge meets it; the foot may batter out.
const FACE_EASE: f32 = 0.50;
/// The shadow plate: this far inside the rock and this far under the lip, so neither the face nor the shelf reads its own depth back.
const FACE_SHADOW_IN: f32 = 0.7;
const FACE_SHADOW_LIP: f32 = 0.2;
/// The relief the SHADING sees, in metres. 0.45 tilted the sheet's normals past 45° where the noise is steep; the wall is a plane and the rock stood on it carries the relief.
const FACE_BUMP: f32 = 0.10;
/// Below this a face is a step, not a cliff, and gets no rock stood against it.
const FACE_ROCK_MIN_DROP: f32 = 1.6;
/// Metres of run between the columns of rock a cut is dressed with, and metres of face between the rows. The rocks are 2.4-4.4 m across and 1.7-3.4 m tall, so both are inside their own size and the masses overlap into one broken face.
const FACE_ROCK_RUN: f32 = 1.9;
const FACE_ROCK_RISE: f32 = 1.35;
/// How much of a rock's OWN depth stands in front of the cut, +- the spread. The rest is inside the hill.
const FACE_ROCK_PROUD: f32 = 0.24;
const FACE_ROCK_PROUD_VAR: f32 = 0.07;
const FACE_ROCK_SCALE: f32 = 1.0;
const FACE_ROCK_SCALE_VAR: f32 = 0.32;
/// Per-rock jitter: radians off the cut's own bearing, and a share of `FACE_ROCK_RUN` along it. Both are what stop a column reading as a stack.
const FACE_ROCK_TURN: f32 = 0.55;
const FACE_ROCK_DRIFT: f32 = 0.30;
/// The tallest column a station may stand. At `FACE_ROCK_RISE` a row this is a 21 m face, past anything the lattice can cut.
const FACE_ROCK_ROWS: u32 = 16;
/// A rock cresting more than this over the lip is dropped: the plateau above the cut stays a straight line.
const FACE_ROCK_CREST: f32 = 0.30;
/// How far the bottom row is bedded below the low ground, as a share of its own height, so no rock sits on the grass like a dropped ball.
const FACE_ROCK_FOOT: f32 = 0.34;
/// Only the rows a body can walk into stand colliders; above this off the low ground the cut's own wall is what stops him.
const FACE_ROCK_SOLID_H: f32 = 2.6;
/// No rock stands within this of a ladder's foot or a flight's head: the rungs and the top tread have to meet bare wall.
const FACE_ROCK_CLEAR: f32 = 1.0;
/// A lobe standing less than this past the cut is the cut's own wall.
const FACE_SOLID_MIN: f32 = 0.08;
/// Albedo factor on the sheet behind the stamped rock, so the recess reads darker than the rock (screen 0.66^(1/2.2) = 0.83).
const FACE_SHEET_DIM: f32 = 0.66;
/// A face standing in water: wet stone to `FACE_WET_H` over the sheet, a pale tide line to `FACE_TIDE_H`.
const FACE_WET_H: f32 = 0.45;
const FACE_TIDE_H: f32 = 0.9;
const FACE_FILLET_MIN: f32 = 0.14;
const FACE_FILLET_MAX: f32 = 0.55;

pub const Face = struct {
    b: *gfx.Builder,
    sb: ?*gfx.Builder,
    env: ?*const Env,
    dress: bool = true,
    solids: ?*StampSolids = null,
    fall: ?*gfx.Builder = null,

    fn ground(self: Face, x: f32, z: f32, fallback: f32) f32 {
        const e = self.env orelse return fallback;
        return e.groundAt(x, z);
    }
    fn wet(self: Face, x: f32, z: f32) bool {
        const e = self.env orelse return false;
        return e.paintedDepth(x, z) > 0;
    }
    fn level(self: Face, x: f32, z: f32) f32 {
        const e = self.env orelse return WATER_Y;
        return e.waterLevelAt(x, z);
    }
    /// Everything `b` has taken since `from` casts too.
    fn cast(self: Face, from: usize) void {
        if (self.sb) |sb| sb.copyFrom(self.b, from);
    }
};

/// One tile's stamped-rock colliders, gathered while it builds; `Env.cliffSolids` owns them after. A 16-cell tile can hold some forty stamps of a dozen lobes each; the cap is a panic like every other collider cap.
pub const StampSolids = struct {
    buf: [MAX_TILE_STAMPS]collision.Solid = undefined,
    n: usize = 0,
};
const MAX_TILE_STAMPS = 640;

const SHELTER_BAND: usize = 32;

const TileOut = struct { stamps: StampSolids, tally: FaceTally };

/// A chord of the cut: the two lattice crossings its ends sit on.
pub const Chord = struct {
    u: [2]f32,
    w: [2]f32,

    fn len(self: Chord) f32 {
        const ex = self.w[0] - self.u[0];
        const ez = self.w[1] - self.u[1];
        return @sqrt(ex * ex + ez * ez);
    }
    /// Unit along the chord. `cliffWall` refuses a chord under 1e-4 before anything asks.
    fn along(self: Chord) [2]f32 {
        const l = self.len();
        return .{ (self.w[0] - self.u[0]) / l, (self.w[1] - self.u[1]) / l };
    }
};

fn faceKind(x: f32, z: f32) *const proprock.CliffKind {
    const n = vnoise2(x / 27.0 + 5.3, z / 27.0 - 2.1);
    const i: usize = @intFromFloat(@floor(mathx.clampF(n, 0, 0.999) * @as(f32, @floatFromInt(proprock.CLIFF_KINDS.len))));
    return &proprock.CLIFF_KINDS[i];
}

fn heightKey(y: f32, courseH: f32) u32 {
    return @bitCast(@as(i32, @intFromFloat(@floor(y / courseH))) + 2048);
}

/// Strata keyed on WORLD height, so a course runs level through every cell of a face.
fn strataTone(y: f32, courseH: f32) rl.Color {
    const r = wf.hashSigned(heightKey(y, courseH) *% 2654435761, 0x5A7A);
    if (r < -0.35) return art.CLIFF_DK;
    if (r > 0.72) return art.CLIFF_LT;
    return art.CLIFF_ROCK;
}

fn rockTone(rng: *mathx.Rng) rl.Color {
    const r = rng.float();
    if (r < 0.28) return art.CLIFF_LT;
    if (r < 0.52) return art.CLIFF_DK;
    return art.CLIFF_ROCK;
}

fn dimTone(c: rl.Color, k: f32) rl.Color {
    return .{
        .r = @intFromFloat(@as(f32, @floatFromInt(c.r)) * k),
        .g = @intFromFloat(@as(f32, @floatFromInt(c.g)) * k),
        .b = @intFromFloat(@as(f32, @floatFromInt(c.b)) * k),
        .a = c.a,
    };
}

fn wetTone(c: rl.Color) rl.Color {
    return .{
        .r = @intFromFloat(@as(f32, @floatFromInt(c.r)) * 0.50),
        .g = @intFromFloat(@as(f32, @floatFromInt(c.g)) * 0.53),
        .b = @intFromFloat(@as(f32, @floatFromInt(c.b)) * 0.64),
        .a = 255,
    };
}

/// The relief field, 0..1, over world position — two octaves, the coarse one leaning on the height.
fn reliefAt(x: f32, y: f32, z: f32) f32 {
    const big = vnoise2(x / 3.1 + y * 0.21 + 7.7, z / 3.1 - y * 0.17 + 2.9);
    const fine = vnoise2(x / 1.15 - y * 0.55 + 31.7, z / 1.15 + y * 0.48 - 12.3);
    return mathx.clampF(big * 0.68 + fine * 0.32, 0, 1);
}

/// The field's slope along the face and up it; a function of world position, so both cells of a shared column tilt it the same way.
fn reliefGrad(x: f32, y: f32, z: f32, ax: f32, az: f32) [2]f32 {
    const h: f32 = 0.15;
    const da = reliefAt(x + ax * h, y, z + az * h) - reliefAt(x - ax * h, y, z - az * h);
    const dy = reliefAt(x, y + h, z) - reliefAt(x, y - h, z);
    return .{ da / (2 * h), dy / (2 * h) };
}

/// An up-facing strip quad whatever way the chord runs: `p0`,`p1` take `near`, `q1`,`q0` take `far`.
fn fadeQuadUp(b: *gfx.Builder, p0: rl.Vector3, p1: rl.Vector3, q1: rl.Vector3, q0: rl.Vector3, near: rl.Color, far: rl.Color) void {
    var n = mathx.normV(mathx.crossV(mathx.subV(p1, p0), mathx.subV(q1, p0)));
    if (n.y < 0) {
        n = mathx.scaleV(n, -1);
        b.quadFade(p1, p0, q0, q1, n, near, far);
    } else {
        b.quadFade(p0, p1, q1, q0, n, near, far);
    }
}

var rockProto: [proprock.FACE_ROCK_SEEDS.len]?gfx.Builder = [_]?gfx.Builder{null} ** proprock.FACE_ROCK_SEEDS.len;
var rockMass: [proprock.FACE_ROCK_SEEDS.len]proprock.Masses = [_]proprock.Masses{.{}} ** proprock.FACE_ROCK_SEEDS.len;

fn rockProtoOf(i: usize) *const gfx.Builder {
    if (rockProto[i] == null) rockProto[i] = proprock.faceRockBuild(proprock.FACE_ROCK_SEEDS[i], &rockMass[i]);
    return &rockProto[i].?;
}

var tileCachesWarm = false;

/// The tile jobs READ `rockProtoOf` and `cliffseat.pieceOf` (and the `proprock` shape under it); both fill on first ask, so they are filled here first.
fn warmTileCaches() void {
    if (tileCachesWarm) return;
    tileCachesWarm = true;
    var batch = gfx.Batch.begin();
    for (0..proprock.FACE_ROCK_SEEDS.len) |i| batch.spawn(warmRock, .{i});
    for (0..proprock.CLIFF_PROPS.len) |row| batch.spawn(warmPiece, .{row});
    batch.wait();
}

fn warmRock(i: usize) void {
    _ = rockProtoOf(i);
}

fn warmPiece(row: usize) void {
    _ = cliffseat.pieceOf(row);
}

/// Nothing here reads the drop, so the same stone dresses a 2 m face and a 12 m one.
const RockFit = struct { sc: f32, proud: f32 };

fn rockFit(kk: u32) RockFit {
    return .{
        .sc = FACE_ROCK_SCALE + FACE_ROCK_SCALE_VAR * wf.hashSigned(kk, 0x512E),
        .proud = FACE_ROCK_PROUD + FACE_ROCK_PROUD_VAR * wf.hashSigned(kk, 0x9D0D),
    };
}

/// What the LAND does across the cut at one point: how far it steps and where the low side is. A stamp is sized on this, so the face DIES INTO a shallower slope instead of stopping square.
fn faceStep(f: Face, px: f32, pz: f32, nx: f32, nz: f32, out: f32) struct { drop: f32, lo: f32 } {
    const e = f.env orelse return .{ .drop = 0, .lo = 0 };
    const loSide = e.groundAt(px + nx * out, pz + nz * out);
    const hiSide = e.groundAt(px - nx * out, pz - nz * out);
    return .{ .drop = @max(hiSide - loSide, 0), .lo = loSide };
}

/// Why a station along a run stood no stone, counted since the last whole-terrain rebuild; `--shot-land` prints it.
pub const FaceTally = struct { chords: u32 = 0, flat: u32 = 0, oblique: u32 = 0, tried: u32 = 0, shallow: u32 = 0, climb: u32 = 0, piece: u32 = 0, crest: u32 = 0, stood: u32 = 0 };
pub var faceTally: FaceTally = .{};
/// Tiles build on the pool; each counts here and `commitTile` adds it into `faceTally`.
threadlocal var tileTally: FaceTally = .{};

/// `sill` is the lowest bed a column may take — `-inf` for a cut off the ground, a mouth's lintel for the brow over it, where the rows start ON the sill.
fn faceStamp(f: Face, u: [2]f32, ax: f32, az: f32, nx: f32, nz: f32, lo: f32, hi: f32, len: f32, cell: f32, sill: f32) void {
    tileTally.chords += 1;
    const drop = hi - lo;
    if (drop < FACE_ROCK_MIN_DROP) {
        tileTally.flat += 1;
        return;
    }
    const alongX = -nz;
    const alongZ = nx;
    const sU = u[0] * alongX + u[1] * alongZ;
    const dot = ax * alongX + az * alongZ;
    if (@abs(dot) < 0.5) {
        tileTally.oblique += 1;
        return;
    }
    const s0 = @min(sU, sU + len * dot);
    const s1 = @max(sU, sU + len * dot);
    const yaw = std.math.atan2(-nx, -nz);
    var k: i32 = @intFromFloat(@floor(s0 / FACE_ROCK_RUN) + 1);
    while (@as(f32, @floatFromInt(k)) * FACE_ROCK_RUN < s1) : (k += 1) {
        const ck: u32 = @bitCast(k +% 0x51F);
        const st = @as(f32, @floatFromInt(k)) * FACE_ROCK_RUN + wf.hashSigned(ck, 0x5EED) * FACE_ROCK_RUN * 0.40;
        const t = (st - sU) / dot;
        const px = u[0] + ax * t;
        const pz = u[1] + az * t;
        const land = faceStep(f, px, pz, nx, nz, cell * 0.8);
        const useDrop = mathx.minF(drop, land.drop);
        const bed0 = mathx.maxF(land.lo, sill);
        tileTally.tried += 1;
        if (land.lo + useDrop - bed0 < FACE_ROCK_MIN_DROP) {
            tileTally.shallow += 1;
            continue;
        }
        if (f.env) |e| {
            if (climbsNear(e, px, pz, FACE_ROCK_CLEAR)) {
                tileTally.climb += 1;
                continue;
            }
            if (pieceCovers(e, px, pz)) {
                tileTally.piece += 1;
                continue;
            }
        }
        const lip = land.lo + useDrop;
        const lifted = bed0 > land.lo;
        const at = Station{ .px = px, .pz = pz, .nx = nx, .nz = nz, .alongX = alongX, .alongZ = alongZ, .lo = land.lo, .lifted = lifted };
        var row: u32 = 0;
        var y = bed0;
        while (row < FACE_ROCK_ROWS) : (row += 1) {
            const rk = rockStand(ck ^ (row *% 0x9E3779B9), yaw) orelse break;
            const bed = if (row == 0 and !lifted) y - rk.tall * FACE_ROCK_FOOT else y;
            if (bed + rk.tall > lip + FACE_ROCK_CREST) {
                tileTally.crest += 1;
                break;
            }
            standRock(f, rk, at, bed);
            y = bed + FACE_ROCK_RISE * rk.sc;
        }
        // The rows step by their own height and give up short of the lip; one last rock is hung with its crown ON the lip to close the bare band.
        if (rockStand(ck ^ 0xCA9, yaw)) |rk| {
            const bed = lip - rk.tall;
            // No deeper than the bottom row is bedded, or a drop shorter than the rock plants a whole boulder in the grass.
            if (bed > bed0 - rk.tall * FACE_ROCK_FOOT) standRock(f, rk, at, bed);
        }
    }
}

const Station = struct { px: f32, pz: f32, nx: f32, nz: f32, alongX: f32, alongZ: f32, lo: f32, lifted: bool = false };

const RockStand = struct { proto: *const gfx.Builder, mass: *const proprock.Masses, sc: f32, tall: f32, sink: f32, turn: f32, drift: f32 };

fn rockStand(kk: u32, yaw: f32) ?RockStand {
    const pick: usize = @intFromFloat(@abs(wf.hashSigned(kk, 0xFACE)) * @as(f32, @floatFromInt(proprock.FACE_ROCK_SEEDS.len)) * 0.999);
    const proto = rockProtoOf(pick);
    const bb = proto.boundsOf(.stone);
    if (bb.hi.y <= 0.1) return null;
    const ft = rockFit(kk);
    return .{
        .proto = proto,
        .mass = &rockMass[pick],
        .sc = ft.sc,
        .tall = bb.hi.y * ft.sc,
        .sink = -bb.lo.z * ft.sc * (1.0 - ft.proud),
        .turn = yaw + wf.hashSigned(kk, 0x7A11) * FACE_ROCK_TURN,
        .drift = wf.hashSigned(kk, 0x1DEA) * FACE_ROCK_RUN * FACE_ROCK_DRIFT,
    };
}

fn standRock(f: Face, rk: RockStand, at: Station, bed: f32) void {
    const ox = at.px - at.nx * rk.sink + at.alongX * rk.drift;
    const oz = at.pz - at.nz * rk.sink + at.alongZ * rk.drift;
    tileTally.stood += 1;
    const mark = f.b.vertCount();
    f.b.stamp(rk.proto, v3(ox, bed, oz), rk.turn, v3(rk.sc, rk.sc, rk.sc));
    f.cast(mark);
    if (f.solids) |sl| {
        // A LIFTED COLUMN IS A MOUTH'S BROW — it hangs over the doorway a body walks through, so it stands no collider.
        if (!at.lifted and bed - at.lo < FACE_ROCK_SOLID_H) stampSolids(sl, rk.mass, ox, oz, rk.turn, rk.sc, bed, at);
    }
}

/// Each lobe of the stamped rock that stands past the cut becomes a capsule along the run, as deep as it protrudes and as wide as the lobe: the cut itself is already the wall, so nothing is stood up behind it.
fn stampSolids(sl: *StampSolids, ms: *const proprock.Masses, ox: f32, oz: f32, turn: f32, sc: f32, floor: f32, at: Station) void {
    const c = @cos(turn);
    const s = @sin(turn);
    const origin = v3(ox, floor, oz);
    const scale = v3(sc, sc, sc);
    var fit: [proprock.FIT_CAP]props.Part = undefined;
    for (proprock.fitParts(ms, sc, &fit)) |p| {
        const pa = gfx.Builder.stampAt(origin, c, s, scale, p.ax, 0, p.az);
        const pb = gfx.Builder.stampAt(origin, c, s, scale, p.bx, 0, p.bz);
        const ax = pa.x;
        const az = pa.z;
        const bx = pb.x;
        const bz = pb.z;
        const r = p.r * sc;
        const front = @max((ax - at.px) * at.nx + (az - at.pz) * at.nz, (bx - at.px) * at.nx + (bz - at.pz) * at.nz) + r;
        if (front < FACE_SOLID_MIN) continue;
        const ta = (ax - at.px) * at.alongX + (az - at.pz) * at.alongZ;
        const tb = (bx - at.px) * at.alongX + (bz - at.pz) * at.alongZ;
        const t0 = @min(ta, tb) - r;
        const t1 = @max(ta, tb) + r;
        const rr = front * 0.5;
        const half = mathx.maxF((t1 - t0) * 0.5 - rr, 0.05);
        const tm = (t0 + t1) * 0.5;
        const mx = at.px + at.alongX * tm + at.nx * rr;
        const mz = at.pz + at.alongZ * tm + at.nz * rr;
        var sol = collision.capsule(mx - at.alongX * half, mz - at.alongZ * half, mx + at.alongX * half, mz + at.alongZ * half, rr);
        sol.h = floor + p.h * sc;
        sol.y0 = @min(floor, at.lo) - SOLID_FOOT;
        if (sl.n >= MAX_TILE_STAMPS) @panic("env: MAX_TILE_STAMPS exceeded — raise the cap");
        sl.buf[sl.n] = sol;
        sl.n += 1;
    }
}

fn pieceCovers(e: *const Env, x: f32, z: f32) bool {
    for (e.faceSkip[0..e.nfaceSkip]) |i| {
        if (cliffseat.covers(&e.props[i], x, z)) return true;
    }
    return false;
}

/// A ladder's foot or a flight's head within `r`: the rung line and the top tread meet the wall there, so no rock goes over them.
fn climbsNear(e: *const Env, x: f32, z: f32, r: f32) bool {
    for (e.faceSkip[0..e.nfaceSkip]) |i| {
        const pr = &e.props[i];
        const nfo = props.info(pr.kind);
        if (!nfo.climb and nfo.flight == null) continue;
        var hx = pr.pos.x;
        var hz = pr.pos.z;
        if (nfo.flight != null) {
            const run = flightRun(pr, nfo);
            const th = mathx.radians(pr.yaw);
            hx -= mathx.sinf(th) * run;
            hz -= mathx.cosf(th) * run;
        }
        const dx = hx - x;
        const dz = hz - z;
        if (dx * dx + dz * dz < r * r) return true;
    }
    return false;
}

/// `loEnd`/`hiEnd` are the floors either side of the cut at the chord's two ends, so on sloping ground the wall runs with them.
const CaveClipVertex = struct {
    p: rl.Vector3,
    n: rl.Vector3,
    d: [3]f32,

    fn lerp(a: CaveClipVertex, b: CaveClipVertex, t: f32) CaveClipVertex {
        var v = CaveClipVertex{ .p = mathx.addV(a.p, mathx.scaleV(mathx.subV(b.p, a.p), t)), .n = mathx.normV(mathx.addV(a.n, mathx.scaleV(mathx.subV(b.n, a.n), t))), .d = undefined };
        for (0..3) |i| v.d[i] = mathx.lerpF(a.d[i], b.d[i], t);
        return v;
    }
};

fn caveClippedTri(b: *gfx.Builder, env: ?*const Env, p: [3]rl.Vector3, normals: [3]rl.Vector3, col: rl.Color) void {
    const e = env orelse {
        b.triSmooth(p[0], p[1], p[2], normals[0], normals[1], normals[2], col);
        return;
    };
    if (!e.caveAny) {
        b.triSmooth(p[0], p[1], p[2], normals[0], normals[1], normals[2], col);
        return;
    }
    const fields = e.caveFields();
    var open: [3]f32 = undefined;
    for (p, 0..) |v, i| open[i] = caves.openAt(fields, v.x, v.z);
    if (open[0] < caves.EDGE_F and open[1] < caves.EDGE_F and open[2] < caves.EDGE_F) {
        b.triSmooth(p[0], p[1], p[2], normals[0], normals[1], normals[2], col);
        return;
    }
    var poly: [8]CaveClipVertex = undefined;
    var n: usize = 3;
    for (p, normals, 0..) |v, normal, i| {
        const s = caves.sampleAt(fields, v.x, v.z);
        poly[i] = .{ .p = v, .n = normal, .d = .{ open[i] - caves.EDGE_F, v.y - s.floor, s.roof - v.y } };
    }
    for (0..3) |plane| {
        if (n < 3) return;
        var inside: [8]CaveClipVertex = undefined;
        var outside: [8]CaveClipVertex = undefined;
        var ni: usize = 0;
        var no: usize = 0;
        for (0..n) |i| {
            const a = poly[i];
            const c = poly[(i + 1) % n];
            const ina = a.d[plane] >= 0;
            const inc = c.d[plane] >= 0;
            if (ina) {
                inside[ni] = a;
                ni += 1;
            } else {
                outside[no] = a;
                no += 1;
            }
            if (ina != inc) {
                const v = CaveClipVertex.lerp(a, c, a.d[plane] / (a.d[plane] - c.d[plane]));
                inside[ni] = v;
                ni += 1;
                outside[no] = v;
                no += 1;
            }
        }
        var i: usize = 1;
        while (i + 1 < no) : (i += 1) b.triSmooth(outside[0].p, outside[i].p, outside[i + 1].p, outside[0].n, outside[i].n, outside[i + 1].n, col);
        @memcpy(poly[0..ni], inside[0..ni]);
        n = ni;
    }
}

test "terrain editor: cave lighting uses the same ghost roof heights as the mesh" {
    const alloc = std.testing.allocator;
    const m = try wf.testMap(alloc, wf.TEST_HEAD);
    defer alloc.destroy(m);
    const e = try alloc.create(Env);
    defer alloc.destroy(e);
    blankForTest(e);
    var span: [4]usize = undefined;
    _ = caves.carve(caves.gridsOf(m), .{ .px = 0, .pz = 0, .r = 6, .floor = -10, .roof = -6 }, &span);
    e.adoptCave(m);
    var ghost: usize = 0;
    for (span[1]..span[3] + 1) |iz| {
        for (span[0]..span[2] + 1) |ix| {
            const i = iz * caves.N + ix;
            const roof = caves.roofAtPoint(e.caveFields(), ix, iz) - GROUND_Y;
            try std.testing.expectApproxEqAbs(roof, wf.caveH(e.caveRoofShade[i]), 0.001);
            if (m.caveCov[i] == 0 and roof == -6) ghost += 1;
        }
    }
    try std.testing.expect(ghost > 0);
    try std.testing.expectEqualSlices(u8, &m.caveRoof, &e.caveRoofSrc);
}

test "terrain editor: cliff faces leave a real opening through the cave air" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD);
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    var span: [4]usize = undefined;
    _ = caves.carve(caves.gridsOf(m), .{ .px = 0, .pz = 0, .r = 8, .floor = -1, .roof = 3 }, &span);
    e.adoptCave(m);
    var b = gfx.Builder.init();
    defer b.deinit();
    const n = v3(0, 0, 1);
    caveClippedTri(&b, e, .{ v3(-2, 0, 0), v3(2, 0, 0), v3(2, 8, 0) }, .{ n, n, n }, rl.Color.white);
    caveClippedTri(&b, e, .{ v3(-2, 0, 0), v3(2, 8, 0), v3(-2, 8, 0) }, .{ n, n, n }, rl.Color.white);
    var area: f32 = 0;
    var i: usize = 0;
    while (i < b.pos.items.len) : (i += 9) {
        const p = b.pos.items[i..][0..9];
        for ([_]usize{ 1, 4, 7 }) |k| try std.testing.expect(p[k] >= 3 - 0.001);
        area += @abs((p[3] - p[0]) * (p[7] - p[1]) - (p[6] - p[0]) * (p[4] - p[1])) * 0.5;
    }
    try std.testing.expectApproxEqAbs((8 - (3 + GROUND_Y)) * 4, area, 0.001);

    // THE CLIP IS CORNER-LINEAR, so a triangle with all three corners in rock loses nothing — which is what lets the coverage read stand in for three full `sampleAt`s.
    const far = [3]rl.Vector3{ v3(40, 0, 40), v3(44, 0, 40), v3(44, 8, 40) };
    for (far) |v| try std.testing.expect(caves.openAt(e.caveFields(), v.x, v.z) < caves.EDGE_F);
    var solid = gfx.Builder.init();
    defer solid.deinit();
    caveClippedTri(&solid, e, far, .{ n, n, n }, rl.Color.white);
    try std.testing.expectEqual(@as(usize, 3), solid.vertCount());
    for (far, 0..) |v, k| {
        try std.testing.expectApproxEqAbs(v.x, solid.pos.items[k * 3], 1e-5);
        try std.testing.expectApproxEqAbs(v.y, solid.pos.items[k * 3 + 1], 1e-5);
        try std.testing.expectApproxEqAbs(v.z, solid.pos.items[k * 3 + 2], 1e-5);
    }
}

const WFCAVE_BENCH = wf.DIR ++ "/test_wfcave" ++ wf.EXT;

fn walkUntilStalled(e: *const Env, from: rl.Vector3, dir: rl.Vector3, heroR: f32, limit: f32) rl.Vector3 {
    var p = from;
    var steps: usize = 0;
    while (steps < 6000) : (steps += 1) {
        const q = e.walkStep(p, dir, 0.05);
        const r = e.resolveHeroSide(q, heroR, p.y);
        const moved = mathx.distXZ(r, p);
        p = v3(r.x, e.standAt(r.x, r.z, p.y), r.z);
        if (moved < 1e-4) break;
        if (dir.x * (p.x - from.x) + dir.z * (p.z - from.z) >= limit) break;
    }
    return p;
}

test "THE WATERFALL CAVE: in through the fall, the vines hold him until cut, the chamber sits under the pond, and the north wall opens to a BOMB alone" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    m.* = .{};
    const l = caves.wfcave.author(m);
    try wf.ensureBench(WFCAVE_BENCH, m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.uploadWater(m);
    e.adoptHeight(m);
    e.adoptCave(m);
    e.materialize(m);
    const heroR: f32 = 0.36;
    const W = caves.wfcave;

    try std.testing.expectEqual(wf.CLIFF_FALL, e.caseAtWorld(l.faceX, 0));
    try std.testing.expectEqual(wf.CLIFF_FALL, e.caseAtWorld(l.faceX, -W.FALL_HALF + 0.5));
    try std.testing.expectEqual(wf.CLIFF_FACE, e.caseAtWorld(l.faceX, W.FALL_HALF + 5.0));
    const top = e.groundAt(l.faceX + 30, -10);
    try std.testing.expectApproxEqAbs(W.TOP, top, 0.02);
    const overChamber = e.groundAt(l.chamber[0], l.chamber[1]);

    const start = v3(l.start[0], e.standAt(l.start[0], l.start[1], 0), l.start[1]);
    const east = v3(1, 0, 0);
    const held = walkUntilStalled(e, start, east, heroR, 60);
    const vinesX = l.vines[0];
    std.debug.print("\n  wfcave: face at x {d:.2}; the walk in stops at x {d:.2} against the curtain at {d:.2} (it is {d:.2} m thick, he is {d:.2})\n", .{
        l.faceX, held.x, vinesX, props.partsOf(.vines)[0].r * 2, heroR * 2,
    });
    try std.testing.expect(held.x < vinesX and held.x > vinesX - 1.2);
    try std.testing.expect(held.x > l.faceX);
    const cut = e.breachStruck(v3(vinesX, 1.2, -0.5), v3(vinesX, 1.2, 0.5), 0.05, .blade) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(props.Breach.vines, e.breachKind(cut));
    try std.testing.expect(e.openBreach(cut));
    const inside = walkUntilStalled(e, held, east, heroR, l.chamber[0] - held.x);
    const roofOver = e.caveRoofAt(l.chamber[0], l.chamber[1]);
    const floorIn = e.caveFloorAt(l.chamber[0], l.chamber[1]);
    const pondDepth = e.wadeDepth(l.pond[0], l.pond[1]);
    std.debug.print("  cut, he walks on to x {d:.2} (chamber at {d:.2}) standing {d:.2} m up on a {d:.2} m floor; roof {d:.2} m, {d:.2} m of rock up to the pond's bed at {d:.2}, pond {d:.2} m deep in the middle\n", .{
        inside.x, l.chamber[0], inside.y, floorIn, roofOver, overChamber - roofOver, overChamber, pondDepth,
    });
    try std.testing.expect(inside.x >= l.chamber[0] - 0.5);
    try std.testing.expect(inside.y < 0.5 and inside.y > floorIn - 0.1);
    try std.testing.expect(overChamber - roofOver > caves.ROOF_MIN);
    try std.testing.expect(pondDepth > 0.3);

    const north = v3(0, 0, 1);
    const atWall = walkUntilStalled(e, v3(l.northIn[0], inside.y, l.northIn[1] + 0.5), north, heroR, 60);
    try std.testing.expect(atWall.z < l.wall[1] and atWall.z > l.wall[1] - 1.2);
    try std.testing.expectEqual(@as(?u8, null), e.breachStruck(v3(l.wall[0], 1.2, l.wall[1] - 1), v3(l.wall[0], 1.2, l.wall[1] + 1), 0.05, .blade));
    try std.testing.expectEqual(@as(?u8, null), e.breachTouched(v3(l.wall[0], 0.8, l.wall[1] - 0.7), 0.9, .roll));
    const blown = e.breachTouched(v3(l.wall[0], 0.8, l.wall[1] - 0.7), 0.9, .bomb) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(props.Breach.cracked, e.breachKind(blown));
    try std.testing.expect(e.openBreach(blown));
    const out = walkUntilStalled(e, atWall, north, heroR, 8);
    std.debug.print("  north: held at z {d:.2} by the wall at {d:.2}; blown, he walks out to z {d:.2} onto ground {d:.2} m up (the plateau rim is at z {d:.2})\n", .{ atWall.z, l.wall[1], out.z, out.y, l.northZ });
    try std.testing.expect(out.z > l.northZ + 2.5);
    try std.testing.expect(out.y < 0.5);
}

fn waterfallInto(b: *gfx.Builder, env: ?*const Env, ch: Chord, low: [2]f32, high: [2]f32, normal: rl.Vector3) void {
    const length = ch.len();
    const a2 = ch.along();
    const leftEnd = !waterfallAt(env, ch.u[0] - a2[0] * 0.1, ch.u[1] - a2[1] * 0.1);
    const rightEnd = !waterfallAt(env, ch.w[0] + a2[0] * 0.1, ch.w[1] + a2[1] * 0.1);
    const columns: usize = @intFromFloat(@max(1, @ceil(length / 0.4)));
    const rows: usize = @intFromFloat(@max(2, @ceil(@max(high[0] - low[0], high[1] - low[1]) / 0.75)));
    for (0..columns) |i| {
        const su = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(columns));
        const eu = @as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(columns));
        const fadeA = (if (leftEnd) mathx.smoothstep(0, 0.8, su * length) else @as(f32, 1)) * (if (rightEnd) mathx.smoothstep(0, 0.8, (1 - su) * length) else @as(f32, 1));
        const fadeB = (if (leftEnd) mathx.smoothstep(0, 0.8, eu * length) else @as(f32, 1)) * (if (rightEnd) mathx.smoothstep(0, 0.8, (1 - eu) * length) else @as(f32, 1));
        const floor = mathx.lerpF(low[0], low[1], (su + eu) * 0.5);
        b.setAnimY(floor);
        for (0..rows) |j| {
            const v0 = @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(rows));
            const v1 = @as(f32, @floatFromInt(j + 1)) / @as(f32, @floatFromInt(rows));
            const a = waterfallPoint(ch, low, high, normal, su, v0);
            const c = waterfallPoint(ch, low, high, normal, eu, v1);
            const d = waterfallPoint(ch, low, high, normal, su, v1);
            const bb = waterfallPoint(ch, low, high, normal, eu, v0);
            waterfallQuad(b, .{ a, bb, c, d }, normal, .{ fadeA, fadeB, fadeB, fadeA });
        }
        const a = waterfallPoint(ch, low, high, normal, su, 1);
        const bb = waterfallPoint(ch, low, high, normal, eu, 1);
        const c = v3(bb.x + normal.x, bb.y, bb.z + normal.z);
        const d = v3(a.x + normal.x, a.y, a.z + normal.z);
        const up = v3(0, 1, 0);
        waterfallQuad(b, .{ a, bb, c, d }, up, .{ fadeA * 0.7, fadeB * 0.7, 0, 0 });
    }
    b.setAnimY(0);
}

fn waterfallAt(env: ?*const Env, x: f32, z: f32) bool {
    const e = env orelse return false;
    return e.caseAtWorld(x, z) == wf.CLIFF_FALL;
}

fn waterfallQuad(b: *gfx.Builder, p: [4]rl.Vector3, n: rl.Vector3, fade: [4]f32) void {
    var col: [4]rl.Color = undefined;
    for (fade, 0..) |alpha, i| col[i] = mathx.withAlpha(rl.Color.white, @intFromFloat(alpha * 255));
    const crossN = mathx.crossV(mathx.subV(p[1], p[0]), mathx.subV(p[2], p[0]));
    if (crossN.x * n.x + crossN.y * n.y + crossN.z * n.z >= 0) {
        b.triColored(.{ p[0], p[1], p[2] }, .{ n, n, n }, .{ col[0], col[1], col[2] });
        b.triColored(.{ p[0], p[2], p[3] }, .{ n, n, n }, .{ col[0], col[2], col[3] });
    } else {
        b.triColored(.{ p[0], p[2], p[1] }, .{ n, n, n }, .{ col[0], col[2], col[1] });
        b.triColored(.{ p[0], p[3], p[2] }, .{ n, n, n }, .{ col[0], col[3], col[2] });
    }
}

fn waterfallPoint(ch: Chord, low: [2]f32, high: [2]f32, normal: rl.Vector3, u: f32, t: f32) rl.Vector3 {
    const hi = mathx.lerpF(high[0], high[1], u);
    const lo = mathx.lerpF(low[0], low[1], u);
    const x = mathx.lerpF(ch.u[0], ch.w[0], u);
    const z = mathx.lerpF(ch.u[1], ch.w[1], u);
    const out = 0.13 + 0.32 * @sqrt(@max(0, (hi - lo) * t));
    return v3(x + normal.x * out, mathx.lerpF(hi, lo, t) + 0.035, z + normal.z * out);
}

fn cliffWall(f: Face, ch: Chord, loEnd: [2]f32, hiEnd: [2]f32, highRef: [2]f32, cell: f32) void {
    const u = ch.u;
    const w = ch.w;
    const ex = w[0] - u[0];
    const ez = w[1] - u[1];
    const len = ch.len();
    const lo = (loEnd[0] + loEnd[1]) * 0.5;
    const hi = (hiEnd[0] + hiEnd[1]) * 0.5;
    if (len < 1e-4 or hi <= lo + 1e-3) return;
    var nx = ez / len;
    var nz = -ex / len;
    const mx = (u[0] + w[0]) * 0.5;
    const mz = (u[1] + w[1]) * 0.5;
    const flip = (highRef[0] - mx) * nx + (highRef[1] - mz) * nz > 0;
    if (flip) {
        nx = -nx;
        nz = -nz;
    }
    const key = @as(u32, @bitCast(@as(i32, @intFromFloat(@round(mx * 16))))) ^
        (@as(u32, @bitCast(@as(i32, @intFromFloat(@round(mz * 16))))) *% 0x85EBCA6B);
    var rng = mathx.Rng.init(@as(u64, key) | (@as(u64, 0xC11FF) << 32));
    if (f.fall) |fall| waterfallInto(fall, f.env, ch, loEnd, hiEnd, v3(nx, 0, nz));
    const kind = faceKind(mx, mz);
    const drop = hi - lo;
    const spans: usize = @intFromFloat(mathx.clampF(@round(len / FACE_SPAN_M), 2, @as(f32, @floatFromInt(FACE_SPANS_MAX))));
    const courseH = kind.H / @as(f32, @floatFromInt(kind.bands));
    var bands: usize = @intFromFloat(mathx.clampF(@round(drop / courseH), 1, 10));
    if (drop > 1.0 and bands < 2) bands = 2;

    var fr: [FACE_ROWS_MAX]f32 = undefined;
    var nrow: usize = 0;
    for (0..bands + 1) |j| {
        fr[nrow] = @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(bands));
        nrow += 1;
    }
    const sheet = f.level(mx + nx * 0.3, mz + nz * 0.3);
    const wet = lo < sheet and f.wet(mx + nx * 0.3, mz + nz * 0.3);
    if (wet) {
        for ([_]f32{ sheet + FACE_WET_H, sheet + FACE_TIDE_H }) |yw| {
            if (yw <= lo + 0.05 or yw >= hi - 0.05 or nrow >= FACE_ROWS_MAX) continue;
            const fw = (yw - lo) / drop;
            var k = nrow;
            while (k > 0 and fr[k - 1] > fw) : (k -= 1) fr[k] = fr[k - 1];
            fr[k] = fw;
            nrow += 1;
        }
    }

    var grid: [FACE_SPANS_MAX + 1][FACE_ROWS_MAX]rl.Vector3 = undefined;
    var hiCol: [FACE_SPANS_MAX + 1]f32 = undefined;
    for (0..spans + 1) |i| {
        const s = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(spans));
        const cx = u[0] + ex * s;
        const cz = u[1] + ez * s;
        const loC = mathx.lerpF(loEnd[0], loEnd[1], s);
        hiCol[i] = mathx.lerpF(hiEnd[0], hiEnd[1], s);
        for (0..nrow) |j| grid[i][j] = v3(cx, mathx.lerpF(loC, hiCol[i], fr[j]), cz);
    }

    var vn: [FACE_SPANS_MAX + 1][FACE_ROWS_MAX]rl.Vector3 = undefined;
    for (0..spans + 1) |i| {
        for (0..nrow) |j| {
            const bp = grid[i][j];
            const lipEase = mathx.clampF((hiCol[i] - bp.y) / FACE_EASE, 0, 1);
            const gr = reliefGrad(bp.x, bp.y, bp.z, ex / len, ez / len);
            const k = FACE_BUMP * lipEase;
            vn[i][j] = mathx.normV(v3(nx - gr[0] * ex / len * k, -gr[1] * k, nz - gr[0] * ez / len * k));
        }
    }

    for (0..spans) |i| {
        for (0..nrow - 1) |j| {
            const a = grid[i][j + 1];
            const c = grid[i + 1][j + 1];
            const d = grid[i + 1][j];
            const e = grid[i][j];
            const ymid = (grid[i][j].y + grid[i][j + 1].y + grid[i + 1][j].y + grid[i + 1][j + 1].y) * 0.25;
            const smid = (@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(spans));
            var col = strataTone(ymid, courseH);
            const wash = vnoise2((u[0] + ex * smid) / 2.6 + ymid * 0.3 + 11.1, (u[1] + ez * smid) / 2.6 - ymid * 0.2 + 3.3);
            if (wash > 0.66) col = mathx.lerpColor(col, art.CLIFF_LT, (wash - 0.66) * 2.2) else if (wash < 0.36) col = mathx.lerpColor(col, art.CLIFF_DK, (0.36 - wash) * 2.2);
            col = mathx.lerpColor(col, art.CLIFF_DK, 0.24 + 0.3 * (1.0 - mathx.clampF((ymid - lo) / 1.2, 0, 1)));
            if (f.dress) col = dimTone(col, FACE_SHEET_DIM);
            var mat: gfx.Mat = .stone;
            if (wet) {
                if (ymid < sheet + FACE_WET_H) {
                    col = wetTone(col);
                    mat = .marble;
                } else if (ymid < sheet + FACE_TIDE_H) {
                    col = mathx.lerpColor(col, art.CLIFF_LT, 0.4);
                }
            }
            f.b.setMat(mat);
            const na = vn[i][j + 1];
            const nc = vn[i + 1][j + 1];
            const nd = vn[i + 1][j];
            const ne = vn[i][j];
            if (flip) {
                caveClippedTri(f.b, f.env, .{ a, e, d }, .{ na, ne, nd }, col);
                caveClippedTri(f.b, f.env, .{ a, d, c }, .{ na, nd, nc }, col);
            } else {
                caveClippedTri(f.b, f.env, .{ a, c, d }, .{ na, nc, nd }, col);
                caveClippedTri(f.b, f.env, .{ a, d, e }, .{ na, nd, ne }, col);
            }
        }
    }

    f.b.setMat(.rock);

    if (f.sb) |sb| {
        // A stair riser is one `wf.HEIGHT_STEP`, so there is no `FACE_SHADOW_IN` of rock behind it to bury the plate in.
        if (f.dress) {
            const bx = -nx * FACE_SHADOW_IN;
            const bz = -nz * FACE_SHADOW_IN;
            const pa = v3(u[0] + bx, loEnd[0] - 0.3, u[1] + bz);
            const pb = v3(w[0] + bx, loEnd[1] - 0.3, w[1] + bz);
            const pc = v3(w[0] + bx, hiEnd[1] - FACE_SHADOW_LIP, w[1] + bz);
            const pd = v3(u[0] + bx, hiEnd[0] - FACE_SHADOW_LIP, u[1] + bz);
            const n = v3(nx, 0, nz);
            // Both windings: the depth pass culls back faces and the sun stands behind half the walls.
            caveClippedTri(sb, f.env, .{ pa, pb, pc }, .{ n, n, n }, rl.Color.white);
            caveClippedTri(sb, f.env, .{ pa, pc, pd }, .{ n, n, n }, rl.Color.white);
            caveClippedTri(sb, f.env, .{ pa, pd, pc }, .{ n, n, n }, rl.Color.white);
            caveClippedTri(sb, f.env, .{ pa, pc, pb }, .{ n, n, n }, rl.Color.white);
        }
    }

    if (!f.dress or f.env == null) return;
    const room = caves.sampleAt(f.env.?.caveFields(), mx, mz);
    if (room.hollow() and room.floor <= lo + wf.STEP_UP and room.roof > lo) {
        // A MOUTH LEFT BARE IS A RECTANGLE PUNCHED IN A SHEET. The band over the opening is bedded on the lintel so the head stays clear; the rim rubble below is not, it would scatter stone across the doorway.
        faceStamp(f, u, ex / len, ez / len, nx, nz, lo, hi, len, cell, room.roof);
        return;
    }
    if (f.fall != null) return;
    const hx = -nx;
    const hz = -nz;
    const dropK = mathx.clampF(drop / 6.0, 0, 1);

    faceStamp(f, u, ex / len, ez / len, nx, nz, lo, hi, len, cell, -std.math.inf(f32));

    {
        const nRim: usize = @intFromFloat(@round(len * (0.5 + 1.0 * rng.float()) * (0.5 + 0.5 * dropK)));
        const rimMark = f.b.vertCount();
        for (0..nRim) |_| {
            const s = rng.range(0.08, 0.92);
            const in_ = rng.range(0.06, 0.42);
            const r = rng.range(0.07, 0.2) * (0.8 + 0.5 * kind.broken);
            const x = u[0] + ex * s + hx * in_;
            const z = u[1] + ez * s + hz * in_;
            const gy = f.ground(x, z, hi);
            f.b.addBlob(v3(x, gy + r * 0.3, z), v3(r, r * rng.range(0.5, 0.7), r * rng.range(0.8, 1.25)), 3, if (kind.blocky > 0.5) 5 else 6, rockTone(&rng));
        }
        f.cast(rimMark);
        const cover = coverField(mx, mz);
        const nTuft: usize = @intFromFloat(@round(len * 2.2 * cover * (0.5 + 0.5 * rng.float())));
        f.b.setMat(.plant);
        for (0..nTuft) |_| {
            const s = rng.range(0.05, 0.95);
            const in_ = rng.range(0.02, 0.2);
            const x = u[0] + ex * s + hx * in_;
            const z = u[1] + ez * s + hz * in_;
            const gy = f.ground(x, z, hi);
            const nb = 4 + rng.intn(4);
            var k: i32 = 0;
            while (k < nb) : (k += 1) {
                const a = rng.angle();
                const rr = rng.range(0.02, 0.09);
                const bx = x + mathx.cosf(a) * rr;
                const bz = z + mathx.sinf(a) * rr;
                const h = rng.range(0.22, 0.48);
                const out = rng.range(0.12, 0.34);
                const lx = nx * out + rng.signed() * 0.08;
                const lz = nz * out + rng.signed() * 0.08;
                f.b.addCylinder(v3(bx, gy, bz), v3(bx + lx, gy + h * 0.85, bz + lz), 0.016, 0.003, 4, art.bladeColor(&rng));
            }
        }
        f.b.setMat(.rock);
    }

    if (kind.ivy > 0 and drop > 1.2 and spans > 2) {
        const nCur: usize = @intFromFloat(@round(len * kind.ivy * 0.9 * (0.5 + rng.float())));
        const ivyMark = f.b.vertCount();
        for (0..nCur) |_| {
            const i: usize = 1 + @as(usize, @intCast(rng.intn(@intCast(spans - 1))));
            const hang = drop * rng.range(0.35, 0.8);
            var prev: ?rl.Vector3 = null;
            var j = nrow - 1;
            while (j > 0) : (j -= 1) {
                const p = grid[i][j];
                if (hiCol[i] - p.y > hang) break;
                const q = v3(p.x + nx * 0.06, p.y, p.z + nz * 0.06);
                if (prev) |pp| {
                    const mid = v3((pp.x + q.x) * 0.5 + ex / len * rng.signed() * 0.12 + nx * 0.04, (pp.y + q.y) * 0.5, (pp.z + q.z) * 0.5 + ez / len * rng.signed() * 0.12 + nz * 0.04);
                    f.b.setMat(.wood);
                    f.b.addCapsule(pp, mid, 0.028, 0.034, 5, art.BARK_DK);
                    f.b.addCapsule(mid, q, 0.034, 0.038, 5, art.BARK_DK);
                    f.b.setMat(.plant);
                    const nLeaf = 2 + rng.intn(3);
                    var lf: i32 = 0;
                    while (lf < nLeaf) : (lf += 1) {
                        const tt = rng.float();
                        const lx = mathx.lerpF(pp.x, q.x, tt) + ex / len * rng.signed() * 0.3;
                        const ly = mathx.lerpF(pp.y, q.y, tt);
                        const lz = mathx.lerpF(pp.z, q.z, tt) + ez / len * rng.signed() * 0.3;
                        const r = rng.range(0.14, 0.3);
                        f.b.addBlob(v3(lx + nx * r * 0.5, ly, lz + nz * r * 0.5), v3(r, r * rng.range(0.7, 1.1), r), 3, 6, if (rng.float() < 0.35) art.SCRUB_DK else art.IVY_GRN);
                    }
                }
                prev = q;
            }
        }
        f.cast(ivyMark);
        f.b.setMat(.plant);
        const nMoss: usize = @intFromFloat(@round(len * kind.ivy * 1.4));
        for (0..nMoss) |_| {
            const i: usize = 1 + @as(usize, @intCast(rng.intn(@intCast(spans - 1))));
            const j: usize = 1 + @as(usize, @intCast(rng.intn(@intCast(nrow - 2))));
            const p = grid[i][j];
            const wd = rng.range(0.25, 0.6);
            const hh = wd * rng.range(0.3, 0.55);
            f.b.addBlob(v3(p.x + nx * 0.08, p.y, p.z + nz * 0.08), v3(wd, hh, wd), 3, 6, if (rng.float() < 0.5) art.MOSS_DK else art.STONE_MOSS);
        }
        f.b.setMat(.rock);
    }

    {
        const hf = mathx.clampF(0.10 + 0.035 * drop, FACE_FILLET_MIN, FACE_FILLET_MAX);
        var filH: [FACE_SPANS_MAX + 1]f32 = undefined;
        var filOut: [FACE_SPANS_MAX + 1]f32 = undefined;
        for (0..spans + 1) |i| {
            filH[i] = hf * rng.range(0.7, 1.2);
            filOut[i] = hf * 2.4 * rng.range(0.7, 1.3);
        }
        const wallCol = mathx.lerpColor(art.CLIFF_DK, art.CLIFF_ROCK, 0.35);
        const soilCol = mathx.lerpColor(art.ROCK_DEEP, art.SOIL, 0.5);
        for (0..spans) |i| {
            const p0 = v3(grid[i][0].x, grid[i][0].y + filH[i], grid[i][0].z);
            const p1 = v3(grid[i + 1][0].x, grid[i + 1][0].y + filH[i + 1], grid[i + 1][0].z);
            const q0x = p0.x + nx * filOut[i];
            const q0z = p0.z + nz * filOut[i];
            const q1x = p1.x + nx * filOut[i + 1];
            const q1z = p1.z + nz * filOut[i + 1];
            const q0 = v3(q0x, f.ground(q0x, q0z, lo) + 0.02, q0z);
            const q1 = v3(q1x, f.ground(q1x, q1z, lo) + 0.02, q1z);
            fadeQuadUp(f.b, p0, p1, q1, q0, wallCol, soilCol);
        }
        const nTal: usize = @intFromFloat(@round(len * (0.9 + 1.8 * kind.broken) * (0.4 + 0.6 * dropK)));
        const talMark = f.b.vertCount();
        for (0..nTal) |_| {
            const s = rng.range(0.02, 0.98);
            const outT = std.math.pow(f32, rng.float(), 1.5);
            const out = 0.12 + hf * 0.5 + outT * (0.5 + 1.1 * dropK);
            const r = rng.range(0.10, 0.40) * (0.75 + 0.5 * kind.broken) * (1.0 - 0.45 * outT);
            const x = u[0] + ex * s + nx * out;
            const z = u[1] + ez * s + nz * out;
            const gy = f.ground(x, z, lo);
            f.b.addBlob(v3(x, gy + r * 0.4, z), v3(r * rng.range(0.85, 1.25), r * rng.range(0.55, 0.85), r * rng.range(0.8, 1.2)), 3 + rng.intn(2), if (kind.blocky > 0.5) 5 else 7, rockTone(&rng));
        }
        if (kind.broken > 0.4 and len > 0.9 and drop > 2.0 and rng.float() < 0.7) {
            const s = rng.range(0.25, 0.75);
            const hh = 0.4 + rng.range(0.6, 1.4) * mathx.minF(drop / 4.0, 1.0);
            const wdt = rng.range(0.4, 0.9);
            const bx = u[0] + ex * s + nx * hh * 0.35;
            const bz = u[1] + ez * s + nz * hh * 0.35;
            const gy = f.ground(bx, bz, lo);
            f.b.addBox(
                v3(bx, gy + hh * 0.42, bz),
                v3(ex / len * wdt * 0.5, 0, ez / len * wdt * 0.5),
                v3(-nx * hh * 0.25, hh * 0.45, -nz * hh * 0.25),
                v3(nx * 0.12, 0, nz * 0.12),
                if (rng.float() < 0.5) art.CLIFF_LT else art.CLIFF_DK,
            );
        }
        f.cast(talMark);
    }
}

comptime {
    if (wf.STAIR_RISE > STEP_UP) @compileError("env: a stair's riser is taller than the walk will step — " ++
        "every flight would be a wall");
}

/// A tread, and the risers that face DOWN off it. Only the low side is walled: the higher neighbour draws that riser itself.
fn stairCell(b: *gfx.Builder, fb: Face, a: [2]f32, c: [2]f32, y: f32, nb: [4]f32, h: [4]f32) void {
    const p = cellRing(a, c);
    cliffFan(b, fb.env, &wf.CLIFF_RING, a, c, .{ y, y, y, y });
    const edges = [4][2][2]f32{
        .{ p[0], p[1] },
        .{ p[3], p[0] },
        .{ p[2], p[3] },
        .{ p[1], p[2] },
    };
    // The riser goes down to the LOWEST the neighbour reaches on this edge, not to its CENTRE: the cell beside a tread is a bilinear through the two corners they SHARE, so its surface at the edge runs below its centre.
    const ends = [4][2]usize{ .{ 0, 1 }, .{ 3, 0 }, .{ 2, 3 }, .{ 1, 2 } };
    const mid = [2]f32{ (a[0] + c[0]) * 0.5, (a[1] + c[1]) * 0.5 };
    var riser = fb;
    riser.dress = false;
    for (edges, nb, ends) |e, ny, k| {
        const lowest = @min(ny, @min(h[k[0]], h[k[1]]));
        if (lowest >= y - 1e-4) continue;
        cliffWall(riser, .{ .u = e[0], .w = e[1] }, .{ lowest, lowest }, .{ y, y }, mid, c[0] - a[0]);
    }
}

fn polyMid(poly: []const [2]f32) [2]f32 {
    var sx: f32 = 0;
    var sz: f32 = 0;
    for (poly) |p| {
        sx += p[0];
        sz += p[1];
    }
    const k = 1.0 / @as(f32, @floatFromInt(poly.len));
    return .{ sx * k, sz * k };
}

/// One cell of the height lattice drawn as TWO FLOORS AND A FACE, cut at the edge midpoints `wf.cliffCut` names — the same line `wf.sampleHeight` steps on.
/// `h` is the ring the terrain quad already winds: (xa,za), (xa,zb), (xb,zb), (xb,za); `lv` the two side surfaces at those corners.
/// `nb` is a stair neighbour's tread per edge, `nbCut` whether a painted neighbour steps there: a cut edge shared with one needs no skirt — both floors are the same tier to the midpoint, and the line through the two corners is a ramp that drew a fin half the drop tall at every cell.
fn cliffCell(b: *gfx.Builder, fb: Face, a: [2]f32, c: [2]f32, h: [4]f32, cw: wf.CliffCut, lv: wf.CliffLevels, nb: [4]?f32, nbCut: [4]bool) void {
    const p = cellRing(a, c);
    const high = cw.high;
    const cut = cw.cut;
    const ncut = cw.n;
    var xp: [4][2]f32 = undefined;
    var hiAt: [4]f32 = undefined;
    var loAt: [4]f32 = undefined;
    for (0..4) |i| {
        if (!cut[i]) continue;
        const j = (i + 1) % 4;
        xp[i] = cellWorld(cw.xp[i], a, c);
        hiAt[i] = (lv.hi[i] + lv.hi[j]) * 0.5;
        loAt[i] = (lv.lo[i] + lv.lo[j]) * 0.5;
    }
    const cellW = c[0] - a[0];
    var start: usize = 0;
    while (start < 4 and !cut[start]) start += 1;
    if (start == 4) {
        const vals = if (high[0]) lv.hi else lv.lo;
        cliffFan(b, fb.env, &wf.CLIFF_RING, a, c, vals);
        for (0..4) |i| {
            const j = (i + 1) % 4;
            cellSkirt(b, fb.env, p[i], p[j], vals[i], vals[j], nb[i] orelse h[i], nb[i] orelse h[j]);
        }
        return;
    }

    const centreHigh = cw.centreHigh;
    var chord: [4][2][2]f32 = undefined;
    var chordEdge: [4][2]usize = undefined;
    var chordHigh: [4]bool = undefined;
    var chordMid: [4][2]f32 = undefined;
    var nrun: usize = 0;

    var e = start;
    while (true) {
        var poly: [6][2]f32 = undefined;
        var onEdge: [6]usize = undefined;
        var n: usize = 0;
        poly[n] = cw.xp[e];
        onEdge[n] = e;
        n += 1;
        var k = (e + 1) % 4;
        while (true) {
            poly[n] = wf.CLIFF_RING[k];
            onEdge[n] = k;
            n += 1;
            if (cut[k]) break;
            k = (k + 1) % 4;
        }
        poly[n] = cw.xp[k];
        n += 1;
        const cls = high[(e + 1) % 4];
        const vals = if (cls) lv.hi else lv.lo;
        cliffFan(b, fb.env, poly[0..n], a, c, vals);
        for (0..n - 1) |q| {
            const eg = onEdge[q];
            if (cut[eg] and nbCut[eg] and nb[eg] == null) continue;
            cellSkirt(
                b,
                fb.env,
                cellWorld(poly[q], a, c),
                cellWorld(poly[q + 1], a, c),
                wf.ringLerp(vals, poly[q][0], poly[q][1]),
                wf.ringLerp(vals, poly[q + 1][0], poly[q + 1][1]),
                edgeOther(poly[q], eg, h, nb[eg]),
                edgeOther(poly[q + 1], eg, h, nb[eg]),
            );
        }
        chord[nrun] = .{ xp[e], xp[k] };
        chordEdge[nrun] = .{ e, k };
        chordHigh[nrun] = cls;
        chordMid[nrun] = cellWorld(polyMid(poly[0..n]), a, c);
        nrun += 1;
        e = k;
        if (e == start) break;
    }

    if (ncut == 4) {
        var mid: [4][2]f32 = undefined;
        var n: usize = 0;
        for (0..4) |i| {
            if (!cut[i]) continue;
            mid[n] = cw.xp[i];
            n += 1;
        }
        cliffFan(b, fb.env, mid[0..n], a, c, if (centreHigh) lv.hi else lv.lo);
        const cm = cellWorld(polyMid(mid[0..n]), a, c);
        for (0..nrun) |i| {
            if (chordHigh[i] == centreHigh) continue;
            const eu = chordEdge[i][0];
            const ew = chordEdge[i][1];
            const ch = Chord{ .u = chord[i][0], .w = chord[i][1] };
            cliffWall(fb, ch, .{ loAt[eu], loAt[ew] }, .{ hiAt[eu], hiAt[ew] }, if (centreHigh) cm else chordMid[i], cellW);
        }
        return;
    }
    for (0..nrun) |i| {
        if (!chordHigh[i]) continue;
        const eu = chordEdge[i][0];
        const ew = chordEdge[i][1];
        const ch = Chord{ .u = chord[i][0], .w = chord[i][1] };
        cliffWall(fb, ch, .{ loAt[eu], loAt[ew] }, .{ hiAt[eu], hiAt[ew] }, chordMid[i], cellW);
    }
}

fn cellCoord(w: f32) usize {
    return @intFromFloat(mathx.clampF((w + GRID_HALF) / CELL, 0, @floatFromInt(GRID_N - 1)));
}

fn cellOf(x: f32, z: f32) usize {
    return cellCoord(z) * GRID_N + cellCoord(x);
}

/// Where along a segment (0 at `a`, 1 at `b`) it first crosses out of the cell it starts in, on one axis.
fn edgeT(w: f32, d: f32, cell: isize) f32 {
    const lo = @as(f32, @floatFromInt(cell)) * CELL - GRID_HALF;
    const edge = if (d >= 0) lo + CELL else lo;
    return @abs(edge - w) / @abs(d);
}

pub const PropFrame = struct {
    pr: *const Prop,
    c: f32,
    sn: f32,

    pub fn of(pr: *const Prop) PropFrame {
        const th = mathx.radians(pr.yaw);
        return .{ .pr = pr, .c = mathx.cosf(th), .sn = mathx.sinf(th) };
    }
    pub fn at(self: PropFrame, lx: f32, ly: f32, lz: f32) rl.Vector3 {
        const s = self.pr.scale;
        return v3(
            self.pr.pos.x + s * (lx * self.c + lz * self.sn),
            self.pr.pos.y + ly * s,
            self.pr.pos.z + s * (-lx * self.sn + lz * self.c),
        );
    }
    pub fn atXZ(self: PropFrame, lx: f32, lz: f32) [2]f32 {
        const p = self.at(lx, 0, lz);
        return .{ p.x, p.z };
    }
    /// The prop's local −z in the world: the direction its FRONT faces, unit length whatever its scale.
    pub fn outward(self: PropFrame) [2]f32 {
        return .{ -self.sn, -self.c };
    }
    /// The inverse of `atXZ` in WORLD metres along the prop's own axes — the scale is NOT divided out, so a lattice point tests against scaled extents.
    pub fn local(self: PropFrame, wx: f32, wz: f32) [2]f32 {
        const dx = wx - self.pr.pos.x;
        const dz = wz - self.pr.pos.z;
        return .{ self.c * dx - self.sn * dz, self.sn * dx + self.c * dz };
    }
    fn partFoot(self: PropFrame, part: props.Part) rl.Vector3 {
        return self.at((part.ax + part.bx) * 0.5, 0, (part.az + part.bz) * 0.5);
    }
    fn blockerFoot(self: PropFrame, bl: props.Blocker) rl.Vector3 {
        return self.at(bl.x, bl.y0, bl.z);
    }
};

/// **THE ONE SOLID THAT THINS**, and what thins is its VEIL: the arch is masonry and stays put, the sheet hung across it is the thing standing between the lens and him. `ward` is the fog gate's own mark (`collision.Solid.ward`).
fn veilThins(nfo: *const props.Info) bool {
    return nfo.ward;
}

/// WHAT THE LENS WILL NOT THIN, AND SO WHAT THE BOOM PULLS IN FOR (`collision.Solid.arch`) — ONE predicate, read by `markOccluders`
/// and stamped onto the collider in `buildSolids`. The fog gate is why it is not just `Info.solid`: its collider IS the sheet that thins.
fn masonry(nfo: *const props.Info) bool {
    return nfo.solid and !veilThins(nfo);
}

/// 0 (solid) .. 1 (as thin as it gets). A conifer's collider is a 1.48 m cylinder against boughs that block the view at 3.8 m.
fn thinFor(pr: *const Prop, nfo: *const props.Info, eye: rl.Vector3, at: rl.Vector3) f32 {
    var thin: f32 = 0;
    const fr = PropFrame.of(pr);
    if (nfo.occl.len > 0) {
        for (nfo.occl) |bl| {
            thin = mathx.maxF(thin, thinOf(eye, at, fr.blockerFoot(bl), (bl.y1 - bl.y0) * pr.scale, bl.r * pr.scale));
        }
        return thin;
    }
    const parts = props.partsOf(pr.kind);
    for (parts) |part| {
        const hl = 0.5 * mathx.lenXZ(v3(part.bx - part.ax, 0, part.bz - part.az));
        const r = (part.r + hl) * pr.scale + OCCL_SKIRT;
        thin = mathx.maxF(thin, thinOf(eye, at, fr.partFoot(part), part.h * pr.scale, r));
    }
    if (parts.len == 0) {
        thin = thinOf(eye, at, pr.pos, runOf(pr, nfo), nfo.bound * pr.scale * OCCL_GIRTH);
    }
    return thin;
}

fn thinOf(eye: rl.Vector3, at: rl.Vector3, foot: rl.Vector3, h: f32, r: f32) f32 {
    const c = coverFrac(eye, at, foot, h, r);
    if (c.cover <= OCCL_MIN) return 0;
    return mathx.smoothstep(OCCL_MIN, OCCL_FULL, c.cover) * c.ahead;
}

const Cover = struct {
    cover: f32,
    ahead: f32,
};
const NO_COVER = Cover{ .cover = 0, .ahead = 0 };

fn coverFrac(eye: rl.Vector3, at: rl.Vector3, foot: rl.Vector3, h: f32, r: f32) Cover {
    const toH = mathx.subV(at, eye);
    const dh = mathx.lenV(toH);
    if (dh < 0.5) return NO_COVER;
    const fwd = mathx.scaleV(toH, 1.0 / dh);
    var right = mathx.perpXZ(fwd);
    const rn = mathx.lenV(right);
    if (rn < 1e-3) return NO_COVER;
    right = mathx.scaleV(right, 1.0 / rn);
    const up = mathx.crossV(right, fwd);
    var u: [2]f32 = undefined;
    var vv: [2]f32 = undefined;
    var z: [2]f32 = undefined;
    for ([_]rl.Vector3{ foot, v3(foot.x, foot.y + h, foot.z) }, 0..) |p, i| {
        const d = mathx.subV(p, eye);
        z[i] = d.x * fwd.x + d.y * fwd.y + d.z * fwd.z;
        if (z[i] < 0.15) z[i] = 0.15;
        u[i] = (d.x * right.x + d.y * right.y + d.z * right.z) / z[i];
        vv[i] = (d.x * up.x + d.y * up.y + d.z * up.z) / z[i];
    }
    const zm = (z[0] + z[1]) * 0.5;
    const ahead = mathx.clampF((dh - zm) / OCCL_DEPTH_BAND, 0, 1);
    if (ahead <= 0) return NO_COVER;
    const hw = HERO_HALF_W / dh;
    const hh = HERO_HALF_H / dh;
    const wp = r / zm;
    const uc = (u[0] + u[1]) * 0.5;
    const ou = mathx.maxF(0, mathx.minF(uc + wp, hw) - mathx.maxF(uc - wp, -hw));
    const ov = mathx.maxF(0, mathx.minF(mathx.maxF(vv[0], vv[1]), hh) - mathx.maxF(mathx.minF(vv[0], vv[1]), -hh));
    return .{ .cover = mathx.clampF(ou * ov / (4.0 * hw * hh), 0, 1), .ahead = ahead };
}

fn cellCentre(c: usize) rl.Vector3 {
    const cx = c % GRID_N;
    const cz = c / GRID_N;
    return v3(
        (@as(f32, @floatFromInt(cx)) + 0.5) * CELL - GRID_HALF,
        0,
        (@as(f32, @floatFromInt(cz)) + 0.5) * CELL - GRID_HALF,
    );
}

fn terrain(shader: rl.Shader, half: f32) rl.Model {
    var b = gfx.Builder.init();
    b.quad(v3(-half, GROUND_Y, -half), v3(-half, GROUND_Y, half), v3(half, GROUND_Y, half), v3(half, GROUND_Y, -half), v3(0, 1, 0), rl.Color.white);
    return b.toModel(shader);
}

fn waterQuad(shader: rl.Shader, half: f32) rl.Model {
    var b = gfx.Builder.init();
    b.setMat(.water);
    b.quad(v3(-half, WATER_Y, -half), v3(-half, WATER_Y, half), v3(half, WATER_Y, half), v3(half, WATER_Y, -half), v3(0, 1, 0), rl.Color.white);
    return b.toModel(shader);
}

const Placer = struct {
    e: *Env,
    m: *const wf.Map,
    flat: bool,
    indexed: usize = 0,
    refs: usize = 0,
    next: [MAX_SOLID_REFS]u32 = undefined,
    cur: u16 = 0,
    under: bool = false,
    left: i32 = 0,
    lean: f32 = 0,
    leanDir: f32 = 0,
    leanExact: bool = false,
    rise: f32 = 0,

    fn at(self: *Placer, kind: Kind, x: f32, z: f32, yaw: f32, scale: f32, rng: *mathx.Rng) void {
        self.atY(kind, x, self.groundY(x, z), z, yaw, scale, rng);
    }

    fn groundY(self: *const Placer, x: f32, z: f32) f32 {
        if (self.flat) return 0;
        return caves.homeY(self.m, x, z, self.under);
    }

    fn atY(self: *Placer, kind: Kind, x: f32, y: f32, z: f32, yaw: f32, scale: f32, rng: *mathx.Rng) void {
        if (self.e.nprops >= MAX_PROPS) @panic("env: MAX_PROPS exceeded — raise the cap");
        var lean: f32 = 0;
        var leanDir: f32 = self.leanDir;
        const tilt: f32 = if (props.upright(kind)) 0 else self.lean;
        if (tilt != 0) {
            if (self.leanExact) {
                lean = tilt;
            } else {
                lean = tilt * rng.range(0.15, 1.0);
                leanDir = rng.range(0, 360);
            }
        }
        self.e.props[self.e.nprops] = .{ .kind = kind, .pos = v3(x, y, z), .yaw = yaw, .scale = scale, .lean = lean, .leanDir = leanDir, .op = self.cur, .rise = snapRise(kind, scale, self.rise), .under = self.under };
        self.e.nprops += 1;
        if (props.info(kind).light) |ls| self.addLight(@intCast(self.e.nprops - 1), x, y, z, scale, ls, rng);
        if (kind == .water) {
            if (self.e.npools >= self.e.pools.len) @panic("env: water pool cap exceeded — raise Env.pools");
            self.e.pools[self.e.npools] = .{ .pos = v3(x, y, z), .radius = 13.0 * scale };
            self.e.npools += 1;
        }
    }

    fn addLight(self: *Placer, pi: u32, x: f32, y: f32, z: f32, scale: f32, ls: props.LightSpec, rng: *mathx.Rng) void {
        if (self.e.nlights >= MAX_LIGHTS) {
            self.e.lightsCapped += 1;
            return;
        }
        self.e.lights[self.e.nlights] = .{
            .base = .{ .pos = v3(x, y + ls.y * scale, z), .col = ls.col, .radius = ls.radius * mathx.maxF(scale, 0.6) },
            .flicker = ls.flicker,
            .phase = rng.range(0, 60),
            .prop = pi,
        };
        self.e.nlights += 1;
    }

    fn accepts(self: *Placer, s: *const wf.Scatter, x: f32, z: f32, rng: *mathx.Rng) bool {
        if (self.rejects(s, x, z)) return false;
        if (s.field and rng.float() > FIELD_FLOOR + (1.0 - FIELD_FLOOR) * coverField(x, z)) return false;
        if (s.gAxis != .none and rng.float() > s.gradAt(x, z)) return false;
        return true;
    }

    fn rejects(self: *Placer, s: *const wf.Scatter, x: f32, z: f32) bool {
        if (s.avoid.runway and self.m.onRunway(x, z)) return true;
        if (s.avoid.water and self.e.inWater(x, z, 1.04)) return true;
        if (s.avoid.clear and self.m.inClearing(x, z)) return true;
        if (s.avoid.solid and self.blockedHere(x, z)) return true;
        return false;
    }

    // During replay, sgrid_start holds one-based chain heads until finishSolids packs the final grid.
    fn indexEarlier(self: *Placer) void {
        const e = self.e;
        if (self.indexed == e.nprops) return;
        const start = e.nsolids;
        appendPropSolids(e, self.indexed);
        self.indexed = e.nprops;
        for (e.solid_buf[start..e.nsolids], start..) |s, i| {
            var cells = SolidCells.init(s);
            while (cells.next()) |c| {
                if (self.refs >= MAX_SOLID_REFS) @panic("env: MAX_SOLID_REFS exceeded — raise the cap");
                e.sgrid_items[self.refs] = @intCast(i);
                self.next[self.refs] = e.sgrid_start[c];
                self.refs += 1;
                e.sgrid_start[c] = @intCast(self.refs);
            }
        }
    }

    fn blockedHere(self: *Placer, x: f32, z: f32) bool {
        const atPos = v3(x, self.groundY(x, z) + SOLID_PROBE_Y, z);
        var cells = SolidCells.init(collision.capsule(x, z, x, z, SOLID_PROBE_M));
        while (cells.next()) |c| {
            var link = self.e.sgrid_start[c];
            while (link != 0) : (link = self.next[link - 1]) {
                const s = self.e.solid_buf[self.e.sgrid_items[link - 1]];
                if (collision.blocksPoint(atPos, SOLID_PROBE_M, s)) return true;
            }
        }
        return false;
    }

    /// MEASURED: one line op at 0.001 m spacing over 400 m burns 21 ms a rebuild and places NOTHING; at the parser's own floor, 227 ms. A rebuild fires 0.28 s after every edit and a map holds `wf.MAX_OPS`.
    const BUDGET: i32 = 8192;

    fn spend(self: *Placer) bool {
        if (self.left <= 0) {
            self.e.opsCapped += 1;
            return false;
        }
        self.left -= 1;
        return true;
    }

    fn expand(self: *Placer, o: *const wf.Op) void {
        self.left = BUDGET;
        var rng = o.stream();
        self.lean = o.lean;
        self.leanDir = o.leanDir;
        self.leanExact = o.op == .at;
        self.rise = o.rise;
        const s = self.m.scatOf(o);
        if (s.avoid.solid) self.indexEarlier();
        switch (o.op) {
            .at => self.atY(o.kind, o.x, self.groundY(o.x, o.z) + o.r1, o.z, o.yaw, o.scale, &rng),
            .belt => self.belt(o, s, &rng),
            .disc => self.disc(o, s, &rng),
            .ring => self.ring(o, s, &rng),
            .line => self.line(o, s, &rng),
            .ivy => self.ivy(o, s, &rng),
        }
    }

    fn belt(self: *Placer, o: *const wf.Op, s: *const wf.Scatter, rng: *mathx.Rng) void {
        var i: i32 = 0;
        while (i < s.n) : (i += 1) {
            if (!self.spend()) return;
            const x = rng.range(o.x, s.x1);
            const z = rng.range(o.z, s.z1);
            if (!self.accepts(s, x, z, rng)) continue;
            self.at(s.pick(o.kind, rng), x, z, rng.range(0, 360), rng.range(s.sLo, s.sHi), rng);
        }
    }

    fn disc(self: *Placer, o: *const wf.Op, s: *const wf.Scatter, rng: *mathx.Rng) void {
        var i: i32 = 0;
        while (i < s.n) : (i += 1) {
            if (!self.spend()) return;
            const a = rng.angle();
            const t = rng.float();
            const d = s.r0 + (o.r1 - s.r0) * (t + (@sqrt(t) - t) * s.bias);
            const x = o.x + mathx.cosf(a) * d;
            const z = o.z + mathx.sinf(a) * d;
            if (!self.accepts(s, x, z, rng)) continue;
            self.at(s.pick(o.kind, rng), x, z, rng.range(0, 360), rng.range(s.sLo, s.sHi), rng);
        }
    }

    fn ring(self: *Placer, o: *const wf.Op, s: *const wf.Scatter, rng: *mathx.Rng) void {
        var i: i32 = 0;
        while (i < s.n) : (i += 1) {
            if (!self.spend()) return;
            if (i == s.skip) continue;
            const a = std.math.tau * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(s.n));
            const r = s.r0 * rng.range(0.94, 1.06);
            const x = o.x + mathx.cosf(a) * r;
            const z = o.z + mathx.sinf(a) * r;
            if (self.rejects(s, x, z)) continue;
            self.at(
                s.pick(o.kind, rng),
                x,
                z,
                mathx.degrees(-a) + 90 + rng.signed() * 12,
                rng.range(s.sLo, s.sHi),
                rng,
            );
        }
    }

    fn line(self: *Placer, o: *const wf.Op, s: *const wf.Scatter, rng: *mathx.Rng) void {
        const dx = s.x1 - o.x;
        const dz = s.z1 - o.z;
        const len = @sqrt(dx * dx + dz * dz);
        if (len < 1e-4 or s.r0 < 1e-4) return;
        const ux = dx / len;
        const uz = dz / len;
        const yaw = mathx.degrees(std.math.atan2(-uz, ux));
        var t: f32 = s.r0 * 0.5;
        while (t < len) : (t += s.r0 * rng.range(1.0, 1.5)) {
            if (!self.spend()) return;
            if (rng.float() > s.chance) continue;
            const x = o.x + ux * t + rng.signed() * 0.6;
            const z = o.z + uz * t + rng.signed() * 0.6;
            if (self.rejects(s, x, z)) continue;
            self.at(s.pick(o.kind, rng), x, z, yaw + rng.signed() * 6, rng.range(s.sLo, s.sHi), rng);
        }
    }

    fn ivy(self: *Placer, o: *const wf.Op, s: *const wf.Scatter, rng: *mathx.Rng) void {
        const n = self.e.nprops;
        for (self.e.props[0..n]) |pr| {
            if (!props.ivyClimbs(pr.kind)) continue;
            if (!wf.inRect(pr.pos.x, pr.pos.z, o.x, o.z, s.x1, s.z1)) continue;
            if (rng.float() > s.chance) continue;
            const nfo = props.info(pr.kind);
            const a = rng.angle();
            const d = nfo.bound * pr.scale * rng.range(0.18, 0.42);
            const x = pr.pos.x + mathx.cosf(a) * d;
            const z = pr.pos.z + mathx.sinf(a) * d;
            if (self.rejects(s, x, z)) continue;
            self.at(o.kind, x, z, mathx.degrees(a), rng.range(s.sLo, s.sHi), rng);
        }
    }
};

fn hash2(ix: i32, iz: i32) f32 {
    var h: u32 = @bitCast(ix *% 374761393 +% iz *% 668265263);
    h = (h ^ (h >> 13)) *% 1274126177;
    h ^= h >> 16;
    return @as(f32, @floatFromInt(h)) / 4294967295.0;
}

fn vnoise2(x: f32, z: f32) f32 {
    const fx = @floor(x);
    const fz = @floor(z);
    const ix: i32 = @intFromFloat(fx);
    const iz: i32 = @intFromFloat(fz);
    const tx = x - fx;
    const tz = z - fz;
    const ux = tx * tx * (3.0 - 2.0 * tx);
    const uz = tz * tz * (3.0 - 2.0 * tz);
    const a = hash2(ix, iz);
    const b = hash2(ix + 1, iz);
    const c = hash2(ix, iz + 1);
    const d = hash2(ix + 1, iz + 1);
    const lo = a + (b - a) * ux;
    return lo + ((c + (d - c) * ux) - lo) * uz;
}

pub fn coverField(x: f32, z: f32) f32 {
    const big = vnoise2(x / 34.0, z / 34.0);
    const fine = vnoise2(x / 11.0 + 31.7, z / 11.0 - 12.3);
    const t = mathx.clampF((big * 0.72 + fine * 0.28 - 0.18) / 0.64, 0, 1);
    return t * t * (3.0 - 2.0 * t) * 1.25;
}

fn solidFoot(e: *const Env, pr: *const Prop, sol: collision.Solid) f32 {
    if (pr.under) return pr.pos.y - SOLID_FOOT;
    const pad = collision.padXZ(sol);
    var lo = pr.pos.y;
    for ([_]f32{ @min(sol.a.x, sol.b.x) - pad, @max(sol.a.x, sol.b.x) + pad }) |x| {
        for ([_]f32{ @min(sol.a.z, sol.b.z) - pad, @max(sol.a.z, sol.b.z) + pad }) |z| lo = @min(lo, e.groundAt(x, z));
    }
    return lo - SOLID_FOOT;
}

fn buildSolids(e: *Env) void {
    e.nsolids = 0;
    e.nwards = 0;
    e.nbreaches = 0;
    appendPropSolids(e, 0);
    finishSolids(e);
}

fn appendPropSolids(e: *Env, first: usize) void {
    for (e.props[first..e.nprops], first..) |*pr, pi| {
        const nfo = props.info(pr.kind);
        const parts = props.partsOf(pr.kind);
        const s = pr.scale;
        const fr = PropFrame.of(pr);
        var ward: u8 = 0;
        if (nfo.ward) {
            if (e.nwards >= MAX_WARDS) @panic("env: MAX_WARDS exceeded — raise the cap");
            e.wardProps[e.nwards] = @intCast(pi);
            e.wardSolid0[e.nwards] = @intCast(e.nsolids);
            e.nwards += 1;
            ward = @intCast(e.nwards);
        }
        pr.ward = ward;
        var breach: u8 = 0;
        if (nfo.breach != null) {
            if (e.nbreaches >= MAX_BREACHES) @panic("env: MAX_BREACHES exceeded — raise the cap");
            e.breachProps[e.nbreaches] = @intCast(pi);
            e.breachSolid0[e.nbreaches] = @intCast(e.nsolids);
            e.nbreaches += 1;
            breach = @intCast(e.nbreaches);
        }
        pr.breach = breach;
        const solid0 = e.nsolids;
        const cut = cliffseat.cutOf(.{ .env = e }, pr);
        for (parts) |whole| {
            if (e.nsolids >= MAX_SOLIDS) @panic("env: MAX_SOLIDS exceeded — raise the cap");
            const part = if (cut) |ct| (seatedPart(whole, ct.z / s) orelse continue) else whole;
            const a = fr.at(part.ax, 0, part.az);
            const b = fr.at(part.bx, 0, part.bz);
            var sol = collision.capsule(a.x, a.z, b.x, b.z, part.r * s);
            sol.flat = part.flat;
            sol.h = pr.pos.y + part.h * s;
            if (cut) |ct| sol.h = @min(sol.h, ct.lip);
            sol.y0 = if (part.y0 > 0) pr.pos.y + part.y0 * s else solidFoot(e, pr, sol);
            sol.surf = nfo.surf;
            sol.arch = masonry(nfo);
            sol.ward = ward;
            sol.breach = breach;
            if (pr.lean != 0) {
                var off = leanSwing(pr, part.h * s * 0.5);
                const lim = part.r * s;
                const len = mathx.lenXZ(off);
                if (len > lim) off = mathx.scaleV(off, lim / len);
                sol.a.x += off.x;
                sol.a.z += off.z;
                sol.b.x += off.x;
                sol.b.z += off.z;
            }
            e.solid_buf[e.nsolids] = sol;
            e.nsolids += 1;
        }
        // The SPAN IS WHAT THE LOOP WROTE, not what the kind could have written: a seated part is dropped (`seatedPart` returns null), and a length off `parts.len` would run into the next prop's solids.
        const wrote: u8 = @intCast(e.nsolids - solid0);
        if (ward != 0) e.wardSolidN[ward - 1] = wrote;
        if (breach != 0) e.breachSolidN[breach - 1] = wrote;
    }
}

fn finishSolids(e: *Env) void {
    for (e.cliffSolids[0..e.ncliffSolids]) |s| {
        if (e.nsolids >= MAX_SOLIDS) @panic("env: MAX_SOLIDS exceeded by the cliff stamps — raise the cap");
        e.solid_buf[e.nsolids] = s;
        e.nsolids += 1;
    }
    buildDecks(e);
    var counts = [_]u32{0} ** NCELL;
    for (e.solid_buf[0..e.nsolids]) |s| {
        var it = SolidCells.init(s);
        while (it.next()) |c| counts[c] += 1;
    }
    var total: u32 = 0;
    for (counts, 0..) |n, i| {
        e.sgrid_start[i] = total;
        total += n;
    }
    e.sgrid_start[NCELL] = total;
    if (total > MAX_SOLID_REFS) @panic("env: MAX_SOLID_REFS exceeded — raise the cap");
    var cursor = e.sgrid_start;
    for (e.solid_buf[0..e.nsolids], 0..) |s, si| {
        var it = SolidCells.init(s);
        while (it.next()) |c| {
            e.sgrid_items[cursor[c]] = @intCast(si);
            cursor[c] += 1;
        }
    }
}

/// A seated cliff's lobe against the cut through it (`zc` local, +z into the hill): buried past `FACE_SOLID_MIN` it owes nothing, and a lobe whose centre is behind but whose flank shows becomes the slab that shows.
fn seatedPart(p: props.Part, zc: f32) ?props.Part {
    const near = @min(p.az, p.bz) - p.r;
    const front = zc - near;
    if (front < FACE_SOLID_MIN) return null;
    var out = p;
    if (p.az > zc and p.bz > zc) {
        out.az = zc - front * 0.5;
        out.bz = out.az;
        out.r = front * 0.5;
        out.ax = @min(p.ax, p.bx) - p.r + out.r;
        out.bx = @max(p.ax, p.bx) + p.r - out.r;
        return out;
    }
    if (out.az > zc) out.az = zc;
    if (out.bz > zc) out.bz = zc;
    return out;
}

const SolidCells = struct {
    x0: usize,
    x1: usize,
    z0: usize,
    z1: usize,
    cx: usize,
    cz: usize,

    fn init(s: collision.Solid) SolidCells {
        const pad = collision.padXZ(s);
        const x0 = cellCoord(@min(s.a.x, s.b.x) - pad);
        const z0 = cellCoord(@min(s.a.z, s.b.z) - pad);
        return .{
            .x0 = x0,
            .x1 = cellCoord(@max(s.a.x, s.b.x) + pad),
            .z0 = z0,
            .z1 = cellCoord(@max(s.a.z, s.b.z) + pad),
            .cx = x0,
            .cz = z0,
        };
    }

    fn next(self: *SolidCells) ?usize {
        if (self.cz > self.z1) return null;
        const out = self.cz * GRID_N + self.cx;
        self.cx += 1;
        if (self.cx > self.x1) {
            self.cx = self.x0;
            self.cz += 1;
        }
        return out;
    }
};

fn buildDecks(e: *Env) void {
    e.ndecks = 0;
    for (e.props[0..e.nprops]) |*pr| {
        const nfo = props.info(pr.kind);
        if (nfo.flight) |fl| {
            if (pr.rise <= 0 or nfo.stack <= 0) continue;
            if (e.ndecks >= MAX_DECKS) @panic("env: MAX_DECKS exceeded — raise the cap");
            const run = flightRun(pr, nfo);
            const th = mathx.radians(pr.yaw);
            const ax = -mathx.sinf(th);
            const az = -mathx.cosf(th);
            const n = sectionsIn(pr.rise, nfo.stack * pr.scale);
            const halfW = fl.halfW * pr.scale;
            e.deck_buf[e.ndecks] = .{
                .x = pr.pos.x,
                .z = pr.pos.z,
                .r = @sqrt(run * run * 0.25 + halfW * halfW) + 0.1,
                .y = pr.pos.y,
                .hole = false,
                .run = run,
                .ax = ax,
                .az = az,
                .rise = pr.rise,
                .halfW = halfW,
                .treads = n * fl.treads,
            };
            e.ndecks += 1;
            continue;
        }
        if (nfo.decks.len == 0) continue;
        const fr = PropFrame.of(pr);
        for (nfo.decks) |d| {
            if (e.ndecks >= MAX_DECKS) @panic("env: MAX_DECKS exceeded — raise the cap");
            const at = fr.at(d.x, d.y, d.z);
            if (d.half > 0) {
                // A square is a one-tread flight with no rise: from its local +Z edge, `2 * half` along local −Z.
                const th = mathx.radians(pr.yaw);
                const ax = -mathx.sinf(th);
                const az = -mathx.cosf(th);
                const h = d.half * pr.scale;
                e.deck_buf[e.ndecks] = .{ .x = at.x - ax * h, .z = at.z - az * h, .r = d.r * pr.scale, .y = at.y, .hole = false, .run = 2 * h, .ax = ax, .az = az, .halfW = h, .treads = 1 };
            } else {
                e.deck_buf[e.ndecks] = .{ .x = at.x, .z = at.z, .r = d.r * pr.scale, .y = at.y, .hole = d.hole };
            }
            e.ndecks += 1;
        }
    }
    var counts = [_]u32{0} ** NCELL;
    for (e.deck_buf[0..e.ndecks]) |d| {
        var it = SolidCells.init(collision.circle(d.x + d.ax * d.run * 0.5, d.z + d.az * d.run * 0.5, d.r));
        while (it.next()) |c| counts[c] += 1;
    }
    var total: u32 = 0;
    for (counts, 0..) |n, i| {
        e.dgrid_start[i] = total;
        total += n;
    }
    e.dgrid_start[NCELL] = total;
    if (total > MAX_DECK_REFS) @panic("env: MAX_DECK_REFS exceeded — raise the cap");
    var cursor = e.dgrid_start;
    for (e.deck_buf[0..e.ndecks], 0..) |d, di| {
        var it = SolidCells.init(collision.circle(d.x + d.ax * d.run * 0.5, d.z + d.az * d.run * 0.5, d.r));
        while (it.next()) |c| {
            e.dgrid_items[cursor[c]] = @intCast(di);
            cursor[c] += 1;
        }
    }
}

/// One prop onto one index list, PANICKING past the cap rather than dropping it: five lists each spelled out the same bounds test, and the one that skipped it lost a prop silently.
fn indexOnto(list: []u32, n: *usize, i: u32, comptime what: []const u8) void {
    if (n.* >= list.len) @panic("env: " ++ what ++ " index full — raise the cap");
    list[n.*] = i;
    n.* += 1;
}

fn indexProps(e: *Env) void {
    fillIndex(e, &e.stx, false);
    fillIndex(e, &e.flx, true);
    e.ndress = 0;
    e.nchests = 0;
    e.npickups = 0;
    e.nrests = 0;
    e.nfaceSkip = 0;
    @memset(&e.opOwned, 0);
    for (e.props[0..e.nprops], 0..) |*pr, pi| {
        const i: u32 = @intCast(pi);
        if (pr.op < e.opOwned.len) e.opOwned[pr.op] +|= 1;
        const nfo = props.info(pr.kind);
        if (nfo.climb or nfo.flight != null or props.cliffRow(pr.kind) != null) indexOnto(&e.faceSkip, &e.nfaceSkip, i, "cut-face skip");
        if (nfo.veil != null or nfo.stow != null) indexOnto(&e.dressItems, &e.ndress, i, "MAX_DRESSED");
        if (pr.kind == .chest) indexOnto(&e.chestItems, &e.nchests, i, "chest.CAP");
        if (pr.kind == .pickup) indexOnto(&e.pickupItems, &e.npickups, i, "pickup.CAP");
        if (restmod.isRestKind(pr.kind)) indexOnto(&e.restItems, &e.nrests, i, "rest.CAP");
    }
}

fn fillIndex(e: *Env, idx: *Index, want_flora: bool) void {
    idx.bound = [_]f32{0} ** NCELL;
    idx.view = [_]f32{0} ** NCELL;
    idx.top = [_]f32{0} ** NCELL;
    idx.ylo = [_]f32{0} ** NCELL;
    idx.yhi = [_]f32{0} ** NCELL;
    var counts = [_]u32{0} ** NCELL;
    for (e.props[0..e.nprops]) |*pr| {
        if (props.info(pr.kind).flora != want_flora) continue;
        counts[cellOf(pr.pos.x, pr.pos.z)] += 1;
    }
    var total: u32 = 0;
    for (counts, 0..) |n, i| {
        idx.start[i] = total;
        total += n;
    }
    idx.start[NCELL] = total;
    var cursor = idx.start;
    for (e.props[0..e.nprops], 0..) |*pr, pi| {
        const nfo = props.info(pr.kind);
        if (nfo.flora != want_flora) continue;
        const c = cellOf(pr.pos.x, pr.pos.z);
        const first = cursor[c] == idx.start[c];
        idx.items[cursor[c]] = @intCast(pi);
        cursor[c] += 1;
        idx.bound[c] = mathx.maxF(idx.bound[c], reachOf(pr, nfo));
        idx.view[c] = mathx.maxF(idx.view[c], nfo.view);
        idx.top[c] = mathx.maxF(idx.top[c], runOf(pr, nfo));
        idx.ylo[c] = if (first) pr.pos.y else mathx.minF(idx.ylo[c], pr.pos.y);
        idx.yhi[c] = if (first) pr.pos.y else mathx.maxF(idx.yhi[c], pr.pos.y);
    }
}

fn viewLooking(eye: rl.Vector3, at: rl.Vector3) View {
    return View.fromCamera(.{
        .position = eye,
        .target = at,
        .up = v3(0, 1, 0),
        .fovy = 45,
        .projection = .perspective,
    }, 1.6);
}

test "THE ROCK A CUT IS DRESSED WITH IS THE SAME ROCK AT EVERY DROP — nothing in the fit reads the cliff's size" {
    std.debug.print("\n  cut dressing: columns every {d:.1} m of run, rows every {d:.1} m of face\n", .{ FACE_ROCK_RUN, FACE_ROCK_RISE });
    std.debug.print("    rocks (metres, scale 1):\n", .{});
    for (0..proprock.FACE_ROCK_SEEDS.len) |i| {
        const bb = rockProtoOf(i).boundsOf(.stone);
        std.debug.print("      rock{d}: {d:.2} m wide, {d:.2} m tall, {d:.2} m deep\n", .{ i + 1, bb.hi.x - bb.lo.x, bb.hi.y, bb.hi.z - bb.lo.z });
        try std.testing.expect(bb.hi.y > 1.0 and bb.hi.y < 4.0);
    }

    const bb = rockProtoOf(0).boundsOf(.stone);
    const kk: u32 = 0x51F;
    const ft = rockFit(kk);
    std.debug.print("    one station at scale {d:.2}: {d:.2} m of its {d:.2} m depth proud, whatever the drop\n", .{ ft.sc, -bb.lo.z * ft.sc * ft.proud, -bb.lo.z * ft.sc });
    try std.testing.expect(ft.sc > 0.5 and ft.sc < 1.5);
    try std.testing.expect(ft.proud > 0 and ft.proud < 1);

    std.debug.print("      drop   rows\n", .{});
    var last: u32 = 0;
    for ([_]f32{ 2.0, 3.0, 6.0, 12.0 }) |drop| {
        var rows: u32 = 0;
        var y: f32 = -bb.hi.y * ft.sc * FACE_ROCK_FOOT;
        while (y + bb.hi.y * ft.sc <= drop + FACE_ROCK_CREST and rows < 16) : (rows += 1) y += FACE_ROCK_RISE * ft.sc;
        std.debug.print("      {d:5.1}  {d:4}\n", .{ drop, rows });
        try std.testing.expect(rows >= last);
        last = rows;
    }
    try std.testing.expect(last > 1);
}

test "the view culler keeps what is ahead and rejects what is behind or wide" {
    const headings = [_]rl.Vector3{
        v3(0, 0, 1),         v3(0, 0, -1),         v3(1, 0, 0),         v3(-1, 0, 0),
        v3(0.7, -0.25, 0.7), v3(-0.6, -0.3, 0.74), v3(0.1, -0.97, 0.1),
    };
    for (headings) |h| {
        const eye = v3(3, 2, -4);
        const vw = viewLooking(eye, mathx.addV(eye, h));
        const ahead = mathx.addV(eye, mathx.scaleV(h, 20));
        const behind = mathx.addV(eye, mathx.scaleV(h, -20));
        try std.testing.expect(vw.visible(ahead, 0.5, 100));
        try std.testing.expect(!vw.visible(behind, 0.5, 100));
        try std.testing.expect(!vw.visible(ahead, 0.5, 5));
        try std.testing.expect(vw.visible(ahead, 0.5, 250));
        const wide = mathx.addV(ahead, mathx.scaleV(mathx.normV(cross(h, v3(0, 1, 0))), 30));
        try std.testing.expect(!vw.visible(wide, 0.5, 100));
        try std.testing.expect(vw.visible(wide, 26.0, 100));
    }
}

test "NOTHING CUTS IN — the ramp reaches zero exactly where the cull drops the draw" {
    const vw = viewLooking(v3(0, 0, 0), v3(0, 0, 1));
    const density = gfx.hazeDensityOf(0, 1, 0, 0, 0);
    std.debug.print("\n  a {d:.0} m ramp inside every reach:\n", .{FADE_BAND});
    for ([_]f32{ 58, 85, 130, 240, 320 }) |reach| {
        const rad: f32 = 1.0;
        const far = reach + rad;
        const edge = vw.nearness(v3(0, 0, far), rad, reach);
        const half = vw.nearness(v3(0, 0, far - FADE_BAND * 0.5), rad, reach);
        const inner = vw.nearness(v3(0, 0, far - FADE_BAND), rad, reach);
        std.debug.print("    reach {d:>3.0} m: 0 at {d:.0} m, {d:.2} at {d:.0} m, solid by {d:.0} m — the cut it replaces showed {d:.0}% through the haze\n", .{ reach, far, half, far - FADE_BAND * 0.5, far - FADE_BAND, 100.0 * @exp(-density * far) });
        try std.testing.expectApproxEqAbs(@as(f32, 0), edge, 1e-6);
        try std.testing.expectEqual(@as(f32, 1), inner);
        try std.testing.expect(half > 0.4 and half < 0.6);
        try std.testing.expect(vw.visible(v3(0, 0, far - 0.01), rad, reach));
        try std.testing.expect(!vw.visible(v3(0, 0, far + 0.01), rad, reach));
    }
}

fn holds(set: []const gfx.Light, at: rl.Vector3) bool {
    for (set) |q| {
        if (q.pos.x == at.x and q.pos.z == at.z) return true;
    }
    return false;
}

test "A LIGHT TAKING A SLOT ARRIVES AT ZERO, AND THE ONE IT PUSHES OUT LEAVES AT ZERO" {
    const ta = std.testing.allocator;
    const e = try ta.create(Env);
    defer ta.destroy(e);
    blankForTest(e);
    const SPAN = 22;
    const STRIDE: f32 = 9.0;
    for (0..SPAN) |i| {
        for (0..SPAN) |j| {
            const x = (@as(f32, @floatFromInt(i)) - SPAN * 0.5) * STRIDE;
            const z = (@as(f32, @floatFromInt(j)) - SPAN * 0.5) * STRIDE;
            e.props[e.nprops] = .{ .kind = .torch, .pos = v3(x, 0, z), .yaw = 0, .scale = 1 };
            e.lights[e.nlights] = .{
                .base = .{ .pos = v3(x, 2.0, z), .col = v3(0.64, 0.34, 0.13), .radius = 11.0 },
                .flicker = 0,
                .phase = 0,
                .prop = @intCast(e.nprops),
            };
            e.nprops += 1;
            e.nlights += 1;
        }
    }

    const SLOTS = gfx.MAX_LIGHTS - 1;
    var now: [SLOTS]gfx.Light = undefined;
    var was: [SLOTS]gfx.Light = undefined;
    var nwas: usize = 0;
    var first = true;
    var worstIn: f32 = 0;
    var worstOut: f32 = 0;
    var swaps: usize = 0;
    var seenMax: usize = 0;
    const STEP: f32 = 0.05;
    var walked: f32 = 0;
    while (walked < 40.0) : (walked += STEP) {
        const eye = v3(walked * 0.7 - 14.0, 2.4, walked - 14.0);
        const yaw = walked * 0.16;
        const view = viewLooking(eye, v3(eye.x + mathx.cosf(yaw), 2.0, eye.z + mathx.sinf(yaw)));
        const n = e.pickLights(&view, 0, &now);
        var seen: usize = 0;
        for (e.lights[0..e.nlights]) |wl| {
            if (view.nearness(wl.base.pos, wl.base.radius, LIGHT_REACH) > 0) seen += 1;
        }
        seenMax = @max(seenMax, seen);
        if (first) {
            first = false;
        } else {
            for (now[0..n]) |l| {
                if (holds(was[0..nwas], l.pos)) continue;
                swaps += 1;
                worstIn = @max(worstIn, mathx.lenV(l.col));
            }
            for (was[0..nwas]) |l| {
                if (holds(now[0..n], l.pos)) continue;
                worstOut = @max(worstOut, mathx.lenV(l.col));
            }
        }
        @memcpy(was[0..n], now[0..n]);
        nwas = n;
    }

    const full = mathx.lenV(v3(0.64, 0.34, 0.13));
    std.debug.print("\n  {d} lights, {d} at once within reach for {d} slots: {d} slot trades over a {d:.0} m walk\n", .{ e.nlights, seenMax, SLOTS, swaps, 40.0 });
    std.debug.print("  the brightest ARRIVAL is {d:.1}% of a lit torch, the brightest DEPARTURE {d:.1}% — a cut would show 100%\n", .{ 100.0 * worstIn / full, 100.0 * worstOut / full });
    try std.testing.expect(seenMax > SLOTS * 2);
    try std.testing.expect(swaps > 20);
    try std.testing.expect(worstIn < full * 0.02);
    try std.testing.expect(worstOut < full * 0.02);
}

test "the culler accepts the full width of the screen, not just the axis" {
    const vw = viewLooking(v3(0, 0, 0), v3(0, 0, 1));
    const hf = std.math.atan(@tan(mathx.radians(45.0) * 0.5) * 1.6);
    const edge = v3(@tan(hf * 0.94) * 40.0, 0, 40); // 94% of the way to the edge, dead centre vertically
    try std.testing.expect(vw.visible(edge, 0.0, 100));
    try std.testing.expect(vw.visible(v3(-edge.x, 0, edge.z), 0.0, 100));
}

test "A CANOPY HIDES HIM AND THE TRUNK IT HANGS OFF DOES NOT — the occluder volume is not the collider" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.props[0] = .{ .kind = .conifer, .pos = v3(2.6, 0, 0), .yaw = 0, .scale = 1 };
    e.nprops = 1;
    fillIndex(e, &e.stx, false);
    const nfo = props.info(.conifer);
    const eye = v3(0, 2.2, -5);
    const hero = v3(0, 1.0, 3);

    var collider: f32 = 0;
    const fr = PropFrame.of(&e.props[0]);
    for (nfo.parts) |part| {
        const r = part.r + OCCL_SKIRT;
        collider = mathx.maxF(collider, thinOf(eye, hero, fr.partFoot(part), part.h, r));
    }
    try std.testing.expectEqual(@as(f32, 0), collider);
    try std.testing.expect(thinFor(&e.props[0], nfo, eye, hero) > 0);
    e.markOccluders(eye, hero, 10.0);
    try std.testing.expect(e.props[0].fade < 1.0);
}

test "architecture never thins, and a kind added to the table cannot opt out by silence" {
    for ([_]props.Kind{ .wall, .tower, .gate, .chapel, .cottage, .watchtower, .cliff, .cliff4 }) |k| {
        try std.testing.expect(props.info(k).solid);
    }
    for ([_]props.Kind{ .bonfire, .chest }) |k| {
        try std.testing.expect(props.info(k).solid);
    }
    for ([_]props.Kind{ .boulder, .statue, .monolith, .lantern, .gibbet, .sapling, .conifer, .bigtree }) |k| {
        try std.testing.expect(!props.info(k).solid);
    }
}

test "GROUND COVER THINS FROM HIS WAIST UP — a thicket in the way does, a tuft round his boots never" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    const at = v3(0, 1.0, 0);
    const eye = v3(0, 2.27, -4.42); // the default rig: 4.6 m of boom at 0.28 rad
    for ([_]struct { k: Kind, sc: f32, thins: bool }{
        .{ .k = .thicket, .sc = 1.0, .thins = true },
        .{ .k = .bush, .sc = 1.0, .thins = true },
        .{ .k = .cattails, .sc = 1.0, .thins = true },
        .{ .k = .tuft, .sc = 1.0, .thins = false },
        .{ .k = .fern, .sc = 1.0, .thins = false },
        .{ .k = .tuft, .sc = 1.38, .thins = false },
        // THE GATE IS ON THE INSTANCE, NOT THE KIND: a bramble is knee-high at nominal scale and waist-high at 1.38.
        .{ .k = .bramble, .sc = 1.0, .thins = false },
        .{ .k = .bramble, .sc = 1.38, .thins = true },
    }) |row| {
        var any = false;
        var t: f32 = 0.05;
        while (t < 1.0) : (t += 0.05) {
            blankForTest(e);
            e.props[0] = .{ .kind = row.k, .pos = v3(0, 0, mathx.lerpF(eye.z, at.z, t)), .yaw = 0, .scale = row.sc };
            e.nprops = 1;
            indexProps(e);
            e.markOccluders(eye, at, 10.0);
            if (e.props[0].fade < 1.0) any = true;
        }
        try std.testing.expectEqual(row.thins, any);
    }
}

test "a FULL occluder list gives its slots to what hides him most, not to what the cell walk reached first" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    for (0..OCCL_MAX) |i| {
        e.props[i] = .{ .kind = .snag, .pos = v3(@floatFromInt(i), 0, 0), .yaw = 0, .scale = 1 };
        e.wantFade(@intCast(i), 0.98);
    }
    try std.testing.expectEqual(@as(usize, OCCL_MAX), e.noccl);
    e.props[OCCL_MAX] = .{ .kind = .snag, .pos = v3(0, 0, 9), .yaw = 0, .scale = 1 };
    e.wantFade(OCCL_MAX, OCCL_FLOOR);
    try std.testing.expectApproxEqAbs(OCCL_FLOOR, e.props[OCCL_MAX].fadeTo, 1e-5);
    try std.testing.expectEqual(@as(usize, OCCL_MAX), e.noccl);
    var evicted: usize = 0;
    for (0..OCCL_MAX) |i| {
        if (e.props[i].fadeTo >= 1.0) evicted += 1;
    }
    try std.testing.expectEqual(@as(usize, 1), evicted);
    e.props[OCCL_MAX + 1] = .{ .kind = .snag, .pos = v3(0, 0, 12), .yaw = 0, .scale = 1 };
    e.wantFade(OCCL_MAX + 1, 0.999);
    try std.testing.expectEqual(@as(f32, 1), e.props[OCCL_MAX + 1].fadeTo);
}

test "NOTHING MID-TRAVEL IS DROPPED — a full list refuses the ask rather than snap a tree back to solid" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    for (0..OCCL_MAX) |i| {
        e.props[i] = .{ .kind = .snag, .pos = v3(@floatFromInt(i), 0, 0), .yaw = 0, .scale = 1 };
        e.wantFade(@intCast(i), 0.98);
    }
    e.easeFades(1.0 / 60.0);
    for (e.occl[0..e.noccl]) |pi| try std.testing.expect(e.props[pi].fade < FADE_SOLID);
    e.props[OCCL_MAX] = .{ .kind = .snag, .pos = v3(0, 0, 9), .yaw = 0, .scale = 1 };
    e.wantFade(OCCL_MAX, OCCL_FLOOR);
    try std.testing.expectEqual(@as(f32, 1), e.props[OCCL_MAX].fadeTo);
    try std.testing.expectEqual(OCCL_MAX, e.noccl);
    for (e.occl[0..e.noccl]) |pi| try std.testing.expect(e.props[pi].fade < FADE_SOLID);
}

test "A GLOW TAKEN OUT OF THE WORLD TAKES ITS FADE SLOT AND ITS LIGHT WITH IT" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.stageOne(.pickup);
    try std.testing.expectEqual(@as(usize, 1), e.lightCount());

    const eye = v3(0, 2.2, -4);
    const hero = v3(0, 1.0, 2);
    e.markOccluders(eye, hero, 1.0 / 60.0);
    try std.testing.expectEqual(@as(usize, 1), e.noccl);
    try std.testing.expect(e.lightOf(e.lights[0], 0) != null);

    e.setPickupDraw(0, 0.5, false);
    const half = e.lightOf(e.lights[0], 0).?;
    try std.testing.expectApproxEqAbs(e.lights[0].base.col.x * 0.5, half.col.x, 1e-4);
    e.setPickupDraw(0, 0, true);
    try std.testing.expect(e.lightOf(e.lights[0], 0) == null);

    e.noccl = 0;
    e.props[0].fade = 1;
    e.props[0].fadeTo = 1;
    e.markOccluders(eye, hero, 1.0 / 60.0);
    try std.testing.expectEqual(@as(usize, 0), e.noccl);
}

test "the shadow cull keeps a distant TALL caster whose shadow still reaches the box" {
    const focus = v3(0, 0, 0);
    const outside = shadowBox() + 10.0;
    try std.testing.expect(castsInto(focus, v3(outside, 0, 0), 18.0, 15.5));
    try std.testing.expect(!castsInto(focus, v3(outside, 0, 0), 0.9, 0.8));
    try std.testing.expect(!castsInto(focus, v3(shadowBox() + 60.0, 0, 0), 18.0, 15.5));
    try std.testing.expect(castsInto(focus, v3(shadowBox() - 10.0, 0, 0), 0.2, 0.2));
}

test "grid cells round-trip a world position" {
    try std.testing.expectEqual(cellOf(0, 0), cellOf(1, 1));
    const c = cellOf(-100, 55);
    const centre = cellCentre(c);
    try std.testing.expect(@abs(centre.x - (-100)) <= CELL * 0.5);
    try std.testing.expect(@abs(centre.z - 55) <= CELL * 0.5);
    try std.testing.expect(cellOf(-9999, 9999) < NCELL);
    try std.testing.expect(cellOf(9999, -9999) < NCELL);
}

test "the sight line thins the tree standing in it, and only that tree" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.props[0] = .{ .kind = .bigtree, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1 };
    e.props[1] = .{ .kind = .cottage, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1 };
    e.props[2] = .{ .kind = .bigtree, .pos = v3(0, 0, 40), .yaw = 0, .scale = 1 };
    e.nprops = 3;
    fillIndex(e, &e.stx, false);

    const eyeY: f32 = 2.2;
    e.markOccluders(v3(0, eyeY, -4), v3(0, 1.0, 4), 10.0);
    try std.testing.expectApproxEqAbs(OCCL_FLOOR, e.props[0].fade, 0.001);
    try std.testing.expectEqual(@as(f32, 1), e.props[1].fade);
    try std.testing.expectEqual(@as(f32, 1), e.props[2].fade);
    e.markOccluders(v3(2.6, eyeY, -4), v3(2.6, 1.0, 4), 10.0);
    try std.testing.expectEqual(@as(f32, 1), e.props[0].fade);
    try std.testing.expectEqual(@as(usize, 0), e.noccl);
    e.markOccluders(v3(60, eyeY, -4), v3(60, 1.0, 4), 10.0);
    try std.testing.expectEqual(@as(f32, 1), e.props[0].fade);
    try std.testing.expectEqual(@as(usize, 0), e.noccl);
}

test "THE FOG GATE THINS LIKE ANYTHING ELSE STANDING IN THE SIGHT LINE — the sheet does, the arch it hangs in does not" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.props[0] = .{ .kind = .foggate, .pos = v3(0, 0, 0), .yaw = 90, .scale = 1 };
    e.props[1] = .{ .kind = .cottage, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1 };
    e.nprops = 2;
    fillIndex(e, &e.stx, false);

    const eyeY: f32 = 2.2;
    e.markOccluders(v3(0, eyeY, -3), v3(0, 1.0, 3), 10.0);
    try std.testing.expectApproxEqAbs(OCCL_FLOOR, e.props[0].fade, 0.001);
    try std.testing.expectEqual(@as(f32, 1), e.props[1].fade); // masonry never thins, fog gate or not

    e.markOccluders(v3(20, eyeY, -3), v3(20, 1.0, 3), 10.0);
    try std.testing.expectEqual(@as(f32, 1), e.props[0].fade);
    try std.testing.expectEqual(@as(usize, 0), e.noccl);

    e.props[0].fade = OCCL_FLOOR;
    try std.testing.expect(veilThins(props.info(.foggate)));
    try std.testing.expect(!veilThins(props.info(.cottage)));
    std.debug.print("\n  fog gate thins to {d:.2} of its sheet over {d:.2} s, back over {d:.2} s\n", .{ OCCL_FLOOR, OCCL_IN, OCCL_OUT });
}

test "THE FADE TAKES TIME, both ways, and never overshoots either end" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.props[0] = .{ .kind = .bigtree, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1 };
    e.nprops = 1;
    fillIndex(e, &e.stx, false);
    const eye = v3(0, 2.2, -4);
    const hero = v3(0, 1.0, 4);
    const step = 1.0 / 60.0;

    e.markOccluders(eye, hero, step);
    try std.testing.expect(e.props[0].fade > 0.9 and e.props[0].fade < 1.0);
    try std.testing.expectApproxEqAbs(OCCL_FLOOR, e.props[0].fadeTo, 0.001);
    var t: f32 = step;
    while (t < OCCL_IN + step) : (t += step) e.markOccluders(eye, hero, step);
    try std.testing.expectApproxEqAbs(OCCL_FLOOR, e.props[0].fade, 0.001);
    e.markOccluders(eye, hero, step);
    try std.testing.expectApproxEqAbs(OCCL_FLOOR, e.props[0].fade, 0.001);

    const clear = v3(60, 2.2, -4);
    e.markOccluders(clear, v3(60, 1.0, 4), step);
    try std.testing.expect(e.props[0].fade > OCCL_FLOOR and e.props[0].fade < 1.0);
    try std.testing.expect(e.props[0].fade - OCCL_FLOOR < 1.0 - e.props[0].fade);
    try std.testing.expectEqual(@as(usize, 1), e.noccl);
    t = step;
    while (t < OCCL_OUT + step) : (t += step) e.markOccluders(clear, v3(60, 1.0, 4), step);
    try std.testing.expectEqual(@as(f32, 1), e.props[0].fade); // exactly solid, not 0.997
    try std.testing.expectEqual(@as(usize, 0), e.noccl);
}

test "an occluder passing HIS depth eases out instead of snapping" {
    const eye = v3(0, 2.2, -6);
    const hero = v3(0, 1.0, 0);
    const wide = 1.85;
    var prev = thinOf(eye, hero, v3(0, 0, -2.0), 6.0, wide);
    try std.testing.expect(prev > 0.99);
    for (1..19) |k| {
        const z = -2.0 + 0.2 * @as(f32, @floatFromInt(k));
        const now = thinOf(eye, hero, v3(0, 0, z), 6.0, wide);
        try std.testing.expect(now <= prev + 1e-4);
        try std.testing.expect(prev - now < 0.2);
        prev = now;
    }
    try std.testing.expectApproxEqAbs(@as(f32, 0), prev, 1e-4);
}

test "what covers him thins, what merely stands near the sight line does not" {
    const eye = v3(0, 2.2, -6);
    const hero = v3(0, 1.0, 0);
    try std.testing.expect(coverFrac(eye, hero, v3(0, 0, -2), 6.0, 1.85).cover > OCCL_FULL);
    try std.testing.expect(coverFrac(eye, hero, v3(3.0, 0, -2), 6.0, 1.85).cover < OCCL_MIN);
    try std.testing.expect(coverFrac(eye, hero, v3(0, 0, -2), 0.5, 0.6).cover < OCCL_MIN);
    const part = coverFrac(eye, hero, v3(0, 0, -2), 1.3, 1.85).cover;
    try std.testing.expect(part > OCCL_MIN and part < OCCL_FULL);
    try std.testing.expectEqual(@as(f32, 0), coverFrac(eye, hero, v3(0, 0, 4), 6.0, 1.85).cover);
}

test "COVERAGE ALONE OPENS THE GATE — the depth ramp scales the answer, it does not veto it" {
    const eye = v3(0, 2.2, -6);
    const hero = v3(0, 1.0, 0);
    const near = v3(0, 0, -0.7);
    try std.testing.expect(coverFrac(eye, hero, near, 6.0, 1.85).cover > OCCL_FULL);
    const a = coverFrac(eye, hero, near, 6.0, 1.85).ahead;
    try std.testing.expect(a > 0 and a < 1);
    const t = thinOf(eye, hero, near, 6.0, 1.85);
    try std.testing.expect(t > 0 and t < 1);
    try std.testing.expectApproxEqAbs(a, t, 1e-4);
}

test "a partial tile rebuild keeps the other cliff stamps in collision order" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    const tiles = [_]u16{ 8, 3, 3, 7, 6, 2 };
    e.ncliffSolids = tiles.len;
    for (tiles, 0..) |tile, i| {
        e.cliffSolidTile[i] = tile;
        e.cliffSolids[i] = collision.circle(@floatFromInt(i), 0, 1);
    }
    e.dropTileStamps(&.{ 6, 3 });
    try std.testing.expectEqualSlices(u16, &.{ 8, 7, 2 }, e.cliffSolidTile[0..e.ncliffSolids]);
    for ([_]f32{ 0, 3, 5 }, 0..) |x, i| try std.testing.expectEqual(x, e.cliffSolids[i].a.x);
    e.dropTileStamps(&.{ 2, 7, 8 });
    try std.testing.expectEqual(@as(usize, 0), e.ncliffSolids);
}

test "a solid's cell iterator covers its whole footprint" {
    var s = collision.capsule(-9, 0, 9, 0, 3);
    s.h = 15;
    var seen: usize = 0;
    var it = SolidCells.init(s);
    var hasLeft = false;
    var hasRight = false;
    while (it.next()) |c| {
        seen += 1;
        if (c == cellOf(-11, 0)) hasLeft = true;
        if (c == cellOf(11, 0)) hasRight = true;
    }
    try std.testing.expect(seen >= 2);
    try std.testing.expect(hasLeft and hasRight);
}

test "a solid's blocking height is a WORLD height, so cover still works up a bank" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    const top = props.info(.wall).parts[0].h;
    e.props[0] = .{ .kind = .wall, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.props[1] = .{ .kind = .wall, .pos = v3(60, 12, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.nprops = 2;
    buildSolids(e);
    var buf: [MAX_NEAR]collision.Solid = undefined;
    const flat = e.nearSolids(v3(0, 0, 0), 1.0, &buf);
    try std.testing.expect(collision.blockedBy(v3(0, top - 0.5, 0), 0.04, flat));
    try std.testing.expect(!collision.blockedBy(v3(0, top + 0.5, 0), 0.04, flat));
    const up = e.nearSolids(v3(60, 12, 0), 1.0, &buf);
    try std.testing.expect(collision.blockedBy(v3(60, 12 + top - 0.5, 0), 0.04, up));
    try std.testing.expect(!collision.blockedBy(v3(60, 12 + top + 0.5, 0), 0.04, up));
}

test "THE BOOM GATHERS MASONRY AND NOTHING ELSE — a tree's collider is in the same index and is not one" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.props[0] = .{ .kind = .wall, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.props[1] = .{ .kind = .conifer, .pos = v3(3, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    // SOLID **AND** A VEIL: its collider is the sheet, `markOccluders` thins the sheet, so the boom may not pull in for it.
    e.props[2] = .{ .kind = .foggate, .pos = v3(-3, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.nprops = 3;
    buildSolids(e);
    e.wardLife[0] = 1;
    var buf: [MAX_NEAR]collision.Solid = undefined;
    const all = e.nearSolids(v3(0, 0, 0), 6.0, &buf);
    var walls: [MAX_NEAR]collision.Solid = undefined;
    const arch = e.wallsNear(v3(0, 0, 0), 6.0, &walls);
    try std.testing.expect(all.len > arch.len);
    try std.testing.expect(arch.len > 0);
    for (arch) |s| try std.testing.expect(s.arch and s.ward == 0);
    var thinner = false;
    var veil = false;
    for (all) |s| {
        if (!s.arch) thinner = true;
        if (s.ward != 0) veil = true;
    }
    try std.testing.expect(thinner);
    try std.testing.expect(veil);
    try std.testing.expect(masonry(props.info(.wall)) and !masonry(props.info(.foggate)) and !masonry(props.info(.conifer)));
}

test "A WALL STOPS A LOOK, and the grid is walked far enough out to find one at range" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.props[0] = .{ .kind = .wall, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.nprops = 1;
    buildSolids(e);
    const eye: f32 = 1.25;
    try std.testing.expect(!e.sees(v3(0, eye, -22), v3(0, eye, 22)));
    try std.testing.expect(!e.sees(v3(0, eye, -3), v3(0, eye, 3)));
    try std.testing.expect(e.sees(v3(-20, eye, -3), v3(20, eye, -3)));
    try std.testing.expect(e.sees(v3(40, eye, -22), v3(40, eye, 22)));
    e.nprops = 0;
    buildSolids(e);
    try std.testing.expect(e.sees(v3(0, eye, -22), v3(0, eye, 22)));
}

test "THE SIGHT WALK FINDS EVERY WALL THE BOX SCAN FOUND, over a fraction of the solids" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    var rng = mathx.Rng.init(0x5EE1);
    const NW = 240;
    for (0..NW) |i| {
        e.props[i] = .{ .kind = .wall, .pos = v3(rng.range(-200, 200), 0, rng.range(-200, 200)), .yaw = rng.range(0, 360), .scale = 1, .op = 0 };
    }
    e.nprops = NW;
    buildSolids(e);

    const Count = struct {
        n: usize = 0,
        fn one(c: *@This(), _: collision.Solid) bool {
            c.n += 1;
            return true;
        }
    };

    const eye: f32 = 1.25;
    var blocked: usize = 0;
    var boxSeen: usize = 0;
    var walkSeen: usize = 0;
    for (0..4000) |_| {
        const a = v3(rng.range(-200, 200), eye, rng.range(-200, 200));
        const b = v3(rng.range(-200, 200), eye, rng.range(-200, 200));
        var open = true;
        for (e.solid_buf[0..e.nsolids]) |s| {
            if (collision.blocksSight(a, b, s)) {
                open = false;
                break;
            }
        }
        if (!open) blocked += 1;
        try std.testing.expectEqual(open, e.sees(a, b));

        var box = Count{};
        e.eachSolid(@min(a.x, b.x), @min(a.z, b.z), @max(a.x, b.x), @max(a.z, b.z), &box, Count.one);
        var walk = Count{};
        e.eachSolidAlong(a, b, &walk, Count.one);
        try std.testing.expect(walk.n <= box.n);
        boxSeen += box.n;
        walkSeen += walk.n;
    }
    try std.testing.expect(blocked > 400);
    const share = @as(f64, @floatFromInt(walkSeen)) / @as(f64, @floatFromInt(boxSeen));
    std.debug.print("\n  sight walk: {d} lines, {d} of them blocked; the walk offers {d:.0}% of the solids the box did\n", .{ 4000, blocked, 100.0 * share });
    try std.testing.expect(share < 0.6);
}

fn envWithFogGate() !*Env {
    const e = try std.testing.allocator.create(Env);
    blankForTest(e);
    e.props[0] = .{ .kind = .foggate, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.nprops = 1;
    buildSolids(e);
    return e;
}

test "A FOG GATE IS A DOOR TO HIM AND A WALL TO A FOE, ENTERING AND LEAVING ALIKE" {
    const e = try envWithFogGate();
    defer std.testing.allocator.destroy(e);
    const R: f32 = 0.42;
    for ([2]f32{ -0.25, 0.25 }) |z| {
        const at = v3(0, 0, z);
        try std.testing.expectEqual(at.x, e.resolveHeroSide(at, R, 0).x);
        try std.testing.expectEqual(at.z, e.resolveHeroSide(at, R, 0).z);
        const shoved = e.resolveActor(at, R, 0);
        try std.testing.expect(@abs(shoved.z) > @abs(z));
        try std.testing.expect(shoved.z * z > 0);
    }
    const ward = props.info(.foggate).parts[0];
    const past = v3(ward.bx + ward.r + R + 1.0, 0, 0);
    try std.testing.expectEqual(past.z, e.resolveActor(past, R, 0).z);
    try std.testing.expectEqual(@as(f32, 0.25), e.resolveActor(v3(0, 0, 0.25), R, ward.h + 0.1).z);
}

test "A COLLIDER STANDS ON ITS OWN GROUND, NOT ON THE DATUM — a boulder in a basin stops a body and a look" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    const floor: f32 = -6.0;
    e.props[0] = .{ .kind = .boulder, .pos = v3(0, floor, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.nprops = 1;
    buildSolids(e);
    try std.testing.expect(e.nsolids > 0);
    try std.testing.expect(e.solid_buf[0].y0 < floor);
    const R: f32 = 0.42;
    const at = v3(0.2, floor, 0);
    try std.testing.expect(mathx.distXZ(e.resolveActor(at, R, floor), at) > 0.1);
    const eye = floor + 1.25;
    try std.testing.expect(!e.sees(v3(0, eye, -9), v3(0, eye, 9)));
}

test "A FOG GATE STOPS A LOOK, AND STOPS HIS TOO" {
    const e = try envWithFogGate();
    defer std.testing.allocator.destroy(e);
    const eye: f32 = 1.25;
    try std.testing.expect(!e.sees(v3(0, eye, -9), v3(0, eye, 9)));
    try std.testing.expect(!e.sees(v3(1.4, eye, -9), v3(-1.4, eye, 9)));
    try std.testing.expect(e.sees(v3(6, eye, -9), v3(6, eye, 9)));
}

test "A BLINK ACROSS A FOG GATE IS A CROSSING; the same jump over a wall is not this rule's business" {
    const e = try envWithFogGate();
    defer std.testing.allocator.destroy(e);
    try std.testing.expectEqual(@as(?u8, 0), e.wardCrossed(v3(0, 0, -5), v3(0, 0, 5)));
    try std.testing.expectEqual(@as(?u8, null), e.wardCrossed(v3(0, 0, -5), v3(0, 0, -1))); // short of it
    try std.testing.expectEqual(@as(?u8, null), e.wardCrossed(v3(6, 0, -5), v3(6, 0, 5))); // round the end
    e.props[0] = .{ .kind = .wall, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    buildSolids(e);
    try std.testing.expectEqual(@as(usize, 0), e.nwards);
    try std.testing.expectEqual(@as(?u8, null), e.wardCrossed(v3(0, 0, -5), v3(0, 0, 5)));
    try std.testing.expect(!e.sees(v3(0, 1.25, -5), v3(0, 1.25, 5)));
}

test "A CROSSING CLEARS THE SHEET WHEREVER HE STARTED FROM" {
    const e = try envWithFogGate();
    defer std.testing.allocator.destroy(e);
    const R: f32 = 0.42;
    for ([_]f32{ -0.55, -1.50, -2.20 }) |z| {
        const at = v3(0.3, 0, z);
        const x = e.wardCross(0, at, R).?;
        try std.testing.expect(x.dir.z > 0.9);
        try std.testing.expect(x.to.z > 0);
        try std.testing.expect(e.wardClear(0, x.to, R));
        try std.testing.expect(mathx.distXZ(at, x.to) < @abs(z) + 3.0);
    }
    const back = e.wardCross(0, v3(0, 0, 1.4), R).?;
    try std.testing.expect(back.dir.z < -0.9);
    try std.testing.expect(back.to.z < 0);
}

test "A FOG GATE BLOCKS HIM UNTIL HE ASKS TO PASS IT — the walk is the only way through" {
    const e = try envWithFogGate();
    defer std.testing.allocator.destroy(e);
    const there = v3(0, 0, -5);
    const back = v3(0, 0, 5);
    try std.testing.expectEqual(@as(?u8, 0), e.wardRefusing(there, back, null));
    try std.testing.expectEqual(@as(?u8, 0), e.wardRefusing(back, there, null));
    try std.testing.expectEqual(@as(?u8, null), e.wardRefusing(there, back, 0));
    try std.testing.expectEqual(@as(?u8, 0), e.wardRefusing(there, back, 1)); // a walk at another door is not this one
    try std.testing.expectEqual(@as(?u8, null), e.wardRefusing(v3(6, 0, -5), v3(6, 0, 5), null));
}

test "A SHUT GATE IS A WALL TO HIM TOO, and an open one is not" {
    const e = try envWithFogGate();
    defer std.testing.allocator.destroy(e);
    const R: f32 = 0.42;
    const at = v3(0, 0, 0.25);
    try std.testing.expectEqual(at.z, e.resolveHeroSide(at, R, 0).z);
    e.wardIn[0] = true;
    e.wardShut[0] = true;
    try std.testing.expect(e.resolveHeroSide(at, R, 0).z > at.z);
    e.openWards();
    try std.testing.expectEqual(at.z, e.resolveHeroSide(at, R, 0).z);
    try std.testing.expect(!e.wardClear(0, at, R));
    try std.testing.expect(e.wardClear(0, v3(0, 0, 4), R));
}

fn envWithBreach() !*Env {
    const e = try std.testing.allocator.create(Env);
    blankForTest(e);
    e.props[0] = .{ .kind = .illusory, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.nprops = 1;
    buildSolids(e);
    return e;
}

test "AN ILLUSORY WALL IS A WALL UNTIL IT IS TOUCHED — then a look and a step pass it the same frame while the face thins" {
    const e = try envWithBreach();
    defer std.testing.allocator.destroy(e);
    try std.testing.expectEqual(@as(usize, 1), e.nbreaches);
    const eye = v3(0, 1.3, -9);
    const far = v3(0, 1.3, 9);
    try std.testing.expect(!e.sees(eye, far));
    var face: f32 = 0;
    var front: f32 = 0;
    for (props.partsOf(.illusory)) |p| {
        const lo = @min(p.ax, p.bx);
        const hi = @max(p.ax, p.bx);
        const dx: f32 = if (lo > 0) lo else if (hi < 0) -hi else 0;
        if (dx < p.r) face = @max(face, -@min(p.az, p.bz) + @sqrt(p.r * p.r - dx * dx));
        if (lo - p.r <= 0.7 and hi + p.r >= -0.7) front = @max(front, -@min(p.az, p.bz) + p.r);
    }
    try std.testing.expect(face > 1.0 and front >= face);
    try std.testing.expectEqual(@as(?u8, null), e.breachStruck(v3(-0.6, 1.0, -front - 1.0), v3(0.6, 1.0, -front - 1.0), 0.2, .blade));
    try std.testing.expectEqual(@as(?u8, 0), e.breachStruck(v3(-0.6, 1.0, -face - 0.1), v3(0.6, 1.0, -face - 0.1), 0.2, .blade));
    try std.testing.expectEqual(@as(?u8, null), e.breachTouched(v3(0, 0, -front - 1.0), 0.42, .roll));
    try std.testing.expectEqual(@as(?u8, 0), e.breachTouched(v3(0, 0, -face - 0.2), 0.42, .roll));
    var buf: [8]collision.Solid = undefined;
    try std.testing.expect(e.nearSolids(v3(0, 0, 0), 1.0, &buf).len > 0);

    try std.testing.expect(e.openBreach(0));
    try std.testing.expect(!e.openBreach(0));
    try std.testing.expect(e.sees(eye, far));
    try std.testing.expectEqual(@as(usize, 0), e.nearSolids(v3(0, 0, 0), 1.0, &buf).len);
    try std.testing.expectEqual(@as(?u8, null), e.breachTouched(v3(0, 0, -face - 0.2), 0.42, .roll));
    e.tickBreaches(breachFade(.illusion) * 0.5);
    try std.testing.expect(e.props[0].dissolve > 0.45 and e.props[0].dissolve < 0.55);
    try std.testing.expect(!e.props[0].gone);
    e.tickBreaches(breachFade(.illusion));
    try std.testing.expect(e.props[0].gone);
    e.restoreBreaches();
    try std.testing.expect(!e.sees(eye, far));
    try std.testing.expect(!e.props[0].gone and e.props[0].dissolve == 0);
}

fn envWithBreaches() !*Env {
    const e = try std.testing.allocator.create(Env);
    blankForTest(e);
    e.props[0] = .{ .kind = .illusory, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.props[1] = .{ .kind = .cracked_wall, .pos = v3(30, 0, 0), .yaw = 0, .scale = 1, .op = 1 };
    e.props[2] = .{ .kind = .vines, .pos = v3(60, 0, 0), .yaw = 0, .scale = 1, .op = 2 };
    e.nprops = 3;
    buildSolids(e);
    return e;
}

test "THREE BREACHES, THREE KEYS — steel opens the illusion and the vines, only a BOMB the cracked wall, and nothing opens the wrong one" {
    const e = try envWithBreaches();
    defer std.testing.allocator.destroy(e);
    try std.testing.expectEqual(@as(usize, 3), e.nbreaches);
    try std.testing.expectEqual(props.Breach.cracked, e.breachKind(1));
    try std.testing.expectEqual(props.Breach.vines, e.breachKind(2));
    const wall = v3(30, 0, 0);
    const curtain = v3(60, 0, 0);
    try std.testing.expectEqual(@as(?u8, 1), e.breachTouched(wall, 0.3, .bomb));
    for ([_]Key{ .blade, .roll, .arrow }) |k| try std.testing.expectEqual(@as(?u8, null), e.breachTouched(wall, 0.3, k));
    // The illusion answers a TOUCH, and `opens` is written positively so a fourth key joins nothing by silence.
    try std.testing.expectEqual(@as(?u8, null), e.breachTouched(v3(0, 0, 0), 0.3, .bomb));
    try std.testing.expectEqual(@as(?u8, null), e.breachStruck(v3(60, 1.2, -1), v3(60, 1.2, 1), 0.1, .bomb));
    try std.testing.expectEqual(@as(?u8, null), e.breachStruck(v3(30, 1.2, -1), v3(30, 1.2, 1), 0.1, .blade));
    try std.testing.expectEqual(@as(?u8, 2), e.breachStruck(v3(60, 1.2, -1), v3(60, 1.2, 1), 0.1, .blade));
    for ([_]Key{ .bomb, .roll, .arrow }) |k| try std.testing.expectEqual(@as(?u8, null), e.breachStruck(v3(60, 1.2, -1), v3(60, 1.2, 1), 0.1, k));
    try std.testing.expectEqual(@as(?u8, null), e.breachTouched(curtain, 0.3, .bomb));
    try std.testing.expect(!e.sees(v3(60, 1.3, -6), v3(60, 1.3, 6)));
    try std.testing.expect(e.openBreach(2));
    try std.testing.expect(e.sees(v3(60, 1.3, -6), v3(60, 1.3, 6)));
    try std.testing.expect(!e.sees(v3(30, 1.3, -6), v3(30, 1.3, 6)));
    e.tickBreaches(breachFade(.vines) + 0.01);
    try std.testing.expect(e.props[2].gone and !e.props[1].gone);
    std.debug.print("\n  breaches: illusion fades {d:.2} s, cracked {d:.2}, vines {d:.2}; a cracked wall stands {d:.2} m thick, a curtain {d:.2}\n", .{
        breachFade(.illusion), breachFade(.cracked), breachFade(.vines), props.partsOf(.cracked_wall)[0].r * 2, props.partsOf(.vines)[0].r * 2,
    });
}

fn envWithRamp(rise: f32) !*Env {
    const e = try std.testing.allocator.create(Env);
    blankForTest(e);
    e.heightHalf = wf.DEFAULT_HALF;
    e.heightAny = true;
    const step = e.lattice();
    for (0..wf.HEIGHT_N) |iz| {
        for (0..wf.HEIGHT_N) |ix| {
            const x = -e.heightHalf + @as(f32, @floatFromInt(ix)) * step;
            e.heightField[iz * wf.HEIGHT_N + ix] = wf.heightByte(x * rise);
        }
    }
    return e;
}

test "walkStep: an incline inside the limit is taken, a cliff face is refused" {
    {
        const e = try envWithRamp(0.364);
        defer std.testing.allocator.destroy(e);
        try std.testing.expect(e.walkableAt(0, 0));
        const up = e.walkStep(v3(0, 0, 0), v3(1, 0, 0), 0.1);
        try std.testing.expectApproxEqAbs(@as(f32, 0.1), up.x, 1e-4);
    }
    {
        const e = try envWithRamp(1.0);
        defer std.testing.allocator.destroy(e);
        const up = e.walkStep(v3(0, 0, 0), v3(1, 0, 0), 0.1);
        try std.testing.expectApproxEqAbs(@as(f32, 0), up.x, 1e-4);
    }
    {
        const e = try envWithRamp(0.78);
        defer std.testing.allocator.destroy(e);
        const up = e.walkStep(v3(0, 0, 0), v3(1, 0, 0), 0.1);
        try std.testing.expectApproxEqAbs(@as(f32, 0.1), up.x, 1e-4);
    }
    {
        const e = try envWithRamp(1.73);
        defer std.testing.allocator.destroy(e);
        try std.testing.expect(!e.walkableAt(0, 0));
        const up = e.walkStep(v3(0, 0, 0), v3(1, 0, 0), 0.1);
        try std.testing.expectApproxEqAbs(@as(f32, 0), up.x, 1e-4);
        const down = e.walkStep(v3(0, 0, 0), v3(-1, 0, 0), 0.1);
        try std.testing.expectApproxEqAbs(@as(f32, -0.1), down.x, 1e-4);
        const across = e.walkStep(v3(0, 0, 0), mathx.normV(v3(1, 0, 1)), 0.1);
        try std.testing.expect(@abs(across.z - 0.1) < 0.02);
        try std.testing.expect(across.x < 0.02);
    }
}

test "THE STEP RULE IS FRAME-RATE INDEPENDENT — a wall cannot be ratcheted up 0.4 m at a time" {
    const e = try envWithRamp(1.73); // 60 deg: not walkable at any dt
    defer std.testing.allocator.destroy(e);
    for ([_]f32{ 1.0 / 30.0, 1.0 / 60.0, 1.0 / 144.0, 1.0 / 1000.0 }) |dt| {
        var p = v3(0, 0, 0);
        var i: usize = 0;
        while (i < 200) : (i += 1) p = e.walkStep(p, v3(1, 0, 0), 6.0 * dt);
        try std.testing.expectApproxEqAbs(@as(f32, 0), p.x, 1e-3);
    }
}

test "flyStep: a jump crosses what it is OVER, and a cliff is a wall at any altitude" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.heightHalf = wf.DEFAULT_HALF;
    e.heightAny = true;
    const mid = wf.HEIGHT_N / 2;
    const WALL: f32 = 3.0;
    for (0..wf.HEIGHT_N) |iz| {
        for (0..wf.HEIGHT_N) |ix| {
            e.heightField[iz * wf.HEIGHT_N + ix] = wf.heightByte(if (ix >= mid) WALL else 0.0);
        }
    }
    const at = v3(-1.0, 0, 0);
    const east = v3(1, 0, 0);
    const foot = e.groundAt(at.x, at.z);
    try std.testing.expectApproxEqAbs(at.x, e.flyStep(at, east, 2.0, foot).x, 1e-4);
    try std.testing.expectApproxEqAbs(at.x, e.flyStep(at, east, 2.0, foot + 1.0).x, 1e-4);
    try std.testing.expect(e.flyStep(at, east, 2.0, foot + WALL).x > at.x);
    const slid = e.flyStep(at, mathx.normV(v3(1, 0, 1)), 2.0, foot);
    try std.testing.expectApproxEqAbs(at.x, slid.x, 1e-4);
    try std.testing.expect(slid.z > at.z + 1.5);
    const low = try envWithRamp(0.30);
    defer std.testing.allocator.destroy(low);
    const g0 = low.groundAt(0, 0);
    try std.testing.expect(low.flyStep(v3(0, 0, 0), east, 0.5, g0).x > 0.4);
}

fn envOfMap(m: *const wf.Map) !*Env {
    const e = try std.testing.allocator.create(Env);
    blankForTest(e);
    e.adoptHeight(m);
    e.adoptCave(m);
    return e;
}

test "A JUMP IN A CHAMBER TRAVELS, AND A FLAT MAP'S CHAMBER HAS WALLS — both are asked of the level he is on, not of the land" {
    const alloc = std.testing.allocator;
    const east = v3(1, 0, 0);
    {
        const m = try alloc.create(wf.Map);
        defer alloc.destroy(m);
        m.* = .{};
        m.blank("hill chamber");
        var span: [4]usize = undefined;
        _ = m.sculpt(0, 0, 40, .raise, 8, &span);
        _ = caves.carve(caves.gridsOf(m), .{ .px = 0, .pz = 0, .r = 6, .floor = -2, .roof = 1 }, &span);
        const e = try envOfMap(m);
        defer alloc.destroy(e);
        const floor = e.standAt(0, 0, -2);
        const flown = e.flyStep(v3(0, floor, 0), east, 0.5, floor + 1.0);
        try std.testing.expectApproxEqAbs(@as(f32, 0.5), flown.x, 1e-4);
    }
    {
        const m = try alloc.create(wf.Map);
        defer alloc.destroy(m);
        m.* = .{};
        m.blank("flat chamber");
        var span: [4]usize = undefined;
        _ = caves.carve(caves.gridsOf(m), .{ .px = 0, .pz = 0, .r = 6, .floor = -4, .roof = -1 }, &span);
        const e = try envOfMap(m);
        defer alloc.destroy(e);
        try std.testing.expect(!e.heightAny and e.tiled());
        var p = v3(0, e.standAt(0, 0, -4), 0);
        for (0..60) |_| {
            p = e.walkStep(p, east, 0.25);
            p.y = e.standAt(p.x, p.z, p.y);
        }
        try std.testing.expect(p.x < 7.0);
        try std.testing.expect(e.underground(p.x, p.z, p.y));
    }
}

test "THE AIR IN A CHAMBER IS DRY UNDER A DEEP POOL — it neither walls the floor off nor soaks the man on it" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(wf.Map);
    defer alloc.destroy(m);
    m.* = .{};
    m.blank("pond chamber");
    var span: [4]usize = undefined;
    _ = m.sculpt(0, 0, 40, .raise, 8, &span);
    _ = caves.carve(caves.gridsOf(m), .{ .px = 0, .pz = 0, .r = 6, .floor = -2, .roof = 1 }, &span);
    const e = try envOfMap(m);
    defer alloc.destroy(e);
    e.waterAny = true;
    e.waterHalf = m.half;
    const cell = 2 * m.half / @as(f32, @floatFromInt(wf.WATER_N));
    for (0..wf.WATER_N) |iz| {
        for (0..wf.WATER_N) |ix| {
            const cx = -m.half + (@as(f32, @floatFromInt(ix)) + 0.5) * cell;
            e.waterField[iz * wf.WATER_N + ix] = if (cx > 0) 255 else 0;
        }
    }
    @memset(&e.waterBaseField, wf.heightByte(e.groundAt(0, 0) + WADE_MAX + 1.0));
    try std.testing.expect(e.wadeDepth(-4, 0) == 0 and e.wadeDepth(3, 0) > WADE_MAX);
    const roof = e.caveRoofAt(3, 0);
    try std.testing.expectEqual(roof, e.ceilingAt(3, 0, -2).?);
    try std.testing.expect(!e.underground(3, 0, roof));
    try std.testing.expectEqual(@as(f32, 0), e.wadeDepthUnder(3, 0, -2));
    try std.testing.expectEqual(e.wadeDepth(3, 0), e.wadeDepthUnder(3, 0, roof));
    var p = v3(-4, e.standAt(-4, 0, -2), 0);
    for (0..40) |_| {
        p = e.walkStep(p, v3(1, 0, 0), 0.2);
        p.y = e.standAt(p.x, p.z, p.y);
    }
    try std.testing.expect(p.x > 3.5);
    try std.testing.expect(e.liquidUnder(p) == null);
    try std.testing.expect(e.liquidUnder(v3(3, e.groundAt(3, 0), 0)) != null);
    try std.testing.expect(e.liquidUnder(v3(3, e.waterLevelAt(3, 0) + 0.5, 0)) == null);
}

test "A FLAG STROKE RE-BAKES THE COAST — the bake steps at a flagged cell, and no height moved" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(wf.Map);
    defer alloc.destroy(m);
    m.* = .{};
    m.blank("stair coast");
    _ = m.paintWater(0, 0, 6, true, null, .water);
    const e = try alloc.create(Env);
    defer alloc.destroy(e);
    blankForTest(e);
    e.uploadWater(m);
    const was = waterBuilds;
    e.uploadWater(m);
    try std.testing.expectEqual(was, waterBuilds);
    m.cliff[(wf.HEIGHT_N / 2) * wf.HEIGHT_N + wf.HEIGHT_N / 2] = wf.CLIFF_STAIR;
    e.uploadWater(m);
    try std.testing.expectEqual(was + 1, waterBuilds);
}

test "THE TILES KNOW WHAT THEY WERE BUILT AGAINST — a ladder moved or a pool painted is a change, a tree placed is not" {
    const alloc = std.testing.allocator;
    const e = try alloc.create(Env);
    defer alloc.destroy(e);
    blankForTest(e);
    e.props[0] = .{ .kind = .ladder, .pos = v3(4, 0, 2), .yaw = 90, .scale = 1 };
    e.props[1] = .{ .kind = .pillar, .pos = v3(9, 0, 9), .yaw = 0, .scale = 1 };
    e.nprops = 2;
    e.faceSkip[0] = 0;
    e.nfaceSkip = 1;
    e.keepTileInputs();
    try std.testing.expectEqual(e.faceSig, e.faceSignature());
    try std.testing.expect(e.wetBox() == null);
    e.props[1].pos.x += 3;
    try std.testing.expectEqual(e.faceSig, e.faceSignature());
    e.props[0].pos.x += 0.5;
    try std.testing.expect(e.faceSignature() != e.faceSig);

    const N = wf.WATER_N;
    e.waterField[(N / 2) * N + N / 2 + 7] = 255;
    const box = e.wetBox().?;
    try std.testing.expectEqual([4]usize{ N / 2 + 7, N / 2, N / 2 + 7, N / 2 }, box);
}

test "A JUMP CLEARS A LOW COLLIDER AND A WALL IS STILL A WALL — the push-out reads `Solid.h`" {
    const HR = HERO_R_PIN;
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);

    e.props[0] = .{ .kind = .log, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.nprops = 1;
    buildSolids(e);
    const logTop = props.info(.log).parts[0].h;
    const at = v3(0, 0, 0.2);
    try std.testing.expect(e.resolveActor(at, HR, 0).z > 0.5);
    try std.testing.expectEqual(at.z, e.resolveActor(at, HR, logTop).z);
    try std.testing.expectEqual(at.z, e.resolveActor(at, HR, 0.9).z);
    try std.testing.expect(e.resolveActor(at, HR, logTop - 0.05).z > 0.5);

    e.props[0] = .{ .kind = .wall, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    buildSolids(e);
    try std.testing.expect(props.info(.wall).parts[0].h > 3.0 * logTop);
    try std.testing.expect(e.resolveActor(at, HR, 0.9).z > 0.5);

    e.props[0] = .{ .kind = .log, .pos = v3(0, 2.0, 0), .yaw = 0, .scale = 1, .op = 0 };
    buildSolids(e);
    try std.testing.expect(e.resolveActor(at, HR, 0.9).z > 0.5);
}

test "a SLIGHT STEP is always taken, however steep the face carrying it" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.heightHalf = wf.DEFAULT_HALF;
    e.heightAny = true;
    const mid = wf.HEIGHT_N / 2;
    const LEDGE: f32 = 0.5;
    for (0..wf.HEIGHT_N) |iz| {
        for (0..wf.HEIGHT_N) |ix| {
            e.heightField[iz * wf.HEIGHT_N + ix] = wf.heightByte(if (ix >= mid) LEDGE else 0.0);
        }
    }
    const step = e.lattice();
    const x0 = -e.heightHalf + @as(f32, @floatFromInt(mid)) * step - step * 1.5;
    var p = v3(x0, 0, 0);
    var i: usize = 0;
    while (i < 120) : (i += 1) p = e.walkStep(p, v3(1, 0, 0), 6.0 / 60.0);
    try std.testing.expect(p.x > x0 + 4.0);
    try std.testing.expectApproxEqAbs(LEDGE, e.groundAt(p.x, p.z) - GROUND_Y, 1e-3);
    try std.testing.expect(LEDGE <= STEP_UP);

    for (0..wf.HEIGHT_N) |iz| {
        for (0..wf.HEIGHT_N) |ix| {
            e.heightField[iz * wf.HEIGHT_N + ix] = wf.heightByte(if (ix >= mid) 6.0 else 0.0);
        }
    }
    var q = v3(x0, 0, 0);
    i = 0;
    while (i < 120) : (i += 1) q = e.walkStep(q, v3(1, 0, 0), 6.0 / 60.0);
    try std.testing.expect(e.groundAt(q.x, q.z) - GROUND_Y < 0.01);
}

fn envWithBeach(fall: f32) !*Env {
    const e = try envWithRamp(-fall);
    e.waterAny = true;
    e.waterHalf = wf.DEFAULT_HALF;
    @memset(&e.waterField, 255);
    return e;
}

test "DEEP WATER IS A WALL — waist-deep is waded, over the waist is refused, and wading OUT never is" {
    const e = try envWithBeach(0.25); // 14 deg of shelf: walkable, so only the water can refuse anything
    defer std.testing.allocator.destroy(e);
    try std.testing.expect(e.walkableAt(4, 0));

    var p = v3(-2.0, 0, 0);
    var i: usize = 0;
    while (i < 600) : (i += 1) p = e.walkStep(p, v3(1, 0, 0), 6.0 / 60.0);
    try std.testing.expect(e.wadeDepth(p.x, p.z) <= WADE_MAX);
    try std.testing.expect(p.x > 2.0);

    e.waterAny = false;
    var q = v3(-2.0, 0, 0);
    i = 0;
    while (i < 600) : (i += 1) q = e.walkStep(q, v3(1, 0, 0), 6.0 / 60.0);
    try std.testing.expect(q.x > p.x + 10.0);

    e.waterAny = true;
    var r = v3(20.0, 0, 0);
    try std.testing.expect(e.wadeDepth(r.x, r.z) > WADE_MAX);
    i = 0;
    while (i < 600) : (i += 1) r = e.walkStep(r, v3(-1, 0, 0), 6.0 / 60.0);
    try std.testing.expect(e.wadeDepth(r.x, r.z) <= WADE_MAX);
}

test "A SHALLOWER WATERLINE STOPS A THING SOONER — one gate, a limit per body" {
    const e = try envWithBeach(0.25);
    defer std.testing.allocator.destroy(e);

    const KNEE: f32 = 0.55;
    var shallow = v3(-2.0, 0, 0);
    var deep = v3(-2.0, 0, 0);
    var i: usize = 0;
    while (i < 600) : (i += 1) {
        shallow = e.walkStepPast(shallow, v3(1, 0, 0), 6.0 / 60.0, KNEE);
        deep = e.walkStepPast(deep, v3(1, 0, 0), 6.0 / 60.0, std.math.floatMax(f32));
    }
    try std.testing.expect(e.wadeDepth(shallow.x, shallow.z) <= KNEE);
    try std.testing.expect(deep.x > shallow.x + 2.0);
    std.debug.print("\n  wade: a knee-deep walker stops at {d:.2} m of water, a waterfaring one crosses to {d:.1} m in\n", .{
        e.wadeDepth(shallow.x, shallow.z),
        deep.x,
    });
}

test "DEEP WATER READS DEEP — the sheet is darkened by the DIG, not by the shore alone" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Tarn");
    try std.testing.expect(m.paintWater(0, 0, 60, true, .natural, .water));

    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.uploadWater(m);
    const RIM = v3(56, 0, 0);
    const flat = e.paintedDepth(RIM.x, RIM.z);
    try std.testing.expect(flat > 0 and flat < 0.6);

    var span: [4]usize = undefined;
    try std.testing.expect(m.sculpt(RIM.x, RIM.z, 10, .lower, 3.0, &span));
    e.uploadWater(m);
    try std.testing.expect(e.paintedDepth(RIM.x, RIM.z) > flat + 0.2);

    try std.testing.expectApproxEqAbs(@as(f32, 1), digTone(WADE_MAX), 1e-6);
    try std.testing.expect(digTone(WADE_MAX * 0.5) < 1.0);
    try std.testing.expectApproxEqAbs(@as(f32, 1), digTone(WADE_MAX * 4.0), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0), digTone(-1.0), 1e-6);
}

test "the wade cap is the CHEST" {
    try std.testing.expect(WADE_MAX > 1.3 and WADE_MAX < 1.45); // the thorax on the 1.8 m rig is 1.368
    try std.testing.expect(WADE_MAX > STEP_UP);
}

test "env's ground agrees with the MAP's to the millimetre" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Agree");
    var span: [4]usize = undefined;
    _ = m.sculpt(-30, 40, 26, .raise, 7.5, &span);
    _ = m.sculpt(20, -20, 14, .lower, 3.0, &span);

    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.adoptHeight(m);
    for ([_][2]f32{ .{ -30, 40 }, .{ 20, -20 }, .{ 0, 0 }, .{ -117.3, 88.6 }, .{ 279, -279 } }) |p| {
        try std.testing.expectApproxEqAbs(m.heightAt(p[0], p[1]) + GROUND_Y, e.groundAt(p[0], p[1]), 1e-5);
    }
    e.heightAny = false;
    try std.testing.expectApproxEqAbs(GROUND_Y, e.groundAt(-30, 40), 1e-6);
}

test "rayGround finds the surface of a hill, not the plane under it" {
    const e = try envWithRamp(0.5); // a steady 26 deg slope rising with x
    defer std.testing.allocator.destroy(e);
    const hit = e.rayGround(v3(40, 200, 0), v3(0, -1, 0)) orelse return error.NoHit;
    try std.testing.expectApproxEqAbs(@as(f32, 40), hit.x, 0.05);
    try std.testing.expectApproxEqAbs(@as(f32, 20) + GROUND_Y, hit.y, wf.HEIGHT_STEP * 0.5);
    const flatT = (GROUND_Y - 60.0) / -0.5;
    const oblique = e.rayGround(v3(-60, 60, 0), mathx.normV(v3(1, -0.5, 0))) orelse return error.NoHit;
    try std.testing.expect(oblique.x < -60 + flatT * 0.9);
    try std.testing.expectApproxEqAbs(e.groundAt(oblique.x, oblique.z), oblique.y, 0.05);
    try std.testing.expect(e.rayGround(v3(0, 10, 0), mathx.normV(v3(0, 1, 0))) == null);
}

test "A RAY THAT LEAVES THE WORLD STOPS THERE — the march is not walked out into the void" {
    const e = try envWithRamp(0.5);
    defer std.testing.allocator.destroy(e);
    const out = groundOut(mathx.maxF(e.mapHalf, e.heightHalf));
    try std.testing.expect(e.rayGround(v3(out + 50, 100, 0), mathx.normV(v3(1, -1, 0))) == null);
    try std.testing.expect(e.rayGround(v3(0, 100, out + 50), mathx.normV(v3(0, -1, 1))) == null);
    const back = e.rayGround(v3(out + 50, 600, 0), mathx.normV(v3(-1, -1, 0))) orelse return error.NoHit;
    try std.testing.expect(@abs(back.x) <= out);
    try std.testing.expectApproxEqAbs(e.groundAt(back.x, back.z), back.y, 0.05);
    // A SHALLOW RAY FROM OUTSIDE MAY NOT LAND IN THE VOID: `sampleHeight` clamps to the rim out there, so a march starting at the
    // origin rather than at the slab's ENTRY crossed the clamped height and reported that point. +x is the high side.
    for ([_]f32{ 0.004, 0.02, 0.08 }) |slope| {
        const shallow = e.rayGround(v3(out + 300, e.groundAt(out, 0) + 4, 0), mathx.normV(v3(-1, -slope, 0))) orelse continue;
        try std.testing.expect(@abs(shallow.x) <= out and @abs(shallow.z) <= out);
    }
    std.debug.print("\n  ray bound: ground reaches {d:.0} m, so a ray runs from where it enters that to where it leaves, not the {d:.0} m cap\n", .{ out, 4.0 * GROUND_HALF });
}

test "the cover field actually varies — real clearings and real thickets" {
    var lo: f32 = 9;
    var hi: f32 = -9;
    var sum: f32 = 0;
    var n: f32 = 0;
    var x: f32 = -wf.DEFAULT_HALF;
    while (x <= wf.DEFAULT_HALF) : (x += 3) {
        var z: f32 = -wf.DEFAULT_HALF;
        while (z <= wf.DEFAULT_HALF) : (z += 3) {
            const f = coverField(x, z);
            lo = @min(lo, f);
            hi = @max(hi, f);
            sum += f;
            n += 1;
        }
    }
    try std.testing.expect(lo <= 0.02);
    try std.testing.expect(hi >= 1.15);
    const mean = sum / n;
    try std.testing.expect(mean > 0.45 and mean < 0.80);
}

test "the SHIPPED map parses, and its zones cover every reachable position" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    try wf.loadForTest(wf.START_MAP, m, &line);
    try std.testing.expect(m.nops > 0);
    try std.testing.expect(m.half > 0);
}

test "every generator op in the shipped map has its own seed" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    try wf.loadForTest(wf.START_MAP, m, &line);
    for (m.slice(), 0..) |o, i| {
        if (o.op == .at) continue;
        try std.testing.expect(o.seed != 0);
        for (m.slice()[0..i]) |prev| {
            if (prev.op != .at) try std.testing.expect(prev.seed != o.seed);
        }
    }
}

test "unchanged terrain reuses shelter only after a complete refresh" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD);
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    _ = e.refreshFields(m);
    try std.testing.expect(e.shelterReady);
    var span: [4]usize = undefined;
    _ = caves.carve(caves.gridsOf(m), .{ .px = 0, .pz = 0, .r = 6, .floor = -6, .roof = -3 }, &span);
    e.adoptCaveSpan(m, .{ 0, 0, 1, 1 });
    try std.testing.expect(!e.shelterReady);
    const mid = wf.CAVE_CELLS / 2;
    try std.testing.expectEqual(@as(u8, 0), e.caveShelterSrc[mid]);
    try std.testing.expect(!e.refreshFields(m));
    try std.testing.expect(e.shelterReady and e.caveShelterSrc[mid] > 0);
    try std.testing.expect(!e.refreshFields(m));
    m.height[wf.HEIGHT_CELLS / 2] = wf.HEIGHT_ZERO + 1;
    try std.testing.expect(e.refreshFields(m));
    try std.testing.expect(e.shelterReady);
}

test "A PROP PLACED CANNOT MOVE THE GROUND — an unchanged height field is not rebuilt" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++ "at: pillar 0 0 0 1\n");
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.heightHalf = 0; // `build`'s job, and this Env never had one

    const first = terrainBuildCount();
    e.uploadHeight(m);
    try std.testing.expectEqual(first + 1, terrainBuildCount());

    e.uploadHeight(m);
    e.uploadHeight(m);
    try std.testing.expectEqual(first + 1, terrainBuildCount());

    m.half += 1;
    e.uploadHeight(m);
    try std.testing.expectEqual(first + 2, terrainBuildCount());

    m.height[wf.HEIGHT_CELLS / 2] = wf.HEIGHT_ZERO + 1;
    try std.testing.expect(m.anyHeight());
}

test "PAINTING NO SOIL UPLOADS NO SOIL — the third field skips on an unchanged compare like its two siblings" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++ "at: pillar 0 0 0 1\n");
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);

    const first = soilBuildCount();
    e.uploadSoil(m);
    e.uploadSoil(m);
    e.uploadSoil(m);
    try std.testing.expectEqual(first + 1, soilBuildCount());

    m.soil[wf.SOIL_CELLS / 2] = 1;
    e.uploadSoil(m);
    try std.testing.expectEqual(first + 2, soilBuildCount());

    m.soilCov[wf.SOIL_CELLS / 2] = 3;
    e.uploadSoil(m);
    try std.testing.expectEqual(first + 3, soilBuildCount());

    m.soilEdge[wf.SOIL_CELLS / 2] = 2;
    e.uploadSoil(m);
    try std.testing.expectEqual(first + 4, soilBuildCount());

    m.half += 1;
    e.uploadSoil(m);
    try std.testing.expectEqual(first + 5, soilBuildCount());
}

test "THE COAST IS DERIVED ONLY WHEN SOMETHING IT READS MOVED — the DIG is one of them" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++ "at: pillar 0 0 0 1\n");
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);

    const first = waterBuildCount();
    e.uploadWater(m);
    e.uploadWater(m);
    e.uploadWater(m);
    try std.testing.expectEqual(first + 1, waterBuildCount());

    m.water[wf.WATER_CELLS / 2] = 1;
    e.uploadWater(m);
    try std.testing.expectEqual(first + 2, waterBuildCount());

    e.sculptHeight(m, wf.EMPTY_SPAN);
    m.height[wf.HEIGHT_CELLS / 2] = wf.HEIGHT_ZERO - 4;
    e.uploadWater(m);
    try std.testing.expectEqual(first + 3, waterBuildCount());
}

test "A SLAB'S FLOOR IS THE WHOLE SQUARE — its corners, turned, and the seam between two laid side by side" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++
        "at: ceilingslab 0 0 0 1\nat: ceilingslab 6 0 0 1\nat: ceilingslab 0 30 45 1\n");
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.materialize(m);
    const top = propmason.SLAB_T;
    const c = propmason.SLAB * 0.5 - 0.2;
    for ([_][2]f32{ .{ c, c }, .{ -c, c }, .{ -c, -c }, .{ c, -c } }) |p| {
        try std.testing.expectEqual(@as(?f32, top), e.deckAt(p[0], p[1], top));
    }
    try std.testing.expectEqual(@as(?f32, top), e.deckAt(3.0, 2.0, top));
    try std.testing.expectEqual(@as(?f32, null), e.deckAt(-propmason.SLAB * 0.5 - 0.3, 0, top));
    try std.testing.expectEqual(@as(?f32, top), e.deckAt(0, 30 + 4.0, top));
    try std.testing.expectEqual(@as(?f32, null), e.deckAt(2.9, 30 + 2.9, top));
}

test "A FLOOR IS A FLOOR AND ITS HATCH IS A HOLE, and neither is anything to a body on the ground" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++ "at: watchtower 0 0 0 1\n");
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.materialize(m);
    const mid = propbuild.WATCH_DECK_TOP;
    const roof = propbuild.WATCH_ROOF_TOP;
    const hz = propbuild.WATCH_HATCH_Z;

    try std.testing.expectEqual(@as(?f32, null), e.deckAt(0, 0, 0));
    try std.testing.expectEqual(@as(?f32, mid), e.deckAt(0, 0, mid));
    try std.testing.expectEqual(@as(?f32, null), e.deckAt(0, hz, mid));
    for (propbuild.WATCH_STOREYS, 0..) |st, i| {
        const y = st.top();
        try std.testing.expectEqual(@as(?f32, y), e.deckAt(0, 0, y));
        const under: ?f32 = if (i == 0) null else propbuild.WATCH_STOREYS[i - 1].top();
        try std.testing.expectEqual(under, e.deckAt(st.hx, st.hz, y));
    }
    try std.testing.expectApproxEqAbs(roof, e.standAt(0, 0, roof), 1e-4);
    try std.testing.expectApproxEqAbs(e.groundAt(0, hz), e.standAt(0, hz, mid), 1e-4);
    const under = propbuild.WATCH_STOREYS[propbuild.WATCH_STOREYS.len - 2].top();
    try std.testing.expectApproxEqAbs(roof, e.standAt(0, 0, roof + 0.5), 1e-4);
    try std.testing.expectApproxEqAbs(under, e.standAt(0, 0, under + STEP_UP * 0.5), 1e-4);
    try std.testing.expectApproxEqAbs(e.groundAt(0, 0), e.standAt(0, 0, mid - 1.0), 1e-4);
    std.debug.print("\n  watchtower: {d} storeys, first at {d:.2} m and the roof at {d:.2} m, shaft clear to {d:.2} m of the axis\n", .{
        propbuild.WATCH_STOREYS.len, mid, roof, props.TOWER_CLEAR,
    });
}

test "A RUN IS WHOLE SECTIONS, AND THE FILE MAY NOT SHOW A HEIGHT THE WORLD ROUNDS OFF" {
    const seg = props.info(.ladder).stack;
    try std.testing.expect(seg > 0);
    for (props.INFO) |row| {
        if (row.stack > 0) try std.testing.expect(row.kind == .ladder or row.kind == .stairflight or row.kind == .palacestair);
        if (row.flight != null) try std.testing.expect(row.stack > 0);
    }
    try std.testing.expectApproxEqAbs(seg * 8, snapRise(.ladder, 1, 7.15), 1e-4);
    try std.testing.expectApproxEqAbs(seg * 8, snapRise(.ladder, 1, 7.20), 1e-4);
    try std.testing.expectApproxEqAbs(seg * 2 * 4, snapRise(.ladder, 2, 7.20), 1e-4);
    try std.testing.expectEqual(@as(f32, 0), snapRise(.ladder, 1, 0));
    try std.testing.expectEqual(@as(f32, 0), snapRise(.pillar, 1, 7.2));
    std.debug.print("  ladder: section {d:.2} m, exit band {d:.2} proud + {d:.2} short = {d:.2} m — every lip is reachable\n", .{
        seg, LADDER_PROUD, STEP_UP, LADDER_PROUD + STEP_UP,
    });
}

test "A LADDER IS FOUND BY ITS CLIMBING LINE, from the foot of the run and from the head of it" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++ "at: ladder 4 0 270 1 rise=7.2\n");
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.materialize(m);
    const r = e.ladderNear(v3(3.7, 0, 0), 0, 1.5) orelse return error.TestUnexpectedResult;
    try std.testing.expectApproxEqAbs(@as(f32, 7.2), r.run, 1e-4);
    try std.testing.expectApproxEqAbs(4.0 - props.LADDER_STANDOFF, r.axis.x, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 0), r.axis.z, 1e-3);
    try std.testing.expect(e.ladderNear(v3(3.7, 0, 0), 7.2, 1.5) != null);
    try std.testing.expectEqual(@as(?Rung, null), e.ladderNear(v3(-4, 0, 0), 0, 1.5));
    try std.testing.expectEqual(@as(?Rung, null), e.ladderNear(v3(3.7, 0, 0), 7.2 + LADDER_GRAB + 0.1, 1.5));
}

fn triHit(p: [3][2]f32, x: f32, z: f32) bool {
    var pos = false;
    var neg = false;
    for (0..3) |i| {
        const a = p[i];
        const b = p[(i + 1) % 3];
        const s = (b[0] - a[0]) * (z - a[1]) - (b[1] - a[1]) * (x - a[0]);
        if (s > 1e-7) pos = true;
        if (s < -1e-7) neg = true;
    }
    return !(pos and neg);
}

fn triY(p: [3][2]f32, y: [3]f32, u: f32, v: f32) f32 {
    const det = (p[1][0] - p[0][0]) * (p[2][1] - p[0][1]) - (p[2][0] - p[0][0]) * (p[1][1] - p[0][1]);
    const l1 = ((p[1][0] - p[0][0]) * (v - p[0][1]) - (p[1][1] - p[0][1]) * (u - p[0][0])) / det;
    const l2 = ((u - p[0][0]) * (p[2][1] - p[0][1]) - (v - p[0][1]) * (p[2][0] - p[0][0])) / det;
    return y[0] * (1 - l1 - l2) + y[1] * l2 + y[2] * l1;
}

test "THE FLOOR DRAWN IS THE FLOOR WALKED — a cliff cell's floors against `wf.sampleHeight`'s own step" {
    const cases = [_]struct { name: []const u8, h: [4]f32, hi: [4]f32, lo: [4]f32, wall: f32 }{
        .{ .name = "straight", .h = .{ 0, 0, 4, 4 }, .hi = .{ 4, 4, 4, 4 }, .lo = .{ 0, 0, 0, 0 }, .wall = 4.0 },
        .{ .name = "diagonal", .h = .{ 0, 0, 4, 0 }, .hi = .{ 4, 4, 4, 4 }, .lo = .{ 0, 0, 0, 0 }, .wall = 2.8284 },
        .{ .name = "notch   ", .h = .{ 0, 4, 4, 4 }, .hi = .{ 4, 4, 4, 4 }, .lo = .{ 0, 0, 0, 0 }, .wall = 2.8284 },
        .{ .name = "saddle  ", .h = .{ 4, 0, 4, 0 }, .hi = .{ 4, 4, 4, 4 }, .lo = .{ 0, 0, 0, 0 }, .wall = 5.6569 },
        .{ .name = "sloped  ", .h = .{ 0, 0.5, 4.5, 4 }, .hi = .{ 4, 4.5, 4.5, 4 }, .lo = .{ 0, 0.5, 0.5, 0 }, .wall = 4.0 },
        .{ .name = "tilted  ", .h = .{ 0, 0, 5, 4 }, .hi = .{ 4.5, 4.5, 5, 4 }, .lo = .{ 0, 0, 0, 0 }, .wall = 4.5 },
    };
    for (cases) |c| {
        const t = wf.cliffTiers(c.h[0], c.h[3], c.h[1], c.h[2]);
        const cut = wf.cliffCut(c.h, t);
        const lv = wf.CliffLevels{ .hi = c.hi, .lo = c.lo };
        var b = gfx.Builder.init();
        defer b.deinit();
        var fb = gfx.Builder.init();
        defer fb.deinit();
        cliffCell(&b, .{ .b = &fb, .sb = null, .env = null }, .{ 0, 0 }, .{ 1, 1 }, c.h, cut, lv, .{ null, null, null, null }, .{ false, false, false, false });

        const ntri = b.pos.items.len / 9;
        var flat: f32 = 0;
        for (0..ntri) |i| {
            const o = i * 9;
            const up = b.nrm.items[i * 9 + 1] > 0.5;
            const p = [3][2]f32{
                .{ b.pos.items[o], b.pos.items[o + 2] },
                .{ b.pos.items[o + 3], b.pos.items[o + 5] },
                .{ b.pos.items[o + 6], b.pos.items[o + 8] },
            };
            const area = @abs((p[1][0] - p[0][0]) * (p[2][1] - p[0][1]) - (p[2][0] - p[0][0]) * (p[1][1] - p[0][1])) * 0.5;
            if (up) {
                flat += area;
                for (0..3) |k| {
                    const y = b.pos.items[o + k * 3 + 1];
                    const onHi = @abs(y - wf.ringLerp(c.hi, p[k][0], p[k][1])) < 1e-4;
                    const onLo = @abs(y - wf.ringLerp(c.lo, p[k][0], p[k][1])) < 1e-4;
                    try std.testing.expect(onHi or onLo);
                }
            } else {
                try std.testing.expect(@abs(b.nrm.items[o + 1]) < 0.01);
            }
        }
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), flat, 1e-4);
        try std.testing.expect(fb.pos.items.len / 9 >= 2 * 2 * 2);
        var faceArea: f32 = 0;
        for (0..fb.pos.items.len / 9) |i| {
            const o = i * 9;
            const ux = fb.pos.items[o + 3] - fb.pos.items[o];
            const uy = fb.pos.items[o + 4] - fb.pos.items[o + 1];
            const uz = fb.pos.items[o + 5] - fb.pos.items[o + 2];
            const vx = fb.pos.items[o + 6] - fb.pos.items[o];
            const vy = fb.pos.items[o + 7] - fb.pos.items[o + 1];
            const vz = fb.pos.items[o + 8] - fb.pos.items[o + 2];
            const cx = uy * vz - uz * vy;
            const cy = uz * vx - ux * vz;
            const cz = ux * vy - uy * vx;
            faceArea += 0.5 * @sqrt(cx * cx + cy * cy + cz * cz);
        }
        std.debug.print("  cliff cell {s}: face {d:.3} m2 against the cut's own {d:.3}\n", .{ c.name, faceArea, c.wall });
        try std.testing.expectApproxEqRel(c.wall, faceArea, 0.01);

        const twist = @max(
            @abs(c.hi[0] - c.hi[1] + c.hi[2] - c.hi[3]),
            @abs(c.lo[0] - c.lo[1] + c.lo[2] - c.lo[3]),
        );
        const slack = twist * 0.25 + 1e-3;
        const NS = 200;
        var off: usize = 0;
        var total: usize = 0;
        var worst: f32 = 0;
        for (0..NS) |iz| {
            const v = (@as(f32, @floatFromInt(iz)) + 0.5) / NS;
            for (0..NS) |ix| {
                const u = (@as(f32, @floatFromInt(ix)) + 0.5) / NS;
                const want = wf.ringLerp(if (wf.cliffHigh(cut, u, v)) c.hi else c.lo, u, v);
                var drawn: ?f32 = null;
                for (0..ntri) |i| {
                    const o = i * 9;
                    if (b.nrm.items[o + 1] <= 0.5) continue;
                    const p = [3][2]f32{
                        .{ b.pos.items[o], b.pos.items[o + 2] },
                        .{ b.pos.items[o + 3], b.pos.items[o + 5] },
                        .{ b.pos.items[o + 6], b.pos.items[o + 8] },
                    };
                    if (!triHit(p, u, v)) continue;
                    drawn = triY(p, .{ b.pos.items[o + 1], b.pos.items[o + 4], b.pos.items[o + 7] }, u, v);
                    break;
                }
                total += 1;
                if (drawn == null or @abs(drawn.? - want) > slack) off += 1;
                if (drawn) |d| worst = @max(worst, @abs(d - want));
            }
        }
        const pct = 100.0 * @as(f32, @floatFromInt(off)) / @as(f32, @floatFromInt(total));
        std.debug.print("  cliff cell {s}: {d} tris, {d:.2}% of the floor drawn at the other side, worst {d:.3} m off the walked (twist {d:.2})\n", .{ c.name, ntri, pct, worst, twist });
        try std.testing.expect(pct < 1.0);
    }
}

fn envWithSculptedLip(drop: f32, lipRow: usize, bandCells: usize) !*Env {
    const e = try std.testing.allocator.create(Env);
    blankForTest(e);
    e.heightHalf = wf.DEFAULT_HALF;
    e.heightAny = true;
    for (0..wf.HEIGHT_N) |iz| {
        for (0..wf.HEIGHT_N) |ix| {
            const wobble = wf.HEIGHT_STEP * (@as(f32, @floatFromInt((ix * 7 + iz * 13) % 3)) - 1.0);
            const base: f32 = if (iz < lipRow) 0 else -drop;
            e.heightField[iz * wf.HEIGHT_N + ix] = wf.heightByte(base + wobble);
            if (iz + bandCells >= lipRow and iz < lipRow + bandCells and iz + 1 < wf.HEIGHT_N and ix + 1 < wf.HEIGHT_N) {
                e.cliffField[iz * wf.HEIGHT_N + ix] = wf.CLIFF_FACE;
            }
        }
    }
    return e;
}

test "PAINT ON SCULPTED GROUND — no step but the cut itself, and nothing gets up it or through it" {
    const DROP: f32 = 12.0;
    const LIP: usize = 100;
    const e = try envWithSculptedLip(DROP, LIP, 4);
    defer std.testing.allocator.destroy(e);
    const step = e.lattice();
    const lipZ = -e.heightHalf + @as(f32, @floatFromInt(LIP)) * step;

    const fine: f32 = 0.01;
    for ([_]f32{ lipZ - 2.5 * step, lipZ + 2.5 * step }) |z| {
        var prev = e.groundAt(-50, z);
        var worst: f32 = 0;
        var steps: usize = 0;
        var x: f32 = -50;
        while (x <= 50) : (x += fine) {
            const cur = e.groundAt(x, z);
            const d = @abs(cur - prev);
            worst = @max(worst, d);
            if (d > 0.05) steps += 1;
            prev = cur;
        }
        std.debug.print("  sculpted lip, 100 m along at z {d:.1}: {d} steps over 5 cm, worst {d:.4} m a centimetre\n", .{ z, steps, worst });
        try std.testing.expectEqual(@as(usize, 0), steps);
    }
    {
        var prev = e.groundAt(3.3, lipZ - 12);
        var over: usize = 0;
        var biggest: f32 = 0;
        var z: f32 = lipZ - 12;
        while (z <= lipZ + 12) : (z += fine) {
            const cur = e.groundAt(3.3, z);
            const d = prev - cur;
            if (d > STEP_UP) over += 1;
            biggest = @max(biggest, d);
            prev = cur;
        }
        std.debug.print("  sculpted lip, across: {d} step(s) over STEP_UP, the biggest {d:.2} m\n", .{ over, biggest });
        try std.testing.expectEqual(@as(usize, 1), over);
        try std.testing.expect(biggest > DROP - 1.0);
    }
    {
        var x: f32 = -60;
        while (x <= 60) : (x += 0.37) {
            const above = e.groundAt(x, lipZ - 0.5 * step + 0.02);
            const below = e.groundAt(x, lipZ - 0.5 * step - 0.02);
            try std.testing.expect(below - above > DROP - 1.0);
        }
    }
    for ([_]f32{ 1.0 / 30.0, 1.0 / 144.0 }) |dt| {
        for ([_]f32{ 0.0, 1.2, 1.45 }) |ang| {
            var p = v3(7.7, 0, lipZ + 1.5);
            p.y = e.groundAt(p.x, p.z);
            const dir = v3(mathx.sinf(ang), 0, -mathx.cosf(ang));
            for (0..100) |_| {
                p = e.walkStep(p, dir, 6.0 * dt);
                p.y = e.groundAt(p.x, p.z);
            }
            try std.testing.expect(p.y < -DROP + 1.0);
        }
    }
    try std.testing.expect(e.brink(v3(1, e.groundAt(1, lipZ - 1.5), lipZ - 1.5), v3(1, 0, lipZ - 0.5 * step + 0.05)));
}

fn faceWidth(e: *const Env, z: f32, x0: f32, x1: f32) struct { rise: f32, width: f32, at: f32 } {
    const fine: f32 = 0.001;
    var prev = e.groundAt(x0, z);
    var best: f32 = 0;
    var at: f32 = x0;
    var x = x0;
    while (x <= x1) : (x += fine) {
        const cur = e.groundAt(x, z);
        const d = @abs(cur - prev);
        if (d > best) {
            best = d;
            at = x;
        }
        prev = cur;
    }
    return .{ .rise = best, .width = fine, .at = at };
}

test "A PAINTED CLIFF IS A WALL AND A LIP — the bench's three faces, in metres" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var ln: usize = 0;
    try wf.loadForTest(wf.DIR ++ "/test_cliff" ++ wf.EXT, m, &ln);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.adoptHeight(m);

    const cell = m.heightStep();
    const g0 = e.groundAt(0, -16);

    const straight = faceWidth(e, -16, 8, 16);
    try std.testing.expect(straight.rise > 5.9);
    try std.testing.expectApproxEqAbs(g0 + 6.0, e.groundAt(20, -16), 1e-3);
    try std.testing.expectApproxEqAbs(g0, e.groundAt(6, -16), 1e-3);

    for ([_]f32{ 1.0 / 30.0, 1.0 / 60.0, 1.0 / 144.0, 1.0 / 240.0 }) |dt| {
        const from = v3(straight.at - 0.4, 0, -16);
        const to = e.walkStep(from, v3(1, 0, 0), 6.0 * dt);
        try std.testing.expectApproxEqAbs(from.x, to.x, 1e-4);
    }
    try std.testing.expect(e.brink(v3(20, 0, -16), v3(straight.at - 0.2, 0, -16)));
    try std.testing.expect(!e.brink(v3(20, 0, -16), v3(24, 0, -16)));

    const diag = faceWidth(e, 12, 4, 12);
    try std.testing.expect(diag.rise > 3.9);
    try std.testing.expectApproxEqAbs(g0 + 4.0, e.groundAt(16, 12), 1e-3);

    var x: f32 = -37.0;
    while (x <= -31.0) : (x += 0.25) {
        try std.testing.expect(e.walkableAt(x, 0));
        try std.testing.expect(!e.brink(v3(x, 0, 0), v3(x + 0.1, 0, 0)));
    }
    try std.testing.expectApproxEqAbs(g0 - 3.0, e.groundAt(-20, 0), 1e-3);

    const flightZ: f32 = -24;
    const foot = v3(12.0 - 6.0 / 0.90 - 0.5, 0, flightZ);
    try std.testing.expect(!e.walkableAt(foot.x + 1.0, flightZ));
    var climb = foot;
    var steps: usize = 0;
    while (steps < 4000 and climb.x < 12.0) : (steps += 1) {
        const next = e.walkStep(climb, v3(1, 0, 0), 6.0 / 60.0);
        if (mathx.distXZ(next, climb) < 1e-5) break;
        climb = next;
    }
    try std.testing.expect(climb.x >= 12.0);
    try std.testing.expectApproxEqAbs(g0 + 6.0, e.groundAt(climb.x, climb.z), 1e-3);
    var seen: f32 = e.groundAt(foot.x, flightZ);
    var x2 = foot.x;
    var worst: f32 = 0;
    while (x2 < 12.0) : (x2 += 0.01) {
        const cur = e.groundAt(x2, flightZ);
        worst = @max(worst, @abs(cur - seen));
        seen = cur;
    }
    try std.testing.expectApproxEqAbs(wf.STAIR_RISE, worst, 1e-3);

    std.debug.print("  cliff bench: cell {d:.3} m\n", .{cell});
    std.debug.print("    stair flight: grade 0.90 past MAX_SLOPE {d:.3}, tallest riser {d:.2} m, topped out in {d} steps\n", .{
        MAX_SLOPE, worst, steps,
    });
    std.debug.print("    a flight can be one riser a cell, so stairs beat a ramp only under a {d:.2} m cell\n", .{
        wf.STAIR_RISE / MAX_SLOPE,
    });
    std.debug.print("    straight face at x {d:.2}: {d:.2} m across {d:.3} m ({d:.0} deg)\n", .{
        straight.at, straight.rise, straight.width, mathx.degrees(std.math.atan(straight.rise / straight.width)),
    });
    std.debug.print("    diagonal face at x {d:.2}: {d:.2} m, and the pit floor sits {d:.2} m under the plain\n", .{
        diag.at, diag.rise, g0 - e.groundAt(-20, 0),
    });
    std.debug.print("    ramp into the pit: slope {d:.2} (limit {d:.2}), walkable the whole way\n", .{
        e.slopeAt(-34, 0), MAX_SLOPE,
    });
}

test "WHAT THE CLIMB PROMPT COSTS A FRAME — `ladderNear` on the shipped map, timed where it is asked" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var ln: usize = 0;
    try wf.loadForTest(wf.START_MAP, m, &ln);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.materialize(m);
    var beside = v3(0, 0, 4);
    for (e.props[0..e.nprops]) |pr| {
        if (pr.kind != .ladder) continue;
        beside = pr.pos;
        break;
    }
    const spots = [_]struct { name: []const u8, at: rl.Vector3, footY: f32 }{
        .{ .name = "beside a ladder", .at = beside, .footY = beside.y },
        .{ .name = "open ground    ", .at = v3(0, 0, 4), .footY = 0 },
    };
    const ROUNDS = 2000;
    std.debug.print("\n", .{});
    for (spots) |s| {
        var timer = try std.time.Timer.start();
        var found: usize = 0;
        for (0..ROUNDS) |_| {
            if (e.ladderNear(s.at, s.footY, 1.5) != null) found += 1;
        }
        const us = @as(f64, @floatFromInt(timer.read())) / 1000.0 / @as(f64, @floatFromInt(ROUNDS));
        std.debug.print("  climb prompt {s}: {d:.3} us a frame — {d:.4}% of a 16.7 ms frame ({s})\n", .{
            s.name, us, 100.0 * us / 16700.0, if (found > 0) "a ladder in reach" else "nothing in reach",
        });
        try std.testing.expect(us < 40.0);
    }
}

test "scatter sees only earlier solids and ivy respects the candidate's clearing" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++
        \\clear: 0 0 5
        \\disc: grasstall 0 0 0 0 1 1 1 avoid=solid
        \\at: pillar 0 0 0 1
        \\disc: grasstall 0 0 0 0 1 1 1 avoid=solid
        \\at: pillar 4 0 0 1
        \\disc: grasstall 4 0 0 0 1 1 1 avoid=solid
        \\disc: grasstall 0 0 0 0 1 1 1 avoid=solid
        \\ivy: ivy -1 -1 1 1 1 1 chance=1 avoid=clear
        \\ivy: ivy -1 -1 1 1 1 1 chance=1
    );
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    for (0..2) |_| {
        e.materialize(m);
        try std.testing.expectEqualSlices(u16, &.{ 1, 1, 0, 1, 0, 0, 0, 1 }, e.opOwned[0..m.nops]);
        try std.testing.expectEqual(@as(usize, 2), e.nsolids);
        try std.testing.expect(e.blockedNear(v3(0, SOLID_PROBE_Y, 0), SOLID_PROBE_M, 1));
    }
}

test "BREAKING A GROUP APART DOES NOT MOVE THE WORLD" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++
        "belt: pillar -20 -20 20 20 12 0.9 1.1 seed=7001\n" ++
        "at: lantern 30 30 0 1\n");
    defer std.testing.allocator.destroy(m);
    m.ops[0].under = true;
    m.ops[0].gold = 7;
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.materialize(m);
    const props0 = e.propCount();
    const solids0 = e.solidCount();
    const lights0 = e.lightCount();
    try std.testing.expect(props0 > 2 and solids0 > 0 and lights0 > 0);

    const n = try e.explodeOp(m, 0);
    try std.testing.expect(n > 1);
    try std.testing.expectEqual(n + 1, m.nops);
    for (m.slice()) |o| try std.testing.expectEqual(wf.OpKind.at, o.op);
    for (m.ops[0..n]) |o| {
        try std.testing.expect(o.under);
        try std.testing.expectEqual(@as(u32, 7), o.gold);
    }

    e.materialize(m);
    try std.testing.expectEqual(props0, e.propCount());
    try std.testing.expectEqual(solids0, e.solidCount());
    try std.testing.expectEqual(lights0, e.lightCount());
}

test "a group with nothing left standing leaves no op behind" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++
        "belt: pillar -20 -20 20 20 0 0.9 1.1 seed=7002\n" ++
        "at: lantern 30 30 0 1\n");
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.materialize(m);
    try std.testing.expectEqual(@as(usize, 1), e.propCount());

    try std.testing.expectEqual(@as(usize, 0), try e.explodeOp(m, 0));
    try std.testing.expectEqual(@as(usize, 1), m.nops);
    try std.testing.expectEqual(Kind.lantern, m.ops[0].kind);
}

test "A FLIGHT IS WALKED TO THE SHELF, AND ITS HEAD IS NOT A LIP" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var ln: usize = 0;
    try wf.loadForTest(wf.DIR ++ "/test_cliff" ++ wf.EXT, m, &ln);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.adoptHeight(m);
    e.materialize(m);

    var flight: ?*const Prop = null;
    for (e.placed()) |*pr| {
        if (pr.kind == .stairflight) flight = pr;
    }
    const fl = flight orelse return error.TestUnexpectedResult;
    const z = fl.pos.z;
    const shelf = e.groundAt(20, z);
    const foot = e.groundAt(fl.pos.x - 0.5, z);
    try std.testing.expectApproxEqAbs(foot + 6.0, shelf, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 6.0), fl.rise, 1e-4);

    var p = v3(fl.pos.x - 0.5, foot, z);
    var top: f32 = foot;
    var steps: usize = 0;
    while (steps < 4000 and p.x < 12.8) : (steps += 1) {
        const q = e.walkStep(p, v3(1, 0, 0), 0.05);
        if (q.x <= p.x + 1e-6) break;
        p = q;
        p.y = e.standAt(p.x, p.z, p.y);
        top = mathx.maxF(top, p.y);
    }
    try std.testing.expect(p.x >= 12.8);
    try std.testing.expectApproxEqAbs(shelf, p.y, 1e-3);
    try std.testing.expectApproxEqAbs(shelf, top, 1e-3);
    try std.testing.expect(e.standAt(fl.pos.x + 0.2, z, foot) - foot <= 0.25 + 1e-4);

    const onShelf = v3(12.3, shelf, z);
    const onHead = v3(11.7, shelf, z);
    try std.testing.expect(!e.brink(onShelf, onHead));
    const mid = v3(fl.pos.x + 4.8, e.standAt(fl.pos.x + 4.8, z, foot + 3.0), z);
    try std.testing.expect(mid.y > foot + 2.0);
    try std.testing.expect(e.brink(mid, v3(mid.x, mid.y, z + 1.4)));
    try std.testing.expectApproxEqAbs(foot, e.standAt(fl.pos.x + 4.8, z + 1.4, foot), 1e-3);
    std.debug.print("\nflight: run {d:.2} m, {d} treads, head at {d:.2} against a shelf at {d:.2}\n", .{ flightRun(fl, props.info(fl.kind)), sectionsIn(fl.rise, props.info(fl.kind).stack) * props.info(fl.kind).flight.?.treads, fl.pos.y + fl.rise, shelf });
}

test "a cliff stood at the map's edge is still inside the grid" {
    try std.testing.expectApproxEqAbs(CLIFF_BOUND, props.info(.cliff).bound, 1e-4);
    try std.testing.expect(wf.DEFAULT_HALF <= MAX_HALF);
    try std.testing.expect(wf.MAX_DECLARED_HALF <= MAX_HALF);
    try std.testing.expect(GROUND_HALF > wf.DEFAULT_HALF);
    try std.testing.expect(groundOut(wf.DEFAULT_HALF) - wf.DEFAULT_HALF <= 80);
}

test "THE BROOD ARENA LOADS — a scratch map is only useful if it is known to still parse" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    try wf.loadForTest(wf.DIR ++ "/02_brood_arena" ++ wf.EXT, m, &line);
    var mothers: usize = 0;
    for (m.foes[0..m.nfoes]) |f| {
        if (f.kind == .brood_mother) mothers += 1;
    }
    try std.testing.expect(mothers > 0);
}

test "replaying the SHIPPED map produces a stable world" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    try wf.loadForTest(wf.START_MAP, m, &line);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);

    e.materialize(m);
    const props0 = e.propCount();
    const solids0 = e.solidCount();
    const lights0 = e.lightCount();
    try std.testing.expect(props0 > 1000 and props0 < MAX_PROPS);
    try std.testing.expect(solids0 > 100 and solids0 < MAX_SOLIDS);
    try std.testing.expect(lights0 > 0);
    e.materialize(m);
    try std.testing.expectEqual(props0, e.propCount());
    try std.testing.expectEqual(solids0, e.solidCount());
    try std.testing.expectEqual(lights0, e.lightCount());

    var chestOps: usize = 0;
    for (m.ops[0..m.nops]) |*op| {
        if (op.kind == .chest) chestOps += 1;
    }

    var boxes: [chestmod.CAP]chestmod.Site = undefined;
    try std.testing.expectEqual(chestOps, e.chestSites(&boxes));
    var fires: [restmod.CAP]restmod.Site = undefined;
    try std.testing.expect(e.restSites(&fires) > 0);
}

test "A FEN LURKER IS POSTED IN WATER IT CAN ACTUALLY HIDE IN" {
    const fen = @import("../foes/fenlurker.zig");
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    try wf.loadForTest(wf.DIR ++ "/test_fenlurker" ++ wf.EXT, m, &line);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.adoptHeight(m);
    e.uploadWater(m);
    e.materialize(m);

    var wet: usize = 0;
    var dry: usize = 0;
    for (m.foes[0..m.nfoes]) |f| {
        if (f.kind != .fen_lurker) continue;
        const d = e.wadeDepth(f.x, f.z);
        if (d >= fen.POOL_MIN) {
            wet += 1;
            try std.testing.expect(d <= WADE_MAX);
        } else dry += 1;
    }
    std.debug.print("\n  fen lurker test map: {d} posted in water, {d} on dry land\n", .{ wet, dry });
    try std.testing.expect(wet >= 3);
    try std.testing.expectEqual(@as(usize, 1), dry);
}

test "EVERY SHIPPED MAP LOADS AND MATERIALIZES, not just the one the game starts on" {
    var dir = std.fs.cwd().openDir(wf.DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    var seen: usize = 0;
    var it = dir.iterate();
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, wf.EXT)) continue;
        var buf: [256]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, wf.DIR ++ "/{s}", .{ent.name});
        var line: usize = 0;
        wf.load(path, m, &line) catch |err| {
            std.debug.print("{s} failed to load at line {d}\n", .{ path, line });
            return err;
        };
        blankForTest(e);
        e.materialize(m);
        if (e.propCount() == 0) std.debug.print("{s} materialized ZERO props\n", .{path});
        try std.testing.expect(e.propCount() > 0);
        seen += 1;
    }
    try std.testing.expect(seen >= 3);
    var line: usize = 0;
    try wf.loadForTest(wf.DIR ++ "/03_bone_court" ++ wf.EXT, m, &line);
    var shields: usize = 0;
    var blades: usize = 0;
    for (m.foes[0..m.nfoes]) |f| {
        switch (f.kind) {
            .shieldman => shields += 1,
            .greatsword => blades += 1,
            else => {},
        }
    }
    try std.testing.expect(shields >= 2 and blades >= 2);
    try std.testing.expectEqual(m.nfoes, shields + blades);

    blankForTest(e);
    e.materialize(m);
    var sites: [restmod.CAP]restmod.Site = undefined;
    try std.testing.expectEqual(@as(usize, 2), e.restSites(&sites));
    try std.testing.expect(restmod.isRestKind(.campfire_lit));
    try std.testing.expect(!restmod.isRestKind(.campfire));
    try std.testing.expect(props.info(.campfire_lit).interact);
    try std.testing.expect(!props.info(.campfire).interact);
    try std.testing.expect(props.info(.campfire_lit).light != null);
    try std.testing.expect(props.info(.campfire).light == null);
}

test "no grid query can overflow MAX_NEAR, which is the one cap here that drops SILENTLY" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    try wf.loadForTest(wf.START_MAP, m, &line);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.materialize(m);
    var worst: u32 = 0;
    for (0..GRID_N - 1) |cz| {
        for (0..GRID_N - 1) |cx| {
            var sum: u32 = 0;
            for (0..2) |dz| {
                for (0..2) |dx| {
                    const k = (cz + dz) * GRID_N + (cx + dx);
                    sum += e.sgrid_start[k + 1] - e.sgrid_start[k];
                }
            }
            worst = @max(worst, sum);
        }
    }
    std.debug.print("\n  densest 2x2 of the solid grid holds {d} solids against MAX_NEAR {d}\n", .{ worst, MAX_NEAR });
    try std.testing.expect(worst > 0);
    try std.testing.expect(worst <= MAX_NEAR);
}

test "the flat-map plant shortcut is EXACT, not an approximation" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Flat");
    try std.testing.expect(!m.anyHeight());
    for ([_][2]f32{ .{ 0, 0 }, .{ -117.3, 88.6 }, .{ 279.9, -279.9 }, .{ 1.25, -63.7 } }) |p| {
        try std.testing.expectEqual(@as(f32, 0), m.heightAt(p[0], p[1]));
    }
    var span: [4]usize = undefined;
    try std.testing.expect(m.sculpt(0, 0, 20, .raise, 5.0, &span));
    try std.testing.expect(m.anyHeight());
    try std.testing.expect(m.heightAt(0, 0) > 4.0);
}

test "the map's half drives the world, not a constant in this file" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    m.blank("sized");
    try std.testing.expectApproxEqAbs(wf.DEFAULT_HALF, m.half, 1e-4);
    m.half = 120;
    try std.testing.expectApproxEqAbs(@as(f32, 118), m.half - PLAY_INSET, 1e-4);
}

test "A BLOCKED PROBE AND A MOVED PUSH-OUT ARE ONE PREDICATE — what `game.wayClear` swapped to" {
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.props[0] = .{ .kind = .wall, .pos = v3(0, 0, 0), .yaw = 0, .scale = 1, .op = 0 };
    e.props[1] = .{ .kind = .pillar, .pos = v3(7.5, 0, -3.0), .yaw = 0, .scale = 1, .op = 0 };
    e.nprops = 2;
    buildSolids(e);
    e.openWards();

    const SLACK: f32 = 1e-3;
    var agreed: usize = 0;
    var blocked: usize = 0;
    for (0..61) |ix| {
        for (0..61) |iz| {
            const p = v3(-10.0 + @as(f32, @floatFromInt(ix)) * (20.0 / 60.0), 0, -10.0 + @as(f32, @floatFromInt(iz)) * (20.0 / 60.0));
            for ([_]f32{ 0.34, 0.55, 1.10 }) |r| {
                const moved = mathx.distXZ(e.resolveActor(p, r, p.y), p) > SLACK;
                const near = e.blockedNear(p, r - SLACK, r);
                try std.testing.expectEqual(e.blockedNear(p, r - SLACK, r + 1.0), near);
                if (moved) blocked += 1;
                if (moved == near) agreed += 1 else std.debug.print(
                    "\nDISAGREE at ({d:.3},{d:.3}) r={d:.2}: pushOut moved={} blockedNear={}\n",
                    .{ p.x, p.z, r, moved, near },
                );
            }
        }
    }
    try std.testing.expect(blocked > 200);
    try std.testing.expectEqual(@as(usize, 61 * 61 * 3), agreed);
}

test "AN OP MAY NOT SPIN — the rebuild's cost is the map's size, never a number somebody dragged" {
    const ta = std.testing.allocator;
    const m = try ta.create(wf.Map);
    defer ta.destroy(m);
    const e = try ta.create(Env);
    defer ta.destroy(e);
    m.* = .{};
    blankForTest(e);

    _ = try m.addScat(
        .{ .op = .line, .kind = .block, .x = -200, .z = 0 },
        .{ .x1 = 200, .z1 = 0, .r0 = 0.0001, .chance = 0.0, .sLo = 1, .sHi = 1 },
    );
    var t = try std.time.Timer.start();
    e.materialize(m);
    const spin = @as(f64, @floatFromInt(t.read())) / 1e6;
    std.debug.print("\n  a line op at the parser's own floor: {d:.1} ms a rebuild, {d} ops capped\n", .{ spin, e.opsCapped });
    try std.testing.expect(e.opsCapped == 1);

    m.nops = 0;
    m.nscats = 0;
    _ = try m.addScat(
        .{ .op = .belt, .kind = .block, .x = -200, .z = -200 },
        .{ .x1 = 200, .z1 = 200, .n = 2_000_000, .sLo = 1, .sHi = 1 },
    );
    t.reset();
    e.materialize(m);
    const flood = @as(f64, @floatFromInt(t.read())) / 1e6;
    std.debug.print("  a belt of two million: {d:.1} ms, {d} props, {d} ops capped (cap {d})\n", .{ flood, e.nprops, e.opsCapped, MAX_PROPS });
    try std.testing.expect(e.nprops < MAX_PROPS);
    try std.testing.expect(spin < 8.0 and flood < 40.0);
}

test "…AND NO HONEST OP IN THE SHIPPING MAP IS TRUNCATED BY IT" {
    const ta = std.testing.allocator;
    const m = try ta.create(wf.Map);
    defer ta.destroy(m);
    const e = try ta.create(Env);
    defer ta.destroy(e);
    const text = try wf.readForTest(ta, wf.START_MAP, wf.TEXT_CAP);
    defer ta.free(text);
    var line: usize = 0;
    try wf.parse(text, m, &line);
    blankForTest(e);
    var t = try std.time.Timer.start();
    e.materialize(m);
    std.debug.print("  {s}: {d} ops built {d} props in {d:.1} ms, {d} capped\n", .{ wf.START_MAP, m.nops, e.nprops, @as(f64, @floatFromInt(t.read())) / 1e6, e.opsCapped });
    std.debug.print("  ...and {d} of {d} lights ({d:.0}% of the budget), {d} props left unlit for want of a slot\n", .{
        e.lightCount(),
        MAX_LIGHTS,
        100.0 * @as(f64, @floatFromInt(e.lightCount())) / @as(f64, @floatFromInt(MAX_LIGHTS)),
        e.lightsCapped,
    });
    try std.testing.expectEqual(@as(usize, 0), e.opsCapped);
    {
        var cam: rl.Camera3D = undefined;
        cam.position = v3(0, 12, -20);
        cam.target = v3(0, 2, 0);
        cam.up = v3(0, 1, 0);
        const view = View.fromCamera(cam, 16.0 / 9.0);
        var timer = try std.time.Timer.start();
        var slots: [gfx.MAX_LIGHTS - 1]gfx.Light = undefined;
        var picked: usize = 0;
        const ROUNDS = 2000;
        for (0..ROUNDS) |_| picked = e.pickLights(&view, 0, &slots);
        const us = @as(f64, @floatFromInt(timer.read())) / 1000.0 / @as(f64, ROUNDS);
        var reach: usize = 0;
        for (e.lights[0..e.nlights]) |wl| {
            if (view.nearness(wl.base.pos, wl.base.radius, LIGHT_REACH) > 0) reach += 1;
        }
        std.debug.print("  ...the per-frame light pick is {d:.2} us over {d} lights ({d:.3} us each) — {d:.3}% of a 16.7 ms frame; {d} within reach here, {d} took a slot\n", .{
            us, e.nlights, us / @as(f64, @floatFromInt(@max(e.nlights, 1))), 100.0 * us / 16700.0, reach, picked,
        });
    }
}

test "THE GIZMO PASS WALKS WHAT IS IN FRAME, NOT THE WHOLE MAP — and the owned count survives losing the scan" {
    const ta = std.testing.allocator;
    const m = try ta.create(wf.Map);
    defer ta.destroy(m);
    const e = try ta.create(Env);
    defer ta.destroy(e);
    const text = try wf.readForTest(ta, wf.START_MAP, wf.TEXT_CAP);
    defer ta.free(text);
    var line: usize = 0;
    try wf.parse(text, m, &line);
    blankForTest(e);
    e.materialize(m);

    const view = viewLooking(v3(0, 26, -34), v3(0, 0, 0));
    const Count = struct {
        n: usize = 0,
        fn at(c: *@This(), _: u32) void {
            c.n += 1;
        }
    };
    var c = Count{};
    e.eachInView(&view, &c, Count.at);
    const share = @as(f64, @floatFromInt(c.n)) / @as(f64, @floatFromInt(e.nprops));
    std.debug.print("  gizmo pass: {d} of {d} props in frame ({d:.1}% — the walk it replaces was all of them)\n", .{ c.n, e.nprops, share * 100.0 });
    try std.testing.expect(c.n < e.nprops);

    var summed: usize = 0;
    var widest: usize = 0;
    for (0..m.nops) |i| {
        summed += e.ownedBy(@intCast(i));
        widest = @max(widest, e.ownedBy(@intCast(i)));
    }
    try std.testing.expectEqual(e.nprops, summed);
    std.debug.print("  widest op owns {d} props; ownedBy sums to {d}\n", .{ widest, summed });
}

test "THE CURSOR PICK ANSWERS THE SAME PROP OFF THE INDEX AS OFF THE WHOLE LIST — and stops walking the map to do it" {
    const ta = std.testing.allocator;
    const m = try ta.create(wf.Map);
    defer ta.destroy(m);
    const e = try ta.create(Env);
    defer ta.destroy(e);
    const text = try wf.readForTest(ta, wf.START_MAP, wf.TEXT_CAP);
    defer ta.free(text);
    var line: usize = 0;
    try wf.parse(text, m, &line);
    blankForTest(e);
    e.materialize(m);

    const Any = struct {
        fn all(_: void, _: u16) bool {
            return true;
        }
    };
    const flat = struct {
        fn pick(env: *const Env, origin: rl.Vector3, dir: rl.Vector3) ?usize {
            var best: ?usize = null;
            var bestT: f32 = std.math.floatMax(f32);
            for (env.props[0..env.nprops], 0..) |*pr, i| {
                const ball = pickSphere(pr, props.info(pr.kind));
                const c = ball.c;
                const rad = ball.r;
                const oc = mathx.subV(c, origin);
                const along = oc.x * dir.x + oc.y * dir.y + oc.z * dir.z;
                if (along <= 0 or along >= bestT) continue;
                const perp2 = (oc.x * oc.x + oc.y * oc.y + oc.z * oc.z) - along * along;
                if (perp2 > rad * rad) continue;
                bestT = along;
                best = i;
            }
            return best;
        }
    }.pick;

    const eye = v3(0, 26, -34);
    var rng = mathx.Rng.init(0xC0FFEE);
    var agree: usize = 0;
    var hits: usize = 0;
    var tIdx: u64 = 0;
    var tFlat: u64 = 0;
    var t = try std.time.Timer.start();
    for (0..64) |_| {
        const at = v3(rng.range(-60, 60), 0, rng.range(-60, 60));
        const view = viewLooking(eye, at);
        const dir = mathx.normV(mathx.subV(at, eye));

        t.reset();
        const got = e.pickIf(&view, eye, dir, {}, Any.all);
        tIdx += t.read();

        t.reset();
        const want = flat(e, eye, dir);
        tFlat += t.read();

        if (want != null) hits += 1;
        if (got == want) agree += 1;
    }
    std.debug.print(
        "  cursor pick over 64 rays: {d} agreed, {d} hit something | indexed {d:.0} us, whole-list {d:.0} us ({d:.1}x)\n",
        .{ agree, hits, @as(f64, @floatFromInt(tIdx)) / 1000.0, @as(f64, @floatFromInt(tFlat)) / 1000.0, @as(f64, @floatFromInt(tFlat)) / @as(f64, @floatFromInt(@max(tIdx, 1))) },
    );
    try std.testing.expectEqual(@as(usize, 64), agree);
    try std.testing.expect(hits > 0);
    try std.testing.expect(tIdx < tFlat);
}

test "THE BAKED WATER FIELD CARRIES NO SHAPE — the coast is the shader's, so the field is a plain distance" {
    const ta = std.testing.allocator;
    const m = try ta.create(wf.Map);
    defer ta.destroy(m);
    const e = try ta.create(Env);
    defer ta.destroy(e);
    blankForTest(e);

    var first: [wf.WATER_CELLS]u8 = undefined;
    inline for (@typeInfo(wf.Edge).@"enum".fields, 0..) |f, k| {
        m.* = .{};
        m.half = 140;
        const N = wf.WATER_N;
        const cell = m.cellSize(N);
        for (0..N) |cz| {
            for (0..N) |cx| {
                const wx = wf.cellCentre(m.half, cell, cx);
                const wz = wf.cellCentre(m.half, cell, cz);
                const i = cz * N + cx;
                m.water[i] = if (wx * wx + wz * wz < 60.0 * 60.0) 1 else 0;
                m.waterEdge[i] = f.value;
            }
        }
        e.waterReady = false;
        e.uploadWater(m);
        if (k == 0) {
            first = e.waterField;
            continue;
        }
        for (first, e.waterField) |a, b| {
            if (a < gfx.WATER_SHORE and b < gfx.WATER_SHORE) continue;
            try std.testing.expectEqual(a, b);
        }
    }

    const N = wf.WATER_N;
    const mid = N / 2;
    var prev: u8 = 255;
    for (mid..N) |cx| {
        const v = e.waterField[mid * N + cx];
        try std.testing.expect(v <= prev);
        prev = v;
    }
}

test "THE COAST YOU SEE IS THE COAST YOU WADE INTO — one warp, evaluated on both sides" {
    const ta = std.testing.allocator;
    const m = try ta.create(wf.Map);
    defer ta.destroy(m);
    const e = try ta.create(Env);
    defer ta.destroy(e);
    blankForTest(e);

    try std.testing.expectEqual(@as(usize, wf.Edge.N), glsl.EDGE_K.len);
    try std.testing.expectEqual(@as(usize, @intFromEnum(wf.Edge.scallop)), glsl.SCALLOP);
    try std.testing.expectEqual(@as(usize, @intFromEnum(wf.Edge.tiled)), glsl.TILED);
    try std.testing.expectEqual(@as(usize, @intFromEnum(wf.Edge.speckle)), glsl.SPECKLE);
    try std.testing.expectEqual(@as(usize, @intFromEnum(wf.Edge.natural)), glsl.NATURAL);
    try std.testing.expectEqual(glsl.EDGE_K[glsl.NATURAL], glsl.edgeK(wf.Edge.N + 4));

    m.* = .{};
    m.half = 140;
    const N = wf.WATER_N;
    const cell = m.cellSize(N);
    for (0..N) |cz| {
        for (0..N) |cx| {
            const wx = wf.cellCentre(m.half, cell, cx);
            const wz = wf.cellCentre(m.half, cell, cz);
            const i = cz * N + cx;
            m.water[i] = if (wx * wx + wz * wz < 60.0 * 60.0) 1 else 0;
            m.waterEdge[i] = @intFromEnum(wf.Edge.jagged);
        }
    }
    e.waterReady = false;
    e.uploadWater(m);

    var wetTo: f32 = 0;
    var t: f32 = 0;
    while (t < 90) : (t += 0.25) {
        if (e.paintedDepth(t, 0) > 0) wetTo = t;
    }
    const k = glsl.edgeK(@intFromEnum(wf.Edge.jagged));
    std.debug.print("\n  jagged coast: painted at 60.00 m, footing finds water out to {d:.2} m (warp {d:.1} m)\n", .{ wetTo, k.warp });
    try std.testing.expect(@abs(wetTo - 60.0) > 0.3);
    try std.testing.expect(@abs(wetTo - 60.0) < k.warp + glsl.BAY_M + 2.0);

    for (&m.waterEdge) |*v| v.* = @intFromEnum(wf.Edge.straight);
    e.waterReady = false;
    e.uploadWater(m);
    wetTo = 0;
    t = 0;
    while (t < 90) : (t += 0.25) {
        if (e.paintedDepth(t, 0) > 0) wetTo = t;
    }
    try std.testing.expect(@abs(wetTo - 60.0) <= cell + 0.3);

    const bil = struct {
        fn at(en: *const Env, half: f32, x: f32, z: f32) f32 {
            const NN = wf.WATER_N;
            const nf: f32 = @floatFromInt(NN);
            const u = (x + half) / (2 * half) * nf - 0.5;
            const v = (z + half) / (2 * half) * nf - 0.5;
            const tu = u - @floor(u);
            const tv = v - @floor(v);
            const hi: i32 = @intCast(NN - 1);
            var acc: f32 = 0;
            for (0..2) |dz| {
                const cz: usize = @intCast(mathx.clampI(@as(i32, @intFromFloat(@floor(v))) + @as(i32, @intCast(dz)), 0, hi));
                for (0..2) |dx| {
                    const cx: usize = @intCast(mathx.clampI(@as(i32, @intFromFloat(@floor(u))) + @as(i32, @intCast(dx)), 0, hi));
                    const w = (if (dx == 0) 1 - tu else tu) * (if (dz == 0) 1 - tv else tv);
                    acc += w * @as(f32, @floatFromInt(en.waterField[cz * NN + cx]));
                }
            }
            return acc;
        }
    }.at;
    const shoreF: f32 = @floatFromInt(gfx.WATER_SHORE);
    var seen: f32 = 0;
    var walked: f32 = 0;
    t = 0;
    while (t < 90) : (t += 0.01) {
        if (bil(e, m.half, t, 0) > shoreF) seen = t;
        if (e.paintedDepth(t, 0) > 0) walked = t;
    }
    std.debug.print("  straight coast at {d:.0} m, cell {d:.2}: drawn waterline {d:.2} m, walked {d:.2} m, gap {d:.2} m\n", .{ 60.0, cell, seen, walked, @abs(walked - seen) });
    try std.testing.expect(@abs(walked - seen) <= 0.02);
}

test "THE FOOTING READS THE LIQUID THE SHADER PAINTED - every pool on the bench answers with its own kind" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    try wf.loadForTest(wf.DIR ++ "/test_liquids" ++ wf.EXT, m, &line);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.uploadSoil(m);
    e.uploadWater(m);
    e.uploadHeight(m);
    const pools = [_]struct { x: f32, z: f32, want: wf.Liquid }{
        .{ .x = -32, .z = -32, .want = .water },
        .{ .x = 32, .z = -32, .want = .oil },
        .{ .x = -32, .z = 32, .want = .fungal },
        .{ .x = 32, .z = 32, .want = .lava },
    };
    for (pools) |c| {
        try std.testing.expect(e.inWater(c.x, c.z, 1.0));
        try std.testing.expectEqual(c.want, e.liquidAt(c.x, c.z));
    }
    try std.testing.expect(!e.inWater(0, 0, 1.0));
    std.debug.print("\n  footing: four pools, each answering with its own kind, dry in the middle\n", .{});
}

test "DIGGING A POOL puts the dweller's floor at the dweller depth and leaves the shore alone" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++ "foe: fen_lurker 0 0 0 1 0.5\n");
    defer std.testing.allocator.destroy(m);
    _ = m.paintWater(0, 0, 15, true, .speckle, .water);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    const dryBefore = m.heightAt(30, 0);
    const moved = Env.digPools(m, Env.POOL_DIG_R);
    try std.testing.expect(moved > 0);
    e.uploadWater(m);
    e.adoptHeight(m);
    try std.testing.expectApproxEqAbs(dwellerDepth(), e.wadeDepth(0, 0), 1e-3);
    try std.testing.expectApproxEqAbs(dryBefore, m.heightAt(30, 0), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0), m.heightAt(8.5, 0), 1e-6);
    std.debug.print("\n  dug pool: {d} lattice points, {d:.3} m of water at the post\n", .{ moved, e.wadeDepth(0, 0) });
}

test "EVERY BODY OF WATER CARRIES ITS OWN LEVEL — a pond on a plateau wades at the plateau's sheet, the datum pond is untouched, and the sheet is one flat strip per level" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++ wf.TEST_HALF_ROW);
    defer std.testing.allocator.destroy(m);
    const PLATEAU: f32 = 12.0;
    const DIG: f32 = 1.0;
    for (0..wf.HEIGHT_N) |iz| {
        for (0..wf.HEIGHT_N) |ix| {
            const p = m.heightPoint(ix, iz);
            var h: f32 = 0;
            if (p[0] > 20) h = PLATEAU;
            const dLow = @sqrt((p[0] + 30) * (p[0] + 30) + p[1] * p[1]);
            const dHigh = @sqrt((p[0] - 50) * (p[0] - 50) + p[1] * p[1]);
            if (dLow < 8) h -= DIG;
            if (dHigh < 8) h -= DIG;
            m.height[iz * wf.HEIGHT_N + ix] = wf.heightByte(h);
        }
    }
    try std.testing.expect(m.paintWater(-30, 0, 10, true, .natural, .water));
    try std.testing.expect(m.paintWater(50, 0, 10, true, .natural, .water));
    try std.testing.expectEqual(wf.HEIGHT_ZERO, m.waterBaseAt(-30, 0));
    try std.testing.expectApproxEqAbs(PLATEAU, wf.heightOf(m.waterBaseAt(50, 0)), 1e-6);
    try std.testing.expect(!m.levelBody(0, 0, wf.heightByte(3)));

    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.adoptHeight(m);
    e.uploadWater(m);
    const lowDepth = e.wadeDepth(-30, 0);
    const highDepth = e.wadeDepth(50, 0);
    try std.testing.expectApproxEqAbs(WATER_Y - e.groundAt(-30, 0), lowDepth, 1e-5);
    try std.testing.expectApproxEqAbs(WATER_Y + PLATEAU - e.groundAt(50, 0), highDepth, 1e-5);
    try std.testing.expectApproxEqAbs(lowDepth, highDepth, 1e-4);
    try std.testing.expectApproxEqAbs(WATER_Y + PLATEAU, e.waterLevelAt(50, 0), 1e-5);
    try std.testing.expectApproxEqAbs(WATER_Y + PLATEAU, e.waterLevelAt(50 + 9.5, 0), 1e-5);
    try std.testing.expect(e.inWater(50, 0, 1.0));
    try std.testing.expect(!e.inWater(35, 0, 1.0));
    try std.testing.expectApproxEqAbs(PLATEAU + dwellerFloor(), e.dwellerFloorAt(50, 0), 1e-5);
    try std.testing.expectApproxEqAbs(dwellerFloor(), e.dwellerFloorAt(-30, 0), 1e-5);

    var strips = e.sheetStrips();
    var lowStrips: usize = 0;
    var highStrips: usize = 0;
    for (strips) |s| {
        if (@abs(s.y - WATER_Y) < 1e-5) lowStrips += 1 else if (@abs(s.y - (WATER_Y + PLATEAU)) < 1e-5) highStrips += 1 else return error.SheetOffEveryLevel;
        try std.testing.expect(s.x1 > s.x0 and s.z1 > s.z0);
    }
    try std.testing.expect(lowStrips > 0 and highStrips > 0);
    std.debug.print("\n  two bodies: datum pond {d:.3} m deep at sheet {d:.3}, plateau pond {d:.3} m deep at sheet {d:.3}; {d} strips at the datum, {d} at the plateau\n", .{
        lowDepth, e.waterLevelAt(-30, 0), highDepth, e.waterLevelAt(50, 0), lowStrips, highStrips,
    });

    const RAISE: f32 = 2.0;
    try std.testing.expect(m.levelBody(50, 0, wf.heightByte(PLATEAU + RAISE)));
    try std.testing.expectEqual(wf.HEIGHT_ZERO, m.waterBaseAt(-30, 0));
    e.uploadWater(m);
    try std.testing.expectApproxEqAbs(highDepth + RAISE, e.wadeDepth(50, 0), 1e-4);
    try std.testing.expectApproxEqAbs(lowDepth, e.wadeDepth(-30, 0), 1e-5);
    strips = e.sheetStrips();
    for (strips) |s| try std.testing.expect(@abs(s.y - WATER_Y) < 1e-5 or @abs(s.y - (WATER_Y + PLATEAU + RAISE)) < 1e-5);

    const tall = foemod.bulkOf(.fen_lurker).tall;
    std.debug.print("  the plateau body raised {d:.2} m: {d:.3} m deep, a lurker's crown would clear the sheet by {d:.3} m (band {d:.2}..{d:.2})\n", .{
        RAISE, e.wadeDepth(50, 0), tall - e.wadeDepth(50, 0), foemod.poolBand(.fen_lurker).?[0], foemod.poolBand(.fen_lurker).?[1],
    });
    try std.testing.expect(e.wadeDepth(50, 0) > foemod.poolBand(.fen_lurker).?[1]);

    var buf: [4 * 1024 * 1024]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try wf.write(m, fbs.writer());
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "\nwlvl:") != null);
    const back = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(back);
    var ln: usize = 0;
    try wf.parse(fbs.getWritten(), back, &ln);
    try std.testing.expectEqualSlices(wf.Hgt, &m.waterBase, &back.waterBase);
}

test "A MAP WITH NO `wlvl:` ROW IS THE ONE SHEET IT ALWAYS HAD — every pool on the liquids bench wades exactly as before" {
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    try wf.loadForTest(wf.DIR ++ "/test_liquids" ++ wf.EXT, m, &line);
    try std.testing.expect(!m.anyWaterBase());
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    blankForTest(e);
    e.adoptHeight(m);
    e.uploadWater(m);
    var worst: f32 = 0;
    var x: f32 = -60;
    while (x <= 60) : (x += 1.5) {
        var z: f32 = -60;
        while (z <= 60) : (z += 1.5) {
            const old: f32 = if (e.paintedDepth(x, z) <= 0) 0 else mathx.maxF(0, WATER_Y - e.groundAt(x, z));
            worst = @max(worst, @abs(old - e.wadeDepth(x, z)));
            try std.testing.expectApproxEqAbs(WATER_Y, e.waterLevelAt(x, z), 1e-6);
        }
    }
    for (e.sheetStrips()) |s| try std.testing.expectApproxEqAbs(WATER_Y, s.y, 1e-6);
    std.debug.print("\n  liquids bench without a level row: wade depth off the old formula by {d:.6} m at worst, {d} sheet strips all at {d:.3}\n", .{ worst, e.sheetStrips().len, WATER_Y });
    try std.testing.expect(worst < 1e-5);
}

test "A FEN LURKER IS SUBMERGED WHEREVER IT IS POSTED, on every map but the bench's dry control" {
    const fen = @import("../foes/fenlurker.zig");
    var dir = std.fs.cwd().openDir(wf.DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    const e = try std.testing.allocator.create(Env);
    defer std.testing.allocator.destroy(e);
    var checked: usize = 0;
    var it = dir.iterate();
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, wf.EXT)) continue;
        if (std.mem.eql(u8, ent.name, "test_fenlurker" ++ wf.EXT)) continue;
        var buf: [256]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, wf.DIR ++ "/{s}", .{ent.name});
        var line: usize = 0;
        try wf.load(path, m, &line);
        var any = false;
        for (m.foes[0..m.nfoes]) |f| {
            if (f.kind == .fen_lurker) any = true;
        }
        if (!any) continue;
        blankForTest(e);
        e.adoptHeight(m);
        e.uploadWater(m);
        e.materialize(m);
        for (m.foes[0..m.nfoes]) |f| {
            if (f.kind != .fen_lurker) continue;
            const d = e.wadeDepth(f.x, f.z);
            std.debug.print("  {s}: fen lurker at {d:.2} {d:.2} in {d:.3} m of water (the pool floor wants {d:.3})\n", .{ ent.name, f.x, f.z, d, dwellerDepth() });
            if (d < fen.POOL_MIN or d > WADE_MAX) return error.LurkerOutOfItsWater;
            checked += 1;
        }
    }
    try std.testing.expect(checked > 0);
    std.debug.print("\n  fen lurkers submerged on the shipped maps: {d}\n", .{checked});
}

test "EVERY FIELD ON `Env` IS ASSIGNED — `Game` is `alloc.create`d and `Env` sits inside it, so `= .{}` never runs here either" {
    const src = try wf.readForTest(std.testing.allocator, SRC, wf.SRC_CAP);
    defer std.testing.allocator.free(src);
    var defaulted: usize = 0;
    var missing: usize = 0;
    // BOTH RECEIVER NAMES: methods take `self` and free functions take `e`, so a scan for `self.` alone excuses any field only a free function seats.
    inline for (@typeInfo(Env).@"struct".fields) |f| {
        if (f.default_value_ptr != null) defaulted += 1;
        var seated = false;
        inline for ([_][]const u8{ "self", "e" }) |recv| {
            seated = seated or wf.assignsField(src, recv, f.name);
        }
        if (!seated) {
            std.debug.print("\n  `Env.{s}` is assigned nowhere in env.zig — it comes up as the fill byte\n", .{f.name});
            missing += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 0), missing);
    std.debug.print("\n  all {d} of Env's fields assigned — {d} carry a default that never runs\n", .{ @typeInfo(Env).@"struct".fields.len, defaulted });
}

test "AN EXPLODE CARRIES EVERY `Op` FIELD IT CLASSIFIES — a field added and never copied is silent data loss in the file" {
    const src = try wf.readForTest(std.testing.allocator, SRC, wf.SRC_CAP);
    defer std.testing.allocator.free(src);
    const head = std.mem.indexOf(u8, src, "pub fn explodeOp(").?;
    const tail = std.mem.indexOfPos(u8, src, head, "pub fn stageOne(").?;
    const body = src[head..tail];
    var missing: usize = 0;
    var carried: usize = 0;
    var dropped: usize = 0;
    inline for (Env.EXPLODE_FROM) |row| {
        if (row.from == .drop) {
            dropped += 1;
        } else {
            carried += 1;
            if (!wf.assignsField(body, "o", row.field)) {
                std.debug.print("\n  `explodeOp` never writes `o.{s}` — an exploded `at` loses it\n", .{row.field});
                missing += 1;
            }
        }
    }
    try std.testing.expectEqual(@as(usize, 0), missing);
    std.debug.print("\n  explode: {d} of {d} `Op` fields carried across, {d} dropped with a reason\n", .{ carried, carried + dropped, dropped });
}
