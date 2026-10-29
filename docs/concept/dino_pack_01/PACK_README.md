# Primal Rift: Dino Pack 01

Six original starter dinos, one per element, as anime-style sprites plus game data and Godot 4 scripts.

| #      | Dino        | Element   | Based on           | Role      |
|--------|-------------|-----------|--------------------|-----------|
| PR-001 | Scorchcrest | Fire      | Dilophosaurus      | Striker   |
| PR-002 | Tidecleaver | Water     | Baryonyx           | Bruiser   |
| PR-003 | Voltdome    | Lightning | Pachycephalosaurus | Speedster |
| PR-004 | Bouldermaul | Earth     | Ankylosaurus       | Tank      |
| PR-005 | Fernback    | Grass     | Stegosaurus        | Support   |
| PR-006 | Galewing    | Wind      | Microraptor        | Evader    |

Every dino has the same 400 base-stat total, so balance comes from how the points are spread.

## Drop into your Godot project

Copy the folders so they land at these paths (the JSON and scripts expect them):

```
res://assets/dinos/*.png      sprites, 1024x1024, transparent, facing right
res://data/dinos.json         stats, moves, passives, Rift Surges, element chart
res://scripts/dino_db.gd      autoload
res://scripts/dino_sprite.gd  DinoSprite node
```

1. **Project > Project Settings > Globals > Autoload**: add `res://scripts/dino_db.gd` with the name `DinoDB`.
2. Add a `Sprite2D` to a scene, attach `dino_sprite.gd` (or add a **DinoSprite** node), and set `dino_id`.
   - `facing_left = true` for the opponent's side.
   - The node origin sits on the dino's feet, so put it on your ground line.
   - `idle_bob` gives a breathing loop; call `play_hit()` for a flash + knockback.
3. Import settings for the PNGs: Filter **Linear**. Turn **Mipmaps** on if you display them much smaller than 1024px.

```gdscript
var dmg := DinoDB.damage("scorchcrest", DinoDB.get_dino("scorchcrest")["moves"][1], "fernback")
var mult := DinoDB.element_multiplier("water", "fire")   # 1.5
```

`damage()` covers power, ATK/DEF, stat stages, element multiplier, Element Bond and crits. Move side effects (Burn, recoil, "uses DEF instead of ATK", priority, etc.) live in each move's `effect` text for your battle code to apply.

## Element wheel

Two triads. Strong = 1.5x, resisted = 0.67x, everything across triads is neutral.

- **Primal:** Fire > Grass > Water > Fire
- **Storm:** Earth > Lightning > Wind > Earth

Element Bond: 1.2x when a dino uses a move of its own element.

## Editing the art

`art/` holds the Python that draws every dino as SVG. The `.svg` files next to each PNG are the vector sources, so you can open them in Inkscape/Illustrator, or tweak colors at the top of each `art/<dino>.py` and re-render:

```
pip install cairosvg
cd art && python3 render.py            # all six
python3 render.py voltdome             # just one
```

## Notes

- These are 2D sprites. For true 3D models you'd want a modeler working from these as character sheets.
- Designs, names and the element wheel are original to Primal Rift; they don't reuse Dinosaur King characters or its species-element pairings.
