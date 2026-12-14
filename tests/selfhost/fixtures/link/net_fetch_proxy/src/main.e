// `e.net.fetch` with a time limit, a cancel token, a progress report and an HTTP or HTTPS proxy,
// against two loopback servers: one plain and one in TLS. Each answers both as an origin and as a
// proxy (CONNECT, then TLS inside), so redirects and cookies are checked through every way in. The
// certificate is the test chain of `net_fetch_cert`. Every check has its own exit code.
use e.cancel
use e.io
use e.mem
use e.net
use e.net.fetch as fetch
use e.net.http as http
use e.net.tls
use e.os
use e.str
use e.thread
use e.time

type Job = struct { listener: net.Socket, config: tls.ServerConfig, secure: bool, accepts: usize, broken: usize }
type Seen = struct { calls: usize, last: usize, total: usize, backwards: bool, stop_at: usize, token: *cancel.Token }

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

// The head of one request, into `into`; its length, zero when the peer has gone.
fn read_head(source: *io.Reader, into: []u8) -> usize {
    var filled = 0usize
    while filled < into.len && !str.contains(into[0usize..filled], "\r\n\r\n") {
        let (got, read_error) = io.read(source, into[filled..])
        if read_error != ok || got == 0usize { ret 0usize }
        filled += got
    }
    ret filled
}

fn send(sink: *io.Writer, text: str) {
    let wrote = io.write_all(sink, text)
    let flushed = io.flush(sink)
}

fn send_number(sink: *io.Writer, n: usize) {
    var figures: [20]u8 = zero
    var at = 20usize
    var v = n
    while true {
        at -= 1usize
        figures[at] = u8(48usize + v % 10usize)
        v = v / 10usize
        if v == 0usize { break }
    }
    send(sink, figures[at..])
}

