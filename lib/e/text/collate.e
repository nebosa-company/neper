// Text ordering. `compare` is locale-independent: code-point order decodes valid UTF-8 and
// treats each malformed byte as U+FFFD, matching the lossy iterator contract, natural order
// additionally compares ASCII digit runs by magnitude without integer conversion, and its
// case-insensitive mode folds ASCII only. `locale_compare` orders by language: the letter
// first, then its accents, then its case, for Latin, Greek and Cyrillic text.

use e.mem
use e.text.utf8
use e.text.unicode
use e.text.normalize
use e.text.collate_tables as tables

type Options = struct { case_sensitive: bool, numeric: bool }

fn codepoint_cmp(a: str, b: str) -> i32 {
    var left = utf8.iterator(a)
    var right = utf8.iterator(b)
    while true {
        let (ac, has_a) = utf8.iterator_next(&left)
        let (bc, has_b) = utf8.iterator_next(&right)
        if !has_a || !has_b {
            if has_a { ret 1i32 }
            if has_b { ret -1i32 }
            ret 0i32
        }
        if ac < bc { ret -1i32 }
        if ac > bc { ret 1i32 }
    }
}

// Invalid UTF-8 is deliberately lossy in codepoint_cmp, so it cannot distinguish
// different malformed byte strings. Preserve a total order with this final raw tie-break.
fn byte_cmp(a: str, b: str) -> i32 {
    var at = 0usize
    while at < a.len && at < b.len {
        if a[at] < b[at] { ret -1i32 }
        if a[at] > b[at] { ret 1i32 }
        at += 1usize
    }
    if a.len < b.len { ret -1i32 }
    if a.len > b.len { ret 1i32 }
    ret 0i32
}

fn natural_cmp(a: str, b: str, options: Options) -> i32 {
    var left = 0usize
    var right = 0usize
    while left < a.len && right < b.len {
        let a_digit = a[left] >= 48u8 && a[left] <= 57u8
        let b_digit = b[right] >= 48u8 && b[right] <= 57u8
        if options.numeric && a_digit && b_digit {
            let a_start = left
            let b_start = right
            while left < a.len && a[left] >= 48u8 && a[left] <= 57u8 { left += 1usize }
            while right < b.len && b[right] >= 48u8 && b[right] <= 57u8 { right += 1usize }
            var a_number = a_start
            var b_number = b_start
            while a_number < left && a[a_number] == 48u8 { a_number += 1usize }
            while b_number < right && b[b_number] == 48u8 { b_number += 1usize }
            let a_length = left - a_number
            let b_length = right - b_number
            if a_length < b_length { ret -1i32 }
            if a_length > b_length { ret 1i32 }
            var digit = 0usize
            while digit < a_length {
                if a[a_number + digit] < b[b_number + digit] { ret -1i32 }
                if a[a_number + digit] > b[b_number + digit] { ret 1i32 }
                digit += 1usize
            }
            let a_run = left - a_start
            let b_run = right - b_start
            if a_run < b_run { ret -1i32 }
            if a_run > b_run { ret 1i32 }
            continue
        }
        let (decoded_a, error_a) = utf8.decode(a, left)
        let (decoded_b, error_b) = utf8.decode(b, right)
        var ac = 65533u32
        var bc = 65533u32
        var a_width = 1usize
        var b_width = 1usize
        if error_a == ok {
            ac = decoded_a.scalar
            a_width = usize(decoded_a.width)
        }
        if error_b == ok {
            bc = decoded_b.scalar
            b_width = usize(decoded_b.width)
        }
        if !options.case_sensitive {
            if ac >= 65u32 && ac <= 90u32 { ac += 32u32 }
            if bc >= 65u32 && bc <= 90u32 { bc += 32u32 }
        }
        if ac < bc { ret -1i32 }
        if ac > bc { ret 1i32 }
        left += a_width
        right += b_width
    }
    if left < a.len { ret 1i32 }
    if right < b.len { ret -1i32 }
    ret 0i32
}

// ------------------------------------------------------------------ by language

// One side of a comparison: the decomposed scalars not yet weighed, and the number being read.
type Walk = struct { text: str, at: usize, queue: [32]u32, count: usize, rows: str, upper_first: bool, turkic: bool, thorn: bool, numeric: bool, digits: usize, announce: bool, pending: u32 }
type Element = struct { primary: u32, secondary: u32, tertiary: u32 }

fn fill(w: *Walk) {
    while w.count < 16usize && w.at < w.text.len {
        let (decoded, decode_error) = utf8.decode(w.text, w.at)
        var scalar = 65533u32
        var width = 1usize
        if decode_error == ok {
            scalar = decoded.scalar
            width = usize(decoded.width)
        }
        let (count, decompose_error) = normalize.decompose(scalar, false, w.queue[0usize..], w.count)
        if decompose_error == ok { w.count = count }
        w.at += width
    }
}

