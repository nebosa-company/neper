// Deterministic x86-64 PE32+ executable linker for closed Neper programs.

use check
use codegen_x64
use emit_x64
use link_elf
use nir
use runtime_pe_x64

error InvalidExecutable

fn little_u16(output: *emit_x64.Buffer, value: usize) -> err {
    try emit_x64.byte(output, value % 256usize)
    ret emit_x64.byte(output, value / 256usize % 256usize)
}

fn pad_to(output: *emit_x64.Buffer, offset: usize) -> err {
    if output.count > offset { ret InvalidExecutable }
    while output.count < offset { try emit_x64.byte(output, 0usize) }
    ret ok
}

fn align_up(value: usize, alignment: usize) -> (usize, err) {
    if alignment == 0usize { ret (0usize, InvalidExecutable) }
    ret ((value + alignment - 1usize) / alignment * alignment, ok)
}

fn find_main(builder: *nir.Builder) -> (usize, err) {
    var at = 0usize
    while at < builder.function_count {
        if builder.functions[at].module_index == 0usize && check.same(builder.functions[at].name, "main") { ret (at, ok) }
        at += 1usize
    }
    ret (0usize, InvalidExecutable)
}

fn append_name(output: *emit_x64.Buffer, name: str, width: usize) -> err {
    if name.len > width { ret InvalidExecutable }
    var at = 0usize
    while at < name.len {
        try emit_x64.byte(output, usize(name[at]))
        at += 1usize
    }
    while at < width {
        try emit_x64.byte(output, 0usize)
        at += 1usize
    }
    ret ok
}

// The runtime's imports from KERNEL32 are listed by the runtime module, in the order the runtime
// first reaches them, so that the imports a prefix of the runtime needs are a prefix of the list.
// The descriptor, the lookup table, the address table and every thunk offset are computed from
// that list and `builder.runtime_prefix`, so nothing here names a symbol or an index.
//
// The runtime's own imports are library 0. A user `extern fn` bound by `@import` adds to them:
// its library joins the list in first-appearance order and its symbol joins that library's.
// Everything below is derived from those two orders, so a program with no `extern` lays out
// exactly as it did when there was only one library.
// Library 0 is the runtime's own and is fixed; a user library follows it, in the
// order `nir` enumerates them.
fn library_count(builder: *nir.Builder) -> usize {
    ret 1usize + nir.import_library_count(builder)
}

fn library_name(builder: *nir.Builder, library: usize) -> str {
    if library == 0usize { ret "KERNEL32.dll" }
    ret nir.import_library_name(builder, library - 1usize)
}

fn library_entry_count(builder: *nir.Builder, library: usize) -> usize {
    if library == 0usize { ret runtime_pe_x64.imports_within(builder.runtime_prefix) }
    ret nir.import_symbol_count(builder, library - 1usize)
}

fn library_entry_name(builder: *nir.Builder, library: usize, entry: usize) -> str {
    if library == 0usize { ret runtime_pe_x64.import_name(entry) }
    ret nir.import_symbol_name(builder, library - 1usize, entry)
}

fn reference_import_slot(builder: *nir.Builder, index: usize) -> (usize, usize, bool) {
    let (library, entry, found) = nir.import_slot_of(builder, index)
    if !found { ret (0usize, 0usize, false) }
    ret (library + 1usize, entry, true)
}

// Each entry is a 2-byte hint, the name, a terminator, and a pad to an even address.
fn import_name_size(name: str) -> usize {
    var size = name.len + 3usize
    if size % 2usize != 0usize { size += 1usize }
    ret size
}

// A library name is written in a field one byte longer than itself, terminated, and
// padded to an even address the same way. `KERNEL32.dll` in a 13-byte field is that
// rule applied to twelve characters, which is what it has always been.
fn library_name_size(name: str) -> usize {
    var size = name.len + 2usize
    if size % 2usize != 0usize { size += 1usize }
    ret size
}

// One descriptor per library and a null one after them.
fn import_descriptors_size(builder: *nir.Builder) -> usize {
    let descriptors = library_count(builder) + 1usize
    ret descriptors * 20usize
}

// Both thunk arrays hold one entry per import plus a null terminator, and every
// library has a pair.
fn import_thunks_size(builder: *nir.Builder) -> usize {
    var size = 0usize
    var library = 0usize
    while library < library_count(builder) {
        size += (library_entry_count(builder, library) + 1usize) * 8usize
        library += 1usize
    }
    ret size
}

