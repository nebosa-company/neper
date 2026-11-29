// R gsl: modified Bessel K of real order, modified Bessel I of real order, Bessel J of integer order, the Lambert W branches W0 and W-1, and the Hurwitz and
// Riemann zeta functions for s > 1.
//
// Not here: Y, the scaled forms, Airy, elliptic integrals, hypergeometric and Legendre functions, the other families and the error estimates.

use e.math
use e.math.special as sp
use e.math.nmath as nmg
use e.math.nmath_beta as nbt
use e.math.dist as dist
use e.math.quadpack as qp
use e.mem

fn pi() -> f64 { ret 3.141592653589793238462643383279f64 }

// I_nu(x), x >= 0, nu >= 0: the power series, every term positive
fn bessel_inu(nu: f64, x: f64) -> f64 {
    if x == 0.0f64 {
        if nu == 0.0f64 { ret 1.0f64 }
        ret 0.0f64
    }
    let hx = x / 2.0f64
    var t = math.exp[f64](nu * math.log[f64](hx) - sp.lgamma(nu + 1.0f64))
    var s = t
    var k = 0usize
    while k < 2000usize {
        t = t * hx * hx / (f64(k + 1usize) * (f64(k + 1usize) + nu))
        s += t
        if t < s * 1.0e-17f64 { break }
        k += 1usize
    }
    ret s
}

// I_{-a}(x), a > 0 and not an integer, the same power series summed upward from k0 = ceil(a), where every gamma argument is positive, and then
// downward to k = 0, so no sign-carrying gamma is needed
fn bessel_inu_neg(a: f64, x: f64) -> f64 {
    let hx = 0.5f64 * x
    let k0 = usize(math.floor[f64](a) + 1.0f64)
    let t0 = math.exp[f64]((2.0f64 * f64(k0) - a) * math.log[f64](hx) - sp.lgamma(f64(k0) + 1.0f64) - sp.lgamma(f64(k0) + 1.0f64 - a))
    var s = t0
    var t = t0
    var k = k0
    while k < 3000usize {
        k += 1usize
        t = t * hx * hx / (f64(k) * (f64(k) - a))
        s += t
        if t < s * 1.0e-17f64 { break }
    }
    t = t0
    k = k0
    while k > 0usize {
        t = t * f64(k) * (f64(k) - a) / (hx * hx)
        s += t
        k -= 1usize
    }
    ret s
}

// K_n(x) for an integer n >= 0 and x > 0: the three closed-form sums of DLMF 10.31.2, with psi(m) = -gamma + H_{m-1}
fn bessel_kn_series(n: usize, x: f64) -> f64 {
    let hx = 0.5f64 * x
    let xx = hx * hx
    let gam = 0.577215664901532860606512090082f64
    var f = 1.0f64
    var j = 1usize
    while j < n {
        f = f * f64(j)
        j += 1usize
    }
    var first = 0.0f64
    if n > 0usize {
        first = f
        var term = f
        var k1 = 0usize
        while k1 + 1usize < n {
            term = term * (0.0f64 - xx) / (f64(k1 + 1usize) * f64(n - k1 - 1usize))
            first += term
            k1 += 1usize
        }
    }
    var v = 0.5f64 * math.pow[f64](hx, 0.0f64 - f64(n)) * first
    let inu = bessel_inu(f64(n), x)
    if n % 2usize == 0usize { v += 0.0f64 - math.log[f64](hx) * inu } else { v += math.log[f64](hx) * inu }
    var nfac = f
    if n > 0usize { nfac = nfac * f64(n) }
    var t = 1.0f64 / nfac
    var hk = 0.0f64
    var hnk = 0.0f64
    var r = 1usize
    while r <= n {
        hnk += 1.0f64 / f64(r)
        r += 1usize
    }
    var acc = (hk + hnk - 2.0f64 * gam) * t
    var k = 0usize
    while k < 500usize {
        k += 1usize
        t = t * xx / (f64(k) * (f64(n) + f64(k)))
        hk += 1.0f64 / f64(k)
        hnk += 1.0f64 / (f64(n) + f64(k))
        let add = (hk + hnk - 2.0f64 * gam) * t
        acc += add
        if math.abs[f64](add) < math.abs[f64](acc) * 1.0e-18f64 { break }
    }
    if n % 2usize == 0usize { v += 0.5f64 * math.pow[f64](hx, f64(n)) * acc } else { v -= 0.5f64 * math.pow[f64](hx, f64(n)) * acc }
    ret v
}

// K_nu(x), x > 0: for x < 2 the series K_nu = pi/2 (I_{-nu} - I_nu) / sin(nu pi), or its integer limit (bessel_kn_series); otherwise the trapezoid rule
// (step 0.1, whose error falls like exp(-pi^2 / h)) on integral_0^inf exp(-x cosh t) cosh(nu t) dt, whose terms fall off doubly exponentially.
// An order within 1e-4 of an integer keeps the trapezoid, because the reflection formula cancels there (1e-4 costs about four digits);
// and so does an (order, x) whose series' first term would underflow ((2 ceil(a) - a) |ln(x/2)| >= 700), where the trapezoid is no worse.
fn bessel_knu(nu: f64, x: f64) -> f64 {
    var a = nu
    if a < 0.0f64 { a = 0.0f64 - a }
    if x < 2.0f64 && a <= 170.0f64 {
        let nf = math.floor[f64](a + 0.5f64)
        if a == nf { ret bessel_kn_series(usize(nf), x) }
        if math.abs[f64](a - nf) >= 1.0e-4f64 && (a + 2.0f64) * math.abs[f64](math.log[f64](0.5f64 * x)) < 700.0f64 {
            ret 0.5f64 * pi() * (bessel_inu_neg(a, x) - bessel_inu(a, x)) / math.sin[f64](pi() * a)
        }
    }
    let h = 0.1f64
    var s = 0.5f64 * math.exp[f64](0.0f64 - x)
    var k = 1usize
    while k < 4000usize {
        let t = h * f64(k)
        let e = x * (math.exp[f64](t) + math.exp[f64](0.0f64 - t)) / 2.0f64
        if e > 745.0f64 { break }
        s += math.exp[f64](0.0f64 - e) * (math.exp[f64](nu * t) + math.exp[f64](0.0f64 - nu * t)) / 2.0f64
        k += 1usize
    }
    ret s * h
}

// J_n(x) for integer n: the mean of cos(n theta - x sin theta) over a full period, exact to rounding once the rule has more points than the integrand's frequency
fn bessel_jn(n: i64, x: f64) -> f64 {
    var nn = f64(n)
    if nn < 0.0f64 { nn = 0.0f64 - nn }
    let pts = usize(2.0f64 * (math.abs[f64](x) + nn) + 64.0f64)
    var s = 0.0f64
    var j = 0usize
    while j < pts {
        let th = 2.0f64 * pi() * f64(j) / f64(pts)
        s += math.cos[f64](f64(n) * th - x * math.sin[f64](th))
        j += 1usize
    }
    ret s / f64(pts)
}

// Lambert W on branch 0 (x >= -1/e) or -1 (-1/e <= x < 0) by Halley's iteration
fn lambert_w(x: f64, branch: i64) -> f64 {
    var w = 0.0f64
    if branch == 0i64 {
        if x < 1.0f64 { w = x / (1.0f64 + x) } else { w = math.log[f64](x) - math.log[f64](math.log[f64](x) + 1.0f64) }
        if x < 0.0f64 { w = x }
    } else {
        let l1 = math.log[f64](0.0f64 - x)
        w = l1 - math.log[f64](0.0f64 - l1)
    }
    var i = 0usize
    while i < 100usize {
        let ew = math.exp[f64](w)
        let f = w * ew - x
        let d = ew * (w + 1.0f64) - (w + 2.0f64) * f / (2.0f64 * w + 2.0f64)
        let nw = w - f / d
        if math.abs[f64](nw - w) <= 1.0e-16f64 * math.abs[f64](nw) {
            w = nw
            break
        }
        w = nw
        i += 1usize
    }
    ret w
}

