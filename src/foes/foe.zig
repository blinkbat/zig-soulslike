const std = @import("std");
const rl = @import("raylib");
const mathx = @import("../core/mathx.zig");
const combat = @import("../play/combat.zig");
const gfx = @import("../gfx/gfx.zig");
const wf = @import("../world/worldfmt.zig");
const caves = @import("../world/caves.zig");
const foestat = @import("foestat.zig");
const props = @import("../props/props.zig");
const fen = @import("fenlurker.zig");
const env = @import("../world/env.zig");
const anim = @import("../core/anim.zig");

const v3 = mathx.v3;


/// WHERE THE CREATURES LIVE, for the tests that read the SOURCE. A stale copy does not fail — `openDir` misses and the test SKIPS.
pub const DIR = "src/foes";

pub const FLASH_DUR: f32 = 0.20;
pub const FLASH_GAIN: f32 = 0.85;
pub const FROST_GAIN: f32 = 0.55;
pub const HERO_R: f32 = 0.36;
pub const HERO_REACH: f32 = 0.55;
pub const POINT_BLANK: f32 = 0.35;
pub const HERO_LOW: f32 = -0.10;
pub const HERO_HIGH: f32 = 1.71; // 0.95 of his 1.8 m stature
pub const HERO_EYE: f32 = 1.25;
/// What a thrown thing aims at and is tested against: 0.55 of his 1.8 m stature.
pub const HERO_CHEST: f32 = 0.99;
pub fn heroChest(at: rl.Vector3) rl.Vector3 {
    return v3(at.x, at.y + HERO_CHEST, at.z);
}

pub const LANDED_AT: f32 = 0.05;
pub fn landed(atY: f32, floor: f32, quarryY: f32) bool {
    return atY <= mathx.minF(floor, quarryY) + LANDED_AT;
}

/// A FLYING THING IS TESTED OVER THE STEP IT JUST TOOK, NOT WHERE IT ENDED UP (`archer.stepArrow`'s rule, and every `Arrow` shot goes through it). A single endpoint sample misses a grazing pass whenever the chord `2*sqrt(r^2 - d^2)` is shorter than the step: 12.5 m/s at `game.DT_MAX` is 0.42 m against a 0.435 m sphere.
pub fn struckSweep(was: rl.Vector3, now: rl.Vector3, at: rl.Vector3, r: f32) bool {
    if (mathx.lenV(mathx.subV(now, at)) <= r) return true;
    return mathx.lenV(mathx.subV(mathx.lerpV(was, now, 0.5), at)) <= r;
}
pub fn closestApproach(bodyR: f32) f32 {
    return bodyR + HERO_R;
}

/// `(own + HERO_REACH) * scale` is +0.55 m of reach on a scale-2 body and -0.28 m on a scale-0.5 one, invisible at 1.0 where every test spawns. `closestApproach` is the same triangle for COLLISION (`HERO_R`).
pub fn hurtReach(own: f32, scale: f32) f32 {
    return own * scale + HERO_REACH;
}

/// Degrees off `facing` that `at` stands, signed, -180..180; 0 for a point under the body.
pub fn bearingDeg(pos: rl.Vector3, facing: f32, at: rl.Vector3) f32 {
    const d = mathx.dirXZ(pos, at);
    if (mathx.lenXZ(d) < 1e-3) return 0;
    return mathx.degrees(mathx.wrapPi(mathx.headingXZ(d) - facing));
}

/// A TRIGGER BAND HELD AT A CONSTANT WHILE ITS HURT BOX SCALES ONLY AGREES AT ONE SCALE. `worldR` is the band measured
/// on the SHIPPED body; this re-solves it through `hurtReach`'s triangle for the body actually standing there. Under it
/// the creature commits to a blow that cannot land and — having chosen a strike rather than a step — never closes.
pub fn triggerBand(worldR: f32, shipped: f32, scale: f32) f32 {
    return hurtReach((worldR - HERO_REACH) / shipped, scale);
}

pub const AIRBORNE_LIFT: f32 = 0.04;

/// A STAGGER IN FLIGHT KEEPS HEIGHT AND VERTICAL VELOCITY: a body cut out of its arc falls out of it on the arc's own gravity instead of
/// snapping to the turf. The arc is taken as the parabola with the authored apex and flight, which a `sin` hop rises and falls within a hair of.
pub const Fall = struct {
    lift: f32 = 0,
    vel: f32 = 0,
    g: f32 = 0,

    /// Cut `u` of the way through an arc `apex` high and `flight` seconds long, standing `lift` off the ground.
    pub fn carry(self: *Fall, lift: f32, u: f32, apex: f32, flight: f32) void {
        if (lift <= 0 or flight <= 0) return;
        self.lift = lift;
        self.vel = 4 * apex * (1 - 2 * mathx.clampF(u, 0, 1)) / flight;
        self.g = 8 * apex / (flight * flight);
    }

    pub fn step(self: *Fall, dt: f32) f32 {
        if (self.lift <= 0) return 0;
        self.lift = @max(0, self.lift + self.vel * dt - 0.5 * self.g * dt * dt);
        self.vel -= self.g * dt;
        if (self.lift <= 0) self.* = .{};
        return self.lift;
    }
};

pub const Nature = enum {
    beast,
    demon,
    undead,
    humanoid,
    plant,
    construct,

    pub fn label(n: Nature) [:0]const u8 {
        return switch (n) {
            .beast => "Beast",
            .demon => "Demon",
            .undead => "Undead",
            .humanoid => "Humanoid",
            .plant => "Plant",
            .construct => "Construct",
        };
    }
};

pub const Gait = enum {
    walking,
    waterfaring,
    flying,
    rooted,

    pub fn label(g: Gait) [:0]const u8 {
        return switch (g) {
            .walking => "Walking",
            .waterfaring => "Waterfaring",
            .flying => "Flying",
            .rooted => "Rooted",
        };
    }
};

pub const Traits = struct { nature: Nature, gait: Gait = .walking };

pub fn traitsOf(k: wf.FoeKind) Traits {
    return switch (k) {
        .toad => .{ .nature = .beast, .gait = .waterfaring },
        .fen_lurker => .{ .nature = .demon, .gait = .waterfaring },
        .leechfly => .{ .nature = .beast, .gait = .flying },
        .shade, .mourner => .{ .nature = .undead, .gait = .flying },
        .blinkbat => .{ .nature = .demon, .gait = .flying },
        .rooted => .{ .nature = .plant, .gait = .rooted },
        .slumber_bloom => .{ .nature = .plant, .gait = .rooted },
        .brood_sac => .{ .nature = .beast, .gait = .rooted },
        .archer, .shieldman, .greatsword, .bone_knight, .necromancer, .bone_skitterer, .ancient_priest, .tolling_hollow, .cinder_wake, .salt_husk => .{ .nature = .undead },
        .berserker, .priest, .slinger, .ogre, .fish_spearman, .fish_netter, .fish_shaman => .{ .nature = .humanoid },
        .brood_mother, .broodling, .delver, .fungal_deer, .rotgorger => .{ .nature = .beast },
        .shroom, .mushroom_mage, .spore_golem, .birchwight => .{ .nature = .plant },
        .fungal_swordsman, .fungal_magus => .{ .nature = .plant },
        .owlbear => .{ .nature = .construct },
        .druidess => .{ .nature = .humanoid },
        .bone_mimic => .{ .nature = .undead },
        .mastodon => .{ .nature = .beast },
        .corrupt_ent => .{ .nature = .plant },
        .slime => .{ .nature = .beast },
    };
}

/// SEVERAL KINDS OF ONE CREATURE ARE A CONTIGUOUS RUN IN `wf.FoeKind`, and this is the one place that run is walked: the role's ordinal is its offset from the kind the run starts at.
pub fn roleInRun(comptime Role: type, first: wf.FoeKind, k: wf.FoeKind) ?Role {
    const lo = @intFromEnum(first);
    const i = @intFromEnum(k);
    if (i < lo or i >= lo + @typeInfo(Role).@"enum".fields.len) return null;
    return @enumFromInt(i - lo);
}

pub fn kindInRun(comptime Role: type, first: wf.FoeKind, r: Role) wf.FoeKind {
    return @enumFromInt(@intFromEnum(first) + @intFromEnum(r));
}

/// The one field on a row whose type IS the enum being pinned, so a table names its discriminant by TYPE rather than
/// by an agreed spelling: the folk write `kind` where a warband writes `role`, and a helper that insisted on one of
/// them left the other hand-rolling the same loop.
fn tagFieldOf(comptime who: []const u8, comptime Role: type, comptime Row: type) []const u8 {
    var found: ?[]const u8 = null;
    for (@typeInfo(Row).@"struct".fields) |f| {
        if (f.type != Role) continue;
        if (found != null) @compileError(who ++ ": " ++ @typeName(Row) ++ " carries two `" ++ @typeName(Role) ++ "` fields, so which one orders it is a guess");
        found = f.name;
    }
    return found orelse @compileError(who ++ ": " ++ @typeName(Row) ++ " writes no `" ++ @typeName(Role) ++ "` down, so its row order cannot be pinned");
}

/// NAMED, not counted: a `spec()` reads its row at the role's own ordinal, so a `Role` inserted above slides every
/// stat one body over. Each row writes its own enum down and this walks them. `what` is the TABLE, because a creature
/// parallels more than one off the same ordinal (the warrior's kit, the shade's palette) and each owes the same pin.
pub fn pinSpecOrder(comptime who: []const u8, comptime Role: type, comptime TABLE: anytype, comptime what: []const u8) void {
    if (TABLE.len != @typeInfo(Role).@"enum".fields.len) @compileError(who ++ ": a " ++ @typeName(Role) ++ " with no " ++ what ++ " row");
    const tag = comptime tagFieldOf(who, Role, @TypeOf(TABLE[0]));
    for (TABLE, 0..) |s, i| {
        if (@intFromEnum(@field(s, tag)) != i) @compileError(who ++ ": the " ++ @tagName(@field(s, tag)) ++ " " ++ what ++ " row is out of `" ++ @typeName(Role) ++ "` order");
    }
}

/// **AND THE RUN IS PINNED WHERE IT IS WALKED** — the same offset arithmetic at comptime, so a kind INSERTED into `wf.FoeKind` is a compile error
/// rather than a warband whose roles have slid one along. `trim` is the prefix the KIND names carry and the role names do not (the shoal's `fish_`).
pub fn pinRun(comptime who: []const u8, comptime Role: type, comptime first: wf.FoeKind, comptime trim: usize) void {
    for (@typeInfo(Role).@"enum".fields, 0..) |f, i| {
        const fk = kindInRun(Role, first, @as(Role, @enumFromInt(i)));
        if (!std.mem.eql(u8, f.name, @tagName(fk)[trim..])) {
            @compileError(who ++ ": wf.FoeKind." ++ @tagName(fk) ++ " is not in the run `" ++ @typeName(Role) ++ "` walks");
        }
    }
}

pub fn homeOf(k: wf.FoeKind) props.Biome {
    return switch (k) {
        .leechfly, .blinkbat => .any,
        .shade, .mourner => .ruins,
        .berserker, .priest, .slinger => .village,
        .rooted, .birchwight, .slumber_bloom => .forest,
        .brood_mother, .broodling, .brood_sac => .forest,
        .ogre, .delver => .rock,
        .toad, .fen_lurker, .fish_spearman, .fish_netter, .fish_shaman => .wetland,
        .cinder_wake, .salt_husk => .ash,
        .archer, .shieldman, .greatsword, .bone_knight, .bone_skitterer => .bone,
        .ancient_priest, .necromancer, .tolling_hollow, .rotgorger => .bone,
        .shroom, .mushroom_mage, .spore_golem, .fungal_deer => .fungal,
        .fungal_swordsman, .fungal_magus => .fungal,
        .owlbear => .ruins,
        .druidess => .forest,
        .bone_mimic => .bone,
        .mastodon => .rock,
        .corrupt_ent => .forest,
        .slime => .wetland,
    };
}

/// HOW HARD A COHORT IS TO FLINCH, as a multiple of what its own file authored. The curve is the MAP's order, not the creature's; the bench (`foestat.mult`) layers on top.
pub fn poiseCurve(k: wf.FoeKind) f32 {
    return switch (homeOf(k)) {
        .any, .ruins, .village, .wetland => 1.00,
        .rock, .forest => 1.15,
        .ash, .bone, .firelands, .palace => 1.35,
        .fungal => 1.55,
    };
}

test "THE CURVE ONLY EVER CLIMBS, and the first ground he walks is the one it leaves alone" {
    var seen = [_]f32{0} ** props.Biome.N;
    for (0..wf.NFOE) |i| {
        const k: wf.FoeKind = @enumFromInt(i);
        const c = poiseCurve(k);
        try std.testing.expect(c >= 1.0);
        const b = @intFromEnum(homeOf(k));
        if (seen[b] != 0) try std.testing.expectEqual(seen[b], c);
        seen[b] = c;
    }
    try std.testing.expectEqual(@as(f32, 1.0), poiseCurve(.toad));
    try std.testing.expect(poiseCurve(.necromancer) > poiseCurve(.toad));
    try std.testing.expect(poiseCurve(.fungal_swordsman) > poiseCurve(.necromancer));
    std.debug.print("\n  poise curve:", .{});
    for (seen, 0..) |c, i| {
        if (c == 0) continue;
        std.debug.print(" {s} x{d:.2};", .{ @as(props.Biome, @enumFromInt(i)).label(), c });
    }
    std.debug.print("\n", .{});
}

pub fn isBoss(k: wf.FoeKind) bool {
    return switch (k) {
        .bone_knight => true,
        .fungal_swordsman, .fungal_magus => true,
        .druidess => true,
        .toad, .archer, .ogre, .berserker, .priest, .slinger => false,
        .brood_mother, .broodling, .brood_sac => false,
        .shieldman, .greatsword, .shade, .mourner => false,
        .leechfly, .rooted, .shroom, .delver, .necromancer => false,
        .fungal_deer, .mushroom_mage, .fen_lurker, .spore_golem => false,
        .bone_skitterer, .ancient_priest, .tolling_hollow => false,
        .slumber_bloom, .cinder_wake, .rotgorger, .birchwight, .salt_husk => false,
        .fish_spearman, .fish_netter, .fish_shaman, .blinkbat => false,
        .owlbear, .bone_mimic, .mastodon, .corrupt_ent, .slime => false,
    };
}

test "A BOSS IS FILED, AND THE SET IS SMALL ENOUGH TO BE A LIST" {
    var n: usize = 0;
    const total = wf.NFOE;
    std.debug.print("\n  bosses:", .{});
    for (0..total) |i| {
        const k: wf.FoeKind = @enumFromInt(i);
        if (!isBoss(k)) continue;
        n += 1;
        std.debug.print(" {s}", .{wf.foeName(k)});
    }
    std.debug.print("  ({d} of {d} kinds)\n", .{ n, total });
    try std.testing.expect(n >= 1 and n <= 12);
    try std.testing.expect(isBoss(.bone_knight) and isBoss(.fungal_magus));
    try std.testing.expect(!isBoss(.broodling));
}

pub fn atHome(k: wf.FoeKind, b: props.Biome) bool {
    const own = homeOf(k);
    return own == b or own == .any;
}

test "EVERY KINGDOM THAT HOLDS A CREATURE HOLDS MORE THAN ONE, and the wanderers are in every list" {
    var n = [_]usize{0} ** props.Biome.N;
    for (0..wf.NFOE) |i| n[@intFromEnum(homeOf(@enumFromInt(i)))] += 1;
    std.debug.print("\n  foe homes:", .{});
    for (n, 0..) |c, i| {
        if (c == 0) continue;
        const b: props.Biome = @enumFromInt(i);
        std.debug.print(" {s} {d}", .{ b.label(), c });
        try std.testing.expect(c >= 2);
    }
    std.debug.print("\n", .{});
    for (0..props.Biome.N) |i| try std.testing.expect(atHome(.blinkbat, @enumFromInt(i)));
    try std.testing.expect(!atHome(.toad, .ash));
    try std.testing.expect(atHome(.toad, .wetland));
}

/// A share of its OWN STATURE — the hips. The hero's own limit is 0.76 of his (`env.WADE_MAX`).
pub const WADE_FRAC: f32 = 0.45;

/// THE WATER A POSTED CREATURE MUST STAND IN, or null for one that does not care. The editor refuses a post outside it, and the Pool brush digs to `env.dwellerFloor`, inside it.
pub fn poolBand(k: wf.FoeKind) ?[2]f32 {
    return switch (k) {
        .fen_lurker => .{ fen.POOL_MIN, env.WADE_MAX },
        else => null,
    };
}

/// THE ROOM A POSTED BODY TAKES, measured off its OWN RIG at the pose it is posted in — not at full stretch. `game`'s `statureOf`/`bodyRadiusOf`
/// are the definition and a test there is the pin. What the editor refuses a chamber on (`caves.roomAt`), so a creature that spawns prone reads short.
pub const Bulk = struct { tall: f32, girth: f32 };

pub fn bulkOf(k: wf.FoeKind) Bulk {
    return switch (k) {
        .toad => .{ .tall = 1.12, .girth = 0.77 },
        .archer => .{ .tall = 2.42, .girth = 0.40 },
        .ogre => .{ .tall = 4.22, .girth = 1.27 },
        .berserker => .{ .tall = 2.14, .girth = 0.45 },
        .priest => .{ .tall = 2.14, .girth = 0.43 },
        .slinger => .{ .tall = 2.14, .girth = 0.43 },
        .brood_mother => .{ .tall = 1.46, .girth = 0.96 },
        .broodling => .{ .tall = 0.68, .girth = 0.45 },
        .brood_sac => .{ .tall = 0.59, .girth = 0.44 },
        .shieldman => .{ .tall = 2.60, .girth = 0.45 },
        .greatsword => .{ .tall = 2.60, .girth = 0.48 },
        .shade => .{ .tall = 2.12, .girth = 0.33 },
        .leechfly => .{ .tall = 2.19, .girth = 0.30 },
        .rooted => .{ .tall = 6.62, .girth = 0.62 },
        .shroom => .{ .tall = 0.81, .girth = 0.40 },
        .bone_knight => .{ .tall = 5.14, .girth = 1.77 },
        .delver => .{ .tall = 0.70, .girth = 0.62 },
        .necromancer => .{ .tall = 2.78, .girth = 0.54 },
        .fungal_deer => .{ .tall = 2.37, .girth = 0.46 },
        .mushroom_mage => .{ .tall = 2.24, .girth = 0.49 },
        .fen_lurker => .{ .tall = 2.86, .girth = 0.52 },
        .spore_golem => .{ .tall = 3.09, .girth = 0.86 },
        .bone_skitterer => .{ .tall = 0.62, .girth = 0.42 },
        .ancient_priest => .{ .tall = 3.39, .girth = 0.52 },
        .tolling_hollow => .{ .tall = 3.25, .girth = 1.12 },
        .mourner => .{ .tall = 2.71, .girth = 0.42 },
        .slumber_bloom => .{ .tall = 1.38, .girth = 0.52 },
        .cinder_wake => .{ .tall = 2.08, .girth = 0.43 },
        .rotgorger => .{ .tall = 1.07, .girth = 0.52 },
        .birchwight => .{ .tall = 2.19, .girth = 0.38 },
        .salt_husk => .{ .tall = 2.00, .girth = 0.40 },
        .fish_spearman => .{ .tall = 2.43, .girth = 0.55 },
        .fish_netter => .{ .tall = 2.34, .girth = 0.50 },
        .fish_shaman => .{ .tall = 2.09, .girth = 0.60 },
        .blinkbat => .{ .tall = 4.31, .girth = 0.52 },
        .fungal_swordsman => .{ .tall = 2.82, .girth = 0.83 },
        .fungal_magus => .{ .tall = 2.87, .girth = 0.77 },
        .owlbear => .{ .tall = 3.28, .girth = 0.63 },
        .druidess => .{ .tall = 2.45, .girth = 0.57 },
        .bone_mimic => .{ .tall = 1.06, .girth = 0.55 },
        .mastodon => .{ .tall = 2.35, .girth = 1.15 },
        .corrupt_ent => .{ .tall = 4.78, .girth = 0.95 },
        .slime => .{ .tall = 0.78, .girth = 0.42 },
    };
}

/// Two decimal places against a seed spread under 0.005 m.
pub const BULK_TOL: f32 = 0.02;

pub fn wadeLimit(k: wf.FoeKind, stature: f32) f32 {
    return switch (traitsOf(k).gait) {
        .walking => WADE_FRAC * mathx.maxF(stature, 0.2),
        .waterfaring, .flying, .rooted => std.math.floatMax(f32),
    };
}

/// NO ATTACK COMES OUT OF NOWHERE: seconds the kit must be VISIBLY MOVING first. A FLOOR under the winds, never the length of one.
pub const TELL_MIN: f32 = 0.30;

pub const PARRY_LEAD: f32 = 0.18;

/// The share of a strike run when the kit ARRIVES, for families whose stroke is one plain swing through `catchMelee`.
/// Per-move fractions stay per-move (the ogre's slam, the mastodon's tail); this is ONE number, so a retune moves them together.
pub const MELEE_IMPACT_K: f32 = 0.68;

/// THE BONE FAMILY'S FIST IN THE WRIST'S OWN FRAME, as a share of stature. The HERO's grip is his own (`hero`'s Z is 0.005) and deliberately not this.
pub const FIST_YF: f32 = -0.05;
pub const FIST_ZF: f32 = 0.02;

pub fn inParryWindow(left: f32) bool {
    return left >= 0 and left <= PARRY_LEAD;
}

/// The slowest frame a catch may not be skipped at. `Parry.window` and `Parry.contact` are the two readers and must agree.
pub const CONTACT_FRAME: f32 = 1.0 / 30.0;

pub fn setParry(foes: anytype, p: Parry) void {
    for (foes) |*f| {
        const pending = f.parry.pending;
        f.parry = p;
        f.parry.pending = pending;
    }
}
pub fn anyParried(foes: anytype) bool {
    for (foes) |*f| {
        if (f.parried) return true;
    }
    return false;
}

pub fn winOf(f: anytype) Win {
    if (comptime @hasField(std.meta.Child(@TypeOf(f)), "win")) return f.win;
    if (comptime !@hasField(std.meta.Child(@TypeOf(f)), "leash")) return .{};
    return f.leash.win;
}

/// Placed, but not out at this hour — see `Win`.
pub fn offField(f: anytype) bool {
    return winOf(f).shut();
}

pub fn corporeal(f: anytype) bool {
    return f.alive() and !f.dying();
}

pub fn present(f: anytype) bool {
    return corporeal(f) and !offField(f);
}


pub const LEASH_SLACK: f32 = 6.0;
pub const LEASH_HOME_R: f32 = 3.0;
pub const LEASH_CALM: f32 = 4.5;
pub const REENGAGE_HOLD: f32 = 8.0;

pub const SIGHT_MEMORY: f32 = 6.0;

pub const PROVOKE_PER_HIT: f32 = 1.0;
pub const PROVOKE_ROUSE: f32 = 14.0;
pub const PROVOKE_BREAK: f32 = 2.5;
pub const PROVOKE_HOLD: f32 = 14.0;
pub const PROVOKE_DECAY: f32 = 0.35;

pub fn leashR(aggroR: f32) f32 {
    return aggroR + LEASH_SLACK;
}

pub const WIN_SOLID: f32 = 0.5;

/// WHETHER THIS BODY IS ON THE FIELD THIS HOUR (`wf.Foe.window`, stamped by `game.markHour`). A SHARE and not a flag:
/// `in` is what `drawGroup` hands the shader. Under `WIN_SOLID` it is not there at all — nothing locks it, collides with
/// it or reaches it, and `sensedDist` bends its sense of the hero past its own ring. It rides the LEASH because that is
/// the one struct every creature embeds and the one `senseHero` already has in hand.
pub const Win = struct {
    when: wf.FoeWhen = .any,
    in: f32 = 1,

    pub fn shut(self: *const Win) bool {
        return self.in < WIN_SOLID;
    }

        /// The share for an hour, `day` being `daynight.dayShare`. `armWindow` resolves `derived` off the KIND, so one reaching here is a body nothing armed — always out.
    pub fn shareOf(when: wf.FoeWhen, day: f32) f32 {
        return switch (when) {
            .derived, .any => 1.0,
            .day => day,
            .night => 1.0 - day,
        };
    }
};

/// THE WORLD'S NIGHT — 0 broad day, 1 dead of night (`daynight.nightShare`), stamped by `game.markHour`. Presence is `Win`'s business; this is for a body that is there either way.
pub const Sky = struct { night: f32 = 0 };

/// THE SUN IS DOWN. `daynight.dayShare` is exactly 0.5 AT the horizon, so every nocturnal gate compares against this one name.
pub const NIGHTFALL: f32 = 0.5;

/// Share of its own reach that anything — the hero's lock as much as a creature's aggro — keeps in the dead of night
/// with no flame on it. Both directions read this one ramp, so darkness cannot be made to favour one of them.
pub const SIGHT_DARK: f32 = 0.72;

/// `night` is `daynight.nightShare`, `lit` the share of a flame's radius standing on the body (`Glare.k`).
pub fn sightShare(night: f32, lit: f32) f32 {
    return mathx.lerpF(1.0, SIGHT_DARK, mathx.clampF(night, 0, 1) * (1.0 - mathx.clampF(lit, 0, 1)));
}

/// DARK IS WHAT WAKES IT — the shared gate behind `owlbear.dozing` and `blinkbat.dozing`. A blow outranks the hour the way it outranks blindness; ORDERS outrank it outright.
pub fn dozing(self: anytype, nightAt: f32) bool {
    if (self.post.idles()) return false;
    return self.sky.night < nightAt and !self.leash.roused();
}

pub const Leash = struct {
    passive: bool = false,
    win: Win = .{},
    sinceCombat: f32 = mathx.LONG_AGO,
    sinceSeen: f32 = 0,
    provoked: f32 = 0,
    rouseLeft: f32 = 0,
    breakLeft: f32 = 0,
    engagedLeft: f32 = 0,
    returning: bool = false,
        /// HOW MUCH OF ITS RING IT CAN SEE OVER (`game.markHour`, off `sightShare`). Rides the leash for the reason `win` does: `sensedDist` already has this struct in hand.
    sight: f32 = 1,
    /// Whether the rig has ever run its chain (`foe.posed`); nothing else may write it.
    posedOnce: bool = false,

    /// Per frame, BEFORE the state machine decides anything. BOTH RANGES ARE MEASURED FROM THE POST — `out` for the creature, `heroOut` for the hero.
    pub fn tick(self: *Leash, dt: f32, out: f32, heroOut: f32, aggroR: f32) void {
        self.sinceCombat += dt;
        self.sinceSeen += dt;
        self.provoked = mathx.maxF(0, self.provoked - PROVOKE_DECAY * dt);
        self.rouseLeft = mathx.maxF(0, self.rouseLeft - dt);
        self.breakLeft = mathx.maxF(0, self.breakLeft - dt);
        self.engagedLeft = mathx.maxF(0, self.engagedLeft - dt);
        if (self.breakLeft > 0) {
            self.returning = false;
            return;
        }
        if (self.returning) {
            if (out <= LEASH_HOME_R) {
                self.returning = false;
            } else if (heroOut <= aggroR) {
                self.reengage();
            }
            return;
        }
        if (self.engagedLeft > 0) return;
        if (out > leashR(aggroR) and heroOut > aggroR and self.sinceCombat >= LEASH_CALM) self.returning = true;
    }

    pub fn noteCombat(self: *Leash) void {
        self.sinceCombat = 0;
    }

    pub fn noteSeen(self: *Leash) void {
        self.sinceSeen = 0;
    }

    pub fn blindNow(self: *Leash) void {
        self.sinceSeen = mathx.LONG_AGO;
    }

    pub fn blind(self: *const Leash) bool {
        return self.sinceSeen > SIGHT_MEMORY and !self.roused();
    }

    pub fn call(self: *Leash) void {
        self.noteCombat();
        self.rouseLeft = PROVOKE_ROUSE;
        self.reengage();
    }

    pub fn provoke(self: *Leash) void {
        self.call();
        self.provoked += PROVOKE_PER_HIT;
        if (self.provoked >= PROVOKE_BREAK) self.breakLeft = PROVOKE_HOLD;
    }

    fn reengage(self: *Leash) void {
        self.returning = false;
        self.engagedLeft = REENGAGE_HOLD;
    }

    pub fn goingHome(self: *const Leash) bool {
        return self.returning;
    }

    pub fn roused(self: *const Leash) bool {
        return self.breakLeft > 0 or self.rouseLeft > 0;
    }
};

