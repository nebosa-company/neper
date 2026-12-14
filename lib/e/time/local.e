// `e.time.local`: the computer's offset from UTC at an instant, daylight saving included. This
// is the Linux and macOS side, which follows the C library: `TZ` (a zone name, a path or a
// POSIX rule), else `/etc/localtime`, else UTC. Windows is `local.windows.e`.

use e.fs
use e.mem
use e.os
use e.time
use e.tz

// East of UTC is positive. `seconds` is not always whole minutes before 1900 or so.
type Offset = struct { seconds: i32, daylight: bool }

fn read_zone(a: *mem.Arena, path: str, seconds: i64) -> (Offset, bool) {
    var none: Offset = zero
    let (data, read_error) = fs.read_file(a, path, 1048576usize)
    if read_error != ok { ret (none, false) }
    var (zone, parse_error) = tz.parse_tzif(a, "local", data)
    if parse_error != ok { ret (none, false) }
    let found = tz.offset_at_seconds(&zone, seconds)
    ret (Offset { seconds: found.seconds, daylight: found.daylight }, true)
}

fn zone_offset(a: *mem.Arena, setting: str, set: bool, seconds: i64) -> Offset {
    var none: Offset = zero
    if !set {
        let (found, good) = read_zone(a, "/etc/localtime", seconds)
        ret found
    }
    var name = setting
    if name.len > 0usize && name[0usize] == 58u8 { name = name[1usize..] }
    if name.len == 0usize { ret none }
    var path = name
    if name[0usize] != 47u8 {
        let root = "/usr/share/zoneinfo/"
        let (joined, joined_error) = mem.alloc[u8](a, root.len + name.len)
        if joined_error != ok { ret none }
        var at = 0usize
        while at < joined.len {
            if at < root.len { joined[at] = root[at] } else { joined[at] = name[at - root.len] }
            at += 1usize
        }
        path = joined
    }
    let (found, good) = read_zone(a, path, seconds)
    if good { ret found }
    let (rule, has_rule) = tz.parse_rule(name)
    if !has_rule { ret none }
    let ruled = tz.rule_offset(rule, seconds)
    ret Offset { seconds: ruled.seconds, daylight: ruled.daylight }
}

// The arena is only working room: it is as before on return.
// ponytail: reads the zone file on each call; keep a `tz.Zone` if a caller converts thousands.
fn offset_at(a: *mem.Arena, instant: time.Timestamp) -> (Offset, err) {
    var seconds = instant.nanos / 1000000000i64
    if instant.nanos % 1000000000i64 < 0i64 { seconds -= 1i64 }
    let checkpoint = mem.mark(a)
    let (setting, setting_error) = os.env(a, "TZ")
    let found = zone_offset(a, setting, setting_error == ok, seconds)
    mem.reset(a, checkpoint)
    ret (found, ok)
}
