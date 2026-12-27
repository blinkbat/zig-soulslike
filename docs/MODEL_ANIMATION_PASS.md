# Foe model and motion studies

The study numbers follow the append-only `worldfmt.FoeKind` roster, starting at 01. The three local plates in `shots/foe_beauty_01.png` through `03.png` use independent scales. The motion study in `shots/foe_motion.mp4` follows the bodies in place at normal speed.

| Studies | Model and motion work |
| --- | --- |
| 01–03 | Toad eyelids and horizontal pupils, Archer spine and hood, Cyclops eye, jaw and folded wrap |
| 04–06 | Kobold ear silhouettes, role colours, cloth folds and a flick travelling down the tail |
| 07–08 | Brood shell markings and different twitch rates for the two sizes |
| 09 | Mottled egg membrane and a two-part pulse |
| 10–12 | Skeletal guards, skull carriage, shield relief and the Shade’s hood and collar |
| 13–16 | Leechfly wing asymmetry, Rooted foliage and claw sway, Sporeling gills and cap tilt, Bone Knight solar shield and helm |
| 17–20 | Delver whiskers, Necromancer mantle, Fungal Deer petal hinges and ear flick, Mushroom Mage undercap and robe |
| 21–24 | Fen Lurker fins, Homunculus gills, Skitterer stride wrap and Ancient Priest yoke |
| 25–28 | Hollow bell interior, harness and rider, Mourner veil, Slumber Bloom radial opening and Cinder Wake ribs |
| 29–32 | Rotgorger paws and tail, Birchwight eye and crown, Salt Husk crystal growth and Fishman Spearman fins |
| 33–36 | Netter and Shaman hands and webbed feet, live Blinkbat membrane, Fungal Swordsman limb lengths and cap |
| 37–40 | Fungal Magus hood and legs, waking Owlbear, Druidess robe and trains, Mimic throat, spine and lid |
| 41–43 | Mastodon foot pads and ears, Ent acorn stems and branch tips, Slime surface and independent nucleus |

## Verification scope

The CPU studies use posed mesh vertices, normals and colours from the game. They omit the scene shader, textures, particles, world shadows and immediate-mode effects. A submerged Fen Lurker draws nothing at spawn. The Egg Sac uses its own draw path. The reel samples two 60 Hz simulation ticks per frame. These are local review captures, with no change to player graphics settings.

For an in-engine review, check the Blinkbat in both render passes during a blink, the deer from the side through clamp and release, and the hanging cloth during extreme strides. Compare the bright accents against the actual environment at gameplay camera distance.