// the Hurwitz zeta function sum_{k >= 0} (q + k)^-s for s > 1, q > 0: 25 explicit terms and the Euler-Maclaurin tail
fn hzeta(s: f64, q: f64) -> f64 {
    let n = 25usize
    var sum = 0.0f64
    var k = 0usize
    while k < n {
        sum += math.pow[f64](q + f64(k), 0.0f64 - s)
        k += 1usize
    }
    let a = q + f64(n)
    sum += math.pow[f64](a, 1.0f64 - s) / (s - 1.0f64) + 0.5f64 * math.pow[f64](a, 0.0f64 - s)
    // B_2j / (2j)! for j = 1 .. 8
    let c0 = 1.0f64 / 12.0f64
    let c1 = 0.0f64 - 1.0f64 / 720.0f64
    let c2 = 1.0f64 / 30240.0f64
    let c3 = 0.0f64 - 1.0f64 / 1209600.0f64
    let c4 = 1.0f64 / 47900160.0f64
    let c5 = 0.0f64 - 691.0f64 / 1307674368000.0f64
    let c6 = 1.0f64 / 74724249600.0f64
    let c7 = 0.0f64 - 3617.0f64 / 10670622842880000.0f64
    var pochv = s
    var pw = math.pow[f64](a, 0.0f64 - s - 1.0f64)
    sum += c0 * pochv * pw
    pochv = pochv * (s + 1.0f64) * (s + 2.0f64)
    pw = pw / (a * a)
    sum += c1 * pochv * pw
    pochv = pochv * (s + 3.0f64) * (s + 4.0f64)
    pw = pw / (a * a)
    sum += c2 * pochv * pw
    pochv = pochv * (s + 5.0f64) * (s + 6.0f64)
    pw = pw / (a * a)
    sum += c3 * pochv * pw
    pochv = pochv * (s + 7.0f64) * (s + 8.0f64)
    pw = pw / (a * a)
    sum += c4 * pochv * pw
    pochv = pochv * (s + 9.0f64) * (s + 10.0f64)
    pw = pw / (a * a)
    sum += c5 * pochv * pw
    pochv = pochv * (s + 11.0f64) * (s + 12.0f64)
    pw = pw / (a * a)
    sum += c6 * pochv * pw
    pochv = pochv * (s + 13.0f64) * (s + 14.0f64)
    pw = pw / (a * a)
    sum += c7 * pochv * pw
    ret sum
}

fn euler_gamma() -> f64 { ret 0.577215664901532860606512090082f64 }

// E_1(x), x > 0: the power series up to x = 1, the Lentz continued fraction beyond
fn expint_e1(x: f64) -> f64 {
    if x <= 1.0f64 {
        var s = 0.0f64
        var t = 1.0f64
        var k = 1usize
        while k < 200usize {
            t = t * (0.0f64 - x) / f64(k)
            let term = t / f64(k)
            s += term
            if math.abs[f64](term) < 1.0e-18f64 { break }
            k += 1usize
        }
        ret 0.0f64 - euler_gamma() - math.log[f64](x) - s
    }
    var b = x + 1.0f64
    var c = 1.0e300f64
    var d = 1.0f64 / b
    var h = d
    var i = 1usize
    while i < 500usize {
        let an = 0.0f64 - f64(i) * f64(i)
        b += 2.0f64
        d = 1.0f64 / (an * d + b)
        c = b + an / c
        let del = c * d
        h = h * del
        if math.abs[f64](del - 1.0f64) < 1.0e-16f64 { break }
        i += 1usize
    }
    ret h * math.exp[f64](0.0f64 - x)
}

// Ei(x): the series for x > 0, minus E_1(-x) for x < 0
fn expint_ei(x: f64) -> f64 {
    if x < 0.0f64 { ret 0.0f64 - expint_e1(0.0f64 - x) }
    var s = 0.0f64
    var t = 1.0f64
    var k = 1usize
    while k < 500usize {
        t = t * x / f64(k)
        let term = t / f64(k)
        s += term
        if term < s * 1.0e-17f64 { break }
        k += 1usize
    }
    ret euler_gamma() + math.log[f64](x) + s
}

// Dawson's integral F(x) = exp(-x^2) integral_0^x exp(t^2) dt by Rybicki's sum over odd multiples of h = 0.2, whose error is below e^-240
fn dawson(x: f64) -> f64 {
    let h = 0.2f64
    let n0 = 2.0f64 * math.floor[f64](0.5f64 * x / h + 0.5f64)
    var s = 0.0f64
    var m = -61i64
    while m <= 61i64 {
        let n = n0 + f64(m)
        let z = x - n * h
        s += math.exp[f64](0.0f64 - z * z) / n
        m += 2i64
    }
    ret s / 1.7724538509055160273f64
}

// the Clausen function Cl_2(x) for 0 < x <= 1.5 by its Bernoulli-number series
fn clausen(x: f64) -> f64 {
    var s = x - x * math.log[f64](x)
    var pw = x
    var fact = 1.0f64
    var k = 1usize
    while k <= 10usize {
        pw = pw * x * x
        fact = fact * f64(2usize * k) * f64(2usize * k + 1usize)
        s += bern(k) * pw / (f64(2usize * k) * fact)
        k += 1usize
    }
    ret s
}

// |B_2k| for k = 1 .. 10
fn bern(k: usize) -> f64 {
    if k == 1usize { ret 1.0f64 / 6.0f64 }
    if k == 2usize { ret 1.0f64 / 30.0f64 }
    if k == 3usize { ret 1.0f64 / 42.0f64 }
    if k == 4usize { ret 1.0f64 / 30.0f64 }
    if k == 5usize { ret 5.0f64 / 66.0f64 }
    if k == 6usize { ret 691.0f64 / 2730.0f64 }
    if k == 7usize { ret 7.0f64 / 6.0f64 }
    if k == 8usize { ret 3617.0f64 / 510.0f64 }
    if k == 9usize { ret 43867.0f64 / 798.0f64 }
    ret 174611.0f64 / 330.0f64
}

// J_nu(x), x > 0, by the alternating power series (fine to x of about 15)
fn bessel_jnu(nu: f64, x: f64) -> f64 {
    let hx = x / 2.0f64
    var t = math.exp[f64](nu * math.log[f64](hx) - sp.lgamma(nu + 1.0f64))
    var s = t
    var k = 0usize
    while k < 200usize {
        t = 0.0f64 - t * hx * hx / (f64(k + 1usize) * (f64(k + 1usize) + nu))
        s += t
        if math.abs[f64](t) < 1.0e-18f64 * math.abs[f64](s) { break }
        k += 1usize
    }
    ret s
}

// the Airy functions: Ai through K_{1/3} and Bi through I_{+-1/3} for x > 0, and both through J_{+-1/3} for x < 0
fn airy_ai(x: f64) -> f64 {
    if x > 0.0f64 {
        let z = 2.0f64 / 3.0f64 * math.pow[f64](x, 1.5f64)
        ret math.sqrt[f64](x / 3.0f64) / pi() * bessel_knu(1.0f64 / 3.0f64, z)
    }
    let a = 0.0f64 - x
    let z = 2.0f64 / 3.0f64 * math.pow[f64](a, 1.5f64)
    ret math.sqrt[f64](a) / 3.0f64 * (bessel_jnu(1.0f64 / 3.0f64, z) + bessel_jnu(0.0f64 - 1.0f64 / 3.0f64, z))
}

fn airy_bi(x: f64) -> f64 {
    if x > 0.0f64 {
        let z = 2.0f64 / 3.0f64 * math.pow[f64](x, 1.5f64)
        ret math.sqrt[f64](x / 3.0f64) * (bessel_inu(0.0f64 - 1.0f64 / 3.0f64, z) + bessel_inu(1.0f64 / 3.0f64, z))
    }
    let a = 0.0f64 - x
    let z = 2.0f64 / 3.0f64 * math.pow[f64](a, 1.5f64)
    ret math.sqrt[f64](a / 3.0f64) * (bessel_jnu(0.0f64 - 1.0f64 / 3.0f64, z) - bessel_jnu(1.0f64 / 3.0f64, z))
}

// Carlson's R_F(x, y, z) by duplication and the fifth-order series
fn ellint_rf(x: f64, y: f64, z: f64) -> f64 {
    var xt = x
    var yt = y
    var zt = z
    var ave = 0.0f64
    var dx = 0.0f64
    var dy = 0.0f64
    var dz = 0.0f64
    var i = 0usize
    while i < 200usize {
        let sx = math.sqrt[f64](xt)
        let sy = math.sqrt[f64](yt)
        let sz = math.sqrt[f64](zt)
        let al = sx * (sy + sz) + sy * sz
        xt = 0.25f64 * (xt + al)
        yt = 0.25f64 * (yt + al)
        zt = 0.25f64 * (zt + al)
        ave = (xt + yt + zt) / 3.0f64
        dx = (ave - xt) / ave
        dy = (ave - yt) / ave
        dz = (ave - zt) / ave
        var m = math.abs[f64](dx)
        if math.abs[f64](dy) > m { m = math.abs[f64](dy) }
        if math.abs[f64](dz) > m { m = math.abs[f64](dz) }
        if m < 0.0025f64 { break }
        i += 1usize
    }
    let e2 = dx * dy - dz * dz
    let e3 = dx * dy * dz
    ret (1.0f64 + (e2 / 24.0f64 - 0.1f64 - 3.0f64 * e3 / 44.0f64) * e2 + e3 / 14.0f64) / math.sqrt[f64](ave)
}

