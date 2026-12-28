const std = @import("std");
const rl = @import("raylib");
const props = @import("../props/props.zig");
const mathx = @import("../core/mathx.zig");
const gfx = @import("../gfx/gfx.zig");
const item = @import("../play/item.zig");

const Kind = props.Kind;

/// 2 widened `hgt:` to `Hgt` about `HEIGHT_ZERO`; 3 added `CLIFF_FALL` to the `cliff:` grid. A 1 still loads (its bytes are widened on the way in);
/// a 3 on a build that only knows 2 is a LOAD ERROR, never a clamp. **A NEW VALUE IN AN EXISTING GRID IS A NEW VERSION** — `readGrid` bounds every
/// byte by its own `*_N`, so growing one makes an older build reject the map on the BYTE and not on the version line.
pub const VERSION: u32 = 3;
const OLDEST_VERSION: u32 = 1;

pub const DEFAULT_HALF: f32 = 500.0;

pub const MAX_DECLARED_HALF: f32 = 512.0;

/// THE GRIDS AS THEY WERE BEFORE THE WORLD GREW TO 1000 m. A record of this length is a map written by the old
/// build: `gridRead` EMBEDS it in the middle of today's lattice and `grownHalf` grows the map's own half by the
/// same ratio, so the cell size is unchanged and the land does not move. Resampling is `regrid`, and it is the
/// `--grow` tool's path, not the loader's — a bilinear pass blunts every authored step.
pub const LEGACY_SOIL_N: usize = 112;
pub const LEGACY_WATER_N: usize = 224;
pub const LEGACY_HEIGHT_N: usize = 224;
pub const LEGACY_CAVE_N: usize = 2 * LEGACY_HEIGHT_N - 1;

/// Raised from 2048 when the global cover op was baked into ordinary decor, again when the WOOD went the same way (`env.explodeOp`), and again once `Scatter` took 80 bytes off every row. This number IS memory: the editor's 24-deep undo ring is whole-`Map` copies, at 64 B an op across 25 live maps.
pub const MAX_OPS: usize = 40960;
/// Scatter ops are an authoring convenience that `env.explodeOp` bakes away, so a map holds a handful: fifteen across every world in the repo, all of them `belt`.
pub const MAX_SCATTERS: usize = 512;
pub const MAX_MIX: usize = 24;
pub const MAX_LOOT: usize = 8;
pub const MAX_SEAL: usize = 4;
pub const MAX_ZONES: usize = 16;
pub const MAX_CLEARINGS: usize = 32;
pub const MAX_ARENAS: usize = 8;
pub const MAX_ARENA_VERTS: usize = 24;
/// THE ONE FOE LIMIT. Every group's slab is this wide too, and `game.zig`'s "WHAT THE FRAME COSTS" prints the live total per group.
pub const MAX_FOES: usize = 512;
pub const FOE_SCALE_LO: f32 = 0.5;
pub const FOE_SCALE_HI: f32 = 2.0;
pub const NAME_CAP: usize = 48;

pub const OpKind = enum(u8) {
    at,
    belt,
    disc,
    ring,
    line,
    ivy,
};

pub const Avoid = struct {
    runway: bool = false,
    water: bool = false,
    clear: bool = false,
    solid: bool = false,
};

pub const Axis = enum(u8) { none, x, z };

/// EVERYTHING A SCATTER OP NEEDS AND AN `at` NEVER READS, held in `Map.scats` and reached through `Op.scat`. It sits here rather than in `Op` because a map is seventeen thousand `at` rows and this block was 79 of every 144 bytes on each of them — and the editor's undo ring is 24 whole-`Map` copies.
pub const Scatter = struct {
    x1: f32 = 0,
    z1: f32 = 0,
    r0: f32 = 0,
    sLo: f32 = 0.85,
    sHi: f32 = 1.15,
    n: i32 = 0,
    skip: i32 = -1,
    chance: f32 = 1.0,
    bias: f32 = 0,
    field: bool = false,
    gAxis: Axis = .none,
    gA: f32 = 0,
    gB: f32 = 0,
    gFloor: f32 = 0,
    avoid: Avoid = .{},
    mix: [MAX_MIX]Kind = undefined,
    nmix: u8 = 0,

    pub fn pick(self: *const Scatter, kind: Kind, r: *mathx.Rng) Kind {
        if (self.nmix == 0) return kind;
        return self.mix[@intCast(r.intn(@intCast(self.nmix)))];
    }

    pub fn gradAt(self: *const Scatter, px: f32, pz: f32) f32 {
        const v = switch (self.gAxis) {
            .none => return 1.0,
            .x => px,
            .z => pz,
        };
        return self.gFloor + (1.0 - self.gFloor) * mathx.smoothstep(self.gA, self.gB, v);
    }
};

/// What an `at` reads and no more. Everything a scatter op adds lives in `Scatter`.
pub const DEFAULT_SEAL = [_]FoeKind{.bone_knight} ** MAX_SEAL;

pub const Op = struct {
    op: OpKind = .at,
    kind: Kind = .pillar,
    x: f32 = 0,
    z: f32 = 0,
    /// disc outer radius — and, for an `at`, HOW FAR OFF THE GROUND the one prop is lifted, in metres (`env.Placer.expand`). It is not one of `at`'s positionals, so it only ever arrives as an `r1=` tail.
    r1: f32 = 0,
    yaw: f32 = 0,
    scale: f32 = 1,
    rise: f32 = 0,
    /// TIP THE PROP OFF PLUMB: `lean` degrees, toward the compass direction `leanDir` (measured like yaw).
    lean: f32 = 0,
    leanDir: f32 = 0,
    /// PLANTED ON THE CHAMBER FLOOR, not on the hill over it. A row without it is the outdoor placement it always was.
    under: bool = false,
    /// An `at` reads this too: `Placer.atY` draws a lit prop's flicker phase off the op's own stream.
    seed: u64 = 0,
    /// Its slot in `Map.scats` PLUS ONE, 0 for an `at` — `Map.scatOf` hands back a default-valued `Scatter` for 0, so a read never has to branch.
    scat: u16 = 0,
    /// What is in the CONTAINER this op placed — a chest, or an item pickup (`props.holdsLoot`). Written and parsed on `nloot > 0` alone and never on the kind.
    loot: [MAX_LOOT]item.Kind = undefined,
    nloot: u8 = 0,
    /// COIN IN THE CONTAINER, alongside the loot rather than instead of it — `chest.openNear` and `pickup.takeNear` hand back both. 0 is an empty purse and writes no tail.
    gold: u32 = 0,
    boss: [MAX_SEAL]FoeKind = DEFAULT_SEAL,
    nboss: u8 = 1,

    pub fn seal(self: *const Op) []const FoeKind {
        return sealList(&self.boss, self.nboss);
    }

    pub fn sealsOn(self: *const Op, k: FoeKind) bool {
        return sealHas(self.seal(), k);
    }

    pub fn stream(self: *const Op) mathx.Rng {
        return mathx.Rng.init(self.seed);
    }
};

const NO_SCATTER: Scatter = .{};

/// A row's positionals span both structs now (`disc` takes `r0` off the scatter and `r1` off the op), so the field walks resolve a name against whichever one declares it.
fn FieldOf(comptime name: []const u8) type {
    return if (@hasField(Op, name)) @FieldType(Op, name) else @FieldType(Scatter, name);
}

fn opFieldPtr(o: *Op, s: *Scatter, comptime name: []const u8) *FieldOf(name) {
    return if (comptime @hasField(Op, name)) &@field(o, name) else &@field(s, name);
}

fn opFieldVal(o: *const Op, s: *const Scatter, comptime name: []const u8) FieldOf(name) {
    return if (comptime @hasField(Op, name)) @field(o, name) else @field(s, name);
}

fn fieldsOf(comptime k: OpKind) []const []const u8 {
    return switch (k) {
        .at => &.{ "kind", "x", "z", "yaw", "scale" },
        .belt => &.{ "kind", "x", "z", "x1", "z1", "n", "sLo", "sHi" },
        .disc => &.{ "kind", "x", "z", "r0", "r1", "n", "sLo", "sHi" },
        .ring => &.{ "kind", "x", "z", "r0", "n", "sLo", "sHi" },
        .line => &.{ "kind", "x", "z", "x1", "z1", "r0", "sLo", "sHi" },
        .ivy => &.{ "kind", "x", "z", "x1", "z1", "sLo", "sHi" },
    };
}

comptime {
    @setEvalBranchQuota(20000);
    for (@typeInfo(OpKind).@"enum".fields) |ek| {
        const k: OpKind = @enumFromInt(ek.value);
        for (fieldsOf(k)) |name| {
            if (!@hasField(Op, name) and !@hasField(Scatter, name))
                @compileError("worldfmt: " ++ @tagName(k) ++ " names a field neither Op nor Scatter has: " ++ name);
        }
    }
    // An `at` is stored WITHOUT a `Scatter`, so every one of its positionals has to sit on `Op` itself.
    for (fieldsOf(.at)) |name| {
        if (!@hasField(Op, name)) @compileError("worldfmt: an `at` positional cannot live on Scatter: " ++ name);
    }
}

pub fn defaults(k: OpKind) Op {
    return .{ .op = k };
}

pub fn scatDefaults(k: OpKind) Scatter {
    var s = Scatter{};
    switch (k) {
        .at, .disc => {},
        .belt => {
            s.avoid = .{ .runway = true, .water = true };
            s.field = true;
        },
        .ring => s.skip = -1,
        .line => s.chance = 0.78,
        .ivy => s.chance = 0.55,
    }
    return s;
}

pub const MAX_LOCATIONS: usize = 64;

pub fn inRect(px: f32, pz: f32, x0: f32, z0: f32, x1: f32, z1: f32) bool {
    return px >= @min(x0, x1) and px <= @max(x0, x1) and pz >= @min(z0, z1) and pz <= @max(z0, z1);
}

pub const Location = struct {
    name: [NAME_CAP]u8 = [_]u8{0} ** NAME_CAP,
    x: f32 = 0,
    z: f32 = 0,
    x1: f32 = 0,
    z1: f32 = 0,
    /// THE WEATHER THIS PLACE KEEPS, or null for "no opinion". There is ONE sky, ONE sun and ONE rain sheet drawn round the camera, so a location drives the GLOBAL level while he is inside it, cross-faded over `blend`.
    wet: ?f32 = null,
    fog: ?f32 = null,
    spore: ?f32 = null,
    ember: ?f32 = null,
    soup: ?f32 = null,
    blend: f32 = 6.0,

    pub fn contains(self: *const Location, px: f32, pz: f32) bool {
        return inRect(px, pz, self.x, self.z, self.x1, self.z1);
    }
    pub fn hasWeather(self: *const Location) bool {
        return self.wet != null or self.fog != null or self.spore != null or self.ember != null or self.soup != null;
    }
    pub fn label(self: *const Location) []const u8 {
        return nameText(&self.name);
    }
    pub fn setName(self: *Location, s: []const u8) void {
        setNameIn(&self.name, s);
    }
};

pub const Zone = struct {
    name: [NAME_CAP]u8 = [_]u8{0} ** NAME_CAP,
    x: f32 = 0,
    z: f32 = 0,
    x1: f32 = 0,
    z1: f32 = 0,
    density: f32 = 0.6,
    mix: [MAX_MIX]Kind = undefined,
    nmix: u8 = 0,

    pub fn contains(self: *const Zone, px: f32, pz: f32) bool {
        return inRect(px, pz, self.x, self.z, self.x1, self.z1);
    }
    pub fn pick(self: *const Zone, rng: *mathx.Rng) ?Kind {
        if (self.nmix == 0) return null;
        return self.mix[@intCast(rng.intn(@intCast(self.nmix)))];
    }
    pub fn label(self: *const Zone) []const u8 {
        return nameText(&self.name);
    }
    pub fn setName(self: *Zone, s: []const u8) void {
        setNameIn(&self.name, s);
    }
};

fn segsCrossXZ(ax: f32, az: f32, bx: f32, bz: f32, cx: f32, cz: f32, dx: f32, dz: f32) bool {
    const d1 = turn(cx, cz, dx, dz, ax, az);
    const d2 = turn(cx, cz, dx, dz, bx, bz);
    const d3 = turn(ax, az, bx, bz, cx, cz);
    const d4 = turn(ax, az, bx, bz, dx, dz);
    return ((d1 > 0) != (d2 > 0)) and ((d3 > 0) != (d4 > 0));
}

fn turn(ax: f32, az: f32, bx: f32, bz: f32, px: f32, pz: f32) f32 {
    return (bx - ax) * (pz - az) - (bz - az) * (px - ax);
}

pub fn setMix(dst: *[MAX_MIX]Kind, n: *u8, mix: []const Kind) void {
    const k = @min(mix.len, MAX_MIX);
    @memcpy(dst[0..k], mix[0..k]);
    n.* = @intCast(k);
}

pub fn sealList(boss: *const [MAX_SEAL]FoeKind, n: u8) []const FoeKind {
    return boss[0..@min(n, MAX_SEAL)];
}

pub fn sealHas(seal: []const FoeKind, k: FoeKind) bool {
    for (seal) |s| {
        if (s == k) return true;
    }
    return false;
}

pub fn sealStanding(seal: []const FoeKind, alive: []const u32) bool {
    for (seal) |b| {
        const i = @intFromEnum(b);
        if (i < alive.len and alive[i] > 0) return true;
    }
    return false;
}

pub fn writeSeal(w: anytype, seal: []const FoeKind) !void {
    try w.writeAll(" boss=");
    if (seal.len == 0) try w.writeAll("-");
    for (seal, 0..) |k, i| {
        if (i > 0) try w.writeAll(",");
        try w.writeAll(@tagName(k));
    }
}

pub const Clearing = struct { x: f32 = 0, z: f32 = 0, r: f32 = 12 };

/// `yaw` is the house convention, degrees, 0 facing +Z.
pub const Start = struct {
    x: f32 = 0,
    z: f32 = 4,
    yaw: f32 = 180,
    /// He begins in the chamber rather than on the hill over it.
    under: bool = false,

    pub fn at(self: *const Start) rl.Vector3 {
        return mathx.ground(self.x, self.z);
    }
    pub fn facing(self: *const Start) f32 {
        return mathx.radians(self.yaw);
    }
};

/// A room, and the fog gate is only its door: the gate refuses one line 0.8 m thick.
pub const Arena = struct {
    name: [NAME_CAP]u8 = [_]u8{0} ** NAME_CAP,
    vx: [MAX_ARENA_VERTS]f32 = [_]f32{0} ** MAX_ARENA_VERTS,
    vz: [MAX_ARENA_VERTS]f32 = [_]f32{0} ** MAX_ARENA_VERTS,
    n: u8 = 0,
    boss: [MAX_SEAL]FoeKind = DEFAULT_SEAL,
    nboss: u8 = 1,
    /// A ROOM UNDERGROUND IS NOT THE GROUND OVER IT: an arena claims only bodies standing on its own surface.
    under: bool = false,

    pub fn seal(self: *const Arena) []const FoeKind {
        return sealList(&self.boss, self.nboss);
    }

    pub fn sealsOn(self: *const Arena, k: FoeKind) bool {
        return sealHas(self.seal(), k);
    }

    pub fn verts(self: *const Arena) usize {
        return @min(self.n, MAX_ARENA_VERTS);
    }

    pub fn contains(self: *const Arena, px: f32, pz: f32) bool {
        const n = self.verts();
        if (n < 3) return false;
        var in = false;
        var j = n - 1;
        for (0..n) |i| {
            const zi = self.vz[i];
            const zj = self.vz[j];
            if ((zi > pz) != (zj > pz)) {
                const t = (pz - zi) / (zj - zi);
                if (px < self.vx[i] + t * (self.vx[j] - self.vx[i])) in = !in;
            }
            j = i;
        }
        return in;
    }

    pub fn nearestWall(self: *const Arena, p: rl.Vector3) struct { at: rl.Vector3, d: f32 } {
        const n = self.verts();
        // `j = n - 1` on a usize is the wrap, not -1: an Arena with no corners panicked here.
        if (n < 3) return .{ .at = p, .d = 0 };
        var best = mathx.zero3;
        var bd: f32 = std.math.floatMax(f32);
        var j = n - 1;
        for (0..n) |i| {
            const q = mathx.closestOnSegXZ(p, mathx.ground(self.vx[j], self.vz[j]), mathx.ground(self.vx[i], self.vz[i]));
            const d = mathx.distXZ(q, p);
            if (d < bd) {
                bd = d;
                best = q;
            }
            j = i;
        }
        return .{ .at = best, .d = bd };
    }

    pub fn hold(self: *const Arena, p: rl.Vector3, r: f32) rl.Vector3 {
        if (self.verts() < 3) return p;
        const inside = self.contains(p.x, p.z);
        const near = self.nearestWall(p);
        if (inside and near.d >= r) return p;
        var dir = if (inside) mathx.dirXZ(near.at, p) else mathx.dirXZ(p, near.at);
        if (mathx.lenXZ(dir) < 1e-4) dir = mathx.dirXZ(near.at, self.middle());
        if (mathx.lenXZ(dir) < 1e-4) return p;
        const u = mathx.normV(dir);
        return mathx.v3(near.at.x + u.x * r, p.y, near.at.z + u.z * r);
    }

    pub const GATE_ON_WALL: f32 = 2.0;

    pub fn onWall(self: *const Arena, px: f32, pz: f32) bool {
        if (self.verts() < 3) return false;
        return self.nearestWall(mathx.ground(px, pz)).d <= GATE_ON_WALL;
    }

    pub fn simple(self: *const Arena) bool {
        const n = self.verts();
        if (n < 3) return false;
        for (0..n) |i| {
            for (0..n) |j| {
                if (j <= i + 1 or (i == 0 and j == n - 1)) continue;
                if (segsCrossXZ(
                    self.vx[i],
                    self.vz[i],
                    self.vx[(i + 1) % n],
                    self.vz[(i + 1) % n],
                    self.vx[j],
                    self.vz[j],
                    self.vx[(j + 1) % n],
                    self.vz[(j + 1) % n],
                )) return false;
            }
        }
        return true;
    }

    pub fn middle(self: *const Arena) rl.Vector3 {
        const n = self.verts();
        if (n == 0) return mathx.zero3;
        var sx: f32 = 0;
        var sz: f32 = 0;
        for (0..n) |i| {
            sx += self.vx[i];
            sz += self.vz[i];
        }
        const k: f32 = @floatFromInt(n);
        return mathx.ground(sx / k, sz / k);
    }

    pub fn label(self: *const Arena) []const u8 {
        return nameText(&self.name);
    }
    pub fn setName(self: *Arena, s: []const u8) void {
        setNameIn(&self.name, s);
    }
};

/// APPEND-ONLY in spirit, like `gfx.Mat`: the editor's unit brushes are pinned to this enum's ORDER at comptime, and each `roleOf` reads its own entries as a CONTIGUOUS RUN off the first of them.
pub const FoeKind = enum(u8) { toad, archer, ogre, berserker, priest, slinger, brood_mother, broodling, brood_sac, shieldman, greatsword, shade, leechfly, rooted, shroom, bone_knight, delver, necromancer, fungal_deer, mushroom_mage, fen_lurker, spore_golem, bone_skitterer, ancient_priest, tolling_hollow, mourner, slumber_bloom, cinder_wake, rotgorger, birchwight, salt_husk, fish_spearman, fish_netter, fish_shaman, blinkbat, fungal_swordsman, fungal_magus, owlbear, druidess, bone_mimic, mastodon, corrupt_ent, slime };

pub const NFOE = @typeInfo(FoeKind).@"enum".fields.len;

pub fn foeName(k: FoeKind) [:0]const u8 {
    return switch (k) {
        .toad => "Giant Toad",
        .archer => "Skeleton Archer",
        .ogre => "Cyclops",
        .berserker => "Kobold Berserker",
        .priest => "Kobold Priest",
        .slinger => "Kobold Slinger",
        .brood_mother => "Brood Mother",
        .broodling => "Broodling",
        .brood_sac => "Egg Sac",
        .shieldman => "Skeleton Shieldman",
        .greatsword => "Skeleton Greatsword",
        .shade => "Shade",
        .leechfly => "Leechfly",
        .rooted => "The Rooted",
        .shroom => "Sporeling",
        .bone_knight => "Bone Knight",
        .delver => "Delver",
        .necromancer => "Necromancer",
        .fungal_deer => "Fungal Deer",
        .mushroom_mage => "Mushroom Mage",
        .fen_lurker => "Fen Lurker",
        .spore_golem => "Spore Homunculus",
        .bone_skitterer => "Bone Skitterer",
        .ancient_priest => "Ancient Priest",
        .tolling_hollow => "Tolling Hollow",
        .mourner => "Mourner",
        .slumber_bloom => "Slumber Bloom",
        .cinder_wake => "Cinder Wake",
        .rotgorger => "Rotgorger",
        .birchwight => "Birchwight",
        .salt_husk => "Salt Husk",
        .fish_spearman => "Fishman Spearman",
        .fish_netter => "Fishman Netter",
        .fish_shaman => "Fishman Shaman",
        .blinkbat => "Blinkbat",
        .fungal_swordsman => "Fungal Swordsman",
        .fungal_magus => "Fungal Magus",
        .owlbear => "Owlbear",
        .druidess => "Corrupted Druidess",
        .bone_mimic => "Bone Mimic",
        .mastodon => "Mastodon",
        .corrupt_ent => "Corrupt Ent",
        .slime => "Slime",
    };
}

/// **WHEN A PLACED BODY IS ON THE FIELD.** `derived` is the creature's own answer (`foeWhen`) and is what a row with no `when=` means, so a kind's default can be retuned without touching a map.
pub const FoeWhen = enum(u8) {
    derived,
    any,
    day,
    night,

    pub fn label(w: FoeWhen) [:0]const u8 {
        return switch (w) {
            .derived => "kind's own",
            .any => "day & night",
            .day => "day only",
            .night => "night only",
        };
    }
};

/// THE KIND'S OWN WINDOW, which is what `derived` resolves to. Exhaustive, so a creature cannot be added without saying when it is out.
pub fn foeWhen(k: FoeKind) FoeWhen {
    return switch (k) {
        // The dead do not walk in daylight. Both shade roles, and nothing else — a statue and a roost are BODIES that are present and inert, not absences.
        .shade, .mourner => .night,
        .toad, .archer, .ogre, .berserker, .priest, .slinger => .any,
        .brood_mother, .broodling, .brood_sac, .shieldman, .greatsword => .any,
        .leechfly, .rooted, .shroom, .bone_knight, .delver, .necromancer => .any,
        .fungal_deer, .mushroom_mage, .fen_lurker, .spore_golem => .any,
        .bone_skitterer, .ancient_priest, .tolling_hollow => .any,
        .slumber_bloom, .cinder_wake, .rotgorger, .birchwight, .salt_husk => .any,
        .fish_spearman, .fish_netter, .fish_shaman => .any,
        .blinkbat, .fungal_swordsman, .fungal_magus, .owlbear, .druidess, .bone_mimic, .mastodon, .corrupt_ent => .any,
        .slime => .any,
    };
}

comptime {
    for (@typeInfo(FoeKind).@"enum".fields) |f| {
        if (foeWhen(@enumFromInt(f.value)) == .derived) @compileError("worldfmt: foeWhen(" ++ f.name ++
            ") is `derived`, which is not an answer — it is the map row asking for one");
    }
}

pub const FoeAi = enum(u8) {
    hold,
    roam,
    roam_free,
    patrol,
};

pub const Wp = struct { x: f32 = 0, z: f32 = 0 };
pub const MAX_WP: usize = 8;

pub const MAX_SCHEDULES: usize = 32;
pub const MAX_SCHEDULE_SLOTS: usize = 8;
pub const ScheduleOrder = enum(u8) { hold, travel, patrol, roam, roam_free };

pub const ScheduleSlot = struct {
    start: f32 = 0,
    end: f32 = 0,
    order: ScheduleOrder = .hold,
    passive: bool = false,
    wp: [MAX_WP]Wp = [_]Wp{.{}} ** MAX_WP,
    nwp: u8 = 0,

    pub fn contains(self: ScheduleSlot, hour: f32) bool {
        const h = @mod(hour, 24);
        if (self.start == self.end) return true;
        return if (self.start < self.end) h >= self.start and h < self.end else h >= self.start or h < self.end;
    }

    pub fn route(self: *const ScheduleSlot) []const Wp {
        return self.wp[0..@min(self.nwp, MAX_WP)];
    }
};

pub const Schedule = struct {
    id: Id = [_]u8{0} ** ID_CAP,
    enabled: bool = true,
    slots: [MAX_SCHEDULE_SLOTS]ScheduleSlot = [_]ScheduleSlot{.{}} ** MAX_SCHEDULE_SLOTS,
    nslots: u8 = 0,

    pub fn label(self: *const Schedule) []const u8 {
        return idText(&self.id);
    }

    pub fn at(self: *const Schedule, hour: f32) ?u8 {
        if (!self.enabled) return null;
        for (self.slots[0..self.nslots], 0..) |slot, i| {
            if (slot.contains(hour)) return @intCast(i);
        }
        return null;
    }
};

pub fn canSchedule(kind: FoeKind) bool {
    return switch (kind) {
        .rooted, .fen_lurker, .slumber_bloom, .brood_sac => false,
        else => true,
    };
}

test "SCHEDULE hours wrap midnight, boundaries are exclusive, gaps and priority are explicit" {
    var s = Schedule{ .nslots = 2 };
    s.slots[0] = .{ .start = 22, .end = 3, .order = .travel };
    s.slots[1] = .{ .start = 6, .end = 18, .order = .patrol };
    for ([_]f32{ 22, 23.9, 0, 2.99, 24, -1 }) |h| try std.testing.expectEqual(@as(?u8, 0), s.at(h));
    for ([_]f32{ 3, 5.99, 18, 21.99 }) |h| try std.testing.expectEqual(@as(?u8, null), s.at(h));
    try std.testing.expectEqual(@as(?u8, 1), s.at(6));
    s.slots[1] = .{};
    try std.testing.expectEqual(@as(?u8, 0), s.at(0));
    try std.testing.expectEqual(@as(?u8, 1), s.at(12));
    s.enabled = false;
    try std.testing.expectEqual(@as(?u8, null), s.at(0));
}

test "SCHEDULE round trip, forward references, renaming and removal preserve unit assignments" {
    const text = TEST_HEAD ++
        \\foe: tolling_hollow 0 0 0 1 0.3 schedule=rounds
        \\npc: merchant 4 0 0 1 0.4 schedule=rounds
        \\schedule: rounds enabled=1
        \\  shift: 22 3 travel passive=1 wp=0,0 wp=10,0 wp=10,8
        \\  shift: 6 18 patrol wp=2,3 wp=5,6
    ;
    const m = try testMap(std.testing.allocator, text);
    defer std.testing.allocator.destroy(m);
    var buf: [8192]u8 = undefined;
    var stream = std.io.fixedBufferStream(&buf);
    try write(m, stream.writer());
    const back = try testMap(std.testing.allocator, stream.getWritten());
    defer std.testing.allocator.destroy(back);
    try std.testing.expectEqual(@as(usize, 1), back.nschedules);
    try std.testing.expectEqualDeep(m.schedules[0], back.schedules[0]);
    try std.testing.expectEqualDeep(m.foes[0], back.foes[0]);
    try std.testing.expectEqualDeep(m.npcs[0], back.npcs[0]);
    try std.testing.expect(back.renameSchedule(0, "evening_rounds"));
    try std.testing.expectEqualStrings("evening_rounds", idText(&back.foes[0].schedule));
    try std.testing.expectEqualStrings("evening_rounds", idText(&back.npcs[0].schedule));
    back.removeSchedule(0);
    try std.testing.expectEqual(@as(usize, 0), back.nschedules);
    try std.testing.expectEqual(@as(usize, 1), back.nfoes);
    try std.testing.expectEqual(@as(usize, 1), back.nnpcs);
    try std.testing.expectEqualStrings("", idText(&back.foes[0].schedule));
    try std.testing.expectEqualStrings("", idText(&back.npcs[0].schedule));
}

test "SCHEDULE malformed and impossible authored orders fail loudly" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    const rows = [_]struct { text: []const u8, err: anyerror }{
        .{ .text = "schedule: a\nschedule: a\n", .err = ParseError.DuplicateSchedule },
        .{ .text = "shift: 0 4 patrol\n", .err = ParseError.NoOwner },
        .{ .text = "schedule: a\nshift: 24 4 patrol\n", .err = ParseError.BadNumber },
        .{ .text = "schedule: a\nshift: 23.999 4 patrol\n", .err = ParseError.BadNumber },
        .{ .text = "schedule: a\nshift: 0 nan patrol\n", .err = ParseError.BadNumber },
        .{ .text = "schedule: a\nshift: 0 4 patrol bad=1\n", .err = ParseError.UnknownKey },
        .{ .text = "schedule: a\nshift: 0 4 patrol wp=0,0 wp=0,0 wp=0,0 wp=0,0 wp=0,0 wp=0,0 wp=0,0 wp=0,0 wp=0,0\n", .err = ParseError.TooManyWaypoints },
        .{ .text = "foe: toad 0 0 0 1 0 schedule=missing\n", .err = ParseError.UnknownRef },
        .{ .text = "npc: merchant 0 0 0 1 0 schedule=missing\n", .err = ParseError.UnknownRef },
        .{ .text = "schedule: a\nfoe: slumber_bloom 0 0 0 1 0 schedule=a\n", .err = ParseError.ImmobileSchedule },
    };
    for (rows) |r| {
        const doc = try std.mem.concat(std.testing.allocator, u8, &.{ TEST_HEAD, r.text });
        defer std.testing.allocator.free(doc);
        try std.testing.expectError(r.err, parse(doc, m, &line));
    }
}

pub const Foe = struct {
    kind: FoeKind = .toad,
    x: f32 = 0,
    z: f32 = 0,
    yaw: f32 = 0,
    scale: f32 = 1,
    seed: f32 = 0,
    ai: FoeAi = .hold,
    schedule: Id = [_]u8{0} ** ID_CAP,
    when: FoeWhen = .derived,
    /// POSTED IN THE CHAMBER, not on the hill over it. A row without it is the outdoor placement it always was.
    under: bool = false,
    wp: [MAX_WP]Wp = [_]Wp{.{}} ** MAX_WP,
    nwp: u8 = 0,

    pub fn window(self: *const Foe) FoeWhen {
        return if (self.when == .derived) foeWhen(self.kind) else self.when;
    }

    pub fn route(self: *const Foe) []const Wp {
        return self.wp[0..@min(self.nwp, MAX_WP)];
    }

    pub fn translate(self: *Foe, dx: f32, dz: f32) void {
        self.x += dx;
        self.z += dz;
        self.moveRoute(dx, dz);
    }

    pub fn moveRoute(self: *Foe, dx: f32, dz: f32) void {
        if (dx == 0 and dz == 0) return;
        for (self.wp[0..@min(self.nwp, MAX_WP)]) |*q| {
            q.x += dx;
            q.z += dz;
        }
    }
};

/// THERE IS ONE FOE LIMIT AND IT IS `MAX_FOES`. `foe.resetGroup` fills a fixed slab and `continue`s past the overflow, so a per-kind cap under the global one was a body the map placed, the editor drew and the save counted but the level never spawned.
pub const MAX_PER_KIND: usize = MAX_FOES;

pub const Runway = struct { x: f32 = -3.4, z: f32 = -44, x1: f32 = 3.4, z1: f32 = 30 };

pub const ID_CAP: usize = 24;
pub const Id = [ID_CAP]u8;

pub const MAX_NPCS: usize = 32;
pub const MAX_TRIGGERS: usize = 64;
pub const MAX_CONDS: usize = 8;
pub const MAX_ACTS: usize = 8;
pub const MAX_DIALOGS: usize = 32;
pub const MAX_NODES: usize = 192;
pub const MAX_CHOICES: usize = 5;
pub const MAX_GATES: usize = 64;
pub const MAX_DACTS: usize = 128;
pub const MAX_FLAGS: usize = 48;
pub const MAX_COUNTERS: usize = 48;
pub const MAX_TIMERS: usize = 16;
pub const DTEXT_CAP: usize = 8192;

pub const NO_NODE: u16 = 0xFFFF;
pub const NO_DIALOG: u16 = 0xFFFF;
pub const END_TARGET = "end";

pub const Span = struct { at: u32 = 0, len: u16 = 0 };

pub fn setId(dst: *Id, s: []const u8) !void {
    if (s.len >= ID_CAP) return ParseError.NameTooLong;
    dst.* = [_]u8{0} ** ID_CAP;
    @memcpy(dst[0..s.len], s);
}

/// `#` STARTS A COMMENT AND THE FORMAT HAS NO ESCAPE, so an authored byte that would truncate its own line is turned at the two doors every authored string goes through.
pub const COMMENT = '#';
fn uncomment(dst: []u8) void {
    for (dst) |*c| {
        if (c.* == COMMENT) c.* = '_';
    }
}

/// …AND IN A TOKENISED RECORD A SPACE TRUNCATES THE NAME THE SAME WAY `#` TRUNCATES THE LINE. `zone:`, `location:`
/// and `arena:` are POSITIONAL, so a name with a space in it shifts every column after it and the map the editor
/// just wrote comes back a LOAD ERROR. The three name fields' own tooltips have always promised this.
fn untoken(dst: []u8) void {
    for (dst) |*c| {
        if (c.* == COMMENT or c.* == ' ' or c.* == '\t') c.* = '_';
    }
}

/// THE EDITOR'S POLICY, where `setId` is the PARSER'S: a name too long is CUT, not refused, and the cap comes off the destination so an `Id` cell
/// and a `NAME_CAP` cell take the same call. One byte is always held back for the terminator `nameText` reads.
pub fn setNameIn(dst: []u8, s: []const u8) void {
    @memset(dst, 0);
    const n = @min(s.len, dst.len - 1);
    @memcpy(dst[0..n], s[0..n]);
    untoken(dst[0..n]);
}

/// The one authored name read as the REST OF ITS LINE (`name:`), so it keeps its spaces and only owes the comment byte.
pub fn setLineIn(dst: []u8, s: []const u8) void {
    @memset(dst, 0);
    const n = @min(s.len, dst.len - 1);
    @memcpy(dst[0..n], s[0..n]);
    uncomment(dst[0..n]);
}

pub fn nameText(src: []const u8) []const u8 {
    return std.mem.sliceTo(src, 0);
}

pub fn idText(id: *const Id) []const u8 {
    return nameText(id);
}

