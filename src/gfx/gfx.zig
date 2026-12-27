const std = @import("std");
const rl = @import("raylib");
const mathx = @import("../core/mathx.zig");
const glsl = @import("shaders.zig");
const daynight = @import("../world/daynight.zig");

const v3 = mathx.v3;

const alloc = std.heap.raw_c_allocator;

// Shadow sampler lives on a high texture slot raylib's default material never binds (it only uses slot 0 for albedo), so the per-frame bind survives drawModel/drawMesh.
const SLOT_SHADOW: i32 = 12;
const SLOT_SOIL: i32 = 13;
const SLOT_WATER: i32 = 14;
const SLOT_SOILCOV: i32 = 15;
const SLOT_SOILEDGE: i32 = 16;
const SLOT_WATEREDGE: i32 = 17;
const SLOT_CAVECOV: i32 = 18;
const SLOT_CAVEROOF: i32 = 19;

pub const SOIL_N: i32 = 200;

/// THE WATER FIELD's resolution — finer than the soil's, because a coastline is a SHAPE you read. 400 over a 1000 m map is 2.5 m a cell, and the field is BILINEAR (unlike the soil's ids, which must not interpolate), so the shoreline the shader draws is smooth well under a cell.
pub const WATER_N: i32 = 400;

pub const HEIGHT_N: i32 = 400;
/// Half the terrain's cell, sharing its lattice points.
pub const CAVE_N: i32 = 2 * HEIGHT_N - 1;

/// A CELL FIELD'S SPACING, the one the soil and water shader uniforms are fed — `2 * half` over `n`, no phantom column. The POINT lattices divide by `n - 1` (`worldfmt.heightStepFor`).
pub fn fieldCell(half: f32, n: i32) f32 {
    return 2.0 * half / @as(f32, @floatFromInt(n));
}

/// Re-exported from the shader, which is where the GLSL that indexes `liquidTone` is generated from it.
pub const LIQUID_N: usize = glsl.LIQUID_N;

pub const WATER_SHORE: u8 = glsl.WATER_SHORE;
pub const WATER_DEEP_AT: f32 = 11.0;
pub const WATER_WET_OUT: f32 = 3.4;

/// THE RAW GL BLEND ENUMS, NAMED ONCE: `rl.gl.rlSetBlendFactors` takes them as bare ints.
pub const GL_ZERO: i32 = 0;
pub const GL_ONE: i32 = 1;
pub const GL_SRC_ALPHA: i32 = 0x0302;
pub const GL_ONE_MINUS_SRC_ALPHA: i32 = 0x0303;
pub const GL_FUNC_ADD: i32 = 0x8006;

pub const SUN_DIR = daynight.ANCHOR_DIR;

pub var sun: rl.Vector3 = SUN_DIR;
pub var sunReach: f32 = daynight.reachOf(SUN_DIR);

pub const KEY_HOT: f32 = 1.72;
pub const OUT_GAMMA: f32 = 2.2;

comptime {
    // The FS is ~30 KB of GLSL and a scan of it costs one branch a byte.
    @setEvalBranchQuota(200000);
    if (std.mem.indexOf(u8, glsl.sceneFS, "keyCol*diff*1.72*") == null)
        @compileError("gfx: the scene shader's key is no longer 1.72 — `KEY_HOT` and every solved albedo have parted company with it");
    if (std.mem.indexOf(u8, glsl.sceneFS, "vec3(1.0/2.2)") == null)
        @compileError("gfx: the scene shader no longer gammas at 1/2.2 — `OUT_GAMMA` has parted company with it");
}

/// What an authored albedo BYTE (0..255) comes up as ON SCREEN, in the same units.
pub fn screenOf(albedo: f32) f32 {
    return 255.0 * std.math.pow(f32, mathx.clampF(albedo / 255.0 * KEY_HOT, 0, 1), 1.0 / OUT_GAMMA);
}

pub fn albedoFor(screen: f32) f32 {
    return std.math.pow(f32, mathx.clampF(screen, 0, 255) / 255.0, OUT_GAMMA) / KEY_HOT * 255.0;
}

pub fn screenOfColor(c: rl.Color) f32 {
    const mean = (@as(f32, @floatFromInt(c.r)) + @as(f32, @floatFromInt(c.g)) + @as(f32, @floatFromInt(c.b))) / 3.0;
    return screenOf(mean);
}

pub const SHADOWMAP_RES = 8192;
pub const SHADOW_ORTHO = 108.0;
/// The widest the box may open, for the editor zoomed out over a whole map (`worldfmt.MAX_DECLARED_HALF` a side). 8192 over 1024 m is 12.5 cm a texel: a pillar still lays a shadow, a fern's is gone.
pub const SHADOW_SPAN_MAX = 1024.0;
const SUN_DIST = 120.0;
const SHADOW_DEPTH = 0.78;
const SHADOW_NEAR = SUN_DIST - SHADOW_ORTHO * SHADOW_DEPTH;

pub var shadowSpan: f32 = SHADOW_ORTHO;

const HAZE_DENSITY: f32 = 0.013;
const HAZE_STORM: f32 = 3.10;
/// Soup is DENSITY ALONE — no palette move, no banks. 6.0 so `soup=1` lands exactly on the debug Fog: Soup override.
pub const HAZE_SOUP_D: f32 = 6.0;

pub fn hazeDensityOf(wet: f32, fogK: f32, spore: f32, ember: f32, soup: f32) f32 {
    return HAZE_DENSITY * (1.0 + (HAZE_STORM - 1.0) * mathx.clampF(wet, 0, 1)) *
        (1.0 + (daynight.HAZE_SPORE_D - 1.0) * mathx.clampF(spore, 0, 1)) *
        (1.0 + (daynight.HAZE_EMBER_D - 1.0) * mathx.clampF(ember, 0, 1)) *
        (1.0 + (HAZE_SOUP_D - 1.0) * mathx.clampF(soup, 0, 1)) * mathx.maxF(fogK, 0);
}

/// The distance at which the haze is half the sky, from the shader's `1 - exp(-d*dist)`.
pub fn hazeHalfM(density: f32) f32 {
    if (density <= 0) return std.math.inf(f32);
    return @log(2.0) / density;
}

pub const MAX_LIGHTS = 16;
comptime {
    @setEvalBranchQuota(200_000); // scanning a ~9 KB shader source three times at comptime
    std.debug.assert(MAX_LIGHTS == 16);
    std.debug.assert(std.mem.indexOf(u8, glsl.sceneFS, "lightPos[16]") != null);
    std.debug.assert(std.mem.indexOf(u8, glsl.sceneFS, "lightCol[16]") != null);
    std.debug.assert(std.mem.indexOf(u8, glsl.sceneFS, "lightRad[16]") != null);
    std.debug.assert(std.mem.indexOf(u8, glsl.sceneFS, "lightUnder[16]") != null);
}
pub const Light = struct {
    pos: rl.Vector3,
    col: rl.Vector3,
    radius: f32,
    /// How sheltered the FLAME is. A fire in a chamber does not light the hillside over it, and one on the hill does not light the chamber.
    under: f32 = 0,
};

pub const Sky = struct {
    shader: rl.Shader,
    loc_fwd: i32,
    loc_right: i32,
    loc_up: i32,
    loc_res: i32,
    loc_time: i32,
    loc_sun: i32,
    loc_moon: i32,
    loc_stars: i32,
    loc_pal: [PAL_FIELDS.len]i32,

    /// The palette fields the sky colours come off, IN UNIFORM ORDER — the one place the two lists are tied together, so a renamed palette field is a compile error instead of a colour that stops arriving. AND THE COUNT IS THIS LIST'S.
    const PAL_FIELDS = [_][:0]const u8{ "skyLow", "skyMid", "skyHigh", "skyBank", "skyGlow", "skyDisc", "cloudDark", "cloudLit" };
    comptime {
        for (PAL_FIELDS) |name| {
            if (!@hasField(daynight.Palette, name)) @compileError("gfx.Sky: daynight.Palette has no `" ++ name ++ "`");
        }
    }

    pub fn init() Sky {
        const sh = rl.loadShaderFromMemory(glsl.skyVS, glsl.skyFS) catch @panic("sky shader");
        var pal: [PAL_FIELDS.len]i32 = undefined;
        for (PAL_FIELDS, 0..) |name, i| pal[i] = rl.getShaderLocation(sh, name);
        var out = Sky{
            .shader = sh,
            .loc_fwd = rl.getShaderLocation(sh, "camFwd"),
            .loc_right = rl.getShaderLocation(sh, "camRightS"),
            .loc_up = rl.getShaderLocation(sh, "camUpS"),
            .loc_res = rl.getShaderLocation(sh, "resolution"),
            .loc_time = rl.getShaderLocation(sh, "uTime"),
            .loc_sun = rl.getShaderLocation(sh, "sunDir"),
            .loc_moon = rl.getShaderLocation(sh, "moonDir"),
            .loc_stars = rl.getShaderLocation(sh, "stars"),
            .loc_pal = pal,
        };
        out.setHour(daynight.SHOT_HOUR, 0, 0, 0);
        return out;
    }

    pub fn setHour(self: *Sky, hour: f32, wet: f32, spore: f32, ember: f32) void {
        const p = daynight.smolder(daynight.bloom(daynight.overcast(daynight.paletteAt(hour), wet), spore), ember);
        var s = daynight.sunDir(hour);
        var m = daynight.moonDir(hour);
        rl.setShaderValue(self.shader, self.loc_sun, &s, .vec3);
        rl.setShaderValue(self.shader, self.loc_moon, &m, .vec3);
        var st = p.stars;
        rl.setShaderValue(self.shader, self.loc_stars, &st, .float);
        inline for (PAL_FIELDS, 0..) |name, i| {
            var c = @field(p, name);
            rl.setShaderValue(self.shader, self.loc_pal[i], &c, .vec3);
        }
    }

    pub fn draw(self: *Sky, cam: rl.Camera3D) void {
        const w = rl.getScreenWidth();
        const h = rl.getScreenHeight();
        var t: f32 = @floatCast(rl.getTime());
        rl.setShaderValue(self.shader, self.loc_time, &t, .float);
        const fwd = norm3(v3(cam.target.x - cam.position.x, cam.target.y - cam.position.y, cam.target.z - cam.position.z));
        const right = norm3(cross(fwd, cam.up));
        const up = cross(right, fwd);
        const tanF = @tan(mathx.radians(cam.fovy) * 0.5);
        const aspect = @as(f32, @floatFromInt(w)) / @as(f32, @floatFromInt(h));
        var f = fwd;
        var r = v3(right.x * tanF * aspect, right.y * tanF * aspect, right.z * tanF * aspect);
        var u = v3(up.x * tanF, up.y * tanF, up.z * tanF);
        rl.setShaderValue(self.shader, self.loc_fwd, &f, .vec3);
        rl.setShaderValue(self.shader, self.loc_right, &r, .vec3);
        rl.setShaderValue(self.shader, self.loc_up, &u, .vec3);
        var res = rl.Vector2{ .x = @floatFromInt(w), .y = @floatFromInt(h) };
        rl.setShaderValue(self.shader, self.loc_res, &res, .vec2);
        rl.beginShaderMode(self.shader);
        rl.drawRectangle(0, 0, w, h, rl.Color.white);
        rl.endShaderMode();
    }
};

