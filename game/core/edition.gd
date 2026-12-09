class_name Edition
## The game ships as one app (com.hamani.comi.offline). The Extended edition (G25) is gone: Zombies
## Survival, the only system it added, is now a Workshop mod (CoMI-Mod-Registry, comi_zombies).
## The class stays because mods can read it (GameApi.edition()/is_extended()) and a mode may still
## declare "edition": "extended"; no export sets the "extended" feature any more, so a build is
## Classic unless `--extended` (after `--`) is passed on desktop or a test forces it.

static var _forced := -1

static func extended() -> bool:
	if _forced >= 0: return _forced == 1
	return OS.has_feature("extended") or "--extended" in OS.get_cmdline_user_args()

## Tests: run as one edition or the other (-1 goes back to the build's own).
static func force(on: int) -> void:
	_forced = on

static func label() -> String:
	return "EXTENDED" if extended() else "CLASSIC"