pub const Cmp = enum(u8) {
    lt,
    le,
    eq,
    ge,
    gt,

    pub fn tok(c: Cmp) []const u8 {
        return switch (c) {
            .lt => "<",
            .le => "<=",
            .eq => "=",
            .ge => ">=",
            .gt => ">",
        };
    }
    pub fn holdsOf(c: Cmp, comptime T: type, a: T, b: T) bool {
        return switch (c) {
            .lt => a < b,
            .le => a <= b,
            .eq => a == b,
            .ge => a >= b,
            .gt => a > b,
        };
    }
    pub fn holds(c: Cmp, a: i64, b: i64) bool {
        return holdsOf(c, i64, a, b);
    }
    pub fn holdsF(c: Cmp, a: f32, b: f32) bool {
        return holdsOf(c, f32, a, b);
    }
};

fn cmpFromTok(s: []const u8) !Cmp {
    inline for (@typeInfo(Cmp).@"enum".fields) |f| {
        const c: Cmp = @enumFromInt(f.value);
        if (std.mem.eql(u8, s, c.tok())) return c;
    }
    return ParseError.BadKind;
}

pub const CondKind = enum(u8) {
    always,
    never,
    flag,
    counter,
    timer,
    elapsed,
    region,
    near,
    talked,
    deaths,
    alive,
};

pub const Cond = struct {
    kind: CondKind = .always,
    slot: u16 = 0,
    ref: Span = .{},
    foe: FoeKind = .toad,
    cmp: Cmp = .ge,
    n: i32 = 0,
    r: f32 = 0,
    x: f32 = 0,
    z: f32 = 0,
    x1: f32 = 0,
    z1: f32 = 0,
    on: bool = false,
};

pub const Setop = enum(u8) { off, on, flip };
pub const Countop = enum(u8) { set, add, sub };

pub const ActKind = enum(u8) {
    dialog,
    text,
    flag,
    counter,
    timer,
    wait,
    preserve,
    shop,
    smithy,
};

pub const Act = struct {
    kind: ActKind = .preserve,
    slot: u16 = 0,
    ref: Span = .{},
    setop: Setop = .on,
    countop: Countop = .set,
    n: i32 = 0,
    v: f32 = 0,
    line: Span = .{},
};

pub const Trigger = struct {
    id: Id = [_]u8{0} ** ID_CAP,
    pri: i32 = 0,
    once: bool = true,
    wip: bool = false,
    conds: [MAX_CONDS]Cond = undefined,
    nconds: u8 = 0,
    acts: [MAX_ACTS]Act = undefined,
    nacts: u8 = 0,

    pub fn label(self: *const Trigger) []const u8 {
        return idText(&self.id);
    }
    pub fn condSlice(self: *const Trigger) []const Cond {
        return self.conds[0..self.nconds];
    }
    pub fn actSlice(self: *const Trigger) []const Act {
        return self.acts[0..self.nacts];
    }
};

pub const Choice = struct {
    label: Span = .{},
    target: Span = .{},
    next: u16 = NO_NODE,
    gate: i16 = -1,
    act0: u16 = 0,
    nact: u8 = 0,
};

pub const Node = struct {
    id: Id = [_]u8{0} ** ID_CAP,
    who: Span = .{},
    text: Span = .{},
    choices: [MAX_CHOICES]Choice = undefined,
    nchoices: u8 = 0,
    thenRef: Span = .{},
    next: u16 = NO_NODE,
    act0: u16 = 0,
    nact: u8 = 0,

    pub fn choiceSlice(self: *const Node) []const Choice {
        return self.choices[0..self.nchoices];
    }
};

pub const Dialog = struct {
    id: Id = [_]u8{0} ** ID_CAP,
    node0: u16 = 0,
    nnodes: u16 = 0,
    synth: bool = false,

    pub fn label(self: *const Dialog) []const u8 {
        return idText(&self.id);
    }
};

pub const TALK_SAY_CAP: usize = 240;
pub const TALK_LABEL_CAP: usize = 44;

pub const Does = enum(u8) {
    leave,
    again,
    shop,
    smithy,

    pub fn label(d: Does) [:0]const u8 {
        return switch (d) {
            .leave => "ends it",
            .again => "back to the top",
            .shop => "opens the SHOP",
            .smithy => "opens the SMITHY",
        };
    }

    pub fn act(d: Does) ?ActKind {
        return switch (d) {
            .leave, .again => null,
            .shop => .shop,
            .smithy => .smithy,
        };
    }
};

pub const TalkRow = struct {
    text: [TALK_LABEL_CAP]u8 = [_]u8{0} ** TALK_LABEL_CAP,
    len: u8 = 0,
    does: Does = .leave,

    pub fn label(self: *const TalkRow) []const u8 {
        return self.text[0..self.len];
    }
    pub fn setLabel(self: *TalkRow, s: []const u8) void {
        self.len = @intCast(@min(s.len, TALK_LABEL_CAP));
        @memcpy(self.text[0..self.len], s[0..self.len]);
    }
};

pub const Talk = struct {
    say: [TALK_SAY_CAP]u8 = [_]u8{0} ** TALK_SAY_CAP,
    sayLen: u16 = 0,
    who: [TALK_LABEL_CAP]u8 = [_]u8{0} ** TALK_LABEL_CAP,
    whoLen: u8 = 0,
    rows: [MAX_CHOICES]TalkRow = [_]TalkRow{.{}} ** MAX_CHOICES,
    nrows: u8 = 0,

    pub fn line(self: *const Talk) []const u8 {
        return self.say[0..self.sayLen];
    }
    pub fn setLine(self: *Talk, s: []const u8) void {
        self.sayLen = @intCast(@min(s.len, TALK_SAY_CAP));
        @memcpy(self.say[0..self.sayLen], s[0..self.sayLen]);
    }
    pub fn speaker(self: *const Talk) []const u8 {
        return self.who[0..self.whoLen];
    }
    pub fn setSpeaker(self: *Talk, s: []const u8) void {
        self.whoLen = @intCast(@min(s.len, TALK_LABEL_CAP));
        @memcpy(self.who[0..self.whoLen], s[0..self.whoLen]);
    }
};

pub const TALK_NODE: []const u8 = "root";

pub fn seedTalk(kind: NpcKind, t: *Talk) void {
    switch (kind) {
        .merchant => {
            t.setLine("Salt and iron, traveller. Both keep, and both are worth the carrying.");
            t.rows[0] = .{ .does = .shop };
            t.rows[0].setLabel("Show me your wares.");
            t.rows[1] = .{ .does = .leave };
            t.rows[1].setLabel("Nothing today.");
            t.nrows = 2;
        },
        .smith => {
            t.setLine("Bring me stone and I will fold it in. The wood gives up its iron slowly.");
            t.rows[0] = .{ .does = .smithy };
            t.rows[0].setLabel("Work my blade.");
            t.rows[1] = .{ .does = .leave };
            t.rows[1].setLabel("Another time.");
            t.nrows = 2;
        },
        .wanderer => {
            t.setLine("You have the look of one who walks a long road alone.");
            t.rows[0] = .{ .does = .leave };
            t.rows[0].setLabel("And you.");
            t.nrows = 1;
        },
    }
}

fn seedDialogs(m: *Map) !void {
    for (m.npcs[0..m.nnpcs]) |*p| {
        if (p.dlg != NO_DIALOG) continue;
        var nb: [ID_CAP]u8 = undefined;
        const name = std.fmt.bufPrint(&nb, "{s}_default", .{@tagName(p.kind)}) catch return ParseError.NameTooLong;
        if (m.findDialog(name)) |at| {
            p.dlg = at;
            continue;
        }
        var t = Talk{};
        seedTalk(p.kind, &t);
        const at = try addTalk(m, name, &t);
        m.dialogs[at].synth = true;
        p.dlg = at;
    }
}

pub fn prepareDialogs(m: *Map) !void {
    for (m.npcSlice()) |p| {
        if (p.dlg != NO_DIALOG) continue;
        loadScratch = m.*;
        try seedDialogs(&loadScratch);
        m.* = loadScratch;
        return;
    }
}

pub fn readTalk(m: *const Map, dlg: u16) ?Talk {
    const d = m.dialogAt(dlg) orelse return null;
    if (d.nnodes != 1) return null;
    const nd = &m.nodes[d.node0];
    if (nd.nact != 0) return null;
    if (nd.text.len > TALK_SAY_CAP or nd.who.len > TALK_LABEL_CAP) return null;
    if (nd.nchoices == 0 and nd.next != NO_NODE) return null;
    var t = Talk{};
    t.setLine(m.spanText(nd.text));
    t.setSpeaker(m.spanText(nd.who));
    for (nd.choiceSlice()) |*c| {
        if (c.gate >= 0 or c.nact > 1 or c.label.len > TALK_LABEL_CAP) return null;
        const acts = m.dactRun(c.act0, c.nact);
        var does: Does = if (c.next == NO_NODE) .leave else if (c.next == d.node0) .again else return null;
        if (acts.len == 1) {
            if (c.next != NO_NODE) return null;
            does = switch (acts[0].kind) {
                .shop => .shop,
                .smithy => .smithy,
                else => return null,
            };
        }
        t.rows[t.nrows] = .{ .does = does };
        t.rows[t.nrows].setLabel(m.spanText(c.label));
        t.nrows += 1;
    }
    return t;
}

fn rebaseDialog(m: *Map, d: *Dialog, nodes: []Node, acts: []Act, nn: *u16, na: *u16) !void {
    const shift = @as(i32, nn.*) - @as(i32, d.node0);
    for (m.nodesOf(d)) |*src| {
        if (nn.* >= MAX_NODES) return ParseError.TooManyNodes;
        var nd = src.*;
        nd.act0 = na.*;
        for (m.dactRun(src.act0, src.nact)) |*a| {
            if (na.* >= MAX_DACTS) return ParseError.TooManyActs;
            acts[na.*] = a.*;
            na.* += 1;
        }
        if (nd.next != NO_NODE) nd.next = @intCast(@as(i32, nd.next) + shift);
        for (nd.choices[0..nd.nchoices], src.choices[0..src.nchoices]) |*c, *csrc| {
            c.act0 = na.*;
            for (m.dactRun(csrc.act0, csrc.nact)) |*a| {
                if (na.* >= MAX_DACTS) return ParseError.TooManyActs;
                acts[na.*] = a.*;
                na.* += 1;
            }
            if (c.next != NO_NODE) c.next = @intCast(@as(i32, c.next) + shift);
        }
        nodes[nn.*] = nd;
        nn.* += 1;
    }
}

pub fn writeTalk(m: *Map, dlg: u16, t: *const Talk) !void {
    if (dlg >= m.ndialogs) return ParseError.UnknownRef;
    compactText(m);
    var nodes: [MAX_NODES]Node = undefined;
    var acts: [MAX_DACTS]Act = undefined;
    // STAGED, LIKE THE NODES: a cap or a full text arena returns out of the middle of the walk, and a dialog
    // whose run was already re-based over the OLD `m.nodes` reads another conversation's lines from then on.
    var runs: [MAX_DIALOGS]struct { at: u16, n: u16 } = undefined;
    var nn: u16 = 0;
    var na: u16 = 0;

    for (m.dialogs[0..m.ndialogs], 0..) |*d, di| {
        const at = nn;
        if (di == dlg) {
            if (nn >= MAX_NODES) return ParseError.TooManyNodes;
            var nd = Node{ .act0 = na };
            try setId(&nd.id, TALK_NODE);
            nd.text = try m.addText(t.line());
            nd.who = try m.addText(t.speaker());
            nd.next = NO_NODE;
            for (t.rows[0..t.nrows]) |*r| {
                if (r.len == 0) continue;
                var c = Choice{ .act0 = na };
                c.label = try m.addText(r.label());
                switch (r.does) {
                    .again => {
                        c.target = try m.addText(TALK_NODE);
                        c.next = at;
                    },
                    else => {
                        c.target = Span{};
                        c.next = NO_NODE;
                    },
                }
                if (r.does.act()) |k| {
                    if (na >= MAX_DACTS) return ParseError.TooManyActs;
                    acts[na] = .{ .kind = k };
                    na += 1;
                    c.nact = 1;
                }
                nd.choices[nd.nchoices] = c;
                nd.nchoices += 1;
            }
            if (nd.nchoices == 0) nd.thenRef = Span{};
            nodes[nn] = nd;
            nn += 1;
        } else {
            try rebaseDialog(m, d, &nodes, &acts, &nn, &na);
        }
        runs[di] = .{ .at = at, .n = nn - at };
    }

    for (m.dialogs[0..m.ndialogs], 0..) |*d, di| {
        d.node0 = runs[di].at;
        d.nnodes = runs[di].n;
    }
    @memcpy(m.nodes[0..nn], nodes[0..nn]);
    @memcpy(m.dacts[0..na], acts[0..na]);
    m.nnodes = nn;
    m.ndacts = na;
}

pub fn compactText(m: *Map) void {
    var out: [DTEXT_CAP]u8 = undefined;
    var n: u32 = 0;

    const H = struct {
        fn move(map: *const Map, buf: []u8, at: *u32, s: *Span) void {
            const txt = map.spanText(s.*);
            if (txt.len == 0) {
                s.* = .{};
                return;
            }
            if (std.mem.indexOf(u8, buf[0..at.*], txt)) |hit| {
                s.* = .{ .at = @intCast(hit), .len = @intCast(txt.len) };
                return;
            }
            @memcpy(buf[at.*..][0..txt.len], txt);
            s.* = .{ .at = at.*, .len = @intCast(txt.len) };
            at.* += @intCast(txt.len);
        }
    };

    for (m.npcs[0..m.nnpcs]) |*p| {
        H.move(m, &out, &n, &p.call);
        H.move(m, &out, &n, &p.dlgRef);
    }
    for (m.trigs[0..m.ntrigs]) |*t| {
        for (t.conds[0..t.nconds]) |*c| H.move(m, &out, &n, &c.ref);
        for (t.acts[0..t.nacts]) |*a| {
            H.move(m, &out, &n, &a.ref);
            H.move(m, &out, &n, &a.line);
        }
    }
    for (m.gates[0..m.ngates]) |*c| H.move(m, &out, &n, &c.ref);
    for (m.dacts[0..m.ndacts]) |*a| {
        H.move(m, &out, &n, &a.ref);
        H.move(m, &out, &n, &a.line);
    }
    for (m.nodes[0..m.nnodes]) |*nd| {
        H.move(m, &out, &n, &nd.who);
        H.move(m, &out, &n, &nd.text);
        H.move(m, &out, &n, &nd.thenRef);
        for (nd.choices[0..nd.nchoices]) |*c| {
            H.move(m, &out, &n, &c.label);
            H.move(m, &out, &n, &c.target);
        }
    }

    @memcpy(m.dtext[0..n], out[0..n]);
    m.ndtext = n;
}

fn eachCond(m: *Map, ctx: anytype, comptime visit: fn (@TypeOf(ctx), *Cond) void) void {
    for (m.trigs[0..m.ntrigs]) |*t| {
        for (t.conds[0..t.nconds]) |*c| visit(ctx, c);
    }
    for (m.gates[0..m.ngates]) |*c| visit(ctx, c);
}

fn eachAct(m: *Map, ctx: anytype, comptime visit: fn (@TypeOf(ctx), *Act) void) void {
    for (m.trigs[0..m.ntrigs]) |*t| {
        for (t.acts[0..t.nacts]) |*a| visit(ctx, a);
    }
    for (m.dacts[0..m.ndacts]) |*a| visit(ctx, a);
}

pub const Broke = struct { conds: usize = 0 };

/// The FOE table's counterpart to `removeNpc`. Nothing refers to a foe by index — a trigger names a `FoeKind` —
/// so there is no reference to patch, and the editor's four delete paths owe the shift to one place.
pub fn removeFoe(m: *Map, i: usize) void {
    if (i >= m.nfoes) return;
    std.mem.copyForwards(Foe, m.foes[i .. m.nfoes - 1], m.foes[i + 1 .. m.nfoes]);
    m.nfoes -= 1;
}

pub fn removeNpc(m: *Map, i: usize) Broke {
    var broke = Broke{};
    if (i >= m.nnpcs) return broke;
    std.mem.copyForwards(Npc, m.npcs[i .. m.nnpcs - 1], m.npcs[i + 1 .. m.nnpcs]);
    m.nnpcs -= 1;

    const Fix = struct {
        gone: u16,
        n: *usize,
        fn go(self: @This(), c: *Cond) void {
            if (c.kind != .near) return;
            if (c.slot == self.gone) {
                c.kind = .never;
                c.slot = 0;
                self.n.* += 1;
            } else if (c.slot > self.gone) c.slot -= 1;
        }
    };
    eachCond(m, Fix{ .gone = @intCast(i), .n = &broke.conds }, Fix.go);
    return broke;
}

pub fn dialogUsers(m: *const Map, dlg: u16) usize {
    var n: usize = 0;
    for (m.npcs[0..m.nnpcs]) |*p| {
        if (p.dlg == dlg) n += 1;
    }
    for (m.trigs[0..m.ntrigs]) |*t| {
        for (t.conds[0..t.nconds]) |*c| {
            if (c.kind == .talked and c.ref.len != 0 and c.slot == dlg) n += 1;
        }
        for (t.acts[0..t.nacts]) |*a| {
            if (a.kind == .dialog and a.ref.len != 0 and a.slot == dlg) n += 1;
        }
    }
    for (m.gates[0..m.ngates]) |*c| {
        if (c.kind == .talked and c.ref.len != 0 and c.slot == dlg) n += 1;
    }
    for (m.dacts[0..m.ndacts]) |*a| {
        if (a.kind == .dialog and a.ref.len != 0 and a.slot == dlg) n += 1;
    }
    return n;
}

pub fn removeDialog(m: *Map, dlg: u16) bool {
    if (dlg >= m.ndialogs or dialogUsers(m, dlg) > 0) return false;

    var nodes: [MAX_NODES]Node = undefined;
    var acts: [MAX_DACTS]Act = undefined;
    var nn: u16 = 0;
    var na: u16 = 0;
    for (m.dialogs[0..m.ndialogs], 0..) |*d, di| {
        if (di == dlg) continue;
        const at = nn;
        rebaseDialog(m, d, &nodes, &acts, &nn, &na) catch unreachable;
        d.node0 = at;
        d.nnodes = nn - at;
    }
    @memcpy(m.nodes[0..nn], nodes[0..nn]);
    @memcpy(m.dacts[0..na], acts[0..na]);
    m.nnodes = nn;
    m.ndacts = na;
    // The gone dialog's choice gates go with it, or an orphaned `talked` still counts as a user of the dialog it names.
    var gates: [MAX_GATES]Cond = undefined;
    var ng: usize = 0;
    for (m.nodes[0..nn]) |*nd| {
        for (nd.choices[0..nd.nchoices]) |*c| {
            if (c.gate < 0) continue;
            gates[ng] = m.gates[@intCast(c.gate)];
            c.gate = @intCast(ng);
            ng += 1;
        }
    }
    @memcpy(m.gates[0..ng], gates[0..ng]);
    m.ngates = ng;

    std.mem.copyForwards(Dialog, m.dialogs[dlg .. m.ndialogs - 1], m.dialogs[dlg + 1 .. m.ndialogs]);
    m.ndialogs -= 1;

    for (m.npcs[0..m.nnpcs]) |*p| {
        if (p.dlg != NO_DIALOG and p.dlg > dlg) p.dlg -= 1;
    }
    const Fix = struct {
        gone: u16,
        fn cond(self: @This(), c: *Cond) void {
            if (c.kind == .talked and c.slot > self.gone) c.slot -= 1;
        }
        fn act(self: @This(), a: *Act) void {
            if (a.kind == .dialog and a.slot > self.gone) a.slot -= 1;
        }
    };
    eachCond(m, Fix{ .gone = dlg }, Fix.cond);
    eachAct(m, Fix{ .gone = dlg }, Fix.act);
    compactText(m);
    return true;
}

pub fn freeDialogName(m: *const Map, buf: []u8, kind: NpcKind) []const u8 {
    var i: usize = 0;
    while (i < MAX_DIALOGS * 2) : (i += 1) {
        const nm = std.fmt.bufPrint(buf, "{s}_talk{d}", .{ @tagName(kind), i }) catch return "talk";
        if (m.findDialog(nm) == null) return nm;
    }
    return "talk";
}

pub fn addTalk(m: *Map, name: []const u8, t: *const Talk) !u16 {
    if (m.ndialogs >= MAX_DIALOGS) return ParseError.TooManyDialogs;
    if (m.findDialog(name) != null) return ParseError.UnknownRef;
    var d = Dialog{ .node0 = @intCast(m.nnodes) };
    try setId(&d.id, name);
    m.dialogs[m.ndialogs] = d;
    const at: u16 = @intCast(m.ndialogs);
    m.ndialogs += 1;
    errdefer m.ndialogs -= 1;
    try writeTalk(m, at, t);
    return at;
}

/// APPEND-ONLY, for `FoeKind`'s reason: it is an `enum(u8)` and the editor's own picker indexes it by ordinal. The MAP FILE is safe either way — `parseScript` reads the kind back by TAG (`enumFromName`).
pub const NpcKind = enum(u8) { wanderer, merchant, smith };

pub fn npcName(k: NpcKind) [:0]const u8 {
    return switch (k) {
        .wanderer => "Wanderer",
        .merchant => "Caravaneer",
        .smith => "Mossbeard",
    };
}

pub const NPC_ROAM_MAX: f32 = 8.0;

pub const Npc = struct {
    schedule: Id = [_]u8{0} ** ID_CAP,
    kind: NpcKind = .wanderer,
    x: f32 = 0,
    z: f32 = 0,
    yaw: f32 = 0,
    scale: f32 = 1,
    seed: f32 = 0,
    roam: f32 = 0,
    call: Span = .{},
    dlgRef: Span = .{},
    dlg: u16 = NO_DIALOG,
    /// Posted in the chamber rather than on the hill over it.
    under: bool = false,
};

pub const SOIL_N: usize = @intCast(gfx.SOIL_N);
pub const SOIL_CELLS: usize = SOIL_N * SOIL_N;

pub const Soil = enum(u8) {
    none,
    dirt,
    turf,
    stone,
    silt,
    ash,
    moss,
    bone,
    cinder,
    spore,
    bloom,
    sand,

    pub const N = @typeInfo(Soil).@"enum".fields.len;

    pub fn defaultEdge(s: Soil) Edge {
        return switch (s) {
            .stone => .tiled,
            .bone => .speckle,
            .cinder => .frayed,
            .bloom => .blend,
            else => .natural,
        };
    }
};

/// `water` is 0, which is what every map written before this comes up as.
pub const Liquid = enum(u8) {
    water,
    oil,
    fungal,
    lava,

    pub const N = @typeInfo(Liquid).@"enum".fields.len;

    pub fn label(l: Liquid) [:0]const u8 {
        return switch (l) {
            .water => "water",
            .oil => "oil",
            .fungal => "fungal",
            .lava => "lava",
        };
    }

    pub fn fromTag(s: []const u8) ?Liquid {
        return std.meta.stringToEnum(Liquid, s);
    }
};

pub const Edge = enum(u8) {
    blend,
    natural,
    frayed,
    jagged,
    straight,
    tiled,
    scallop,
    speckle,

    pub const N = @typeInfo(Edge).@"enum".fields.len;

    pub fn label(e: Edge) [:0]const u8 {
        return switch (e) {
            .blend => "blend",
            .natural => "natural",
            .frayed => "frayed",
            .jagged => "jagged",
            .straight => "straight",
            .tiled => "tiled",
            .scallop => "scallop",
            .speckle => "speckle",
        };
    }

    pub fn fromTag(s: []const u8) ?Edge {
        return std.meta.stringToEnum(Edge, s);
    }
};

comptime {
    // `shaders.zig`'s `soilColor(id)` carries one branch per id from 1 up; a soil added without a colour there comes out as the fallback, which is a new material that draws as moss. `paintedSoil` branches on SAND's ordinal besides, for its grain.
    std.debug.assert(Soil.N == 12);
    std.debug.assert(@intFromEnum(Soil.sand) == 11);
    // …AND `shaders.zig`'s `edgeShape(e)` BRANCHES ON THESE ORDINALS, 0..7 in this order: an inserted row would silently re-point every stroke in every map at the wrong shape.
    std.debug.assert(Edge.N == 8);
    std.debug.assert(@intFromEnum(Edge.blend) == 0);
    std.debug.assert(@intFromEnum(Edge.natural) == 1);
    std.debug.assert(@intFromEnum(Edge.frayed) == 2);
    std.debug.assert(@intFromEnum(Edge.jagged) == 3);
    std.debug.assert(@intFromEnum(Edge.straight) == 4);
    std.debug.assert(@intFromEnum(Edge.tiled) == 5);
    std.debug.assert(@intFromEnum(Edge.scallop) == 6);
    std.debug.assert(@intFromEnum(Edge.speckle) == 7);
    // …and `shaders.liquidTone` is a flat 3-per-kind array indexed by THIS ordinal.
    std.debug.assert(Liquid.N == gfx.LIQUID_N);
    std.debug.assert(@intFromEnum(Liquid.water) == 0);
    const art = @import("../props/propart.zig");
    for (0..Liquid.N) |i| {
        const tag = upperTag(@tagName(@as(Liquid, @enumFromInt(i))));
        for ([3][]const u8{ "_SHALLOW", "_MID", "_DEEP" }, 0..) |depth, k| {
            const want = mathx.colVec(@field(art, tag ++ depth));
            const got = props.LIQUID_TONES[i * 3 + k];
            std.debug.assert(got.x == want.x and got.y == want.y and got.z == want.z);
        }
    }
}

fn upperTag(comptime s: []const u8) []const u8 {
    comptime {
        var out: [s.len]u8 = undefined;
        for (s, 0..) |c, i| out[i] = std.ascii.toUpper(c);
        const frozen = out;
        return &frozen;
    }
}

fn defaultEdgeByte(id: u8) u8 {
    return @intFromEnum(@as(Soil, @enumFromInt(@min(id, Soil.N - 1))).defaultEdge());
}

fn edgesAllDefault(m: *const Map) bool {
    for (m.soil, m.soilEdge) |id, e| {
        if (e != defaultEdgeByte(id)) return false;
    }
    return true;
}

fn fillLegacyEdges(m: *Map) void {
    for (m.soil, 0..) |id, i| m.soilEdge[i] = defaultEdgeByte(id);
}

pub const COV_FULL: u8 = 255;
/// A sculpt eases over most of its disc, from this share of the radius out to the rim; a carve's own feather is the rim cell alone.
pub const SCULPT_FEATHER: f32 = 0.15;

pub fn covF(v: u8) f32 {
    return @as(f32, @floatFromInt(v)) / 255.0;
}

/// `mathx.clampF` and not `std.math.clamp`: that one PROPAGATES a NaN, and a NaN reaching `@intFromFloat` on a `u8` is illegal behaviour rather than a bad byte.
pub fn covByte(v: f32) u8 {
    return @intFromFloat(mathx.clampF(v, 0, 1) * 255.0 + 0.5);
}

const BRUSH_CORE: f32 = 0.55;

fn brushFalloff(d: f32, radius: f32) f32 {
    if (radius <= 0) return 1;
    const core = radius * BRUSH_CORE;
    if (d <= core) return 1;
    const u = mathx.clampF((radius - d) / (radius - core), 0, 1);
    return u * u * (3.0 - 2.0 * u);
}

pub fn gridIndex(half: f32, n: usize, px: f32, pz: f32) ?usize {
    if (half <= 0) return null;
    const t = (px + half) / (2 * half);
    const u = (pz + half) / (2 * half);
    if (!(t >= 0 and t < 1) or !(u >= 0 and u < 1)) return null;
    const nf: f32 = @floatFromInt(n);
    const cx = @min(@as(usize, @intFromFloat(t * nf)), n - 1);
    const cz = @min(@as(usize, @intFromFloat(u * nf)), n - 1);
    return cz * n + cx;
}

pub fn cellCentre(half: f32, cell: f32, i: usize) f32 {
    return -half + (@as(f32, @floatFromInt(i)) + 0.5) * cell;
}

/// A CELL LATTICE'S SPACING — `2 * half` over `n`, because a cell grid has no phantom column to divide out.
/// The point lattices divide by `n - 1` (`heightStepFor`, `caves.cellStep`); the two are one keystroke apart.
pub fn cellStepFor(half: f32, n: usize) f32 {
    return 2 * half / @as(f32, @floatFromInt(n));
}

pub fn cellAxis(half: f32, n: usize, w: f32) usize {
    if (n == 0 or !(half > 0)) return 0;
    const cell = cellStepFor(half, n);
    const hi: f32 = @floatFromInt(n - 1);
    return @min(@as(usize, @intFromFloat(mathx.clampF((w + half) / cell, 0, hi))), n - 1);
}

pub const WATER_N: usize = @intCast(gfx.WATER_N);
pub const WATER_CELLS: usize = WATER_N * WATER_N;

pub const HEIGHT_N: usize = @intCast(gfx.HEIGHT_N);
pub const HEIGHT_CELLS: usize = HEIGHT_N * HEIGHT_N;

/// THE TERRAIN LATTICE'S SPACING, and the ONE place the phantom column is divided out: `2 * half` over the CELLS between the points, never over the points.
pub fn heightStepFor(half: f32) f32 {
    return 2 * half / @as(f32, @floatFromInt(HEIGHT_N - 1));
}

comptime {
    // `gfx` is BELOW this file and cannot import it, so it carries its own cell-lattice divide (`fieldCell`); the two halves of one field must agree.
    std.debug.assert(cellStepFor(DEFAULT_HALF, WATER_N) == gfx.fieldCell(DEFAULT_HALF, gfx.WATER_N));
    std.debug.assert(cellStepFor(DEFAULT_HALF, SOIL_N) == gfx.fieldCell(DEFAULT_HALF, gfx.SOIL_N));
    std.debug.assert(heightStepFor(DEFAULT_HALF) != cellStepFor(DEFAULT_HALF, HEIGHT_N));
}
pub const HEIGHT_STEP: f32 = 0.25;
/// One terrain height. 16 bits at 0.25 m; the zero sits 1024 m up the range because a 1000 m map cannot descend more than tan 40° × 1000 m = 839 m walkably, and everything else is headroom.
pub const Hgt = u16;
pub const HEIGHT_ZERO: Hgt = 4096;
pub const HEIGHT_MIN: f32 = -@as(f32, @floatFromInt(HEIGHT_ZERO)) * HEIGHT_STEP;
pub const HEIGHT_MAX: f32 = @as(f32, @floatFromInt(std.math.maxInt(Hgt) - HEIGHT_ZERO)) * HEIGHT_STEP;
/// A `version: 1` file's `hgt:` row is one byte a point about 64; it is widened onto `HEIGHT_ZERO` as it is read.
pub const LEGACY_HEIGHT_ZERO: u8 = 64;
/// The cave floor and roof stay ONE BYTE about 64 (−16..+47.75 m): the roof is a GPU texture the shader decodes with these two numbers.
pub const CAVE_H_ZERO: u8 = 64;
pub const CAVE_H_MIN: f32 = -@as(f32, @floatFromInt(CAVE_H_ZERO)) * HEIGHT_STEP;
pub const CAVE_H_MAX: f32 = @as(f32, @floatFromInt(255 - CAVE_H_ZERO)) * HEIGHT_STEP;

pub fn caveH(b: u8) f32 {
    return (@as(f32, @floatFromInt(b)) - @as(f32, @floatFromInt(CAVE_H_ZERO))) * HEIGHT_STEP;
}
pub fn caveByte(m: f32) u8 {
    const q = @round(m / HEIGHT_STEP) + @as(f32, @floatFromInt(CAVE_H_ZERO));
    return @intFromFloat(mathx.clampF(q, 0, 255));
}

/// THE CAVE LATTICE HALVES THE TERRAIN'S CELL — 1.25 m on the shipped 1000 m map, where the terrain's 2.51 m cell cannot hold a passage at all. `2n-1` points, so cave point (2i,2j) IS terrain point (i,j) and a mouth can share its vertices with the hill.
pub const CAVE_N: usize = @intCast(gfx.CAVE_N);
pub const CAVE_CELLS: usize = CAVE_N * CAVE_N;
/// Coverage at or over this is excavated, so a cave wall lands BETWEEN lattice points instead of on a cell boundary.
pub const CAVE_EDGE: u8 = 128;

/// One case per height CELL, indexed by the cell's low corner. Past the last one the values are unclaimed, and a map that uses one is a LOAD ERROR on a build that does not know it.
pub const CLIFF_NONE: u8 = 0;
pub const CLIFF_FACE: u8 = 1;
pub const CLIFF_STAIR: u8 = 2;
pub const CLIFF_FALL: u8 = 3;
/// DERIVED off the last case, because `readGrid` bounds every `cliff:` byte by it: a count bumped by hand is a count that lags the case it was added for, and the map that used it then loads on the BYTE.
pub const CLIFF_N: u16 = CLIFF_FALL + 1;

pub fn cliffFace(case: u8) bool {
    return case == CLIFF_FACE or case == CLIFF_FALL;
}

/// One riser. Must stay at or under `env.STEP_UP` (asserted there) and be a whole number of `HEIGHT_STEP`, or a tread does not land on a height the encoding can hold.
pub const STAIR_RISE: f32 = 0.5;

/// A stair cell is ONE TREAD: flat at its own mean height snapped to a riser, so a run of cells terraces.
pub fn stairTread(h00: f32, h10: f32, h01: f32, h11: f32) f32 {
    const mean = (h00 + h10 + h01 + h11) * 0.25;
    return @round(mean / STAIR_RISE) * STAIR_RISE;
}

pub fn heightOf(b: Hgt) f32 {
    return (@as(f32, @floatFromInt(b)) - @as(f32, @floatFromInt(HEIGHT_ZERO))) * HEIGHT_STEP;
}
pub fn heightByte(m: f32) Hgt {
    const q = @round(m / HEIGHT_STEP) + @as(f32, @floatFromInt(HEIGHT_ZERO));
    return @intFromFloat(mathx.clampF(q, 0, @floatFromInt(std.math.maxInt(Hgt))));
}

/// How steep the ground may be and still be walked, as the TANGENT of the slope angle. tan 40 deg.
pub const MAX_SLOPE: f32 = 0.839;
/// Two `HEIGHT_STEP` risers walkable, three a wall.
pub const STEP_UP: f32 = 0.55;

/// PAINT UNDER A WALKABLE DROP IS INERT: a painted cell cuts only where a ramp over it could not be walked anyway. The shipped map carries 1,300 painted cells on flat ground and 260 on sculpt noise under 2 m.
pub fn cliffMinDrop(step: f32) f32 {
    return @max(STEP_UP, MAX_SLOPE * step);
}

/// The two tiers a cliff cell spans and the level its corners are sorted against.
pub const Tiers = struct {
    lo: f32,
    hi: f32,
    mid: f32,
};

pub fn cliffTiers(h00: f32, h10: f32, h01: f32, h11: f32) Tiers {
    const lo = @min(@min(h00, h10), @min(h01, h11));
    const hi = @max(@max(h00, h10), @max(h01, h11));
    return .{ .lo = lo, .hi = hi, .mid = (lo + hi) * 0.5 };
}

