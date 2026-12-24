class_name BattleActor
extends RefCounted
## Party member in the SMRPGSS (RM2k3) battle system.

var id: int = 0
var display_name: String = ""
var level: int = 1
var hp: int = 1
var max_hp: int = 1
var sp: int = 0
var max_sp: int = 0
var atk: int = 0
var dfn: int = 0
var spi: int = 0
var agi: int = 0
var crit: bool = false
var crit_chance: int = 0
var face_index: int = 0
var battle_x: int = 0
var battle_y: int = 0
var battler_animation: int = 0
## RM2k battle animation id for the basic Attack command (actor unarmed_animation).
var unarmed_animation: int = 1
var battler_name: String = ""
var battler_index: int = 0
var sprite: TextureRect = null
var idle_frames: Array = []
var pose_lock: bool = false
## Frames (columns 0..2) of the current action pose, played like EasyRPG.
var pose_frames: Array = []
var pose_anim_t: float = 0.0
var pose_duration: float = 0.0
## Battle-animation pose (BattlerAnimationPose.animation_type == 1): the
## actor plays a battle animation on itself (Mario-Stand, Mario-RightHand...).
var anim_sprite: TextureRect = null
var pose_is_battle: bool = false
var pose_anim_id: int = 0
var pose_loop: bool = false
## EasyRPG LoopState_WaitAfterFinish: hold the last frame until the action ends.
var pose_hold: bool = false
var pose_holding: bool = false
var pose_frame_idx: int = -1
var pose_cells: Array = []
var pose_sheet: Texture2D = null
var pose_cell_px: float = 96.0
var pose_anim_pos: int = 2
var pose_timings: Array = []
var pose_timing_idx: int = 0
var pose_atlas: Dictionary = {}
var commands: Array = []
var skill_ids: Array = []

var atb: float = 0.0
var defending: bool = false
var alive: bool = true
var turn_count: int = 0
var last_action: int = -1


func reset_atb() -> void:
	atb = 0.0
