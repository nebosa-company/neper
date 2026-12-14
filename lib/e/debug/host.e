// What e.debug.frames needs of a system, where nothing is written for it yet: no memory to read,
// no table, no context and no crash notice. host.windows.e and host.linux.e are the real ones.

fn read(address: usize, buffer: *u8, size: usize) -> bool { ret false }

fn table() -> usize { ret 0usize }

fn caller() -> (usize, usize, bool) { ret (0usize, 0usize, false) }

fn listen(notice: fn(usize, usize, u32)) -> bool { ret false }