pub fn cliffCuts(t: Tiers, minDrop: f32) bool {
    return t.hi - t.lo > minDrop;
}

/// The cell's own corners, in the order the terrain quad winds them, and the lattice step each one is.
pub const CLIFF_RING = [4][2]f32{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 1, 0 } };
/// The same four corners as lattice steps, DERIVED — hand-kept mirrors of `CLIFF_RING` drift out of its winding order.
pub const RING_STEP = blk: {
    var s: [4][2]usize = undefined;
    for (CLIFF_RING, 0..) |c, i| s[i] = .{ @intFromFloat(c[0]), @intFromFloat(c[1]) };
    break :blk s;
};

fn hash2(a: u32, b: u32) u32 {
    var h: u32 = a *% 0x9E3779B1;
    h ^= b *% 0x85EBCA6B;
    h ^= h >> 15;
    h *%= 0xC2B2AE35;
    h ^= h >> 13;
    return h;
}

/// −1..1 off an integer key.
pub fn hashSigned(a: u32, b: u32) f32 {
    const u: f32 = @floatFromInt(hash2(a, b) >> 8);
    return u / @as(f32, 1 << 24) * 2.0 - 1.0;
}

/// Where the face crosses the cell's four edges: the MIDPOINT of every edge whose two corners sort to different sides of `t.mid`, with straight chords between them.
/// THE CROSSING IS THE SAME FROM BOTH SIDES — solved off each cell's own tiers it moved with them, so two cells cut their shared edge in two places and the sky showed between.
pub const CliffCut = struct {
    xp: [4][2]f32 = undefined,
    cut: [4]bool = .{ false, false, false, false },
    n: usize = 0,
    high: [4]bool = .{ false, false, false, false },
    centreHigh: bool = false,
};

pub fn cliffCut(h: [4]f32, t: Tiers) CliffCut {
    var c = CliffCut{};
    for (0..4) |i| c.high[i] = h[i] > t.mid;
    for (0..4) |i| {
        const j = (i + 1) % 4;
        if (c.high[i] == c.high[j]) continue;
        c.xp[i] = .{
            (CLIFF_RING[i][0] + CLIFF_RING[j][0]) * 0.5,
            (CLIFF_RING[i][1] + CLIFF_RING[j][1]) * 0.5,
        };
        c.cut[i] = true;
        c.n += 1;
    }
    c.centreHigh = (h[0] + h[1] + h[2] + h[3]) * 0.25 >= t.mid;
    return c;
}

fn sideOf(a: [2]f32, b: [2]f32, x: f32, z: f32) f32 {
    return (b[0] - a[0]) * (z - a[1]) - (b[1] - a[1]) * (x - a[0]);
}

pub fn cliffHigh(c: CliffCut, u: f32, v: f32) bool {
    if (c.n == 0) return c.high[0];
    if (c.n == 4) {
        for (0..4) |k| {
            const prev = (k + 3) % 4;
            const s = sideOf(c.xp[prev], c.xp[k], u, v);
            const sc = sideOf(c.xp[prev], c.xp[k], CLIFF_RING[k][0], CLIFF_RING[k][1]);
            if (s * sc > 0) return c.high[k];
        }
        return c.centreHigh;
    }
    var i: usize = 0;
    while (i < 4 and !c.cut[i]) i += 1;
    var j = (i + 1) % 4;
    while (!c.cut[j]) j = (j + 1) % 4;
    const ref = (i + 1) % 4;
    const s = sideOf(c.xp[i], c.xp[j], u, v);
    const sr = sideOf(c.xp[i], c.xp[j], CLIFF_RING[ref][0], CLIFF_RING[ref][1]);
    return if (s * sr >= 0) c.high[ref] else !c.high[ref];
}

/// Bilinear over four values in `CLIFF_RING` order.
pub fn ringLerp(vals: [4]f32, u: f32, v: f32) f32 {
    return mathx.lerpF(mathx.lerpF(vals[0], vals[3], u), mathx.lerpF(vals[1], vals[2], u), v);
}

/// THE FLOOR EITHER SIDE OF A CUT IS THE TERRAIN, NOT A TIER: a cut cell walks the bilinear of its own corners on each side, and a corner across the cut stands in for itself at the mean of the eight around it that sit more than `minDrop` off it, else the farthest that way.
/// Read per LATTICE POINT, so both cells on an edge agree on it.
pub const CliffLevels = struct {
    hi: [4]f32,
    lo: [4]f32,
};

fn levelAt(field: []const Hgt, ix: usize, iz: usize, up: bool, minDrop: f32) f32 {
    const here = heightOf(field[iz * HEIGHT_N + ix]);
    var sum: f32 = 0;
    var n: usize = 0;
    var far: f32 = here;
    var dz: isize = -1;
    while (dz <= 1) : (dz += 1) {
        var dx: isize = -1;
        while (dx <= 1) : (dx += 1) {
            if (dx == 0 and dz == 0) continue;
            const x = @as(isize, @intCast(ix)) + dx;
            const z = @as(isize, @intCast(iz)) + dz;
            if (x < 0 or z < 0 or x >= HEIGHT_N or z >= HEIGHT_N) continue;
            const h = heightOf(field[@as(usize, @intCast(z)) * HEIGHT_N + @as(usize, @intCast(x))]);
            const off = if (up) h - here else here - h;
            if (off > minDrop) {
                sum += h;
                n += 1;
            }
            if (off > 0 and (if (up) h > far else h < far)) far = h;
        }
    }
    return if (n > 0) sum / @as(f32, @floatFromInt(n)) else far;
}

pub fn cliffLevels(field: []const Hgt, x0: usize, z0: usize, minDrop: f32, cut: CliffCut) CliffLevels {
    var out: CliffLevels = undefined;
    for (RING_STEP, 0..) |step, i| {
        const ix = @min(x0 + step[0], HEIGHT_N - 1);
        const iz = @min(z0 + step[1], HEIGHT_N - 1);
        const own = heightOf(field[iz * HEIGHT_N + ix]);
        out.hi[i] = if (cut.high[i]) own else levelAt(field, ix, iz, true, minDrop);
        out.lo[i] = if (cut.high[i]) levelAt(field, ix, iz, false, minDrop) else own;
    }
    return out;
}

pub fn sampleHeight(field: []const Hgt, cliff: []const u8, half: f32, px: f32, pz: f32) f32 {
    std.debug.assert(field.len == HEIGHT_CELLS);
    const last: f32 = @floatFromInt(HEIGHT_N - 1);
    const step = heightStepFor(half);
    const fx = mathx.clampF((px + half) / step, 0, last);
    const fz = mathx.clampF((pz + half) / step, 0, last);
    const x0: usize = @intFromFloat(@floor(fx));
    const z0: usize = @intFromFloat(@floor(fz));
    const x1 = @min(x0 + 1, HEIGHT_N - 1);
    const z1 = @min(z0 + 1, HEIGHT_N - 1);
    const tx = fx - @floor(fx);
    const tz = fz - @floor(fz);
    const h00 = heightOf(field[z0 * HEIGHT_N + x0]);
    const h10 = heightOf(field[z0 * HEIGHT_N + x1]);
    const h01 = heightOf(field[z1 * HEIGHT_N + x0]);
    const h11 = heightOf(field[z1 * HEIGHT_N + x1]);
    const case = if (cliff.len == 0) CLIFF_NONE else cliff[z0 * HEIGHT_N + x0];
    if (case == CLIFF_STAIR) return stairTread(h00, h10, h01, h11);
    const t = cliffTiers(h00, h10, h01, h11);
    const minDrop = cliffMinDrop(step);
    if (!cliffFace(case) or !cliffCuts(t, minDrop)) {
        return mathx.lerpF(mathx.lerpF(h00, h10, tx), mathx.lerpF(h01, h11, tx), tz);
    }
    const ring = [4]f32{ h00, h01, h11, h10 };
    const cut = cliffCut(ring, t);
    const lv = cliffLevels(field, x0, z0, minDrop, cut);
    return ringLerp(if (cliffHigh(cut, tx, tz)) lv.hi else lv.lo, tx, tz);
}

pub fn sampleGrad(field: []const Hgt, cliff: []const u8, half: f32, px: f32, pz: f32) [2]f32 {
    const step = heightStepFor(half);
    const hx1 = sampleHeight(field, cliff, half, px + step, pz);
    const hx0 = sampleHeight(field, cliff, half, px - step, pz);
    const hz1 = sampleHeight(field, cliff, half, px, pz + step);
    const hz0 = sampleHeight(field, cliff, half, px, pz - step);
    return .{ (hx1 - hx0) / (2 * step), (hz1 - hz0) / (2 * step) };
}

pub const EMPTY_SPAN: [4]usize = .{ 1, 1, 0, 0 };

pub fn pointSpan(c: f32, r: f32, half: f32, step: f32, n: usize) ?[2]usize {
    const last: f32 = @floatFromInt(n - 1);
    const a = @ceil((c - r + half) / step);
    const b = @floor((c + r + half) / step);
    if (b < 0 or a > last) return null;
    const lo = mathx.clampF(a, 0, last);
    const hi = mathx.clampF(b, 0, last);
    if (lo > hi) return null;
    return .{ @intFromFloat(lo), @intFromFloat(hi) };
}

/// THE LATTICE RECT A SWEPT BRUSH OF RADIUS `r` FROM `from` TO `to` CAN TOUCH: `pointSpan` about the midpoint at half the run plus the radius.
pub fn sweptSpan(from: [2]f32, to: [2]f32, r: f32, half: f32, step: f32, n: usize) ?[4]usize {
    const xs = pointSpan((from[0] + to[0]) * 0.5, @abs(to[0] - from[0]) * 0.5 + r, half, step, n) orelse return null;
    const zs = pointSpan((from[1] + to[1]) * 0.5, @abs(to[1] - from[1]) * 0.5 + r, half, step, n) orelse return null;
    return .{ xs[0], zs[0], xs[1], zs[1] };
}

pub const Sculpt = enum {
    raise,
    lower,
    smooth,
    flatten,
};

pub const Map = struct {
    schedules: [MAX_SCHEDULES]Schedule = undefined,
    nschedules: usize = 0,
    name: [NAME_CAP]u8 = [_]u8{0} ** NAME_CAP,
    half: f32 = DEFAULT_HALF,
    runway: Runway = .{},
    start: Start = .{},

    ops: [MAX_OPS]Op = undefined,
    nops: usize = 0,
    scats: [MAX_SCATTERS]Scatter = undefined,
    nscats: usize = 0,
    locations: [MAX_LOCATIONS]Location = undefined,
    nlocations: usize = 0,
    zones: [MAX_ZONES]Zone = undefined,
    nzones: usize = 0,
    clearings: [MAX_CLEARINGS]Clearing = undefined,
    nclearings: usize = 0,
    arenas: [MAX_ARENAS]Arena = undefined,
    narenas: usize = 0,
    foes: [MAX_FOES]Foe = undefined,
    nfoes: usize = 0,
    npcs: [MAX_NPCS]Npc = undefined,
    nnpcs: usize = 0,
    trigs: [MAX_TRIGGERS]Trigger = undefined,
    ntrigs: usize = 0,
    dialogs: [MAX_DIALOGS]Dialog = undefined,
    ndialogs: usize = 0,
    nodes: [MAX_NODES]Node = undefined,
    nnodes: usize = 0,
    gates: [MAX_GATES]Cond = undefined,
    ngates: usize = 0,
    dacts: [MAX_DACTS]Act = undefined,
    ndacts: usize = 0,
    flagNames: [MAX_FLAGS]Id = undefined,
    nflags: usize = 0,
    counterNames: [MAX_COUNTERS]Id = undefined,
    ncounters: usize = 0,
    timerNames: [MAX_TIMERS]Id = undefined,
    ntimers: usize = 0,
    dtext: [DTEXT_CAP]u8 = undefined,
    ndtext: u32 = 0,
    soil: [SOIL_CELLS]u8 = [_]u8{0} ** SOIL_CELLS,
    soilCov: [SOIL_CELLS]u8 = [_]u8{COV_FULL} ** SOIL_CELLS,
    soilEdge: [SOIL_CELLS]u8 = [_]u8{@intFromEnum(Edge.natural)} ** SOIL_CELLS,
    water: [WATER_CELLS]u8 = [_]u8{0} ** WATER_CELLS,
    waterEdge: [WATER_CELLS]u8 = [_]u8{@intFromEnum(Edge.natural)} ** WATER_CELLS,
    waterKind: [WATER_CELLS]u8 = [_]u8{@intFromEnum(Liquid.water)} ** WATER_CELLS,
    /// THE LEVEL A BODY OF WATER STANDS AT, one `Hgt` per cell, the same across a body because the Level brush floods it. The sheet sits `env.WATER_SKIM` over it. No `wlvl:` row is the datum, which is the one sheet every map had before.
    waterBase: [WATER_CELLS]Hgt = [_]Hgt{HEIGHT_ZERO} ** WATER_CELLS,
    height: [HEIGHT_CELLS]Hgt = [_]Hgt{HEIGHT_ZERO} ** HEIGHT_CELLS,
    cliff: [HEIGHT_CELLS]u8 = [_]u8{CLIFF_NONE} ** HEIGHT_CELLS,
    caveCov: [CAVE_CELLS]u8 = [_]u8{0} ** CAVE_CELLS,
    caveFloor: [CAVE_CELLS]u8 = [_]u8{CAVE_H_ZERO} ** CAVE_CELLS,
    caveRoof: [CAVE_CELLS]u8 = [_]u8{CAVE_H_ZERO} ** CAVE_CELLS,

    pub fn label(self: *const Map) []const u8 {
        return nameText(&self.name);
    }

    pub fn lootOf(self: *const Map, op: usize) []const item.Kind {
        return if (op < self.nops) self.ops[op].loot[0..self.ops[op].nloot] else &.{};
    }

    pub fn goldOf(self: *const Map, op: usize) u32 {
        return if (op < self.nops) self.ops[op].gold else 0;
    }

    pub fn findSchedule(self: *const Map, name: []const u8) ?u8 {
        if (name.len == 0) return null;
        for (self.schedules[0..self.nschedules], 0..) |*s, i| {
            if (std.mem.eql(u8, s.label(), name)) return @intCast(i);
        }
        return null;
    }

    pub fn renameSchedule(self: *Map, i: usize, name: []const u8) bool {
        var id: Id = undefined;
        setNameIn(&id, name);
        const text = idText(&id);
        if (text.len == 0) return false;
        if (self.findSchedule(text)) |other| {
            if (other != i) return false;
        }
        self.repointSchedule(self.schedules[i].id, id);
        self.schedules[i].id = id;
        return true;
    }

    pub fn removeSchedule(self: *Map, i: usize) void {
        if (i >= self.nschedules) return;
        self.repointSchedule(self.schedules[i].id, [_]u8{0} ** ID_CAP);
        std.mem.copyForwards(Schedule, self.schedules[i .. self.nschedules - 1], self.schedules[i + 1 .. self.nschedules]);
        self.nschedules -= 1;
    }

    /// Every unit that names `old`, creature and folk alike, is moved onto `to` (an empty id detaches it).
    fn repointSchedule(self: *Map, old: Id, to: Id) void {
        for (self.foes[0..self.nfoes]) |*f| {
            if (std.mem.eql(u8, idText(&f.schedule), idText(&old))) f.schedule = to;
        }
        for (self.npcs[0..self.nnpcs]) |*p| {
            if (std.mem.eql(u8, idText(&p.schedule), idText(&old))) p.schedule = to;
        }
    }

    pub fn setName(self: *Map, s: []const u8) void {
        setLineIn(&self.name, s);
    }

    /// EVERYTHING BUT WHERE AND WHAT THE FILE IS, taken off the struct's OWN defaults — which is also the one place the grids' datums are written
    /// (`@memset(.., 0)` on `height` would drop the ground to `HEIGHT_MIN`). A field added tomorrow is cleared by having a default; the four kept below are the exception.
    pub fn clear(self: *Map) void {
        const name = self.name;
        const half = self.half;
        const runway = self.runway;
        const start = self.start;
        self.* = .{};
        self.name = name;
        self.half = half;
        self.runway = runway;
        self.start = start;
    }

    pub fn blank(self: *Map, name: []const u8) void {
        self.* = .{};
        self.setName(name);
        var z = Zone{ .x = -4000, .z = -4000, .x1 = 4000, .z1 = 4000, .density = 0.7 };
        setMix(&z.mix, &z.nmix, &.{ .grasstall, .grasstall, .patch, .tuft, .clover, .moss, .wildflowers });
        z.setName("plain");
        self.zones[0] = z;
        self.nzones = 1;
    }

    /// The scatter block behind an op, or a default-valued one when it has none — so a read never has to branch on the op kind.
    pub fn scatOf(self: *const Map, o: *const Op) *const Scatter {
        if (o.scat == 0) return &NO_SCATTER;
        return &self.scats[o.scat - 1];
    }

    pub fn scatAt(self: *const Map, i: usize) *const Scatter {
        return self.scatOf(&self.ops[i]);
    }

    /// The block behind op `i`, minted at that op kind's defaults if it had none.
    pub fn scatMut(self: *Map, i: usize) !*Scatter {
        const o = &self.ops[i];
        if (o.scat == 0) {
            if (self.nscats >= MAX_SCATTERS) return error.TooManyScatters;
            self.scats[self.nscats] = scatDefaults(o.op);
            self.nscats += 1;
            o.scat = @intCast(self.nscats);
        }
        return &self.scats[o.scat - 1];
    }

    pub fn add(self: *Map, o: Op) !usize {
        if (self.nops >= MAX_OPS) return error.TooManyOps;
        self.ops[self.nops] = o;
        self.ops[self.nops].scat = 0;
        self.nops += 1;
        return self.nops - 1;
    }

    pub fn addScat(self: *Map, o: Op, s: Scatter) !usize {
        if (self.nops >= MAX_OPS) return error.TooManyOps;
        if (self.nscats >= MAX_SCATTERS) return error.TooManyScatters;
        self.scats[self.nscats] = s;
        self.nscats += 1;
        self.ops[self.nops] = o;
        self.ops[self.nops].scat = @intCast(self.nscats);
        self.nops += 1;
        return self.nops - 1;
    }

    /// Drop every scatter block no op points at any more and renumber the survivors. A handle is an index, so this has to run whenever an op is dropped or written over.
    pub fn compactScats(self: *Map) void {
        if (self.nscats == 0) return;
        var kept: [MAX_SCATTERS]Scatter = undefined;
        var n: usize = 0;
        for (self.ops[0..self.nops]) |*o| {
            if (o.scat == 0) continue;
            kept[n] = self.scats[o.scat - 1];
            n += 1;
            o.scat = @intCast(n);
        }
        @memcpy(self.scats[0..n], kept[0..n]);
        self.nscats = n;
    }

    pub fn remove(self: *Map, i: usize) void {
        if (i >= self.nops) return;
        std.mem.copyForwards(Op, self.ops[i .. self.nops - 1], self.ops[i + 1 .. self.nops]);
        self.nops -= 1;
        self.compactScats();
    }

    /// EVERY OP ANCHORED UNDER A DISC, IN ONE PASS. `remove` in a loop memmoves the whole tail and compacts the
    /// scatter table once PER OP: on a map near `MAX_OPS` a brush that clears 200 of them is 8 M `Op` copies and
    /// 200 full walks, every frame the stroke is held. Order is kept, so a later op still draws over an earlier one.
    pub fn removeInDisc(self: *Map, px: f32, pz: f32, radius: f32) usize {
        const Disc = struct {
            x: f32,
            z: f32,
            r2: f32,

            fn drops(d: @This(), _: usize, o: *const Op) bool {
                const dx = o.x - d.x;
                const dz = o.z - d.z;
                return dx * dx + dz * dz <= d.r2;
            }
        };
        return self.removeWhere(Disc{ .x = px, .z = pz, .r2 = radius * radius }, Disc.drops);
    }

    pub fn removeMarked(self: *Map, indices: []const usize) usize {
        const Marks = std.StaticBitSet(MAX_OPS);
        var marked = Marks.initEmpty();
        for (indices) |i| {
            if (i < self.nops) marked.set(i);
        }
        return self.removeWhere(&marked, struct {
            fn drops(bits: *const Marks, i: usize, _: *const Op) bool {
                return bits.isSet(i);
            }
        }.drops);
    }

    fn removeWhere(self: *Map, ctx: anytype, comptime drops: anytype) usize {
        var kept: usize = 0;
        for (self.ops[0..self.nops], 0..) |*o, i| {
            if (drops(ctx, i, o)) continue;
            if (kept != i) self.ops[kept] = o.*;
            kept += 1;
        }
        const gone = self.nops - kept;
        if (gone == 0) return 0;
        self.nops = kept;
        self.compactScats();
        return gone;
    }

    pub fn splice(self: *Map, i: usize, n: usize) !void {
        if (i >= self.nops) return error.NoSuchOp;
        if (n == 0) return self.remove(i);
        const grow = n - 1;
        if (grow == 0) return;
        if (self.nops + grow > MAX_OPS) return error.TooManyOps;
        std.mem.copyBackwards(Op, self.ops[i + n .. self.nops + grow], self.ops[i + 1 .. self.nops]);
        self.nops += grow;
        // The widened hole holds n copies of one op and so n copies of ONE handle; only the first keeps it, or `compactScats` would mint a record per copy.
        for (self.ops[i + 1 .. i + n]) |*o| o.scat = 0;
    }

    pub fn reorder(self: *Map, from: usize, to: usize) void {
        if (from >= self.nops or to >= self.nops or from == to) return;
        const moved = self.ops[from];
        if (from < to) {
            std.mem.copyForwards(Op, self.ops[from..to], self.ops[from + 1 .. to + 1]);
        } else {
            std.mem.copyBackwards(Op, self.ops[to + 1 .. from + 1], self.ops[to..from]);
        }
        self.ops[to] = moved;
    }

    pub fn slice(self: *const Map) []const Op {
        return self.ops[0..self.nops];
    }

    pub fn spanText(self: *const Map, s: Span) []const u8 {
        if (s.len == 0 or s.at + s.len > self.ndtext) return "";
        return self.dtext[s.at .. s.at + s.len];
    }

    pub fn addText(self: *Map, s: []const u8) !Span {
        if (s.len == 0) return Span{};
        if (s.len > 0xFFFF or self.ndtext + s.len > DTEXT_CAP) return ParseError.TextFull;
        const at = self.ndtext;
        @memcpy(self.dtext[at .. at + s.len], s);
        uncomment(self.dtext[at .. at + s.len]);
        self.ndtext += @intCast(s.len);
        return .{ .at = at, .len = @intCast(s.len) };
    }

    pub fn npcSlice(self: *const Map) []const Npc {
        return self.npcs[0..self.nnpcs];
    }
    pub fn trigSlice(self: *const Map) []const Trigger {
        return self.trigs[0..self.ntrigs];
    }
    pub fn nodesOf(self: *const Map, d: *const Dialog) []const Node {
        return self.nodes[d.node0 .. d.node0 + d.nnodes];
    }
    pub fn dialogAt(self: *const Map, i: u16) ?*const Dialog {
        return if (i < self.ndialogs) &self.dialogs[i] else null;
    }
    pub fn findDialog(self: *const Map, name: []const u8) ?u16 {
        for (self.dialogs[0..self.ndialogs], 0..) |*d, i| {
            if (std.mem.eql(u8, d.label(), name)) return @intCast(i);
        }
        return null;
    }
    pub fn dactRun(self: *const Map, at: u16, n: u8) []const Act {
        if (at + n > self.ndacts) return &.{};
        return self.dacts[at .. at + n];
    }

    pub fn internFlag(self: *Map, name: []const u8) !u16 {
        return intern(&self.flagNames, &self.nflags, name, ParseError.TooManyFlags);
    }
    pub fn internCounter(self: *Map, name: []const u8) !u16 {
        return intern(&self.counterNames, &self.ncounters, name, ParseError.TooManyCounters);
    }
    pub fn internTimer(self: *Map, name: []const u8) !u16 {
        return intern(&self.timerNames, &self.ntimers, name, ParseError.TooManyTimers);
    }

    pub fn findFlag(self: *const Map, name: []const u8) ?u16 {
        return found(self.flagNames[0..self.nflags], name);
    }
    pub fn findCounter(self: *const Map, name: []const u8) ?u16 {
        return found(self.counterNames[0..self.ncounters], name);
    }
    pub fn findTimer(self: *const Map, name: []const u8) ?u16 {
        return found(self.timerNames[0..self.ntimers], name);
    }
    pub fn isFallbackZone(self: *const Map, i: usize) bool {
        return self.nzones > 0 and i + 1 == self.nzones;
    }

    pub fn locationAt(self: *const Map, px: f32, pz: f32) ?*const Location {
        for (self.locations[0..self.nlocations]) |*l| {
            if (l.contains(px, pz)) return l;
        }
        return null;
    }

    pub fn weatherAt(self: *const Map, px: f32, pz: f32) ?*const Location {
        for (self.locations[0..self.nlocations]) |*l| {
            if (l.hasWeather() and l.contains(px, pz)) return l;
        }
        return null;
    }

    pub fn arenaIndexAt(self: *const Map, px: f32, pz: f32) ?usize {
        return self.arenaIndexOn(px, pz, false);
    }

    /// The room a body on THIS surface is in. A boss room on the hill does not seal a passage under it.
    pub fn arenaIndexOn(self: *const Map, px: f32, pz: f32, under: bool) ?usize {
        for (self.arenas[0..self.narenas], 0..) |*a, i| {
            if (a.under == under and a.contains(px, pz)) return i;
        }
        return null;
    }

    pub fn findLocation(self: *const Map, name: []const u8) ?u16 {
        for (self.locations[0..self.nlocations], 0..) |*l, i| {
            if (std.mem.eql(u8, l.label(), name)) return @intCast(i);
        }
        return null;
    }

    pub fn zoneAt(self: *const Map, px: f32, pz: f32) ?*const Zone {
        if (self.nzones == 0) return null;
        for (self.zones[0..self.nzones]) |*z| {
            if (z.contains(px, pz)) return z;
        }
        return &self.zones[self.nzones - 1];
    }

    pub fn onRunway(self: *const Map, px: f32, pz: f32) bool {
        const r = self.runway;
        return inRect(px, pz, r.x, r.z, r.x1, r.z1);
    }

    pub fn cellSize(self: *const Map, n: usize) f32 {
        return cellStepFor(self.half, n);
    }

    pub fn soilIndex(self: *const Map, px: f32, pz: f32) ?usize {
        return gridIndex(self.half, SOIL_N, px, pz);
    }

    pub fn paintSoil(self: *Map, px: f32, pz: f32, radius: f32, id: Soil, opacity: f32, edge: ?Edge) bool {
        const ev: u8 = @intFromEnum(edge orelse id.defaultEdge());
        const cell = self.cellSize(SOIL_N);
        const r2 = radius * radius;
        const want = mathx.clampF(opacity, 0, 1);
        var changed = false;
        var cz: usize = 0;
        while (cz < SOIL_N) : (cz += 1) {
            const wz = cellCentre(self.half, cell, cz);
            if (@abs(wz - pz) > radius + cell) continue;
            var cx: usize = 0;
            while (cx < SOIL_N) : (cx += 1) {
                const wx = cellCentre(self.half, cell, cx);
                if (@abs(wx - px) > radius + cell) continue;
                const dx = wx - px;
                const dz = wz - pz;
                const d2 = dx * dx + dz * dz;
                if (d2 > r2) continue;
                const i = cz * SOIL_N + cx;
                const v: u8 = @intFromEnum(id);
                if (id == .none) {
                    if (self.soil[i] != 0 or self.soilCov[i] != COV_FULL) {
                        self.soil[i] = 0;
                        self.soilCov[i] = COV_FULL;
                        self.soilEdge[i] = @intFromEnum(Edge.natural);
                        changed = true;
                    }
                    continue;
                }
                const t = brushFalloff(@sqrt(d2), radius);
                const here: f32 = if (self.soil[i] == v) covF(self.soilCov[i]) else 0;
                const next = here + (want - here) * t;
                const nv = covByte(next);
                if (self.soil[i] != v and self.soil[i] != 0 and nv < self.soilCov[i]) continue;
                if (self.soil[i] != v or self.soilCov[i] != nv or self.soilEdge[i] != ev) {
                    self.soil[i] = v;
                    self.soilCov[i] = nv;
                    self.soilEdge[i] = ev;
                    changed = true;
                }
            }
        }
        return changed;
    }

    /// The highest lattice point under a brush disc: painted in a dug basin the disc reaches the rim, and the rim is the level.
    fn rimHeight(self: *const Map, px: f32, pz: f32, radius: f32) Hgt {
        const step = self.heightStep();
        var best: Hgt = heightByte(mathx.clampF(self.heightAt(px, pz), HEIGHT_MIN, HEIGHT_MAX));
        const xs = pointSpan(px, radius, self.half, step, HEIGHT_N) orelse return best;
        const zs = pointSpan(pz, radius, self.half, step, HEIGHT_N) orelse return best;
        var iz = zs[0];
        while (iz <= zs[1]) : (iz += 1) {
            var ix = xs[0];
            while (ix <= xs[1]) : (ix += 1) {
                const p = self.heightPoint(ix, iz);
                if ((p[0] - px) * (p[0] - px) + (p[1] - pz) * (p[1] - pz) > radius * radius) continue;
                best = @max(best, self.height[iz * HEIGHT_N + ix]);
            }
        }
        return best;
    }

    fn neighbourBase(self: *const Map, cx: usize, cz: usize) ?Hgt {
        const i = cz * WATER_N + cx;
        const nb = [4]?usize{
            if (cx > 0) i - 1 else null,
            if (cx + 1 < WATER_N) i + 1 else null,
            if (cz > 0) i - WATER_N else null,
            if (cz + 1 < WATER_N) i + WATER_N else null,
        };
        for (nb) |maybe| {
            const j = maybe orelse continue;
            if (self.water[j] != 0) return self.waterBase[j];
        }
        return null;
    }

    pub fn paintWater(self: *Map, px: f32, pz: f32, radius: f32, wet: bool, edge: ?Edge, kind: ?Liquid) bool {
        const cell = self.cellSize(WATER_N);
        const r2 = radius * radius;
        const v: u8 = if (wet) 1 else 0;
        const ev: ?u8 = if (edge) |e| @intFromEnum(e) else null;
        const kv: ?u8 = if (kind) |k| @intFromEnum(k) else null;
        const fresh: Hgt = if (wet) self.rimHeight(px, pz, radius) else HEIGHT_ZERO;
        var changed = false;
        var cz: usize = 0;
        while (cz < WATER_N) : (cz += 1) {
            const wz = cellCentre(self.half, cell, cz);
            if (@abs(wz - pz) > radius + cell) continue;
            var cx: usize = 0;
            while (cx < WATER_N) : (cx += 1) {
                const wx = cellCentre(self.half, cell, cx);
                if (@abs(wx - px) > radius + cell) continue;
                const dx = wx - px;
                const dz = wz - pz;
                if (dx * dx + dz * dz > r2) continue;
                const i = cz * WATER_N + cx;
                if (self.water[i] != v) {
                    // A cell joining a body takes the body's level; the first cell of a new pond takes the brush's rim, which is where a basin's water would stand.
                    if (wet) self.waterBase[i] = self.neighbourBase(cx, cz) orelse fresh;
                    self.water[i] = v;
                    changed = true;
                }
                if (ev) |want| {
                    if (self.waterEdge[i] != want) {
                        self.waterEdge[i] = want;
                        changed = true;
                    }
                }
                if (kv) |want| {
                    if (self.waterKind[i] != want) {
                        self.waterKind[i] = want;
                        changed = true;
                    }
                }
            }
        }
        return changed;
    }

    pub fn anyWater(self: *const Map) bool {
        for (self.water) |v| {
            if (v != 0) return true;
        }
        return false;
    }

    pub fn anyWaterBase(self: *const Map) bool {
        for (self.waterBase) |v| {
            if (v != HEIGHT_ZERO) return true;
        }
        return false;
    }

    /// The level base of the water cell under a point, wet or not.
    pub fn waterBaseAt(self: *const Map, px: f32, pz: f32) Hgt {
        const i = gridIndex(self.half, WATER_N, px, pz) orelse return HEIGHT_ZERO;
        return self.waterBase[i];
    }

    /// ONE LEVEL FOR THE WHOLE BODY under the point: every wet cell reachable through wet neighbours takes `base`. False where the point is dry.
    pub fn levelBody(self: *Map, px: f32, pz: f32, base: Hgt) bool {
        const start = gridIndex(self.half, WATER_N, px, pz) orelse return false;
        if (self.water[start] == 0) return false;
        @memset(&fillSeen, false);
        var n: usize = 0;
        fillStack[n] = @intCast(start);
        n += 1;
        fillSeen[start] = true;
        var changed = false;
        while (n > 0) {
            n -= 1;
            const i: usize = fillStack[n];
            if (self.waterBase[i] != base) {
                self.waterBase[i] = base;
                changed = true;
            }
            const x = i % WATER_N;
            const z = i / WATER_N;
            const nb = [4]?usize{
                if (x > 0) i - 1 else null,
                if (x + 1 < WATER_N) i + 1 else null,
                if (z > 0) i - WATER_N else null,
                if (z + 1 < WATER_N) i + WATER_N else null,
            };
            for (nb) |maybe| {
                const j = maybe orelse continue;
                if (fillSeen[j] or self.water[j] == 0) continue;
                fillSeen[j] = true;
                fillStack[n] = @intCast(j);
                n += 1;
            }
        }
        return changed;
    }

    pub fn heightAt(self: *const Map, px: f32, pz: f32) f32 {
        return sampleHeight(&self.height, &self.cliff, self.half, px, pz);
    }

    pub fn gradAt(self: *const Map, px: f32, pz: f32) [2]f32 {
        return sampleGrad(&self.height, &self.cliff, self.half, px, pz);
    }

    pub fn anyHeight(self: *const Map) bool {
        for (self.height) |v| {
            if (v != HEIGHT_ZERO) return true;
        }
        return false;
    }

    /// The COVERAGE decides: floor and roof under solid rock are whatever the last fill left and mean nothing.
    pub fn anyCave(self: *const Map) bool {
        for (self.caveCov) |v| {
            if (v >= CAVE_EDGE) return true;
        }
        return false;
    }

    pub fn anyCliff(self: *const Map) bool {
        for (self.cliff) |v| {
            if (v != CLIFF_NONE) return true;
        }
        return false;
    }

    /// Paints the CASE onto every cell the disc touches. A cell is its low corner, so the span is the same lattice span a sculpt stroke dirties.
    pub fn paintCliff(self: *Map, px: f32, pz: f32, radius: f32, case: u8, out: *[4]usize) bool {
        const r = self.brushSpan(px, pz, radius, out) orelse return false;
        const xs = [2]usize{ out[0], out[2] };
        const zs = [2]usize{ out[1], out[3] };
        var changed = false;
        var iz = zs[0];
        while (iz <= zs[1]) : (iz += 1) {
            var ix = xs[0];
            while (ix <= xs[1]) : (ix += 1) {
                const p = self.heightPoint(ix, iz);
                const dx = p[0] - px;
                const dz = p[1] - pz;
                if (dx * dx + dz * dz > r * r) continue;
                const i = iz * HEIGHT_N + ix;
                if (self.cliff[i] == case) continue;
                self.cliff[i] = case;
                changed = true;
            }
        }
        return changed;
    }

    pub fn heightStep(self: *const Map) f32 {
        return heightStepFor(self.half);
    }

    /// THE LATTICE SPAN A DISC BRUSH DIRTIES, and the one place a radius is widened to half a cell — under that a
    /// stroke falls between two points and moves nothing. `out` is written either way, so a stroke off the map
    /// still reports the empty span its caller checks.
    fn brushSpan(self: *const Map, px: f32, pz: f32, radius: f32, out: *[4]usize) ?f32 {
        const step = self.heightStep();
        const r = mathx.maxF(radius, step * 0.5);
        out.* = EMPTY_SPAN;
        const xs = pointSpan(px, r, self.half, step, HEIGHT_N) orelse return null;
        const zs = pointSpan(pz, r, self.half, step, HEIGHT_N) orelse return null;
        out.* = .{ xs[0], zs[0], xs[1], zs[1] };
        return r;
    }

    pub fn heightPoint(self: *const Map, ix: usize, iz: usize) [2]f32 {
        const step = self.heightStep();
        return .{ -self.half + @as(f32, @floatFromInt(ix)) * step, -self.half + @as(f32, @floatFromInt(iz)) * step };
    }

    pub fn sculpt(self: *Map, px: f32, pz: f32, radius: f32, mode: Sculpt, amount: f32, out: *[4]usize) bool {
        return self.sculptTo(px, pz, radius, mode, self.heightAt(px, pz), amount, out);
    }

    /// Flatten toward a GIVEN height instead of the one under the brush — the Pool brush, to `env.dwellerFloor`.
    pub fn flattenTo(self: *Map, px: f32, pz: f32, radius: f32, target: f32, amount: f32, out: *[4]usize) bool {
        return self.sculptTo(px, pz, radius, .flatten, target, amount, out);
    }

    /// EVERY POINT UNDER THE DISC AT ONE HEIGHT AND NO FEATHER — the editor's Reset. A graded rim is more terrain to undo, not less.
    pub fn levelRegion(self: *Map, px: f32, pz: f32, radius: f32, target: f32, out: *[4]usize) bool {
        const r = self.brushSpan(px, pz, radius, out) orelse return false;
        const xs = [2]usize{ out[0], out[2] };
        const zs = [2]usize{ out[1], out[3] };
        const v = heightByte(mathx.clampF(target, HEIGHT_MIN, HEIGHT_MAX));
        var changed = false;
        var iz = zs[0];
        while (iz <= zs[1]) : (iz += 1) {
            var ix = xs[0];
            while (ix <= xs[1]) : (ix += 1) {
                const p = self.heightPoint(ix, iz);
                const dx = p[0] - px;
                const dz = p[1] - pz;
                if (dx * dx + dz * dz > r * r) continue;
                const i = iz * HEIGHT_N + ix;
                if (self.height[i] == v) continue;
                self.height[i] = v;
                changed = true;
            }
        }
        return changed;
    }

    fn sculptTo(self: *Map, px: f32, pz: f32, radius: f32, mode: Sculpt, target: f32, amount: f32, out: *[4]usize) bool {
        const r = self.brushSpan(px, pz, radius, out) orelse return false;
        const xs = [2]usize{ out[0], out[2] };
        const zs = [2]usize{ out[1], out[3] };
        const lo = xs[0];
        const hi = xs[1];
        const zlo = zs[0];
        const zhi = zs[1];
        var before: [HEIGHT_N]f32 = undefined;
        var above: [HEIGHT_N]f32 = undefined;
        var changed = false;
        var iz = zlo;
        while (iz <= zhi) : (iz += 1) {
            if (mode == .smooth) {
                if (iz == zlo) {
                    if (iz > 0) {
                        for (0..HEIGHT_N) |ix| above[ix] = heightOf(self.height[(iz - 1) * HEIGHT_N + ix]);
                    }
                } else above = before;
                var ix: usize = 0;
                while (ix < HEIGHT_N) : (ix += 1) before[ix] = heightOf(self.height[iz * HEIGHT_N + ix]);
            }
            var ix = lo;
            while (ix <= hi) : (ix += 1) {
                const p = self.heightPoint(ix, iz);
                const dx = p[0] - px;
                const dz = p[1] - pz;
                const d = @sqrt(dx * dx + dz * dz);
                if (d > r) continue;
                const fall = mathx.smoothstep(r, r * SCULPT_FEATHER, d);
                const i = iz * HEIGHT_N + ix;
                const cur = heightOf(self.height[i]);
                const want = switch (mode) {
                    .raise => cur + amount * fall,
                    .lower => cur - amount * fall,
                    .flatten => mathx.lerpF(cur, target, mathx.clampF(amount, 0, 1) * fall),
                    .smooth => blk: {
                        const xm = if (ix > 0) before[ix - 1] else cur;
                        const xp = if (ix + 1 < HEIGHT_N) before[ix + 1] else cur;
                        const zm = if (iz > 0) above[ix] else cur;
                        const zp = if (iz + 1 < HEIGHT_N) heightOf(self.height[(iz + 1) * HEIGHT_N + ix]) else cur;
                        break :blk mathx.lerpF(cur, (xm + xp + zm + zp) * 0.25, mathx.clampF(amount, 0, 1) * fall);
                    },
                };
                const v = heightByte(mathx.clampF(want, HEIGHT_MIN, HEIGHT_MAX));
                if (self.height[i] != v) {
                    self.height[i] = v;
                    changed = true;
                }
            }
        }
        return changed;
    }

    pub fn inClearing(self: *const Map, px: f32, pz: f32) bool {
        for (self.clearings[0..self.nclearings]) |c| {
            const dx = px - c.x;
            const dz = pz - c.z;
            if (dx * dx + dz * dz < c.r * c.r) return true;
        }
        return false;
    }
};

