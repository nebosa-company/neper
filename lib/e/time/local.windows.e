// `e.time.local` on Windows: the system's own time zone, with the daylight saving rules it had
// in the instant's year. The arena is unused; it is here so the call reads as on the others.

use e.mem
use e.time

// East of UTC is positive.
type Offset = struct { seconds: i32, daylight: bool }

error Failed

type SystemTime = struct { year: u16, month: u16, weekday: u16, day: u16, hour: u16, minute: u16, second: u16, milliseconds: u16 }

@import("kernel32.dll", "FileTimeToSystemTime")
extern fn raw_to_fields(file_time: *const u64, fields: *SystemTime) -> i32

@import("kernel32.dll", "SystemTimeToFileTime")
extern fn raw_to_file_time(fields: *const SystemTime, file_time: *u64) -> i32

@import("kernel32.dll", "SystemTimeToTzSpecificLocalTimeEx")
extern fn raw_to_local(zone: usize, utc: *const SystemTime, local: *SystemTime) -> i32

@import("kernel32.dll", "GetTimeZoneInformationForYear")
extern fn raw_year_zone(year: u16, zone: usize, information: *u8) -> i32

fn i32_at(bytes: []const u8, at: usize) -> i32 {
    let raw = i64(u32(bytes[at]) | (u32(bytes[at + 1usize]) << 8u32) | (u32(bytes[at + 2usize]) << 16u32) | (u32(bytes[at + 3usize]) << 24u32))
    if raw >= 2147483648i64 { ret i32(raw - 4294967296i64) }
    ret i32(raw)
}

fn offset_at(a: *mem.Arena, instant: time.Timestamp) -> (Offset, err) {
    var none: Offset = zero
    var seconds = instant.nanos / 1000000000i64
    if instant.nanos % 1000000000i64 < 0i64 { seconds -= 1i64 }
    // A FILETIME counts 100 ns from 1601, before which no Timestamp reaches.
    var utc_time = u64(seconds + 11644473600i64) * 10000000u64
    var utc: SystemTime = zero
    var local: SystemTime = zero
    var local_time: u64 = 0u64
    if raw_to_fields(&utc_time, &utc) == 0i32 || raw_to_local(0usize, &utc, &local) == 0i32 || raw_to_file_time(&local, &local_time) == 0i32 { ret (none, Failed) }
    let offset = i32((i64(local_time) - i64(utc_time)) / 10000000i64)
    // TIME_ZONE_INFORMATION: the bias (minutes, west positive) at 0, the standard one at 84.
    var information: [172]u8 = zero
    if raw_year_zone(local.year, 0usize, &information[0usize]) == 0i32 { ret (none, Failed) }
    let standard = 0i32 - (i32_at(information[0..], 0usize) + i32_at(information[0..], 84usize)) * 60i32
    ret (Offset { seconds: offset, daylight: offset != standard }, ok)
}
