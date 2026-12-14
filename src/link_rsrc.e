// The PE `.rsrc` section (T127): an icon, the version block Explorer reads and an application
// manifest, from the file `--resources` names. The section is built as if it sat at address
// zero; the linker adds its address to each data entry.

use emit_x64

type Resources = struct {
    bytes: []u8,
    entries_at: usize,
    entries: usize,
}

// What the resources file says. Lines are `key = value`; `#` starts a comment line.
type Spec = struct {
    icon: str,
    manifest: str,
    version: str,
    company: str,
    product: str,
    description: str,
    copyright: str,
}

fn same(left: str, right: str) -> bool {
    if left.len != right.len { ret false }
    var at = 0usize
    while at < left.len {
        if left[at] != right[at] { ret false }
        at += 1usize
    }
    ret true
}

fn trim(text: str) -> str {
    var start = 0usize
    var end = text.len
    while start < end && (text[start] == 32u8 || text[start] == 9u8) { start += 1usize }
    while end > start && (text[end - 1usize] == 32u8 || text[end - 1usize] == 9u8 || text[end - 1usize] == 13u8) { end = end - 1usize }
    ret text[start..end]
}

// The second result is "" or what is wrong with the file.
fn parse(text: str) -> (Spec, str) {
    var spec: Spec = zero
    var at = 0usize
    if text.len >= 3usize && text[0usize] == 239u8 && text[1usize] == 187u8 && text[2usize] == 191u8 { at = 3usize }
    while at < text.len {
        var end = at
        while end < text.len && text[end] != 10u8 { end += 1usize }
        let line = trim(text[at..end])
        at = end + 1usize
        if line.len == 0usize || line[0usize] == 35u8 { continue }
        var split = 0usize
        while split < line.len && line[split] != 61u8 { split += 1usize }
        if split == line.len { ret (spec, "a line of the resources file has no `=`") }
        let key = trim(line[0usize..split])
        let value = trim(line[split + 1usize..line.len])
        var known = false
        if same(key, "icon") {
            spec.icon = value
            known = true
        }
        if same(key, "manifest") {
            spec.manifest = value
            known = true
        }
        if same(key, "version") {
            spec.version = value
            known = true
        }
        if same(key, "company") {
            spec.company = value
            known = true
        }
        if same(key, "product") {
            spec.product = value
            known = true
        }
        if same(key, "description") {
            spec.description = value
            known = true
        }
        if same(key, "copyright") {
            spec.copyright = value
            known = true
        }
        if !known { ret (spec, "the resources file has an unknown key; the keys are icon, manifest, version, company, product, description and copyright") }
    }
    ret (spec, "")
}

fn u16_le(bytes: []const u8, at: usize) -> usize {
    ret usize(bytes[at]) + usize(bytes[at + 1usize]) * 256usize
}

fn u32_le(bytes: []const u8, at: usize) -> usize {
    ret u16_le(bytes, at) + u16_le(bytes, at + 2usize) * 65536usize
}

fn put_u16(out: *emit_x64.Buffer, value: usize) -> err {
    try emit_x64.byte(out, value % 256usize)
    ret emit_x64.byte(out, value / 256usize % 256usize)
}

fn align_to(out: *emit_x64.Buffer, alignment: usize) -> err {
    while out.count % alignment != 0usize { try emit_x64.byte(out, 0usize) }
    ret ok
}

fn patch_u16(out: *emit_x64.Buffer, at: usize, value: usize) {
    out.bytes[at] = u8(value % 256usize)
    out.bytes[at + 1usize] = u8(value / 256usize % 256usize)
}