// Carlson's R_D(x, y, z)
fn ellint_rd(x: f64, y: f64, z: f64) -> f64 {
    var xt = x
    var yt = y
    var zt = z
    var sum = 0.0f64
    var fac = 1.0f64
    var ave = 0.0f64
    var dx = 0.0f64
    var dy = 0.0f64
    var dz = 0.0f64
    var i = 0usize
    while i < 200usize {
        let sx = math.sqrt[f64](xt)
        let sy = math.sqrt[f64](yt)
        let sz = math.sqrt[f64](zt)
        let al = sx * (sy + sz) + sy * sz
        sum += fac / (sz * (zt + al))
        fac = 0.25f64 * fac
        xt = 0.25f64 * (xt + al)
        yt = 0.25f64 * (yt + al)
        zt = 0.25f64 * (zt + al)
        ave = 0.2f64 * (xt + yt + 3.0f64 * zt)
        dx = (ave - xt) / ave
        dy = (ave - yt) / ave
        dz = (ave - zt) / ave
        var m = math.abs[f64](dx)
        if math.abs[f64](dy) > m { m = math.abs[f64](dy) }
        if math.abs[f64](dz) > m { m = math.abs[f64](dz) }
        if m < 0.0015f64 { break }
        i += 1usize
    }
    let c1 = 3.0f64 / 14.0f64
    let c2 = 1.0f64 / 6.0f64
    let c3 = 9.0f64 / 22.0f64
    let c4 = 3.0f64 / 26.0f64
    let c5 = 0.25f64 * c3
    let c6 = 1.5f64 * c4
    let ea = dx * dy
    let eb = dz * dz
    let ec = ea - eb
    let ed = ea - 6.0f64 * eb
    let ee = ed + ec + ec
    ret 3.0f64 * sum + fac * (1.0f64 + ed * (0.0f64 - c1 + c5 * ed - c6 * dz * ee) + dz * (c2 * ee + dz * (0.0f64 - c3 * ec + dz * c4 * ea))) / (ave * math.sqrt[f64](ave))
}

// the Legendre forms with modulus k: F(phi, k), E(phi, k), and the complete K(k) and E(k)
fn ellint_f(phi: f64, k: f64) -> f64 {
    let s = math.sin[f64](phi)
    let c = math.cos[f64](phi)
    ret s * ellint_rf(c * c, 1.0f64 - k * k * s * s, 1.0f64)
}

fn ellint_e(phi: f64, k: f64) -> f64 {
    let s = math.sin[f64](phi)
    let c = math.cos[f64](phi)
    let q = 1.0f64 - k * k * s * s
    ret s * ellint_rf(c * c, q, 1.0f64) - k * k * s * s * s * ellint_rd(c * c, q, 1.0f64) / 3.0f64
}

fn ellint_kcomp(k: f64) -> f64 { ret ellint_rf(0.0f64, 1.0f64 - k * k, 1.0f64) }

fn ellint_ecomp(k: f64) -> f64 {
    let q = 1.0f64 - k * k
    ret ellint_rf(0.0f64, q, 1.0f64) - k * k * ellint_rd(0.0f64, q, 1.0f64) / 3.0f64
}

// 0F1(; b; x), 1F1(a; b; x) and 2F1(a, b; c; x) (|x| < 1) by their power series
fn hyperg_0f1(b: f64, x: f64) -> f64 {
    var t = 1.0f64
    var s = 1.0f64
    var k = 0usize
    while k < 500usize {
        t = t * x / ((b + f64(k)) * f64(k + 1usize))
        s += t
        if math.abs[f64](t) < 1.0e-18f64 * math.abs[f64](s) { break }
        k += 1usize
    }
    ret s
}

fn hyperg_1f1(a: f64, b: f64, x: f64) -> f64 {
    var t = 1.0f64
    var s = 1.0f64
    var k = 0usize
    while k < 1000usize {
        t = t * (a + f64(k)) * x / ((b + f64(k)) * f64(k + 1usize))
        s += t
        if math.abs[f64](t) < 1.0e-18f64 * math.abs[f64](s) { break }
        k += 1usize
    }
    ret s
}

fn hyperg_2f1(a: f64, b: f64, c: f64, x: f64) -> f64 {
    var t = 1.0f64
    var s = 1.0f64
    var k = 0usize
    while k < 3000usize {
        t = t * (a + f64(k)) * (b + f64(k)) * x / ((c + f64(k)) * f64(k + 1usize))
        s += t
        if math.abs[f64](t) < 1.0e-18f64 * math.abs[f64](s) { break }
        k += 1usize
    }
    ret s
}

// P_l(x) and the associated P_l^m(x) with the Condon-Shortley phase, by the upward recurrence
fn legendre_plm(l: usize, m: usize, x: f64) -> f64 {
    var pmm = 1.0f64
    if m > 0usize {
        let somx2 = math.sqrt[f64]((1.0f64 - x) * (1.0f64 + x))
        var fact = 1.0f64
        var i = 1usize
        while i <= m {
            pmm = 0.0f64 - pmm * fact * somx2
            fact += 2.0f64
            i += 1usize
        }
    }
    if l == m { ret pmm }
    var pm1 = x * f64(2usize * m + 1usize) * pmm
    if l == m + 1usize { ret pm1 }
    var ll = m + 2usize
    var pll = 0.0f64
    while ll <= l {
        pll = (x * f64(2usize * ll - 1usize) * pm1 - f64(ll + m - 1usize) * pmm) / f64(ll - m)
        pmm = pm1
        pm1 = pll
        ll += 1usize
    }
    ret pll
}

fn legendre_pl(l: usize, x: f64) -> f64 { ret legendre_plm(l, 0usize, x) }

// the Fermi-Dirac integral of order 0, ln(1 + e^x)
fn fermi_dirac_0(x: f64) -> f64 {
    if x > 35.0f64 { ret x + math.exp[f64](0.0f64 - x) }
    ret math.log[f64](1.0f64 + math.exp[f64](x))
}

// Li_2(x) for real x <= 1: the series on [0, 1/2], Landen's transformation for x < 0, the reflection formula above 1/2
fn dilog(x: f64) -> f64 {
    if x == 1.0f64 { ret pi() * pi() / 6.0f64 }
    if x < 0.0f64 {
        let l = math.log[f64](1.0f64 - x)
        ret 0.0f64 - dilog(x / (x - 1.0f64)) - 0.5f64 * l * l
    }
    if x > 0.5f64 { ret pi() * pi() / 6.0f64 - math.log[f64](x) * math.log[f64](1.0f64 - x) - dilog(1.0f64 - x) }
    var t = 1.0f64
    var s = 0.0f64
    var k = 1usize
    while k < 200usize {
        t = t * x
        let term = t / (f64(k) * f64(k))
        s += term
        if term < 1.0e-18f64 { break }
        k += 1usize
    }
    ret s
}

// the digamma function for x > 0: upward recurrence to x >= 12, then the asymptotic series
fn psi(x0: f64) -> f64 {
    var x = x0
    var s = 0.0f64
    while x < 12.0f64 {
        s -= 1.0f64 / x
        x += 1.0f64
    }
    let i2 = 1.0f64 / (x * x)
    let ser = i2 * (1.0f64 / 12.0f64 - i2 * (1.0f64 / 120.0f64 - i2 * (1.0f64 / 252.0f64 - i2 * (1.0f64 / 240.0f64 - i2 * (1.0f64 / 132.0f64 - i2 * 691.0f64 / 32760.0f64)))))
    ret s + math.log[f64](x) - 0.5f64 / x - ser
}

// ---- Debye, transport, Fermi-Dirac and synchrotron functions by adaptive quadrature (e.math.quadpack, tolerance 1e-13), for x > 0 (the Debye and transport
// functions) and any real x (Fermi-Dirac)
type Qd = struct { kind: usize, n: f64, x: f64 }

fn qd_fn(c: *Qd, t: f64) -> f64 {
    if c.kind == 0usize {
        // Debye: t^n / (e^t - 1)
        if t == 0.0f64 {
            if c.n == 1.0f64 { ret 1.0f64 }
            ret 0.0f64
        }
        ret math.pow[f64](t, c.n) / dist.expm1(t)
    }
    if c.kind == 1usize {
        // transport: t^n e^t / (e^t - 1)^2
        if t == 0.0f64 {
            if c.n == 2.0f64 { ret 1.0f64 }
            ret 0.0f64
        }
        let em = dist.expm1(t)
        ret math.pow[f64](t, c.n) * math.exp[f64](t) / (em * em)
    }
    if c.kind == 2usize {
        // Fermi-Dirac of order n > -1: t^n / (e^(t - x) + 1)
        if t == 0.0f64 && c.n < 0.0f64 { ret 0.0f64 }
        ret math.pow[f64](t, c.n) / (math.exp[f64](t - c.x) + 1.0f64)
    }
    if c.kind == 3usize {
        // Fermi-Dirac of order -1/2 after t = u^2: 2 / (e^(u^2 - x) + 1)
        ret 2.0f64 / (math.exp[f64](t * t - c.x) + 1.0f64)
    }
    // synchrotron_1: K(5/3, t)
    ret bessel_knu(5.0f64 / 3.0f64, t)
}

fn qd_finite(a: *mem.Arena, kind: usize, n: f64, x: f64, hi: f64) -> f64 {
    var c: Qd = zero
    c.kind = kind
    c.n = n
    c.x = x
    let (r, e) = qp.qags[Qd](a, &c, qd_fn, 0.0f64, hi, 0.0f64, 0.0000000000001f64, 200usize)
    if e != ok { ret 0.0f64 / 0.0f64 }
    ret r.result
}