fn found(table: []const Id, name: []const u8) ?u16 {
    for (table, 0..) |*id, i| {
        if (std.mem.eql(u8, idText(id), name)) return @intCast(i);
    }
    return null;
}

fn intern(table: []Id, n: *usize, name: []const u8, full: ParseError) !u16 {
    if (found(table[0..n.*], name)) |i| return i;
    if (n.* >= table.len) return full;
    try setId(&table[n.*], name);
    n.* += 1;
    return @intCast(n.* - 1);
}

pub fn write(m: *const Map, w: anytype) !void {
    try w.print("version: {d}\n", .{VERSION});
    try w.print("name: {s}\n", .{m.label()});
    // Shortest exact: a grown legacy half (`grownHalf`) rounded to 0.1 moves every lattice sample against the ops.
    try w.print("half: {d}\n", .{m.half});
    try w.print("runway: {d:.2} {d:.2} {d:.2} {d:.2}\n", .{ m.runway.x, m.runway.z, m.runway.x1, m.runway.z1 });
    try w.print("start: {d:.2} {d:.2} {d:.1}", .{ m.start.x, m.start.z, m.start.yaw });
    if (m.start.under) try w.writeAll(" under=1");
    try w.writeAll("\n\n");

    for (m.zones[0..m.nzones]) |*z| {
        try w.print("zone: {s} {d:.1} {d:.1} {d:.1} {d:.1} {d:.3} ", .{ z.label(), z.x, z.z, z.x1, z.z1, z.density });
        try writeMix(w, z.mix[0..z.nmix]);
        try w.writeAll("\n");
    }
    for (m.locations[0..m.nlocations]) |*l| {
        try w.print("location: {s} {d:.1} {d:.1} {d:.1} {d:.1}", .{ l.label(), l.x, l.z, l.x1, l.z1 });
        if (l.wet) |v| try w.print(" wet={d:.3}", .{v});
        if (l.fog) |v| try w.print(" fog={d:.3}", .{v});
        if (l.spore) |v| try w.print(" spore={d:.3}", .{v});
        if (l.ember) |v| try w.print(" ember={d:.3}", .{v});
        if (l.soup) |v| try w.print(" soup={d:.3}", .{v});
        if (l.blend != (Location{}).blend) try w.print(" blend={d:.2}", .{l.blend});
        try w.writeAll("\n");
    }
    for (m.clearings[0..m.nclearings]) |c| {
        try w.print("clear: {d:.1} {d:.1} {d:.1}\n", .{ c.x, c.z, c.r });
    }
    for (m.arenas[0..m.narenas]) |*a| {
        try w.print("arena: {s}", .{a.label()});
        try writeSeal(w, a.seal());
        if (a.under) try w.writeAll(" under=1");
        for (0..a.verts()) |i| try w.print(" {d:.2} {d:.2}", .{ a.vx[i], a.vz[i] });
        try w.writeAll("\n");
    }
    if (m.nzones + m.nclearings + m.nlocations + m.narenas > 0) try w.writeAll("\n");

    for (m.ops[0..m.nops]) |*o| try writeOp(o, m.scatOf(o), w);

    var anyPaint = false;
    for (m.soil) |v| {
        if (v != 0) {
            anyPaint = true;
            break;
        }
    }
    if (anyPaint) {
        try w.writeAll("\n");
        try writeGrid(w, "soil", &m.soil);
        for (m.soilCov) |c| {
            if (c != COV_FULL) {
                try writeGrid(w, "soilcov", &m.soilCov);
                break;
            }
        }
        if (!edgesAllDefault(m)) try writeGrid(w, "soiledge", &m.soilEdge);
    }
    if (m.anyWater()) {
        try w.writeAll("\n");
        try writeGrid(w, "water", &m.water);
        for (m.waterEdge) |e| {
            if (e != @intFromEnum(Edge.natural)) {
                try writeGrid(w, "wateredge", &m.waterEdge);
                break;
            }
        }
        for (m.waterKind) |k| {
            if (k != @intFromEnum(Liquid.water)) {
                try writeGrid(w, "liquid", &m.waterKind);
                break;
            }
        }
        if (m.anyWaterBase()) try writeGrid(w, "wlvl", &m.waterBase);
    }
    if (m.anyHeight()) {
        try w.writeAll("\n");
        try writeGrid(w, "hgt", &m.height);
    }
    if (m.anyCave()) {
        try w.writeAll("\n");
        try writeGrid(w, "cave", &m.caveCov);
        try writeGrid(w, "cavefloor", &m.caveFloor);
        try writeGrid(w, "caveroof", &m.caveRoof);
    }
    // Its OWN test, not `anyHeight`'s: paint a face on a map before sculpting it and a nested write drops the flags on the way out.
    if (m.anyCliff()) {
        try w.writeAll("\n");
        try writeGrid(w, "cliff", &m.cliff);
    }

    for (m.schedules[0..m.nschedules]) |*s| {
        try w.print("\nschedule: {s} enabled={d}\n", .{ s.label(), @intFromBool(s.enabled) });
        for (s.slots[0..s.nslots]) |*slot| {
            try w.print("  shift: {d:.2} {d:.2} {s} passive={d}", .{ slot.start, slot.end, @tagName(slot.order), @intFromBool(slot.passive) });
            try writeRouteTail(w, slot.route());
        }
    }
    if (m.nfoes > 0) try w.writeAll("\n");
    for (m.foes[0..m.nfoes]) |f| {
        try w.print("foe: {s} {d:.2} {d:.2} {d:.1} {d:.2} {d:.2}", .{ @tagName(f.kind), f.x, f.z, f.yaw, f.scale, f.seed });
        if (f.ai != .hold) try w.print(" ai={s}", .{@tagName(f.ai)});
        if (idText(&f.schedule).len > 0) try w.print(" schedule={s}", .{idText(&f.schedule)});
        if (f.when != .derived) try w.print(" when={s}", .{@tagName(f.when)});
        if (f.under) try w.writeAll(" under=1");
        try writeRouteTail(w, f.route());
    }

    try writeScript(m, w);
}

fn writeRouteTail(w: anytype, route: []const Wp) !void {
    for (route) |q| try w.print(" wp={d:.2},{d:.2}", .{ q.x, q.z });
    try w.writeAll("\n");
}

fn writeScript(m: *const Map, w: anytype) !void {
    if (m.nflags > 0) {
        try w.writeAll("\nflags:");
        for (m.flagNames[0..m.nflags]) |*id| try w.print(" {s}", .{idText(id)});
        try w.writeAll("\n");
    }
    if (m.ncounters > 0) {
        try w.writeAll("counters:");
        for (m.counterNames[0..m.ncounters]) |*id| try w.print(" {s}", .{idText(id)});
        try w.writeAll("\n");
    }
    if (m.ntimers > 0) {
        try w.writeAll("timers:");
        for (m.timerNames[0..m.ntimers]) |*id| try w.print(" {s}", .{idText(id)});
        try w.writeAll("\n");
    }

    if (m.nnpcs > 0) try w.writeAll("\n");
    for (m.npcSlice()) |*p| {
        try w.print("npc: {s} {d:.2} {d:.2} {d:.1} {d:.2} {d:.2}", .{ @tagName(p.kind), p.x, p.z, p.yaw, p.scale, p.seed });
        if (p.roam != 0) try w.print(" roam={d}", .{p.roam});
        if (idText(&p.schedule).len > 0) try w.print(" schedule={s}", .{idText(&p.schedule)});
        if (p.under) try w.writeAll(" under=1");
        if (p.dlgRef.len > 0) try w.print(" dlg={s}", .{m.spanText(p.dlgRef)});
        try w.writeAll("\n");
        if (p.call.len > 0) try w.print("  call: {s}\n", .{m.spanText(p.call)});
    }

    for (m.dialogs[0..m.ndialogs]) |*d| {
        if (d.synth and !namedAnywhere(m, d.label())) continue;
        try w.print("\ndlg: {s}\n", .{d.label()});
        for (m.nodesOf(d)) |*nd| {
            try w.print("  node: {s}\n", .{idText(&nd.id)});
            if (nd.who.len > 0) try w.print("  who: {s}\n", .{m.spanText(nd.who)});
            if (nd.text.len > 0) try w.print("  say: {s}\n", .{m.spanText(nd.text)});
            for (m.dactRun(nd.act0, nd.nact)) |*a| {
                if (!writable(m, a)) continue;
                try w.writeAll("  act: ");
                try writeAct(m, w, a);
            }
            for (nd.choiceSlice()) |*c| {
                try w.print("  ask: {s} -> {s}\n", .{ m.spanText(c.label), if (c.target.len > 0) m.spanText(c.target) else END_TARGET });
                if (c.gate >= 0) {
                    try w.writeAll("  need: ");
                    try writeCond(m, w, &m.gates[@intCast(c.gate)]);
                }
                for (m.dactRun(c.act0, c.nact)) |*a| {
                    if (!writable(m, a)) continue;
                    try w.writeAll("  gets: ");
                    try writeAct(m, w, a);
                }
            }
            // With asks, it is where the talk goes when every one is gated off.
            if (nd.nchoices == 0 or nd.thenRef.len > 0) try w.print("  then: {s}\n", .{if (nd.thenRef.len > 0) m.spanText(nd.thenRef) else END_TARGET});
        }
    }

    if (m.ntrigs > 0) try w.writeAll("\n");
    for (m.trigSlice()) |*t| {
        try w.print("trig: {s}", .{t.label()});
        if (t.pri != 0) try w.print(" pri={d}", .{t.pri});
        if (!t.once) try w.writeAll(" once=0");
        if (t.wip) try w.writeAll(" wip=1");
        try w.writeAll("\n");
        for (t.condSlice()) |*c| {
            try w.writeAll("  when: ");
            try writeCond(m, w, c);
        }
        for (t.actSlice()) |*a| {
            if (!writable(m, a)) continue;
            try w.writeAll("  do: ");
            try writeAct(m, w, a);
        }
    }
}

/// A SLOT PAST THE END OF ITS TABLE IS `undefined` MEMORY, AND THE WRITER MUST NEVER READ IT: the tables are sized `MAX_*` and filled to `n*`.
fn slotName(table: []const Id, n: usize, i: u16) []const u8 {
    return if (i < n) idText(&table[i]) else "unset";
}

fn writeCond(m: *const Map, w: anytype, c: *const Cond) !void {
    switch (c.kind) {
        .always, .never => try w.print("{s}\n", .{@tagName(c.kind)}),
        .flag => try w.print("flag {s}={d}\n", .{ slotName(&m.flagNames, m.nflags, c.slot), @as(u8, if (c.on) 1 else 0) }),
        .counter => try w.print("counter {s} {s} {d}\n", .{ slotName(&m.counterNames, m.ncounters, c.slot), c.cmp.tok(), c.n }),
        .timer => try w.print("timer {s}={s}\n", .{ slotName(&m.timerNames, m.ntimers, c.slot), if (c.on) "done" else "running" }),
        .elapsed => try w.print("elapsed {s} {d}\n", .{ c.cmp.tok(), c.r }),
        .region => try w.print("region {d:.1} {d:.1} {d:.1} {d:.1}\n", .{ c.x, c.z, c.x1, c.z1 }),
        // `never`, as `removeNpc` turns a condition whose referent went; written bare, both refuse the load.
        .near => if (c.slot < m.nnpcs) try w.print("near npc={d} r={d}\n", .{ c.slot, c.r }) else try w.writeAll("never\n"),
        .talked => if (resolves(m, c.ref)) try w.print("talked {s}\n", .{m.spanText(c.ref)}) else try w.writeAll("never\n"),
        .deaths => try w.print("deaths {s} {s} {d}\n", .{ @tagName(c.foe), c.cmp.tok(), c.n }),
        .alive => try w.print("alive {s} {s} {d}\n", .{ @tagName(c.foe), c.cmp.tok(), c.n }),
    }
}

/// Nothing picked, or no words: the loader would refuse the line.
pub fn writable(m: *const Map, a: *const Act) bool {
    return switch (a.kind) {
        .dialog => resolves(m, a.ref),
        .text => trim(m.spanText(a.line)).len > 0,
        else => true,
    };
}

fn resolves(m: *const Map, ref: Span) bool {
    return ref.len > 0 and m.findDialog(m.spanText(ref)) != null;
}

/// A synth default is not written unless something names it: `link` runs before `seedDialogs`.
fn namedAnywhere(m: *const Map, name: []const u8) bool {
    for (m.npcs[0..m.nnpcs]) |*p| {
        if (p.dlgRef.len > 0 and std.mem.eql(u8, m.spanText(p.dlgRef), name)) return true;
    }
    for (m.trigSlice()) |*t| {
        for (t.condSlice()) |*c| {
            if (c.kind == .talked and std.mem.eql(u8, m.spanText(c.ref), name)) return true;
        }
        for (t.actSlice()) |*a| {
            if (a.kind == .dialog and std.mem.eql(u8, m.spanText(a.ref), name)) return true;
        }
    }
    for (m.gates[0..m.ngates]) |*c| {
        if (c.kind == .talked and std.mem.eql(u8, m.spanText(c.ref), name)) return true;
    }
    for (m.dacts[0..m.ndacts]) |*a| {
        if (a.kind == .dialog and std.mem.eql(u8, m.spanText(a.ref), name)) return true;
    }
    return false;
}

fn writeAct(m: *const Map, w: anytype, a: *const Act) !void {
    switch (a.kind) {
        .dialog => try w.print("dialog {s}\n", .{m.spanText(a.ref)}),
        .text => try w.print("text {s}\n", .{m.spanText(a.line)}),
        .flag => try w.print("flag {s}={s}\n", .{ slotName(&m.flagNames, m.nflags, a.slot), switch (a.setop) {
            .off => "0",
            .on => "1",
            .flip => "flip",
        } }),
        .counter => try w.print("counter {s} {s} {d}\n", .{ slotName(&m.counterNames, m.ncounters, a.slot), @tagName(a.countop), a.n }),
        .timer => try w.print("timer {s}={d}\n", .{ slotName(&m.timerNames, m.ntimers, a.slot), a.v }),
        .wait => try w.print("wait {d}\n", .{a.v}),
        .preserve => try w.writeAll("preserve\n"),
        .shop => try w.writeAll("shop\n"),
        .smithy => try w.writeAll("smithy\n"),
    }
}

fn writeOp(o: *const Op, s: *const Scatter, w: anytype) !void {
    try w.print("{s}:", .{@tagName(o.op)});
    const d = defaults(o.op);
    const ds = scatDefaults(o.op);
    switch (o.op) {
        inline else => |k| {
            inline for (comptime fieldsOf(k)) |name| {
                try w.writeAll(" ");
                try writeTail(w, opFieldVal(o, s, name));
            }
            inline for (@typeInfo(Op).@"struct".fields) |f| {
                if (comptime canTail(k, f.name)) {
                    if (!eqlVal(@field(o, f.name), @field(d, f.name))) {
                        try w.print(" {s}=", .{f.name});
                        try writeTail(w, @field(o, f.name));
                    }
                }
            }
            inline for (@typeInfo(Scatter).@"struct".fields) |f| {
                if (comptime canTail(k, f.name)) {
                    if (!eqlVal(@field(s, f.name), @field(ds, f.name))) {
                        try w.print(" {s}=", .{f.name});
                        try writeTail(w, @field(s, f.name));
                    }
                }
            }
        },
    }
    if (s.nmix > 0) {
        try w.writeAll(" mix=");
        try writeMix(w, s.mix[0..s.nmix]);
    }
    if (o.nloot > 0) {
        try w.writeAll(" loot=");
        for (o.loot[0..o.nloot], 0..) |it, i| {
            if (i > 0) try w.writeAll(",");
            try w.writeAll(item.tag(it));
        }
    }
    if (!sameSeal(o, &d)) try writeSeal(w, o.seal());
    try w.writeAll("\n");
}

fn writeGrid(w: anytype, label: []const u8, cells: anytype) !void {
    var i: usize = 0;
    var perLine: usize = 0;
    while (i < cells.len) {
        const v = cells[i];
        var run: usize = 1;
        while (i + run < cells.len and cells[i + run] == v) run += 1;
        if (perLine == 0) try w.print("{s}:", .{label});
        try w.print(" {d}x{d}", .{ v, run });
        i += run;
        perLine += 1;
        if (perLine == 16) {
            try w.writeAll("\n");
            perLine = 0;
        }
    }
    if (perLine != 0) try w.writeAll("\n");
}

fn writeMix(w: anytype, mix: []const Kind) !void {
    for (mix, 0..) |k, i| {
        if (i > 0) try w.writeAll(",");
        try w.writeAll(@tagName(k));
    }
}

fn writeTail(w: anytype, v: anytype) !void {
    const T = @TypeOf(v);
    switch (@typeInfo(T)) {
        .optional => if (v) |x| try writeTail(w, x) else try w.writeAll("-"),
        .@"enum" => try w.print("{s}", .{@tagName(v)}),
        .float => try w.print("{d}", .{v}),
        .int => try w.print("{d}", .{v}),
        .bool => try w.print("{s}", .{if (v) "1" else "0"}),
        .@"struct" => {
            var any = false;
            inline for (@typeInfo(T).@"struct".fields) |f| {
                if (@field(v, f.name)) {
                    if (any) try w.writeAll(",");
                    try w.writeAll(f.name);
                    any = true;
                }
            }
            if (!any) try w.writeAll("-");
        },
        else => @compileError("worldfmt: no serializer for " ++ @typeName(T)),
    }
}

pub const ParseError = error{
    BadVersion,
    UnknownRecord,
    UnknownKey,
    MissingField,
    ExtraField,
    BadNumber,
    BadKind,
    TooManyOps,
    TooManyScatters,
    TooManyZones,
    TooManyLocations,
    TooManyClearings,
    TooManyArenas,
    ShortArena,
    TooManyFoes,
    TooManyWaypoints,
    TooManySchedules,
    TooManyScheduleSlots,
    DuplicateSchedule,
    ImmobileSchedule,
    TooManyNpcs,
    TooManyTriggers,
    TooManyConds,
    TooManyActs,
    TooManyDialogs,
    TooManyNodes,
    TooManyChoices,
    TooManyGates,
    TooManyFlags,
    TooManyCounters,
    TooManyTimers,
    TextFull,
    NoOwner,
    UnknownRef,
    NameTooLong,
};

const Cursor = struct {
    schedule: ?usize = null,
    trig: ?usize = null,
    npc: ?usize = null,
    dlg: ?usize = null,
    node: ?usize = null,
    choice: ?usize = null,
};

pub fn parse(text: []const u8, m: *Map, lineOut: *usize) !void {
    m.* = .{};
    var seenVersion = false;
    var ver: u32 = 0;
    var soilAt: usize = 0;
    var covAt: usize = 0;
    var edgeAt: usize = 0;
    var waterAt: usize = 0;
    var wEdgeAt: usize = 0;
    var wKindAt: usize = 0;
    var wBaseAt: usize = 0;
    var hgtAt: usize = 0;
    var cliffAt: usize = 0;
    var caveAt: usize = 0;
    var caveFAt: usize = 0;
    var caveRAt: usize = 0;
    var cur = Cursor{};
    var lines = std.mem.splitScalar(u8, text, '\n');
    var ln: usize = 0;
    while (lines.next()) |raw| {
        ln += 1;
        lineOut.* = ln;
        const line = trim(stripComment(raw));
        if (line.len == 0) continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return ParseError.UnknownRecord;
        const rec = trim(line[0..colon]);
        const rest = trim(line[colon + 1 ..]);
        var it = std.mem.tokenizeAny(u8, line[colon + 1 ..], " \t");
        if (try parseScript(m, rec, rest, &it, &cur)) continue;
        if (std.mem.eql(u8, rec, "version")) {
            ver = @intCast(try nextInt(&it));
            if (ver < OLDEST_VERSION or ver > VERSION) return ParseError.BadVersion;
            seenVersion = true;
        } else if (std.mem.eql(u8, rec, "name")) {
            m.setName(trim(line[colon + 1 ..]));
            continue;
        } else if (std.mem.eql(u8, rec, "half")) {
            m.half = try nextFloat(&it);
            if (!(m.half > 0 and m.half <= MAX_DECLARED_HALF)) return ParseError.BadNumber;
        } else if (std.mem.eql(u8, rec, "runway")) {
            m.runway = .{ .x = try nextFloat(&it), .z = try nextFloat(&it), .x1 = try nextFloat(&it), .z1 = try nextFloat(&it) };
        } else if (std.mem.eql(u8, rec, "start")) {
            m.start = .{ .x = try nextFloat(&it), .z = try nextFloat(&it), .yaw = try nextFloat(&it) };
            if (it.next()) |tail| {
                const eq = std.mem.indexOfScalar(u8, tail, '=') orelse return ParseError.UnknownKey;
                if (!std.mem.eql(u8, tail[0..eq], "under")) return ParseError.UnknownKey;
                m.start.under = try parseVal(bool, tail[eq + 1 ..]);
            }
        } else if (std.mem.eql(u8, rec, "zone")) {
            if (m.nzones >= MAX_ZONES) return ParseError.TooManyZones;
            m.zones[m.nzones] = try parseZone(&it);
            m.nzones += 1;
        } else if (std.mem.eql(u8, rec, "location")) {
            if (m.nlocations >= MAX_LOCATIONS) return ParseError.TooManyLocations;
            m.locations[m.nlocations] = try parseLocation(&it);
            m.nlocations += 1;
        } else if (std.mem.eql(u8, rec, "clear")) {
            if (m.nclearings >= MAX_CLEARINGS) return ParseError.TooManyClearings;
            m.clearings[m.nclearings] = .{ .x = try nextFloat(&it), .z = try nextFloat(&it), .r = try nextFloat(&it) };
            m.nclearings += 1;
        } else if (std.mem.eql(u8, rec, "arena")) {
            if (m.narenas >= MAX_ARENAS) return ParseError.TooManyArenas;
            m.arenas[m.narenas] = try parseArena(&it);
            m.narenas += 1;
        } else if (std.mem.eql(u8, rec, "soil")) {
            soilAt = try readGrid(u8, &it, &m.soil, soilAt, Soil.N);
        } else if (std.mem.eql(u8, rec, "soilcov")) {
            covAt = try readGrid(u8, &it, &m.soilCov, covAt, std.math.maxInt(u8) + 1);
        } else if (std.mem.eql(u8, rec, "soiledge")) {
            edgeAt = try readGrid(u8, &it, &m.soilEdge, edgeAt, Edge.N);
        } else if (std.mem.eql(u8, rec, "water")) {
            waterAt = try readGrid(u8, &it, &m.water, waterAt, 2);
        } else if (std.mem.eql(u8, rec, "wateredge")) {
            wEdgeAt = try readGrid(u8, &it, &m.waterEdge, wEdgeAt, Edge.N);
        } else if (std.mem.eql(u8, rec, "liquid")) {
            wKindAt = try readGrid(u8, &it, &m.waterKind, wKindAt, Liquid.N);
        } else if (std.mem.eql(u8, rec, "wlvl")) {
            wBaseAt = try readGrid(Hgt, &it, &m.waterBase, wBaseAt, std.math.maxInt(Hgt) + 1);
        } else if (std.mem.eql(u8, rec, "hgt")) {
            if (!seenVersion) return ParseError.BadVersion;
            const from = hgtAt;
            hgtAt = try readGrid(Hgt, &it, &m.height, hgtAt, if (ver == 1) std.math.maxInt(u8) + 1 else std.math.maxInt(Hgt) + 1);
            if (ver == 1) {
                for (m.height[from..hgtAt]) |*h| h.* = h.* + HEIGHT_ZERO - LEGACY_HEIGHT_ZERO;
            }
        } else if (std.mem.eql(u8, rec, "cave")) {
            caveAt = try readGrid(u8, &it, &m.caveCov, caveAt, std.math.maxInt(u8) + 1);
        } else if (std.mem.eql(u8, rec, "cavefloor")) {
            caveFAt = try readGrid(u8, &it, &m.caveFloor, caveFAt, std.math.maxInt(u8) + 1);
        } else if (std.mem.eql(u8, rec, "caveroof")) {
            caveRAt = try readGrid(u8, &it, &m.caveRoof, caveRAt, std.math.maxInt(u8) + 1);
        } else if (std.mem.eql(u8, rec, "cliff")) {
            cliffAt = try readGrid(u8, &it, &m.cliff, cliffAt, CLIFF_N);
        } else if (std.mem.eql(u8, rec, "foe")) {
            if (m.nfoes >= MAX_FOES) return ParseError.TooManyFoes;
            var f = Foe{
                .kind = try enumFromName(FoeKind, it.next() orelse return ParseError.MissingField),
                .x = try nextFloat(&it),
                .z = try nextFloat(&it),
                .yaw = try nextFloat(&it),
                .scale = try band(&it, FOE_SCALE_LO, FOE_SCALE_HI),
                .seed = try band(&it, 0, 1),
            };
            while (it.next()) |tok| {
                const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
                const key = tok[0..eq];
                const val = tok[eq + 1 ..];
                if (std.mem.eql(u8, key, "ai")) {
                    f.ai = try enumFromName(FoeAi, val);
                } else if (std.mem.eql(u8, key, "schedule")) {
                    try setId(&f.schedule, val);
                } else if (std.mem.eql(u8, key, "when")) {
                    f.when = try enumFromName(FoeWhen, val);
                } else if (std.mem.eql(u8, key, "under")) {
                    f.under = try parseVal(bool, val);
                } else if (std.mem.eql(u8, key, "wp")) {
                    try readWaypoint(&f, val);
                } else return ParseError.UnknownKey;
            }
            m.foes[m.nfoes] = f;
            m.nfoes += 1;
        } else if (enumFromName(OpKind, rec)) |k| {
            if (m.nops >= MAX_OPS) return ParseError.TooManyOps;
            const row = try parseOp(k, &it);
            if (k == .at) {
                _ = m.add(row.o) catch return ParseError.TooManyOps;
            } else {
                _ = m.addScat(row.o, row.s) catch |e| return switch (e) {
                    error.TooManyOps => ParseError.TooManyOps,
                    error.TooManyScatters => ParseError.TooManyScatters,
                };
            }
        } else |_| {
            return ParseError.UnknownRecord;
        }
        if (it.next() != null) return ParseError.ExtraField;
    }
    if (!seenVersion) return ParseError.BadVersion;
    var grown = false;
    grown = try gridRead(u8, soilAt, &m.soil, SOIL_N, LEGACY_SOIL_N, 0) or grown;
    grown = try gridRead(u8, covAt, &m.soilCov, SOIL_N, LEGACY_SOIL_N, COV_FULL) or grown;
    grown = try gridRead(u8, edgeAt, &m.soilEdge, SOIL_N, LEGACY_SOIL_N, @intFromEnum(Edge.natural)) or grown;
    grown = try gridRead(u8, waterAt, &m.water, WATER_N, LEGACY_WATER_N, 0) or grown;
    grown = try gridRead(u8, wEdgeAt, &m.waterEdge, WATER_N, LEGACY_WATER_N, @intFromEnum(Edge.natural)) or grown;
    grown = try gridRead(u8, wKindAt, &m.waterKind, WATER_N, LEGACY_WATER_N, @intFromEnum(Liquid.water)) or grown;
    grown = try gridRead(Hgt, wBaseAt, &m.waterBase, WATER_N, LEGACY_WATER_N, HEIGHT_ZERO) or grown;
    grown = try gridRead(Hgt, hgtAt, &m.height, HEIGHT_N, LEGACY_HEIGHT_N, HEIGHT_ZERO) or grown;
    grown = try gridRead(u8, cliffAt, &m.cliff, HEIGHT_N, LEGACY_HEIGHT_N, CLIFF_NONE) or grown;
    grown = try gridRead(u8, caveAt, &m.caveCov, CAVE_N, LEGACY_CAVE_N, 0) or grown;
    grown = try gridRead(u8, caveFAt, &m.caveFloor, CAVE_N, LEGACY_CAVE_N, CAVE_H_ZERO) or grown;
    grown = try gridRead(u8, caveRAt, &m.caveRoof, CAVE_N, LEGACY_CAVE_N, CAVE_H_ZERO) or grown;
    if (grown) {
        m.half = grownHalf(m.half);
        if (m.half > MAX_DECLARED_HALF) return ParseError.BadNumber;
    }
    // A floor at or over its ceiling is not a chamber; the sampler would hand back a surface with no air over it.
    if (caveAt != 0) {
        for (m.caveCov, m.caveFloor, m.caveRoof) |c, f, r| {
            if (c >= CAVE_EDGE and caveH(r) <= caveH(f)) return ParseError.BadNumber;
        }
    }
    if (edgeAt == 0) fillLegacyEdges(m);
    lineOut.* = 0;
    try link(m);
}

