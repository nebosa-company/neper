// Bounded HTTP/1.0 and HTTP/1.1 message parsing/writing plus the event-stream body
// format. Plain and TLS full-body/controlled streaming clients each own one
// connection.

use e.algo.rand
use e.bytes as codec
use e.io
use e.cancel
use e.mem
use e.net
use e.net.tls as tls
use e.text.utf8

type Method = enum u8 { Get, Head, Post, Put, Patch, Delete, Options, Connect, Trace }
type Version = enum u8 { Http10, Http11 }
type Header = struct { name: str, value: str }
type Request = struct { method: Method, target: str, version: Version, headers: []const Header, body: []const u8 }
type Response = struct { version: Version, status: u16, reason: str, headers: []const Header, body: []const u8 }
type Limits = struct { start_line: usize, header_bytes: usize, header_count: usize, body_bytes: usize }
type Reader = struct { state: *void }
type Writer = struct { sink: io.Writer }
type ResponseHead = struct { version: Version, status: u16, reason: str, headers: []const Header }
type ResponseStream = struct { state: *void }

type SseEvent = struct { event: str, data: str, id: str, has_id: bool, retry_ms: u64, has_retry: bool }

type SseState = struct { id: str, has_id: bool, retry_ms: u64, has_retry: bool }

type SseReader = struct { state: *void }
type SseLimits = struct { line_bytes: usize, event_bytes: usize }

error Invalid
error TooLarge
error Unsupported
error ProxyRefused

const INPUT_CAPACITY: usize = 4096usize
const CR: u8 = 13u8
const LF: u8 = 10u8

type ReaderState = struct { source: io.Reader, input: []u8, input_at: usize, input_len: usize, line: []u8, limits: Limits }

type NetworkIo = struct { socket: net.Socket, control: cancel.Control }

type ResponseMeta = struct { head: ResponseHead, length: usize, has_length: bool, chunked: bool }

type ResponseStreamState = struct { network: NetworkIo, secure: tls.Stream, tls_active: bool, outer: tls.Stream, outer_active: bool, decoder: Reader, head: ResponseHead, limits: Limits, remaining: usize, total: usize, chunk_remaining: usize, chunked: bool, chunk_needs_crlf: bool, close_delimited: bool, ended: bool, closed: bool }

fn network_read(ctx: *void, dst: []u8) -> (usize, err) {
    let network = mem.cast[*NetworkIo](ctx)
    let (count, read_error) = net.receive_with_control(network.socket, dst, network.control)
    if read_error != ok { ret (count, read_error) }
    if count == 0usize { ret (0usize, io.End) }
    ret (count, ok)
}

fn network_write(ctx: *void, src: []const u8) -> (usize, err) {
    let network = mem.cast[*NetworkIo](ctx)
    let (count, write_error) = net.send_with_control(network.socket, src, network.control)
    ret (count, write_error)
}

fn network_flush(ctx: *void) -> err {
    ret ok
}

fn ascii_lower(byte: u8) -> u8 {
    if byte >= 65u8 && byte <= 90u8 { ret byte + 32u8 }
    ret byte
}

fn same_ascii(left: str, right: str) -> bool {
    if left.len != right.len { ret false }
    var at = 0usize
    while at < left.len {
        if ascii_lower(left[at]) != ascii_lower(right[at]) { ret false }
        at += 1usize
    }
    ret true
}

fn copy_text(a: *mem.Arena, value: str) -> (str, err) {
    if value.len == 0usize { ret ("", ok) }
    let (out, allocation_error) = mem.alloc[u8](a, value.len)
    if allocation_error != ok { ret ("", allocation_error) }
    mem.copy[u8](out, value)
    ret (out, ok)
}

fn http_take(s: *ReaderState) -> (u8, bool, err) {
    if s.input_at == s.input_len {
        let (count, read_error) = io.read(&s.source, s.input)
        if read_error == io.End { ret (0u8, false, ok) }
        if read_error != ok { ret (0u8, false, read_error) }
        s.input_at = 0usize
        s.input_len = count
    }
    let byte = s.input[s.input_at]
    s.input_at += 1usize
    ret (byte, true, ok)
}

fn http_line(s: *ReaderState, limit: usize) -> (str, err) {
    var used = 0usize
    while true {
        let (byte, more, take_error) = http_take(s)
        if take_error != ok { ret ("", take_error) }
        if !more { ret ("", Invalid) }
        if byte == LF { ret ("", Invalid) }
        if byte == CR {
            let (next, next_more, next_error) = http_take(s)
            if next_error != ok { ret ("", next_error) }
            if !next_more || next != LF { ret ("", Invalid) }
            ret (s.line[..used], ok)
        }
        if used == limit || used == s.line.len { ret ("", TooLarge) }
        s.line[used] = byte
        used += 1usize
    }
    ret ("", Invalid)
}

fn token_byte(byte: u8) -> bool {
    if byte >= 48u8 && byte <= 57u8 { ret true }
    if byte >= 65u8 && byte <= 90u8 { ret true }
    if byte >= 97u8 && byte <= 122u8 { ret true }
    ret byte == 33u8 || byte == 35u8 || byte == 36u8 || byte == 37u8 || byte == 38u8 || byte == 39u8 || byte == 42u8 || byte == 43u8 || byte == 45u8 || byte == 46u8 || byte == 94u8 || byte == 95u8 || byte == 96u8 || byte == 124u8 || byte == 126u8
}

fn valid_token(value: str) -> bool {
    if value.len == 0usize { ret false }
    var at = 0usize
    while at < value.len {
        if !token_byte(value[at]) { ret false }
        at += 1usize
    }
    ret true
}

fn valid_header_value(value: str) -> bool {
    var at = 0usize
    while at < value.len {
        let byte = value[at]
        if (byte < 32u8 && byte != 9u8) || byte == 127u8 { ret false }
        at += 1usize
    }
    ret true
}

fn parse_version(value: str) -> (Version, err) {
    if value.len == 8usize && value[7usize] == 48u8 { ret (.Http10, ok) }
    if value.len == 8usize && value[7usize] == 49u8 { ret (.Http11, ok) }
    ret (.Http11, Invalid)
}

fn valid_version_prefix(value: str) -> bool {
    if value.len != 8usize { ret false }
    ret value[0usize] == 72u8 && value[1usize] == 84u8 && value[2usize] == 84u8 && value[3usize] == 80u8 && value[4usize] == 47u8 && value[5usize] == 49u8 && value[6usize] == 46u8
}

fn checked_version(value: str) -> (Version, err) {
    if !valid_version_prefix(value) { ret (.Http11, Invalid) }
    let (version, version_error) = parse_version(value)
    ret (version, version_error)
}

fn parse_method(value: str) -> (Method, err) {
    if same(value, "GET") { ret (.Get, ok) }
    if same(value, "HEAD") { ret (.Head, ok) }
    if same(value, "POST") { ret (.Post, ok) }
    if same(value, "PUT") { ret (.Put, ok) }
    if same(value, "PATCH") { ret (.Patch, ok) }
    if same(value, "DELETE") { ret (.Delete, ok) }
    if same(value, "OPTIONS") { ret (.Options, ok) }
    if same(value, "CONNECT") { ret (.Connect, ok) }
    if same(value, "TRACE") { ret (.Trace, ok) }
    ret (.Get, Unsupported)
}

fn method_text(value: Method) -> str {
    if value == .Get { ret "GET" }
    if value == .Head { ret "HEAD" }
    if value == .Post { ret "POST" }
    if value == .Put { ret "PUT" }
    if value == .Patch { ret "PATCH" }
    if value == .Delete { ret "DELETE" }
    if value == .Options { ret "OPTIONS" }
    if value == .Connect { ret "CONNECT" }
    ret "TRACE"
}

fn version_text(value: Version) -> str {
    if value == .Http10 { ret "HTTP/1.0" }
    ret "HTTP/1.1"
}

fn parse_decimal(value: str) -> (usize, err) {
    if value.len == 0usize { ret (0usize, Invalid) }
    var parsed = 0u64
    var at = 0usize
    while at < value.len {
        let byte = value[at]
        if byte < 48u8 || byte > 57u8 { ret (0usize, Invalid) }
        let digit = u64(byte - 48u8)
        if parsed > 1844674407370955161u64 || (parsed == 1844674407370955161u64 && digit > 5u64) { ret (0usize, TooLarge) }
        parsed = parsed * 10u64 + digit
        at += 1usize
    }
    if parsed > u64(~0usize) { ret (0usize, TooLarge) }
    ret (usize(parsed), ok)
}

