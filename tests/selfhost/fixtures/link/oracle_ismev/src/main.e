// e.algo.stat.ismev against ismev. tests/oracle/ismev.json comes from
// `R_ORACLE_LIB=<dir> Rscript scripts/r_oracle/generate.R ismev`; the layout is at the top of scripts/r_oracle/groups/ismev.R.
// Heavy: 493 cases at about 9 min each (~75 h), well past the suite's 2 h cap. The suite builds it and
// a sharded run certifies the cases: `extra-oracle_ismev <first> <count>` from the repo root
// (oracle.slice, D7823/D7892/D7894).

use e.algo.stat.ismev as im
use e.io
use e.mem
use e.os
use e.str
use e.test.oracle as oracle

fn answer(a: *mem.Arena, c: *const oracle.Case) -> f64 {
    let x = c.args
    if str.eq(c.name, "h") {
        let id = usize(x[0usize])
        if id == 0usize { ret im.gevq(x[1usize], x[2usize], x[3usize], x[4usize]) }
        if id == 1usize { ret im.gevf(x[1usize], x[2usize], x[3usize], x[4usize]) }
        if id == 2usize { ret im.gev_dens(x[1usize], x[2usize], x[3usize], x[4usize]) }
        if id == 3usize { ret im.gpdq(x[1usize], x[2usize], x[3usize], x[4usize]) }
        if id == 4usize { ret im.gpdf(x[1usize], x[2usize], x[3usize], x[4usize]) }
        if id == 5usize { ret im.gpd_dens(x[1usize], x[2usize], x[3usize], x[4usize]) }
        if id == 6usize { ret im.gpdq2(x[1usize], x[2usize], x[3usize], x[4usize], x[5usize]) }
        if id == 7usize { ret im.gev_rl_gradient(x[1usize], x[2usize], x[3usize], usize(x[4usize])) }
        ret im.gpd_rl_gradient(x[1usize], x[2usize], x[3usize], x[4usize], usize(x[5usize]))
    }
    let kind = usize(x[0usize])
    let which = usize(x[1usize])
    let u = x[2usize]
    let n = usize(x[3usize])
    let (f, e) = im.fit(a, x[4usize..4usize + n], kind, u)
    if e != ok { os.exit(5) }
    if which == 99usize { ret f.nllh }
    if which >= 10usize { ret f.se[which - 10usize] }
    ret f.par[which]
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (golden, load_error) = oracle.load(a, "tests/oracle/ismev.json")
    if load_error != ok { os.exit(2) }
    if golden.cases.len == 0usize { os.exit(3) }
    let (first, last) = oracle.slice(args, golden.cases.len)
    var failures = 0usize
    var at = first
    while at < last {
        let start = mem.mark(a)
        let c = &golden.cases[at]
        let got = answer(a, c)
        if !oracle.agrees(got, c) {
            failures += 1usize
            if failures <= 12usize {
                let _ = io.print(oracle.describe(a, c, got))
                let _ = io.print("\n")
            }
        }
        mem.reset(a, start)
        at += 1usize
    }
    if failures > 0usize { os.exit(1) }
    ret ok
}