fn qd_infinite(a: *mem.Arena, kind: usize, n: f64, x: f64, lo: f64) -> f64 {
    var c: Qd = zero
    c.kind = kind
    c.n = n
    c.x = x
    let (r, e) = qp.qagi[Qd](a, &c, qd_fn, lo, 1i64, 0.0f64, 0.0000000000001f64, 200usize)
    if e != ok { ret 0.0f64 / 0.0f64 }
    ret r.result
}

fn debye(a: *mem.Arena, n: usize, x: f64) -> f64 { ret f64(n) / math.pow[f64](x, f64(n)) * qd_finite(a, 0usize, f64(n), 0.0f64, x) }

fn transport(a: *mem.Arena, n: usize, x: f64) -> f64 { ret qd_finite(a, 1usize, f64(n), 0.0f64, x) }

// fermi_dirac_j(x) = F_j(x) = 1 / Gamma(j + 1) integral_0^Inf t^j / (e^(t - x) + 1) dt, for the orders gsl exposes (-1, -1/2, 1/2, 1, 3/2, 2)
fn fermi_dirac(a: *mem.Arena, j: f64, x: f64) -> f64 {
    if j == 0.0f64 - 1.0f64 { ret math.exp[f64](x) / (1.0f64 + math.exp[f64](x)) }
    if j == 0.0f64 - 0.5f64 { ret qd_infinite(a, 3usize, 0.0f64, x, 0.0f64) / math.exp[f64](sp.lgamma(0.5f64)) }
    ret qd_infinite(a, 2usize, j, x, 0.0f64) / math.exp[f64](sp.lgamma(j + 1.0f64))
}

fn synchrotron_1(a: *mem.Arena, x: f64) -> f64 { ret x * qd_infinite(a, 4usize, 0.0f64, 0.0f64, x) }

fn synchrotron_2(x: f64) -> f64 { ret x * bessel_knu(2.0f64 / 3.0f64, x) }

// ---- gamma-family helpers of gsl: the incomplete gamma functions (gamma_inc the unnormalised upper one), the regularised incomplete beta, the Pochhammer symbol and
// its log and relative forms, the error functions, sinc, the factorial families, lnbeta and the hyperbolic logs
fn gamma_inc_q(a: f64, x: f64) -> f64 { ret nmg.pgamma(x, a, 1.0f64, false, false) }

fn gamma_inc_p(a: f64, x: f64) -> f64 { ret nmg.pgamma(x, a, 1.0f64, true, false) }

fn gamma_inc(a: f64, x: f64) -> f64 { ret math.exp[f64](sp.lgamma(a)) * nmg.pgamma(x, a, 1.0f64, false, false) }

fn beta_inc(a: f64, b: f64, x: f64) -> f64 { ret nbt.pbeta(x, a, b, true, false) }

fn poch(a: f64, x: f64) -> f64 { ret math.exp[f64](sp.lgamma(a + x) - sp.lgamma(a)) }

fn lnpoch(a: f64, x: f64) -> f64 { ret sp.lgamma(a + x) - sp.lgamma(a) }

// pochrel(a, x) = ((a)_x - 1) / x
fn pochrel(a: f64, x: f64) -> f64 { ret (poch(a, x) - 1.0f64) / x }

fn erf(x: f64) -> f64 { ret 2.0f64 * dist.pnorm(x * math.sqrt[f64](2.0f64), 0.0f64, 1.0f64, true, false) - 1.0f64 }

fn erfc(x: f64) -> f64 { ret 2.0f64 * dist.pnorm(0.0f64 - x * math.sqrt[f64](2.0f64), 0.0f64, 1.0f64, true, false) }

fn log_erfc(x: f64) -> f64 { ret math.log[f64](2.0f64) + dist.pnorm(0.0f64 - x * math.sqrt[f64](2.0f64), 0.0f64, 1.0f64, true, true) }

fn sinc(x: f64) -> f64 {
    if x == 0.0f64 { ret 1.0f64 }
    ret math.sin[f64](3.141592653589793238462643383279f64 * x) / (3.141592653589793238462643383279f64 * x)
}

fn lnchoose(n: f64, m: f64) -> f64 { ret sp.lgamma(n + 1.0f64) - sp.lgamma(m + 1.0f64) - sp.lgamma(n - m + 1.0f64) }

// gsl_sf_choose; the R package's lnchoose wrapper returns this value (the binomial coefficient), not its log
fn choose_(n: f64, m: f64) -> f64 { ret math.floor[f64](math.exp[f64](lnchoose(n, m)) + 0.5f64) }

fn lnbeta(a: f64, b: f64) -> f64 { ret sp.lgamma(a) + sp.lgamma(b) - sp.lgamma(a + b) }

fn lnfact(n: f64) -> f64 { ret sp.lgamma(n + 1.0f64) }

// doublefact(n) = n!! and lndoublefact(n): n (n - 2) (n - 4) ... down to 1 or 2
fn lndoublefact(n: usize) -> f64 {
    var s = 0.0f64
    var k = n
    while k > 1usize {
        s += math.log[f64](f64(k))
        k -= 2usize
    }
    ret s
}

fn doublefact(n: usize) -> f64 { ret math.exp[f64](lndoublefact(n)) }

fn lnsinh(x: f64) -> f64 { ret x + math.log[f64](1.0f64 - math.exp[f64](0.0f64 - 2.0f64 * x)) - math.log[f64](2.0f64) }

fn lncosh(x: f64) -> f64 { ret x + math.log[f64](1.0f64 + math.exp[f64](0.0f64 - 2.0f64 * x)) - math.log[f64](2.0f64) }

fn taylorcoeff(n: usize, x: f64) -> f64 { ret math.exp[f64](f64(n) * math.log[f64](x) - sp.lgamma(f64(n) + 1.0f64)) }

// ---- the polygamma functions through the Hurwitz zeta function, and a few gamma-related helpers (positive arguments)
fn psi_n(n: usize, x: f64) -> f64 {
    var sgn = 1.0f64
    if n % 2usize == 0usize { sgn = 0.0f64 - 1.0f64 }
    ret sgn * math.exp[f64](sp.lgamma(f64(n) + 1.0f64)) * hzeta(f64(n) + 1.0f64, x)
}

fn psi_1(x: f64) -> f64 { ret hzeta(2.0f64, x) }

fn gammainv(x: f64) -> f64 { ret math.exp[f64](0.0f64 - sp.lgamma(x)) }

fn gammastar(x: f64) -> f64 { ret math.exp[f64](sp.lgamma(x) - (x - 0.5f64) * math.log[f64](x) + x - 0.5f64 * math.log[f64](2.0f64 * 3.141592653589793238462643383279f64)) }

fn hypot(x: f64, y: f64) -> f64 { ret math.sqrt[f64](x * x + y * y) }

// ---- trigonometric and hyperbolic integrals, generalised exponential integrals, the Dirichlet eta function, orthogonal polynomials, Legendre Q, small logs, Carlson's
// RC and the Jacobian elliptic functions; the integrals by adaptive quadrature at tolerance 1e-13
type Ig = struct { kind: usize, n: f64, x: f64 }

fn ig_fn(c: *Ig, t: f64) -> f64 {
    if c.kind == 0usize {
        if t == 0.0f64 { ret 1.0f64 }
        ret math.sin[f64](t) / t
    }
    if c.kind == 1usize {
        if t == 0.0f64 { ret 0.0f64 }
        ret (math.cos[f64](t) - 1.0f64) / t
    }
    if c.kind == 2usize {
        if t == 0.0f64 { ret 1.0f64 }
        ret (math.exp[f64](t) - math.exp[f64](0.0f64 - t)) / (2.0f64 * t)
    }
    if c.kind == 3usize {
        if t == 0.0f64 { ret 0.0f64 }
        ret (math.exp[f64](t) + math.exp[f64](0.0f64 - t) - 2.0f64) / (2.0f64 * t)
    }
    if c.kind == 4usize {
        if t == 0.0f64 { ret 1.0f64 }
        ret math.atan[f64](t) / t
    }
    if c.kind == 5usize { ret math.exp[f64](0.0f64 - t * t * t) }
    ret math.exp[f64](0.0f64 - c.x * t - c.n * math.log[f64](t))
}

fn ig_finite(a: *mem.Arena, kind: usize, hi: f64) -> f64 {
    var c: Ig = zero
    c.kind = kind
    let (r, e) = qp.qags[Ig](a, &c, ig_fn, 0.0f64, hi, 0.0f64, 0.0000000000001f64, 200usize)
    if e != ok { ret 0.0f64 / 0.0f64 }
    ret r.result
}

fn si(a: *mem.Arena, x: f64) -> f64 { ret ig_finite(a, 0usize, x) }

fn ci(a: *mem.Arena, x: f64) -> f64 { ret euler_gamma() + math.log[f64](x) + ig_finite(a, 1usize, x) }

fn shi(a: *mem.Arena, x: f64) -> f64 { ret ig_finite(a, 2usize, x) }

fn chi(a: *mem.Arena, x: f64) -> f64 { ret euler_gamma() + math.log[f64](x) + ig_finite(a, 3usize, x) }

fn atanint(a: *mem.Arena, x: f64) -> f64 { ret ig_finite(a, 4usize, x) }

fn expint_3(a: *mem.Arena, x: f64) -> f64 { ret ig_finite(a, 5usize, x) }