fn drop(w: *Walk, at: usize) {
    var i = at + 1usize
    while i < w.count {
        w.queue[i - 1usize] = w.queue[i]
        i += 1usize
    }
    w.count -= 1usize
}

// The table's weights for a scalar in no language: (primary, secondary), a mark having
// primary 0. A scalar outside the table sorts after it, by code point.
fn root_weight(scalar: u32) -> (u32, u32) {
    let table = tables.root_table()
    var low = 0usize
    var high = table.len / 7usize
    while low < high {
        let mid = (low + high) / 2usize
        let at = mid * 7usize
        let key = unicode.scalar_at(table, at)
        if key < scalar {
            low = mid + 1usize
        } else {
            if key == scalar { ret (unicode.scalar_at(table, at + 3usize), u32(table[at + 6usize])) }
            high = mid
        }
    }
    ret (16777216u32 + scalar, 1u32)
}

fn is_mark(scalar: u32) -> bool {
    let (primary, secondary) = root_weight(scalar)
    ret primary == 0u32
}

// The language's own row for a letter, a letter with a mark, or two letters: its offset, or
// the table's length.
fn row(rows: str, first: u32, second: u32, mark: u32) -> usize {
    var at = 0usize
    while at < rows.len {
        if unicode.scalar_at(rows, at) == first && unicode.scalar_at(rows, at + 3usize) == second && unicode.scalar_at(rows, at + 6usize) == mark { ret at }
        at += 13usize
    }
    ret rows.len
}

// The offset of a letter that weighs as two, or the table's length.
fn expanded(scalar: u32) -> usize {
    let table = tables.expansion_table()
    var at = 0usize
    while at < table.len && unicode.scalar_at(table, at) != scalar { at += 10usize }
    ret at
}

// The row for `first` followed by queue[1], with or without one of its marks; consumes them.
// "dd", "Dd" and "DD" are the digraph, "dD" is not.
fn pair(w: *Walk, first: u32, capital: bool) -> usize {
    if w.count < 2usize || is_mark(w.queue[1usize]) { ret w.rows.len }
    let second = unicode.to_lower_simple(w.queue[1usize])
    if !capital && second != w.queue[1usize] { ret w.rows.len }
    var at = 2usize
    while at < w.count && is_mark(w.queue[at]) {
        let marked = row(w.rows, first, second, w.queue[at])
        if marked < w.rows.len {
            drop(w, at)
            drop(w, 1usize)
            ret marked
        }
        at += 1usize
    }
    let found = row(w.rows, first, second, 0u32)
    if found < w.rows.len { drop(w, 1usize) }
    ret found
}

fn ascii_digit(scalar: u32) -> bool {
    ret scalar >= 48u32 && scalar <= 57u32
}

// Starts a number: its leading zeros are dropped and its length is weighed before its digits,
// so the longer number is the greater.
fn start_number(w: *Walk) -> Element {
    while w.count > 1usize && w.queue[0usize] == 48u32 && ascii_digit(w.queue[1usize]) {
        drop(w, 0usize)
        fill(w)
    }
    var length = 0usize
    while length < w.count && ascii_digit(w.queue[length]) { length += 1usize }
    if length == w.count {
        var at = w.at
        while at < w.text.len && ascii_digit(u32(w.text[at])) {
            at += 1usize
            length += 1usize
        }
    }
    w.digits = length
    w.announce = true
    let (primary, secondary) = root_weight(48u32)
    ret Element { primary: primary, secondary: 1u32, tertiary: 1u32 }
}

// A letter's element. One that differs from its plain letter only in the second level
// (ø, a tailored equal, æ against ae) is that letter followed by an accent of its own.
fn letter(w: *Walk, primary: u32, secondary: u32, case_weight: u32) -> Element {
    if secondary > 1u32 { w.pending = secondary }
    ret Element { primary: primary, secondary: 1u32, tertiary: case_weight }
}

