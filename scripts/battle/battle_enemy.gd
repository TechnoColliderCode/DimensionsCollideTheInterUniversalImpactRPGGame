class_name BattleEnemy
extends RefCounted
## Enemy battler in the SMRPGSS (RM2k3) battle system.

var id: int = 0
var display_name: String = ""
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
var miss: bool = false
var exp: int = 0
var gold: int = 0
var drop_id: int = 0
var drop_prob: int = 0
var battler_name: String = ""
var battler_hue: int = 0
## RM2k battle animation id for the basic Attack command.
var unarmed_animation: int = 1
var actions: Array = []
var x: int = 0
var y: int = 0
var invisible: bool = false
var index: int = 0

var atb: float = 0.0
var defending: bool = false
var alive: bool = true
var turn_count: int = 0
var node: TextureRect = null
var dead: bool = false