pub const Vignette = struct {
    tex: rl.Texture2D,

    pub fn init() Vignette {
        const W = 256;
        const H = 256;
        const START = 0.62; // radius (0=centre, 1=edge-midpoint, ~1.41=corner) where the fade BEGINS — big clean centre
        const ENDR = 1.34;
        const MAX_A: f32 = 120.0;
        var img = rl.genImageColor(W, H, rl.Color.init(0, 0, 0, 0));
        var y: i32 = 0;
        while (y < H) : (y += 1) {
            var x: i32 = 0;
            while (x < W) : (x += 1) {
                const nx = (@as(f32, @floatFromInt(x)) / (W - 1)) * 2.0 - 1.0;
                const ny = (@as(f32, @floatFromInt(y)) / (H - 1)) * 2.0 - 1.0;
                const r = @sqrt(nx * nx + ny * ny);
                const t = mathx.smoothstep(START, ENDR, r);
                const a = mathx.u8f(t * MAX_A);
                rl.imageDrawPixel(&img, x, y, rl.Color.init(10, 16, 28, a));
            }
        }
        const tex = rl.loadTextureFromImage(img) catch @panic("vignette");
        rl.unloadImage(img);
        rl.setTextureFilter(tex, .bilinear);
        return .{ .tex = tex };
    }

    pub fn draw(self: *const Vignette) void {
        const src = rl.Rectangle{ .x = 0, .y = 0, .width = @floatFromInt(self.tex.width), .height = @floatFromInt(self.tex.height) };
        const dst = rl.Rectangle{ .x = 0, .y = 0, .width = @floatFromInt(rl.getScreenWidth()), .height = @floatFromInt(rl.getScreenHeight()) };
        rl.drawTexturePro(self.tex, src, dst, rl.Vector2{ .x = 0, .y = 0 }, 0, rl.Color.white);
    }
};

pub const RETRO_COUNT = RETRO_FILTERS.len;
pub const RETRO_EPS: f32 = 0.001;
pub const RF_PIXELATE = 0;
pub const RF_CHROMA = 1;
pub const RF_POSTERIZE = 2;
pub const RF_DITHER = 3;
pub const RF_GAMEBOY = 4;
pub const RF_CGA = 5;
pub const RF_PALETTE = 6;
pub const RF_SEPIA = 7;
pub const RF_MONO = 8;
pub const RF_AMBER = 9;
pub const RF_EDGES = 10;
pub const RF_SCANLINES = 11;
pub const RF_CURVE = 12;
pub const RF_VHS = 13;
pub const RF_GRAIN = 14;

// SINGLE SOURCE OF TRUTH — one row per filter in RF_* index order; the menu labels, uniform names, and owner-tuned launch defaults are DERIVED at comptime so they can't drift out of positional lockstep.
const RetroFilter = struct { name: [:0]const u8, uniform: [:0]const u8, default: f32 };
const RETRO_FILTERS = [_]RetroFilter{
    .{ .name = "Pixelate", .uniform = "fPixelate", .default = 0.20 },
    .{ .name = "Chroma Fringe", .uniform = "fChroma", .default = 0.20 },
    .{ .name = "Posterize", .uniform = "fPosterize", .default = 0.40 },
    .{ .name = "Dither", .uniform = "fDither", .default = 0.56 },
    .{ .name = "Game Boy", .uniform = "fGameBoy", .default = 0.0 },
    .{ .name = "CGA", .uniform = "fCGA", .default = 0.07 },
    .{ .name = "Palette 16", .uniform = "fPalette", .default = 0.07 },
    .{ .name = "Sepia", .uniform = "fSepia", .default = 0.05 },
    .{ .name = "Mono", .uniform = "fMono", .default = 0.0 },
    .{ .name = "Amber CRT", .uniform = "fAmber", .default = 0.0 },
    .{ .name = "Ink Edges", .uniform = "fEdges", .default = 0.0 },
    .{ .name = "Scanlines", .uniform = "fScanlines", .default = 0.0 },
    .{ .name = "CRT Curve", .uniform = "fCurve", .default = 0.0 },
    .{ .name = "VHS", .uniform = "fVHS", .default = 0.0 },
    .{ .name = "Film Grain", .uniform = "fGrain", .default = 0.0 },
};
pub const RETRO_NAMES = blk: {
    var out: [RETRO_COUNT][:0]const u8 = undefined;
    for (&out, RETRO_FILTERS) |*o, f| o.* = f.name;
    break :blk out;
};
const RETRO_UNIFORMS = blk: {
    var out: [RETRO_COUNT][:0]const u8 = undefined;
    for (&out, RETRO_FILTERS) |*o, f| o.* = f.uniform;
    break :blk out;
};
pub const RETRO_DEFAULTS = blk: {
    var out: [RETRO_COUNT]f32 = undefined;
    for (&out, RETRO_FILTERS) |*o, f| o.* = f.default;
    break :blk out;
};

comptime {
    const PINS = [_]struct { i: usize, u: [:0]const u8 }{
        .{ .i = RF_PIXELATE, .u = "fPixelate" },
        .{ .i = RF_CHROMA, .u = "fChroma" },
        .{ .i = RF_POSTERIZE, .u = "fPosterize" },
        .{ .i = RF_DITHER, .u = "fDither" },
        .{ .i = RF_GAMEBOY, .u = "fGameBoy" },
        .{ .i = RF_CGA, .u = "fCGA" },
        .{ .i = RF_PALETTE, .u = "fPalette" },
        .{ .i = RF_SEPIA, .u = "fSepia" },
        .{ .i = RF_MONO, .u = "fMono" },
        .{ .i = RF_AMBER, .u = "fAmber" },
        .{ .i = RF_EDGES, .u = "fEdges" },
        .{ .i = RF_SCANLINES, .u = "fScanlines" },
        .{ .i = RF_CURVE, .u = "fCurve" },
        .{ .i = RF_VHS, .u = "fVHS" },
        .{ .i = RF_GRAIN, .u = "fGrain" },
    };
    std.debug.assert(PINS.len == RETRO_COUNT);
    for (PINS, 0..) |row, k| {
        std.debug.assert(row.i == k);
        std.debug.assert(std.mem.eql(u8, RETRO_UNIFORMS[row.i], row.u));
    }
}

pub const Preset = struct { idx: usize, val: f32 };
pub const PRESET_PS1 = [_]Preset{ .{ .idx = RF_PIXELATE, .val = 0.35 }, .{ .idx = RF_DITHER, .val = 0.55 }, .{ .idx = RF_POSTERIZE, .val = 0.25 } };
pub const PRESET_CRT = [_]Preset{ .{ .idx = RF_SCANLINES, .val = 0.6 }, .{ .idx = RF_CHROMA, .val = 0.45 }, .{ .idx = RF_CURVE, .val = 0.55 }, .{ .idx = RF_GRAIN, .val = 0.25 } };
pub const PRESET_VHS = [_]Preset{ .{ .idx = RF_VHS, .val = 0.65 }, .{ .idx = RF_CHROMA, .val = 0.55 }, .{ .idx = RF_GRAIN, .val = 0.35 }, .{ .idx = RF_SEPIA, .val = 0.15 } };
pub const PRESET_GB = [_]Preset{ .{ .idx = RF_GAMEBOY, .val = 1.0 }, .{ .idx = RF_PIXELATE, .val = 0.45 }, .{ .idx = RF_DITHER, .val = 0.4 } };

pub const Retro = struct {
    shader: rl.Shader,
    rt: rl.RenderTexture2D,
    locs: [RETRO_COUNT]i32,
    loc_time: i32,
    values: [RETRO_COUNT]f32 = RETRO_DEFAULTS,

    pub fn init(w: i32, h: i32) Retro {
        const sh = rl.loadShaderFromMemory(glsl.skyVS, glsl.retroFS) catch @panic("retro shader");
        var res = rl.Vector2{ .x = @floatFromInt(w), .y = @floatFromInt(h) };
        rl.setShaderValue(sh, rl.getShaderLocation(sh, "resolution"), &res, .vec2);
        var locs: [RETRO_COUNT]i32 = undefined;
        for (RETRO_UNIFORMS, 0..) |name, i| locs[i] = rl.getShaderLocation(sh, name);
        return .{
            .shader = sh,
            .rt = rl.loadRenderTexture(w, h) catch @panic("retro rt"),
            .locs = locs,
            .loc_time = rl.getShaderLocation(sh, "time"),
        };
    }

    pub fn resize(self: *Retro, w: i32, h: i32) void {
        if (w <= 0 or h <= 0) return;
        if (self.rt.texture.width == w and self.rt.texture.height == h) return;
        rl.unloadRenderTexture(self.rt);
        self.rt = rl.loadRenderTexture(w, h) catch @panic("retro rt");
        var res = rl.Vector2{ .x = @floatFromInt(w), .y = @floatFromInt(h) };
        rl.setShaderValue(self.shader, rl.getShaderLocation(self.shader, "resolution"), &res, .vec2);
    }

    pub fn anyActive(self: *const Retro) bool {
        for (self.values) |v| if (v > RETRO_EPS) return true;
        return false;
    }

    pub fn allOff(self: *Retro) void {
        self.values = [_]f32{0} ** RETRO_COUNT;
    }

    pub fn applyPreset(self: *Retro, preset: []const Preset) void {
        self.allOff();
        for (preset) |p| self.values[p.idx] = p.val;
    }

    pub fn begin(self: *Retro) bool {
        if (!self.anyActive()) return false;
        rl.beginTextureMode(self.rt);
        return true;
    }

    pub fn end(self: *Retro) void {
        rl.endTextureMode();
        var t: f32 = @floatCast(rl.getTime());
        rl.setShaderValue(self.shader, self.loc_time, &t, .float);
        for (self.locs, 0..) |loc, i| {
            var v = self.values[i];
            rl.setShaderValue(self.shader, loc, &v, .float);
        }
        const w: f32 = @floatFromInt(self.rt.texture.width);
        const h: f32 = @floatFromInt(self.rt.texture.height);
        rl.beginShaderMode(self.shader);
        rl.drawTexturePro(
            self.rt.texture,
            .{ .x = 0, .y = 0, .width = w, .height = -h },
            .{ .x = 0, .y = 0, .width = w, .height = h },
            .{ .x = 0, .y = 0 },
            0,
            rl.Color.white,
        );
        rl.endShaderMode();
    }
};

fn loadFieldTexture(n: i32, filter: rl.TextureFilter) rl.Texture2D {
    const cells: usize = @intCast(n * n);
    const blank = std.heap.c_allocator.alloc(u8, cells) catch @panic("field texture");
    defer std.heap.c_allocator.free(blank);
    @memset(blank, 0);
    const img = rl.Image{
        .data = blank.ptr,
        .width = n,
        .height = n,
        .mipmaps = 1,
        .format = .uncompressed_grayscale,
    };
    const tex = rl.loadTextureFromImage(img) catch @panic("field texture");
    rl.setTextureFilter(tex, filter);
    rl.setTextureWrap(tex, .clamp);
    return tex;
}

fn loadShadowmap(res: i32) rl.RenderTexture2D {
    const fbo = rl.gl.rlLoadFramebuffer();
    const depthTex = rl.gl.rlLoadTextureDepth(res, res, false);
    rl.gl.rlFramebufferAttach(fbo, depthTex, 100, 100, 0);
    const fmt = rl.PixelFormat.uncompressed_grayscale;
    return .{
        .id = @intCast(fbo),
        .texture = .{ .id = 0, .width = res, .height = res, .mipmaps = 1, .format = fmt },
        .depth = .{ .id = @intCast(depthTex), .width = res, .height = res, .mipmaps = 1, .format = fmt },
    };
}