fn import_lookup_address(builder: *nir.Builder, idata_address: usize, library: usize) -> usize {
    var address = idata_address + import_descriptors_size(builder)
    var at = 0usize
    while at < library {
        address += (library_entry_count(builder, at) + 1usize) * 8usize
        at += 1usize
    }
    ret address
}

fn import_address_table(builder: *nir.Builder, idata_address: usize, library: usize) -> usize {
    var address = idata_address + import_descriptors_size(builder) + import_thunks_size(builder)
    var at = 0usize
    while at < library {
        address += (library_entry_count(builder, at) + 1usize) * 8usize
        at += 1usize
    }
    ret address
}

fn import_dll_address(builder: *nir.Builder, idata_address: usize, library: usize) -> usize {
    var address = idata_address + import_descriptors_size(builder) + import_thunks_size(builder) * 2usize
    var at = 0usize
    while at < library {
        address += library_name_size(library_name(builder, at))
        at += 1usize
    }
    ret address
}

fn import_names_address(builder: *nir.Builder, idata_address: usize) -> usize {
    ret import_dll_address(builder, idata_address, library_count(builder))
}

fn import_thunk(builder: *nir.Builder, idata_address: usize, library: usize, entry: usize) -> usize {
    var address = import_names_address(builder, idata_address)
    var at = 0usize
    while at < library {
        var seen = 0usize
        while seen < library_entry_count(builder, at) {
            address += import_name_size(library_entry_name(builder, at, seen))
            seen += 1usize
        }
        at += 1usize
    }
    var within = 0usize
    while within < entry {
        address += import_name_size(library_entry_name(builder, library, within))
        within += 1usize
    }
    ret address
}

fn import_section_size(builder: *nir.Builder, idata_address: usize) -> usize {
    let last = library_count(builder) - 1usize
    ret import_thunk(builder, idata_address, last, library_entry_count(builder, last)) - idata_address
}

fn append_thunks(builder: *nir.Builder, output: *emit_x64.Buffer, idata_address: usize, library: usize) -> err {
    var at = 0usize
    while at < library_entry_count(builder, library) {
        try emit_x64.little_u64(output, import_thunk(builder, idata_address, library, at))
        at += 1usize
    }
    ret emit_x64.little_u64(output, 0usize)
}

fn append_import_name(output: *emit_x64.Buffer, name: str) -> err {
    try little_u16(output, 0usize)
    try append_name(output, name, name.len)
    try emit_x64.byte(output, 0usize)
    if output.count % 2usize != 0usize { try emit_x64.byte(output, 0usize) }
    ret ok
}

fn append_imports(builder: *nir.Builder, output: *emit_x64.Buffer, raw_offset: usize, idata_address: usize) -> err {
    var library = 0usize
    while library < library_count(builder) {
        try emit_x64.little_u32(output, import_lookup_address(builder, idata_address, library))
        try emit_x64.little_u32(output, 0usize)
        try emit_x64.little_u32(output, 0usize)
        try emit_x64.little_u32(output, import_dll_address(builder, idata_address, library))
        try emit_x64.little_u32(output, import_address_table(builder, idata_address, library))
        library += 1usize
    }
    try pad_to(output, raw_offset + import_descriptors_size(builder))
    library = 0usize
    while library < library_count(builder) {
        try append_thunks(builder, output, idata_address, library)
        library += 1usize
    }
    library = 0usize
    while library < library_count(builder) {
        try append_thunks(builder, output, idata_address, library)
        library += 1usize
    }
    library = 0usize
    while library < library_count(builder) {
        let name = library_name(builder, library)
        try append_name(output, name, library_name_size(name) - 1usize)
        try emit_x64.byte(output, 0usize)
        library += 1usize
    }
    library = 0usize
    while library < library_count(builder) {
        var at = 0usize
        while at < library_entry_count(builder, library) {
            try append_import_name(output, library_entry_name(builder, library, at))
            at += 1usize
        }
        library += 1usize
    }
    ret ok
}

// The globals area's contents. A zero-initialised one needs nothing written -- the section is
// padded with zeros anyway, which is what section 5's "zero-initialised" costs -- so only a scalar
// initialiser puts bytes here, little-endian at its own width.
fn append_globals(builder: *nir.Builder, output: *emit_x64.Buffer, area_offset: usize) -> err {
    var at = 0usize
    while at < builder.global_count {
        let item = builder.globals[at]
        if item.live && item.has_initial && item.initial != 0usize {
            try pad_to(output, area_offset + nir.global_area_offset(builder, at))
            var byte_at = 0usize
            var remaining = item.initial
            while byte_at < item.size {
                try emit_x64.byte(output, remaining % 256usize)
                remaining = remaining / 256usize
                byte_at += 1usize
            }
        }
        at += 1usize
    }
    ret ok
}

