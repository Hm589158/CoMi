class_name ModResolver
extends RefCounted
## Which of the enabled mods can load, and in what order.
##
## Rules, in this order:
##  1. A required dependency must be installed, enabled, loadable and in its version range;
##     otherwise the mod is blocked ("needs X ^2.0, found 1.4").
##  2. Two mods in conflict (either side may declare it, with a version range) cannot both load:
##     the one that comes later (user order, then lower priority, then id) is blocked. Two mods
##     that both list the same thing in "replaces" (e.g. "main_menu", "bot_brain") are in conflict.
##  3. A cycle of required dependencies blocks every mod in it ("circular dependency: a -> b -> a").
##     A cycle made only of soft order rules (optional dependencies, load_after/before) drops those
##     rules, with a warning.
##  2b. Services: a required service ("services" in mod.json) must be provided by the game (host
##     "services") or by a loadable mod's "provides", in range; its provider loads first. Two mods
##     providing the same service are in conflict; a mod cannot "provide" a service of the game
##     (it replaces it at run time instead, ctx.replace_service).
##  4. Order: dependencies and service providers first; among mods free to go, the user's order, then higher priority,
##     then id. The result is the same on every machine for the same input.
## Blocking is repeated until nothing changes (a blocked dependency blocks its dependents).

class Result:
	extends RefCounted
	var order: Array = []        # ids, load order
	var blocked := {}            # id -> PackedStringArray of reasons
	var warnings := {}           # id -> PackedStringArray
	func block(id: String, why: String) -> void:
		if not blocked.has(id): blocked[id] = PackedStringArray()
		if not why in blocked[id]: blocked[id].append(why)
	func warn(id: String, why: String) -> void:
		if not warnings.has(id): warnings[id] = PackedStringArray()
		if not why in warnings[id]: warnings[id].append(why)