fn parse_hex(value: str) -> (usize, err) {
    var end = 0usize
    while end < value.len && value[end] != 59u8 { end += 1usize }
    if end == 0usize { ret (0usize, Invalid) }
    var parsed = 0u64
    var at = 0usize
    while at < end {
        let byte = ascii_lower(value[at])
        var digit = 16u8
        if byte >= 48u8 && byte <= 57u8 { digit = byte - 48u8 }
        if byte >= 97u8 && byte <= 102u8 { digit = byte - 97u8 + 10u8 }
        if digit == 16u8 { ret (0usize, Invalid) }
        if parsed > 1152921504606846975u64 { ret (0usize, TooLarge) }
        parsed = parsed * 16u64 + u64(digit)
        at += 1usize
    }
    if parsed > u64(~0usize) { ret (0usize, TooLarge) }
    ret (usize(parsed), ok)
}

fn read_headers(a: *mem.Arena, s: *ReaderState) -> ([]const Header, usize, bool, err) {
    var empty: []const Header = zero
    let (storage, storage_error) = mem.alloc[Header](a, s.limits.header_count)
    if storage_error != ok { ret (empty, 0usize, false, storage_error) }
    var count = 0usize
    var bytes = 0usize
    var body_length = 0usize
    var has_length = false
    var chunked = false
    while true {
        let (line, line_error) = http_line(s, s.limits.header_bytes)
        if line_error != ok { ret (empty, 0usize, false, line_error) }
        if line.len == 0usize {
            if has_length && chunked { ret (empty, 0usize, false, Invalid) }
            ret (storage[..count], body_length, chunked, ok)
        }
        if line.len + 2usize > s.limits.header_bytes - bytes { ret (empty, 0usize, false, TooLarge) }
        bytes += line.len + 2usize
        if count == s.limits.header_count { ret (empty, 0usize, false, TooLarge) }
        var colon = 0usize
        while colon < line.len && line[colon] != 58u8 { colon += 1usize }
        if colon == line.len || !valid_token(line[..colon]) { ret (empty, 0usize, false, Invalid) }
        var first = colon + 1usize
        while first < line.len && (line[first] == 32u8 || line[first] == 9u8) { first += 1usize }
        var last = line.len
        while last > first && (line[last - 1usize] == 32u8 || line[last - 1usize] == 9u8) { last -= 1usize }
        let raw_value = line[first..last]
        if !valid_header_value(raw_value) { ret (empty, 0usize, false, Invalid) }
        let (name, name_error) = copy_text(a, line[..colon])
        if name_error != ok { ret (empty, 0usize, false, name_error) }
        let (value, value_error) = copy_text(a, raw_value)
        if value_error != ok { ret (empty, 0usize, false, value_error) }
        storage[count] = Header { name: name, value: value }
        count += 1usize
        if same_ascii(name, "Content-Length") {
            let (length, length_error) = parse_decimal(value)
            if length_error != ok { ret (empty, 0usize, false, length_error) }
            if has_length && length != body_length { ret (empty, 0usize, false, Invalid) }
            body_length = length
            has_length = true
        }
        if same_ascii(name, "Transfer-Encoding") {
            if !same_ascii(value, "chunked") || chunked { ret (empty, 0usize, false, Unsupported) }
            chunked = true
        }
    }
    ret (empty, 0usize, false, Invalid)
}

fn exact_bytes(s: *ReaderState, dst: []u8) -> err {
    var at = 0usize
    while at < dst.len {
        let (byte, more, take_error) = http_take(s)
        if take_error != ok { ret take_error }
        if !more { ret Invalid }
        dst[at] = byte
        at += 1usize
    }
    ret ok
}

fn expect_crlf(s: *ReaderState) -> err {
    let (cr, cr_more, cr_error) = http_take(s)
    if cr_error != ok { ret cr_error }
    let (lf, lf_more, lf_error) = http_take(s)
    if lf_error != ok { ret lf_error }
    if !cr_more || !lf_more || cr != CR || lf != LF { ret Invalid }
    ret ok
}

fn read_trailers(s: *ReaderState) -> err {
    var trailer_bytes = 0usize
    var trailer_count = 0usize
    while true {
        let (trailer, trailer_error) = http_line(s, s.limits.header_bytes)
        if trailer_error != ok { ret trailer_error }
        if trailer.len == 0usize { ret ok }
        if trailer.len + 2usize > s.limits.header_bytes - trailer_bytes { ret TooLarge }
        trailer_bytes += trailer.len + 2usize
        trailer_count += 1usize
        if trailer_count > s.limits.header_count { ret TooLarge }
        var colon = 0usize
        while colon < trailer.len && trailer[colon] != 58u8 { colon += 1usize }
        if colon == trailer.len || !valid_token(trailer[..colon]) { ret Invalid }
    }
    ret Invalid
}

fn read_chunked(a: *mem.Arena, s: *ReaderState) -> ([]const u8, err) {
    var empty: []const u8 = zero
    let (body, allocation_error) = mem.alloc[u8](a, s.limits.body_bytes)
    if allocation_error != ok { ret (empty, allocation_error) }
    var used = 0usize
    while true {
        let (size_line, line_error) = http_line(s, s.limits.start_line)
        if line_error != ok { ret (empty, line_error) }
        let (size, size_error) = parse_hex(size_line)
        if size_error != ok { ret (empty, size_error) }
        if size == 0usize {
            let trailers_error = read_trailers(s)
            if trailers_error != ok { ret (empty, trailers_error) }
            ret (body[..used], ok)
        }
        if size > s.limits.body_bytes - used { ret (empty, TooLarge) }
        let copy_error = exact_bytes(s, body[used..used + size])
        if copy_error != ok { ret (empty, copy_error) }
        used += size
        let ending_error = expect_crlf(s)
        if ending_error != ok { ret (empty, ending_error) }
    }
    ret (empty, Invalid)
}

fn read_body(a: *mem.Arena, s: *ReaderState, length: usize, chunked: bool, until_end: bool) -> ([]const u8, err) {
    var empty: []const u8 = zero
    if chunked {
        let (body, body_error) = read_chunked(a, s)
        ret (body, body_error)
    }
    if !until_end {
        if length > s.limits.body_bytes { ret (empty, TooLarge) }
        if length == 0usize { ret (empty, ok) }
        let (body, allocation_error) = mem.alloc[u8](a, length)
        if allocation_error != ok { ret (empty, allocation_error) }
        let read_error = exact_bytes(s, body)
        if read_error != ok { ret (empty, read_error) }
        ret (body, ok)
    }
    let (body, allocation_error) = mem.alloc[u8](a, s.limits.body_bytes)
    if allocation_error != ok { ret (empty, allocation_error) }
    var used = 0usize
    while true {
        let (byte, more, take_error) = http_take(s)
        if take_error != ok { ret (empty, take_error) }
        if !more { ret (body[..used], ok) }
        if used == body.len { ret (empty, TooLarge) }
        body[used] = byte
        used += 1usize
    }
    ret (empty, Invalid)
}

fn reader(a: *mem.Arena, source: io.Reader, limits: Limits) -> (Reader, err) {
    var out: Reader = zero
    let start = mem.mark(a)
    let (storage, storage_error) = mem.alloc[ReaderState](a, 1usize)
    if storage_error != ok { ret (out, storage_error) }
    let (input, input_error) = mem.alloc[u8](a, INPUT_CAPACITY)
    if input_error != ok {
        mem.reset(a, start)
        ret (out, input_error)
    }
    var line_capacity = limits.start_line
    if limits.header_bytes > line_capacity { line_capacity = limits.header_bytes }
    let (line, line_error) = mem.alloc[u8](a, line_capacity)
    if line_error != ok {
        mem.reset(a, start)
        ret (out, line_error)
    }
    storage[0usize].source = source
    storage[0usize].input = input
    storage[0usize].input_at = 0usize
    storage[0usize].input_len = 0usize
    storage[0usize].line = line
    storage[0usize].limits = limits
    out.state = mem.cast[*void](&storage[0usize])
    ret (out, ok)
}

fn writer(sink: io.Writer) -> Writer {
    ret Writer { sink: sink }
}

fn read_request(a: *mem.Arena, r: *Reader) -> (Request, err) {
    var out: Request = zero
    let mark = mem.mark(a)
    let s = mem.cast[*ReaderState](r.state)
    let (line, line_error) = http_line(s, s.limits.start_line)
    if line_error != ok { ret (out, line_error) }
    var first_space = 0usize
    while first_space < line.len && line[first_space] != 32u8 { first_space += 1usize }
    var second_space = first_space + 1usize
    while second_space < line.len && line[second_space] != 32u8 { second_space += 1usize }
    if first_space == 0usize || second_space >= line.len || second_space == first_space + 1usize { ret (out, Invalid) }
    let (method, method_error) = parse_method(line[..first_space])
    if method_error != ok { ret (out, method_error) }
    let (version, version_error) = checked_version(line[second_space + 1usize..])
    if version_error != ok { ret (out, version_error) }
    if !valid_start_value(line[first_space + 1usize..second_space]) { ret (out, Invalid) }
    let (target_text, target_error) = copy_text(a, line[first_space + 1usize..second_space])
    if target_error != ok {
        mem.reset(a, mark)
        ret (out, target_error)
    }
    let (headers, length, chunked, headers_error) = read_headers(a, s)
    if headers_error != ok {
        mem.reset(a, mark)
        ret (out, headers_error)
    }
    let (body, body_error) = read_body(a, s, length, chunked, false)
    if body_error != ok {
        mem.reset(a, mark)
        ret (out, body_error)
    }
    out = Request { method: method, target: target_text, version: version, headers: headers, body: body }
    ret (out, ok)
}