const dot3 = mathx.dotV;

fn lightBasis() struct { fwd: rl.Vector3, right: rl.Vector3, up: rl.Vector3 } {
    const fwd = mathx.normV(mathx.scaleV(sun, -1));
    var right = mathx.crossV(v3(0, 0, -1), fwd);
    if (mathx.lenV(right) < 1e-4) right = mathx.crossV(v3(1, 0, 0), fwd);
    right = mathx.normV(right);
    return .{ .fwd = fwd, .right = right, .up = mathx.normV(mathx.crossV(fwd, right)) };
}

pub const Scene = struct {
    shader: rl.Shader,
    depthShader: rl.Shader,
    shadowMap: rl.RenderTexture2D,
    lightVP: rl.Matrix,
    loc_ground: i32,
    loc_lightVP: i32,
    loc_shadowBias: i32,
    loc_camPos: i32,
    loc_windAmt: i32,
    loc_time: i32,
    loc_flash: i32,
    loc_frost: i32,
    loc_fade: i32,
    loc_lightPos: i32,
    loc_lightCol: i32,
    loc_lightRad: i32,
    loc_lightUnder: i32 = -1,
    loc_nLights: i32,
    loc_sun: i32,
    loc_key: i32,
    loc_ambGround: i32,
    loc_ambSky: i32,
    loc_haze: i32,
    loc_hazeBank: i32,
    loc_keyAmt: i32,
    loc_hazeD: i32,
    loc_hazeScale: i32,
    soilTex: rl.Texture2D,
    soilCovTex: rl.Texture2D,
    soilEdgeTex: rl.Texture2D,
    caveCovTex: rl.Texture2D = undefined,
    caveRoofTex: rl.Texture2D = undefined,
    loc_caveOn: i32 = -1,
    loc_caveHalf: i32 = -1,
    loc_caveBase: i32 = -1,
    loc_soilOn: i32,
    loc_soilHalf: i32,
    loc_soilCell: i32,
    waterTex: rl.Texture2D,
    waterEdgeTex: rl.Texture2D,
    loc_waterOn: i32,
    loc_waterHalf: i32,
    loc_waterCell: i32,
    loc_waterSheet: i32,
    loc_liquidTone: i32,
    saved_near: @TypeOf(rl.gl.rlGetCullDistanceNear()) = 0,
    saved_far: @TypeOf(rl.gl.rlGetCullDistanceFar()) = 0,

    pub fn init() Scene {
        const shader = rl.loadShaderFromMemory(glsl.sceneVS, glsl.sceneFS) catch @panic("scene shader");
        const depthShader = rl.loadShaderFromMemory(glsl.depthVS, glsl.depthFS) catch @panic("depth shader");
        var slotShadow = SLOT_SHADOW;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "shadowMap"), &slotShadow, .int);
        var res: i32 = SHADOWMAP_RES;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "shadowMapResolution"), &res, .int);
        var slotSoil = SLOT_SOIL;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "soilMap"), &slotSoil, .int);
        var slotWater = SLOT_WATER;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "waterMap"), &slotWater, .int);
        var slotSoilCov = SLOT_SOILCOV;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "soilCovMap"), &slotSoilCov, .int);
        var slotSoilEdge = SLOT_SOILEDGE;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "soilEdgeMap"), &slotSoilEdge, .int);
        var slotWaterEdge = SLOT_WATEREDGE;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "waterEdgeMap"), &slotWaterEdge, .int);
        var slotCaveCov = SLOT_CAVECOV;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "caveCovMap"), &slotCaveCov, .int);
        var slotCaveRoof = SLOT_CAVEROOF;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "caveRoofMap"), &slotCaveRoof, .int);
        var waterOff: i32 = 0;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "waterOn"), &waterOff, .int);
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "waterSheet"), &waterOff, .int);
        var windOff: f32 = 0;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "windAmt"), &windOff, .float);
        var flashOff: f32 = 0;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "hitFlash"), &flashOff, .float);
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "frost"), &flashOff, .float);
        var fadeOff: f32 = 1;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "fade"), &fadeOff, .float);
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "hazeScale"), &fadeOff, .float);
        var noLights: i32 = 0;
        rl.setShaderValue(shader, rl.getShaderLocation(shader, "nLights"), &noLights, .int);
        var out = Scene{
            .shader = shader,
            .depthShader = depthShader,
            .shadowMap = loadShadowmap(SHADOWMAP_RES),
            .soilTex = loadFieldTexture(SOIL_N, .point),
            .soilCovTex = loadFieldTexture(SOIL_N, .bilinear),
            .soilEdgeTex = loadFieldTexture(SOIL_N, .point),
            .caveCovTex = loadFieldTexture(CAVE_N, .bilinear),
            .caveRoofTex = loadFieldTexture(CAVE_N, .bilinear),
            .loc_caveOn = rl.getShaderLocation(shader, "caveOn"),
            .loc_caveHalf = rl.getShaderLocation(shader, "caveHalf"),
            .loc_caveBase = rl.getShaderLocation(shader, "caveBase"),
            .loc_soilOn = rl.getShaderLocation(shader, "soilOn"),
            .loc_soilHalf = rl.getShaderLocation(shader, "soilHalf"),
            .loc_soilCell = rl.getShaderLocation(shader, "soilCell"),
            .waterTex = loadFieldTexture(WATER_N, .bilinear),
            .waterEdgeTex = loadFieldTexture(WATER_N, .point),
            .loc_waterOn = rl.getShaderLocation(shader, "waterOn"),
            .loc_waterHalf = rl.getShaderLocation(shader, "waterHalf"),
            .loc_waterCell = rl.getShaderLocation(shader, "waterCell"),
            .loc_waterSheet = rl.getShaderLocation(shader, "waterSheet"),
            .loc_liquidTone = rl.getShaderLocation(shader, "liquidTone"),
            .lightVP = rl.math.matrixIdentity(),
            .loc_ground = rl.getShaderLocation(shader, "groundMode"),
            .loc_lightVP = rl.getShaderLocation(shader, "lightVP"),
            .loc_shadowBias = rl.getShaderLocation(shader, "shadowBias"),
            .loc_camPos = rl.getShaderLocation(shader, "camPos"),
            .loc_windAmt = rl.getShaderLocation(shader, "windAmt"),
            .loc_time = rl.getShaderLocation(shader, "uTime"),
            .loc_flash = rl.getShaderLocation(shader, "hitFlash"),
            .loc_frost = rl.getShaderLocation(shader, "frost"),
            .loc_fade = rl.getShaderLocation(shader, "fade"),
            .loc_lightPos = rl.getShaderLocation(shader, "lightPos"),
            .loc_lightCol = rl.getShaderLocation(shader, "lightCol"),
            .loc_lightRad = rl.getShaderLocation(shader, "lightRad"),
            .loc_lightUnder = rl.getShaderLocation(shader, "lightUnder"),
            .loc_nLights = rl.getShaderLocation(shader, "nLights"),
            .loc_sun = rl.getShaderLocation(shader, "sunDir"),
            .loc_key = rl.getShaderLocation(shader, "keyCol"),
            .loc_ambGround = rl.getShaderLocation(shader, "ambGround"),
            .loc_ambSky = rl.getShaderLocation(shader, "ambSky"),
            .loc_haze = rl.getShaderLocation(shader, "hazeColor"),
            .loc_hazeBank = rl.getShaderLocation(shader, "hazeBank"),
            .loc_keyAmt = rl.getShaderLocation(shader, "keyAmt"),
            .loc_hazeD = rl.getShaderLocation(shader, "hazeDensity"),
            .loc_hazeScale = rl.getShaderLocation(shader, "hazeScale"),
        };
        out.setHour(daynight.SHOT_HOUR, 0, 1.0, 0, 0, 0);
        return out;
    }

    /// THE STORM IS A LAYER ON TOP (`daynight.overcast`). `wet` is `weather.Weather.rain()`, 0 leaving the hour's palette untouched; `fogK` is the DEBUG haze override, 1 in the game; `spore` turns the distance PEACH and shortens it; `ember` turns it to SMOKE and shortens it less; `soup` only shortens it.
    pub fn setHour(self: *Scene, hour: f32, wet: f32, fogK: f32, spore: f32, ember: f32, soup: f32) void {
        const p = daynight.smolder(daynight.bloom(daynight.overcast(daynight.paletteAt(hour), wet), spore), ember);
        sun = daynight.keyDir(hour);
        sunReach = daynight.shadowReach(hour);
        var d = sun;
        rl.setShaderValue(self.shader, self.loc_sun, &d, .vec3);
        const dim = daynight.keyDim(hour);
        var key = mathx.scaleV(p.key, dim);
        rl.setShaderValue(self.shader, self.loc_key, &key, .vec3);
        var ag = p.ambGround;
        rl.setShaderValue(self.shader, self.loc_ambGround, &ag, .vec3);
        var as_ = p.ambSky;
        rl.setShaderValue(self.shader, self.loc_ambSky, &as_, .vec3);
        var hz = p.haze;
        rl.setShaderValue(self.shader, self.loc_haze, &hz, .vec3);
        var hb = p.hazeBank;
        rl.setShaderValue(self.shader, self.loc_hazeBank, &hb, .vec3);
        var ka = daynight.keyAmt(p) * dim;
        rl.setShaderValue(self.shader, self.loc_keyAmt, &ka, .float);
        var density: f32 = hazeDensityOf(wet, fogK, spore, ember, soup);
        rl.setShaderValue(self.shader, self.loc_hazeD, &density, .float);
    }

    pub fn beginShadowPass(self: *Scene, focus: rl.Vector3, span: f32) void {
        shadowSpan = mathx.clampF(span, SHADOW_ORTHO, SHADOW_SPAN_MAX);
        const dist = SHADOW_NEAR + shadowSpan * SHADOW_DEPTH;
        const t = shadowSpan / @as(f32, SHADOWMAP_RES);
        const b = lightBasis();
        const a0 = @round(dot3(focus, b.right) / t) * t;
        const a1 = @round(dot3(focus, b.up) / t) * t;
        const a2 = dot3(focus, b.fwd);
        const f = mathx.addV(mathx.addV(mathx.scaleV(b.right, a0), mathx.scaleV(b.up, a1)), mathx.scaleV(b.fwd, a2));
        const cam = rl.Camera3D{
            .position = v3(f.x + sun.x * dist, f.y + sun.y * dist, f.z + sun.z * dist),
            .target = f,
            .up = b.up,
            .fovy = shadowSpan,
            .projection = .orthographic,
        };
        self.saved_near = rl.gl.rlGetCullDistanceNear();
        self.saved_far = rl.gl.rlGetCullDistanceFar();
        rl.gl.rlSetClipPlanes(SHADOW_NEAR, dist + shadowSpan * SHADOW_DEPTH);
        rl.beginTextureMode(self.shadowMap);
        rl.clearBackground(rl.Color.white);
        rl.beginMode3D(cam);
        self.lightVP = rl.math.matrixMultiply(rl.gl.rlGetMatrixModelview(), rl.gl.rlGetMatrixProjection());
    }

    pub fn endShadowPass(self: *Scene) void {
        rl.endMode3D();
        rl.endTextureMode();
        rl.gl.rlSetClipPlanes(self.saved_near, self.saved_far);
    }

    pub fn bind(self: *Scene, camPos: rl.Vector3) void {
        rl.gl.rlActiveTextureSlot(SLOT_SHADOW);
        rl.gl.rlEnableTexture(self.shadowMap.depth.id);
        rl.gl.rlActiveTextureSlot(0);
        self.bindSoil();
        rl.setShaderValueMatrix(self.shader, self.loc_lightVP, self.lightVP);
        // The shader's bias is in METRES; hand it the slab to divide by and the box's own texel, both of which open with the span.
        var bias = [2]f32{ 1.0 / (shadowSpan * SHADOW_DEPTH * 2.0), 2.0 * shadowSpan / @as(f32, SHADOWMAP_RES) };
        rl.setShaderValue(self.shader, self.loc_shadowBias, &bias, .vec2);
        var cp = camPos;
        rl.setShaderValue(self.shader, self.loc_camPos, &cp, .vec3);
        var t: f32 = @floatCast(rl.getTime());
        rl.setShaderValue(self.shader, self.loc_time, &t, .float);
    }

    /// TAKE CAST SHADOWS OFF the draws that follow, until the next `bind`. The translate ALONE left a live 2 m box at the origin whose fragments still passed the shader's in-range test; the zero scale collapses every world point out of range.
    pub fn shadowsOff(self: *Scene) void {
        const kill = rl.math.matrixMultiply(rl.math.matrixScale(0, 0, 0), rl.math.matrixTranslate(0, 0, 5));
        rl.setShaderValueMatrix(self.shader, self.loc_lightVP, kill);
    }

    pub fn setLights(self: *Scene, lights: []const Light) void {
        var pos: [MAX_LIGHTS * 3]f32 = undefined;
        var col: [MAX_LIGHTS * 3]f32 = undefined;
        var rad: [MAX_LIGHTS]f32 = undefined;
        var under: [MAX_LIGHTS]f32 = undefined;
        const n = @min(lights.len, MAX_LIGHTS);
        for (lights[0..n], 0..) |l, i| {
            pos[i * 3 + 0] = l.pos.x;
            pos[i * 3 + 1] = l.pos.y;
            pos[i * 3 + 2] = l.pos.z;
            col[i * 3 + 0] = l.col.x;
            col[i * 3 + 1] = l.col.y;
            col[i * 3 + 2] = l.col.z;
            rad[i] = l.radius;
            under[i] = l.under;
        }
        var ni: i32 = @intCast(n);
        rl.setShaderValue(self.shader, self.loc_nLights, &ni, .int);
        if (n == 0) return;
        rl.setShaderValueV(self.shader, self.loc_lightPos, &pos, .vec3, ni);
        rl.setShaderValueV(self.shader, self.loc_lightCol, &col, .vec3, ni);
        rl.setShaderValueV(self.shader, self.loc_lightRad, &rad, .float, ni);
        rl.setShaderValueV(self.shader, self.loc_lightUnder, &under, .float, ni);
    }

    pub fn setGround(self: *Scene, on: bool) void {
        var m: i32 = if (on) 1 else 0;
        rl.setShaderValue(self.shader, self.loc_ground, &m, .int);
    }

    pub fn setWater(self: *Scene, field: []const u8, edge: []const u8, half: f32, any: bool) void {
        const n: usize = @intCast(WATER_N);
        std.debug.assert(field.len == n * n);
        std.debug.assert(edge.len == field.len);
        rl.updateTexture(self.waterTex, field.ptr);
        rl.updateTexture(self.waterEdgeTex, edge.ptr);
        var on: i32 = if (any) 1 else 0;
        rl.setShaderValue(self.shader, self.loc_waterOn, &on, .int);
        var h = half;
        rl.setShaderValue(self.shader, self.loc_waterHalf, &h, .float);
        var cell = fieldCell(half, WATER_N);
        rl.setShaderValue(self.shader, self.loc_waterCell, &cell, .float);
    }

    pub fn setWaterSheet(self: *Scene, on: bool, tones: [LIQUID_N * 3]rl.Vector3) void {
        var v: i32 = if (on) 1 else 0;
        rl.setShaderValue(self.shader, self.loc_waterSheet, &v, .int);
        if (!on) return;
        var t = tones;
        rl.setShaderValueV(self.shader, self.loc_liquidTone, &t, .vec3, LIQUID_N * 3);
    }

    var soilEdgeDilated: [@as(usize, @intCast(SOIL_N)) * @as(usize, @intCast(SOIL_N))]u8 = undefined;

    pub fn dilateEdges(out: []u8, n: usize, ids: []const u8, edge: []const u8) []const u8 {
        @memcpy(out, edge);
        for (0..n) |z| {
            for (0..n) |x| {
                const i = z * n + x;
                if (ids[i] != 0) continue;
                const nb = [4]?usize{
                    if (x > 0) i - 1 else null,
                    if (x + 1 < n) i + 1 else null,
                    if (z > 0) i - n else null,
                    if (z + 1 < n) i + n else null,
                };
                for (nb) |maybe| {
                    const j = maybe orelse continue;
                    if (ids[j] == 0) continue;
                    out[i] = edge[j];
                    break;
                }
            }
        }
        return out;
    }

    pub fn setSoil(self: *Scene, ids: []const u8, cov: []const u8, edge: []const u8, half: f32) void {
        const n: usize = @intCast(SOIL_N);
        std.debug.assert(ids.len == n * n);
        std.debug.assert(cov.len == ids.len);
        std.debug.assert(edge.len == ids.len);
        rl.updateTexture(self.soilTex, ids.ptr);
        rl.updateTexture(self.soilCovTex, cov.ptr);
        rl.updateTexture(self.soilEdgeTex, dilateEdges(&soilEdgeDilated, n, ids, edge).ptr);
        var painted: i32 = 0;
        for (ids) |v| {
            if (v != 0) {
                painted = 1;
                break;
            }
        }
        rl.setShaderValue(self.shader, self.loc_soilOn, &painted, .int);
        var h = half;
        rl.setShaderValue(self.shader, self.loc_soilHalf, &h, .float);
        var cell = fieldCell(half, SOIL_N);
        rl.setShaderValue(self.shader, self.loc_soilCell, &cell, .float);
    }

    /// `cov` is coverage ALREADY MULTIPLIED by how much rock stands over the ceiling, so it falls to nothing at a mouth and the shader needs no terrain height of its own.
    pub fn setCave(self: *Scene, cov: []const u8, roof: []const u8, half: f32, base: f32, any: bool) void {
        const n: usize = @intCast(CAVE_N);
        std.debug.assert(cov.len == n * n);
        std.debug.assert(roof.len == cov.len);
        rl.updateTexture(self.caveCovTex, cov.ptr);
        rl.updateTexture(self.caveRoofTex, roof.ptr);
        var on: i32 = if (any) 1 else 0;
        rl.setShaderValue(self.shader, self.loc_caveOn, &on, .int);
        var h = half;
        rl.setShaderValue(self.shader, self.loc_caveHalf, &h, .float);
        var b = base;
        rl.setShaderValue(self.shader, self.loc_caveBase, &b, .float);
    }

    fn bindSoil(self: *Scene) void {
        rl.gl.rlActiveTextureSlot(SLOT_SOIL);
        rl.gl.rlEnableTexture(self.soilTex.id);
        rl.gl.rlActiveTextureSlot(SLOT_WATER);
        rl.gl.rlEnableTexture(self.waterTex.id);
        rl.gl.rlActiveTextureSlot(SLOT_SOILCOV);
        rl.gl.rlEnableTexture(self.soilCovTex.id);
        rl.gl.rlActiveTextureSlot(SLOT_SOILEDGE);
        rl.gl.rlEnableTexture(self.soilEdgeTex.id);
        rl.gl.rlActiveTextureSlot(SLOT_WATEREDGE);
        rl.gl.rlEnableTexture(self.waterEdgeTex.id);
        rl.gl.rlActiveTextureSlot(SLOT_CAVECOV);
        rl.gl.rlEnableTexture(self.caveCovTex.id);
        rl.gl.rlActiveTextureSlot(SLOT_CAVEROOF);
        rl.gl.rlEnableTexture(self.caveRoofTex.id);
        rl.gl.rlActiveTextureSlot(0);
    }

    pub fn setWind(self: *Scene, on: bool) void {
        var a: f32 = if (on) 1.0 else 0.0;
        rl.setShaderValue(self.shader, self.loc_windAmt, &a, .float);
    }

    pub fn setFlash(self: *Scene, amt: f32) void {
        var a = mathx.clampF(amt, 0, 1);
        rl.setShaderValue(self.shader, self.loc_flash, &a, .float);
    }

    pub fn setFrost(self: *Scene, amt: f32) void {
        var a = mathx.clampF(amt, 0, 1);
        rl.setShaderValue(self.shader, self.loc_frost, &a, .float);
    }

    /// A PER-DRAW share of the world's haze, 1 for everything but the birds. Paired like `beginFade`: whatever turns it down puts it back.
    pub fn setHaze(self: *Scene, amt: f32) void {
        var a = mathx.clampF(amt, 0, 1);
        rl.setShaderValue(self.shader, self.loc_hazeScale, &a, .float);
    }

    pub fn setFade(self: *Scene, amt: f32) void {
        var a = mathx.clampF(amt, 0, 1);
        rl.setShaderValue(self.shader, self.loc_fade, &a, .float);
    }

    pub fn beginFade(self: *Scene, amt: f32) void {
        self.setFade(amt);
        rl.gl.rlDisableDepthMask();
    }
    pub fn endFade(self: *Scene) void {
        rl.gl.rlEnableDepthMask();
        self.setFade(1);
    }
};

