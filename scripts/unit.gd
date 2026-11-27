extends RefCounted
## One squad member, or the captive. Plain data: main.gd runs the rules.

enum Posture { STAND, CROUCH, PRONE }
enum Stance { DEFEND, PATROL, BERSERK }

var id := 0
var team := 0            # 0 = player, 1 = AI, -1 = captive
var cls := ""
var letter := ""
var pos := Vector2.ZERO  # position on the flat logic plane
var hex := Vector2i.ZERO
var facing := 0.0        # radians
var hp := 100.0
var max_hp := 100.0
var armor := 0
var speed := 90.0
var vision := 8          # in hexes
var skill := 0.5         # 0..1, raises hit chance and aimed (head) shots
var weapon := {}
var ammo := -1           # -1 = unlimited
var max_ammo := -1
var animal := false
var smash_timer := 0.0
var smash_hex := Vector2i.ZERO
var bark := 0.0
var revealed := [0.0, 0.0]   # seconds each team can still see this unit (dog barks)
var net_pos := Vector2.ZERO  # online client: latest position from the host
var anim := 0.0              # walk-cycle clock, for drawing
var last_pos := Vector2.ZERO
var moving := false
var cooldown := 0.0
var posture := Posture.STAND
var stance := Stance.DEFEND
var path := []
var patrol_a := Vector2i.ZERO
var patrol_b := Vector2i.ZERO
var target = null
var scan := 0.0
var repath := 0.0
var leg_wound := false
var alive := true
var grab_timer := 0.0
var flash := 0.0
var hit_flash := 0.0
var heard_timer := 0.0
var heard_pos := Vector2.ZERO

# Captive only
var holder = null        # unit holding the chain
var home := Vector2i.ZERO
