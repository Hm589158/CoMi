extends RefCounted
## Royal Throne: everything happens on its own screen (hall.gd), which data/content.json adds to the
## screens registry together with its main-menu button. Nothing in matches is touched
## ("network": "client"), so the mod never splits LAN rooms.

func _mod_init(c: ModContext) -> void:
	c.logger.info("Royal Throne ready: open the hall from the ROYAL THRONE button on the main menu")