fn no_response_body(status: u16) -> bool {
    ret (status >= 100u16 && status < 200u16) || status == 204u16 || status == 304u16
}

fn read_response_meta(a: *mem.Arena, r: *Reader) -> (ResponseMeta, err) {
    var out: ResponseMeta = zero
    let mark = mem.mark(a)
    let s = mem.cast[*ReaderState](r.state)
    let (line, line_error) = http_line(s, s.limits.start_line)
    if line_error != ok { ret (out, line_error) }
    if line.len < 13usize || line[8usize] != 32u8 || line[12usize] != 32u8 { ret (out, Invalid) }
    let (version, version_error) = checked_version(line[..8usize])
    if version_error != ok { ret (out, version_error) }
    if line[9usize] < 48u8 || line[9usize] > 57u8 || line[10usize] < 48u8 || line[10usize] > 57u8 || line[11usize] < 48u8 || line[11usize] > 57u8 { ret (out, Invalid) }
    let status = u16(line[9usize] - 48u8) * 100u16 + u16(line[10usize] - 48u8) * 10u16 + u16(line[11usize] - 48u8)
    // Three digits are not enough: HTTP defines 100..599 (#258).
    if status < 100u16 || status > 599u16 { ret (out, Invalid) }
    // The reason phrase is a status-line field too: no NUL/C0 controls (tab aside) or DEL.
    if !valid_header_value(line[13usize..]) { ret (out, Invalid) }
    let (reason_text, reason_error) = copy_text(a, line[13usize..])
    if reason_error != ok {
        mem.reset(a, mark)
        ret (out, reason_error)
    }
    let (headers, length, chunked, headers_error) = read_headers(a, s)
    if headers_error != ok {
        mem.reset(a, mark)
        ret (out, headers_error)
    }
    out.head = ResponseHead { version: version, status: status, reason: reason_text, headers: headers }
    out.length = length
    out.has_length = has_header(headers, "Content-Length")
    out.chunked = chunked
    ret (out, ok)
}

// Informational responses, except 101 Switching Protocols, precede the final
// response and carry no body. Discard their arena allocations before reading
// the next head so callers only observe the final response.
fn read_final_response_meta(a: *mem.Arena, r: *Reader) -> (ResponseMeta, err) {
    while true {
        let mark = mem.mark(a)
        let (meta, meta_error) = read_response_meta(a, r)
        if meta_error != ok { ret (meta, meta_error) }
        if meta.head.status >= 100u16 && meta.head.status < 200u16 && meta.head.status != 101u16 {
            mem.reset(a, mark)
            continue
        }
        ret (meta, ok)
    }
}

fn read_response_for(a: *mem.Arena, r: *Reader, suppress_body: bool) -> (Response, err) {
    var out: Response = zero
    let mark = mem.mark(a)
    let (meta, meta_error) = read_final_response_meta(a, r)
    if meta_error != ok { ret (out, meta_error) }
    var body: []const u8 = zero
    if !no_response_body(meta.head.status) && !suppress_body {
        let s = mem.cast[*ReaderState](r.state)
        let (read, body_error) = read_body(a, s, meta.length, meta.chunked, !meta.chunked && !meta.has_length)
        if body_error != ok {
            mem.reset(a, mark)
            ret (out, body_error)
        }
        body = read
    }
    out = Response { version: meta.head.version, status: meta.head.status, reason: meta.head.reason, headers: meta.head.headers, body: body }
    ret (out, ok)
}

fn read_response(a: *mem.Arena, r: *Reader) -> (Response, err) {
    let (response, response_error) = read_response_for(a, r, false)
    ret (response, response_error)
}

fn request(a: *mem.Arena, endpoint: net.Endpoint, req: *const Request, limits: Limits) -> (Response, err) {
    var out: Response = zero
    // CONNECT changes a successful connection into a byte tunnel, which a full-body
    // response cannot represent. The later stream surface owns that protocol switch.
    if req.method == .Connect { ret (out, Unsupported) }
    let (opened, connect_error) = net.tcp_connect(endpoint)
    if connect_error != ok { ret (out, connect_error) }
    var connection = opened
    defer let _ = net.close(connection)

    var sink = net.writer(&connection)
    var encoder = writer(sink)
    let write_error = write_request(&encoder, req)
    if write_error != ok { ret (out, write_error) }

    let mark = mem.mark(a)
    var source = net.reader(&connection)
    let (created, reader_error) = reader(a, source, limits)
    if reader_error != ok {
        mem.reset(a, mark)
        ret (out, reader_error)
    }
    var decoder = created
    let (response, response_error) = read_response_for(a, &decoder, req.method == .Head)
    if response_error != ok {
        mem.reset(a, mark)
        ret (out, response_error)
    }
    ret (response, ok)
}

fn request_tls(a: *mem.Arena, endpoint: net.Endpoint, config: tls.ClientConfig, req: *const Request, limits: Limits) -> (Response, err) {
    var out: Response = zero
    if req.method == .Connect { ret (out, Unsupported) }
    let (opened, connect_error) = net.tcp_connect(endpoint)
    if connect_error != ok { ret (out, connect_error) }
    var connection = opened
    defer let _ = net.close(connection)
    let mark = mem.mark(a)
    let source = net.reader(&connection)
    let sink = net.writer(&connection)
    let (secure0, create_error) = tls.client(a, source, sink, config)
    if create_error != ok {
        mem.reset(a, mark)
        ret (out, create_error)
    }
    var secure = secure0
    let handshake_error = tls.handshake(&secure)
    if handshake_error != ok {
        let _ = tls.close(&secure)
        mem.reset(a, mark)
        ret (out, handshake_error)
    }
    var secure_sink = tls.writer(&secure)
    var encoder = writer(secure_sink)
    let write_error = write_request(&encoder, req)
    if write_error != ok {
        let _ = tls.close(&secure)
        mem.reset(a, mark)
        ret (out, write_error)
    }
    let secure_source = tls.reader(&secure)
    let (created, reader_error) = reader(a, secure_source, limits)
    if reader_error != ok {
        let _ = tls.close(&secure)
        mem.reset(a, mark)
        ret (out, reader_error)
    }
    var decoder = created
    let (response, response_error) = read_response_for(a, &decoder, req.method == .Head)
    if response_error != ok {
        let _ = tls.close(&secure)
        mem.reset(a, mark)
        ret (out, response_error)
    }
    let close_error = tls.close(&secure)
    if close_error != ok {
        mem.reset(a, mark)
        ret (out, close_error)
    }
    ret (response, ok)
}

fn new_stream_state(a: *mem.Arena, limits: Limits, control: cancel.Control) -> (*ResponseStreamState, err) {
    let (storage, storage_error) = mem.alloc[ResponseStreamState](a, 1usize)
    if storage_error != ok { ret (nil, storage_error) }
    let state = &storage[0usize]
    state.network.control = control
    state.limits = limits
    state.remaining = 0usize
    state.total = 0usize
    state.chunk_remaining = 0usize
    state.chunked = false
    state.chunk_needs_crlf = false
    state.close_delimited = false
    state.ended = false
    state.closed = false
    state.tls_active = false
    state.outer_active = false
    ret (state, ok)
}

// Closes what a stream has opened, inner TLS first.
fn drop_stream(state: *ResponseStreamState) -> err {
    var tls_error: err = ok
    if state.tls_active { tls_error = tls.close(&state.secure) }
    if state.outer_active {
        let outer_error = tls.close(&state.outer)
        if tls_error == ok { tls_error = outer_error }
    }
    let network_error = net.close(state.network.socket)
    if tls_error != ok { ret tls_error }
    ret network_error
}

// Writes `req`, reads the response head and settles how the body is framed.
fn stream_head(a: *mem.Arena, state: *ResponseStreamState, source: io.Reader, sink: io.Writer, req: *const Request) -> err {
    var encoder = writer(sink)
    try write_request(&encoder, req)
    let (created, reader_error) = reader(a, source, state.limits)
    if reader_error != ok { ret reader_error }
    state.decoder = created
    let (meta, meta_error) = read_final_response_meta(a, &state.decoder)
    if meta_error != ok { ret meta_error }
    state.head = meta.head
    if req.method == .Head || no_response_body(meta.head.status) {
        state.ended = true
    } else if meta.chunked {
        state.chunked = true
    } else if meta.has_length {
        if meta.length > state.limits.body_bytes { ret TooLarge }
        state.remaining = meta.length
        state.ended = meta.length == 0usize
    } else {
        state.close_delimited = true
    }
    ret ok
}

