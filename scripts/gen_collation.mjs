// Writes lib/e/text/collate_tables.e and the e.text.collate locale fixture from the ICU inside
// Node (ICU 78 / CLDR 48 when last run): `node scripts/gen_collation.mjs`.
import { writeFileSync, mkdirSync } from 'node:fs'
import { dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = dirname(dirname(fileURLToPath(import.meta.url)))
const LANGS = ('af az bs ca cs cy da de eo es et fi fil fo fr ha hr hu ig is kl lt lv mk mt ' +
  'nb nn pl ro se sk sl sq sr sv tr uk uz vi wo yo be bg el ky mn ru kk tg tt ga gl it ms nl pt sw id').split(' ')
const collator = (tag, sensitivity) => new Intl.Collator(tag, { sensitivity, usage: 'sort' })
const base = collator('und', 'base'), accent = collator('und', 'accent')
const chr = (c) => String.fromCodePoint(c)

// Latin, Greek, Cyrillic, their punctuation and the general punctuation and currency blocks.
const ranges = [[9, 13], [0x20, 0x52f], [0x2000, 0x20cf]]
const scalars = []
for (const [from, to] of ranges) for (let c = from; c <= to; c++) {
  const s = chr(c)
  if (/\p{Cn}/u.test(s) || /\p{M}/u.test(s) || s.normalize('NFD') !== s || s.toLowerCase() !== s) continue
  if (base.compare('a' + s + 'a', 'aa') === 0) continue // ignorable
  scalars.push(c)
}
// Letters ICU weighs as two others (æ as ae, ß as ss).
const expansions = []
const abc = 'abcdefghijklmnopqrstuvwxyz'
for (const c of [...scalars]) if (c > 127 && /\p{L}/u.test(chr(c))) {
  const two = [...abc].flatMap((x) => [...abc].map((y) => x + y)).find((t) => base.compare(chr(c), t) === 0)
  if (!two) continue
  expansions.push([c, two.codePointAt(0), two.codePointAt(1), two])
  scalars.splice(scalars.indexOf(c), 1)
}
expansions.sort((x, y) => x[0] - y[0])
scalars.sort((x, y) => accent.compare(chr(x), chr(y)) || x - y)

// Primary ranks spaced by 1024, so a language can move a whole script into one gap.
const primary = new Map(), secondary = new Map(), members = new Map()
let rank = 0, previous = null
for (const c of scalars) {
  if (previous === null || base.compare(chr(previous), chr(c)) !== 0) rank += 1024
  primary.set(c, rank)
  if (!members.has(rank)) members.set(rank, c)
  previous = c
}

const marks = []
for (const [from, to] of [[0x300, 0x36f], [0x483, 0x489]]) for (let c = from; c <= to; c++)
  if (chr(c).normalize('NFD') === chr(c)) marks.push(c)
marks.sort((x, y) => accent.compare('q' + chr(x), 'q' + chr(y)) || x - y)
// 1 is a plain letter; marks take 4, 6, 8, ..., equal marks sharing one.
let weight = 2
previous = null
for (const m of marks) {
  if (previous === null || accent.compare('q' + chr(previous), 'q' + chr(m)) !== 0) weight += 2
  secondary.set(m, weight)
  previous = m
}
// A letter that only differs from its class by an accent ICU does not decompose (ø, ł, đ) sorts
// among the marked forms of that letter.
for (const c of scalars) {
  const head = members.get(primary.get(c))
  if (head === c || accent.compare(chr(head), chr(c)) === 0) { secondary.set(c, 1); continue }
  let at = 3
  for (const m of marks) if (accent.compare(chr(head) + chr(m), chr(c)) <= 0) at = secondary.get(m) + 1
  secondary.set(c, at)
}

// Where an expansion's accent stands among the marks: ß is after "śs" and before "şs".
for (const e of expansions) {
  e[3] = marks.reduce((at, m) => accent.compare(e[3][0] + chr(m) + e[3][1], chr(e[0])) <= 0 ? Math.max(at, secondary.get(m) + 1) : at, 3)
}

const bytes = (n, width) => Array.from({ length: width }, (_, i) => '\\x' + ((n >> (8 * i)) & 255).toString(16).padStart(2, '0')).join('')
const rootRows = [...scalars.map((c) => [c, primary.get(c), secondary.get(c)]),
  ...marks.map((m) => [m, 0, secondary.get(m)])].sort((x, y) => x[0] - y[0])

// ---------------------------------------------------------------- per language

const letters = scalars.filter((c) => /\p{L}/u.test(chr(c)))
const composed = []
for (let c = 0xc0; c <= 0x1eff; c++) {
  const s = chr(c), d = [...s.normalize('NFD')]
  if (d.length === 2 && s.toLowerCase() === s && primary.has(d[0].codePointAt(0)) && secondary.has(d[1].codePointAt(0)))
    composed.push({ first: d[0].codePointAt(0), second: 0, mark: d[1].codePointAt(0), text: s })
}
for (const [c] of expansions) composed.push({ first: c, second: 0, mark: 0, text: chr(c), expands: true })
const digraphs = ['aa', 'ch', 'cs', 'dd', 'dh', 'dz', 'dž', 'ff', 'gb', 'gh', 'gj', 'gw', 'gy', 'kp', 'kw', 'lj', 'll', 'ly', 'ng', 'nj', 'nw', 'ny', 'ph', 'rh', 'rr', 'sh', 'sz', 'th', 'ts', 'ty', 'xh', 'zh', 'zs']
  .map((s) => {
    const d = [...s.normalize('NFD')]
    return { first: d[0].codePointAt(0), second: d[1].codePointAt(0), mark: d[2] ? d[2].codePointAt(0) : 0, text: s }
  })

// The longest run of `ranks` that never falls: the letters a language leaves where they are.
function unmoved(ranks) {
  const tails = [], tailAt = [], back = []
  ranks.forEach((r, i) => {
    let lo = 0, hi = tails.length
    while (lo < hi) { const mid = (lo + hi) >> 1; if (tails[mid] <= r) lo = mid + 1; else hi = mid }
    tails[lo] = r; tailAt[lo] = i; back[i] = lo ? tailAt[lo - 1] : -1
  })
  const keep = new Set()
  for (let i = tailAt[tails.length - 1]; i >= 0; i = back[i]) keep.add(i)
  return keep
}

const tailorings = []
for (const lang of LANGS) {
  if (Intl.Collator.supportedLocalesOf(lang).length === 0) continue
  const lb = collator(lang, 'base'), la = collator(lang, 'accent')
  const lv = collator(lang, 'variant')
  const order = (x, y) => lv.compare(x.text, y.text)
  const singles = letters.map((c) => ({ first: c, second: 0, mark: 0, text: chr(c), root: primary.get(c) }))
    .sort((x, y) => order(x, y) || x.root - y.root)
  const plain = singles.filter((u) => secondary.get(u.first) === 1)
  const kept = unmoved(plain.map((u) => u.root))
  // A variant such as ł stays only while the language still calls it its plain letter.
  const keep = new Set(singles.flatMap((u, i) => (secondary.get(u.first) === 1 ? kept.has(plain.indexOf(u))
    : lb.compare(u.text, chr(members.get(u.root))) === 0 && kept.has(plain.findIndex((p) => p.first === members.get(u.root)))) ? [i] : []))
  const units = [
    ...singles.map((u, i) => ({ ...u, anchor: keep.has(i) })),
    ...composed.filter((u) => u.expands
      ? lb.compare(u.text, expansions.find((e) => e[0] === u.first).slice(1, 3).map(chr).join('')) !== 0
      : lb.compare(u.text, chr(u.first)) !== 0),
    // Two letters are one of the language's own when x-y against x-t is not y against t.
    // The probe must not be a candidate pair itself.
    ...digraphs.filter((u) => [...'abcdefghijklmnopqrstuvwxyz', 'zz'].some((t) =>
      !digraphs.some((d) => d.text === chr(u.first) + t) &&
      Math.sign(lb.compare(u.text, chr(u.first) + t)) !== Math.sign(lb.compare(u.text.slice(1), t)))),
  ].sort(order)
  const rows = []
  let weightAt = 0, sec = 1, head = ''
  units.forEach((u, i) => {
    if (u.anchor) { weightAt = u.root; sec = secondary.get(u.first); head = chr(members.get(u.root)); return }
    const before = units[i - 1]
    if (before && lb.compare(before.text, u.text) === 0) {
      if (lv.compare(before.text, u.text) !== 0) sec += 1
      // It stands after the accented forms of the letter it ties with that come before it.
      for (const m of marks) if (lv.compare(head + chr(m), u.text) < 0) sec = Math.max(sec, secondary.get(m) + 1)
    } else {
      const after = units.slice(i + 1).find((v) => v.anchor)
      if (after && lb.compare(u.text, after.text) === 0) { weightAt = after.root; sec = 2; head = after.text }
      // A script moved to the front still follows the digits.
      else { weightAt = Math.max(weightAt, primary.get(0x39)) + 1; sec = 1; head = u.text }
    }
    rows.push([u.first, u.second, u.mark, weightAt, sec])
  })
  // A language may order the accented forms of one letter its own way (Lithuanian ę and ė).
  for (const letter of new Set(composed.filter((u) => !u.expands).map((u) => u.first))) {
    const forms = composed.filter((u) => u.first === letter && !u.expands && lb.compare(u.text, chr(letter)) === 0)
    const rootOrder = [...forms].sort((x, y) => secondary.get(x.mark) - secondary.get(y.mark))
    const slots = rootOrder.map((u) => secondary.get(u.mark))
    const theirs = [...forms].sort((x, y) => la.compare(x.text, y.text) || secondary.get(x.mark) - secondary.get(y.mark))
    theirs.forEach((u, i) => { if (u !== rootOrder[i] && slots[i] !== secondary.get(u.mark)) rows.push([letter, 0, u.mark, primary.get(letter), slots[i]]) })
  }
  // A language may order the accents themselves differently (Vietnamese tones).
  const own = [...marks].sort((x, y) => la.compare('q' + chr(x), 'q' + chr(y)) || secondary.get(x) - secondary.get(y))
  const slots = marks.map((m) => secondary.get(m))
  own.forEach((m, i) => { if (secondary.get(m) !== slots[i]) rows.push([0, 0, m, 0, slots[i]]) })
  const upperFirst = collator(lang, 'variant').compare('A', 'a') < 0
  if (rows.length || upperFirst) tailorings.push({ lang, rows, upperFirst })
}

let out = `// Generated by scripts/gen_collation.mjs from ICU ${process.versions.icu}. Do not edit by hand.
use e.mem

// scalar(3) primary(3) secondary(1), sorted by scalar; a mark has primary 0.
fn root_table() -> str { ret "${rootRows.map(([c, p, s]) => bytes(c, 3) + bytes(p, 3) + bytes(s, 1)).join('')}" }

// scalar(3) first(3) second(3) secondary(1), for the letters that weigh as two.
fn expansion_table() -> str { ret "${expansions.map((e) => bytes(e[0], 3) + bytes(e[1], 3) + bytes(e[2], 3) + bytes(e[3], 1)).join('')}" }

// The rows that differ for a language: first(3) second(3) mark(3) primary(3) secondary(1).
fn tailoring(language: str) -> str {
`
for (const t of tailorings) if (t.rows.length)
  out += `    if mem.eq[u8](language, "${t.lang}") { ret "${t.rows.map((r) => bytes(r[0], 3) + bytes(r[1], 3) + bytes(r[2], 3) + bytes(r[3], 3) + bytes(r[4], 1)).join('')}" }\n`
out += `    ret ""
}

// Where þ weighs as t then h.
fn thorn_is_th(language: str) -> bool {
    ret ${LANGS.filter((l) => collator(l, 'base').compare('þ', 'th') === 0).map((l) => `mem.eq[u8](language, "${l}")`).join(' || ')}
}

fn upper_first(language: str) -> bool {
    ret ${tailorings.filter((t) => t.upperFirst).map((t) => `mem.eq[u8](language, "${t.lang}")`).join(' || ')}
}
`
writeFileSync(root + '/lib/e/text/collate_tables.e', out)
console.log('expansions', expansions.map((e) => chr(e[0])).join(''), 'root rows', rootRows.length, 'languages', tailorings.map((t) => t.lang + ':' + t.rows.length).join(' '))

// ---------------------------------------------------------------- fixture

// Words that exercise each language's own letters, in the order ICU gives them.
const common = ['a', 'A', 'ab', 'az', 'aa', 'z', 'Z', 'zz', 'o', 'ö', 'ô', 'ø', 'oz', 'e', 'é', 'è', 'ez', 'cote', 'coté', 'côte', 'côté',
  'resume', 'Resume', 'résumé', 'u', 'ü', 'uz', 'y', 'yz', 'v', 'w', 'va', 'wa', 's', 'ss', 'ß', 'st', 'a b', 'a-b', 'a_b', '1', 'a1', '!', '€', 'file9', 'file10', 'file010x']
const extra = {
  root: ['æ', 'œ', 'ð', 'þ', 'ł', 'đ', 'α', 'Ω', 'ω', 'ά', 'б', 'Б', 'я', 'ё', 'е', 'ж', 'й', 'и', '中', 'ず'],
  en: ['æ', 'ae', 'naive', 'naïve', 'O’Neil', 'ONeil'],
  de: ['Apfel', 'Äpfel', 'apfel', 'Arger', 'Ärger', 'Zug', 'Müller', 'Mueller', 'Muller', 'straße', 'strasse', 'Straße'],
  fr: ['été', 'etc', 'pêche', 'péché', 'pécher', 'pêcher', 'garçon', 'garcon'],
  es: ['n', 'ñ', 'nz', 'ñu', 'o', 'caña', 'cana', 'canz', 'chico', 'cz', 'llama', 'lz'],
  sv: ['å', 'ä', 'æ', 'Ängel', 'Åke', 'Örn', 'zebra', 'übel', 'yta'],
  fi: ['å', 'ä', 'š', 'ž', 'sz', 'Äiti', 'Öljy', 'zeta'],
  da: ['æ', 'å', 'Å', 'Aarhus', 'Århus', 'ærø', 'øl', 'zoo', 'Ø'],
  nb: ['æ', 'å', 'ärlig', 'øy', 'zulu', 'Aa'],
  pl: ['ą', 'ć', 'ę', 'ł', 'ń', 'ó', 'ś', 'ź', 'ż', 'lz', 'łąka', 'lato', 'zebra', 'źrebak', 'żaba'],
  cs: ['č', 'cz', 'ch', 'chata', 'h', 'hz', 'i', 'ř', 'rz', 'š', 'sz', 'ž', 'ďábel', 'á'],
  hu: ['cs', 'csap', 'cz', 'gy', 'gz', 'ny', 'nz', 'sz', 'szó', 'ő', 'ű', 'zs', 'zsák'],
  tr: ['ı', 'i', 'I', 'İ', 'ız', 'iz', 'ç', 'cz', 'ğ', 'gz', 'ş', 'sz', 'ışık', 'İzmir', 'Isparta'],
  et: ['š', 'z', 'ž', 't', 'õ', 'ä', 'x', 'šaht', 'zeta'],
  lt: ['ą', 'č', 'ė', 'į', 'y', 'j', 'i', 'š', 'ū', 'yla', 'jis'],
  lv: ['ā', 'č', 'ē', 'ģ', 'ķ', 'ļ', 'ņ', 'š', 'ž', 'gz', 'kz'],
  is: ['á', 'ð', 'é', 'í', 'þ', 'æ', 'ö', 'dz', 'zebra', 'þú'],
  hr: ['č', 'ć', 'đ', 'dž', 'dz', 'lj', 'lz', 'nj', 'nz', 'š', 'ž', 'džep'],
  ro: ['ă', 'â', 'î', 'ș', 'ț', 'az', 'iz', 'sz', 'tz'],
  uk: ['а', 'г', 'ґ', 'д', 'е', 'є', 'ж', 'и', 'і', 'ї', 'й', 'ь', 'ю', 'я'],
  vi: ['à', 'ả', 'ã', 'á', 'ạ', 'ă', 'â', 'đ', 'dz', 'ê', 'ơ', 'ư', 'ấn', 'ăn', 'an'],
  cy: ['ch', 'cz', 'dd', 'dz', 'ff', 'fz', 'ng', 'll', 'lz', 'rh', 'rz', 'th', 'tz', 'h'],
}
const q = (s) => '"' + s.replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"'
let fixture = `// Generated by scripts/gen_collation.mjs: word lists in the order ICU ${process.versions.icu} puts them for each
// locale. Every pair is compared both ways; the exit code is the locale's place in the list.
use e.io
use e.os
use e.text.collate
use e.text.locale
use e.mem

fn ordered(tag: str, words: []const str, code: i32) {
    var i = 0usize
    while i < words.len {
        var j = i + 1usize
        while j < words.len {
            if collate.locale_compare(tag, words[i], words[j], true) >= 0i32 || collate.locale_compare(tag, words[j], words[i], true) <= 0i32 {
                let ignored = io.print(tag)
                let ignored_space = io.print(" ")
                let ignored_left = io.print(words[i])
                let ignored_and = io.print(" ")
                let ignored_right = io.print(words[j])
                os.exit(code)
            }
            j += 1usize
        }
        i += 1usize
    }
}

`
const calls = []
let code = 0
for (const [lang, own] of Object.entries(extra)) {
  const c = new Intl.Collator(lang === 'root' ? 'und' : lang, { numeric: true })
  const seen = []
  // Words ICU calls equal (canonical equivalents) cannot stand in a strict order.
  for (const w of [...new Set([...common, ...own])].sort(c.compare)) if (!seen.length || c.compare(seen[seen.length - 1], w) !== 0) seen.push(w)
  code += 1
  fixture += `fn words_${lang}() {\n    var words: [${seen.length}]str = zero\n${seen.map((w, i) => `    words[${i}usize] = ${q(w)}`).join('\n')}\n    ordered("${lang}", words[0..], ${code}i32)\n}\n\n`
  calls.push(`    words_${lang}()`)
}
fixture += `fn main(a: *mem.Arena, args: []str) -> err {
${calls.join('\n')}
    // A region keeps its language's order, decomposed text compares as composed, and
    // \`e.text.locale\` passes its tag through.
    if collate.locale_compare("sv-SE", "z", "ö", false) >= 0i32 || collate.locale_compare("sv", "a\\xcc\\x88", "z", false) <= 0i32 { os.exit(90i32) }
    let (database, database_error) = locale.builtin(a)
    if database_error != ok { os.exit(91i32) }
    let (turkish, turkish_error) = locale.locale(&database, "tr-TR")
    let (german, german_error) = locale.locale(&database, "de")
    if turkish_error != ok || german_error != ok { os.exit(92i32) }
    if locale.compare(turkish, "ı", "i") >= 0i32 || locale.compare(german, "ı", "i") <= 0i32 || locale.compare(german, "Äpfel", "Zug") >= 0i32 { os.exit(93i32) }
    try io.print("text collate locales ok\\n")
    ret ok
}
`
const path = root + '/tests/selfhost/fixtures/link/text_collate_locales/src/main.e'
mkdirSync(dirname(path), { recursive: true })
writeFileSync(path, fixture)
