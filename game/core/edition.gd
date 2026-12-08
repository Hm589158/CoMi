class_name Edition
## G25: the game ships as two separate apps built from this one project.
##  - Classic  (com.hamani.comi.offline):  the original game, as ported.
##  - Extended (com.hamani.comi.extended): the original game plus new systems that were never in it
##    (first: the Zombies survival mode, the built-in mod res://mods/comi_zombies/, which the Classic
##    export leaves out; Classic players can import it as a pack). Game code asks GameModes.
## The Extended export preset sets the custom feature "extended"; on desktop and in tests the
## command-line flag `--extended` (after `--`) selects it.

static var _forced := -1

static func extended() -> bool:
	if _forced >= 0: return _forced == 1
	return OS.has_feature("extended") or "--extended" in OS.get_cmdline_user_args()

## Tests: run as one edition or the other (-1 goes back to the build's own).
static func force(on: int) -> void:
	_forced = on

static func label() -> String:
	return "EXTENDED" if extended() else "CLASSIC"