fn request_stream(a: *mem.Arena, endpoint: net.Endpoint, req: *const Request, limits: Limits, control: cancel.Control) -> (ResponseStream, err) {
    var out: ResponseStream = zero
    if req.method == .Connect { ret (out, Unsupported) }
    let (opened, connect_error) = net.tcp_connect_with_control(endpoint, control)
    if connect_error != ok { ret (out, connect_error) }
    let mark = mem.mark(a)
    let (state, state_error) = new_stream_state(a, limits, control)
    if state_error != ok {
        let unused = net.close(opened)
        ret (out, state_error)
    }
    state.network.socket = opened
    let source = io.Reader { ctx: mem.cast[*void](&state.network), read: network_read }
    let sink = io.Writer { ctx: mem.cast[*void](&state.network), write: network_write, flush: network_flush }
    let head_error = stream_head(a, state, source, sink, req)
    if head_error != ok {
        let unused = drop_stream(state)
        mem.reset(a, mark)
        ret (out, head_error)
    }
    out.state = mem.cast[*void](state)
    ret (out, ok)
}

// The TLS handshake over the socket (or the proxy's TLS), then the request and response head.
fn stream_over_tls(a: *mem.Arena, state: *ResponseStreamState, source: io.Reader, sink: io.Writer, config: tls.ClientConfig, req: *const Request) -> err {
    let (secure0, create_error) = tls.client(a, source, sink, config)
    if create_error != ok { ret create_error }
    state.secure = secure0
    state.tls_active = true
    try tls.handshake_with_control(&state.secure, state.network.control)
    ret stream_head(a, state, tls.reader(&state.secure), tls.writer(&state.secure), req)
}

fn request_tls_stream(a: *mem.Arena, endpoint: net.Endpoint, config: tls.ClientConfig, req: *const Request, limits: Limits, control: cancel.Control) -> (ResponseStream, err) {
    var out: ResponseStream = zero
    if req.method == .Connect { ret (out, Unsupported) }
    let (opened, connect_error) = net.tcp_connect_with_control(endpoint, control)
    if connect_error != ok { ret (out, connect_error) }
    let mark = mem.mark(a)
    let (state, state_error) = new_stream_state(a, limits, control)
    if state_error != ok {
        let unused = net.close(opened)
        ret (out, state_error)
    }
    state.network.socket = opened
    let source = io.Reader { ctx: mem.cast[*void](&state.network), read: network_read }
    let sink = io.Writer { ctx: mem.cast[*void](&state.network), write: network_write, flush: network_flush }
    let tls_error = stream_over_tls(a, state, source, sink, config, req)
    if tls_error != ok {
        let unused = drop_stream(state)
        mem.reset(a, mark)
        ret (out, tls_error)
    }
    out.state = mem.cast[*void](state)
    ret (out, ok)
}

// An HTTP proxy. With `tls` the proxy itself is spoken to in TLS; `authorization` is the
// `Proxy-Authorization` value, empty for none.
type Proxy = struct { endpoint: net.Endpoint, tls: bool, authorization: str }

fn proxy_stream(a: *mem.Arena, state: *ResponseStreamState, proxy: Proxy, proxy_config: tls.ClientConfig, tunnel: str, config: tls.ClientConfig, req: *const Request) -> err {
    var source = io.Reader { ctx: mem.cast[*void](&state.network), read: network_read }
    var sink = io.Writer { ctx: mem.cast[*void](&state.network), write: network_write, flush: network_flush }
    if proxy.tls {
        let (outer0, create_error) = tls.client(a, source, sink, proxy_config)
        if create_error != ok { ret create_error }
        state.outer = outer0
        state.outer_active = true
        try tls.handshake_with_control(&state.outer, state.network.control)
        source = tls.reader(&state.outer)
        sink = tls.writer(&state.outer)
    }
    if tunnel.len == 0usize { ret stream_head(a, state, source, sink, req) }
    let (headers, headers_error) = mem.alloc[Header](a, 2usize)
    if headers_error != ok { ret headers_error }
    headers[0usize] = Header { name: "Host", value: tunnel }
    var count = 1usize
    if proxy.authorization.len != 0usize {
        headers[1usize] = Header { name: "Proxy-Authorization", value: proxy.authorization }
        count = 2usize
    }
    let connect = Request { method: .Connect, target: tunnel, version: .Http11, headers: headers[0usize..count], body: zero }
    var encoder = writer(sink)
    try write_request(&encoder, &connect)
    let (created, reader_error) = reader(a, source, state.limits)
    if reader_error != ok { ret reader_error }
    var decoder = created
    let (meta, meta_error) = read_final_response_meta(a, &decoder)
    if meta_error != ok { ret meta_error }
    if meta.head.status < 200u16 || meta.head.status > 299u16 { ret ProxyRefused }
    // Nothing follows the proxy's head before our ClientHello, so the reader holds no tunnel bytes.
    ret stream_over_tls(a, state, source, sink, config, req)
}

// A request through `proxy`. For an `https` origin `tunnel` is its "host:port", reached with
// CONNECT and then TLS under `config`; for plain `http` it is empty and `req.target` is the
// absolute URL.
fn request_proxy_stream(a: *mem.Arena, proxy: Proxy, proxy_config: tls.ClientConfig, tunnel: str, config: tls.ClientConfig, req: *const Request, limits: Limits, control: cancel.Control) -> (ResponseStream, err) {
    var out: ResponseStream = zero
    if req.method == .Connect { ret (out, Unsupported) }
    let (opened, connect_error) = net.tcp_connect_with_control(proxy.endpoint, control)
    if connect_error != ok { ret (out, connect_error) }
    let mark = mem.mark(a)
    let (state, state_error) = new_stream_state(a, limits, control)
    if state_error != ok {
        let unused = net.close(opened)
        ret (out, state_error)
    }
    state.network.socket = opened
    let proxy_error = proxy_stream(a, state, proxy, proxy_config, tunnel, config, req)
    if proxy_error != ok {
        let unused = drop_stream(state)
        mem.reset(a, mark)
        ret (out, proxy_error)
    }
    out.state = mem.cast[*void](state)
    ret (out, ok)
}

fn response_head(stream: *const ResponseStream) -> ResponseHead {
    let state = mem.cast[*ResponseStreamState](stream.state)
    ret state.head
}

fn response_read(stream: *ResponseStream, dst: []u8) -> (usize, err) {
    let state = mem.cast[*ResponseStreamState](stream.state)
    if dst.len == 0usize { ret (0usize, ok) }
    if state.closed || state.ended { ret (0usize, io.End) }
    let decoder = mem.cast[*ReaderState](state.decoder.state)

    if !state.chunked && !state.close_delimited {
        var count = dst.len
        if count > state.remaining { count = state.remaining }
        var at = 0usize
        while at < count {
            let (byte, more, read_error) = http_take(decoder)
            if read_error != ok { ret (at, read_error) }
            if !more { ret (at, Invalid) }
            dst[at] = byte
            at += 1usize
        }
        state.remaining -= count
        state.total += count
        if state.remaining == 0usize { state.ended = true }
        ret (count, ok)
    }

    if state.close_delimited {
        if state.total == state.limits.body_bytes {
            let (extra, more, read_error) = http_take(decoder)
            if read_error != ok { ret (0usize, read_error) }
            if more { ret (0usize, TooLarge) }
            state.ended = true
            ret (0usize, io.End)
        }
        var count = dst.len
        let available = state.limits.body_bytes - state.total
        if count > available { count = available }
        var at = 0usize
        while at < count {
            let (byte, more, read_error) = http_take(decoder)
            if read_error != ok { ret (at, read_error) }
            if !more {
                state.ended = true
                if at == 0usize { ret (0usize, io.End) }
                state.total += at
                ret (at, ok)
            }
            dst[at] = byte
            at += 1usize
        }
        state.total += count
        ret (count, ok)
    }

    var written = 0usize
    while written < dst.len {
        if state.chunk_remaining == 0usize {
            if state.chunk_needs_crlf {
                let ending_error = expect_crlf(decoder)
                if ending_error != ok { ret (written, ending_error) }
                state.chunk_needs_crlf = false
            }
            let (size_line, line_error) = http_line(decoder, state.limits.start_line)
            if line_error != ok { ret (written, line_error) }
            let (size, size_error) = parse_hex(size_line)
            if size_error != ok { ret (written, size_error) }
            if size == 0usize {
                let trailers_error = read_trailers(decoder)
                if trailers_error != ok { ret (written, trailers_error) }
                state.ended = true
                if written == 0usize { ret (0usize, io.End) }
                ret (written, ok)
            }
            if size > state.limits.body_bytes - state.total { ret (written, TooLarge) }
            state.chunk_remaining = size
        }
        var count = dst.len - written
        if count > state.chunk_remaining { count = state.chunk_remaining }
        var at = 0usize
        while at < count {
            let (byte, more, read_error) = http_take(decoder)
            if read_error != ok { ret (written + at, read_error) }
            if !more { ret (written + at, Invalid) }
            dst[written + at] = byte
            at += 1usize
        }
        written += count
        state.total += count
        state.chunk_remaining -= count
        if state.chunk_remaining == 0usize { state.chunk_needs_crlf = true }
    }
    ret (written, ok)
}