pub fn sensedDist(l: *const Leash, real: f32, aggroR: f32) f32 {
    if (l.win.shut()) return mathx.LONG_AGO;
    if (l.passive and !l.roused()) return mathx.LONG_AGO;
    if (l.blind()) return mathx.LONG_AGO;
    if (l.goingHome()) return mathx.LONG_AGO;
    if (l.roused()) return mathx.minF(real, aggroR);
    if (real > aggroR * l.sight) return mathx.LONG_AGO;
    return real;
}

test "THE DARK NARROWS THE RING IT IS MEASURED AGAINST, and a flame on the body hands it back" {
    const R: f32 = 24.0;
    var l = Leash{};
    const dark = sightShare(1, 0);
    const at = R * dark;

    try std.testing.expectEqual(@as(f32, 1), l.sight);
    try std.testing.expectEqual(R - 1.0, sensedDist(&l, R - 1.0, R));

    l.sight = dark;
    try std.testing.expectEqual(at - 0.1, sensedDist(&l, at - 0.1, R));
    try std.testing.expectEqual(mathx.LONG_AGO, sensedDist(&l, at + 0.1, R));

    l.sight = sightShare(1, SHY_ON);
    try std.testing.expect(sensedDist(&l, at + 0.1, R) < mathx.LONG_AGO);
    l.sight = sightShare(1, 1);
    try std.testing.expectEqual(R - 0.1, sensedDist(&l, R - 0.1, R));

    l.sight = dark;
    l.provoke();
    try std.testing.expectEqual(R, sensedDist(&l, R * 4, R));

    std.debug.print("\n  aggro ring on a {d:.0} m creature: {d:.2} m at noon, {d:.2} m at midnight, {d:.2} m in the wick\n", .{ R, R * sightShare(0, 0), at, R * sightShare(1, 1) });
}

/// A `call` and not a `provoke` (see `Leash.call`). The radius is the SOUND's, so it is measured from where the noise was made and not from the creature that made it.
pub fn rouseWithin(foes: anytype, at: rl.Vector3, r: f32) u32 {
    var n: u32 = 0;
    for (foes) |*f| {
        if (!present(f)) continue;
        if (mathx.distXZ(f.pos, at) > r) continue;
        f.leash.call();
        n += 1;
    }
    return n;
}

pub fn tickLeash(l: *Leash, dt: f32, at: rl.Vector3, home: rl.Vector3, hero: rl.Vector3, aggroR: f32) void {
    l.tick(dt, mathx.distXZ(at, home), mathx.distXZ(home, hero), aggroR);
}

/// …AND A FIXTURE'S: it is always at its post, so `out` is 0 and the tether only asks whether HE left.
pub fn tickFixedLeash(l: *Leash, dt: f32, home: rl.Vector3, hero: rl.Vector3, aggroR: f32) void {
    l.tick(dt, 0, mathx.distXZ(home, hero), aggroR);
}

pub fn senseHero(l: *const Leash, at: rl.Vector3, hero: rl.Vector3, aggroR: f32) f32 {
    return sensedDist(l, mathx.distXZ(at, hero), aggroR);
}

/// Metres of GROUND between two bodies over which a melee reach is refused, both ways. Under the shipped lattice's `wf.cliffMinDrop` (2.1 m), so nothing at the foot of a painted face reaches the lip; over any bank a walk climbs.
pub const REACH_RISE: f32 = 2.0;

/// The gate every melee bill owes, cone or not: a stroke tested on XZ alone reached a man on the lip over its head.
pub fn acrossDrop(pos: rl.Vector3, at: rl.Vector3) bool {
    return @abs(pos.y - at.y) > REACH_RISE;
}

pub fn inFront(pos: rl.Vector3, facing: f32, at: rl.Vector3, reach: f32, dot: f32) bool {
    const d = mathx.distXZ(pos, at);
    if (d > reach or acrossDrop(pos, at)) return false;
    if (d <= POINT_BLANK) return true;
    const to = mathx.dirXZ(pos, at);
    const fwd = mathx.headingDir(facing);
    return to.x * fwd.x + to.z * fwd.z >= dot;
}

pub fn inArc(pos: rl.Vector3, facing: f32, at: rl.Vector3, reach: f32, arcDeg: f32) bool {
    if (mathx.distXZ(pos, at) > reach or acrossDrop(pos, at)) return false;
    const to = mathx.dirXZ(pos, at);
    if (mathx.lenXZ(to) < 1e-4) return true;
    return combat.withinArc(mathx.headingXZ(to), facing, arcDeg);
}

test "MELEE REACH IS REFUSED ACROSS A DROP — the same reach lands over a bank" {
    const fwd = mathx.headingDir(0);
    const flat = v3(fwd.x, 0, fwd.z);
    try std.testing.expect(inArc(mathx.zero3, 0, flat, 2.0, 90));
    try std.testing.expect(inFront(mathx.zero3, 0, flat, 2.0, 0.5));
    try std.testing.expect(inArc(mathx.zero3, 0, v3(fwd.x, REACH_RISE - 0.1, fwd.z), 2.0, 90));
    try std.testing.expect(!inArc(mathx.zero3, 0, v3(fwd.x, REACH_RISE + 0.1, fwd.z), 2.0, 90));
    try std.testing.expect(!inArc(mathx.zero3, 0, v3(fwd.x, -REACH_RISE - 0.1, fwd.z), 2.0, 90));
    try std.testing.expect(!inFront(mathx.zero3, 0, v3(fwd.x, REACH_RISE + 0.1, fwd.z), 2.0, 0.5));
}

pub fn faceToward(pos: rl.Vector3, facing: *f32, target: rl.Vector3, rate: f32, dt: f32) void {
    const d = mathx.dirXZ(pos, target);
    if (mathx.lenXZ(d) < 1e-3) return;
    facing.* = mathx.approachAngle(facing.*, mathx.headingXZ(d), rate * dt);
}

pub const Ai = wf.FoeAi;
pub const MAX_WP: usize = wf.MAX_WP;
pub const Wp = wf.Wp;

pub const ROAM_R: f32 = 9.0;
const ROAM_STEP_LO: f32 = 3.0;
/// Measured on the body's OWN travel: under `STALL_GO` metres in `STALL_BAIL` seconds and the way is not being made.
pub const STALL_BAIL: f32 = 1.2;
pub const STALL_GO: f32 = 0.35;
const DWELL_LO: f32 = 1.4;
const DWELL_HI: f32 = 5.0;
pub const ARRIVE: f32 = 1.1;

const PostOrders = struct {
    ai: Ai = .hold,
    home: rl.Vector3 = mathx.zero3,
    wp: [MAX_WP]Wp = [_]Wp{.{}} ** MAX_WP,
    nwp: u8 = 0,
};

pub const Post = struct {
    schedule: ?u8 = null,
    shift: ?u8 = null,
    base: PostOrders = .{},
    once: bool = false,
    returning: bool = false,
    passive: bool = false,
    ai: Ai = .hold,
    home: rl.Vector3 = mathx.zero3,
    wp: [MAX_WP]Wp = [_]Wp{.{}} ** MAX_WP,
    nwp: u8 = 0,
    leg: u8 = 0,
    back: bool = false,
    mark: rl.Vector3 = mathx.zero3,
    marked: bool = false,
    stall: f32 = 0,
    stallAt: rl.Vector3 = mathx.zero3,
    dwell: f32 = 0,
    rng: mathx.Rng = mathx.Rng.init(0x9051_11AA),

    pub fn arm(self: *Post, ai: Ai, home: rl.Vector3, pts: []const Wp, seed: f32) void {
        self.* = .{ .ai = ai, .home = home, .rng = fxStream(seed, 26417.0, 11) };
        for (pts, 0..) |p, i| {
            if (i >= MAX_WP) break;
            self.wp[i] = p;
            self.nwp = @intCast(i + 1);
        }
        self.base = .{ .ai = self.ai, .home = self.home, .wp = self.wp, .nwp = self.nwp };
    }

    pub fn setHour(self: *Post, m: *const wf.Map, hour: f32, at: rl.Vector3, busy: bool) void {
        const si = self.schedule orelse return;
        if (si >= m.nschedules or busy) return;
        const s = &m.schedules[si];
        const next = s.at(hour);
        if (next == self.shift) return;
        self.shift = next;
        self.leg = 0;
        self.back = false;
        self.marked = false;
        self.dwell = 0;
        self.once = false;
        self.returning = next == null;
        self.passive = false;
        const index = next orelse {
            self.ai = self.base.ai;
            self.home = self.base.home;
            self.wp = self.base.wp;
            self.nwp = self.base.nwp;
            return;
        };
        const slot = &s.slots[index];
        self.passive = slot.passive;
        self.ai = switch (slot.order) {
            .hold => if (slot.nwp > 0) .patrol else .hold,
            .travel, .patrol => .patrol,
            .roam => .roam,
            .roam_free => .roam_free,
        };
        self.home = if (slot.nwp > 0) v3(slot.wp[0].x, at.y, slot.wp[0].z) else at;
        self.nwp = if (slot.nwp > 0 and slot.order != .hold) slot.nwp - 1 else 0;
        for (0..self.nwp) |i| self.wp[i] = slot.wp[i + 1];
        // A patrol with one leg or none is a hold on its first point: left a patrol, `walkRoute` never set off and the tether fell back to the spawn pin.
        self.once = slot.order == .travel or slot.order == .hold or self.nwp == 0;
    }

    pub fn idles(self: *const Post) bool {
        return self.ai != .hold;
    }

    pub fn want(self: *Post, dt: f32, at: rl.Vector3) ?rl.Vector3 {
        switch (self.ai) {
            .hold => return null,
            .patrol => return self.walkRoute(at),
            .roam, .roam_free => {
                if (self.dwell > 0) {
                    self.dwell -= dt;
                    return null;
                }
                if (self.marked and mathx.distXZ(at, self.mark) > ARRIVE) {
                    // A random mark can land past a cliff, in deep water or off the edge; one the body has stopped closing on is given up.
                    self.stall += dt;
                    if (self.stall < STALL_BAIL) return self.mark;
                    const went = mathx.distXZ(self.stallAt, at);
                    self.stall = 0;
                    self.stallAt = at;
                    if (went >= STALL_GO) return self.mark;
                }
                if (self.marked) {
                    self.marked = false;
                    self.dwell = self.rng.range(DWELL_LO, DWELL_HI);
                    return null;
                }
                self.pick(at);
                return self.mark;
            },
        }
    }

    fn pick(self: *Post, at: rl.Vector3) void {
        const a = self.rng.angle();
        const d = self.rng.range(ROAM_STEP_LO, ROAM_R);
        const from = if (self.ai == .roam) self.home else at;
        self.mark = v3(from.x + mathx.cosf(a) * d, from.y, from.z + mathx.sinf(a) * d);
        self.marked = true;
        // One window of grace: the folk turn before they walk (`npc.TURN_GATE`), and a half-turn leaves 0.21 m of a first window's walk.
        self.stall = -STALL_BAIL;
        self.stallAt = at;
    }

    pub fn legHere(self: *const Post, fallback: rl.Vector3) rl.Vector3 {
        if (self.nwp == 0) return if (self.once) self.home else fallback;
        return self.legAt(self.leg);
    }

    fn legAt(self: *const Post, i: u8) rl.Vector3 {
        if (i == 0) return self.home;
        const w = self.wp[@min(i - 1, MAX_WP - 1)];
        return v3(w.x, self.home.y, w.z);
    }

    fn walkRoute(self: *Post, at: rl.Vector3) ?rl.Vector3 {
        if (self.nwp == 0 and !self.once) return null;
        const last: u8 = self.nwp;
        const target = self.legAt(self.leg);
        if (mathx.distXZ(at, target) > ARRIVE) return target;
        if (self.once and self.leg >= last) return null;
        if (self.back) {
            if (self.leg == 0) {
                self.back = false;
                self.leg = 1;
            } else self.leg -= 1;
        } else {
            if (self.leg >= last) {
                self.back = true;
                self.leg = last - 1;
            } else self.leg += 1;
        }
        return self.legAt(self.leg);
    }
};

pub const Nav = struct {
    dir: ?rl.Vector3 = null,
    side: f32 = 1,

    pub fn aim(self: *const Nav, from: rl.Vector3, want: rl.Vector3) rl.Vector3 {
        const d = self.dir orelse return want;
        return mathx.addV(from, d);
    }

    pub fn along(self: *const Nav, want: rl.Vector3) rl.Vector3 {
        return self.dir orelse want;
    }
};

test "SCHEDULE swaps orders without teleporting, finishes travel, and resumes its original patrol" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++
        \\schedule: rounds
        \\shift: 22 3 travel passive=1 wp=2,0 wp=8,0 wp=8,6
        \\shift: 6 12 patrol wp=-2,0 wp=-8,0
    );
    defer std.testing.allocator.destroy(m);
    var p = Post{};
    const home = mathx.zero3;
    p.arm(.patrol, home, &.{.{ .x = 0, .z = 10 }}, 0.3);
    p.schedule = 0;
    p.setHour(m, 12, home, false);
    try std.testing.expectEqual(@as(?u8, null), p.shift);
    p.setHour(m, 23, home, false);
    try std.testing.expect(p.passive);
    try std.testing.expectEqualDeep(v3(2, 0, 0), p.want(0.1, home).?);
    try std.testing.expectEqualDeep(v3(8, 0, 0), p.want(0.1, v3(2, 0, 0)).?);
    try std.testing.expectEqualDeep(v3(8, 0, 6), p.want(0.1, v3(8, 0, 0)).?);
    try std.testing.expect(p.want(0.1, v3(8, 0, 6)) == null);
    p.setHour(m, 0, v3(8, 0, 6), false);
    try std.testing.expect(p.want(0.1, v3(8, 0, 6)) == null);
    p.setHour(m, 7, v3(8, 0, 6), true);
    try std.testing.expectEqual(@as(?u8, 0), p.shift);
    p.setHour(m, 7, v3(8, 0, 6), false);
    try std.testing.expectEqualDeep(v3(-2, 0, 0), p.want(0.1, v3(8, 0, 6)).?);
    try std.testing.expectEqualDeep(v3(-8, 0, 0), p.want(0.1, v3(-2, 0, 0)).?);
    try std.testing.expectEqualDeep(v3(-2, 0, 0), p.want(0.1, v3(-8, 0, 0)).?);
    p.setHour(m, 12, v3(-2, 0, 0), false);
    try std.testing.expectEqual(@as(?u8, null), p.shift);
    try std.testing.expect(!p.passive);
    try std.testing.expectEqual(Ai.patrol, p.ai);
    try std.testing.expectEqualDeep(home, p.want(0.1, v3(-2, 0, 0)).?);
    try std.testing.expectEqualDeep(v3(0, 0, 10), p.want(0.1, home).?);
    p.setHour(m, 23, home, false);
    try std.testing.expectEqualDeep(v3(2, 0, 0), p.want(0.1, home).?);
}

test "SCHEDULE a single destination holds there, an empty route stays put, and peaceful bodies defend themselves" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++
        \\schedule: walk
        \\shift: 0 6 hold wp=12,4
        \\shift: 6 12 travel
    );
    defer std.testing.allocator.destroy(m);
    var p = Post{};
    p.arm(.hold, mathx.zero3, &.{}, 0);
    p.schedule = 0;
    p.setHour(m, 0, mathx.zero3, false);
    try std.testing.expectEqualDeep(v3(12, 0, 4), p.want(0.1, mathx.zero3).?);
    try std.testing.expectEqualDeep(v3(12, 0, 4), p.legHere(mathx.zero3));
    try std.testing.expect(p.want(0.1, v3(12, 0, 4)) == null);
    p.setHour(m, 7, v3(12, 0, 4), false);
    try std.testing.expect(p.want(0.1, v3(12, 0, 4)) == null);
    var l = Leash{ .passive = true };
    try std.testing.expect(sensedDist(&l, 1, 10) > 10);
    l.provoke();
    try std.testing.expect(sensedDist(&l, 1, 10) <= 10);
}

test "SCHEDULE a patrol short of two points holds on the one it has, and tethers there" {
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++
        \\schedule: lone
        \\shift: 0 12 patrol wp=-6,2
        \\shift: 12 0 patrol
    );
    defer std.testing.allocator.destroy(m);
    var p = Post{};
    p.arm(.hold, mathx.zero3, &.{}, 0);
    p.schedule = 0;
    p.setHour(m, 1, mathx.zero3, false);
    try std.testing.expectEqualDeep(v3(-6, 0, 2), p.want(0.1, mathx.zero3).?);
    try std.testing.expectEqualDeep(v3(-6, 0, 2), p.legHere(mathx.zero3));
    try std.testing.expect(p.want(0.1, v3(-6, 0, 2)) == null);
    const at = v3(-6, 0, 2);
    p.setHour(m, 13, at, false);
    try std.testing.expect(p.want(0.1, at) == null);
    try std.testing.expectEqualDeep(at, p.legHere(mathx.zero3));
}

test "SCHEDULE real walkers use their normal gait, follow bends and stop at the authored destination" {
    const Hollow = @import("hollow.zig").Hollow;
    const Shade = @import("shade.zig").Shade;
    const m = try wf.testMap(std.testing.allocator, wf.TEST_HEAD ++
        \\schedule: rounds
        \\shift: 22 3 travel passive=1 wp=0,0 wp=8,0 wp=8,6
        \\foe: tolling_hollow 0 0 0 1 0.3 schedule=rounds
        \\foe: shade 0 0 0 1 0.3 schedule=rounds
    );
    defer std.testing.allocator.destroy(m);
    inline for (.{ Hollow, Shade }, .{ wf.FoeKind.tolling_hollow, wf.FoeKind.shade }) |T, kind| {
        var row: [1]T = undefined;
        var n: usize = 0;
        resetGroup(T, &row, &n, m, kind);
        try std.testing.expectEqual(@as(usize, 1), n);
        const f = &row[0];
        try std.testing.expectEqual(@as(?u8, 0), f.post.schedule);
        f.post.setHour(m, 23, f.pos, false);
        f.leash.passive = f.post.passive;
        for (0..1800) |_| {
            _ = f.update(1.0 / 60.0, v3(0, 0, 250), 300, .{});
        }
        try std.testing.expect(mathx.distXZ(f.pos, v3(8, 0, 6)) <= ARRIVE + 0.1);
        const at = f.pos;
        for (0..120) |_| _ = f.update(1.0 / 60.0, v3(0, 0, 250), 300, .{});
        try std.testing.expect(mathx.distXZ(f.pos, at) < 0.1);
    }
}

test "AN UNSTAMPED WAY CHANGES NOTHING — steering is a bend on a refused heading, never a layer on top of one" {
    const at = mathx.ground(0, 0);
    const want = mathx.ground(0, 10);
    var n = Nav{};
    try std.testing.expectApproxEqAbs(@as(f32, 0), mathx.distXZ(want, n.aim(at, want)), 1e-6);
    const straight = mathx.dirXZ(at, want);
    try std.testing.expectApproxEqAbs(@as(f32, 0), mathx.distXZ(straight, n.along(straight)), 1e-6);
    n.dir = v3(1, 0, 0);
    try std.testing.expectApproxEqAbs(@as(f32, 0), mathx.distXZ(mathx.ground(1, 0), n.aim(at, want)), 1e-6);
    try std.testing.expectApproxEqAbs(mathx.headingXZ(n.dir.?), mathx.headingXZ(mathx.dirXZ(at, n.aim(at, want))), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1), n.along(straight).x, 1e-6);
}

pub const SENSE_SMOOTH: f32 = 6.0;
pub const PRESSURE_HALFLIFE: f32 = 3.2;

pub const Sense = struct {
    bearingWas: f32 = 0,
    circleRate: f32 = 0,
    hurtHere: f32 = 0,
    stood: rl.Vector3 = mathx.zero3,

    pub fn tick(self: *Sense, dt: f32, at: rl.Vector3, bearing: f32, spanR: f32, settled: bool) void {
        const rate = @abs(mathx.wrapPi(bearing - self.bearingWas)) / mathx.maxF(dt, 1e-4);
        self.bearingWas = bearing;
        if (settled) self.circleRate = mathx.approach(self.circleRate, rate, dt * SENSE_SMOOTH);
        if (mathx.distXZ(at, self.stood) > spanR) {
            self.stood = at;
            self.hurtHere = 0;
            return;
        }
        self.hurtHere *= @exp2(-dt / PRESSURE_HALFLIFE);
    }

    pub fn hurt(self: *Sense, dmg: f32) void {
        self.hurtHere += mathx.maxF(dmg, 0);
    }

    pub fn circling(self: *const Sense, rate: f32) bool {
        return self.circleRate > rate;
    }

    pub fn pressed(self: *const Sense, maxHp: f32, share: f32) bool {
        return self.hurtHere >= mathx.maxF(maxHp, 1) * share;
    }
};

test "PRESSURE IS PER SPOT: damage banked where it USED to stand is not a reason to leave where it is now" {
    var s = Sense{};
    const dt = 1.0 / 60.0;
    const here = mathx.ground(0, 0);
    s.tick(dt, here, 0, 0.5, true);
    s.hurt(40);
    try std.testing.expect(s.pressed(100, 0.3));
    var k: i32 = 0;
    while (k < 30) : (k += 1) s.tick(dt, here, 0, 0.5, true);
    try std.testing.expect(s.hurtHere > 0);
    s.tick(dt, mathx.ground(0, 3.0), 0, 0.5, true);
    try std.testing.expect(!s.pressed(100, 0.3));
    try std.testing.expectApproxEqAbs(@as(f32, 0), s.hurtHere, 1e-6);
}

test "IT DOES NOT READ ITS OWN TRAVEL AS AN ORBIT" {
    var s = Sense{};
    const dt = 1.0 / 60.0;
    const at = mathx.ground(0, 0);
    var k: i32 = 0;
    var b: f32 = 0;
    while (k < 40) : (k += 1) {
        b += 0.05;
        s.tick(dt, at, b, 0.5, false);
    }
    try std.testing.expect(!s.circling(0.45));
    k = 0;
    while (k < 60) : (k += 1) {
        b += 0.05;
        s.tick(dt, at, b, 0.5, true);
    }
    try std.testing.expect(s.circling(0.45));
}

pub const HIT_PARTS: f32 = 1.5;

pub fn hitParts(n: i32) i32 {
    return @intFromFloat(@round(@as(f32, @floatFromInt(n)) * HIT_PARTS));
}

pub fn flashFrac(flash: f32) f32 {
    return mathx.clampF(flash / FLASH_DUR, 0, 1);
}

/// …AND THE DRAIN THAT GOES WITH IT: `FLASH_DUR` is a DURATION, so only a decay of 1.0/s makes it one.
pub fn fadeFlash(flash: *f32, dt: f32) void {
    flash.* = mathx.maxF(0, flash.* - dt);
}

/// `h` metres of ITS OWN SCALE above the ground under it, plus this frame's `lift`. **EVERY WORLD POINT ON AN ACTOR IS MEASURED FROM `pos.y`** — off the datum, a foe on a bank keeps its bar down in the field.
pub fn bodyPoint(pos: rl.Vector3, h: f32, scale: f32, lift: f32) rl.Vector3 {
    return v3(pos.x, pos.y + h * scale + lift, pos.z);
}

/// `at` is in the BONE's own frame, which already carries the rig's scale, the facing and `pos`; every `spawn` poses before it returns, so the matrix is never undefined.
pub fn markOn(bone: rl.Matrix, at: rl.Vector3) rl.Vector3 {
    return rl.math.vector3Transform(at, bone);
}

pub fn restOnFloor(held: rl.Matrix, handle: rl.Vector3, end: rl.Vector3, floor: f32) rl.Matrix {
    const point = markOn(held, end);
    if (point.y >= floor) return held;
    const pivot = markOn(held, handle);
    const arm = mathx.subV(point, pivot);
    const reach = mathx.lenV(arm);
    const rise = mathx.clampF(floor - pivot.y, -reach, reach);
    const forward = if (@abs(held.m9) > 0.9 * mathx.lenV(mathx.v3(held.m8, held.m9, held.m10)))
        mathx.v3(held.m4, 0, held.m6)
    else
        mathx.v3(held.m8, 0, held.m10);
    const heading = mathx.normVOr(mathx.v3(arm.x, 0, arm.z), mathx.normV(forward));
    var direction = mathx.scaleV(heading, @sqrt(@max(0, reach * reach - rise * rise)));
    direction.y = rise;
    const frame = alongBone(held, mathx.subV(end, handle), direction, pivot);
    return mathx.mul(mathx.tr(-handle.x, -handle.y, -handle.z), frame);
}

test "the pole meets the floor without slipping in the hand or changing length" {
    const handle = mathx.v3(0.03, -0.08, 0.015);
    const tip = mathx.v3(0, -1, 0);
    const held = mathx.mul3(mathx.scaleM(1.7, 1.7, 1.7), mathx.rx(28), mathx.tr(3, 1, 4));
    const seated = restOnFloor(held, handle, tip, 0.2);
    const pouch = mathx.v3(0, 0, 1);
    const sling = restOnFloor(mathx.rx(90), mathx.zero3, pouch, -0.2);
    try std.testing.expectApproxEqAbs(@as(f32, -0.2), markOn(sling, pouch).y, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.2), markOn(seated, tip).y, 1e-5);
    try std.testing.expect(mathx.lenV(mathx.subV(markOn(seated, handle), markOn(held, handle))) < 1e-5);
    try std.testing.expectApproxEqAbs(mathx.lenV(mathx.subV(handle, tip)) * 1.7, mathx.lenV(mathx.subV(markOn(seated, handle), markOn(seated, tip))), 1e-5);
}

pub fn alongBone(base: rl.Matrix, local: rl.Vector3, direction: rl.Vector3, at: rl.Vector3) rl.Matrix {
    const from = mathx.normV(mathx.subV(markOn(base, local), markOn(base, mathx.zero3)));
    const turn = rl.math.quaternionToMatrix(rl.math.quaternionFromVector3ToVector3(from, mathx.normV(direction)));
    var orient = base;
    orient.m12 = 0;
    orient.m13 = 0;
    orient.m14 = 0;
    return mathx.mul3(orient, turn, mathx.tr(at.x, at.y, at.z));
}

pub fn strideOffset(phase: f32, strideLength: f32, lift: f32) rl.Vector3 {
    const p = @mod(phase, 1);
    const u = @max(0, 2 * p - 1);
    const travel = if (p < 0.5) 0.25 - p else u * u * (3 - 2 * u) - 0.5 * u - 0.25;
    const swing = mathx.sinf(std.math.pi * u);
    return v3(0, lift * swing * swing, travel * strideLength);
}

/// `off` METRES along `mathx.perpXZNeg(facing)`, lifted off the stand. Spelled out by hand, a flipped sign mirrors
/// that one creature's dust and nothing else.
pub fn asidePoint(base: rl.Vector3, facing: rl.Vector3, off: f32, lift: f32) rl.Vector3 {
    const n = mathx.perpXZNeg(facing);
    return v3(base.x + n.x * off, base.y + lift, base.z + n.z * off);
}

/// `advanceGait` only ever advances `phase` and wraps it at 1, so a half-cycle boundary is a change of
/// `floor(phase * 2)` — 0.5 and the wrap past 0 in one test.
pub fn halfCycleCrossed(prev: f32, phase: f32) bool {
    return @floor(phase * 2.0) != @floor(prev * 2.0);
}

/// Gathered into the flat array `SpringBank.chase` wants, and scattered back. Kept as a PAIR so a creature cannot name
/// its channels for the gather and hand-roll the scatter over a different list.
pub fn poseChannels(self: anytype, comptime FIELDS: anytype) [FIELDS.len]f32 {
    var values: [FIELDS.len]f32 = undefined;
    inline for (FIELDS, 0..) |field, i| values[i] = @field(self, field);
    return values;
}

