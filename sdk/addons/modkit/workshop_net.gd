class_name WorkshopNet
extends Node
## Workshop: the network, through Godot's HTTPRequest (HTTPS with the engine's certificate bundle).
## Nothing here sends credentials: the workshop reads public files only, so the game carries no
## token or key.
##
##   fetch(url, max_bytes)            a small file into memory (index, images); a coroutine
##   download(url, dest, max_bytes)   a package to a file, as a Transfer (progress, cancel)
##
## Every URL is checked first (url_problem): https only, and only to the hosts the source allows.
## Plain http and file:// are accepted only for local development sources (allow_local: a registry
## served from 127.0.0.1 by the SDK, a folder on disk, the tests). HTTPRequest follows redirects
## (GitHub release links redirect to its file host) without showing their hosts to the caller; the
## package's SHA-256 from the index is what proves the file, wherever it came from.
## Requests are not threaded: a threaded HTTPRequest reads the body in blocking mode, and cancelling
## it waits for its thread, so CANCEL on a stalled connection would freeze the game. Polled each
## frame instead (non-blocking), with large chunks.

const DEFAULT_HOSTS := ["raw.githubusercontent.com", "github.com", "objects.githubusercontent.com",
	"release-assets.githubusercontent.com", "codeload.github.com"]
const LOCAL_HOSTS := ["127.0.0.1", "localhost"]

var timeout := 30.0           # seconds without completion before a request fails
var stall_timeout := 45.0     # seconds without a byte before a download fails
var _stall := {}
var user_agent := "CoMI-Workshop"

## A package download in progress. `state`: running, done, failed, cancelled.
class Transfer:
	extends RefCounted
	signal progressed(received: int, total: int)
	signal finished(ok: bool)
	var url := ""
	var dest := ""
	var state := "running"
	var received := 0
	var total := 0            # expected bytes (the index's size, or the server's length)
	var error := ""
	var code := 0
	var _req: HTTPRequest

	func cancel() -> void:
		if state != "running": return
		if _req and is_instance_valid(_req):
			_req.cancel_request()
			_req.queue_free()
		state = "cancelled"
		error = "cancelled"
		DirAccess.remove_absolute(dest)
		finished.emit(false)

	func fraction() -> float:
		return clampf(float(received) / float(total), 0.0, 1.0) if total > 0 else 0.0

var _transfers: Array[Transfer] = []

## Why a URL may not be fetched ("" when it may). `hosts` empty = DEFAULT_HOSTS.
static func url_problem(url: String, hosts: PackedStringArray, allow_local := false) -> String:
	if url.length() > 2048: return "the link is too long"
	if url.begins_with("file://"):
		return "" if allow_local else "local files are only read from development sources"
	var scheme := url.get_slice("://", 0).to_lower() if url.contains("://") else ""
	var rest := url.substr(scheme.length() + 3) if scheme != "" else ""
	var authority := rest.get_slice("/", 0).get_slice("?", 0).get_slice("#", 0)
	if authority.contains("@"): return "links with a user name are not allowed"
	var host := authority.get_slice(":", 0).to_lower()
	if host == "": return "not a web link"
	if scheme == "http":
		return "" if allow_local and host in LOCAL_HOSTS else "only https links are allowed"
	if scheme != "https": return "only https links are allowed"
	if allow_local and host in LOCAL_HOSTS: return ""
	var allowed := hosts if not hosts.is_empty() else PackedStringArray(DEFAULT_HOSTS)
	if not host in allowed: return "%s is not a host this source downloads from" % host
	return ""

## GET into memory: {ok, code, body: PackedByteArray, headers: {lowercase name: value}, error}.
## `headers`: extra request headers (If-None-Match). A 304 answer is ok with an empty body.
func fetch(url: String, max_bytes: int, hosts := PackedStringArray(), allow_local := false, headers := PackedStringArray()) -> Dictionary:
	var why := url_problem(url, hosts, allow_local)
	if why != "": return {"ok": false, "code": 0, "body": PackedByteArray(), "headers": {}, "error": why}
	if url.begins_with("file://"): return _read_local(local_path(url), max_bytes)
	var req := HTTPRequest.new()
	req.timeout = timeout
	req.body_size_limit = max_bytes
	req.max_redirects = 5
	req.use_threads = false   # see the header: a threaded request reads in blocking mode, and cancelling it waits
	add_child(req)
	var h := PackedStringArray(["User-Agent: " + user_agent, "Accept-Encoding: identity"])
	h.append_array(headers)
	var err := req.request(url, h)
	if err != OK:
		req.queue_free()
		return {"ok": false, "code": 0, "body": PackedByteArray(), "headers": {}, "error": "cannot start the request (%s)" % error_string(err)}
	var res: Array = await req.request_completed
	req.queue_free()
	var out := {"ok": false, "code": int(res[1]), "body": res[3] as PackedByteArray, "headers": _headers(res[2]), "error": ""}
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		out.error = result_text(int(res[0]))
	elif out.code == 304:
		out.ok = true
	elif out.code < 200 or out.code >= 300:
		out.error = "the server answered %d" % out.code
	elif (out.body as PackedByteArray).size() > max_bytes:
		out.error = "larger than %d KB" % (max_bytes / 1024)
	else:
		out.ok = true
	return out

