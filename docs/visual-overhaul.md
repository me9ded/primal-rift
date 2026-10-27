# Visual overhaul direction

## Art direction

Primal Rift should read as a hand-painted field guide to elemental dinosaurs: sculpted, readable creature silhouettes in a vivid but controlled world. Keep the existing graphic cel style, but give it a stronger value hierarchy, cooler painted shadows, warm key light, and richer midtones. Biomes can keep their own palettes while sharing the same shadow and highlight language. Rift energy is the accent, not a wash over the whole frame.

## Five largest visual weaknesses observed

1. **Washed daylight values.** The basin and battle captures have near-white clouds, bright cream paths, pale fog, and high ambient fill. The values merge and reduce environment depth.
2. **Creature material separation is limited.** Forged GLBs contain vertex-painted patterns, but every creature uses one lighting ramp and an inverted-hull outline. Large forms read, but lit, middle, and shadow planes do not separate consistently.
3. **Revival effects obscure the subject.** The tour capture at the revival chamber blooms to near-white over the creature, hiding its silhouette during the reveal.
4. **Field framing weakens focal scale.** The third-person view shows broad stretches of ground and small player/companion figures. Repeated vegetation fills space without giving distant landmarks stronger atmospheric separation.
5. **The HUD dominates the encounter frame.** The battle capture puts large plates, read/log boxes, action cards, banners, and prompts over the arena. It competes with the dinosaurs for attention.

## Scope and integration

This pass adjusts shared rendering resources and the environment builder. `src/world/env_kit.gd` creates lighting, sky, fog, and ground materials for both overworld regions and arenas, so palette and exposure changes affect all of them. `assets/shaders/creature.gdshader` is used by every forged dinosaur and humanoid skin, so its cel-band and flash-response changes affect both. Claude is editing battle presentation; this pass leaves `src/battle/battle_scene.gd` and `src/battle/battle_ui.gd` untouched. Encounter HUD and camera refinements can be integrated after that work lands.

`src/visual/dino_rig.gd` controls the same creature flash during revival and battle entry. The material shader now keeps more of the painted base color visible during that moment; if Claude changes flash timing/intensity for finishers, retain this material blend or tune it together with those effects.

## Benchmark and limits

The Verdant Basin encounter with Emberfang and Tidecrest is the benchmark. The automated tour provides real rendered captures on this Apple M2 using Godot 4.7.2's Forward Mobile renderer. It is useful for desktop visual inspection and rough performance readings, but it is not an iPhone device test.