fn weigh(w: *Walk) -> (Element, bool) {
    var none: Element = zero
    if w.pending != 0u32 {
        let accent = w.pending
        w.pending = 0u32
        ret (Element { primary: 0u32, secondary: accent, tertiary: 0u32 }, true)
    }
    if w.announce {
        w.announce = false
        ret (Element { primary: u32(w.digits) + 1u32, secondary: 1u32, tertiary: 1u32 }, true)
    }
    while true {
        fill(w)
        if w.count == 0usize { break }
        let raw = w.queue[0usize]
        // Controls and invisible format characters take no part.
        if raw < 9u32 || (raw > 13u32 && raw < 32u32) || (raw > 126u32 && raw < 160u32) || raw == 173u32 || (raw >= 8203u32 && raw <= 8207u32) || raw == 65279u32 {
            drop(w, 0usize)
            continue
        }
        if w.numeric && ascii_digit(raw) {
            if w.digits == 0usize { ret (start_number(w), true) }
            drop(w, 0usize)
            w.digits -= 1usize
            let (primary, secondary) = root_weight(raw)
            ret (Element { primary: primary, secondary: 1u32, tertiary: 1u32 }, true)
        }
        var lower = unicode.to_lower_simple(raw)
        var case_weight = 1u32
        if (lower != raw) != w.upper_first { case_weight = 2u32 }
        // Turkish and Azeri: I is the capital of dotless i, and a dot above makes it the other.
        if w.turkic && raw == 73u32 {
            lower = 305u32
            if w.count > 1usize && w.queue[1usize] == 775u32 {
                lower = 105u32
                drop(w, 1usize)
            }
        }
        if w.thorn && lower == 254u32 {
            let (t_primary, t_secondary) = root_weight(116u32)
            w.queue[0usize] = 104u32
            ret (letter(w, t_primary, 3u32, case_weight), true)
        }
        var found = w.rows.len
        if w.rows.len > 0usize && !is_mark(lower) {
            found = pair(w, lower, unicode.to_lower_simple(raw) != raw)
            var at = 1usize
            while found == w.rows.len && at < w.count && is_mark(w.queue[at]) {
                found = row(w.rows, lower, 0u32, w.queue[at])
                if found < w.rows.len { drop(w, at) }
                at += 1usize
            }
            if found == w.rows.len { found = row(w.rows, lower, 0u32, 0u32) }
        }
        // æ weighs as a then e, marked apart from the two written out.
        if found == w.rows.len && lower > 127u32 {
            let two = expanded(lower)
            let table = tables.expansion_table()
            if two < table.len {
                let (first_primary, first_secondary) = root_weight(unicode.scalar_at(table, two + 3usize))
                w.queue[0usize] = unicode.scalar_at(table, two + 6usize)
                ret (letter(w, first_primary, u32(table[two + 9usize]), case_weight), true)
            }
        }
        drop(w, 0usize)
        if found < w.rows.len { ret (letter(w, unicode.scalar_at(w.rows, found + 9usize), u32(w.rows[found + 12usize]), case_weight), true) }
        let (primary, secondary) = root_weight(lower)
        if primary != 0u32 { ret (letter(w, primary, secondary, case_weight), true) }
        var accent = secondary
        let own = row(w.rows, 0u32, 0u32, lower)
        if own < w.rows.len { accent = u32(w.rows[own + 12usize]) }
        ret (Element { primary: 0u32, secondary: accent, tertiary: 0u32 }, true)
    }
    ret (none, false)
}

// The next weight at a level, 0 when the text is spent.
fn next_weight(w: *Walk, level: u8) -> u32 {
    var weight = 0u32
    while weight == 0u32 {
        let (element, more) = weigh(w)
        if !more { break }
        weight = element.primary
        if level == 2u8 { weight = element.secondary }
        if level == 3u8 { weight = element.tertiary }
    }
    ret weight
}

fn walk(text: str, language: str, numeric: bool) -> Walk {
    var w: Walk = zero
    w.text = text
    w.rows = tables.tailoring(language)
    w.upper_first = tables.upper_first(language)
    w.turkic = mem.eq[u8](language, "tr") || mem.eq[u8](language, "az")
    w.thorn = tables.thorn_is_th(language)
    w.numeric = numeric
    ret w
}

// -1, 0 or 1 for `a` against `b` in the order of the language of `tag` ("sv", "de-AT", "tr"; an
// unknown one gets the common order), with digit runs by magnitude when `numeric`. Texts the
// language cannot tell apart are ordered by code point, so the order stays total.
fn locale_compare(tag: str, a: str, b: str, numeric: bool) -> i32 {
    var end = 0usize
    while end < tag.len && tag[end] != 45u8 && tag[end] != 95u8 { end += 1usize }
    var language = tag[0usize..end]
    if mem.eq[u8](language, "no") { language = "nb" }
    var level = 1u8
    while level <= 3u8 {
        var left = walk(a, language, numeric)
        var right = walk(b, language, numeric)
        while true {
            let x = next_weight(&left, level)
            let y = next_weight(&right, level)
            if x < y { ret -1i32 }
            if x > y { ret 1i32 }
            if x == 0u32 { break }
        }
        level += 1u8
    }
    let by_scalar = codepoint_cmp(a, b)
    if by_scalar != 0i32 { ret by_scalar }
    ret byte_cmp(a, b)
}

// The collation comparison: -1, 0 or 1 for `a` against `b` under `options` (the
// natural order with digit runs by magnitude when `numeric`, ASCII case folded when
// not `case_sensitive`); equal under the options, the two are ordered by code point
// so the order stays total. `locale_compare` is the one that orders by language.
fn compare(a: str, b: str, options: Options) -> i32 {
    let primary = natural_cmp(a, b, options)
    if primary != 0i32 { ret primary }
    let secondary = codepoint_cmp(a, b)
    if secondary != 0i32 { ret secondary }
    ret byte_cmp(a, b)
}