pub const Mat = enum(u8) { plain, stone, wood, cloth, steel, leather, skin, hide, plant, water, marble, flame, smoke, ember, bark, fog, gilt, rock, waterfall };
comptime {
    std.debug.assert(@intFromEnum(Mat.stone) == 1);
    std.debug.assert(@intFromEnum(Mat.wood) == 2);
    std.debug.assert(@intFromEnum(Mat.cloth) == 3);
    std.debug.assert(@intFromEnum(Mat.steel) == 4);
    std.debug.assert(@intFromEnum(Mat.leather) == 5);
    std.debug.assert(@intFromEnum(Mat.skin) == 6);
    std.debug.assert(@intFromEnum(Mat.hide) == 7);
    std.debug.assert(@intFromEnum(Mat.plant) == 8);
    std.debug.assert(@intFromEnum(Mat.water) == 9);
    std.debug.assert(@intFromEnum(Mat.marble) == 10);
    std.debug.assert(@intFromEnum(Mat.flame) == 11);
    std.debug.assert(@intFromEnum(Mat.smoke) == 12);
    std.debug.assert(@intFromEnum(Mat.ember) == 13);
    std.debug.assert(@intFromEnum(Mat.bark) == 14);
    std.debug.assert(@intFromEnum(Mat.fog) == 15);
    // GOLD IS NOT STEEL WITH A YELLOW ALBEDO: the steel branch answers with a near-white glint and a COOL sky fresnel, and gold under it reads as blued silver at every edge.
    std.debug.assert(@intFromEnum(Mat.gilt) == 16);
    std.debug.assert(@intFromEnum(Mat.rock) == 17);
    std.debug.assert(@intFromEnum(Mat.waterfall) == 18);
}

pub fn smokeAnim(originY: f32, phase01: f32) f32 {
    return @floor(originY) + mathx.clampF(phase01, 0, 0.999);
}

pub fn material(shader: rl.Shader, comptime what: []const u8) rl.Material {
    var mat = rl.loadMaterialDefault() catch @panic(what ++ " material");
    mat.shader = shader;
    return mat;
}