// The bytes that have arrived and are not yet read: while there are any, `response_read` of one
// byte does not wait for the network.
fn response_ready(stream: *const ResponseStream) -> usize {
    let state = mem.cast[*ResponseStreamState](stream.state)
    if state.closed || state.ended { ret 0usize }
    let decoder = mem.cast[*ReaderState](state.decoder.state)
    ret decoder.input_len - decoder.input_at
}

fn response_close(stream: *ResponseStream) -> err {
    let state = mem.cast[*ResponseStreamState](stream.state)
    if state.closed { ret ok }
    state.closed = true
    state.ended = true
    ret drop_stream(state)
}

fn has_header(headers: []const Header, name: str) -> bool {
    let (value, found) = header(headers, name)
    ret found
}

fn header(headers: []const Header, name: str) -> (str, bool) {
    var at = 0usize
    while at < headers.len {
        if same_ascii(headers[at].name, name) { ret (headers[at].value, true) }
        at += 1usize
    }
    ret ("", false)
}

fn write_decimal(sink: *io.Writer, value: usize) -> err {
    var digits: [20]u8 = zero
    var at = digits.len
    var rest = value
    while true {
        at -= 1usize
        digits[at] = u8(rest % 10usize) + 48u8
        rest /= 10usize
        if rest == 0usize { ret io.write_all(sink, digits[at..]) }
    }
    ret Invalid
}

fn write_hex(sink: *io.Writer, value: usize) -> err {
    var digits: [16]u8 = zero
    var at = digits.len
    var rest = value
    while true {
        at -= 1usize
        let digit = u8(rest % 16usize)
        if digit < 10u8 { digits[at] = digit + 48u8 } else { digits[at] = digit - 10u8 + 97u8 }
        rest /= 16usize
        if rest == 0usize { ret io.write_all(sink, digits[at..]) }
    }
    ret Invalid
}

fn framing(headers: []const Header) -> (usize, bool, bool, err) {
    var length = 0usize
    var has_length = false
    var chunked = false
    var at = 0usize
    while at < headers.len {
        let h = headers[at]
        if !valid_token(h.name) || !valid_header_value(h.value) { ret (0usize, false, false, Invalid) }
        if same_ascii(h.name, "Content-Length") {
            let (parsed, parse_error) = parse_decimal(h.value)
            if parse_error != ok { ret (0usize, false, false, parse_error) }
            if has_length && parsed != length { ret (0usize, false, false, Invalid) }
            length = parsed
            has_length = true
        }
        if same_ascii(h.name, "Transfer-Encoding") {
            if !same_ascii(h.value, "chunked") || chunked { ret (0usize, false, false, Unsupported) }
            chunked = true
        }
        at += 1usize
    }
    if has_length && chunked { ret (0usize, false, false, Invalid) }
    ret (length, has_length, chunked, ok)
}

fn write_headers(sink: *io.Writer, headers: []const Header) -> err {
    var at = 0usize
    while at < headers.len {
        try io.write_all(sink, headers[at].name)
        try io.write_all(sink, ": ")
        try io.write_all(sink, headers[at].value)
        try io.write_all(sink, "\r\n")
        at += 1usize
    }
    ret ok
}

fn write_body(sink: *io.Writer, headers: []const Header, body: []const u8) -> err {
    let (length, has_length, chunked, frame_error) = framing(headers)
    if frame_error != ok { ret frame_error }
    if has_length && length != body.len { ret Invalid }
    try write_headers(sink, headers)
    if !has_length && !chunked {
        try io.write_all(sink, "Content-Length: ")
        try write_decimal(sink, body.len)
        try io.write_all(sink, "\r\n")
    }
    try io.write_all(sink, "\r\n")
    if chunked {
        if body.len > 0usize {
            try write_hex(sink, body.len)
            try io.write_all(sink, "\r\n")
            try io.write_all(sink, body)
            try io.write_all(sink, "\r\n")
        }
        ret io.write_all(sink, "0\r\n\r\n")
    }
    ret io.write_all(sink, body)
}

fn valid_start_value(value: str) -> bool {
    if value.len == 0usize { ret false }
    var at = 0usize
    while at < value.len {
        if value[at] <= 32u8 || value[at] == 127u8 { ret false }
        at += 1usize
    }
    ret true
}

fn write_request(w: *Writer, req: *const Request) -> err {
    if !valid_start_value(req.target) { ret Invalid }
    try io.write_all(&w.sink, method_text(req.method))
    try io.write_all(&w.sink, " ")
    try io.write_all(&w.sink, req.target)
    try io.write_all(&w.sink, " ")
    try io.write_all(&w.sink, version_text(req.version))
    try io.write_all(&w.sink, "\r\n")
    ret write_body(&w.sink, req.headers, req.body)
}

fn write_response(w: *Writer, response: *const Response) -> err {
    if response.status < 100u16 || response.status > 599u16 { ret Invalid }
    if no_response_body(response.status) && response.body.len != 0usize { ret Invalid }
    if !valid_header_value(response.reason) { ret Invalid }
    try io.write_all(&w.sink, version_text(response.version))
    try io.write_all(&w.sink, " ")
    try write_decimal(&w.sink, usize(response.status))
    try io.write_all(&w.sink, " ")
    var phrase = response.reason
    if phrase.len == 0usize { phrase = reason(response.status) }
    try io.write_all(&w.sink, phrase)
    try io.write_all(&w.sink, "\r\n")
    if no_response_body(response.status) {
        let (length, has_length, chunked, frame_error) = framing(response.headers)
        if frame_error != ok { ret frame_error }
        if chunked { ret Invalid }
        if response.status != 304u16 && has_length && length != 0usize { ret Invalid }
        try write_headers(&w.sink, response.headers)
        ret io.write_all(&w.sink, "\r\n")
    }
    ret write_body(&w.sink, response.headers, response.body)
}

fn reason(status: u16) -> str {
    if status == 100u16 { ret "Continue" }
    if status == 101u16 { ret "Switching Protocols" }
    if status == 200u16 { ret "OK" }
    if status == 201u16 { ret "Created" }
    if status == 202u16 { ret "Accepted" }
    if status == 204u16 { ret "No Content" }
    if status == 206u16 { ret "Partial Content" }
    if status == 300u16 { ret "Multiple Choices" }
    if status == 301u16 { ret "Moved Permanently" }
    if status == 302u16 { ret "Found" }
    if status == 304u16 { ret "Not Modified" }
    if status == 307u16 { ret "Temporary Redirect" }
    if status == 308u16 { ret "Permanent Redirect" }
    if status == 400u16 { ret "Bad Request" }
    if status == 401u16 { ret "Unauthorized" }
    if status == 403u16 { ret "Forbidden" }
    if status == 404u16 { ret "Not Found" }
    if status == 405u16 { ret "Method Not Allowed" }
    if status == 408u16 { ret "Request Timeout" }
    if status == 409u16 { ret "Conflict" }
    if status == 410u16 { ret "Gone" }
    if status == 411u16 { ret "Length Required" }
    if status == 413u16 { ret "Content Too Large" }
    if status == 414u16 { ret "URI Too Long" }
    if status == 415u16 { ret "Unsupported Media Type" }
    if status == 418u16 { ret "I'm a Teapot" }
    if status == 422u16 { ret "Unprocessable Content" }
    if status == 426u16 { ret "Upgrade Required" }
    if status == 429u16 { ret "Too Many Requests" }
    if status == 500u16 { ret "Internal Server Error" }
    if status == 501u16 { ret "Not Implemented" }
    if status == 502u16 { ret "Bad Gateway" }
    if status == 503u16 { ret "Service Unavailable" }
    if status == 504u16 { ret "Gateway Timeout" }
    ret ""
}

// --- keep-alive connection pool (L107) -------------------------------------------------------------------------
//
// A pool of plain-TCP HTTP/1.1 connections over caller storage: `slots` are the caller's `PoolSlot` array (zero
// them with `pool_new`), the reader buffers live in the pool's arena once per slot and are reused by every
// connection that slot carries. The caller passes the clock (`now_ms`, any monotonic millisecond count), so idle
// eviction is deterministic. A connection is kept only when the response was framed by length, chunks or status
// (never by close), neither side said `Connection: close` (HTTP/1.0 needs `keep-alive`), and no bytes are left
// unread. A reused connection that fails before its response is retried once on a fresh one when the method is
// idempotent (the stale-socket case). One thread owns a pool; TLS connections are not pooled yet.

error PoolFull

type PoolSlot = struct { used: bool, idle: bool, has_decoder: bool, key: net.Endpoint, network: NetworkIo, decoder: Reader, last_ms: u64, served: u32 }
type Pool = struct { slots: []PoolSlot, arena: *mem.Arena, limits: Limits, max_per_host: usize, idle_ms: u64, opened: usize, reused: usize, evicted: usize, retried: usize }