pub fn applyPoseChannels(self: anytype, comptime FIELDS: anytype, values: [FIELDS.len]f32) void {
    inline for (FIELDS, 0..) |field, i| @field(self, field) = values[i];
}

/// Hung off the ROOT: the sway trails the stride by 0.9 rad and rides the lean rather than sitting beside it.
pub fn hemXform(root: rl.Matrix, lean: f32, phase: f32, moving: f32, sway: f32) rl.Matrix {
    const swayLag = sway * mathx.sinf(std.math.tau * phase - 0.9) * moving;
    return mathx.mul(mathx.mul(mathx.rx(lean), mathx.rz(swayLag)), root);
}

pub fn floorDrape(drape: rl.Matrix, floor: f32, drop: f32, radius: f32) rl.Matrix {
    const depth = drop * drape.m5 + radius * @sqrt(drape.m1 * drape.m1 + drape.m9 * drape.m9);
    if (depth <= drape.m13 - floor or depth <= 0) return drape;
    const k = mathx.clampF((drape.m13 - floor) / depth, 0.05, 1);
    var m = drape;
    m.m1 *= k;
    m.m5 *= k;
    m.m9 *= k;
    return m;
}

test "a fallen hem keeps its waist and lateral sweep while the low edge meets the floor" {
    const tilted = mathx.mul3(mathx.rx(24), mathx.rz(-14), mathx.tr(3, 1.3, -2));
    const laid = floorDrape(tilted, 1, 0.93, 0.41);
    var low: f32 = 100;
    for (0..128) |i| {
        const a = @as(f32, @floatFromInt(i)) * std.math.tau / 128;
        const edge = mathx.v3(0.41 * @cos(a), -0.93, 0.41 * @sin(a));
        const point = markOn(laid, edge);
        try std.testing.expectApproxEqAbs(markOn(tilted, edge).x, point.x, 1e-5);
        try std.testing.expectApproxEqAbs(markOn(tilted, edge).z, point.z, 1e-5);
        low = @min(low, point.y);
    }
    try std.testing.expectApproxEqAbs(@as(f32, 1), low, 0.0001);
    try std.testing.expectEqual(tilted.m13, laid.m13);
}

/// ONE MESH PER BONE OFF THE REST POSE, for a rig whose whole body is built by index rather than part by part — the creature owes `buildBone` and nothing else.
pub fn boneMeshes(comptime N: usize, rest: [N]rl.Vector3, comptime buildBone: fn (*gfx.Builder, usize, [N]rl.Vector3) void) [N]rl.Mesh {
    var mesh: [N]rl.Mesh = undefined;
    for (0..N) |i| {
        var b = gfx.Builder.figure();
        buildBone(&b, i, rest);
        mesh[i] = b.toMesh();
    }
    return mesh;
}

/// AN ELBOW BENDS ONE WAY, read off the POSED bones rather than the constants: the forearm's lean out of the upper arm's own line toward that
/// frame's +Z, the body's front. +1 is folded fully forward, 0 straight, anything NEGATIVE an arm bent behind the back.
pub fn elbowForward(xf: []const rl.Matrix, sh: usize, el: usize, wr: usize) f32 {
    const s = markOn(xf[sh], mathx.zero3);
    const e = markOn(xf[el], mathx.zero3);
    const w = markOn(xf[wr], mathx.zero3);
    const front = mathx.normVOr(mathx.subV(markOn(xf[sh], v3(0, 0, 1)), s), v3(0, 0, 1));
    const fore = mathx.subV(w, e);
    const len = mathx.lenV(fore);
    if (len < 1e-5) return 0;
    return mathx.dotV(fore, front) / len;
}

pub fn swingCurve(u: f32) f32 {
    return std.math.pow(f32, mathx.smoothstep(0, 1, u), 1.35);
}

/// ONE SIGNED STROKE CHANNEL: -1 cocked by `windK` of the wind, `swingCurve` to +1 through the strike, back to 0 over `settleK` of the recover.
pub fn strokeAmt(t: f32, wind: f32, windK: f32, drive: f32, recover: f32, settleK: f32) f32 {
    if (t < wind) return -mathx.smoothstep(0, wind * windK, t);
    const s = t - wind;
    if (s < drive) return mathx.lerpF(-1.0, 1.0, swingCurve(s / drive));
    return 1.0 - mathx.smoothstep(drive, drive + recover * settleK, s);
}

/// `t` is SECONDS since the stun began, not a share of it — the window is divided out HERE. Normalised at the call site the heavy reel only
/// reaches `u` 0.42 by the time the state ends, so the body stands at full reel on the frame it snaps back to idle.
pub fn stunCurve(t: f32, heavy: bool) f32 {
    const u = mathx.clampF(t / combat.foeStunDur(heavy), 0, 1);
    if (!heavy) return mathx.sinf(u * std.math.pi);
    return mathx.pulse(u, 0, 0.14, 0.74, 1.0);
}

pub const Push = struct { light: f32, heavy: f32 };

pub const Clock = struct { wind: f32, strike: f32, recover: f32 };

pub const StrokePose = struct {
    load: f32 = 0,
    drive: f32 = 0,

    pub fn chan(self: StrokePose) [2]f32 { return .{ self.load, self.drive }; }
};

pub fn strokePose(t: f32, clock: Clock) StrokePose {
    const Track = anim.Pose(StrokePose);
    const end = clock.wind + clock.strike;
    const keys = [_]Track.PoseKey{
        .{ .t = 0, .p = .{} },
        .{ .t = clock.wind * 0.62, .p = .{ .load = 0.88 } },
        .{ .t = clock.wind * 0.84, .p = .{ .load = 1 } },
        .{ .t = clock.wind, .p = .{ .load = 1 }, .ease = .hold },
        .{ .t = clock.wind + clock.strike * 0.55, .p = .{ .drive = 1 }, .ease = .accel },
        .{ .t = end + clock.recover * 0.12, .p = .{ .drive = 1.08 }, .ease = .decel },
        .{ .t = end + clock.recover * 0.65, .p = .{ .load = 0.06 } },
        .{ .t = end + clock.recover, .p = .{} },
    };
    const p = Track.sample(&keys, t);
    return .{ .load = p[0], .drive = p[1] };
}

pub const StrokeMotion = struct {
    bank: anim.SpringBank(4) = .{},
    body: f32 = 0,
    load: f32 = 0,
    drive: f32 = 0,
    reaction: f32 = 0,

    pub fn seat(self: *StrokeMotion, target: StrokePose, stun: f32) void {
        self.bank.seat(.{ target.drive - target.load, target.load, target.drive, stun });
        self.body = target.drive - target.load;
        self.load = target.load;
        self.drive = target.drive;
        self.reaction = stun;
    }

    pub fn tick(self: *StrokeMotion, target: StrokePose, stun: f32, dt: f32) void {
        var channels = [_]f32{ target.drive - target.load, target.load, target.drive, stun };
        self.bank.chase(&channels, 6500, 0.72, 0.82, dt);
        self.body = channels[0];
        self.load = @max(0, channels[1]);
        self.drive = @max(0, channels[2]);
        self.reaction = channels[3];
    }
};

pub fn recoilPose(t: f32, heavy: bool) f32 {
    const end = combat.foeStunDur(heavy);
    const keys = [_]anim.Key{
        .{ .t = 0, .v = 0 },
        .{ .t = 0.09, .v = if (heavy) 1.25 else 1, .ease = .decel },
        .{ .t = 0.23, .v = if (heavy) 0.88 else 0.58 },
        .{ .t = end * 0.63, .v = if (heavy) 0.80 else 0.30 },
        .{ .t = end * 0.90, .v = -0.08 },
        .{ .t = end, .v = 0 },
    };
    return anim.keyAt(&keys, t);
}

/// THE BONE FAMILY'S, in the stun's OWN time rather than in seconds: the heavy hangs at the top twice as long as the light before it drops through.
pub fn boneRecoil(t: f32, heavy: bool) f32 {
    const keys = [_]anim.Key{
        .{ .t = 0, .v = 0 },
        .{ .t = if (heavy) 0.14 else 0.18, .v = 1, .ease = .decel },
        .{ .t = if (heavy) 0.55 else 0.36, .v = 0.92 },
        .{ .t = if (heavy) 0.86 else 0.78, .v = -0.14 },
        .{ .t = 1, .v = 0 },
    };
    return anim.keyAt(&keys, t / combat.foeStunDur(heavy));
}

/// WHICH STUN IS RUNNING AND HOW FAR INTO IT, so a body names only its SHAPE (`stunCurve`, `recoilPose`, `boneRecoil`).
pub fn stunShape(self: anytype, comptime shape: fn (f32, bool) f32) f32 {
    return switch (self.state) {
        .stunlight => shape(self.t, false),
        .stunheavy => shape(self.t, true),
        else => 0,
    };
}

/// `stunShape`'s GUARD ON ITS OWN. The EXTRA state stays the creature's (the bat's `.repelled`, the shieldman's `.guardbreak`), and so does whether death staggers at all.
pub fn inStun(self: anytype) bool {
    return self.state == .stunlight or self.state == .stunheavy;
}

/// A BLOW ON THE MAN IS THE SAME THREE LINES WHATEVER SHAPE CAUGHT HIM — the blow, the one-hit latch, the leash stamp. The GATE is the move's own.
pub fn bill(self: anytype, hit: combat.Hit) void {
    self.heroHit = hit;
    self.heroLatch = true;
    self.leash.noteCombat();
}

/// …AND THE ORDINARY GATE IS A FRONTAL CONE. `reach` is measured from the quarry's HIDE (`hurtReach`), so how a scaled body's band tracks it
/// stays the creature's own statement. Hands back whether it billed.
pub fn billFront(self: anytype, quarry: rl.Vector3, reach: f32, frontDot: f32, hit: combat.Hit) bool {
    if (self.heroLatch) return false;
    if (!inFront(self.pos, self.facing, quarry, reach, frontDot)) return false;
    bill(self, hit);
    return true;
}

/// The stroke's own seconds-to-impact while the catch window stands on it, `null` otherwise; `until` is shaped the way
/// `caught` takes it because `toImpact` is private to each creature. The seconds come back because `ogre` spends them
/// on it (`DRIVE_SPEED * left`).
pub fn parryOpen(self: anytype, until: ?f32) ?f32 {
    const left = until orelse return null;
    return if (self.parry.window(left)) left else null;
}

/// WHAT A CAUGHT BLOW COSTS: whether the catch BROKE THE STANCE. `combat.PARRY_HIT` is stance and nothing else — `raw()` and `poise` are both
/// pinned at 0 in `combat` — so a catch can never resolve as a death.
/// Every caller reels the body either way, so a catch that left the stance standing starts the LIGHT clock `Vitals.hit` did not: left
/// unstarted, the punish swings poured poise into a body already reeling and flinched it again.
pub fn parryBroke(self: anytype) bool {
    const broke = self.vit.hit(combat.PARRY_HIT) == .heavy;
    if (!broke) self.vit.beginStun(.light);
    return broke;
}

/// A STAGGER THAT DID NOT COME THROUGH `Vitals.hit` (a stun or sleep proc) starts its clock here, and only if the body TOOK it — a floored or
/// disguised body refuses the state, and a clock without the state would refuse every blow's poise while it lay there.
pub fn staggerFrom(self: anytype, heavy: bool) void {
    self.stagger(heavy);
    if (self.staggered()) self.vit.beginStun(if (heavy) .heavy else .light);
}

/// A stun ends on the creature's own clock and never while it SLEEPS: the sleep row holds a body down until it is struck (`Vitals.tick`
/// keeps it reeling that long), and one stood up at 2.4 s fought on with no blow able to flinch it.
pub fn stunOver(self: anytype, heavy: bool) bool {
    return self.t >= combat.foeStunDur(heavy) and !self.vit.asleep();
}

pub fn catchMelee(self: anytype, reach: f32, frontDot: f32, until: ?f32) bool {
    return catchAimed(self, reach, inFront(self.pos, self.facing, self.parry.at, reach, frontDot), until);
}

/// `catchMelee` for a stroke whose bill is not a frontal cone: `aimed` is the stroke's own test of where he stands.
pub fn catchAimed(self: anytype, reach: f32, aimed: bool, until: ?f32) bool {
    if (!caught(self, reach, if (self.heroLatch or !aimed) null else until, null)) return false;
    self.stagger(parryBroke(self));
    return true;
}

pub fn moveClock(row: anytype) Clock {
    return .{ .wind = row.windDur, .strike = row.strikeDur, .recover = row.recoverDur };
}

pub fn hullTouches(xf: rl.Matrix, center: rl.Vector3, radii: rl.Vector3, a: rl.Vector3, b: rl.Vector3, radius: f32) bool {
    const inverse = rl.math.matrixInvert(xf);
    const axis = v3(@sqrt(xf.m0 * xf.m0 + xf.m1 * xf.m1 + xf.m2 * xf.m2), @sqrt(xf.m4 * xf.m4 + xf.m5 * xf.m5 + xf.m6 * xf.m6), @sqrt(xf.m8 * xf.m8 + xf.m9 * xf.m9 + xf.m10 * xf.m10));
    const r = mathx.addV(radii, v3(radius / axis.x, radius / axis.y, radius / axis.z));
    const la = mathx.subV(markOn(inverse, a), center);
    const lb = mathx.subV(markOn(inverse, b), center);
    const p = mathx.closestOnSegV(mathx.zero3, v3(la.x / r.x, la.y / r.y, la.z / r.z), v3(lb.x / r.x, lb.y / r.y, lb.z / r.z));
    return mathx.dotV(p, p) <= 1;
}
/// One ellipsoid of a body's hull set, in its bone's local space — what `hullTouches` and `hullHalfY` are both asked about.
pub const Hull = struct { bone: usize, center: rl.Vector3, radii: rl.Vector3 };

/// Half the world-space HEIGHT of one `hullTouches` ellipsoid under its bone: the support of `radii` along +Y, which is the second column of the transform weighted by each radius. Add it to the hull's centre for a crown, subtract it for a sole.
pub fn hullHalfY(xf: rl.Matrix, radii: rl.Vector3) f32 {
    return @sqrt(radii.x * radii.x * xf.m1 * xf.m1 + radii.y * radii.y * xf.m5 * xf.m5 + radii.z * radii.z * xf.m9 * xf.m9);
}

pub fn hullsTouch(xf: []const rl.Matrix, hulls: []const Hull, a: rl.Vector3, b: rl.Vector3, radius: f32) bool {
    for (hulls) |hull| {
        if (hullTouches(xf[hull.bone], hull.center, hull.radii, a, b, radius)) return true;
    }
    return false;
}

/// THE CROWN OFF THE POSED HULLS, never a stature fraction and never another creature's. Floored at the centre the caller hands over, so a rig of low hulls still answers above its middle.
pub fn hullsTop(center: rl.Vector3, xf: []const rl.Matrix, hulls: []const Hull) rl.Vector3 {
    var top = center;
    for (hulls) |hull| {
        const m = xf[hull.bone];
        top.y = @max(top.y, markOn(m, hull.center).y + hullHalfY(m, hull.radii));
    }
    return top;
}

/// THE SWING LATCH DROPS ON ANY FRAME THE BLADE IS NOT LIVE, so it is asked before a `tryHit` returns early: one that skipped `reached` while
/// rolling, sunk or blinked out kept the last swing's latch, and the next swing passed through the body and landed nothing.
pub fn idleLatch(self: anytype, blade: Blade) void {
    if (!blade.pierce and !blade.active) self.hitLatch = false;
}

pub fn reached(self: anytype, blade: Blade) ?Strike {
    if (offField(self) or !canStrike(&self.hitLatch, blade)) return null;
    const part = Part{ .center = self.centerWorld(), .r = self.hurtRadius() };
    const contact = strikeContact(part, blade) orelse return null;
    if (comptime @hasDecl(@TypeOf(self.*), "hullTouches")) {
        if (!self.hullTouches(blade.a, blade.b, blade.r) and !self.hullTouches(blade.a0, blade.b0, blade.r)) return null;
    }
    const s = landStrike(&self.vit, &self.hitLatch, part, blade, contact);
    noteStruck(self, blade, s);
    return s;
}

/// A PART is a sphere tested BEFORE the body's, on the body's own swing latch — so one swing lands on the rider or the host, never both. `vit` is whose pool the blow goes into: the host's for a head, the rider's own for a rider.
pub fn reachedPart(self: anytype, vit: *combat.Vitals, blade: Blade, part: Part) ?Strike {
    if (offField(self)) return null;
    const s = strikeAt(vit, &self.hitLatch, part, blade) orelse return null;
    noteStruck(self, blade, s);
    return s;
}

pub fn noteStruck(self: anytype, blade: Blade, s: Strike) void {
    self.leash.provoke();
    self.threat.hurtBy(blade.by, blade.hit.raw());
    if (blade.pierce and !blade.bearingless()) self.facing = mathx.headingXZ(mathx.scaleV(s.dir, -1));
}

pub fn wounded(self: anytype, s: Strike, blade: Blade, push: Push) bool {
    self.hits += 1;
    self.flash = FLASH_DUR;
    const heavy = blade.hit.heavy();
    self.shove = mathx.scaleV(s.dir, if (heavy) push.heavy else push.light);
    woundImpact(self, s, heavy);
    return heavy;
}

pub const HIT_FLASH = mathx.rgba(255, 244, 214, 235);
const HIT_HAZE = mathx.rgba(64, 52, 42, 92);

const WOUND_HAZE_HEAVY = 3;
const WOUND_HAZE_LIGHT = 2;
pub const WOUND_PARTS = 1 + WOUND_HAZE_HEAVY;

pub const Contact = enum { hit, block, parry };

pub fn contactFlash(pool: []Particle, head: *usize, at: rl.Vector3, dir: rl.Vector3, kind: Contact, scale: f32) void {
    const r: f32 = switch (kind) { .hit => 0.20, .block => 0.24, .parry => 0.48 };
    emitPart(pool, head, .{
        .p = at, .v = mathx.scaleV(dir, 0.35),
        .life = if (kind == .parry) 0.12 else 0.085,
        .r0 = r * scale, .r1 = r * scale * 0.20,
        .col = if (kind == .parry) mathx.rgba(255, 239, 174, 245) else HIT_FLASH,
        .style = .flash, .add = true,
    });
}

fn woundImpact(self: anytype, s: Strike, heavy: bool) void {
    if (comptime !@hasField(std.meta.Child(@TypeOf(self)), "parts")) return;
    contactFlash(&self.parts, &self.fxHead, s.contact, s.dir, .hit, self.scale * (if (heavy) @as(f32, 1.25) else 0.85));
    var i: usize = 0;
    const n: usize = if (heavy) WOUND_HAZE_HEAVY else WOUND_HAZE_LIGHT;
    while (i < n) : (i += 1) {
        emitPart(&self.parts, &self.fxHead, .{
            .p = mathx.addV(s.contact, mathx.scaleV(randomUnit(&self.fxRng), 0.06 * self.scale)),
            .v = v3(s.dir.x * self.fxRng.range(0.4, 0.9), self.fxRng.range(0.2, 0.6), s.dir.z * self.fxRng.range(0.4, 0.9)),
            .life = self.fxRng.range(0.45, 0.75),
            .r0 = 0.10 * self.scale,
            .r1 = 0.32 * self.scale,
            .col = HIT_HAZE,
            .grav = -0.25,
            .drag = 2.5,
            .style = .smoke,
        });
    }
}

pub fn randomUnit(rng: *mathx.Rng) rl.Vector3 {
    const z = rng.signed();
    const a = rng.range(0, std.math.tau);
    const r = @sqrt(mathx.maxF(0, 1.0 - z * z));
    return v3(r * mathx.cosf(a), z, r * mathx.sinf(a));
}

pub const Grip = struct {
    was: rl.Vector3,
    on: bool,
    killed: bool,
    downed: bool = false,

    pub fn hold(self: Grip, pos: *rl.Vector3) void {
        if (!self.on) return;
        pos.x = self.was.x;
        pos.z = self.was.z;
    }
};

pub fn canLeap(root: *const combat.Root) bool {
    return !root.held();
}

/// The re-ask at the launch: a root cast into the wind closes after the choose asked `canLeap`.
pub fn launchRefused(self: anytype, wind: f32, dt: f32) bool {
    return self.t >= wind and self.t - dt < wind and !canLeap(&self.root);
}

pub fn grip(root: *combat.Root, chill: *combat.Chill, vit: *combat.Vitals, dt: f32, at: rl.Vector3) Grip {
    const on = root.held();
    const bitten = if (root.tick(dt)) |bite| vit.drip(bite) == .death else false;
    const frozen = if (chill.tick(dt)) |bite| vit.drip(bite) == .death else false;
    const rotted = vit.tickAils(dt);
    if (vit.ailProcced(.chill)) chill.touch();
    return .{ .was = at, .on = on, .killed = bitten or frozen or rotted, .downed = !vit.dead and (vit.ailProcced(.stun) or vit.ailProcced(.sleep)) };
}

pub fn gripAndReact(self: anytype, dt: f32, comptime onDeath: fn (@TypeOf(self)) void) Grip {
    const held = grip(&self.root, &self.chill, &self.vit, dt, self.pos);
    if (held.killed) onDeath(self);
    if (held.downed) staggerFrom(self, true);
    return held;
}

pub const Parry = struct {
    live: bool = false,
    active: bool = false,
    sweep: f32 = 1,
    at: rl.Vector3 = mathx.zero3,
    facing: f32 = 0,
    arc: f32 = combat.GUARD_ARC,
    pending: ?struct { reach: f32, left: f32 } = null,

    pub fn catches(self: *const Parry, at: rl.Vector3, radius: f32) bool {
        if (!self.live) return false;
        return inArc(self.at, self.facing, at, radius, self.arc);
    }

    pub fn reach(self: *const Parry) ?f32 {
        return if (self.pending) |p| p.reach else null;
    }

    pub fn window(self: *const Parry, left: f32) bool {
        return inParryWindow(left) or (self.live and left < 0 and left >= -CONTACT_FRAME);
    }

    // Timing earns the catch; the moving blow delivers it. No attack clock is changed.
    pub fn contact(self: *Parry, from: rl.Vector3, radius: f32, until: ?f32, touching: ?bool) bool {
        const left = until orelse {
            self.pending = null;
            return false;
        };
        if (self.pending) |p| {
            if (left > p.left + 0.001 or left < -PARRY_LEAD) self.pending = null;
        }
        if (!(self.live or self.active) or !inArc(self.at, self.facing, from, radius, self.arc)) {
            self.pending = null;
            return false;
        }
        const arrives = if (touching) |hit| hit else left <= 0 and left >= -CONTACT_FRAME;
        if (self.live and (inParryWindow(left) or arrives)) self.pending = .{ .reach = radius, .left = left };
        if (self.pending == null) return false;
        self.pending.?.left = left;
        if (!arrives) return false;
        self.pending = null;
        return true;
    }
};

/// A blow billed on an EARLIER frame has landed, and `contact`'s arrival frame would still catch it; one billed THIS frame the catch voids.
pub fn caught(self: anytype, reach: f32, until: ?f32, touching: ?bool) bool {
    const T = @TypeOf(self.*);
    const latch: ?[]const u8 = comptime if (!@hasField(T, "heroHit")) null else if (@hasField(T, "heroLatch")) "heroLatch" else if (@hasField(T, "dealt")) "dealt" else null;
    const open = if (comptime latch != null)
        (if (@field(self, latch.?) and self.heroHit == null) null else until)
    else
        until;
    if (!self.parry.contact(self.pos, reach, open, touching)) return false;
    self.parried = true;
    self.flash = FLASH_DUR;
    self.leash.noteCombat();
    if (comptime @hasField(@TypeOf(self.*), "heroHit")) self.heroHit = null;
    if (comptime @hasField(@TypeOf(self.*), "deflect")) self.deflect.kick(self.parry.sweep);
    return true;
}

pub const Deflect = struct {
    spring: anim.Spring = .{},

    pub fn kick(self: *Deflect, side: f32) void {
        self.spring.vel += 52 * side;
    }

    pub fn tick(self: *Deflect, dt: f32) void {
        _ = self.spring.step(0, 650, 0.48, dt);
    }
};

test "parry timing waits for contact and survives the shield's active window" {
    const from = v3(0, 0, 1.5);
    for ([_]f32{ 30, 60, 144 }) |hz| {
        var p = Parry{ .live = true, .active = true };
        var left: f32 = PARRY_LEAD * 0.8;
        try std.testing.expect(!p.contact(from, 2, left, false));
        p.live = false;
        while (left > 0) {
            try std.testing.expect(!p.contact(from, 2, left, false));
            left -= 1 / hz;
        }
        try std.testing.expect(p.contact(from, 2, left, true));
        try std.testing.expect(!p.contact(from, 2, left, true));
    }
}

test "parry reservations expire on interruption, a new move, lost facing or lost reach" {
    const from = v3(0, 0, 1.5);
    for (0..5) |mode| {
        var p = Parry{ .live = true, .active = true };
        try std.testing.expect(!p.contact(from, 2, 0.12, false));
        p.live = false;
        var left: ?f32 = 0;
        switch (mode) {
            0 => left = null,
            1 => left = 0.7,
            2 => p.active = false,
            3 => p.facing = std.math.pi,
            else => p.at.z = -8,
        }
        try std.testing.expect(!p.contact(from, 2, left, false));
        p.active = true;
        p.facing = 0;
        p.at = mathx.zero3;
        try std.testing.expect(!p.contact(from, 2, 0, true));
    }
    var early = Parry{ .live = true, .active = true };
    try std.testing.expect(!early.contact(from, 2, PARRY_LEAD + 0.1, false));
    early.live = false;
    try std.testing.expect(!early.contact(from, 2, 0, true));
}

test "A CATCH CANNOT COME AFTER THE BLOW LANDED — a shield up the frame after the bill catches nothing, the bill's own frame still does" {
    const Body = struct {
        parry: Parry = .{ .live = true, .active = true },
        pos: rl.Vector3 = v3(0, 0, 1.5),
        heroLatch: bool = false,
        heroHit: ?combat.Hit = null,
        parried: bool = false,
        flash: f32 = 0,
        leash: Leash = .{},
    };
    var late = Body{ .heroLatch = true };
    try std.testing.expect(!caught(&late, 2, -0.01, null));
    var same = Body{ .heroLatch = true, .heroHit = .{ .dmg = 10 } };
    try std.testing.expect(caught(&same, 2, -0.01, null));
    try std.testing.expect(same.heroHit == null);
}

test "parry deflection moves continuously, overshoots and settles at every frame rate" {
    for ([_]f32{ 30, 60, 144 }) |hz| {
        var d = Deflect{};
        d.kick(1);
        try std.testing.expectEqual(@as(f32, 0), d.spring.v);
        var peak: f32 = 0;
        var low: f32 = 0;
        for (0..@as(usize, @intFromFloat(hz))) |_| {
            d.tick(1 / hz);
            peak = @max(peak, d.spring.v);
            low = @min(low, d.spring.v);
        }
        try std.testing.expect(peak > 0.8 and peak < 1.4);
        try std.testing.expect(low < -0.05);
        try std.testing.expect(@abs(d.spring.v) < 0.001);
    }
}

/// Stamped every frame (`game.markWade`) — only `game.zig` sees the creature and `env`'s water at once. `quarry` is the depth where the HERO IS STANDING: a fact about the ground, so NO INPUT READING holds.
pub const Wade = struct {
    here: f32 = 0,
    quarry: f32 = 0,
};

pub fn setWade(foes: anytype, at: anytype, quarry: f32, comptime depthAt: anytype) void {
    for (foes) |*f| f.wade = .{ .here = depthAt(at, f.pos), .quarry = quarry };
}

/// Share of a flame's own radius at which a light-shy body turns away, and the share it must fall back to before it
/// comes on again — a bare threshold flickers on the boundary. At the torch's 8 m these are 3.60 m and 4.64 m.
pub const SHY_ON: f32 = 0.55;
pub const SHY_OFF: f32 = 0.42;