// How much of the runtime a program needs: the entry and its callees, which every program runs,
// and then up to the end of the last procedure the code reaches. The runtime's source is ordered
// so that a procedure calls only what precedes it, which is what lets a prefix stand in for the
// set -- one cut instead of a relocation table.
// ponytail: prefix, not per-procedure; a program that reaches `wait` carries `spawn` too.
fn runtime_prefix(builder: *nir.Builder, relocations: []codegen_x64.Relocation, relocation_count: usize) -> (usize, err) {
    var limit = runtime_pe_x64.floor()
    var at = 0usize
    while at < relocation_count {
        if !relocations[at].global && !relocations[at].resolved {
            let reference_index = relocations[at].function_ref
            if reference_index >= builder.function_ref_count { ret (0usize, InvalidExecutable) }
            let (end, found) = runtime_pe_x64.symbol_end(builder.function_refs[reference_index].name)
            if found && end > limit { limit = end }
        }
        at += 1usize
    }
    ret (limit, ok)
}

// `lines` and `table_at`, where the D206 table starts in `machine`, are what the image's
// DWARF is built from (D1583); an image with no line rows has none.
fn write(builder: *nir.Builder, machine: *emit_x64.Buffer, function_offsets: []usize, relocations: []codegen_x64.Relocation, relocation_count: usize, lines: []codegen_x64.LineEntry, table_at: usize, output: *emit_x64.Buffer) -> err {
    if builder.function_count > function_offsets.len || relocation_count > relocations.len { ret InvalidExecutable }
    codegen_x64.mark_live_globals(builder, relocations, relocation_count)
    let (main_index, main_error) = find_main(builder)
    if main_error != ok { ret main_error }
    // Seven section entries do not fit before 512 with the two the image always has.
    let debug = lines.len != 0usize && !builder.strip
    var headers_size = 512usize
    // A fourth section header ends past 512 as well.
    let resources = builder.rsrc.len != 0usize
    if debug || resources { headers_size = 1024usize }
    let text_address = 4096usize
    let (runtime_size, runtime_error) = runtime_prefix(builder, relocations, relocation_count)
    if runtime_error != ok { ret runtime_error }
    builder.runtime_prefix = runtime_size
    // (D1586) The code up to the `.nepersym` table; the table is a section of its own,
    // `.nepsym` -- a PE section name has eight bytes -- after `.idata`.
    if table_at > machine.count { ret InvalidExecutable }
    let table_size = machine.count - table_at
    let text_size = runtime_size + table_at
    let (text_raw_size, text_raw_error) = align_up(text_size, 512usize)
    if text_raw_error != ok { ret text_raw_error }
    let (text_virtual_size, text_virtual_error) = align_up(text_size, 4096usize)
    if text_virtual_error != ok { ret text_virtual_error }
    let idata_address = text_address + text_virtual_size
    let import_size = import_section_size(builder, idata_address)
    // Module-scope `var`s go at the end of `.idata`, which is already the one writable section in
    // the image -- the import address table has to be written by the loader, so this needs no
    // section of its own. Eight-aligned so the widest global is aligned whatever precedes it.
    let (globals_address, globals_align_error) = align_up(idata_address + import_size, 8usize)
    if globals_align_error != ok { ret globals_align_error }
    let globals_size = nir.global_area_size(builder)
    let idata_size = globals_address - idata_address + globals_size
    let (idata_raw_size, idata_raw_error) = align_up(idata_size, 512usize)
    if idata_raw_error != ok { ret idata_raw_error }
    let idata_raw_offset = headers_size + text_raw_size
    let (idata_virtual_size, idata_virtual_error) = align_up(idata_size, 4096usize)
    if idata_virtual_error != ok { ret idata_virtual_error }
    let table_address = idata_address + idata_virtual_size
    let table_raw_offset = idata_raw_offset + idata_raw_size
    let (table_raw_size, table_raw_error) = align_up(table_size, 512usize)
    if table_raw_error != ok { ret table_raw_error }
    let (table_virtual_size, table_virtual_error) = align_up(table_size, 4096usize)
    if table_virtual_error != ok { ret table_virtual_error }
    var sections = 2usize
    if table_size != 0usize { sections = 3usize }
    // `.rsrc` follows the table, ahead of the debug sections.
    let rsrc_address = table_address + table_virtual_size
    let rsrc_raw_offset = table_raw_offset + table_raw_size
    let (rsrc_raw_size, rsrc_raw_error) = align_up(builder.rsrc.len, 512usize)
    if rsrc_raw_error != ok { ret rsrc_raw_error }
    let (rsrc_virtual_size, rsrc_virtual_error) = align_up(builder.rsrc.len, 4096usize)
    if rsrc_virtual_error != ok { ret rsrc_virtual_error }
    if resources { sections += 1usize }
    let image_size = rsrc_address + rsrc_virtual_size
    let import_address_address = import_address_table(builder, idata_address, 0usize)

    try emit_x64.byte(output, 77usize)
    try emit_x64.byte(output, 90usize)
    try pad_to(output, 60usize)
    try emit_x64.little_u32(output, 128usize)
    try pad_to(output, 128usize)
    try emit_x64.byte(output, 80usize)
    try emit_x64.byte(output, 69usize)
    try emit_x64.byte(output, 0usize)
    try emit_x64.byte(output, 0usize)
    try little_u16(output, 34404usize)
    try little_u16(output, sections)
    try emit_x64.little_u32(output, 0usize)
    try emit_x64.little_u32(output, 0usize)
    try emit_x64.little_u32(output, 0usize)
    try little_u16(output, 240usize)
    try little_u16(output, 34usize)
    try little_u16(output, 523usize)
    try emit_x64.byte(output, 0usize)
    try emit_x64.byte(output, 0usize)
    try emit_x64.little_u32(output, text_raw_size)
    try emit_x64.little_u32(output, idata_raw_size + table_raw_size + rsrc_raw_size)
    try emit_x64.little_u32(output, 0usize)
    try emit_x64.little_u32(output, text_address)
    try emit_x64.little_u32(output, text_address)
    try emit_x64.little_u64(output, 5368709120usize)
    try emit_x64.little_u32(output, 4096usize)
    try emit_x64.little_u32(output, 512usize)
    try little_u16(output, 6usize)
    try little_u16(output, 0usize)
    try little_u16(output, 0usize)
    try little_u16(output, 0usize)
    try little_u16(output, 6usize)
    try little_u16(output, 0usize)
    try emit_x64.little_u32(output, 0usize)
    try emit_x64.little_u32(output, image_size)
    try emit_x64.little_u32(output, headers_size)
    try emit_x64.little_u32(output, 0usize)
    // IMAGE_SUBSYSTEM_WINDOWS_CUI, or _GUI for `--subsystem gui`.
    var subsystem = 3usize
    if builder.gui { subsystem = 2usize }
    try little_u16(output, subsystem)
    try little_u16(output, 256usize)
    // Stack reserve, then commit; heap reserve, then commit. Reserve is address space
    // and is committed on demand, so a large one costs nothing until it is used.
    //
    // A megabyte was the default and it was not enough: lowering recurses once per
    // level of a nested expression, through frames that carry a hundred or more
    // bindings, and the compiler emitting itself overflowed it (0xC00000FD) rather
    // than reporting anything. Sixteen leaves well over an order of magnitude of head
    // room against the deepest expression in this source.
    try emit_x64.little_u64(output, 16777216usize)
    try emit_x64.little_u64(output, 4096usize)
    try emit_x64.little_u64(output, 1048576usize)
    try emit_x64.little_u64(output, 4096usize)
    try emit_x64.little_u32(output, 0usize)
    try emit_x64.little_u32(output, 16usize)
    try pad_to(output, 272usize)
    try emit_x64.little_u32(output, idata_address)
    try emit_x64.little_u32(output, import_descriptors_size(builder))
    if resources {
        // The third data directory.
        try pad_to(output, 280usize)
        try emit_x64.little_u32(output, rsrc_address)
        try emit_x64.little_u32(output, builder.rsrc.len)
    }
    try pad_to(output, 360usize)
    try emit_x64.little_u32(output, import_address_address)
    try emit_x64.little_u32(output, import_thunks_size(builder))
    try pad_to(output, 392usize)

    try append_name(output, ".text", 8usize)
    try emit_x64.little_u32(output, text_size)
    try emit_x64.little_u32(output, text_address)
    try emit_x64.little_u32(output, text_raw_size)
    try emit_x64.little_u32(output, headers_size)
    try emit_x64.little_u32(output, 0usize)
    try emit_x64.little_u32(output, 0usize)
    try little_u16(output, 0usize)
    try little_u16(output, 0usize)
    try emit_x64.little_u32(output, 1610612768usize)

    try append_name(output, ".idata", 8usize)
    try emit_x64.little_u32(output, idata_size)
    try emit_x64.little_u32(output, idata_address)
    try emit_x64.little_u32(output, idata_raw_size)
    try emit_x64.little_u32(output, idata_raw_offset)
    try emit_x64.little_u32(output, 0usize)
    try emit_x64.little_u32(output, 0usize)
    try little_u16(output, 0usize)
    try little_u16(output, 0usize)
    try emit_x64.little_u32(output, 3221225536usize)
    if table_size != 0usize {
        try append_name(output, ".nepsym", 8usize)
        try emit_x64.little_u32(output, table_size)
        try emit_x64.little_u32(output, table_address)
        try emit_x64.little_u32(output, table_raw_size)
        try emit_x64.little_u32(output, table_raw_offset)
        try emit_x64.little_u32(output, 0usize)
        try emit_x64.little_u32(output, 0usize)
        try little_u16(output, 0usize)
        try little_u16(output, 0usize)
        // Initialised data, readable.
        try emit_x64.little_u32(output, 1073741888usize)
    }
    if resources {
        try append_name(output, ".rsrc", 8usize)
        try emit_x64.little_u32(output, builder.rsrc.len)
        try emit_x64.little_u32(output, rsrc_address)
        try emit_x64.little_u32(output, rsrc_raw_size)
        try emit_x64.little_u32(output, rsrc_raw_offset)
        try emit_x64.little_u32(output, 0usize)
        try emit_x64.little_u32(output, 0usize)
        try little_u16(output, 0usize)
        try little_u16(output, 0usize)
        try emit_x64.little_u32(output, 1073741888usize)
    }
    try pad_to(output, headers_size)

    let runtime_file = output.count
    try runtime_pe_x64.append(output, runtime_size)
    // `--arena` (D225): the size the entry reserves, a word in the runtime.
    let (arena_offset, found_arena) = runtime_pe_x64.symbol_offset("neper_arena_size")
    if !found_arena || arena_offset + 8usize > runtime_size { ret InvalidExecutable }
    var arena_remaining = nir.root_arena_bytes(builder)
    var arena_byte = 0usize
    while arena_byte < 8usize {
        output.bytes[runtime_file + arena_offset + arena_byte] = u8(arena_remaining % 256usize)
        arena_remaining = arena_remaining / 256usize
        arena_byte += 1usize
    }
    let machine_file = output.count
    try emit_x64.append_bytes(output, machine.bytes[0usize..table_at])
    let main_file = machine_file + function_offsets[main_index]
    try runtime_pe_x64.patch(output, runtime_file, text_address, main_file, import_address_address, runtime_size)
    var relocation_at = 0usize
    while relocation_at < relocation_count {
        if !relocations[relocation_at].resolved {
            let reference_index = relocations[relocation_at].function_ref
            // An imported call reads the slot the loader wrote, so what is patched is
            // the displacement from the instruction to that slot rather than to code.
            // A module-scope `var`: the displacement from the instruction to where the data
            // was laid out. The same arithmetic an imported slot needs, over a different table.
            // Its index is into the globals, so it is bounded there and not against the
            // function references -- which a program with more globals than calls has fewer of.
            if relocations[relocation_at].global {
                if reference_index >= builder.global_count { ret InvalidExecutable }
                let destination = globals_address + nir.global_area_offset(builder, reference_index)
                let site = machine_file + relocations[relocation_at].displacement_at
                let next_rva = text_address + site - headers_size + 4usize
                if destination < next_rva { ret InvalidExecutable }
                try emit_x64.patch_little_u32(output, site, destination - next_rva)
                relocations[relocation_at].resolved = true
                relocation_at += 1usize
                continue
            }
            if reference_index >= builder.function_ref_count { ret InvalidExecutable }
            let (import_library, import_entry, is_import) = reference_import_slot(builder, reference_index)
            if is_import {
                let slot = import_address_table(builder, idata_address, import_library) + import_entry * 8usize
                let site = machine_file + relocations[relocation_at].displacement_at
                let next_rva = text_address + site - headers_size + 4usize
                if slot < next_rva { ret InvalidExecutable }
                try emit_x64.patch_little_u32(output, site, slot - next_rva)
                relocations[relocation_at].resolved = true
            } else {
                let (runtime_offset, found_runtime) = runtime_pe_x64.symbol_offset(builder.function_refs[reference_index].name)
                if !found_runtime { ret InvalidExecutable }
                try emit_x64.patch_relative32(output, machine_file + relocations[relocation_at].displacement_at, runtime_file + runtime_offset)
                relocations[relocation_at].resolved = true
            }
        }
        relocation_at += 1usize
    }
    try pad_to(output, idata_raw_offset)
    try append_imports(builder, output, idata_raw_offset, idata_address)
    try append_globals(builder, output, idata_raw_offset + globals_address - idata_address)
    try pad_to(output, idata_raw_offset + idata_size)
    if output.count != idata_raw_offset + idata_size { ret InvalidExecutable }
    try pad_to(output, idata_raw_offset + idata_raw_size)
    if table_size != 0usize {
        // The table's entries made addresses, and each trap site's reference to it, from
        // `.text`, pointed at the section.
        try emit_x64.append_bytes(output, machine.bytes[table_at..machine.count])
        try codegen_x64.rebase_symbol_table(output, table_raw_offset, 5368709120usize + text_address + machine_file - headers_size)
        var site_at = 0usize
        while site_at < relocation_count {
            if codegen_x64.is_symbols_reference(builder, relocations[site_at]) {
                let site = machine_file + relocations[site_at].displacement_at
                let next_rva = text_address + site - headers_size + 4usize
                if table_address < next_rva { ret InvalidExecutable }
                try emit_x64.patch_little_u32(output, site, table_address - next_rva)
            }
            site_at += 1usize
        }
        try pad_to(output, table_raw_offset + table_raw_size)
    }
    if resources {
        try pad_to(output, rsrc_raw_offset)
        try emit_x64.append_bytes(output, builder.rsrc)
        var leaf = 0usize
        while leaf < builder.rsrc_entries {
            let at = builder.rsrc_entries_at + leaf * 16usize
            let within = usize(builder.rsrc[at]) + usize(builder.rsrc[at + 1usize]) * 256usize + usize(builder.rsrc[at + 2usize]) * 65536usize + usize(builder.rsrc[at + 3usize]) * 16777216usize
            try emit_x64.patch_little_u32(output, rsrc_raw_offset + at, rsrc_address + within)
            leaf += 1usize
        }
        try pad_to(output, rsrc_raw_offset + rsrc_raw_size)
    }
    if !debug { ret ok }
    ret append_debug(builder, output, function_offsets, lines, table_at, main_index, machine_file, headers_size, image_size, sections)
}