/// GL IS THE CALLING THREAD'S ALONE — a mesh built on a worker keeps its CPU arrays and is uploaded by `uploadAll`.
threadlocal var offMain = false;

var pool: std.Thread.Pool = undefined;
var poolUp = false;

/// Every worker's stack RESERVE is the exe header's (`build.zig` `STACK_SIZE`); this is only the first commit.
const POOL_STACK_COMMIT: usize = 4 * 1024 * 1024;

/// Mesh building on a worker pool. Jobs may not write shared state; `wait` leaves every mesh they built un-uploaded.
pub const Batch = struct {
    wg: std.Thread.WaitGroup = .{},
    caller: std.Thread.Id,

    pub fn begin() Batch {
        if (!poolUp) {
            // Half the logical CPUs: at all of them the main thread's own boot work ran 3.7x slow (26 ms of soil and water took 97).
            const jobs = @max(1, (std.Thread.getCpuCount() catch 2) / 2);
            pool.init(.{ .allocator = alloc, .stack_size = POOL_STACK_COMMIT, .n_jobs = jobs }) catch @panic("gfx: mesh pool");
            poolUp = true;
        }
        return .{ .caller = std.Thread.getCurrentId() };
    }

    pub fn spawn(self: *Batch, comptime func: anytype, args: std.meta.ArgsTuple(@TypeOf(func))) void {
        pool.spawnWg(&self.wg, struct {
            fn go(caller: std.Thread.Id, a: std.meta.ArgsTuple(@TypeOf(func))) void {
                offMain = std.Thread.getCurrentId() != caller;
                defer offMain = false;
                @call(.auto, func, a);
            }
        }.go, .{ self.caller, args });
    }

    pub fn wait(self: *Batch) void {
        pool.waitAndWork(&self.wg);
    }
};

fn holdsMesh(comptime T: type) bool {
    if (T == rl.Mesh or T == rl.Model) return true;
    return switch (@typeInfo(T)) {
        .@"struct" => |s| inline for (s.fields) |f| {
            if (holdsMesh(f.type)) break true;
        } else false,
        .array => |a| holdsMesh(a.child),
        .optional => |o| holdsMesh(o.child),
        .@"union" => |u| inline for (u.fields) |f| {
            if (holdsMesh(f.type)) @compileError("gfx.uploadAll cannot tell which arm of " ++ @typeName(T) ++ " holds a mesh");
        } else false,
        else => false,
    };
}

/// Uploads every mesh reachable BY VALUE from `p` that a `Batch` left on the CPU. Pointers are not followed.
pub fn uploadAll(p: anytype) void {
    const T = @TypeOf(p.*);
    if (comptime !holdsMesh(T)) return;
    if (T == rl.Mesh) {
        if (p.vboId == null) rl.uploadMesh(p, false);
        return;
    }
    if (T == rl.Model) {
        for (p.meshes[0..@intCast(p.meshCount)]) |*m| uploadAll(m);
        if (!rl.isModelValid(p.*)) @panic("gfx: a model came back from its upload without its buffers");
        return;
    }
    switch (@typeInfo(T)) {
        .@"struct" => |s| inline for (s.fields) |f| uploadAll(&@field(p, f.name)),
        .array => for (p) |*e| uploadAll(e),
        .optional => if (p.*) |*v| uploadAll(v),
        else => unreachable,
    }
}