fn pool_new(arena: *mem.Arena, slots: []PoolSlot, limits: Limits, max_per_host: usize, idle_ms: u64) -> Pool {
    var i = 0usize
    while i < slots.len {
        slots[i].used = false
        slots[i].idle = false
        slots[i].has_decoder = false
        slots[i].last_ms = 0u64
        slots[i].served = 0u32
        i += 1usize
    }
    ret Pool { slots: slots, arena: arena, limits: limits, max_per_host: max_per_host, idle_ms: idle_ms, opened: 0usize, reused: 0usize, evicted: 0usize, retried: 0usize }
}

fn endpoint_same(left: net.Endpoint, right: net.Endpoint) -> bool {
    if left.port != right.port { ret false }
    var lb: [16]u8 = zero
    var rb: [16]u8 = zero
    let ln = net.address_bytes(left.address, lb[0usize..])
    let rn = net.address_bytes(right.address, rb[0usize..])
    if ln != rn { ret false }
    var i = 0usize
    while i < ln {
        if lb[i] != rb[i] { ret false }
        i += 1usize
    }
    ret true
}

fn pool_drop(p: *Pool, at: usize) {
    let slot = &p.slots[at]
    if slot.used {
        let unused = net.close(slot.network.socket)
    }
    slot.used = false
    slot.idle = false
}

// Close every idle connection unused for longer than `idle_ms`; answers how many.
fn pool_evict(p: *Pool, now_ms: u64) -> usize {
    var count = 0usize
    var i = 0usize
    while i < p.slots.len {
        let slot = &p.slots[i]
        if slot.used && slot.idle && now_ms >= slot.last_ms && now_ms - slot.last_ms > p.idle_ms {
            pool_drop(p, i)
            p.evicted += 1usize
            count += 1usize
        }
        i += 1usize
    }
    ret count
}

fn pool_idle(p: *const Pool) -> usize {
    var count = 0usize
    var i = 0usize
    while i < p.slots.len {
        if p.slots[i].used && p.slots[i].idle { count += 1usize }
        i += 1usize
    }
    ret count
}

fn pool_open(p: *const Pool) -> usize {
    var count = 0usize
    var i = 0usize
    while i < p.slots.len {
        if p.slots[i].used { count += 1usize }
        i += 1usize
    }
    ret count
}

// Check a connection out: the most recently used idle one for `endpoint`, else a new one when the host holds fewer
// than `max_per_host` and a slot is free (the oldest idle connection to another host is closed to make room).
// Answers the slot index and whether the connection is a reuse. `PoolFull` when neither is possible.
fn pool_hold(p: *Pool, endpoint: net.Endpoint, now_ms: u64, control: cancel.Control) -> (usize, bool, err) {
    let evicted = pool_evict(p, now_ms)
    var best = p.slots.len
    var i = 0usize
    var held = 0usize
    while i < p.slots.len {
        let slot = &p.slots[i]
        if slot.used && endpoint_same(slot.key, endpoint) {
            held += 1usize
            if slot.idle && (best == p.slots.len || slot.last_ms >= p.slots[best].last_ms) { best = i }
        }
        i += 1usize
    }
    if best != p.slots.len {
        p.slots[best].idle = false
        p.slots[best].network.control = control
        p.reused += 1usize
        ret (best, true, ok)
    }
    if held >= p.max_per_host { ret (0usize, false, PoolFull) }
    var free = p.slots.len
    i = 0usize
    while i < p.slots.len {
        if !p.slots[i].used {
            free = i
            break
        }
        i += 1usize
    }
    if free == p.slots.len {
        var oldest = p.slots.len
        i = 0usize
        while i < p.slots.len {
            if p.slots[i].idle && (oldest == p.slots.len || p.slots[i].last_ms < p.slots[oldest].last_ms) { oldest = i }
            i += 1usize
        }
        if oldest == p.slots.len { ret (0usize, false, PoolFull) }
        pool_drop(p, oldest)
        p.evicted += 1usize
        free = oldest
    }
    let (opened, connect_error) = net.tcp_connect_with_control(endpoint, control)
    if connect_error != ok { ret (0usize, false, connect_error) }
    let slot = &p.slots[free]
    if !slot.has_decoder {
        slot.network.control = control
        let source = io.Reader { ctx: mem.cast[*void](&slot.network), read: network_read }
        let (created, reader_error) = reader(p.arena, source, p.limits)
        if reader_error != ok {
            let unused = net.close(opened)
            ret (0usize, false, reader_error)
        }
        slot.decoder = created
        slot.has_decoder = true
    }
    let state = mem.cast[*ReaderState](slot.decoder.state)
    state.input_at = 0usize
    state.input_len = 0usize
    slot.network.socket = opened
    slot.network.control = control
    slot.key = endpoint
    slot.used = true
    slot.idle = false
    slot.served = 0u32
    p.opened += 1usize
    ret (free, false, ok)
}

// Give a held connection back: kept idle (stamped `now_ms`) when `keep`, closed otherwise.
fn pool_release(p: *Pool, at: usize, now_ms: u64, keep: bool) {
    if at >= p.slots.len { ret }
    let slot = &p.slots[at]
    if !slot.used { ret }
    if keep {
        slot.idle = true
        slot.last_ms = now_ms
        slot.served += 1u32
        ret
    }
    pool_drop(p, at)
}

fn pool_close(p: *Pool) {
    var i = 0usize
    while i < p.slots.len {
        pool_drop(p, i)
        i += 1usize
    }
}

fn has_token(value: str, token: str) -> bool {
    var start = 0usize
    var i = 0usize
    while i <= value.len {
        if i == value.len || value[i] == 44u8 {
            if same_ascii(trim_spaces(value[start..i]), token) { ret true }
            start = i + 1usize
        }
        i += 1usize
    }
    ret false
}

// Whether a message's version and `Connection` header allow the connection to carry another exchange.
fn keeps_alive(version: Version, headers: []const Header) -> bool {
    let (value, found) = header(headers, "Connection")
    if found && has_token(value, "close") { ret false }
    if version == .Http10 { ret found && has_token(value, "keep-alive") }
    ret true
}

fn idempotent(method: Method) -> bool {
    ret method == .Get || method == .Head || method == .Put || method == .Delete || method == .Options || method == .Trace
}

fn pool_exchange(p: *Pool, at: usize, a: *mem.Arena, req: *const Request) -> (Response, bool, err) {
    var out: Response = zero
    let slot = &p.slots[at]
    var sink = io.Writer { ctx: mem.cast[*void](&slot.network), write: network_write, flush: network_flush }
    var encoder = writer(sink)
    let write_error = write_request(&encoder, req)
    if write_error != ok { ret (out, false, write_error) }
    let mark = mem.mark(a)
    let (meta, meta_error) = read_final_response_meta(a, &slot.decoder)
    if meta_error != ok {
        mem.reset(a, mark)
        ret (out, false, meta_error)
    }
    var body: []const u8 = zero
    var framed = true
    if !no_response_body(meta.head.status) && req.method != .Head {
        let until_end = !meta.chunked && !meta.has_length
        let body_state = mem.cast[*ReaderState](slot.decoder.state)
        let (read, body_error) = read_body(a, body_state, meta.length, meta.chunked, until_end)
        if body_error != ok {
            mem.reset(a, mark)
            ret (out, false, body_error)
        }
        body = read
        if until_end { framed = false }
    }
    let state = mem.cast[*ReaderState](slot.decoder.state)
    let clean = state.input_at == state.input_len
    let keep = framed && clean && keeps_alive(meta.head.version, meta.head.headers) && keeps_alive(req.version, req.headers)
    out = Response { version: meta.head.version, status: meta.head.status, reason: meta.head.reason, headers: meta.head.headers, body: body }
    ret (out, keep, ok)
}

// One request over a pooled connection: hold, exchange, release (kept or closed per the rules above).
fn pool_request(p: *Pool, a: *mem.Arena, endpoint: net.Endpoint, req: *const Request, now_ms: u64, control: cancel.Control) -> (Response, err) {
    var out: Response = zero
    if req.method == .Connect { ret (out, Unsupported) }
    var attempt = 0u8
    while attempt < 2u8 {
        let (at, reused, hold_error) = pool_hold(p, endpoint, now_ms, control)
        if hold_error != ok { ret (out, hold_error) }
        let (response, keep, exchange_error) = pool_exchange(p, at, a, req)
        if exchange_error == ok {
            pool_release(p, at, now_ms, keep)
            ret (response, ok)
        }
        pool_release(p, at, now_ms, false)
        if !reused || !idempotent(req.method) || attempt == 1u8 { ret (out, exchange_error) }
        p.retried += 1usize
        attempt += 1u8
    }
    ret (out, Invalid)
}