// (D1583) What a foreign debugger reads from a PE image, as MinGW's linker writes it:
// the DWARF of D1581 and D1582 in five sections after `.idata`, readable and
// discardable, whose names are longer than a section name's eight bytes and so are
// `/offset` into the COFF string table; and the COFF symbol table, a symbol per placed
// function, which that string table follows at the end of the file, mapped by nothing.
// Section 13 asks for CodeView here; that comes with the PDB writer (M4), and until
// then lldb and gdb read these.
fn append_debug(builder: *nir.Builder, output: *emit_x64.Buffer, function_offsets: []usize, lines: []codegen_x64.LineEntry, table_at: usize, main_index: usize, machine_file: usize, headers_size: usize, image_size: usize, sections: usize) -> err {
    let text_address = 4096usize
    let code_address = 5368709120usize + text_address + machine_file - headers_size
    var dwarf: link_elf.DwarfSections = zero
    try link_elf.write_dwarf(builder, output, function_offsets, lines, table_at, code_address, main_index, 512usize, false, &dwarf)
    let (raw_end, raw_end_error) = align_up(output.count, 512usize)
    if raw_end_error != ok { ret raw_end_error }
    try pad_to(output, raw_end)
    var starts: [5]usize = zero
    var ends: [5]usize = zero
    var names: [5]usize = zero
    starts[0usize] = dwarf.abbrev
    ends[0usize] = dwarf.abbrev_end
    names[0usize] = 4usize
    starts[1usize] = dwarf.loc
    ends[1usize] = dwarf.loc_end
    names[1usize] = 18usize
    starts[2usize] = dwarf.info
    ends[2usize] = dwarf.info_end
    names[2usize] = 29usize
    starts[3usize] = dwarf.line
    ends[3usize] = dwarf.line_end
    names[3usize] = 41usize
    starts[4usize] = dwarf.frame
    ends[4usize] = dwarf.frame_end
    names[4usize] = 53usize
    // An empty section (no var placed over part of its function leaves `.debug_loc`
    // empty) is left out: the loader refuses one that shares its address with the next.
    var address = image_size
    var section = 0usize
    var written = 0usize
    while section < 5usize {
        let entry = 392usize + (sections + written) * 40usize
        let size = ends[section] - starts[section]
        if size == 0usize {
            section += 1usize
            continue
        }
        let (raw_size, raw_size_error) = align_up(size, 512usize)
        if raw_size_error != ok { ret raw_size_error }
        let (virtual_size, virtual_size_error) = align_up(size, 4096usize)
        if virtual_size_error != ok { ret virtual_size_error }
        output.bytes[entry] = 47u8
        var digits: [4]u8 = zero
        var digit_count = 0usize
        var rest = names[section]
        while digit_count == 0usize || rest != 0usize {
            digits[digit_count] = u8(48usize + rest % 10usize)
            rest = rest / 10usize
            digit_count += 1usize
        }
        var digit_at = 0usize
        while digit_at < digit_count {
            output.bytes[entry + 1usize + digit_at] = digits[digit_count - 1usize - digit_at]
            digit_at += 1usize
        }
        try emit_x64.patch_little_u32(output, entry + 8usize, size)
        try emit_x64.patch_little_u32(output, entry + 12usize, address)
        try emit_x64.patch_little_u32(output, entry + 16usize, raw_size)
        try emit_x64.patch_little_u32(output, entry + 20usize, starts[section])
        // Initialised data, discardable, readable.
        try emit_x64.patch_little_u32(output, entry + 36usize, 1107296320usize)
        address += virtual_size
        section += 1usize
        written += 1usize
    }
    output.bytes[134usize] = u8(sections + written)
    try emit_x64.patch_little_u32(output, 208usize, address)
    // The symbols, then the string table: its size, the five section names, and a
    // `module.function` name per symbol.
    let symbols_offset = output.count
    var symbols = 0usize
    var name_at = 66usize
    var at = 0usize
    var placed_max = 0usize
    while at < builder.function_count {
        if codegen_x64.is_placed_after(builder, function_offsets, at, &placed_max) {
            try emit_x64.little_u32(output, 0usize)
            try emit_x64.little_u32(output, name_at)
            try emit_x64.little_u32(output, machine_file + function_offsets[at] - headers_size)
            try little_u16(output, 1usize)
            try little_u16(output, 32usize)
            try emit_x64.byte(output, 2usize)
            try emit_x64.byte(output, 0usize)
            name_at += builder.functions[at].module_name.len + builder.functions[at].name.len + 2usize
            symbols += 1usize
        }
        at += 1usize
    }
    try emit_x64.little_u32(output, name_at)
    try link_elf.append_blob(output, ".debug_abbrev\x00.debug_loc\x00.debug_info\x00.debug_line\x00.debug_frame\x00")
    at = 0usize
    placed_max = 0usize
    while at < builder.function_count {
        if codegen_x64.is_placed_after(builder, function_offsets, at, &placed_max) { try link_elf.function_name(output, builder.functions[at]) }
        at += 1usize
    }
    try emit_x64.patch_little_u32(output, 140usize, symbols_offset)
    try emit_x64.patch_little_u32(output, 144usize, symbols)
    ret ok
}