pub const Builder = struct {
    pos: std.ArrayList(f32),
    nrm: std.ArrayList(f32),
    uv: std.ArrayList(f32),
    uv2: std.ArrayList(f32),
    col: std.ArrayList(u8),
    matf: f32 = 0,
    animY: f32 = 0,
    shapeN: f32 = 0,
    rounded: bool = false,

    pub fn figure() Builder {
        var b = init();
        b.rounded = true;
        return b;
    }

    pub fn init() Builder {
        return .{
            .pos = std.ArrayList(f32).init(alloc),
            .nrm = std.ArrayList(f32).init(alloc),
            .uv = std.ArrayList(f32).init(alloc),
            .uv2 = std.ArrayList(f32).init(alloc),
            .col = std.ArrayList(u8).init(alloc),
        };
    }

    pub fn setMat(self: *Builder, m: Mat) void {
        self.matf = @floatFromInt(@intFromEnum(m));
    }

    /// Every vertex colour so far pulled `t` of the way toward one tone; alpha keeps.
    pub fn wash(self: *Builder, toward: rl.Color, t: f32) void {
        var i: usize = 0;
        while (i + 3 < self.col.items.len) : (i += 4) {
            self.col.items[i] = washByte(self.col.items[i], toward.r, t);
            self.col.items[i + 1] = washByte(self.col.items[i + 1], toward.g, t);
            self.col.items[i + 2] = washByte(self.col.items[i + 2], toward.b, t);
        }
    }

    fn washByte(a: u8, b: u8, t: f32) u8 {
        const fa: f32 = @floatFromInt(a);
        const fb: f32 = @floatFromInt(b);
        return @intFromFloat(@round(@min(255.0, @max(0.0, fa + (fb - fa) * t))));
    }

    pub fn setAnimY(self: *Builder, y: f32) void {
        self.animY = y;
    }

    fn shapeOff(self: *Builder) rl.Vector2 {
        self.shapeN += 1;
        return .{ .x = self.shapeN * 3.71, .y = self.shapeN * 7.13 };
    }

    fn vert(self: *Builder, p: rl.Vector3, n: rl.Vector3, c: rl.Color, u: f32, v: f32) void {
        self.pos.appendSlice(&.{ p.x, p.y, p.z }) catch @panic("oom");
        self.nrm.appendSlice(&.{ n.x, n.y, n.z }) catch @panic("oom");
        self.uv.appendSlice(&.{ u, v }) catch @panic("oom");
        self.uv2.appendSlice(&.{ self.matf, self.animY }) catch @panic("oom");
        self.col.appendSlice(&.{ c.r, c.g, c.b, c.a }) catch @panic("oom");
    }

    fn quadUV(self: *Builder, a: rl.Vector3, b: rl.Vector3, c: rl.Vector3, d: rl.Vector3, n: rl.Vector3, col: rl.Color, ta: rl.Vector2, tb: rl.Vector2, tc: rl.Vector2, td: rl.Vector2) void {
        self.surface(.{ a, b, c, d }, .{ n, n, n, n }, col, .{ ta, tb, tc, td });
    }

    fn surface(self: *Builder, p: [4]rl.Vector3, n: [4]rl.Vector3, col: rl.Color, uv: [4]rl.Vector2) void {
        inline for (.{ 0, 1, 2, 0, 2, 3 }) |i| self.vert(p[i], n[i], col, uv[i].x, uv[i].y);
    }

    pub fn quadSmooth(self: *Builder, a: rl.Vector3, b: rl.Vector3, c: rl.Vector3, d: rl.Vector3, na: rl.Vector3, nb: rl.Vector3, nc: rl.Vector3, nd: rl.Vector3, col: rl.Color) void {
        self.vert(a, na, col, a.x, a.z);
        self.vert(b, nb, col, b.x, b.z);
        self.vert(c, nc, col, c.x, c.z);
        self.vert(a, na, col, a.x, a.z);
        self.vert(c, nc, col, c.x, c.z);
        self.vert(d, nd, col, d.x, d.z);
    }

    pub fn triSmooth(self: *Builder, a: rl.Vector3, b: rl.Vector3, c: rl.Vector3, na: rl.Vector3, nb: rl.Vector3, nc: rl.Vector3, col: rl.Color) void {
        self.vert(a, na, col, a.x, a.z);
        self.vert(b, nb, col, b.x, b.z);
        self.vert(c, nc, col, c.x, c.z);
    }

    pub fn triColored(self: *Builder, p: [3]rl.Vector3, n: [3]rl.Vector3, colors: [3]rl.Color) void {
        for (p, n, colors) |v, normal, col| self.vert(v, normal, col, v.x, v.z);
    }

    pub fn quadFade(self: *Builder, a: rl.Vector3, b: rl.Vector3, c: rl.Vector3, d: rl.Vector3, n: rl.Vector3, ab: rl.Color, cd: rl.Color) void {
        self.vert(a, n, ab, a.x, a.z);
        self.vert(b, n, ab, b.x, b.z);
        self.vert(c, n, cd, c.x, c.z);
        self.vert(a, n, ab, a.x, a.z);
        self.vert(c, n, cd, c.x, c.z);
        self.vert(d, n, cd, d.x, d.z);
    }

    pub fn quadFadeAnim(self: *Builder, a: rl.Vector3, b: rl.Vector3, c: rl.Vector3, d: rl.Vector3, n: rl.Vector3, ab: rl.Color, cd: rl.Color, animAB: f32, animCD: f32) void {
        const keep = self.animY;
        self.animY = animAB;
        self.vert(a, n, ab, a.x, a.z);
        self.vert(b, n, ab, b.x, b.z);
        self.animY = animCD;
        self.vert(c, n, cd, c.x, c.z);
        self.animY = animAB;
        self.vert(a, n, ab, a.x, a.z);
        self.animY = animCD;
        self.vert(c, n, cd, c.x, c.z);
        self.vert(d, n, cd, d.x, d.z);
        self.animY = keep;
    }

    pub fn quad(self: *Builder, a: rl.Vector3, b: rl.Vector3, c: rl.Vector3, d: rl.Vector3, n: rl.Vector3, col: rl.Color) void {
        const ue = norm3(v3(b.x - a.x, b.y - a.y, b.z - a.z));
        const ve = cross(n, ue);
        const o = self.shapeOff();
        const t = struct {
            fn uv(p: rl.Vector3, aa: rl.Vector3, u: rl.Vector3, v: rl.Vector3, off: rl.Vector2) rl.Vector2 {
                const dx = p.x - aa.x;
                const dy = p.y - aa.y;
                const dz = p.z - aa.z;
                return .{ .x = dx * u.x + dy * u.y + dz * u.z + off.x, .y = dx * v.x + dy * v.y + dz * v.z + off.y };
            }
        }.uv;
        self.quadUV(a, b, c, d, n, col, t(a, a, ue, ve, o), t(b, a, ue, ve, o), t(c, a, ue, ve, o), t(d, a, ue, ve, o));
    }

    pub fn addCube(self: *Builder, c: rl.Vector3, size: rl.Vector3, col: rl.Color) void {
        const hx = size.x / 2;
        const hy = size.y / 2;
        const hz = size.z / 2;
        const x = c.x;
        const y = c.y;
        const z = c.z;
        self.quad(v3(x + hx, y - hy, z - hz), v3(x + hx, y + hy, z - hz), v3(x + hx, y + hy, z + hz), v3(x + hx, y - hy, z + hz), v3(1, 0, 0), col);
        self.quad(v3(x - hx, y - hy, z + hz), v3(x - hx, y + hy, z + hz), v3(x - hx, y + hy, z - hz), v3(x - hx, y - hy, z - hz), v3(-1, 0, 0), col);
        self.quad(v3(x - hx, y + hy, z - hz), v3(x - hx, y + hy, z + hz), v3(x + hx, y + hy, z + hz), v3(x + hx, y + hy, z - hz), v3(0, 1, 0), col);
        self.quad(v3(x - hx, y - hy, z + hz), v3(x - hx, y - hy, z - hz), v3(x + hx, y - hy, z - hz), v3(x + hx, y - hy, z + hz), v3(0, -1, 0), col);
        self.quad(v3(x - hx, y - hy, z + hz), v3(x + hx, y - hy, z + hz), v3(x + hx, y + hy, z + hz), v3(x - hx, y + hy, z + hz), v3(0, 0, 1), col);
        self.quad(v3(x + hx, y - hy, z - hz), v3(x - hx, y - hy, z - hz), v3(x - hx, y + hy, z - hz), v3(x + hx, y + hy, z - hz), v3(0, 0, -1), col);
    }

    pub fn addBox(self: *Builder, c: rl.Vector3, ax: rl.Vector3, ay: rl.Vector3, azIn: rl.Vector3, col: rl.Color) void {
        const x = cross(ax, ay);
        const az = if (x.x * azIn.x + x.y * azIn.y + x.z * azIn.z < 0) neg(azIn) else azIn;
        const corner = struct {
            fn at(cc: rl.Vector3, xx: rl.Vector3, y: rl.Vector3, z: rl.Vector3, sx: f32, sy: f32, sz: f32) rl.Vector3 {
                return v3(cc.x + xx.x * sx + y.x * sy + z.x * sz, cc.y + xx.y * sx + y.y * sy + z.y * sz, cc.z + xx.z * sx + y.z * sy + z.z * sz);
            }
        }.at;
        self.quad(corner(c, ax, ay, az, 1, -1, -1), corner(c, ax, ay, az, 1, 1, -1), corner(c, ax, ay, az, 1, 1, 1), corner(c, ax, ay, az, 1, -1, 1), norm3(ax), col);
        self.quad(corner(c, ax, ay, az, -1, -1, 1), corner(c, ax, ay, az, -1, 1, 1), corner(c, ax, ay, az, -1, 1, -1), corner(c, ax, ay, az, -1, -1, -1), norm3(neg(ax)), col);
        self.quad(corner(c, ax, ay, az, -1, 1, -1), corner(c, ax, ay, az, -1, 1, 1), corner(c, ax, ay, az, 1, 1, 1), corner(c, ax, ay, az, 1, 1, -1), norm3(ay), col);
        self.quad(corner(c, ax, ay, az, -1, -1, 1), corner(c, ax, ay, az, -1, -1, -1), corner(c, ax, ay, az, 1, -1, -1), corner(c, ax, ay, az, 1, -1, 1), norm3(neg(ay)), col);
        self.quad(corner(c, ax, ay, az, -1, -1, 1), corner(c, ax, ay, az, 1, -1, 1), corner(c, ax, ay, az, 1, 1, 1), corner(c, ax, ay, az, -1, 1, 1), norm3(az), col);
        self.quad(corner(c, ax, ay, az, 1, -1, -1), corner(c, ax, ay, az, -1, -1, -1), corner(c, ax, ay, az, -1, 1, -1), corner(c, ax, ay, az, 1, 1, -1), norm3(neg(az)), col);
    }

    pub fn addCylinder(self: *Builder, a: rl.Vector3, b: rl.Vector3, ra: f32, rb: f32, sides: i32, col: rl.Color) void {
        const f = axisFrame(a, b);
        const o = self.shapeOff();
        const rmid = @max(0.5 * (ra + rb), 0.02);
        self.ringBand(a, b, f.u, f.w, ra, rb, sides, col, o, rmid, o.y, o.y + f.len, null);
    }

    fn ringBand(self: *Builder, a: rl.Vector3, b: rl.Vector3, u: rl.Vector3, w: rl.Vector3, ra: f32, rb: f32, sides: i32, col: rl.Color, o: rl.Vector2, rmid: f32, va: f32, vb: f32, cap: ?rl.Vector3) void {
        if (sides <= 0) return;
        const sf: f32 = @floatFromInt(sides);
        const span = mathx.subV(b, a);
        const length = mathx.lenV(span);
        const rise = if (self.rounded) ra - rb else (ra - rb) * mathx.cosf(std.math.pi / sf);
        const slope = mathx.scaleV(mathx.normVOr(span, v3(0, 1, 0)), rise);
        var d0 = dirOn(u, w, 0);
        var arc0 = o.x;
        var s: i32 = 0;
        while (s < sides) : (s += 1) {
            const a1 = std.math.tau * @as(f32, @floatFromInt(s + 1)) / sf;
            const d1 = dirOn(u, w, a1);
            const p0 = scaleAdd(a, d0, ra);
            const p1 = scaleAdd(a, d1, ra);
            const p2 = scaleAdd(b, d1, rb);
            const p3 = scaleAdd(b, d0, rb);
            const arc1 = a1 * rmid + o.x;
            var normals: [4]rl.Vector3 = undefined;
            if (self.rounded) {
                if (cap) |centre| {
                    inline for (.{ p0, p1, p2, p3 }, 0..) |p, i| normals[i] = norm3(mathx.subV(p, centre));
                } else {
                    const n0 = norm3(mathx.addV(mathx.scaleV(d0, length), slope));
                    const n1 = norm3(mathx.addV(mathx.scaleV(d1, length), slope));
                    normals = .{ n0, n1, n1, n0 };
                }
            } else {
                const radial = norm3(mathx.addV(d0, d1));
                const nmid = if (length > 1e-6) norm3(mathx.addV(mathx.scaleV(radial, length), slope)) else radial;
                normals = @splat(nmid);
            }
            self.surface(.{ p0, p1, p2, p3 }, normals, col, .{ .{ .x = arc0, .y = va }, .{ .x = arc1, .y = va }, .{ .x = arc1, .y = vb }, .{ .x = arc0, .y = vb } });
            d0 = d1;
            arc0 = arc1;
        }
    }

    pub fn addCapsule(self: *Builder, a: rl.Vector3, b: rl.Vector3, ra: f32, rb: f32, sides: i32, col: rl.Color) void {
        const f = axisFrame(a, b);
        const o = self.shapeOff();
        const rmid = @max(0.5 * (ra + rb), 0.02);
        self.ringBand(a, b, f.u, f.w, ra, rb, sides, col, o, rmid, o.y, o.y + f.len, null);
        self.dome(a, neg(f.axis), f.u, f.w, ra, sides, col, o, rmid, o.y, -1);
        self.dome(b, f.axis, f.u, f.w, rb, sides, col, o, rmid, o.y + f.len, 1);
    }

    pub fn addDome(self: *Builder, c: rl.Vector3, dir: rl.Vector3, r: f32, sides: i32, col: rl.Color) void {
        const f = axisFrame(c, scaleAdd(c, norm3(dir), @max(r, 1e-3)));
        const o = self.shapeOff();
        self.dome(c, f.axis, f.u, f.w, r, sides, col, o, @max(r, 0.02), o.y, 1);
    }

    fn dome(self: *Builder, c: rl.Vector3, dir: rl.Vector3, u: rl.Vector3, w: rl.Vector3, r: f32, sides: i32, col: rl.Color, o: rl.Vector2, rmid: f32, vAt: f32, vSign: f32) void {
        if (r < 1e-4) return;
        const BANDS = 3;
        var k: i32 = BANDS;
        while (k > 0) : (k -= 1) {
            const t0 = std.math.pi * 0.5 * @as(f32, @floatFromInt(k)) / @as(f32, BANDS);
            const t1 = std.math.pi * 0.5 * @as(f32, @floatFromInt(k - 1)) / @as(f32, BANDS);
            const c0 = scaleAdd(c, dir, r * mathx.sinf(t0));
            const c1 = scaleAdd(c, dir, r * mathx.sinf(t1));
            const v0 = vAt + vSign * r * t0;
            const v1 = vAt + vSign * r * t1;
            if (vSign > 0) {
                self.ringBand(c1, c0, u, w, r * mathx.cosf(t1), r * mathx.cosf(t0), sides, col, o, rmid, v1, v0, c);
            } else {
                self.ringBand(c0, c1, u, w, r * mathx.cosf(t0), r * mathx.cosf(t1), sides, col, o, rmid, v0, v1, c);
            }
        }
    }

    /// WALLS AT THE RIM: `addBox` takes HALF-axes, so a radial extent of `(rTop - rBot)/2` centred on the mean radius spans one to the other; writing the extents instead gives every panel a solid pie slice.
    pub fn addSkirt(self: *Builder, c: rl.Vector3, rTop: f32, drop: f32, rBot: f32, thick: f32, sides: i32, col: rl.Color, rng: *mathx.Rng) void {
        var i: i32 = 0;
        while (i < sides) : (i += 1) {
            const a0 = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(sides)) * std.math.tau;
            const a1 = @as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(sides)) * std.math.tau;
            const am = (a0 + a1) * 0.5;
            const rb = rBot * rng.range(0.88, 1.12);
            const fall = drop * rng.range(0.90, 1.10);
            const mid = (rTop + rb) * 0.5;
            const half = (a1 - a0) * 0.5;
            self.addBox(
                v3(c.x + mathx.cosf(am) * mid, c.y - fall * 0.5, c.z + mathx.sinf(am) * mid),
                v3(mathx.cosf(am) * thick, 0, mathx.sinf(am) * thick),
                v3(mathx.cosf(am) * (rTop - rb) * 0.5, fall * 0.5, mathx.sinf(am) * (rTop - rb) * 0.5),
                v3(-mathx.sinf(am) * mid * half * 1.25, 0, mathx.cosf(am) * mid * half * 1.25),
                col,
            );
        }
    }

    pub fn addBlob(self: *Builder, c: rl.Vector3, r: rl.Vector3, segs: i32, sides: i32, col: rl.Color) void {
        const o = self.shapeOff();
        const sf: f32 = @floatFromInt(sides);
        const gf: f32 = @floatFromInt(segs);
        const rmid = @max((r.x + r.z) * 0.5, 0.02);
        const inv = v3(1.0 / @max(r.x, 1e-4), 1.0 / @max(r.y, 1e-4), 1.0 / @max(r.z, 1e-4));
        var j: i32 = 0;
        while (j < segs) : (j += 1) {
            const t0 = std.math.pi * @as(f32, @floatFromInt(j)) / gf;
            const t1 = std.math.pi * @as(f32, @floatFromInt(j + 1)) / gf;
            const st0 = mathx.sinf(t0);
            const st1 = mathx.sinf(t1);
            const y0 = c.y - r.y * mathx.cosf(t0);
            const y1 = c.y - r.y * mathx.cosf(t1);
            var p0 = v3(c.x, y0, c.z - r.z * st0);
            var p3 = v3(c.x, y1, c.z - r.z * st1);
            var a0: f32 = 0;
            var s: i32 = 0;
            while (s < sides) : (s += 1) {
                const a1 = std.math.tau * @as(f32, @floatFromInt(s + 1)) / sf;
                const x = r.x * mathx.sinf(a1);
                const z = r.z * mathx.cosf(a1);
                const p1 = v3(c.x - x * st0, y0, c.z - z * st0);
                const p2 = v3(c.x - x * st1, y1, c.z - z * st1);
                var normals: [4]rl.Vector3 = undefined;
                if (self.rounded) {
                    inline for (.{ p0, p1, p2, p3 }, 0..) |p, i| {
                        normals[i] = norm3(v3((p.x - c.x) * inv.x * inv.x, (p.y - c.y) * inv.y * inv.y, (p.z - c.z) * inv.z * inv.z));
                    }
                } else {
                    const g = v3((0.25 * (p0.x + p1.x + p2.x + p3.x) - c.x) * inv.x * inv.x, (0.25 * (p0.y + p1.y + p2.y + p3.y) - c.y) * inv.y * inv.y, (0.25 * (p0.z + p1.z + p2.z + p3.z) - c.z) * inv.z * inv.z);
                    normals = @splat(norm3(g));
                }
                self.surface(.{ p0, p1, p2, p3 }, normals, col, .{ .{ .x = a0 * rmid + o.x, .y = o.y + t0 * r.y }, .{ .x = a1 * rmid + o.x, .y = o.y + t0 * r.y }, .{ .x = a1 * rmid + o.x, .y = o.y + t1 * r.y }, .{ .x = a0 * rmid + o.x, .y = o.y + t1 * r.y } });
                p0 = p1;
                p3 = p2;
                a0 = a1;
            }
        }
    }

    /// A superquadric box. The point is what it does NOT move: the six faces stay in exactly `addCube`'s planes, so measured extents are unchanged while the edges round off. `round` 0..1 — 1 is a plain ellipsoid, ~0.3 a block taken to with a file. Takes a FULL `size` like `addCube` and unlike `addBlob`.
    pub fn addRoundBox(self: *Builder, c: rl.Vector3, size: rl.Vector3, round: f32, segs: i32, sides: i32, col: rl.Color) void {
        const h = v3(@abs(size.x) * 0.5, @abs(size.y) * 0.5, @abs(size.z) * 0.5);
        if (h.x < 1e-5 or h.y < 1e-5 or h.z < 1e-5) return;
        const e = mathx.clampF(round, 0.02, 1.0);
        const o = self.shapeOff();
        const sf: f32 = @floatFromInt(@max(sides, 4));
        const gf: f32 = @floatFromInt(@max(segs, 2));
        const nseg = @max(segs, 2);
        const nside = @max(sides, 4);
        var j: i32 = 0;
        while (j < nseg) : (j += 1) {
            const t0 = std.math.pi * @as(f32, @floatFromInt(j)) / gf;
            const t1 = std.math.pi * @as(f32, @floatFromInt(j + 1)) / gf;
            var s: i32 = 0;
            while (s < nside) : (s += 1) {
                const a0 = std.math.tau * @as(f32, @floatFromInt(s)) / sf;
                const a1 = std.math.tau * @as(f32, @floatFromInt(s + 1)) / sf;
                const p0 = onSquircle(c, h, e, t0, a0);
                const p1 = onSquircle(c, h, e, t0, a1);
                const p2 = onSquircle(c, h, e, t1, a1);
                const p3 = onSquircle(c, h, e, t1, a0);
                const mid = v3(
                    0.25 * (p0.x + p1.x + p2.x + p3.x) - c.x,
                    0.25 * (p0.y + p1.y + p2.y + p3.y) - c.y,
                    0.25 * (p0.z + p1.z + p2.z + p3.z) - c.z,
                );
                const n = squircleNormal(h, e, mid);
                self.quadUV(p0, p1, p2, p3, n, col, boxUV(p0, c, n, o), boxUV(p1, c, n, o), boxUV(p2, c, n, o), boxUV(p3, c, n, o));
            }
        }
    }

    fn emptyNull(comptime T: type, s: []T) [*c]T {
        return if (s.len == 0) null else s.ptr;
    }

    pub fn toMesh(self: *Builder) rl.Mesh {
        const pos = self.pos.toOwnedSlice() catch @panic("oom");
        const nrm = self.nrm.toOwnedSlice() catch @panic("oom");
        const uv = self.uv.toOwnedSlice() catch @panic("oom");
        const uv2 = self.uv2.toOwnedSlice() catch @panic("oom");
        const col = self.col.toOwnedSlice() catch @panic("oom");
        var mesh = std.mem.zeroes(rl.Mesh);
        mesh.vertexCount = @intCast(pos.len / 3);
        mesh.triangleCount = @intCast(pos.len / 9);
        // AN EMPTY LIST OWNS NOTHING, and `toOwnedSlice` hands back Zig's poisoned empty pointer. raylib's
        // `UnloadMesh` skips only NULL, so anything else here is a `free()` of 0xaaaaaaaaaaaaaaaa at the drop.
        mesh.vertices = emptyNull(f32, pos);
        mesh.normals = emptyNull(f32, nrm);
        mesh.texcoords = emptyNull(f32, uv);
        mesh.texcoords2 = emptyNull(f32, uv2);
        mesh.colors = emptyNull(u8, col);
        if (!offMain) rl.uploadMesh(&mesh, false);
        return mesh;
    }

    /// STAMP ANOTHER BUILDER'S MESH INTO THIS ONE — turned about Y, scaled per axis and moved. The source keeps its own per-vertex material and colour, and normals take the INVERSE scale.
    pub fn stamp(self: *Builder, src: *const Builder, origin: rl.Vector3, yaw: f32, scale: rl.Vector3) void {
        const c = @cos(yaw);
        const s = @sin(yaw);
        const inv = rl.Vector3{ .x = 1.0 / scale.x, .y = 1.0 / scale.y, .z = 1.0 / scale.z };
        const n = src.pos.items.len / 3;
        self.pos.ensureUnusedCapacity(src.pos.items.len) catch @panic("oom");
        self.nrm.ensureUnusedCapacity(src.nrm.items.len) catch @panic("oom");
        self.uv.ensureUnusedCapacity(src.uv.items.len) catch @panic("oom");
        self.uv2.ensureUnusedCapacity(src.uv2.items.len) catch @panic("oom");
        self.col.ensureUnusedCapacity(src.col.items.len) catch @panic("oom");
        for (0..n) |i| {
            const p = stampAt(origin, c, s, scale, src.pos.items[i * 3], src.pos.items[i * 3 + 1], src.pos.items[i * 3 + 2]);
            self.pos.appendSliceAssumeCapacity(&.{ p.x, p.y, p.z });
            const nx = src.nrm.items[i * 3] * inv.x;
            const ny = src.nrm.items[i * 3 + 1] * inv.y;
            const nz = src.nrm.items[i * 3 + 2] * inv.z;
            const l = @sqrt(nx * nx + ny * ny + nz * nz);
            const k = if (l > 1e-6) 1.0 / l else 0;
            self.nrm.appendSliceAssumeCapacity(&.{ (nx * c + nz * s) * k, ny * k, (-nx * s + nz * c) * k });
            self.uv.appendSliceAssumeCapacity(&.{ src.uv.items[i * 2], src.uv.items[i * 2 + 1] });
            self.uv2.appendSliceAssumeCapacity(&.{ src.uv2.items[i * 2], src.uv2.items[i * 2 + 1] });
            self.col.appendSliceAssumeCapacity(src.col.items[i * 4 ..][0..4]);
        }
    }

    pub fn vertCount(self: *const Builder) usize {
        return self.pos.items.len / 3;
    }

    /// Where `stamp` puts a source point: scaled per axis, turned about Y by the yaw whose cosine and sine are `c` and `s`, moved to `origin`. Anything fitted to a stamped mesh goes through the same frame.
    pub fn stampAt(origin: rl.Vector3, c: f32, s: f32, scale: rl.Vector3, lx: f32, ly: f32, lz: f32) rl.Vector3 {
        const px = lx * scale.x;
        const pz = lz * scale.z;
        return v3(origin.x + px * c + pz * s, origin.y + ly * scale.y, origin.z - px * s + pz * c);
    }

    /// Every vertex `src` has added since `fromVert`, as is.
    pub fn copyFrom(self: *Builder, src: *const Builder, fromVert: usize) void {
        if (fromVert * 3 >= src.pos.items.len) return;
        self.pos.appendSlice(src.pos.items[fromVert * 3 ..]) catch @panic("oom");
        self.nrm.appendSlice(src.nrm.items[fromVert * 3 ..]) catch @panic("oom");
        self.uv.appendSlice(src.uv.items[fromVert * 2 ..]) catch @panic("oom");
        self.uv2.appendSlice(src.uv2.items[fromVert * 2 ..]) catch @panic("oom");
        self.col.appendSlice(src.col.items[fromVert * 4 ..]) catch @panic("oom");
    }

    /// The extent of one MATERIAL's vertices. A cliff prop's ivy and grass carry a third of its height again, so anything sizing the ROCK to a drop has to ask the stone and not the whole mesh.
    pub fn boundsOf(self: *const Builder, m: Mat) struct { lo: rl.Vector3, hi: rl.Vector3 } {
        const want: f32 = @floatFromInt(@intFromEnum(m));
        var lo = rl.Vector3{ .x = 0, .y = 0, .z = 0 };
        var hi = lo;
        var any = false;
        var i: usize = 0;
        while (i * 3 + 2 < self.pos.items.len) : (i += 1) {
            if (@abs(self.uv2.items[i * 2] - want) > 0.01) continue;
            const p = rl.Vector3{ .x = self.pos.items[i * 3], .y = self.pos.items[i * 3 + 1], .z = self.pos.items[i * 3 + 2] };
            if (!any) {
                lo = p;
                hi = p;
                any = true;
                continue;
            }
            lo.x = @min(lo.x, p.x);
            lo.y = @min(lo.y, p.y);
            lo.z = @min(lo.z, p.z);
            hi.x = @max(hi.x, p.x);
            hi.y = @max(hi.y, p.y);
            hi.z = @max(hi.z, p.z);
        }
        return .{ .lo = lo, .hi = hi };
    }

    /// The mesh's extent in its own space, for anything that has to place it against something else.
    pub fn bounds(self: *const Builder) struct { lo: rl.Vector3, hi: rl.Vector3 } {
        if (self.pos.items.len == 0) return .{ .lo = .{ .x = 0, .y = 0, .z = 0 }, .hi = .{ .x = 0, .y = 0, .z = 0 } };
        var lo = rl.Vector3{ .x = self.pos.items[0], .y = self.pos.items[1], .z = self.pos.items[2] };
        var hi = lo;
        var i: usize = 0;
        while (i + 2 < self.pos.items.len) : (i += 3) {
            lo.x = @min(lo.x, self.pos.items[i]);
            lo.y = @min(lo.y, self.pos.items[i + 1]);
            lo.z = @min(lo.z, self.pos.items[i + 2]);
            hi.x = @max(hi.x, self.pos.items[i]);
            hi.y = @max(hi.y, self.pos.items[i + 1]);
            hi.z = @max(hi.z, self.pos.items[i + 2]);
        }
        return .{ .lo = lo, .hi = hi };
    }

    pub fn toModel(self: *Builder, shader: rl.Shader) rl.Model {
        const mesh = self.toMesh();
        var model = if (offMain) rl.cdef.LoadModelFromMesh(mesh) else rl.loadModelFromMesh(mesh) catch @panic("model");
        model.materials[0].shader = shader;
        return model;
    }

    pub fn deinit(self: *Builder) void {
        self.pos.deinit();
        self.nrm.deinit();
        self.uv.deinit();
        self.uv2.deinit();
        self.col.deinit();
    }
};