/// THE TWO LATTICES A GRID CAN BE ON. Height, cliff and the cave grids are `n` POINTS with `n-1` cells between them,
/// so the first and last sit exactly on the map's edge. Soil and water are `n` CELLS sampled at their centres, which
/// is also how the shader's bilinear filter reads them as a texture. They invert differently at the rim.
pub const Lattice = enum { point, cell };

fn latticeWorld(half: f32, n: usize, i: usize, kind: Lattice) f32 {
    const fi: f32 = @floatFromInt(i);
    const fn_: f32 = @floatFromInt(n);
    return switch (kind) {
        .point => -half + fi * (2 * half / (fn_ - 1)),
        .cell => -half + (fi + 0.5) * (2 * half / fn_),
    };
}

fn latticeIndex(half: f32, n: usize, w: f32, kind: Lattice) f32 {
    const fn_: f32 = @floatFromInt(n);
    const raw = switch (kind) {
        .point => (w + half) * (fn_ - 1) / (2 * half),
        .cell => (w + half) * fn_ / (2 * half) - 0.5,
    };
    return mathx.clampF(raw, 0, fn_ - 1);
}

fn bilerpGrid(comptime T: type, src: []const T, n: usize, fx: f32, fz: f32) f32 {
    const x0: usize = @intFromFloat(@floor(fx));
    const z0: usize = @intFromFloat(@floor(fz));
    const x1 = @min(x0 + 1, n - 1);
    const z1 = @min(z0 + 1, n - 1);
    const tx = fx - @floor(fx);
    const tz = fz - @floor(fz);
    const v = [4]f32{
        @floatFromInt(src[z0 * n + x0]),
        @floatFromInt(src[z0 * n + x1]),
        @floatFromInt(src[z1 * n + x0]),
        @floatFromInt(src[z1 * n + x1]),
    };
    return mathx.lerpF(mathx.lerpF(v[0], v[1], tx), mathx.lerpF(v[2], v[3], tx), tz);
}

/// THE SAME LAND ON A DIFFERENT LATTICE. Serves both the legacy refine (one extent, more points) and `grow` (the same
/// land in a bigger world) — outside the source extent it CLAMPS, so a grown map's new margin is the old rim carried
/// outward and not a cliff. `smooth` is for fields; an ID or a flag is nearest, because an interpolated soil id is a
/// material nobody painted.
pub fn regrid(
    comptime T: type,
    dst: []T,
    dn: usize,
    dstHalf: f32,
    src: []const T,
    sn: usize,
    srcHalf: f32,
    kind: Lattice,
    smooth: bool,
) void {
    for (0..dn) |jz| {
        const wz = latticeWorld(dstHalf, dn, jz, kind);
        const fz = latticeIndex(srcHalf, sn, wz, kind);
        for (0..dn) |jx| {
            const wx = latticeWorld(dstHalf, dn, jx, kind);
            const fx = latticeIndex(srcHalf, sn, wx, kind);
            dst[jz * dn + jx] = if (smooth)
                @intFromFloat(mathx.clampF(@round(bilerpGrid(T, src, sn, fx, fz)), 0, @floatFromInt(std.math.maxInt(T))))
            else
                src[@as(usize, @intFromFloat(@round(fz))) * sn + @as(usize, @intFromFloat(@round(fx)))];
        }
    }
}

var fillStack: [WATER_CELLS]u32 = undefined;
var fillSeen: [WATER_CELLS]bool = undefined;

/// One legacy grid's worth of source, so an embed can read the record it is overwriting.
var regridScratch: [LEGACY_CAVE_N * LEGACY_CAVE_N]u8 align(@alignOf(Hgt)) = undefined;

comptime {
    // EVERY grid `gridRead` embeds, at its own element size — `waterBase` is the second `Hgt` grid and was not named here, so a lattice raised on its own would have sliced past the buffer.
    std.debug.assert(regridScratch.len >= LEGACY_HEIGHT_N * LEGACY_HEIGHT_N * @sizeOf(Hgt));
    std.debug.assert(regridScratch.len >= LEGACY_WATER_N * LEGACY_WATER_N * @sizeOf(Hgt));
    std.debug.assert(regridScratch.len >= LEGACY_SOIL_N * LEGACY_SOIL_N);
    std.debug.assert(regridScratch.len >= LEGACY_CAVE_N * LEGACY_CAVE_N);
}

/// WHAT A MAP FROM THE OLD BUILD IS WORTH IN THE NEW WORLD. Every lattice gained the same number of points, so grow
/// the map's own half by that ratio and the CELL SIZE IS UNCHANGED: each old sample lands exactly on a new lattice
/// point, the land keeps its world coordinates, and no authored step is resampled into a slope. What appears around
/// it is the flat plain the apron used to be pretending to be.
pub fn grownHalf(half: f32) f32 {
    return half * @as(f32, @floatFromInt(HEIGHT_N - 1)) / @as(f32, @floatFromInt(LEGACY_HEIGHT_N - 1));
}

comptime {
    // The point lattices must gain an EVEN number of points or the old centre lands between two new ones.
    std.debug.assert((HEIGHT_N - LEGACY_HEIGHT_N) % 2 == 0);
    std.debug.assert((CAVE_N - LEGACY_CAVE_N) % 2 == 0);
    std.debug.assert((SOIL_N - LEGACY_SOIL_N) % 2 == 0);
    std.debug.assert((WATER_N - LEGACY_WATER_N) % 2 == 0);
    // AND THE CELL SIZE IS WHAT THE GROWTH PRESERVES — the whole reason the embed is exact rather than resampled.
    // `N` here, not `N - 1`, is the wrong inverse and answers a number nothing loads.
    const legacyCell = 2 * DEFAULT_HALF / @as(f32, @floatFromInt(LEGACY_HEIGHT_N - 1));
    std.debug.assert(@abs(2 * grownHalf(DEFAULT_HALF) / @as(f32, @floatFromInt(HEIGHT_N - 1)) - legacyCell) < 1e-4);
    std.debug.assert(grownHalf(DEFAULT_HALF) > DEFAULT_HALF);
}

/// A grid record is either today's length or the old build's. Anything else is a truncated file. Returns whether it
/// was the old build's, because that is what says the map's half has to grow with it.
fn gridRead(comptime T: type, at: usize, cells: []T, dn: usize, sn: usize, blank: T) !bool {
    if (at == 0 or at == dn * dn) return false;
    if (at != sn * sn) return ParseError.MissingField;
    const scratch = std.mem.bytesAsSlice(T, regridScratch[0 .. sn * sn * @sizeOf(T)]);
    @memcpy(scratch, cells[0 .. sn * sn]);
    @memset(cells, blank);
    const off = (dn - sn) / 2;
    for (0..sn) |iz| {
        @memcpy(cells[(iz + off) * dn + off ..][0..sn], scratch[iz * sn ..][0..sn]);
    }
    return true;
}

fn readGrid(comptime T: type, it: *std.mem.TokenIterator(u8, .any), cells: []T, at: usize, lim: u32) !usize {
    var cur = at;
    while (it.next()) |tok| {
        const xi = std.mem.indexOfScalar(u8, tok, 'x') orelse return ParseError.BadNumber;
        const v = std.fmt.parseInt(T, tok[0..xi], 10) catch return ParseError.BadNumber;
        const run = std.fmt.parseInt(usize, tok[xi + 1 ..], 10) catch return ParseError.BadNumber;
        if (@as(u32, v) >= lim) return ParseError.BadKind;
        if (run > cells.len - cur) return ParseError.ExtraField;
        @memset(cells[cur .. cur + run], v);
        cur += run;
    }
    return cur;
}

fn readWaypoint(owner: anytype, val: []const u8) !void {
    if (owner.nwp >= owner.wp.len) return ParseError.TooManyWaypoints;
    const comma = std.mem.indexOfScalar(u8, val, ',') orelse return ParseError.MissingField;
    owner.wp[owner.nwp] = .{
        .x = try finiteFloat(f32, val[0..comma]),
        .z = try finiteFloat(f32, val[comma + 1 ..]),
    };
    owner.nwp += 1;
}

const Toks = std.mem.TokenIterator(u8, .any);

fn parseScript(m: *Map, rec: []const u8, rest: []const u8, it: *Toks, cur: *Cursor) !bool {
    if (std.mem.eql(u8, rec, "schedule")) {
        if (m.nschedules >= MAX_SCHEDULES) return ParseError.TooManySchedules;
        var s = Schedule{};
        try setId(&s.id, it.next() orelse return ParseError.MissingField);
        if (s.label().len == 0) return ParseError.MissingField;
        if (m.findSchedule(s.label()) != null) return ParseError.DuplicateSchedule;
        while (it.next()) |tok| {
            const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
            if (!std.mem.eql(u8, tok[0..eq], "enabled")) return ParseError.UnknownKey;
            s.enabled = try parseVal(bool, tok[eq + 1 ..]);
        }
        cur.schedule = m.nschedules;
        m.schedules[m.nschedules] = s;
        m.nschedules += 1;
        return true;
    }
    if (std.mem.eql(u8, rec, "shift")) {
        const si = cur.schedule orelse return ParseError.NoOwner;
        const s = &m.schedules[si];
        if (s.nslots >= MAX_SCHEDULE_SLOTS) return ParseError.TooManyScheduleSlots;
        var slot = ScheduleSlot{
            .start = try nextHour(it),
            .end = try nextHour(it),
            .order = try enumFromName(ScheduleOrder, it.next() orelse return ParseError.MissingField),
        };
        while (it.next()) |tok| {
            const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
            const key = tok[0..eq];
            const val = tok[eq + 1 ..];
            if (std.mem.eql(u8, key, "passive")) {
                slot.passive = try parseVal(bool, val);
            } else if (std.mem.eql(u8, key, "wp")) {
                try readWaypoint(&slot, val);
            } else return ParseError.UnknownKey;
        }
        s.slots[s.nslots] = slot;
        s.nslots += 1;
        return true;
    }
    cur.schedule = null;
    if (std.mem.eql(u8, rec, "flags")) {
        while (it.next()) |t| _ = try m.internFlag(t);
        return true;
    }
    if (std.mem.eql(u8, rec, "counters")) {
        while (it.next()) |t| _ = try m.internCounter(t);
        return true;
    }
    if (std.mem.eql(u8, rec, "timers")) {
        while (it.next()) |t| _ = try m.internTimer(t);
        return true;
    }

    if (std.mem.eql(u8, rec, "npc")) {
        if (m.nnpcs >= MAX_NPCS) return ParseError.TooManyNpcs;
        var p = Npc{
            .kind = try enumFromName(NpcKind, it.next() orelse return ParseError.MissingField),
            .x = try nextFloat(it),
            .z = try nextFloat(it),
            .yaw = try nextFloat(it),
            .scale = try band(it, FOE_SCALE_LO, FOE_SCALE_HI),
            .seed = try band(it, 0, 1),
        };
        while (it.next()) |tok| {
            const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
            const key = tok[0..eq];
            const val = tok[eq + 1 ..];
            if (std.mem.eql(u8, key, "under")) {
                p.under = try parseVal(bool, val);
            } else if (std.mem.eql(u8, key, "schedule")) {
                try setId(&p.schedule, val);
            } else if (std.mem.eql(u8, key, "roam")) {
                p.roam = try finiteFloat(f32, val);
                if (p.roam < 0 or p.roam > NPC_ROAM_MAX) return ParseError.BadNumber;
            } else if (std.mem.eql(u8, key, "dlg")) {
                p.dlgRef = try m.addText(val);
            } else return ParseError.UnknownKey;
        }
        m.npcs[m.nnpcs] = p;
        cur.npc = m.nnpcs;
        m.nnpcs += 1;
        return true;
    }
    if (std.mem.eql(u8, rec, "call")) {
        const i = cur.npc orelse return ParseError.NoOwner;
        m.npcs[i].call = try m.addText(rest);
        return true;
    }

    if (std.mem.eql(u8, rec, "trig")) {
        if (m.ntrigs >= MAX_TRIGGERS) return ParseError.TooManyTriggers;
        var t = Trigger{};
        try setId(&t.id, it.next() orelse return ParseError.MissingField);
        while (it.next()) |tok| {
            const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
            const key = tok[0..eq];
            const val = tok[eq + 1 ..];
            if (std.mem.eql(u8, key, "pri")) {
                t.pri = std.fmt.parseInt(i32, val, 10) catch return ParseError.BadNumber;
            } else if (std.mem.eql(u8, key, "once")) {
                t.once = try parseVal(bool, val);
            } else if (std.mem.eql(u8, key, "wip")) {
                t.wip = try parseVal(bool, val);
            } else return ParseError.UnknownKey;
        }
        m.trigs[m.ntrigs] = t;
        cur.trig = m.ntrigs;
        m.ntrigs += 1;
        return true;
    }
    if (std.mem.eql(u8, rec, "when")) {
        const t = &m.trigs[cur.trig orelse return ParseError.NoOwner];
        if (t.nconds >= MAX_CONDS) return ParseError.TooManyConds;
        t.conds[t.nconds] = try parseCond(m, it);
        t.nconds += 1;
        return true;
    }
    if (std.mem.eql(u8, rec, "do")) {
        const t = &m.trigs[cur.trig orelse return ParseError.NoOwner];
        if (t.nacts >= MAX_ACTS) return ParseError.TooManyActs;
        t.acts[t.nacts] = try parseAct(m, rest, it);
        t.nacts += 1;
        return true;
    }

    if (std.mem.eql(u8, rec, "dlg")) {
        if (m.ndialogs >= MAX_DIALOGS) return ParseError.TooManyDialogs;
        var d = Dialog{ .node0 = @intCast(m.nnodes) };
        try setId(&d.id, it.next() orelse return ParseError.MissingField);
        if (it.next() != null) return ParseError.ExtraField;
        m.dialogs[m.ndialogs] = d;
        cur.dlg = m.ndialogs;
        cur.node = null;
        cur.choice = null;
        m.ndialogs += 1;
        return true;
    }
    if (std.mem.eql(u8, rec, "node")) {
        const di = cur.dlg orelse return ParseError.NoOwner;
        if (m.nnodes >= MAX_NODES) return ParseError.TooManyNodes;
        var nd = Node{ .act0 = @intCast(m.ndacts) };
        try setId(&nd.id, it.next() orelse return ParseError.MissingField);
        if (it.next() != null) return ParseError.ExtraField;
        m.nodes[m.nnodes] = nd;
        cur.node = m.nnodes;
        cur.choice = null;
        m.nnodes += 1;
        m.dialogs[di].nnodes += 1;
        return true;
    }
    if (std.mem.eql(u8, rec, "who")) {
        m.nodes[cur.node orelse return ParseError.NoOwner].who = try m.addText(rest);
        return true;
    }
    if (std.mem.eql(u8, rec, "say")) {
        m.nodes[cur.node orelse return ParseError.NoOwner].text = try m.addText(rest);
        return true;
    }
    if (std.mem.eql(u8, rec, "then")) {
        const nd = &m.nodes[cur.node orelse return ParseError.NoOwner];
        nd.thenRef = if (std.mem.eql(u8, rest, END_TARGET)) Span{} else try m.addText(rest);
        return true;
    }
    if (std.mem.eql(u8, rec, "ask")) {
        const nd = &m.nodes[cur.node orelse return ParseError.NoOwner];
        if (nd.nchoices >= MAX_CHOICES) return ParseError.TooManyChoices;
        const arrow = std.mem.lastIndexOf(u8, rest, "->") orelse return ParseError.MissingField;
        var c = Choice{ .act0 = @intCast(m.ndacts) };
        c.label = try m.addText(trim(rest[0..arrow]));
        const tgt = trim(rest[arrow + 2 ..]);
        if (tgt.len == 0) return ParseError.MissingField;
        c.target = if (std.mem.eql(u8, tgt, END_TARGET)) Span{} else try m.addText(tgt);
        nd.choices[nd.nchoices] = c;
        cur.choice = nd.nchoices;
        nd.nchoices += 1;
        return true;
    }
    if (std.mem.eql(u8, rec, "need")) {
        const nd = &m.nodes[cur.node orelse return ParseError.NoOwner];
        const ci = cur.choice orelse return ParseError.NoOwner;
        if (nd.choices[ci].gate >= 0) return ParseError.ExtraField;
        if (m.ngates >= MAX_GATES) return ParseError.TooManyGates;
        m.gates[m.ngates] = try parseCond(m, it);
        nd.choices[ci].gate = @intCast(m.ngates);
        m.ngates += 1;
        return true;
    }
    if (std.mem.eql(u8, rec, "act") or std.mem.eql(u8, rec, "gets")) {
        const nd = &m.nodes[cur.node orelse return ParseError.NoOwner];
        if (m.ndacts >= MAX_DACTS) return ParseError.TooManyActs;
        const onNode = std.mem.eql(u8, rec, "act");
        if (onNode and nd.nchoices > 0) return ParseError.NoOwner;
        const ci = if (onNode) 0 else cur.choice orelse return ParseError.NoOwner;
        m.dacts[m.ndacts] = try parseAct(m, rest, it);
        m.ndacts += 1;
        if (onNode) nd.nact += 1 else nd.choices[ci].nact += 1;
        return true;
    }
    return false;
}

fn parseCond(m: *Map, it: *Toks) !Cond {
    var c = Cond{ .kind = try enumFromName(CondKind, it.next() orelse return ParseError.MissingField) };
    switch (c.kind) {
        .always, .never => {},
        .flag => {
            const kv = try splitKV(it);
            c.slot = try m.internFlag(kv.key);
            c.on = try parseVal(bool, kv.val);
        },
        .counter => {
            c.slot = try m.internCounter(it.next() orelse return ParseError.MissingField);
            c.cmp = try cmpFromTok(it.next() orelse return ParseError.MissingField);
            c.n = try nextI32(it);
        },
        .timer => {
            const kv = try splitKV(it);
            c.slot = try m.internTimer(kv.key);
            c.on = std.mem.eql(u8, kv.val, "done");
            if (!c.on and !std.mem.eql(u8, kv.val, "running")) return ParseError.BadKind;
        },
        .elapsed => {
            c.cmp = try cmpFromTok(it.next() orelse return ParseError.MissingField);
            c.r = try nextFloat(it);
        },
        .region => {
            c.x = try nextFloat(it);
            c.z = try nextFloat(it);
            c.x1 = try nextFloat(it);
            c.z1 = try nextFloat(it);
        },
        .near => {
            const npc = try splitKV(it);
            if (!std.mem.eql(u8, npc.key, "npc")) return ParseError.UnknownKey;
            c.slot = std.fmt.parseInt(u16, npc.val, 10) catch return ParseError.BadNumber;
            const r = try splitKV(it);
            if (!std.mem.eql(u8, r.key, "r")) return ParseError.UnknownKey;
            c.r = try finiteFloat(f32, r.val);
            if (c.r < 0) return ParseError.BadNumber;
        },
        .talked => c.ref = try m.addText(it.next() orelse return ParseError.MissingField),
        .deaths, .alive => {
            c.foe = try enumFromName(FoeKind, it.next() orelse return ParseError.MissingField);
            c.cmp = try cmpFromTok(it.next() orelse return ParseError.MissingField);
            c.n = try nextI32(it);
        },
    }
    if (it.next() != null) return ParseError.ExtraField;
    return c;
}

fn parseAct(m: *Map, rest: []const u8, it: *Toks) !Act {
    const head = it.next() orelse return ParseError.MissingField;
    var a = Act{ .kind = try enumFromName(ActKind, head) };
    switch (a.kind) {
        .dialog => a.ref = try m.addText(it.next() orelse return ParseError.MissingField),
        .text => {
            const at = std.mem.indexOf(u8, rest, head) orelse return ParseError.MissingField;
            a.line = try m.addText(trim(rest[at + head.len ..]));
            if (a.line.len == 0) return ParseError.MissingField;
            return a;
        },
        .flag => {
            const kv = try splitKV(it);
            a.slot = try m.internFlag(kv.key);
            a.setop = if (std.mem.eql(u8, kv.val, "flip")) .flip else if (try parseVal(bool, kv.val)) .on else .off;
        },
        .counter => {
            a.slot = try m.internCounter(it.next() orelse return ParseError.MissingField);
            a.countop = try enumFromName(Countop, it.next() orelse return ParseError.MissingField);
            a.n = try nextI32(it);
        },
        .timer => {
            const kv = try splitKV(it);
            a.slot = try m.internTimer(kv.key);
            a.v = try finiteFloat(f32, kv.val);
            if (a.v < 0) return ParseError.BadNumber;
        },
        .wait => {
            a.v = try nextFloat(it);
            if (a.v < 0) return ParseError.BadNumber;
        },
        .preserve, .shop, .smithy => {},
    }
    if (it.next() != null) return ParseError.ExtraField;
    return a;
}

const KV = struct { key: []const u8, val: []const u8 };

fn splitKV(it: *Toks) !KV {
    const tok = it.next() orelse return ParseError.MissingField;
    const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
    if (eq == 0 or eq + 1 == tok.len) return ParseError.MissingField;
    return .{ .key = tok[0..eq], .val = tok[eq + 1 ..] };
}

fn nextI32(it: *Toks) !i32 {
    const t = it.next() orelse return ParseError.MissingField;
    return std.fmt.parseInt(i32, t, 10) catch ParseError.BadNumber;
}

fn link(m: *Map) !void {
    for (m.foes[0..m.nfoes]) |*f| {
        if (idText(&f.schedule).len == 0) continue;
        if (m.findSchedule(idText(&f.schedule)) == null) return ParseError.UnknownRef;
        if (!canSchedule(f.kind)) return ParseError.ImmobileSchedule;
    }
    for (m.npcs[0..m.nnpcs]) |*p| {
        if (idText(&p.schedule).len > 0 and m.findSchedule(idText(&p.schedule)) == null) return ParseError.UnknownRef;
        if (p.dlgRef.len == 0) continue;
        p.dlg = m.findDialog(m.spanText(p.dlgRef)) orelse return ParseError.UnknownRef;
    }
    for (m.trigs[0..m.ntrigs]) |*t| {
        for (t.conds[0..t.nconds]) |*c| try linkCond(m, c);
        for (t.acts[0..t.nacts]) |*a| {
            if (a.kind != .dialog) continue;
            a.slot = m.findDialog(m.spanText(a.ref)) orelse return ParseError.UnknownRef;
        }
    }
    for (m.gates[0..m.ngates]) |*c| try linkCond(m, c);
    for (m.dacts[0..m.ndacts]) |*a| {
        if (a.kind != .dialog) continue;
        a.slot = m.findDialog(m.spanText(a.ref)) orelse return ParseError.UnknownRef;
    }
    try seedDialogs(m);
    for (m.dialogs[0..m.ndialogs]) |*d| {
        const run = m.nodes[d.node0 .. d.node0 + d.nnodes];
        for (run) |*nd| {
            nd.next = if (nd.thenRef.len == 0) NO_NODE else try nodeIn(m, d, m.spanText(nd.thenRef));
            for (nd.choices[0..nd.nchoices]) |*c| {
                c.next = if (c.target.len == 0) NO_NODE else try nodeIn(m, d, m.spanText(c.target));
            }
        }
    }
}

fn linkCond(m: *Map, c: *Cond) !void {
    if (c.kind == .near and c.slot >= m.nnpcs) return ParseError.UnknownRef;
    if (c.kind != .talked) return;
    c.slot = m.findDialog(m.spanText(c.ref)) orelse return ParseError.UnknownRef;
}

fn nodeIn(m: *const Map, d: *const Dialog, name: []const u8) !u16 {
    for (m.nodes[d.node0 .. d.node0 + d.nnodes], 0..) |*nd, i| {
        if (std.mem.eql(u8, idText(&nd.id), name)) return @intCast(d.node0 + i);
    }
    return ParseError.UnknownRef;
}

/// `location: <name> <x> <z> <x1> <z1> [wet=..] [fog=..] [spore=..] [ember=..] [soup=..] [blend=..]` — the rectangle is positional and the sky is optional, because most locations will never have anything to do with the weather.
fn parseLocation(it: *std.mem.TokenIterator(u8, .any)) !Location {
    var l = Location{};
    l.setName(it.next() orelse return ParseError.MissingField);
    l.x = try nextFloat(it);
    l.z = try nextFloat(it);
    l.x1 = try nextFloat(it);
    l.z1 = try nextFloat(it);
    while (it.next()) |tok| {
        const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
        const key = tok[0..eq];
        const val = tok[eq + 1 ..];
        if (std.mem.eql(u8, key, "wet")) {
            l.wet = try band01(val);
        } else if (std.mem.eql(u8, key, "fog")) {
            l.fog = try band01(val);
        } else if (std.mem.eql(u8, key, "spore")) {
            l.spore = try band01(val);
        } else if (std.mem.eql(u8, key, "ember")) {
            l.ember = try band01(val);
        } else if (std.mem.eql(u8, key, "soup")) {
            l.soup = try band01(val);
        } else if (std.mem.eql(u8, key, "blend")) {
            l.blend = try finiteFloat(f32, val);
            if (!(l.blend >= 0 and l.blend <= 120)) return ParseError.BadNumber;
        } else return ParseError.UnknownKey;
    }
    return l;
}

fn band01(tok: []const u8) !f32 {
    const v = try finiteFloat(f32, tok);
    if (!(v >= 0 and v <= 1)) return ParseError.BadNumber;
    return v;
}

test "LOCATIONS OVERLAP AND THE LAST PAINTED WINS, and a weatherless one does not silence a wet one" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.* = .{};
    m.locations[0] = .{ .x = -10, .z = -10, .x1 = 10, .z1 = 10, .wet = 0.9 };
    m.locations[0].setName("inner");
    m.locations[1] = .{ .x = -50, .z = -50, .x1 = 50, .z1 = 50, .wet = 0.2 };
    m.locations[1].setName("outer");
    m.nlocations = 2;

    try std.testing.expectEqualStrings("inner", m.locationAt(0, 0).?.label());
    try std.testing.expectEqualStrings("outer", m.locationAt(30, 30).?.label());
    try std.testing.expect(m.locationAt(80, 80) == null);
    try std.testing.expectApproxEqAbs(@as(f32, 0.9), m.weatherAt(0, 0).?.wet.?, 1e-6);

    m.locations[0].wet = null;
    m.locations[0].fog = null;
    try std.testing.expectEqualStrings("inner", m.locationAt(0, 0).?.label());
    try std.testing.expectEqualStrings("outer", m.weatherAt(0, 0).?.label());
    try std.testing.expectApproxEqAbs(@as(f32, 0.2), m.weatherAt(0, 0).?.wet.?, 1e-6);

    try std.testing.expect(m.findLocation("outer").? == 1);
    try std.testing.expect(m.findLocation("nowhere") == null);
}

test "a location round-trips through the format with and without its weather" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var line: usize = 0;
    const text =
        "version: 1\n" ++
        "half: 100\n" ++
        "location: plain -20 -20 20 20\n" ++
        "location: storm 0 0 40 40 wet=0.750 fog=0.300 blend=9.00\n" ++
        "location: firelands -40 -40 0 0 ember=0.850\n" ++
        "location: hollow 60 60 90 90 soup=0.600\n";
    try parse(text, m, &line);
    try std.testing.expectEqual(@as(usize, 4), m.nlocations);
    try std.testing.expect(!m.locations[0].hasWeather());
    try std.testing.expect(m.locations[1].hasWeather());
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), m.locations[1].wet.?, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 9.0), m.locations[1].blend, 1e-4);
    try std.testing.expect(m.locations[2].hasWeather());
    try std.testing.expect(m.locations[2].wet == null);
    try std.testing.expectApproxEqAbs(@as(f32, 0.85), m.locations[2].ember.?, 1e-4);
    try std.testing.expect(m.locations[3].hasWeather());
    try std.testing.expectApproxEqAbs(@as(f32, 0.6), m.locations[3].soup.?, 1e-4);
    var bad: usize = 0;
    try std.testing.expectError(ParseError.BadNumber, parse(
        "version: 1\nhalf: 100\nlocation: x 0 0 1 1 wet=4\n",
        m,
        &bad,
    ));
}

fn parseZone(it: *std.mem.TokenIterator(u8, .any)) !Zone {
    var z = Zone{};
    z.setName(it.next() orelse return ParseError.MissingField);
    z.x = try nextFloat(it);
    z.z = try nextFloat(it);
    z.x1 = try nextFloat(it);
    z.z1 = try nextFloat(it);
    z.density = try nextFloat(it);
    z.nmix = try parseMix(it.next() orelse return ParseError.MissingField, &z.mix);
    if (z.nmix == 0) return ParseError.MissingField;
    if (it.next() != null) return ParseError.ExtraField;
    return z;
}

fn parseArena(it: *std.mem.TokenIterator(u8, .any)) !Arena {
    var a = Arena{};
    a.setName(it.next() orelse return ParseError.MissingField);
    const tok = it.next() orelse return ParseError.MissingField;
    const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
    if (!std.mem.eql(u8, tok[0..eq], "boss")) return ParseError.UnknownKey;
    a.nboss = try parseSeal(tok[eq + 1 ..], &a.boss);
    while (it.next()) |xt| {
        if (std.mem.indexOfScalar(u8, xt, '=')) |e| {
            if (!std.mem.eql(u8, xt[0..e], "under")) return ParseError.UnknownKey;
            a.under = try parseVal(bool, xt[e + 1 ..]);
            continue;
        }
        if (a.n >= MAX_ARENA_VERTS) return ParseError.ExtraField;
        a.vx[a.n] = try finiteFloat(f32, xt);
        a.vz[a.n] = try nextFloat(it);
        a.n += 1;
    }
    if (a.n < 3) return ParseError.ShortArena;
    return a;
}

const ParsedOp = struct { o: Op, s: Scatter };

fn parseOp(kind: OpKind, it: *std.mem.TokenIterator(u8, .any)) !ParsedOp {
    var o = defaults(kind);
    var s = scatDefaults(kind);
    switch (kind) {
        inline else => |k| {
            inline for (comptime fieldsOf(k)) |name| {
                const tok = it.next() orelse return ParseError.MissingField;
                const dst = opFieldPtr(&o, &s, name);
                dst.* = try parseVal(FieldOf(name), tok);
            }
            while (it.next()) |tok| {
                const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return ParseError.UnknownKey;
                const key = tok[0..eq];
                const val = tok[eq + 1 ..];
                if (std.mem.eql(u8, key, "mix")) {
                    if (k == .at) return ParseError.UnknownKey;
                    s.nmix = try parseMix(val, &s.mix);
                    continue;
                }
                if (std.mem.eql(u8, key, "loot")) {
                    o.nloot = try parseLoot(val, &o.loot);
                    continue;
                }
                if (std.mem.eql(u8, key, "boss")) {
                    o.nboss = try parseSeal(val, &o.boss);
                    continue;
                }
                var matched = false;
                inline for (@typeInfo(Op).@"struct".fields) |f| {
                    if (comptime canTail(k, f.name)) {
                        if (std.mem.eql(u8, key, f.name)) {
                            @field(o, f.name) = try parseVal(@TypeOf(@field(o, f.name)), val);
                            matched = true;
                        }
                    }
                }
                inline for (@typeInfo(Scatter).@"struct".fields) |f| {
                    if (comptime canTail(k, f.name)) {
                        if (std.mem.eql(u8, key, f.name)) {
                            @field(s, f.name) = try parseVal(@TypeOf(@field(s, f.name)), val);
                            matched = true;
                        }
                    }
                }
                if (!matched) return ParseError.UnknownKey;
            }
        },
    }
    return .{ .o = o, .s = s };
}

fn parseLoot(s: []const u8, out: *[MAX_LOOT]item.Kind) !u8 {
    var n: u8 = 0;
    var parts = std.mem.splitScalar(u8, s, ',');
    while (parts.next()) |p| {
        const t = trim(p);
        if (t.len == 0) continue;
        if (n >= MAX_LOOT) return ParseError.ExtraField;
        out[n] = item.fromTag(t) orelse return ParseError.BadKind;
        n += 1;
    }
    return n;
}

fn parseSeal(s: []const u8, out: *[MAX_SEAL]FoeKind) !u8 {
    var n: u8 = 0;
    var parts = std.mem.splitScalar(u8, s, ',');
    while (parts.next()) |p| {
        const t = trim(p);
        if (t.len == 0 or std.mem.eql(u8, t, "-")) continue;
        if (n >= MAX_SEAL) return ParseError.ExtraField;
        out[n] = try enumFromName(FoeKind, t);
        n += 1;
    }
    return n;
}

fn parseMix(s: []const u8, out: *[MAX_MIX]Kind) !u8 {
    var n: u8 = 0;
    var parts = std.mem.splitScalar(u8, s, ',');
    while (parts.next()) |p| {
        const t = trim(p);
        if (t.len == 0) continue;
        if (n >= MAX_MIX) return ParseError.ExtraField;
        out[n] = try enumFromName(Kind, t);
        n += 1;
    }
    return n;
}

fn parseVal(comptime T: type, tok: []const u8) !T {
    return switch (@typeInfo(T)) {
        .optional => |o| if (std.mem.eql(u8, tok, "-")) null else try parseVal(o.child, tok),
        .@"enum" => try enumFromName(T, tok),
        .float => try finiteFloat(T, tok),
        .int => std.fmt.parseInt(T, tok, 10) catch ParseError.BadNumber,
        .bool => blk: {
            if (std.mem.eql(u8, tok, "1") or std.mem.eql(u8, tok, "true")) break :blk true;
            if (std.mem.eql(u8, tok, "0") or std.mem.eql(u8, tok, "false")) break :blk false;
            break :blk ParseError.BadNumber;
        },
        .@"struct" => blk: {
            var v: T = .{};
            if (std.mem.eql(u8, tok, "-")) break :blk v;
            var parts = std.mem.splitScalar(u8, tok, ',');
            while (parts.next()) |p| {
                const t = trim(p);
                if (t.len == 0) continue;
                var hit = false;
                inline for (@typeInfo(T).@"struct".fields) |f| {
                    if (std.mem.eql(u8, t, f.name)) {
                        @field(v, f.name) = true;
                        hit = true;
                    }
                }
                if (!hit) break :blk ParseError.UnknownKey;
            }
            break :blk v;
        },
        else => @compileError("worldfmt: no parser for " ++ @typeName(T)),
    };
}

pub const DIR = "worlds";
pub const START_MAP = DIR ++ "/01_fallen_plain" ++ EXT;

var bootMap: ?[]const u8 = null;

pub fn startMap() []const u8 {
    return bootMap orelse START_MAP;
}

pub fn hasMapOverride() bool {
    return bootMap != null;
}

pub fn setStartMap(path: ?[]const u8) void {
    bootMap = path;
}

test "explicit --map selects the dev shelf even for the shipped map" {
    const was = bootMap;
    defer setStartMap(was);
    setStartMap(null);
    try std.testing.expect(!hasMapOverride());
    setStartMap(START_MAP);
    try std.testing.expect(hasMapOverride());
    try std.testing.expectEqualStrings(START_MAP, startMap());
}