/// Share of its OWN walk a light-shy body backs off at. Under 1, so a hero who wants the fight can close it.
pub const SHY_SHARE: f32 = 0.58;

/// THE STRONGEST FLAME REACHING THIS BODY (`game.markGlare`) — `k` as a share of that flame's own radius, 1 at the
/// wick and 0 at its edge, and `at` where it burns. A fact about the light, which is what keeps NO INPUT READING.
pub const Glare = struct {
    k: f32 = 0,
    at: rl.Vector3 = mathx.zero3,
    shy: bool = false,
};

/// Flame enough to hold it off — **AND ONE BLOW UNDOES IT**, which is what stops a torch being an off switch.
pub fn shyOfFlame(self: anytype) bool {
    if (comptime !@hasField(std.meta.Child(@TypeOf(self)), "glare")) return false;
    return self.glare.shy and !self.leash.roused();
}

/// Straight back down the flame's bearing, or null standing in the wick, where there is no bearing to take.
pub fn shyAway(self: anytype) ?rl.Vector3 {
    const away = mathx.dirXZ(self.glare.at, self.pos);
    if (mathx.lenXZ(away) < 1e-4) return null;
    return mathx.normV(away);
}

/// Its own speed, because backing off is not a retreat from the hero. Returns the distance actually taken.
pub fn shyStep(self: anytype, dt: f32, bounds: f32, speed: f32) f32 {
    const away = shyAway(self) orelse return 0;
    const step = speed * dt;
    mathx.stepXZ(&self.pos, away, step, bounds);
    return step;
}

pub const SPLAT_DRY_MAX: f32 = 0.05;
pub fn onDryGround(self: anytype) bool {
    if (comptime !@hasField(std.meta.Child(@TypeOf(self)), "wade")) return true;
    return self.wade.here <= SPLAT_DRY_MAX;
}

test "A CREATURE THAT NEVER SEES WATER IS DRY BY CONSTRUCTION, and a wading one sheds no stain" {
    var landlocked = struct { pos: rl.Vector3 = mathx.zero3 }{};
    try std.testing.expect(onDryGround(&landlocked));
    var w = struct { wade: Wade = .{} }{};
    try std.testing.expect(onDryGround(&w));
    w.wade.here = SPLAT_DRY_MAX;
    try std.testing.expect(onDryGround(&w));
    w.wade.here = SPLAT_DRY_MAX + 0.01;
    try std.testing.expect(!onDryGround(&w));
}

test "THE WATER GATE IS BOTH HALVES OR NEITHER — the field alone stamps a fact nothing reads, and the call alone answers DRY forever" {
    var dir = std.fs.cwd().openDir(DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    var carriers: usize = 0;
    var it = dir.iterate();
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, ".zig")) continue;
        if (std.mem.eql(u8, ent.name, "foe.zig")) continue;
        var buf: [128]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, DIR ++ "/{s}", .{ent.name});
        const src = try wf.readForTest(std.testing.allocator, path, wf.SRC_CAP);
        defer std.testing.allocator.free(src);
        const field = std.mem.indexOf(u8, src, "wade: foe.Wade") != null;
        // `bloodSpray` asks the gate on the caller's behalf, so it is a third spelling of asking it.
        const asks = std.mem.indexOf(u8, src, "onDryGround(self)") != null or
            std.mem.indexOf(u8, src, "self.wade.") != null or
            std.mem.indexOf(u8, src, "foe.bloodSpray(self") != null;
        if (field != asks) std.debug.print("\n  {s}: carries `wade` {}, asks the gate {}\n", .{ ent.name, field, asks });
        try std.testing.expectEqual(field, asks);
        if (field) carriers += 1;
    }
    const wetland = comptime blk: {
        var n: usize = 0;
        for (std.enums.values(wf.FoeKind)) |k| {
            if (homeOf(k) == .wetland) n += 1;
        }
        break :blk n;
    };
    try std.testing.expect(carriers >= 3);
    std.debug.print("\n  water gate: {d} bodies carry it and ask it; {d} wetland kinds live in the water\n", .{ carriers, wetland });
}

/// The choices that MOVE a body or leave it idle. A leap is deliberately not among them: below the bail a leap is right,
/// since the grip refuses one outright (`canLeap`). What may not sit below it is a SWING.
const ROOTED_MAY = [_][]const u8{ "rest", "close", "back", "hold", "wait", "hop", "scatter", "roll" };

test "THE ROOTS TAKE THE FEET AND NOTHING ELSE — a swing is chosen ABOVE the `rooted` bail, or the spell is an off switch" {
    var dir = std.fs.cwd().openDir(DIR, .{ .iterate = true }) catch return error.SkipZigTest;
    defer dir.close();
    var checked: usize = 0;
    var it = dir.iterate();
    while (try it.next()) |ent| {
        if (ent.kind != .file or !std.mem.endsWith(u8, ent.name, ".zig")) continue;
        var buf: [128]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, DIR ++ "/{s}", .{ent.name});
        const src = try wf.readForTest(std.testing.allocator, path, wf.SRC_CAP);
        defer std.testing.allocator.free(src);

        const at = std.mem.indexOf(u8, src, "fn classify(") orelse continue;
        const head = std.mem.indexOfScalarPos(u8, src, at, ')') orelse continue;
        if (std.mem.indexOf(u8, src[at..head], "rooted: bool") == null) continue;
        // Only the bodies that hand it the PLAIN grip: a creature whose one move is a leap passes `!foe.canLeap`
        // instead (the sporeling, the frog), and there the bail may stand anywhere.
        if (std.mem.indexOf(u8, src, "self.root.held()") == null) continue;
        const open = std.mem.indexOfScalarPos(u8, src, head, '{') orelse continue;
        const close = std.mem.indexOf(u8, src[open..], "\n}") orelse continue;
        const bail = std.mem.indexOf(u8, src[open .. open + close], "if (rooted)") orelse continue;
        checked += 1;

        // The slime had none: its bail stood above its only band, so one cast of Roots took it off the field.
        var swings: usize = 0;
        var above = src[open .. open + bail];
        while (std.mem.indexOf(u8, above, "return")) |r| {
            above = above[r + "return".len ..];
            // To the end of the STATEMENT: the frog answers `return if (chompReady) .chomp else .wait;`, and a scan
            // for the literal `return .` reads its one band as no band at all.
            const end = std.mem.indexOfScalar(u8, above, ';') orelse above.len;
            const stmt = above[0..end];
            for (stmt, 0..) |c, i| {
                if (c != '.' or i + 1 >= stmt.len) continue;
                // An enum literal, never a field access or a method call: nothing name-like stands in front of the dot.
                if (i > 0 and (std.ascii.isAlphanumeric(stmt[i - 1]) or stmt[i - 1] == '_' or stmt[i - 1] == ')' or stmt[i - 1] == ']')) continue;
                var n: usize = 1;
                while (i + n < stmt.len and (std.ascii.isAlphanumeric(stmt[i + n]) or stmt[i + n] == '_')) n += 1;
                var idle = false;
                for (ROOTED_MAY) |may| idle = idle or std.mem.eql(u8, may, stmt[i + 1 .. i + n]);
                if (!idle) swings += 1;
            }
        }
        if (swings == 0) std.debug.print(
            "\n  {s}: nothing but idling is chosen above the `rooted` bail — a root takes the FEET, and this body swings at nothing while held\n",
            .{ent.name},
        );
        try std.testing.expect(swings > 0);
    }
    try std.testing.expect(checked >= 6);
    std.debug.print("  the rooted bail: all {d} creatures that take one still swing while held\n", .{checked});
}

/// `dt` is the slice of THIS frame that fell inside the flight window, so the arc lands on `hopTo` exactly at every frame rate.
pub fn hopStep(self: anytype, dt: f32, bounds: f32, dir: rl.Vector3, flight: f32) void {
    if (!self.launched) {
        self.launched = true;
        self.hopFrom = self.pos;
        self.hopTo = mathx.clampXZ(v3(self.pos.x + dir.x * self.hopReach, 0, self.pos.z + dir.z * self.hopReach), bounds);
    }
    const inv = 1.0 / flight;
    self.pos.x += (self.hopTo.x - self.hopFrom.x) * inv * dt;
    self.pos.z += (self.hopTo.z - self.hopFrom.z) * inv * dt;
}

pub fn applyShove(pos: *rl.Vector3, shove: *rl.Vector3, decay: f32, bounds: f32, dt: f32) void {
    if (mathx.lenXZ(shove.*) <= 0.01) return;
    mathx.stepXZ(pos, shove.*, dt, bounds);
    shove.* = mathx.scaleV(shove.*, mathx.maxF(0, 1.0 - decay * dt));
}

/// THE FOUR THINGS EVERY BODY OWES ITS FRAME, IN THE ONE ORDER THEY MAY RUN — the tether is measured from where it
/// stands NOW, the motes fly from the floor under it, and the shove is spent LAST so the step it takes is the one the state machine already decided against.
pub fn tickBody(self: anytype, dt: f32, quarry: rl.Vector3, bounds: f32, aggroR: f32, shoveDecay: f32) void {
    fadeFlash(&self.flash, dt);
    tickLeash(&self.leash, dt, self.pos, tetherFor(self), quarry, aggroR);
    tickParticles(&self.parts, dt, self.pos.y);
    applyShove(&self.pos, &self.shove, shoveDecay, bounds, dt);
}


pub const DUST = mathx.rgba(150, 132, 96, 175);
pub const DUST_THIN = mathx.rgba(176, 168, 150, 96);
pub const DUST_DRAG: f32 = 4.5;
pub const DUST_GRAV: f32 = 1.6;

pub const BLOOD_DRAG: f32 = 3.6;
pub const BLOOD_GRAV: f32 = 14.0;
pub const BLOOD_STRETCH: f32 = 0.045;
/// The reference pair the benches spray. A creature with its own hue names it beside its palette (ogre, kobold, leechfly, mastodon).
pub const BLOOD = mathx.rgba(112, 22, 16, 235);
pub const BLOOD_DEEP = mathx.rgba(52, 9, 7, 225);
pub const MOTE = mathx.rgba(252, 198, 92, 170);
pub const WAKE = mathx.rgba(224, 230, 244, 255);

/// DRAG COSTS REACH, SO THE SPEED HAS TO BUY IT BACK: under drag `k` a mote covers v0/k·(1−e^(−k·t)) where a free one covers v0·t.
pub fn dragBoost(k: f32, life: f32) f32 {
    if (k <= 0 or life <= 0) return 1.0;
    return k * life / (1.0 - @exp(-k * life));
}

/// **THE LIFE, THE DRAG AND THE BOOST ARE ONE NUMBER IN THREE PARTS, SO THEY TRAVEL TOGETHER** — split up, a retuned range leaves the speed solved for the old one, silently. Built at comptime.
pub const Blast = struct {
    lo: f32,
    hi: f32,
    k: f32,
    boost: f32,

    pub fn of(k: f32, lo: f32, hi: f32) Blast {
        return .{ .lo = lo, .hi = hi, .k = k, .boost = dragBoost(k, (lo + hi) * 0.5) };
    }
    pub fn life(self: Blast, rng: *mathx.Rng) f32 {
        return rng.range(self.lo, self.hi);
    }
};

test "A BLAST SOLVES ITS OWN BOOST FROM ITS OWN LIFE — the two cannot be retuned apart" {
    const b = Blast.of(DUST_DRAG, 0.4, 0.7);
    try std.testing.expectEqual(dragBoost(DUST_DRAG, 0.55), b.boost);
    try std.testing.expectEqual(DUST_DRAG, b.k);
    const free: f32 = 3.0 * 0.55;
    const dragged = 3.0 * b.boost / b.k * (1.0 - @exp(-b.k * 0.55));
    try std.testing.expectApproxEqRel(free, dragged, 1e-4);
    var rng = mathx.Rng.init(0xB1A5);
    for (0..64) |_| {
        const t = b.life(&rng);
        try std.testing.expect(t >= b.lo and t <= b.hi);
    }
}

test "DRAG COSTS REACH AND THE BOOST BUYS IT BACK — same metres, front-loaded" {
    for ([_]f32{ 2.0, 3.6, 4.5 }) |k| {
        for ([_]f32{ 0.35, 0.55, 0.9 }) |life| {
            const boost = dragBoost(k, life);
            const free: f32 = 3.0 * life;
            const dragged = 3.0 * boost / k * (1.0 - @exp(-k * life));
            try std.testing.expectApproxEqRel(free, dragged, 1e-4);
        }
    }
    std.debug.print("\n  dust drag {d:.1}/s over a {d:.2} s life costs {d:.2}x the speed to reach the same metres\n", .{ DUST_DRAG, @as(f32, 0.55), dragBoost(DUST_DRAG, 0.55) });
    try std.testing.expectEqual(@as(f32, 1.0), dragBoost(0, 0.5));
}

pub fn fxStream(seed: f32, mul: f32, salt: u64) mathx.Rng {
    return mathx.Rng.init(@as(u64, @intFromFloat(@abs(seed) * mul)) +% salt);
}

const particleart = @import("../gfx/particleart.zig");
pub const ParticleStyle = particleart.Style;

/// The sprite atlas, made at BOOT: solved on the first mote instead it is a 44 ms stall (measured, Debug, 44 cells of 96x96 of value noise) on the frame a fight starts.
pub fn buildParticleAtlas() void {
    _ = particleart.texture();
}

pub fn paintParticleAtlas() void {
    particleart.paint();
}

pub const Particle = struct {
    p: rl.Vector3 = mathx.zero3,
    v: rl.Vector3 = mathx.zero3,
    life: f32 = 0,
    max: f32 = 1,
    r0: f32 = 0.05,
    r1: f32 = 0.05,
    col: rl.Color = mathx.rgba(255, 255, 255, 255),
    col1: ?rl.Color = null,
    grav: f32 = 0,
    /// 1/s exponential velocity decay — a burst that starts fast and DIES DOWN reads as a blast; linear flight reads as drift.
    drag: f32 = 0,
    stretch: f32 = 0,
    bounce: f32 = 0,
    /// >0: a drop that reaches the floor stops and lies as a stain this many times its radius. ONE-OFF BURSTS ONLY — a landed mote holds `SPLAT_HOLD`.
    splat: f32 = 0,
    add: bool = false,
    landed: bool = false,
    floor: ?f32 = null,
    style: ParticleStyle = .auto,
    seed: f32 = 0,
    curl: f32 = 0,
};

pub fn emitTicks(acc: *f32, dt: f32, rate: f32, cap: usize) usize {
    acc.* += dt * rate;
    var n: usize = 0;
    while (acc.* >= 1.0 and n < cap) : (n += 1) acc.* -= 1.0;
    if (acc.* >= 1.0) acc.* = 0;
    return n;
}

pub fn emitDue(acc: *f32, dt: f32, rate: f32) usize {
    return emitTicks(acc, dt, rate, emitCap(rate));
}

/// …AND THE CEILING ITSELF, off the rate. Floored at ONE, or an emitter could never pay a single mote — **and a cap of one is the NORMAL case**, every rate under ~24/s.
const EMIT_CAP_FRAMES: f32 = 2.5;
pub fn emitCap(rate: f32) usize {
    return @max(1, @as(usize, @intFromFloat(@ceil(mathx.maxF(rate, 0) / 60.0 * EMIT_CAP_FRAMES))));
}

test "THE CAP CLEARS A REAL FRAME AND NEVER LANDS ON ZERO" {
    for ([_]f32{ 5, 26, 54, 82, 240, 560 }) |rate| {
        try std.testing.expect(@as(f32, @floatFromInt(emitCap(rate))) > rate / 60.0);
    }
    try std.testing.expectEqual(@as(usize, 1), emitCap(0));
    var acc: f32 = 0;
    try std.testing.expectEqual(@as(usize, 1), emitTicks(&acc, 1.0, 1.0, emitCap(1.0)));
}

test "the accumulator carries a fraction across frames and DROPS a hitch's arrears" {
    var acc: f32 = 0;
    try std.testing.expectEqual(@as(usize, 10), emitTicks(&acc, 0.1, 100.0, 64));
    try std.testing.expectEqual(@as(usize, 0), emitTicks(&acc, 0.005, 100.0, 64));
    try std.testing.expectEqual(@as(usize, 1), emitTicks(&acc, 0.005, 100.0, 64));
    acc = 0;
    try std.testing.expectEqual(@as(usize, 24), emitTicks(&acc, 2.0, 560.0, 24));
    try std.testing.expectEqual(@as(f32, 0), acc);
    try std.testing.expectEqual(@as(usize, 0), emitTicks(&acc, 0, 560.0, 24));
}

test "A SLOW EMITTER RUNS AT ITS OWN RATE — a cap of one is not a hitch every time" {
    for ([_]f32{ 5.0, 9.0, 16.0, 22.0 }) |rate| {
        try std.testing.expectEqual(@as(usize, 1), emitCap(rate));
        var acc: f32 = 0;
        var n: usize = 0;
        var t: f32 = 0;
        const dt = 1.0 / 60.0;
        while (t < 10.0) : (t += dt) n += emitTicks(&acc, dt, rate, emitCap(rate));
        const got = @as(f32, @floatFromInt(n)) / 10.0;
        std.debug.print("  emitter at {d:.0}/s actually emits {d:.1}/s\n", .{ rate, got });
        try std.testing.expectApproxEqAbs(rate, got, 0.2);
    }
    var slow: f32 = 0;
    try std.testing.expectEqual(@as(usize, 1), emitTicks(&slow, 3.0, 16.0, emitCap(16.0)));
    try std.testing.expectEqual(@as(f32, 0), slow);
}

pub fn emitPart(pool: []Particle, head: *usize, q: Particle) void {
    pool[head.*] = q;
    pool[head.*].max = q.life;
    pool[head.*].seed = @mod(@as(f32, @floatFromInt(head.*)) * 2.399963 + q.p.x * 1.37 + q.p.z * 0.73, std.math.tau);
    head.* = (head.* + 1) % pool.len;
}

pub const Spray = struct {
    fanLo: f32,
    fanHi: f32,
    upLo: f32,
    upHi: f32,
    lifeLo: f32,
    lifeHi: f32,
    rLo: f32,
    rHi: f32,
    r1: f32,
    col: rl.Color,
    grav: f32,
    col1: ?rl.Color = null,
    stretch: f32 = 0,
    bounce: f32 = 0,
    splat: f32 = 0,
    drag: f32 = 0,
    style: ParticleStyle = .auto,
};

/// A boss the rail says is already down, put where a full death and dissolve leave it: `past` is the clock already run
/// out, the creature's own death plus its dissipation. `game.applyRail` is the only caller.
pub fn markSlain(self: anytype, past: f32) void {
    self.vit.hp = 0;
    self.vit.dead = true;
    self.state = .dead;
    self.t = past;
    self.fade = 1;
    self.gone = true;
}

/// The three fx fields are ONE argument, the body. The SCALE stays an argument because it is not always the body's: a
/// pod bursting stands at its own world metre. The raw `spray`/`grit`/`sparks` are for a pool that is not a creature's.
pub fn ownSpray(self: anytype, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32, scale: f32, s: Spray) void {
    spray(&self.parts, &self.fxHead, &self.fxRng, at, dir, n, spd, scale, s);
}

pub fn ownGrit(self: anytype, at: rl.Vector3, n: i32, scale: f32, g: Grit) void {
    grit(&self.parts, &self.fxHead, &self.fxRng, at, n, scale, g);
}

pub fn ownSparks(self: anytype, at: rl.Vector3, dir: rl.Vector3, n: i32, s: Sparks) void {
    sparks(&self.parts, &self.fxHead, &self.fxRng, at, dir, n, s);
}

/// The preset is the only per-creature part. The SPLAT is a ground decal and is dropped off dry ground; the motes still fly.
pub fn bloodSpray(self: anytype, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32, preset: Spray) void {
    var s = preset;
    if (!onDryGround(self)) s.splat = 0;
    ownSpray(self, at, dir, n, spd, self.scale, s);
}

pub fn spray(pool: []Particle, head: *usize, rng: *mathx.Rng, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32, scale: f32, s: Spray) void {
    const parts = hitParts(n);
    var i: i32 = 0;
    while (i < parts) : (i += 1) {
        const a = rng.angle();
        const sp = rng.range(0.4, 1.0) * spd;
        const vel = v3(
            dir.x * sp + mathx.cosf(a) * rng.range(s.fanLo, s.fanHi),
            rng.range(s.upLo, s.upHi),
            dir.z * sp + mathx.sinf(a) * rng.range(s.fanLo, s.fanHi),
        );
        emitPart(pool, head, .{
            .p = at,
            .v = vel,
            .life = rng.range(s.lifeLo, s.lifeHi),
            .r0 = rng.range(s.rLo, s.rHi) * scale,
            .r1 = s.r1,
            .col = s.col,
            .col1 = s.col1,
            .grav = s.grav,
            .stretch = s.stretch,
            .bounce = s.bounce,
            .splat = s.splat,
            .drag = s.drag,
            .style = s.style,
            .add = s.style == .spark,
        });
    }
}

test "THE SPRAY IS THE FIVE HAND-WRITTEN LOOPS, MOTE FOR MOTE — the draw order is the thing being pinned" {
    const S = Spray{
        .fanLo = 0.15, .fanHi = 0.8,
        .upLo = 0.7,   .upHi = 2.4,
        .lifeLo = 0.28, .lifeHi = 0.5,
        .rLo = 0.028,  .rHi = 0.055,
        .r1 = 0.008,   .col = DUST, .grav = 7.5,
    };
    const at = v3(1, 2, 3);
    const dir = v3(0.6, 0, -0.8);
    const scale: f32 = 1.3;

    var wantPool = [_]Particle{.{}} ** 64;
    var wantHead: usize = 0;
    var r = mathx.Rng.init(0xB10D);
    var i: i32 = 0;
    while (i < hitParts(9)) : (i += 1) {
        const a = r.angle();
        const sp = r.range(0.4, 1.0) * 2.5;
        const vel = v3(
            dir.x * sp + mathx.cosf(a) * r.range(S.fanLo, S.fanHi),
            r.range(S.upLo, S.upHi),
            dir.z * sp + mathx.sinf(a) * r.range(S.fanLo, S.fanHi),
        );
        emitPart(&wantPool, &wantHead, .{ .p = at, .v = vel, .life = r.range(S.lifeLo, S.lifeHi), .r0 = r.range(S.rLo, S.rHi) * scale, .r1 = S.r1, .col = S.col, .grav = S.grav });
    }

    var gotPool = [_]Particle{.{}} ** 64;
    var gotHead: usize = 0;
    var r2 = mathx.Rng.init(0xB10D);
    spray(&gotPool, &gotHead, &r2, at, dir, 9, 2.5, scale, S);

    try std.testing.expectEqual(wantHead, gotHead);
    try std.testing.expect(gotHead > 0);
    for (wantPool, gotPool) |w, g| {
        try std.testing.expectEqual(w.v.x, g.v.x);
        try std.testing.expectEqual(w.v.y, g.v.y);
        try std.testing.expectEqual(w.v.z, g.v.z);
        try std.testing.expectEqual(w.life, g.life);
        try std.testing.expectEqual(w.r0, g.r0);
    }
    std.debug.print("\n  spray: {d} motes, identical to the hand-written loop mote for mote\n", .{gotHead});
}

pub const Puff = struct {
    blast: Blast,
    spdLo: f32,
    upLo: f32,
    upHi: f32,
    rLo: f32,
    rHi: f32,
    bigJit: ?[2]f32 = .{ 0.8, 1.3 },
    col: rl.Color = DUST,
    col1: rl.Color = DUST_THIN,
};

/// `bloodSpray`'s shape for the other emitter. The LIFT stays at the call site: only the body knows whether a puff
/// comes off the foot, the hoof or the contact point.
pub fn dustPuff(self: anytype, at: rl.Vector3, n: i32, spd: f32, big: f32, preset: Puff) void {
    ownPuff(self, at, n, spd, big, self.scale, preset);
}

pub fn ownPuff(self: anytype, at: rl.Vector3, n: i32, spd: f32, big: f32, scale: f32, preset: Puff) void {
    puff(&self.parts, &self.fxHead, &self.fxRng, at, n, spd, big, scale, preset);
}

pub fn puff(pool: []Particle, head: *usize, rng: *mathx.Rng, at: rl.Vector3, n: i32, spd: f32, big: f32, scale: f32, p: Puff) void {
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const a = rng.angle();
        const sp = rng.range(p.spdLo, 1.0) * spd * scale * p.blast.boost;
        emitPart(pool, head, .{
            .p = at,
            .v = v3(mathx.cosf(a) * sp, rng.range(p.upLo, p.upHi) * p.blast.boost, mathx.sinf(a) * sp),
            .life = p.blast.life(rng),
            .r0 = rng.range(p.rLo, p.rHi) * scale,
            .r1 = if (p.bigJit) |j| big * rng.range(j[0], j[1]) * scale else big,
            .col = p.col,
            .col1 = p.col1,
            .grav = DUST_GRAV,
            .drag = DUST_DRAG,
        });
    }
}

test "THE PUFF IS THE SIX HAND-WRITTEN LOOPS, MOTE FOR MOTE — and the flat flare draws one number fewer" {
    const P = Puff{
        .blast = Blast.of(DUST_DRAG, 0.4, 0.7),
        .spdLo = 0.5,
        .upLo = 0.8,
        .upHi = 3.0,
        .rLo = 0.08,
        .rHi = 0.16,
    };
    const at = v3(2, 0.06, -1);
    const scale: f32 = 1.3;
    const big: f32 = 0.20;

    var wantPool = [_]Particle{.{}} ** 64;
    var wantHead: usize = 0;
    var r = mathx.Rng.init(0xD057);
    var i: i32 = 0;
    while (i < 9) : (i += 1) {
        const a = r.angle();
        const s = r.range(0.5, 1.0) * 2.0 * scale * P.blast.boost;
        emitPart(&wantPool, &wantHead, .{
            .p = at,
            .v = v3(mathx.cosf(a) * s, r.range(0.8, 3.0) * P.blast.boost, mathx.sinf(a) * s),
            .life = P.blast.life(&r),
            .r0 = r.range(0.08, 0.16) * scale,
            .r1 = big * r.range(0.8, 1.3) * scale,
            .col = DUST,
            .col1 = DUST_THIN,
            .grav = DUST_GRAV,
            .drag = DUST_DRAG,
        });
    }

    var gotPool = [_]Particle{.{}} ** 64;
    var gotHead: usize = 0;
    var r2 = mathx.Rng.init(0xD057);
    puff(&gotPool, &gotHead, &r2, at, 9, 2.0, big, scale, P);

    try std.testing.expectEqual(wantHead, gotHead);
    try std.testing.expect(gotHead > 0);
    for (wantPool, gotPool) |w, g| {
        try std.testing.expectEqual(w.v.x, g.v.x);
        try std.testing.expectEqual(w.v.y, g.v.y);
        try std.testing.expectEqual(w.v.z, g.v.z);
        try std.testing.expectEqual(w.life, g.life);
        try std.testing.expectEqual(w.r0, g.r0);
        try std.testing.expectEqual(w.r1, g.r1);
    }

    var flat = P;
    flat.bigJit = null;
    var a1 = [_]Particle{.{}} ** 64;
    var h1: usize = 0;
    var ra = mathx.Rng.init(0x51AB);
    puff(&a1, &h1, &ra, at, 3, 2.0, big, scale, flat);
    var a2 = [_]Particle{.{}} ** 64;
    var h2: usize = 0;
    var rb = mathx.Rng.init(0x51AB);
    puff(&a2, &h2, &rb, at, 3, 2.0, big, scale, P);
    try std.testing.expectEqual(big, a1[0].r1);
    try std.testing.expect(a1[1].life != a2[1].life);
    std.debug.print("\n  puff: {d} motes identical to the hand-written loop; a flat flare shifts the stream\n", .{gotHead});
}