// What one request is answered with, by its path.
fn answer(source: *io.Reader, sink: *io.Writer, head: str) {
    if str.contains(head, "/redirect ") {
        send(sink, "HTTP/1.1 302 Found\r\nSet-Cookie: k=v\r\nLocation: /echo\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        ret
    }
    if str.contains(head, "/echo ") {
        // The request itself, so the client can check what was sent.
        send(sink, "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: ")
        send_number(sink, head.len)
        send(sink, "\r\n\r\n")
        send(sink, head)
        ret
    }
    if str.contains(head, "/big ") {
        var piece: [10000]u8 = zero
        var i = 0usize
        while i < 10000usize {
            piece[i] = 97u8
            i += 1usize
        }
        send(sink, "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 200000\r\n\r\n")
        var n = 0usize
        while n < 20usize {
            send(sink, piece[0..])
            n += 1usize
        }
        ret
    }
    // "/stall": ten bytes of a hundred, then nothing until the client gives up.
    send(sink, "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 100\r\n\r\n0123456789")
    var rest: [64]u8 = zero
    while true {
        let (got, read_error) = io.read(source, rest[0..])
        if read_error != ok || got == 0usize { break }
    }
}

fn exchange(job: *Job, arena: *mem.Arena, source: *io.Reader, sink: *io.Writer) {
    var buffer: [4096]u8 = zero
    let n = read_head(source, buffer[0..])
    if n == 0usize { ret }
    let head = buffer[0usize..n]
    if !str.starts_with(head, "CONNECT ") {
        answer(source, sink, head)
        ret
    }
    // A tunnel is given only for the right credentials ("user:pw w" percent-decoded).
    if !str.contains(head, "Proxy-Authorization: Basic dXNlcjpwIHc=\r\n") {
        send(sink, "HTTP/1.1 407 Proxy Authentication Required\r\nContent-Length: 0\r\n\r\n")
        ret
    }
    send(sink, "HTTP/1.1 200 Connection established\r\n\r\n")
    let (inner0, create_error) = tls.server(arena, *source, *sink, job.config)
    if create_error != ok {
        job.broken += 1usize
        ret
    }
    var inner = inner0
    if tls.handshake(&inner) != ok {
        job.broken += 1usize
        ret
    }
    var inner_source = tls.reader(&inner)
    var inner_sink = tls.writer(&inner)
    var within: [4096]u8 = zero
    let m = read_head(&inner_source, within[0..])
    if m != 0usize { answer(&inner_source, &inner_sink, within[0usize..m]) }
    let closed = tls.close(&inner)
}

fn serve(job: *Job) {
    var storage: [3145728]u8 = zero
    var arena = mem.arena_from(storage[0..])
    var n = 0usize
    while n < job.accepts {
        n += 1usize
        let mark = mem.mark(&arena)
        let (accepted, peer, accept_error) = net.tcp_accept(job.listener)
        if accept_error != ok { ret }
        var connection = accepted
        defer let _ = net.close(connection)
        var source = net.reader(&connection)
        var sink = net.writer(&connection)
        if job.secure {
            let (outer0, create_error) = tls.server(&arena, source, sink, job.config)
            if create_error == ok {
                var outer = outer0
                if tls.handshake(&outer) == ok {
                    var secure_source = tls.reader(&outer)
                    var secure_sink = tls.writer(&outer)
                    exchange(job, &arena, &secure_source, &secure_sink)
                    let closed = tls.close(&outer)
                }
            }
        } else {
            exchange(job, &arena, &source, &sink)
        }
        mem.reset(&arena, mark)
    }
}

fn on_progress(ctx: *void, received: usize, total: usize) {
    let seen = mem.cast[*Seen](ctx)
    if received < seen.last { seen.backwards = true }
    seen.calls += 1usize
    seen.last = received
    seen.total = total
    if seen.stop_at != 0usize && received >= seen.stop_at { cancel.request(seen.token) }
}

fn request(u: str) -> fetch.Request {
    ret fetch.Request { url: u, method: http.Method.Get, headers: zero, body: zero, redirect: fetch.Redirect.Follow, credentials: fetch.Credentials.Include, referrer: "", dest: "" }
}

fn digits(a: *mem.Arena, p: u16) -> str {
    var room: [8]u8 = zero
    var at = 8usize
    var v = usize(p)
    while v > 0usize {
        at -= 1usize
        room[at] = u8(48usize + v % 10usize)
        v = v / 10usize
    }
    let (out, e) = mem.alloc[u8](a, 8usize - at)
    check(e == ok, 2)
    mem.copy[u8](out, room[at..])
    ret out
}

fn join(a: *mem.Arena, x: str, y: str, z: str) -> str {
    let (left, le) = str.concat(a, x, y)
    check(le == ok, 3)
    let (whole, we) = str.concat(a, left, z)
    check(we == ok, 3)
    ret whole
}

fn listen(a: *mem.Arena) -> (net.Socket, u16) {
    let (loopback, loopback_error) = net.parse_ip("127.0.0.1")
    check(loopback_error == ok, 4)
    let (listener, listen_error) = net.tcp_listen(net.Endpoint { address: loopback, port: 0u16 }, 8u32)
    if listen_error != ok { os.exit(5i32) }
    let (bound, bound_error) = os.socket_local_address(listener)
    check(bound_error == ok, 6)
    ret (listener, bound.port)
}

fn client(a: *mem.Arena, roots: []const u8, proxy: str) -> fetch.Client {
    var config = fetch.default_config(roots)
    config.proxy = proxy
    let (made, made_error) = fetch.client(a, config, 8usize)
    check(made_error == ok, 7)
    ret made
}

// The redirect is followed and the cookie it set comes back, with the request line as given.
fn redirected(a: *mem.Arena, c: *fetch.Client, base: str, line: str, code: i32) {
    let (response, fetch_error) = fetch.fetch(c, request(join(a, base, "/redirect", "")))
    check(fetch_error == ok, code)
    check(response.status == 200u16 && response.redirects == 1usize, code + 1i32)
    check(str.starts_with(response.body, line) && str.contains(response.body, "Cookie: k=v\r\n"), code + 2i32)
}

fn main(a: *mem.Arena, args: []str) -> err {
    let mid_der = "0\x82\x01\x130\x81\xc6\xa0\x03\x02\x01\x02\x02\x01\x020\x05\x06\x03+ep0%1\x130\x11\x06\x03U\x04\x03\x0c\x0aNeper Root1\x0e0\x0c\x06\x03U\x04\x0a\x0c\x05Neper0\x1e\x17\x0d250101000000Z\x17\x0d350101000000Z0-1\x1b0\x19\x06\x03U\x04\x03\x0c\x12Neper Intermediate1\x0e0\x0c\x06\x03U\x04\x0a\x0c\x05Neper0*0\x05\x06\x03+ep\x03!\x00\x819w\x0e\xa8}\x17_V\xa3Tf\xc3L~\xcc\xcb\x8d\x8a\x91\xb4\xee7\xa2]\xf6\x0f[\x8f\xc9\xb3\x94\xa3\x130\x110\x0f\x06\x03U\x1d\x13\x01\x01\xff\x04\x050\x03\x01\x01\xff0\x05\x06\x03+ep\x03A\x00R^\x187\xb39[\xa4N\xc4\x83\x10\xde\xfc\x7f\xa0\xbfF[\xa8^\x04S\xa1\xb2\xf8\xbcM\xc7\xfb\xf1t\x89\xa0\x0e\x07\xcc\xbf\x8f6R\x16\x15\xab\x99\x0e\xdd\xc1,\x8d\x8f*\xd4\xaf\x97\xaae\x8b\xab\xe5\x0d\x8e'\x08"
    let ok_der = "0\x82\x01*0\x81\xdd\xa0\x03\x02\x01\x02\x02\x01\x140\x05\x06\x03+ep0-1\x1b0\x19\x06\x03U\x04\x03\x0c\x12Neper Intermediate1\x0e0\x0c\x06\x03U\x04\x0a\x0c\x05Neper0\x1e\x17\x0d250101000000Z\x17\x0d350101000000Z0\x141\x120\x10\x06\x03U\x04\x03\x0c\x09localhost0*0\x05\x06\x03+ep\x03!\x00\xedI(\xc6(\xd1\xc2\xc6\xea\xe9\x038\x90Y\x95a)Y':\x5cc\xf966\xc1F\x14\xac\x877\xd1\xa3;090\x0c\x06\x03U\x1d\x13\x01\x01\xff\x04\x020\x000\x14\x06\x03U\x1d\x11\x04\x0d0\x0b\x82\x09localhost0\x13\x06\x03U\x1d%\x04\x0c0\x0a\x06\x08+\x06\x01\x05\x05\x07\x03\x010\x05\x06\x03+ep\x03A\x00&:\x93\xe9\xfekX:s\xee\x8b\xf3\x07\xf0\xde\x96\xc3~\xba\x1f\xd0*lw\xc75L\xd5\xc3\xff$\xdc\xa5\xa6=\x0b\x9aB\xff\xb9(\xa8U\x06\xe0\xdc@\xa8B\x8e\xbd\x08\x1d4\xa3\x8e\xf0:\xfa\xfd\x9c\x8en\x0f"
    let leaf_pkcs8 = "0.\x02\x01\x000\x05\x06\x03+ep\x04\x22\x04\x20\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03\x03"
    var entropy: [64]u8 = zero
    var at = 0usize
    while at < 64usize {
        entropy[at] = u8(64usize + at)
        at += 1usize
    }
    var none: [1]str = zero
    let config = tls.ServerConfig { certificate_chain: ok_der, private_key: leaf_pkcs8, alpn: none[0..0], entropy: entropy[0..] }
    let (plain_listener, plain_port) = listen(a)
    let (tls_listener, tls_port) = listen(a)
    var plain_job = Job { listener: plain_listener, config: config, secure: false, accepts: 12usize, broken: 0usize }
    var tls_job = Job { listener: tls_listener, config: config, secure: true, accepts: 7usize, broken: 0usize }
    let (plain_worker, plain_error) = thread.spawn[Job](serve, &plain_job, 8388608usize)
    if plain_error != ok { os.exit(8i32) }
    let (tls_worker, tls_error) = thread.spawn[Job](serve, &tls_job, 8388608usize)
    if tls_error != ok { os.exit(9i32) }
    let plain = join(a, "http://localhost:", digits(a, plain_port), "")
    let secure = join(a, "https://localhost:", digits(a, tls_port), "")
    let http_proxy = join(a, "http://user:p%20w@127.0.0.1:", digits(a, plain_port), "")
    let https_proxy = join(a, "https://user:p%20w@localhost:", digits(a, tls_port), "")

    // Direct, watched: a time limit that is not reached changes nothing. 2 plain + 2 TLS.
    var direct = client(a, mid_der, "")
    var limit: fetch.Watch = zero
    limit.timeout = time.millis(20000i64)
    let (watched, watched_error) = fetch.fetch_watched(&direct, request(join(a, plain, "/redirect", "")), limit)
    check(watched_error == ok && watched.status == 200u16 && watched.redirects == 1usize && str.contains(watched.body, "Cookie: k=v\r\n"), 10)
    let (locked, locked_error) = fetch.fetch_watched(&direct, request(join(a, secure, "/redirect", "")), limit)
    check(locked_error == ok && locked.status == 200u16 && str.contains(locked.body, "Cookie: k=v\r\n"), 11)

    // Progress: rising, ending at the whole length. 1 plain.
    var seen = Seen { calls: 0usize, last: 0usize, total: 0usize, backwards: false, stop_at: 0usize, token: nil }
    var reporting: fetch.Watch = zero
    reporting.progress = on_progress
    reporting.ctx = mem.cast[*void](&seen)
    let (big, big_error) = fetch.fetch_watched(&direct, request(join(a, plain, "/big", "")), reporting)
    check(big_error == ok && big.body.len == 200000usize && big.body[199999usize] == 97u8, 20)
    check(seen.calls > 1usize && seen.last == 200000usize && seen.total == 200000usize && !seen.backwards, 21)

    // The time limit ends a stalled download, plain and in TLS. 1 plain + 1 TLS.
    var brief: fetch.Watch = zero
    brief.timeout = time.millis(500i64)
    let (late, late_error) = fetch.fetch_watched(&direct, request(join(a, plain, "/stall", "")), brief)
    check(late_error == cancel.Timeout, 30)
    let (late_tls, late_tls_error) = fetch.fetch_watched(&direct, request(join(a, secure, "/stall", "")), brief)
    check(late_tls_error == cancel.Timeout, 31)

    // Cancelled from the progress report; and before it starts, without a connection. 1 plain.
    var token = cancel.token()
    var stopping = Seen { calls: 0usize, last: 0usize, total: 0usize, backwards: false, stop_at: 10usize, token: &token }
    var cancellable: fetch.Watch = zero
    cancellable.cancel = &token
    cancellable.progress = on_progress
    cancellable.ctx = mem.cast[*void](&stopping)
    let (cut, cut_error) = fetch.fetch_watched(&direct, request(join(a, plain, "/stall", "")), cancellable)
    check(cut_error == cancel.Cancelled && stopping.last == 10usize, 40)
    let (never, never_error) = fetch.fetch_watched(&direct, request(join(a, plain, "/echo", "")), cancellable)
    check(never_error == cancel.Cancelled, 41)

    // An HTTP proxy: a plain request names the whole URL and carries the credentials. 2 plain.
    var through = client(a, mid_der, http_proxy)
    redirected(a, &through, "http://origin.invalid", "GET http://origin.invalid/echo HTTP/1.1\r\n", 50)
    // The same proxy tunnels to a TLS origin. 2 plain.
    redirected(a, &through, "https://localhost:8443", "GET /echo HTTP/1.1\r\n", 60)
    // An HTTPS proxy, for a plain origin and for TLS inside TLS. 4 TLS.
    var sealed = client(a, mid_der, https_proxy)
    redirected(a, &sealed, "http://origin.invalid", "GET http://origin.invalid/echo HTTP/1.1\r\n", 70)
    redirected(a, &sealed, "https://localhost:8443", "GET /echo HTTP/1.1\r\n", 80)

    // A tunnel without credentials is refused; an unusable proxy address is named. 1 plain.
    var anonymous = client(a, mid_der, join(a, "http://127.0.0.1:", digits(a, plain_port), ""))
    let (refused, refused_error) = fetch.fetch(&anonymous, request("https://localhost:8443/echo"))
    check(refused_error == http.ProxyRefused, 90)
    var wrong = client(a, mid_der, "socks5://127.0.0.1:1")
    let (unusable, unusable_error) = fetch.fetch(&wrong, request("http://origin.invalid/echo"))
    check(unusable_error == fetch.BadProxy, 91)

    // Without any of these the fetch is what it was. 2 plain.
    var usual = client(a, mid_der, "")
    redirected(a, &usual, plain, "GET /echo HTTP/1.1\r\n", 95)

    check(thread.join(plain_worker) == ok && thread.join(tls_worker) == ok, 98)
    check(plain_job.broken == 0usize && tls_job.broken == 0usize, 99)
    try io.print("net fetch proxy ok\n")
    ret ok
}