// UTF-8 as UTF-16LE with a terminating zero; the result is the units written, the zero counted.
fn put_utf16(out: *emit_x64.Buffer, text: str) -> (usize, err) {
    var units = 0usize
    var at = 0usize
    while at < text.len {
        let lead = usize(text[at])
        var code = lead
        var more = 0usize
        if lead >= 240usize {
            code = lead % 8usize
            more = 3usize
        } else {
            if lead >= 224usize {
                code = lead % 16usize
                more = 2usize
            } else {
                if lead >= 192usize {
                    code = lead % 32usize
                    more = 1usize
                }
            }
        }
        at += 1usize
        while more > 0usize && at < text.len {
            code = code * 64usize + usize(text[at]) % 64usize
            at += 1usize
            more = more - 1usize
        }
        if code >= 65536usize {
            let rest = code - 65536usize
            let high = put_u16(out, 55296usize + rest / 1024usize % 1024usize)
            if high != ok { ret (0usize, high) }
            code = 56320usize + rest % 1024usize
            units += 1usize
        }
        let low = put_u16(out, code)
        if low != ok { ret (0usize, low) }
        units += 1usize
    }
    let end = put_u16(out, 0usize)
    if end != ok { ret (0usize, end) }
    ret (units + 1usize, ok)
}

// One node of a version resource: its length is patched when it closes. `kind` is 1 where
// the value is text.
fn open_node(out: *emit_x64.Buffer, key: str, value_length: usize, kind: usize) -> (usize, err) {
    let aligned = align_to(out, 4usize)
    if aligned != ok { ret (0usize, aligned) }
    let start = out.count
    let a = put_u16(out, 0usize)
    if a != ok { ret (0usize, a) }
    let b = put_u16(out, value_length)
    if b != ok { ret (0usize, b) }
    let c = put_u16(out, kind)
    if c != ok { ret (0usize, c) }
    let (_, key_error) = put_utf16(out, key)
    if key_error != ok { ret (0usize, key_error) }
    ret (start, align_to(out, 4usize))
}

fn close_node(out: *emit_x64.Buffer, start: usize) {
    patch_u16(out, start, out.count - start)
}

fn put_string(out: *emit_x64.Buffer, key: str, value: str) -> err {
    if value.len == 0usize { ret ok }
    let (start, open_error) = open_node(out, key, 0usize, 1usize)
    if open_error != ok { ret open_error }
    let (units, value_error) = put_utf16(out, value)
    if value_error != ok { ret value_error }
    patch_u16(out, start + 2usize, units)
    close_node(out, start)
    ret ok
}

// `1.2.3.4`, the parts left out being zero, as the two words of VS_FIXEDFILEINFO.
fn parse_version(text: str) -> (usize, usize, bool) {
    var parts: [4]usize = zero
    var part = 0usize
    var digits = 0usize
    var at = 0usize
    while at < text.len {
        let byte = text[at]
        if byte == 46u8 {
            if digits == 0usize || part == 3usize { ret (0usize, 0usize, false) }
            part += 1usize
            digits = 0usize
        } else {
            if byte < 48u8 || byte > 57u8 { ret (0usize, 0usize, false) }
            parts[part] = parts[part] * 10usize + usize(byte - 48u8)
            if parts[part] > 65535usize { ret (0usize, 0usize, false) }
            digits += 1usize
        }
        at += 1usize
    }
    if text.len != 0usize && digits == 0usize { ret (0usize, 0usize, false) }
    ret (parts[0usize] * 65536usize + parts[1usize], parts[2usize] * 65536usize + parts[3usize], true)
}