/// A `map:` LINE OFF A SAVE FILE IS DATA, NOT A PATH WE WROTE — a hand-edited one would otherwise open anything on the disk, so a name has to sit directly in `worlds/` and end in `.world`.
pub fn namesAMap(path: []const u8) bool {
    if (path.len <= DIR.len + 1 + EXT.len) return false;
    if (!std.mem.startsWith(u8, path, DIR ++ "/")) return false;
    if (!std.mem.endsWith(u8, path, EXT)) return false;
    const stem = path[DIR.len + 1 .. path.len - EXT.len];
    for (stem) |c| {
        if (c == '/' or c == '\\' or c == ':') return false;
    }
    return true;
}

test "a map path off a save file may only name a file in worlds/" {
    try std.testing.expect(namesAMap(START_MAP));
    try std.testing.expect(namesAMap(DIR ++ "/test_wfcave" ++ EXT));
    try std.testing.expect(!namesAMap(DIR ++ "/../../etc/passwd" ++ EXT));
    try std.testing.expect(!namesAMap("C:/windows/system32" ++ EXT));
    try std.testing.expect(!namesAMap(DIR ++ "/01_fallen_plain"));
    try std.testing.expect(!namesAMap(DIR ++ "/" ++ EXT));
}

test "A NAME IN A TOKENISED RECORD KEEPS NO SPACE — a zone called \"north field\" wrote clean and would not load" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.* = .{};
    m.blank("The Fallen Plain");
    // The map's own title is the one name read as the rest of its line, so it keeps its spaces.
    try std.testing.expectEqualStrings("The Fallen Plain", m.label());

    m.zones[0].setName("north field");
    m.locations[0] = .{ .x = -10, .z = -10, .x1 = 10, .z1 = 10 };
    m.locations[0].setName("old\tmill # west");
    m.nlocations = 1;
    m.arenas[0] = .{ .n = 3 };
    m.arenas[0].vx[0] = -5;
    m.arenas[0].vz[0] = -5;
    m.arenas[0].vx[1] = 5;
    m.arenas[0].vz[1] = -5;
    m.arenas[0].vx[2] = 0;
    m.arenas[0].vz[2] = 5;
    m.arenas[0].setName("bone court");
    m.narenas = 1;
    try std.testing.expectEqualStrings("north_field", m.zones[0].label());
    try std.testing.expectEqualStrings("old_mill___west", m.locations[0].label());
    try std.testing.expectEqualStrings("bone_court", m.arenas[0].label());

    const tmp = DIR ++ "/test_spacednames" ++ EXT;
    defer std.fs.cwd().deleteFile(tmp) catch {};
    try save(tmp, m);
    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    var line: usize = 0;
    try load(tmp, back, &line);
    try std.testing.expectEqualStrings("The Fallen Plain", back.label());
    try std.testing.expectEqualStrings("north_field", back.zones[0].label());
    try std.testing.expectEqualStrings("old_mill___west", back.locations[0].label());
    try std.testing.expectEqualStrings("bone_court", back.arenas[0].label());
}

/// Bytes an `at:` line spends on the shipped maps, rounded up from a measured 49.7 and pinned by a test.
const OP_LINE_TYPICAL: usize = 64;
/// Worst-case bytes an RLE grid cell spends: `" 255x1"` plus a share of the per-16-run label.
const GRID_CELL_CAP: usize = 7;

/// The read buffer is DERIVED from the caps, not picked: at `MAX_OPS` the ops alone outgrew the 1 MB it was.
pub const TEXT_CAP: usize =
    256 + NAME_CAP + 48 +
    MAX_ZONES * (NAME_CAP + 64 + MAX_MIX * (longestTag(Kind) + 1)) +
    MAX_LOCATIONS * (NAME_CAP + 128) +
    MAX_CLEARINGS * 48 +
    MAX_ARENAS * (NAME_CAP + 16 + MAX_SEAL * (longestTag(FoeKind) + 1) + MAX_ARENA_VERTS * 22) +
    MAX_OPS * OP_LINE_TYPICAL +
    // EVERY grid the writer can emit, at its worst case. A grid left out is a legal map `save` refuses.
    (3 * SOIL_CELLS + 4 * WATER_CELLS + 2 * HEIGHT_CELLS + 3 * CAVE_CELLS) * GRID_CELL_CAP +
    MAX_FOES * (longestTag(FoeKind) + ID_CAP + 64) +
    MAX_SCHEDULES * (ID_CAP + 32 + MAX_SCHEDULE_SLOTS * (96 + MAX_WP * 40)) +
    (MAX_FLAGS + MAX_COUNTERS + MAX_TIMERS) * (ID_CAP + 2) + 64 +
    MAX_NPCS * (ID_CAP + NAME_CAP + 128) +
    MAX_TRIGGERS * (ID_CAP + 64 + (MAX_CONDS + MAX_ACTS) * (ID_CAP + 48)) +
    MAX_DIALOGS * (ID_CAP + 16) +
    MAX_NODES * (ID_CAP + 32 + MAX_CHOICES * (ID_CAP + 32)) +
    DTEXT_CAP;

fn longestTag(comptime T: type) usize {
    var n: usize = 0;
    for (@typeInfo(T).@"enum".fields) |f| n = @max(n, f.name.len);
    return n;
}

var textBuf: [TEXT_CAP]u8 = undefined;

var loadScratch: Map = undefined;

pub fn load(path: []const u8, m: *Map, lineOut: *usize) !void {
    try readMap(path, lineOut);
    m.* = loadScratch;
}

fn readMap(path: []const u8, lineOut: *usize) !void {
    var f = try std.fs.cwd().openFile(path, .{});
    defer f.close();
    const n = try f.readAll(&textBuf);
    if (n == textBuf.len) return error.MapTooLarge;
    try parse(textBuf[0..n], &loadScratch, lineOut);
}

pub fn loadOrPanic(path: []const u8, m: *Map) void {
    var line: usize = 0;
    load(path, m, &line) catch |e| {
        std.debug.print("world: cannot load {s} — {s} (line {d})\n", .{ path, @errorName(e), line });
        @panic("worldfmt: the map failed to load");
    };
}

pub fn loadForTest(path: []const u8, m: *Map, lineOut: *usize) !void {
    load(path, m, lineOut) catch |e| {
        if (e == error.FileNotFound) return error.SkipZigTest;
        std.debug.print("{s} failed to load — {s} (line {d})\n", .{ path, @errorName(e), lineOut.* });
        return e;
    };
}

/// The cap for the OTHER thing `readForTest` is pointed at — a `.zig` file. `TEXT_CAP` is solved from the format; this one only has to clear the biggest source in the tree.
pub const SRC_CAP: usize = 1 << 22;

pub fn readForTest(alloc: std.mem.Allocator, path: []const u8, cap: usize) ![]u8 {
    return std.fs.cwd().readFileAlloc(alloc, path, cap) catch |e| {
        if (e == error.FileNotFound) return error.SkipZigTest;
        return e;
    };
}

/// Does `src` ASSIGN `<recv>.<field>` — the one predicate behind "EVERY FIELD ON `Game`/`Env` IS ASSIGNED". **AN INDEX IS ONLY A SEAT WHEN SOMETHING
/// IS WRITTEN THROUGH IT**: `self.props[pi]` is a READ, and taking it for an assignment excuses the fill byte those tests exist to catch. A pointer
/// handed out (`&self.field`) counts, because the callee is what seats it.
pub fn assignsField(src: []const u8, comptime recv: []const u8, comptime field: []const u8) bool {
    const head = recv ++ "." ++ field;
    var at: usize = 0;
    while (std.mem.indexOfPos(u8, src, at, head)) |i| {
        at = i + head.len;
        const amp = i > 0 and src[i - 1] == '&';
        if (i > 0 and !amp and (std.ascii.isAlphanumeric(src[i - 1]) or src[i - 1] == '_')) continue;
        // A longer field whose name merely starts with this one.
        if (at < src.len and (std.ascii.isAlphanumeric(src[at]) or src[at] == '_')) continue;
        if (amp) return true;
        const rest = src[at..];
        if (std.mem.startsWith(u8, rest, " =") and !std.mem.startsWith(u8, rest, " ==")) return true;
        if (rest.len > 0 and rest[0] == '[') {
            // Past the MATCHING bracket, not the first one (`e.sgrid_items[cursor[c]] =`), and past EVERY consecutive group (`d.bossDead[0][0] =`).
            var j: usize = 0;
            while (j < rest.len and rest[j] == '[') {
                var depth: usize = 0;
                while (j < rest.len) : (j += 1) {
                    if (rest[j] == '[') depth += 1;
                    if (rest[j] == ']') {
                        depth -= 1;
                        if (depth == 0) break;
                    }
                }
                if (j >= rest.len) break;
                j += 1;
            }
            if (j >= rest.len) continue;
            while (j < rest.len and rest[j] == ' ') j += 1;
            if (j < rest.len and rest[j] == '=' and !(j + 1 < rest.len and rest[j + 1] == '=')) return true;
        }
    }
    return false;
}

pub const EXT = ".world";
pub const MAX_FILES: usize = 64;
pub const PATH_CAP: usize = 96;

pub const Listing = struct {
    names: [MAX_FILES][PATH_CAP]u8 = undefined,
    n: usize = 0,

    pub fn name(self: *const Listing, i: usize) [:0]const u8 {
        return std.mem.span(@as([*:0]const u8, @ptrCast(&self.names[i])));
    }

    pub fn scan(self: *Listing) void {
        self.n = 0;
        var dir = std.fs.cwd().openDir(DIR, .{ .iterate = true }) catch return;
        defer dir.close();
        var it = dir.iterate();
        while (it.next() catch null) |e| {
            if (e.kind != .file) continue;
            if (!std.mem.endsWith(u8, e.name, EXT)) continue;
            if (self.n >= MAX_FILES) break;
            const len = @min(e.name.len, PATH_CAP - 1);
            @memset(&self.names[self.n], 0);
            @memcpy(self.names[self.n][0..len], e.name[0..len]);
            self.n += 1;
        }
        std.mem.sort([PATH_CAP]u8, self.names[0..self.n], {}, struct {
            fn lt(_: void, a: [PATH_CAP]u8, b: [PATH_CAP]u8) bool {
                return std.mem.order(u8, std.mem.sliceTo(&a, 0), std.mem.sliceTo(&b, 0)) == .lt;
            }
        }.lt);
    }
};

pub fn pathFor(dst: []u8, name: []const u8) []const u8 {
    var n: usize = 0;
    for (DIR) |c| {
        if (n < dst.len) {
            dst[n] = c;
            n += 1;
        }
    }
    if (n < dst.len) {
        dst[n] = '/';
        n += 1;
    }
    const stem = n;
    var lastUnderscore = true;
    for (name) |c| {
        if (n + EXT.len >= dst.len) break;
        const ok = std.ascii.isAlphanumeric(c);
        if (!ok and lastUnderscore) continue;
        dst[n] = if (ok) std.ascii.toLower(c) else '_';
        lastUnderscore = !ok;
        n += 1;
    }
    if (n > stem and dst[n - 1] == '_') n -= 1;
    if (n == stem) {
        for ("untitled") |c| {
            if (n + EXT.len >= dst.len) break;
            dst[n] = c;
            n += 1;
        }
    }
    for (EXT) |c| {
        if (n >= dst.len) break;
        dst[n] = c;
        n += 1;
    }
    return dst[0..n];
}

pub fn save(path: []const u8, m: *const Map) !void {
    // A test writes `test_*` or nothing: the suite rewrote the shipped map once and the cause was never found.
    if (@import("builtin").is_test and !std.mem.startsWith(u8, std.fs.path.basename(path), "test_"))
        std.debug.panic("wf.save: a test may only write worlds/test_*{s}, not {s}", .{ EXT, path });
    try std.fs.cwd().makePath(DIR);
    var tmpBuf: [PATH_CAP + 8]u8 = undefined;
    const tmp = try std.fmt.bufPrint(&tmpBuf, "{s}.tmp", .{path});
    errdefer std.fs.cwd().deleteFile(tmp) catch {};
    {
        var f = try std.fs.cwd().createFile(tmp, .{});
        defer f.close();
        var buf = std.io.bufferedWriter(f.writer());
        try write(m, buf.writer());
        try buf.flush();
        if (try f.getEndPos() >= TEXT_CAP) return error.MapTooLarge;
    }
    var line: usize = 0;
    try readMap(tmp, &line);
    try std.fs.cwd().rename(tmp, path);
}

fn isPositional(comptime k: OpKind, comptime name: []const u8) bool {
    // The field walk is O(op kinds x Op fields x name length) string compares at comptime, and the default 1000-branch budget is spent well before it finishes.
    @setEvalBranchQuota(20000);
    for (fieldsOf(k)) |f| {
        if (std.mem.eql(u8, f, name)) return true;
    }
    return false;
}

fn canTail(comptime k: OpKind, comptime name: []const u8) bool {
    @setEvalBranchQuota(20000);
    if (k == .at and @hasField(Scatter, name)) return false;
    // The array-plus-count pairs are written by hand as their own `key=` tail (see writeOp), so the generic field walk must not also try to emit them — an `[8]item.Kind` has no `writeTail` form. `scat` is an index into `Map.scats` and means nothing outside the loaded map.
    const never = [_][]const u8{ "op", "scat", "mix", "nmix", "loot", "nloot", "boss", "nboss" };
    for (never) |n| {
        if (std.mem.eql(u8, n, name)) return false;
    }
    return !isPositional(k, name);
}

comptime {
    // ONE TAIL NAMESPACE FOR BOTH STRUCTS: `writeOp` and `parseOp` each walk `Op` then `Scatter` against the bare field name, so a name on both would
    // be written twice and parsed into whichever walk ran last. `FieldOf` resolves Op first and would mask the other for good.
    @setEvalBranchQuota(20000);
    for (@typeInfo(Op).@"struct".fields) |a| {
        for (@typeInfo(Scatter).@"struct".fields) |b| {
            if (std.mem.eql(u8, a.name, b.name)) @compileError("worldfmt: `" ++ a.name ++ "` is declared on BOTH Op and Scatter, and they share one `key=` namespace");
        }
    }
}

fn sameSeal(a: *const Op, b: *const Op) bool {
    return a.nboss == b.nboss and std.mem.eql(FoeKind, a.seal(), b.seal());
}

fn eqlVal(a: anytype, b: @TypeOf(a)) bool {
    return switch (@typeInfo(@TypeOf(a))) {
        .@"struct", .optional => std.meta.eql(a, b),
        else => a == b,
    };
}

fn enumFromName(comptime T: type, s: []const u8) !T {
    if (std.meta.stringToEnum(T, s)) |v| return v;
    if (T == FoeKind) {
        inline for (FOE_RENAMED) |r| {
            if (std.mem.eql(u8, r[0], s)) return @field(FoeKind, r[1]);
        }
    }
    return ParseError.BadKind;
}

const FOE_RENAMED = [_][2][]const u8{
    .{ "florid_ravager", "fungal_deer" },
};

pub fn finiteFloat(comptime T: type, tok: []const u8) !T {
    const v = std.fmt.parseFloat(T, tok) catch return ParseError.BadNumber;
    if (!std.math.isFinite(v)) return ParseError.BadNumber;
    return v;
}


/// Rounded to the two places the writer prints BEFORE the range check, or 23.999 loads and is written back as a 24.00 that will not.
fn nextHour(it: anytype) !f32 {
    const h = @round(try nextFloat(it) * 100) / 100;
    if (h < 0 or h >= 24) return ParseError.BadNumber;
    return h;
}

fn nextFloat(it: *std.mem.TokenIterator(u8, .any)) !f32 {
    const t = it.next() orelse return ParseError.MissingField;
    return finiteFloat(f32, t);
}

fn band(it: *std.mem.TokenIterator(u8, .any), lo: f32, hi: f32) !f32 {
    const v = try nextFloat(it);
    if (v < lo or v > hi) return ParseError.BadNumber;
    return v;
}

fn nextInt(it: *std.mem.TokenIterator(u8, .any)) !u32 {
    const t = it.next() orelse return ParseError.MissingField;
    return std.fmt.parseInt(u32, t, 10) catch ParseError.BadNumber;
}

fn stripComment(s: []const u8) []const u8 {
    return if (std.mem.indexOfScalar(u8, s, COMMENT)) |i| s[0..i] else s;
}

fn trim(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

pub const TEST_HEAD =
    \\version: 1
    \\zone: plain -4000 -4000 4000 4000 0.7 grasstall
    \\
;
/// The `half:` row for a test map that needs a real lattice rather than `DEFAULT_HALF` — one number, however many maps declare it.
pub const TEST_HALF_ROW = "half: 107.4\n";
const SCRIPT_HEAD = TEST_HEAD;

pub fn ensureBench(path: []const u8, m: *const Map) !void {
    std.fs.cwd().access(path, .{}) catch |err| {
        if (err != error.FileNotFound) return err;
        try save(path, m);
    };
}

pub fn roundTripBench(path: []const u8, m: *const Map) !*Map {
    try ensureBench(path, m);
    var buf = std.io.fixedBufferStream(&textBuf);
    try write(m, buf.writer());
    const alloc = std.testing.allocator;
    const back = try testMap(alloc, buf.getWritten());
    errdefer alloc.destroy(back);
    const disk = try alloc.create(Map);
    defer alloc.destroy(disk);
    var line: usize = 0;
    try load(path, disk, &line);
    var expected = std.ArrayList(u8).init(alloc);
    defer expected.deinit();
    try write(back, expected.writer());
    buf.reset();
    try write(disk, buf.writer());
    try std.testing.expectEqualStrings(expected.items, buf.getWritten());
    return back;
}

pub fn testMap(alloc: std.mem.Allocator, text: []const u8) !*Map {
    const m = try alloc.create(Map);
    errdefer alloc.destroy(m);
    var line: usize = 0;
    parse(text, m, &line) catch |e| {
        std.debug.print("test map failed at line {d}: {s}\n", .{ line, @errorName(e) });
        return e;
    };
    return m;
}

const SCRIPT_ALL = SCRIPT_HEAD ++
    \\npc: wanderer -6.50 18.00 200.0 1.00 0.31 roam=2.5 dlg=pilgrim
    \\  call: The Wandering Pilgrim
    \\dlg: pilgrim
    \\  node: root
    \\  who: The Wandering Pilgrim
    \\  say: You have the look of one who walks a long road alone.
    \\  act: counter greetings add 1
    \\  ask: The way north? -> north
    \\  ask: Through the gate, then. -> end
    \\  need: flag gate_open=1
    \\  gets: flag told_of_gate=1
    \\  node: north
    \\  say: North the great gate stands shut, and has since before I came.
    \\  then: root
    \\trig: greet pri=10
    \\  when: flag met=0
    \\  when: near npc=0 r=3
    \\  do: dialog pilgrim
    \\  do: flag met=1
    \\trig: everything once=0 wip=1 pri=-2
    \\  when: always
    \\  when: never
    \\  when: counter greetings >= 2
    \\  when: timer dusk=done
    \\  when: elapsed > 30
    \\  when: region -20 -20 20 20
    \\  when: talked pilgrim
    \\  when: deaths toad <= 3
    \\  do: text The gate grinds open somewhere to the north.
    \\  do: counter greetings sub 1
    \\  do: timer dusk=12.5
    \\  do: flag met=flip
    \\  do: wait 1.5
    \\  do: preserve
    \\trig: cleared
    \\  when: alive archer < 1
    \\  do: flag done=1
;

test "the whole script layer round-trips through write and parse" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Map);
    defer alloc.destroy(m);
    const back = try alloc.create(Map);
    defer alloc.destroy(back);
    var ln: usize = 0;
    parse(SCRIPT_ALL, m, &ln) catch |e| {
        std.debug.print("script parse failed at line {d}: {s}\n", .{ ln, @errorName(e) });
        return e;
    };

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    const once = fbs.getWritten();
    parse(once, back, &ln) catch |e| {
        std.debug.print("script re-parse failed at line {d}: {s}\n{s}\n", .{ ln, @errorName(e), once });
        return e;
    };

    var buf2: [8192]u8 = undefined;
    var fbs2 = std.io.fixedBufferStream(&buf2);
    try write(back, fbs2.writer());
    try std.testing.expectEqualStrings(once, fbs2.getWritten());

    try std.testing.expectEqual(@as(usize, 1), m.nnpcs);
    try std.testing.expectEqual(@as(usize, 3), m.ntrigs);
    try std.testing.expectEqual(@as(usize, 1), m.ndialogs);
    try std.testing.expectEqual(@as(usize, 2), m.nnodes);
    try std.testing.expectEqualStrings("The Wandering Pilgrim", m.spanText(m.npcs[0].call));
    try std.testing.expectApproxEqAbs(@as(f32, 2.5), m.npcs[0].roam, 1e-6);
    try std.testing.expectEqual(@as(usize, 4), m.nflags);
    try std.testing.expectEqual(@as(usize, 1), m.ncounters);
    try std.testing.expectEqual(@as(usize, 1), m.ntimers);
}

test "a name is resolved wherever it was written, above or below its use" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Map);
    defer alloc.destroy(m);
    var ln: usize = 0;
    try parse(SCRIPT_HEAD ++
        \\trig: t
        \\  when: always
        \\  do: dialog late
        \\dlg: late
        \\  node: root
        \\  say: Hm.
        \\  ask: On. -> tail
        \\  node: tail
        \\  say: Well then.
        \\  then: end
    , m, &ln);
    try std.testing.expectEqual(@as(u16, 0), m.trigs[0].acts[0].slot);
    try std.testing.expectEqual(@as(u16, 1), m.nodes[0].choices[0].next);
    try std.testing.expectEqual(NO_NODE, m.nodes[1].next);
}

test "a GATE's own references are resolved too, not just a trigger's" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Map);
    defer alloc.destroy(m);
    var ln: usize = 0;
    try parse(SCRIPT_HEAD ++
        \\dlg: first
        \\  node: root
        \\  say: One.
        \\  then: end
        \\dlg: second
        \\  node: root
        \\  say: Two.
        \\  ask: go on -> end
        \\  need: talked second
    , m, &ln);
    try std.testing.expectEqual(@as(u16, 1), m.gates[0].slot);
    try std.testing.expectError(ParseError.UnknownRef, parse(SCRIPT_HEAD ++
        \\dlg: d
        \\  node: root
        \\  ask: go on -> end
        \\  need: talked missing
    , m, &ln));
}

test "node ids are local to their own dialog" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Map);
    defer alloc.destroy(m);
    var ln: usize = 0;
    try parse(SCRIPT_HEAD ++
        \\dlg: a
        \\  node: root
        \\  say: One.
        \\  then: end
        \\dlg: b
        \\  node: root
        \\  say: Two.
        \\  ask: again -> root
    , m, &ln);
    try std.testing.expectEqual(@as(u16, 1), m.dialogs[1].node0);
    try std.testing.expectEqual(@as(u16, 1), m.nodes[1].choices[0].next);
}

test "a script record with nothing above it, and a name that resolves to nothing, are LOAD ERRORS" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Map);
    defer alloc.destroy(m);
    var ln: usize = 0;
    try std.testing.expectError(ParseError.NoOwner, parse(SCRIPT_HEAD ++ "  when: always\n", m, &ln));
    try std.testing.expectError(ParseError.NoOwner, parse(SCRIPT_HEAD ++ "  say: nobody said this\n", m, &ln));
    try std.testing.expectError(ParseError.NoOwner, parse(SCRIPT_HEAD ++
        \\dlg: d
        \\  node: root
        \\  need: flag x=1
    , m, &ln));
    try std.testing.expectError(ParseError.UnknownRef, parse(SCRIPT_HEAD ++
        \\trig: t
        \\  when: always
        \\  do: dialog missing
    , m, &ln));
    try std.testing.expectError(ParseError.UnknownRef, parse(SCRIPT_HEAD ++
        \\dlg: d
        \\  node: root
        \\  ask: where -> nowhere
    , m, &ln));
    try std.testing.expectError(ParseError.NoOwner, parse(SCRIPT_HEAD ++
        \\dlg: d
        \\  node: root
        \\  ask: a -> end
        \\  act: flag x=1
    , m, &ln));
}

test "clear empties the script layer with the world" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Map);
    defer alloc.destroy(m);
    var ln: usize = 0;
    try parse(SCRIPT_ALL, m, &ln);
    try std.testing.expect(m.ntrigs > 0 and m.ndtext > 0);
    m.half = 220.0;
    m.setName("kept");
    m.start = .{ .x = 3, .z = -4, .yaw = 1.5 };
    m.clear();

    // EVERY COUNTER, not the six somebody remembered: `nlocations` was the one that went missing.
    var counters: usize = 0;
    inline for (@typeInfo(Map).@"struct".fields) |f| {
        if (comptime f.name.len > 1 and f.name[0] == 'n' and std.ascii.isLower(f.name[1]) and @typeInfo(f.type) == .int) {
            counters += 1;
            try std.testing.expectEqual(@as(f.type, 0), @field(m, f.name));
        }
    }
    std.debug.print("\n  clear: all {d} of Map's counters back to 0, and the file's own name, half and start kept\n", .{counters});
    try std.testing.expect(counters >= 15);

    // What a clear is NOT: the map is still the same file, the same size and the same way in.
    try std.testing.expectEqualStrings("kept", m.label());
    try std.testing.expectEqual(@as(f32, 220.0), m.half);
    try std.testing.expectEqual(@as(f32, 3), m.start.x);
    try std.testing.expectEqual(HEIGHT_ZERO, m.height[0]);
    try std.testing.expectEqual(COV_FULL, m.soilCov[0]);
}

test "AN ID TOO LONG TO STORE IS REFUSED, not quietly clipped into a second flag" {
    const long = "a" ** (ID_CAP + 2);
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var ln: usize = 0;
    try std.testing.expectError(ParseError.NameTooLong, parse(TEST_HEAD ++ "flags: " ++ long ++ "\n", m, &ln));

    const fits = "b" ** (ID_CAP - 1);
    try parse(TEST_HEAD ++ "flags: " ++ fits ++ "\n", m, &ln);
    try std.testing.expectEqual(@as(usize, 1), m.nflags);
    try std.testing.expectEqual(@as(?u16, 0), m.findFlag(fits));
    try std.testing.expectEqual(@as(u16, 0), try m.internFlag(fits));
    try std.testing.expectEqual(@as(usize, 1), m.nflags);
}

test "A MAP THAT FILLS EVERY CAP IS STILL A MAP THAT LOADS" {
    var n = std.io.countingWriter(std.io.null_writer);
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.* = .{};
    m.blank("Full");
    var o = defaults(.at);
    o.kind = .pillar;
    while (m.nops < MAX_OPS) _ = try m.add(o);
    for (&m.soil, 0..) |*c, i| c.* = @intCast(i % 4);
    for (&m.height, 0..) |*c, i| c.* = HEIGHT_ZERO - @as(Hgt, @intCast(i % 3));
    for (&m.water, 0..) |*c, i| c.* = @intCast(i % 2);
    for (&m.waterEdge, 0..) |*c, i| c.* = @intCast(i % Edge.N);
    for (&m.waterKind, 0..) |*c, i| c.* = @intCast(i % Liquid.N);
    try write(m, n.writer());
    std.debug.print("\n  a map at every cap writes {d} bytes into a {d} B buffer ({d:.0}% used)\n", .{
        n.bytes_written, TEXT_CAP, 100.0 * @as(f64, @floatFromInt(n.bytes_written)) / @as(f64, @floatFromInt(TEXT_CAP)),
    });
    try std.testing.expect(n.bytes_written < TEXT_CAP);
}

test "THE SHIPPED MAPS SIT INSIDE THE READ BUFFER, and `save` refuses to write one that would not" {
    var dir = std.fs.cwd().openDir(DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    var it = dir.iterate();
    var worst: u64 = 0;
    var worstName: [PATH_CAP]u8 = [_]u8{0} ** PATH_CAP;
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, EXT)) continue;
        const st = dir.statFile(ent.name) catch continue;
        if (st.size <= worst) continue;
        worst = st.size;
        @memcpy(worstName[0..@min(ent.name.len, PATH_CAP)], ent.name[0..@min(ent.name.len, PATH_CAP)]);
    }
    std.debug.print("  biggest shipped map {s} {d} B, {d:.0}% of the buffer\n", .{
        std.mem.sliceTo(&worstName, 0), worst, 100.0 * @as(f64, @floatFromInt(worst)) / @as(f64, @floatFromInt(TEXT_CAP)),
    });
    try std.testing.expect(worst * 2 < TEXT_CAP);

    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.* = .{};
    m.blank("Saved");
    var at = defaults(.at);
    at.kind = .pillar;
    at.x = 12.5;
    _ = try m.add(at);

    const kept = DIR ++ "/test_saveroundtrip" ++ EXT;
    defer std.fs.cwd().deleteFile(kept) catch {};
    try save(kept, m);
    try std.testing.expectError(error.FileNotFound, std.fs.cwd().access(kept ++ ".tmp", .{}));
    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    var line: usize = 0;
    try load(kept, back, &line);
    try std.testing.expectEqual(m.nops, back.nops);
    try std.testing.expectEqual(at.x, back.ops[0].x);

    var o = defaults(.at);
    o.kind = .pillar;
    o.nloot = MAX_LOOT;
    for (&o.loot) |*k| k.* = .smithing_stone;
    while (m.nops < MAX_OPS) _ = try m.add(o);
    for (&m.height, 0..) |*h, i| h.* = @intCast(std.math.maxInt(Hgt) - i % 2);
    for (&m.caveCov, 0..) |*c, i| c.* = @intCast(CAVE_EDGE + i % 2);
    for (&m.caveFloor, &m.caveRoof) |*f, *r| {
        f.* = CAVE_H_ZERO - 8;
        r.* = CAVE_H_ZERO;
    }
    try save(kept, m);
    const worstSaved = (try std.fs.cwd().statFile(kept)).size;
    std.debug.print("  fullest map {d} B, {d:.0}% of the buffer\n", .{
        worstSaved, 100.0 * @as(f64, @floatFromInt(worstSaved)) / @as(f64, @floatFromInt(TEXT_CAP)),
    });
    try load(kept, back, &line);
    try std.testing.expectEqual(MAX_OPS, back.nops);
    try std.testing.expectEqualSlices(Hgt, &m.height, &back.height);
    try std.testing.expectEqualSlices(u8, &m.caveCov, &back.caveCov);
}

test "EVERY MAP SURVIVES A REWRITE — an op row is two records now and the file may not say so" {
    const ta = std.testing.allocator;
    const m = try ta.create(Map);
    defer ta.destroy(m);
    const back = try ta.create(Map);
    defer ta.destroy(back);
    var dir = try std.fs.cwd().openDir(DIR, .{ .iterate = true });
    defer dir.close();
    var it = dir.iterate();
    var seen: usize = 0;
    var scatters: usize = 0;
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, EXT)) continue;
        var pbuf: [256]u8 = undefined;
        const path = try std.fmt.bufPrint(&pbuf, DIR ++ "/{s}", .{ent.name});
        const text = try readForTest(ta, path, TEXT_CAP);
        defer ta.free(text);
        var line: usize = 0;
        try parse(text, m, &line);

        var once = std.ArrayList(u8).init(ta);
        defer once.deinit();
        try write(m, once.writer());
        try parse(once.items, back, &line);
        var twice = std.ArrayList(u8).init(ta);
        defer twice.deinit();
        try write(back, twice.writer());

        try std.testing.expectEqualStrings(once.items, twice.items);
        try std.testing.expectEqual(m.nops, back.nops);
        try std.testing.expectEqual(m.nscats, back.nscats);
        for (m.ops[0..m.nops], back.ops[0..back.nops], 0..) |a, b, i| {
            try std.testing.expectEqual(a.op, b.op);
            try std.testing.expectEqual(a.kind, b.kind);
            try std.testing.expectEqual(a.seed, b.seed);
            try std.testing.expectEqual(m.scatAt(i).n, back.scatAt(i).n);
            try std.testing.expectEqual(m.scatAt(i).nmix, back.scatAt(i).nmix);
        }
        scatters += m.nscats;
        seen += 1;
    }
    std.debug.print("\n  {d} maps reparse to the same bytes, {d} scatter blocks across them (cap {d})\n", .{ seen, scatters, MAX_SCATTERS });
    try std.testing.expect(seen >= 3);
}

test "A SCATTER BLOCK FOLLOWS ITS OP through a delete, a reorder and an explode" {
    var m = Map{};
    var at = defaults(.at);
    at.kind = .pillar;

    var belt = defaults(.belt);
    belt.kind = .fern;
    var bs = scatDefaults(.belt);
    bs.n = 77;

    var line = defaults(.line);
    line.kind = .birch;
    var ls = scatDefaults(.line);
    ls.n = 0;
    ls.r0 = 3.5;

    _ = try m.add(at);
    const bi = try m.addScat(belt, bs);
    _ = try m.add(at);
    const li = try m.addScat(line, ls);
    try std.testing.expectEqual(@as(usize, 2), m.nscats);
    try std.testing.expectEqual(@as(i32, 77), m.scatAt(bi).n);
    try std.testing.expectApproxEqAbs(@as(f32, 3.5), m.scatAt(li).r0, 1e-6);

    m.remove(2);
    try std.testing.expectEqual(@as(usize, 2), m.nscats);
    try std.testing.expectEqual(@as(i32, 77), m.scatAt(1).n);
    try std.testing.expectApproxEqAbs(@as(f32, 3.5), m.scatAt(2).r0, 1e-6);

    m.reorder(1, 2);
    try std.testing.expectEqual(OpKind.line, m.ops[1].op);
    try std.testing.expectApproxEqAbs(@as(f32, 3.5), m.scatAt(1).r0, 1e-6);
    try std.testing.expectEqual(@as(i32, 77), m.scatAt(2).n);

    try m.splice(2, 4);
    for (2..6) |i| m.ops[i] = at;
    m.compactScats();
    try std.testing.expectEqual(@as(usize, 1), m.nscats);
    try std.testing.expectApproxEqAbs(@as(f32, 3.5), m.scatAt(1).r0, 1e-6);
    for (2..6) |i| try std.testing.expectEqual(@as(u16, 0), m.ops[i].scat);

    _ = try m.add(at);
    try std.testing.expectEqual(@as(usize, 1), m.nscats);
}

