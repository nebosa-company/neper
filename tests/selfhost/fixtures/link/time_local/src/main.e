// `e.time.local` against the system's own answer: each pair of arguments is an instant in Unix
// seconds and `offset,daylight` (seconds east of UTC, 0 or 1) as the runner asked the system.
// A failed pair exits with its place in the list.
use e.io
use e.mem
use e.os
use e.str
use e.time
use e.time.local as host

fn main(a: *mem.Arena, args: []str) -> err {
    if args.len < 3usize || (args.len - 1usize) % 3usize != 0usize { os.exit(99i32) }
    var at = 1usize
    var code = 1i32
    while at < args.len {
        let (seconds, seconds_error) = str.parse_i64(args[at])
        let (expected, expected_error) = str.parse_i64(args[at + 1usize])
        let (daylight, daylight_error) = str.parse_i64(args[at + 2usize])
        if seconds_error != ok || expected_error != ok || daylight_error != ok { os.exit(98i32) }
        let before = mem.mark(a)
        // Half a second on, so a negative instant is floored and not cut toward zero.
        let (found, found_error) = host.offset_at(a, time.Timestamp { nanos: seconds * 1000000000i64 + 500000000i64 })
        if found_error != ok || i64(found.seconds) != expected || found.daylight != (daylight == 1i64) || mem.mark(a) != before {
            try io.print("time local differs at ")
            try io.print(args[at])
            try io.print("\n")
            os.exit(code)
        }
        at += 3usize
        code += 1i32
    }
    try io.print("time local ok\n")
    ret ok
}