fn version_resource(out: *emit_x64.Buffer, spec: *Spec, high: usize, low: usize, is_dll: bool) -> err {
    let (root, root_error) = open_node(out, "VS_VERSION_INFO", 52usize, 0usize)
    if root_error != ok { ret root_error }
    // VS_FIXEDFILEINFO: signature, structure version, file and product versions, flags,
    // VOS_NT_WINDOWS32, VFT_APP or VFT_DLL.
    try emit_x64.little_u32(out, 4277077181usize)
    try emit_x64.little_u32(out, 65536usize)
    try emit_x64.little_u32(out, high)
    try emit_x64.little_u32(out, low)
    try emit_x64.little_u32(out, high)
    try emit_x64.little_u32(out, low)
    try emit_x64.little_u32(out, 63usize)
    try emit_x64.little_u32(out, 0usize)
    try emit_x64.little_u32(out, 262148usize)
    var file_type = 1usize
    if is_dll { file_type = 2usize }
    try emit_x64.little_u32(out, file_type)
    try emit_x64.little_u32(out, 0usize)
    try emit_x64.little_u32(out, 0usize)
    try emit_x64.little_u32(out, 0usize)
    let (strings, strings_error) = open_node(out, "StringFileInfo", 0usize, 1usize)
    if strings_error != ok { ret strings_error }
    // US English, UTF-16.
    let (table, table_error) = open_node(out, "040904B0", 0usize, 1usize)
    if table_error != ok { ret table_error }
    try put_string(out, "CompanyName", spec.company)
    try put_string(out, "FileDescription", spec.description)
    try put_string(out, "FileVersion", spec.version)
    try put_string(out, "LegalCopyright", spec.copyright)
    try put_string(out, "ProductName", spec.product)
    try put_string(out, "ProductVersion", spec.version)
    close_node(out, table)
    close_node(out, strings)
    let (variables, variables_error) = open_node(out, "VarFileInfo", 0usize, 1usize)
    if variables_error != ok { ret variables_error }
    let (translation, translation_error) = open_node(out, "Translation", 4usize, 0usize)
    if translation_error != ok { ret translation_error }
    try put_u16(out, 1033usize)
    try put_u16(out, 1200usize)
    close_node(out, translation)
    close_node(out, variables)
    close_node(out, root)
    ret ok
}

// A directory's header: no named entries, `ids` numbered ones.
fn put_directory(out: *emit_x64.Buffer, ids: usize) -> err {
    try emit_x64.little_u32(out, 0usize)
    try emit_x64.little_u32(out, 0usize)
    try emit_x64.little_u32(out, 0usize)
    try put_u16(out, 0usize)
    ret put_u16(out, ids)
}

fn put_entry(out: *emit_x64.Buffer, id: usize, offset: usize, directory: bool) -> err {
    try emit_x64.little_u32(out, id)
    var high = 0usize
    if directory { high = 2147483648usize }
    ret emit_x64.little_u32(out, offset + high)
}