fn scaleAdd(base: rl.Vector3, dir: rl.Vector3, s: f32) rl.Vector3 {
    return v3(base.x + dir.x * s, base.y + dir.y * s, base.z + dir.z * s);
}
const AxisFrame = struct { axis: rl.Vector3, u: rl.Vector3, w: rl.Vector3, len: f32 };
fn axisFrame(a: rl.Vector3, b: rl.Vector3) AxisFrame {
    const d = v3(b.x - a.x, b.y - a.y, b.z - a.z);
    const axis = norm3(d);
    const seed = if (@abs(axis.y) < 0.99) v3(0, 1, 0) else v3(1, 0, 0);
    const u = norm3(cross(axis, seed));
    return .{ .axis = axis, .u = u, .w = norm3(cross(axis, u)), .len = mathx.lenV(d) };
}

fn sgnPow(t: f32, p: f32) f32 {
    const a = @abs(t);
    if (a < 1e-6) return 0;
    const m = std.math.pow(f32, a, p);
    return if (t < 0) -m else m;
}

fn onSquircle(c: rl.Vector3, h: rl.Vector3, e: f32, t: f32, ang: f32) rl.Vector3 {
    const ring = sgnPow(mathx.sinf(t), e);
    return v3(
        c.x - h.x * sgnPow(mathx.sinf(ang), e) * ring,
        c.y - h.y * sgnPow(mathx.cosf(t), e),
        c.z - h.z * sgnPow(mathx.cosf(ang), e) * ring,
    );
}

