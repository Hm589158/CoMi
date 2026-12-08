# Vampire Deathmatch (example: gameplay overhaul, a rules mode)

- `main.gd` registers the mode `vampire_rules:vampire` in the `modes` registry. With no `layout`
  it is a **rules mode**: the deathmatch maps, teams, bots, kill limit and rewards, with the rules
  of `mode.gd`.
- `mode.gd` is added to the match only when this mode is played; its listeners are removed when
  the match ends. The two settings (health per kill, share drained) are changed in the Mod Manager.
- `"network": "mode"`: it never splits LAN rooms. Rules modes are single-player for now.
