// The application's palette: every screen takes its Windows theme from here, so one switch darkens them all.
use e.ui.style

var dark_on: bool = false

fn set_dark(on: bool) {
    dark_on = on
}

fn tokens() -> style.ThemeTokens {
    if dark_on { ret style.windows(.Dark) }
    ret style.windows(.Light)
}

var page_sheet: [1]str = zero

// The user stylesheet for the HTML pages (legality, filter text, rules): dark ground and ink, the green and red of the verdicts kept.
fn sheets() -> []const str {
    var none: []const str = zero
    if !dark_on { ret none }
    page_sheet[0usize] = "html,body{background:#202020!important;color:#e0e0e0!important}a{color:#6cb0ff}b{color:#fff!important}b.n{color:#e0e0e0!important}b.ok,b.g{color:#5fd35f!important}b.bad,span.r{color:#ff7b7b!important}"
    ret page_sheet[0usize..1usize]
}
