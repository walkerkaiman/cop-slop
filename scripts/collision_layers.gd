extends RefCounted
## The game's collision-layer contract, in one place so the driver bodies agree.
## Bit 0 (1)  = world: ground, roads, buildings, debris
## Bit 1 (2)  = police cars
## Bit 2 (4)  = civilian traffic
## Bit 6 (64) = a STRUCK building's static collider, for the length of the
## WRECKING BALL window. Godot resolves a pair only when each side's mask holds
## the other's layer, so moving the wall to bit 6 makes it solid for the chase
## (whose mask adds 64) and NOT colliding for the player car (mask 1|2|4, and
## the wall's own mask stops naming the player's layer). That is how the wall
## "opens" for the player alone without rebuilding a merged per-block trimesh.
const WORLD := 1
const COPS := 2
const TRAFFIC := 4
const OPEN_WALL := 64
const VEHICLES := COPS | TRAFFIC