fn self_test() -> err {
    var functions: [1]nir.Function = zero
    var blocks: [1]nir.Block = zero
    var instructions: [1]nir.Instruction = zero
    var operands: [1]usize = zero
    var references: [1]nir.FunctionRef = zero
    var strings: [1]nir.StringConstant = zero
    var builder: nir.Builder = zero
    try nir.init(&builder, functions[..], blocks[..], instructions[..], operands[..], references[..], strings[..])
    builder.function_count = 1usize
    var main_function: nir.Function = zero
    main_function.name = "main"
    functions[0usize] = main_function
    var machine_storage: [1]u8 = zero
    var machine: emit_x64.Buffer = zero
    try emit_x64.init(&machine, machine_storage[..])
    try emit_x64.byte(&machine, 195usize)
    var offsets: [1]usize = zero
    var relocations: [1]codegen_x64.Relocation = zero
    var executable_storage: [8192]u8 = zero
    var executable: emit_x64.Buffer = zero
    try emit_x64.init(&executable, executable_storage[..])
    var lines: [1]codegen_x64.LineEntry = zero
    try write(&builder, &machine, offsets[..], relocations[..], 0usize, lines[0usize..0usize], machine.count, &executable)
    // The embedded runtime grows whenever a host intrinsic is added, which moves
    // every section that follows it. Only the header fields that sit ahead of the
    // runtime are checked at a literal offset; everything after is checked where
    // the layout above puts it, so a runtime change cannot silently invalidate
    // this test and a layout change still fails it.
    let headers_size = 512usize
    // No relocation reaches the runtime, so the image carries its floor: the entry and the
    // two procedures it calls (D150).
    let runtime_size = runtime_pe_x64.floor()
    let text_size = runtime_size + machine.count
    let (text_raw_size, text_raw_error) = align_up(text_size, 512usize)
    if text_raw_error != ok { ret text_raw_error }
    let (text_virtual_size, text_virtual_error) = align_up(text_size, 4096usize)
    if text_virtual_error != ok { ret text_virtual_error }
    let idata_raw_offset = headers_size + text_raw_size
    let idata_address = 4096usize + text_virtual_size
    let import_address_address = import_address_table(&builder, idata_address, 0usize)
    let code_at = headers_size + runtime_size
    // The import section holds the imports the kept runtime reaches -- four, for the floor --
    // and is rounded up to the file alignment, which used to be a literal 1024 for all 25.
    let (idata_raw_size, idata_raw_error) = align_up(import_section_size(&builder, idata_address), 512usize)
    if idata_raw_error != ok { ret idata_raw_error }
    if executable.count != idata_raw_offset + idata_raw_size { ret InvalidExecutable }
    if executable.bytes[0usize] != 77u8 || executable.bytes[1usize] != 90u8 || executable.bytes[60usize] != 128u8 { ret InvalidExecutable }
    if executable.bytes[128usize] != 80u8 || executable.bytes[129usize] != 69u8 || executable.bytes[132usize] != 100u8 || executable.bytes[133usize] != 134u8 || executable.bytes[134usize] != 2u8 { ret InvalidExecutable }
    if executable.bytes[168usize] != 0u8 || executable.bytes[169usize] != 16u8 { ret InvalidExecutable }
    if executable.bytes[272usize] != u8(idata_address % 256usize) || executable.bytes[273usize] != u8((idata_address / 256usize) % 256usize) { ret InvalidExecutable }
    if executable.bytes[360usize] != u8(import_address_address % 256usize) || executable.bytes[361usize] != u8((import_address_address / 256usize) % 256usize) { ret InvalidExecutable }
    if executable.bytes[392usize] != 46u8 || executable.bytes[432usize] != 46u8 { ret InvalidExecutable }
    // The runtime's first import thunk, patched to reach entry 0 of the address table --
    // the first import the entry reaches is the first in the list: `patch_import` writes
    // the displacement from the instruction after it.
    // The thunk sits two bytes later since D225: the arena size is read from a word
    // rather than an immediate, and three more since D5930: it stands in a register.
    let first_import = import_address_address - 4141usize
    if executable.bytes[512usize] != 83u8 { ret InvalidExecutable }
    if executable.bytes[553usize] != u8(first_import % 256usize) || executable.bytes[554usize] != u8((first_import / 256usize) % 256usize) { ret InvalidExecutable }
    if executable.bytes[code_at] != 195u8 { ret InvalidExecutable }
    // The import directory's first name RVA, which points 40 bytes into idata.
    let first_name_rva = import_lookup_address(&builder, idata_address, 0usize)
    if executable.bytes[idata_raw_offset] != u8(first_name_rva % 256usize) || executable.bytes[idata_raw_offset + 1usize] != u8((first_name_rva / 256usize) % 256usize) { ret InvalidExecutable }
    // The library name and the first import name, both at offsets derived from the
    // import list rather than written down: adding a symbol moves them, and a literal
    // here is the thing that made adding one a hazard.
    let dll_at = idata_raw_offset + import_dll_address(&builder, idata_address, 0usize) - idata_address
    let first_name_at = idata_raw_offset + import_thunk(&builder, idata_address, 0usize, 0usize) - idata_address + 2usize
    if executable.bytes[dll_at] != 75u8 || executable.bytes[first_name_at] != runtime_pe_x64.import_name(0usize)[0usize] { ret InvalidExecutable }
    ret ok
}