fn expint_en(a: *mem.Arena, n: usize, x: f64) -> f64 {
    var c: Ig = zero
    c.kind = 6usize
    c.n = f64(n)
    c.x = x
    let (r, e) = qp.qagi[Ig](a, &c, ig_fn, 1.0f64, 1i64, 0.0f64, 0.0000000000001f64, 200usize)
    if e != ok { ret 0.0f64 / 0.0f64 }
    ret r.result
}

fn zetam1(s: f64) -> f64 { ret hzeta(s, 1.0f64) - 1.0f64 }

fn eta(s: f64) -> f64 { ret (1.0f64 - math.pow[f64](2.0f64, 1.0f64 - s)) * hzeta(s, 1.0f64) }

fn laguerre_n(n: usize, al: f64, x: f64) -> f64 {
    if n == 0usize { ret 1.0f64 }
    var p0 = 1.0f64
    var p1 = 1.0f64 + al - x
    var k = 2usize
    while k <= n {
        let kf = f64(k)
        let p2 = ((2.0f64 * kf - 1.0f64 + al - x) * p1 - (kf - 1.0f64 + al) * p0) / kf
        p0 = p1
        p1 = p2
        k += 1usize
    }
    ret p1
}

fn gegenpoly_n(n: usize, lam: f64, x: f64) -> f64 {
    if n == 0usize { ret 1.0f64 }
    var p0 = 1.0f64
    var p1 = 2.0f64 * lam * x
    var k = 2usize
    while k <= n {
        let kf = f64(k)
        let p2 = (2.0f64 * (kf + lam - 1.0f64) * x * p1 - (kf + 2.0f64 * lam - 2.0f64) * p0) / kf
        p0 = p1
        p1 = p2
        k += 1usize
    }
    ret p1
}

fn legendre_q0(x: f64) -> f64 { ret 0.5f64 * math.log[f64](math.abs[f64]((1.0f64 + x) / (1.0f64 - x))) }

fn legendre_ql(l: usize, x: f64) -> f64 {
    let q0 = legendre_q0(x)
    if l == 0usize { ret q0 }
    var qa = q0
    var qb = x * q0 - 1.0f64
    var k = 1usize
    while k < l {
        let kf = f64(k)
        let qc = ((2.0f64 * kf + 1.0f64) * x * qb - kf * qa) / (kf + 1.0f64)
        qa = qb
        qb = qc
        k += 1usize
    }
    ret qb
}

fn log_1plusx(x: f64) -> f64 { ret dist.log1p(x) }

fn log_1plusx_mx(x: f64) -> f64 { ret dist.log1p(x) - x }

fn ellint_rc(x: f64, y: f64) -> f64 {
    if x < y { ret math.atan[f64](math.sqrt[f64]((y - x) / x)) / math.sqrt[f64](y - x) }
    if x > y { ret math.log[f64]((math.sqrt[f64](x) + math.sqrt[f64](x - y)) / math.sqrt[f64](y)) / math.sqrt[f64](x - y) }
    ret 1.0f64 / math.sqrt[f64](x)
}

// elljac(u, m): the Jacobian elliptic functions sn, cn, dn of argument u and parameter m = k^2 in [0, 1] by the descending Landen (arithmetic-geometric mean) scale
fn elljac(u0: f64, m: f64, out: []f64, em: []f64, en: []f64) {
    var emc = 1.0f64 - m
    var u = u0
    if emc == 0.0f64 {
        let cn = 1.0f64 / ((math.exp[f64](u) + math.exp[f64](0.0f64 - u)) / 2.0f64)
        out[0usize] = (math.exp[f64](u) - math.exp[f64](0.0f64 - u)) / (math.exp[f64](u) + math.exp[f64](0.0f64 - u))
        out[1usize] = cn
        out[2usize] = cn
        ret
    }
    var a = 1.0f64
    var dn = 1.0f64
    var c = 0.0f64
    var l = 0usize
    var i = 1usize
    while i <= 30usize {
        l = i
        em[i] = a
        emc = math.sqrt[f64](emc)
        en[i] = emc
        c = 0.5f64 * (a + emc)
        if math.abs[f64](a - emc) <= 1.0e-15f64 * a { break }
        emc = emc * a
        a = c
        i += 1usize
    }
    u = u * c
    var sn = math.sin[f64](u)
    var cn = math.cos[f64](u)
    if sn != 0.0f64 {
        a = cn / sn
        c = c * a
        var ii = l
        while ii >= 1usize {
            let b = em[ii]
            a = a * c
            c = c * dn
            dn = (en[ii] + a) / (b + a)
            a = c / b
            ii -= 1usize
        }
        a = 1.0f64 / math.sqrt[f64](c * c + 1.0f64)
        if sn >= 0.0f64 { sn = a } else { sn = 0.0f64 - a }
        cn = c * sn
    }
    out[0usize] = sn
    out[1usize] = cn
    out[2usize] = dn
}

// ---- Carlson's RJ by the duplication algorithm, the incomplete elliptic integrals of the third kind P and the D integral through RF, RJ and RD, and the Bessel Y
// functions of integer order through the integral representation Y_n(x) = (1 / pi) int_0^pi sin(x sin t - n t) dt - (1 / pi) int_0^Inf (e^(n t) + (-1)^n e^(-n t)) e^(-x sinh t) dt
fn ellint_rj(x: f64, y: f64, z: f64, p: f64) -> f64 {
    var xt = x
    var yt = y
    var zt = z
    var pt = p
    var sum = 0.0f64
    var fac = 1.0f64
    var ave = 0.0f64
    var delx = 0.0f64
    var dely = 0.0f64
    var delz = 0.0f64
    var delp = 0.0f64
    var it = 0usize
    while it < 200usize {
        it += 1usize
        let sx = math.sqrt[f64](xt)
        let sy = math.sqrt[f64](yt)
        let sz = math.sqrt[f64](zt)
        let alamb = sx * (sy + sz) + sy * sz
        let alpha = (pt * (sx + sy + sz) + sx * sy * sz) * (pt * (sx + sy + sz) + sx * sy * sz)
        let beta = pt * (pt + alamb) * (pt + alamb)
        sum += fac * ellint_rc(alpha, beta)
        fac = 0.25f64 * fac
        xt = 0.25f64 * (xt + alamb)
        yt = 0.25f64 * (yt + alamb)
        zt = 0.25f64 * (zt + alamb)
        pt = 0.25f64 * (pt + alamb)
        ave = 0.2f64 * (xt + yt + zt + pt + pt)
        delx = (ave - xt) / ave
        dely = (ave - yt) / ave
        delz = (ave - zt) / ave
        delp = (ave - pt) / ave
        var mx = math.abs[f64](delx)
        if math.abs[f64](dely) > mx { mx = math.abs[f64](dely) }
        if math.abs[f64](delz) > mx { mx = math.abs[f64](delz) }
        if math.abs[f64](delp) > mx { mx = math.abs[f64](delp) }
        if mx < 0.0015f64 { break }
    }
    let ea = delx * (dely + delz) + dely * delz
    let eb = delx * dely * delz
    let ec = delp * delp
    let ed = ea - 3.0f64 * ec
    let ee = eb + 2.0f64 * delp * (ea - ec)
    let c1 = 3.0f64 / 14.0f64
    let c2 = 1.0f64 / 3.0f64
    let c3 = 3.0f64 / 22.0f64
    let c4 = 3.0f64 / 26.0f64
    let c5 = 0.75f64 * c3
    let c6 = 1.5f64 * c4
    let c7 = 0.5f64 * c2
    let c8 = c3 + c3
    ret 3.0f64 * sum + fac * (1.0f64 + ed * (0.0f64 - c1 + c5 * ed - c6 * ee) + eb * (c7 + delp * (0.0f64 - c8 + delp * c4)) + delp * ea * (c2 - delp * c3) - c2 * delp * ec) / (ave * math.sqrt[f64](ave))
}

fn ellint_p(phi: f64, k: f64, n: f64) -> f64 {
    let s = math.sin[f64](phi)
    let c = math.cos[f64](phi)
    let x = c * c
    let y = 1.0f64 - k * k * s * s
    ret s * ellint_rf(x, y, 1.0f64) - (n / 3.0f64) * s * s * s * ellint_rj(x, y, 1.0f64, 1.0f64 + n * s * s)
}

fn ellint_d(phi: f64, k: f64) -> f64 {
    let s = math.sin[f64](phi)
    let c = math.cos[f64](phi)
    ret s * s * s * ellint_rd(c * c, 1.0f64 - k * k * s * s, 1.0f64) / 3.0f64
}

type Yc = struct { n: f64, x: f64, kind: usize }

fn yc_fn(c: *Yc, t: f64) -> f64 {
    if c.kind == 0usize { ret math.sin[f64](c.x * math.sin[f64](t) - c.n * t) }
    var sg = 1.0f64
    if c.n - 2.0f64 * math.floor[f64](c.n / 2.0f64) == 1.0f64 { sg = 0.0f64 - 1.0f64 }
    let sh = c.x * (math.exp[f64](t) - math.exp[f64](0.0f64 - t)) / 2.0f64
    ret math.exp[f64](c.n * t - sh) + sg * math.exp[f64](0.0f64 - c.n * t - sh)
}

