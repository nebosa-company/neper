// `e.ui.animation`: the curves against their closed forms, and a value tween driven by a controller, read at its
// start, middle and end.
use e.mem
use e.os
use e.time
use e.ui.animation as anim

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn near(a: f32, b: f32) -> bool {
    let d = a - b
    ret d < 0.00001 && d > -0.00001
}

fn main(a: *mem.Arena, args: []str) -> err {
    var i = 0usize
    while i <= 10usize {
        let t = f32(i) / 10.0
        let u = 1.0 - t
        check(near(anim.ease(.Linear, t), t), 1)
        check(near(anim.ease(.EaseIn, t), t * t), 2)
        check(near(anim.ease(.EaseOut, t), 1.0 - u * u), 3)
        var both = 2.0 * t * t
        if t >= 0.5 { both = 1.0 - 2.0 * u * u }
        check(near(anim.ease(.EaseInOut, t), both), 4)
        // with its control points at thirds the Bezier's x is its parameter, so y has a closed form
        check(near(anim.bezier(0.33333334, 0.0, 0.6666667, 1.0, t), 3.0 * t * t - 2.0 * t * t * t), 5)
        check(near(anim.bezier(0.33333334, 0.33333334, 0.6666667, 0.6666667, t), t), 6)
        i += 1usize
    }
    let start = time.Instant { nanos: 1000000000i64 }
    let span = time.Duration { nanos: 200000000i64 }
    let c = anim.controller(start, span, .EaseOut)
    check(anim.value(&c, time.Instant { nanos: 900000000i64 }) == 0.0, 10)
    check(anim.value(&c, start) == 0.0 && !anim.finished(&c, start), 11)
    check(near(anim.value(&c, time.Instant { nanos: 1100000000i64 }), 0.75), 12)
    let end = time.Instant { nanos: 1200000000i64 }
    check(anim.value(&c, end) == 1.0 && anim.finished(&c, end), 13)
    check(anim.value(&c, time.Instant { nanos: 1300000000i64 }) == 1.0, 14)
    os.exit(0)
    ret ok
}
