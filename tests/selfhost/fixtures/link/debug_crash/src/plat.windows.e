// memmove of nothing answers its destination: a pointer to an address no page is at.
@import("msvcrt", "memmove")
extern fn pointer_to(destination: usize, source: usize, count: usize) -> *Cell

type Cell = struct { value: u32 }