fn bessel_yn(a: *mem.Arena, n: usize, x: f64) -> f64 {
    var c: Yc = zero
    c.n = f64(n)
    c.x = x
    c.kind = 0usize
    let (r1, e1) = qp.qags[Yc](a, &c, yc_fn, 0.0f64, 3.141592653589793238462643383279f64, 0.0f64, 0.0000000000001f64, 200usize)
    c.kind = 1usize
    let (r2, e2) = qp.qagi[Yc](a, &c, yc_fn, 0.0f64, 1i64, 0.0f64, 0.0000000000001f64, 200usize)
    if e1 != ok || e2 != ok { ret 0.0f64 / 0.0f64 }
    ret (r1.result - r2.result) / 3.141592653589793238462643383279f64
}

// Y_nu(x) for non-integer nu > 0 and x up to about 15: (J_nu cos(nu pi) - J_(-nu)) / sin(nu pi), J_(-nu) by its power series started from
// 1 / Gamma(1 - nu) = Gamma(nu) sin(nu pi) / pi, which carries the sign for nu above 1
fn bessel_ynu(nu: f64, x: f64) -> f64 {
    let pi_ = 3.141592653589793238462643383279f64
    let hx = x / 2.0f64
    var t = math.exp[f64](0.0f64 - nu * math.log[f64](hx) + sp.lgamma(nu)) * math.sin[f64](pi_ * nu) / pi_
    var s = t
    var k = 0usize
    while k < 200usize {
        t = 0.0f64 - t * hx * hx / (f64(k + 1usize) * (f64(k + 1usize) - nu))
        s += t
        if math.abs[f64](t) < 1.0e-18f64 * math.abs[f64](s) { break }
        k += 1usize
    }
    ret (bessel_jnu(nu, x) * math.cos[f64](pi_ * nu) - s) / math.sin[f64](pi_ * nu)
}

// ---- low-order orthogonal polynomials, Tricomi's U and 2F0 by the Laplace integral, and the integer-argument zeta, eta, psi and Fermi-Dirac helpers
type Uc = struct { a: f64, b: f64, x: f64 }

fn uc_fn(c: *Uc, t: f64) -> f64 { ret math.exp[f64](0.0f64 - c.x * t + (c.a - 1.0f64) * math.log[f64](t) + (c.b - c.a - 1.0f64) * math.log[f64](1.0f64 + t)) }

// hyperg_U(a, b, x) = 1 / Gamma(a) integral_0^Inf e^(-x t) t^(a - 1) (1 + t)^(b - a - 1) dt (a > 0, x > 0)
fn hyperg_u(a: *mem.Arena, aa: f64, b: f64, x: f64) -> f64 {
    var c: Uc = zero
    c.a = aa
    c.b = b
    c.x = x
    let (r, e) = qp.qagi[Uc](a, &c, uc_fn, 0.0f64, 1i64, 0.0f64, 0.0000000000001f64, 200usize)
    if e != ok { ret 0.0f64 / 0.0f64 }
    ret r.result / math.exp[f64](sp.lgamma(aa))
}

// hyperg_2F0(a, b, x) for x < 0: (-1 / x)^a U(a, 1 + a - b, -1 / x)
fn hyperg_2f0(a: *mem.Arena, aa: f64, b: f64, x: f64) -> f64 { ret math.pow[f64](0.0f64 - 1.0f64 / x, aa) * hyperg_u(a, aa, 1.0f64 + aa - b, 0.0f64 - 1.0f64 / x) }

fn legendre_p1(x: f64) -> f64 { ret x }

fn legendre_p2(x: f64) -> f64 { ret 0.5f64 * (3.0f64 * x * x - 1.0f64) }

fn legendre_p3(x: f64) -> f64 { ret 0.5f64 * x * (5.0f64 * x * x - 3.0f64) }

fn hydrogenic_r1(z: f64, r: f64) -> f64 { ret 2.0f64 * z * math.sqrt[f64](z) * math.exp[f64](0.0f64 - z * r) }

fn fermi_dirac_inc_0(x: f64, b: f64) -> f64 { ret dist.log1p(math.exp[f64](x - b)) }

// legendre_sphPlm(l, m, x) = sqrt((2 l + 1) / (4 pi) (l - m)! / (l + m)!) P_l^m(x)
fn legendre_sphplm(l: usize, m: usize, x: f64) -> f64 {
    let pi_ = 3.141592653589793238462643383279f64
    let nrm = math.exp[f64](0.5f64 * (math.log[f64]((2.0f64 * f64(l) + 1.0f64) / (4.0f64 * pi_)) + sp.lgamma(f64(l - m) + 1.0f64) - sp.lgamma(f64(l + m) + 1.0f64)))
    ret nrm * legendre_plm(l, m, x)
}

// ---- the Wigner 3j, 6j and 9j coupling coefficients (arguments are twice the angular momenta, as gsl takes them), by Racah's sums
fn lfact(n: i64) -> f64 { ret sp.lgamma(f64(n) + 1.0f64) }

// log of the triangle coefficient Delta(a, b, c) for twice-angular-momenta (the arguments of the factorials are integers when the triangle is admissible)
fn ltriangle(a: i64, b: i64, c: i64) -> f64 { ret lfact((a + b - c) / 2i64) + lfact((a - b + c) / 2i64) + lfact((0i64 - a + b + c) / 2i64) - lfact((a + b + c) / 2i64 + 1i64) }

fn triangle_ok(a: i64, b: i64, c: i64) -> bool {
    if (a + b + c) % 2i64 != 0i64 { ret false }
    if a + b < c || a + c < b || b + c < a { ret false }
    ret true
}

fn coupling_3j(ja: i64, jb: i64, jc: i64, ma: i64, mb: i64, mc: i64) -> f64 {
    if !triangle_ok(ja, jb, jc) { ret 0.0f64 }
    if ma + mb + mc != 0i64 { ret 0.0f64 }
    if (ja + ma) % 2i64 != 0i64 || (jb + mb) % 2i64 != 0i64 || (jc + mc) % 2i64 != 0i64 { ret 0.0f64 }
    if ma > ja || ma < 0i64 - ja || mb > jb || mb < 0i64 - jb || mc > jc || mc < 0i64 - jc { ret 0.0f64 }
    let lpre = 0.5f64 * (ltriangle(ja, jb, jc) + lfact((ja + ma) / 2i64) + lfact((ja - ma) / 2i64) + lfact((jb + mb) / 2i64) + lfact((jb - mb) / 2i64) + lfact((jc + mc) / 2i64) + lfact((jc - mc) / 2i64))
    var s = 0.0f64
    var k = 0i64
    while k <= 200i64 {
        let t1 = (ja + jb - jc) / 2i64 - k
        let t2 = (ja - ma) / 2i64 - k
        let t3 = (jb + mb) / 2i64 - k
        let t4 = (jc - jb + ma) / 2i64 + k
        let t5 = (jc - ja - mb) / 2i64 + k
        if t1 >= 0i64 && t2 >= 0i64 && t3 >= 0i64 && t4 >= 0i64 && t5 >= 0i64 {
            var sg = 1.0f64
            if k % 2i64 != 0i64 { sg = 0.0f64 - 1.0f64 }
            s += sg * math.exp[f64](lpre - lfact(k) - lfact(t1) - lfact(t2) - lfact(t3) - lfact(t4) - lfact(t5))
        }
        k += 1i64
    }
    var ph = (ja - jb - mc) / 2i64
    if ph < 0i64 { ph = 0i64 - ph }
    var sg0 = 1.0f64
    if ph % 2i64 != 0i64 { sg0 = 0.0f64 - 1.0f64 }
    ret sg0 * s
}

fn coupling_6j(j1: i64, j2: i64, j3: i64, j4: i64, j5: i64, j6: i64) -> f64 {
    if !triangle_ok(j1, j2, j3) || !triangle_ok(j1, j5, j6) || !triangle_ok(j4, j2, j6) || !triangle_ok(j4, j5, j3) { ret 0.0f64 }
    let lpre = 0.5f64 * (ltriangle(j1, j2, j3) + ltriangle(j1, j5, j6) + ltriangle(j4, j2, j6) + ltriangle(j4, j5, j3))
    let a1 = (j1 + j2 + j3) / 2i64
    let a2 = (j1 + j5 + j6) / 2i64
    let a3 = (j4 + j2 + j6) / 2i64
    let a4 = (j4 + j5 + j3) / 2i64
    let b1 = (j1 + j2 + j4 + j5) / 2i64
    let b2 = (j2 + j3 + j5 + j6) / 2i64
    let b3 = (j3 + j1 + j6 + j4) / 2i64
    var s = 0.0f64
    var t = 0i64
    while t <= 400i64 {
        if t - a1 >= 0i64 && t - a2 >= 0i64 && t - a3 >= 0i64 && t - a4 >= 0i64 && b1 - t >= 0i64 && b2 - t >= 0i64 && b3 - t >= 0i64 {
            var sg = 1.0f64
            if t % 2i64 != 0i64 { sg = 0.0f64 - 1.0f64 }
            s += sg * math.exp[f64](lfact(t + 1i64) - lfact(t - a1) - lfact(t - a2) - lfact(t - a3) - lfact(t - a4) - lfact(b1 - t) - lfact(b2 - t) - lfact(b3 - t))
        }
        t += 1i64
    }
    ret math.exp[f64](lpre) * s
}