// Fills `out` with the section. `icon` is an .ico file and `manifest` the XML, either empty
// when the spec names none. The second result is "" or what is wrong with the input.
fn build(out: *emit_x64.Buffer, spec: *Spec, icon: []const u8, manifest: []const u8, is_dll: bool, version_out: *emit_x64.Buffer) -> (Resources, str) {
    var result: Resources = zero
    let too_big = "the resources do not fit"
    var images = 0usize
    if spec.icon.len != 0usize {
        if icon.len < 6usize || u16_le(icon, 0usize) != 0usize || u16_le(icon, 2usize) != 1usize { ret (result, "the icon is not an .ico file") }
        images = u16_le(icon, 4usize)
        if images == 0usize || images > 16usize || icon.len < 6usize + images * 16usize { ret (result, "the icon holds no images, or more than 16") }
        var image = 0usize
        while image < images {
            let size = u32_le(icon, 6usize + image * 16usize + 8usize)
            let offset = u32_le(icon, 6usize + image * 16usize + 12usize)
            if offset > icon.len || size > icon.len - offset { ret (result, "the icon file is cut short") }
            image += 1usize
        }
    }
    let (high, low, version_ok) = parse_version(spec.version)
    if !version_ok { ret (result, "version is not up to four numbers from 0 to 65535 separated by dots") }
    let versioned = spec.version.len != 0usize || spec.company.len != 0usize || spec.product.len != 0usize || spec.description.len != 0usize || spec.copyright.len != 0usize
    if versioned && version_resource(version_out, spec, high, low, is_dll) != ok { ret (result, too_big) }

    // The leaves, in the order the tree needs them: type ascending, then id.
    var types: [20]usize = zero
    var ids: [20]usize = zero
    var leaves = 0usize
    var image = 0usize
    while image < images {
        types[leaves] = 3usize
        ids[leaves] = image + 1usize
        leaves += 1usize
        image += 1usize
    }
    if images != 0usize {
        types[leaves] = 14usize
        ids[leaves] = 1usize
        leaves += 1usize
    }
    if versioned {
        types[leaves] = 16usize
        ids[leaves] = 1usize
        leaves += 1usize
    }
    if spec.manifest.len != 0usize {
        types[leaves] = 24usize
        // CREATEPROCESS_MANIFEST_RESOURCE_ID, or the one a DLL's is read from.
        ids[leaves] = 1usize
        if is_dll { ids[leaves] = 2usize }
        leaves += 1usize
    }
    if leaves == 0usize { ret (result, "the resources file names nothing to add") }
    var groups = 0usize
    var at = 0usize
    while at < leaves {
        if at == 0usize || types[at] != types[at - 1usize] { groups += 1usize }
        at += 1usize
    }
    // Root, a directory per type, a language directory per leaf, the data entries, the data.
    let types_at = 16usize + groups * 8usize
    let languages_at = types_at + groups * 16usize + leaves * 8usize
    let entries_at = languages_at + leaves * 24usize
    let data_at = entries_at + leaves * 16usize

    if put_directory(out, groups) != ok { ret (result, too_big) }
    var type_offset = types_at
    at = 0usize
    while at < leaves {
        var end = at
        while end < leaves && types[end] == types[at] { end += 1usize }
        if put_entry(out, types[at], type_offset, true) != ok { ret (result, too_big) }
        type_offset += 16usize + (end - at) * 8usize
        at = end
    }
    at = 0usize
    while at < leaves {
        var end = at
        while end < leaves && types[end] == types[at] { end += 1usize }
        if put_directory(out, end - at) != ok { ret (result, too_big) }
        while at < end {
            if put_entry(out, ids[at], languages_at + at * 24usize, true) != ok { ret (result, too_big) }
            at += 1usize
        }
    }
    at = 0usize
    while at < leaves {
        if put_directory(out, 1usize) != ok || put_entry(out, 1033usize, entries_at + at * 16usize, false) != ok { ret (result, too_big) }
        at += 1usize
    }
    // Data entries, filled as each blob lands.
    while out.count < data_at {
        if emit_x64.byte(out, 0usize) != ok { ret (result, too_big) }
    }
    at = 0usize
    while at < leaves {
        if align_to(out, 8usize) != ok { ret (result, too_big) }
        let start = out.count
        var wrote = ok
        if types[at] == 3usize {
            let entry = 6usize + (ids[at] - 1usize) * 16usize
            let offset = u32_le(icon, entry + 12usize)
            wrote = emit_x64.append_bytes(out, icon[offset..offset + u32_le(icon, entry + 8usize)])
        }
        if types[at] == 14usize {
            // The .ico directory with each image's file offset replaced by its resource id.
            wrote = emit_x64.append_bytes(out, icon[0usize..6usize])
            image = 0usize
            while image < images && wrote == ok {
                let entry = 6usize + image * 16usize
                wrote = emit_x64.append_bytes(out, icon[entry..entry + 12usize])
                if wrote == ok { wrote = put_u16(out, image + 1usize) }
                image += 1usize
            }
        }
        if types[at] == 16usize { wrote = emit_x64.append_bytes(out, version_out.bytes[0usize..version_out.count]) }
        if types[at] == 24usize { wrote = emit_x64.append_bytes(out, manifest) }
        if wrote != ok { ret (result, too_big) }
        let entry_at = entries_at + at * 16usize
        if emit_x64.patch_little_u32(out, entry_at, start) != ok || emit_x64.patch_little_u32(out, entry_at + 4usize, out.count - start) != ok { ret (result, too_big) }
        at += 1usize
    }
    result.bytes = out.bytes[0usize..out.count]
    result.entries_at = entries_at
    result.entries = leaves
    ret (result, "")
}
