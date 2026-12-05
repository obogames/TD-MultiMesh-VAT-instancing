import bpy


base_action = "Armature|Take 001|BaseLayer"
sub_action = "arm|{}"

kf_ranges = [
    ("tpose", 1, 1),
    ("die_1", 2, 71),
    ("die_2", 72, 110),
    ("att_1", 111, 181),
    ("att_2", 182, 242),
    ("att_3", 243, 318),
    ("roar", 319, 387),
    ("beat", 388, 464),
    ("run", 465, 480),
    ("walk", 481, 513),
    ("walk_side", 514, 546),
    ("sit_eat", 547, 717),
    ("idle", 718, 838),
    ("sit_idle", 839, 999),
    ("dmg_1", 1000, 1041),
    ("dmg_2", 1042, 1062),
    ("pushup", 1064, 1083),
    ("sprint", 1084, 1103),
    ("sit_to_sleep", 1104, 1150),
    ("sleep_idle", 1150, 1209),
    ("sleep_to_sit", 1210, 1266),
    ("eat", 1267, 1359),
]


for action_name, kf_start, kf_end in kf_ranges:
    new_action = bpy.data.actions.get(base_action).copy()
    new_action.name = sub_action.format(action_name)

    for fc in new_action.fcurves:
        for i in reversed(range(0, len(fc.keyframe_points))):
            kfp = fc.keyframe_points[i]
            frame_number = int(kfp.co[0])
            if frame_number < kf_start or frame_number > kf_end:
                fc.keyframe_points.remove(kfp)

        offset = fc.keyframe_points[0].co[0]
        for kfp in fc.keyframe_points:
            kfp.co[0] = kfp.co[0] - offset
            kfp.handle_left[0] = kfp.handle_left[0] - offset
            kfp.handle_right[0] = kfp.handle_right[0] - offset
