// The stub e.debug reads where no walker is written yet: no frames, no names, and no handler.
// frames.windows.e is the Windows one.

fn capture(dst: []usize) -> usize { ret 0usize }

fn resolve(address: usize) -> (str, str, u32) { ret ("", "", 0u32) }

fn install(handler: fn(u32, []const usize)) -> bool { ret false }