type SseReaderState = struct { source: io.Reader, input: []u8, input_at: usize, input_len: usize, line: []u8, data: []u8, event: []u8, id: []u8, data_len: usize, event_len: usize, id_len: usize, event_used: usize, retry_ms: u64, has_id: bool, has_retry: bool, ended: bool, line_terminated: bool, first_line: bool }

fn take(s: *SseReaderState) -> (u8, bool, err) {
    if s.input_at == s.input_len {
        let (count, read_error) = io.read(&s.source, s.input)
        if read_error == io.End { ret (0u8, false, ok) }
        if read_error != ok { ret (0u8, false, read_error) }
        s.input_at = 0usize
        s.input_len = count
    }
    let byte = s.input[s.input_at]
    s.input_at += 1usize
    ret (byte, true, ok)
}

fn unread(s: *SseReaderState) {
    s.input_at -= 1usize
}

// A CR, LF or CRLF ends a line. A final unterminated line is still parsed so an id or
// retry update is retained, but the caller can distinguish it and never dispatch it.
fn read_line(s: *SseReaderState) -> (str, bool, err) {
    if s.ended { ret ("", false, ok) }
    var used = 0usize
    s.line_terminated = false
    while true {
        let (byte, more, read_error) = take(s)
        if read_error != ok { ret ("", false, read_error) }
        if !more {
            s.ended = true
            if used == 0usize { ret ("", false, ok) }
            ret (s.line[..used], true, ok)
        }
        if byte == LF {
            s.line_terminated = true
            ret (s.line[..used], true, ok)
        }
        if byte == CR {
            let (next, next_more, next_error) = take(s)
            if next_error != ok { ret ("", false, next_error) }
            if next_more {
                if next != LF { unread(s) }
            } else {
                s.ended = true
            }
            s.line_terminated = true
            ret (s.line[..used], true, ok)
        }
        if used == s.line.len { ret ("", false, TooLarge) }
        s.line[used] = byte
        used += 1usize
    }
    ret ("", false, Invalid)
}

fn same(value: str, expected: str) -> bool {
    if value.len != expected.len { ret false }
    var at = 0usize
    while at < value.len {
        if value[at] != expected[at] { ret false }
        at += 1usize
    }
    ret true
}

fn has_nul(value: str) -> bool {
    var at = 0usize
    while at < value.len {
        if value[at] == 0u8 { ret true }
        at += 1usize
    }
    ret false
}

// Copy valid sequences unchanged. Each malformed byte is one U+FFFD, exactly as the
// lossy UTF-8 iterator specifies, so a split or corrupt sequence never swallows what follows.
fn copy_lossy(dst: []u8, source: str) -> (usize, err) {
    var out = 0usize
    var at = 0usize
    while at < source.len {
        let (decoded, decode_error) = utf8.decode(source, at)
        if decode_error != ok {
            if out + 3usize > dst.len { ret (out, TooLarge) }
            dst[out] = 239u8
            dst[out + 1usize] = 191u8
            dst[out + 2usize] = 189u8
            out += 3usize
            at += 1usize
        } else {
            let width = usize(decoded.width)
            if out + width > dst.len { ret (out, TooLarge) }
            var copied = 0usize
            while copied < width {
                dst[out + copied] = source[at + copied]
                copied += 1usize
            }
            out += width
            at += width
        }
    }
    ret (out, ok)
}

fn add_used(s: *SseReaderState, count: usize) -> err {
    if count > s.data.len - s.event_used { ret TooLarge }
    s.event_used += count
    ret ok
}

fn reset_event(s: *SseReaderState) {
    s.data_len = 0usize
    s.event_len = 0usize
    s.event_used = 0usize
}

fn parse_retry(value: str) -> (u64, bool, err) {
    if value.len == 0usize { ret (0u64, false, ok) }
    var parsed = 0u64
    var at = 0usize
    while at < value.len {
        let byte = value[at]
        if byte < 48u8 || byte > 57u8 { ret (0u64, false, ok) }
        let digit = u64(byte - 48u8)
        if parsed > 1844674407370955161u64 { ret (0u64, false, TooLarge) }
        if parsed == 1844674407370955161u64 && digit > 5u64 { ret (0u64, false, TooLarge) }
        parsed = parsed * 10u64 + digit
        at += 1usize
    }
    ret (parsed, true, ok)
}

// Parse one line and answer whether its blank delimiter has an event to dispatch.
fn process_line(s: *SseReaderState, raw: str) -> (bool, err) {
    var start = 0usize
    if s.first_line {
        s.first_line = false
        if raw.len >= 3usize && raw[0usize] == 239u8 && raw[1usize] == 187u8 && raw[2usize] == 191u8 {
            start = 3usize
        }
    }
    let line = raw[start..raw.len]
    if line.len == 0usize {
        if s.data_len == 0usize {
            reset_event(s)
            ret (false, ok)
        }
        ret (true, ok)
    }
    if line[0usize] == 58u8 { ret (false, ok) }

    var colon = line.len
    var at = 0usize
    while at < line.len {
        if line[at] == 58u8 {
            colon = at
            break
        }
        at += 1usize
    }
    var value_start = colon
    if colon < line.len {
        value_start = colon + 1usize
        if value_start < line.len && line[value_start] == 32u8 { value_start += 1usize }
    }
    let field = line[..colon]
    let value = line[value_start..line.len]

    if same(field, "data") {
        let (written, write_error) = copy_lossy(s.data[s.data_len..], value)
        if write_error != ok { ret (false, write_error) }
        let used_error = add_used(s, written + 1usize)
        if used_error != ok { ret (false, used_error) }
        s.data_len += written
        if s.data_len == s.data.len { ret (false, TooLarge) }
        s.data[s.data_len] = LF
        s.data_len += 1usize
        ret (false, ok)
    }
    if same(field, "event") {
        let (written, write_error) = copy_lossy(s.event, value)
        if write_error != ok { ret (false, write_error) }
        let used_error = add_used(s, written)
        if used_error != ok { ret (false, used_error) }
        s.event_len = written
        ret (false, ok)
    }
    if same(field, "id") {
        if has_nul(value) { ret (false, ok) }
        let (written, write_error) = copy_lossy(s.id, value)
        if write_error != ok { ret (false, write_error) }
        let used_error = add_used(s, written)
        if used_error != ok { ret (false, used_error) }
        s.id_len = written
        s.has_id = true
        ret (false, ok)
    }
    if same(field, "retry") {
        let (retry, valid, retry_error) = parse_retry(value)
        if retry_error != ok { ret (false, retry_error) }
        if valid {
            s.retry_ms = retry
            s.has_retry = true
        }
    }
    ret (false, ok)
}

fn sse_reader(a: *mem.Arena, source: io.Reader, limits: SseLimits) -> (SseReader, err) {
    var out: SseReader = zero
    let (storage, storage_error) = mem.alloc[SseReaderState](a, 1usize)
    if storage_error != ok { ret (out, storage_error) }
    let (input, input_error) = mem.alloc[u8](a, INPUT_CAPACITY)
    if input_error != ok { ret (out, input_error) }
    let (line, line_error) = mem.alloc[u8](a, limits.line_bytes)
    if line_error != ok { ret (out, line_error) }
    let (data, data_error) = mem.alloc[u8](a, limits.event_bytes)
    if data_error != ok { ret (out, data_error) }
    let (event, event_error) = mem.alloc[u8](a, limits.event_bytes)
    if event_error != ok { ret (out, event_error) }
    let (id, id_error) = mem.alloc[u8](a, limits.event_bytes)
    if id_error != ok { ret (out, id_error) }
    storage[0usize].source = source
    storage[0usize].input = input
    storage[0usize].input_at = 0usize
    storage[0usize].input_len = 0usize
    storage[0usize].line = line
    storage[0usize].data = data
    storage[0usize].event = event
    storage[0usize].id = id
    storage[0usize].data_len = 0usize
    storage[0usize].event_len = 0usize
    storage[0usize].id_len = 0usize
    storage[0usize].event_used = 0usize
    storage[0usize].retry_ms = 0u64
    storage[0usize].has_id = false
    storage[0usize].has_retry = false
    storage[0usize].ended = false
    storage[0usize].line_terminated = false
    storage[0usize].first_line = true
    out.state = mem.cast[*void](&storage[0usize])
    ret (out, ok)
}

fn sse_next_err(it: *SseReader) -> (SseEvent, bool, err) {
    var empty: SseEvent = zero
    let s = mem.cast[*SseReaderState](it.state)
    while true {
        let (line, more, line_error) = read_line(s)
        if line_error != ok { ret (empty, false, line_error) }
        if !more { ret (empty, false, ok) }
        let terminated = s.line_terminated
        let (dispatch, parse_error) = process_line(s, line)
        if parse_error != ok { ret (empty, false, parse_error) }
        if !terminated {
            reset_event(s)
            ret (empty, false, ok)
        }
        if dispatch {
            var answer: SseEvent = zero
            answer.event = s.event[..s.event_len]
            answer.data = s.data[..s.data_len - 1usize]
            answer.id = s.id[..s.id_len]
            answer.has_id = s.has_id
            answer.retry_ms = s.retry_ms
            answer.has_retry = s.has_retry
            reset_event(s)
            ret (answer, true, ok)
        }
    }
    ret (empty, false, Invalid)
}