/// MATTER thrown off a plant or a bootfall: a ring with no bearing, scaled by the body, landing and bouncing. `Puff` is the LIGHT of the same event.
pub const Grit = struct {
    spdLo: f32,
    spdHi: f32,
    upLo: f32,
    upHi: f32,
    lifeLo: f32,
    lifeHi: f32,
    rLo: f32,
    rHi: f32,
    r1: f32,
    col: rl.Color,
    grav: f32,
    stretch: f32 = 0,
    bounce: f32 = 0,
};

pub fn grit(pool: []Particle, head: *usize, rng: *mathx.Rng, at: rl.Vector3, n: i32, scale: f32, g: Grit) void {
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const a = rng.angle();
        const s = rng.range(g.spdLo, g.spdHi) * scale;
        emitPart(pool, head, .{
            .p = at,
            .v = v3(mathx.cosf(a) * s, rng.range(g.upLo, g.upHi), mathx.sinf(a) * s),
            .life = rng.range(g.lifeLo, g.lifeHi),
            .r0 = rng.range(g.rLo, g.rHi) * scale,
            .r1 = g.r1,
            .col = g.col,
            .grav = g.grav,
            .stretch = g.stretch,
            .bounce = g.bounce,
        });
    }
}

pub const Sparks = struct {
    spdLo: f32,
    spdHi: f32,
    upLo: f32,
    upHi: f32,
    lifeLo: f32,
    lifeHi: f32,
    rLo: f32,
    rHi: f32,
    r1: f32,
    col: rl.Color,
    col1: rl.Color,
    grav: f32,
    stretch: f32 = 0,
    bounce: f32 = 0,
    back: f32 = 0.5,
    fan: f32 = 0.6,
};

pub fn sparks(pool: []Particle, head: *usize, rng: *mathx.Rng, at: rl.Vector3, dir: rl.Vector3, n: i32, s: Sparks) void {
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const a = rng.angle();
        const sp = rng.range(s.spdLo, s.spdHi);
        emitPart(pool, head, .{
            .p = at,
            .v = v3(
                -dir.x * sp * s.back + mathx.cosf(a) * sp * s.fan,
                rng.range(s.upLo, s.upHi),
                -dir.z * sp * s.back + mathx.sinf(a) * sp * s.fan,
            ),
            .life = rng.range(s.lifeLo, s.lifeHi),
            .r0 = rng.range(s.rLo, s.rHi),
            .r1 = s.r1,
            .col = s.col,
            .col1 = s.col1,
            .grav = s.grav,
            .stretch = s.stretch,
            .bounce = s.bounce,
            .add = true,
        });
    }
}

test "THE GRIT AND THE SPARKS ARE THE KNIGHT'S AND THE WARRIOR'S OWN LOOPS, MOTE FOR MOTE" {
    const G = Grit{
        .spdLo = 1.3,
        .spdHi = 3.6,
        .upLo = 2.6,
        .upHi = 5.6,
        .lifeLo = 0.48,
        .lifeHi = 0.9,
        .rLo = 0.026,
        .rHi = 0.058,
        .r1 = 0.012,
        .col = DUST,
        .grav = 9.0,
        .stretch = 0.030,
        .bounce = 0.42,
    };
    const at = v3(1, 0.09, -2);
    const scale: f32 = 1.15;

    var wantPool = [_]Particle{.{}} ** 64;
    var wantHead: usize = 0;
    var r = mathx.Rng.init(0x6817);
    var i: i32 = 0;
    while (i < 7) : (i += 1) {
        const a = r.angle();
        const s = r.range(1.3, 3.6) * scale;
        emitPart(&wantPool, &wantHead, .{
            .p = at,
            .v = v3(mathx.cosf(a) * s, r.range(2.6, 5.6), mathx.sinf(a) * s),
            .life = r.range(0.48, 0.9),
            .r0 = r.range(0.026, 0.058) * scale,
            .r1 = 0.012,
            .col = DUST,
            .grav = 9.0,
            .stretch = 0.030,
            .bounce = 0.42,
        });
    }
    var gotPool = [_]Particle{.{}} ** 64;
    var gotHead: usize = 0;
    var r2 = mathx.Rng.init(0x6817);
    grit(&gotPool, &gotHead, &r2, at, 7, scale, G);
    try std.testing.expectEqual(wantHead, gotHead);
    for (wantPool, gotPool) |w, g| {
        try std.testing.expectEqual(w.v.x, g.v.x);
        try std.testing.expectEqual(w.v.y, g.v.y);
        try std.testing.expectEqual(w.v.z, g.v.z);
        try std.testing.expectEqual(w.life, g.life);
        try std.testing.expectEqual(w.r0, g.r0);
    }

    const S = Sparks{
        .spdLo = 1.5,
        .spdHi = 4.4,
        .upLo = 1.2,
        .upHi = 3.8,
        .lifeLo = 0.16,
        .lifeHi = 0.34,
        .rLo = 0.015,
        .rHi = 0.032,
        .r1 = 0.002,
        .col = DUST,
        .col1 = DUST_THIN,
        .grav = 6.0,
        .stretch = 0.055,
        .bounce = 0.45,
    };
    const dir = v3(0, 0, 1);
    var wantS = [_]Particle{.{}} ** 64;
    var wsh: usize = 0;
    var rs = mathx.Rng.init(0x5A1C);
    var j: i32 = 0;
    while (j < 6) : (j += 1) {
        const a = rs.angle();
        const sp = rs.range(1.5, 4.4);
        emitPart(&wantS, &wsh, .{
            .p = at,
            .v = v3(-dir.x * sp * 0.5 + mathx.cosf(a) * sp * 0.6, rs.range(1.2, 3.8), -dir.z * sp * 0.5 + mathx.sinf(a) * sp * 0.6),
            .life = rs.range(0.16, 0.34),
            .r0 = rs.range(0.015, 0.032),
            .r1 = 0.002,
            .col = DUST,
            .col1 = DUST_THIN,
            .grav = 6.0,
            .stretch = 0.055,
            .bounce = 0.45,
            .add = true,
        });
    }
    var gotS = [_]Particle{.{}} ** 64;
    var gsh: usize = 0;
    var rs2 = mathx.Rng.init(0x5A1C);
    sparks(&gotS, &gsh, &rs2, at, dir, 6, S);
    try std.testing.expectEqual(wsh, gsh);
    for (wantS, gotS) |w, g| {
        try std.testing.expectEqual(w.v.x, g.v.x);
        try std.testing.expectEqual(w.v.z, g.v.z);
        try std.testing.expectEqual(w.r0, g.r0);
        try std.testing.expectEqual(w.add, g.add);
    }
    std.debug.print("\n  grit: {d} motes and sparks: {d} motes identical to the loops they replaced\n", .{ gotHead, gsh });
}

pub const SprayShape = struct { open: f32, reach: f32, splats: usize, motes: usize, sink: f32 };

pub fn measureSpray(pool: []Particle, s: Spray, at: rl.Vector3, dir: rl.Vector3, n: i32, spd: f32, scale: f32, seed: u64, sampleAt: f32, floor: f32) SprayShape {
    const motes = @as(usize, @intCast(@max(0, hitParts(n))));
    std.debug.assert(motes <= pool.len);
    var head: usize = 0;
    var rng = mathx.Rng.init(seed);
    spray(pool, &head, &rng, at, dir, n, spd, scale, s);
    var out = SprayShape{ .open = 0, .reach = 0, .splats = 0, .motes = motes, .sink = 0 };
    const dt = 1.0 / 60.0;

    var t: f32 = 0;
    var sampled = false;
    while (t < 3.0) : (t += dt) {
        tickParticles(pool, dt, floor);
        if (!sampled and t + dt >= sampleAt) {
            sampled = true;
            for (pool[0..motes], 0..) |*a, i| {
                out.reach = mathx.maxF(out.reach, mathx.lenV(mathx.subV(a.p, at)));
                for (pool[i + 1 .. motes]) |*b| {
                    const d = mathx.subV(a.p, b.p);
                    const along = d.x * dir.x + d.y * dir.y + d.z * dir.z;
                    out.open = mathx.maxF(out.open, mathx.lenV(mathx.subV(d, mathx.scaleV(dir, along))));
                }
            }
        }
    }
    for (pool[0..motes]) |*q| {
        if (q.landed) out.splats += 1;
    }

    head = 0;
    var rng2 = mathx.Rng.init(seed);
    spray(pool, &head, &rng2, at, dir, n, spd, scale, s);
    for (pool[0..motes]) |*q| q.life = 9.0;
    t = 0;
    while (t < 3.0) : (t += dt) {
        tickParticles(pool, dt, floor);
        var flying: usize = 0;
        for (pool[0..motes]) |*q| {
            if (!q.landed) flying += 1;
        }
        if (flying == 0) break;
        out.sink = t + dt;
    }
    return out;
}

pub fn floorBurst(pool: []Particle, from: usize, to: usize, floor: f32) void {
    var i = from;
    while (i != to) : (i = (i + 1) % pool.len) pool[i].floor = floor;
}

pub const DEATH_SHRINK: f32 = 0.10;
pub fn rigScale(scale: f32, fade: f32) f32 {
    return scale * (1.0 - DEATH_SHRINK * fade);
}

pub fn rigSink(depth: f32, scale: f32, fade: f32) f32 {
    return -depth * scale * fade;
}

/// THE COLLAPSE'S OWN BLEND, 0 standing to 1 folded — `dissipate`'s law one level down: the DURATION and the SHARE of it the fold takes are the creature's, the SHAPE is the game's.
pub fn deathK(dead: bool, t: f32, dur: f32, share: f32) f32 {
    if (!dead) return 0;
    return mathx.smoothstep(0, share, mathx.clampF(t / dur, 0, 1));
}

pub const SINK_HUMANOID: f32 = 0.55;

pub const Dissolve = struct {
    rate: f32 = 54.0,
    spread: f32 = 0.85,
    rise: f32 = 0.70,
    flake: rl.Color = DUST,
};
const DISS_MOTE_SHARE: f32 = 0.76;
const DISS_MOTE_R: f32 = 0.094;
const DISS_FLAKE_R: f32 = 0.129;

pub fn dissolveMotes(self: anytype, dt: f32, d: Dissolve) void {
    const thinning = 1.0 - 0.6 * self.fade;
    var n = emitTicks(&self.fxAccum, dt, d.rate * thinning, emitCap(d.rate));
    while (n > 0) : (n -= 1) {
        const a = self.fxRng.angle();
        const rr = self.fxRng.range(0.1, 1.0) * d.spread * self.scale * thinning;
        const p = mathx.v3(
            self.pos.x + mathx.cosf(a) * rr,
            self.pos.y + self.fxRng.range(0.08, 1.0) * d.rise * self.scale,
            self.pos.z + mathx.sinf(a) * rr,
        );
        if (self.fxRng.float() < DISS_MOTE_SHARE) {
            emitPart(&self.parts, &self.fxHead, .{
                .p = p,
                .v = mathx.v3(self.fxRng.signed() * 0.3, self.fxRng.range(0.5, 1.4), self.fxRng.signed() * 0.3),
                .life = self.fxRng.range(0.55, 1.05),
                .r0 = self.fxRng.range(0.42, 1.0) * DISS_MOTE_R * d.spread * self.scale,
                .r1 = 0.004,
                .col = MOTE,
                .grav = -0.7,
                .add = true,
            });
        } else {
            emitPart(&self.parts, &self.fxHead, .{
                .p = p,
                .v = mathx.v3(self.fxRng.signed() * 0.35, self.fxRng.range(0.1, 0.45), self.fxRng.signed() * 0.35),
                .life = self.fxRng.range(0.32, 0.65),
                .r0 = self.fxRng.range(0.55, 1.0) * DISS_FLAKE_R * d.spread * self.scale,
                .r1 = 0.011,
                .col = d.flake,
                .col1 = mathx.withAlpha(d.flake, d.flake.a / 3),
                .grav = 2.0,
                .drag = 1.8,
            });
        }
    }
}

fn stayed(self: anytype) bool {
    if (comptime @hasField(std.meta.Child(@TypeOf(self)), "heldOpen")) return self.heldOpen;
    return false;
}

pub fn dissipate(self: anytype, dt: f32, still: f32, diss: f32, d: Dissolve) void {
    if (self.t < still) return;
    // Held, the clock is pinned where the fade would begin: left running, a long hold was past the whole fade on release and the body went in one frame.
    if (stayed(self)) {
        self.t = still;
        return;
    }
    self.fade = mathx.smoothstep(still, still + diss, self.t);
    dissolveMotes(self, dt, d);
    if (self.t >= still + diss) self.gone = true;
}

/// A BODY MAY BE RAISED ONCE: dead, not yet gone, never raised, and done falling.
pub fn raisableAfter(self: anytype, fall: f32) bool {
    return self.state == .dead and !self.gone and !self.wasRaised and self.t >= fall;
}

pub fn rekindle(self: anytype, frac: f32) void {
    self.wasRaised = true;
    self.leash.noteCombat();
    self.vit.revive(frac);
    self.fade = 0;
    self.gone = false;
    self.hitLatch = false;
    self.flash = FLASH_DUR;
    self.shove = mathx.zero3;
    self.justDied = false;
    self.heldOpen = false;
    self.t = 0;
}

const SPLAT_HOLD: f32 = 1.4;

pub fn tickParticles(pool: []Particle, dt: f32, floor: f32) void {
    for (pool) |*q| {
        if (q.life <= 0) continue;
        q.life -= dt;
        if (q.landed) continue;
        q.p.x += q.v.x * dt;
        q.p.y += q.v.y * dt;
        q.p.z += q.v.z * dt;
        q.v.y -= q.grav * dt;
        if (q.curl != 0) {
            const a = q.curl * dt;
            const x = q.v.x;
            q.v.x = x * mathx.cosf(a) - q.v.z * mathx.sinf(a);
            q.v.z = x * mathx.sinf(a) + q.v.z * mathx.cosf(a);
        }
        if (q.drag > 0) {
            const k = 1.0 / (1.0 + q.drag * dt);
            q.v.x *= k;
            q.v.y *= k;
            q.v.z *= k;
        }
        const at = q.floor orelse floor;
        if (q.p.y < at) {
            q.p.y = at;
            if (q.splat > 0) {
                q.r0 = mathx.maxF(q.r0 * 0.72, q.r1);
                q.r1 = q.r0 * 1.18;
                q.landed = true;
                q.v = mathx.zero3;
                q.life = SPLAT_HOLD;
                q.max = SPLAT_HOLD;
            } else if (q.bounce > 0 and q.v.y < 0) {
                q.v.y = -q.v.y * q.bounce;
                q.v.x *= 0.6;
                q.v.z *= 0.6;
            }
        }
    }
}

test "a SPLAT drop stops where it lands and a BOUNCE chip skitters" {
    var pool = [_]Particle{.{}} ** 4;
    var head: usize = 0;
    emitPart(&pool, &head, .{ .p = v3(0, 0.5, 0), .v = v3(1.0, -2.0, 0), .life = 1.0, .splat = 3.0 });
    emitPart(&pool, &head, .{ .p = v3(0, 0.5, 0), .v = v3(1.0, -2.0, 0), .life = 1.0, .bounce = 0.5 });
    var t: f32 = 0;
    while (t < 0.5) : (t += 1.0 / 60.0) tickParticles(&pool, 1.0 / 60.0, 0);
    try std.testing.expect(pool[0].landed);
    try std.testing.expectEqual(@as(f32, 0), pool[0].p.y);
    try std.testing.expectEqual(@as(f32, 0), mathx.lenV(pool[0].v));
    try std.testing.expect(!pool[1].landed);
    try std.testing.expect(pool[1].v.x > 0);
    var burst = [_]Particle{.{}} ** 1;
    var bh: usize = 0;
    emitPart(&burst, &bh, .{ .p = mathx.zero3, .v = v3(4.0, 0, 0), .life = 2.0, .drag = 2.6 });
    t = 0;
    while (t < 1.0) : (t += 1.0 / 60.0) tickParticles(&burst, 1.0 / 60.0, -10);
    try std.testing.expect(burst[0].v.x < 4.0 * 0.15);
}

test "EVERY LANDED BLOW IS THREE LAYERS — the flash on the impact frame, the haze hanging after" {
    const Dummy = struct {
        hits: u32 = 0,
        flash: f32 = 0,
        shove: rl.Vector3 = mathx.zero3,
        scale: f32 = 1.0,
        parts: [16]Particle = [_]Particle{.{}} ** 16,
        fxHead: usize = 0,
        fxRng: mathx.Rng = mathx.Rng.init(0xF1A5),
    };
    var d = Dummy{};
    const s = Strike{ .contact = v3(1, 1, 1), .dir = v3(1, 0, 0), .reaction = .light };
    _ = wounded(&d, s, .{ .hit = .{ .dmg = 5 } }, .{ .light = 1, .heavy = 2 });
    try std.testing.expectEqual(@as(usize, 3), d.fxHead);
    try std.testing.expect(d.parts[0].life < 0.1);
    for (d.parts[1..3]) |q| {
        try std.testing.expect(q.life > 4.0 * d.parts[0].life);
        try std.testing.expect(q.r1 > q.r0);
        try std.testing.expect(q.col.a < d.parts[0].col.a);
    }
}

const TrailSample = struct { a: rl.Vector3 = mathx.zero3, b: rl.Vector3 = mathx.zero3, age: f32 = mathx.LONG_AGO };

/// Metres per frame worth a sample. A DEGENERACY GUARD, not a per-weapon dial — 0.05 m at 60 fps is 3 m/s of tip and nothing slower is a swing.
pub const TRAIL_SWEEP_MIN: f32 = 0.05;

pub fn Trail(comptime N: usize) type {
    return struct {
        const Self = @This();
        s: [N]TrailSample = [_]TrailSample{.{}} ** N,
        head: usize = 0,

        /// The segment `root`..1 of `base`→`tip`, kept only if the tip actually MOVED — a stationary blade fills the ring with identical quads and the ribbon never fades.
        pub fn push(self: *Self, base: rl.Vector3, tip: rl.Vector3, prevTip: rl.Vector3, root: f32) void {
            if (mathx.lenV(mathx.subV(tip, prevTip)) <= TRAIL_SWEEP_MIN) return;
            self.head = (self.head + 1) % N;
            self.s[self.head] = .{ .a = mathx.lerpV(base, tip, root), .b = tip, .age = 0 };
        }
        pub fn age(self: *Self, dt: f32) void {
            for (&self.s) |*q| q.age = mathx.minF(q.age + dt, mathx.LONG_AGO);
        }
        pub fn reset(self: *Self) void {
            for (&self.s) |*q| q.age = mathx.LONG_AGO;
        }
        pub fn draw(self: *const Self, life: f32, col: rl.Color, peak: f32) void {
            if (self.s[self.head].age >= life) return;
            rl.gl.rlDisableBackfaceCulling();
            defer rl.gl.rlEnableBackfaceCulling();
            var i: usize = 0;
            while (i + 1 < N) : (i += 1) {
                const s0 = &self.s[(self.head + N - i) % N];
                const s1 = &self.s[(self.head + N - i - 1) % N];
                if (s0.age >= life or s1.age >= life) break;
                const f = 1.0 - 0.5 * (s0.age + s1.age) / life;
                const strip = [4]rl.Vector3{ s0.a, s0.b, s1.a, s1.b };
                rl.drawTriangleStrip3D(&strip, mathx.withAlpha(col, mathx.u8f(peak * f * f)));
            }
        }
    };
}

const STREAK_MIN_RADII: f32 = 1.6;

/// The alpha pool sorts back to front, and the depth off the lens is solved ONCE A MOTE rather than once a
/// COMPARE: at 1,536 motes that is 1,536 dot products a frame against ~33,000, measured 0.196 ms against 0.552.
const Ordered = struct { depth: f32, at: u32 };
/// One walk fills BOTH passes: `beginBlendMode` flushes rlgl's batch whether or not the pass draws, so the
/// flush-avoidance below needs the lists' own lengths. Asked per pass instead, it paid `motesVisible` twice a mote.
var matterOrder = std.ArrayList(Ordered).init(std.heap.page_allocator);
var lightOrder = std.ArrayList(Ordered).init(std.heap.page_allocator);

fn farthestFirst(_: void, a: Ordered, b: Ordered) bool {
    return a.depth > b.depth;
}

/// Alpha MATTER back to front, then additive LIGHT in pool order. No raylib in here, so a test can ask what a pool costs and what each pass got.
fn orderMotes(pool: []const Particle) void {
    matterOrder.clearRetainingCapacity();
    lightOrder.clearRetainingCapacity();
    for (pool, 0..) |*q, i| {
        if (q.life <= 0 or !motesVisible(q.p, q.r0 + q.r1)) continue;
        const row = Ordered{ .depth = mathx.dotV(mathx.subV(q.p, lensAt), lensFwd), .at = @intCast(i) };
        (if (q.add) &lightOrder else &matterOrder).append(row) catch @panic("particle order");
    }
    std.sort.pdq(Ordered, matterOrder.items, {}, farthestFirst);
}

/// The same scan that orders the motes also says WHICH pass has any: `beginBlendMode` flushes rlgl's batch whether or not the
/// pass draws, and most pools are all matter or all light, so the empty half was paying two flushes a pool a frame.
pub fn drawParticles(pool: []const Particle) void {
    orderMotes(pool);
    if (matterOrder.items.len == 0 and lightOrder.items.len == 0) return;
    _ = particleart.texture();
    rl.gl.rlDisableBackfaceCulling();
    rl.gl.rlDisableDepthMask();
    if (matterOrder.items.len > 0) drawPass(pool, matterOrder.items);
    if (lightOrder.items.len > 0) {
        rl.beginBlendMode(.additive);
        drawPass(pool, lightOrder.items);
        rl.endBlendMode();
    }
    rl.gl.rlEnableDepthMask();
    rl.gl.rlEnableBackfaceCulling();
}

pub fn particleStyle(q: *const Particle) ParticleStyle {
    if (q.style != .auto) return q.style;
    if (q.splat > 0) return .blood;
    if (q.add) return if (q.stretch > 0) .spark else if (q.max <= 0.10 and q.r0 >= 0.08) .flash else .glow;
    if (q.r1 > q.r0) return .smoke;
    return .grain;
}

fn cloudStyle(style: ParticleStyle) bool {
    return style == .smoke or style == .spore or style == .chaos;
}

fn drawPass(pool: []const Particle, order: []const Ordered) void {
    rl.gl.rlSetTexture(particleart.texture().id);
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (order) |row| {
        const q = &pool[row.at];
        const frac = mathx.clampF(q.life / q.max, 0, 1);
        const rad = mathx.lerpF(q.r1, q.r0, frac);
        if (rad <= 0.0004) continue;
        if (!motesVisible(q.p, rad)) continue;
        const col = if (q.col1) |c1| mathx.lerpColor(q.col, c1, 1.0 - frac) else q.col;
        const style = particleStyle(q);
        const volume = cloudStyle(style);
        const fade = if (volume) mathx.smoothstep(0, 0.14, 1 - frac) * mathx.smoothstep(0, 0.48, frac) else if (q.landed) mathx.smoothstep(0, 0.5, frac) else @sqrt(frac);
        const a = mathx.u8f(@as(f32, @floatFromInt(col.a)) * fade);
        rl.gl.rlColor4ub(col.r, col.g, col.b, a);
        if (q.landed) {
            const s = rad * q.splat;
            const x = v3(mathx.cosf(q.seed) * s, 0, mathx.sinf(q.seed) * s);
            const z = mathx.scaleV(mathx.perpXZNeg(x), 0.72);
            const p = mathx.addV(q.p, v3(0, 0.008, 0));
            particleart.quad(style, q.seed, .{ mathx.subV(mathx.subV(p, x), z), mathx.subV(mathx.addV(p, x), z),
                mathx.addV(mathx.addV(p, x), z), mathx.addV(mathx.subV(p, x), z) });
            continue;
        }
        if (q.stretch > 0) {
            const sp2 = q.v.x * q.v.x + q.v.y * q.v.y + q.v.z * q.v.z;
            const min = rad * STREAK_MIN_RADII;
            if (sp2 * q.stretch * q.stretch > min * min) {
                const sp = @sqrt(sp2);
                const axis = mathx.scaleV(q.v, 1.0 / sp);
                const toCam = mathx.subV(lensAt, q.p);
                var side = mathx.crossV(axis, toCam);
                const sl = mathx.lenV(side);
                if (sl > 1e-4) {
                    side = mathx.scaleV(side, rad / sl);
                    const tail = mathx.scaleV(axis, sp * q.stretch);
                    particleart.quad(style, q.seed, .{
                        v3(q.p.x - tail.x - side.x, q.p.y - tail.y - side.y, q.p.z - tail.z - side.z),
                        v3(q.p.x - tail.x + side.x, q.p.y - tail.y + side.y, q.p.z - tail.z + side.z),
                        v3(q.p.x + side.x, q.p.y + side.y, q.p.z + side.z),
                        v3(q.p.x - side.x, q.p.y - side.y, q.p.z - side.z),
                    });
                    continue;
                }
            }
        }
        const age = q.max - q.life;
        const roll = if (style == .flame) mathx.sinf(q.seed + age * 5) * 0.55 else q.seed + age * (if (volume) @as(f32, 0.22) else 0.8);
        const cs = mathx.cosf(roll);
        const sn = mathx.sinf(roll);
        const wide = rad * (if (style == .flame) @as(f32, 0.70) else 1);
        const tall = rad * (if (style == .flame) 1.25 + 0.45 * mathx.sinf(q.seed) else @as(f32, 1));
        const right = mathx.scaleV(mathx.addV(mathx.scaleV(lensRight, cs), mathx.scaleV(lensUp, sn)), wide);
        const up = mathx.scaleV(mathx.subV(mathx.scaleV(lensUp, cs), mathx.scaleV(lensRight, sn)), tall);
        const drift = if (volume) rad * 0.20 else 0;
        const p = mathx.addV(q.p, v3(mathx.sinf(q.seed + age * 1.7) * drift, mathx.sinf(q.seed * 2 + age) * drift, mathx.cosf(q.seed + age * 1.3) * drift));
        particleart.quad(style, q.seed, .{ mathx.subV(mathx.subV(p, right), up), mathx.subV(mathx.addV(p, right), up),
            mathx.addV(mathx.addV(p, right), up), mathx.addV(mathx.subV(p, right), up) });
    }
    rl.gl.rlEnd();
    rl.gl.rlSetTexture(0);
}

test "ONE WALK ORDERS BOTH PASSES — matter back to front, light in pool order, and what the walk costs" {
    const N = 4096;
    const pool = try std.testing.allocator.create([N]Particle);
    defer std.testing.allocator.destroy(pool);
    var rng = mathx.Rng.init(0x503717);
    for (pool, 0..) |*q, i| {
        q.* = .{ .p = v3(rng.range(-20, 20), rng.range(0, 6), rng.range(2, 40)), .r0 = 0.2, .r1 = 0.3, .add = i % 3 == 0 };
        q.life = if (i % 7 == 0) 0 else 1.0;
    }
    setLens(mathx.zero3, v3(0, 0, 1));

    orderMotes(pool);
    var live: usize = 0;
    for (pool) |*q| live += @intFromBool(q.life > 0 and motesVisible(q.p, q.r0 + q.r1));
    try std.testing.expectEqual(live, matterOrder.items.len + lightOrder.items.len);
    try std.testing.expect(matterOrder.items.len > 0 and lightOrder.items.len > 0);
    for (matterOrder.items) |row| try std.testing.expect(!pool[row.at].add);
    for (lightOrder.items) |row| try std.testing.expect(pool[row.at].add);
    // MATTER SORTS BACK TO FRONT so it composites right; LIGHT is additive and needs no order, so it keeps the pool's.
    for (matterOrder.items[1..], matterOrder.items[0 .. matterOrder.items.len - 1]) |b, a| try std.testing.expect(a.depth >= b.depth);
    for (lightOrder.items[1..], lightOrder.items[0 .. lightOrder.items.len - 1]) |b, a| try std.testing.expect(a.at < b.at);

    const REPS = 200;
    var t = try std.time.Timer.start();
    var seen: usize = 0;
    for (0..REPS) |_| {
        for (pool) |*q| {
            if (q.life <= 0 or !motesVisible(q.p, q.r0 + q.r1)) continue;
            seen += 1;
        }
    }
    const gate = @as(f64, @floatFromInt(t.read())) / 1000.0 / @as(f64, REPS);
    std.mem.doNotOptimizeAway(seen);
    t.reset();
    for (0..REPS) |_| orderMotes(pool);
    const whole = @as(f64, @floatFromInt(t.read())) / 1000.0 / @as(f64, REPS);
    std.debug.print("\n  mote order: {d} in the pool ({d} matter, {d} light) — {d:.2} us for the walk+sort, and the gate pass it no longer pays twice is {d:.2} us ({d:.3}% of a 16.7 ms frame)\n", .{
        N, matterOrder.items.len, lightOrder.items.len, whole, gate, 100.0 * gate / 16666.0,
    });
}