## Starts downloading `url` into `dest` (a .part file is fine). The transfer stops at `max_bytes`.
func download(url: String, dest: String, max_bytes: int, hosts := PackedStringArray(), allow_local := false) -> Transfer:
	var t := Transfer.new()
	t.url = url
	t.dest = dest
	t.total = max_bytes
	var why := url_problem(url, hosts, allow_local)
	DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
	if why != "":
		_fail_later(t, why)
		return t
	if url.begins_with("file://"):
		_copy_local.call_deferred(t, local_path(url), max_bytes)
		return t
	var req := HTTPRequest.new()
	req.timeout = 0.0         # a large package may take long; stalls are caught by `stall_timeout`
	req.download_file = dest
	req.download_chunk_size = 262144   # read per frame (non-threaded): about 15 MB/s at 60 FPS
	req.body_size_limit = max_bytes
	req.max_redirects = 5
	req.use_threads = false   # see the header: a threaded request reads in blocking mode, and cancelling it waits
	add_child(req)
	t._req = req
	var err := req.request(url, PackedStringArray(["User-Agent: " + user_agent, "Accept-Encoding: identity"]))
	if err != OK:
		req.queue_free()
		_fail_later(t, "cannot start the download (%s)" % error_string(err))
		return t
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray):
		if t.state != "running": return
		t.code = code
		t.received = req.get_downloaded_bytes()
		req.queue_free()
		_transfers.erase(t)
		if result != HTTPRequest.RESULT_SUCCESS: t.error = result_text(result)
		elif code < 200 or code >= 300: t.error = "the server answered %d" % code
		t.state = "done" if t.error == "" else "failed"
		if t.state == "failed": DirAccess.remove_absolute(dest)
		t.finished.emit(t.state == "done"))
	_transfers.append(t)
	return t

func _process(delta: float) -> void:
	for t: Transfer in _transfers.duplicate():
		if t.state != "running" or t._req == null or not is_instance_valid(t._req):
			_transfers.erase(t)
			continue
		var got := t._req.get_downloaded_bytes()
		var size := t._req.get_body_size()
		if size > 0: t.total = size
		if got != t.received:
			t.received = got
			_stall[t] = 0.0
			t.progressed.emit(t.received, t.total)
		else:
			_stall[t] = float(_stall.get(t, 0.0)) + delta
			if _stall[t] > stall_timeout:
				_stall.erase(t)
				t._req.cancel_request()
				t._req.queue_free()
				t.state = "failed"
				t.error = "the download stalled"
				DirAccess.remove_absolute(t.dest)
				_transfers.erase(t)
				t.finished.emit(false)

func _fail_later(t: Transfer, why: String) -> void:
	t.state = "failed"
	t.error = why
	(func(): t.finished.emit(false)).call_deferred()

func _copy_local(t: Transfer, path: String, max_bytes: int) -> void:
	if t.state != "running": return
	var src := FileAccess.open(path, FileAccess.READ)
	if src == null:
		t.state = "failed"
		t.error = "cannot read %s" % path
		t.finished.emit(false)
		return
	if src.get_length() > max_bytes:
		t.state = "failed"
		t.error = "larger than expected"
		t.finished.emit(false)
		return
	t.total = src.get_length()
	var dst := FileAccess.open(t.dest, FileAccess.WRITE)
	while dst and src.get_position() < src.get_length():
		dst.store_buffer(src.get_buffer(1048576))
	if dst: dst.close()
	t.received = t.total
	t.progressed.emit(t.received, t.total)
	t.state = "done" if dst else "failed"
	if dst == null: t.error = "cannot write %s" % t.dest
	t.finished.emit(t.state == "done")

func _read_local(path: String, max_bytes: int) -> Dictionary:
	if not FileAccess.file_exists(path): return {"ok": false, "code": 404, "body": PackedByteArray(), "headers": {}, "error": "no file %s" % path}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > max_bytes: return {"ok": false, "code": 0, "body": PackedByteArray(), "headers": {}, "error": "cannot read %s" % path}
	return {"ok": true, "code": 200, "body": f.get_buffer(f.get_length()), "headers": {}, "error": ""}

## file:///home/x/index.json -> /home/x/index.json; file:///C:/x -> C:/x (percent escapes decoded).
static func local_path(url: String) -> String:
	var p := url.substr(7).uri_decode()
	if p.length() > 2 and p[0] == "/" and p[2] == ":": p = p.substr(1)
	return p

static func _headers(list: PackedStringArray) -> Dictionary:
	var out := {}
	for h in list:
		var i := h.find(":")
		if i > 0: out[h.substr(0, i).strip_edges().to_lower()] = h.substr(i + 1).strip_edges()
	return out

static func result_text(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE: return "no connection (offline?)"
		HTTPRequest.RESULT_CONNECTION_ERROR: return "the connection was lost"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: return "secure connection failed (TLS)"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED: return "the file is larger than allowed"
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED: return "too many redirects"
		HTTPRequest.RESULT_TIMEOUT: return "timed out"
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR: return "cannot write the download"
		HTTPRequest.RESULT_NO_RESPONSE: return "no answer from the server"
		HTTPRequest.RESULT_BODY_DECOMPRESS_FAILED: return "bad compressed answer"
		HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH: return "the answer was cut"
	return "request failed (%d)" % result