fn coupling_9j(j1: i64, j2: i64, j3: i64, j4: i64, j5: i64, j6: i64, j7: i64, j8: i64, j9: i64) -> f64 {
    // sum over x (twice its value) of (-1)^(2x) (2x + 1) {j1 j4 j7; j8 j9 x} {j2 j5 j8; j4 x j6} {j3 j6 j9; x j1 j2}
    var s = 0.0f64
    var tx = 0i64
    while tx <= 200i64 {
        let a = coupling_6j(j1, j4, j7, j8, j9, tx)
        if a != 0.0f64 {
            let b = coupling_6j(j2, j5, j8, j4, tx, j6)
            let c = coupling_6j(j3, j6, j9, tx, j1, j2)
            var sg = 1.0f64
            if tx % 2i64 != 0i64 { sg = 0.0f64 - 1.0f64 }
            s += sg * (f64(tx) + 1.0f64) * a * b * c
        }
        tx += 1i64
    }
    ret s
}

// ---- the conical Legendre functions of order +-1/2 (closed forms in cos or cosh of the angle) and the elementary complex functions: out receives (re, im)
fn conical_p_half(lam: f64, x: f64) -> f64 {
    let pi_ = 3.141592653589793238462643383279f64
    if x < 1.0f64 {
        let th = math.acos[f64](x)
        ret math.sqrt[f64](2.0f64 / (pi_ * math.sin[f64](th))) * ((math.exp[f64](lam * th) + math.exp[f64](0.0f64 - lam * th)) / 2.0f64)
    }
    let eta_ = math.log[f64](x + math.sqrt[f64](x * x - 1.0f64))
    ret math.sqrt[f64](2.0f64 / (pi_ * ((math.exp[f64](eta_) - math.exp[f64](0.0f64 - eta_)) / 2.0f64))) * math.cos[f64](lam * eta_)
}

fn conical_p_mhalf(lam: f64, x: f64) -> f64 {
    let pi_ = 3.141592653589793238462643383279f64
    if x < 1.0f64 {
        let th = math.acos[f64](x)
        ret math.sqrt[f64](2.0f64 / (pi_ * math.sin[f64](th))) * ((math.exp[f64](lam * th) - math.exp[f64](0.0f64 - lam * th)) / 2.0f64) / lam
    }
    let eta_ = math.log[f64](x + math.sqrt[f64](x * x - 1.0f64))
    ret math.sqrt[f64](2.0f64 / (pi_ * ((math.exp[f64](eta_) - math.exp[f64](0.0f64 - eta_)) / 2.0f64))) * math.sin[f64](lam * eta_) / lam
}

fn complex_log(re: f64, im: f64, out: []f64) {
    out[0usize] = 0.5f64 * math.log[f64](re * re + im * im)
    out[1usize] = math.atan2[f64](im, re)
}

fn complex_sin(re: f64, im: f64, out: []f64) {
    out[0usize] = math.sin[f64](re) * ((math.exp[f64](im) + math.exp[f64](0.0f64 - im)) / 2.0f64)
    out[1usize] = math.cos[f64](re) * ((math.exp[f64](im) - math.exp[f64](0.0f64 - im)) / 2.0f64)
}

fn complex_cos(re: f64, im: f64, out: []f64) {
    out[0usize] = math.cos[f64](re) * ((math.exp[f64](im) + math.exp[f64](0.0f64 - im)) / 2.0f64)
    out[1usize] = 0.0f64 - math.sin[f64](re) * ((math.exp[f64](im) - math.exp[f64](0.0f64 - im)) / 2.0f64)
}

fn complex_logsin(re: f64, im: f64, out: []f64) {
    complex_sin(re, im, out)
    let sr = out[0usize]
    let si_ = out[1usize]
    complex_log(sr, si_, out)
}

// ---- the complex log-gamma function (principal branch of the imaginary part) and the complex dilogarithm; complex values are passed as (re, im) pairs
fn cx_mul(ar: f64, ai: f64, br: f64, bi: f64, o: []f64) {
    o[0usize] = ar * br - ai * bi
    o[1usize] = ar * bi + ai * br
}

fn cx_div(ar: f64, ai: f64, br: f64, bi: f64, o: []f64) {
    let d = br * br + bi * bi
    o[0usize] = (ar * br + ai * bi) / d
    o[1usize] = (ai * br - ar * bi) / d
}

fn wrap_pi(t: f64) -> f64 {
    let pi_ = 3.141592653589793238462643383279f64
    var u = t
    while u > pi_ { u = u - 2.0f64 * pi_ }
    while u <= 0.0f64 - pi_ { u = u + 2.0f64 * pi_ }
    ret u
}

// lngamma_complex(re, im): out receives (ln |Gamma|, arg Gamma) with the argument reduced to (-pi, pi]; Stirling's series after shifting the real part above 15,
// the reflection formula for a negative real part
fn lngamma_complex(zr: f64, zi: f64, out: []f64, tmp: []f64) {
    let pi_ = 3.141592653589793238462643383279f64
    if zr < 0.5f64 {
        // ln Gamma(z) = ln pi - ln sin(pi z) - ln Gamma(1 - z)
        complex_sin(pi_ * zr, pi_ * zi, tmp)
        let sr = tmp[0usize]
        let si_ = tmp[1usize]
        complex_log(sr, si_, tmp)
        let lsr = tmp[0usize]
        let lsi = tmp[1usize]
        lngamma_complex(1.0f64 - zr, 0.0f64 - zi, tmp, out)
        let gr = tmp[0usize]
        let gi = tmp[1usize]
        out[0usize] = math.log[f64](pi_) - lsr - gr
        out[1usize] = wrap_pi(0.0f64 - lsi - gi)
        ret
    }
    var sr = 0.0f64
    var si_ = 0.0f64
    var xr = zr
    while xr < 15.0f64 {
        complex_log(xr, zi, tmp)
        sr += tmp[0usize]
        si_ += tmp[1usize]
        xr += 1.0f64
    }
    // Stirling at z' = xr + i zi
    complex_log(xr, zi, tmp)
    let lr = tmp[0usize]
    let li = tmp[1usize]
    var re = (xr - 0.5f64) * lr - zi * li - xr + 0.5f64 * math.log[f64](2.0f64 * pi_)
    var im = (xr - 0.5f64) * li + zi * lr - zi
    // 1 / z', 1 / z'^2 and the odd powers
    cx_div(1.0f64, 0.0f64, xr, zi, tmp)
    var pr = tmp[0usize]
    var pi2 = tmp[1usize]
    let ir = pr
    let ii = pi2
    cx_mul(ir, ii, ir, ii, tmp)
    let qr = tmp[0usize]
    let qi = tmp[1usize]
    var k = 1usize
    while k <= 10usize {
        var sgn = 1.0f64
        if k % 2usize == 0usize { sgn = 0.0f64 - 1.0f64 }
        let coef = sgn * bern(k) / (2.0f64 * f64(k) * (2.0f64 * f64(k) - 1.0f64))
        re += coef * pr
        im += coef * pi2
        cx_mul(pr, pi2, qr, qi, tmp)
        pr = tmp[0usize]
        pi2 = tmp[1usize]
        k += 1usize
    }
    out[0usize] = re - sr
    out[1usize] = wrap_pi(im - si_)
}