pub const CloudLook = struct {
    at: rl.Vector3,
    radius: f32,
    height: f32,
    time: f32,
    amount: f32 = 1,
    seed: u64 = 1,
    style: ParticleStyle = .spore,
    col: rl.Color,
    shade: rl.Color,
};

pub const CLOUD_LOBES = 48;

pub fn cloudParticles(out: *[CLOUD_LOBES]Particle, look: CloudLook) void {
    var rng = mathx.Rng.init(look.seed);
    for (out, 0..) |*q, i| {
        const a = rng.angle();
        const r = @sqrt(rng.float()) * look.radius * 0.72;
        const period = rng.range(2.8, 5.2);
        const phase = @mod(look.time / period + rng.float(), 1.0);
        const size = look.radius * rng.range(0.24, 0.43);
        const y = rng.range(0.18, 0.72) * look.height;
        const spin = a + look.time * (if (look.style == .chaos) @as(f32, -0.20) else 0.055);
        const rise = (phase - 0.5) * look.height * 0.18;
        const tint = mathx.lerpColor(look.col, look.shade, rng.range(0.1, 0.75));
        q.* = .{
            .p = v3(look.at.x + mathx.cosf(spin) * r, look.at.y + y + rise, look.at.z + mathx.sinf(spin) * r),
            .max = period, .life = period * (1 - phase),
            .r0 = size * 0.72, .r1 = size,
            .col = mathx.withAlpha(tint, mathx.u8f(@as(f32, @floatFromInt(tint.a)) * mathx.clampF(look.amount, 0, 1))),
            .style = look.style, .seed = a,
        };
        if (i % 6 == 0) {
            q.r0 = size * 0.08;
            q.r1 = size * 0.035;
            q.style = if (look.style == .chaos) .spark else if (look.style == .frost) .frost else .grain;
            q.col = mathx.withAlpha(look.col, mathx.u8f(190 * mathx.clampF(look.amount, 0, 1)));
        }
    }
}

pub fn drawCloud(look: CloudLook) void {
    if (look.amount <= 0.005 or look.radius <= 0.01 or !motesVisible(look.at, look.radius + look.height)) return;
    var pool: [CLOUD_LOBES]Particle = undefined;
    cloudParticles(&pool, look);
    drawParticles(&pool);
}

pub fn drawAura(at: rl.Vector3, radius: f32, time: f32, style: ParticleStyle, core: rl.Color, edge: rl.Color) void {
    if (radius <= 0.005 or !motesVisible(at, radius * 2)) return;
    var pool: [12]Particle = undefined;
    var rng = mathx.Rng.init(0xA07A);
    for (&pool, 0..) |*q, i| {
        const a = rng.angle() + time * (if (style == .chaos) @as(f32, -2.1) else 0.6);
        const u = @mod(time * rng.range(0.7, 1.4) + rng.float(), 1);
        const r = radius * (if (style == .chaos) 1 - u else u) * 0.7;
        q.* = .{
            .p = mathx.addV(at, v3(mathx.cosf(a) * r, (u - 0.4) * radius * 1.1, mathx.sinf(a) * r)),
            .life = 1 - u, .max = 1, .r0 = radius * 0.7, .r1 = radius * 0.22,
            .col = if (i % 3 == 0) core else edge, .style = style, .seed = a,
            .add = style != .spore and (style != .chaos or i % 3 == 0),
        };
    }
    drawParticles(&pool);
}

test "cloud lobes stay bounded, seeded and fade out without keeping a hazard alive" {
    var a: [CLOUD_LOBES]Particle = undefined;
    var b: [CLOUD_LOBES]Particle = undefined;
    var look = CloudLook{ .at = v3(2, 3, 4), .radius = 2, .height = 1.5, .time = 1.2,
        .col = mathx.rgba(170, 180, 120, 150), .shade = mathx.rgba(100, 95, 65, 120) };
    cloudParticles(&a, look);
    cloudParticles(&b, look);
    for (a, b) |p, q| {
        try std.testing.expectEqualDeep(p, q);
        try std.testing.expect(p.life > 0 and p.life <= p.max);
        try std.testing.expect(mathx.distXZ(p.p, look.at) <= look.radius);
    }
    look.amount = 0;
    cloudParticles(&b, look);
    for (b) |p| try std.testing.expectEqual(@as(u8, 0), p.col.a);
}


pub const PostStep = struct { moved: f32 = 0, speed: f32 = 0, yaw: ?f32 = null };

pub fn postStep(self: anytype, dt: f32, bounds: f32, speed: f32, sensed: f32, aggroR: f32) PostStep {
    const T = @TypeOf(self.*);
    if (comptime !@hasField(T, "post")) return .{};
    if (sensed <= aggroR or speed <= 0) return .{};
    const go = self.post.want(dt, self.pos) orelse return .{};
    const dir = mathx.dirXZ(self.pos, postSteer(self, go));
    if (mathx.lenXZ(dir) < 1e-4) return .{};
    const moved = @min(speed * dt, mathx.distXZ(self.pos, go));
    mathx.stepXZ(&self.pos, mathx.normV(dir), moved, bounds);
    return .{ .moved = moved, .speed = speed, .yaw = mathx.headingXZ(dir) };
}

/// A scheduled route is steered round what stands in the way (`Nav`); a post's own round walks straight at its mark.
fn postSteer(self: anytype, go: rl.Vector3) rl.Vector3 {
    return if (self.post.shift != null and @hasField(@TypeOf(self.*), "nav")) self.nav.aim(self.pos, go) else go;
}

pub fn homeFor(self: anytype) rl.Vector3 {
    const T = @TypeOf(self.*);
    if (comptime !@hasField(T, "post")) return self.home;
    return if (self.post.ai == .hold) tetherFor(self) else self.pos;
}

/// A ROUTINE'S `.hold` ARM, THE SAME ON EVERY CREATURE: too far from home it walks back, otherwise it stands. Answers
/// whether to walk and leaves the caller its own state name. Bodies that steer without a `moveDir` just ignore the field.
pub fn headHome(self: anytype) bool {
    if (mathx.distXZ(self.pos, homeFor(self)) <= LEASH_HOME_R) return false;
    self.homing = true;
    if (comptime @hasField(@TypeOf(self.*), "moveDir")) self.moveDir = mathx.dirXZ(self.pos, tetherFor(self));
    return true;
}

/// THE ANCHOR A GO-HOME WALKS TO, AND NEVER `self.home`: `Leash.tick` arms and releases `returning` against THIS point.
pub fn tetherFor(self: anytype) rl.Vector3 {
    const T = @TypeOf(self.*);
    if (comptime !@hasField(T, "post")) return self.home;
    return switch (self.post.ai) {
        .hold => if (self.post.shift != null) self.post.home else self.home,
        .roam => self.post.home,
        .patrol => self.post.legHere(self.home),
        .roam_free => self.pos,
    };
}

pub fn postAim(self: anytype) ?rl.Vector3 {
    const T = @TypeOf(self.*);
    if (comptime !@hasField(T, "post")) return null;
    return switch (self.post.ai) {
        .hold => null,
        .patrol => if (self.post.nwp == 0 and !self.post.once) null else self.post.legHere(self.post.home),
        .roam, .roam_free => if (self.post.marked) self.post.mark else null,
    };
}

/// THE STEERING ARM FIFTEEN CREATURES SHARE, `headHome`'s rule read as a PLACE instead of a verdict: the man once the body senses him, else its orders, else the tether past `homeR`. The STATE that may steer stays the caller's.
pub fn navChase(self: anytype, quarry: rl.Vector3, aggroR: f32, homeR: f32) ?rl.Vector3 {
    if (senseHero(&self.leash, self.pos, quarry, aggroR) <= aggroR) return quarry;
    if (postAim(self)) |go| return go;
    return if (mathx.distXZ(self.pos, homeFor(self)) > homeR) tetherFor(self) else null;
}

pub fn postDrive(
    self: anytype,
    dt: f32,
    bounds: f32,
    speed: f32,
    sensed: f32,
    aggroR: f32,
    turn: f32,
    movedDist: *f32,
    moveSpeed: ?*f32,
    moveYaw: *?f32,
) bool {
    const ps = postStep(self, dt, bounds, speed, sensed, aggroR);
    const w = ps.yaw orelse return false;
    movedDist.* = ps.moved;
    if (moveSpeed) |ms| ms.* = ps.speed;
    moveYaw.* = w;
    self.facing = mathx.approachAngle(self.facing, w, turn * dt);
    return true;
}

pub fn postAmble(
    self: anytype,
    dt: f32,
    bounds: f32,
    speed: f32,
    accel: f32,
    sensed: f32,
    aggroR: f32,
    turn: f32,
    movedDist: *f32,
    moveSpeed: *f32,
    moveYaw: *?f32,
) bool {
    if (speed <= 0) {
        self.speed = mathx.approach(self.speed, 0, accel * dt);
        return false;
    }
    const go = postWant(self, dt, sensed, aggroR) orelse {
        self.speed = mathx.approach(self.speed, 0, accel * dt);
        return false;
    };
    const dir = mathx.dirXZ(self.pos, postSteer(self, go));
    if (mathx.lenXZ(dir) < 1e-4) {
        self.speed = mathx.approach(self.speed, 0, accel * dt);
        return false;
    }
            // THE EASE IS THE BODY'S, NOT THE GAIT BLEND'S: stepped by the speed asked for rather than the one reached, `accel` moved nothing and a round started at full pace.
    self.speed = mathx.approach(self.speed, speed, accel * dt);
    const moved = @min(self.speed * dt, mathx.distXZ(self.pos, go));
    const w = mathx.headingXZ(dir);
    mathx.stepXZ(&self.pos, dir, moved, bounds);
    movedDist.* = moved;
    moveSpeed.* = self.speed;
    moveYaw.* = w;
    self.facing = mathx.approachAngle(self.facing, w, turn * dt);
    return true;
}

/// A STROKE THAT CANNOT FOLLOW YOU CARRIES THE BODY AT YOU: across the STRIKE the body drives `dist` world metres down its facing on the knight's
/// decelerating ease. NEVER during the wind — the body is still coming round onto him, and a drive off a turning facing lands short of the band it
/// promised. `now`/`was` are the stroke's own clock this frame and last, so a wind and strike in two states hand over one continuous clock.
pub fn strokeStep(self: anytype, bounds: f32, dist: f32, now: f32, was: f32, windDur: f32, strikeDur: f32) f32 {
    if (dist <= 0) return 0;
    const moved = dist * (stepEase(mathx.clampF((now - windDur) / strikeDur, 0, 1)) - stepEase(mathx.clampF((was - windDur) / strikeDur, 0, 1)));
    if (moved <= 0) return 0;
    mathx.stepXZ(&self.pos, mathx.headingDir(self.facing), moved, bounds);
    return moved;
}
fn stepEase(k: f32) f32 {
    return 1.0 - (1.0 - k) * (1.0 - k);
}
/// The share of a `strokeStep` already covered when the blow bills at `impactK` of the strike — what a choose band may be widened by, since the rest of the drive lands after the kit has crossed him.
pub fn stepLanded(impactK: f32) f32 {
    return stepEase(impactK);
}

/// The kit's own reach plus the share of the drive landed BY THE IMPACT FRAME, measured from the quarry's hide. The
/// BILL stays `hurtReach(reach, ...)`: by then the body has taken the step, so the widening is the chooser's alone.
pub fn stepBand(reach: f32, step: f32, impactK: f32, scale: f32) f32 {
    return hurtReach(reach + step * stepLanded(impactK), scale);
}

pub fn stride(self: anytype, dt: f32, bounds: f32, movedDist: *f32, moveSpeed: *f32, moveYaw: *?f32) void {
    const moved = self.speed * dt;
    const way = self.nav.along(mathx.headingDir(self.facing));
    mathx.stepXZ(&self.pos, way, moved, bounds);
    movedDist.* = moved;
    moveSpeed.* = self.speed;
    moveYaw.* = mathx.headingXZ(way);
}

/// `stride`'s mover alone, for a gait that is not `advanceGait`'s three out-params: steers by `Nav.along`, steps down
/// the facing, hands back the METRES covered.
pub fn strideBy(self: anytype, dt: f32, bounds: f32) f32 {
    const moved = self.speed * dt;
    mathx.stepXZ(&self.pos, self.nav.along(mathx.headingDir(self.facing)), moved, bounds);
    return moved;
}

/// The two travel arms without the mover: `holding` ambles back to the anchor at `walk`, otherwise it runs the quarry
/// down at `chase`. The anchor is `tetherFor`, NEVER the spawn pin, or `roam_free` is dragged home by its own tether.
pub fn chaseAim(self: anytype, holding: bool, quarry: rl.Vector3, dt: f32, walk: f32, chase: f32, accel: f32, turn: f32) void {
    const to = if (holding) tetherFor(self) else quarry;
    faceToward(self.pos, &self.facing, self.nav.aim(self.pos, to), turn, dt);
    self.speed = mathx.approach(self.speed, if (holding) walk else chase, accel * dt);
}

/// `chaseAim` and then `stride`, for the five bodies that walk on `advanceGait`.
pub fn chaseOrHold(
    self: anytype,
    holding: bool,
    quarry: rl.Vector3,
    dt: f32,
    bounds: f32,
    walk: f32,
    chase: f32,
    accel: f32,
    turn: f32,
    movedDist: *f32,
    moveSpeed: *f32,
    moveYaw: *?f32,
) void {
    chaseAim(self, holding, quarry, dt, walk, chase, accel, turn);
    stride(self, dt, bounds, movedDist, moveSpeed, moveYaw);
}

pub fn postWant(self: anytype, dt: f32, sensed: f32, aggroR: f32) ?rl.Vector3 {
    const T = @TypeOf(self.*);
    if (comptime !@hasField(T, "post")) return null;
    if (sensed <= aggroR) return null;
    return self.post.want(dt, self.pos);
}

pub fn armPost(f: anytype, h: wf.Foe, home: rl.Vector3, m: *const wf.Map) void {
    const T = @TypeOf(f.*);
    if (comptime !@hasField(T, "post")) return;
    f.post.arm(h.ai, home, h.route(), h.seed);
    f.post.schedule = m.findSchedule(wf.idText(&h.schedule));
}

/// The authored window onto the body, since the map row is gone by the time the hour turns.
pub fn armWindow(f: anytype, h: wf.Foe) void {
    f.leash.win.when = h.window();
}

/// The curve goes on BEFORE `foestat` learns the body, so the bench shows the number the fight actually uses and a revert hands the curve back.
pub fn armStats(f: anytype, k: wf.FoeKind) void {
    if (comptime !@hasField(@TypeOf(f.*), "vit")) return;
    const curve = poiseCurve(k);
    if (curve != 1.0) {
        f.vit.poiseMax *= curve;
        f.vit.poise = f.vit.poiseMax;
    }
    foestat.arm(&f.vit, k);
}

/// THE GROUND UNDER A POINT, ASKED THROUGH THE GAME: stamped onto any creature with a `ground` field (`game.stampRooms`). Unstamped — the test bench — every point is dry.
pub const Ground = struct {
    ctx: ?*const anyopaque = null,
    depthAt: ?*const fn (*const anyopaque, f32, f32, f32) f32 = null,

    /// `footY` because a chamber under a painted pool is dry.
    pub fn depth(self: Ground, x: f32, z: f32, footY: f32) f32 {
        const f = self.depthAt orelse return 0;
        return f(self.ctx.?, x, z, footY);
    }
};

/// Into a gone slot first, else appended, capped at the map's. The slot arithmetic ALONE: a line that derives its own
/// bar must not arm `foestat`, a laid SAC has no stats or leash, and a hatched broodling is deliberately not roused.
pub fn seatInto(comptime T: type, band: []T, n: *usize, body: T) void {
    for (band[0..n.*]) |*s| {
        if (s.gone) {
            s.* = body;
            return;
        }
    }
    if (n.* >= band.len) return;
    band[n.*] = body;
    n.* += 1;
}

/// A BODY CALLED ONTO THE FIELD MID-FIGHT — armed off its kind and roused, then seated.
pub fn summonInto(comptime T: type, band: []T, n: *usize, kind: wf.FoeKind, body: T) void {
    var b = body;
    armStats(&b, kind);
    b.leash.call();
    seatInto(T, band, n, b);
}

pub fn resetGroup(comptime T: type, out: []T, n: *usize, m: *const wf.Map, want: wf.FoeKind) void {
    n.* = 0;
    for (m.foes[0..m.nfoes]) |h| {
        if (h.kind != want or n.* >= out.len) continue;
        // ON THE GROUND: a spawn table stores x/z only, so a foe on a sculpted rise dropped at y = 0 is buried to the waist.
        const home = v3(h.x, caves.homeY(m, h.x, h.z, h.under), h.z);
        out[n.*] = T.spawn(home, mathx.radians(h.yaw), h.scale, h.seed);
        armStats(&out[n.*], want);
        armPost(&out[n.*], h, home, m);
        armWindow(&out[n.*], h);
        n.* += 1;
    }
}

pub fn resetRoles(
    comptime T: type,
    comptime R: type,
    out: []T,
    n: *usize,
    m: *const wf.Map,
    comptime roleOf: fn (wf.FoeKind) ?R,
) void {
    n.* = 0;
    for (m.foes[0..m.nfoes]) |h| {
        const role = roleOf(h.kind) orelse continue;
        if (n.* >= out.len) continue;
        const home = v3(h.x, caves.homeY(m, h.x, h.z, h.under), h.z);
        out[n.*] = T.spawnAs(role, home, mathx.radians(h.yaw), h.scale, h.seed);
        armStats(&out[n.*], h.kind);
        armPost(&out[n.*], h, home, m);
        armWindow(&out[n.*], h);
        n.* += 1;
    }
}

pub fn drawGroup(foes: anytype, model: anytype, scene: ?*gfx.Scene) void {
    var lit: f32 = -1;
    var iced: f32 = -1;
    for (foes) |*f| {
        if (!f.alive() or offField(f)) continue;
        if (!drawn(f)) continue;
        var thin: f32 = winOf(f).in;
        if (scene) |sc| {
            const want = FLASH_GAIN * f.flashFrac();
            if (want != lit) {
                sc.setFlash(want);
                lit = want;
            }
            if (comptime @hasField(@TypeOf(f.*), "chill")) {
                const cold = FROST_GAIN * f.chill.frac();
                if (cold != iced) {
                    sc.setFrost(cold);
                    iced = cold;
                }
            }
            if (comptime @hasField(@TypeOf(f.*), "fade")) thin = mathx.minF(thin, 1.0 - f.fade);
            if (thin < 0.999) sc.beginFade(thin);
        }
        f.draw(model);
                // THE DEPTH PASS HAS NO SCENE: a body fading in by the hour is thin here too, and unwrapping the null was the crash in the shadow pass.
        if (scene) |sc| {
            if (thin < 0.999) sc.endFade();
        }
    }
    if (scene) |sc| {
        if (lit > 0) sc.setFlash(0);
        if (iced > 0) sc.setFrost(0);
    }
}

pub fn anyDied(foes: anytype) bool {
    for (foes) |*f| {
        if (f.justDied) return true;
    }
    return false;
}

pub fn totalHits(foes: anytype) u32 {
    var n: u32 = 0;
    for (foes) |*f| n += f.hits;
    return n;
}

pub fn soulsDropped(foes: anytype, per: u32) u32 {
    var n: u32 = 0;
    for (foes) |*f| {
        if (f.justDied) n += per;
    }
    return n;
}

pub fn soulsEach(foes: anytype) u32 {
    var n: u32 = 0;
    for (foes) |*f| {
        if (f.justDied) n += f.soulValue();
    }
    return n;
}

pub fn aliveCount(foes: anytype) u32 {
    var n: u32 = 0;
    for (foes) |*f| {
        if (f.alive()) n += 1;
    }
    return n;
}

pub fn sweptWeaponReaches(was: [2]rl.Vector3, now: [2]rl.Vector3, hero: rl.Vector3, r: f32) bool {
    const lo = v3(hero.x, hero.y + HERO_LOW, hero.z);
    const hi = v3(hero.x, hero.y + HERO_HIGH, hero.z);
    const travel = @max(mathx.lenV(mathx.subV(now[0], was[0])), mathx.lenV(mathx.subV(now[1], was[1])));
    const steps: usize = @intFromFloat(@max(1, @ceil(travel / (HERO_R * 0.25))));
    for (0..steps + 1) |i| {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
        if (mathx.segmentGapV(mathx.lerpV(was[0], now[0], t), mathx.lerpV(was[1], now[1], t), lo, hi) <= r) return true;
    }
    return false;
}
pub fn weaponReaches(was: [2]rl.Vector3, now: [2]rl.Vector3, hero: rl.Vector3, r: f32) bool {
    const lo = v3(hero.x, hero.y + HERO_LOW, hero.z);
    const hi = v3(hero.x, hero.y + HERO_HIGH, hero.z);
    const SWEEP = 3;
    const ALONG = 4;
    for (0..SWEEP + 1) |si| {
        const sk = @as(f32, @floatFromInt(si)) / SWEEP;
        const a0 = mathx.lerpV(was[0], now[0], sk);
        const a1 = mathx.lerpV(was[1], now[1], sk);
        for (0..ALONG + 1) |pi| {
            const p = mathx.lerpV(a0, a1, @as(f32, @floatFromInt(pi)) / ALONG);
            if (mathx.lenV(mathx.subV(p, mathx.closestOnSegV(p, lo, hi))) <= r) return true;
        }
    }
    return false;
}

pub const Blade = struct {
    active: bool = false,
    r: f32 = 0,
    a: rl.Vector3 = mathx.zero3,
    b: rl.Vector3 = mathx.zero3,
    a0: rl.Vector3 = mathx.zero3,
    b0: rl.Vector3 = mathx.zero3,
    hit: combat.Hit = .{},
    pierce: bool = false,
    cullAt: f32 = 0,
    through: bool = false,
    by: Victim = .hero,

    /// A CLOUD DOSES WITH A ZERO-LENGTH `through` BLADE (the Chaos Bloom): it has no bearing, so it turns no body toward it and meets no
    /// board. A zero-length blade WITHOUT `through` is a point strike, which has a place and so a bearing.
    pub fn bearingless(self: Blade) bool {
        return self.through and mathx.lenXZ(mathx.subV(self.b, self.a)) < 1e-3;
    }
};

/// THE BENCH'S ARROW: an 8 m pierce line through `at` along X. Every creature's "a shaft to the X" test throws this one.
pub fn shaftThrough(at: rl.Vector3, hit: combat.Hit) Blade {
    return pierceLine(v3(at.x - 4.0, at.y, at.z), v3(at.x + 4.0, at.y, at.z), hit);
}

/// Starts past `r` so the midpoint `shielded` reads is on the source's side; straight under, it comes from the front.
pub fn shaftFrom(from: rl.Vector3, at: rl.Vector3, r: f32, facing: f32, hit: combat.Hit) Blade {
    const toward = mathx.dirXZ(from, at);
    const dir = if (mathx.lenXZ(toward) > 0) toward else mathx.scaleV(mathx.headingDir(facing), -1);
    const back = @max(mathx.distXZ(from, at), r + 1.0);
    return pierceLine(v3(at.x - dir.x * back, at.y, at.z - dir.z * back), v3(at.x + dir.x * r, at.y, at.z + dir.z * r), hit);
}

fn pierceLine(a: rl.Vector3, b: rl.Vector3, hit: combat.Hit) Blade {
    return .{ .active = true, .pierce = true, .r = 0.06, .a = a, .b = b, .a0 = a, .b0 = b, .hit = hit };
}

test "A BLAST'S SHAFT POINTS BACK AT THE BLAST — the snap faces it and the shield's midpoint is on its side, even from under the body" {
    const r: f32 = 1.2;
    const at = v3(2, 1.4, -3);
    for ([_]f32{ 0, 0.3, 1.0, 4.0 }) |dk| {
        var deg: f32 = 0;
        while (deg < 360) : (deg += 45) {
            const a = mathx.radians(deg);
            const from = v3(at.x + mathx.sinf(a) * r * dk, 0, at.z + mathx.cosf(a) * r * dk);
            const facing = mathx.radians(deg + 90);
            const toSource = if (dk > 0) mathx.dirXZ(at, from) else mathx.headingDir(facing);
            const blade = shaftFrom(from, at, r, facing, .{ .dmg = 1 });
            const mid = mathx.dirXZ(at, mathx.lerpV(blade.a, blade.b, 0.5));
            try std.testing.expect(mathx.dotV(mid, toSource) > 0.999);
            var vit = combat.Vitals.initFoe(100, 999, 999);
            var latch = false;
            const s = strike(&vit, &latch, at, r, blade) orelse return error.TestUnexpectedResult;
            try std.testing.expect(mathx.dotV(mathx.scaleV(s.dir, -1), toSource) > 0.999);
        }
    }
}


pub const Victim = enum { hero, spirit, foe };
pub const Pick = struct { group: usize, idx: usize };
pub const ShotTarget = union(Victim) { hero, spirit, foe: Pick };

pub const THREAT_HALFLIFE: f32 = 5.0;
/// Only the RATIO to `THREAT_PROX` matters; 1.0 so damage numbers read directly as threat.
pub const THREAT_PER_DMG: f32 = 1.0;
pub const THREAT_PROX: f32 = 26.0;
pub const THREAT_PROX_R: f32 = 9.0;
pub const SPIRIT_TAUNT: f32 = 1.55;
pub const THREAT_SWITCH: f32 = 1.30;
pub const THREAT_DWELL: f32 = 0.65;

pub const Threat = struct {
    dmgHero: f32 = 0,
    dmgSpirit: f32 = 0,
    on: Victim = .hero,
    since: f32 = mathx.LONG_AGO,
    at: rl.Vector3 = mathx.zero3,
    hasSpirit: bool = false,
    atFoe: rl.Vector3 = mathx.zero3,
    pick: ?Pick = null,
    distHero: f32 = mathx.LONG_AGO,
    distFoe: f32 = mathx.LONG_AGO,
    charmed: bool = false,
    confused: bool = false,

    pub fn shotTarget(self: *const Threat) ?ShotTarget {
        return switch (self.on) {
            .hero => .hero,
            .spirit => if (self.hasSpirit) .spirit else null,
            .foe => .{ .foe = self.pick orelse return null },
        };
    }

    pub fn aim(self: *const Threat, heroPos: rl.Vector3) rl.Vector3 {
        if (self.on == .foe) return self.atFoe;
        if (!self.hasSpirit or self.on == .hero) return heroPos;
        return self.at;
    }

    pub fn hurtBy(self: *Threat, who: Victim, dmg: f32) void {
        const t = mathx.maxF(dmg, 0) * THREAT_PER_DMG;
        switch (who) {
            .hero => self.dmgHero += t,
            .spirit => self.dmgSpirit += t,
            .foe => {},
        }
    }

    pub fn score(dmg: f32, dist: f32, taunt: f32) f32 {
        const prox = mathx.clampF((THREAT_PROX_R - dist) / THREAT_PROX_R, 0, 1);
        return (dmg + THREAT_PROX * prox * prox) * taunt;
    }

    pub fn tick(self: *Threat, dt: f32, distHero: f32, distSpirit: f32, spirit: bool) void {
        self.hasSpirit = spirit;
        self.since += dt;
        self.distHero = distHero;
        const k = @exp2(-dt / THREAT_HALFLIFE);
        self.dmgHero *= k;
        self.dmgSpirit *= k;
        if (self.charmed) {
            self.on = .foe;
            return;
        }
        if (self.confused) {
            self.on = if (self.pick != null and self.distFoe < distHero) .foe else .hero;
            return;
        }
        if (self.on == .foe) self.on = .hero;
        if (!spirit) {
            self.on = .hero;
            self.dmgSpirit = 0;
            return;
        }
        if (self.since < THREAT_DWELL) return;
        const h = score(self.dmgHero, distHero, 1.0);
        const s = score(self.dmgSpirit, distSpirit, SPIRIT_TAUNT);
        const want: Victim = switch (self.on) {
            .hero => if (s > h * THREAT_SWITCH) .spirit else .hero,
            .spirit => if (h > s * THREAT_SWITCH) .hero else .spirit,
            .foe => .hero,
        };
        if (want != self.on) {
            self.on = want;
            self.since = 0;
        }
    }
};

