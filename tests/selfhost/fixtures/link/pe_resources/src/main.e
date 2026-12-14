// (T127) Exits with the DPI awareness Windows gave the process: 0 unaware, 2 per monitor. A
// manifest in the image's resources is what changes the answer.

use e.os

@import("user32", "GetThreadDpiAwarenessContext")
extern fn thread_context() -> usize

@import("user32", "GetAwarenessFromDpiAwarenessContext")
extern fn awareness(context: usize) -> i32

fn main() -> err {
    os.exit(awareness(thread_context()))
    ret ok
}