test "an op round-trips through write and parse" {
    var m = Map{};
    m.setName("Round Trip");
    var o = defaults(.belt);
    o.kind = .fern;
    o.x = -152;
    o.z = -125;
    o.seed = 4711;
    var s = scatDefaults(.belt);
    s.x1 = -54;
    s.z1 = 132;
    s.n = 220;
    s.sLo = 0.8;
    s.sHi = 1.35;
    s.gAxis = .x;
    s.gA = -54;
    s.gB = -84;
    s.gFloor = 0.18;
    s.nmix = 3;
    s.mix[0] = .bigtree;
    s.mix[1] = .conifer;
    s.mix[2] = .birch;
    _ = try m.addScat(o, s);

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(&m, fbs.writer());

    var back = Map{};
    var ln: usize = 0;
    try parse(fbs.getWritten(), &back, &ln);
    try std.testing.expectEqual(@as(usize, 1), back.nops);
    const b = back.ops[0];
    const bs = back.scatAt(0);
    try std.testing.expectEqual(Kind.fern, b.kind);
    try std.testing.expectEqual(@as(i32, 220), bs.n);
    try std.testing.expectEqual(@as(u64, 4711), b.seed);
    try std.testing.expectEqual(Axis.x, bs.gAxis);
    try std.testing.expectApproxEqAbs(@as(f32, 0.18), bs.gFloor, 1e-6);
    try std.testing.expectEqual(@as(u8, 3), bs.nmix);
    try std.testing.expectEqual(Kind.conifer, bs.mix[1]);
    try std.testing.expect(bs.avoid.runway and bs.avoid.water and !bs.avoid.solid);
    try std.testing.expectEqual(@as(usize, 1), back.nscats);
}

test "A FOG GATE'S BOSS ROUND-TRIPS, and the default costs the file nothing" {
    var m = Map{};
    m.setName("Seals");
    var plain = defaults(.at);
    plain.kind = .foggate;
    _ = try m.add(plain);
    var named = defaults(.at);
    named.kind = .foggate;
    named.boss[0] = .ogre;
    _ = try m.add(named);
    var never = defaults(.at);
    never.kind = .foggate;
    never.nboss = 0;
    _ = try m.add(never);
    var pair = defaults(.at);
    pair.kind = .foggate;
    pair.boss[0] = .fungal_swordsman;
    pair.boss[1] = .fungal_magus;
    pair.nboss = 2;
    _ = try m.add(pair);

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(&m, fbs.writer());
    const text = fbs.getWritten();
    try std.testing.expectEqual(@as(usize, 0), std.mem.count(u8, text, "boss=bone_knight"));
    try std.testing.expect(std.mem.indexOf(u8, text, "boss=ogre") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "boss=-") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "boss=fungal_swordsman,fungal_magus") != null);

    var back = Map{};
    var ln: usize = 0;
    try parse(text, &back, &ln);
    try std.testing.expectEqual(@as(usize, 4), back.nops);
    try std.testing.expect(back.ops[0].sealsOn(.bone_knight));
    try std.testing.expect(back.ops[1].sealsOn(.ogre) and !back.ops[1].sealsOn(.bone_knight));
    try std.testing.expectEqual(@as(usize, 0), back.ops[2].seal().len);
    try std.testing.expect(back.ops[3].sealsOn(.fungal_swordsman) and back.ops[3].sealsOn(.fungal_magus));
    try std.testing.expectEqual(@as(usize, 2), back.ops[3].seal().len);
}

test "A MAP OLDER THAN THE EDGE GRID COMES UP LOOKING THE SAME" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    m.blank("Legacy");
    _ = m.paintSoil(0, 0, 30, .stone, 1, null);
    _ = m.paintSoil(-60, 40, 20, .moss, 1, null);

    var buf: [1 << 18]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "soiledge") == null);

    var line: usize = 0;
    try parse(fbs.getWritten(), back, &line);
    for (back.soil, back.soilEdge) |id, e| {
        const want = @as(Soil, @enumFromInt(id)).defaultEdge();
        try std.testing.expectEqual(want, @as(Edge, @enumFromInt(e)));
    }
    try std.testing.expectEqual(Edge.tiled, @as(Edge, @enumFromInt(back.soilEdge[back.soilIndex(0, 0).?])));
}

test "an edge is the STROKE's, so the same material carries two of them" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Two Edges");
    _ = m.paintSoil(-60, 0, 15, .stone, 1, .tiled);
    _ = m.paintSoil(60, 0, 15, .stone, 1, .jagged);
    const a = m.soilIndex(-60, 0).?;
    const b = m.soilIndex(60, 0).?;
    try std.testing.expectEqual(m.soil[a], m.soil[b]);
    try std.testing.expectEqual(Edge.tiled, @as(Edge, @enumFromInt(m.soilEdge[a])));
    try std.testing.expectEqual(Edge.jagged, @as(Edge, @enumFromInt(m.soilEdge[b])));

    _ = m.paintSoil(-60, 0, 15, .stone, 1, .scallop);
    try std.testing.expectEqual(Edge.scallop, @as(Edge, @enumFromInt(m.soilEdge[a])));

    _ = m.paintSoil(-60, 0, 15, .none, 1, null);
    try std.testing.expectEqual(Edge.natural, @as(Edge, @enumFromInt(m.soilEdge[a])));
}

test "the soil grid and foe records survive a round trip" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    m.blank("Round Trip");
    _ = m.paintSoil(0, 0, 30, .stone, 1, .jagged);
    _ = m.paintSoil(-60, 40, 20, .moss, 0.4, .scallop);
    m.soil[SOIL_CELLS - 1] = @intFromEnum(Soil.ash);
    m.foes[0] = .{ .kind = .ogre, .x = 3, .z = -50, .yaw = 90, .scale = 1.2, .seed = 0.4 };
    m.nfoes = 1;

    var buf: [1 << 18]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var line: usize = 0;
    try parse(fbs.getWritten(), back, &line);

    try std.testing.expectEqualSlices(u8, &m.soil, &back.soil);
    try std.testing.expectEqualSlices(u8, &m.soilCov, &back.soilCov);
    try std.testing.expectEqualSlices(u8, &m.soilEdge, &back.soilEdge);
    try std.testing.expectEqual(@as(usize, 1), back.nfoes);
    try std.testing.expectEqual(FoeKind.ogre, back.foes[0].kind);
    try std.testing.expectApproxEqAbs(@as(f32, 1.2), back.foes[0].scale, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.4), back.foes[0].seed, 1e-4);
}

test "COVERAGE: an untouched grid costs no record, and the four rules the brush is built on" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Floors");

    m.soil[10] = @intFromEnum(Soil.dirt);
    {
        var buf: [1 << 18]u8 = undefined;
        var fbs = std.io.fixedBufferStream(&buf);
        try write(m, fbs.writer());
        try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "soilcov:") == null);
    }

    _ = m.paintSoil(0, 0, 40, .stone, 1, null);
    {
        var buf: [1 << 18]u8 = undefined;
        var fbs = std.io.fixedBufferStream(&buf);
        try write(m, fbs.writer());
        try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "soilcov:") != null);
    }

    const mid = m.soilIndex(0, 0).?;
    try std.testing.expectEqual(COV_FULL, m.soilCov[mid]);

    _ = m.paintSoil(0, 0, 40, .stone, 0.4, null);
    try std.testing.expect(m.soilCov[mid] < 200);
    for (0..8) |_| _ = m.paintSoil(0, 0, 40, .stone, 0.4, null);
    try std.testing.expectApproxEqAbs(@as(f32, 0.4), covF(m.soilCov[mid]), 0.01);

    _ = m.paintSoil(0, 0, 40, .moss, 0.1, null);
    try std.testing.expectEqual(@intFromEnum(Soil.stone), m.soil[mid]);
    _ = m.paintSoil(0, 0, 40, .moss, 1, null);
    try std.testing.expectEqual(@intFromEnum(Soil.moss), m.soil[mid]);
    _ = m.paintSoil(0, 0, 40, .dirt, 1, null);
    try std.testing.expectEqual(@intFromEnum(Soil.dirt), m.soil[mid]);
    try std.testing.expectEqual(COV_FULL, m.soilCov[mid]);

    _ = m.paintSoil(0, 0, 40, .none, 1, null);
    try std.testing.expectEqual(@as(u8, 0), m.soil[mid]);
    try std.testing.expectEqual(COV_FULL, m.soilCov[mid]);

    _ = m.paintSoil(0, 0, 40, .dirt, 1, null);
    const rim = m.soilIndex(0, 38).?;
    try std.testing.expect(m.soilCov[rim] < m.soilCov[mid]);
}

test "THE LIQUID GRID ROUND-TRIPS, and a map of plain water writes no `liquid:` row at all" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    var buf: [1 << 20]u8 = undefined;

    m.blank("Tarn");
    try std.testing.expect(m.paintWater(0, 0, 40, true, .speckle, .water));
    {
        var fbs = std.io.fixedBufferStream(&buf);
        try write(m, fbs.writer());
        try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "liquid:") == null);
        var line: usize = 0;
        try parse(fbs.getWritten(), back, &line);
        try std.testing.expectEqual(Liquid.water, @as(Liquid, @enumFromInt(back.waterKind[gridIndex(back.half, WATER_N, 0, 0).?])));
    }

    m.blank("Four Pools");
    inline for (.{ .{ -60.0, -60.0, Liquid.water }, .{ 60.0, -60.0, Liquid.oil }, .{ -60.0, 60.0, Liquid.fungal }, .{ 60.0, 60.0, Liquid.lava } }) |p| {
        try std.testing.expect(m.paintWater(p[0], p[1], 25, true, .speckle, p[2]));
    }
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "liquid:") != null);
    var line: usize = 0;
    try parse(fbs.getWritten(), back, &line);
    try std.testing.expectEqualSlices(u8, &m.water, &back.water);
    try std.testing.expectEqualSlices(u8, &m.waterEdge, &back.waterEdge);
    try std.testing.expectEqualSlices(u8, &m.waterKind, &back.waterKind);
    inline for (.{ .{ -60.0, -60.0, Liquid.water }, .{ 60.0, -60.0, Liquid.oil }, .{ -60.0, 60.0, Liquid.fungal }, .{ 60.0, 60.0, Liquid.lava } }) |p| {
        const i = gridIndex(back.half, WATER_N, p[0], p[1]).?;
        try std.testing.expectEqual(@as(u8, 1), back.water[i]);
        try std.testing.expectEqual(@as(u8, @intFromEnum(p[2])), back.waterKind[i]);
    }
    try std.testing.expect(m.paintWater(60, 60, 25, false, null, .water));
    const lav = gridIndex(m.half, WATER_N, 60, 60).?;
    try std.testing.expectEqual(@as(u8, 0), m.water[lav]);
    try std.testing.expectEqual(@as(u8, @intFromEnum(Liquid.water)), m.waterKind[lav]);
}

test "the height field round-trips, and a FLAT map writes no height record at all" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    m.blank("Hills");

    {
        var buf: [1 << 18]u8 = undefined;
        var fbs = std.io.fixedBufferStream(&buf);
        try write(m, fbs.writer());
        try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "hgt:") == null);
        var line: usize = 0;
        try parse(fbs.getWritten(), back, &line);
        try std.testing.expect(!back.anyHeight());
        try std.testing.expectApproxEqAbs(@as(f32, 0), back.heightAt(0, 0), 1e-6);
        try std.testing.expectApproxEqAbs(@as(f32, 0), back.heightAt(-190, 77), 1e-6);
    }

    var span: [4]usize = undefined;
    try std.testing.expect(m.sculpt(-40, 20, 30, .raise, 9.0, &span));
    try std.testing.expect(m.sculpt(30, -10, 18, .lower, 4.0, &span));
    m.height[HEIGHT_CELLS - 1] = heightByte(2.5);
    try std.testing.expect(m.anyHeight());

    var buf: [1 << 21]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var line: usize = 0;
    try parse(fbs.getWritten(), back, &line);
    try std.testing.expectEqualSlices(Hgt, &m.height, &back.height);
    try std.testing.expect(back.heightAt(-40, 20) > 8.0);
    try std.testing.expect(back.heightAt(30, -10) < -3.0);
    try std.testing.expectApproxEqAbs(@as(f32, 0), back.heightAt(0, 200), 1e-6);
}

test "marked rows are removed together in original index space and keep scatter handles" {
    const m = try testMap(std.testing.allocator, TEST_HEAD ++
        \\disc: pillar 1 0 0 1 1 1 1 avoid=clear
        \\at: pillar 2 0 0 1
        \\disc: pillar 3 0 0 1 1 1 1 avoid=solid
        \\at: pillar 4 0 0 1
    );
    defer std.testing.allocator.destroy(m);
    try std.testing.expectEqual(@as(usize, 2), m.removeMarked(&.{ 3, 0, 3, MAX_OPS }));
    try std.testing.expectEqual(@as(usize, 2), m.nops);
    try std.testing.expectEqual(@as(f32, 2), m.ops[0].x);
    try std.testing.expectEqual(@as(f32, 3), m.ops[1].x);
    try std.testing.expectEqual(@as(usize, 1), m.nscats);
    try std.testing.expect(m.scatAt(1).avoid.solid);
}

test "removeInDisc takes the whole disc in one pass, keeps the rest in order, and compacts the scatters once" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Disc");
    for (0..8) |i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / 8.0;
        for ([_]f32{ 10, 40 }) |r| {
            var o = defaults(.at);
            o.kind = .pillar;
            o.x = @cos(a) * r;
            o.z = @sin(a) * r;
            _ = try m.add(o);
        }
        var s = defaults(.disc);
        s.kind = .pillar;
        s.x = @cos(a) * 40;
        s.z = @sin(a) * 40;
        s.r1 = 3;
        const at = try m.add(s);
        _ = try m.scatMut(at);
    }
    const before = m.nops;
    const scats0 = m.nscats;
    try std.testing.expectEqual(@as(usize, 8), scats0);

    try std.testing.expectEqual(@as(usize, 0), m.removeInDisc(0, 0, 4));
    try std.testing.expectEqual(before, m.nops);

    try std.testing.expectEqual(@as(usize, 8), m.removeInDisc(0, 0, 15));
    try std.testing.expectEqual(before - 8, m.nops);
    try std.testing.expectEqual(scats0, m.nscats);
    for (m.ops[0..m.nops]) |o| try std.testing.expect(o.x * o.x + o.z * o.z > 15 * 15);
    var seen: usize = 0;
    for (m.ops[0..m.nops]) |o| {
        if (o.scat == 0) continue;
        seen += 1;
        try std.testing.expectEqual(seen, @as(usize, o.scat));
    }
    try std.testing.expectEqual(m.nscats, seen);
    std.debug.print("\n  removeInDisc: {d} ops -> {d}, {d} scatter records held\n", .{ before, m.nops, m.nscats });
}

test "sculpt: the brush tapers, respects its radius, and cannot leave the encoding's range" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Sculpt");
    var span: [4]usize = undefined;

    _ = m.sculpt(0, 0, 20, .raise, 6.0, &span);
    const mid = m.heightAt(0, 0);
    const edge = m.heightAt(17, 0);
    try std.testing.expect(mid > 5.5);
    try std.testing.expect(edge > 0.0 and edge < mid * 0.6);
    try std.testing.expectApproxEqAbs(@as(f32, 0), m.heightAt(40, 0), 1e-6);

    _ = m.sculpt(60, 0, 3, .raise, 8.0, &span);
    const spike = m.heightAt(60, 0);
    _ = m.sculpt(60, 0, 7, .smooth, 1.0, &span);
    try std.testing.expect(m.heightAt(60, 0) < spike - 0.5);
    const plateau = m.heightAt(0, 0);
    _ = m.sculpt(0, 0, 20, .smooth, 1.0, &span);
    try std.testing.expectApproxEqAbs(plateau, m.heightAt(0, 0), HEIGHT_STEP);

    var f: usize = 0;
    while (f < 6) : (f += 1) _ = m.sculpt(0, 0, 20, .flatten, 1.0, &span);
    try std.testing.expectApproxEqAbs(m.heightAt(0, 0), m.heightAt(10, 0), 0.3);

    var k: usize = 0;
    while (k < 8) : (k += 1) _ = m.flattenTo(40, 40, 10, -1.25, 1.0, &span);
    try std.testing.expectApproxEqAbs(@as(f32, -1.25), m.heightAt(40, 40), 1e-4);

    var i: usize = 0;
    while (i < 40) : (i += 1) _ = m.sculpt(0, 0, 20, .lower, 12.0, &span);
    try std.testing.expect(m.heightAt(0, 0) >= HEIGHT_MIN - 1e-4);
    i = 0;
    while (i < 80) : (i += 1) _ = m.sculpt(0, 0, 20, .raise, 12.0, &span);
    try std.testing.expect(m.heightAt(0, 0) <= HEIGHT_MAX + 1e-4);

    var out: [4]usize = undefined;
    try std.testing.expect(!m.sculpt(9000, 9000, 5, .raise, 4, &out));
    try std.testing.expect(out[0] > out[2] and out[1] > out[3]);
}

test "levelRegion takes the whole disc to the datum in ONE pass, and leaves the land outside it alone" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Reset");
    var span: [4]usize = undefined;
    _ = m.sculpt(0, 0, 60, .raise, 9.0, &span);
    const outside = m.heightAt(48, 0);
    try std.testing.expect(m.heightAt(0, 0) > 8.0);

    try std.testing.expect(m.levelRegion(0, 0, 20, 0, &span));
    for ([_][2]f32{ .{ 0, 0 }, .{ 14, 0 }, .{ 0, -14 }, .{ 11, 11 } }) |p| {
        try std.testing.expectApproxEqAbs(@as(f32, 0), m.heightAt(p[0], p[1]), 1e-4);
    }
    try std.testing.expectApproxEqAbs(outside, m.heightAt(48, 0), 1e-6);
    try std.testing.expect(!m.levelRegion(0, 0, 20, 0, &span));

    try std.testing.expect(!m.levelRegion(9000, 9000, 5, 0, &span));
    try std.testing.expect(span[0] > span[2] and span[1] > span[3]);
}

test "the height sampler is bilinear, edge-clamped, and its gradient points UPHILL" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.blank("Ramp");
    const mid: usize = HEIGHT_N / 2;
    for (0..HEIGHT_N) |iz| {
        for (0..HEIGHT_N) |ix| {
            const rise = (@as(f32, @floatFromInt(ix)) - @as(f32, @floatFromInt(mid))) * 0.25;
            m.height[iz * HEIGHT_N + ix] = heightByte(rise);
        }
    }
    const step = m.heightStep();
    const x0 = -m.half + @as(f32, @floatFromInt(mid + 10)) * step;
    try std.testing.expectApproxEqAbs(@as(f32, 2.5), m.heightAt(x0, 0), 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 2.625), m.heightAt(x0 + step * 0.5, 0), 1e-3);
    try std.testing.expectApproxEqAbs(m.heightAt(-m.half, 0), m.heightAt(-m.half - 60, 0), 1e-4);
    try std.testing.expectApproxEqAbs(m.heightAt(m.half, 0), m.heightAt(m.half + 60, 0), 1e-4);

    const g = m.gradAt(0, 0);
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), g[0], 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 0), g[1], 1e-4);
}

test "blank() produces a map its own loader accepts" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    m.blank("Fresh");
    var buf: [1 << 16]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var line: usize = 0;
    try parse(fbs.getWritten(), back, &line);
    try std.testing.expect(back.zoneAt(0, 0) != null);
    try std.testing.expect(back.zoneAt(0, 0).?.nmix > 0);
}

test "pathFor slugifies, and cannot escape the worlds directory" {
    var buf: [PATH_CAP]u8 = undefined;
    try std.testing.expectEqualStrings("worlds/the_fallen_plain.world", pathFor(&buf, "The Fallen Plain"));
    try std.testing.expectEqualStrings("worlds/etc_passwd.world", pathFor(&buf, "../../etc/passwd"));
    try std.testing.expectEqualStrings("worlds/a_b.world", pathFor(&buf, "  a   b  "));
    try std.testing.expectEqualStrings("worlds/untitled.world", pathFor(&buf, "///"));
}

test "a bad key or a missing field is a load error, never a default" {
    var m = Map{};
    var ln: usize = 0;
    try std.testing.expectError(ParseError.UnknownKey, parse(
        "version: 1\nbelt: fern -1 -1 1 1 10 0.8 1.2 wobble=3\n",
        &m,
        &ln,
    ));
    try std.testing.expectError(ParseError.MissingField, parse("version: 1\nbelt: fern -1 -1 1 1\n", &m, &ln));
    try std.testing.expectError(ParseError.UnknownKey, parse(TEST_HEAD ++ "at: pillar 0 0 0 1 mix=fern\n", &m, &ln));
    try std.testing.expectError(ParseError.UnknownKey, parse(TEST_HEAD ++ "at: pillar 0 0 0 1 avoid=solid\n", &m, &ln));
    try std.testing.expectError(ParseError.UnknownRecord, parse("version: 1\nsplat: 1 2 3\n", &m, &ln));
    try std.testing.expectError(ParseError.BadVersion, parse("version: 99\n", &m, &ln));
    for ([_][]const u8{
        "version: 1 extra\n",
        "version: 1\nhalf: 40 extra\n",
        "version: 1\nrunway: 0 0 4 4 extra\n",
        "version: 1\nstart: 0 0 90 under=1 bogus=1\n",
        "version: 1\nclear: 0 0 2 extra\n",
    }) |doc| try std.testing.expectError(ParseError.ExtraField, parse(doc, &m, &ln));
}

test "A VERSION 1 HEIGHT ROW IS ONE BYTE ABOUT 64 AND IS WIDENED ON THE WAY IN — the shipped map's 88 is still 6.00 m, and a 2 writes the full range back" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var ln: usize = 0;
    var text: [96]u8 = undefined;
    const v1 = try std.fmt.bufPrint(&text, "version: 1\nhgt: 88x{d} 40x{d}\n", .{ HEIGHT_CELLS / 2, HEIGHT_CELLS - HEIGHT_CELLS / 2 });
    try parse(v1, m, &ln);
    try std.testing.expectEqual(@as(Hgt, HEIGHT_ZERO + 24), m.height[0]);
    try std.testing.expectApproxEqAbs(@as(f32, 6.0), heightOf(m.height[0]), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, -6.0), heightOf(m.height[HEIGHT_CELLS - 1]), 1e-6);

    m.height[0] = heightByte(-600.0);
    m.height[1] = heightByte(2000.0);
    var buf: [4 * 1024 * 1024]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var vline: [24]u8 = undefined;
    try std.testing.expect(std.mem.startsWith(u8, fbs.getWritten(), try std.fmt.bufPrint(&vline, "version: {d}\n", .{VERSION})));
    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    try parse(fbs.getWritten(), back, &ln);
    try std.testing.expectEqualSlices(Hgt, &m.height, &back.height);
    try std.testing.expectApproxEqAbs(@as(f32, -600.0), heightOf(back.height[0]), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 2000.0), heightOf(back.height[1]), 1e-6);

    try std.testing.expectError(ParseError.BadKind, parse("version: 1\nhgt: 300x1\n", m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse("version: 2\nhgt: 70000x1\n", m, &ln));
    try std.testing.expectError(ParseError.BadVersion, parse("hgt: 64x1\nversion: 2\n", m, &ln));
    std.debug.print("\n  heights: {d} bits at {d:.2} m, {d:.2}..{d:.2} m (was -16.00..47.75)\n", .{ @bitSizeOf(Hgt), HEIGHT_STEP, HEIGHT_MIN, HEIGHT_MAX });
}

test "ONE FOE LIMIT, AND A MAP MAY SPEND ALL OF IT ON ONE KIND" {
    var m = Map{};
    var ln: usize = 0;
    const head = "version: 1\n";

    var rows: [40 * MAX_FOES]u8 = undefined;
    var at: usize = 0;
    for (0..MAX_FOES) |i| at += (try std.fmt.bufPrint(rows[at..], "foe: shroom {d} 0 0 1 0.5\n", .{i % 90})).len;
    var doc: [40 * MAX_FOES + 64]u8 = undefined;
    try parse(try std.fmt.bufPrint(&doc, "{s}{s}", .{ head, rows[0..at] }), &m, &ln);
    try std.testing.expectEqual(MAX_FOES, m.nfoes);

    try std.testing.expect(MAX_PER_KIND >= MAX_FOES);

    var over = Map{};
    try std.testing.expectError(ParseError.TooManyFoes, parse(
        try std.fmt.bufPrint(&doc, "{s}{s}foe: shroom 1 0 0 1 0.5\n", .{ head, rows[0..at] }),
        &over,
        &ln,
    ));
}

test "a value that only LOOKS parseable is a load error too" {
    var m = Map{};
    var ln: usize = 0;
    const head = "version: 1\n";
    try std.testing.expectError(ParseError.BadNumber, parse(head ++ "belt: fern -1 -1 1 1 10 0.8 1.2 field=ture\n", &m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse(head ++ "belt: fern -1 -1 1 1 10 0.8 1.2 field=yes\n", &m, &ln));
    try parse(head ++ "belt: fern -1 -1 1 1 10 0.8 1.2 field=0\n", &m, &ln);
    try std.testing.expect(!m.scatAt(0).field);
    try parse(head ++ "belt: fern -1 -1 1 1 10 0.8 1.2 field=1\n", &m, &ln);
    try std.testing.expect(m.scatAt(0).field);
    try std.testing.expectError(ParseError.BadNumber, parse(head ++ "at: pillar nan 0 0 1\n", &m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse(head ++ "foe: toad 0 0 0 1 inf\n", &m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse("version: 1\nhalf: inf\n" ++ head[11..], &m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse("version: 1\nhalf: 0\n" ++ head[11..], &m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse("version: 1\nhalf: 99999\n" ++ head[11..], &m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse("version: 1\nhalf: 513\n" ++ head[11..], &m, &ln));
    try parse("version: 1\nhalf: 512\n" ++ head[11..], &m, &ln);
    try std.testing.expectApproxEqAbs(MAX_DECLARED_HALF, m.half, 1e-4);
    try parse("version: 1\nhalf: 500\n" ++ head[11..], &m, &ln);
    try std.testing.expectApproxEqAbs(DEFAULT_HALF, m.half, 1e-4);
    try std.testing.expect(DEFAULT_HALF <= MAX_DECLARED_HALF);
    try std.testing.expectError(ParseError.BadNumber, parse(head ++ "foe: toad 0 0 0 1 1e20\n", &m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse(head ++ "foe: toad 0 0 0 1 -0.5\n", &m, &ln));
    try std.testing.expectError(ParseError.BadNumber, parse(head ++ "foe: toad 0 0 0 1 1.5\n", &m, &ln));
    try parse(head ++ "foe: toad 0 0 0 1 0\nfoe: ogre 1 1 0 1 1\n", &m, &ln);
    try std.testing.expectEqual(@as(usize, 2), m.nfoes);
}

test "each op gets its own stream, so editing one cannot re-roll another" {
    var a = defaults(.belt);
    a.seed = 100;
    var b = defaults(.belt);
    b.seed = 200;
    var ra = a.stream();
    var rb = b.stream();
    const a0 = ra.float();
    _ = rb.float();
    var ra2 = a.stream();
    try std.testing.expectEqual(a0, ra2.float());
}

test "zones resolve first-match-wins with the last as fallback" {
    var m = Map{};
    m.nzones = 2;
    m.zones[0] = .{ .x = -200, .z = -200, .x1 = -52, .z1 = 200, .density = 0.98 };
    m.zones[1] = .{ .x = -200, .z = -200, .x1 = 200, .z1 = 200, .density = 0.80 };
    try std.testing.expectApproxEqAbs(@as(f32, 0.98), m.zoneAt(-100, 0).?.density, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.80), m.zoneAt(0, 0).?.density, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.80), m.zoneAt(9999, 9999).?.density, 1e-6);
}

test "reorder preserves every other op's position" {
    var m = Map{};
    for (0..5) |i| {
        var o = defaults(.at);
        o.gold = @intCast(i);
        _ = try m.add(o);
    }
    m.reorder(0, 3);
    const want = [_]u32{ 1, 2, 3, 0, 4 };
    for (want, 0..) |v, i| try std.testing.expectEqual(v, m.ops[i].gold);
    m.reorder(3, 0);
    for (0..5) |i| try std.testing.expectEqual(@as(u32, @intCast(i)), m.ops[i].gold);
}

test "A SPAWN'S SCALE IS VALIDATED ON LOAD, because zero is a NaN rig and not a small skeleton" {
    const head = "version: 1\nhalf: 100.0\n";
    var m: Map = .{};
    var line: usize = 0;
    try parse(head ++ "foe: toad 0 0 0 1.0 0.5\n", &m, &line);
    try std.testing.expectEqual(@as(usize, 1), m.nfoes);
    inline for (.{ "0", "0.0", "-1.0", "99.0" }) |bad| {
        try std.testing.expectError(
            ParseError.BadNumber,
            parse(head ++ "foe: toad 0 0 0 " ++ bad ++ " 0.5\n", &m, &line),
        );
    }
}

test "THE OP CAP IS MEMORY — the editor's undo ring is whole-Map copies" {
    const one = @sizeOf(Map);
    const ring = one * 24;
    std.debug.print("\n  ops: {d} cap, {d} B an Op, {d:.1} MB a Map, {d:.1} MB for a 24-deep undo ring\n", .{ MAX_OPS, @sizeOf(Op), @as(f64, @floatFromInt(one)) / 1048576.0, @as(f64, @floatFromInt(ring)) / 1048576.0 });
    try std.testing.expect(ring < 200 * 1024 * 1024);
}

test "A UNIT'S IDLE AI AND ITS ROUTE SURVIVE A ROUND TRIP — and a map that never mentions them is untouched" {
    const head = "version: 1\n";
    var m: Map = undefined;
    var ln: usize = 0;
    try parse(head ++ "foe: toad 3.00 -4.00 90.0 1.00 0.50\n", &m, &ln);
    try std.testing.expectEqual(FoeAi.hold, m.foes[0].ai);
    try std.testing.expectEqual(@as(u8, 0), m.foes[0].nwp);

    var buf: [4096]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(&m, fbs.writer());
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "foe: toad 3.00 -4.00 90.0 1.00 0.50\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "ai=") == null);
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "wp=") == null);

    ln = 0;
    try parse(head ++ "foe: ogre 1.00 2.00 0.0 1.00 0.25 ai=patrol wp=8.00,-3.00 wp=12.00,5.00\n", &m, &ln);
    try std.testing.expectEqual(FoeAi.patrol, m.foes[0].ai);
    try std.testing.expectEqual(@as(u8, 2), m.foes[0].nwp);
    try std.testing.expectApproxEqAbs(@as(f32, 12), m.foes[0].wp[1].x, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 5), m.foes[0].wp[1].z, 1e-4);
    try std.testing.expectEqual(@as(usize, 2), m.foes[0].route().len);

    fbs.reset();
    try write(&m, fbs.writer());
    const out = fbs.getWritten();
    try std.testing.expect(std.mem.indexOf(u8, out, "ai=patrol") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "wp=8.00,-3.00") != null);
    var back: Map = undefined;
    var bl: usize = 0;
    try parse(out, &back, &bl);
    try std.testing.expectEqual(m.foes[0].ai, back.foes[0].ai);
    try std.testing.expectEqual(m.foes[0].nwp, back.foes[0].nwp);

    ln = 0;
    try std.testing.expectError(ParseError.BadKind, parse(head ++ "foe: toad 0 0 0 1 0 ai=chase\n", &m, &ln));
    ln = 0;
    try std.testing.expectError(ParseError.UnknownKey, parse(head ++ "foe: toad 0 0 0 1 0 nonsense=1\n", &m, &ln));
    ln = 0;
    var many: [512]u8 = undefined;
    var at: usize = 0;
    at += (try std.fmt.bufPrint(many[at..], "{s}foe: toad 0 0 0 1 0", .{head})).len;
    for (0..MAX_WP + 1) |_| at += (try std.fmt.bufPrint(many[at..], " wp=1,1", .{})).len;
    at += (try std.fmt.bufPrint(many[at..], "\n", .{})).len;
    try std.testing.expectError(ParseError.TooManyWaypoints, parse(many[0..at], &m, &ln));
}

test "A SPAWN CARRIES ITS ROUTE WHEN IT MOVES — the legs are world-space, so a copy is not a body patrolling its old post" {
    var f = Foe{ .kind = .ogre, .x = 10, .z = -4, .ai = .patrol, .nwp = 2 };
    f.wp[0] = .{ .x = 14, .z = -4 };
    f.wp[1] = .{ .x = 14, .z = 6 };

    f.translate(-3, 7);
    try std.testing.expectApproxEqAbs(@as(f32, 7), f.x, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 3), f.z, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 11), f.wp[0].x, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 3), f.wp[0].z, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 11), f.wp[1].x, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 13), f.wp[1].z, 1e-5);
    for (f.route()) |q| try std.testing.expect(q.x - f.x == 4);

    try std.testing.expectApproxEqAbs(@as(f32, 0), f.wp[2].x, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0), f.wp[2].z, 1e-6);
}

test "A ROOM IS A POLYGON — inside, outside, and the shared corner a ray must cross exactly once" {
    var a = Arena{};
    a.setName("hall");
    const pts = [_][2]f32{ .{ -10, -10 }, .{ 10, -10 }, .{ 10, 0 }, .{ 0, 0 }, .{ 0, 10 }, .{ -10, 10 } };
    for (pts, 0..) |p, i| {
        a.vx[i] = p[0];
        a.vz[i] = p[1];
    }
    a.n = pts.len;

    try std.testing.expect(a.contains(-5, 0));
    try std.testing.expect(a.contains(5, -5));
    try std.testing.expect(a.contains(-5, 5));
    try std.testing.expect(!a.contains(5, 5));
    try std.testing.expect(!a.contains(-11, 0));
    try std.testing.expect(!a.contains(0, 11));
    for ([_]f32{ -10, 0, 10 }) |z| {
        try std.testing.expect(!a.contains(-40, z));
        try std.testing.expect(!a.contains(40, z));
    }
    var thin = Arena{ .n = 2 };
    try std.testing.expect(!thin.contains(0, 0));
    try std.testing.expectApproxEqAbs(@as(f32, 7.0), thin.hold(mathx.ground(7, 7), 1).x, 1e-4);
}

test "AND THE WALL STANDS A BODY BACK INSIDE IT — the blink's answer, since there is no segment to refuse" {
    var a = Arena{ .n = 4 };
    const pts = [_][2]f32{ .{ -20, -20 }, .{ 20, -20 }, .{ 20, 20 }, .{ -20, 20 } };
    for (pts, 0..) |p, i| {
        a.vx[i] = p[0];
        a.vz[i] = p[1];
    }
    const R: f32 = 0.6;
    const mid = mathx.ground(3, -4);
    try std.testing.expectApproxEqAbs(mid.x, a.hold(mid, R).x, 1e-5);
    try std.testing.expectApproxEqAbs(mid.z, a.hold(mid, R).z, 1e-5);

    const gone = a.hold(mathx.ground(33, 4), R);
    try std.testing.expect(a.contains(gone.x, gone.z));
    try std.testing.expectApproxEqAbs(@as(f32, 20.0 - R), gone.x, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 4.0), gone.z, 1e-4);

    const lean = a.hold(mathx.ground(-19.9, 0), R);
    try std.testing.expectApproxEqAbs(@as(f32, -20.0 + R), lean.x, 1e-4);

    const corner = a.hold(mathx.ground(26, 26), R);
    try std.testing.expect(a.contains(corner.x, corner.z));
    const onLine = a.hold(mathx.ground(20, 0), R);
    try std.testing.expect(a.contains(onLine.x, onLine.z));
    std.debug.print("\n  arena hold: out at x33 -> {d:.2}, on the line -> {d:.2}, corner -> ({d:.2}, {d:.2})\n", .{ gone.x, onLine.x, corner.x, corner.z });
}