## `mods`: id -> ModManifest of every installed, valid mod (enabled or not).
## `enabled`: id -> true for the mods the player wants. `user_order`: ids the player ordered.
## `host`: {game_version, game_id} (a dependency on the game id checks the game version).
static func resolve(mods: Dictionary, enabled: Dictionary, user_order: Array, host: Dictionary) -> Result:
	var r := Result.new()
	var live := {}
	for id in mods:
		if enabled.get(id, false): live[id] = true
	var rank := _rank(mods, user_order)
	var changed := true
	while changed:
		changed = false
		for id in _sorted(live.keys(), rank):
			if not live.has(id): continue
			var m: ModManifest = mods[id]
			for dep in m.dependencies:
				var why := _dep_problem(str(dep), str(m.dependencies[dep]), mods, live, enabled, host)
				if why != "":
					r.block(id, why)
					live.erase(id)
					changed = true
					break
			if not live.has(id): continue
			for sv in m.services:
				var why := _service_problem(str(sv), str(m.services[sv]), mods, live, host)
				if why != "":
					r.block(id, why)
					live.erase(id)
					changed = true
					break
			if not live.has(id): continue
			for sv in m.provides:
				if (host.get("services", {}) as Dictionary).has(str(sv)):
					r.block(id, "provides %s, a service of the game itself (replace it at run time instead)" % sv)
					live.erase(id)
					changed = true
					break
			if not live.has(id): continue
			for other in _sorted(live.keys(), rank):
				if other == id or not live.has(other): continue
				var om: ModManifest = mods[other]
				var clash := (m.conflicts.has(other) and ModSemVer.satisfies(om.version, str(m.conflicts[other]))) \
					or (om.conflicts.has(id) and ModSemVer.satisfies(m.version, str(om.conflicts[id])))
				var shared := m.replaces.filter(func(x): return x in om.replaces)
				for sv in m.provides:
					if om.provides.has(sv): shared.append("service " + str(sv))
				if clash or not shared.is_empty():
					var loser: String = other if rank[id] < rank[other] else id
					var winner: String = id if loser == other else other
					if clash: r.block(loser, "conflicts with %s %s" % [winner, mods[winner].version])
					else: r.block(loser, "%s %s also replaces %s" % [winner, mods[winner].version, ", ".join(PackedStringArray(shared))])
					live.erase(loser)
					changed = true
					if loser == id: break
	# required-dependency cycles
	var hard := {}
	for id in live:
		hard[id] = []
		for dep in mods[id].dependencies:
			if live.has(str(dep)): hard[id].append(str(dep))
		for sv in mods[id].services:
			for p in _providers(str(sv), mods, live):
				if not p in hard[id]: hard[id].append(p)
	for cyc in _cycles(hard, rank):
		var path := " -> ".join(PackedStringArray(cyc + [cyc[0]]))
		for id in cyc:
			r.block(id, "circular dependency: " + path)
			live.erase(id)
	# blocking by cycles may strand dependents
	changed = true
	while changed:
		changed = false
		for id in _sorted(live.keys(), rank):
			for dep in mods[id].dependencies:
				if not live.has(str(dep)) and str(dep) != str(host.get("game_id", "")):
					r.block(id, "needs %s, which cannot load" % dep)
					live.erase(id)
					changed = true
					break
			if not live.has(id): continue
			for sv in mods[id].services:
				var why := _service_problem(str(sv), str(mods[id].services[sv]), mods, live, host)
				if why != "":
					r.block(id, why)
					live.erase(id)
					changed = true
					break
	# ordering graph: edge a -> b means a loads before b
	var before := {}   # id -> {id: true} that must come first
	for id in live: before[id] = {}
	for id in live:
		var m: ModManifest = mods[id]
		for dep in m.dependencies:
			if live.has(str(dep)): before[id][str(dep)] = true
		for dep in m.optional_dependencies:
			var d := str(dep)
			if not live.has(d): continue
			if ModSemVer.satisfies(mods[d].version, str(m.optional_dependencies[dep])): before[id][d] = true
			else: r.warn(id, "optional %s %s is not in range %s; ignored" % [d, mods[d].version, m.optional_dependencies[dep]])
		for sv in m.services:
			for p in _providers(str(sv), mods, live): before[id][p] = true
		for sv in m.optional_services:
			for p in _providers(str(sv), mods, live):
				if ModSemVer.satisfies(str(mods[p].provides[sv]), str(m.optional_services[sv])): before[id][p] = true
				else: r.warn(id, "optional service %s %s of %s is not in range %s; ignored" % [sv, mods[p].provides[sv], p, m.optional_services[sv]])
		for a in m.load_after:
			if live.has(str(a)): before[id][str(a)] = true
		for b in m.load_before:
			if live.has(str(b)): before[str(b)][id] = true
	# soft cycles: drop soft edges until acyclic (hard ones are already acyclic)
	var guard := 0
	while guard < 64:
		guard += 1
		var g := {}
		for id in before: g[id] = before[id].keys()
		var cycles := _cycles(g, rank)
		if cycles.is_empty(): break
		var cyc: Array = cycles[0]
		var dropped := false
		for i in cyc.size():
			var a: String = cyc[i]
			var b: String = cyc[(i + 1) % cyc.size()]
			if before[a].has(b) and not mods[a].dependencies.has(b) and not _needs_service_of(mods[a], mods[b]):
				before[a].erase(b)
				r.warn(a, "order rule with %s dropped: it formed a loop (%s)" % [b, " -> ".join(PackedStringArray(cyc))])
				dropped = true
				break
		if not dropped: break
	# Kahn, picking the best-ranked free mod each step
	var placed := {}
	while placed.size() < live.size():
		var best := ""
		for id in live:
			if placed.has(id): continue
			var free := true
			for d in before[id]:
				if not placed.has(d):
					free = false
					break
			if free and (best == "" or rank[id] < rank[best]): best = id
		if best == "":   # cannot happen after cycle removal; place the rest by rank
			for id in _sorted(live.keys(), rank):
				if not placed.has(id):
					placed[id] = true
					r.order.append(id)
			break
		placed[best] = true
		r.order.append(best)
	return r