pub const Blow = struct {
    hit: combat.Hit,
    from: rl.Vector3,
    pull: f32 = 0,
    on: Victim = .hero,
};

const Turned = struct { hit: combat.Hit, from: rl.Vector3, at: rl.Vector3, pick: Pick };
pub const TURNED_CAP: usize = 32;
var turned: [TURNED_CAP]Turned = undefined;
var turnedN: usize = 0;

fn pushTurned(b: Turned) void {
    if (turnedN >= TURNED_CAP) return;
    turned[turnedN] = b;
    turnedN += 1;
}

pub fn takeTurned() []const Turned {
    return turned[0..turnedN];
}

pub fn clearTurned() void {
    turnedN = 0;
}

pub fn worseBlow(worst: *?Blow, h: combat.Hit, from: rl.Vector3, th: *const Threat) void {
    worsePull(worst, h, from, th, 0);
}

pub fn worsePull(worst: *?Blow, h: combat.Hit, from: rl.Vector3, th: *const Threat, pull: f32) void {
    const on = th.on;
    if (on == .foe) {
        if (th.pick) |pick| pushTurned(.{ .hit = h, .from = from, .at = th.atFoe, .pick = pick });
        return;
    }
    const cand = Blow{ .hit = h, .from = from, .on = on, .pull = pull };
    const had = worst.* orelse {
        worst.* = cand;
        return;
    };
    if (had.on != on) {
        if (on == .hero) worst.* = cand;
        return;
    }
    if (h.raw() > had.hit.raw()) worst.* = cand;
}

test "only the selected blow carries its pull" {
    var blow: ?Blow = null;
    const hero = Threat{};
    const spirit = Threat{ .on = .spirit, .hasSpirit = true };
    worsePull(&blow, .{ .dmg = 4 }, mathx.zero3, &hero, 2);
    worsePull(&blow, .{ .dmg = 8 }, mathx.zero3, &spirit, 5);
    try std.testing.expectEqual(@as(f32, 2), blow.?.pull);
    worseBlow(&blow, .{ .dmg = 6 }, mathx.zero3, &hero);
    worsePull(&blow, .{ .dmg = 3 }, mathx.zero3, &hero, 9);
    try std.testing.expectEqual(@as(f32, 0), blow.?.pull);
}

pub fn groupBlow(foes: anytype, dt: f32, hero: rl.Vector3, bounds: f32, blade: Blade) ?Blow {
    var worst: ?Blow = null;
    for (foes) |*f| {
        if (f.update(dt, f.threat.aim(hero), bounds, blade)) |h| worseBlow(&worst, h, f.pos, &f.threat);
    }
    return worst;
}

test "THREAT: hitting something takes its attention, and letting up hands it back" {
    var t = Threat{ .hasSpirit = true, .on = .spirit };
    t.since = 100;
    t.tick(1.0 / 60.0, 3.0, 3.0, true);
    try std.testing.expectEqual(Victim.spirit, t.on);
    t.hurtBy(.hero, 60);
    t.tick(1.0 / 60.0, 3.0, 3.0, true);
    try std.testing.expectEqual(Victim.hero, t.on);
    var s: f32 = 0;
    while (s < 14.0) : (s += 1.0 / 60.0) t.tick(1.0 / 60.0, 14.0, 2.0, true);
    try std.testing.expectEqual(Victim.spirit, t.on);
}

test "THREAT: standing close is its own claim, with nobody hitting anything" {
    var t = Threat{ .hasSpirit = true, .on = .spirit };
    t.since = 100;
    t.tick(1.0 / 60.0, 0.6, 12.0, true);
    try std.testing.expectEqual(Victim.hero, t.on);
}

test "THREAT DOES NOT DITHER — a near-tie holds whoever has it, whichever way round" {
    const D: f32 = 5.0;
    const inside = THREAT_SWITCH - 0.05;
    const h = Threat.score(100, D, 1.0);
    const prox = Threat.score(0, D, 1.0);
    const dS = h * inside / SPIRIT_TAUNT - prox;

    var t = Threat{ .hasSpirit = true, .on = .spirit, .dmgHero = 100, .dmgSpirit = dS };
    t.since = 100;
    t.tick(1.0 / 60.0, D, D, true);
    try std.testing.expectEqual(Victim.spirit, t.on);

    var u = Threat{ .hasSpirit = true, .on = .hero, .dmgHero = 100, .dmgSpirit = dS };
    u.since = 100;
    u.tick(1.0 / 60.0, D, D, true);
    try std.testing.expectEqual(Victim.hero, u.on);
}

test "THREAT: it will not change its mind twice in a heartbeat" {
    var t = Threat{ .hasSpirit = true, .on = .hero };
    t.since = 100;
    t.hurtBy(.spirit, 400);
    t.tick(1.0 / 60.0, 5.0, 5.0, true);
    try std.testing.expectEqual(Victim.spirit, t.on);
    t.hurtBy(.hero, 4000);
    t.tick(1.0 / 60.0, 5.0, 5.0, true);
    try std.testing.expectEqual(Victim.spirit, t.on);
    var s: f32 = 0;
    while (s < THREAT_DWELL + 0.1) : (s += 1.0 / 60.0) t.tick(1.0 / 60.0, 5.0, 5.0, true);
    try std.testing.expectEqual(Victim.hero, t.on);
}

test "WITH NO SPIRIT ON THE FIELD it is the hero, exactly as it always was" {
    var t = Threat{};
    t.hurtBy(.spirit, 500);
    t.tick(1.0 / 60.0, 30.0, 0.0, false);
    try std.testing.expectEqual(Victim.hero, t.on);
    try std.testing.expectApproxEqAbs(@as(f32, 0), t.dmgSpirit, 1e-6);
    const hero = v3(1, 0, 2);
    try std.testing.expectEqual(hero.x, t.aim(hero).x);
}

test "ONE BLOW A FRAME, AND A SPIRIT'S MAY NOT EAT THE HERO'S" {
    const small = combat.Hit{ .dmg = 5 };
    const big = combat.Hit{ .dmg = 90 };
    var a: ?Blow = null;
    const SP = Threat{ .on = .spirit };
    const HE = Threat{ .on = .hero };
    worseBlow(&a, big, mathx.zero3, &SP);
    worseBlow(&a, small, mathx.zero3, &HE);
    try std.testing.expectEqual(Victim.hero, a.?.on);
    try std.testing.expectApproxEqAbs(small.dmg, a.?.hit.dmg, 1e-6);

    var b: ?Blow = null;
    worseBlow(&b, small, mathx.zero3, &HE);
    worseBlow(&b, big, mathx.zero3, &SP);
    try std.testing.expectEqual(Victim.hero, b.?.on);

    var c: ?Blow = null;
    worseBlow(&c, small, mathx.zero3, &HE);
    worseBlow(&c, big, mathx.zero3, &HE);
    try std.testing.expectApproxEqAbs(big.dmg, c.?.hit.dmg, 1e-6);
    var d: ?Blow = null;
    worseBlow(&d, big, mathx.zero3, &SP);
    worseBlow(&d, small, mathx.zero3, &SP);
    try std.testing.expectEqual(Victim.spirit, d.?.on);
    try std.testing.expectApproxEqAbs(big.dmg, d.?.hit.dmg, 1e-6);
}

fn blocksOf(f: anytype) u32 {
    if (comptime @hasDecl(std.meta.Child(@TypeOf(f)), "blocksTaken")) return f.blocksTaken();
    return 0;
}

pub fn pierceGroup(foes: anytype, blade: Blade) bool {
    var hit = false;
    for (foes) |*f| {
        if (!corporeal(f)) continue;
        const before = f.hits;
        const blocksBefore = blocksOf(f);
        f.tryHit(blade);
        if (f.hits == before and blocksOf(f) == blocksBefore) continue;
        hit = true;
        if (!blade.through) return true;
    }
    return hit;
}

pub const Strike = struct {
    contact: rl.Vector3,
    dir: rl.Vector3,
    reaction: combat.HitResult,
};

/// A hurt sphere and what a blow into it is worth: `poiseK` scales the poise pour alone (`Vitals.hitPoise`).
pub const Part = struct { center: rl.Vector3, r: f32, poiseK: f32 = 1.0 };

pub fn strike(vit: *combat.Vitals, hitLatch: *bool, center: rl.Vector3, hurtR: f32, blade: Blade) ?Strike {
    return strikeAt(vit, hitLatch, .{ .center = center, .r = hurtR }, blade);
}

pub fn strikeAt(vit: *combat.Vitals, hitLatch: *bool, part: Part, blade: Blade) ?Strike {
    if (!canStrike(hitLatch, blade)) return null;
    return landStrike(vit, hitLatch, part, blade, strikeContact(part, blade) orelse return null);
}

fn canStrike(hitLatch: *bool, blade: Blade) bool {
    if (!blade.pierce and !blade.active) hitLatch.* = false;
    return blade.active and (blade.pierce or !hitLatch.*);
}

fn strikeContact(part: Part, blade: Blade) ?rl.Vector3 {
    const reach = part.r + blade.r;
    const q1 = mathx.closestOnSegV(part.center, blade.a, blade.b);
    if (mathx.lenV(mathx.subV(part.center, q1)) <= reach) return q1;
    const q0 = mathx.closestOnSegV(part.center, blade.a0, blade.b0);
    return if (mathx.lenV(mathx.subV(part.center, q0)) <= reach) q0 else null;
}

fn landStrike(vit: *combat.Vitals, hitLatch: *bool, part: Part, blade: Blade, contact: rl.Vector3) Strike {
    if (!blade.pierce) hitLatch.* = true;
    const center = part.center;
    var sweep = if (blade.pierce)
        mathx.subV(blade.b, blade.a)
    else
        mathx.subV(mathx.lerpV(blade.a, blade.b, 0.7), mathx.lerpV(blade.a0, blade.b0, 0.7));
    sweep.y = 0;
    const dir = if (mathx.lenXZ(sweep) > 0.03) mathx.normV(sweep) else mathx.dirXZ(contact, center);
    if (blade.cullAt > 0 and !vit.dead and vit.hpFrac() <= blade.cullAt) {
        var out = blade.hit;
        // ON `gore`, THE ONE CHANNEL `damageFrom` TAKES RAW: through `dmg` the top-up is armour-scaled, and the spore golem's 80 held a dagger's cull off a kill by ~1 HP.
        out.gore += vit.hp;
        return .{ .contact = contact, .dir = dir, .reaction = vit.hitPoise(out, part.poiseK) };
    }
    return .{ .contact = contact, .dir = dir, .reaction = vit.hitPoise(blade.hit, part.poiseK) };
}

test "a sphere miss skips hulls, a hull miss leaves the swing open and either segment can land" {
    const Dummy = struct {
        leash: Leash = .{},
        threat: Threat = .{},
        facing: f32 = 0,
        hitLatch: bool = false,
        vit: combat.Vitals = combat.Vitals.initFoe(100, 10, 20),
        probes: usize = 0,

        fn centerWorld(_: *const @This()) rl.Vector3 {
            return mathx.zero3;
        }
        fn hurtRadius(_: *const @This()) f32 {
            return 1;
        }
        fn hullTouches(self: *@This(), a: rl.Vector3, _: rl.Vector3, r: f32) bool {
            self.probes += 1;
            return @abs(a.x) <= 0.5 + r;
        }
    };
    var f = Dummy{};
    const far = v3(3, 0, 0);
    var blade = Blade{ .active = true, .r = 0.25, .a = far, .b = far, .a0 = far, .b0 = far, .hit = .{ .dmg = 1 } };
    try std.testing.expect(reached(&f, blade) == null and f.probes == 0);
    blade.a = v3(1, 0, 0);
    try std.testing.expect(reached(&f, blade) == null and !f.hitLatch and f.probes == 2);
    blade.a0 = v3(0.75, 0, 0);
    try std.testing.expect(reached(&f, blade) != null and f.hitLatch and f.probes == 4);
    try std.testing.expect(reached(&f, blade) == null and f.probes == 4);
    try std.testing.expect(reached(&f, .{}) == null and !f.hitLatch);
    blade.a = blade.a0;
    try std.testing.expect(reached(&f, blade) != null and f.probes == 5);
}

test "THE CULL KILLS THROUGH ARMOUR — a coat may not hold a body above the line the perk names" {
    const at = v3(0, 1, 0);
    const armours = [_]f32{ 0, 80, 400 };
    // A dagger light at tier 0, skill 1: the weakest blow in the game that carries the perk.
    const weakest: f32 = 13.0 * 0.74;
    std.debug.print("\n  cull 10% of 210 = 21 HP, a {d:.2} blow:", .{weakest});
    for (armours) |a| {
        var vit = combat.Vitals.initFoe(210, 999, 999).withArmour(a);
        vit.hp = 0.10 * vit.hpMax;
        var latch = false;
        const s = strike(&vit, &latch, at, 0.5, .{
            .active = true,
            .r = 0.2,
            .a = at,
            .b = at,
            .a0 = at,
            .b0 = at,
            .hit = .{ .dmg = weakest },
            .cullAt = 0.10,
        }).?;
        std.debug.print(" armour {d:.0} -> {s};", .{ a, @tagName(s.reaction) });
        try std.testing.expectEqual(combat.HitResult.death, s.reaction);
    }
    std.debug.print("\n", .{});
}

test "A SHAFT IS SPENT ON THE FIRST BODY AND A LANCE GOES THROUGH THE LINE" {
    const Dummy = struct {
        pos: rl.Vector3,
        hits: u32 = 0,
        vit: combat.Vitals = combat.Vitals.initFoe(100, 999, 999),
        fn alive(_: *const @This()) bool {
            return true;
        }
        fn dying(_: *const @This()) bool {
            return false;
        }
        fn tryHit(self: *@This(), b: Blade) void {
            if (!b.active or mathx.lenV(mathx.subV(self.pos, mathx.closestOnSegV(self.pos, b.a, b.b))) > b.r) return;
            self.hits += 1;
            _ = self.vit.hit(b.hit);
        }
    };
    const line = [3]rl.Vector3{ v3(1, 1, 0), v3(2, 1, 0), v3(3, 1, 0) };
    const shaft = Blade{ .active = true, .pierce = true, .r = 0.5, .a = v3(0, 1, 0), .b = v3(9, 1, 0), .a0 = v3(0, 1, 0), .b0 = v3(9, 1, 0), .hit = .{ .dmg = 5 } };

    var spent = [3]Dummy{ .{ .pos = line[0] }, .{ .pos = line[1] }, .{ .pos = line[2] } };
    try std.testing.expect(pierceGroup(&spent, shaft));
    try std.testing.expectEqual(@as(u32, 1), spent[0].hits);
    try std.testing.expectEqual(@as(u32, 0), spent[1].hits);
    try std.testing.expectEqual(@as(u32, 0), spent[2].hits);

    var run = [3]Dummy{ .{ .pos = line[0] }, .{ .pos = line[1] }, .{ .pos = line[2] } };
    var lance = shaft;
    lance.through = true;
    try std.testing.expect(pierceGroup(&run, lance));
    for (&run) |*d| {
        try std.testing.expectEqual(@as(u32, 1), d.hits);
        try std.testing.expect(d.vit.hp < d.vit.hpMax);
    }
    var wide = [1]Dummy{.{ .pos = v3(0, 1, 40) }};
    try std.testing.expect(!pierceGroup(&wide, lance));
}

test "a CORPSE is not a body in the way, from the frame it starts to fall" {
    const Dummy = struct {
        gone: bool = false,
        down: bool = false,
        fn alive(self: *const @This()) bool {
            return !self.gone;
        }
        fn dying(self: *const @This()) bool {
            return self.down;
        }
    };
    var d = Dummy{};
    try std.testing.expect(corporeal(&d));
    d.down = true;
    try std.testing.expect(!corporeal(&d));
    d.gone = true;
    try std.testing.expect(!corporeal(&d));
}

test "THE SHIELD IS A DIRECTION AND EACH MOVE ITS OWN REACH" {
    const hero = v3(0, 0, 0);
    var p = Parry{ .live = false, .at = hero, .facing = 0 };
    const ahead = v3(0, 0, 3);
    try std.testing.expect(!p.catches(ahead, 4.0));
    p.live = true;
    try std.testing.expect(p.catches(ahead, 4.0));
    try std.testing.expect(!p.catches(ahead, 2.0));
    const flank = v3(3, 0, 0);
    try std.testing.expect(!p.catches(flank, 4.0));
    const edge = mathx.radians(combat.GUARD_ARC - 2.0);
    try std.testing.expect(p.catches(v3(3.0 * mathx.sinf(edge), 0, 3.0 * mathx.cosf(edge)), 4.0));
    const past = mathx.radians(combat.GUARD_ARC + 2.0);
    try std.testing.expect(!p.catches(v3(3.0 * mathx.sinf(past), 0, 3.0 * mathx.cosf(past)), 4.0));
    p.facing = std.math.pi;
    try std.testing.expect(!p.catches(ahead, 4.0));
    try std.testing.expect(p.catches(v3(0, 0, -3), 4.0));
}

test "THE LEASH: a foe drawn far from home walks back once the fight has gone quiet" {
    var l = Leash{};
    const aggro: f32 = 20.0;
    const far = leashR(aggro) + 8.0;
    const gone = aggro + 1.0; // every range here is measured from the POST
    l.noteCombat();
    l.tick(1.0 / 60.0, far, gone, aggro);
    try std.testing.expect(!l.goingHome());
    var t: f32 = 0;
    while (t < LEASH_CALM + 0.1) : (t += 1.0 / 60.0) l.tick(1.0 / 60.0, far, gone, aggro);
    try std.testing.expect(l.goingHome());
    l.tick(1.0 / 60.0, leashR(aggro) - 1.0, gone, aggro);
    try std.testing.expect(l.goingHome());
    l.tick(1.0 / 60.0, LEASH_HOME_R - 0.5, gone, aggro);
    try std.testing.expect(!l.goingHome());
    var near = Leash{};
    t = 0;
    while (t < 30.0) : (t += 1.0 / 60.0) near.tick(1.0 / 60.0, 2.0, gone, aggro);
    try std.testing.expect(!near.goingHome());
}

test "IT NEVER TURNS ROUND WHILE HE IS STILL IN ITS PATCH, and walking back in ends the walk home" {
    const aggro: f32 = 20.0;
    const far = leashR(aggro) + 8.0;
    var toe = Leash{};
    var t: f32 = 0;
    while (t < LEASH_CALM * 3.0) : (t += 1.0 / 60.0) toe.tick(1.0 / 60.0, far, 1.2, aggro);
    try std.testing.expect(!toe.goingHome());

    var l = Leash{};
    t = 0;
    while (t < LEASH_CALM + 0.1) : (t += 1.0 / 60.0) l.tick(1.0 / 60.0, far, aggro + 1.0, aggro);
    try std.testing.expect(l.goingHome());
    l.tick(1.0 / 60.0, far, aggro - 0.5, aggro);
    try std.testing.expect(!l.goingHome());
    t = 0;
    while (t < REENGAGE_HOLD - 1.0) : (t += 1.0 / 60.0) l.tick(1.0 / 60.0, far, aggro + 1.0, aggro);
    try std.testing.expect(!l.goingHome());
    while (t < REENGAGE_HOLD + 0.2) : (t += 1.0 / 60.0) l.tick(1.0 / 60.0, far, aggro + 1.0, aggro);
    try std.testing.expect(l.goingHome());
}

test "ONE PLAYER HIT ROUSES IT FROM ANY RANGE, and KEEPING AT IT breaks the leash" {
    var l = Leash{};
    try std.testing.expect(!l.roused());
    l.provoke();
    try std.testing.expect(l.roused());
    const aggro: f32 = 20.0;
    var t: f32 = 0;
    while (t < PROVOKE_ROUSE - 0.5) : (t += 1.0 / 60.0) {
        l.tick(1.0 / 60.0, 0, aggro + 1.0, aggro);
        try std.testing.expect(l.roused());
    }
    while (t < PROVOKE_ROUSE + 0.5) : (t += 1.0 / 60.0) l.tick(1.0 / 60.0, 0, aggro + 1.0, aggro);
    try std.testing.expect(!l.roused());

    var c = Leash{};
    const far = leashR(aggro) + 8.0;
    const sniped = aggro * 2.0;
    t = 0;
    while (t < LEASH_CALM + 0.1) : (t += 1.0 / 60.0) c.tick(1.0 / 60.0, far, sniped, aggro);
    try std.testing.expect(c.goingHome());
    c.provoke();
    c.tick(1.0 / 60.0, far, sniped, aggro);
    try std.testing.expect(!c.goingHome());
    try std.testing.expect(c.roused());
    t = 0;
    while (t < REENGAGE_HOLD + LEASH_CALM + 0.2) : (t += 1.0 / 60.0) c.tick(1.0 / 60.0, far, sniped, aggro);
    try std.testing.expect(c.goingHome());
    c.provoke();
    c.provoke();
    c.provoke();
    c.tick(1.0 / 60.0, far, sniped, aggro);
    try std.testing.expect(!c.goingHome());
    t = 0;
    while (t < REENGAGE_HOLD + LEASH_CALM + 1.0) : (t += 1.0 / 60.0) c.tick(1.0 / 60.0, far, sniped, aggro);
    try std.testing.expect(!c.goingHome());
    t = 0;
    while (t < PROVOKE_HOLD + LEASH_CALM + 1.0) : (t += 1.0 / 60.0) c.tick(1.0 / 60.0, far, sniped, aggro);
    try std.testing.expect(c.goingHome());
    try std.testing.expect(!c.roused());
}

test "NOTHING NOTICES WHAT IT CANNOT SEE, and it keeps at him a while after it loses him" {
    const aggro: f32 = 20.0;
    var l = Leash{};
    l.blindNow();
    try std.testing.expect(l.blind());
    try std.testing.expect(sensedDist(&l, 1.0, aggro) > aggro);
    l.noteSeen();
    try std.testing.expect(!l.blind());
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), sensedDist(&l, 1.0, aggro), 1e-4);
    var t: f32 = 0;
    while (t < SIGHT_MEMORY - 0.5) : (t += 1.0 / 60.0) {
        l.tick(1.0 / 60.0, 0, 1.0, aggro);
        try std.testing.expect(!l.blind());
    }
    while (t < SIGHT_MEMORY + 0.5) : (t += 1.0 / 60.0) l.tick(1.0 / 60.0, 0, 1.0, aggro);
    try std.testing.expect(l.blind());

    var shot = Leash{};
    shot.blindNow();
    shot.provoke();
    try std.testing.expect(!shot.blind());
    try std.testing.expect(sensedDist(&shot, 40.0, aggro) <= aggro);
}

test "the leash constants say what the rule is" {
    try std.testing.expect(LEASH_HOME_R < LEASH_SLACK);
    try std.testing.expect(LEASH_SLACK > 0 and leashR(11.0) > 11.0);
    try std.testing.expect(PROVOKE_BREAK > PROVOKE_PER_HIT);
    try std.testing.expect(PROVOKE_ROUSE > LEASH_CALM * 2.0);
    try std.testing.expect(PROVOKE_HOLD > LEASH_CALM * 2.0);
    try std.testing.expect(REENGAGE_HOLD > LEASH_CALM and REENGAGE_HOLD < PROVOKE_HOLD);
    try std.testing.expect(SIGHT_MEMORY > LEASH_CALM);
}

test "A SHAFT'S blood and shove run ALONG its flight, and it never touches the swing latch" {
    var vit = combat.Vitals.init(100, 999, 999);
    var latch = false;
    const shaft = mathx.v3(-1, 1, 0.3);
    const tip = mathx.v3(1, 1, 0.3);
    const s = strike(&vit, &latch, mathx.v3(0, 1, 0), 0.5, .{
        .active = true,
        .pierce = true,
        .r = 0.16,
        .a = shaft,
        .b = tip,
        .a0 = shaft,
        .b0 = tip,
        .hit = .{ .dmg = 5 },
    }).?;
    try std.testing.expect(s.dir.x > 0.95);
    try std.testing.expect(@abs(s.dir.z) < 0.2);
    try std.testing.expect(!latch);
    const again = strike(&vit, &latch, mathx.v3(0, 1, 0), 0.5, .{
        .active = true,
        .pierce = true,
        .r = 0.16,
        .a = shaft,
        .b = tip,
        .a0 = shaft,
        .b0 = tip,
        .hit = .{ .dmg = 5 },
    });
    try std.testing.expect(again != null);
}

test "strike: latches one hit per swing, re-arms when the window closes, applies the reaction" {
    var vit = combat.Vitals.init(100, 8, 100);
    var latch = false;
    const c = mathx.v3(0, 1, 0);
    const active = Blade{ .active = true, .r = 0.4, .a = mathx.v3(0, 1, -1), .b = mathx.v3(0, 1, 1), .a0 = mathx.v3(0, 1, -1), .b0 = mathx.v3(0, 1, 1), .hit = .{ .dmg = 10, .poise = 20 } };
    const s = strike(&vit, &latch, c, 0.5, active);
    try std.testing.expect(s != null);
    try std.testing.expectEqual(combat.HitResult.light, s.?.reaction);
    try std.testing.expect(latch);
    try std.testing.expect(strike(&vit, &latch, c, 0.5, active) == null);
    _ = strike(&vit, &latch, c, 0.5, .{ .active = false });
    try std.testing.expect(!latch);
    try std.testing.expect(strike(&vit, &latch, mathx.v3(9, 1, 0), 0.5, active) == null);
}

test "A SWUNG WEAPON REACHES WHAT IT CROSSED, and nothing it went over" {
    const hero = v3(0, 0, 2.0);
    const level = [2]rl.Vector3{ v3(0, 1.1, 0.4), v3(0, 1.1, 2.1) };
    try std.testing.expect(weaponReaches(level, level, hero, 0.6));
    const over = [2]rl.Vector3{ v3(0, 2.9, 0.4), v3(0, 2.9, 2.1) };
    try std.testing.expect(!weaponReaches(over, over, hero, 0.6));
    const short = [2]rl.Vector3{ v3(0, 1.1, -0.6), v3(0, 1.1, 0.8) };
    try std.testing.expect(!weaponReaches(short, short, hero, 0.6));
    const a = [2]rl.Vector3{ v3(-1.4, 1.1, 2.0), v3(-0.2, 1.1, 2.0) };
    const b = [2]rl.Vector3{ v3(0.2, 1.1, 2.0), v3(1.4, 1.1, 2.0) };
    try std.testing.expect(!weaponReaches(a, a, hero, 0.15));
    try std.testing.expect(!weaponReaches(b, b, hero, 0.15));
    try std.testing.expect(weaponReaches(a, b, hero, 0.15));
}

test "THE SWING RIBBON ONLY RECORDS A BLADE THAT MOVED, and it expires" {
    var t = Trail(4){};
    const base = v3(0, 1.1, 0.2);
    t.push(base, v3(0, 1.1, 1.4), v3(0, 1.1, 1.4 + TRAIL_SWEEP_MIN * 0.5), 0.3);
    try std.testing.expect(t.s[t.head].age >= mathx.LONG_AGO);
    t.push(base, v3(0, 1.1, 1.4), v3(0.9, 1.1, 1.4), 0.3);
    try std.testing.expectApproxEqAbs(@as(f32, 0), t.s[t.head].age, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.2 + 0.3 * 1.2), t.s[t.head].a.z, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1.4), t.s[t.head].b.z, 1e-6);
    t.age(0.4);
    try std.testing.expect(t.s[t.head].age > 0.39);
    t.reset();
    for (t.s) |s| try std.testing.expect(s.age >= mathx.LONG_AGO);
}