test "THE WRITER NEVER EMITS A LINE THE LOADER REFUSES — an unpicked conversation, an empty banner, a folk that is gone, a synthesized default" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 0.00 0.00 0.0 1.00 0.00
        \\trig: wired
        \\  when: always
        \\  do: preserve
    );
    defer alloc.destroy(m);
    const t = &m.trigs[0];
    t.conds[1] = .{ .kind = .talked };
    t.conds[2] = .{ .kind = .near, .slot = 7, .r = 3 };
    t.nconds = 3;
    t.acts[1] = .{ .kind = .dialog };
    t.acts[2] = .{ .kind = .text };
    t.acts[3] = .{ .kind = .dialog, .ref = try m.addText("merchant_default") };
    t.acts[4] = .{ .kind = .text, .line = try m.addText("   ") };
    t.nacts = 5;

    var buf: [16384]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    const back = try alloc.create(Map);
    defer alloc.destroy(back);
    var ln: usize = 0;
    parse(fbs.getWritten(), back, &ln) catch |e| {
        std.debug.print("\n  the written map refused its own load at line {d}: {s}\n{s}\n", .{ ln, @errorName(e), fbs.getWritten() });
        return e;
    };
    const bt = &back.trigs[0];
    try std.testing.expectEqual(CondKind.never, bt.conds[1].kind);
    try std.testing.expectEqual(CondKind.never, bt.conds[2].kind);
    try std.testing.expectEqual(@as(usize, 2), @as(usize, bt.nacts));
    try std.testing.expectEqualStrings("merchant_default", back.dialogs[bt.acts[1].slot].label());
}

test "A NODE'S `then:` SURVIVES ITS ASKS — it is where the talk goes when every one is gated off" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\flags: sworn
        \\dlg: gate
        \\  node: root
        \\  say: Well?
        \\  ask: I swear it. -> after
        \\  need: flag sworn=1
        \\  then: after
        \\  node: after
        \\  say: Then go.
        \\  then: end
    );
    defer alloc.destroy(m);
    var buf: [4096]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    const back = try alloc.create(Map);
    defer alloc.destroy(back);
    var ln: usize = 0;
    try parse(fbs.getWritten(), back, &ln);
    const d = back.dialogs[back.findDialog("gate").?];
    const root = back.nodes[d.node0];
    try std.testing.expect(root.nchoices == 1);
    try std.testing.expect(root.next != NO_NODE);
    try std.testing.expectEqualStrings("after", idText(&back.nodes[root.next].id));
}

test "AN ARENA ROUND-TRIPS WITH ITS SEAL, and a room with under three corners is a LOAD ERROR" {
    var m = Map{};
    m.setName("Rooms");
    var a = Arena{ .n = 4, .nboss = 2 };
    a.setName("mycelian_hall");
    a.boss[0] = .fungal_swordsman;
    a.boss[1] = .fungal_magus;
    const pts = [_][2]f32{ .{ -26, -14 }, .{ 26, -14 }, .{ 30, 12 }, .{ -30, 12 } };
    for (pts, 0..) |p, i| {
        a.vx[i] = p[0];
        a.vz[i] = p[1];
    }
    m.arenas[0] = a;
    var open = Arena{ .n = 3, .nboss = 0 };
    open.setName("yard");
    open.vx = [_]f32{0} ** MAX_ARENA_VERTS;
    open.vz = [_]f32{0} ** MAX_ARENA_VERTS;
    open.vx[1] = 8;
    open.vz[2] = 8;
    m.arenas[1] = open;
    m.narenas = 2;

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(&m, fbs.writer());
    const text = fbs.getWritten();
    try std.testing.expect(std.mem.indexOf(u8, text, "arena: mycelian_hall boss=fungal_swordsman,fungal_magus") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "arena: yard boss=-") != null);

    var back = Map{};
    var ln: usize = 0;
    try parse(text, &back, &ln);
    try std.testing.expectEqual(@as(usize, 2), back.narenas);
    try std.testing.expectEqualStrings("mycelian_hall", back.arenas[0].label());
    try std.testing.expectEqual(@as(usize, 4), back.arenas[0].verts());
    try std.testing.expectEqual(@as(usize, 2), back.arenas[0].seal().len);
    try std.testing.expectEqual(@as(usize, 0), back.arenas[1].seal().len);
    for (pts, 0..) |p, i| {
        try std.testing.expectApproxEqAbs(p[0], back.arenas[0].vx[i], 1e-3);
        try std.testing.expectApproxEqAbs(p[1], back.arenas[0].vz[i], 1e-3);
    }
    try std.testing.expectEqual(@as(?usize, 0), back.arenaIndexAt(0, 0));
    try std.testing.expectEqual(@as(?usize, null), back.arenaIndexAt(0, 200));

    var bad = Map{};
    ln = 0;
    try std.testing.expectError(ParseError.ShortArena, parse("version: 1\narena: thin boss=- 0 0 1 1\n", &bad, &ln));
    ln = 0;
    try std.testing.expectError(ParseError.MissingField, parse("version: 1\narena: odd boss=- 0 0 1 1 2\n", &bad, &ln));
}

test "EVERY SHIPPED ROOM AND THE GATE STANDING IN IT SEAL ON THE SAME NAMES" {
    var dir = std.fs.cwd().openDir(DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var rooms: usize = 0;
    var paired: usize = 0;
    var it = dir.iterate();
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, EXT)) continue;
        var path: [PATH_CAP]u8 = undefined;
        const p = try std.fmt.bufPrint(&path, DIR ++ "/{s}", .{ent.name});
        var ln: usize = 0;
        load(p, m, &ln) catch continue;
        for (m.arenas[0..m.narenas]) |*a| {
            rooms += 1;
            for (m.ops[0..m.nops]) |*o| {
                if (!props.info(o.kind).ward) continue;
                if (!a.onWall(o.x, o.z)) continue;
                paired += 1;
                try std.testing.expectEqualSlices(FoeKind, a.seal(), o.seal());
            }
        }
    }
    std.debug.print("\n  shipped rooms: {d}, each with a gate on its wall: {d}\n", .{ rooms, paired });
    try std.testing.expect(rooms > 0 and paired == rooms);
}

test "AND EVERY SHIPPED ROOM IS A ROOM — an outline that does not cross itself, with its own bosses inside it" {
    var dir = std.fs.cwd().openDir(DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var checked: usize = 0;
    var it = dir.iterate();
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, EXT)) continue;
        var path: [PATH_CAP]u8 = undefined;
        const p = try std.fmt.bufPrint(&path, DIR ++ "/{s}", .{ent.name});
        var ln: usize = 0;
        load(p, m, &ln) catch continue;
        for (m.arenas[0..m.narenas]) |*a| {
            try std.testing.expect(a.simple());
            for (a.seal()) |k| {
                var placed: usize = 0;
                var held: usize = 0;
                for (m.foes[0..m.nfoes]) |f| {
                    if (f.kind != k) continue;
                    placed += 1;
                    if (a.contains(f.x, f.z)) held += 1;
                }
                if (placed > 0) try std.testing.expect(held > 0);
                checked += 1;
            }
            std.debug.print("\n  {s}: {s} — {d} corners, {d:.0} m to its nearest wall, middle ({d:.0}, {d:.0})", .{
                ent.name, a.label(), a.verts(), a.nearestWall(a.middle()).d, a.middle().x, a.middle().z,
            });
        }
    }
    std.debug.print("\n", .{});
    try std.testing.expect(checked > 0);
}

test "A FIGURE-OF-EIGHT IS NOT A ROOM, and adjacent corners touching is not a crossing" {
    var ok = Arena{ .n = 4 };
    const sq = [_][2]f32{ .{ -10, -10 }, .{ 10, -10 }, .{ 10, 10 }, .{ -10, 10 } };
    for (sq, 0..) |p, i| {
        ok.vx[i] = p[0];
        ok.vz[i] = p[1];
    }
    try std.testing.expect(ok.simple());

    var bow = Arena{ .n = 4 };
    const tie = [_][2]f32{ .{ -10, -10 }, .{ 10, -10 }, .{ -10, 10 }, .{ 10, 10 } };
    for (tie, 0..) |p, i| {
        bow.vx[i] = p[0];
        bow.vz[i] = p[1];
    }
    try std.testing.expect(!bow.simple());
    try std.testing.expect(!bow.contains(0, 0));
}

test "WHAT A ROOM COSTS A FRAME — the per-body wall test, counted rather than guessed" {
    var dir = std.fs.cwd().openDir(DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var ln: usize = 0;
    try loadForTest(START_MAP, m, &ln);
    if (m.narenas == 0) return error.SkipZigTest;
    const a = &m.arenas[0];
    const n = a.verts();
    const perOutside = m.narenas * n;
    const perInside = perOutside + n + n;
    std.debug.print("\n  room cost: {d} rooms x {d} walls — a body outside pays {d} crossings a call, one inside {d} + {d} projections; {d} bodies in it x2 calls = {d}\n", .{
        m.narenas, n, perOutside, perOutside + n, n, 6, 2 * 6 * perInside,
    });
    try std.testing.expect(2 * 6 * perInside < 1000);
}

test "A MAP SAYS WHERE THE PLAYER STARTS, and one that does not says the old hard-coded spot" {
    var m = Map{};
    m.setName("Spawn");
    m.start = .{ .x = -195.5, .z = -137.25, .yaw = 65, .under = true };
    var buf: [4096]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(&m, fbs.writer());
    const text = fbs.getWritten();
    try std.testing.expect(std.mem.indexOf(u8, text, "start: -195.50 -137.25 65.0 under=1\n") != null);

    var back = Map{};
    var ln: usize = 0;
    try parse(text, &back, &ln);
    try std.testing.expectApproxEqAbs(@as(f32, -195.5), back.start.x, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, -137.25), back.start.z, 1e-3);
    try std.testing.expectApproxEqAbs(mathx.radians(65.0), back.start.facing(), 1e-4);
    try std.testing.expect(back.start.under);

    var old = Map{};
    ln = 0;
    try parse("version: 1\nname: Old\n", &old, &ln);
    try std.testing.expectApproxEqAbs(@as(f32, 0), old.start.x, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 4), old.start.z, 1e-6);
    try std.testing.expectApproxEqAbs(std.math.pi, old.start.facing(), 1e-5);
}

test "AND EVERY SHIPPED MAP STARTS HIM SOMEWHERE INSIDE ITSELF" {
    var dir = std.fs.cwd().openDir(DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var n: usize = 0;
    var it = dir.iterate();
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, EXT)) continue;
        var path: [PATH_CAP]u8 = undefined;
        const p = try std.fmt.bufPrint(&path, DIR ++ "/{s}", .{ent.name});
        var ln: usize = 0;
        load(p, m, &ln) catch continue;
        try std.testing.expect(@abs(m.start.x) <= m.half and @abs(m.start.z) <= m.half);
        n += 1;
    }
    try std.testing.expect(n > 0);
}

test "WHAT THE ROOMS PANEL COSTS A FRAME — the op walk that finds a room's gate, timed" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    var ln: usize = 0;
    try loadForTest(START_MAP, m, &ln);
    if (m.narenas == 0) return error.SkipZigTest;
    const a = &m.arenas[0];
    var timer = try std.time.Timer.start();
    var hits: usize = 0;
    const ROUNDS = 240;
    for (0..ROUNDS) |_| {
        for (m.ops[0..m.nops]) |*o| {
            if (!props.info(o.kind).ward) continue;
            if (a.onWall(o.x, o.z)) hits += 1;
        }
    }
    const us = @as(f64, @floatFromInt(timer.read())) / 1000.0 / @as(f64, @floatFromInt(ROUNDS));
    std.debug.print("\n  rooms panel: one walk of {d} ops finds {d} gate(s) in {d:.1} us — {d:.3}% of a 16.7 ms frame\n", .{ m.nops, hits / ROUNDS, us, 100.0 * us / 16700.0 });
    try std.testing.expect(hits > 0);
}

test "A TRIGGER ON A NAME THE MAP NEVER DECLARED WRITES A NAME, NOT UNDEFINED MEMORY" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.* = .{};
    m.setName("Undeclared");
    var t = Trigger{};
    @memcpy(t.id[0..4], "trig");
    t.conds[0] = .{ .kind = .flag, .slot = 0, .on = true };
    t.conds[1] = .{ .kind = .counter, .slot = 7, .cmp = .ge, .n = 2 };
    t.nconds = 2;
    t.acts[0] = .{ .kind = .timer, .slot = 3, .v = 5 };
    t.nacts = 1;
    m.trigs[0] = t;
    m.ntrigs = 1;
    try std.testing.expectEqual(@as(usize, 0), m.nflags);

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    const text = fbs.getWritten();
    try std.testing.expect(std.mem.indexOf(u8, text, "flag unset=1") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "counter unset >= 2") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "timer unset=5") != null);

    const back = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(back);
    var ln: usize = 0;
    try parse(text, back, &ln);
    try std.testing.expectEqual(@as(usize, 1), back.ntrigs);
    try std.testing.expect(back.nflags == 1 and back.ncounters == 1 and back.ntimers == 1);
    try std.testing.expectEqualStrings("unset", idText(&back.flagNames[0]));
}

test "A COUNTER'S CONVERSATION AUTHORS, SAVES AND LOADS BACK — greeting, lines, and which stall each opens" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 4.00 2.00 180.0 1.00 0.20
        \\
    );
    defer alloc.destroy(m);

    var t = Talk{};
    t.setLine("Salt and iron, traveller. Both keep.");
    t.rows[0] = .{ .does = .shop };
    t.rows[0].setLabel("Show me your wares.");
    t.rows[1] = .{ .does = .leave };
    t.rows[1].setLabel("Nothing today.");
    t.nrows = 2;

    const di = try addTalk(m, "merchant_talk", &t);
    m.npcs[0].dlg = di;
    m.npcs[0].dlgRef = try m.addText("merchant_talk");

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    const out = fbs.getWritten();
    try std.testing.expect(std.mem.indexOf(u8, out, "dlg=merchant_talk") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "  say: Salt and iron, traveller. Both keep.\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "  ask: Show me your wares. -> end\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "  gets: shop\n") != null);

    var back: Map = undefined;
    var bl: usize = 0;
    try parse(out, &back, &bl);
    const at = back.findDialog("merchant_talk") orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(at, back.npcs[0].dlg);
    try std.testing.expect(!back.dialogs[at].synth);
    const rt = readTalk(&back, at) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqualStrings(t.line(), rt.line());
    try std.testing.expectEqual(@as(u8, 2), rt.nrows);
    try std.testing.expectEqualStrings("Show me your wares.", rt.rows[0].label());
    try std.testing.expectEqual(Does.shop, rt.rows[0].does);
    try std.testing.expectEqual(Does.leave, rt.rows[1].does);
}

test "EDITING ONE CONVERSATION LEAVES A HAND-WRITTEN TREE BESIDE IT ALONE" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\dlg: smith
        \\  node: root
        \\  say: Bring me stone.
        \\  ask: Work my blade. -> end
        \\  gets: smithy
        \\dlg: hunter
        \\  node: root
        \\  say: A long road.
        \\  ask: North? -> north
        \\  ask: Nothing. -> end
        \\  node: north
        \\  say: The gate stands shut.
        \\  act: flag told=1
        \\  then: root
        \\
    );
    defer alloc.destroy(m);

    try std.testing.expect(readTalk(m, 0) != null);
    try std.testing.expect(readTalk(m, 1) == null);

    var t = readTalk(m, 0).?;
    t.rows[1] = .{ .does = .again };
    t.rows[1].setLabel("Tell me of the wood.");
    t.rows[2] = .{ .does = .leave };
    t.rows[2].setLabel("Farewell.");
    t.nrows = 3;
    try writeTalk(m, 0, &t);

    const hunter = m.dialogAt(1).?;
    try std.testing.expectEqual(@as(u16, 2), hunter.nnodes);
    const root = &m.nodes[hunter.node0];
    const north = &m.nodes[hunter.node0 + 1];
    try std.testing.expectEqual(hunter.node0 + 1, root.choices[0].next);
    try std.testing.expectEqual(hunter.node0, north.next);
    try std.testing.expectEqual(@as(u8, 1), north.nact);
    try std.testing.expectEqual(ActKind.flag, m.dactRun(north.act0, north.nact)[0].kind);
    const smith = m.dialogAt(0).?;
    try std.testing.expectEqual(smith.node0, m.nodes[smith.node0].choices[1].next);
    try std.testing.expectEqual(NO_NODE, m.nodes[smith.node0].choices[2].next);

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var back: Map = undefined;
    var bl: usize = 0;
    try parse(fbs.getWritten(), &back, &bl);
    try std.testing.expectEqual(@as(u8, 3), readTalk(&back, 0).?.nrows);
    try std.testing.expect(readTalk(&back, 1) == null);
}

test "a compacted dialog that expands past the text limit leaves the previous map intact" {
    const npc = "npc: merchant 4 2 180 1 0.2 dlg=d\n  call: " ++ "x" ** (DTEXT_CAP / 2 - 16) ++ "\n";
    const m = try testMap(std.testing.allocator, TEST_HEAD ++ npc ++ npc ++ "dlg: d\n  node: root\n  say: Hello\n");
    defer std.testing.allocator.destroy(m);
    const path = DIR ++ "/test_expanded_dialog" ++ EXT;
    defer std.fs.cwd().deleteFile(path) catch {};
    try save(path, m);
    var t = readTalk(m, 0).?;
    t.setLine("y" ** 80);
    try writeTalk(m, 0, &t);
    try std.testing.expectError(error.TextFull, save(path, m));
    var line: usize = 0;
    try load(path, m, &line);
    try std.testing.expectEqualStrings("Hello", readTalk(m, 0).?.line());
}

test "RE-SAYING A GREETING DOES NOT FILL THE TEXT ARENA — the editor commits over and over" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 4.00 2.00 180.0 1.00 0.20 dlg=wares
        \\  call: The Caravaneer
        \\dlg: wares
        \\  node: root
        \\  say: Salt and iron.
        \\  ask: Show me. -> end
        \\  gets: shop
        \\trig: hello
        \\  when: talked wares
        \\  do: text You have met the caravaneer.
        \\
    );
    defer alloc.destroy(m);

    var t = readTalk(m, 0) orelse return error.TestUnexpectedResult;
    t.setLine("Salt and iron, traveller. Both keep. Both are heavy, and both are worth the carrying.");

    const before = m.ndtext;
    for (0..200) |_| try writeTalk(m, 0, &t);
    std.debug.print("\n  talk arena: {d} bytes before 200 commits, {d} after (cap {d})\n", .{ before, m.ndtext, DTEXT_CAP });
    try std.testing.expect(m.ndtext < DTEXT_CAP / 4);

    try std.testing.expectEqualStrings("The Caravaneer", m.spanText(m.npcs[0].call));
    try std.testing.expectEqualStrings("wares", m.spanText(m.npcs[0].dlgRef));
    try std.testing.expectEqualStrings("You have met the caravaneer.", m.spanText(m.trigs[0].acts[0].line));
    try std.testing.expectEqualStrings("wares", m.spanText(m.trigs[0].conds[0].ref));
    try std.testing.expectEqualStrings(t.line(), readTalk(m, 0).?.line());

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var back: Map = undefined;
    var bl: usize = 0;
    try parse(fbs.getWritten(), &back, &bl);
    try std.testing.expectEqualStrings(t.line(), readTalk(&back, 0).?.line());
    try std.testing.expectEqual(@as(u16, 0), back.npcs[0].dlg);
}

test "A `#` IS TURNED AT THE DOOR — the editor's fields take every printable byte, and one of them ends the line" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 4.00 2.00 180.0 1.00 0.20 dlg=wares
        \\dlg: wares
        \\  node: root
        \\  say: Salt and iron.
        \\
    );
    defer alloc.destroy(m);

    m.nodes[0].text = try m.addText("Rule #1: pay the toll.");
    m.nodes[0].who = try m.addText("#");
    m.setName("bone#court");
    m.zones[0].setName("fen#edge");
    try std.testing.expectEqualStrings("Rule _1: pay the toll.", m.spanText(m.nodes[0].text));
    try std.testing.expectEqualStrings("bone_court", m.label());

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var back: Map = undefined;
    var bl: usize = 0;
    try parse(fbs.getWritten(), &back, &bl);
    try std.testing.expectEqualStrings("Rule _1: pay the toll.", back.spanText(back.nodes[0].text));
    try std.testing.expectEqualStrings("_", back.spanText(back.nodes[0].who));
    try std.testing.expectEqualStrings("bone_court", back.label());
    try std.testing.expectEqualStrings("fen_edge", back.zones[0].label());
}

test "DELETING A BODY KEEPS EVERY `near` POINTING AT THE BODY IT MEANT — and the map still loads" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: wanderer 0.00 0.00 0.0 1.00 0.10
        \\npc: merchant 4.00 0.00 0.0 1.00 0.20
        \\npc: smith 8.00 0.00 0.0 1.00 0.30
        \\trig: at_smith
        \\  when: near npc=2 r=3.0
        \\  do: flag met_smith=1
        \\trig: at_merchant
        \\  when: near npc=1 r=3.0
        \\  do: flag met_merchant=1
        \\
    );
    defer alloc.destroy(m);

    const broke = removeNpc(m, 0);
    try std.testing.expectEqual(@as(usize, 0), broke.conds);
    try std.testing.expectEqual(@as(usize, 2), m.nnpcs);
    try std.testing.expectEqual(NpcKind.merchant, m.npcs[0].kind);
    try std.testing.expectEqual(@as(u16, 1), m.trigs[0].conds[0].slot); // the smith, now #1
    try std.testing.expectEqual(@as(u16, 0), m.trigs[1].conds[0].slot); // the merchant, now #0

    const broke2 = removeNpc(m, 1);
    try std.testing.expectEqual(@as(usize, 1), broke2.conds);
    try std.testing.expectEqual(CondKind.never, m.trigs[0].conds[0].kind);

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var back: Map = undefined;
    var bl: usize = 0;
    try parse(fbs.getWritten(), &back, &bl);
    try std.testing.expectEqual(@as(usize, 1), back.nnpcs);
}

test "A RECLAIMED CONVERSATION TAKES ITS GATES WITH IT" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 0.00 0.00 0.0 1.00 0.20 dlg=gated
        \\dlg: gated
        \\  node: root
        \\  say: Salt and iron.
        \\  ask: Go on. -> end
        \\  need: talked spare
        \\dlg: spare
        \\  node: root
        \\  say: Nothing here.
        \\  then: end
        \\
    );
    defer alloc.destroy(m);
    try std.testing.expectEqual(@as(usize, 1), m.ngates);
    try std.testing.expectEqual(@as(usize, 1), dialogUsers(m, 1));
    _ = removeNpc(m, 0);
    try std.testing.expect(removeDialog(m, 0));
    try std.testing.expectEqual(@as(usize, 0), m.ngates);
    try std.testing.expectEqual(@as(usize, 0), dialogUsers(m, 0));
    try std.testing.expect(removeDialog(m, 0));
}

test "A CONVERSATION NOBODY OPENS IS RECLAIMED, and one anything still names is left standing" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 0.00 0.00 0.0 1.00 0.20 dlg=wares
        \\npc: smith 8.00 0.00 0.0 1.00 0.30 dlg=forge
        \\dlg: wares
        \\  node: root
        \\  say: Salt and iron.
        \\  ask: Show me. -> end
        \\  gets: shop
        \\dlg: forge
        \\  node: root
        \\  say: Bring me stone.
        \\  ask: Work my blade. -> end
        \\  gets: smithy
        \\dlg: spare
        \\  node: root
        \\  say: Nothing here.
        \\  then: end
        \\trig: seen
        \\  when: talked spare
        \\  do: flag done=1
        \\
    );
    defer alloc.destroy(m);
    try std.testing.expectEqual(@as(usize, 3), m.ndialogs);

    try std.testing.expectEqual(@as(usize, 1), dialogUsers(m, 2));
    try std.testing.expect(!removeDialog(m, 2));

    try std.testing.expectEqual(@as(usize, 1), dialogUsers(m, 0));
    _ = removeNpc(m, 0);
    try std.testing.expect(removeDialog(m, 0));
    try std.testing.expectEqual(@as(usize, 2), m.ndialogs);

    try std.testing.expectEqualStrings("forge", m.dialogs[0].label());
    try std.testing.expectEqual(@as(u16, 0), m.npcs[0].dlg);
    try std.testing.expectEqual(@as(u16, 1), m.trigs[0].conds[0].slot);
    const t = readTalk(m, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqualStrings("Work my blade.", t.rows[0].label());
    try std.testing.expectEqual(Does.smithy, t.rows[0].does);

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var back: Map = undefined;
    var bl: usize = 0;
    try parse(fbs.getWritten(), &back, &bl);
    try std.testing.expectEqual(@as(usize, 2), back.ndialogs);
    try std.testing.expectEqual(@as(u16, 0), back.npcs[0].dlg);
    try std.testing.expectEqual(Does.smithy, readTalk(&back, 0).?.rows[0].does);
}

test "A COINED CONVERSATION NAME IS FREE — the record index alone collided as soon as a body was deleted" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 0.00 0.00 0.0 1.00 0.20
        \\
    );
    defer alloc.destroy(m);
    var nb: [ID_CAP]u8 = undefined;

    var seed = Talk{};
    seed.setLine("Salt and iron.");
    seed.rows[0] = .{ .does = .shop };
    seed.rows[0].setLabel("Show me.");
    seed.nrows = 1;

    const had = m.ndialogs;
    var made: usize = 0;
    while (made < 8) : (made += 1) {
        const nm = freeDialogName(m, &nb, .merchant);
        _ = try addTalk(m, nm, &seed);
    }
    try std.testing.expectEqual(had + 8, m.ndialogs);
    for (0..m.ndialogs) |a| {
        for (a + 1..m.ndialogs) |b| {
            try std.testing.expect(!std.mem.eql(u8, m.dialogs[a].label(), m.dialogs[b].label()));
        }
    }
    std.debug.print("\n  coined: {s} .. {s}\n", .{ m.dialogs[0].label(), m.dialogs[m.ndialogs - 1].label() });
}

test "THE COUNTER ACTS SURVIVE EVERY EDIT — a shop stays a shop through a rebuild, a removal and a round trip" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 0.00 0.00 0.0 1.00 0.20 dlg=wares
        \\npc: smith 8.00 0.00 0.0 1.00 0.30 dlg=forge
        \\npc: wanderer 4.00 4.00 0.0 1.00 0.40
        \\dlg: wares
        \\  node: root
        \\  say: Salt and iron.
        \\  ask: Show me. -> end
        \\  gets: shop
        \\  ask: Nothing. -> end
        \\dlg: forge
        \\  node: root
        \\  say: Bring me stone.
        \\  ask: Work my blade. -> end
        \\  gets: smithy
        \\
    );
    defer alloc.destroy(m);

    var t = readTalk(m, 0).?;
    t.rows[2] = .{ .does = .again };
    t.rows[2].setLabel("Tell me the road.");
    t.nrows = 3;
    try writeTalk(m, 0, &t);
    _ = removeNpc(m, 2);

    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    var back: Map = undefined;
    var bl: usize = 0;
    try parse(fbs.getWritten(), &back, &bl);

    const shop = readTalk(&back, back.npcs[0].dlg).?;
    const forge = readTalk(&back, back.npcs[1].dlg).?;
    try std.testing.expectEqual(Does.shop, shop.rows[0].does);
    try std.testing.expectEqual(@as(u8, 3), shop.nrows);
    try std.testing.expectEqual(Does.smithy, forge.rows[0].does);
    const nd = &back.nodes[back.dialogAt(back.npcs[1].dlg).?.node0];
    try std.testing.expectEqual(ActKind.smithy, back.dactRun(nd.choices[0].act0, nd.choices[0].nact)[0].kind);
}

test "A CONVERSATION THAT NAMES ITS SPEAKER KEEPS THE NAME THROUGH THE PANEL" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 0.00 0.00 0.0 1.00 0.20 dlg=wares
        \\  call: Salt-Factor
        \\dlg: wares
        \\  node: root
        \\  who: The Salt-Factor
        \\  say: Salt and iron.
        \\  ask: Show me. -> end
        \\  gets: shop
        \\
    );
    defer alloc.destroy(m);

    var t = readTalk(m, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqualStrings("The Salt-Factor", t.speaker());

    t.setLine("Salt, iron, and a road under both.");
    try writeTalk(m, 0, &t);
    var buf: [8192]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "  who: The Salt-Factor\n") != null);

    var back: Map = undefined;
    var bl: usize = 0;
    try parse(fbs.getWritten(), &back, &bl);
    try std.testing.expectEqualStrings("The Salt-Factor", readTalk(&back, 0).?.speaker());

    var t2 = readTalk(&back, 0).?;
    t2.setSpeaker("");
    try writeTalk(&back, 0, &t2);
    fbs.reset();
    try write(&back, fbs.writer());
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "who:") == null);
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "call: Salt-Factor") != null);
}

test "the conversation panel refuses prose it cannot preserve" {
    const m = try testMap(std.testing.allocator, TEST_HEAD ++
        \\dlg: first
        \\  node: root
        \\  say: Hello.
        \\  ask: Leave -> end
    );
    defer std.testing.allocator.destroy(m);
    const nd = &m.nodes[0];
    nd.text = try m.addText("a" ** (TALK_SAY_CAP + 1));
    try std.testing.expect(readTalk(m, 0) == null);
    nd.text.len -= 1;
    nd.who = try m.addText("b" ** (TALK_LABEL_CAP + 1));
    try std.testing.expect(readTalk(m, 0) == null);
    nd.who.len -= 1;
    nd.choices[0].label = try m.addText("c" ** (TALK_LABEL_CAP + 1));
    try std.testing.expect(readTalk(m, 0) == null);
    nd.choices[0].label.len -= 1;
    try std.testing.expect(readTalk(m, 0) != null);
}

test "A ONE-NODE CONVERSATION THAT POINTS AT ITSELF IS NOT ONE THE PANEL WILL TOUCH" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\dlg: loop
        \\  node: root
        \\  say: Round and round.
        \\  then: root
        \\
    );
    defer alloc.destroy(m);
    try std.testing.expect(readTalk(m, 0) == null);
}

test "A BODY THE FILE LEFT SILENT STILL TALKS — and the default never lands back in his file" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 4.00 2.00 180.0 1.00 0.20
        \\npc: smith 8.00 2.00 180.0 1.00 0.30
        \\npc: merchant -4.00 2.00 0.0 1.00 0.40
        \\
    );
    defer alloc.destroy(m);

    for (m.npcSlice()) |*p| try std.testing.expect(p.dlg != NO_DIALOG);
    try std.testing.expectEqual(m.npcs[0].dlg, m.npcs[2].dlg);
    try std.testing.expect(m.npcs[0].dlg != m.npcs[1].dlg);
    try std.testing.expectEqual(@as(usize, 2), m.ndialogs);

    const shop = readTalk(m, m.npcs[0].dlg) orelse return error.TestUnexpectedResult;
    const forge = readTalk(m, m.npcs[1].dlg) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(Does.shop, shop.rows[0].does);
    try std.testing.expectEqual(Does.smithy, forge.rows[0].does);
    std.debug.print("\n  silent bodies: {d} kinds seeded, merchant says \"{s}\"\n", .{ m.ndialogs, shop.rows[0].label() });

    var buf: [16384]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(m, fbs.writer());
    const out = fbs.getWritten();
    try std.testing.expect(std.mem.indexOf(u8, out, "dlg=") == null);
    try std.testing.expect(std.mem.indexOf(u8, out, "merchant_default") == null);
    try std.testing.expect(std.mem.indexOf(u8, out, "smith_default") == null);

    var back: Map = undefined;
    var bl: usize = 0;
    try parse(out, &back, &bl);
    try std.testing.expectEqual(@as(usize, 2), back.ndialogs);
    for (back.npcSlice()) |*p| try std.testing.expect(p.dlg != NO_DIALOG);
}

test "A DEFAULT IS NEVER MISTAKEN FOR THE AUTHOR'S — a named conversation wins and is not synthetic" {
    const alloc = std.testing.allocator;
    const m = try testMap(alloc, TEST_HEAD ++
        \\npc: merchant 0.00 0.00 0.0 1.00 0.20 dlg=wares
        \\npc: merchant 6.00 0.00 0.0 1.00 0.30
        \\dlg: wares
        \\  node: root
        \\  say: My own words.
        \\  ask: Aye. -> end
    );
    defer alloc.destroy(m);
    const named = m.findDialog("wares").?;
    try std.testing.expectEqual(named, m.npcs[0].dlg);
    try std.testing.expect(!m.dialogs[named].synth);
    try std.testing.expect(m.npcs[1].dlg != named);
    try std.testing.expect(m.dialogs[m.npcs[1].dlg].synth);
}

test "A SPAWN'S HOUR IS DERIVED UNTIL THE EDITOR SAYS OTHERWISE, and an old map keeps its kind's own answer" {
    const head = "version: 1\n";
    var m: Map = undefined;
    var ln: usize = 0;
    try parse(head ++ "foe: shade 0 0 0 1 0\nfoe: toad 4 0 0 1 0\n", &m, &ln);
    try std.testing.expectEqual(FoeWhen.derived, m.foes[0].when);
    try std.testing.expectEqual(FoeWhen.night, m.foes[0].window());
    try std.testing.expectEqual(FoeWhen.any, m.foes[1].window());

    var buf: [4096]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    try write(&m, fbs.writer());
    try std.testing.expect(std.mem.indexOf(u8, fbs.getWritten(), "when=") == null);

    m.foes[0].when = .day;
    fbs.reset();
    try write(&m, fbs.writer());
    const out = fbs.getWritten();
    try std.testing.expect(std.mem.indexOf(u8, out, "when=day") != null);
    var back: Map = undefined;
    var bl: usize = 0;
    try parse(out, &back, &bl);
    try std.testing.expectEqual(FoeWhen.day, back.foes[0].when);
    try std.testing.expectEqual(FoeWhen.day, back.foes[0].window());

    ln = 0;
    try std.testing.expectError(ParseError.BadKind, parse(head ++ "foe: toad 0 0 0 1 0 when=dusk\n", &m, &ln));

    var nocturnal: usize = 0;
    inline for (@typeInfo(FoeKind).@"enum".fields) |f| {
        if (foeWhen(@enumFromInt(f.value)) != .any) nocturnal += 1;
    }
    std.debug.print("\n  spawns: {d} of {d} kinds keep half the clock by default\n", .{ nocturnal, NFOE });
}