// complex_dilog(r, theta): Li2(r e^(i theta)) into out = (re, im); |z| > 1 by the inversion formula, Re z > 1/2 by the reflection formula
// Li2(z) = -Li2(1 - z) + pi^2 / 6 - ln z ln(1 - z), and the Bernoulli series in u = -ln(1 - z) otherwise
fn cx_dilog(zr: f64, zi: f64, out: []f64, t1: []f64, t2: []f64) {
    let pi_ = 3.141592653589793238462643383279f64
    let m2 = zr * zr + zi * zi
    if m2 > 1.0f64 {
        // Li2(z) = -Li2(1 / z) - pi^2 / 6 - ln^2(-z) / 2
        cx_div(1.0f64, 0.0f64, zr, zi, t1)
        cx_dilog(t1[0usize], t1[1usize], out, t1, t2)
        let ar = out[0usize]
        let ai = out[1usize]
        complex_log(0.0f64 - zr, 0.0f64 - zi, t1)
        cx_mul(t1[0usize], t1[1usize], t1[0usize], t1[1usize], t2)
        out[0usize] = 0.0f64 - ar - pi_ * pi_ / 6.0f64 - 0.5f64 * t2[0usize]
        out[1usize] = 0.0f64 - ai - 0.5f64 * t2[1usize]
        ret
    }
    if zr > 0.5f64 {
        cx_dilog(1.0f64 - zr, 0.0f64 - zi, out, t1, t2)
        let ar = out[0usize]
        let ai = out[1usize]
        complex_log(zr, zi, t1)
        let lzr = t1[0usize]
        let lzi = t1[1usize]
        complex_log(1.0f64 - zr, 0.0f64 - zi, t1)
        cx_mul(lzr, lzi, t1[0usize], t1[1usize], t2)
        out[0usize] = 0.0f64 - ar + pi_ * pi_ / 6.0f64 - t2[0usize]
        out[1usize] = 0.0f64 - ai - t2[1usize]
        ret
    }
    complex_log(1.0f64 - zr, 0.0f64 - zi, t1)
    let ur = 0.0f64 - t1[0usize]
    let ui = 0.0f64 - t1[1usize]
    // u - u^2 / 4 + sum_k B_2k u^(2k + 1) / (2k + 1)!
    cx_mul(ur, ui, ur, ui, t2)
    let u2r = t2[0usize]
    let u2i = t2[1usize]
    var re = ur - 0.25f64 * u2r
    var im = ui - 0.25f64 * u2i
    var pr = ur
    var pm = ui
    var fct = 1.0f64
    var k = 1usize
    while k <= 10usize {
        // u^(2k + 1) = u^(2k - 1) * u^2
        cx_mul(pr, pm, u2r, u2i, t1)
        pr = t1[0usize]
        pm = t1[1usize]
        fct = fct * f64(2usize * k) * f64(2usize * k + 1usize)
        var sgn = 1.0f64
        if k % 2usize == 0usize { sgn = 0.0f64 - 1.0f64 }
        let coef = sgn * bern(k) / fct
        re += coef * pr
        im += coef * pm
        k += 1usize
    }
    out[0usize] = re
    out[1usize] = im
}

fn complex_dilog(r: f64, th: f64, out: []f64, t1: []f64, t2: []f64) { cx_dilog(r * math.cos[f64](th), r * math.sin[f64](th), out, t1, t2) }

// bessel_zero_Jnu(nu, s): the s-th positive zero of J_nu (nu >= 0; integer orders any s, other orders while the power series of bessel_jnu keeps its digits, x up to about 15) found by scanning the sign changes of bessel_jnu from just above 0 in steps of 0.05 (the zeros are at least pi apart) and bisecting the bracket of the s-th to the last bit
fn bjz(nu: f64, x: f64) -> f64 {
    if nu == math.floor[f64](nu) { ret bessel_jn(i64(nu), x) }
    ret bessel_jnu(nu, x)
}

fn bessel_zero_jnu(nu: f64, s: usize) -> f64 {
    var x = 0.05f64
    var f = bjz(nu, x)
    var found = 0usize
    while found < s && x < 1.0e6f64 {
        let xn = x + 0.05f64
        let fn1 = bjz(nu, xn)
        if (f < 0.0f64 && fn1 >= 0.0f64) || (f > 0.0f64 && fn1 <= 0.0f64) {
            found += 1usize
            if found == s {
                var lo = x
                var hi = xn
                var flo = f
                var it = 0usize
                while it < 200usize {
                    let mid = 0.5f64 * (lo + hi)
                    let fm = bjz(nu, mid)
                    if (flo < 0.0f64 && fm >= 0.0f64) || (flo > 0.0f64 && fm <= 0.0f64) {
                        hi = mid
                    } else {
                        lo = mid
                        flo = fm
                    }
                    it += 1usize
                }
                ret 0.5f64 * (lo + hi)
            }
        }
        x = xn
        f = fn1
    }
    ret 0.0f64 / 0.0f64
}

// Ai'(x) and Bi'(x) from the same Bessel representations as airy_ai and airy_bi (DLMF 9.6.2 - 9.6.4 for x > 0, 9.6.7 - 9.6.8 for x < 0)
fn airy_ai_deriv(x: f64) -> f64 {
    if x > 0.0f64 {
        let z = 2.0f64 / 3.0f64 * math.pow[f64](x, 1.5f64)
        ret 0.0f64 - x / (pi() * math.sqrt[f64](3.0f64)) * bessel_knu(2.0f64 / 3.0f64, z)
    }
    let a = 0.0f64 - x
    let z = 2.0f64 / 3.0f64 * math.pow[f64](a, 1.5f64)
    ret a / 3.0f64 * (bessel_jnu(2.0f64 / 3.0f64, z) - bessel_jnu(0.0f64 - 2.0f64 / 3.0f64, z))
}

fn airy_bi_deriv(x: f64) -> f64 {
    if x > 0.0f64 {
        let z = 2.0f64 / 3.0f64 * math.pow[f64](x, 1.5f64)
        ret x / math.sqrt[f64](3.0f64) * (bessel_inu(0.0f64 - 2.0f64 / 3.0f64, z) + bessel_inu(2.0f64 / 3.0f64, z))
    }
    let a = 0.0f64 - x
    let z = 2.0f64 / 3.0f64 * math.pow[f64](a, 1.5f64)
    ret a / math.sqrt[f64](3.0f64) * (bessel_jnu(0.0f64 - 2.0f64 / 3.0f64, z) + bessel_jnu(2.0f64 / 3.0f64, z))
}

fn airy_kind(kind: usize, x: f64) -> f64 {
    if kind == 0usize { ret airy_ai(x) }
    if kind == 1usize { ret airy_bi(x) }
    if kind == 2usize { ret airy_ai_deriv(x) }
    ret airy_bi_deriv(x)
}

// airy_zero_Ai (kind 0), Bi (1), Ai' (2) and Bi' (3) of order s: the s-th negative zero by a scan of sign changes in steps of 0.05 and bisection (the Bessel series behind the functions keeps its digits for |x| up to about 5, a few zeros)
fn airy_zero(kind: usize, s: usize) -> f64 {
    var x = 0.0f64 - 0.01f64
    var f = airy_kind(kind, x)
    var found = 0usize
    while found < s && x > 0.0f64 - 6.0f64 {
        let xn = x - 0.05f64
        let fn1 = airy_kind(kind, xn)
        if (f < 0.0f64 && fn1 >= 0.0f64) || (f > 0.0f64 && fn1 <= 0.0f64) {
            found += 1usize
            if found == s {
                var lo = xn
                var hi = x
                var fhi = f
                var it = 0usize
                while it < 200usize {
                    let mid = 0.5f64 * (lo + hi)
                    let fm = airy_kind(kind, mid)
                    if (fhi < 0.0f64 && fm >= 0.0f64) || (fhi > 0.0f64 && fm <= 0.0f64) {
                        lo = mid
                    } else {
                        hi = mid
                        fhi = fm
                    }
                    it += 1usize
                }
                ret 0.5f64 * (lo + hi)
            }
        }
        x = xn
        f = fn1
    }
    ret 0.0f64 / 0.0f64
}

// legendre_H3d(l, lambda, eta): the radial eigenfunctions of the Laplacian on hyperbolic 3-space, H_0 = sin(lambda eta) / (lambda sinh eta), H_1 = (sin(lambda eta) / sinh eta) (coth eta - lambda cot(lambda eta)) / (lambda sqrt(lambda^2 + 1)),
// and upward sqrt(lambda^2 + (L + 1)^2) H_{L+1} = (2 L + 1) coth(eta) H_L - sqrt(lambda^2 + L^2) H_{L-1}
fn legendre_h3d(l: usize, lam: f64, et: f64) -> f64 {
    let ex = math.exp[f64](et)
    let sh = 0.5f64 * (ex - 1.0f64 / ex)
    let ct = (ex + 1.0f64 / ex) / (ex - 1.0f64 / ex)
    let h0 = math.sin[f64](lam * et) / (lam * sh)
    if l == 0usize { ret h0 }
    let h1 = math.sin[f64](lam * et) / sh * (ct - lam * math.cos[f64](lam * et) / math.sin[f64](lam * et)) / (lam * math.sqrt[f64](lam * lam + 1.0f64))
    var hm = h0
    var hc = h1
    var k = 1usize
    while k < l {
        let kf = f64(k)
        let hn = ((2.0f64 * kf + 1.0f64) * ct * hc - math.sqrt[f64](lam * lam + kf * kf) * hm) / math.sqrt[f64](lam * lam + (kf + 1.0f64) * (kf + 1.0f64))
        hm = hc
        hc = hn
        k += 1usize
    }
    ret hc
}

// gsl hazard(x): the hazard rate of the standard normal, its density over its upper tail
fn hazard(x: f64) -> f64 { ret math.exp[f64](dist.dnorm(x, 0.0f64, 1.0f64, true) - dist.pnorm(x, 0.0f64, 1.0f64, false, true)) }

// gsl coulomb_CL(L, eta): the Coulomb wave function normalisation 2^L exp(-pi eta / 2 + ln |Gamma(L + 1 + i eta)| - ln Gamma(2 L + 2)) for L > -1
fn coulomb_cl(l: f64, et: f64) -> f64 {
    var go: [2]f64 = zero
    var gt: [2]f64 = zero
    lngamma_complex(l + 1.0f64, et, go[0usize..2usize], gt[0usize..2usize])
    ret math.exp[f64](l * math.log[f64](2.0f64) - 3.141592653589793238462643383279f64 * et / 2.0f64 + go[0usize] - sp.lgamma(2.0f64 * l + 2.0f64))
}