test "A SWING STARTS SLOW ENOUGH TO BE SEEN, then whips" {
    try std.testing.expectApproxEqAbs(@as(f32, 0), swingCurve(0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1), swingCurve(1), 1e-5);
    try std.testing.expect(swingCurve(0.25) < 0.10);
    try std.testing.expect(1.0 - swingCurve(0.75) > 2.0 * swingCurve(0.25));
    var prev: f32 = -1;
    var u: f32 = 0;
    while (u <= 1.0001) : (u += 1.0 / 64.0) {
        const now = swingCurve(u);
        try std.testing.expect(now >= prev);
        prev = now;
    }
    try std.testing.expect(swingCurve(0.5) < 0.5);
}


var lensAt: rl.Vector3 = mathx.zero3;
var lensFwd: rl.Vector3 = v3(0, 0, 1);
var lensRight: rl.Vector3 = v3(1, 0, 0);
var lensUp: rl.Vector3 = v3(0, 1, 0);

pub fn setLens(at: rl.Vector3, fwd: rl.Vector3) void {
    lensAt = at;
    lensFwd = fwd;
    var r = mathx.crossV(fwd, v3(0, 1, 0));
    const rl2 = mathx.lenV(r);
    if (rl2 > 1e-4) {
        r = mathx.scaleV(r, 1.0 / rl2);
        lensRight = r;
        lensUp = mathx.crossV(r, fwd);
    }
}

/// THE SPHERE A BODY IS CULLED BY, centred on its FEET, because `pos` and `bodyR` are the only two reads valid before
/// a rig's first `pose`. Over the longest thing anything swings: the knight's overhead carries his tip 7.84 m up.
pub const DRAW_BOUND: f32 = 10.0;

var drawCull: ?env.Cull = null;
var drawReach: f32 = 1e9;

/// The pass being drawn, or null to draw every body.
pub fn setCull(cull: ?env.Cull, reach: f32) void {
    drawCull = cull;
    drawReach = reach;
}

pub fn boundOf(f: anytype) f32 {
    const r = if (comptime @hasDecl(std.meta.Child(@TypeOf(f)), "bodyR")) f.bodyR() else 0;
    return DRAW_BOUND + r;
}

fn drawn(f: anytype) bool {
    const cull = drawCull orelse return true;
    return env.bodyDrawn(cull, f.pos, boundOf(f), drawReach);
}

/// Metres from what a body could TOUCH inside which it poses whatever the lens sees: over the shadow box (`env.shadowBox`
/// is 76.4 m), over the widest aggro ring (30 m), and over every reach that reads a BONE (the hollow's `TOLL_R`, 34).
pub const POSE_NEAR: f32 = 90.0;
/// `pose` runs in `update` and the lens is set in `drawScene`, so the view test is a frame stale and carries a frame of travel.
const POSE_SLACK: f32 = 6.0;

var poseAt: rl.Vector3 = mathx.zero3;
var poseView: ?env.View = null;
var poseReach: f32 = 1e9;

pub fn setPoseLens(at: rl.Vector3, view: ?env.View, reach: f32) void {
    poseAt = at;
    poseView = view;
    poseReach = reach;
}

/// FALSE ONLY FOR A BODY NOTHING WILL SEE OR TOUCH THIS FRAME. `xf` holds its last pose while this answers false, so a rig may skip its chain.
pub fn posed(f: anytype) bool {
    // `xf` is `undefined` until a rig has run once, and that once is inside `spawnAs`, before any lens is set.
    if (!f.leash.posedOnce) {
        f.leash.posedOnce = true;
        return true;
    }
    const near = POSE_NEAR * POSE_NEAR;
    if (mathx.dist2XZ(f.pos, poseAt) <= near) return true;
    if (comptime @hasField(@TypeOf(f.*), "threat")) {
        if (mathx.dist2XZ(f.pos, f.threat.at) <= near) return true;
    }
    const vw = poseView orelse return true;
    return vw.visible(f.pos, boundOf(f) + POSE_SLACK, poseReach);
}

/// Past this a mote of any size is under a pixel and the haze has most of it (`gfx.HAZE_DENSITY` at 60 m is over half, and more in a storm).
pub const MOTE_REACH: f32 = 60.0;
/// …and how far off the view axis a pool has to be before it is dropped, as a COSINE. -0.45 is 117 degrees off the lens: past the corner of any frustum this game can produce.
const MOTE_BEHIND: f32 = -0.45;

pub fn motesVisible(at: rl.Vector3, r: f32) bool {
    const d = mathx.subV(at, lensAt);
    const dist2 = d.x * d.x + d.y * d.y + d.z * d.z;
    const reach = MOTE_REACH + r;
    if (dist2 > reach * reach) return false;
    if (dist2 <= r * r * 2.25) return true;
    const dist = @sqrt(@max(dist2, 1e-6));
    return (d.x * lensFwd.x + d.y * lensFwd.y + d.z * lensFwd.z) / dist > MOTE_BEHIND;
}

test "THE MOTE GATE NEVER DROPS SOMETHING YOU COULD SEE" {
    setLens(mathx.zero3, v3(0, 0, 1));
    var d: f32 = 1.0;
    while (d < MOTE_REACH) : (d += 1.0) try std.testing.expect(motesVisible(v3(0, 0, d), 1.5));
    var deg: f32 = 0;
    while (deg <= 90.0) : (deg += 5.0) {
        const a = mathx.radians(deg);
        try std.testing.expect(motesVisible(v3(mathx.sinf(a) * 20.0, 0, mathx.cosf(a) * 20.0), 1.5));
    }
    try std.testing.expect(!motesVisible(v3(0, 0, -20.0), 1.5));
    try std.testing.expect(!motesVisible(v3(0, 0, MOTE_REACH + 10.0), 1.5));
    try std.testing.expect(motesVisible(v3(0, 0, -1.0), 6.0));
    try std.testing.expect(motesVisible(mathx.zero3, 6.0));
}

test "EVERY CREATURE IS CLASSIFIED, and the water is only home to the two it belongs to" {
    const envWadePin = @import("../world/env.zig").WADE_MAX;
    var waterfaring: usize = 0;
    var still: usize = 0;
    for (std.enums.values(wf.FoeKind)) |k| {
        const t = traitsOf(k);
        const lim = wadeLimit(k, 1.8);
        switch (t.gait) {
            .walking => {
                try std.testing.expect(lim > 0.2 and lim < 1.8);
                try std.testing.expect(lim < envWadePin);
            },
            .waterfaring => {
                waterfaring += 1;
                try std.testing.expect(lim > 100.0);
            },
            .flying, .rooted => {
                still += 1;
                try std.testing.expect(lim > 100.0);
            },
        }
    }
    try std.testing.expectEqual(@as(usize, 2), waterfaring);
    try std.testing.expectEqual(Gait.waterfaring, traitsOf(.toad).gait);
    try std.testing.expectEqual(Gait.waterfaring, traitsOf(.fen_lurker).gait);
    try std.testing.expectEqual(Nature.demon, traitsOf(.fen_lurker).nature);
    try std.testing.expect(still >= 4);
    std.debug.print("\n  wade: a 1.8 m walker turns back at {d:.2} m, where the hero goes to {d:.2} m\n", .{ wadeLimit(.archer, 1.8), envWadePin });
}


pub const ENTRY_BOLUS: f32 = 0.34;

pub const Soak = struct {
    inside: bool = false,

    pub fn step(self: *Soak, now: bool, dt: f32, rate: f32) f32 {
        if (!now) {
            self.inside = false;
            return 0;
        }
        if (!self.inside) {
            self.inside = true;
            return rate * ENTRY_BOLUS;
        }
        return rate * dt;
    }
};

test "A CLOUD BILLS YOU ON ENTRY AND THEN ON THE CLOCK" {
    var s = Soak{};
    const dt: f32 = 1.0 / 60.0;
    const first = s.step(true, dt, 24.0);
    const after = s.step(true, dt, 24.0);
    std.debug.print("\n  soak: stepping in costs {d:.2}, each frame after costs {d:.3}\n", .{ first, after });
    try std.testing.expect(first > after * 10.0);
    try std.testing.expectApproxEqAbs(@as(f32, 24.0 * ENTRY_BOLUS), first, 1e-4);
    try std.testing.expectEqual(@as(f32, 0), s.step(false, dt, 24.0));
    try std.testing.expect(s.step(true, dt, 24.0) > after * 10.0);
}


test "legacy emitters select distinct matter, haze and contact sprites" {
    var pool = [_]Particle{.{}} ** 84;
    var head: usize = 0;
    var rng = mathx.Rng.init(0xFEED);
    for (0..14) |_| emitPart(&pool, &head, .{ .p = v3(0, 0.1, 0), .life = 0.5, .r0 = 0.08, .r1 = 0.22, .col = DUST });
    emitPart(&pool, &head, .{ .p = v3(0, 0.6, 0), .life = 0.07, .r0 = 0.10, .r1 = 0.03, .col = HIT_FLASH, .add = true });
    for (0..2) |_| emitPart(&pool, &head, .{ .p = v3(0, 0.6, 0), .life = 0.6, .r0 = 0.05, .r1 = 0.16, .col = HIT_HAZE });
    var blood = Spray{
        .fanLo = 0.6, .fanHi = 3.8, .upLo = 0.8, .upHi = 3.6,
        .lifeLo = 0.45, .lifeHi = 0.85, .rLo = 0.028, .rHi = 0.055,
        .r1 = 0.008, .col = BLOOD, .grav = BLOOD_GRAV, .drag = BLOOD_DRAG,
    };
    blood.stretch = BLOOD_STRETCH;
    spray(&pool, &head, &rng, v3(0, 0.6, 0), v3(1, 0, 0), 18, 6.4, 1.0, blood);
    for (0..14) |_| emitPart(&pool, &head, .{ .p = v3(0, 0.1, 0), .life = 0.5, .r0 = 0.08, .r1 = 0.22, .col = DUST });

    var live: usize = 0;
    for (&pool) |*q| {
        if (q.life <= 0) continue;
        live += 1;
        if (q.add) {
            try std.testing.expectEqual(ParticleStyle.flash, particleStyle(q));
        } else if (q.r1 > q.r0) {
            try std.testing.expectEqual(ParticleStyle.smoke, particleStyle(q));
        } else {
            try std.testing.expectEqual(ParticleStyle.grain, particleStyle(q));
        }
    }
    try std.testing.expect(live > 55);
}

test "A SLEEP PROC PUTS A CREATURE DOWN — through `grip.downed`, which is the door twenty of them handle" {
    var vit = combat.Vitals.initFoe(400, 999, 999);
    var root = combat.Root{};
    var chill = combat.Chill{};
    const dt: f32 = 1.0 / 60.0;

    vit.build(.sleep, combat.ailRow(.sleep).max * 0.5);
    var g = grip(&root, &chill, &vit, dt, mathx.zero3);
    try std.testing.expect(!g.downed);
    try std.testing.expect(!vit.asleep());

    vit.build(.sleep, combat.ailRow(.sleep).max);
    g = grip(&root, &chill, &vit, dt, mathx.zero3);
    try std.testing.expect(g.downed);
    try std.testing.expect(vit.asleep());
    g = grip(&root, &chill, &vit, dt, mathx.zero3);
    try std.testing.expect(!g.downed);
    try std.testing.expect(vit.asleep());

    var t: f32 = 0;
    while (t < combat.ailRow(.sleep).dur + 0.2) : (t += dt) _ = grip(&root, &chill, &vit, dt, mathx.zero3);
    std.debug.print("\n  sleep: down on the proc, {d:.1} s of clock, then awake\n", .{combat.ailRow(.sleep).dur});
    try std.testing.expect(!vit.asleep());
}

test "A STAGGER CUT AT THE APEX FALLS THE HALF OF THE ARC IT HAD LEFT, AT EVERY FRAME RATE" {
    const apex: f32 = 0.34;
    const flight: f32 = 0.44;
    for ([_]f32{ 30, 60, 144 }) |hz| {
        var f = Fall{};
        f.carry(apex, 0.5, apex, flight);
        var t: f32 = 0;
        while (f.lift > 0) : (t += 1.0 / hz) _ = f.step(1.0 / hz);
        try std.testing.expectApproxEqAbs(flight * 0.5, t, 1.5 / hz);
    }
}

test "A SLEEPING BODY STAYS DOWN PAST ITS STUN CLOCK, AND A PARRY THAT LEFT THE STANCE STILL REELS IT" {
    const Hollow = @import("hollow.zig").Hollow;
    const dt: f32 = 1.0 / 60.0;
    var h = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    h.vit.build(.sleep, combat.ailRow(.sleep).max * 4);
    var t: f32 = 0;
    while (t < combat.FOE_HEAVY_STUN_DUR + 0.5) : (t += dt) _ = h.update(dt, v3(0, 0, 250), 300, .{});
    try std.testing.expect(h.vit.asleep());
    try std.testing.expect(h.staggered());

    var p = Hollow.spawn(mathx.zero3, 0, 1.0, 0.3);
    _ = parryBroke(&p);
    try std.testing.expect(p.vit.stunned());
}

test "DEATH WINS THE FRAME — a corpse is never also DOWNED, or the stagger stands it back up" {
    var vit = combat.Vitals.initFoe(400, 999, 999);
    var root = combat.Root{};
    var chill = combat.Chill{};
    const dt: f32 = 1.0 / 60.0;

    vit.build(.poison, combat.ailRow(.poison).max);
    _ = vit.tickAils(dt);
    try std.testing.expect(vit.ailOn(.poison));
    vit.hp = 0.05;
    vit.build(.sleep, combat.ailRow(.sleep).max);

    const g = grip(&root, &chill, &vit, dt, mathx.zero3);
    std.debug.print("\n  one frame: killed={}, downed={} (both would resurrect it)\n", .{ g.killed, g.downed });
    try std.testing.expect(g.killed);
    try std.testing.expect(!g.downed);
    try std.testing.expect(vit.dead);

    var t: f32 = 0;
    while (t < combat.ailRow(.sleep).dur) : (t += dt) {
        try std.testing.expect(!grip(&root, &chill, &vit, dt, mathx.zero3).downed);
    }
}

test "A CHARMED BODY WITH NOTHING TO TURN ON DOES NOT TURN BACK ON HIM" {
    var t = Threat{ .charmed = true };
    t.tick(1.0 / 60.0, 4.0, mathx.LONG_AGO, false);
    try std.testing.expectEqual(Victim.foe, t.on);

    try std.testing.expect(t.shotTarget() == null);
    var c = Threat{ .confused = true, .pick = .{ .group = 0, .idx = 0 }, .distFoe = 2.0 };
    c.tick(1.0 / 60.0, 9.0, mathx.LONG_AGO, false);
    try std.testing.expectEqual(Victim.foe, c.on);
    c.distFoe = 12.0;
    c.tick(1.0 / 60.0, 3.0, mathx.LONG_AGO, false);
    try std.testing.expectEqual(Victim.hero, c.on);
}

test "AN IDLE AI IS OFF UNTIL A MAP SAYS OTHERWISE — every unit holds its post as it always did" {
    var p = Post{};
    try std.testing.expectEqual(Ai.hold, p.ai);
    try std.testing.expect(!p.idles());
    var t: f32 = 0;
    while (t < 30.0) : (t += 1.0 / 60.0) try std.testing.expect(p.want(1.0 / 60.0, mathx.zero3) == null);
}

test "A ROAM MARK THE BODY CANNOT CLOSE ON IS GIVEN UP, AND ONE IT IS WALKING TO IS NOT" {
    const dt: f32 = 1.0 / 60.0;
    var p = Post{};
    p.arm(.roam, mathx.zero3, &.{}, 0.3);
    _ = p.want(dt, mathx.zero3).?;
    var t: f32 = 0;
    while (p.want(dt, mathx.zero3) != null) : (t += dt) {
        if (t > 10) return error.TestUnexpectedResult;
    }
    try std.testing.expect(t <= 2 * STALL_BAIL + 2 * dt);

    var q = Post{};
    q.arm(.roam, mathx.zero3, &.{}, 0.3);
    var at = mathx.zero3;
    const mark = q.want(dt, at).?;
    while (true) {
        at = mathx.addV(at, mathx.scaleV(mathx.dirXZ(at, mark), 0.7 * dt));
        if (mathx.distXZ(at, mark) <= ARRIVE) break;
        try std.testing.expectEqualDeep(mark, q.want(dt, at).?);
    }
}

test "THE JUNKYARD DOG IS LEASHED OR IT IS NOT — one never leaves its post, the other never comes back" {
    const dt = 1.0 / 60.0;
    const home = mathx.ground(10, -4);
    for ([_]Ai{ .roam, .roam_free }) |ai| {
        var p = Post{};
        p.arm(ai, home, &.{}, 0.31);
        var at = home;
        var far: f32 = 0;
        var stood: f32 = 0;
        var walked: f32 = 0;
        var t: f32 = 0;
        while (t < 600.0) : (t += dt) {
            if (p.want(dt, at)) |go| {
                const d = mathx.dirXZ(at, go);
                at = v3(at.x + d.x * 1.6 * dt, at.y, at.z + d.z * 1.6 * dt);
                walked += dt;
            } else stood += dt;
            far = mathx.maxF(far, mathx.distXZ(at, home));
        }
        std.debug.print("\n  {s}: strayed {d:.1} m from its post over 10 min, walking {d:.0}% of it\n", .{ @tagName(ai), far, walked / (walked + stood) * 100.0 });
        try std.testing.expect(far > ROAM_R * 0.5);
        try std.testing.expect(stood > 30.0);
        if (ai == .roam) {
            try std.testing.expect(far <= ROAM_R + 1.5);
        } else {
            try std.testing.expect(far > ROAM_R * 3.0);
        }
    }
}

test "AN AMBLE IS EASED, AND THE EASE IS THE BODY'S — `accel` moves the mass, not just the gait blend" {
    const Body = struct {
        pos: rl.Vector3 = mathx.zero3,
        post: Post = .{},
        speed: f32 = 0,
        facing: f32 = 0,
    };
    const dt = 1.0 / 60.0;
    const WALK: f32 = 2.0;
    const ACCEL: f32 = 4.0;
    var b = Body{};
    b.post.arm(.roam_free, mathx.zero3, &.{}, 0.2);
    var moved: f32 = 0;
    var spd: f32 = 0;
    var yaw: ?f32 = null;
    try std.testing.expect(postAmble(&b, dt, 400, WALK, ACCEL, 99.0, 10.0, 6.0, &moved, &spd, &yaw));
    try std.testing.expectApproxEqAbs(b.speed * dt, moved, 1e-6);
    try std.testing.expect(moved < WALK * dt * 0.5);
    var t: f32 = 0;
    while (t < 1.0) : (t += dt) _ = postAmble(&b, dt, 400, WALK, ACCEL, 99.0, 10.0, 6.0, &moved, &spd, &yaw);
    try std.testing.expect(b.speed > WALK * 0.95);
    std.debug.print("\n  amble: first frame covers {d:.4} m of a {d:.4} m step, and is at speed {d:.2}/{d:.2} after a second\n", .{ WALK * dt * (ACCEL * dt / WALK), WALK * dt, b.speed, WALK });
}

test "the lurker's water is a band, and the pool the brush digs sits inside it" {
    const band = poolBand(.fen_lurker).?;
    try std.testing.expect(band[0] < band[1]);
    try std.testing.expect(env.dwellerDepth() > band[0] and env.dwellerDepth() <= band[1]);
    try std.testing.expect(poolBand(.toad) == null);
    try std.testing.expectApproxEqAbs(env.dwellerFloor(), wf.heightOf(wf.heightByte(env.dwellerFloor())), 1e-5);
    std.debug.print("\n  water-dweller pool: floor {d:.2} m, {d:.3} m of water; the lurker's band {d:.2}..{d:.2}\n", .{ env.dwellerFloor(), env.dwellerDepth(), band[0], band[1] });
}

test "A PATROL WALKS ITS ROUTE AND TURNS ROUND — post out to the last point and back, never teleporting" {
    const dt = 1.0 / 60.0;
    const home = mathx.ground(0, 0);
    var p = Post{};
    p.arm(.patrol, home, &.{ .{ .x = 8, .z = 0 }, .{ .x = 8, .z = 9 } }, 0.4);
    var at = home;
    var hitHome: usize = 0;
    var hitEnd: usize = 0;
    var far: f32 = 0;
    var t: f32 = 0;
    while (t < 200.0) : (t += dt) {
        const go = p.want(dt, at) orelse continue;
        const d = mathx.dirXZ(at, go);
        at = v3(at.x + d.x * 2.0 * dt, at.y, at.z + d.z * 2.0 * dt);
        far = mathx.maxF(far, mathx.distXZ(at, home));
        if (mathx.distXZ(at, home) < 1.2) hitHome += 1;
        if (mathx.distXZ(at, mathx.ground(8, 9)) < 1.2) hitEnd += 1;
    }
    std.debug.print("  patrol: reached its far point and its post again, {d} and {d} frames of it; furthest {d:.1} m\n", .{ hitEnd, hitHome, far });
    try std.testing.expect(hitEnd > 0 and hitHome > 0);
    try std.testing.expect(far < mathx.distXZ(home, mathx.ground(8, 9)) + 1.5);

    var empty = Post{};
    empty.arm(.patrol, home, &.{}, 0.4);
    try std.testing.expect(empty.want(dt, home) == null);

    var many: [MAX_WP + 4]Wp = undefined;
    for (&many, 0..) |*w, i| w.* = .{ .x = @floatFromInt(i), .z = 0 };
    var big = Post{};
    big.arm(.patrol, home, &many, 0.4);
    try std.testing.expectEqual(@as(u8, MAX_WP), big.nwp);
}

test "WHAT ORDERS COST A FRAME — the idle-frame walk, at the map's own foe limit" {
    var posts: [512]Post = undefined;
    const home = mathx.ground(0, 0);
    for (&posts, 0..) |*p, i| p.arm(if (i % 2 == 0) .roam else .patrol, home, &.{ .{ .x = 9, .z = 0 }, .{ .x = 9, .z = 9 } }, @as(f32, @floatFromInt(i % 97)) / 97.0);
    const dt: f32 = 1.0 / 60.0;
    var timer = try std.time.Timer.start();
    const FRAMES = 600;
    var walked: usize = 0;
    for (0..FRAMES) |_| {
        for (&posts) |*p| {
            if (p.want(dt, home) != null) walked += 1;
        }
    }
    const us = @as(f64, @floatFromInt(timer.read())) / 1000.0 / @as(f64, @floatFromInt(FRAMES));
    std.debug.print("\n  orders: {d} bodies asked every frame costs {d:.1} us — {d:.3}% of a 16.7 ms frame\n", .{ posts.len, us, 100.0 * us / 16700.0 });
    try std.testing.expect(walked > 0);
}

test "AND IT LANDS ON THE BODY — the bench learns the number the fight uses, not the figure in the file" {
    const Body = struct { vit: combat.Vitals = combat.Vitals.initFoe(200, 20, 50) };
    var early = Body{};
    armStats(&early, .toad);
    try std.testing.expectApproxEqAbs(@as(f32, 20), early.vit.poiseMax, 1e-3);
    try std.testing.expectEqual(early.vit.poiseMax, early.vit.poise);

    var late = Body{};
    armStats(&late, .fungal_magus);
    try std.testing.expectApproxEqAbs(20.0 * poiseCurve(.fungal_magus), late.vit.poiseMax, 1e-3);
    try std.testing.expectEqual(late.vit.poiseMax, late.vit.poise);
    try std.testing.expectApproxEqAbs(late.vit.poiseMax, foestat.pools(.fungal_magus).poise, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 200), late.vit.hpMax, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 50), late.vit.stanceMax, 1e-3);
    std.debug.print(
        "\n  curve on the body: off the same authored 20 poise, a toad keeps {d:.0} and a fungal magus carries {d:.0}\n",
        .{ early.vit.poiseMax, late.vit.poiseMax },
    );
}

test "A BODY OUTSIDE ITS HOUR IS NOT THERE — the sense is bent, the blade misses, and the fade is the window itself" {
    const Body = struct {
        pos: rl.Vector3 = mathx.zero3,
        leash: Leash = .{},
        threat: Threat = .{},
        facing: f32 = 0,
        hitLatch: bool = false,
        vit: combat.Vitals = combat.Vitals.initFoe(100, 10, 20),
        fn centerWorld(_: *const @This()) rl.Vector3 {
            return mathx.zero3;
        }
        fn hurtRadius(_: *const @This()) f32 {
            return 1.0;
        }
    };
    const blade = Blade{ .active = true, .r = 0.4, .hit = .{ .dmg = 9, .poise = 2, .stance = 2 } };

    var out = Body{};
    out.leash.win = .{ .when = .night, .in = 0 };
    try std.testing.expect(offField(&out));
    try std.testing.expectEqual(mathx.LONG_AGO, senseHero(&out.leash, mathx.zero3, mathx.ground(0, 1), 15));
    try std.testing.expect(reached(&out, blade) == null);
    try std.testing.expectEqual(@as(f32, 100), out.vit.hp);

    var here = Body{};
    here.leash.win = .{ .when = .night, .in = 1 };
    try std.testing.expect(!offField(&here));
    try std.testing.expectApproxEqAbs(@as(f32, 1), senseHero(&here.leash, mathx.zero3, mathx.ground(0, 1), 15), 1e-4);
    try std.testing.expect(reached(&here, blade) != null);
    try std.testing.expect(here.vit.hp < 100);

    try std.testing.expectEqual(@as(f32, 1), Win.shareOf(.any, 0));
    try std.testing.expectEqual(@as(f32, 1), Win.shareOf(.any, 1));
    try std.testing.expectEqual(@as(f32, 0), Win.shareOf(.night, 1));
    try std.testing.expectEqual(@as(f32, 1), Win.shareOf(.night, 0));
    try std.testing.expectEqual(@as(f32, 1), Win.shareOf(.day, 1));
    var edge = Win{ .when = .night, .in = WIN_SOLID };
    try std.testing.expect(!edge.shut());
    edge.in = WIN_SOLID - 0.01;
    try std.testing.expect(edge.shut());
    std.debug.print("\n  window: a body is real from {d:.2} of its share up, and that share IS its alpha\n", .{WIN_SOLID});

    var loose = struct { pos: rl.Vector3 = mathx.zero3 }{};
    try std.testing.expect(!offField(&loose));
}

test "AND THE HOUR IS ARMED OFF THE MAP ROW, both ways a group is filled" {
    const Body = struct {
        pos: rl.Vector3 = mathx.zero3,
        leash: Leash = .{},
        vit: combat.Vitals = combat.Vitals.initFoe(10, 1, 1),
        fn spawn(home: rl.Vector3, _: f32, _: f32, _: f32) @This() {
            return .{ .pos = home };
        }
        fn spawnAs(_: u8, home: rl.Vector3, _: f32, _: f32, _: f32) @This() {
            return .{ .pos = home };
        }
    };
    const m = try std.testing.allocator.create(wf.Map);
    defer std.testing.allocator.destroy(m);
    m.blank("hours");
    m.foes[0] = .{ .kind = .shade, .x = 0, .z = 0 };
    m.foes[1] = .{ .kind = .shade, .x = 3, .z = 0, .when = .day };
    m.nfoes = 2;

    var out: [4]Body = undefined;
    var n: usize = 0;
    resetGroup(Body, &out, &n, m, .shade);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectEqual(wf.FoeWhen.night, out[0].leash.win.when);
    try std.testing.expectEqual(wf.FoeWhen.day, out[1].leash.win.when);

    n = 0;
    const Role = struct {
        fn of(k: wf.FoeKind) ?u8 {
            return if (k == .shade) 0 else null;
        }
    };
    resetRoles(Body, u8, &out, &n, m, Role.of);
    try std.testing.expectEqual(wf.FoeWhen.night, out[0].leash.win.when);
    try std.testing.expectEqual(wf.FoeWhen.day, out[1].leash.win.when);
}