fn boxUV(p: rl.Vector3, c: rl.Vector3, n: rl.Vector3, o: rl.Vector2) rl.Vector2 {
    const d = v3(p.x - c.x, p.y - c.y, p.z - c.z);
    const ax = @abs(n.x);
    const ay = @abs(n.y);
    const az = @abs(n.z);
    if (ax >= ay and ax >= az) return .{ .x = d.z + o.x, .y = d.y + o.y };
    if (ay >= az) return .{ .x = d.x + o.x, .y = d.z + o.y };
    return .{ .x = d.x + o.x, .y = d.y + o.y };
}

fn squircleNormal(h: rl.Vector3, e: f32, d: rl.Vector3) rl.Vector3 {
    const k = 2.0 / e - 1.0;
    return norm3(v3(
        sgnPow(d.x / h.x, k) / h.x,
        sgnPow(d.y / h.y, k) / h.y,
        sgnPow(d.z / h.z, k) / h.z,
    ));
}
fn dirOn(u: rl.Vector3, w: rl.Vector3, ang: f32) rl.Vector3 {
    const c = mathx.cosf(ang);
    const s = mathx.sinf(ang);
    return v3(u.x * c + w.x * s, u.y * c + w.y * s, u.z * c + w.z * s);
}
fn neg(a: rl.Vector3) rl.Vector3 {
    return v3(-a.x, -a.y, -a.z);
}
fn norm3(a: rl.Vector3) rl.Vector3 {
    return mathx.normVOr(a, v3(0, 1, 0));
}
const cross = mathx.crossV;

test "SOUP CLOSES THE DISTANCE AND NOTHING ELSE, and soup=1 is the debug Soup override" {
    const clear = hazeDensityOf(0, 1, 0, 0, 0);
    const soup = hazeDensityOf(0, 1, 0, 0, 1);
    try std.testing.expectApproxEqAbs(clear * HAZE_SOUP_D, soup, 1e-9);
    try std.testing.expectApproxEqAbs(hazeDensityOf(0, HAZE_SOUP_D, 0, 0, 0), soup, 1e-9);
    try std.testing.expectApproxEqAbs(clear, hazeDensityOf(0, 1, 0, 0, -3), 1e-9);
    try std.testing.expectApproxEqAbs(soup, hazeDensityOf(0, 1, 0, 0, 4), 1e-9);
    try std.testing.expectEqual(@as(f32, 0), hazeDensityOf(1, 0, 1, 1, 1));
    std.debug.print("\n  soup: half-veil {d:.0} m clear -> {d:.0} m at soup 0.5 -> {d:.0} m at soup 1\n", .{
        hazeHalfM(clear),
        hazeHalfM(hazeDensityOf(0, 1, 0, 0, 0.5)),
        hazeHalfM(soup),
    });
    const storm = hazeDensityOf(1, 1, 0, 0, 0);
    try std.testing.expect(hazeDensityOf(1, 1, 0, 0, 1) > storm * 5.0);
    std.debug.print("  ...and a storm alone is {d:.0} m, a storm in the soup {d:.0} m\n", .{
        hazeHalfM(storm),
        hazeHalfM(hazeDensityOf(1, 1, 0, 0, 1)),
    });
}

test "THE CHAIN AND ITS INVERSE ARE ONE SOLVE — an albedo run through both comes back where it started" {
    for ([_]f32{ 8, 22, 45, 76, 95, 109, 148 }) |albedo| {
        try std.testing.expectApproxEqAbs(albedo, albedoFor(screenOf(albedo)), 0.01);
    }
    const ceiling = 255.0 / KEY_HOT;
    try std.testing.expectApproxEqAbs(@as(f32, 255), screenOf(ceiling), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 255), screenOf(ceiling + 40), 0.01);
    std.debug.print(
        "\n  albedo chain: 76 -> screen {d:.0}, 109 -> {d:.0}; anything over albedo {d:.0} clips white\n",
        .{ screenOf(76), screenOf(109), ceiling },
    );
}

test "a FILLETED BOX stays inside the cube it replaces, and its normals point out" {
    const size = v3(0.4, 0.9, 0.3);
    const c = v3(1, 2, -3);
    var b = Builder.init();
    defer b.deinit();
    b.addRoundBox(c, size, 0.30, 6, 12, mathx.rgba(255, 255, 255, 255));
    try std.testing.expect(b.pos.items.len > 0);
    try std.testing.expectEqual(b.pos.items.len, b.nrm.items.len);
    var i: usize = 0;
    var reachX: f32 = 0;
    while (i < b.pos.items.len) : (i += 3) {
        const d = v3(b.pos.items[i] - c.x, b.pos.items[i + 1] - c.y, b.pos.items[i + 2] - c.z);
        try std.testing.expect(@abs(d.x) <= size.x * 0.5 + 1e-4);
        try std.testing.expect(@abs(d.y) <= size.y * 0.5 + 1e-4);
        try std.testing.expect(@abs(d.z) <= size.z * 0.5 + 1e-4);
        reachX = @max(reachX, @abs(d.x));
        const n = v3(b.nrm.items[i], b.nrm.items[i + 1], b.nrm.items[i + 2]);
        try std.testing.expectApproxEqAbs(@as(f32, 1), @sqrt(n.x * n.x + n.y * n.y + n.z * n.z), 1e-3);
        try std.testing.expect(n.x * d.x + n.y * d.y + n.z * d.z > -1e-3);
    }
    try std.testing.expect(reachX > size.x * 0.5 * 0.93);
}

test "the fillet dial spans ellipsoid to hard box" {
    const h = v3(1, 1, 1);
    const t = std.math.pi * 0.25;
    const soft = onSquircle(mathx.zero3, h, 1.0, t, std.math.pi * 0.25);
    const hard = onSquircle(mathx.zero3, h, 0.08, t, std.math.pi * 0.25);
    try std.testing.expectApproxEqAbs(@as(f32, 1), mathx.lenV(soft), 1e-3);
    try std.testing.expect(mathx.lenV(hard) > 1.5);
    try std.testing.expect(mathx.lenV(hard) < @sqrt(3.0) + 1e-3);
}

test "EVERY PROGRAM THAT USES THE NOISE BASIS DECLARES IT ONCE — spliced, not copied" {
    const count = struct {
        fn of(hay: []const u8, needle: []const u8) usize {
            var n: usize = 0;
            var at: usize = 0;
            while (std.mem.indexOfPos(u8, hay, at, needle)) |i| : (at = i + needle.len) n += 1;
            return n;
        }
    }.of;
    const DECL = "float hash21(vec2 p){";
    for ([_][]const u8{ glsl.sceneFS, glsl.skyFS, glsl.retroFS }) |src| {
        try std.testing.expectEqual(@as(usize, 1), count(src, DECL));
        const at = std.mem.indexOf(u8, src, DECL).?;
        try std.testing.expectEqual(@as(u8, '\n'), src[at - 1]);
    }
    for ([_][]const u8{ glsl.sceneFS, glsl.skyFS }) |src| {
        try std.testing.expectEqual(@as(usize, 1), count(src, "float vnoise(vec2 p){"));
    }
    try std.testing.expectEqual(@as(usize, 0), count(glsl.retroFS, "float vnoise(vec2 p){"));
}

test "capsule normals follow their rounded ends and tapered sides" {
    const start = v3(1, 2, -3);
    for ([_]rl.Vector3{ v3(0, 1, 0), v3(1, -0.4, 0.7), v3(-0.2, 0.1, -1) }) |direction| {
        var b = Builder.init();
        defer b.deinit();
        const end = mathx.addV(start, direction);
        b.addCapsule(start, end, 0.3, 0.16, 16, rl.Color.white);
        var capVertices: usize = 0;
        var i: usize = 0;
        while (i < b.pos.items.len) : (i += 9) {
            const p0 = v3(b.pos.items[i], b.pos.items[i + 1], b.pos.items[i + 2]);
            const p1 = v3(b.pos.items[i + 3], b.pos.items[i + 4], b.pos.items[i + 5]);
            const p2 = v3(b.pos.items[i + 6], b.pos.items[i + 7], b.pos.items[i + 8]);
            const normal = v3(b.nrm.items[i], b.nrm.items[i + 1], b.nrm.items[i + 2]);
            const face = mathx.crossV(mathx.subV(p1, p0), mathx.subV(p2, p0));
            if (mathx.lenV(face) > 1e-6) try std.testing.expect(@abs(mathx.dotV(mathx.normV(face), normal)) > 0.999);
            try std.testing.expectApproxEqAbs(@as(f32, 1), mathx.lenV(normal), 0.0001);
            const midpoint = mathx.scaleV(mathx.addV(mathx.addV(p0, p1), p2), 1.0 / 3.0);
            const axisPoint = mathx.closestOnSegV(midpoint, start, end);
            const outward = mathx.normV(mathx.subV(midpoint, axisPoint));
            try std.testing.expect(mathx.dotV(outward, normal) > 0.95);
            if (@abs(mathx.dotV(outward, mathx.normV(direction))) > 0.8) {
                capVertices += 1;
                try std.testing.expect(@abs(mathx.dotV(normal, mathx.normV(direction))) > 0.8);
            }
        }
        try std.testing.expect(capVertices > 16);
    }
}

test "figure normals follow the ellipsoid and tapered shaft without changing UVs or geometry" {
    var flat = Builder.init();
    defer flat.deinit();
    var smooth = Builder.figure();
    defer smooth.deinit();
    for ([_]*Builder{ &flat, &smooth }) |mesh| {
        mesh.addBlob(mathx.zero3, v3(2, 1, 0.5), 8, 13, rl.Color.white);
        mesh.addCapsule(mathx.zero3, v3(0, 2, 0), 0.5, 0.3, 12, rl.Color.white);
    }
    try std.testing.expectEqualSlices(f32, flat.pos.items, smooth.pos.items);
    try std.testing.expectEqualSlices(f32, flat.uv.items, smooth.uv.items);
    for (0..smooth.vertCount()) |i| {
        const p = smooth.pos.items[i * 3 ..][0..3];
        const n = smooth.nrm.items[i * 3 ..][0..3];
        const expected = if (i < 8 * 13 * 6)
            norm3(v3(p[0] / 4, p[1], p[2] * 4))
        else if (i < 8 * 13 * 6 + 12 * 6)
            norm3(v3(p[0], (0.5 - 0.1 * p[1]) * 0.1, p[2]))
        else
            norm3(v3(p[0], if (p[1] > 1) p[1] - 2 else p[1], p[2]));
        try std.testing.expect(mathx.dotV(expected, v3(n[0], n[1], n[2])) > 0.9999);
    }
}