fn sse_state(it: *const SseReader) -> SseState {
    let s = mem.cast[*SseReaderState](it.state)
    ret SseState { id: s.id[..s.id_len], has_id: s.has_id, retry_ms: s.retry_ms, has_retry: s.has_retry }
}


// --- Browser-side policy (#1432-#1434): SameSite cookies, CORS preflights
// and Content-Security-Policy nonces, all over caller storage.

// A cookie's `SameSite` attribute; `Default` is an absent or unrecognised
// value, which RFC 6265bis treats as `Lax`.
type SameSite = enum u8 { Strict, Lax, None, Default }
type CorsPolicy = struct { origins: []const str, methods: []const str, headers: []const str, credentials: bool }
type CspPolicy = struct { default_src: str, script_src: str, style_src: str, img_src: str, connect_src: str, frame_ancestors: str, nonce: str, strict_dynamic: bool }
error Denied

// The attribute's value, case-insensitively; anything else is `Default`.
fn cookie_same_site_parse(value: str) -> SameSite {
    if same_ascii(value, "Strict") { ret .Strict }
    if same_ascii(value, "Lax") { ret .Lax }
    if same_ascii(value, "None") { ret .None }
    ret .Default
}

// The attribute text to emit in a `Set-Cookie` header (`Default` emits none).
fn cookie_same_site_text(value: SameSite) -> str {
    if value == .Strict { ret "SameSite=Strict" }
    if value == .Lax { ret "SameSite=Lax" }
    if value == .None { ret "SameSite=None" }
    ret ""
}

fn safe_method(method: Method) -> bool {
    ret method == .Get || method == .Head || method == .Options || method == .Trace
}

// Whether a cookie with attribute `policy` is attached to a request, per the
// RFC 6265bis table: a same-site request always carries it; cross-site,
// `Strict` never, `Lax` (and `Default`) only on a top-level navigation by a
// safe method, `None` always -- but only when the cookie is `Secure`, since
// an insecure `SameSite=None` cookie is rejected at set time.
// ponytail: `Default` skips the "Lax-allowing-unsafe" two-minute window for
// fresh cookies; add a cookie age when a client needs it.
fn cookie_same_site(policy: SameSite, secure: bool, same_site_request: bool, method: Method, top_level_navigation: bool) -> bool {
    if policy == .None && !secure { ret false }
    if same_site_request { ret true }
    if policy == .Strict { ret false }
    if policy == .None { ret true }
    ret top_level_navigation && safe_method(method)
}

fn list_has(list: []const str, value: str, fold: bool) -> bool {
    var i = 0usize
    while i < list.len {
        if fold {
            if same_ascii(list[i], value) { ret true }
        } else {
            if str_equal(list[i], value) { ret true }
        }
        i += 1usize
    }
    ret false
}

fn str_equal(left: str, right: str) -> bool {
    if left.len != right.len { ret false }
    var at = 0usize
    while at < left.len {
        if left[at] != right[at] { ret false }
        at += 1usize
    }
    ret true
}

fn trim_spaces(value: str) -> str {
    var lo = 0usize
    var hi = value.len
    while lo < hi && (value[lo] == 32u8 || value[lo] == 9u8) { lo += 1usize }
    while hi > lo && (value[hi - 1usize] == 32u8 || value[hi - 1usize] == 9u8) { hi -= 1usize }
    ret value[lo..hi]
}

// Evaluate a CORS preflight: `origin` is the request's `Origin`, `method`
// its `Access-Control-Request-Method` and `request_headers` the comma list
// of `Access-Control-Request-Headers` (empty when absent). The policy's
// `origins` may hold `*`; methods compare exactly, header names fold case.
// Allowed, the response headers go to `out` -- `Access-Control-Allow-Origin`
// (the origin, or `*` for a wildcard policy without credentials),
// `Access-Control-Allow-Methods` and `-Headers` echoing what was asked,
// `Access-Control-Allow-Credentials: true` when set and `Vary: Origin` --
// answering the count; refused, `Denied`.
fn cors_preflight(policy: *const CorsPolicy, origin: str, method: str, request_headers: str, out: []Header) -> (usize, err) {
    if origin.len == 0usize || method.len == 0usize { ret (0usize, Denied) }
    let wildcard = list_has(policy.origins, "*", false)
    if !wildcard && !list_has(policy.origins, origin, false) { ret (0usize, Denied) }
    if !list_has(policy.methods, method, false) && !list_has(policy.methods, "*", false) { ret (0usize, Denied) }
    var at = 0usize
    while at < request_headers.len {
        var stop = at
        while stop < request_headers.len && request_headers[stop] != 44u8 { stop += 1usize }
        let name = trim_spaces(request_headers[at..stop])
        if name.len != 0usize && !list_has(policy.headers, name, true) && !list_has(policy.headers, "*", false) { ret (0usize, Denied) }
        at = stop + 1usize
    }
    var count = 0usize
    var allow_origin = origin
    if wildcard && !policy.credentials { allow_origin = "*" }
    if out.len < 5usize { ret (0usize, TooLarge) }
    out[count] = Header { name: "Access-Control-Allow-Origin", value: allow_origin }
    count += 1usize
    out[count] = Header { name: "Access-Control-Allow-Methods", value: method }
    count += 1usize
    if request_headers.len != 0usize {
        out[count] = Header { name: "Access-Control-Allow-Headers", value: request_headers }
        count += 1usize
    }
    if policy.credentials {
        out[count] = Header { name: "Access-Control-Allow-Credentials", value: "true" }
        count += 1usize
    }
    out[count] = Header { name: "Vary", value: "Origin" }
    count += 1usize
    ret (count, ok)
}

// A CSP nonce: sixteen bytes from the caller's generator (two `pcg64_next`
// words, little-endian) as standard base64 with padding, 24 characters
// into `dst`.
fn csp_nonce(rng: *rand.Pcg64, dst: []u8) -> (str, err) {
    var raw: [16]u8 = zero
    var word = 0usize
    while word < 2usize {
        let value = rand.pcg64_next(rng)
        var i = 0usize
        while i < 8usize {
            raw[word * 8usize + i] = u8((value >> u32(8usize * i)) & 255u64)
            i += 1usize
        }
        word += 1usize
    }
    let (text, encode_error) = codec.base64_encode(dst, raw[0..], .Standard, true)
    if encode_error != ok { ret ("", TooLarge) }
    ret (text, ok)
}

fn csp_put(dst: []u8, at: *usize, text: str) -> err {
    if *at + text.len > dst.len { ret TooLarge }
    var i = 0usize
    while i < text.len {
        dst[*at + i] = text[i]
        i += 1usize
    }
    *at += text.len
    ret ok
}

fn csp_directive(dst: []u8, at: *usize, name: str, value: str, nonce: str, strict_dynamic: bool) -> err {
    if value.len == 0usize { ret ok }
    if *at != 0usize { try csp_put(dst, at, "; ") }
    try csp_put(dst, at, name)
    try csp_put(dst, at, " ")
    try csp_put(dst, at, value)
    if nonce.len != 0usize {
        try csp_put(dst, at, " 'nonce-")
        try csp_put(dst, at, nonce)
        try csp_put(dst, at, "'")
    }
    if strict_dynamic { try csp_put(dst, at, " 'strict-dynamic'") }
    ret ok
}

// The `Content-Security-Policy` header value for a policy: each non-empty
// source list as `name value`, `; `-separated in the order default-src,
// script-src, style-src, img-src, connect-src, frame-ancestors; the nonce
// (from `csp_nonce`) is appended to script-src and style-src as
// `'nonce-...'`, and `'strict-dynamic'` to script-src.
fn csp_header(policy: *const CspPolicy, dst: []u8) -> (str, err) {
    var p = 0usize
    let default_error = csp_directive(dst, &p, "default-src", policy.default_src, "", false)
    if default_error != ok { ret ("", default_error) }
    let script_error = csp_directive(dst, &p, "script-src", policy.script_src, policy.nonce, policy.strict_dynamic)
    if script_error != ok { ret ("", script_error) }
    let style_error = csp_directive(dst, &p, "style-src", policy.style_src, policy.nonce, false)
    if style_error != ok { ret ("", style_error) }
    let img_error = csp_directive(dst, &p, "img-src", policy.img_src, "", false)
    if img_error != ok { ret ("", img_error) }
    let connect_error = csp_directive(dst, &p, "connect-src", policy.connect_src, "", false)
    if connect_error != ok { ret ("", connect_error) }
    let frame_error = csp_directive(dst, &p, "frame-ancestors", policy.frame_ancestors, "", false)
    if frame_error != ok { ret ("", frame_error) }
    ret (dst[..p], ok)
}