static func _dep_problem(dep: String, rng: String, mods: Dictionary, live: Dictionary, enabled: Dictionary, host: Dictionary) -> String:
	if dep == str(host.get("game_id", "")):
		var gv := str(host.get("game_version", "0.0.0"))
		return "" if ModSemVer.satisfies(gv, rng) else "needs the game %s, this is %s" % [rng, gv]
	if not mods.has(dep): return "needs %s %s, which is not installed" % [dep, rng]
	if not enabled.get(dep, false): return "needs %s, which is disabled" % dep
	if not ModSemVer.satisfies(mods[dep].version, rng): return "needs %s %s, found %s" % [dep, rng, mods[dep].version]
	if not live.has(dep): return "needs %s, which cannot load" % dep
	return ""

## Why a required service cannot be had ("" when it can).
static func _service_problem(sv: String, rng: String, mods: Dictionary, live: Dictionary, host: Dictionary) -> String:
	var hs: Dictionary = host.get("services", {})
	if hs.has(sv):
		return "" if ModSemVer.satisfies(str(hs[sv]), rng) else "needs the game's service %s %s, this game has %s" % [sv, rng, hs[sv]]
	var any := false
	for p in _providers(sv, mods, live):
		any = true
		if ModSemVer.satisfies(str(mods[p].provides[sv]), rng): return ""
	if any: return "needs service %s %s; the active provider has another version" % [sv, rng]
	for id in mods:
		if (mods[id] as ModManifest).provides.has(sv): return "needs service %s %s from %s, which is not active" % [sv, rng, id]
	return "needs service %s %s, which no installed mod provides" % [sv, rng]

## The live mods that declare `sv` in "provides", by id.
static func _providers(sv: String, mods: Dictionary, live: Dictionary) -> Array:
	var out := []
	for id in live:
		if (mods[id] as ModManifest).provides.has(sv): out.append(id)
	out.sort()
	return out

static func _needs_service_of(a: ModManifest, b: ModManifest) -> bool:
	for sv in a.services:
		if b.provides.has(sv): return true
	return false

## Rank: user order first (listed mods in that order), then priority (high first), then id.
static func _rank(mods: Dictionary, user_order: Array) -> Dictionary:
	var ids := mods.keys()
	ids.sort_custom(func(a, b) -> bool:
		var ia := user_order.find(a)
		var ib := user_order.find(b)
		if ia != ib:
			if ia < 0: return false
			if ib < 0: return true
			return ia < ib
		if mods[a].priority != mods[b].priority: return mods[a].priority > mods[b].priority
		return str(a) < str(b))
	var out := {}
	for i in ids.size(): out[ids[i]] = i
	return out

static func _sorted(ids: Array, rank: Dictionary) -> Array:
	var out := ids.duplicate()
	out.sort_custom(func(a, b) -> bool: return rank[a] < rank[b])
	return out

## Elementary cycles found by DFS (each cycle once, starting from its best-ranked node).
static func _cycles(graph: Dictionary, rank: Dictionary) -> Array:
	var out := []
	var color := {}   # 0 white, 1 grey, 2 black
	var stack: Array = []
	var seen := {}
	for start in _sorted(graph.keys(), rank):
		if color.get(start, 0) == 0: _dfs(start, graph, rank, color, stack, out, seen)
	return out

static func _dfs(n: String, graph: Dictionary, rank: Dictionary, color: Dictionary, stack: Array, out: Array, seen: Dictionary) -> void:
	color[n] = 1
	stack.append(n)
	for m in _sorted(graph.get(n, []), rank):
		if not graph.has(m): continue
		if color.get(m, 0) == 1:
			var cyc: Array = stack.slice(stack.find(m))
			var key := ",".join(PackedStringArray(_sorted(cyc, rank)))
			if not seen.has(key):
				seen[key] = true
				out.append(cyc)
		elif color.get(m, 0) == 0:
			_dfs(m, graph, rank, color, stack, out, seen)
	stack.pop_back()
	color[n] = 2
