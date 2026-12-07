# TD-MultiMesh-VAT-instancing

Draws thousands of animated units with a single MultiMesh draw call, using Vertex Animation
Textures (VAT): the skinned poses are baked into textures, and a vertex shader plays them.
Baking happens inside Godot (4.7, GL Compatibility), with no Blender step.

__**Demo**__: `mesh_vat/test_vat.tscn` (the main scene) spawns or removes units to match
the count you type, and shows render statistics.

## Usage

**1. Bake a VAT from skeleton+AnimationLibrary**
1. Open `tools/vat_bake.tscn`. Add a `VATBakeTool` node for each model
2. In the Inspector, set **Source Scene** (`.tscn` / `.fbx` / `.glb` with a Skeleton3D and an AnimationPlayer) and **Output Dir**.
3. Press **Load Animations**, then edit the clip list: names, `loop` (untick for death and other one-shot clips) and `in_place` (for walk clips that move forward).
4. Press **Bake**. The output is `<name>.tres` (a `VATModel`), plus a mesh, two textures and a material.


**2. Use it**: add a `MultiMeshInstance3D`, attach `vat/vat_crowd.gd` and set **Model** to the baked `.tres`:
```gdscript
var i := crowd.add_instance(Transform3D(Basis(), position))
crowd.play_loop(i, "Walk")          # random phase; optional speed
crowd.play_once(i, "Dead")          # from frame 0, then call hold_frame(i, "Dead") when done
crowd.remove_instance(i)            # swaps the last instance into slot i, returns its old index
```


----

## Features

Supported
- Skinned meshes (up to 8 weights per vertex), several meshes and surfaces per model, and static
  meshes moved by the animation (e.g. on a `BoneAttachment3D`)
- Any AnimationPlayer animation, including libraries imported from FBX/GLB, resampled at any fps,
  with smooth blending between frames
- Per-instance clip, phase and speed; loop, play once, or hold a frame
- Removing root motion per clip (`in_place`)
- Materials: albedo texture and colour, roughness, metallic, specular from `StandardMaterial3D`;
  the base texture is also found on common `ShaderMaterial` parameter names
- Shadows (the shadow pass uses the animated vertices)
- O(1) adding and removing of instances; capacity grows automatically

Not supported
- Blend shapes / shape keys, and animated materials or visibility
- `AnimationTree` blending, cross-fades between clips (switching is instant), and
  `SkeletonModifier3D` effects (IK, look-at, physics or spring bones)
- Normal maps, emission, transparency and per-instance tint or fade (the shader is opaque, albedo + PBR values)
- Per-instance culling and LOD: the MultiMesh is culled as one box
- Limits: about 2048 baked frames in total (Compatibility stores instance data as half floats),
  texture height 16384 rows, and a `play_once` clip replays after 60 s unless `hold_frame` is called

## References

Based on the ideas of [antzGames/Godot_Vertex_Animation_Textures_Plugin](https://github.com/antzGames/Godot_Vertex_Animation_Textures_Plugin)
and its Blender exporter [antzGames/Godot_VAT_Blender_Tool](https://github.com/antzGames/Godot_VAT_Blender_Tool).
This project bakes the textures in Godot instead, and uses its own shader and texture layout.
