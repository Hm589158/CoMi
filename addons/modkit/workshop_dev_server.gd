class_name WorkshopDevServer
extends Node
## Workshop, development: a tiny HTTP server on 127.0.0.1 that serves a registry folder (index.json
## and packages), so an author can try the whole flow before publishing:
##   godot --headless --path sdk --script tools/mod_cli.gd -- serve <registry dir> [port]
##   game:  godot --path <game> -- --workshop-source=http://127.0.0.1:8765/index.json
## The game's tests use it too (no internet needed). GET only, files under `root` only (no "..",
## no hidden files), ETag / If-None-Match, and test switches: `throttle` (bytes per frame, to watch
## progress and cancel), `fail_next` (answer 503 a number of times), `override` (serve these bytes
## for a path). It listens on the loopback address only and is never started by the game itself.

var root := ""                 # the folder served ("" = only `override`)
var port := 0
var throttle := 0              # bytes per frame per connection (0 = as fast as possible)
var fail_next := {}            # path -> times to answer 503
var override := {}             # path -> PackedByteArray
var requests: PackedStringArray = []   # "GET /path 200" log
var _server := TCPServer.new()
var _conns: Array[Dictionary] = []

## Listens on 127.0.0.1 (`p` 0 = any free port). Returns the port, 0 on failure.
func start(p := 0) -> int:
	for attempt in (1 if p != 0 else 20):
		var try := p if p != 0 else 18000 + randi() % 20000
		if _server.listen(try, "127.0.0.1") == OK:
			port = try
			return port
	return 0

func url(path: String) -> String:
	return "http://127.0.0.1:%d/%s" % [port, path.trim_prefix("/")]

func stop() -> void:
	for c in _conns: (c.peer as StreamPeerTCP).disconnect_from_host()
	_conns.clear()
	_server.stop()

func _exit_tree() -> void:
	stop()

func _process(_d: float) -> void:
	while _server.is_listening() and _server.is_connection_available():
		_conns.append({"peer": _server.take_connection(), "in": PackedByteArray(), "out": PackedByteArray(), "sent": 0, "t": 0})
	for c in _conns.duplicate():
		var peer: StreamPeerTCP = c.peer
		peer.poll()
		var st := peer.get_status()
		if st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE:
			_conns.erase(c)
			continue
		if (c.out as PackedByteArray).is_empty():
			var n := peer.get_available_bytes()
			if n > 0:
				var got: Array = peer.get_partial_data(n)
				if got[0] == OK: c["in"] = (c["in"] as PackedByteArray) + (got[1] as PackedByteArray)
			var text := (c["in"] as PackedByteArray).get_string_from_ascii()
			if text.contains("\r\n\r\n"): c.out = _answer(text)
			elif (c["in"] as PackedByteArray).size() > 16384: c.out = _response(431, PackedByteArray(), "")
			c.t += 1
			if c.t > 600: _conns.erase(c)
			continue
		var out: PackedByteArray = c.out
		var sent: int = c.sent
		var chunk := out.size() - sent if throttle <= 0 else mini(throttle, out.size() - sent)
		if chunk > 0:
			var res: Array = peer.put_partial_data(out.slice(sent, sent + chunk))
			if res[0] != OK:
				_conns.erase(c)
				continue
			c.sent = sent + int(res[1])
		if int(c.sent) >= out.size():
			peer.disconnect_from_host()
			_conns.erase(c)

func _answer(req: String) -> PackedByteArray:
	var line := req.get_slice("\r\n", 0)
	var method := line.get_slice(" ", 0)
	var path := line.get_slice(" ", 1).get_slice("?", 0).uri_decode().trim_prefix("/")
	var etag_in := ""
	for h in req.split("\r\n"):
		if h.to_lower().begins_with("if-none-match:"): etag_in = h.substr(14).strip_edges()
	if method != "GET":
		return _log(path, _response(405, PackedByteArray(), ""))
	if int(fail_next.get(path, 0)) > 0:
		fail_next[path] = int(fail_next[path]) - 1
		return _log(path, _response(503, "busy".to_utf8_buffer(), ""))
	var body := PackedByteArray()
	if override.has(path): body = override[path]
	else:
		if root == "" or path == "" or ModValidator.path_problem(path) != "" or _hidden(path):
			return _log(path, _response(404, "not found".to_utf8_buffer(), ""))
		var f := root.path_join(path)
		if not FileAccess.file_exists(f): return _log(path, _response(404, "not found".to_utf8_buffer(), ""))
		body = FileAccess.get_file_as_bytes(f)
	var etag := "\"%s\"" % body.hex_encode().sha1_text().substr(0, 16) if body.size() < 4194304 else "\"%d\"" % body.size()
	if etag_in != "" and etag_in == etag: return _log(path, _response(304, PackedByteArray(), etag))
	return _log(path, _response(200, body, etag))

static func _hidden(path: String) -> bool:
	for seg in path.split("/"):
		if seg.begins_with("."): return true
	return false

func _log(path: String, resp: PackedByteArray) -> PackedByteArray:
	requests.append("GET /%s %s" % [path, resp.slice(9, 12).get_string_from_ascii()])
	return resp

static func _response(code: int, body: PackedByteArray, etag: String) -> PackedByteArray:
	var reason: String = {200: "OK", 304: "Not Modified", 404: "Not Found", 405: "Method Not Allowed", 431: "Too Large", 503: "Service Unavailable"}.get(code, "Error")
	var head := "HTTP/1.1 %d %s\r\nContent-Length: %d\r\nConnection: close\r\nContent-Type: application/octet-stream\r\n" % [code, reason, body.size()]
	if etag != "": head += "ETag: %s\r\n" % etag
	return (head + "\r\n").to_ascii_buffer() + body
