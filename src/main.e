use e.io
use e.mem
use e.os
use artifact_hash
use assets
use binary
use check
use decimal
use codegen_x64
use codegen_a64
use em
use em_link
use layout
use error_table
use emit_x64
use emit_a64
use graph
use lookup
use stats
use lex
use link_elf
use link_elf_a64
use link_image_a64
use link_macho
use link_pe
use link_rsrc
use lower
use nir
use object_coff
use object_elf
use parse
use platform
use project
use regalloc
use resolve
use source
use spirv
use msl
use wasm
use syntax
use tool

error DiagnosticWrite

fn expect(s: *lex.Scanner, kind: lex.Kind, start: usize, end: usize, line: usize, column: usize) -> err {
    let current = lex.next(s)
    if current.kind != kind || usize(current.start) != start || usize(current.end) != end { ret lex.InvalidSource }
    // The line and column are derived from the offset (D315), here without a table.
    var no_lines: [1]usize = zero
    if lex.line_of(s.source, no_lines[0usize..0usize], usize(current.start)) != line || lex.column_of(s.source, no_lines[0usize..0usize], usize(current.start)) != column {
        ret lex.InvalidSource
    }
    ret ok
}

fn validate_test_parse(text: str) -> err {
    var nodes: [64]syntax.Node = zero
    var children: [512]u32 = zero
    var tree: parse.Tree = zero
    try parse.init_tree(&tree, nodes[..], children[..])
    ret parse.parse(&tree, text)
}

fn self_test(a: *mem.Arena) -> err {
    var basic = lex.init("use e.io\r\nfn main() -> err { // note\n    ret ok\n}\n")
    let basic_use = lex.next(&basic)
    if basic_use.kind != .KwUse || usize(basic_use.start) != 0usize || usize(basic_use.end) != 3usize { ret lex.InvalidSource }
    let basic_e = lex.next(&basic)
    if basic_e.kind != .Identifier || usize(basic_e.start) != 4usize || usize(basic_e.end) != 5usize { ret lex.InvalidSource }
    var basic_pair: [2]lex.Token = zero
    basic_pair[0usize] = basic_use
    basic_pair[1usize] = basic_e
    if lex.leading_start(basic_pair[..], 0usize) != 0usize || lex.leading_start(basic_pair[..], 1usize) != 3usize { ret lex.InvalidSource }
    try expect(&basic, .PunctDot, 5usize, 6usize, 1usize, 6usize)
    try expect(&basic, .Identifier, 6usize, 8usize, 1usize, 7usize)
    try expect(&basic, .Newline, 8usize, 10usize, 1usize, 9usize)
    try expect(&basic, .KwFn, 10usize, 12usize, 2usize, 1usize)
    try expect(&basic, .Identifier, 13usize, 17usize, 2usize, 4usize)
    try expect(&basic, .PunctLParen, 17usize, 18usize, 2usize, 8usize)
    try expect(&basic, .PunctRParen, 18usize, 19usize, 2usize, 9usize)
    try expect(&basic, .PunctArrow, 20usize, 22usize, 2usize, 11usize)
    try expect(&basic, .Identifier, 23usize, 26usize, 2usize, 14usize)
    try expect(&basic, .PunctLBrace, 27usize, 28usize, 2usize, 18usize)
    try expect(&basic, .Newline, 36usize, 37usize, 2usize, 27usize)
    try expect(&basic, .KwRet, 41usize, 44usize, 3usize, 5usize)
    try expect(&basic, .KwOk, 45usize, 47usize, 3usize, 9usize)
    try expect(&basic, .Newline, 47usize, 48usize, 3usize, 11usize)
    try expect(&basic, .PunctRBrace, 48usize, 49usize, 4usize, 1usize)
    try expect(&basic, .Newline, 49usize, 50usize, 4usize, 2usize)
    try expect(&basic, .Eof, 50usize, 50usize, 5usize, 1usize)

    var operators = lex.init("... .. -> == != <= >= << >> +% -% *% += -= *= /= %= +%= -%= *%= <<= >>= &= ^= |= && ||")
    try expect(&operators, .PunctEllipsis, 0usize, 3usize, 1usize, 1usize)
    try expect(&operators, .PunctRange, 4usize, 6usize, 1usize, 5usize)
    try expect(&operators, .PunctArrow, 7usize, 9usize, 1usize, 8usize)
    var count = 3usize
    while true {
        let current = lex.next(&operators)
        if current.kind == .Eof { break }
        if current.kind == .Invalid { ret lex.InvalidSource }
        count += 1usize
    }
    if count != 27usize { ret lex.InvalidSource }

    var literals = lex.init("_ 123u64 1.5f32 \"x\\n\" 'a'")
    try expect(&literals, .PunctUnderscore, 0usize, 1usize, 1usize, 1usize)
    try expect(&literals, .Integer, 2usize, 8usize, 1usize, 3usize)
    try expect(&literals, .Float, 9usize, 15usize, 1usize, 10usize)
    try expect(&literals, .String, 16usize, 21usize, 1usize, 17usize)
    try expect(&literals, .Character, 22usize, 25usize, 1usize, 23usize)
    try expect(&literals, .Eof, 25usize, 25usize, 1usize, 26usize)

    var advanced = lex.init("1e-9f64 r#\"a\n\"#")
    try expect(&advanced, .Float, 0usize, 7usize, 1usize, 1usize)
    try expect(&advanced, .RawString, 8usize, 15usize, 1usize, 9usize)
    try expect(&advanced, .Eof, 15usize, 15usize, 2usize, 3usize)

    let valid_numbers = lex.validate("0 1_000i64 0xFFu8 0o777usize 0b1010 1.25f16 2e+3f32 3.0f64 4.0bf16")
    if valid_numbers != ok { ret lex.InvalidSource }
    if lex.validate("0x") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("0xG") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("0b2") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("0o8") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1__2") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1_") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1e") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1e+") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1e_2") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1.0u8") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1f32") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1.0bf32") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("1.0f128") != lex.InvalidSource { ret lex.InvalidSource }

    var unicode = lex.init("\"é\" name")
    try expect(&unicode, .String, 0usize, 4usize, 1usize, 1usize)
    try expect(&unicode, .Identifier, 5usize, 9usize, 1usize, 5usize)
    var no_lines: [1]usize = zero
    var positioned = lex.init("\xEF\xBB\xBF\"😀é\"\r\nx")
    let positioned_string = lex.next(&positioned)
    if positioned_string.kind != .String || usize(positioned_string.start) != 3usize || usize(positioned_string.end) != 11usize { ret lex.InvalidSource }
    // The end position and the UTF-16 columns are derived from the source (D315).
    let positioned_string_span = lex.span_of(positioned.source, no_lines[0usize..0usize], positioned_string)
    if positioned_string_span.line != 1usize || positioned_string_span.column != 1usize || positioned_string_span.end_line != 1usize || positioned_string_span.end_column != 5usize { ret lex.InvalidSource }
    if positioned_string_span.column_utf16 != 1usize || positioned_string_span.end_column_utf16 != 6usize { ret lex.InvalidSource }
    let positioned_newline = lex.next(&positioned)
    if positioned_newline.kind != .Newline || usize(positioned_newline.start) != 11usize || usize(positioned_newline.end) != 13usize { ret lex.InvalidSource }
    let positioned_newline_span = lex.span_of(positioned.source, no_lines[0usize..0usize], positioned_newline)
    if positioned_newline_span.line != 1usize || positioned_newline_span.column != 5usize || positioned_newline_span.end_line != 2usize || positioned_newline_span.end_column != 1usize { ret lex.InvalidSource }
    if positioned_newline_span.column_utf16 != 6usize || positioned_newline_span.end_column_utf16 != 1usize { ret lex.InvalidSource }
    let positioned_name = lex.next(&positioned)
    if positioned_name.kind != .Identifier || usize(positioned_name.start) != 13usize || usize(positioned_name.end) != 14usize { ret lex.InvalidSource }
    let positioned_name_span = lex.span_of(positioned.source, no_lines[0usize..0usize], positioned_name)
    if positioned_name_span.line != 2usize || positioned_name_span.column != 1usize || positioned_name_span.end_line != 2usize || positioned_name_span.end_column != 2usize { ret lex.InvalidSource }
    if positioned_name_span.column_utf16 != 1usize || positioned_name_span.end_column_utf16 != 2usize { ret lex.InvalidSource }
    var invalid_scalar = lex.init("😀x")
    let invalid_scalar_token = lex.next(&invalid_scalar)
    if invalid_scalar_token.kind != .Invalid || usize(invalid_scalar_token.start) != 0usize || usize(invalid_scalar_token.end) != 4usize { ret lex.InvalidSource }
    let invalid_scalar_span = lex.span_of(invalid_scalar.source, no_lines[0usize..0usize], invalid_scalar_token)
    if invalid_scalar_span.column != 1usize || invalid_scalar_span.end_column != 2usize || invalid_scalar_span.column_utf16 != 1usize || invalid_scalar_span.end_column_utf16 != 3usize { ret lex.InvalidSource }
    let after_invalid_scalar = lex.next(&invalid_scalar)
    if after_invalid_scalar.kind != .Identifier || usize(after_invalid_scalar.start) != 4usize || lex.column_of(invalid_scalar.source, no_lines[0usize..0usize], usize(after_invalid_scalar.start)) != 2usize || lex.span_of(invalid_scalar.source, no_lines[0usize..0usize], after_invalid_scalar).column_utf16 != 3usize { ret lex.InvalidSource }
    var invalid_sequence = lex.init("\xF0\x9F\x92x")
    let invalid_sequence_token = lex.next(&invalid_sequence)
    if invalid_sequence_token.kind != .Invalid || usize(invalid_sequence_token.start) != 0usize || usize(invalid_sequence_token.end) != 3usize { ret lex.InvalidSource }
    let invalid_sequence_span = lex.span_of(invalid_sequence.source, no_lines[0usize..0usize], invalid_sequence_token)
    if invalid_sequence_span.end_column != 2usize || invalid_sequence_span.end_column_utf16 != 2usize { ret lex.InvalidSource }
    let after_invalid_sequence = lex.next(&invalid_sequence)
    if after_invalid_sequence.kind != .Identifier || usize(after_invalid_sequence.start) != 3usize || lex.column_of(invalid_sequence.source, no_lines[0usize..0usize], usize(after_invalid_sequence.start)) != 2usize || lex.span_of(invalid_sequence.source, no_lines[0usize..0usize], after_invalid_sequence).column_utf16 != 2usize { ret lex.InvalidSource }
    var trivia = lex.init("\xEF\xBB\xBF // c\r\nx ")
    let trivia_newline = lex.next(&trivia)
    if trivia_newline.kind != .Newline || usize(trivia_newline.start) != 8usize || usize(trivia_newline.end) != 10usize { ret lex.InvalidSource }
    var leading = lex.trivia_init(trivia.source, no_lines[0usize..0usize], 0usize, trivia_newline)
    let leading_bom = lex.next_trivia(&leading)
    if leading_bom.kind != .Bom || leading_bom.start != 0usize || leading_bom.end != 3usize || leading_bom.column != 1usize || leading_bom.end_column != 1usize { ret lex.InvalidSource }
    let leading_space = lex.next_trivia(&leading)
    if leading_space.kind != .Space || leading_space.start != 3usize || leading_space.end != 4usize || leading_space.column != 1usize || leading_space.end_column != 2usize { ret lex.InvalidSource }
    let leading_comment = lex.next_trivia(&leading)
    if leading_comment.kind != .Comment || leading_comment.start != 4usize || leading_comment.end != 8usize || leading_comment.column != 2usize || leading_comment.end_column != 6usize { ret lex.InvalidSource }
    if lex.next_trivia(&leading).kind != .End { ret lex.InvalidSource }
    let trivia_name = lex.next(&trivia)
    if trivia_name.kind != .Identifier || usize(trivia_name.start) != 10usize || usize(trivia_name.end) != 11usize { ret lex.InvalidSource }
    let trivia_eof = lex.next(&trivia)
    if trivia_eof.kind != .Eof || usize(trivia_eof.start) != 12usize || usize(trivia_eof.end) != 12usize { ret lex.InvalidSource }
    var trailing = lex.trivia_init(trivia.source, no_lines[0usize..0usize], usize(trivia_name.end), trivia_eof)
    let trailing_space = lex.next_trivia(&trailing)
    if trailing_space.kind != .Space || trailing_space.start != 11usize || trailing_space.end != 12usize || trailing_space.column != 2usize || trailing_space.end_column != 3usize { ret lex.InvalidSource }
    var unicode_trivia = lex.init("// 😀\nx")
    let unicode_newline = lex.next(&unicode_trivia)
    var unicode_leading = lex.trivia_init(unicode_trivia.source, no_lines[0usize..0usize], 0usize, unicode_newline)
    let unicode_comment = lex.next_trivia(&unicode_leading)
    if unicode_comment.kind != .Comment || unicode_comment.start != 0usize || unicode_comment.end != 7usize || unicode_comment.end_column != 5usize || unicode_comment.end_column_utf16 != 6usize { ret lex.InvalidSource }
    var broken_comment = lex.init("// a\xF0\x9F\x92 rest\nerror Good")
    let broken_comment_byte = lex.next(&broken_comment)
    if broken_comment_byte.kind != .Invalid || usize(broken_comment_byte.start) != 4usize || usize(broken_comment_byte.end) != 7usize { ret lex.InvalidSource }
    var broken_prefix = lex.trivia_init(broken_comment.source, no_lines[0usize..0usize], 0usize, broken_comment_byte)
    let broken_prefix_comment = lex.next_trivia(&broken_prefix)
    if broken_prefix_comment.kind != .Comment || broken_prefix_comment.start != 0usize || broken_prefix_comment.end != 4usize { ret lex.InvalidSource }
    let after_broken_comment = lex.next(&broken_comment)
    if after_broken_comment.kind != .Newline || usize(after_broken_comment.start) != 12usize { ret lex.InvalidSource }
    var broken_suffix = lex.trivia_init(broken_comment.source, no_lines[0usize..0usize], usize(broken_comment_byte.end), after_broken_comment)
    let broken_suffix_comment = lex.next_trivia(&broken_suffix)
    if broken_suffix_comment.kind != .Comment || broken_suffix_comment.start != 7usize || broken_suffix_comment.end != 12usize { ret lex.InvalidSource }
    let after_broken_line = lex.next(&broken_comment)
    if after_broken_line.kind != .KwError || usize(after_broken_line.start) != 13usize { ret lex.InvalidSource }
    let valid_utf8 = lex.validate("\"héllo\" // π\nr\"λ\tvalue\"")
    if valid_utf8 != ok { ret lex.InvalidSource }
    let valid_comment_tab = lex.validate("//\tcomment\nerror Good\n")
    if valid_comment_tab != ok { ret lex.InvalidSource }
    if lex.validate("''") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("'ab'") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("'é'") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("\"\t\"") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("//\0\n") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("r\"\0\"") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("\"\xFF\"") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("//\xFF\n") != lex.InvalidSource { ret lex.InvalidSource }
    if lex.validate("r\"\xFF\"") != lex.InvalidSource { ret lex.InvalidSource }
    var recovered_string = lex.init("\"a\\qz\" error Good")
    let invalid_string_token = lex.next(&recovered_string)
    if invalid_string_token.kind != .Invalid || usize(invalid_string_token.start) != 0usize || usize(invalid_string_token.end) != 6usize { ret lex.InvalidSource }
    let after_invalid_string = lex.next(&recovered_string)
    if after_invalid_string.kind != .KwError || usize(after_invalid_string.start) != 7usize { ret lex.InvalidSource }
    var recovered_raw = lex.init("r\"a\xF0\x9F\x92z\" error Good")
    let invalid_raw_token = lex.next(&recovered_raw)
    if invalid_raw_token.kind != .Invalid || usize(invalid_raw_token.start) != 0usize || usize(invalid_raw_token.end) != 8usize { ret lex.InvalidSource }
    let after_invalid_raw = lex.next(&recovered_raw)
    if after_invalid_raw.kind != .KwError || usize(after_invalid_raw.start) != 9usize { ret lex.InvalidSource }
    var recovered_character = lex.init("'ab' error Good")
    let invalid_character_token = lex.next(&recovered_character)
    if invalid_character_token.kind != .Invalid || usize(invalid_character_token.start) != 0usize || usize(invalid_character_token.end) != 4usize { ret lex.InvalidSource }
    if lex.next(&recovered_character).kind != .KwError { ret lex.InvalidSource }
    var unterminated_string = lex.init("\"a\nerror Good")
    let unterminated_string_token = lex.next(&unterminated_string)
    if unterminated_string_token.kind != .Invalid || usize(unterminated_string_token.start) != 0usize || usize(unterminated_string_token.end) != 2usize { ret lex.InvalidSource }
    if lex.next(&unterminated_string).kind != .Newline { ret lex.InvalidSource }

    let invalid = lex.validate("fn #")
    if invalid != lex.InvalidSource { ret lex.InvalidSource }
    let invalid_escape = lex.validate("\"\\q\"")
    if invalid_escape != lex.InvalidSource { ret lex.InvalidSource }
    let invalid_tab = lex.validate("fn\tmain")
    if invalid_tab != lex.InvalidSource { ret lex.InvalidSource }

    let parser_source = "use e.mem\nuse util.math as calc\nerror Failed\ntype Item = struct { value: i32, }\nfn read(item: Item) -> i32 {\n    ret item.value\n}\nextern fn call[T: type](ctx: *T, ...,) -> (i32, err)\ntype Choice = enum u8 { One, Two = 2u8, }\ntype Value = union { integer: i32, flag: bool, }\ntype Maybe[T: type] = union enum u8 { None, Some: T, }\ntype Id = i64\n"
    var nodes: [64]syntax.Node = zero
    var children: [512]u32 = zero
    var tree: parse.Tree = zero
    try parse.init_tree(&tree, nodes[..], children[..])
    let parser_error = parse.parse(&tree, parser_source)
    if parser_error != ok { ret lex.InvalidSource }
    if tree.nodes[0usize].kind != .File || tree.count != 47usize { ret lex.InvalidSource }
    if usize(tree.nodes[0usize].child_count) != 21usize { ret lex.InvalidSource }
    if tree.nodes[0usize].top_level || tree.nodes[0usize].parented || !tree.nodes[1usize].top_level || !tree.nodes[2usize].top_level { ret lex.InvalidSource }
    if tree.nodes[1usize].parented || tree.nodes[5usize].top_level || !tree.nodes[5usize].parented { ret lex.InvalidSource }
    if !tree.nodes[7usize].top_level || tree.nodes[7usize].parented || !tree.nodes[16usize].top_level || tree.nodes[16usize].parented { ret lex.InvalidSource }
    var adoption_index = 1usize
    while adoption_index < tree.count {
        if tree.nodes[adoption_index].top_level == tree.nodes[adoption_index].parented { ret lex.InvalidSource }
        adoption_index += 1usize
    }
    if tree.nodes[1usize].kind != .UseDecl || tree.nodes[2usize].kind != .UseDecl { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ErrorDecl || tree.nodes[4usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .FieldDecl || tree.nodes[6usize].kind != .StructType { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .TypeDecl || tree.nodes[8usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .Parameter || tree.nodes[10usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .ReturnSpec || tree.nodes[12usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .FieldExpr || tree.nodes[14usize].kind != .ReturnStmt { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .Block || tree.nodes[16usize].kind != .FnDecl { ret lex.InvalidSource }
    if usize(tree.nodes[16usize].child_count) != 8usize || tree.nodes[17usize].kind != .ComptimeParam { ret lex.InvalidSource }
    if tree.nodes[18usize].kind != .NamedType || tree.nodes[19usize].kind != .PointerType { ret lex.InvalidSource }
    if tree.nodes[20usize].kind != .Parameter || tree.nodes[21usize].kind != .Parameter { ret lex.InvalidSource }
    if tree.nodes[22usize].kind != .NamedType || tree.nodes[23usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[24usize].kind != .ReturnSpec || tree.nodes[25usize].kind != .ExternDecl { ret lex.InvalidSource }
    if tree.nodes[26usize].kind != .NamedType || tree.nodes[27usize].kind != .EnumMember { ret lex.InvalidSource }
    if tree.nodes[28usize].kind != .LiteralExpr || tree.nodes[29usize].kind != .EnumMember { ret lex.InvalidSource }
    if tree.nodes[30usize].kind != .EnumType || tree.nodes[31usize].kind != .TypeDecl { ret lex.InvalidSource }
    if tree.nodes[32usize].kind != .NamedType || tree.nodes[33usize].kind != .FieldDecl { ret lex.InvalidSource }
    if tree.nodes[34usize].kind != .NamedType || tree.nodes[35usize].kind != .FieldDecl { ret lex.InvalidSource }
    if tree.nodes[36usize].kind != .UnionType || tree.nodes[37usize].kind != .TypeDecl { ret lex.InvalidSource }
    if tree.nodes[38usize].kind != .ComptimeParam || tree.nodes[39usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[40usize].kind != .UnionMember || tree.nodes[41usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[42usize].kind != .UnionMember || tree.nodes[43usize].kind != .UnionEnumType { ret lex.InvalidSource }
    if tree.nodes[44usize].kind != .TypeDecl || tree.nodes[45usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[46usize].kind != .TypeDecl { ret lex.InvalidSource }
    if usize(tree.nodes[1usize].child_count) != 4usize { ret lex.InvalidSource }
    let file_children = usize(tree.nodes[0usize].first_child)
    if !parse.child_is_node_at(&tree, file_children) || parse.child_index_at(&tree, file_children) != 1usize { ret lex.InvalidSource }
    if parse.child_is_node_at(&tree, file_children + 1usize) || parse.child_index_at(&tree, file_children + 1usize) != 4usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, file_children + 2usize) || parse.child_index_at(&tree, file_children + 2usize) != 2usize { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let value_decl_error = parse.parse(&tree, "const WIDTH: usize = BASE * 2usize\nvar state: *const State = zero\nvar cache = try init()\nvar optional: []u8\n")
    if value_decl_error != ok || tree.count != 15usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NamedType || tree.nodes[2usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .LiteralExpr || tree.nodes[4usize].kind != .BinaryExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .ConstDecl || tree.nodes[6usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .PointerType || tree.nodes[8usize].kind != .VarDecl { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .NameExpr || tree.nodes[10usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .VarDecl || tree.nodes[12usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .SliceType || tree.nodes[14usize].kind != .VarDecl { ret lex.InvalidSource }
    if usize(tree.nodes[0usize].child_count) != 9usize { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let value_recovery_error = parse.parse(&tree, "const BROKEN: usize = call() +\nerror Good\n")
    if value_recovery_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 3usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode || tree.nodes[2usize].kind != .ErrorDecl { ret lex.InvalidSource }
    let invalid_try_initializer_error = validate_test_parse("var value = try not_a_call\n")
    if invalid_try_initializer_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let tuple_assignment_error = parse.parse(&tree, "fn assign() {\n    (\n        left,\n        values[index],\n        *pointer,\n    ) = try split()\n}\n")
    if tuple_assignment_error != ok || tree.count != 12usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NameExpr || tree.nodes[2usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .NameExpr || tree.nodes[4usize].kind != .BracketPostfix { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .NameExpr || tree.nodes[6usize].kind != .UnaryExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .NameExpr || tree.nodes[8usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .AssignmentStmt || tree.nodes[10usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .FnDecl { ret lex.InvalidSource }
    let one_item_assignment_error = validate_test_parse("fn invalid() {\n    (only,) = zero\n}\n")
    if one_item_assignment_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let binary_target_error = validate_test_parse("fn invalid() {\n    left + right = zero\n}\n")
    if binary_target_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let unary_target_error = validate_test_parse("fn invalid() {\n    -value = zero\n}\n")
    if unary_target_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let tuple_unary_target_error = validate_test_parse("fn invalid() {\n    (-left, right) = zero\n}\n")
    if tuple_unary_target_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let deref_target_error = validate_test_parse("fn deref() {\n    **pointer = zero\n    (*left, **right) = zero\n}\n")
    if deref_target_error != ok { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let attribute_error = parse.parse(&tree, "@gpu(\n    8usize * 4usize,\n    config.size,\n)\n@align(64usize)\nfn kernel() {}\n")
    if attribute_error != ok || tree.count != 11usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .LiteralExpr || tree.nodes[2usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .BinaryExpr || tree.nodes[4usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .FieldExpr || tree.nodes[6usize].kind != .Attribute { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .LiteralExpr || tree.nodes[8usize].kind != .Attribute { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .Block || tree.nodes[10usize].kind != .FnDecl { ret lex.InvalidSource }
    if usize(tree.nodes[0usize].child_count) != 7usize || usize(tree.nodes[6usize].child_count) != 11usize { ret lex.InvalidSource }
    let attribute_children = usize(tree.nodes[6usize].first_child)
    if !parse.child_is_node_at(&tree, attribute_children + 4usize) || parse.child_index_at(&tree, attribute_children + 4usize) != 3usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, attribute_children + 7usize) || parse.child_index_at(&tree, attribute_children + 7usize) != 5usize { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let malformed_attribute_error = parse.parse(&tree, "@gpu(1usize +)\nerror Good\n")
    if malformed_attribute_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 3usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode || tree.nodes[2usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let attributed_recovery_error = parse.parse(&tree, "@test\nfn broken(value i32) {}\nerror Good\n")
    if attributed_recovery_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 4usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .Attribute || tree.nodes[2usize].kind != .ErrorNode { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let attribute_gap_error = parse.parse(&tree, "@test\n\nfn valid() {}\n")
    if attribute_gap_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 5usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .Attribute || tree.nodes[2usize].kind != .ErrorNode { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .Block || tree.nodes[4usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let attribute_comment_gap_error = parse.parse(&tree, "@test\n// detached\nfn valid() {}\n")
    if attribute_comment_gap_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 5usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .Attribute || tree.nodes[2usize].kind != .ErrorNode { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .Block || tree.nodes[4usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let attributed_use_error = parse.parse(&tree, "@test\nuse e.io\nerror Good\n")
    if attributed_use_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 4usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .Attribute || tree.nodes[2usize].kind != .ErrorNode { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let signature_tree_error = parse.parse(&tree, "fn signature[T: type, N: usize, F: fn](value: *const T, bytes: []u8, matrix: [N]T) -> (*T, []const u8) {}\n")
    if signature_tree_error != ok || tree.count != 22usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ComptimeParam || tree.nodes[2usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ComptimeParam || tree.nodes[4usize].kind != .ComptimeParam { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .NamedType || tree.nodes[6usize].kind != .PointerType { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .Parameter || tree.nodes[8usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .SliceType || tree.nodes[10usize].kind != .Parameter { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .NameExpr || tree.nodes[12usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .ArrayType || tree.nodes[14usize].kind != .Parameter { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .NamedType || tree.nodes[16usize].kind != .PointerType { ret lex.InvalidSource }
    if tree.nodes[17usize].kind != .NamedType || tree.nodes[18usize].kind != .SliceType { ret lex.InvalidSource }
    if tree.nodes[19usize].kind != .ReturnSpec || tree.nodes[20usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[21usize].kind != .FnDecl { ret lex.InvalidSource }
    let grouped_return_type_error = validate_test_parse("fn invalid() -> (i32) {}\n")
    if grouped_return_type_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let alias_error = parse.parse(&tree, "type Ptr = *const i32\ntype Bytes = []const u8\ntype Block4 = [4usize]u8\ntype Callback = fn(i32) -> err\n")
    if alias_error != ok || tree.count != 17usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NamedType || tree.nodes[2usize].kind != .PointerType { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .TypeDecl || tree.nodes[4usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .SliceType || tree.nodes[6usize].kind != .TypeDecl { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .LiteralExpr || tree.nodes[8usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .ArrayType || tree.nodes[10usize].kind != .TypeDecl { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .NamedType || tree.nodes[12usize].kind != .Parameter { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .NamedType || tree.nodes[14usize].kind != .ReturnSpec { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .FunctionType || tree.nodes[16usize].kind != .TypeDecl { ret lex.InvalidSource }
    let named_function_type_variadic_error = validate_test_parse("type Bad = fn(args: ...)\n")
    if named_function_type_variadic_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let signature_forms_error = validate_test_parse("extern fn c_variadic(value: i32, args: ...,)\nfn packed(args: ...,) {}\nfn bare(...,) {}\ntype Callback = extern fn(i32, ...,) -> i32\ntype EmptyArgs = Box[]\n")
    if signature_forms_error != ok { ret lex.InvalidSource }
    let one_return_type_error = validate_test_parse("fn invalid() -> (i32,) {}\n")
    if one_return_type_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let missing_parameter_comma_error = validate_test_parse("fn invalid(first: i32 second: i32) {}\n")
    if missing_parameter_comma_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let soft_type_error = parse.parse(&tree, "type Soft = struct {\n    value\n    :\n    i32,\n}\n")
    if soft_type_error != ok || tree.count != 5usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NamedType || tree.nodes[2usize].kind != .FieldDecl { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .StructType || tree.nodes[4usize].kind != .TypeDecl { ret lex.InvalidSource }
    let soft_array_type_error = validate_test_parse("type SoftArray = struct {\n    values: [\n        size\n        +\n        1usize\n    ]u8,\n}\n")
    if soft_array_type_error != ok { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let soft_signature_error = parse.parse(&tree, "fn soft_signature[\n    T\n    :\n    type\n    ,\n](\n    value\n    :\n    *\n    const\n    package\n    .\n    Value\n    ,\n) -> (\n    *\n    T\n    ,\n    []\n    const\n    u8\n    ,\n) {}\n")
    if soft_signature_error != ok { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let soft_expression_error = parse.parse(&tree, "fn soft() {\n    let value = (\n        left\n        +\n        right\n    )\n    call(\n        value\n        +\n        1usize,\n    )\n    values[\n        index\n        +\n        1usize\n    ] = zero\n    let point = Point{\n        x: left\n           + right,\n    }\n}\n")
    if soft_expression_error != ok || tree.count != 29usize { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let nested_soft_error = parse.parse(&tree, "fn nested_soft() {\n    call(\n        package\n        .\n        Point{\n            x: value,\n        },\n        [\n            size + 1usize\n        ]\n        *\n        const\n        T{\n            value,\n        },\n    )\n}\n")
    if nested_soft_error != ok { ret lex.InvalidSource }
    let hard_newline_error = validate_test_parse("fn hard() {\n    ret left\n        + right\n}\n")
    if hard_newline_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let soft_recovery_error = parse.parse(&tree, "fn recover_soft() {\n    call(value +)\n    ret ok\n}\n")
    if soft_recovery_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 6usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode || tree.nodes[2usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ReturnStmt || tree.nodes[4usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let signature_barrier_error = parse.parse(&tree, "fn broken(\nfn good() {}\nerror Good\n")
    if signature_barrier_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 5usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode || tree.nodes[2usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .FnDecl || tree.nodes[4usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let block_barrier_error = parse.parse(&tree, "fn broken() {\n    call(\nfn good() {}\nerror Good\n")
    if block_barrier_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 5usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode || tree.nodes[2usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .FnDecl || tree.nodes[4usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let switch_barrier_error = parse.parse(&tree, "fn recover_markers() {\n    switch value {\n    case 1i32:\n        call(\n    case 2i32:\n        ret\n    default:\n        ret\n    }\n}\n")
    if switch_barrier_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 13usize { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ErrorNode || tree.nodes[4usize].kind != .SwitchArm { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .SwitchArm || tree.nodes[9usize].kind != .SwitchArm { ret lex.InvalidSource }
    if tree.nodes[10usize].kind != .SwitchStmt || tree.nodes[11usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[12usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let close_barrier_error = parse.parse(&tree, "fn recover_close() {\n    call(\n}\nerror Good\n")
    if close_barrier_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 5usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode || tree.nodes[2usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .FnDecl || tree.nodes[4usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let eof_barrier_error = parse.parse(&tree, "fn recover_eof() {\n    call(\n")
    if eof_barrier_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 2usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let statements_error = parse.parse(&tree, "fn statements() -> err {\n    let x = 1i32\n    var y = x\n    y += 1i32\n    call()\n    try fallible()\n    defer cleanup()\n    break\n    continue\n    ret ok\n}\n")
    if statements_error != ok || tree.count != 28usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NamedType || tree.nodes[2usize].kind != .ReturnSpec { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .Binding || tree.nodes[4usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .BindingStmt || tree.nodes[6usize].kind != .Binding { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .NameExpr || tree.nodes[8usize].kind != .BindingStmt { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .NameExpr || tree.nodes[10usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .AssignmentStmt || tree.nodes[12usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .CallExpr || tree.nodes[14usize].kind != .CallStmt { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .NameExpr || tree.nodes[16usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[17usize].kind != .TryStmt || tree.nodes[18usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[19usize].kind != .CallExpr || tree.nodes[20usize].kind != .CallStmt { ret lex.InvalidSource }
    if tree.nodes[21usize].kind != .DeferStmt || tree.nodes[22usize].kind != .BreakStmt { ret lex.InvalidSource }
    if tree.nodes[23usize].kind != .ContinueStmt || tree.nodes[24usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[25usize].kind != .ReturnStmt || tree.nodes[26usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[27usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let initializer_error = parse.parse(&tree, "fn initializers() {\n    let (\n        a,\n        _,\n    ): Pair = make(\n    )\n    var bytes: []u8 = zero\n    a = try next()\n    bytes = zero\n}\n")
    if initializer_error != ok || tree.count != 18usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .Binding || tree.nodes[2usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .NameExpr || tree.nodes[4usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .BindingStmt || tree.nodes[6usize].kind != .Binding { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .NamedType || tree.nodes[8usize].kind != .SliceType { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .BindingStmt || tree.nodes[10usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .NameExpr || tree.nodes[12usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .AssignmentStmt || tree.nodes[14usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .AssignmentStmt || tree.nodes[16usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[17usize].kind != .FnDecl { ret lex.InvalidSource }
    let undef_assignment_error = validate_test_parse("fn invalid() {\n    value = undef\n}\n")
    if undef_assignment_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let undef_tuple_assignment_error = validate_test_parse("fn invalid() {\n    (left, right) = undef\n}\n")
    if undef_tuple_assignment_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let local_type_error = parse.parse(&tree, "fn local_types() {\n    let pointer: *const []shared u8 = zero\n    let array: [size + 1usize]Point = zero\n    let callback: extern fn(\n        ctx: *Ctx,\n        ...,\n    ) -> (i32, err) = zero\n}\n")
    if local_type_error != ok || tree.count != 25usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .Binding || tree.nodes[2usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .SliceType || tree.nodes[4usize].kind != .PointerType { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .BindingStmt || tree.nodes[6usize].kind != .Binding { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .NameExpr || tree.nodes[8usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .BinaryExpr || tree.nodes[10usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .ArrayType || tree.nodes[12usize].kind != .BindingStmt { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .Binding || tree.nodes[14usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .PointerType || tree.nodes[16usize].kind != .Parameter { ret lex.InvalidSource }
    if tree.nodes[17usize].kind != .Parameter || tree.nodes[18usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[19usize].kind != .NamedType || tree.nodes[20usize].kind != .ReturnSpec { ret lex.InvalidSource }
    if tree.nodes[21usize].kind != .FunctionType || tree.nodes[22usize].kind != .BindingStmt { ret lex.InvalidSource }
    if tree.nodes[23usize].kind != .Block || tree.nodes[24usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let expression_error = parse.parse(&tree, "fn expression() -> i32 {\n    ret -call(a + b * c)[i].field\n}\n")
    if expression_error != ok || tree.count != 17usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NamedType || tree.nodes[2usize].kind != .ReturnSpec { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .NameExpr || tree.nodes[4usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .NameExpr || tree.nodes[6usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .BinaryExpr || tree.nodes[8usize].kind != .BinaryExpr { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .CallExpr || tree.nodes[10usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .BracketPostfix || tree.nodes[12usize].kind != .FieldExpr { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .UnaryExpr || tree.nodes[14usize].kind != .ReturnStmt { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .Block || tree.nodes[16usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let comparison_error = parse.parse(&tree, "fn comparison() -> bool {\n    ret a & b == c\n}\n")
    if comparison_error != ok || tree.count != 11usize { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .NameExpr || tree.nodes[4usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .BinaryExpr || tree.nodes[6usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .BinaryExpr || tree.nodes[8usize].kind != .ReturnStmt { ret lex.InvalidSource }
    let chained_comparison_error = validate_test_parse("fn invalid() -> bool {\n    ret a < b < c\n}\n")
    if chained_comparison_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let grouped_error = parse.parse(&tree, "fn grouped() -> bool {\n    ret (.Ready == value)\n}\n")
    if grouped_error != ok || tree.count != 10usize { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .MemberExpr || tree.nodes[4usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .BinaryExpr || tree.nodes[6usize].kind != .GroupExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .ReturnStmt || tree.nodes[8usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let bracket_error = parse.parse(&tree, "fn postfix() {\n    call(values[], values[index], values[..], values[start..], values[..end], values[start..end], table[\n        row,\n        column,\n    ])\n}\n")
    if bracket_error != ok || tree.count != 27usize { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .BracketPostfix || tree.nodes[6usize].kind != .BracketPostfix { ret lex.InvalidSource }
    if tree.nodes[8usize].kind != .BracketPostfix || tree.nodes[11usize].kind != .BracketPostfix { ret lex.InvalidSource }
    if tree.nodes[14usize].kind != .BracketPostfix || tree.nodes[18usize].kind != .BracketPostfix { ret lex.InvalidSource }
    if tree.nodes[22usize].kind != .BracketPostfix || tree.nodes[23usize].kind != .CallExpr { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let bracket_type_error = parse.parse(&tree, "fn bracket_types() {\n    mem.alloc[[]u8](a, 1usize)\n    mem.alloc[[3]u16](a, 1usize)\n    mem.alloc[*const u8](a, 1usize)\n    generic[[3]u8{ 1u8, 2u8, 3u8 }]()\n}\n")
    if bracket_type_error != ok { ret lex.InvalidSource }
    var saw_slice_type = false
    var saw_array_type = false
    var saw_const_pointer_type = false
    var saw_array_literal = false
    var bracket_type_index = 1usize
    while bracket_type_index < tree.count {
        let bracket_node = tree.nodes[bracket_type_index]
        if bracket_node.kind == .SliceType { saw_slice_type = true }
        if bracket_node.kind == .ArrayType { saw_array_type = true }
        if bracket_node.kind == .PointerType { saw_const_pointer_type = true }
        if bracket_node.kind == .AggregateLiteral { saw_array_literal = true }
        bracket_type_index += 1usize
    }
    if !saw_slice_type || !saw_array_type || !saw_const_pointer_type || !saw_array_literal { ret lex.InvalidSource }
    let mixed_range_error = validate_test_parse("fn invalid() {\n    call(values[start..end, next])\n}\n")
    if mixed_range_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let trailing_range_error = validate_test_parse("fn invalid() {\n    call(values[..end,])\n}\n")
    if trailing_range_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let empty_index_error = validate_test_parse("fn invalid() {\n    call(values[first,, second])\n}\n")
    if empty_index_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let return_list_error = parse.parse(&tree, "fn returns() -> (i32, err) {\n    ret (\n        value + 1i32,\n        ok,\n    )\n}\n")
    if return_list_error != ok || tree.count != 11usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NamedType || tree.nodes[2usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ReturnSpec || tree.nodes[4usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .LiteralExpr || tree.nodes[6usize].kind != .BinaryExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .LiteralExpr || tree.nodes[8usize].kind != .ReturnStmt { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .Block || tree.nodes[10usize].kind != .FnDecl { ret lex.InvalidSource }
    let empty_return_list_error = validate_test_parse("fn invalid() {\n    ret ()\n}\n")
    if empty_return_list_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let named_aggregate_error = parse.parse(&tree, "fn point() -> Point {\n    ret Point{\n        x: 1i32,\n        y: base + 2i32,\n    }\n}\n")
    if named_aggregate_error != ok || tree.count != 14usize { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .NamedType || tree.nodes[4usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .LiteralItem || tree.nodes[6usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .LiteralExpr || tree.nodes[8usize].kind != .BinaryExpr { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .LiteralItem || tree.nodes[10usize].kind != .AggregateLiteral { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .ReturnStmt || tree.nodes[12usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .FnDecl || usize(tree.nodes[10usize].child_count) != 10usize { ret lex.InvalidSource }
    let named_children = usize(tree.nodes[10usize].first_child)
    if !parse.child_is_node_at(&tree, named_children) || parse.child_index_at(&tree, named_children) != 3usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, named_children + 3usize) || parse.child_index_at(&tree, named_children + 3usize) != 5usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, named_children + 6usize) || parse.child_index_at(&tree, named_children + 6usize) != 9usize { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let generic_aggregate_error = parse.parse(&tree, "fn boxed() -> Box[i32] {\n    ret Box[i32]{ value: item, }\n}\n")
    if generic_aggregate_error != ok || tree.count != 12usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NameExpr || tree.nodes[2usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ReturnSpec || tree.nodes[4usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .NamedType || tree.nodes[6usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .LiteralItem || tree.nodes[8usize].kind != .AggregateLiteral { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .ReturnStmt || tree.nodes[10usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .FnDecl || usize(tree.nodes[8usize].child_count) != 5usize { ret lex.InvalidSource }
    let generic_children = usize(tree.nodes[8usize].first_child)
    if !parse.child_is_node_at(&tree, generic_children) || parse.child_index_at(&tree, generic_children) != 5usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, generic_children + 2usize) || parse.child_index_at(&tree, generic_children + 2usize) != 7usize { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let array_aggregate_error = parse.parse(&tree, "fn values() -> [2usize]i32 {\n    ret [size + 1usize]i32{ 0i32, value, }\n}\n")
    if array_aggregate_error != ok || tree.count != 18usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .LiteralExpr || tree.nodes[2usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ArrayType || tree.nodes[4usize].kind != .ReturnSpec { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .NameExpr || tree.nodes[6usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .BinaryExpr || tree.nodes[8usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .ArrayType || tree.nodes[10usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .LiteralItem || tree.nodes[12usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .LiteralItem || tree.nodes[14usize].kind != .AggregateLiteral { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .ReturnStmt || tree.nodes[16usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[17usize].kind != .FnDecl || usize(tree.nodes[14usize].child_count) != 7usize { ret lex.InvalidSource }
    let array_children = usize(tree.nodes[14usize].first_child)
    if !parse.child_is_node_at(&tree, array_children) || parse.child_index_at(&tree, array_children) != 9usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, array_children + 2usize) || parse.child_index_at(&tree, array_children + 2usize) != 11usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, array_children + 4usize) || parse.child_index_at(&tree, array_children + 4usize) != 13usize { ret lex.InvalidSource }
    let inferred_aggregate_error = validate_test_parse("fn inferred() {\n    let values = [_]u8{ 1u8, 2u8, }\n}\n")
    if inferred_aggregate_error != ok { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let constant_item_error = parse.parse(&tree, "fn constants() {\n    let values = [_]usize{ MAX_NODES, N, }\n}\n")
    if constant_item_error != ok || tree.count != 12usize { ret lex.InvalidSource }
    if tree.nodes[4usize].kind != .NameExpr || tree.nodes[5usize].kind != .LiteralItem { ret lex.InvalidSource }
    if tree.nodes[6usize].kind != .NameExpr || tree.nodes[7usize].kind != .LiteralItem { ret lex.InvalidSource }
    let slice_aggregate_error = validate_test_parse("fn invalid() {\n    let values = []u8{ 1u8, }\n}\n")
    if slice_aggregate_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let member_aggregate_error = parse.parse(&tree, "fn none() -> Maybe {\n    ret Maybe{ None }\n}\n")
    if member_aggregate_error != ok || tree.count != 9usize { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .NamedType || tree.nodes[4usize].kind != .LiteralItem { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .AggregateLiteral || tree.nodes[6usize].kind != .ReturnStmt { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .Block || tree.nodes[8usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let nested_aggregate_error = parse.parse(&tree, "fn nested() -> Outer {\n    ret Outer{ inner: Inner{ value: 1i32 } }\n}\n")
    if nested_aggregate_error != ok || tree.count != 13usize { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .NamedType || tree.nodes[4usize].kind != .NamedType { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .LiteralExpr || tree.nodes[6usize].kind != .LiteralItem { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .AggregateLiteral || tree.nodes[8usize].kind != .LiteralItem { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .AggregateLiteral || tree.nodes[10usize].kind != .ReturnStmt { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .Block || tree.nodes[12usize].kind != .FnDecl { ret lex.InvalidSource }
    let empty_aggregate_error = validate_test_parse("fn invalid() -> Point {\n    ret Point{}\n}\n")
    if empty_aggregate_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let constant_condition_error = validate_test_parse("fn flags() {\n    if N { ret }\n    while N { break }\n    when N { ret } else { ret }\n    switch N {\n    case 1usize:\n        ret\n    }\n}\n")
    if constant_condition_error != ok { ret lex.InvalidSource }
    let nested_condition_aggregate_error = validate_test_parse("fn nested_flag() {\n    if predicate(Flag{ value: true }) { ret }\n}\n")
    if nested_condition_aggregate_error != ok { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let control_error = parse.parse(&tree, "fn control() {\n    if true { call() }\n    while true { break }\n    for item in items { call() }\n    when true { call() } else { cleanup() }\n    switch item {\n        case 1i32:\n            ret\n    }\n    @nocheck { call() }\n    shared var value: i32 = 0i32\n}\n")
    if control_error != ok || tree.count != 42usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .LiteralExpr || tree.nodes[2usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .CallExpr || tree.nodes[4usize].kind != .CallStmt { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .Block || tree.nodes[6usize].kind != .IfStmt { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .LiteralExpr || tree.nodes[8usize].kind != .BreakStmt { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .Block || tree.nodes[10usize].kind != .WhileStmt { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .NameExpr || tree.nodes[12usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .CallExpr || tree.nodes[14usize].kind != .CallStmt { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .Block || tree.nodes[16usize].kind != .ForStmt { ret lex.InvalidSource }
    if tree.nodes[17usize].kind != .LiteralExpr || tree.nodes[18usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[19usize].kind != .CallExpr || tree.nodes[20usize].kind != .CallStmt { ret lex.InvalidSource }
    if tree.nodes[21usize].kind != .Block || tree.nodes[22usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[23usize].kind != .CallExpr || tree.nodes[24usize].kind != .CallStmt { ret lex.InvalidSource }
    if tree.nodes[25usize].kind != .Block || tree.nodes[26usize].kind != .WhenStmt { ret lex.InvalidSource }
    if tree.nodes[27usize].kind != .NameExpr || tree.nodes[28usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[29usize].kind != .ReturnStmt || tree.nodes[30usize].kind != .SwitchArm { ret lex.InvalidSource }
    if tree.nodes[31usize].kind != .SwitchStmt || tree.nodes[32usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[33usize].kind != .CallExpr || tree.nodes[34usize].kind != .CallStmt { ret lex.InvalidSource }
    if tree.nodes[35usize].kind != .Block || tree.nodes[36usize].kind != .NocheckStmt { ret lex.InvalidSource }
    if tree.nodes[37usize].kind != .NamedType || tree.nodes[38usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[39usize].kind != .SharedVarStmt || tree.nodes[40usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[41usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let branches_error = parse.parse(&tree, "fn branches() {\n    if a {\n        ret\n    } else if b {\n        call()\n    } else {\n        cleanup()\n    }\n}\n")
    if branches_error != ok || tree.count != 17usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NameExpr || tree.nodes[2usize].kind != .ReturnStmt { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .Block || tree.nodes[4usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .NameExpr || tree.nodes[6usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .CallStmt || tree.nodes[8usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .NameExpr || tree.nodes[10usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .CallStmt || tree.nodes[12usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .IfStmt || tree.nodes[14usize].kind != .IfStmt { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .Block || tree.nodes[16usize].kind != .FnDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let loops_error = parse.parse(&tree, "fn loops() {\n    for item, index in items { call(item) }\n    for _, i in 0usize..limit { continue }\n}\n")
    if loops_error != ok || tree.count != 15usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NameExpr || tree.nodes[2usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .NameExpr || tree.nodes[4usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .CallStmt || tree.nodes[6usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .ForStmt || tree.nodes[8usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .NameExpr || tree.nodes[10usize].kind != .ContinueStmt { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .Block || tree.nodes[12usize].kind != .ForStmt { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .Block || tree.nodes[14usize].kind != .FnDecl { ret lex.InvalidSource }
    let missing_range_end_error = validate_test_parse("fn invalid() {\n    for i in 0usize.. {}\n}\n")
    if missing_range_end_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let comptime_range_end_error = validate_test_parse("fn generic_range[N: usize]() {\n    for i in 0usize..N { continue }\n}\n")
    if comptime_range_end_error != ok { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let deferred_block_error = parse.parse(&tree, "fn deferred() {\n    defer {\n        cleanup()\n    }\n}\n")
    if deferred_block_error != ok || tree.count != 8usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NameExpr || tree.nodes[2usize].kind != .CallExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .CallStmt || tree.nodes[4usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .DeferStmt || tree.nodes[6usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .FnDecl { ret lex.InvalidSource }
    let invalid_directive_error = validate_test_parse("fn invalid() {\n    @checked {}\n}\n")
    if invalid_directive_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let trailing_break_error = validate_test_parse("fn invalid() {\n    break value\n}\n")
    if trailing_break_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let switch_error = parse.parse(&tree, "fn choose() {\n    switch value {\n    case 1i32, 2i32:\n        call()\n    case .Some as item:\n        ret item\n    default:\n        break\n    }\n}\n")
    if switch_error != ok || tree.count != 17usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NameExpr || tree.nodes[2usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .LiteralExpr || tree.nodes[4usize].kind != .NameExpr { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .CallExpr || tree.nodes[6usize].kind != .CallStmt { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .SwitchArm || tree.nodes[8usize].kind != .MemberExpr { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .NameExpr || tree.nodes[10usize].kind != .ReturnStmt { ret lex.InvalidSource }
    if tree.nodes[11usize].kind != .SwitchArm || tree.nodes[12usize].kind != .BreakStmt { ret lex.InvalidSource }
    if tree.nodes[13usize].kind != .SwitchArm || tree.nodes[14usize].kind != .SwitchStmt { ret lex.InvalidSource }
    if tree.nodes[15usize].kind != .Block || tree.nodes[16usize].kind != .FnDecl { ret lex.InvalidSource }
    if usize(tree.nodes[14usize].child_count) != 8usize || usize(tree.nodes[7usize].child_count) != 8usize { ret lex.InvalidSource }
    let switch_children = usize(tree.nodes[14usize].first_child)
    if !parse.child_is_node_at(&tree, switch_children + 1usize) || parse.child_index_at(&tree, switch_children + 1usize) != 1usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, switch_children + 4usize) || parse.child_index_at(&tree, switch_children + 4usize) != 7usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, switch_children + 5usize) || parse.child_index_at(&tree, switch_children + 5usize) != 11usize { ret lex.InvalidSource }
    if !parse.child_is_node_at(&tree, switch_children + 6usize) || parse.child_index_at(&tree, switch_children + 6usize) != 13usize { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let switch_recovery_error = parse.parse(&tree, "fn recover_switch() {\n    switch value {\n    case 1i32:\n        call() + value\n    default:\n        ret\n    }\n}\n")
    if switch_recovery_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 10usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .NameExpr || tree.nodes[2usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ErrorNode || tree.nodes[4usize].kind != .SwitchArm { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .ReturnStmt || tree.nodes[6usize].kind != .SwitchArm { ret lex.InvalidSource }
    if tree.nodes[7usize].kind != .SwitchStmt || tree.nodes[8usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[9usize].kind != .FnDecl { ret lex.InvalidSource }
    let empty_switch_error = validate_test_parse("fn invalid() {\n    switch value {}\n}\n")
    if empty_switch_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let inline_switch_arm_error = validate_test_parse("fn invalid() {\n    switch value {\n    default: ret\n    }\n}\n")
    if inline_switch_arm_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let inline_switch_close_error = validate_test_parse("fn invalid() {\n    switch value {\n    default:\n        ret }\n}\n")
    if inline_switch_close_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let collapsed_empty_arm_error = validate_test_parse("fn invalid() {\n    switch value {\n    case 1usize:\n    default:\n        ret\n    }\n}\n")
    if collapsed_empty_arm_error != parse.InvalidSyntax { ret lex.InvalidSource }
    let empty_arm_error = validate_test_parse("fn empty_arm() {\n    switch value {\n    case 1usize:\n\n    default:\n        ret\n    }\n}\n")
    if empty_arm_error != ok { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let block_error = parse.parse(&tree, "fn recover() {\n    use bad\n    ret\n}\nerror Good\n")
    if block_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 6usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode || tree.nodes[2usize].kind != .ReturnStmt { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .Block || tree.nodes[4usize].kind != .FnDecl { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&tree, nodes[..], children[..])
    let expression_recovery_error = parse.parse(&tree, "fn recover_expression() {\n    call() + value\n    ret ok\n}\n")
    if expression_recovery_error != parse.InvalidSyntax || tree.errors != 1usize || tree.count != 6usize { ret lex.InvalidSource }
    if tree.nodes[1usize].kind != .ErrorNode || tree.nodes[2usize].kind != .LiteralExpr { ret lex.InvalidSource }
    if tree.nodes[3usize].kind != .ReturnStmt || tree.nodes[4usize].kind != .Block { ret lex.InvalidSource }
    if tree.nodes[5usize].kind != .FnDecl { ret lex.InvalidSource }
    let syntax_error = validate_test_parse("fn broken() -> err {\n    ret ok\n")
    if syntax_error != parse.InvalidSyntax { ret lex.InvalidSource }
    var recovery_nodes: [4]syntax.Node = zero
    var recovery_children: [16]u32 = zero
    var recovered: parse.Tree = zero
    try parse.init_tree(&recovered, recovery_nodes[..], recovery_children[..])
    let recovery_error = parse.parse(&recovered, "@\nerror Good\n")
    if recovery_error != parse.InvalidSyntax || recovered.errors != 1usize { ret lex.InvalidSource }
    if recovered.count != 3usize || recovered.nodes[1usize].kind != .ErrorNode { ret lex.InvalidSource }
    if recovered.nodes[2usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&recovered, recovery_nodes[..], recovery_children[..])
    let signature_error = parse.parse(&recovered, "fn broken(value i32) -> err {}\nerror Good\n")
    if signature_error != parse.InvalidSyntax || recovered.errors != 1usize { ret lex.InvalidSource }
    if recovered.count != 3usize || recovered.nodes[1usize].kind != .ErrorNode { ret lex.InvalidSource }
    if recovered.nodes[2usize].kind != .ErrorDecl { ret lex.InvalidSource }
    try parse.init_tree(&recovered, recovery_nodes[..], recovery_children[..])
    let type_error = parse.parse(&recovered, "type Bad = enum {}\nerror Good\n")
    if type_error != parse.InvalidSyntax || recovered.errors != 1usize { ret lex.InvalidSource }
    if recovered.count != 3usize || recovered.nodes[1usize].kind != .ErrorNode { ret lex.InvalidSource }
    if recovered.nodes[2usize].kind != .ErrorDecl { ret lex.InvalidSource }
    var tiny_nodes: [1]syntax.Node = zero
    var tiny_children: [1]u32 = zero
    var tiny: parse.Tree = zero
    try parse.init_tree(&tiny, tiny_nodes[..], tiny_children[..])
    let capacity_error = parse.parse(&tiny, "error Full\n")
    if capacity_error != parse.InvalidSyntax { ret lex.InvalidSource }
    try artifact_hash.self_test()
    try binary.self_test()
    try em.self_test()
    try error_table.self_test()
    try decimal.self_test()
    try check.format_self_test()
    try nir.self_test()
    try nir.verify_self_test()
    try nir.signature_self_test()
    try nir.discard_module_self_test()
    try regalloc.self_test()
    try emit_x64.self_test()
    try emit_a64.self_test()
    try codegen_x64.self_test()
    try object_coff.self_test(a)
    try object_elf.self_test()
    try link_elf.self_test()
    try link_pe.self_test()
    ret ok
}

// The flags that take the argument after them (D426): one list, every scanner's.
fn takes_value(flag: str) -> bool {
    ret same(flag, "--resources") || same(flag, "--subsystem") || same(flag, "--gpu") || same(flag, "--arena") || same(flag, "--memory-budget") || same(flag, "--fault-select-inlined") || same(flag, "--project") || same(flag, "-j") || same(flag, "--inline-cap") || same(flag, "--capture") || same(flag, "--deadline") || same(flag, "--instances") || same(flag, "--comptime-steps") || same(flag, "--fault-write") || same(flag, "--fault-cancel") || same(flag, "--fault-dry") || same(flag, "--overlay") || same(flag, "--cpu") || same(flag, "--subgroup-width") || same(flag, "--gpu-inventory")
}

// `--cpu LEVEL` (D765): section 13's x64 levels, `x64-v1` the SSE2 baseline the build
// takes without the flag, `x64-v2` and `x64-v3`, whose AVX2 the packed lowering
// selects. The level is a number here, 1 to 3; 0 is a spelling that is no level.
fn cpu_level_of(spelling: str) -> usize {
    if same(spelling, "x64-v1") { ret 1usize }
    if same(spelling, "x64-v2") { ret 2usize }
    if same(spelling, "x64-v3") { ret 3usize }
    ret 0usize
}

// `--gpu LIST` (D5888): comma-separated GPU targets from `spv`, `ptx`, `glsl` and `none`.
// Only `glsl` changes what is written today: each kernel's module carries GLSL too.
fn gpu_list_ok(list: str) -> bool {
    var start = 0usize
    var at = 0usize
    while at <= list.len {
        if at == list.len || list[at] == 44u8 {
            let item = list[start..at]
            if !same(item, "spv") && !same(item, "ptx") && !same(item, "glsl") && !same(item, "none") { ret false }
            start = at + 1usize
        }
        at += 1usize
    }
    ret true
}

fn gpu_glsl_flag(args: []str) -> bool {
    let list = string_flag(args, "--gpu")
    var start = 0usize
    var at = 0usize
    while at <= list.len {
        if at == list.len || list[at] == 44u8 {
            if same(list[start..at], "glsl") { ret true }
            start = at + 1usize
        }
        at += 1usize
    }
    ret false
}

fn cpu_level_flag(args: []str) -> usize {
    var at = 7usize
    while at < args.len {
        if same(args[at], "--") { ret 1usize }
        if same(args[at], "--cpu") && at + 1usize < args.len { ret cpu_level_of(args[at + 1usize]) }
        if takes_value(args[at]) { at += 1usize }
        at += 1usize
    }
    ret 1usize
}

// `--overlay PATH=FILE` (D502, H15), any number of times: the module at PATH -- as
// the loader spells it, or a suffix of that on a separator -- is read from FILE
// instead, an editor's buffer for a file not yet saved. The texts are read here,
// before the load; a FILE that cannot be read is the operand's own failure.
fn load_overlays(a: *mem.Arena, args: []str, loaded: *graph.Graph) -> err {
    // From the first flag position (D524): `check-file`'s flags begin at six.
    var at = 6usize
    while at + 1usize < args.len {
        if same(args[at], "--") { ret ok }
        if same(args[at], "--overlay") {
            let spec = args[at + 1usize]
            var split = 0usize
            while split < spec.len && spec[split] != 61u8 { split += 1usize }
            if split == 0usize || split == spec.len { ret tool_usage() }
            if loaded.overlay_count == loaded.overlay_paths.len { ret tool_usage() }
            let (text, load_error) = source.load(a, spec[split + 1usize..spec.len])
            if load_error != ok { ret load_error }
            loaded.overlay_paths[loaded.overlay_count] = spec[0usize..split]
            loaded.overlay_texts[loaded.overlay_count] = text
            loaded.overlay_count += 1usize
        }
        if takes_value(args[at]) { at += 1usize }
        at += 1usize
    }
    ret ok
}

// A flag with a decimal after it: the value, and whether the flag was given at all.
fn decimal_flag(args: []str, name: str) -> (usize, bool) {
    var at = 7usize
    while at + 1usize < args.len {
        if same(args[at], "--") { ret (0usize, false) }
        if same(args[at], name) {
            if decimal_ok(args[at + 1usize]) { ret (decimal_value(args[at + 1usize]), true) }
            let shown: err = stderr_text("error[E-CLI-9999]: usage: ")
            let shown_flag: err = stderr_text(name)
            let shown_mid: err = stderr_text(" needs a decimal number, got `")
            let shown_value: err = stderr_text(args[at + 1usize])
            let shown_end: err = stderr_text("`\n")
            let shown_usage: err = usage_to_stderr()
            os.exit(2i32)
        }
        if takes_value(args[at]) { at += 1usize }
        at += 1usize
    }
    ret (0usize, false)
}

// The flags after an emit command's five positional arguments; `--arena` takes the
// size after it (D225).
fn has_flag(args: []str, name: str) -> bool {
    var at = 7usize
    while at < args.len {
        if same(args[at], "--") { ret false }
        if same(args[at], name) { ret true }
        if takes_value(args[at]) { at += 1usize }
        at += 1usize
    }
    ret false
}

// `--project DIR` (D263): the project root, in place of discovering it from the operand.
fn project_flag(args: []str) -> str {
    ret string_flag(args, "--project")
}

// A flag's value spelled as text, or "" when it is not given.
fn string_flag(args: []str, name: str) -> str {
    var at = 7usize
    while at + 1usize < args.len {
        if same(args[at], "--") { ret "" }
        if same(args[at], name) { ret args[at + 1usize] }
        if takes_value(args[at]) { at += 1usize }
        at += 1usize
    }
    ret ""
}

fn flags_known(args: []str) -> bool {
    var at = 7usize
    while at < args.len {
        // `-- ARGS...` (D267): the program's own arguments, not the compiler's flags.
        if same(args[at], "--") { ret true }
        if same(args[at], "--subgroup-width") {
            if !same(args[1usize], "run") || at + 1usize >= args.len { ret false }
            let width = args[at + 1usize]
            if !same(width, "8") && !same(width, "16") && !same(width, "32") && !same(width, "64") { ret false }
        }
        if same(args[at], "--gpu-inventory") && !same(args[1usize], "run") { ret false }
        if same(args[at], "--arena") || same(args[at], "--memory-budget") {
            if at + 1usize >= args.len { ret false }
            let (size, size_ok) = arena_size(args[at + 1usize])
            if !size_ok { ret false }
            at += 1usize
        } else {
            if same(args[at], "--project") || same(args[at], "--overlay") || same(args[at], "--cpu") || same(args[at], "--gpu-inventory") || same(args[at], "--gpu") || same(args[at], "--subsystem") || same(args[at], "--resources") {
                if at + 1usize >= args.len { ret false }
                if same(args[at], "--subsystem") && !same(args[at + 1usize], "gui") && !same(args[at + 1usize], "console") { ret false }
                // A level the build does not have is no build (D765).
                if same(args[at], "--cpu") && cpu_level_of(args[at + 1usize]) == 0usize { ret false }
                if same(args[at], "--gpu") && !gpu_list_ok(args[at + 1usize]) { ret false }
                at += 1usize
            } else {
                // `-j N` (D331): a worker count from one up; `--inline-cap N` (D348): a
                // cap from zero, for a measurement.
                if takes_value(args[at]) {
                    if at + 1usize >= args.len || (same(args[at], "-j") && jobs_count(args[at + 1usize]) == 0usize) { ret false }
                    if !same(args[at], "-j") && !decimal_ok(args[at + 1usize]) { ret false }
                    at += 1usize
                } else {
                    if !bool_flag(args[at]) { ret false }
                }
            }
        }
        at += 1usize
    }
    ret true
}

// The flags that stand alone after a command's operands.
fn bool_flag(flag: str) -> bool {
    ret same(flag, "--release") || same(flag, "--unchecked") || same(flag, "--incremental") || same(flag, "--json") || same(flag, "--time") || same(flag, "--stats") || same(flag, "--stats-full") || same(flag, "--summary") || same(flag, "--perturb") || same(flag, "--explain") || same(flag, "--fault-collision") || same(flag, "--chunked") || same(flag, "--att") || same(flag, "--shared-library") || same(flag, "--whole") || same(flag, "--strip")
}

// The first argument after a command's operands that nothing takes (T079): a flag no
// command knows, or a word where a flag belongs; "" when every one is a flag or its value.
fn unknown_argument(args: []str) -> str {
    var at = 6usize
    if same(args[1usize], "test-file") || same(args[1usize], "check-project") || same(args[1usize], "test-project") || same(args[1usize], "index-project") { at = 7usize }
    while at < args.len {
        let arg = args[at]
        if same(arg, "--") { ret "" }
        if takes_value(arg) || same(arg, "--path") || same(arg, "--project-path") || same(arg, "--only") || same(arg, "--retries") {
            at += 2usize
        } else {
            if !bool_flag(arg) && !same(arg, "--absolute-paths") { ret arg }
            at += 1usize
        }
    }
    ret ""
}

// How many values follow a flag the short forms read themselves: 99 for a flag they do
// not, which goes on to the long form as it stands (T079).
fn short_flag_values(flag: str) -> usize {
    if same(flag, "--target") || same(flag, "--triple") || same(flag, "-o") || same(flag, "--project") || same(flag, "--path") || same(flag, "-j") || same(flag, "--resources") || same(flag, "--subsystem") { ret 1usize }
    if same(flag, "--release") || same(flag, "--threads") || same(flag, "--source-map") || same(flag, "--unchecked") || same(flag, "--strip") || same(flag, "--json") || same(flag, "--check") || same(flag, "--perturb") { ret 0usize }
    ret 99usize
}

fn append_all(into: []str, count: usize, from: []str) -> usize {
    var at = 0usize
    var next = count
    while at < from.len {
        into[next] = from[at]
        next += 1usize
        at += 1usize
    }
    ret next
}

// `--resources FILE` (T127): the file's `icon` and `manifest` are paths, relative to the
// file's own directory unless absolute. A problem with any of them ends the build.
fn load_resources(a: *mem.Arena, report: *Sink, args: []str, builder: *nir.Builder) -> err {
    let path = string_flag(args, "--resources")
    if path.len == 0usize { ret ok }
    let problem = build_resources(a, path, has_flag(args, "--shared-library"), builder)
    if problem.len == 0usize { ret ok }
    try emit_command_diagnostic(report, "E-CLI-9999", problem)
    if report.json { try write_all(report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n") }
    os.exit(2i32)
    ret ok
}

fn resource_input(a: *mem.Arena, path: str, named: str) -> (str, err) {
    if named.len == 0usize { ret ("", ok) }
    var full = named
    if named[0usize] != 47u8 && named[0usize] != 92u8 && !(named.len >= 2usize && named[1usize] == 58u8) {
        let (joined, join_error) = with_suffix(a, dirname(path), named)
        if join_error != ok { ret ("", join_error) }
        full = joined
    }
    let (bytes, load_error) = source.load(a, full)
    ret (bytes, load_error)
}

fn build_resources(a: *mem.Arena, path: str, is_dll: bool, builder: *nir.Builder) -> str {
    let (text, load_error) = source.load(a, path)
    if load_error != ok { ret "the resources file cannot be read" }
    if text.len > 16384usize { ret "the resources file is larger than 16 KiB" }
    let (parsed, parse_problem) = link_rsrc.parse(text)
    if parse_problem.len != 0usize { ret parse_problem }
    let (icon, icon_error) = resource_input(a, path, parsed.icon)
    if icon_error != ok { ret "the icon the resources file names cannot be read" }
    let (manifest, manifest_error) = resource_input(a, path, parsed.manifest)
    if manifest_error != ok { ret "the manifest the resources file names cannot be read" }
    let (storage, storage_error) = mem.alloc[u8](a, icon.len + manifest.len + text.len * 4usize + 8192usize)
    if storage_error != ok { ret "the resources do not fit in memory" }
    let (version_storage, version_error) = mem.alloc[u8](a, text.len * 4usize + 2048usize)
    if version_error != ok { ret "the resources do not fit in memory" }
    var out: emit_x64.Buffer = zero
    var version: emit_x64.Buffer = zero
    if emit_x64.init(&out, storage) != ok || emit_x64.init(&version, version_storage) != ok { ret "the resources do not fit in memory" }
    var spec = parsed
    let (built, build_problem) = link_rsrc.build(&out, &spec, icon, manifest, is_dll, &version)
    if build_problem.len != 0usize { ret build_problem }
    builder.rsrc = built.bytes
    builder.rsrc_entries_at = built.entries_at
    builder.rsrc_entries = built.entries
    ret ""
}

// `--arena 1g`: a count of bytes with an optional k, m or g, at least a mebibyte.
fn arena_size(spelling: str) -> (usize, bool) {
    if spelling.len == 0usize { ret (0usize, false) }
    var value = 0usize
    var at = 0usize
    while at < spelling.len {
        let byte = spelling[at]
        if byte >= 48u8 && byte <= 57u8 {
            if value > 18446744073709551usize { ret (0usize, false) }
            value = value * 10usize + usize(byte - 48u8)
        } else {
            if at == 0usize || at + 1usize != spelling.len { ret (0usize, false) }
            if byte == 107u8 { value = value * 1024usize } else {
                if byte == 109u8 { value = value * 1048576usize } else {
                    if byte == 103u8 { value = value * 1073741824usize } else { ret (0usize, false) }
                }
            }
        }
        at += 1usize
    }
    if value < 1048576usize { ret (0usize, false) }
    ret (value, true)
}

fn arena_flag(args: []str) -> usize {
    var at = 7usize
    while at + 1usize < args.len {
        if same(args[at], "--") { ret 0usize }
        if same(args[at], "--arena") {
            let (size, size_ok) = arena_size(args[at + 1usize])
            if size_ok { ret size }
        }
        if takes_value(args[at]) { at += 1usize }
        at += 1usize
    }
    ret 0usize
}

// `--inline-cap N` (D348): the cap asked for plus one, or zero when the flag is absent.
// A decimal the flags already vetted with `decimal_ok`.
fn decimal_value(spelling: str) -> usize {
    var value = 0usize
    var digit = 0usize
    while digit < spelling.len {
        value = value * 10usize + usize(spelling[digit] - 48u8)
        digit += 1usize
    }
    ret value
}

fn inline_cap_flag(args: []str) -> usize {
    let (cap, given) = decimal_flag(args, "--inline-cap")
    if given { ret cap + 1usize }
    ret 0usize
}

// `--capture N` (D370, H18): how many bytes of each of the child's streams `run --json`
// carries in its record; a mebibyte without the flag. The rest stays in the files.
fn capture_flag(args: []str) -> usize {
    let (count, given) = decimal_flag(args, "--capture")
    if given { ret count }
    ret 1048576usize
}

// `--deadline MS` (D399, H16): how long a build may run before it is cancelled at the
// next checkpoint between phases, and whether the flag was given at all -- zero with
// the flag is a deadline that has already passed.
fn deadline_flag(args: []str) -> (usize, bool) {
    let (deadline, given) = decimal_flag(args, "--deadline")
    ret (deadline, given)
}

// A `snake_case` value name: letters, digits and underscores, not starting with a digit.
fn identifier_ok(spelling: str) -> bool {
    if spelling.len == 0usize || spelling.len > 64usize { ret false }
    if spelling[0usize] >= 48u8 && spelling[0usize] <= 57u8 { ret false }
    var at = 0usize
    while at < spelling.len {
        let b = spelling[at]
        if !((b >= 97u8 && b <= 122u8) || (b >= 65u8 && b <= 90u8) || (b >= 48u8 && b <= 57u8) || b == 95u8) { ret false }
        at += 1usize
    }
    ret true
}

// A numeric flag value: up to 19 digits and no usize overflow, so a budget above
// seven digits is not silently ignored. (A bad value still falls through as absent;
// the usage diagnostic for it is not wired yet.)
fn decimal_ok(spelling: str) -> bool {
    if spelling.len == 0usize || spelling.len > 19usize { ret false }
    var value = 0usize
    var at = 0usize
    while at < spelling.len {
        let digit = spelling[at]
        if digit < 48u8 || digit > 57u8 { ret false }
        let d = usize(digit - 48u8)
        if value > 18446744073709551615usize / 10usize { ret false }
        value = value * 10usize
        if value > 18446744073709551615usize - d { ret false }
        value = value + d
        at += 1usize
    }
    ret true
}

// `-j N` (D331): the worker count asked for, none when the flag is absent.
// `--fault-select-inlined DEPTH` (D1528); zero without it.
fn fault_select_flag(args: []str) -> usize {
    let (depth, given) = decimal_flag(args, "--fault-select-inlined")
    if given { ret depth }
    ret 0usize
}

// `--memory-budget SIZE` (D1527, H16): as `--arena` spells a size; zero without it.
fn memory_budget_flag(args: []str) -> usize {
    var at = 7usize
    while at + 1usize < args.len {
        if same(args[at], "--") { ret 0usize }
        if same(args[at], "--memory-budget") {
            let (size, size_ok) = arena_size(args[at + 1usize])
            if size_ok { ret size }
            ret 0usize
        }
        if takes_value(args[at]) { at += 1usize }
        at += 1usize
    }
    ret 0usize
}

fn jobs_flag(args: []str) -> usize {
    var at = 7usize
    while at + 1usize < args.len {
        if same(args[at], "--") { ret 0usize }
        if same(args[at], "-j") { ret jobs_count(args[at + 1usize]) }
        if takes_value(args[at]) { at += 1usize }
        at += 1usize
    }
    ret 0usize
}

// `NEPER_JOBS` (C147): the worker count a build takes when no `-j` is given, so a
// host short of commit charge caps every build of a suite from one place. Zero when
// unset or not a count; an explicit `-j` always wins.
fn jobs_environment(a: *mem.Arena) -> usize {
    let (text, env_error) = os.env(a, "NEPER_JOBS")
    if env_error != ok { ret 0usize }
    ret jobs_count(text)
}

// A decimal count from one to a thousand, or zero for anything else.
fn jobs_count(spelling: str) -> usize {
    if spelling.len == 0usize || spelling.len > 4usize { ret 0usize }
    var value = 0usize
    var at = 0usize
    while at < spelling.len {
        let byte = spelling[at]
        if byte < 48u8 || byte > 57u8 { ret 0usize }
        value = value * 10usize + usize(byte - 48u8)
        at += 1usize
    }
    if value > 1000usize { ret 0usize }
    ret value
}

// The file's name without its directories, for an operand's source identity.
fn basename(path: str) -> str {
    var start = 0usize
    var at = 0usize
    while at < path.len {
        if path[at] == 47u8 || path[at] == 92u8 { start = at + 1usize }
        at += 1usize
    }
    ret path[start..path.len]
}

// T054: one usage text, rendered from the same command catalogue `info.commands` and
// `--capabilities` use, so help and the usage errors cannot disagree with them.
fn usage_body(buffer: []u8) -> usize {
    var at = tool.nptest_copy(buffer, 0usize, "usage: neper <command> [arguments]; commands: ")
    let table = tool.command_catalogue()
    var index = 0usize
    var first = true
    while index < table.len {
        let start = index
        while index < table.len && table[index] != 58u8 { index += 1usize }
        if !first { at = tool.nptest_copy(buffer, at, ", ") }
        at = tool.nptest_copy(buffer, at, table[start..index])
        first = false
        while index < table.len && table[index] != 124u8 { index += 1usize }
        if index < table.len { index += 1usize }
    }
    ret at
}

fn usage_to_stderr() -> err {
    var storage: [4096]u8 = zero
    let length = usage_body(storage[..])
    var text = ""
    text = storage[0usize..length]
    try stderr_text(text)
    try stderr_text("\n")
    ret ok
}

fn usage_to_stdout() -> err {
    var storage: [4096]u8 = zero
    let length = usage_body(storage[..])
    var text = ""
    text = storage[0usize..length]
    try io.print(text)
    try io.print("\n")
    ret ok
}

fn tool_usage() -> err {
    try stderr_text("error[E-CLI-9999]: ")
    try usage_to_stderr()
    os.exit(1i32)
    ret ok
}

// The target this compiler runs on, for `info` (D229).
// ponytail: probed from the standard-handle value -- a Linux fd is 2, a Windows HANDLE
// never is -- until the runtime has a host intrinsic.
// The directory the compiler runs from: spec section 2 puts the toolchain's `lib/`
// beside the binary, so it is the toolchain root of every short-form command.
fn own_directory(path: str) -> str {
    var end = 0usize
    var at = 0usize
    while at < path.len {
        if path[at] == 47u8 || path[at] == 92u8 { end = at }
        at += 1usize
    }
    if end == 0usize { ret "." }
    ret path[0usize..end]
}

// Whether `args` is one of spec section 2's spellings, and its positional form if so:
//   build FILE [-o OUT] [--target ARCH-OS] [--release] [--json] [--project DIR]
//   run FILE [--target ARCH-OS] [--release] [-- ARGS...]            (always --json)
//   check FILE [--json] [--path REL] | fmt FILE [--check] [--json] | index FILE | dis FILE
//   build-manifest FILE | info
// The toolchain root is the binary's own directory, the target the host unless
// `--target` says, and `build`'s output the operand's stem beside it, `.exe` on Windows.
error NotShortForm
// A query command's named flags were malformed (T078); the usage text answers it.
error QueryUsage

// `main` sits at the bootstrap's local cap, so the rewrite and the second dispatch
// live here: `NotShortForm` means the arguments were already positional.
// Section 1's header command for a spelling, short or positional; `info` for the rest.
fn stream_command_name(spelling: str) -> str {
    if same(spelling, "build") || same(spelling, "emit-executable") { ret "build" }
    if same(spelling, "run") { ret "run" }
    if same(spelling, "check") || same(spelling, "check-file") || same(spelling, "check-project") { ret "check" }
    if same(spelling, "test") || same(spelling, "test-file") || same(spelling, "test-project") { ret "test" }
    if same(spelling, "fmt") || same(spelling, "fmt-file") { ret "fmt" }
    if same(spelling, "tokens") { ret "tokens" }
    if same(spelling, "parse") { ret "parse" }
    if same(spelling, "index") || same(spelling, "index-file") { ret "index" }
    if same(spelling, "dis") || same(spelling, "dis-file") { ret "dis" }
    ret "info"
}

// E-CLI-9999 and exit 2 before any source is read: a record in the stream under `--json`.
fn refuse_cli(args: []str, message: str) -> err {
    var report = stderr_sink()
    var json = false
    var scan = 1usize
    while scan < args.len {
        if same(args[scan], "--json") { json = true }
        scan += 1usize
    }
    if json {
        report.json = true
        report.file = os.stdout()
        try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"")
        try write_all(&report, stream_command_name(args[1usize]))
        try write_all(&report, "\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    }
    try emit_command_diagnostic(&report, "E-CLI-9999", message)
    if json { try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n") }
    os.exit(2i32)
    ret ok
}

fn dispatch_short_form(a: *mem.Arena, args: []str) -> err {
    // `--language-version MAJOR.MINOR` (section 1, D283) selects an advertised version;
    // the one advertised is 0.1, so a match is taken off the arguments and anything else
    // is E-CLI-9999 before any source is read, as a record under `--json`.
    var at = 1usize
    while at + 1usize < args.len {
        if same(args[at], "--language-version") {
            if !same(args[at + 1usize], "0.1") {
                try refuse_cli(args, "the language version is not advertised; `info --json` lists the profiles")
                ret ok
            }
            let (stripped, stripped_error) = mem.alloc[str](a, args.len)
            if stripped_error != ok { ret stripped_error }
            var count = 0usize
            var copy = 0usize
            while copy < args.len {
                if copy != at && copy != at + 1usize {
                    stripped[count] = args[copy]
                    count += 1usize
                }
                copy += 1usize
            }
            ret run_arguments(a, stripped[0usize..count])
        }
        at += 1usize
    }
    let (long_form, rewritten, rewrite_error) = short_form(a, args)
    if rewrite_error != ok { ret rewrite_error }
    if !rewritten { ret NotShortForm }
    ret dispatch(a, long_form)
}

fn short_form(a: *mem.Arena, args: []str) -> ([]str, bool, err) {
    if args.len < 2usize { ret (args, false, ok) }
    let command = args[1usize]
    let is_build = same(command, "build")
    // The positional `run FILE ROOT ARCH OS OUT ...` has an architecture fourth.
    let is_run = same(command, "run") && !(args.len >= 7usize && (same(args[4usize], "x64") || same(args[4usize], "wasm32")))
    let is_check = same(command, "check")
    let is_fmt = same(command, "fmt")
    let is_index = same(command, "index")
    let is_dis = same(command, "dis")
    let is_manifest = same(command, "build-manifest")
    // `test FILE [--json] [--project DIR]` (D292): always the stream, its WORKDIR
    // `.neper/debug/test/` under the project root, made when missing.
    let is_test = same(command, "test")
    if !(is_build || is_run || is_check || is_fmt || is_index || is_dis || is_manifest || is_test) { ret (args, false, ok) }
    // `check` and `test` with no operand (D294): the project the current directory is in,
    // as `check-project` and `test-project`; a `--` flag first is no operand either.
    // Only a command with no operand anywhere is a project's (D1682): `fmt --path x.e -`
    // is not `fmt` of the whole project, and an operand after a flag is refused.
    let no_operand = !names_operand(args)
    if !no_operand && args[2usize].len > 1usize && args[2usize][0usize] == 45u8 { ret (args, false, ok) }
    let project_form = (is_check || is_test || is_fmt || is_index) && no_operand
    // `build` and `run` of a project (T002): no operand, or an operand that is not a `.e`
    // file -- a directory -- builds the project's `src/main.e`.
    let project_program = (is_build || is_run) && (no_operand || !(args[2usize].len > 2usize && args[2usize][args[2usize].len - 2usize] == 46u8 && args[2usize][args[2usize].len - 1usize] == 101u8))
    if args.len < 3usize && !project_form && !project_program { ret (args, false, ok) }
    var file = ""
    // `-` is stdin to `fmt`, `tokens` and `parse`: only a project build reads no operand.
    if !project_form && !(project_program && no_operand) { file = args[2usize] }
    let root = own_directory(args[0usize])
    // Flags after the operand.
    var triple = host_target_for(a, args[0usize])
    var output = ""
    var has_output = false
    var release = false
    var threads = false
    var source_map = false
    var unchecked = false
    var strip = false
    var subsystem = ""
    var resources = ""
    var json = false
    var check_only = false
    var project_dir = ""
    var virtual_path = ""
    var jobs = ""
    var perturb = false
    var program_args_at = args.len
    var at = 3usize
    if project_form || (project_program && no_operand) { at = 2usize }
    let flags_from = at
    while at < args.len {
        if same(args[at], "--") {
            program_args_at = at
            at = args.len
        } else {
            if (same(args[at], "--target") || same(args[at], "--triple")) && at + 1usize < args.len {
                triple = args[at + 1usize]
                at += 1usize
            } else {
                if same(args[at], "-o") && at + 1usize < args.len {
                    output = args[at + 1usize]
                    has_output = true
                    at += 1usize
                } else {
                    if same(args[at], "--project") && at + 1usize < args.len {
                        project_dir = args[at + 1usize]
                        at += 1usize
                    } else {
                        if same(args[at], "--path") && at + 1usize < args.len {
                            virtual_path = args[at + 1usize]
                            at += 1usize
                        } else {
                            if same(args[at], "-j") && at + 1usize < args.len {
                                jobs = args[at + 1usize]
                                at += 1usize
                            }
                            if same(args[at], "--release") { release = true }
                            if same(args[at], "--threads") { threads = true }
                            if same(args[at], "--source-map") { source_map = true }
                            if same(args[at], "--unchecked") { unchecked = true }
                            if same(args[at], "--strip") { strip = true }
                            if same(args[at], "--resources") && at + 1usize < args.len {
                                resources = args[at + 1usize]
                                at += 1usize
                            }
                            // A missing value is kept, for the long form to refuse.
                            if same(args[at], "--subsystem") {
                                subsystem = "?"
                                if at + 1usize < args.len {
                                    subsystem = args[at + 1usize]
                                    at += 1usize
                                }
                            }
                            if same(args[at], "--json") { json = true }
                            if same(args[at], "--check") { check_only = true }
                            if same(args[at], "--perturb") { perturb = true }
                        }
                    }
                }
            }
            at += 1usize
        }
    }
    // What the short form does not read goes to the long form as it stands, for it to
    // judge (T079): a flag it knows is taken, one it does not is refused by name.
    let (extras, extras_error) = mem.alloc[str](a, args.len)
    if extras_error != ok { ret (args, false, extras_error) }
    var extra_count = 0usize
    var scan = flags_from
    while scan < program_args_at {
        let values = short_flag_values(args[scan])
        if values == 99usize {
            extras[extra_count] = args[scan]
            extra_count += 1usize
            scan += 1usize
        } else {
            scan += values + 1usize
        }
    }
    let extra = extras[0usize..extra_count]
    // `ARCH-OS` splits at its dash.
    var dash = 0usize
    while dash < triple.len && triple[dash] != 45u8 { dash += 1usize }
    if dash == triple.len { ret (args, false, ok) }
    let arch = triple[0usize..dash]
    let os_name = triple[dash + 1usize..triple.len]
    let (long_form, long_error) = mem.alloc[str](a, args.len + 12usize)
    if long_error != ok { ret (args, false, long_error) }
    var count = 0usize
    long_form[count] = args[0usize]
    count += 1usize
    if is_build || is_run {
        if project_program {
            let (program, program_output, program_error) = project_program_root(a, file, os_name)
            if program_error != ok { ret (args, false, program_error) }
            file = program
            if !has_output {
                output = program_output
                has_output = true
            }
        }
        if !has_output {
            var suffix = ""
            if same(os_name, "windows") { suffix = ".exe" }
            if same(os_name, "wasi") { suffix = ".wasm" }
            let (named, named_error) = with_suffix(a, nptest_stem(file), suffix)
            if named_error != ok { ret (args, false, named_error) }
            output = named
        }
        if is_run { long_form[count] = "run" } else { long_form[count] = "emit-executable" }
        count += 1usize
        long_form[count] = file
        long_form[count + 1usize] = root
        long_form[count + 2usize] = arch
        long_form[count + 3usize] = os_name
        long_form[count + 4usize] = output
        count += 5usize
        if release {
            long_form[count] = "--release"
            count += 1usize
        }
        if threads {
            long_form[count] = "--threads"
            count += 1usize
        }
        if source_map {
            long_form[count] = "--source-map"
            count += 1usize
        }
        if unchecked {
            long_form[count] = "--unchecked"
            count += 1usize
        }
        if strip {
            long_form[count] = "--strip"
            count += 1usize
        }
        if subsystem.len != 0usize {
            long_form[count] = "--subsystem"
            long_form[count + 1usize] = subsystem
            count += 2usize
        }
        if resources.len != 0usize {
            long_form[count] = "--resources"
            long_form[count + 1usize] = resources
            count += 2usize
        }
        if json || is_run {
            long_form[count] = "--json"
            count += 1usize
        }
        // A rebuild is incremental (C097, spec section 12): the unchanged modules' artifacts
        // under `.neper/<mode>/em/` are kept, and the image is the clean build's.
        long_form[count] = "--incremental"
        count += 1usize
        if project_dir.len != 0usize {
            long_form[count] = "--project"
            long_form[count + 1usize] = project_dir
            count += 2usize
        }
        if jobs.len != 0usize {
            long_form[count] = "-j"
            long_form[count + 1usize] = jobs
            count += 2usize
        }
        if perturb {
            long_form[count] = "--perturb"
            count += 1usize
        }
        count = append_all(long_form, count, extra)
        var program_at = program_args_at
        while program_at < args.len {
            long_form[count] = args[program_at]
            count += 1usize
            program_at += 1usize
        }
        ret (long_form[0usize..count], true, ok)
    }
    if project_form {
        var dir = project_dir
        if dir.len == 0usize {
            let (found, found_error) = project_from_cwd(a)
            if found_error != ok { ret (args, false, found_error) }
            dir = found
        }
        // `fmt` over the project (D295): in place, or `--check`; `--json` the stream (T006).
        if is_fmt {
            long_form[count] = "fmt-project"
            long_form[count + 1usize] = dir
            long_form[count + 2usize] = "--write"
            if check_only { long_form[count + 2usize] = "--check" }
            count += 3usize
            if json {
                long_form[count] = "--json"
                count += 1usize
            }
            count = append_all(long_form, count, extra)
            ret (long_form[0usize..count], true, ok)
        }
        var leaf = "check"
        if is_test { leaf = "test" }
        if is_index { leaf = "index" }
        let (project_workdir, project_workdir_error) = workdir_under(a, dir, leaf)
        if project_workdir_error != ok { ret (args, false, project_workdir_error) }
        long_form[count] = "check-project"
        if is_test { long_form[count] = "test-project" }
        if is_index { long_form[count] = "index-project" }
        long_form[count + 1usize] = dir
        long_form[count + 2usize] = root
        long_form[count + 3usize] = arch
        long_form[count + 4usize] = os_name
        long_form[count + 5usize] = project_workdir
        long_form[count + 6usize] = "--json"
        count += 7usize
        // `index --all` (T009), the toolchain's library as well, goes on with the rest.
        count = append_all(long_form, count, extra)
        ret (long_form[0usize..count], true, ok)
    }
    if is_fmt {
        long_form[count] = "fmt-file"
        long_form[count + 1usize] = file
        count += 2usize
        if check_only {
            long_form[count] = "--check"
            count += 1usize
        }
        if json || check_only {
            long_form[count] = "--json"
            count += 1usize
        }
        // Spec section 13: `fmt FILE` formats the file in place; `-` prints (D295).
        if !json && !check_only && !same(file, "-") {
            long_form[count] = "--write"
            count += 1usize
        }
        if virtual_path.len != 0usize {
            long_form[count] = "--path"
            long_form[count + 1usize] = virtual_path
            count += 2usize
        }
        count = append_all(long_form, count, extra)
        ret (long_form[0usize..count], true, ok)
    }
    if is_test {
        let (workdir, workdir_error) = test_workdir(a, file, project_dir)
        if workdir_error != ok { ret (args, false, workdir_error) }
        long_form[count] = "test-file"
        long_form[count + 1usize] = file
        long_form[count + 2usize] = root
        long_form[count + 3usize] = arch
        long_form[count + 4usize] = os_name
        long_form[count + 5usize] = workdir
        long_form[count + 6usize] = "--json"
        count += 7usize
        count = append_all(long_form, count, extra)
        ret (long_form[0usize..count], true, ok)
    }
    if is_check { long_form[count] = "check-file" }
    if is_index { long_form[count] = "index-file" }
    if is_dis { long_form[count] = "dis-file" }
    if is_manifest { long_form[count] = "build-manifest-file" }
    count += 1usize
    long_form[count] = file
    long_form[count + 1usize] = root
    long_form[count + 2usize] = arch
    long_form[count + 3usize] = os_name
    count += 4usize
    if json || is_index || is_dis || is_manifest {
        long_form[count] = "--json"
        count += 1usize
    }
    if is_check && virtual_path.len != 0usize {
        long_form[count] = "--path"
        long_form[count + 1usize] = virtual_path
        count += 2usize
    }
    count = append_all(long_form, count, extra)
    ret (long_form[0usize..count], true, ok)
}

// The short `test`'s WORKDIR (D292): `.neper/debug/test` under `project_dir` when given,
// else under the project the operand is in, or its own directory; each level made once.
fn test_workdir(a: *mem.Arena, file: str, project_dir: str) -> (str, err) {
    var root = project_dir
    if root.len == 0usize {
        let (discovered, discovery_error) = project.discover(a, file)
        if discovery_error != ok { ret ("", discovery_error) }
        root = discovered.root
    }
    let (workdir, workdir_error) = workdir_under(a, root, "test")
    ret (workdir, workdir_error)
}

// The project the current directory is in (D294): `project.discover` from a name
// beside it, so the walk starts at the directory itself.
// Whether a short form names an operand after its command (D1682): an argument that is
// neither a flag nor a flag's value, `-` (stdin) among them; `--` ends the search.
fn names_operand(args: []str) -> bool {
    var at = 2usize
    while at < args.len {
        let arg = args[at]
        if same(arg, "--") { ret false }
        if arg.len == 0usize || arg[0usize] != 45u8 || same(arg, "-") { ret true }
        if same(arg, "--path") || same(arg, "--project") || same(arg, "-o") || same(arg, "-j") || same(arg, "--target") || same(arg, "--triple") { at += 1usize }
        at += 1usize
    }
    ret false
}

// The program a project builds (T002): `src/main.e` under the project `directory` is
// in, or the working directory's when it is empty, and the executable named after the
// project's directory as a program root's is after its module.
fn project_program_root(a: *mem.Arena, directory: str, os_name: str) -> (str, str, err) {
    var root = directory
    if root.len == 0usize {
        let (found, found_error) = project_from_cwd(a)
        if found_error != ok { ret ("", "", found_error) }
        root = found
    } else {
        let (probe, probe_error) = tool.manifest_join(a, directory, "main.e")
        if probe_error != ok { ret ("", "", probe_error) }
        let (discovered, discovery_error) = project.discover(a, probe)
        if discovery_error != ok { ret ("", "", discovery_error) }
        root = discovered.root
    }
    let (sources, sources_error) = tool.manifest_join(a, root, "src")
    if sources_error != ok { ret ("", "", sources_error) }
    let (program, program_error) = tool.manifest_join(a, sources, "main.e")
    if program_error != ok { ret ("", "", program_error) }
    // `.` names no project: the working directory's own name does.
    var name = basename(root)
    if name.len == 0usize || same(name, ".") {
        let (here, here_error) = os.current_dir(a)
        if here_error == ok { name = basename(here) }
    }
    if name.len == 0usize || same(name, ".") || same(name, "..") { name = "main" }
    var suffix = ""
    if same(os_name, "windows") { suffix = ".exe" }
    let (output, output_error) = with_suffix(a, name, suffix)
    if output_error != ok { ret ("", "", output_error) }
    ret (program, output, ok)
}

fn project_from_cwd(a: *mem.Arena) -> (str, err) {
    let (dir, dir_error) = os.current_dir(a)
    if dir_error != ok { ret ("", dir_error) }
    let (probe, probe_error) = tool.manifest_join(a, dir, "main.e")
    if probe_error != ok { ret ("", probe_error) }
    let (discovered, discovery_error) = project.discover(a, probe)
    if discovery_error != ok { ret ("", discovery_error) }
    ret (discovered.root, ok)
}

// `<root>/.neper/debug/<leaf>`, each level made once.
fn workdir_under(a: *mem.Arena, root: str, leaf: str) -> (str, err) {
    let (dot_dir, dot_error) = tool.manifest_join(a, root, ".neper")
    if dot_error != ok { ret ("", dot_error) }
    let dot_made = ensure_dir(a, dot_dir)
    if dot_made != ok { ret ("", dot_made) }
    let (mode_dir, mode_error) = tool.manifest_join(a, dot_dir, "debug")
    if mode_error != ok { ret ("", mode_error) }
    let mode_made = ensure_dir(a, mode_dir)
    if mode_made != ok { ret ("", mode_made) }
    let (workdir, workdir_error) = tool.manifest_join(a, mode_dir, leaf)
    if workdir_error != ok { ret ("", workdir_error) }
    let made = ensure_dir(a, workdir)
    if made != ok { ret ("", made) }
    ret (workdir, ok)
}

// A directory that is there afterwards: made, or already present.
fn ensure_dir(a: *mem.Arena, path: str) -> err {
    let made = os.mkdir(a, path)
    if made != ok && made != os.Exists { ret made }
    ret ok
}

// The host by the shape of its current directory (D348): an absolute path begins
// with `/` on Linux and with a drive on Windows. A handle's representation is its
// module's (E-SAFETY-0010), and the bootstrap has no `when` in a body.
// The device build (D1610): the program checked against the host, every module lowered
// with kernels as plain functions, and the kernels written as one SPIR-V module.
fn spirv_command(a: *mem.Arena, args: []str) -> err {
    ret device_command(a, args, false)
}

fn msl_command(a: *mem.Arena, args: []str) -> err {
    ret device_command(a, args, true)
}

fn device_command(a: *mem.Arena, args: []str, as_msl: bool) -> err {
    var report = stderr_sink()
    var loaded: graph.Graph = zero
    try init_cli_graph(a, &loaded)
    var host_os = "windows"
    if same(host_target(a), "x64-linux") { host_os = "linux" }
    if same(host_target(a), "x64-macos") || same(host_target(a), "aarch64-macos") { host_os = "macos" }
    let load_error = load_graph(a, &report, &loaded, args[2usize], args[3usize], "x64", host_os)
    if load_error != ok {
        if load_error == mem.Exhausted { ret exhausted_diagnostic(&report) }
        try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read as a module")
        os.exit(2i32)
        ret ok
    }
    var resolver: resolve.Resolver = zero
    try init_cli_resolver(a, &resolver, &loaded, &report)
    let resolve_error = resolve.collect(&resolver, &loaded)
    if resolve_error != ok {
        try print_resolve_diagnostic(&report, &loaded, &resolver, resolve_error)
        os.exit(1i32)
        ret ok
    }
    var checker: check.Checker = zero
    try init_cli_checker(a, &checker, &loaded, &report)
    checker.arena = a
    let check_error = check.run(&checker, &resolver, &loaded)
    if check_error != ok {
        try print_check_diagnostic(&report, &loaded, &checker, check_error)
        os.exit(1i32)
        ret ok
    }
    var builder: nir.Builder = zero
    var signatures: nir.Signatures = zero
    try init_cli_nir(a, &builder, &signatures, checker.parameter_count + checker.return_type_count + 1usize, &loaded, &report, body_bytes_of(&loaded, false), 1usize, false)
    builder.spirv = true
    let (inlined, inlined_error) = mem.alloc[nir.InlinedRef](a, 4096usize)
    if inlined_error != ok { ret inlined_error }
    builder.inlined = inlined
    let (inlined_marks, inlined_marks_error) = mem.alloc[u8](a, inlined.len)
    if inlined_marks_error != ok { ret inlined_marks_error }
    builder.inlined_marks = inlined_marks
    try lower.declare_globals(&checker, &builder)
    let (bindings, bindings_error) = mem.alloc[lower.Binding](a, sized(16384usize, loaded.total_bytes, 64usize))
    if bindings_error != ok { ret bindings_error }
    var module_at = 0usize
    while module_at < loaded.count {
        try lower.module(&checker, &loaded, module_at, &builder, &signatures, bindings)
        module_at += 1usize
    }
    var failure = "the kernels cannot be written as SPIR-V"
    var checked = false
    if as_msl {
        failure = "the kernels cannot be written as MSL"
        let (text, source_error) = msl.emit(a, &checker, &loaded, &builder, &signatures, 0usize, &failure, &checked)
        if source_error != ok {
            try emit_command_diagnostic(&report, "E-GPU-9999", failure)
            os.exit(1i32)
            ret ok
        }
        try save_bytes(a, args[6usize], text)
        let (done, done_error) = os.write(os.stdout(), "msl written\n")
        ret done_error
    }
    let (words, emit_error) = spirv.emit(a, &checker, &loaded, &builder, &signatures, 0usize, &failure, &checked)
    if emit_error != ok {
        try emit_command_diagnostic(&report, "E-GPU-9999", failure)
        os.exit(1i32)
        ret ok
    }
    try save_bytes(a, args[6usize], words)
    let (written, written_error) = os.write(os.stdout(), "spir-v written\n")
    ret written_error
}

// The barrier oracle the native path builds before it lowers a kernel (D24): the helpers a
// kernel with a barrier must copy in, as frame mode requires (no SPIR-V here, so no device
// oracle). A debug build, one worker.
fn wasm_barrier_oracle(a: *mem.Arena, report: *Sink, loaded: *graph.Graph, checker: *check.Checker, builder: *nir.Builder, bindings: []lower.Binding) -> err {
    let (device_reachable, device_reachable_error) = mem.alloc[bool](a, checker.function_count)
    if device_reachable_error != ok { ret device_reachable_error }
    let reach_error = check.device_reachable_functions(checker, loaded, device_reachable)
    if reach_error != ok {
        try print_check_diagnostic(report, loaded, checker, reach_error)
        os.exit(1i32)
        ret ok
    }
    let (needs_barrier, needs_barrier_error) = lower.barrier_helper_present(checker, loaded, device_reachable)
    if needs_barrier_error != ok { ret needs_barrier_error }
    if needs_barrier {
        let (barrier, barrier_error) = build_barrier_oracle(a, checker, loaded, bindings, device_reachable, 1usize, false, false)
        if barrier_error != ok {
            try print_lower_diagnostic(report, loaded, checker, barrier.builder, barrier_error)
            os.exit(1i32)
            ret ok
        }
        var marked = 0usize
        var entry_at = 0usize
        while entry_at < barrier.count {
            if barrier.entries[entry_at].mandatory { marked += 1usize }
            entry_at += 1usize
        }
        let (combined, combined_error) = mem.alloc[nir.InlineEntry](a, marked + builder.inline_entry_count)
        if combined_error != ok { ret combined_error }
        var at = 0usize
        entry_at = 0usize
        while entry_at < barrier.count {
            if barrier.entries[entry_at].mandatory {
                combined[at] = barrier.entries[entry_at]
                at += 1usize
            }
            entry_at += 1usize
        }
        builder.has_oracle = true
        builder.inline_entries = combined
        builder.inline_entry_count = at
    }
    ret ok
}

// `node` for a wasm32-wasi `run` (C209, D5681): NEPER_NODE when set, else the first PATH
// directory that holds `node` (`node.exe` on Windows). Empty when neither does.
fn find_node(a: *mem.Arena) -> (str, err) {
    let (named, named_error) = os.env(a, "NEPER_NODE")
    if named_error == ok && named.len != 0usize { ret (named, ok) }
    let (path, path_error) = os.env(a, "PATH")
    if path_error != ok { ret ("", ok) }
    var separator = 58u8
    var program = "/node"
    if same(host_target(a), "x64-windows") {
        separator = 59u8
        program = "/node.exe"
    }
    var start = 0usize
    var at = 0usize
    while at <= path.len {
        if at == path.len || path[at] == separator {
            if at > start {
                let (candidate, join_error) = with_suffix(a, path[start..at], program)
                if join_error != ok { ret ("", join_error) }
                let (probe, probe_size, probe_error) = source.load_prefix(a, candidate, 1usize)
                if probe_error == ok { ret (candidate, ok) }
            }
            start = at + 1usize
        }
        at += 1usize
    }
    ret ("", ok)
}

// `run ... wasm32 wasi OUT`: the module just written, run by the runner under the toolchain's
// `tools/wasm/` and reported as a native run is (the `run` record, then the result).
fn wasm_run(a: *mem.Arena, report: *Sink, args: []str, node: str, loaded: *graph.Graph, checker: *check.Checker) -> err {
    let (runner, runner_error) = with_suffix(a, args[3usize], "/tools/wasm/run-wasm.mjs")
    if runner_error != ok { ret runner_error }
    let program = program_arguments(args)
    let (arguments, arguments_error) = mem.alloc[str](a, program.len + 3usize)
    if arguments_error != ok { ret arguments_error }
    arguments[0usize] = "--no-warnings"
    arguments[1usize] = runner
    arguments[2usize] = args[6usize]
    var copy = 0usize
    while copy < program.len {
        arguments[3usize + copy] = program[copy]
        copy += 1usize
    }
    report.build.capture_limit = capture_flag(args)
    let (status, stdout_captured, stderr_captured, run_error) = run_program(a, report, node, arguments, args, args[6usize])
    if run_error != ok {
        try emit_command_diagnostic(report, "E-CLI-9999", "the module could not be run")
        try write_all(report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
        os.exit(2i32)
        ret ok
    }
    try chunk_output(a, report, args, stdout_captured, stderr_captured)
    try tool.run_record(a, loaded, checker.functions[0usize..checker.signature_function_count], status, unless_chunked(args, stdout_captured), unless_chunked(args, stderr_captured), loaded.modules[0usize].name, basename(args[2usize]), loaded.modules[0usize].text, loaded.modules[0usize].spelling)
    try write_all(report, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"executable\":")
    try write_json_string(report, args[6usize])
    try write_all(report, ",\"process_exit_code\":")
    if status < 0i32 {
        try write_all(report, "-")
        try write_usize(report, usize(0i32 - status))
    } else {
        try write_usize(report, usize(status))
    }
    try write_all(report, ",\"stdout_bytes\":")
    try write_usize(report, report.build.stdout_bytes)
    try write_all(report, ",\"stderr_bytes\":")
    try write_usize(report, report.build.stderr_bytes)
    try write_all(report, ",\"capture_limit\":")
    try write_usize(report, report.build.capture_limit)
    if report.build.stdout_bytes > report.build.capture_limit || report.build.stderr_bytes > report.build.capture_limit {
        try write_all(report, ",\"captured_complete\":false")
    } else {
        try write_all(report, ",\"captured_complete\":true")
    }
    ret write_all(report, ",\"diagnostics\":0}}\n")
}

// `emit-executable FILE ROOT wasm32 wasi OUT` (D5213): the program checked against
// wasm32-wasi, every module lowered into one builder, and the whole program written as one
// WebAssembly module that `node:wasi` runs.
fn wasm_command(a: *mem.Arena, args: []str) -> err {
    var report = stderr_sink()
    let running = same(args[1usize], "run")
    var node = ""
    if running {
        report.json = true
        report.file = os.stdout()
        try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"run\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
        let (found, found_error) = find_node(a)
        if found_error != ok { ret found_error }
        if found.len == 0usize {
            try emit_command_diagnostic(&report, "E-CLI-9999", "running a wasm32-wasi module needs Node.js: node on PATH, or NEPER_NODE")
            try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
            os.exit(2i32)
            ret ok
        }
        node = found
    }
    var loaded: graph.Graph = zero
    try init_cli_graph(a, &loaded)
    let load_error = load_graph(a, &report, &loaded, args[2usize], args[3usize], "wasm32", "wasi")
    if load_error != ok {
        if load_error == mem.Exhausted { ret exhausted_diagnostic(&report) }
        try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read as a module")
        os.exit(2i32)
        ret ok
    }
    var resolver: resolve.Resolver = zero
    try init_cli_resolver(a, &resolver, &loaded, &report)
    let resolve_error = resolve.collect(&resolver, &loaded)
    if resolve_error != ok {
        try print_resolve_diagnostic(&report, &loaded, &resolver, resolve_error)
        os.exit(1i32)
        ret ok
    }
    var checker: check.Checker = zero
    try init_cli_checker(a, &checker, &loaded, &report)
    checker.arena = a
    // One checker checks every body and lowers every module, where the native path forks one
    // per worker and each holds a share (D5660): its type table fills with both, to a
    // thirty-sixth of the source's bytes in the widest fixture (ui_navigation) where the
    // sizing for a check alone allows a sixty-fourth. The wider table, and the builder's
    // pools below, come out of a reservation, committed as they are touched, not the root.
    var held: mem.Arena = zero
    var held_error = ok
    (held, held_error) = graph.reserved_arena(a)
    if held_error != ok { ret held_error }
    let (wide_types, wide_types_error) = mem.alloc[check.Type](&held, sized(65536usize, loaded.total_bytes, 16usize))
    if wide_types_error != ok { ret wide_types_error }
    checker.types = wide_types
    let check_error = check.run(&checker, &resolver, &loaded)
    if check_error != ok {
        try print_check_diagnostic(&report, &loaded, &checker, check_error)
        os.exit(1i32)
        ret ok
    }
    var error_conflict: error_table.Conflict = zero
    var error_validation_error = error_table.validate_declarations(&resolver, &loaded, &error_conflict)
    if error_validation_error == ok { error_validation_error = error_table.validate_link(&resolver, &loaded, &error_conflict) }
    if error_validation_error != ok {
        try print_error_table_diagnostic(&report, &loaded, &error_conflict, error_validation_error)
        try finish_report(&report)
        os.exit(1i32)
        ret ok
    }
    let (error_values, error_values_error) = mem.alloc[usize](a, 4096usize)
    if error_values_error != ok { ret error_values_error }
    let (error_spellings, error_spellings_error) = mem.alloc[str](a, 4096usize)
    if error_spellings_error != ok { ret error_spellings_error }
    let (error_count, error_build_error) = error_table.build(a, &resolver, &loaded, error_values, error_spellings)
    if error_build_error != ok { ret error_build_error }
    checker.error_values = error_values
    checker.error_spellings = error_spellings
    checker.error_count = error_count
    var builder: nir.Builder = zero
    var signatures: nir.Signatures = zero
    try init_cli_nir(&held, &builder, &signatures, checker.parameter_count + checker.return_type_count + 1usize, &loaded, &report, body_bytes_of(&loaded, false), 1usize, false)
    let (inlined, inlined_error) = mem.alloc[nir.InlinedRef](a, 4096usize)
    if inlined_error != ok { ret inlined_error }
    builder.inlined = inlined
    let (inlined_marks, inlined_marks_error) = mem.alloc[u8](a, inlined.len)
    if inlined_marks_error != ok { ret inlined_marks_error }
    builder.inlined_marks = inlined_marks
    // `--release` (D5650): the same debug-only rows left out as codegen_a64 leaves out.
    builder.release = has_flag(args, "--release")
    try lower.declare_globals(&checker, &builder)
    let (bindings, bindings_error) = mem.alloc[lower.Binding](a, sized(16384usize, loaded.total_bytes, 64usize))
    if bindings_error != ok { ret bindings_error }
    try wasm_barrier_oracle(a, &report, &loaded, &checker, &builder, bindings)
    var module_at = 0usize
    while module_at < loaded.count {
        let lower_error = lower.module(&checker, &loaded, module_at, &builder, &signatures, bindings)
        if lower_error != ok {
            try print_lower_diagnostic(&report, &loaded, &checker, &builder, lower_error)
            try finish_report(&report)
            os.exit(1i32)
            ret ok
        }
        module_at += 1usize
    }
    var failure = "the program cannot be written as WebAssembly"
    var flow_stats = ""
    let (stats_switch, stats_error) = os.env(a, "NEPER_WASM_STATS")
    var flow_options = ""
    if stats_error == ok { flow_options = stats_switch }
    // `--source-map` (C211, D5683): OUT.map beside the module, named by its last segment.
    var map_name = ""
    var map_bytes: []u8 = zero
    var map_path = ""
    if has_flag(args, "--source-map") {
        let (full_map_path, map_path_error) = with_suffix(a, args[6usize], ".map")
        if map_path_error != ok { ret map_path_error }
        map_path = full_map_path
        var name_at = map_path.len
        while name_at > 0usize && map_path[name_at - 1usize] != 47u8 && map_path[name_at - 1usize] != 92u8 { name_at = name_at - 1usize }
        map_name = map_path[name_at..map_path.len]
    }
    let (module_bytes, emit_error) = wasm.emit(a, &checker, &loaded, &builder, arena_flag(args), &failure, &flow_stats, flow_options, has_flag(args, "--threads"), map_name, &map_bytes)
    if emit_error != ok {
        if emit_error == mem.Exhausted { ret exhausted_diagnostic(&report) }
        try emit_command_diagnostic(&report, "E-WASM-9999", failure)
        os.exit(1i32)
        ret ok
    }
    try save_bytes(a, args[6usize], module_bytes)
    if map_name.len != 0usize { try save_bytes(a, map_path, map_bytes) }
    if flow_options.len != 0usize {
        let (stats_written, stats_write_error) = os.write(os.stderr(), flow_stats)
        if stats_write_error != ok { ret stats_write_error }
    }
    if running { ret wasm_run(a, &report, args, node, &loaded, &checker) }
    let (written, written_error) = os.write(os.stdout(), "executable written\n")
    ret written_error
}

fn host_target(a: *mem.Arena) -> str {
    ret host_target_for(a, "")
}

// `self_path` is the command line's name for the compiler (`args[0]`), which on macOS tells
// the architecture; without it a Mac is taken for Apple silicon.
fn host_target_for(a: *mem.Arena, self_path: str) -> str {
    if platform.triple().len != 0usize { ret platform.triple() }
    let (cwd, cwd_error) = os.current_dir(a)
    if cwd_error == ok && cwd.len != 0usize && cwd[0usize] == 47u8 {
        // Only macOS has this file; an OS that is neither it nor Windows is taken for Linux.
        let (version, version_size, version_error) = source.load_prefix(a, "/System/Library/CoreServices/SystemVersion.plist", 16usize)
        if version_error == ok && version_size != 0usize { ret macos_target(a, self_path) }
        ret "x64-linux"
    }
    ret "x64-windows"
}

// x64 under Rosetta or on an Intel Mac, else Apple silicon: CPU_TYPE_X86_64 is 0x01000007 at byte
// 4 of a thin Mach-O (magic 0xFEEDFACF); anything unreadable or fat answers aarch64.
fn macos_target(a: *mem.Arena, self_path: str) -> str {
    if self_path.len == 0usize { ret "aarch64-macos" }
    let (header, header_size, header_error) = source.load_prefix(a, self_path, 8usize)
    if header_error != ok || header_size < 8usize { ret "aarch64-macos" }
    if header[0usize] == 207u8 && header[1usize] == 250u8 && header[2usize] == 237u8 && header[3usize] == 254u8 && header[4usize] == 7u8 && header[7usize] == 1u8 { ret "x64-macos" }
    ret "aarch64-macos"
}

fn with_suffix(a: *mem.Arena, path: str, suffix: str) -> (str, err) {
    let (storage, storage_error) = mem.alloc[u8](a, path.len + suffix.len)
    if storage_error != ok { ret ("", storage_error) }
    var at = 0usize
    while at < path.len {
        storage[at] = path[at]
        at += 1usize
    }
    at = 0usize
    while at < suffix.len {
        storage[path.len + at] = suffix[at]
        at += 1usize
    }
    ret (storage[..], ok)
}

// `run` (D231): the executable just written, its stdout and stderr into files beside it,
// read back whole once it has exited.
fn has_dashdash(args: []str) -> bool {
    var at = 7usize
    while at < args.len {
        if same(args[at], "--") { ret true }
        at += 1usize
    }
    ret false
}

// The program's arguments: everything after a `--` (D267), none without one.
fn program_arguments(args: []str) -> []str {
    var at = 7usize
    while at < args.len {
        if same(args[at], "--") { ret args[at + 1usize..args.len] }
        at += 1usize
    }
    ret args[0usize..0usize]
}

// The child's peak working set comes from the same wait as its exit code (D311), and
// goes straight to the build record: `--stats` is its one reader, and `fn main` has no
// local to spare for it.
fn run_program(a: *mem.Arena, report: *Sink, path: str, arguments: []str, command_args: []str, files: str) -> (i32, str, str, err) {
    let (stdout_path, stdout_path_error) = with_suffix(a, files, ".stdout")
    if stdout_path_error != ok { ret (0i32, "", "", stdout_path_error) }
    let (stderr_path, stderr_path_error) = with_suffix(a, files, ".stderr")
    if stderr_path_error != ok { ret (0i32, "", "", stderr_path_error) }
    // A bare name is the file beside the current directory, not a search of PATH.
    var launched = path
    var bare = true
    var scan = 0usize
    while scan < path.len {
        if path[scan] == 47u8 || path[scan] == 92u8 { bare = false }
        scan += 1usize
    }
    if bare {
        let (prefixed, prefix_error) = with_suffix(a, "./", path)
        if prefix_error != ok { ret (0i32, "", "", prefix_error) }
        launched = prefixed
    }
    let (argv, argv_error) = mem.alloc[str](a, arguments.len + 4usize)
    if argv_error != ok { ret (0i32, "", "", argv_error) }
    var argc = 1usize
    // CreateProcess reads a relative path with `/` as no path at all (D267): spell it
    // the host's way when launching on Windows.
    if same(host_target(a), "x64-windows") {
        let (spelled, spelled_error) = mem.alloc[u8](a, launched.len)
        if spelled_error != ok { ret (0i32, "", "", spelled_error) }
        var fix = 0usize
        while fix < launched.len {
            spelled[fix] = launched[fix]
            if spelled[fix] == 47u8 { spelled[fix] = 92u8 }
            fix += 1usize
        }
        launched = spelled[0usize..launched.len]
    }
    argv[0usize] = launched
    var argument = 0usize
    while argument < arguments.len {
        argv[argc] = arguments[argument]
        argc += 1usize
        argument += 1usize
    }
    var inventory_setting = ""
    let inventory = string_flag(command_args, "--gpu-inventory")
    if inventory.len > 0usize {
        let (spelled_setting, inventory_error) = with_suffix(a, "NEPER_GPU_INVENTORY=", inventory)
        if inventory_error != ok { ret (0i32, "", "", inventory_error) }
        inventory_setting = spelled_setting
    }
    // The files are opened last (D345): every exit before this one has nothing to close.
    let flags = os.OpenFlags { read: false, write: true, create: true, truncate: true, append: false }
    let (stdout_file, stdout_open_error) = os.open(a, stdout_path, flags)
    if stdout_open_error != ok { ret (0i32, "", "", stdout_open_error) }
    let (stderr_file, stderr_open_error) = os.open(a, stderr_path, flags)
    if stderr_open_error != ok {
        let stdout_abandoned = os.close(stdout_file)
        ret (0i32, "", "", stderr_open_error)
    }
    let (width, configured) = decimal_flag(command_args, "--subgroup-width")
    var environment: [2]str = zero
    var setting = "NEPER_SUBGROUP_WIDTH=32"
    if configured {
        if width == 8usize { setting = "NEPER_SUBGROUP_WIDTH=8" }
        if width == 16usize { setting = "NEPER_SUBGROUP_WIDTH=16" }
        if width == 64usize { setting = "NEPER_SUBGROUP_WIDTH=64" }
    }
    environment[0usize] = setting
    // `--gpu-inventory FILE` (C093): e.gpu's mock device inventory, read from the variable.
    var environment_count = 1usize
    if inventory_setting.len > 0usize {
        environment[1usize] = inventory_setting
        environment_count = 2usize
    }
    var options: os.SpawnOptions = zero
    options.argv = argv[..argc]
    options.env = environment[0usize..environment_count]
    options.inherit_env = true
    options.stdio.stdout = stdout_file
    options.stdio.stderr = stderr_file
    let (child, spawn_error) = os.spawn_with_options(a, options)
    let stdout_close_error = os.close(options.stdio.stdout)
    let stderr_close_error = os.close(options.stdio.stderr)
    if spawn_error != ok { ret (0i32, "", "", spawn_error) }
    // The child is waited for whatever the closes said (D345): a spawned process is
    // owned until it is.
    let (usage, wait_error) = os.wait_usage(child)
    if stdout_close_error != ok { ret (0i32, "", "", stdout_close_error) }
    if stderr_close_error != ok { ret (0i32, "", "", stderr_close_error) }
    if wait_error != ok { ret (0i32, "", "", wait_error) }
    // Bounded (D370, H18): the record carries a prefix of each stream, the result
    // record the whole counts, and the files beside the executable the rest.
    let (stdout_captured, stdout_total, stdout_load_error) = source.load_prefix(a, stdout_path, report.build.capture_limit)
    if stdout_load_error != ok { ret (0i32, "", "", stdout_load_error) }
    let (stderr_captured, stderr_total, stderr_load_error) = source.load_prefix(a, stderr_path, report.build.capture_limit)
    if stderr_load_error != ok { ret (0i32, "", "", stderr_load_error) }
    report.build.stdout_bytes = stdout_total
    report.build.stderr_bytes = stderr_total
    report.build.run_peak = usage.peak_memory
    ret (usage.exit_code, stdout_captured, stderr_captured, ok)
}

// `index-file PATH ROOT ARCH OS --json` (D232): the operand module's symbol records.
// Its own function because the bootstrap caps a function's locals (main is at the cap).
// (D1525, H18) `run --json --chunked`: the child's captured output as `output`
// records, one stream's after the other, each chunk at most OUTPUT_CHUNK bytes:
// `stream`, a contiguous one-based `sequence` per stream, the `offset` of its first
// byte, its byte count, and `data` -- the text as a JSON string when the chunk is
// UTF-8, else its base64 (`encoding` says which; a character split by the chunk
// size ends the chunk before it). A final record per stream carries `end`, the
// stream's `total_bytes`, whether the capture was `truncated`, and the `file`
// beside the executable that holds the whole stream.
const OUTPUT_CHUNK: usize = 4096usize

// Both streams' chunks, when `--chunked` asks, the `run` record then carrying none.
fn chunk_output(a: *mem.Arena, report: *Sink, args: []str, stdout_captured: str, stderr_captured: str) -> err {
    if !has_flag(args, "--chunked") { ret ok }
    let (stdout_path, stdout_path_error) = with_suffix(a, args[6usize], ".stdout")
    if stdout_path_error != ok { ret stdout_path_error }
    let (stderr_path, stderr_path_error) = with_suffix(a, args[6usize], ".stderr")
    if stderr_path_error != ok { ret stderr_path_error }
    try emit_output_chunks(report, "stdout", stdout_captured, report.build.stdout_bytes, stdout_path)
    ret emit_output_chunks(report, "stderr", stderr_captured, report.build.stderr_bytes, stderr_path)
}

fn unless_chunked(args: []str, captured: str) -> str {
    if has_flag(args, "--chunked") { ret "" }
    ret captured
}

fn emit_output_chunks(report: *Sink, stream: str, captured: str, total: usize, file: str) -> err {
    var sequence = 1usize
    var offset = 0usize
    while offset < captured.len {
        var end = offset + OUTPUT_CHUNK
        if end > captured.len { end = captured.len }
        // A character the chunk size split goes whole into the next chunk.
        let (text, text_end) = utf8_prefix(captured[offset..end], end == captured.len)
        var chunk_end = offset + text_end
        if !text || text_end == 0usize { chunk_end = end }
        try write_all(report, "{\"record\":\"output\",\"stream\":\"")
        try write_all(report, stream)
        try write_all(report, "\",\"sequence\":")
        try write_usize(report, sequence)
        try write_all(report, ",\"offset\":")
        try write_usize(report, offset)
        try write_all(report, ",\"bytes\":")
        try write_usize(report, chunk_end - offset)
        if text && text_end != 0usize {
            try write_all(report, ",\"encoding\":\"utf-8\",\"data\":")
            try write_json_string(report, captured[offset..chunk_end])
        } else {
            try write_all(report, ",\"encoding\":\"base64\",\"data\":\"")
            try write_base64(report, captured[offset..chunk_end])
            try write_all(report, "\"")
        }
        try write_all(report, "}\n")
        sequence += 1usize
        offset = chunk_end
    }
    try write_all(report, "{\"record\":\"output\",\"stream\":\"")
    try write_all(report, stream)
    try write_all(report, "\",\"sequence\":")
    try write_usize(report, sequence)
    try write_all(report, ",\"offset\":")
    try write_usize(report, offset)
    try write_all(report, ",\"bytes\":0,\"encoding\":\"utf-8\",\"data\":\"\",\"end\":true,\"total_bytes\":")
    try write_usize(report, total)
    if total > captured.len { try write_all(report, ",\"truncated\":true,\"file\":") } else { try write_all(report, ",\"truncated\":false,\"file\":") }
    try write_json_string(report, file)
    ret write_all(report, "}\n")
}

// Whether `bytes` is UTF-8 up to where it ends, and where the valid text ends: at the
// end, or -- when `last` is false -- before a sequence cut short at the end, which
// the next chunk takes. A NUL or an invalid sequence makes it not text.
fn utf8_prefix(bytes: []const u8, last: bool) -> (bool, usize) {
    var at = 0usize
    while at < bytes.len {
        let lead = usize(bytes[at])
        var width = 0usize
        if lead == 0usize { ret (false, 0usize) }
        if lead < 128usize { width = 1usize }
        if lead >= 194usize && lead < 224usize { width = 2usize }
        if lead >= 224usize && lead < 240usize { width = 3usize }
        if lead >= 240usize && lead < 245usize { width = 4usize }
        if width == 0usize { ret (false, 0usize) }
        if at + width > bytes.len {
            if last { ret (false, 0usize) }
            ret (true, at)
        }
        var follow = 1usize
        while follow < width {
            let next = usize(bytes[at + follow])
            if next < 128usize || next >= 192usize { ret (false, 0usize) }
            follow += 1usize
        }
        at += width
    }
    ret (true, at)
}

fn write_base64(report: *Sink, bytes: []const u8) -> err {
    let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    var quad: [4]u8 = zero
    var at = 0usize
    while at < bytes.len {
        var word = usize(bytes[at]) * 65536usize
        if at + 1usize < bytes.len { word += usize(bytes[at + 1usize]) * 256usize }
        if at + 2usize < bytes.len { word += usize(bytes[at + 2usize]) }
        quad[0usize] = alphabet[(word / 262144usize) % 64usize]
        quad[1usize] = alphabet[(word / 4096usize) % 64usize]
        quad[2usize] = 61u8
        quad[3usize] = 61u8
        if at + 1usize < bytes.len { quad[2usize] = alphabet[(word / 64usize) % 64usize] }
        if at + 2usize < bytes.len { quad[3usize] = alphabet[word % 64usize] }
        try write_all(report, quad[..])
        at += 3usize
    }
    ret ok
}

// Append a string to a byte buffer at `at`, returning the new length.
fn nptest_append(dst: []u8, at: usize, src: str) -> usize {
    var i = 0usize
    while i < src.len {
        dst[at + i] = src[i]
        i += 1usize
    }
    ret at + src.len
}

// Append the decimal spelling of a small value.
fn nptest_append_decimal(dst: []u8, at: usize, value: usize) -> usize {
    if value >= 10usize {
        let next = nptest_append_decimal(dst, at, value / 10usize)
        dst[next] = u8(48usize + value % 10usize)
        ret next + 1usize
    }
    dst[at] = u8(48usize + value)
    ret at + 1usize
}

// The @test functions of the operand, in source order: an `@test` attribute followed by an
// `fn` at the top level (D240). Names into `names`, one-based lines into `lines`.
// Spec section 13's one test signature: `fn NAME(NAME: *mem.Arena) -> err {`, the arena's
// module under any alias or none. Anything else on a `@test` function is E-TEST-9999.
fn nptest_signature_ok(tokens: []const lex.Token, text: str, first: usize, count: usize) -> bool {
    if first + 10usize >= count { ret false }
    if tokens[first + 2usize].kind != .PunctLParen { ret false }
    if tokens[first + 3usize].kind != .Identifier { ret false }
    if tokens[first + 4usize].kind != .PunctColon { ret false }
    if tokens[first + 5usize].kind != .PunctStar { ret false }
    var at = first + 6usize
    if tokens[at].kind != .Identifier { ret false }
    if tokens[at + 1usize].kind == .PunctDot {
        at += 2usize
        if at + 4usize >= count { ret false }
        if tokens[at].kind != .Identifier { ret false }
    }
    if !same(lex.token_text(text, tokens[at]), "Arena") { ret false }
    if tokens[at + 1usize].kind != .PunctRParen { ret false }
    if tokens[at + 2usize].kind != .PunctArrow { ret false }
    if tokens[at + 3usize].kind != .Identifier { ret false }
    if !same(lex.token_text(text, tokens[at + 3usize]), "err") { ret false }
    ret tokens[at + 4usize].kind == .PunctLBrace
}

// `bad` names the first `@test` that is not a test -- not a function, or a function with
// another signature -- and `bad_kind` says which (1, 2); 0 when every one is a test (D256).
// `main_name` is the name token of a top-level `fn main` when the operand has one, so the
// runner can rename it out of the way of its own (D281).
fn discover_tests(a: *mem.Arena, text: str, names: []str, lines: []usize, bad: *lex.Token, bad_kind: *usize, main_name: *lex.Token, has_main: *bool) -> (usize, err) {
    var no_lines: [1]usize = zero
    let (tokens, token_count, invalid, scan_error) = tool.scan_all(a, text)
    if scan_error != ok { ret (0usize, scan_error) }
    // The graph's tree-pool bounds (graph.ensure_tree_pool): a node per four bytes and a child
    // per two, measured, doubled. A node per byte was twenty bytes of tree per source byte.
    let (nodes, nodes_error) = mem.alloc[syntax.Node](a, text.len / 2usize + 4096usize)
    if nodes_error != ok { ret (0usize, nodes_error) }
    let (children, children_error) = mem.alloc[u32](a, text.len + 8192usize)
    if children_error != ok { ret (0usize, children_error) }
    var tree: parse.Tree = zero
    let init_error = parse.init_tree(&tree, nodes, children)
    if init_error != ok { ret (0usize, init_error) }
    let parse_error = parse.parse(&tree, text)
    if parse_error != ok { ret (0usize, parse_error) }
    var count = 0usize
    var pending = false
    var node_index = 1usize
    while node_index < tree.count {
        let node = tree.nodes[node_index]
        if node.top_level {
            if node.kind == .Attribute {
                let name_token = tokens[usize(node.token_start) + 1usize]
                pending = same(lex.token_text(text, name_token), "test")
            } else {
                if node.kind == .FnDecl && usize(node.token_start) + 1usize < token_count && same(lex.token_text(text, tokens[usize(node.token_start) + 1usize]), "main") {
                    *main_name = tokens[usize(node.token_start) + 1usize]
                    *has_main = true
                }
                if node.kind == .FnDecl && pending {
                    if count == names.len { ret (0usize, parse.InvalidSyntax) }
                    let fn_name = tokens[usize(node.token_start) + 1usize]
                    if *bad_kind == 0usize && !nptest_signature_ok(tokens[0usize..token_count], text, usize(node.token_start), token_count) {
                        *bad = fn_name
                        *bad_kind = 2usize
                    }
                    names[count] = lex.token_text(text, fn_name)
                    lines[count] = lex.line_of(text, no_lines[0usize..0usize], usize(tokens[usize(node.token_start)].start))
                    count += 1usize
                    pending = false
                } else {
                    if pending && *bad_kind == 0usize {
                        *bad = tokens[usize(node.token_start)]
                        *bad_kind = 1usize
                    }
                    pending = false
                }
            }
        }
        node_index += 1usize
    }
    ret (count, ok)
}

// The runner source: the operand verbatim, a string-equality helper, and a `main` that
// dispatches to the @test named by its index in argv, returning that test's `err` -- so the
// runtime prints `error: ...` and exits 1 for a failure, and a trap aborts for a crash.
// Every `main` of the operand the runner renames (D281, D1716): the declaration and each
// use, so a test that calls the operand's `main` calls it and not the runner's. A
// `.main` member and a `main:` label are not the function. The tokens, in order.
fn main_sites(a: *mem.Arena, text: str) -> ([]lex.Token, err) {
    var none: []lex.Token = zero
    let (tokens, token_count, invalid, scan_error) = tool.scan_all(a, text)
    if scan_error != ok { ret (none, scan_error) }
    let (sites, sites_error) = mem.alloc[lex.Token](a, token_count + 1usize)
    if sites_error != ok { ret (none, sites_error) }
    var count = 0usize
    var at = 0usize
    while at < token_count {
        let token = tokens[at]
        if token.kind == .Identifier && same(lex.token_text(text, token), "main") && (at == 0usize || tokens[at - 1usize].kind != .PunctDot) && (at + 1usize >= token_count || tokens[at + 1usize].kind != .PunctColon) {
            sites[count] = token
            count += 1usize
        }
        at += 1usize
    }
    ret (sites[0usize..count], ok)
}

fn generate_runner(a: *mem.Arena, text: str, names: []const str, count: usize, timeout_ns: usize, sites: []const lex.Token) -> ([]u8, err) {
    var size = text.len + 8192usize + sites.len * 16usize
    var at = 0usize
    while at < count {
        size += names[at].len + 128usize
        at += 1usize
    }
    let (buffer, buffer_error) = mem.alloc[u8](a, size)
    if buffer_error != ok { ret (buffer, buffer_error) }
    // `use` leads the file, so the watchdog's imports go before the operand; unique aliases
    // never collide with what the operand already imports.
    var written = nptest_append(buffer, 0usize, "use e.os as nptest_os\nuse e.atomic as nptest_atomic\n")
    // Every `main` of the operand is renamed so the runner's is the program root (D281,
    // D1716); the source map carries a seam at each.
    var copied = 0usize
    var site_at = 0usize
    while site_at < sites.len {
        written = nptest_append(buffer, written, text[copied..usize(sites[site_at].start)])
        written = nptest_append(buffer, written, "nptest_operand_main")
        copied = usize(sites[site_at].end)
        site_at += 1usize
    }
    written = nptest_append(buffer, written, text[copied..text.len])
    // A watchdog thread waits on a futex that main sets when the test returns; if the wait
    // times out first the test is still running, so the process exits 124 (D246).
    written = nptest_append(buffer, written, "\ntype NptestGuard = struct { done: Atomic[u32] }\nfn nptest_watchdog(guard: *NptestGuard) {\n    while nptest_atomic.load(&guard.done, .Acquire) == 0u32 {\n        let nptest_wait = nptest_os.wait_u32(&guard.done, 0u32, ")
    written = nptest_append_decimal(buffer, written, timeout_ns)
    written = nptest_append(buffer, written, "i64)\n        if nptest_wait == nptest_os.Timeout { nptest_os.exit(124i32) }\n    }\n}\n")
    written = nptest_append(buffer, written, "\nfn nptest_eq(x: str, y: str) -> bool {\n    if x.len != y.len { ret false }\n    var i = 0usize\n    while i < x.len {\n        if x[i] != y[i] { ret false }\n        i += 1usize\n    }\n    ret true\n}\nfn nptest_dispatch(a: *mem.Arena, which: str) -> err {\n")
    at = 0usize
    while at < count {
        written = nptest_append(buffer, written, "    if nptest_eq(which, \"")
        written = nptest_append_decimal(buffer, written, at)
        written = nptest_append(buffer, written, "\") { ret ")
        written = nptest_append(buffer, written, names[at])
        written = nptest_append(buffer, written, "(a) }\n")
        at += 1usize
    }
    // The dispatch chain lives in its own function and main has a single `ret`: an early
    // return plus the chain plus the watchdog put main past what lowering would take (D246).
    written = nptest_append(buffer, written, "    ret ok\n}\nfn main(a: *mem.Arena, args: []str) -> err {\n    var nptest_result = ok\n    if args.len >= 2usize {\n        var nptest_guard: NptestGuard = zero\n        let (nptest_watch, nptest_watch_error) = nptest_os.thread_create[NptestGuard](nptest_watchdog, &nptest_guard, 1048576usize)\n        nptest_result = nptest_dispatch(a, args[1usize])\n        nptest_report_message(nptest_result)\n        nptest_atomic.store(&nptest_guard.done, 1u32, .Release)\n        nptest_os.wake_one_u32(&nptest_guard.done)\n        if nptest_watch_error == ok {\n            let nptest_joined = nptest_os.thread_join(nptest_watch)\n        }\n    }\n    ret nptest_result\n}\n")
    // A failed assertion's message (T005): `e.test` keeps it in its record, and the root
    // hands it to `neper test` on stderr between two 0x1E bytes, which the parent lifts
    // out into the record's `message`. A caught assertion must not annotate a later
    // unrelated error, so only `test.Failed` emits the record. The `use` is last so the
    // operand stays two lines down.
    written = nptest_append(buffer, written, "fn nptest_report_message(result: err) {\n    if result != nptest_test.Failed || nptest_test.current.message.len == 0usize { ret }\n    let (nptest_head, nptest_head_error) = nptest_os.write(nptest_os.stderr(), \"\\x1enptest-message:\")\n    let (nptest_body, nptest_body_error) = nptest_os.write(nptest_os.stderr(), nptest_test.current.message)\n    let (nptest_tail, nptest_tail_error) = nptest_os.write(nptest_os.stderr(), \"\\x1e\\n\")\n}\nuse e.test as nptest_test\n")
    ret (buffer[0usize..written], ok)
}

// Spawn a command, its stdout and stderr captured to files beside `base`, and read them back.
fn nptest_spawn(a: *mem.Arena, argv: []str, base: str) -> (i32, str, str, err) {
    let (out_path, out_path_error) = with_suffix(a, base, ".out")
    if out_path_error != ok { ret (0i32, "", "", out_path_error) }
    let (err_path, err_path_error) = with_suffix(a, base, ".err")
    if err_path_error != ok { ret (0i32, "", "", err_path_error) }
    let flags = os.OpenFlags { read: false, write: true, create: true, truncate: true, append: false }
    let (out_file, out_open_error) = os.open(a, out_path, flags)
    if out_open_error != ok { ret (0i32, "", "", out_open_error) }
    let (err_file, err_open_error) = os.open(a, err_path, flags)
    if err_open_error != ok {
        let out_abandoned = os.close(out_file)
        ret (0i32, "", "", err_open_error)
    }
    var spawn_options: os.SpawnOptions = zero
    spawn_options.argv = argv
    spawn_options.inherit_env = true
    spawn_options.stdio.stdout = out_file
    spawn_options.stdio.stderr = err_file
    let (child, spawn_error) = os.spawn_with_options(a, spawn_options)
    let out_stream = spawn_options.stdio.stdout
    let err_stream = spawn_options.stdio.stderr
    let out_close = os.close(out_stream)
    let err_close = os.close(err_stream)
    if spawn_error != ok { ret (0i32, "", "", spawn_error) }
    let (usage, wait_error) = os.wait_usage(child)
    let status = usage.exit_code
    if out_close != ok { ret (0i32, "", "", out_close) }
    if err_close != ok { ret (0i32, "", "", err_close) }
    if wait_error != ok { ret (0i32, "", "", wait_error) }
    let (out_text, out_load) = source.load(a, out_path)
    if out_load != ok { ret (0i32, "", "", out_load) }
    let (err_text, err_load) = source.load(a, err_path)
    if err_load != ok { ret (0i32, "", "", err_load) }
    ret (status, out_text, err_text, ok)
}

// Run one test by index; the runner was written executable by its build (D291).
fn nptest_run(a: *mem.Arena, exe: str, index: str, base: str) -> (i32, str, str, err) {
    var argv: [2]str = zero
    argv[0usize] = exe
    argv[1usize] = index
    let (status, out_text, err_text, spawn_error) = nptest_spawn(a, argv[..], base)
    ret (status, out_text, err_text, spawn_error)
}

fn nptest_parse_usize(text: str) -> usize {
    var value = 0usize
    var at = 0usize
    while at < text.len {
        let digit = text[at]
        if digit < 48u8 || digit > 57u8 { ret value }
        value = value * 10usize + usize(digit - 48u8)
        at += 1usize
    }
    ret value
}

fn nptest_now() -> usize {
    let (ticks, clock_error) = os.clock(.Monotonic)
    if clock_error != ok { ret 0usize }
    if ticks < 0i64 { ret 0usize }
    ret usize(ticks)
}

// `--time` (D303): one line per phase on stderr, milliseconds since the previous one.
// The state rides on the report sink like `--json` does: `main` is at the bootstrap's
// local limit and takes no new locals.
// `--time` also prints what the program filled (D306): the source, and every pool's
// high-water mark, which is what the pools are sized from.
fn report_count(name: str, value: usize) -> err {
    var line_storage: [96]u8 = zero
    var line = capture_sink(line_storage[..])
    try write_all(&line, "count ")
    try write_all(&line, name)
    try write_all(&line, ": ")
    try write_usize(&line, value)
    try write_all(&line, "\n")
    ret stderr_text(line_storage[..line.count])
}

fn report_counts(loaded: *graph.Graph, resolver: *resolve.Resolver, checker: *check.Checker, builder: *nir.Builder) -> err {
    var bytes = 0usize
    var largest = 0usize
    var at = 0usize
    while at < loaded.count {
        bytes += loaded.modules[at].text.len
        if loaded.modules[at].text.len > largest { largest = loaded.modules[at].text.len }
        at += 1usize
    }
    try report_count("modules", loaded.count)
    try report_count("imports", loaded.import_count)
    try report_count("source bytes", bytes)
    try report_count("largest module bytes", largest)
    try report_count("symbols", resolver.count)
    try report_count("checker tokens (last module)", checker.token_count)
    try report_count("locals (last function)", checker.local_count)
    try report_count("types", checker.type_count)
    try report_count("functions", checker.function_count)
    try report_count("parameters", checker.parameter_count)
    try report_count("return types", checker.return_type_count)
    try report_count("aggregates", checker.aggregate_count)
    try report_count("aggregate fields", checker.aggregate_field_count)
    try report_count("aliases", checker.alias_count)
    try report_count("constants", checker.constant_count)
    try report_count("constant exprs", checker.constant_expr_count)
    try report_count("globals", checker.global_count)
    try report_count("generic arguments", checker.generic_argument_count)
    try report_count("nir functions", builder.function_count)
    try report_count("nir blocks", builder.block_count + builder.block_total)
    try report_count("nir instructions", builder.instruction_count + builder.instruction_total)
    try report_count("nir operands", builder.operand_count + builder.operand_total)
    try report_count("nir function refs", builder.function_ref_count)
    try report_count("nir strings", builder.string_count)
    ret ok
}

// A pool sized from the program (D306): `base` for a small program plus one entry per
// `per` bytes of source. Every pool after loading is sized this way, so what a program
// commits is proportional to the program on both hosts -- on Windows the arena commits
// what is allocated, not what is touched, so a pool sized for millions of lines would
// have cost every build those pages.
fn sized(base: usize, bytes: usize, per: usize) -> usize {
    ret base + bytes / per
}

fn report_ms(ns: usize) -> err {
    var line_storage: [64]u8 = zero
    var line = capture_sink(line_storage[..])
    try write_usize(&line, ns / 1000000usize)
    try write_all(&line, " ms\n")
    ret stderr_text(line_storage[..line.count])
}

fn report_phase(report: *Sink, name: str) -> err {
    // A checkpoint (D399, H16): a build past its deadline stops here, between phases,
    // before the image and the manifest are written.
    if report.deadline_set && nptest_now() - report.build.started >= report.deadline_ns { ret cancel_build(report, name) }
    if !report.timing && !report.build.on { ret ok }
    let now = nptest_now()
    let started = report.phase_started
    stats.record_phase(&report.build, name, (now - started) / 1000000usize)
    if !report.timing {
        report.phase_started = now
        ret ok
    }
    report.phase_started = now
    // Under `--json --time` (D454, D561, H18) the phase is a `progress` record of
    // the stream. Its one-based sequence orders the live progress subsequence; the
    // canonical result remains the final record. Otherwise this is a text line on
    // stderr.
    if report.json {
        report.progress_sequence += 1usize
        try write_all(report, "{\"record\":\"progress\",\"phase\":")
        try write_json_string(report, name)
        try write_all(report, ",\"sequence\":")
        try write_usize(report, report.progress_sequence)
        try write_all(report, ",\"ms\":")
        try write_usize(report, (now - started) / 1000000usize)
        try write_all(report, ",\"arena_mb\":")
        try write_usize(report, report.arena_used / 1048576usize)
        try write_all(report, ",\"elapsed_ms\":")
        try write_usize(report, (now - report.build.started) / 1000000usize)
        ret write_all(report, "}\n")
    }
    var line_storage: [128]u8 = zero
    var line = capture_sink(line_storage[..])
    try write_all(&line, "time ")
    try write_all(&line, name)
    try write_all(&line, ": ")
    try write_usize(&line, (now - started) / 1000000usize)
    try write_all(&line, " ms, arena ")
    try write_usize(&line, report.arena_used / 1048576usize)
    try write_all(&line, " MB\n")
    ret stderr_text(line_storage[..line.count])
}

// A worker's deadline (D422): what it stops with between two modules once the
// build's deadline has passed; the crew turns it into the build's cancellation.
error Cancelled

// Whether the build's deadline has passed, by a worker's copy of the report (D422).
fn past_deadline(report: *Sink) -> bool {
    ret report.deadline_set && nptest_now() - report.build.started >= report.deadline_ns
}

// The deadline passed (D399): one diagnostic naming the deadline and the phase that
// finished last, a result of exit code 3 under `--json`, and the process ends. What
// the phases built stays in the arena the exit reclaims; no image and no manifest
// reached the disk, since both come after the last checkpoint. An artifact a hot
// build's worker had already published is complete and valid on its own (D343) and
// stays; the manifest that would have made the set a snapshot is not written.
// `--instances N` (D426, H06): a budget over the specializations a build makes -- the
// instances of generic functions the bodies asked for, each worker's counted, since a
// module's instances stay with the checker that made them. Past it, the build is
// refused with the count and the budget in the message, no image written.
fn check_instance_budget(report: *Sink, args: []str, checker: *check.Checker, crew: *Crew, with_crew: bool) -> err {
    let (budget, given) = decimal_flag(args, "--instances")
    if !given { ret ok }
    // A worker's own rows are its instances, past the other workers' windows (D1671).
    var instances = checker.function_count - check.own_rows(checker)
    if with_crew {
        instances = 0usize
        var worker_at = 0usize
        while worker_at < crew.count {
            instances += crew.workers[worker_at].checker.function_count - check.own_rows(&crew.workers[worker_at].checker)
            worker_at += 1usize
        }
    }
    if instances <= budget { ret ok }
    var message_storage: [256]u8 = zero
    var message = capture_sink(message_storage[..])
    try write_all(&message, "the program makes ")
    try write_usize(&message, instances)
    try write_all(&message, " instances of generic functions, past the budget of ")
    try write_usize(&message, budget)
    try write_all(&message, " (--instances); no image was written")
    try emit_command_diagnostic(report, "E-COMPTIME-0001", message_storage[..message.count])
    try finish_report(report)
    os.exit(1i32)
    ret ok
}

// `--comptime-steps N` (D474, H24): a budget over the interpreter's steps in the
// whole build -- the main checker's, which settled the constants, and each worker's,
// which settled the conditions in its bodies -- refused as E-COMPTIME-0002 with the
// count. A work budget, like `--instances`: the same on every machine.
fn check_comptime_budget(report: *Sink, args: []str, checker: *check.Checker, crew: *Crew, with_crew: bool) -> err {
    let (budget, given) = decimal_flag(args, "--comptime-steps")
    if !given { ret ok }
    var steps = checker.interp_total
    if with_crew {
        var worker_at = 0usize
        while worker_at < crew.count {
            steps += crew.workers[worker_at].checker.interp_total
            worker_at += 1usize
        }
    }
    if steps <= budget { ret ok }
    var message_storage: [256]u8 = zero
    var message = capture_sink(message_storage[..])
    try write_all(&message, "the program's compile-time evaluation took ")
    try write_usize(&message, steps)
    try write_all(&message, " steps, past the budget of ")
    try write_usize(&message, budget)
    try write_all(&message, " (--comptime-steps); no image was written")
    try emit_command_diagnostic(report, "E-COMPTIME-0002", message_storage[..message.count])
    try finish_report(report)
    os.exit(1i32)
    ret ok
}

// `--fault-cancel N` onto the checker (D540), its own function since the
// dispatcher's locals are at the bootstrap's cap.
fn note_fault_cancel(args: []str, checker: *check.Checker) {
    let (fault_cancel_ticks, fault_cancel_on) = decimal_flag(args, "--fault-cancel")
    if fault_cancel_on { checker.fault_cancel_ticks = fault_cancel_ticks }
}

// (D1668) `--fault-dry N` onto the graph, for the same reason.
fn note_fault_dry(args: []str, loaded: *graph.Graph) {
    let (fault_dry, fault_dry_on) = decimal_flag(args, "--fault-dry")
    if fault_dry_on { loaded.fault_dry = fault_dry }
}

fn cancel_build(report: *Sink, phase: str) -> err {
    var message_storage: [256]u8 = zero
    var message = capture_sink(message_storage[..])
    try write_all(&message, "the deadline of ")
    try write_usize(&message, report.deadline_ns / 1000000usize)
    try write_all(&message, " ms passed after ")
    try write_all(&message, phase)
    if phase.len > 17usize && same(phase[phase.len - 17usize..phase.len], "inside a function") {
        try write_all(&message, ": the build was cancelled there, a few thousand statements on; no image and no manifest were written")
    } else {
        try write_all(&message, ": the build was cancelled between phases; no image and no manifest were written")
    }
    if report.json {
        try write_all(report, "{\"record\":\"diagnostic\",\"severity\":\"error\",\"code\":\"E-CLI-0001\",\"message\":\"")
        try write_all(report, message_storage[..message.count])
        try write_all(report, "\",\"span\":null,\"parent\":null,\"related\":[],\"fixes\":[]}\n")
        try write_all(report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":3,\"data\":{\"diagnostics\":1,\"cancelled_after\":\"")
        try write_all(report, phase)
        try write_all(report, "\"}}\n")
    } else {
        try stderr_text("error[E-CLI-0001]: ")
        try stderr_text(message_storage[..message.count])
        try stderr_text("\n")
    }
    os.exit(3i32)
    ret ok
}

// Section 2's module name of a path under a source root: the separators become dots and
// the `.e` comes off -- `nested/deep.e` is `nested.deep`.
fn nptest_module_name(a: *mem.Arena, rel: str) -> (str, err) {
    let stem_end = nptest_stem_end(rel)
    let (buffer, buffer_error) = mem.alloc[u8](a, stem_end)
    if buffer_error != ok { ret ("", buffer_error) }
    var at = 0usize
    while at < stem_end {
        buffer[at] = rel[at]
        if buffer[at] == 47u8 || buffer[at] == 92u8 { buffer[at] = 46u8 }
        at += 1usize
    }
    ret (buffer[0usize..stem_end], ok)
}

fn nptest_stem_end(path: str) -> usize {
    if path.len >= 2usize && path[path.len - 2usize] == 46u8 && path[path.len - 1usize] == 101u8 { ret path.len - 2usize }
    ret path.len
}

// The decimal after `key` in a JSON line, or 0 when the key is absent.
fn json_usize_after(line: str, key: str) -> usize {
    var at = 0usize
    while at + key.len <= line.len {
        if same(line[at..at + key.len], key) { ret nptest_parse_usize(line[at + key.len..line.len]) }
        at += 1usize
    }
    ret 0usize
}

// `test-project` (D263): `test-file --json --path REL` on every module under DIR/src in
// byte order, each in its own process, the children's streams merged -- the header once,
// every `test` record and every diagnostic, one `test_summary` adding the children's up,
// one result. A module with no tests contributes nothing but its count.
fn test_project_command(a: *mem.Arena, args: []str, compact: bool, retries: usize) -> err {
    var report = stderr_sink()
    report.json = true
    report.file = os.stdout()
    try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"test\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    let (paths, paths_error) = mem.alloc[str](a, 1024usize)
    if paths_error != ok { ret paths_error }
    let (rels, rels_error) = mem.alloc[str](a, 1024usize)
    if rels_error != ok { ret rels_error }
    let (source_dir, source_dir_error) = nptest_join(a, args[2usize], "src")
    if source_dir_error != ok { ret source_dir_error }
    var count = 0usize
    let walk_error = walk_sources(a, source_dir, "", paths, rels, &count)
    drop_other_variants(paths, rels, &count, args[4usize], args[5usize])
    if walk_error != ok {
        try emit_command_diagnostic(&report, "E-CLI-9999", "the project has no readable src directory")
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"tests\":0,\"modules\":0}}\n")
        os.exit(2i32)
        ret ok
    }
    let (child_base, child_base_error) = nptest_join(a, args[6usize], "nptest-project-child")
    if child_base_error != ok { ret child_base_error }
    var passed = 0usize
    var failed = 0usize
    var crashed = 0usize
    var timed_out = 0usize
    var total = 0usize
    var duration = 0usize
    var refused = false
    var at = 0usize
    while at < count {
        var argv: [13]str = zero
        argv[0usize] = args[0usize]
        argv[1usize] = "test-file"
        argv[2usize] = paths[at]
        argv[3usize] = args[3usize]
        argv[4usize] = args[4usize]
        argv[5usize] = args[5usize]
        argv[6usize] = args[6usize]
        var argc = 7usize
        if args.len == 9usize {
            argv[argc] = args[7usize]
            argc += 1usize
        }
        argv[argc] = "--json"
        argv[argc + 1usize] = "--project-path"
        // Under the project's `src`, spelled from the project root (T003).
        let (under_src, under_src_error) = nptest_join(a, "src", rels[at])
        if under_src_error != ok { ret under_src_error }
        argv[argc + 2usize] = under_src
        argc += 3usize
        if retries > 0usize {
            argv[argc] = "--retries"
            var retries_digits: [8]u8 = zero
            let retries_len = nptest_append_decimal(retries_digits[..], 0usize, retries)
            let (retries_text, retries_error) = mem.alloc[u8](a, retries_len + 1usize)
            if retries_error != ok { ret retries_error }
            os.copy_bytes(retries_text[0usize..retries_len], retries_digits[0usize..retries_len])
            argv[argc + 1usize] = retries_text[0usize..retries_len]
            argc += 2usize
        }
        let (status, child_out, child_err, spawn_error) = nptest_spawn(a, argv[0usize..argc], child_base)
        if spawn_error != ok { ret spawn_error }
        if status == 2i32 { refused = true }
        // Forward the child's test records and diagnostics; add its summary up.
        var line_at = 0usize
        while line_at < child_out.len {
            var end = line_at
            while end < child_out.len && child_out[end] != 10u8 { end += 1usize }
            let line = child_out[line_at..end]
            if line.len > 24usize && same(line[0usize..24usize], "{\"record\":\"test_summary\"") {
                passed += json_usize_after(line, "\"passed\":")
                failed += json_usize_after(line, "\"failed\":")
                crashed += json_usize_after(line, "\"crashed\":")
                timed_out += json_usize_after(line, "\"timeout\":")
                total += json_usize_after(line, "\"total\":")
                duration += json_usize_after(line, "\"duration_ms\":")
            } else {
                if (line.len > 16usize && same(line[0usize..16usize], "{\"record\":\"test\"")) || (line.len > 22usize && same(line[0usize..22usize], "{\"record\":\"test_retry\"")) || (line.len > 22usize && same(line[0usize..22usize], "{\"record\":\"diagnostic\"")) {
                    // `--compact` (T041, H32): a passing test is in the summary, not listed.
                    if !(compact && contains_text(line, "\"outcome\":\"passed\"")) {
                        try write_all(&report, line)
                        try write_all(&report, "\n")
                    }
                }
            }
            line_at = end + 1usize
        }
        at += 1usize
    }
    try write_all(&report, "{\"record\":\"test_summary\",\"passed\":")
    try write_usize(&report, passed)
    try write_all(&report, ",\"failed\":")
    try write_usize(&report, failed)
    try write_all(&report, ",\"crashed\":")
    try write_usize(&report, crashed)
    try write_all(&report, ",\"timeout\":")
    try write_usize(&report, timed_out)
    try write_all(&report, ",\"total\":")
    try write_usize(&report, total)
    try write_all(&report, ",\"duration_ms\":")
    try write_usize(&report, duration)
    try write_all(&report, "}\n")
    var exit_code = 0usize
    if passed != total { exit_code = 1usize }
    if refused { exit_code = 2usize }
    // A project walk that found no @test function at all is not a green run: say so on
    // stderr, where it cannot disturb the record stream, so a bare `test` cannot pass as
    // a suite merely because every module was empty.
    if total == 0usize && count != 0usize {
        let (written_warning, warning_error) = os.write(os.stderr(), "warning: no @test functions were found in this project\n")
    }
    if exit_code == 0usize {
        try write_all(&report, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"tests\":")
    } else {
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":")
        try write_usize(&report, exit_code)
        try write_all(&report, ",\"data\":{\"tests\":")
    }
    try write_usize(&report, total)
    try write_all(&report, ",\"modules\":")
    try write_usize(&report, count)
    try write_all(&report, "}}\n")
    if exit_code != 0usize { os.exit(i32(exit_code)) }
    ret ok
}

// `<runner>.map.json`: section 8's document with one mapping, the operand's whole text
// at its place in the runner. The prefix is the two `use` lines D246 puts first.
// One mapping: the operand's bytes [from, to) at `generated_start` in the runner, with
// the original's line/column at both ends and the generated start line/column.
fn runner_mapping(out: *Sink, identity: str, generated_start: usize, from: usize, to: usize, line: usize, column: usize, end_line: usize, end_column: usize, generated_line: usize, generated_column: usize, generated_end_column: usize) -> err {
    try write_all(out, "{\"generated_span\":{\"source\":{\"root\":\"operand\",\"path\":\"nptest-runner.e\"},\"byte_start\":")
    try write_usize(out, generated_start)
    try write_all(out, ",\"byte_end\":")
    try write_usize(out, generated_start + (to - from))
    try write_all(out, ",\"line\":")
    try write_usize(out, generated_line)
    try write_all(out, ",\"column\":")
    try write_usize(out, generated_column)
    try write_all(out, ",\"end_line\":")
    try write_usize(out, end_line + 2usize)
    try write_all(out, ",\"end_column\":")
    try write_usize(out, generated_end_column)
    try write_all(out, ",\"column_utf16\":")
    try write_usize(out, generated_column)
    try write_all(out, ",\"end_column_utf16\":")
    try write_usize(out, generated_end_column)
    try write_all(out, "},\"original_span\":{\"source\":{\"root\":\"operand\",\"path\":")
    try write_json_string(out, identity)
    try write_all(out, "},\"byte_start\":")
    try write_usize(out, from)
    try write_all(out, ",\"byte_end\":")
    try write_usize(out, to)
    try write_all(out, ",\"line\":")
    try write_usize(out, line)
    try write_all(out, ",\"column\":")
    try write_usize(out, column)
    try write_all(out, ",\"end_line\":")
    try write_usize(out, end_line)
    try write_all(out, ",\"end_column\":")
    try write_usize(out, end_column)
    try write_all(out, ",\"column_utf16\":")
    try write_usize(out, column)
    try write_all(out, ",\"end_column_utf16\":")
    try write_usize(out, end_column)
    ret write_all(out, "},\"name\":null}")
}

fn write_runner_map(a: *mem.Arena, runner_path: str, runner: []u8, text: str, identity: str, sites: []const lex.Token) -> err {
    var no_lines: [1]usize = zero
    // The two `use` lines the runner begins with.
    let prefix_lines = "use e.os as nptest_os\nuse e.atomic as nptest_atomic\n"
    let prefix = prefix_lines.len
    let (digest, digest_error) = tool.manifest_sha256(a, runner[0usize..runner.len])
    if digest_error != ok { ret digest_error }
    var lines = 1usize
    var last_line_start = 0usize
    var at = 0usize
    while at < text.len {
        if text[at] == 10u8 {
            lines += 1usize
            last_line_start = at + 1usize
        }
        at += 1usize
    }
    let end_column = text.len - last_line_start + 1usize
    let (storage, storage_error) = mem.alloc[u8](a, 2048usize + identity.len + sites.len * (1024usize + identity.len))
    if storage_error != ok { ret storage_error }
    let (spans, spans_error) = mem.alloc[lex.Span](a, sites.len + 1usize)
    if spans_error != ok { ret spans_error }
    var span_at = 0usize
    while span_at < sites.len {
        spans[span_at] = lex.span_of(text, no_lines[0usize..0usize], sites[span_at])
        span_at += 1usize
    }
    var out = capture_sink(storage)
    try write_all(&out, "{\"schema\":\"neper-source-map\",\"version\":1,\"generated\":{\"root\":\"operand\",\"path\":\"nptest-runner.e\"},\"generated_sha256\":\"")
    try write_all(&out, digest)
    try write_all(&out, "\",\"mappings\":[")
    // One mapping per stretch between renamed `main`s (D1716): the runner's name is 15
    // bytes longer, so a stretch lands 15 bytes later per rename before it, and on a
    // line with renames its columns move 15 for each one before them on that line.
    var from = 0usize
    var from_line = 1usize
    var from_column = 1usize
    var stretch = 0usize
    while stretch <= sites.len {
        var to = text.len
        var to_line = lines
        var to_column = end_column
        if stretch < sites.len {
            to = usize(sites[stretch].start)
            to_line = spans[stretch].line
            to_column = spans[stretch].column
        }
        if stretch > 0usize { try write_all(&out, ",") }
        let before = spans[0usize..stretch]
        try runner_mapping(&out, identity, prefix + from + 15usize * stretch, from, to, from_line, from_column, to_line, to_column, from_line + 2usize, from_column + 15usize * renames_on_line(before, from_line), to_column + 15usize * renames_on_line(before, to_line))
        if stretch < sites.len {
            from = usize(sites[stretch].end)
            from_line = spans[stretch].end_line
            from_column = spans[stretch].end_column
        }
        stretch += 1usize
    }
    try write_all(&out, "]}\n")
    let (map_path, map_path_error) = with_suffix(a, runner_path, ".map.json")
    if map_path_error != ok { ret map_path_error }
    ret save_bytes(a, map_path, out.capture[0usize..out.count])
}

// How many of `spans` sit on `line`.
fn renames_on_line(spans: []const lex.Span, line: usize) -> usize {
    var count = 0usize
    var at = 0usize
    while at < spans.len {
        if spans[at].line == line { count += 1usize }
        at += 1usize
    }
    ret count
}

fn nptest_stem(path: str) -> str {
    var start = 0usize
    var at = 0usize
    while at < path.len {
        if path[at] == 47u8 || path[at] == 92u8 { start = at + 1usize }
        at += 1usize
    }
    var stop = path.len
    if stop >= 2usize && path[stop - 2usize] == 46u8 && path[stop - 1usize] == 101u8 { stop = stop - 2usize }
    ret path[start..stop]
}

// `test-file PATH ROOT ARCH OS WORKDIR --json` (D240): compile a runner that carries the
// operand's @test functions, run each in its own process, and report section 7's stream.
fn test_command(a: *mem.Arena, given: []str, compact: bool, retries: usize) -> err {
    var no_lines: [1]usize = zero
    // `--only n1,n2,...` last (D424, H10): the tests to run, by name or by
    // `module.name`; the rest of the arguments are as they were without it.
    var only = ""
    var args = given
    if given.len >= 10usize && same(given[given.len - 2usize], "--only") {
        only = given[given.len - 1usize]
        args = given[0usize..given.len - 2usize]
    }
    var report = stderr_sink()
    report.json = true
    report.file = os.stdout()
    let (text, load_error) = source.load(a, args[2usize])
    if load_error != ok { ret unreadable_operand(&report, "test", "{\"tests\":0}") }
    let (names, names_error) = mem.alloc[str](a, 256usize)
    if names_error != ok { ret names_error }
    let (lines, lines_error) = mem.alloc[usize](a, 256usize)
    if lines_error != ok { ret lines_error }
    if args.len >= 10usize {
        report.operand_source = args[2usize]
        report.operand_path = args[args.len - 1usize]
    }
    var bad: lex.Token = zero
    var bad_kind = 0usize
    var main_name: lex.Token = zero
    var has_main = false
    let (discovered, discover_error) = discover_tests(a, text, names, lines, &bad, &bad_kind, &main_name, &has_main)
    if discover_error != ok { ret discover_error }
    // The tests `--only` names, in discovery order (D424); every test without it.
    var count = discovered
    if only.len != 0usize {
        count = 0usize
        var kept_at = 0usize
        while kept_at < discovered {
            if only_names(only, names[kept_at]) {
                names[count] = names[kept_at]
                lines[count] = lines[kept_at]
                count += 1usize
            }
            kept_at += 1usize
        }
    }
    // A `@test` that is not a test is E-TEST-9999 (D256): the header, the diagnostic at the
    // declaration, and a result that exits 2, the way a runner that fails to compile does.
    if bad_kind != 0usize {
        try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"test\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
        if bad_kind == 1usize {
            try emit_diagnostic(&report, args[2usize], text, no_lines[0usize..0usize], bad, true, "E-TEST-9999", "`@test` marks a function, and this declaration is not one")
        } else {
            try emit_diagnostic(&report, args[2usize], text, no_lines[0usize..0usize], bad, true, "E-TEST-9999", "a test takes one arena and returns `err`: `fn name(a: *mem.Arena) -> err`")
        }
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"tests\":0}}\n")
        os.exit(2i32)
        ret ok
    }
    // `test-file ... WORKDIR [TIMEOUT_MS] --json [--path REL]`: the default is a minute (D246).
    var timeout_ms = 60000usize
    if args.len == 9usize || args.len == 11usize { timeout_ms = nptest_parse_usize(args[7usize]) }
    if timeout_ms == 0usize { timeout_ms = 1usize }
    // The identity (D263): the operand's basename and stem, or the `--path` given.
    var identity = basename(args[2usize])
    if args.len >= 10usize { identity = args[args.len - 1usize] }
    // A project walk's module under its own root (T003): `--project-path src/REL` is REL
    // under `project-src`, and its module is named from REL.
    var shown_root = "operand"
    if args.len >= 10usize && same(args[args.len - 2usize], "--project-path") {
        let (project_root_name, project_relative) = project_identity(identity)
        shown_root = project_root_name
        identity = project_relative
    }
    let (module_name, module_name_error) = nptest_module_name(a, identity)
    if module_name_error != ok { ret module_name_error }
    // A module with no tests has nothing to compile or run: its stream is the header,
    // an empty summary and the result, and `test-project` counts it (D263).
    if count == 0usize {
        try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"test\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
        try write_all(&report, "{\"record\":\"test_summary\",\"passed\":0,\"failed\":0,\"crashed\":0,\"timeout\":0,\"total\":0,\"duration_ms\":0}\n")
        try write_all(&report, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"tests\":0}}\n")
        ret ok
    }
    var sites: []lex.Token = zero
    if has_main {
        let (found_sites, sites_error) = main_sites(a, text)
        if sites_error != ok { ret sites_error }
        sites = found_sites
    }
    let (runner_source, runner_error) = generate_runner(a, text, names[0usize..count], count, timeout_ms * 1000000usize, sites)
    if runner_error != ok { ret runner_error }
    let (runner_path, runner_path_error) = nptest_join(a, args[6usize], "nptest-runner.e")
    if runner_path_error != ok { ret runner_path_error }
    let (runner_exe, runner_exe_error) = nptest_join(a, args[6usize], "nptest-runner.exe")
    if runner_exe_error != ok { ret runner_exe_error }
    try save_bytes(a, runner_path, runner_source)
    // The runner's source map (section 8, D264): the operand's text sits two `use` lines
    // down, one mapping, so a diagnostic in it comes back at the operand's own span.
    try write_runner_map(a, runner_path, runner_source, text, identity, sites)
    // Compile the runner by spawning this compiler again; args[0] is its own path. The
    // runner lives in WORKDIR but is built as part of the operand's project (D263), so
    // the operand's `use` of its sibling modules resolves from there.
    var build_argv: [10]str = zero
    build_argv[0usize] = args[0usize]
    build_argv[1usize] = "emit-executable"
    build_argv[2usize] = runner_path
    build_argv[3usize] = args[3usize]
    build_argv[4usize] = args[4usize]
    build_argv[5usize] = args[5usize]
    build_argv[6usize] = runner_exe
    build_argv[7usize] = "--json"
    var build_argc = 8usize
    let (operand_project, project_error) = project.discover(a, args[2usize])
    if project_error == ok && operand_project.has_sources {
        build_argv[8usize] = "--project"
        build_argv[9usize] = operand_project.root
        build_argc = 10usize
    }
    let (build_status, build_out, build_err, build_spawn_error) = nptest_spawn(a, build_argv[0usize..build_argc], runner_exe)
    if build_spawn_error != ok { ret build_spawn_error }
    if build_status != 0i32 {
        try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"test\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
        // The compiler's own diagnostics first, mapped back onto the operand by the map.
        let (forwarded, forward_error) = forward_diagnostics(&report, build_out, "")
        if forward_error != ok { ret forward_error }
        try emit_command_diagnostic(&report, "E-CLI-9999", "the tests could not be compiled")
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"tests\":0}}\n")
        os.exit(2i32)
        ret ok
    }
    let (outcomes, outcomes_error) = mem.alloc[usize](a, 256usize)
    if outcomes_error != ok { ret outcomes_error }
    let (stdouts, stdouts_error) = mem.alloc[str](a, 256usize)
    if stdouts_error != ok { ret stdouts_error }
    let (stderrs, stderrs_error) = mem.alloc[str](a, 256usize)
    if stderrs_error != ok { ret stderrs_error }
    let (durations, durations_error) = mem.alloc[usize](a, 256usize)
    if durations_error != ok { ret durations_error }
    let (statuses, statuses_error) = mem.alloc[i32](a, 256usize)
    if statuses_error != ok { ret statuses_error }
    let (attempts, attempts_error) = mem.alloc[usize](a, 256usize)
    if attempts_error != ok { ret attempts_error }
    let suite_start = nptest_now()
    var index_storage: [8]u8 = zero
    var at = 0usize
    while at < count {
        let index_len = nptest_append_decimal(index_storage[..], 0usize, at)
        let index_str = index_storage[0usize..index_len]
        let (child_base, child_base_error) = nptest_join(a, args[6usize], "nptest-child")
        if child_base_error != ok { ret child_base_error }
        // `--retries N` (T041, H39): a test that does not pass runs again, up to N more times; the
        // last attempt is the record and `attempts` says how many it took.
        var attempt = 0usize
        var settled = false
        while !settled {
            let test_start = nptest_now()
            let (status, child_out, child_err, run_error) = nptest_run(a, runner_exe, index_str, child_base)
            if run_error != ok { ret run_error }
            let test_end = nptest_now()
            var elapsed_ms = 0usize
            if test_end > test_start { elapsed_ms = (test_end - test_start) / 1000000usize }
            durations[at] = elapsed_ms
            var outcome = 0usize
            if status != 0i32 {
                outcome = 2usize
                // Read past the failed assertion's message the root wrote first (T005).
                let (_, child_rest) = tool.test_message(a, child_err)
                if child_rest.len >= 7usize && same(child_rest[0usize..7usize], "error: ") { outcome = 1usize }
                // The watchdog's own exit code, so a test still running at the deadline.
                if status == 124i32 { outcome = 3usize }
            }
            outcomes[at] = outcome
            statuses[at] = status
            stdouts[at] = child_out
            stderrs[at] = child_err
            if outcome == 0usize || attempt >= retries { settled = true } else { attempt += 1usize }
        }
        attempts[at] = attempt
        at += 1usize
    }
    let suite_end = nptest_now()
    var suite_ms = 0usize
    if suite_end > suite_start { suite_ms = (suite_end - suite_start) / 1000000usize }
    var timeout_s = (timeout_ms + 999usize) / 1000usize
    if timeout_s == 0usize { timeout_s = 1usize }
    // The child prints the runner by its reproducible spelling (D337), the basename
    // for a file under no source root.
    try tool.test_json(a, module_name, shown_root, identity, text, basename(runner_path), names[0usize..count], lines[0usize..count], outcomes[0usize..count], statuses[0usize..count], durations[0usize..count], stdouts[0usize..count], stderrs[0usize..count], count, suite_ms, timeout_s, compact, attempts[0usize..count])
    var any = false
    at = 0usize
    while at < count {
        if outcomes[at] != 0usize { any = true }
        at += 1usize
    }
    if any { os.exit(1i32) }
    ret ok
}

// Whether a comma-separated list names the test (D424): as `name`, or as
// `module.name` with any qualifier, since `test-impact-file` names tests that way.
fn only_names(only: str, name: str) -> bool {
    var start = 0usize
    var at = 0usize
    while at <= only.len {
        if at == only.len || only[at] == 44u8 {
            var item = only[start..at]
            var last_dot = item.len
            var scan = 0usize
            while scan < item.len {
                if item[scan] == 46u8 { last_dot = scan }
                scan += 1usize
            }
            if last_dot != item.len { item = item[last_dot + 1usize..item.len] }
            if same(item, name) { ret true }
            start = at + 1usize
        }
        at += 1usize
    }
    ret false
}

fn nptest_join(a: *mem.Arena, dir: str, name: str) -> (str, err) {
    var separator = 1usize
    if dir.len != 0usize && (dir[dir.len - 1usize] == 47u8 || dir[dir.len - 1usize] == 92u8) { separator = 0usize }
    let (buffer, buffer_error) = mem.alloc[u8](a, dir.len + separator + name.len)
    if buffer_error != ok { ret ("", buffer_error) }
    var at = nptest_append(buffer, 0usize, dir)
    if separator == 1usize {
        buffer[at] = 47u8
        at += 1usize
    }
    at = nptest_append(buffer, at, name)
    ret (buffer[0usize..at], ok)
}

// `eval EXPR ROOT ARCH OS [FILE]` (D1577, D470): the expression as a `const`
// initialiser in FILE's scope -- or an empty module's -- folded by section 9's
// interpreter and printed. Nothing is generated or linked: what it cannot fold is
// what a `const` cannot, refused as a `const` is.
fn eval_command(a: *mem.Arena, args: []str) -> err {
    var report = stderr_sink()
    var loaded: graph.Graph = zero
    try init_cli_graph(a, &loaded)
    var operand = "eval.e"
    var base = "fn main() {}\n"
    if args.len == 7usize {
        operand = args[6usize]
        let (file_text, file_error) = graph.load_file(a, operand)
        if file_error != ok {
            try stderr_text("error[E-CLI-9999]: the file cannot be read\n")
            os.exit(2i32)
            ret ok
        }
        base = file_text
    }
    let prefix = "\nconst NEPER_EVAL = "
    let expression = args[2usize]
    let (buffer, buffer_error) = mem.alloc[u8](a, base.len + prefix.len + expression.len + 1usize)
    if buffer_error != ok { ret buffer_error }
    var at = nptest_append(buffer, 0usize, base)
    at = nptest_append(buffer, at, prefix)
    at = nptest_append(buffer, at, expression)
    buffer[at] = 10u8
    at += 1usize
    loaded.root_text = buffer[0usize..at]
    loaded.root_text_given = true
    let load_error = load_graph(a, &report, &loaded, operand, args[3usize], args[4usize], args[5usize])
    if load_error != ok {
        try finish_report(&report)
        os.exit(1i32)
        ret ok
    }
    var resolver: resolve.Resolver = zero
    try init_cli_resolver(a, &resolver, &loaded, &report)
    let resolve_error = resolve.collect(&resolver, &loaded)
    if resolve_error != ok {
        try print_resolve_diagnostic(&report, &loaded, &resolver, resolve_error)
        try finish_report(&report)
        os.exit(1i32)
        ret ok
    }
    var checker: check.Checker = zero
    let check_error = check_file_declarations(a, &report, &checker, &resolver, &loaded)
    if check_error != ok {
        try print_check_diagnostic(&report, &loaded, &checker, check_error)
        try finish_report(&report)
        os.exit(1i32)
        ret ok
    }
    let (constant_index, found) = check.find_constant(&checker, 0usize, "NEPER_EVAL")
    if !found {
        try stderr_text("error[E-CLI-9999]: the expression did not become a constant\n")
        os.exit(1i32)
        ret ok
    }
    let evaluate_error = check.evaluate_constant(&checker, constant_index)
    if evaluate_error != ok {
        try print_check_diagnostic(&report, &loaded, &checker, evaluate_error)
        try finish_report(&report)
        os.exit(1i32)
        ret ok
    }
    let value = checker.constants[constant_index].value
    let kind = checker.constants[constant_index].ty.kind
    if kind == .Bool {
        if value.magnitude != 0usize { ret io.print("true\n") }
        ret io.print("false\n")
    }
    if kind != .Integer && kind != .UntypedInteger {
        try stderr_text("error[E-CLI-9999]: the value is not an integer or a bool, which is all `eval` prints\n")
        os.exit(1i32)
        ret ok
    }
    if value.negative && value.magnitude != 0usize { try io.print("-") }
    try io.print(check.decimal_text(&checker, value.magnitude))
    ret io.print("\n")
}

fn manifest_command(a: *mem.Arena, args: []str) -> err {
    var report = stderr_sink()
    var loaded: graph.Graph = zero
    try init_cli_graph(a, &loaded)
    // A program that does not load (D522, H18): section 1's envelope -- a `manifest`
    // header held until the loader's record, then a result -- where the diagnostic
    // had been text on stderr beside the object a harness expected.
    report.json = true
    report.file = os.stdout()
    report.pending_header = "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"manifest\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n"
    let load_error = load_graph(a, &report, &loaded, args[2usize], args[3usize], args[4usize], args[5usize])
    if load_error != ok {
        if load_error == mem.Exhausted { ret exhausted_diagnostic(&report) }
        try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read as a module")
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
        os.exit(2i32)
        ret ok
    }
    report.pending_header = ""
    let (exit, manifest_error) = tool.manifest_json(a, args[4usize], args[5usize], &loaded)
    if manifest_error != ok { ret manifest_error }
    if exit != 0usize { os.exit(i32(exit)) }
    ret ok
}

// `manifest-em ARTIFACT... --json` (D557, H27): the build-manifest view of
// modules for which no source is present. Their Inventory sections are the
// authority; the first artifact is the root, as it is for `link-em`.
fn artifact_manifest_command(a: *mem.Arena, args: []str) -> err {
    let count = args.len - 3usize
    let (paths, paths_error) = mem.alloc[str](a, count)
    if paths_error != ok { ret paths_error }
    let (artifacts, artifacts_error) = mem.alloc[[]const u8](a, count)
    if artifacts_error != ok { ret artifacts_error }
    var at = 0usize
    while at < count {
        paths[at] = args[at + 2usize]
        let (bytes, load_error) = load_artifact(a, paths[at])
        if load_error != ok { ret load_error }
        artifacts[at] = bytes
        at += 1usize
    }
    ret tool.artifact_manifest_json(a, paths, artifacts)
}

// Section 1's envelope for an operand that cannot be read, on every `--json` command
// (D260): the header, one location-free E-CLI-9999, and the result exiting 2 with the
// command's own zero counts -- so a harness sees a stream, never a bare `error:` line.
// The arena dry (D546, H07): named as the limit it is, through the report -- so a
// held header goes first -- where the loader had said the operand cannot be read
// and the resolver that name resolution failed. Exit 1, as main reports it.
fn exhausted_diagnostic(report: *Sink) -> err {
    try emit_command_diagnostic(report, "E-TYPE-9999", "resource limit: the compiler's arena is exhausted; the program is larger than this compiler was built to hold")
    if report.json { try write_all(report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":1,\"data\":{\"diagnostics\":1}}\n") }
    os.exit(1i32)
    ret ok
}

fn unreadable_operand(report: *Sink, command: str, data: str) -> err {
    try write_all(report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"")
    try write_all(report, command)
    try write_all(report, "\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    try emit_command_diagnostic(report, "E-CLI-9999", "the operand cannot be read")
    try write_all(report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":")
    try write_all(report, data)
    try write_all(report, "}\n")
    os.exit(2i32)
    ret ok
}

fn json_sink() -> Sink {
    var report = stderr_sink()
    report.json = true
    report.file = os.stdout()
    ret report
}

// Every `.e` file under `dir`, depth first, entries in byte order so the stream is the
// same on every filesystem; `rel` is the path under the source root, with `/`.
// ponytail: 1024 files per project is the cap; raise it when a project has more.
fn walk_sources(a: *mem.Arena, dir: str, rel: str, paths: []str, rels: []str, count: *usize) -> err {
    let (entries, readdir_error) = os.readdir(a, dir)
    if readdir_error != ok { ret readdir_error }
    let (names, names_error) = mem.alloc[str](a, entries.len)
    if names_error != ok { ret names_error }
    let (kinds, kinds_error) = mem.alloc[os.EntryKind](a, entries.len)
    if kinds_error != ok { ret kinds_error }
    var sorted = 0usize
    for entry in entries {
        var slot = sorted
        while slot > 0usize && str_after(names[slot - 1usize], entry.name) {
            names[slot] = names[slot - 1usize]
            kinds[slot] = kinds[slot - 1usize]
            slot = slot - 1usize
        }
        names[slot] = entry.name
        kinds[slot] = entry.kind
        sorted += 1usize
    }
    var at = 0usize
    while at < sorted {
        let (full, full_error) = nptest_join(a, dir, names[at])
        if full_error != ok { ret full_error }
        var child_rel = names[at]
        if rel.len != 0usize {
            let (joined, joined_error) = nptest_join(a, rel, names[at])
            if joined_error != ok { ret joined_error }
            child_rel = joined
        }
        if kinds[at] == .Dir {
            try walk_sources(a, full, child_rel, paths, rels, count)
        } else {
            let name = names[at]
            if name.len > 2usize && name[name.len - 2usize] == 46u8 && name[name.len - 1usize] == 101u8 {
                if *count == paths.len { ret parse.InvalidSyntax }
                paths[*count] = full
                rels[*count] = child_rel
                *count += 1usize
            }
        }
        at += 1usize
    }
    ret ok
}

// Byte order: whether `a` sorts after `b`.
fn str_after(a: str, b: str) -> bool {
    var at = 0usize
    while at < a.len && at < b.len {
        if a[at] != b[at] { ret a[at] > b[at] }
        at += 1usize
    }
    ret a.len > b.len
}

// `check-project` (D262): `check-file --json --path REL` on every module under DIR/src,
// in byte order of path, each in its own process, their records merged into one stream
// -- the header once, every diagnostic whose identity is the module being checked, and
// one result with the total. A diagnostic in an imported module is dropped from that
// child's stream: it is reported when that module is the one checked, and would
// otherwise come out twice under two names.
// `index-project DIR ROOT ARCH OS WORKDIR --json` (D298): every `.e` under DIR/src
// and DIR/lib in byte order, each indexed by `index-file --json --path REL` in its own
// process, the symbol, reference and diagnostic records forwarded under one header
// and one result carrying the totals; a module that fails to index fails the command.
fn index_project_command(a: *mem.Arena, args: []str) -> err {
    var report = stderr_sink()
    report.json = true
    report.file = os.stdout()
    try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"index\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    let (paths, paths_error) = mem.alloc[str](a, 4096usize)
    if paths_error != ok { ret paths_error }
    let (rels, rels_error) = mem.alloc[str](a, 4096usize)
    if rels_error != ok { ret rels_error }
    var count = 0usize
    var root_at = 0usize
    while root_at < 2usize {
        var leaf = "src"
        if root_at == 1usize { leaf = "lib" }
        let (dir, dir_error) = nptest_join(a, args[2usize], leaf)
        if dir_error != ok { ret dir_error }
        let (probe, probe_error) = os.readdir(a, dir)
        if probe_error == ok { try walk_sources(a, dir, leaf, paths, rels, &count) }
        root_at += 1usize
    }
    let (child_base, child_base_error) = nptest_join(a, args[6usize], "npindex-child")
    if child_base_error != ok { ret child_base_error }
    // The stream through a buffer (D544): two hundred thousand records over the
    // compiler and its library went out a write per renumbered piece, a hundred
    // seconds of syscalls for ten of work.
    let (capture, capture_error) = mem.alloc[u8](a, 1048576usize)
    if capture_error != ok { ret capture_error }
    report.capture = capture
    report.capturing = true
    drop_other_variants(paths, rels, &count, args[4usize], args[5usize])
    // `--all` (T009): the toolchain's `lib` after the project's roots, each module under
    // `toolchain-lib`, less those the project defines itself (its own shadow the
    // toolchain's, spec 2) -- which is every one when the project is the toolchain.
    let project_count = count
    if args.len == 9usize && same(args[8usize], "--all") { try walk_toolchain(a, args, paths, rels, &count, project_count) }
    var symbols = 0usize
    var references = 0usize
    var failed = false
    var at = 0usize
    while at < count {
        var argv: [9]str = zero
        argv[0usize] = args[0usize]
        argv[1usize] = "index-file"
        argv[2usize] = paths[at]
        argv[3usize] = args[3usize]
        argv[4usize] = args[4usize]
        argv[5usize] = args[5usize]
        argv[6usize] = "--json"
        argv[7usize] = "--project-path"
        if at >= project_count { argv[7usize] = "--toolchain-path" }
        argv[8usize] = rels[at]
        let (status, child_out, child_err, spawn_error) = nptest_spawn(a, argv[..], child_base)
        if spawn_error != ok { ret spawn_error }
        if status != 0i32 { failed = true }
        let (child_symbols, child_references, forward_error) = forward_index(&report, child_out, symbols)
        if forward_error != ok { ret forward_error }
        symbols += child_symbols
        references += child_references
        at += 1usize
    }
    try drain_capture(&report, 0usize)
    report.capturing = false
    if failed {
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":1,\"data\":{\"symbols\":")
    } else {
        try write_all(&report, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"symbols\":")
    }
    try write_usize(&report, symbols)
    try write_all(&report, ",\"references\":")
    try write_usize(&report, references)
    try write_all(&report, ",\"modules\":")
    try write_usize(&report, count)
    try write_all(&report, "}}\n")
    if failed { os.exit(1i32) }
    ret ok
}

// `x/android/` holds modules for an Android app, which is a Linux target whose `os` carries
// the window host they install: on another OS they name what `os` lacks, so they are not
// in that program.
fn android_only_elsewhere(rel: str, target_os: str) -> bool {
    ret rel.len > 10usize && same(rel[0usize..10usize], "x/android/") && !same(target_os, "linux")
}

// The toolchain's `lib` for `index --all` (T009), appended after the project's modules:
// its paths relative to that `lib`, as `toolchain-lib` spells them, without the other
// target's variants and without a module the project's own `lib` defines.
fn walk_toolchain(a: *mem.Arena, args: []str, paths: []str, rels: []str, count: *usize, project_count: usize) -> err {
    let (lib_dir, lib_error) = nptest_join(a, args[3usize], "lib")
    if lib_error != ok { ret lib_error }
    let (probe, probe_error) = os.readdir(a, lib_dir)
    if probe_error != ok { ret ok }
    let start = *count
    try walk_sources(a, lib_dir, "", paths, rels, count)
    var kept = start
    var at = start
    while at < *count {
        var shadowed = variant_of_other_target(rels[at], args[4usize], args[5usize]) || android_only_elsewhere(rels[at], args[5usize])
        var project_at = 0usize
        while !shadowed && project_at < project_count {
            let own = rels[project_at]
            if own.len == rels[at].len + 4usize && same(own[0usize..4usize], "lib/") && same(own[4usize..own.len], rels[at]) { shadowed = true }
            project_at += 1usize
        }
        if !shadowed {
            paths[kept] = paths[at]
            rels[kept] = rels[at]
            kept += 1usize
        }
        at += 1usize
    }
    *count = kept
    ret ok
}

// The other target's variants out of a project walk (D544): `os.linux.e` on windows
// is not this program's `os`, and checked, indexed or tested alone it fails on the
// names it has no source for. `fmt-project` keeps them: layout has no target.
fn drop_other_variants(paths: []str, rels: []str, count: *usize, arch: str, target_os: str) {
    var kept = 0usize
    var at = 0usize
    while at < *count {
        if !variant_of_other_target(rels[at], arch, target_os) {
            paths[kept] = paths[at]
            rels[kept] = rels[at]
            kept += 1usize
        }
        at += 1usize
    }
    *count = kept
}

// A source spelled `stem.suffix.e` is a variant (project.e), for the arch or the
// operating system it names; one for another target is not in this program.
fn variant_of_other_target(rel: str, arch: str, target_os: str) -> bool {
    var name_start = 0usize
    var at = 0usize
    while at < rel.len {
        if rel[at] == 47u8 || rel[at] == 92u8 { name_start = at + 1usize }
        at += 1usize
    }
    let name = rel[name_start..rel.len]
    if name.len < 5usize { ret false }
    let stem_end = name.len - 2usize
    var dot = stem_end
    while dot > 0usize && name[dot - 1usize] != 46u8 { dot = dot - 1usize }
    if dot == 0usize { ret false }
    let suffix = name[dot..stem_end]
    ret !same(suffix, arch) && !same(suffix, target_os)
}

// The captured stream out to the file when less than `room` is left (D544).
fn drain_capture(report: *Sink, room: usize) -> err {
    if report.count + room < report.capture.len && room != 0usize { ret ok }
    try write_bytes(report.file, report.capture[0usize..report.count])
    report.count = 0usize
    ret ok
}

// One index record with `base` added to its `id`, `container_id` and `target_id` when
// they are numbers; `null` and every other byte copied as they are.
fn forward_renumbered(report: *Sink, line: str, base: usize) -> err {
    var at = 0usize
    while at < line.len {
        var key_len = 0usize
        if at + 5usize <= line.len && same(line[at..at + 5usize], "\"id\":") && at > 0usize && (line[at - 1usize] == 44u8 || line[at - 1usize] == 123u8) { key_len = 5usize }
        if at + 15usize <= line.len && same(line[at..at + 15usize], "\"container_id\":") { key_len = 15usize }
        if at + 12usize <= line.len && same(line[at..at + 12usize], "\"target_id\":") { key_len = 12usize }
        if key_len != 0usize && at + key_len < line.len && line[at + key_len] >= 48u8 && line[at + key_len] <= 57u8 {
            try write_all(report, line[at..at + key_len])
            var end = at + key_len
            var value = 0usize
            while end < line.len && line[end] >= 48u8 && line[end] <= 57u8 {
                value = value * 10usize + usize(line[end] - 48u8)
                end += 1usize
            }
            try write_usize(report, value + base)
            at = end
        } else {
            try write_all(report, line[at..at + 1usize])
            at += 1usize
        }
    }
    ret ok
}

// Every record of one child's index stream but its header and result, forwarded as it
// is; the symbols and references counted.
fn forward_index(report: *Sink, stream: str, base: usize) -> (usize, usize, err) {
    var symbols = 0usize
    var references = 0usize
    var at = 0usize
    while at < stream.len {
        var end = at
        while end < stream.len && stream[end] != 10u8 { end += 1usize }
        let line = stream[at..end]
        let is_symbol = line.len > 18usize && same(line[0usize..18usize], "{\"record\":\"symbol\"")
        let is_reference = line.len > 21usize && same(line[0usize..21usize], "{\"record\":\"reference\"")
        let is_diagnostic = line.len > 22usize && same(line[0usize..22usize], "{\"record\":\"diagnostic\"")
        if is_symbol || is_reference || is_diagnostic {
            // Section 5: `id` is the record number among the stream's symbols, so a
            // child's ids, and what points at them, move up by the symbols before it.
            if report.capturing {
                let drain_error = drain_capture(report, line.len + 64usize)
                if drain_error != ok { ret (0usize, 0usize, drain_error) }
            }
            let write_error = forward_renumbered(report, line, base)
            if write_error != ok { ret (0usize, 0usize, write_error) }
            let newline_error = write_all(report, "\n")
            if newline_error != ok { ret (0usize, 0usize, newline_error) }
            if is_symbol { symbols += 1usize }
            if is_reference { references += 1usize }
        }
        at = end + 1usize
    }
    ret (symbols, references, ok)
}

fn check_project_command(a: *mem.Arena, args: []str) -> err {
    var report = stderr_sink()
    report.json = true
    report.file = os.stdout()
    try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"check\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    let (paths, paths_error) = mem.alloc[str](a, 1024usize)
    if paths_error != ok { ret paths_error }
    let (rels, rels_error) = mem.alloc[str](a, 1024usize)
    if rels_error != ok { ret rels_error }
    let (source_dir, source_dir_error) = nptest_join(a, args[2usize], "src")
    if source_dir_error != ok { ret source_dir_error }
    var count = 0usize
    let walk_error = walk_sources(a, source_dir, "", paths, rels, &count)
    drop_other_variants(paths, rels, &count, args[4usize], args[5usize])
    if walk_error != ok {
        try emit_command_diagnostic(&report, "E-CLI-9999", "the project has no readable src directory")
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1,\"modules\":0}}\n")
        os.exit(2i32)
        ret ok
    }
    // The work directory is made when it is missing (T003): a spawn into a directory
    // that is not there was an internal compiler failure.
    if ensure_dir(a, args[6usize]) != ok {
        try emit_command_diagnostic(&report, "E-CLI-9999", "the work directory cannot be made")
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1,\"modules\":0}}\n")
        os.exit(2i32)
        ret ok
    }
    let (child_base, child_base_error) = nptest_join(a, args[6usize], "npcheck-child")
    if child_base_error != ok { ret child_base_error }
    var merged: ProjectStream = zero
    let (merged_lines, merged_lines_error) = mem.alloc[str](a, 1024usize)
    if merged_lines_error != ok { ret merged_lines_error }
    let (pending_notes, pending_notes_error) = mem.alloc[str](a, 256usize)
    if pending_notes_error != ok { ret pending_notes_error }
    let (pending_parents, pending_parents_error) = mem.alloc[str](a, 256usize)
    if pending_parents_error != ok { ret pending_parents_error }
    merged.lines = merged_lines
    merged.pending_notes = pending_notes
    merged.pending_parents = pending_parents
    var at = 0usize
    while at < count {
        var argv: [9]str = zero
        argv[0usize] = args[0usize]
        argv[1usize] = "check-file"
        argv[2usize] = paths[at]
        argv[3usize] = args[3usize]
        argv[4usize] = args[4usize]
        argv[5usize] = args[5usize]
        argv[6usize] = "--json"
        argv[7usize] = "--project-path"
        // Under the project's `src`, spelled from the project root (T003).
        let (under_src, under_src_error) = nptest_join(a, "src", rels[at])
        if under_src_error != ok { ret under_src_error }
        argv[8usize] = under_src
        let (status, child_out, child_err, spawn_error) = nptest_spawn(a, argv[..], child_base)
        if spawn_error != ok { ret spawn_error }
        try forward_project_child(a, &report, child_out, rels[at], &merged)
        at += 1usize
    }
    try forward_pending_notes(a, &report, &merged)
    let diagnostics = merged.count
    if diagnostics == 0usize {
        try write_all(&report, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"diagnostics\":0,\"modules\":")
    } else {
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":1,\"data\":{\"diagnostics\":")
        try write_usize(&report, diagnostics)
        try write_all(&report, ",\"modules\":")
    }
    try write_usize(&report, count)
    try write_all(&report, "}}\n")
    if diagnostics != 0usize { os.exit(1i32) }
    ret ok
}

// The diagnostic records of one child's stream whose identity is `rel`, forwarded as
// they are; the child's header and result are its own and are dropped.
fn forward_diagnostics(report: *Sink, stream: str, rel: str) -> (usize, err) {
    var forwarded = 0usize
    var at = 0usize
    while at < stream.len {
        var end = at
        while end < stream.len && stream[end] != 10u8 { end += 1usize }
        let line = stream[at..end]
        if line.len > 22usize && same(line[0usize..22usize], "{\"record\":\"diagnostic\"") && diagnostic_names(line, rel) {
            let write_error = write_all(report, line)
            if write_error != ok { ret (0usize, write_error) }
            let newline_error = write_all(report, "\n")
            if newline_error != ok { ret (0usize, newline_error) }
            forwarded += 1usize
        }
        at = end + 1usize
    }
    ret (forwarded, ok)
}

// `check-project`'s one stream out of its children's (T003). `lines` is every record
// written, as the child wrote it, so its position is the merged index a note's `parent`
// names; a note whose error was not written yet waits in `pending_*`.
type ProjectStream = struct {
    lines: []str,
    count: usize,
    pending_notes: []str,
    pending_parents: []str,
    pending_count: usize,
}

// One child's diagnostics into the merged stream. Its own module's are kept (the
// others' come from their own children). A module outside `src` -- the project's
// `lib`, the toolchain's -- is walked by no child of its own, so its diagnostics come
// from whichever child reached it, once (D1709). A note's `parent` counted the child's
// records; it is renumbered to its error's place in the merged stream (T003).
fn forward_project_child(a: *mem.Arena, report: *Sink, stream: str, rel: str, merged: *ProjectStream) -> err {
    let (child, child_error) = mem.alloc[str](a, 1024usize)
    if child_error != ok { ret child_error }
    var child_count = 0usize
    var at = 0usize
    while at < stream.len {
        var end = at
        while end < stream.len && stream[end] != 10u8 { end += 1usize }
        let line = stream[at..end]
        at = end + 1usize
        if line.len > 22usize && same(line[0usize..22usize], "{\"record\":\"diagnostic\"") && child_count < child.len {
            child[child_count] = line
            child_count += 1usize
        }
    }
    var index = 0usize
    while index < child_count {
        let line = child[index]
        index += 1usize
        var keep = diagnostic_names(line, rel)
        if !keep && contains_text(line, "\"span\":{\"source\":{\"root\":\"") && !contains_text(line, "\"span\":{\"source\":{\"root\":\"project-src\"") && !contains_text(line, "\"span\":{\"source\":{\"root\":\"operand\"") {
            let (seen_at, seen) = merged_index(merged, line)
            keep = !seen
        }
        if !keep { continue }
        let (parent, has_parent) = diagnostic_parent(line)
        if !has_parent || parent >= child_count {
            try write_merged(report, merged, line, line)
            continue
        }
        let (parent_at, parent_written) = merged_index(merged, child[parent])
        if parent_written {
            try write_note(a, report, merged, line, parent_at)
        } else {
            if merged.pending_count < merged.pending_notes.len {
                merged.pending_notes[merged.pending_count] = line
                merged.pending_parents[merged.pending_count] = child[parent]
                merged.pending_count += 1usize
            }
        }
    }
    ret ok
}

// The notes whose error came from a module walked after theirs; one whose error was
// never written -- it lies in no module the walk keeps -- is left out.
fn forward_pending_notes(a: *mem.Arena, report: *Sink, merged: *ProjectStream) -> err {
    var at = 0usize
    while at < merged.pending_count {
        let (parent_at, parent_written) = merged_index(merged, merged.pending_parents[at])
        if parent_written { try write_note(a, report, merged, merged.pending_notes[at], parent_at) }
        at += 1usize
    }
    ret ok
}

fn merged_index(merged: *ProjectStream, line: str) -> (usize, bool) {
    var at = 0usize
    while at < merged.count {
        if same(merged.lines[at], line) { ret (at, true) }
        at += 1usize
    }
    ret (0usize, false)
}

fn write_merged(report: *Sink, merged: *ProjectStream, original: str, text: str) -> err {
    try write_all(report, text)
    try write_all(report, "\n")
    if merged.count < merged.lines.len {
        merged.lines[merged.count] = original
        merged.count += 1usize
    }
    ret ok
}

// A note with its `parent` renumbered to `parent_at`.
fn write_note(a: *mem.Arena, report: *Sink, merged: *ProjectStream, line: str, parent_at: usize) -> err {
    let key = "\"parent\":"
    var start = 0usize
    while start + key.len <= line.len && !same(line[start..start + key.len], key) { start += 1usize }
    if start + key.len > line.len { ret write_merged(report, merged, line, line) }
    var digits_end = start + key.len
    while digits_end < line.len && line[digits_end] >= 48u8 && line[digits_end] <= 57u8 { digits_end += 1usize }
    let (storage, storage_error) = mem.alloc[u8](a, line.len + 24usize)
    if storage_error != ok { ret storage_error }
    var n = nptest_append(storage, 0usize, line[0usize..start + key.len])
    var digits: [24]u8 = zero
    var digit_count = 0usize
    var value = parent_at
    while digit_count == 0usize || value != 0usize {
        digits[digit_count] = u8(48usize + value % 10usize)
        value = value / 10usize
        digit_count += 1usize
    }
    while digit_count > 0usize {
        digit_count = digit_count - 1usize
        storage[n] = digits[digit_count]
        n += 1usize
    }
    n = nptest_append(storage, n, line[digits_end..line.len])
    ret write_merged(report, merged, line, storage[0usize..n])
}

// A diagnostic record's `parent`, when it is a number.
fn diagnostic_parent(line: str) -> (usize, bool) {
    let key = "\"parent\":"
    var start = 0usize
    while start + key.len <= line.len && !same(line[start..start + key.len], key) { start += 1usize }
    var at = start + key.len
    if at >= line.len || line[at] < 48u8 || line[at] > 57u8 { ret (0usize, false) }
    var value = 0usize
    while at < line.len && line[at] >= 48u8 && line[at] <= 57u8 {
        value = value * 10usize + usize(line[at] - 48u8)
        at += 1usize
    }
    ret (value, true)
}

fn contains_text(line: str, needle: str) -> bool {
    var at = 0usize
    while at + needle.len <= line.len {
        if same(line[at..at + needle.len], needle) { ret true }
        at += 1usize
    }
    ret false
}

// Whether a diagnostic line's span names `rel` as its operand path, or has no span at
// all -- a command diagnostic belongs to the module it was raised for.
fn diagnostic_names(line: str, rel: str) -> bool {
    if rel.len == 0usize { ret true }
    var scratch: [1024]u8 = zero
    var needle_len = nptest_append(scratch[..], 0usize, "\"path\":\"")
    needle_len = nptest_append(scratch[..], needle_len, rel)
    needle_len = nptest_append(scratch[..], needle_len, "\"}")
    let needle = scratch[0usize..needle_len]
    var at = 0usize
    while at + needle.len <= line.len {
        if same(line[at..at + needle.len], needle) { ret true }
        at += 1usize
    }
    var span_null = 0usize
    while span_null + 12usize <= line.len {
        if same(line[span_null..span_null + 12usize], "\"span\":null,") { ret true }
        span_null += 1usize
    }
    ret false
}

// An operand's text: the file's, or all of stdin for `-` (D289).
fn operand_text(a: *mem.Arena, file: str) -> (str, err) {
    if same(file, "-") {
        let (piped, piped_error) = source.load_stdin(a)
        ret (piped, piped_error)
    }
    let (text, load_error) = source.load(a, file)
    ret (text, load_error)
}

// `fmt`'s operand identity: the `--path` spelling when given, else the file's basename
// -- or `-` itself, since section 6's `fmt -` needs no identity to write source (D289).
fn fmt_identity(args: []str) -> str {
    if args.len >= 5usize && same(args[args.len - 2usize], "--path") { ret args[args.len - 1usize] }
    ret basename(args[2usize])
}

// `fmt-file PATH|- [--check] [--json] [--path VIRTUAL.e]`: the form is matched with the
// `--path` pair taken off the end, so the count checks below see only the flags.
fn fmt_form(args: []str) -> []str {
    if args.len >= 5usize && same(args[args.len - 2usize], "--path") { ret args[0usize..args.len - 2usize] }
    ret args
}

// `check-file PATH ROOT ARCH OS [--json] [--path VIRTUAL.e] [--absolute-paths]`: the
// flags after the positionals, into the sink; false when one is not a flag.
fn check_flags(a: *mem.Arena, report: *Sink, args: []str) -> bool {
    var at = 6usize
    while at < args.len {
        if same(args[at], "--json") {
            report.json = true
            report.file = os.stdout()
        } else {
            if same(args[at], "--path") && at + 1usize < args.len {
                report.operand_source = args[2usize]
                report.operand_path = args[at + 1usize]
                at += 1usize
            } else {
                if same(args[at], "--project-path") && at + 1usize < args.len {
                    let (project_root_name, project_relative) = project_identity(args[at + 1usize])
                    report.operand_source = args[2usize]
                    report.operand_path = project_relative
                    if !same(project_root_name, "operand") { report.operand_root = project_root_name }
                    at += 1usize
                } else {
                if same(args[at], "--overlay") && at + 1usize < args.len {
                    // Loaded by the command (D524): the flag is only allowed here.
                    at += 1usize
                } else {
                    if !same(args[at], "--absolute-paths") { ret false }
                    report.operand_source = args[2usize]
                    report.absolute_path = absolute_operand(a, args[2usize])
                }
                }
            }
        }
        at += 1usize
    }
    ret true
}

// Whether everything from `from` on is `--overlay PATH=FILE` pairs (D524): a query's
// fixed arguments may be followed by overlays and nothing else.
fn overlays_only_after(args: []str, from: usize) -> bool {
    var at = from
    while at < args.len {
        if !same(args[at], "--overlay") || at + 1usize >= args.len { ret false }
        at += 2usize
    }
    ret true
}

// A query batch may describe an unchecked whole image as well as overlaying its
// sources (D556, H27). The policy flag stands alone; overlays remain pairs.
fn policy_overlays_only_after(args: []str, from: usize) -> bool {
    var at = from
    while at < args.len {
        if same(args[at], "--unchecked") {
            at += 1usize
        } else {
            if !same(args[at], "--overlay") || at + 1usize >= args.len { ret false }
            at += 2usize
        }
    }
    ret true
}

fn image_checks_after(args: []str, from: usize) -> str {
    var at = from
    while at < args.len {
        if same(args[at], "--unchecked") { ret "off" }
        if same(args[at], "--overlay") { at += 1usize }
        at += 1usize
    }
    ret "retained"
}

// The operand's absolute spelling for `--absolute-paths` (section 2, D290): as given
// when it is already absolute, else under the current directory, its `.` and `..`
// segments collapsed (D489) so two spellings of one file compare equal. Empty for
// `-` or when the directory cannot be read, and then no `absolute_path` is written.
fn absolute_operand(a: *mem.Arena, operand: str) -> str {
    if same(operand, "-") || operand.len == 0usize { ret "" }
    if operand[0usize] == 47u8 || operand[0usize] == 92u8 || (operand.len >= 2usize && operand[1usize] == 58u8) { ret collapse_dots(a, operand) }
    let (dir, dir_error) = os.current_dir(a)
    if dir_error != ok { ret "" }
    var separator = "/"
    if dir.len >= 2usize && dir[1usize] == 58u8 { separator = "\\" }
    let (joined, join_error) = mem.alloc[u8](a, dir.len + 1usize + operand.len)
    if join_error != ok { ret "" }
    var n = nptest_append(joined, 0usize, dir)
    n = nptest_append(joined, n, separator)
    n = nptest_append(joined, n, operand)
    ret collapse_dots(a, joined[0usize..n])
}

// `.` and `..` segments collapsed (D489): `dir/./x` is `dir/x`, `dir/a/../x` is
// `dir/x`, and `..` never climbs past the root -- a drive `C:` or the leading
// separator. Either separator splits; each kept segment keeps the one before it.
// ponytail: 256 segments is the depth; a deeper path is spelled as given.
fn collapse_dots(a: *mem.Arena, path: str) -> str {
    let (out, out_error) = mem.alloc[u8](a, path.len + 1usize)
    if out_error != ok { ret path }
    var starts: [256]usize = zero
    var depth = 0usize
    var root_depth = 0usize
    var n = 0usize
    var at = 0usize
    while at <= path.len {
        var end = at
        while end < path.len && path[end] != 47u8 && path[end] != 92u8 { end += 1usize }
        let segment = path[at..end]
        let dot = segment.len == 1usize && segment[0usize] == 46u8
        let dotdot = segment.len == 2usize && segment[0usize] == 46u8 && segment[1usize] == 46u8
        var keep = !dot && !dotdot
        if at == 0usize && (segment.len == 0usize || segment[segment.len - 1usize] == 58u8) { root_depth = 1usize }
        if dotdot && depth > root_depth {
            depth = depth - 1usize
            n = starts[depth]
        }
        if keep {
            if depth == starts.len { ret path }
            starts[depth] = n
            if at != 0usize {
                out[n] = path[at - 1usize]
                n += 1usize
            }
            n = nptest_append(out, n, segment)
            depth += 1usize
        }
        at = end + 1usize
    }
    ret out[0usize..n]
}

fn fmt_command(a: *mem.Arena, args: []str) -> err {
    let path = fmt_identity(args)
    let (text, load_error) = operand_text(a, args[2usize])
    if load_error != ok {
        var report = json_sink()
        ret unreadable_operand(&report, "fmt", "{\"diagnostics\":1}")
    }
    let (fmt_exit, fmt_error) = tool.fmt_json(a, text, path)
    if fmt_error != ok { ret fmt_error }
    if fmt_exit != 0usize { os.exit(i32(fmt_exit)) }
    ret ok
}

fn fmt_plain_command(a: *mem.Arena, args: []str) -> err {
    let path = fmt_identity(args)
    let (text, load_error) = operand_text(a, args[2usize])
    if load_error != ok {
        var report = stderr_sink()
        try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read")
        os.exit(2i32)
        ret ok
    }
    let (plain_exit, plain_error) = tool.fmt_plain(a, text, path)
    if plain_error != ok { ret plain_error }
    if plain_exit != 0usize { os.exit(i32(plain_exit)) }
    ret ok
}

// The file formatted in place (D295): nothing written when it is canonical already,
// nothing on stdout either way; a refusal is the human lines on stderr and exit 1.
fn fmt_write_command(a: *mem.Arena, args: []str, file: str) -> err {
    let exit_code = fmt_write(a, file, fmt_identity(args))
    if exit_code != 0usize { os.exit(i32(exit_code)) }
    ret ok
}

// One file's in-place format: 0 when it is canonical now, 1 when refused, 2 when it
// could not be read or written (said on stderr).
fn fmt_write(a: *mem.Arena, file: str, path: str) -> usize {
    let (text, load_error) = source.load(a, file)
    if load_error != ok {
        var report = stderr_sink()
        let said = emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read")
        ret 2usize
    }
    let (formatted, exit_code, text_error) = tool.fmt_plain_text(a, text, path)
    if text_error != ok { ret 2usize }
    if exit_code != 0usize { ret exit_code }
    if same(formatted, text) { ret 0usize }
    let (bytes, bytes_error) = mem.alloc[u8](a, formatted.len)
    if bytes_error != ok { ret 2usize }
    let count = nptest_append(bytes, 0usize, formatted)
    if save_bytes(a, file, bytes[0usize..count]) != ok {
        var report = stderr_sink()
        let said = emit_command_diagnostic(&report, "E-CLI-9999", "the operand could not be written")
        ret 2usize
    }
    ret 0usize
}

// Every `.e` under the project's `src/` and `lib/`, in byte order (D295): `--write`
// formats each in place; `--check` writes nothing and names each file that is not
// canonical as an E-FORMAT-0001 line on stderr, exiting 1 when any is.
// With `--json` (T006) the stream is the header, an E-FORMAT-0001 diagnostic for each file
// `--check` finds not canonical -- at its first differing byte, under the file's project
// identity -- or an E-SYNTAX-9999 for one that does not parse, and a result counting the
// modules and the files found wanting; `--write --json` is the header and that result.
fn fmt_project_command(a: *mem.Arena, args: []str) -> err {
    let checking = same(args[3usize], "--check")
    let json = args.len == 5usize && same(args[4usize], "--json")
    var stream = json_sink()
    if json { try write_all(&stream, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"fmt\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n") }
    var flagged = 0usize
    let (paths, paths_error) = mem.alloc[str](a, 4096usize)
    if paths_error != ok { ret paths_error }
    let (rels, rels_error) = mem.alloc[str](a, 4096usize)
    if rels_error != ok { ret rels_error }
    var count = 0usize
    var root_at = 0usize
    while root_at < 2usize {
        var leaf = "src"
        if root_at == 1usize { leaf = "lib" }
        let (dir, dir_error) = nptest_join(a, args[2usize], leaf)
        if dir_error != ok { ret dir_error }
        // A root the project does not have is simply empty.
        let (probe, probe_error) = os.readdir(a, dir)
        if probe_error == ok { try walk_sources(a, dir, leaf, paths, rels, &count) }
        root_at += 1usize
    }
    var worst = 0usize
    var at = 0usize
    while at < count {
        if checking {
            let (text, load_error) = source.load(a, paths[at])
            if load_error != ok { ret load_error }
            if json {
                let verdict = fmt_project_check_record(a, &stream, text, rels[at])
                if verdict != 0usize { flagged += 1usize }
                if verdict > worst { worst = verdict }
            } else {
                let (formatted, exit_code, text_error) = tool.fmt_plain_text(a, text, rels[at])
                if text_error != ok { ret text_error }
                var verdict = exit_code
                if verdict == 0usize && !same(formatted, text) {
                    try stderr_text(rels[at])
                    try stderr_text(": error[E-FORMAT-0001]: source is not in canonical layout\n")
                    verdict = 1usize
                }
                if verdict > worst { worst = verdict }
            }
        } else {
            let verdict = fmt_write(a, paths[at], rels[at])
            if verdict > worst { worst = verdict }
        }
        at += 1usize
    }
    if json {
        if worst == 0usize { try write_all(&stream, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"diagnostics\":0,\"modules\":") } else {
            try write_all(&stream, "{\"record\":\"result\",\"ok\":false,\"exit_code\":")
            try write_usize(&stream, worst)
            try write_all(&stream, ",\"data\":{\"diagnostics\":")
            try write_usize(&stream, flagged)
            try write_all(&stream, ",\"modules\":")
        }
        try write_usize(&stream, count)
        try write_all(&stream, "}}\n")
    }
    if worst != 0usize { os.exit(i32(worst)) }
    ret ok
}

// One project file under `fmt --check --json` (T006): nothing when it is canonical, else
// its diagnostic, at the first byte the canonical text differs from it, or at its start
// when it does not parse; the verdict is 0, 1 or 2 as `fmt-file`'s exit code.
fn fmt_project_check_record(a: *mem.Arena, stream: *Sink, text: str, rel: str) -> usize {
    let (root, relative) = project_identity(rel)
    let (formatted, format_error) = tool.format_source(a, text)
    var code = "E-FORMAT-0001"
    var message = "source is not in canonical layout"
    var first = 0usize
    if format_error != ok {
        code = "E-SYNTAX-9999"
        message = "the module does not parse, so it has no canonical layout"
    } else {
        if same(formatted, text) { ret 0usize }
        while first < text.len && first < formatted.len && text[first] == formatted[first] { first += 1usize }
    }
    var line = 1usize
    var column = 1usize
    var scan = 0usize
    while scan < first {
        if text[scan] == 10u8 {
            line += 1usize
            column = 1usize
        } else {
            column += 1usize
        }
        scan += 1usize
    }
    let written = fmt_project_diagnostic(stream, code, message, root, relative, first, line, column)
    ret 1usize
}

fn fmt_project_diagnostic(stream: *Sink, code: str, message: str, root: str, relative: str, byte_at: usize, line: usize, column: usize) -> err {
    try write_all(stream, "{\"record\":\"diagnostic\",\"severity\":\"error\",\"code\":\"")
    try write_all(stream, code)
    try write_all(stream, "\",\"message\":")
    try write_json_string(stream, message)
    try write_all(stream, ",\"span\":{\"source\":{\"root\":\"")
    try write_all(stream, root)
    try write_all(stream, "\",\"path\":")
    try write_json_string(stream, relative)
    try write_all(stream, "},\"byte_start\":")
    try write_usize(stream, byte_at)
    try write_all(stream, ",\"byte_end\":")
    try write_usize(stream, byte_at)
    try write_all(stream, ",\"line\":")
    try write_usize(stream, line)
    try write_all(stream, ",\"column\":")
    try write_usize(stream, column)
    try write_all(stream, ",\"end_line\":")
    try write_usize(stream, line)
    try write_all(stream, ",\"end_column\":")
    try write_usize(stream, column)
    try write_all(stream, ",\"column_utf16\":")
    try write_usize(stream, column)
    try write_all(stream, ",\"end_column_utf16\":")
    try write_usize(stream, column)
    ret write_all(stream, "},\"parent\":null,\"related\":[],\"fixes\":[]}\n")
}

fn fmt_check_command(a: *mem.Arena, args: []str) -> err {
    let path = fmt_identity(args)
    let (text, load_error) = operand_text(a, args[2usize])
    if load_error != ok {
        var report = json_sink()
        ret unreadable_operand(&report, "fmt", "{\"diagnostics\":1}")
    }
    let (check_exit, check_error) = tool.fmt_check_json(a, text, path)
    if check_error != ok { ret check_error }
    if check_exit != 0usize { os.exit(i32(check_exit)) }
    ret ok
}

// What the checker settled in the operand (T009): each protocol and iterator call, as
// a compiler-origin reference. The check is partial, so a body that does not check
// leaves only its own calls out, and the index stands whatever the check says.
fn index_compiler_references(a: *mem.Arena, loaded: *graph.Graph, resolver: *resolve.Resolver, report: *Sink) -> ([]tool.CompilerRef, err) {
    var none: []tool.CompilerRef = zero
    var checker: check.Checker = zero
    let init_error = init_cli_checker(a, &checker, loaded, report)
    if init_error != ok { ret (none, init_error) }
    checker.arena = a
    let (explains, explains_error) = mem.alloc[check.Explain](a, 524288usize)
    if explains_error != ok { ret (none, explains_error) }
    checker.explains = explains
    let (failed, failed_error) = mem.alloc[bool](a, checker.functions.len)
    if failed_error != ok { ret (none, failed_error) }
    // An allocation is not cleared: nothing has failed yet.
    var clearing = 0usize
    while clearing < failed.len {
        failed[clearing] = false
        clearing += 1usize
    }
    let partial_error = check.run_partial(&checker, resolver, loaded, failed)
    if partial_error == mem.Exhausted { ret (none, partial_error) }
    let (compiler, compiler_error) = tool.compiler_references(a, &checker, loaded, 0usize)
    ret (compiler, compiler_error)
}

fn index_command(a: *mem.Arena, args: []str) -> err {
    var report = stderr_sink()
    var absolute_path = ""
    if args.len == 8usize { absolute_path = absolute_operand(a, args[2usize]) }
    report.json = true
    report.file = os.stdout()
    // The header, held until the first record (D521): a module that does not parse
    // is reported by the loader, before the command has written anything.
    report.pending_header = "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"index\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n"
    var loaded: graph.Graph = zero
    try init_cli_graph(a, &loaded)
    // `-` is stdin under the `--path` identity (D488), as `tokens` and `parse` have
    // it (D289): the text is read here and the loader takes it as the root's.
    var operand = args[2usize]
    if same(operand, "-") {
        if args.len != 9usize { ret tool_usage() }
        let (piped, piped_error) = operand_text(a, "-")
        if piped_error != ok {
            try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read")
            try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"symbols\":0,\"references\":0}}\n")
            os.exit(2i32)
            ret ok
        }
        loaded.root_text = piped
        loaded.root_text_given = true
        operand = args[8usize]
    }
    let load_error = load_graph(a, &report, &loaded, operand, args[3usize], args[4usize], args[5usize])
    if load_error != ok {
        if load_error == mem.Exhausted { ret exhausted_diagnostic(&report) }
        try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read as a module")
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"symbols\":0,\"references\":0}}\n")
        os.exit(2i32)
        ret ok
    }
    var resolver: resolve.Resolver = zero
    try init_cli_resolver(a, &resolver, &loaded, &report)
    let resolve_error = resolve.collect(&resolver, &loaded)
    if resolve_error != ok {
        try print_resolve_diagnostic(&report, &loaded, &resolver, resolve_error)
        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":1,\"data\":{\"symbols\":0,\"references\":0}}\n")
        os.exit(1i32)
        ret ok
    }
    var identity = basename(args[2usize])
    if args.len == 9usize { identity = args[8usize] }
    // A toolchain module indexed under `index --all` (T009) is under its own root.
    var identity_root = "operand"
    if args.len == 9usize && same(args[7usize], "--toolchain-path") { identity_root = "toolchain-lib" }
    if args.len == 9usize && same(args[7usize], "--project-path") {
        let (project_root_name, project_relative) = project_identity(args[8usize])
        identity_root = project_root_name
        identity = project_relative
    }
    let (compiler, compiler_error) = index_compiler_references(a, &loaded, &resolver, &report)
    if compiler_error != ok { ret compiler_error }
    // The index writes its own header: the held one is dropped.
    report.pending_header = ""
    let (index_exit, index_error) = tool.index_json(a, identity_root, identity, loaded.modules[0usize].text, loaded.modules[0usize].name, 0usize, resolver.symbols[0usize..resolver.count], resolver.count, absolute_path, compiler)
    if index_error != ok { ret index_error }
    if index_exit != 0usize { os.exit(i32(index_exit)) }
    ret ok
}

// docs/tooling.md section 4: `tokens|parse [--json] [--path VIRTUAL.e] FILE` (D227),
// its own function since the bootstrap caps a function's locals.
fn tool_command(a: *mem.Arena, args: []str) -> err {
    var report = stderr_sink()
    let parsing = same(args[1usize], "parse")
    var json = false
    var virtual_path = ""
    var has_virtual = false
    var file = ""
    var has_file = false
    var absolute = false
    var at = 2usize
    while at < args.len {
        if same(args[at], "--json") {
            json = true
        } else {
            if same(args[at], "--absolute-paths") {
                absolute = true
            } else {
                if same(args[at], "--path") && at + 1usize < args.len {
                    virtual_path = args[at + 1usize]
                    has_virtual = true
                    at += 1usize
                } else {
                    if has_file {
                        has_file = false
                        break
                    }
                    file = args[at]
                    has_file = true
                }
            }
        }
        at += 1usize
    }
    var absolute_path = ""
    if absolute { absolute_path = absolute_operand(a, file) }
    // `-` is stdin, and then `--path` is its identity and required (section 4, D289).
    if !has_file || (same(file, "-") && !has_virtual) { ret tool_usage() }
    let (text, load_error) = operand_text(a, file)
    if load_error != ok {
        if !json { ret load_error }
        var envelope = json_sink()
        if parsing { ret unreadable_operand(&envelope, "parse", "{\"tokens\":0,\"diagnostics\":1}") }
        ret unreadable_operand(&envelope, "tokens", "{\"tokens\":0,\"diagnostics\":1}")
    }
    var path = virtual_path
    if !has_virtual { path = basename(file) }
    if json {
        var exit_code = 0usize
        if parsing {
            let (parse_exit, parse_error) = tool.parse_json(a, "operand", path, text, absolute_path)
            if parse_error != ok { ret parse_error }
            exit_code = parse_exit
        } else {
            let (tokens_exit, tokens_error) = tool.tokens_json(a, "operand", path, text, absolute_path)
            if tokens_error != ok { ret tokens_error }
            exit_code = tokens_exit
        }
        if exit_code != 0usize { os.exit(i32(exit_code)) }
        ret ok
    }
    if parsing {
        let parse_error = validate_cli_parse(a, &report, file, text)
        if parse_error != ok { ret parse_error }
        try io.print("parse file ok\n")
        ret ok
    }
    var scanner = lex.init(text)
    while true {
        let token = lex.next(&scanner)
        try io.print(tool.kind_name(token.kind))
        if token.kind != .Newline && token.kind != .Eof {
            try io.print(" ")
            try io.print(lex.token_text(text, token))
        }
        try io.print("\n")
        if token.kind == .Eof { break }
    }
    ret ok
}

fn same(a: str, b: str) -> bool {
    if a.len != b.len { ret false }
    var i = 0usize
    while i < a.len {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

fn validate_cli_parse(a: *mem.Arena, report: *Sink, path: str, text: str) -> err {
    // The CLI supplies explicit storage; parser lists have no separate caps.
    let (nodes, nodes_error) = mem.alloc[syntax.Node](a, 4096usize)
    if nodes_error != ok { ret nodes_error }
    let (children, children_error) = mem.alloc[u32](a, 65536usize)
    if children_error != ok { ret children_error }
    var tree: parse.Tree = zero
    try parse.init_tree(&tree, nodes, children)
    let parse_error = parse.parse(&tree, text)
    if parse_error != ok && tree.has_failure {
        try print_parse_failure(report, path, text, tree.failure_token, tree.failure_reserved_name, tree.failure_too_deep, tree.failure_expected)
        os.exit(1i32)
    }
    ret parse_error
}

fn init_cli_graph(a: *mem.Arena, loaded: *graph.Graph) -> err {
    // Modules and imports are the two pools that exist before anything is measured
    // (D306); the tree pool starts small and grows to the largest module as it loads.
    let (overlay_paths, overlay_paths_error) = mem.alloc[str](a, 64usize)
    if overlay_paths_error != ok { ret overlay_paths_error }
    let (overlay_texts, overlay_texts_error) = mem.alloc[str](a, 64usize)
    if overlay_texts_error != ok { ret overlay_texts_error }
    loaded.overlay_paths = overlay_paths
    loaded.overlay_texts = overlay_texts
    let (modules, modules_error) = mem.alloc[graph.Module](a, 8192usize)
    if modules_error != ok { ret modules_error }
    let (imports, imports_error) = mem.alloc[graph.Import](a, 262144usize)
    if imports_error != ok { ret imports_error }
    let (nodes, nodes_error) = mem.alloc[syntax.Node](a, 4096usize)
    if nodes_error != ok { ret nodes_error }
    let (children, children_error) = mem.alloc[u32](a, 16384usize)
    if children_error != ok { ret children_error }
    try graph.init(loaded, modules, imports, nodes, children)
    // Dependency order (D304), one slot per module.
    let (order, order_error) = mem.alloc[usize](a, modules.len)
    if order_error != ok { ret order_error }
    graph.set_order(loaded, order)
    ret ok
}

fn init_cli_resolver(a: *mem.Arena, resolver: *resolve.Resolver, loaded: *graph.Graph, report: *Sink) -> err {
    let total = loaded.total_bytes
    let largest = loaded.largest_bytes
    let (symbols, symbols_error) = mem.alloc[resolve.Symbol](a, sized(4096usize, total, 64usize))
    if symbols_error != ok { ret symbols_error }
    report.build.pools[stats.POOL_SYMBOLS] = symbols.len
    // The largest module, `check.e`, needs between 65536 and 69632 tokens, measured
    // by bisecting this until resolution reports `resolve.Capacity`. 131072 keeps
    // about twice that; `MAX_TOKENS` in the bootstrap is the same number for the same
    // reason.
    let (tokens, tokens_error) = mem.alloc[lex.Token](a, sized(4096usize, largest, 3usize))
    if tokens_error != ok { ret tokens_error }
    report.build.pools[stats.POOL_RESOLVER_TOKENS] = tokens.len
    let (locals, locals_error) = mem.alloc[resolve.Local](a, sized(16384usize, largest, 16usize))
    if locals_error != ok { ret locals_error }
    report.build.pools[stats.POOL_RESOLVER_LOCALS] = locals.len
    try resolve.init(resolver, symbols, tokens, locals)
    // The name index (D303): four entries per symbol covers the doubling regions.
    let (entries, entries_error) = mem.alloc[lookup.Entry](a, symbols.len * 4usize)
    if entries_error != ok { ret entries_error }
    report.build.pools[stats.POOL_RESOLVER_INDEX] = entries.len
    ret resolve.attach_index(resolver, entries)
}

fn init_cli_checker(a: *mem.Arena, checker: *check.Checker, loaded: *graph.Graph, report: *Sink) -> err {
    let total = loaded.total_bytes
    let largest = loaded.largest_bytes
    let (functions, functions_error) = mem.alloc[check.Function](a, sized(4096usize, total, 128usize))
    if functions_error != ok { ret functions_error }
    report.build.pools[stats.POOL_FUNCTIONS] = functions.len
    let (function_generics, function_generics_error) = mem.alloc[check.FunctionGeneric](a, sized(4096usize, total, 128usize))
    if function_generics_error != ok { ret function_generics_error }
    let (parameters, parameters_error) = mem.alloc[check.Parameter](a, sized(8192usize, total, 64usize))
    if parameters_error != ok { ret parameters_error }
    report.build.pools[stats.POOL_PARAMETERS] = parameters.len
    let (return_types, return_types_error) = mem.alloc[check.Type](a, sized(65536usize, total, 64usize))
    if return_types_error != ok { ret return_types_error }
    report.build.pools[stats.POOL_RETURN_TYPES] = return_types.len
    let (comptime_parameters, comptime_parameters_error) = mem.alloc[check.ComptimeParameter](a, sized(1024usize, total, 1024usize))
    if comptime_parameters_error != ok { ret comptime_parameters_error }
    report.build.pools[stats.POOL_COMPTIME_PARAMETERS] = comptime_parameters.len
    let (generic_arguments, generic_arguments_error) = mem.alloc[check.GenericArgument](a, sized(4096usize, total, 256usize))
    if generic_arguments_error != ok { ret generic_arguments_error }
    report.build.pools[stats.POOL_GENERIC_ARGUMENTS] = generic_arguments.len
    let (aggregates, aggregates_error) = mem.alloc[check.Aggregate](a, sized(4096usize, total, 256usize))
    if aggregates_error != ok { ret aggregates_error }
    report.build.pools[stats.POOL_AGGREGATES] = aggregates.len
    let (aggregate_fields, aggregate_fields_error) = mem.alloc[check.AggregateField](a, sized(8192usize, total, 128usize))
    if aggregate_fields_error != ok { ret aggregate_fields_error }
    report.build.pools[stats.POOL_AGGREGATE_FIELDS] = aggregate_fields.len
    let (checked_switches, checked_switches_error) = mem.alloc[check.CheckedSwitch](a, sized(4096usize, total, 256usize))
    if checked_switches_error != ok { ret checked_switches_error }
    report.build.pools[stats.POOL_CHECKED_SWITCHES] = checked_switches.len
    let (function_signatures, function_signatures_error) = mem.alloc[check.FunctionSignature](a, sized(4096usize, total, 128usize))
    if function_signatures_error != ok { ret function_signatures_error }
    let (tokens, tokens_error) = mem.alloc[lex.Token](a, sized(4096usize, largest, 3usize))
    if tokens_error != ok { ret tokens_error }
    report.build.pools[stats.POOL_CHECKER_TOKENS] = tokens.len
    let (locals, locals_error) = mem.alloc[check.Local](a, sized(16384usize, largest, 16usize))
    if locals_error != ok { ret locals_error }
    report.build.pools[stats.POOL_CHECKER_LOCALS] = locals.len
    let (resources, resources_error) = mem.alloc[check.Resource](a, locals.len)
    if resources_error != ok { ret resources_error }
    let (types, types_error) = mem.alloc[check.Type](a, sized(65536usize, total, 64usize))
    if types_error != ok { ret types_error }
    report.build.pools[stats.POOL_TYPES] = types.len
    let (aliases, aliases_error) = mem.alloc[check.Alias](a, sized(4096usize, total, 256usize))
    if aliases_error != ok { ret aliases_error }
    report.build.pools[stats.POOL_ALIASES] = aliases.len
    let (constants, constants_error) = mem.alloc[check.Constant](a, sized(4096usize, total, 256usize))
    if constants_error != ok { ret constants_error }
    report.build.pools[stats.POOL_CONSTANTS] = constants.len
    // Module-scope `var`s. Small on purpose: the whole point of the surface is that ambient
    // mutable state is rare, and a program that wants hundreds of them wants a struct instead.
    let (globals, globals_error) = mem.alloc[check.Global](a, sized(256usize, total, 1024usize))
    if globals_error != ok { ret globals_error }
    report.build.pools[stats.POOL_GLOBALS] = globals.len
    let (constant_exprs, constant_exprs_error) = mem.alloc[check.ConstantExpr](a, sized(32768usize, total, 256usize))
    if constant_exprs_error != ok { ret constant_exprs_error }
    report.build.pools[stats.POOL_CONSTANT_EXPRS] = constant_exprs.len
    let (diagnostics, diagnostics_error) = mem.alloc[check.Diagnostic](a, sized(4096usize, total, 4096usize))
    if diagnostics_error != ok { ret diagnostics_error }
    report.build.pools[stats.POOL_DIAGNOSTICS] = diagnostics.len
    try check.init(checker, functions, parameters, return_types, tokens, locals, resources, types, aliases, constants, globals, constant_exprs, diagnostics)
    let (call_cache, call_cache_error) = mem.alloc[check.CallCacheEntry](a, 4096usize)
    if call_cache_error != ok { ret call_cache_error }
    checker.call_cache = call_cache
    let (expr_cache, expr_cache_error) = mem.alloc[check.ExprCacheEntry](a, 16384usize)
    if expr_cache_error != ok { ret expr_cache_error }
    checker.expr_cache = expr_cache
    try check.init_generics(checker, function_generics, comptime_parameters, generic_arguments)
    try check.init_aggregates(checker, aggregates, aggregate_fields)
    try check.init_control(checker, checked_switches, function_signatures)
    // The declaration index (D303): the five named tables, four entries per row.
    let (entries, entries_error) = mem.alloc[lookup.Entry](a, (functions.len + aggregates.len + aliases.len + constants.len + globals.len) * 4usize)
    if entries_error != ok { ret entries_error }
    report.build.pools[stats.POOL_CHECKER_INDEX] = entries.len
    // The writer's spans (D320): nine tables, a first and an end per module, zeroed
    // since a debug build's allocation is filled.
    let (spans, spans_error) = mem.alloc[usize](a, em.span_tables() * loaded.count * 2usize)
    if spans_error != ok { ret spans_error }
    var span_at = 0usize
    while span_at < spans.len {
        spans[span_at] = 0usize
        span_at += 1usize
    }
    checker.writer_spans = spans
    let (body_hashes, body_hashes_error) = mem.alloc[usize](a, functions.len)
    if body_hashes_error != ok { ret body_hashes_error }
    try clear_usizes(body_hashes)
    checker.body_hashes = body_hashes
    ret check.attach_index(checker, entries)
}

fn clear_usizes(values: []usize) -> err {
    var at = 0usize
    while at < values.len {
        values[at] = 0usize
        at += 1usize
    }
    ret ok
}

// The inlining oracle's builder (D207): the short functions of every module, which the
// source filter keeps to a few instructions each, so a tenth of the program's tables.
// An oracle lowers every candidate function before it knows which are short enough to
// inline (D207), so its pools are the main builder's sizes (D308).
fn init_oracle_nir(a: *mem.Arena, builder: *nir.Builder, signatures: *nir.Signatures, signature_type_capacity: usize, total: usize) -> err {
    // An oracle keeps a body of at most the cap per entry and drops the rest as it
    // goes (D310), so its pools follow the entry table, not the program (D313): sized
    // like the builder's, the two oracles were two thirds of a two-million-line
    // release build's arena. The function table is the entries plus the one being
    // lowered; the rest is the cap's worth per entry, with room to spare.
    let (functions, functions_error) = mem.alloc[nir.Function](a, sized(4096usize, total, 128usize) + 1usize)
    if functions_error != ok { ret functions_error }
    let (blocks, blocks_error) = mem.alloc[nir.Block](a, sized(16384usize, total, 256usize))
    if blocks_error != ok { ret blocks_error }
    let (instructions, instructions_error) = mem.alloc[nir.Instruction](a, sized(65536usize, total, 64usize))
    if instructions_error != ok { ret instructions_error }
    let (operands, operands_error) = mem.alloc[usize](a, sized(262144usize, total, 16usize))
    if operands_error != ok { ret operands_error }
    let (function_refs, function_refs_error) = mem.alloc[nir.FunctionRef](a, sized(8192usize, total, 128usize))
    if function_refs_error != ok { ret function_refs_error }
    let (strings, strings_error) = mem.alloc[nir.StringConstant](a, sized(8192usize, total, 256usize))
    if strings_error != ok { ret strings_error }
    try nir.init(builder, functions, blocks, instructions, operands, function_refs, strings)
    let (global_data, global_data_error) = mem.alloc[nir.GlobalData](a, sized(256usize, total, 1024usize))
    if global_data_error != ok { ret global_data_error }
    try nir.init_globals(builder, global_data)
    // One per oracle function, as the main builder sizes its own (D308): a table smaller
    // than the function table fails every function past its end as invalid control flow.
    let (signature_entries, signature_entries_error) = mem.alloc[nir.Signature](a, functions.len)
    if signature_entries_error != ok { ret signature_entries_error }
    var type_capacity = signature_type_capacity
    if type_capacity == 0usize { type_capacity = 1usize }
    let (signature_types, signature_types_error) = mem.alloc[check.Type](a, type_capacity)
    if signature_types_error != ok { ret signature_types_error }
    // The explanations' storage (D408): reserved, touched only under `--explain`.
    let (explain_bytes, explain_error) = mem.alloc[u8](a, sized(65536usize, total, 4usize))
    if explain_error != ok { ret explain_error }
    builder.explain_bytes = explain_bytes
    builder.explain_count = 0usize
    builder.explain_overflow = false
    ret nir.init_signatures(signatures, signature_entries, signature_types)
}

type BarrierOracle = struct {
    builder: *nir.Builder,
    signatures: *nir.Signatures,
    entries: []nir.InlineEntry,
    count: usize,
}

// Copy just the device helpers on a path to a barrier until no such call
// remains. Ordinary debug calls stay real calls; release keeps its usual
// two-pass oracle separately.
fn build_barrier_oracle(a: *mem.Arena, checker: *check.Checker, loaded: *graph.Graph, bindings: []lower.Binding, reachable: []bool, cpu_level: usize, release: bool, every: bool) -> (BarrierOracle, err) {
    var current: BarrierOracle = zero
    var pass = 0usize
    while true {
        if pass != 0usize && pass >= current.count {
            // Device code that calls itself has no flat body; its kernel gets no copy.
            if every {
                current.count = 0usize
                ret (current, ok)
            }
            ret (current, lower.BarrierInlineCycle)
        }
        let previous = current
        let (builders, builder_error) = mem.alloc[nir.Builder](a, 1usize)
        if builder_error != ok { ret (current, builder_error) }
        var fresh_builder: nir.Builder = zero
        builders[0usize] = fresh_builder
        let (signature_storage, signature_error) = mem.alloc[nir.Signatures](a, 1usize)
        if signature_error != ok { ret (current, signature_error) }
        var fresh_signatures: nir.Signatures = zero
        signature_storage[0usize] = fresh_signatures
        current.builder = &builders[0usize]
        current.signatures = &signature_storage[0usize]
        let init_error = init_oracle_nir(a, current.builder, current.signatures, checker.parameter_count + checker.return_type_count + 1usize, loaded.total_bytes)
        if init_error != ok { ret (current, init_error) }
        current.builder.barrier_oracle = true
        current.builder.barrier_reachable = reachable
        current.builder.release = release
        current.builder.cpu_level = cpu_level
        if pass != 0usize {
            current.builder.oracle = previous.builder
            current.builder.oracle_signatures = previous.signatures
            current.builder.has_oracle = true
            current.builder.inline_only_mandatory = true
            current.builder.inline_entries = previous.entries
            current.builder.inline_entry_count = previous.count
            let (inlined, inlined_error) = mem.alloc[nir.InlinedRef](a, sized(8192usize, loaded.total_bytes, 64usize))
            if inlined_error != ok { ret (current, inlined_error) }
            current.builder.inlined = inlined
        }
        let (entries, entries_error) = mem.alloc[nir.InlineEntry](a, sized(4096usize, loaded.total_bytes, 128usize))
        if entries_error != ok { ret (current, entries_error) }
        current.entries = entries
        current.count = 0usize
        let build_error = lower.build_inline_oracle(checker, loaded, current.builder, current.signatures, bindings, entries, &current.count)
        if build_error != ok { ret (current, build_error) }
        let (marked, pending) = lower.mark_barrier_entries(entries, current.count, every)
        if marked == 0usize && !every { ret (current, lower.HelperInlineMissing) }
        if !pending { ret (current, ok) }
        pass += 1usize
    }
}

// A generic instance's cost (D453, H06): the template's name, which instance of
// it, its NIR instructions and the bytes its code came to, appended to the
// builder's explanations for the flush after the lowering.
fn explain_instance_cost(builder: *nir.Builder, function_at: usize, bytes: usize) {
    let function = builder.functions[function_at]
    if builder.explain_json {
        lower.explain_append(builder, "{\"record\":\"instance-cost\",\"symbol\":\"")
        lower.explain_append(builder, function.module_name)
        lower.explain_append(builder, ".")
        lower.explain_append(builder, function.name)
        lower.explain_append(builder, "\",\"instance\":")
        explain_append_decimal(builder, function.instance)
        lower.explain_append(builder, ",\"instructions\":")
        explain_append_decimal(builder, function.instruction_count)
        lower.explain_append(builder, ",\"bytes\":")
        explain_append_decimal(builder, bytes)
        lower.explain_append(builder, "}\n")
    } else {
        lower.explain_append(builder, "instance: ")
        lower.explain_append(builder, function.module_name)
        lower.explain_append(builder, ".")
        lower.explain_append(builder, function.name)
        lower.explain_append(builder, " #")
        explain_append_decimal(builder, function.instance)
        lower.explain_append(builder, ": ")
        explain_append_decimal(builder, function.instruction_count)
        lower.explain_append(builder, " instructions, ")
        explain_append_decimal(builder, bytes)
        lower.explain_append(builder, " bytes\n")
    }
}

fn explain_append_decimal(builder: *nir.Builder, value: usize) {
    var digits: [24]u8 = zero
    var at = digits.len
    var rest = value
    if rest == 0usize {
        at = at - 1usize
        digits[at] = 48u8
    }
    while rest > 0usize {
        at = at - 1usize
        digits[at] = 48u8 + u8(rest % 10usize)
        rest = rest / 10usize
    }
    lower.explain_append(builder, digits[at..digits.len])
}

// The explanations an oracle gathered (D408), written where they belong: the JSON
// stream's records to stdout under `--json`, the text lines to stderr otherwise.
fn flush_explanations(report: *Sink, oracle: *nir.Builder) -> err {
    if !oracle.explain || oracle.explain_count == 0usize { ret ok }
    if oracle.explain_json {
        try write_all(report, oracle.explain_bytes[0usize..oracle.explain_count])
    } else {
        try stderr_text(oracle.explain_bytes[0usize..oracle.explain_count])
    }
    if oracle.explain_overflow {
        if oracle.explain_json { try write_all(report, "{\"record\":\"inline\",\"symbol\":\"\",\"decision\":\"truncated\",\"reason\":\"the explanations outgrew their storage; the rest went unexplained\",\"pass\":1}\n") } else { try stderr_text("inline: (truncated: the explanations outgrew their storage)\n") }
    }
    oracle.explain_count = 0usize
    oracle.explain_overflow = false
    ret ok
}

// (D1520, H20) The allocations of the functions from `first` on: each call of the
// runtime's arena allocation, as `mem.alloc` lowers to, one site however often it
// runs. An inlined copy of a function that allocates is a site of its own.
fn allocation_sites(builder: *nir.Builder, first: usize) -> usize {
    var sites = 0usize
    var function_at = first
    while function_at < builder.function_count {
        let function = builder.functions[function_at]
        var at = function.first_instruction
        while at < function.first_instruction + function.instruction_count {
            let instruction = builder.instructions[at]
            if instruction.opcode == .Call && instruction.immediate < builder.function_ref_count {
                let name = builder.function_refs[instruction.immediate].name
                if same(name, "neper_mem_alloc") || same(name, "neper_mem_alloc_fill") { sites += 1usize }
            }
            at += 1usize
        }
        function_at += 1usize
    }
    ret sites
}

// (D1520, H20) A transformation the compiler does not have is said to be
// unavailable rather than left unmentioned: there is no vectorizer (automatic
// vectorisation is not scheduled), and `Vec` and `Mask` lower lane by lane.
fn explain_unavailable(report: *Sink, json: bool) -> err {
    if json { ret write_all(report, "{\"record\":\"transformation\",\"name\":\"vectorize\",\"decision\":\"unavailable\",\"reason\":\"no vectorizer: automatic vectorisation is not scheduled, and Vec and Mask lower lane by lane\"}\n") }
    ret stderr_text("transformation: vectorize unavailable (no vectorizer: automatic vectorisation is not scheduled, and Vec and Mask lower lane by lane)\n")
}

// What the body pools are sized from (D314): the largest module when they hold one
// module at a time, the program when they hold it whole.
fn body_bytes_of(loaded: *graph.Graph, per_module: bool) -> usize {
    if per_module { ret loaded.largest_bytes }
    ret loaded.total_bytes
}

fn init_cli_nir(a: *mem.Arena, builder: *nir.Builder, signatures: *nir.Signatures, signature_type_capacity: usize, loaded: *graph.Graph, report: *Sink, body_bytes: usize, scale: usize, debug: bool) -> err {
    // Every module carries its own copy of the generic instances it uses, so the
    // NIR function count scales with instantiation sites, not with declarations.
    //
    // One tier for every program (D302). There were two, a sixteenth of this for any
    // program under 257 functions, which an application cannot opt out of and which an
    // 880-check fixture overran. The root arena is reserved and committed as it is
    // touched (D133), so a pool a small program fills a tenth of costs a tenth; the
    // gate saved address space, not memory.
    // ponytail: fixed pools, sized for the compiler itself; growable pools when a
    // program past half a million instructions exists.
    // The bases divided by `scale` (D325): one for the whole-program builders, four
    // for a lowering worker's, which holds one module's bodies at a time and sits
    // beside seven others, and sixty-four for the executable path's own, which lowers
    // nothing and is replaced by the assembled program.
    let total = loaded.total_bytes
    let function_capacity = sized(16384usize / scale, total, 128usize)
    let block_capacity = sized(65536usize / scale, body_bytes, 16usize)
    let instruction_capacity = sized(262144usize / scale, body_bytes, 4usize)
    let operand_capacity = sized(1048576usize / scale, body_bytes, 4usize)
    let (functions, functions_error) = mem.alloc[nir.Function](a, function_capacity)
    if functions_error != ok { ret functions_error }
    report.build.pools[stats.POOL_NIR_FUNCTIONS] = functions.len
    let (blocks, blocks_error) = mem.alloc[nir.Block](a, block_capacity)
    if blocks_error != ok { ret blocks_error }
    report.build.pools[stats.POOL_NIR_BLOCKS] = blocks.len
    let (instructions, instructions_error) = mem.alloc[nir.Instruction](a, instruction_capacity)
    if instructions_error != ok { ret instructions_error }
    report.build.pools[stats.POOL_NIR_INSTRUCTIONS] = instructions.len
    let (operands, operands_error) = mem.alloc[usize](a, operand_capacity)
    if operands_error != ok { ret operands_error }
    report.build.pools[stats.POOL_NIR_OPERANDS] = operands.len
    // The verifier's scratch (D342): two words per value and eight per block of the
    // largest function the pools hold, committed as it is touched.
    let (verify_scratch, verify_scratch_error) = mem.alloc[usize](a, instruction_capacity * 2usize + block_capacity * 8usize + 16usize)
    if verify_scratch_error != ok { ret verify_scratch_error }
    builder.verify_scratch = verify_scratch
    let (function_refs, function_refs_error) = mem.alloc[nir.FunctionRef](a, sized(8192usize / scale, total, 128usize))
    if function_refs_error != ok { ret function_refs_error }
    report.build.pools[stats.POOL_NIR_REFS] = function_refs.len
    let (strings, strings_error) = mem.alloc[nir.StringConstant](a, sized(8192usize / scale, total, 256usize))
    if strings_error != ok { ret strings_error }
    report.build.pools[stats.POOL_NIR_STRINGS] = strings.len
    try nir.init(builder, functions, blocks, instructions, operands, function_refs, strings)
    // (D1582) The named locals lowering binds and selection places, and the descriptor
    // text an artifact writer spells their types in; committed as they are touched. A
    // release build names no locals (section 13), so it gets none of them (D1642): an
    // allocation still moves the arena's reach, which the static gate holds. Both keep
    // the vars: they hold the registers each function saves, which the unwind info is
    // built from and section 13 requires in release too.
    let (debug_vars, debug_vars_error) = mem.alloc[nir.DebugVar](a, instruction_capacity / 8usize + 256usize)
    if debug_vars_error != ok { ret debug_vars_error }
    builder.debug.vars = debug_vars
    if debug {
        let (debug_locals, debug_locals_error) = mem.alloc[nir.DebugLocal](a, instruction_capacity / 8usize + 256usize)
        if debug_locals_error != ok { ret debug_locals_error }
        builder.debug.locals = debug_locals
        let (debug_text, debug_text_error) = mem.alloc[u8](a, 1048576usize / scale + 4096usize)
        if debug_text_error != ok { ret debug_text_error }
        builder.debug.text = debug_text
        let (debug_wanted, debug_wanted_error) = mem.alloc[check.Type](a, 4096usize)
        if debug_wanted_error != ok { ret debug_wanted_error }
        builder.debug.wanted = debug_wanted
        let (debug_definitions, debug_definitions_error) = mem.alloc[str](a, 4096usize)
        if debug_definitions_error != ok { ret debug_definitions_error }
        builder.debug.definitions = debug_definitions
    }
    // The shared trap messages' bytes and names (D927), committed as they are written.
    let (trap_text, trap_text_error) = mem.alloc[u8](a, 4194304usize / scale)
    if trap_text_error != ok { ret trap_text_error }
    builder.trap_text = trap_text
    let (trap_tables, trap_tables_error) = mem.alloc[usize](a, nir.TRAP_DATA * 11usize)
    if trap_tables_error != ok { ret trap_tables_error }
    builder.trap_data_strings = trap_tables[0usize..nir.TRAP_DATA]
    builder.trap_data_refs = trap_tables[nir.TRAP_DATA..nir.TRAP_DATA * 2usize]
    builder.trap_stub_paths = trap_tables[nir.TRAP_DATA * 2usize..nir.TRAP_DATA * 3usize]
    builder.trap_stub_messages = trap_tables[nir.TRAP_DATA * 3usize..nir.TRAP_DATA * 4usize]
    builder.trap_stub_refs = trap_tables[nir.TRAP_DATA * 4usize..nir.TRAP_DATA * 5usize]
    builder.trap_stub_moves = trap_tables[nir.TRAP_DATA * 5usize..nir.TRAP_DATA * 6usize]
    builder.trap_data_hashes = trap_tables[nir.TRAP_DATA * 6usize..nir.TRAP_DATA * 7usize]
    builder.trap_data_slots = trap_tables[nir.TRAP_DATA * 7usize..nir.TRAP_DATA * 9usize]
    builder.trap_stub_slots = trap_tables[nir.TRAP_DATA * 9usize..nir.TRAP_DATA * 11usize]
    let (used_marks, used_marks_error) = mem.alloc[u8](a, function_refs.len)
    if used_marks_error != ok { ret used_marks_error }
    builder.used_marks = used_marks
    let (used_list, used_list_error) = mem.alloc[usize](a, function_refs.len)
    if used_list_error != ok { ret used_list_error }
    builder.used_list = used_list
    let (edge_marks, edge_marks_error) = mem.alloc[u8](a, function_refs.len)
    if edge_marks_error != ok { ret edge_marks_error }
    builder.edge_marks = edge_marks
    // One module's edges at a time, so a fraction of the reference pool.
    let (edge_entries, edge_entries_error) = mem.alloc[lookup.Entry](a, function_refs.len / 2usize + 1024usize)
    if edge_entries_error != ok { ret edge_entries_error }
    try lookup.attach(&builder.edge_index, edge_entries)
    let (ref_entries, ref_entries_error) = mem.alloc[lookup.Entry](a, function_refs.len * 4usize)
    if ref_entries_error != ok { ret ref_entries_error }
    report.build.pools[stats.POOL_NIR_INDEX] = ref_entries.len
    let (string_entries, string_entries_error) = mem.alloc[lookup.Entry](a, strings.len * 4usize)
    if string_entries_error != ok { ret string_entries_error }
    try nir.attach_indexes(builder, ref_entries, string_entries)
    let (global_data, global_data_error) = mem.alloc[nir.GlobalData](a, sized(256usize, total, 1024usize))
    if global_data_error != ok { ret global_data_error }
    report.build.pools[stats.POOL_NIR_GLOBALS] = global_data.len
    try nir.init_globals(builder, global_data)
    // One entry per NIR function, indexed by the same function index: a signature
    // table smaller than the function table makes every function past its end fail to
    // lower, and `begin_signature` reports that as invalid control flow rather than as
    // a capacity. It sat at 1024 against a function capacity of 16384, and the compiler
    // itself had reached 1024 -- adding any ten functions to `check.e` broke the build,
    // in whichever unrelated function happened to cross the line.
    let (signature_entries, signature_entries_error) = mem.alloc[nir.Signature](a, function_capacity)
    if signature_entries_error != ok { ret signature_entries_error }
    var type_capacity = signature_type_capacity
    if type_capacity == 0usize { type_capacity = 1usize }
    let (signature_types, signature_types_error) = mem.alloc[check.Type](a, type_capacity)
    if signature_types_error != ok { ret signature_types_error }
    // The lowering's explanations (D453): the instances' costs under `--explain`;
    // reserved, touched only when written (D340), as the oracles' storage is.
    let (explain_bytes, explain_error) = mem.alloc[u8](a, sized(65536usize, total, 8usize))
    if explain_error != ok { ret explain_error }
    builder.explain_bytes = explain_bytes
    builder.explain_count = 0usize
    builder.explain_overflow = false
    ret nir.init_signatures(signatures, signature_entries, signature_types)
}

// Where diagnostic text goes (D228): a file, or a buffer when the text is a JSON
// record's message rather than a line on stderr.
type Sink = struct {
    file: os.File,
    capture: []u8,
    count: usize,
    capturing: bool,
    // A header held back (D521, H18): written before the first record, whichever
    // path writes it -- the loader's parse failure as much as the command's own
    // records -- so a stream that fails while loading still begins with its header.
    pending_header: str,
    // `--json` (D228): a diagnostic is a record on stdout, not a line on stderr.
    json: bool,
    // `--stats` (D308): the build's measurements, printed after the image is written.
    build: stats.Build,
    // `--time` (D303): a line per phase on stderr, and when the last one ended.
    timing: bool,
    phase_started: usize,
    // The one-based order of live JSON progress events (D561, H18). Other stream
    // records are canonical data and the result still terminates the stream.
    progress_sequence: usize,
    // `--deadline MS` (D399): nanoseconds after the build's start at which the next
    // checkpoint cancels it; set only when the flag was given.
    deadline_set: bool,
    deadline_ns: usize,
    // The arena's offset when the phase ended, set by the caller before reporting.
    arena_used: usize,
    // Within the codegen phase: nanoseconds in register allocation and in emission.
    regalloc_ns: usize,
    codegen_ns: usize,
    fold_ns: usize,
    // `--path VIRTUAL` (D262): the operand's identity in every span, in place of its
    // basename; a diagnostic in any other module keeps that module's basename.
    operand_source: str,
    // A related site for the diagnostic being written (D364): set by the checker's
    // printer around `emit_diagnostic`, read by its JSON branch.
    related_token: lex.Token,
    has_related: bool,
    related_note: str,
    // A related location in another module (D466, H19): the instance's request
    // site, with that module's path, text and line table for the span.
    related_foreign: bool,
    related_path: str,
    related_text: str,
    related_lines: []usize,
    // The chain of requests above the related instance (D543, H09): the instance
    // whose body asked for it, and the one whose body asked for that, up to three,
    // each a related site of its own after the first.
    chain_count: usize,
    chain_notes: [3]str,
    chain_tokens: [3]lex.Token,
    chain_paths: [3]str,
    chain_texts: [3]str,
    chain_lines: [3][]usize,
    // A fix to insert (D381): text at a byte offset, or empty; kind 3 (D444) replaces
    // the bytes up to `fix_end` instead.
    fix_text: str,
    fix_at: usize,
    fix_end: usize,
    fix_kind: u8,
    // Kind 5's sites (T029): the start of the local's own token and of each use, every
    // one `fix_end - fix_at` bytes, all replaced by `fix_text`.
    fix_sites: []const usize,
    // The two types of a mismatch (D401, H09), as fields beside the message; empty
    // when the diagnostic is not one.
    expected_text: str,
    actual_text: str,
    // The names of a name diagnostic (D514, H18), as fields beside the message: the
    // name that failed, the module or type it was looked up in, and the nearest
    // candidate offered; empty when the diagnostic is not one.
    symbol_text: str,
    owner_text: str,
    near_text: str,
    operand_path: str,
    // The root `operand_path` is under when a project walk named it (T003); empty for
    // `operand`.
    operand_root: str,
    // The roots a module's identity is spelled under (D427): the graph's, copied when
    // it is loaded, since the sink is made before the program is.
    toolchain_root: str,
    project_root: str,
    project_has_sources: bool,
    // `--absolute-paths` (section 2, D290): the operand's absolute spelling, written as
    // `absolute_path` beside the operand's identity and no other module's.
    absolute_path: str,
    // A generated source map beside the operand (tooling section 8, D264): a diagnostic
    // inside a mapped range is reported at the original span, the generated one related.
    // ponytail: eight mappings per map is the cap; raise it when a generator needs more.
    // A stale or malformed map (section 8, D300): reported as E-TOOL-0001 up front, the
    // analysis still run for its own diagnostics, and the command failing with no artifact.
    map_stale: bool,
    // A query reads the map for the plans' ownership alone (D512): a stale or
    // malformed one is not reported into its stream, only left unread.
    map_quiet: bool,
    map_source: str,
    // The tables hold the operand's mappings in the first thirty-two slots (T015) and,
    // from `nest_base`, the nested maps', eight each (D465); the bootstrap mistypes a slice of a
    // struct's array field, so the two are one table indexed by a base.
    map_count: usize,
    map_generated_start: [96]usize,
    map_generated_end: [96]usize,
    map_generated_line: [96]usize,
    map_original_root: [96]str,
    map_original_path: [96]str,
    map_original_start: [96]usize,
    map_original_line: [96]usize,
    // Where each mapping starts on its line, both sides (T015): a mapping that begins
    // mid-line moves the columns of its first line.
    map_generated_column: [96]usize,
    map_generated_column_utf16: [96]usize,
    map_original_column: [96]usize,
    map_original_column_utf16: [96]usize,
    // What may be edited (D373, H19): 0 unknown, 1 the generated output directly,
    // 2 the generator's input only -- the mapping's `edit`, absent in a version 1 map.
    map_edit: [96]u8,
    // Nested maps (D465, D499, D564, H19): the original the mappings name may itself be
    // generated, with a map of its own beside it, and its original too; the chain
    // is followed to the root original, eight levels at most, each level's eight
    // mappings from `nest_base(level)`. `nest_sources[k]` is level k's generated
    // file as the map above it spells it; `nest_stale[k]` says its map was there
    // and not usable, where the chain stops.
    nest_sources: [8]str,
    nest_stale: [8]bool,
    nest_counts: [8]usize,
    // The next diagnostic is a cascade of an earlier one (D950, H09): a `note` whose
    // `parent` is that error's zero-based record index, with no exit effect of its own.
    as_note: bool,
    note_parent: usize,
    // What `check-file --json` goes on past (D950): the Sink carries it, since every
    // check path has the Sink at hand and `dispatch` is at the bootstrap's local limit.
    cascade: Cascade,
}

// The failures `check-file --json` goes on past (D950, H09): each failing declaration
// by module and name, whether its own interface failed, and the record of the error
// it is accounted to -- its own, or the one it is a cascade of.
type Cascade = struct {
    on: bool,
    modules: []usize,
    names: []str,
    interface: []bool,
    records: []usize,
    count: usize,
}

const CASCADE_LIMIT: usize = 256usize

// The next record's severity and, for a note, its parent.
fn write_parent(report: *Sink) -> err {
    if !report.as_note { ret write_all(report, ",\"parent\":null") }
    try write_all(report, ",\"parent\":")
    ret write_usize(report, report.note_parent)
}

// How many nested levels the tables hold (D499, D564).
fn nest_levels() -> usize { ret 8usize }

// One diagnostic, as the human line `path:line:col: error[CODE]: message` or as the
// record of docs/tooling.md section 3 -- the span from the token, the source as an
// operand named by the file's basename.
fn emit_diagnostic(report: *Sink, path: str, text: str, lines: []const usize, token: lex.Token, has_token: bool, code: str, message: str) -> err {
    // The span is derived from the source only here (D315): the token carries its
    // bytes, and the line, the column and the UTF-16 columns are looked up when reported.
    var at = lex.span_of(text, lines, token)
    if !report.json {
        try write_all(report, path)
        try write_all(report, ":")
        if has_token {
            try write_usize(report, at.line)
            try write_all(report, ":")
            try write_usize(report, at.column)
        } else {
            try write_all(report, "1:1")
        }
        try write_all(report, ": error[")
        try write_all(report, code)
        try write_all(report, "]: ")
        try write_all(report, message)
        ret write_all(report, "\n")
    }
    if !has_token {
        var origin: lex.Span = zero
        origin.line = 1usize
        origin.column = 1usize
        origin.end_line = 1usize
        origin.end_column = 1usize
        origin.column_utf16 = 1usize
        origin.end_column_utf16 = 1usize
        at = origin
    }
    // Inside a source map's range, the original span is primary (D264).
    let mapping = map_index(report, path, at, has_token)
    if report.as_note {
        try write_all(report, "{\"record\":\"diagnostic\",\"severity\":\"note\",\"code\":")
    } else {
        try write_all(report, "{\"record\":\"diagnostic\",\"severity\":\"error\",\"code\":")
    }
    try write_json_string(report, code)
    try write_all(report, ",\"message\":")
    try write_json_string(report, message)
    if report.expected_text.len != 0usize {
        try write_all(report, ",\"expected\":")
        try write_json_string(report, report.expected_text)
        try write_all(report, ",\"actual\":")
        try write_json_string(report, report.actual_text)
    }
    if report.symbol_text.len != 0usize {
        try write_all(report, ",\"symbol\":")
        try write_json_string(report, report.symbol_text)
        if report.owner_text.len != 0usize {
            try write_all(report, ",\"owner\":")
            try write_json_string(report, report.owner_text)
        }
        if report.near_text.len != 0usize {
            try write_all(report, ",\"near\":")
            try write_json_string(report, report.near_text)
        }
    }
    try write_all(report, ",\"span\":")
    if mapping < report.map_count {
        let original = remap_span(report, at, mapping)
        // The original's own map (D465, D499, H19): when the original is generated
        // too, the chain is followed level by level to the root original, which is
        // primary; every intermediate is related, the one nearest the root first.
        var chain_spans: [4]lex.Span = zero
        var chain_paths: [4]str = zero
        var chain_count = 0usize
        var shown = original
        var shown_path = report.map_original_path[mapping]
        var level = 0usize
        var stopped_stale = false
        while level < nest_levels() {
            if !same(shown_path, report.nest_sources[level]) { break }
            if report.nest_stale[level] {
                stopped_stale = true
                break
            }
            let level_end = nest_base(level) + report.nest_counts[level]
            var scan = nest_base(level)
            var nested = level_end
            while scan < level_end {
                if shown.start >= report.map_generated_start[scan] && shown.end <= report.map_generated_end[scan] {
                    nested = scan
                    scan = level_end
                } else {
                    scan += 1usize
                }
            }
            if nested == level_end { break }
            chain_spans[chain_count] = shown
            chain_paths[chain_count] = shown_path
            chain_count += 1usize
            shown = remap_span(report, shown, nested)
            shown_path = report.map_original_path[nested]
            level += 1usize
        }
        try write_span(report, shown_path, shown, false)
        try write_parent(report)
        try write_all(report, ",\"related\":[")
        var chain_at = chain_count
        while chain_at > 0usize {
            chain_at = chain_at - 1usize
            try write_all(report, "{\"message\":\"in the generated input, itself regenerated from the original\",\"span\":")
            try write_span(report, chain_paths[chain_at], chain_spans[chain_at], false)
            try write_all(report, "},")
        }
        try write_all(report, "{\"message\":")
        // Which of the two spans an edit may target (D373, H19), from the mapping.
        if report.map_edit[mapping] == 1u8 {
            try write_all(report, "\"in the generated source, which may be edited directly")
        } else {
            if report.map_edit[mapping] == 2u8 {
                try write_all(report, "\"in the generated source, which is regenerated from its input: edit the original")
            } else {
                try write_all(report, "\"in the generated source")
            }
        }
        // The omission stated (D465): the original has a map of its own that could
        // not be followed, so the original shown is not the root.
        if stopped_stale {
            try write_all(report, "; the original is generated too, and its own map is stale")
        }
        try write_all(report, "\",\"span\":")
        try write_module_span(report, path, at, false)
        try write_all(report, "}],\"fixes\":[]}")
    } else {
        let is_operand = same_path(path, report.operand_source)
        if report.operand_path.len != 0usize && is_operand {
            try write_span(report, report.operand_path, at, true)
        } else {
            try write_module_span(report, path, at, is_operand)
        }
        // The other site the diagnostic is about (D364, H09), in the same module --
        // or in another (D466), the instance's request site.
        if report.has_related {
            try write_parent(report)
            try write_all(report, ",\"related\":[{\"message\":")
            try write_json_string(report, report.related_note)
            try write_all(report, ",\"span\":")
            if report.related_foreign {
                try write_related_span(report, report.related_path, report.related_text, report.related_lines, report.related_token)
            } else {
                let related_at = lex.span_of(text, lines, report.related_token)
                if report.operand_path.len != 0usize && is_operand {
                    try write_span(report, report.operand_path, related_at, true)
                } else {
                    try write_module_span(report, path, related_at, is_operand)
                }
            }
            // The chain above it (D543): each request site, innermost first.
            var chain_at = 0usize
            while chain_at < report.chain_count {
                try write_all(report, "},{\"message\":")
                try write_json_string(report, report.chain_notes[chain_at])
                try write_all(report, ",\"span\":")
                try write_related_span(report, report.chain_paths[chain_at], report.chain_texts[chain_at], report.chain_lines[chain_at], report.chain_tokens[chain_at])
                chain_at += 1usize
            }
            try write_all(report, "}],\"fixes\":")
        } else {
            try write_parent(report)
            try write_all(report, ",\"related\":[],\"fixes\":")
        }
        // The fix (D381, H09): one insertion, `maybe` -- it changes what the program does.
        if report.fix_text.len != 0usize {
            var insert: lex.Token = zero
            insert.start = u32(report.fix_at)
            insert.end = u32(report.fix_at)
            if report.fix_kind == 3u8 || report.fix_kind == 4u8 || report.fix_kind == 5u8 { insert.end = u32(report.fix_end) }
            var insert_at = lex.span_of(text, lines, insert)
            if report.fix_kind == 5u8 {
                try write_all(report, "[{\"message\":\"rename the local and every use of it in its scope\",\"applicability\":\"maybe\",\"edits\":[{\"span\":")
            } else {
            if report.fix_kind == 4u8 {
                try write_all(report, "[{\"message\":\"use the nearest name in scope\",\"applicability\":\"maybe\",\"edits\":[{\"span\":")
            } else {
            if report.fix_kind == 3u8 {
                try write_all(report, "[{\"message\":\"convert explicitly\",\"applicability\":\"maybe\",\"edits\":[{\"span\":")
            } else {
                if report.fix_kind == 2u8 {
                    try write_all(report, "[{\"message\":\"test the error before the value is used\",\"applicability\":\"maybe\",\"edits\":[{\"span\":")
                } else {
                    try write_all(report, "[{\"message\":\"defer the cleanup after the acquisition\",\"applicability\":\"maybe\",\"edits\":[{\"span\":")
                }
            }
            }
            }
            // A rename (T029) is one edit per site, each over the name's own bytes.
            var edit_count = 1usize
            if report.fix_kind == 5u8 { edit_count = report.fix_sites.len }
            var edit_at = 0usize
            while edit_at < edit_count {
                if report.fix_kind == 5u8 {
                    insert.start = u32(report.fix_sites[edit_at])
                    insert.end = u32(report.fix_sites[edit_at] + report.fix_end - report.fix_at)
                    insert_at = lex.span_of(text, lines, insert)
                    if edit_at > 0usize { try write_all(report, "},{\"span\":") }
                }
                if report.operand_path.len != 0usize && is_operand {
                    try write_span(report, report.operand_path, insert_at, true)
                } else {
                    try write_module_span(report, path, insert_at, is_operand)
                }
                try write_all(report, ",\"replacement\":")
                try write_json_string(report, report.fix_text)
                edit_at += 1usize
            }
            // The fix's precondition (D432, H18): the hash of the source it was written
            // against, as a plan's, so an applier refuses a file edited since.
            var digest: [64]u8 = zero
            artifact_hash.sha256_hex_into(text, digest[..])
            try write_all(report, "}],\"preconditions\":[{\"source\":")
            if report.operand_path.len != 0usize && is_operand {
                var precondition_root = "operand"
                if report.operand_root.len != 0usize { precondition_root = report.operand_root }
                try write_source_identity(report, precondition_root, report.operand_path)
            } else {
                try write_module_identity(report, path, is_operand)
            }
            try write_all(report, ",\"sha256\":\"")
            try write_all(report, digest[..])
            try write_all(report, "\"}]}]}")
        } else {
            try write_all(report, "[]}")
        }
    }
    try write_all(report, "\n")
    report.count += 1usize
    ret ok
}

// A source identity alone (D432): `{"root":R,"path":P}`, the shape a precondition and
// a span's `source` share.
fn write_source_identity(report: *Sink, root: str, identity: str) -> err {
    try write_all(report, "{\"root\":\"")
    try write_all(report, root)
    try write_all(report, "\",\"path\":")
    try write_json_string(report, identity)
    ret write_all(report, "}")
}

// A module's identity by D427's rule, without a span.
fn write_module_identity(report: *Sink, path: str, is_operand: bool) -> err {
    let (root, relative, rooted) = module_identity(report, path, is_operand)
    if rooted {
        var slashed: [512]u8 = zero
        var at_byte = 0usize
        while at_byte < relative.len {
            slashed[at_byte] = relative[at_byte]
            if slashed[at_byte] == 92u8 { slashed[at_byte] = 47u8 }
            at_byte += 1usize
        }
        ret write_source_identity(report, root, slashed[0usize..relative.len])
    }
    ret write_source_identity(report, "operand", basename(path))
}

// The root and relative path of a module that is not the operand (D427), and whether
// one of the roots holds it; the operand and a module under no root answer false.
fn module_identity(report: *Sink, path: str, is_operand: bool) -> (str, str, bool) {
    if is_operand { ret ("", "", false) }
    let (src_relative, under_src) = project.relative_under(path, report.project_root, "src")
    if under_src && report.project_has_sources && src_relative.len <= 512usize { ret ("project-src", src_relative, true) }
    let (lib_relative, under_lib) = project.relative_under(path, report.project_root, "lib")
    if under_lib && report.project_has_sources && lib_relative.len <= 512usize { ret ("project-lib", lib_relative, true) }
    let (toolchain_relative, under_toolchain) = project.relative_under(path, report.toolchain_root, "lib")
    if under_toolchain && report.toolchain_root.len != 0usize && toolchain_relative.len <= 512usize { ret ("toolchain-lib", toolchain_relative, true) }
    ret ("", "", false)
}

// A module's span (D427): the operand by its spelling, as before; any other module by
// the identity the manifest gives it -- `project-src`, `project-lib` or `toolchain-lib`
// with the path under that root, slashes forward -- so a diagnostic raised inside a
// toolchain module names the file a harness can open, not a bare basename under
// `operand`. A module under none of the roots keeps the basename under `operand`.
fn write_module_span(report: *Sink, path: str, at: lex.Span, is_operand: bool) -> err {
    let (root, relative, rooted) = module_identity(report, path, is_operand)
    if rooted {
        var slashed: [512]u8 = zero
        var at_byte = 0usize
        while at_byte < relative.len {
            slashed[at_byte] = relative[at_byte]
            if slashed[at_byte] == 92u8 { slashed[at_byte] = 47u8 }
            at_byte += 1usize
        }
        ret write_rooted_span(report, root, slashed[0usize..relative.len], at, false)
    }
    ret write_span(report, basename(path), at, is_operand)
}

fn write_span(report: *Sink, identity: str, at: lex.Span, operand: bool) -> err {
    // A project walk's module under its own root (T003): `--project-path`.
    if operand && report.operand_root.len != 0usize { ret write_rooted_span(report, report.operand_root, identity, at, operand) }
    ret write_rooted_span(report, "operand", identity, at, operand)
}

// `--project-path REL` (T003, T015): a project walk names a module by where it is --
// `src/x.e` is `x.e` under `project-src`, `lib/x.e` is `x.e` under `project-lib` --
// rather than as an operand; answered as (root, path), `operand` for any other spelling.
fn project_identity(rel: str) -> (str, str) {
    if rel.len > 4usize && (same(rel[0usize..4usize], "src/") || same(rel[0usize..4usize], "src\\")) { ret ("project-src", rel[4usize..rel.len]) }
    if rel.len > 4usize && (same(rel[0usize..4usize], "lib/") || same(rel[0usize..4usize], "lib\\")) { ret ("project-lib", rel[4usize..rel.len]) }
    ret ("operand", rel)
}

// Whether a module's path is the operand's (D427): the same bytes, either separator
// standing for the other, since the graph joins with one and the command line may
// have spelled the other.
fn same_path(path: str, operand: str) -> bool {
    if path.len != operand.len { ret false }
    var at = 0usize
    while at < path.len {
        if !project.path_byte_equal(path[at], operand[at]) { ret false }
        at += 1usize
    }
    ret true
}

fn write_rooted_span(report: *Sink, root: str, identity: str, at: lex.Span, operand: bool) -> err {
    try write_all(report, "{\"source\":{\"root\":\"")
    try write_all(report, root)
    try write_all(report, "\",\"path\":")
    try write_json_string(report, identity)
    if operand && report.absolute_path.len != 0usize {
        try write_all(report, ",\"absolute_path\":")
        try write_json_string(report, report.absolute_path)
    }
    try write_all(report, "},\"byte_start\":")
    try write_usize(report, at.start)
    try write_all(report, ",\"byte_end\":")
    try write_usize(report, at.end)
    try write_all(report, ",\"line\":")
    try write_usize(report, at.line)
    try write_all(report, ",\"column\":")
    try write_usize(report, at.column)
    try write_all(report, ",\"end_line\":")
    try write_usize(report, at.end_line)
    try write_all(report, ",\"end_column\":")
    try write_usize(report, at.end_column)
    try write_all(report, ",\"column_utf16\":")
    try write_usize(report, at.column_utf16)
    try write_all(report, ",\"end_column_utf16\":")
    try write_usize(report, at.end_column_utf16)
    ret write_all(report, "}")
}

// One module's regeneration-owned ranges (D512, D563, H17/H19): from its map's
// first slots onto the module for plans that edit any file in the graph.
fn note_owned_ranges(report: *Sink, loaded: *graph.Graph, module_index: usize) {
    if module_index >= loaded.count { ret }
    var module = &loaded.modules[module_index]
    var mapping = 0usize
    // Bound to a local: the bootstrap reads `< CONST {` as an aggregate literal.
    let operand_mappings = OPERAND_MAPPINGS
    while mapping < report.map_count && mapping < operand_mappings {
        if report.map_edit[mapping] == 2u8 && module.owned_count < 8usize {
            let slot = module.owned_count
            module.owned_starts[slot] = report.map_generated_start[mapping]
            module.owned_ends[slot] = report.map_generated_end[mapping]
            module.owned_original_roots[slot] = report.map_original_root[mapping]
            module.owned_original_paths[slot] = report.map_original_path[mapping]
            module.owned_original_starts[slot] = report.map_original_start[mapping]
            module.owned_count += 1usize
        }
        mapping += 1usize
    }
}

// Dependency maps needed only by edit plans (D563): diagnostics keep the operand's
// map in their sink, while plans quietly retain generator ownership per module.
fn note_dependency_owned_ranges(a: *mem.Arena, loaded: *graph.Graph) -> err {
    var module_index = 1usize
    while module_index < loaded.count {
        var mapped: Sink = zero
        mapped.map_quiet = true
        try load_source_map(a, &mapped, loaded.modules[module_index].path, loaded.modules[module_index].text)
        note_owned_ranges(&mapped, loaded, module_index)
        module_index += 1usize
    }
    ret ok
}

// The mapping a token of `path` falls inside, or `map_count` for none.
fn map_index(report: *Sink, path: str, at: lex.Span, has_token: bool) -> usize {
    if !has_token || report.map_count == 0usize || !same(path, report.map_source) { ret report.map_count }
    var mapping = 0usize
    while mapping < report.map_count {
        if at.start >= report.map_generated_start[mapping] && at.end <= report.map_generated_end[mapping] { ret mapping }
        mapping += 1usize
    }
    ret report.map_count
}

// The string after `key` in a JSON line, up to its closing quote; "" when absent.
// The offset just past `key` in `line`, or `line.len`.
fn json_key_at(line: str, key: str) -> usize {
    var at = 0usize
    while at + key.len <= line.len {
        if same(line[at..at + key.len], key) { ret at + key.len }
        at += 1usize
    }
    ret line.len
}

// The directory of a path, separator included; empty for a bare name.
fn dirname(path: str) -> str {
    var end = 0usize
    var at = 0usize
    while at < path.len {
        if path[at] == 47u8 || path[at] == 92u8 { end = at + 1usize }
        at += 1usize
    }
    ret path[0usize..end]
}

// The authenticated previous manifest's `incremental` entries indexed by module name
// (D473, H24):
// each entry's `artifact_crc32c` and `artifact_sha256`, when it has both, into a
// slot the name finds. The CRC remains a quick corruption check; SHA-256 is the
// authenticated identity of the artifact bytes.
// A manifest without them -- none, older, or unauthenticated -- records nothing,
// so no artifact is reused.
fn index_manifest_hashes(a: *mem.Arena, hot: *HotLoad, manifest: str, capacity: usize) -> err {
    let (entries, entries_error) = mem.alloc[lookup.Entry](a, capacity * 8usize + 256usize)
    if entries_error != ok { ret entries_error }
    try lookup.attach(&hot.manifest_names, entries)
    let (values, values_error) = mem.alloc[usize](a, capacity + 1usize)
    if values_error != ok { ret values_error }
    hot.manifest_values = values
    let (sha_values, sha_values_error) = mem.alloc[str](a, capacity + 1usize)
    if sha_values_error != ok { ret sha_values_error }
    hot.manifest_sha_values = sha_values
    var count = 0usize
    let key = "\"module\":\""
    var at = 0usize
    while at + key.len <= manifest.len && count < capacity {
        if same(manifest[at..at + key.len], key) {
            var name_end = at + key.len
            while name_end < manifest.len && manifest[name_end] != 34u8 { name_end += 1usize }
            var entry_end = name_end
            while entry_end < manifest.len && manifest[entry_end] != 125u8 { entry_end += 1usize }
            let digits = json_str_after(manifest[name_end..entry_end], "\"artifact_crc32c\":\"")
            var sha = json_str_after(manifest[name_end..entry_end], "\"artifact_sha256\":\"")
            // An `emit-em-all` directory records the source's length and CRC-32C in its
            // place: sixteen digits, which is how the readers below tell the two apart.
            if sha.len == 0usize { sha = json_str_after(manifest[name_end..entry_end], "\"source_crc32c\":\"") }
            if digits.len == 8usize && (sha.len == 64usize || sha.len == 16usize) && hex_string(digits) && hex_string(sha) {
                var value = 0usize
                var digit_at = 0usize
                while digit_at < 8usize {
                    let ch = usize(digits[digit_at])
                    var nibble = 0usize
                    if ch >= 48usize && ch <= 57usize { nibble = ch - 48usize }
                    if ch >= 97usize && ch <= 102usize { nibble = ch - 87usize }
                    value = (value << 4usize) | nibble
                    digit_at += 1usize
                }
                values[count] = value
                sha_values[count] = sha
                try lookup.insert(&hot.manifest_names, 0usize, 0usize, manifest[at + key.len..name_end], count)
                count += 1usize
            }
            at = entry_end
        }
        at += 1usize
    }
    ret ok
}

fn hex_string(value: str) -> bool {
    var at = 0usize
    while at < value.len {
        let ch = value[at]
        if !((ch >= 48u8 && ch <= 57u8) || (ch >= 97u8 && ch <= 102u8)) { ret false }
        at += 1usize
    }
    ret true
}

// The checksum and cryptographic digest the previous authenticated manifest
// recorded for a module, if any.
fn manifest_recorded_hash(hot: *HotLoad, module_name: str) -> (usize, str, bool) {
    if !lookup.attached(&hot.manifest_names) { ret (0usize, "", false) }
    let (slot, found) = lookup.find(&hot.manifest_names, 0usize, 0usize, module_name)
    if !found || slot >= hot.manifest_values.len || slot >= hot.manifest_sha_values.len { ret (0usize, "", false) }
    ret (hot.manifest_values[slot], hot.manifest_sha_values[slot], true)
}

fn json_str_after(line: str, key: str) -> str {
    var at = 0usize
    while at + key.len <= line.len {
        if same(line[at..at + key.len], key) {
            var end = at + key.len
            while end < line.len && line[end] != 34u8 { end += 1usize }
            ret line[at + key.len..end]
        }
        at += 1usize
    }
    ret ""
}

// Section 8's source map beside the operand, `<file>.map.json`: absent is no map; present,
// its hash must be the operand's bytes or the map is stale -- E-TOOL-0001, and the
// command fails before analysis (D264). The map is read member by member (D1714), so
// any generator's JSON serves -- spaced, indented, its keys in any order, its strings
// escaped; e.fmt.json would cost the bootstrap decls it has no room for.
// Whether a version 2 map's generator input is present and has the hash the map
// recorded (D418): what tells a hand edit of the generated file from a stale map.
fn map_input_unchanged(a: *mem.Arena, document: str, operand: str) -> bool {
    let generator = json_member(document, "generator")
    if generator.len == 0usize { ret false }
    let (input_name, input_name_error) = json_unescaped_after(a, json_member(generator, "input"), "\"")
    if input_name_error != ok { ret false }
    let input_hash = json_str_after(json_member(generator, "input_sha256"), "\"")
    let has_single = input_name.len != 0usize
    if !has_single && json_member(generator, "inputs").len == 0usize { ret false }
    if has_single {
        if input_hash.len != 64usize { ret false }
        let (input_path, input_path_error) = with_suffix(a, dirname(operand), input_name)
        if input_path_error != ok { ret false }
        let (input_text, input_error) = source.load(a, input_path)
        if input_error != ok { ret false }
        let (input_digest, input_digest_error) = tool.manifest_sha256(a, input_text)
        if input_digest_error != ok { ret false }
        if !same(input_digest, input_hash) { ret false }
    }
    // Every combined input as recorded too (D464).
    let (inputs_status, ignored_name) = map_inputs_status(a, generator, operand)
    ret inputs_status == 0usize
}

// A version 2 map's combined inputs (D464, H19): `generator.inputs`, each a `path`
// and a `sha256`, checked as the one `input` is, in order. The answer is 0 when
// every input is as recorded, 1 when one is missing, 2 when one changed or is
// malformed, with the input's path; a map without `inputs` is 0.
fn map_inputs_status(a: *mem.Arena, generator: str, operand: str) -> (usize, str) {
    let array = json_member(generator, "inputs")
    var scan = 0usize
    while true {
        let (start, close, found) = json_next_object(array, scan)
        if !found { break }
        let entry = array[start..close]
        let (name, name_error) = json_unescaped_after(a, json_member(entry, "path"), "\"")
        let hash = json_str_after(json_member(entry, "sha256"), "\"")
        if name_error != ok || name.len == 0usize || hash.len != 64usize { ret (2usize, name) }
            let (input_path, input_path_error) = with_suffix(a, dirname(operand), name)
            if input_path_error != ok { ret (1usize, name) }
            let (input_text, input_error) = source.load(a, input_path)
            if input_error != ok { ret (1usize, name) }
        let (input_digest, input_digest_error) = tool.manifest_sha256(a, input_text)
        if input_digest_error != ok || !same(input_digest, hash) { ret (2usize, name) }
        scan = close
    }
    ret (0usize, "")
}

// The diagnostic for a combined input that is not as the map recorded it (D464).
fn emit_map_input_diagnostic(a: *mem.Arena, report: *Sink, status: usize, name: str) -> err {
    let (opened, opened_error) = with_suffix(a, "the generator's input `", name)
    if opened_error != ok { ret opened_error }
    var tail = "` named by the source map is missing"
    if status == 2usize { tail = "` changed since the source was generated" }
    let (message, message_error) = with_suffix(a, opened, tail)
    if message_error != ok { ret message_error }
    ret emit_command_diagnostic(report, "E-TOOL-0001", message)
}

fn load_source_map(a: *mem.Arena, report: *Sink, operand: str, text: str) -> err {
    let (map_path, map_path_error) = with_suffix(a, operand, ".map.json")
    if map_path_error != ok { ret map_path_error }
    let (document, load_error) = source.load(a, map_path)
    if load_error != ok { ret ok }
    var malformed = !same(json_str_after(json_member(document, "schema"), "\""), "neper-source-map")
    let (digest, digest_error) = tool.manifest_sha256(a, text)
    if digest_error != ok { ret digest_error }
    let stale = !same(json_str_after(json_member(document, "generated_sha256"), "\""), digest)
    if malformed || stale {
        // Reported now, unmapped analysis after (D300): the caller ends the command.
        report.map_stale = true
        if stale {
            // A hand edit, told from a stale map (D418, H19): the generated file is
            // not what the map recorded while the generator's input still is, so
            // nothing regenerated it -- someone edited the output.
            if report.map_quiet { ret ok }
            if map_input_unchanged(a, document, operand) {
                try emit_command_diagnostic(report, "E-TOOL-0002", "the generated source was edited after generation: its hash is not the map's while the generator's input is unchanged; regenerate it, or drop the map to own the edit")
            } else {
                try emit_command_diagnostic(report, "E-TOOL-0001", "the generated source map is stale: its hash is not the operand's")
            }
        } else {
            if !report.map_quiet { try emit_command_diagnostic(report, "E-TOOL-0001", "the generated source map is malformed") }
        }
        ret ok
    }
    // A version 2 map names its generator and the input it read (D373, H19): the
    // input's hash is checked, so a generated file whose input changed underneath it
    // is stale before its own hash says otherwise, and a missing input is named.
    let generator = json_member(document, "generator")
    if generator.len != 0usize {
        let (input_name, input_name_error) = json_unescaped_after(a, json_member(generator, "input"), "\"")
        if input_name_error != ok { ret input_name_error }
        let input_hash = json_str_after(json_member(generator, "input_sha256"), "\"")
        if input_name.len != 0usize {
            let (input_path, input_path_error) = with_suffix(a, dirname(operand), input_name)
            if input_path_error != ok { ret input_path_error }
            let (input_text, input_error) = source.load(a, input_path)
            if input_error != ok {
                report.map_stale = true
                if !report.map_quiet { try emit_command_diagnostic(report, "E-TOOL-0001", "the generator's input named by the source map is missing") }
                ret ok
            }
            let (input_digest, input_digest_error) = tool.manifest_sha256(a, input_text)
            if input_digest_error != ok { ret input_digest_error }
            if !same(input_digest, input_hash) {
                report.map_stale = true
                if !report.map_quiet { try emit_command_diagnostic(report, "E-TOOL-0001", "the generated source is stale: the generator's input changed since it was generated") }
                ret ok
            }
        }
        // Combined inputs (D464, H19): a generator that read several, each checked,
        // the first that is missing or changed named.
        let (inputs_status, inputs_name) = map_inputs_status(a, generator, operand)
        if inputs_status != 0usize {
            report.map_stale = true
            if !report.map_quiet { try emit_map_input_diagnostic(a, report, inputs_status, inputs_name) }
            ret ok
        }
    }
    report.map_source = operand
    let (map_count, map_count_error) = read_mappings(a, report, document, 0usize, OPERAND_MAPPINGS)
    if map_count_error != ok { ret map_count_error }
    report.map_count = map_count
    // The original's own map (D465, H19): followed one level, to the root original.
    if report.map_count != 0usize { try load_nested_map(a, report, operand) }
    ret ok
}

// The original's own map (D465, D564, H19): the first mapping's original stands for the
// map's; a map of it beside it that names the original's bytes is read into the
// nested tables, one that does not is stated and not followed.
fn load_nested_map(a: *mem.Arena, report: *Sink, operand: str) -> err {
    // Level by level (D499): each level's generated file is the first original the
    // map above it names; a level whose map is absent ends the chain, one whose map
    // is there and not usable ends it as stale.
    var level = 0usize
    var above = 0usize
    while level < nest_levels() {
        report.nest_sources[level] = report.map_original_path[above]
        let (nest_file, nest_file_error) = with_suffix(a, dirname(operand), report.nest_sources[level])
        if nest_file_error != ok { ret nest_file_error }
        let (nest_map_path, nest_map_path_error) = with_suffix(a, nest_file, ".map.json")
        if nest_map_path_error != ok { ret nest_map_path_error }
        let (nest_document, nest_load_error) = source.load(a, nest_map_path)
        if nest_load_error != ok { ret ok }
        let (nest_text, nest_text_error) = source.load(a, nest_file)
        var nest_usable = nest_text_error == ok && same(json_str_after(json_member(nest_document, "schema"), "\""), "neper-source-map")
        if nest_usable {
            let (nest_digest, nest_digest_error) = tool.manifest_sha256(a, nest_text)
            if nest_digest_error != ok { ret nest_digest_error }
            nest_usable = same(json_str_after(json_member(nest_document, "generated_sha256"), "\""), nest_digest)
        }
        if !nest_usable {
            report.nest_stale[level] = true
            ret ok
        }
        let (nest_count, nest_count_error) = read_mappings(a, report, nest_document, nest_base(level), 8usize)
        if nest_count_error != ok { ret nest_count_error }
        report.nest_counts[level] = nest_count
        if report.nest_counts[level] == 0usize { ret ok }
        above = nest_base(level)
        level += 1usize
    }
    ret ok
}

// Where a nested level's mappings begin in the tables (D465, D499): after the
// operand's eight, eight per level.
fn nest_base(level: usize) -> usize { ret OPERAND_MAPPINGS + level * 8usize }

// The operand's own map holds up to this many mappings (T015): a generator that splices
// in more than a handful of pieces -- a runner renaming several seams -- needs more than
// the eight a nested level keeps.
const OPERAND_MAPPINGS: usize = 32usize

// A generated span as its original, through one mapping: bytes and lines shift by the
// mapping's start. Below the mapping's first line the text is the same, column for
// column; on that line a mapping that begins mid-line -- a runner's renamed `main` --
// moves the columns by where each side begins (T015).
fn remap_span(report: *Sink, at: lex.Span, mapping: usize) -> lex.Span {
    var moved = at
    moved.start = at.start + report.map_original_start[mapping] - report.map_generated_start[mapping]
    moved.end = at.end + report.map_original_start[mapping] - report.map_generated_start[mapping]
    moved.line = at.line + report.map_original_line[mapping] - report.map_generated_line[mapping]
    moved.end_line = at.end_line + report.map_original_line[mapping] - report.map_generated_line[mapping]
    let first_line = report.map_generated_line[mapping]
    if report.map_generated_column[mapping] != 0usize && report.map_original_column[mapping] != 0usize {
        if at.line == first_line {
            moved.column = at.column + report.map_original_column[mapping] - report.map_generated_column[mapping]
            moved.column_utf16 = at.column_utf16 + report.map_original_column_utf16[mapping] - report.map_generated_column_utf16[mapping]
        }
        if at.end_line == first_line {
            moved.end_column = at.end_column + report.map_original_column[mapping] - report.map_generated_column[mapping]
            moved.end_column_utf16 = at.end_column_utf16 + report.map_original_column_utf16[mapping] - report.map_generated_column_utf16[mapping]
        }
    }
    ret moved
}

// A map's mappings into the tables from `base` (D264, D465, D1714): each
// `generated_span`'s start, end, line and column, the `original_span`'s root, path,
// start, line and column, and the mapping's `edit`; `limit` at most, a mapping with no
// `generated_span` skipped. The count read.
fn read_mappings(a: *mem.Arena, report: *Sink, document: str, base: usize, limit: usize) -> (usize, err) {
    let mappings = json_member(document, "mappings")
    var count = 0usize
    var at = 0usize
    while count < limit {
        let (start, end, found) = json_next_object(mappings, at)
        if !found { break }
        at = end
        let mapping = mappings[start..end]
        let generated = json_member(mapping, "generated_span")
        if generated.len != 0usize {
            let original = json_member(mapping, "original_span")
            let index = base + count
            report.map_generated_start[index] = nptest_parse_usize(json_member(generated, "byte_start"))
            report.map_generated_end[index] = nptest_parse_usize(json_member(generated, "byte_end"))
            report.map_generated_line[index] = nptest_parse_usize(json_member(generated, "line"))
            report.map_generated_column[index] = nptest_parse_usize(json_member(generated, "column"))
            report.map_generated_column_utf16[index] = nptest_parse_usize(json_member(generated, "column_utf16"))
            let original_source = json_member(original, "source")
            let (root, root_error) = json_unescaped_after(a, json_member(original_source, "root"), "\"")
            if root_error != ok { ret (count, root_error) }
            let (path, path_error) = json_unescaped_after(a, json_member(original_source, "path"), "\"")
            if path_error != ok { ret (count, path_error) }
            report.map_original_root[index] = root
            report.map_original_path[index] = path
            report.map_original_start[index] = nptest_parse_usize(json_member(original, "byte_start"))
            report.map_original_line[index] = nptest_parse_usize(json_member(original, "line"))
            report.map_original_column[index] = nptest_parse_usize(json_member(original, "column"))
            report.map_original_column_utf16[index] = nptest_parse_usize(json_member(original, "column_utf16"))
            let edit = json_str_after(json_member(mapping, "edit"), "\"")
            report.map_edit[index] = 0u8
            if same(edit, "direct") { report.map_edit[index] = 1u8 }
            if same(edit, "generator") { report.map_edit[index] = 2u8 }
            count += 1usize
        }
    }
    ret (count, ok)
}

// The text of `object`'s own member `key` (D1714): whitespace between tokens allowed,
// members in any order, a nested object's members not its own; "" when the object has
// no such member or is not an object. ponytail: keys compare as written, so a key spelled
// with escapes is not found; no source map key needs one.
fn json_member(object: str, key: str) -> str {
    var at = json_skip_space(object, 0usize)
    if at >= object.len || object[at] != 123u8 { ret "" }
    at += 1usize
    while true {
        at = json_skip_space(object, at)
        if at >= object.len || object[at] != 34u8 { ret "" }
        let name_end = json_value_end(object, at)
        if name_end >= object.len { ret "" }
        let name = object[at + 1usize..name_end - 1usize]
        at = json_skip_space(object, name_end)
        if at >= object.len || object[at] != 58u8 { ret "" }
        let value_start = json_skip_space(object, at + 1usize)
        let value_end = json_value_end(object, value_start)
        if same(name, key) { ret object[value_start..value_end] }
        at = json_skip_space(object, value_end)
        if at >= object.len || object[at] != 44u8 { ret "" }
        at += 1usize
    }
    ret ""
}

// Past JSON's whitespace from `at`.
fn json_skip_space(text: str, at: usize) -> usize {
    var here = at
    while here < text.len && (text[here] == 32u8 || text[here] == 9u8 || text[here] == 10u8 || text[here] == 13u8) { here += 1usize }
    ret here
}

// Just past the JSON value beginning at `at`: a string after its closing quote, an
// object or array whole, a scalar at the next delimiter; `text.len` when it runs out.
fn json_value_end(text: str, at: usize) -> usize {
    if at >= text.len { ret text.len }
    if text[at] == 123u8 || text[at] == 91u8 { ret json_object_end(text, at) }
    var here = at
    if text[at] == 34u8 {
        here += 1usize
        while here < text.len && text[here] != 34u8 {
            if text[here] == 92u8 { here += 1usize }
            here += 1usize
        }
        if here >= text.len { ret text.len }
        ret here + 1usize
    }
    while here < text.len && json_skip_space(text, here) == here && text[here] != 44u8 && text[here] != 125u8 && text[here] != 93u8 { here += 1usize }
    ret here
}


// A diagnostic with no location: a command's own, such as an operand that cannot be
// read (D228).
fn emit_command_diagnostic(report: *Sink, code: str, message: str) -> err {
    if !report.json {
        try write_all(report, "error[")
        try write_all(report, code)
        try write_all(report, "]: ")
        try write_all(report, message)
        ret write_all(report, "\n")
    }
    try write_all(report, "{\"record\":\"diagnostic\",\"severity\":\"error\",\"code\":")
    try write_json_string(report, code)
    try write_all(report, ",\"message\":")
    try write_json_string(report, message)
    // A command diagnostic's subject as a fact (D547), as a span diagnostic's (D514).
    if report.symbol_text.len != 0usize {
        try write_all(report, ",\"symbol\":")
        try write_json_string(report, report.symbol_text)
    }
    try write_all(report, ",\"span\":null,\"parent\":null,\"related\":[],\"fixes\":[]}\n")
    report.count += 1usize
    ret ok
}

fn write_json_string(report: *Sink, value: str) -> err {
    try write_all(report, "\"")
    var at = 0usize
    while at < value.len {
        let c = value[at]
        if c == 34u8 {
            try write_all(report, "\\\"")
        } else {
            if c == 92u8 {
                try write_all(report, "\\\\")
            } else {
                if c == 10u8 {
                    try write_all(report, "\\n")
                } else {
                    if c < 32u8 {
                        try write_all(report, "\\u00")
                        try write_digit(report, usize(c) / 16usize)
                        try write_digit(report, usize(c) % 16usize)
                    } else {
                        try write_all(report, value[at..at + 1usize])
                    }
                }
            }
        }
        at += 1usize
    }
    ret write_all(report, "\"")
}

// A JSON report ends with the result record; a human one ends with nothing.
fn finish_report(report: *Sink) -> err {
    if !report.json { ret ok }
    try write_all(report, "{\"record\":\"result\",\"ok\":")
    if report.count == 0usize { try write_all(report, "true,\"exit_code\":0") } else { try write_all(report, "false,\"exit_code\":1") }
    try write_all(report, ",\"data\":{\"diagnostics\":")
    try write_usize(report, report.count)
    // What the check went past (D954): the declarations whose interface or body was not
    // checked because a failure already accounts for them -- output that is recovered
    // and incomplete, where a result without it checked everything it reports on.
    if report.cascade.on && report.cascade.count != 0usize {
        try write_all(report, ",\"unchecked\":")
        try write_usize(report, report.cascade.count)
    }
    ret write_all(report, "}}\n")
}

fn stderr_text(text: str) -> err {
    var sink = stderr_sink()
    ret write_all(&sink, text)
}

// A parsed `@export("Name")` attribute: one ordinary string literal is its name.
// The tree never mistakes raw-string contents for a declaration attribute.
fn parsed_export_symbol(text: str, tokens: []const lex.Token, tree: *parse.Tree, node: syntax.Node) -> (str, bool, bool) {
    if node.kind != .Attribute { ret ("", false, false) }
    var name = ""
    var token_at = usize(node.token_start)
    while token_at < usize(node.token_end) && token_at < tokens.len {
        if tokens[token_at].kind == .Identifier {
            name = lex.token_text(text, tokens[token_at])
            break
        }
        token_at += 1usize
    }
    if !same(name, "export") { ret ("", false, true) }
    var symbol = ""
    var arguments = 0usize
    let child_end = usize(node.first_child) + usize(node.child_count)
    var child_at = usize(node.first_child)
    while child_at < child_end {
        if parse.child_is_node_at(tree, child_at) {
            arguments += 1usize
            let expression = tree.nodes[parse.child_index_at(tree, child_at)]
            if expression.kind != .LiteralExpr || usize(expression.token_end) != usize(expression.token_start) + 1usize || usize(expression.token_start) >= tokens.len { ret ("", true, false) }
            let literal = tokens[usize(expression.token_start)]
            if literal.kind != .String { ret ("", true, false) }
            let spelling = lex.token_text(text, literal)
            if spelling.len < 2usize || spelling[0usize] != 34u8 || spelling[spelling.len - 1usize] != 34u8 { ret ("", true, false) }
            symbol = spelling[1usize..spelling.len - 1usize]
        }
        child_at += 1usize
    }
    ret (symbol, true, arguments == 1usize && symbol.len != 0usize)
}

// The next top-level declaration after an attribute run. Attributes are parsed as
// their own nodes, so this establishes ownership without inspecting source bytes.
fn declaration_after_attribute(tree: *parse.Tree, attribute_index: usize) -> (syntax.Node, bool) {
    var node_at = attribute_index + 1usize
    while node_at < tree.count {
        let node = tree.nodes[node_at]
        if node.top_level && node.kind != .Attribute { ret (node, true) }
        node_at += 1usize
    }
    ret (zero, false)
}

fn parsed_function_name(text: str, tokens: []const lex.Token, node: syntax.Node) -> (str, bool) {
    var saw_fn = false
    var token_at = usize(node.token_start)
    while token_at < usize(node.token_end) && token_at < tokens.len {
        let token = tokens[token_at]
        if token.kind == .KwFn {
            saw_fn = true
        } else {
            if saw_fn && token.kind == .Identifier {
                ret (lex.token_text(text, token), true)
            }
        }
        token_at += 1usize
    }
    ret ("", false)
}

fn shared_export_error(symbol: str) -> err {
    try stderr_text("error: `@export(\"")
    try stderr_text(symbol)
    try stderr_text("\")` must mark a `@cc fn` that is not generic\n")
    os.exit(1i32)
    ret ok
}

// (D5908) `emit-shared-library`: parsed `@export("Name")` attributes only, each
// directly above a non-generic `@cc` function found in the linked image. Anything
// else is the program's error, reported and fatal.
fn collect_exports(loaded: *graph.Graph, checker: *check.Checker, builder: *nir.Builder, args: []str) -> err {
    if !same(args[5usize], "linux") && !same(args[5usize], "android") {
        try stderr_text("error: a shared library is written for linux and android only\n")
        os.exit(1i32)
    }
    builder.exports.shared_library = true
    builder.exports.count = 0usize
    var module_at = 0usize
    while module_at < loaded.count {
        let (parsed_module, parse_error) = check.interp_module(checker, loaded, module_at)
        if parse_error != ok { ret parse_error }
        let text = loaded.modules[module_at].text
        let tokens = checker.interp_tokens[parsed_module]
        let tree = &checker.interp_trees[parsed_module]
        var node_at = 1usize
        while node_at < tree.count {
            let attribute = tree.nodes[node_at]
            if attribute.top_level && attribute.kind == .Attribute {
                let (_, exported, valid) = parsed_export_symbol(text, tokens, tree, attribute)
                if exported {
                    let (declaration, has_declaration) = declaration_after_attribute(tree, node_at)
                    let (name, has_name) = parsed_function_name(text, tokens, declaration)
                    let (symbol, _, _) = parsed_export_symbol(text, tokens, tree, attribute)
                    if !valid || !has_declaration || declaration.kind != .FnDecl || !has_name { try shared_export_error(symbol) }
                    let (index, found) = check.find_function(checker, module_at, name)
                    if !found || !checker.functions[index].callback || checker.functions[index].generic { try shared_export_error(symbol) }
                    var placed = 0usize
                    while placed < builder.function_count {
                        let function = builder.functions[placed]
                        let same_module = (function.module_name.len != 0usize && same(function.module_name, loaded.modules[module_at].name)) || (function.module_name.len == 0usize && function.module_index == module_at)
                        if same_module && same(function.name, name) { break }
                        placed += 1usize
                    }
                    var duplicate = false
                    var earlier = 0usize
                    while earlier < builder.exports.count {
                        if same(builder.exports.symbols[earlier], symbol) { duplicate = true }
                        earlier += 1usize
                    }
                    if placed == builder.function_count || duplicate || builder.exports.count == 64usize {
                        try stderr_text("error: `@export(\"")
                        try stderr_text(symbol)
                        try stderr_text("\")` names a symbol already exported, or a function not in the image, or one past the 64 a library exports\n")
                        os.exit(1i32)
                    }
                    builder.exports.functions[builder.exports.count] = placed
                    builder.exports.symbols[builder.exports.count] = symbol
                    builder.exports.count += 1usize
                }
            }
            node_at += 1usize
        }
        module_at += 1usize
    }
    if builder.exports.count == 0usize {
        try stderr_text("error: a shared library exports nothing: mark a `@cc fn` `@export(\"Name\")`\n")
        os.exit(1i32)
    }
    ret ok
}

fn stderr_sink() -> Sink {
    var sink: Sink = zero
    sink.file = os.stderr()
    ret sink
}

fn capture_sink(capture: []u8) -> Sink {
    var sink: Sink = zero
    sink.capture = capture
    sink.capturing = true
    ret sink
}

fn write_all(sink: *Sink, text: str) -> err {
    if sink.capturing {
        var copy_at = 0usize
        while copy_at < text.len {
            if sink.count == sink.capture.len { ret DiagnosticWrite }
            sink.capture[sink.count] = text[copy_at]
            sink.count += 1usize
            copy_at += 1usize
        }
        ret ok
    }
    if sink.pending_header.len != 0usize {
        let held = sink.pending_header
        sink.pending_header = ""
        try write_all(sink, held)
    }
    var at = 0usize
    while at < text.len {
        let (written, write_error) = os.write(sink.file, text[at..])
        if write_error != ok { ret write_error }
        if written == 0usize { ret DiagnosticWrite }
        at += written
    }
    ret ok
}

fn write_bytes(file: os.File, bytes: []u8) -> err {
    var at = 0usize
    while at < bytes.len {
        let (written, write_error) = os.write(file, bytes[at..])
        if write_error != ok { ret write_error }
        if written == 0usize { ret DiagnosticWrite }
        at += written
    }
    ret ok
}

// An executable for `os_name`: the bytes, then mode 0755 when the target is Linux or macOS, so
// the file runs where it was written (D291). A Windows host keeps its one bit as is.
fn save_executable(a: *mem.Arena, path: str, bytes: []u8, os_name: str) -> err {
    try save_bytes(a, path, bytes)
    if same(os_name, "linux") || same(os_name, "macos") { try os.set_mode(a, path, 493u32) }
    ret ok
}

// `apply-plan PLAN --root DIR [--project-src DIR] [--json]` (D481, H29): the plans the
// compiler writes -- `plan-rename-file`, `plan-add-parameter-file`,
// `plan-change-signature-file`, `plan-replace-expression-file` -- applied by the
// compiler. Every `precondition`'s file must hash as recorded, or nothing is written
// (E-TOOL-0003, exit 2); the edits go on per file from the highest offset down, so
// the earlier spans stay valid; each file is published whole through `.tmp` and one
// replace. The `postcondition` is printed for the caller to check. Sources resolve by
// root: `operand` under --root, `project-src` under --project-src (default --root).
// `scripts/apply_plan.py` (D376) was the only applier before this.
// (D1552) `--also PLAN` adds a plan over another program, the `--root` and
// `--project-src` after it being that program's: all the plans apply in one
// transaction (its lock and journal under the first root) or none does. A file
// two plans name (a shared library) is read once and must hash as both record;
// an edit both make is made once, and any other overlap refuses the apply. The
// postconditions are joined with "; ".
// ponytail: one file reached through two spellings of its path counts as two.
const PLAN_FILES: usize = 64usize
const PLAN_GROUPS: usize = 8usize

// (D1552) One plan of an apply: the plan file and its program's roots.
type PlanGroup = struct { plan: str, root: str, project_src: str }

// (D1552) What the plans of an apply name, gathered across them: each file once
// (its path, text, digest and the plan's spelling), the edits, whether a plan
// failed, and the postconditions joined.
type PlanTables = struct { paths: []str, texts: []str, digests: []str, names: []str, edit_file: []usize, edit_start: []usize, edit_end: []usize, edit_text: []str, files: usize, edits: usize, failed: bool, postcondition: str }

// (D1552) One plan's records into the tables, refused as `apply-plan` refuses.
fn plan_collect(a: *mem.Arena, sink: *Sink, plan: str, root: str, project_src: str, t: *PlanTables) -> err {
    var succeeded = false
    var line_start = 0usize
    while line_start < plan.len {
        var line_end = line_start
        while line_end < plan.len && plan[line_end] != 10u8 { line_end += 1usize }
        let line = plan[line_start..line_end]
        line_start = line_end + 1usize
        let kind = json_str_after(line, "\"record\":\"")
        if same(kind, "result") {
            if json_key_at(line, "\"ok\":true") != line.len { succeeded = true }
        }
        if same(kind, "precondition") {
            let (path, path_error) = plan_source_path(a, line, root, project_src)
            if path_error != ok { ret apply_plan_refused(sink, "E-TOOL-9999", "a precondition names a source root apply-plan has no directory for") }
            var known = 0usize
            while known < t.files && !same(t.paths[known], path) { known += 1usize }
            if known < t.files {
                if !same(t.digests[known], json_str_after(line, "\"sha256\":\"")) { ret apply_plan_refused_file(sink, "E-TOOL-0003", json_str_after(line, "\"path\":\""), " changed since the plan was made; nothing applied") }
            } else {
                if PLAN_FILES == t.files { ret apply_plan_refused(sink, "E-TOOL-9999", "the plan names more files than apply-plan holds") }
                let (text, read_error) = graph.load_file(a, path)
                if read_error != ok { ret apply_plan_refused_file(sink, "E-TOOL-0003", json_str_after(line, "\"path\":\""), " cannot be read; nothing applied") }
                let (digest, digest_error) = artifact_hash.sha256_hex(a, text)
                if digest_error != ok { ret digest_error }
                if !same(digest, json_str_after(line, "\"sha256\":\"")) { ret apply_plan_refused_file(sink, "E-TOOL-0003", json_str_after(line, "\"path\":\""), " changed since the plan was made; nothing applied") }
                t.paths[t.files] = path
                t.texts[t.files] = text
                t.digests[t.files] = digest
                t.names[t.files] = json_str_after(line, "\"path\":\"")
                t.files += 1usize
            }
        }
        if same(kind, "edit") {
            if t.edit_file.len == t.edits { ret apply_plan_refused(sink, "E-TOOL-9999", "the plan has more edits than apply-plan holds") }
            // An edit the generator owns (D512, H19): the text is regenerated from its
            // input, so applying it here would be undone; the record names the original.
            if json_key_at(line, "\"owner\":\"generator\"") != line.len { ret apply_plan_refused(sink, "E-TOOL-0003", "an edit lies in generated text a generator owns; make it in the original the edit names; nothing applied") }
            let (path, path_error) = plan_source_path(a, line, root, project_src)
            if path_error != ok { ret apply_plan_refused(sink, "E-TOOL-9999", "an edit names a source root apply-plan has no directory for") }
            var file_at = 0usize
            while file_at < t.files && !same(t.paths[file_at], path) { file_at += 1usize }
            if file_at == t.files { ret apply_plan_refused(sink, "E-TOOL-0003", "an edit names a file with no precondition; nothing applied") }
            let start = json_usize_after(line, "\"byte_start\":")
            let end = json_usize_after(line, "\"byte_end\":")
            if start > end || end > t.texts[file_at].len { ret apply_plan_refused(sink, "E-TOOL-0003", "an edit's span lies outside its file; nothing applied") }
            let (replacement, replacement_error) = json_unescaped_after(a, line, "\"replacement\":\"")
            if replacement_error != ok { ret replacement_error }
            // (D1552) The same edit from another plan is made once.
            var twin = false
            var seen = 0usize
            while seen < t.edits {
                if t.edit_file[seen] == file_at && t.edit_start[seen] == start && t.edit_end[seen] == end && same(t.edit_text[seen], replacement) { twin = true }
                seen += 1usize
            }
            if !twin {
                t.edit_file[t.edits] = file_at
                t.edit_start[t.edits] = start
                t.edit_end[t.edits] = end
                t.edit_text[t.edits] = replacement
                t.edits += 1usize
            }
        }
        if same(kind, "postcondition") {
            let checked = json_str_after(line, "\"check\":\"")
            if t.postcondition.len == 0usize {
                t.postcondition = checked
            } else {
                if checked.len != 0usize {
                    let (joined, joined_error) = mem.alloc[u8](a, t.postcondition.len + checked.len + 2usize)
                    if joined_error != ok { ret joined_error }
                    var n = nptest_append(joined, 0usize, t.postcondition)
                    n = nptest_append(joined, n, "; ")
                    n = nptest_append(joined, n, checked)
                    t.postcondition = joined[0usize..n]
                }
            }
        }
    }
    if !succeeded { t.failed = true }
    ret ok
}

fn apply_plan_command(a: *mem.Arena, args: []str) -> err {
    var out = stderr_sink()
    out.file = os.stdout()
    var report = stderr_sink()
    var root = ""
    var project_src = ""
    var has_root = false
    var json = false
    var recover = false
    var fault_kind = 0usize
    var fault_after = 0usize
    var groups: [8]PlanGroup = zero
    groups[0usize].plan = args[2usize]
    var group_count = 1usize
    var at = 2usize
    while at < args.len {
        if same(args[at], "--json") { json = true }
        // (D1552) `--also PLAN` opens the next program's plan.
        if same(args[at], "--also") && at + 1usize < args.len {
            if PLAN_GROUPS == group_count { ret tool_usage() }
            groups[group_count].plan = args[at + 1usize]
            group_count += 1usize
            at += 1usize
        }
        if same(args[at], "--recover") { recover = true }
        // `--fault-apply N` (D1519): the apply dies after N files are replaced, as a
        // crash would, the journal and the lock left for `--recover`.
        if same(args[at], "--fault-apply") && at + 1usize < args.len {
            fault_kind = 1usize
            fault_after = decimal_value(args[at + 1usize])
            at += 1usize
        }
        // `--fault-edit N`: a writer that does not take the lock edits the file the
        // apply is about to replace after N, which the check before it must catch.
        if same(args[at], "--fault-edit") && at + 1usize < args.len {
            fault_kind = 2usize
            fault_after = decimal_value(args[at + 1usize])
            at += 1usize
        }
        if same(args[at], "--root") && at + 1usize < args.len {
            groups[group_count - 1usize].root = args[at + 1usize]
            if group_count == 1usize {
                root = args[at + 1usize]
                has_root = true
            }
            at += 1usize
        }
        if same(args[at], "--project-src") && at + 1usize < args.len {
            groups[group_count - 1usize].project_src = args[at + 1usize]
            if group_count == 1usize { project_src = args[at + 1usize] }
            at += 1usize
        }
        at += 1usize
    }
    if !has_root { ret tool_usage() }
    if project_src.len == 0usize { project_src = root }
    var grouped = 0usize
    while grouped < group_count {
        if groups[grouped].root.len == 0usize { ret tool_usage() }
        if groups[grouped].project_src.len == 0usize { groups[grouped].project_src = groups[grouped].root }
        grouped += 1usize
    }
    // Refusals go to stderr as text, or into the stream as records.
    var sink = &report
    if json {
        out.json = true
        sink = &out
        try write_all(&out, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"apply-plan\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    }
    let (dot_dir, dot_dir_error) = transaction_dir(a, root)
    if dot_dir_error != ok { ret apply_plan_refused(sink, "E-TOOL-9999", "`.neper` cannot be made under the root") }
    if recover { ret recover_transaction(a, &out, sink, dot_dir, json) }
    // (D1552) Every plan read before anything is sized.
    var plans: [8]str = zero
    var plan_edits = 0usize
    grouped = 0usize
    while grouped < group_count {
        let (plan, plan_error) = graph.load_file(a, groups[grouped].plan)
        if plan_error != ok { ret apply_plan_refused(sink, "E-CLI-9999", "the plan cannot be read") }
        plans[grouped] = plan
        // Size the edit tables from the plans (D562, H29): compiler-wide structured
        // changes legitimately exceed the former fixed cap of 4,096 edits.
        var count_start = 0usize
        while count_start < plan.len {
            var count_end = count_start
            while count_end < plan.len && plan[count_end] != 10u8 { count_end += 1usize }
            if same(json_str_after(plan[count_start..count_end], "\"record\":\""), "edit") { plan_edits += 1usize }
            count_start = count_end + 1usize
        }
        grouped += 1usize
    }
    let edit_capacity = plan_edits + 1usize
    let (file_paths, file_paths_error) = mem.alloc[str](a, PLAN_FILES)
    if file_paths_error != ok { ret file_paths_error }
    let (file_texts, file_texts_error) = mem.alloc[str](a, PLAN_FILES)
    if file_texts_error != ok { ret file_texts_error }
    // (D1519) Each file's precondition digest and spelling, and its new bytes.
    let (file_digests, file_digests_error) = mem.alloc[str](a, PLAN_FILES)
    if file_digests_error != ok { ret file_digests_error }
    let (file_names, file_names_error) = mem.alloc[str](a, PLAN_FILES)
    if file_names_error != ok { ret file_names_error }
    let (file_results, file_results_error) = mem.alloc[[]u8](a, PLAN_FILES)
    if file_results_error != ok { ret file_results_error }
    let (file_edits, file_edits_error) = mem.alloc[usize](a, PLAN_FILES)
    if file_edits_error != ok { ret file_edits_error }
    let (edit_file, edit_file_error) = mem.alloc[usize](a, edit_capacity)
    if edit_file_error != ok { ret edit_file_error }
    let (edit_start, edit_start_error) = mem.alloc[usize](a, edit_capacity)
    if edit_start_error != ok { ret edit_start_error }
    let (edit_end, edit_end_error) = mem.alloc[usize](a, edit_capacity)
    if edit_end_error != ok { ret edit_end_error }
    let (edit_text, edit_text_error) = mem.alloc[str](a, edit_capacity)
    if edit_text_error != ok { ret edit_text_error }
    let (edit_order, edit_order_error) = mem.alloc[usize](a, edit_capacity)
    if edit_order_error != ok { ret edit_order_error }
    var tables = PlanTables { paths: file_paths, texts: file_texts, digests: file_digests, names: file_names, edit_file: edit_file, edit_start: edit_start, edit_end: edit_end, edit_text: edit_text, files: 0usize, edits: 0usize, failed: false, postcondition: "" }
    grouped = 0usize
    while grouped < group_count {
        try plan_collect(a, sink, plans[grouped], groups[grouped].root, groups[grouped].project_src, &tables)
        grouped += 1usize
    }
    let file_count = tables.files
    let edit_count = tables.edits
    let postcondition = tables.postcondition
    if tables.failed { ret apply_plan_refused(sink, "E-TOOL-0003", "the plan did not succeed; nothing applied") }
    // Per file, order the original spans and build the result once (D562). Splicing
    // a fresh full-file copy for each edit exhausted the ordinary 64 MiB arena on a
    // compiler-wide plan even after its edit table had grown to fit.
    var file_at = 0usize
    while file_at < file_count {
        var ordered = 0usize
        var edit_at = 0usize
        while edit_at < edit_count {
            if edit_file[edit_at] == file_at {
                var slot = ordered
                while slot > 0usize && edit_start[edit_order[slot - 1usize]] > edit_start[edit_at] {
                    edit_order[slot] = edit_order[slot - 1usize]
                    slot = slot - 1usize
                }
                edit_order[slot] = edit_at
                ordered += 1usize
            }
            edit_at += 1usize
        }
        if ordered != 0usize {
            let original = file_texts[file_at]
            var final_len = original.len
            var cursor = 0usize
            var order_at = 0usize
            while order_at < ordered {
                let edit = edit_order[order_at]
                if edit_start[edit] < cursor { ret apply_plan_refused(sink, "E-TOOL-0003", "edits overlap; nothing applied") }
                final_len = final_len - (edit_end[edit] - edit_start[edit]) + edit_text[edit].len
                cursor = edit_end[edit]
                order_at += 1usize
            }
            let (bytes, bytes_error) = mem.alloc[u8](a, final_len)
            if bytes_error != ok { ret bytes_error }
            var n = 0usize
            cursor = 0usize
            order_at = 0usize
            while order_at < ordered {
                let edit = edit_order[order_at]
                n = nptest_append(bytes, n, original[cursor..edit_start[edit]])
                n = nptest_append(bytes, n, edit_text[edit])
                cursor = edit_end[edit]
                order_at += 1usize
            }
            n = nptest_append(bytes, n, original[cursor..original.len])
            file_results[file_at] = bytes[0usize..n]
        }
        file_edits[file_at] = ordered
        file_at += 1usize
    }
    try apply_transaction(a, sink, dot_dir, file_paths[0usize..file_count], file_names[0usize..file_count], file_texts[0usize..file_count], file_digests[0usize..file_count], file_results[0usize..file_count], file_edits[0usize..file_count], fault_kind, fault_after)
    file_at = 0usize
    while file_at < file_count && !json {
        if file_edits[file_at] != 0usize {
            try write_all(&out, "applied ")
            try write_usize(&out, file_edits[file_at])
            try write_all(&out, " edits to ")
            try write_all(&out, file_paths[file_at])
            try write_all(&out, "\n")
        }
        file_at += 1usize
    }
    if !json {
        if postcondition.len != 0usize {
            try write_all(&out, "postcondition: ")
            try write_all(&out, postcondition)
            try write_all(&out, "\n")
        }
        ret ok
    }
    try write_all(&out, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"edits\":")
    try write_usize(&out, edit_count)
    try write_all(&out, ",\"files\":")
    try write_usize(&out, file_count)
    try write_all(&out, ",\"postcondition\":")
    try write_json_string(&out, postcondition)
    ret write_all(&out, "}}\n")
}

// (D1554, C053, H08) `context-file --symbol` over a program that does not check,
// for a subject that did: the check's diagnostic as a record, captured, and the
// subject's page with it, partial. `tool.NotChecked` when the subject has none.
fn partial_context(a: *mem.Arena, report: *Sink, checker: *check.Checker, loaded: *graph.Graph, args: []str, failed: []bool, check_error: err) -> err {
    let (captured, captured_error) = mem.alloc[u8](a, 16384usize)
    if captured_error != ok { ret captured_error }
    var diagnostic = capture_sink(captured)
    diagnostic.json = true
    try print_check_diagnostic(&diagnostic, loaded, checker, check_error)
    // The record is the captured text up to its first newline.
    var line_end = 0usize
    while line_end < diagnostic.count && line_end < captured.len && captured[line_end] != 10u8 { line_end += 1usize }
    let line = captured[0usize..line_end]
    var budget = 64usize
    var byte_budget = 0usize
    var cursor = 0usize
    var checks = "retained"
    var flag_at = 9usize
    while flag_at < args.len {
        if same(args[flag_at], "--unchecked") {
            checks = "off"
            flag_at += 1usize
        } else {
            if flag_at + 1usize >= args.len { break }
            if same(args[flag_at], "--budget") && decimal_ok(args[flag_at + 1usize]) { budget = decimal_value(args[flag_at + 1usize]) }
            if same(args[flag_at], "--bytes") && decimal_ok(args[flag_at + 1usize]) { byte_budget = decimal_value(args[flag_at + 1usize]) }
            if same(args[flag_at], "--cursor") && decimal_ok(args[flag_at + 1usize]) { cursor = decimal_value(args[flag_at + 1usize]) }
            flag_at += 2usize
        }
    }
    var target_storage: [64]u8 = zero
    var target_at = tool.nptest_copy(target_storage[..], 0usize, args[4usize])
    target_storage[target_at] = 45u8
    target_at = tool.nptest_copy(target_storage[..], target_at + 1usize, args[5usize])
    let answered = tool.context_json_partial(a, checker, loaded, args[8usize], budget, byte_budget, cursor, target_storage[0usize..target_at], checks, line, failed)
    // The page wrote its own header; the held one is dropped.
    if answered == ok { report.pending_header = "" }
    ret answered
}

// The file the refusal is about (D547, H29), named in the message as the plan's
// precondition spells it and carried as `symbol`, so a harness re-plans from it.
fn apply_plan_refused_file(report: *Sink, code: str, path: str, tail: str) -> err {
    var message_storage: [1024]u8 = zero
    var message = capture_sink(message_storage[..])
    try write_all(&message, "`")
    try write_all(&message, path)
    try write_all(&message, "`")
    try write_all(&message, tail)
    report.symbol_text = path
    let refused = apply_plan_refused(report, code, message_storage[..message.count])
    report.symbol_text = ""
    ret refused
}

// (D1519, H15) The transaction boundary of `apply-plan`. A project's source
// transactions coordinate through `<root>/.neper/transaction.lock`, a file made by
// one exclusive create -- atomic on both hosts -- which is the lock: an apply that
// finds it takes nothing and writes nothing. Under the lock every precondition is
// hashed again, each changed file's original is kept beside the lock as
// `transaction.N.orig` with a journal, `transaction.journal`, naming it and both
// digests, and only then are the files replaced, each by one atomic replace, each
// re-hashed just before; when one no longer holds its precondition, the files
// already replaced are put back and the apply refused. A completed apply retires the
// journal and the lock, each by one rename; the originals stay until the next apply
// writes its own. A crash leaves the journal and the lock: the next apply refuses,
// and `apply-plan --recover --root DIR` puts back every file that holds its new
// digest, leaves one that holds its original, and keeps the original of any other
// -- an edit made since -- refusing to overwrite it. Visibility: each file changes
// at once; the set is consistent to a reader that takes the lock. A writer that does
// not take it is detected, never prevented.
fn transaction_dir(a: *mem.Arena, root: str) -> (str, err) {
    let (dot_dir, dot_error) = tool.manifest_join(a, root, ".neper")
    if dot_error != ok { ret ("", dot_error) }
    let made = ensure_dir(a, dot_dir)
    if made != ok { ret ("", made) }
    ret (dot_dir, ok)
}

// `<.neper>/transaction<suffix>`.
fn transaction_file(a: *mem.Arena, dot_dir: str, suffix: str) -> (str, err) {
    let (name, name_error) = mem.alloc[u8](a, 11usize + suffix.len)
    if name_error != ok { ret ("", name_error) }
    var n = nptest_append(name, 0usize, "transaction")
    n = nptest_append(name, n, suffix)
    let (path, path_error) = tool.manifest_join(a, dot_dir, name[0usize..n])
    ret (path, path_error)
}

fn transaction_backup(a: *mem.Arena, dot_dir: str, index: usize) -> (str, err) {
    var digits: [32]u8 = zero
    var n = nptest_append(digits[..], 0usize, ".")
    n = nptest_append_decimal(digits[..], n, index)
    n = nptest_append(digits[..], n, ".orig")
    let (path, path_error) = transaction_file(a, dot_dir, digits[0usize..n])
    ret (path, path_error)
}

fn apply_transaction(a: *mem.Arena, sink: *Sink, dot_dir: str, paths: []str, names: []str, originals: []str, digests: []str, results: [][]u8, edits: []usize, fault_kind: usize, fault_after: usize) -> err {
    let (lock_path, lock_path_error) = transaction_file(a, dot_dir, ".lock")
    if lock_path_error != ok { ret lock_path_error }
    let (lock_file, locked) = os.create_new(a, lock_path)
    if locked == os.Exists { ret apply_plan_refused(sink, "E-TOOL-0003", "`.neper/transaction.lock` is held: another apply is writing these sources, or one was interrupted and `apply-plan --recover` restores its files; nothing applied") }
    if locked != ok { ret locked }
    try os.close(lock_file)
    // Every return from here on gives the lock back; a refusal exits the process, which runs no defer, so it releases first.
    defer { release_transaction(a, dot_dir) }
    // Every precondition again, under the lock.
    var at = 0usize
    while at < paths.len {
        if !file_holds(a, paths[at], digests[at]) {
            ret apply_plan_refused_file(sink, "E-TOOL-0003", names[at], " changed since the plan was made; nothing applied")
        }
        at += 1usize
    }
    // The originals and the journal, before any file is replaced.
    let (new_digests, new_digests_error) = mem.alloc[str](a, paths.len + 1usize)
    if new_digests_error != ok { ret new_digests_error }
    var journal_size = 64usize
    at = 0usize
    while at < paths.len {
        journal_size += paths[at].len * 2usize + 256usize
        at += 1usize
    }
    let (journal_storage, journal_storage_error) = mem.alloc[u8](a, journal_size)
    if journal_storage_error != ok { ret journal_storage_error }
    var journal = capture_sink(journal_storage)
    at = 0usize
    while at < paths.len {
        if edits[at] != 0usize {
            let (digest, digest_error) = artifact_hash.sha256_hex(a, results[at])
            if digest_error != ok { ret digest_error }
            new_digests[at] = digest
            let (backup, backup_error) = transaction_backup(a, dot_dir, at)
            if backup_error != ok { ret backup_error }
            let (original, original_error) = mem.alloc[u8](a, originals[at].len)
            if original_error != ok { ret original_error }
            let copied = nptest_append(original, 0usize, originals[at])
            try save_bytes(a, backup, original[0usize..copied])
            try write_all(&journal, "{\"path\":")
            try write_json_string(&journal, paths[at])
            try write_all(&journal, ",\"original_sha256\":\"")
            try write_all(&journal, digests[at])
            try write_all(&journal, "\",\"new_sha256\":\"")
            try write_all(&journal, digest)
            try write_all(&journal, "\",\"backup\":")
            try write_json_string(&journal, backup)
            try write_all(&journal, "}\n")
        }
        at += 1usize
    }
    let (journal_path, journal_path_error) = transaction_file(a, dot_dir, ".journal")
    if journal_path_error != ok { ret journal_path_error }
    try save_bytes(a, journal_path, journal_storage[0usize..journal.count])
    // The files, each checked once more just before its replace.
    var replaced = 0usize
    at = 0usize
    while at < paths.len {
        if edits[at] != 0usize {
            if fault_kind == 1usize && replaced == fault_after { os.exit(3i32) }
            if fault_kind == 2usize && replaced == fault_after { try append_fault(a, paths[at]) }
            if !file_holds(a, paths[at], digests[at]) {
                // An edit made since the lock was taken, by a writer that does not take
                // it: the files replaced so far go back, and nothing is applied.
                roll_back(a, dot_dir, paths[0usize..at], digests, new_digests, edits)
                release_transaction(a, dot_dir)
                ret apply_plan_refused_file(sink, "E-TOOL-0003", names[at], " changed during the apply; the files already written were restored; nothing applied")
            }
            try save_bytes(a, paths[at], results[at])
            replaced += 1usize
        }
        at += 1usize
    }
    release_transaction(a, dot_dir)
    ret ok
}

// `--fault-edit` (D1519): one byte appended to the file, as another writer would.
fn append_fault(a: *mem.Arena, path: str) -> err {
    let (text, read_error) = graph.load_file(a, path)
    if read_error != ok { ret read_error }
    let (bytes, bytes_error) = mem.alloc[u8](a, text.len + 1usize)
    if bytes_error != ok { ret bytes_error }
    var n = nptest_append(bytes, 0usize, text)
    n = nptest_append(bytes, n, "\n")
    ret write_file(a, path, bytes[0usize..n])
}

// Whether the file holds the digest now.
fn file_holds(a: *mem.Arena, path: str, digest: str) -> bool {
    let mark = mem.mark(a)
    let (text, read_error) = graph.load_file(a, path)
    var holds = false
    if read_error == ok {
        let (now, now_error) = artifact_hash.sha256_hex(a, text)
        holds = now_error == ok && same(now, digest)
    }
    mem.reset(a, mark)
    ret holds
}

// The replaced files among `paths` put back from their originals, each only while
// it still holds the digest the apply wrote.
fn roll_back(a: *mem.Arena, dot_dir: str, paths: []str, digests: []str, new_digests: []str, edits: []usize) {
    var at = 0usize
    while at < paths.len {
        if edits[at] != 0usize && file_holds(a, paths[at], new_digests[at]) {
            let (backup, backup_error) = transaction_backup(a, dot_dir, at)
            if backup_error == ok {
                let (original, read_error) = graph.load_file(a, backup)
                if read_error == ok {
                    let (bytes, bytes_error) = mem.alloc[u8](a, original.len)
                    if bytes_error == ok {
                        let copied = nptest_append(bytes, 0usize, original)
                        let restored = save_bytes(a, paths[at], bytes[0usize..copied])
                    }
                }
            }
        }
        at += 1usize
    }
}

// The journal retired, then the lock, each by one rename (the journal first: a lock
// without a journal is an apply that replaced nothing).
fn release_transaction(a: *mem.Arena, dot_dir: str) {
    let (journal_path, journal_path_error) = transaction_file(a, dot_dir, ".journal")
    let (journal_done, journal_done_error) = transaction_file(a, dot_dir, ".journal.done")
    if journal_path_error == ok && journal_done_error == ok { let journal_retired = os.replace(a, journal_path, journal_done, true, false) }
    let (lock_path, lock_path_error) = transaction_file(a, dot_dir, ".lock")
    let (lock_done, lock_done_error) = transaction_file(a, dot_dir, ".lock.released")
    if lock_path_error == ok && lock_done_error == ok { let lock_retired = os.replace(a, lock_path, lock_done, true, false) }
}

// `apply-plan --recover --root DIR` (D1519): an interrupted apply undone from its
// journal. A file holding its new digest gets its original back; one holding its
// original is left; any other was edited since, and its original is kept in the
// lock directory, the lock with it, and the recovery refused (E-TOOL-0003).
fn recover_transaction(a: *mem.Arena, out: *Sink, sink: *Sink, dot_dir: str, json: bool) -> err {
    let (journal_path, journal_path_error) = transaction_file(a, dot_dir, ".journal")
    if journal_path_error != ok { ret journal_path_error }
    var restored = 0usize
    var untouched = 0usize
    var conflict = ""
    var conflict_backup = ""
    var entries = 0usize
    let (journal, journal_error) = graph.load_file(a, journal_path)
    if journal_error == ok {
        var line_start = 0usize
        while line_start < journal.len {
            var line_end = line_start
            while line_end < journal.len && journal[line_end] != 10u8 { line_end += 1usize }
            let line = journal[line_start..line_end]
            line_start = line_end + 1usize
            if line.len == 0usize { continue }
            let (path, path_error) = json_unescaped_after(a, line, "\"path\":\"")
            let (backup, backup_error) = json_unescaped_after(a, line, "\"backup\":\"")
            if path_error != ok || backup_error != ok { ret apply_plan_refused(sink, "E-TOOL-9999", "the transaction journal cannot be read") }
            entries += 1usize
            if file_holds(a, path, json_str_after(line, "\"new_sha256\":\"")) {
                let (original, read_error) = graph.load_file(a, backup)
                if read_error != ok { ret apply_plan_refused(sink, "E-TOOL-9999", "an original the journal names cannot be read") }
                let (bytes, bytes_error) = mem.alloc[u8](a, original.len)
                if bytes_error != ok { ret bytes_error }
                let copied = nptest_append(bytes, 0usize, original)
                try save_bytes(a, path, bytes[0usize..copied])
                restored += 1usize
                if !json {
                    try write_all(out, "restored ")
                    try write_all(out, path)
                    try write_all(out, "\n")
                }
            } else {
                if file_holds(a, path, json_str_after(line, "\"original_sha256\":\"")) {
                    untouched += 1usize
                } else {
                    if conflict.len == 0usize {
                        conflict = path
                        conflict_backup = backup
                    }
                }
            }
        }
    }
    if conflict.len != 0usize {
        var message_storage: [2048]u8 = zero
        var message = capture_sink(message_storage[..])
        try write_all(&message, "`")
        try write_all(&message, conflict)
        try write_all(&message, "` changed since the interrupted apply and was left as it is; its original is kept at `")
        try write_all(&message, conflict_backup)
        try write_all(&message, "` and the lock stays")
        ret apply_plan_refused(sink, "E-TOOL-0003", message_storage[..message.count])
    }
    // Every file is its original again: the journal and the lock are retired.
    // An apply that died before its journal was written replaced nothing.
    release_transaction(a, dot_dir)
    if !json {
        try write_all(out, "recovered: ")
        try write_usize(out, restored)
        try write_all(out, " restored, ")
        try write_usize(out, untouched)
        try write_all(out, " untouched\n")
        ret ok
    }
    try write_all(out, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"restored\":")
    try write_usize(out, restored)
    try write_all(out, ",\"untouched\":")
    try write_usize(out, untouched)
    ret write_all(out, "}}\n")
}

fn apply_plan_refused(report: *Sink, code: str, message: str) -> err {
    try emit_command_diagnostic(report, code, message)
    if report.json { try write_all(report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"edits\":0,\"files\":0,\"diagnostics\":1}}\n") }
    os.exit(2i32)
    ret ok
}

// A record's source -- the first `"root"`/`"path"` pair of the line, the span's on
// an edit -- under the directory its root names.
// A plan `path` must stay inside its source root: not empty, not absolute, no
// drive or alternate-data-stream colon, and no `..` component on either separator.
fn plan_path_safe(path: str) -> bool {
    if path.len == 0usize { ret false }
    if path[0usize] == 47u8 || path[0usize] == 92u8 { ret false }
    var i = 0usize
    while i < path.len {
        if path[i] == 58u8 { ret false }
        if path[i] == 46u8 && i + 1usize < path.len && path[i + 1usize] == 46u8 {
            var component_start = i == 0usize || path[i - 1usize] == 47u8 || path[i - 1usize] == 92u8
            var component_end = i + 2usize
            var at_end = component_end == path.len || path[component_end] == 47u8 || path[component_end] == 92u8
            if component_start && at_end { ret false }
        }
        i += 1usize
    }
    ret true
}

fn plan_source_path(a: *mem.Arena, line: str, root: str, project_src: str) -> (str, err) {
    let source_root = json_str_after(line, "\"root\":\"")
    let path = json_str_after(line, "\"path\":\"")
    if !plan_path_safe(path) { ret ("", os.Unsupported) }
    var dir = root
    if same(source_root, "project-src") { dir = project_src }
    if !same(source_root, "operand") && !same(source_root, "project-src") { ret ("", os.Unsupported) }
    let (joined, join_error) = mem.alloc[u8](a, dir.len + 1usize + path.len)
    if join_error != ok { ret ("", join_error) }
    var n = nptest_append(joined, 0usize, dir)
    if n != 0usize && joined[n - 1usize] != 47u8 && joined[n - 1usize] != 92u8 { n = nptest_append(joined, n, "/") }
    n = nptest_append(joined, n, path)
    ret (joined[0usize..n], ok)
}

// The JSON string after `key`, its escapes undone -- `\"`, `\\`, `\/`, `\n`, `\r`,
// `\t`, `\b`, `\f` and `\uXXXX` as UTF-8, a surrogate pair as one scalar; "" when
// the key is absent. `json_str_after` stops at the first quote, escaped or not, which
// is right for a hash and wrong for a replacement.
fn json_unescaped_after(a: *mem.Arena, line: str, key: str) -> (str, err) {
    let from = json_key_at(line, key)
    if from == line.len { ret ("", ok) }
    let (out, out_error) = mem.alloc[u8](a, line.len)
    if out_error != ok { ret ("", out_error) }
    var n = 0usize
    var at = from
    while at < line.len && line[at] != 34u8 {
        if line[at] != 92u8 || at + 1usize >= line.len {
            out[n] = line[at]
            n += 1usize
            at += 1usize
        } else {
            let escaped = line[at + 1usize]
            at += 2usize
            var plain = escaped
            if escaped == 110u8 { plain = 10u8 }
            if escaped == 114u8 { plain = 13u8 }
            if escaped == 116u8 { plain = 9u8 }
            if escaped == 98u8 { plain = 8u8 }
            if escaped == 102u8 { plain = 12u8 }
            if escaped != 117u8 {
                out[n] = plain
                n += 1usize
            } else {
                var scalar = json_hex4(line, at)
                at += 4usize
                if scalar >= 55296usize && scalar < 56320usize && at + 6usize <= line.len && line[at] == 92u8 && line[at + 1usize] == 117u8 {
                    let low = json_hex4(line, at + 2usize)
                    if low >= 56320usize && low < 57344usize {
                        scalar = 65536usize + ((scalar - 55296usize) << 10usize) + (low - 56320usize)
                        at += 6usize
                    }
                }
                n = utf8_append(out, n, scalar)
            }
        }
    }
    ret (out[0usize..n], ok)
}

fn json_hex4(line: str, at: usize) -> usize {
    var value = 0usize
    var digit_at = 0usize
    while digit_at < 4usize && at + digit_at < line.len {
        let ch = usize(line[at + digit_at])
        var nibble = 0usize
        if ch >= 48usize && ch <= 57usize { nibble = ch - 48usize }
        if ch >= 97usize && ch <= 102usize { nibble = ch - 87usize }
        if ch >= 65usize && ch <= 70usize { nibble = ch - 55usize }
        value = (value << 4usize) | nibble
        digit_at += 1usize
    }
    ret value
}

fn utf8_append(out: []u8, n: usize, scalar: usize) -> usize {
    if scalar < 128usize {
        out[n] = u8(scalar)
        ret n + 1usize
    }
    if scalar < 2048usize {
        out[n] = u8(192usize | (scalar >> 6usize))
        out[n + 1usize] = u8(128usize | (scalar & 63usize))
        ret n + 2usize
    }
    if scalar < 65536usize {
        out[n] = u8(224usize | (scalar >> 12usize))
        out[n + 1usize] = u8(128usize | ((scalar >> 6usize) & 63usize))
        out[n + 2usize] = u8(128usize | (scalar & 63usize))
        ret n + 3usize
    }
    out[n] = u8(240usize | (scalar >> 18usize))
    out[n + 1usize] = u8(128usize | ((scalar >> 12usize) & 63usize))
    out[n + 2usize] = u8(128usize | ((scalar >> 6usize) & 63usize))
    out[n + 3usize] = u8(128usize | (scalar & 63usize))
    ret n + 4usize
}

// `compare-manifests A B [--json]` (D482): two build manifests held against each
// other, the reproducible-build check D261 asked for as a command. What is compared
// is what identifies a build: `target`, `mode`, `root_module`, `tool_version`,
// `options.checks`; every input by its path and hash; every dependency by its module
// and both hashes; every artifact by its kind, target and hash -- not its path, which
// is where the bytes were written and not what they are. Plain, one line per
// difference and `manifests agree` or `manifests differ (N)`, exit 1 when they
// differ; with `--json`, a `difference` record each and the result's `same`.
// ponytail: a key scan over the manifest the compiler writes, as the other readers.
fn compare_manifests_command(a: *mem.Arena, args: []str) -> err {
    var out = stderr_sink()
    out.file = os.stdout()
    var report = stderr_sink()
    let json = compare_flag(args, "--json")
    let cross_host = compare_flag(args, "--cross-host")
    var sink = &report
    if json {
        out.json = true
        sink = &out
        try write_all(&out, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"compare-manifests\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    }
    let (left, left_error) = graph.load_file(a, args[2usize])
    if left_error != ok { ret compare_refused(sink, "the first manifest cannot be read") }
    let (right, right_error) = graph.load_file(a, args[3usize])
    if right_error != ok { ret compare_refused(sink, "the second manifest cannot be read") }
    if !same(json_str_after(left, "\"schema\":\""), "neper-build-manifest") || !same(json_str_after(right, "\"schema\":\""), "neper-build-manifest") { ret compare_refused(sink, "an operand is not a build manifest") }
    var differences = 0usize
    // Across hosts (D4304) only the architecture of the target is held to agree: the OS is
    // what the two builds differ by on purpose.
    if cross_host {
        try compare_scalar(&out, &differences, "target.arch", target_arch(json_str_after(left, "\"target\":\"")), target_arch(json_str_after(right, "\"target\":\"")))
    } else {
        try compare_scalar(&out, &differences, "target", json_str_after(left, "\"target\":\""), json_str_after(right, "\"target\":\""))
    }
    try compare_scalar(&out, &differences, "mode", json_str_after(left, "\"mode\":\""), json_str_after(right, "\"mode\":\""))
    try compare_scalar(&out, &differences, "root_module", json_str_after(left, "\"root_module\":\""), json_str_after(right, "\"root_module\":\""))
    try compare_scalar(&out, &differences, "tool_version", json_str_after(left, "\"tool_version\":\""), json_str_after(right, "\"tool_version\":\""))
    try compare_scalar(&out, &differences, "options.checks", json_str_after(left, "\"checks\":\""), json_str_after(right, "\"checks\":\""))
    try compare_scalar(&out, &differences, "options.cpu", json_str_after(left, "\"cpu\":\""), json_str_after(right, "\"cpu\":\""))
    var left_inputs = json_array_after(left, "\"inputs\":[")
    var right_inputs = json_array_after(right, "\"inputs\":[")
    var left_dependencies = json_array_after(left, "\"dependencies\":[")
    var right_dependencies = json_array_after(right, "\"dependencies\":[")
    if cross_host {
        // A file that is a per-target variant (`e/os.windows.e`) is the host's own, and so is the
        // module it stands for (`e.os`): neither is held to agree, because each host builds its own.
        let (variants, variants_error) = host_variant_modules(a, left_inputs, right_inputs)
        if variants_error != ok { ret variants_error }
        let (kept_left_inputs, left_inputs_error) = without_host_entries(a, left_inputs, "\"path\":\"", variants, true)
        if left_inputs_error != ok { ret left_inputs_error }
        let (kept_right_inputs, right_inputs_error) = without_host_entries(a, right_inputs, "\"path\":\"", variants, true)
        if right_inputs_error != ok { ret right_inputs_error }
        let (kept_left_dependencies, left_dependencies_error) = without_host_entries(a, left_dependencies, "\"module\":\"", variants, false)
        if left_dependencies_error != ok { ret left_dependencies_error }
        let (kept_right_dependencies, right_dependencies_error) = without_host_entries(a, right_dependencies, "\"module\":\"", variants, false)
        if right_dependencies_error != ok { ret right_dependencies_error }
        left_inputs = kept_left_inputs
        right_inputs = kept_right_inputs
        left_dependencies = kept_left_dependencies
        right_dependencies = kept_right_dependencies
    }
    try compare_entries(a, &out, &differences, "input", left_inputs, right_inputs, "\"path\":\"", "\"sha256\":\"", "")
    try compare_entries(a, &out, &differences, "dependency", left_dependencies, right_dependencies, "\"module\":\"", "\"interface_sha256\":\"", "\"body_sha256\":\"")
    // Assets by logical name and hash. Libraries by their requested name and the file's hash, not
    // where it was found (D1685, T022) -- and not across hosts, whose libraries are the host's own
    // (kernel32, libc.so.6), nor artifacts, which differ by design.
    if !cross_host {
        try compare_entries(a, &out, &differences, "library", json_array_after(left, "\"libraries\":["), json_array_after(right, "\"libraries\":["), "\"requested\":\"", "\"sha256\":\"", "")
    }
    try compare_entries(a, &out, &differences, "asset", json_array_after(left, "\"assets\":["), json_array_after(right, "\"assets\":["), "\"name\":\"", "\"sha256\":\"", "")
    if !cross_host {
        try compare_artifacts(a, &out, &differences, json_array_after(left, "\"artifacts\":["), json_array_after(right, "\"artifacts\":["))
    }
    if json {
        try write_all(&out, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"same\":")
        if differences == 0usize { try write_all(&out, "true") } else { try write_all(&out, "false") }
        try write_all(&out, ",\"differences\":")
        try write_usize(&out, differences)
        if cross_host { try write_all(&out, ",\"cross_host\":true") }
        ret write_all(&out, "}}\n")
    }
    if differences == 0usize { ret write_all(&out, "manifests agree\n") }
    try write_all(&out, "manifests differ (")
    try write_usize(&out, differences)
    try write_all(&out, ")\n")
    os.exit(1i32)
    ret ok
}

// The flags after the two manifests are `--json` and `--cross-host`, each at most once.
fn compare_flags_ok(args: []str) -> bool {
    var at = 4usize
    while at < args.len {
        if !same(args[at], "--json") && !same(args[at], "--cross-host") { ret false }
        at += 1usize
    }
    ret true
}

fn compare_flag(args: []str, flag: str) -> bool {
    var at = 4usize
    while at < args.len {
        if same(args[at], flag) { ret true }
        at += 1usize
    }
    ret false
}

// `x64` of `x64-windows`.
fn target_arch(triple: str) -> str {
    var at = 0usize
    while at < triple.len && triple[at] != 45u8 { at += 1usize }
    ret triple[0usize..at]
}

fn ends_with_text(text: str, suffix: str) -> bool {
    if text.len < suffix.len { ret false }
    ret same(text[text.len - suffix.len..text.len], suffix)
}

// A helper module only one host's variant imports, named for that host (`win_heap.e`, which
// `os.windows.e` imports): the host's own, as its variant is.
// ponytail: a name prefix, not the import graph; a host-only helper must be named `win_`.
fn host_private_path(path: str) -> bool {
    var base = path.len
    while base > 0usize && path[base - 1usize] != 47u8 { base = base - 1usize }
    ret path.len >= base + 4usize && path[base] == 119u8 && path[base + 1usize] == 105u8 && path[base + 2usize] == 110u8 && path[base + 3usize] == 95u8
}

// A per-target variant of a module's file, `os.windows.e` beside `os.linux.e`.
fn host_variant_path(path: str) -> bool {
    if host_private_path(path) { ret true }
    if ends_with_text(path, ".windows.e") { ret true }
    if ends_with_text(path, ".linux.e") { ret true }
    if ends_with_text(path, ".macos.e") { ret true }
    if ends_with_text(path, ".freebsd.e") { ret true }
    if ends_with_text(path, ".android.e") { ret true }
    ret ends_with_text(path, ".ios.e")
}

// The module a variant file stands for, one name and a newline each, from the inputs of both
// manifests: `e/os.windows.e` is `e.os`.
fn host_variant_modules(a: *mem.Arena, left: str, right: str) -> (str, err) {
    let (buffer, buffer_error) = mem.alloc[u8](a, left.len + right.len + 2usize)
    if buffer_error != ok { ret ("", buffer_error) }
    var n = 0usize
    var pass = 0usize
    while pass < 2usize {
        var array = left
        if pass == 1usize { array = right }
        var at = 0usize
        while true {
            let (start, end, found) = json_next_object(array, at)
            if !found { break }
            let path = json_str_after(array[start..end], "\"path\":\"")
            if host_variant_path(path) {
                // Without the `.e`, then without the `.<os>` before it.
                var stop = path.len - 2usize
                if !host_private_path(path) {
                    while stop > 0usize && path[stop - 1usize] != 46u8 { stop = stop - 1usize }
                    if stop > 0usize { stop = stop - 1usize }
                }
                var i = 0usize
                while i < stop {
                    var byte = path[i]
                    if byte == 47u8 { byte = 46u8 }
                    buffer[n] = byte
                    n += 1usize
                    i += 1usize
                }
                buffer[n] = 10u8
                n += 1usize
            }
            at = end
        }
        pass += 1usize
    }
    ret (buffer[0usize..n], ok)
}

fn line_listed(lines: str, name: str) -> bool {
    var at = 0usize
    while at < lines.len {
        var stop = at
        while stop < lines.len && lines[stop] != 10u8 { stop += 1usize }
        if same(lines[at..stop], name) { ret true }
        at = stop + 1usize
    }
    ret false
}

// The objects of `array` that are the host's own: an input whose path is a per-target variant
// (`by_path`), or a dependency whose module has one, are left out.
fn without_host_entries(a: *mem.Arena, array: str, name_key: str, variants: str, by_path: bool) -> (str, err) {
    let (buffer, buffer_error) = mem.alloc[u8](a, array.len + 1usize)
    if buffer_error != ok { ret ("", buffer_error) }
    var n = 0usize
    var at = 0usize
    while true {
        let (start, end, found) = json_next_object(array, at)
        if !found { break }
        let name = json_str_after(array[start..end], name_key)
        var host_own = false
        if by_path { host_own = host_variant_path(name) } else { host_own = line_listed(variants, name) }
        if !host_own {
            var i = start
            while i < end {
                buffer[n] = array[i]
                n += 1usize
                i += 1usize
            }
        }
        at = end
    }
    ret (buffer[0usize..n], ok)
}

fn compare_refused(report: *Sink, message: str) -> err {
    try emit_command_diagnostic(report, "E-CLI-9999", message)
    if report.json { try write_all(report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"same\":false,\"differences\":0,\"diagnostics\":1}}\n") }
    os.exit(2i32)
    ret ok
}

// One difference, as a line or a record: `kind` what was compared, `name` which
// one, and the two values, "" for a side that has no such entry.
fn difference(out: *Sink, differences: *usize, kind: str, name: str, left: str, right: str) -> err {
    *differences += 1usize
    if !out.json {
        try write_all(out, kind)
        if name.len != 0usize {
            try write_all(out, " ")
            try write_all(out, name)
        }
        if left.len == 0usize { ret write_all(out, ": only in the second\n") }
        if right.len == 0usize { ret write_all(out, ": only in the first\n") }
        try write_all(out, ": ")
        try write_all(out, left)
        try write_all(out, " / ")
        try write_all(out, right)
        ret write_all(out, "\n")
    }
    try write_all(out, "{\"record\":\"difference\",\"kind\":")
    try write_json_string(out, kind)
    try write_all(out, ",\"name\":")
    try write_json_string(out, name)
    try write_all(out, ",\"left\":")
    if left.len == 0usize { try write_all(out, "null") } else { try write_json_string(out, left) }
    try write_all(out, ",\"right\":")
    if right.len == 0usize { try write_all(out, "null") } else { try write_json_string(out, right) }
    ret write_all(out, "}\n")
}

fn compare_scalar(out: *Sink, differences: *usize, kind: str, left: str, right: str) -> err {
    if same(left, right) { ret ok }
    ret difference(out, differences, kind, "", left, right)
}

// The text of the array after `key`, without its brackets: the depth counts every
// bracket and brace outside a string, so a nested array is skipped whole.
fn json_array_after(document: str, key: str) -> str {
    let from = json_key_at(document, key)
    if from == document.len { ret "" }
    var depth = 1usize
    var in_string = false
    var at = from
    while at < document.len {
        let byte = document[at]
        if in_string {
            if byte == 92u8 { at += 1usize }
            if byte == 34u8 { in_string = false }
        } else {
            if byte == 34u8 { in_string = true }
            if byte == 91u8 || byte == 123u8 { depth += 1usize }
            if byte == 93u8 || byte == 125u8 {
                depth = depth - 1usize
                if depth == 0usize { ret document[from..at] }
            }
        }
        at += 1usize
    }
    ret document[from..document.len]
}

// The object beginning at `at` in an array's text: its end just past the `}`, or
// `text.len` when none begins there.
fn json_object_end(text: str, at: usize) -> usize {
    var depth = 0usize
    var in_string = false
    var here = at
    while here < text.len {
        let byte = text[here]
        if in_string {
            if byte == 92u8 { here += 1usize }
            if byte == 34u8 { in_string = false }
        } else {
            if byte == 34u8 { in_string = true }
            if byte == 123u8 || byte == 91u8 { depth += 1usize }
            if byte == 125u8 || byte == 93u8 {
                if depth == 0usize { ret text.len }
                depth = depth - 1usize
                if depth == 0usize { ret here + 1usize }
            }
        }
        here += 1usize
    }
    ret text.len
}

// The next object of an array's text from `at`: its span, or none.
fn json_next_object(text: str, at: usize) -> (usize, usize, bool) {
    var start = at
    while start < text.len && text[start] != 123u8 { start += 1usize }
    if start == text.len { ret (0usize, 0usize, false) }
    let end = json_object_end(text, start)
    ret (start, end, true)
}

// The object of `array` whose `name_key` is `name`: its text, or "".
fn json_find_object(array: str, name_key: str, name: str) -> str {
    var at = 0usize
    while true {
        let (start, end, found) = json_next_object(array, at)
        if !found { ret "" }
        if same(json_str_after(array[start..end], name_key), name) { ret array[start..end] }
        at = end
    }
    ret ""
}

// Two arrays of named entries -- inputs by path, dependencies by module -- held
// against each other by name: an entry on one side only, or one whose hashes
// differ, is a difference. `second_key` is "" for an entry with one hash.
fn compare_entries(a: *mem.Arena, out: *Sink, differences: *usize, kind: str, left: str, right: str, name_key: str, hash_key: str, second_key: str) -> err {
    var at = 0usize
    while true {
        let (start, end, found) = json_next_object(left, at)
        if !found { break }
        let entry = left[start..end]
        let name = json_str_after(entry, name_key)
        let other = json_find_object(right, name_key, name)
        let (shown, shown_error) = json_unescaped_after(a, entry, name_key)
        if shown_error != ok { ret shown_error }
        if other.len == 0usize {
            try difference(out, differences, kind, shown, json_str_after(entry, hash_key), "")
        } else {
            let mine = json_str_after(entry, hash_key)
            let theirs = json_str_after(other, hash_key)
            if !same(mine, theirs) { try difference(out, differences, kind, shown, mine, theirs) }
            if second_key.len != 0usize {
                let mine_body = json_str_after(entry, second_key)
                let theirs_body = json_str_after(other, second_key)
                if same(mine, theirs) && !same(mine_body, theirs_body) { try difference(out, differences, kind, shown, mine_body, theirs_body) }
            }
        }
        at = end
    }
    at = 0usize
    while true {
        let (start, end, found) = json_next_object(right, at)
        if !found { break }
        let entry = right[start..end]
        let name = json_str_after(entry, name_key)
        if json_find_object(left, name_key, name).len == 0usize {
            let (shown, shown_error) = json_unescaped_after(a, entry, name_key)
            if shown_error != ok { ret shown_error }
            try difference(out, differences, kind, shown, "", json_str_after(entry, hash_key))
        }
        at = end
    }
    ret ok
}

// Artifacts by what they are, not where they were written: an artifact of the
// first with no artifact of the second of the same kind, target and hash is a
// difference named by its path, and the other way round.
fn compare_artifacts(a: *mem.Arena, out: *Sink, differences: *usize, left: str, right: str) -> err {
    var pass = 0usize
    while pass < 2usize {
        var mine = left
        var theirs = right
        if pass == 1usize {
            mine = right
            theirs = left
        }
        var at = 0usize
        while true {
            let (start, end, found) = json_next_object(mine, at)
            if !found { break }
            let entry = mine[start..end]
            let hash = json_str_after(entry, "\"sha256\":\"")
            var matched = false
            var other_at = 0usize
            while !matched {
                let (other_start, other_end, other_found) = json_next_object(theirs, other_at)
                if !other_found { break }
                let other = theirs[other_start..other_end]
                if same(json_str_after(other, "\"sha256\":\""), hash) && same(json_str_after(other, "\"kind\":\""), json_str_after(entry, "\"kind\":\"")) && same(json_str_after(other, "\"target\":\""), json_str_after(entry, "\"target\":\"")) { matched = true }
                other_at = other_end
            }
            if !matched {
                let (shown, shown_error) = json_unescaped_after(a, entry, "\"path\":\"")
                if shown_error != ok { ret shown_error }
                if pass == 0usize { try difference(out, differences, "artifact", shown, hash, "") }
                if pass == 1usize { try difference(out, differences, "artifact", shown, "", hash) }
            }
            at = end
        }
        pass += 1usize
    }
    ret ok
}

// Published, not written in place (D343, H24): the bytes go to a private sibling and the
// name is taken by one atomic replace, so no reader -- a concurrent build, the next
// build after a crash -- ever sees a file that is part of one; a write that dies
// leaves its staging file, which nothing reads, and the previous file, which is whole.
// Random exclusive creation ignores stale files and never opens a supplied link.
fn stage_bytes(a: *mem.Arena, path: str, bytes: []u8) -> (str, err) {
    // `fs.temp_file` uses this same host primitive; its library syntax is beyond
    // the bootstrap subset that must compile main.e.
    let (prefix, prefix_error) = with_suffix(a, dirname(path), ".neper-stage-")
    if prefix_error != ok { ret ("", prefix_error) }
    var attempt = 0usize
    while attempt < 16usize {
        var random: [12]u8 = zero
        let random_error = os.random(random[0usize..])
        if random_error != ok { ret ("", random_error) }
        var hex: [24]u8 = zero
        var at = 0usize
        while at < random.len {
            hex[at * 2usize] = artifact_hash.sha_hex_digit(usize(random[at] >> 4u8))
            hex[at * 2usize + 1usize] = artifact_hash.sha_hex_digit(usize(random[at] & 15u8))
            at += 1usize
        }
        let (staged, staged_error) = with_suffix(a, prefix, hex[0usize..])
        if staged_error != ok { ret ("", staged_error) }
        let (file, open_error) = os.create_new_with_mode(a, staged, 420u32)
        if open_error == os.Exists {
            attempt += 1usize
            continue
        }
        if open_error != ok { ret ("", open_error) }
        let write_error = write_bytes(file, bytes)
        let close_error = os.close(file)
        if write_error != ok || close_error != ok {
            let cleanup_error = os.remove_file(a, staged)
            if cleanup_error != ok { ret (staged, cleanup_error) }
            if write_error != ok { ret (staged, write_error) }
            ret (staged, close_error)
        }
        ret (staged, ok)
    }
    ret ("", os.Exists)
}

fn save_bytes(a: *mem.Arena, path: str, bytes: []u8) -> err {
    let (staged, staged_error) = stage_bytes(a, path, bytes)
    if staged_error != ok { ret staged_error }
    let publish_error = os.replace(a, staged, path, true, false)
    if publish_error != ok {
        let cleanup_error = os.remove_file(a, staged)
        if cleanup_error != ok { ret cleanup_error }
    }
    ret publish_error
}

fn write_file(a: *mem.Arena, path: str, bytes: []u8) -> err {
    let flags = os.OpenFlags { read: false, write: true, create: true, truncate: true, append: false }
    let (file, open_error) = os.open(a, path, flags)
    if open_error != ok { ret open_error }
    let write_error = write_bytes(file, bytes)
    let close_error = os.close(file)
    if write_error != ok { ret write_error }
    ret close_error
}

// The artifact readers take one `usize` per byte, so a fresh artifact held as bytes is
// widened for the duration of a question and released with the arena mark around it.
fn widen_artifact(a: *mem.Arena, packed: []const u8) -> ([]usize, err) {
    let (bytes, bytes_error) = mem.alloc[usize](a, packed.len)
    if bytes_error != ok { ret (bytes, bytes_error) }
    var at = 0usize
    while at < packed.len {
        bytes[at] = usize(packed[at])
        at += 1usize
    }
    ret (bytes, ok)
}

// Section 12's edge rule over a directory of artifacts: a module's old artifact stays
// when its source hash is unchanged and every edge it recorded still matches the
// declaration it names in the target's fresh artifact; otherwise the fresh one is
// written over it. Each module's decision is printed, `kept` or `rebuilt`, in module
// order, and the decisions are all taken before any file is touched.
// Section 12's edge rule, settled before anything is lowered (D214): a module's artifact
// on disk is kept when its source and build mode are unchanged and every edge it
// recorded still matches the declaration it names in the target's fresh Interface --
// which the checker alone can write. A kept module is then not lowered, selected or
// written at all; that is the saving.
// Settle's state (D320, D322): every module's interface bytes -- fresh from the
// checker for a parsed module, the artifact's for a stable one -- the modules by
// name, and their declarations by (module, name).
// `fresh`, every module's interface bytes, travels beside it.
type Settle = struct {
    modules: lookup.Index,
    declarations: lookup.Index,
    sections: []em.Section,
    interface_buffer: binary.Buffer,
    triple: str,
    mode: em.BuildMode,
    strings: *em.StringTable,
    scratch: *binary.Buffer,
}

fn settle_init(a: *mem.Arena, s: *Settle, c: *check.Checker, g: *graph.Graph, held: [][]const u8, triple: str, mode: em.BuildMode, strings: *em.StringTable, scratch: *binary.Buffer) -> err {
    // The modules by name (D320): an edge's target was a walk over every module. An
    // index grows by doubling into the region after itself, so its entries are eight
    // times the keys: the regions sum to under twice the last, which is under four.
    let (module_entries, module_entries_error) = mem.alloc[lookup.Entry](a, g.count * 8usize + 256usize)
    if module_entries_error != ok { ret module_entries_error }
    try lookup.attach(&s.modules, module_entries)
    var name_at = 0usize
    while name_at < g.count {
        try lookup.insert(&s.modules, 0usize, 0usize, g.modules[name_at].name, name_at)
        name_at += 1usize
    }
    // The declarations by (module, name) (D320): an edge's target declaration was a
    // scan of the target's interface, per edge. Sized by the resolver's symbols, which
    // cover every parsed module's declarations, plus what the artifacts hold (D322).
    var declaration_total = c.resolver.count + c.function_count + 256usize
    var held_at = 0usize
    while held_at < g.count {
        if held_at < held.len && held[held_at].len != 0usize {
            let (declared, first_declared, declared_end, declared_error) = em.interface_declarations(held[held_at])
            if declared_error != ok { ret declared_error }
            declaration_total += declared
        }
        held_at += 1usize
    }
    let (declaration_entries, declaration_entries_error) = mem.alloc[lookup.Entry](a, declaration_total * 8usize + 256usize)
    if declaration_entries_error != ok { ret declaration_entries_error }
    try lookup.attach(&s.declarations, declaration_entries)
    let (sections, sections_error) = mem.alloc[em.Section](a, 2usize)
    if sections_error != ok { ret sections_error }
    s.sections = sections
    let (interface_storage, interface_storage_error) = mem.alloc[u8](a, 1048576usize)
    if interface_storage_error != ok { ret interface_storage_error }
    try binary.init(&s.interface_buffer, interface_storage)
    s.triple = triple
    s.mode = mode
    s.strings = strings
    s.scratch = scratch
    ret ok
}

// A parsed module's fresh Interface, from the checker, held for the walk.
fn settle_interface(a: *mem.Arena, s: *Settle, fresh: [][]const u8, c: *check.Checker, g: *graph.Graph, module_index: usize) -> err {
    s.interface_buffer.count = 0usize
    try em.write_interface_artifact(c, g, module_index, s.triple, s.mode, s.strings, s.sections, s.scratch, &s.interface_buffer)
    let (interface_copy, interface_copy_error) = mem.alloc[u8](a, s.interface_buffer.count)
    if interface_copy_error != ok { ret interface_copy_error }
    var copy_at = 0usize
    while copy_at < s.interface_buffer.count {
        interface_copy[copy_at] = s.interface_buffer.bytes[copy_at]
        copy_at += 1usize
    }
    fresh[module_index] = interface_copy
    ret ok
}

// A module's interface bytes indexed by declaration name: once, when they are final.
fn settle_index(a: *mem.Arena, s: *Settle, fresh: [][]const u8, module_index: usize) -> err {
    let (count, first, end, open_error) = em.interface_declarations(fresh[module_index])
    if open_error != ok { ret open_error }
    var cursor = first
    var declaration_at = 0usize
    while declaration_at < count {
        let (declaration, next, read_error) = em.declaration_from(fresh[module_index], cursor, end)
        if read_error != ok { ret read_error }
        let (declaration_name, declaration_name_error) = artifact_string(a, fresh[module_index], declaration.name_index)
        if declaration_name_error != ok { ret declaration_name_error }
        try lookup.insert(&s.declarations, module_index, 0usize, declaration_name, cursor)
        cursor = next
        declaration_at += 1usize
    }
    ret ok
}

// Whether every edge an artifact recorded still holds against the target's interface.
fn settle_edges(a: *mem.Arena, s: *Settle, fresh: [][]const u8, c: *check.Checker, g: *graph.Graph, old: []const u8) -> (bool, err) {
    let (edge_count, count_error) = em.artifact_dependency_count(old)
    if count_error != ok { ret (false, count_error) }
    let (deps, strings, open_error) = em.dependencies_open(old)
    if open_error != ok { ret (false, open_error) }
    var edge_at = 0usize
    while edge_at < edge_count {
        let (dependency, dependency_error) = em.dependency_in(old, deps, strings, edge_at)
        if dependency_error != ok { ret (false, dependency_error) }
        let (target_name, target_name_error) = artifact_string_in(old, strings, dependency.module_index)
        if target_name_error != ok { ret (false, target_name_error) }
        let (target_at, found_target) = lookup.find(&s.modules, 0usize, 0usize, target_name)
        if !found_target { ret (false, ok) }
        // A rebuilt target's interface, written and indexed the first time an edge
        // asks (D327): the walk is in dependency order, so its declarations are final.
        if fresh[target_at].len == 0usize {
            let interface_error = settle_interface(a, s, fresh, c, g, target_at)
            if interface_error != ok { ret (false, interface_error) }
            let index_error = settle_index(a, s, fresh, target_at)
            if index_error != ok { ret (false, index_error) }
        }
        let (edge_name, edge_name_error) = artifact_string_in(old, strings, dependency.name_index)
        if edge_name_error != ok { ret (false, edge_name_error) }
        // A protocol function's absence (D494): a lookup edge named by the aggregate,
        // the protocol in the hash field; it holds while the target declares no
        // `<snake>_<protocol>`.
        if dependency.kind == em.dependency_lookup_kind() && dependency.hash >= 1usize && dependency.hash <= 3usize {
            var absent_storage: [256]u8 = zero
            let absent_len = em.snake_protocol_name(edge_name, em.protocol_name_of(dependency.hash - 1usize), absent_storage[..])
            if absent_len == 0usize { ret (false, ok) }
            let (absent_cursor, declared) = lookup.find(&s.declarations, target_at, 0usize, absent_storage[0usize..absent_len])
            if declared { ret (false, ok) }
            edge_at += 1usize
            continue
        }
        let (cursor, found_declaration) = lookup.find(&s.declarations, target_at, 0usize, edge_name)
        var declaration: em.Declaration = zero
        if found_declaration {
            let (found, next, read_error) = em.declaration_from(fresh[target_at], cursor, fresh[target_at].len)
            if read_error != ok { ret (false, read_error) }
            declaration = found
        }
        let (matches, match_error) = em.dependency_holds(dependency, declaration, found_declaration)
        if match_error != ok { ret (false, match_error) }
        if !matches { ret (false, ok) }
        edge_at += 1usize
    }
    ret (true, ok)
}

// Section 12's edge rule over a directory of artifacts (`emit-em-all --incremental`,
// D205, D214): every module's fresh Interface from the checker, then each module's
// artifact on disk is kept when its source and build mode are unchanged and every edge
// it recorded still matches, and replaced otherwise.
fn settle_early(a: *mem.Arena, c: *check.Checker, g: *graph.Graph, directory: str, triple: str, mode: em.BuildMode, strings: *em.StringTable, scratch: *binary.Buffer, keep: []bool, held: [][]const u8, hot: *HotLoad) -> err {
    if hot.on { ret settle_hot(a, c, g, triple, mode, strings, scratch, keep, held, hot) }
    var s: Settle = zero
    try settle_init(a, &s, c, g, held, triple, mode, strings, scratch)
    let (fresh, fresh_error) = mem.alloc[[]const u8](a, g.count)
    if fresh_error != ok { ret fresh_error }
    let mode_id = em.mode_id(mode)
    var module_at = 0usize
    while module_at < g.count {
        keep[module_at] = false
        try settle_interface(a, &s, fresh, c, g, module_at)
        try settle_index(a, &s, fresh, module_at)
        module_at += 1usize
    }
    var no_bytes: []const u8 = zero
    module_at = 0usize
    while module_at < g.count {
        let checkpoint = mem.mark(a)
        held[module_at] = no_bytes
        let (artifact_path, path_error) = compiled_module_path(a, directory, g.modules[module_at].name, triple)
        if path_error != ok { ret path_error }
        let (old, old_error) = load_artifact(a, artifact_path)
        if old_error == ok {
            let (old_hash, old_hash_error) = em.artifact_source_hash(old)
            let (new_hash, new_hash_error) = em.source_text_hash(a, g.modules[module_at].text)
            let (old_mode, old_mode_error) = em.artifact_mode(old)
            let (sha_now, sha_error) = artifact_hash.sha256_hex(a, g.modules[module_at].text)
            if sha_error != ok { ret sha_error }
            if old_hash_error == ok && new_hash_error == ok && old_hash == new_hash && old_mode_error == ok && old_mode == mode_id && artifact_source_verified(a, old, g.modules[module_at].text, sha_now) {
                let (holds, edges_error) = settle_edges(a, &s, fresh, c, g, old)
                if edges_error != ok { ret edges_error }
                keep[module_at] = holds
            }
        }
        // A kept module's artifact is held for the link (D320), validated once here;
        // a rebuilt module's goes with the checkpoint.
        if keep[module_at] { held[module_at] = old } else { mem.reset(a, checkpoint) }
        module_at += 1usize
    }
    ret ok
}

// The unparsed modules a rebuilt module needs -- itself and what it imports, through
// modules not yet parsed -- parsed, resolved and declared, in dependency order (D322).
// The declarations sweep is reopened for them: signatures are not ready while a module
// is declared, and `finish_declarations` evaluates its constants.
fn declare_late(a: *mem.Arena, c: *check.Checker, g: *graph.Graph, module_index: usize, list: []usize, listed: []bool) -> err {
    // A module rebuilt from a header tree (D392) is parsed again with its bodies,
    // on the main thread before any worker asks for them; its declarations stand.
    if g.modules[module_index].has_tree && g.modules[module_index].headers_only {
        g.want_headers[module_index] = false
        g.modules[module_index].has_tree = false
        try graph.parse_into_pool(a, g, module_index)
    }
    var count = 0usize
    if !g.modules[module_index].has_tree {
        list[count] = module_index
        listed[module_index] = true
        count += 1usize
    }
    var queue_at = 0usize
    while queue_at < count {
        let from = list[queue_at]
        let end = g.modules[from].first_import + g.modules[from].import_count
        var import_at = g.modules[from].first_import
        while import_at < end {
            let imported = g.imports[import_at].target
            // (D1511) A module declared from its Interface already stands.
            if !g.modules[imported].has_tree && !listed[imported] && !declared_from_interface(g, imported) {
                list[count] = imported
                listed[imported] = true
                count += 1usize
            }
            import_at += 1usize
        }
        queue_at += 1usize
    }
    if count == 0usize { ret ok }
    try graph.front_modules(a, g, list[0usize..count])
    c.signatures_ready = false
    var order_at = 0usize
    while order_at < g.order_count {
        let ordered = g.order[order_at]
        if listed[ordered] {
            try resolve.module(c.resolver, g, ordered)
            try check.declarations_module(c, c.resolver, g, ordered)
        }
        order_at += 1usize
    }
    var clear_at = 0usize
    while clear_at < count {
        listed[list[clear_at]] = false
        clear_at += 1usize
    }
    ret check.finish_declarations(c)
}

// The edge rule of a hot build (D322), in dependency order, so a module's targets are
// decided and their interfaces final before its edges are read. A stable module is
// kept as it stands; a changed one is rebuilt; an unchanged one whose every edge holds
// is kept, and one with an edge that does not is rebuilt -- parsed and declared only
// now, with whatever it imports that was not, so its fresh Interface can stand for
// the modules that depend on it in turn.
fn settle_hot(a: *mem.Arena, c: *check.Checker, g: *graph.Graph, triple: str, mode: em.BuildMode, strings: *em.StringTable, scratch: *binary.Buffer, keep: []bool, held: [][]const u8, hot: *HotLoad) -> err {
    var s: Settle = zero
    try settle_init(a, &s, c, g, held, triple, mode, strings, scratch)
    let (fresh, fresh_error) = mem.alloc[[]const u8](a, g.count)
    if fresh_error != ok { ret fresh_error }
    var no_bytes: []const u8 = zero
    var stable_at = 0usize
    while stable_at < g.count {
        keep[stable_at] = false
        fresh[stable_at] = no_bytes
        // A stable module's interface is its artifact's.
        if hot.stable[stable_at] { fresh[stable_at] = held[stable_at] }
        stable_at += 1usize
    }
    let (list, list_error) = mem.alloc[usize](a, g.count + 1usize)
    if list_error != ok { ret list_error }
    let (listed, listed_error) = mem.alloc[bool](a, g.count + 1usize)
    if listed_error != ok { ret listed_error }
    var clear_at = 0usize
    while clear_at < g.count {
        listed[clear_at] = false
        clear_at += 1usize
    }
    var order_at = 0usize
    while order_at < g.order_count {
        let module_index = g.order[order_at]
        order_at += 1usize
        if hot.stable[module_index] {
            keep[module_index] = true
            try settle_index(a, &s, fresh, module_index)
            continue
        }
        if hot.unchanged[module_index] {
            let (holds, edges_error) = settle_edges(a, &s, fresh, c, g, held[module_index])
            if edges_error != ok { ret edges_error }
            if holds {
                keep[module_index] = true
                fresh[module_index] = held[module_index]
                hot.reason[module_index] = 4u8
                try settle_index(a, &s, fresh, module_index)
                continue
            }
            // (D1516) Its artifact, verified at the load, stays aside for emission reuse.
            if module_index < g.previous.len { g.previous[module_index] = held[module_index] }
            held[module_index] = no_bytes
            hot.reason[module_index] = 5u8
            try declare_late(a, c, g, module_index, list, listed)
        }
        // Rebuilt: its fresh interface stands for what depends on it, written when an
        // unchanged dependent's edges first ask for it (D327). A cold build, with
        // nothing unchanged, wrote and indexed every module's interface for nobody.
    }
    ret ok
}

// `link-em`'s image from the assembled program: the symbol and line table goes after the
// code before the image is sized (D206, D209), and an ELF image's DWARF is built from the
// same rows (D1581).
fn link_artifact_image(a: *mem.Arena, program: *em_link.Program, is_windows: bool) -> ([]u8, err) {
    let empty: []u8 = zero
    let table_at = program.machine.count
    let symbols_error = codegen_x64.append_symbol_table(&program.builder, &program.machine, program.function_offsets, program.relocations, program.relocation_count, program.lines, program.line_count, false)
    if symbols_error != ok { ret (empty, symbols_error) }
    let (storage, storage_error) = mem.alloc[u8](a, program.machine.count + 65536usize + link_elf.debug_bound(&program.builder, program.lines[..program.line_count]))
    if storage_error != ok { ret (empty, storage_error) }
    var executable: emit_x64.Buffer = zero
    let init_error = emit_x64.init(&executable, storage)
    if init_error != ok { ret (empty, init_error) }
    // A truncated import order must fail the link rather than drop imports silently.
    if !nir.import_order_ok(&program.builder) { ret (empty, nir.Capacity) }
    var write_error: err = ok
    if is_windows {
        write_error = link_pe.write(&program.builder, &program.machine, program.function_offsets, program.relocations, program.relocation_count, program.lines[..program.line_count], table_at, &executable)
    } else {
        write_error = link_elf.write(&program.builder, &program.machine, program.function_offsets, program.relocations, program.relocation_count, program.lines[..program.line_count], table_at, &executable)
    }
    if write_error != ok { ret (empty, write_error) }
    let (packed, packed_error) = mem.alloc[u8](a, executable.count)
    if packed_error != ok { ret (empty, packed_error) }
    let pack_error = emit_x64.pack(&executable, packed)
    if pack_error != ok { ret (empty, pack_error) }
    ret (packed, ok)
}

fn load_artifact(a: *mem.Arena, path: str) -> ([]const u8, err) {
    let (packed, load_error) = source.load(a, path)
    if load_error != ok {
        var empty: []const u8 = zero
        ret (empty, load_error)
    }
    // The bytes as loaded (D320): they used to be widened to one `usize` each.
    // The checksum is checked here, once; the readers check the layout alone (D213).
    let validation_error = em.validate(packed)
    if validation_error != ok { ret (packed, validation_error) }
    ret (packed, ok)
}

// A view of the artifact's string (D320): the bytes are bytes, so nothing is copied.
fn artifact_string(a: *mem.Arena, bytes: []const u8, index: usize) -> (str, err) {
    let (start, length, bounds_error) = em.string_bounds(bytes, index)
    if bounds_error != ok { ret ("", bounds_error) }
    ret (bytes[start..start + length], ok)
}

// A string of an artifact whose string section is known (D332).
fn artifact_string_in(bytes: []const u8, strings: em.Section, index: usize) -> (str, err) {
    let (start, length, bounds_error) = em.string_bounds_in(bytes, strings, index)
    if bounds_error != ok { ret ("", bounds_error) }
    ret (bytes[start..start + length], ok)
}

fn print_artifact_error_collision(a: *mem.Arena, left_bytes: []const u8, left: em.ErrorValue, right_bytes: []const u8, right: em.ErrorValue) -> err {
    let (left_module, left_module_error) = artifact_string(a, left_bytes, left.module_index)
    if left_module_error != ok { ret left_module_error }
    let (left_name, left_name_error) = artifact_string(a, left_bytes, left.name_index)
    if left_name_error != ok { ret left_name_error }
    let (right_module, right_module_error) = artifact_string(a, right_bytes, right.module_index)
    if right_module_error != ok { ret right_module_error }
    let (right_name, right_name_error) = artifact_string(a, right_bytes, right.name_index)
    if right_name_error != ok { ret right_name_error }
    var failure = stderr_sink()
    try write_all(&failure, "error[E-LINK-9999]: error hash collision: `")
    try write_qualified_error(&failure, left_module, left_name)
    try write_all(&failure, "` and `")
    try write_qualified_error(&failure, right_module, right_name)
    ret write_all(&failure, "` have the same 32-bit FNV-1a value\n")
}

fn merge_artifact_error_tables(a: *mem.Arena, artifacts: []em_link.Artifact) -> (bool, err) {
    // Read every artifact's error table once. Reading them entry by entry re-validated the whole
    // artifact -- a CRC -- and re-walked its interface on each call, so the value comparison below
    // was O(errors^2) CRCs; over the collected tables it is O(errors^2) integer compares, and a
    // name is only fetched when two values actually collide.
    var total = 0usize
    var artifact_at = 0usize
    while artifact_at < artifacts.len {
        let (count, count_error) = em.artifact_error_count(artifacts[artifact_at].bytes)
        if count_error != ok { ret (false, count_error) }
        total += count
        artifact_at += 1usize
    }
    if total == 0usize { ret (true, ok) }
    let (errors, errors_alloc_error) = mem.alloc[em.ErrorValue](a, total)
    if errors_alloc_error != ok { ret (false, errors_alloc_error) }
    let (owners, owners_alloc_error) = mem.alloc[usize](a, total)
    if owners_alloc_error != ok { ret (false, owners_alloc_error) }
    var filled = 0usize
    artifact_at = 0usize
    while artifact_at < artifacts.len {
        let (count, count_error) = em.read_error_table(artifacts[artifact_at].bytes, errors[filled..total])
        if count_error != ok { ret (false, count_error) }
        var at = 0usize
        while at < count {
            owners[filled + at] = artifact_at
            at += 1usize
        }
        filled += count
        artifact_at += 1usize
    }
    var left_at = 0usize
    while left_at < total {
        var right_at = left_at + 1usize
        while right_at < total {
            if errors[left_at].value == errors[right_at].value {
                let left_owner = owners[left_at]
                let right_owner = owners[right_at]
                let (same_module, module_error) = em.strings_equal(artifacts[left_owner].bytes, errors[left_at].module_index, artifacts[right_owner].bytes, errors[right_at].module_index)
                if module_error != ok { ret (false, module_error) }
                let (same_name, name_error) = em.strings_equal(artifacts[left_owner].bytes, errors[left_at].name_index, artifacts[right_owner].bytes, errors[right_at].name_index)
                if name_error != ok { ret (false, name_error) }
                if !same_module || !same_name {
                    let print_error = print_artifact_error_collision(a, artifacts[left_owner].bytes, errors[left_at], artifacts[right_owner].bytes, errors[right_at])
                    if print_error != ok { ret (false, print_error) }
                    ret (false, ok)
                }
            }
            right_at += 1usize
        }
        left_at += 1usize
    }
    ret (true, ok)
}

fn target_triple(a: *mem.Arena, arch: str, operating_system: str) -> (str, err) {
    let length = arch.len + 1usize + operating_system.len
    let (storage, storage_error) = mem.alloc[u8](a, length)
    if storage_error != ok { ret ("", storage_error) }
    var at = 0usize
    while at < arch.len {
        storage[at] = arch[at]
        at += 1usize
    }
    storage[arch.len] = 45u8
    at = 0usize
    while at < operating_system.len {
        storage[arch.len + 1usize + at] = operating_system[at]
        at += 1usize
    }
    ret (storage[..], ok)
}

fn compiled_module_path(a: *mem.Arena, directory: str, module_name: str, triple: str) -> (str, err) {
    var separator_count = 1usize
    if directory.len != 0usize && (directory[directory.len - 1usize] == 47u8 || directory[directory.len - 1usize] == 92u8) { separator_count = 0usize }
    let length = directory.len + separator_count + module_name.len + 1usize + triple.len + 3usize
    let (storage, storage_error) = mem.alloc[u8](a, length)
    if storage_error != ok { ret ("", storage_error) }
    var written = 0usize
    var at = 0usize
    while at < directory.len {
        storage[written] = directory[at]
        written += 1usize
        at += 1usize
    }
    if separator_count != 0usize {
        storage[written] = 47u8
        written += 1usize
    }
    at = 0usize
    while at < module_name.len {
        storage[written] = module_name[at]
        written += 1usize
        at += 1usize
    }
    storage[written] = 46u8
    written += 1usize
    at = 0usize
    while at < triple.len {
        storage[written] = triple[at]
        written += 1usize
        at += 1usize
    }
    storage[written] = 46u8
    storage[written + 1usize] = 101u8
    storage[written + 2usize] = 109u8
    written += 3usize
    if written != length { ret ("", DiagnosticWrite) }
    ret (storage[..], ok)
}

fn write_digit(file: *Sink, digit: usize) -> err {
    if digit == 0usize { ret write_all(file, "0") }
    if digit == 1usize { ret write_all(file, "1") }
    if digit == 2usize { ret write_all(file, "2") }
    if digit == 3usize { ret write_all(file, "3") }
    if digit == 4usize { ret write_all(file, "4") }
    if digit == 5usize { ret write_all(file, "5") }
    if digit == 6usize { ret write_all(file, "6") }
    if digit == 7usize { ret write_all(file, "7") }
    if digit == 8usize { ret write_all(file, "8") }
    ret write_all(file, "9")
}

fn write_usize(file: *Sink, value: usize) -> err {
    var divisor = 1usize
    var remaining = value
    while remaining >= 10usize {
        remaining = remaining / 10usize
        divisor = divisor * 10usize
    }
    remaining = value
    while divisor != 0usize {
        try write_digit(file, remaining / divisor)
        remaining = remaining % divisor
        divisor = divisor / 10usize
    }
    ret ok
}

fn write_lower_byte(file: *Sink, byte: u8) -> err {
    if byte == 65u8 { ret write_all(file, "a") }
    if byte == 66u8 { ret write_all(file, "b") }
    if byte == 67u8 { ret write_all(file, "c") }
    if byte == 68u8 { ret write_all(file, "d") }
    if byte == 69u8 { ret write_all(file, "e") }
    if byte == 70u8 { ret write_all(file, "f") }
    if byte == 71u8 { ret write_all(file, "g") }
    if byte == 72u8 { ret write_all(file, "h") }
    if byte == 73u8 { ret write_all(file, "i") }
    if byte == 74u8 { ret write_all(file, "j") }
    if byte == 75u8 { ret write_all(file, "k") }
    if byte == 76u8 { ret write_all(file, "l") }
    if byte == 77u8 { ret write_all(file, "m") }
    if byte == 78u8 { ret write_all(file, "n") }
    if byte == 79u8 { ret write_all(file, "o") }
    if byte == 80u8 { ret write_all(file, "p") }
    if byte == 81u8 { ret write_all(file, "q") }
    if byte == 82u8 { ret write_all(file, "r") }
    if byte == 83u8 { ret write_all(file, "s") }
    if byte == 84u8 { ret write_all(file, "t") }
    if byte == 85u8 { ret write_all(file, "u") }
    if byte == 86u8 { ret write_all(file, "v") }
    if byte == 87u8 { ret write_all(file, "w") }
    if byte == 88u8 { ret write_all(file, "x") }
    if byte == 89u8 { ret write_all(file, "y") }
    ret write_all(file, "z")
}

fn write_snake_name(file: *Sink, name: str) -> err {
    var at = 0usize
    while at < name.len {
        let byte = name[at]
        let upper = byte >= 65u8 && byte <= 90u8
        var previous_lower = false
        if at > 0usize {
            let previous = name[at - 1usize]
            previous_lower = (previous >= 97u8 && previous <= 122u8) || (previous >= 48u8 && previous <= 57u8)
        }
        var next_lower = false
        if at + 1usize < name.len {
            let next = name[at + 1usize]
            next_lower = next >= 97u8 && next <= 122u8
        }
        if upper && at > 0usize && (previous_lower || next_lower) { try write_all(file, "_") }
        if upper {
            try write_lower_byte(file, byte)
        } else {
            try write_all(file, name[at..at + 1usize])
        }
        at += 1usize
    }
    ret ok
}

fn write_check_message(file: *Sink, checker: *check.Checker, check_error: err) -> err {
    // The resource rules (D345): the local, and the line it was acquired or moved at.
    if checker.failure_kind == .ResourceUseAfterMove {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` was moved or never owned (line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "), so it cannot be used here")
    }
    if checker.failure_kind == .ResourceCleanupForgotten {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` acquired at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, " is still owned at this exit: close it, defer its close, or move it out")
    }
    if checker.failure_kind == .ResourceOverwrite {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` still owns what it acquired at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "; close it before assigning over it")
    }
    if checker.failure_kind == .ResourceUndef {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` is a resource, which has no undefined value; use `zero`")
    }
    if checker.failure_kind == .ResourceUnchecked {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` was returned beside an err or a flag at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, " that has not been tested: test it with `try`, `if e != ok` or `if !found` first")
    }
    if checker.failure_kind == .ResourceDeferredConsumed {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` is consumed by a deferred call registered at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, ", so it cannot be moved or closed again")
    }
    if checker.failure_kind == .ResourceMovedInLoop {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` is consumed inside this loop (line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, ") but declared outside it, so the next iteration would use it moved")
    }
    if checker.failure_kind == .ResourceOpaque {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` is a resource: its fields are read only in the module that declares it, or in an `@unsafe` function")
    }
    if checker.failure_kind == .ResourceCleanupSignature {
        try write_all(file, "resource `")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` names its cleanup `")
        try write_all(file, checker.failure_detail2)
        try write_all(file, "`, whose final parameter must be `x: own ")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` in the same module")
    }
    if checker.failure_kind == .ResourceBorrowConsumed {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` is borrowed (line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "): it cannot be closed, moved to an `own` parameter or returned; `os.dup` makes one that can")
    }
    if checker.failure_kind == .ThreadShared {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` was lent to a thread started at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, " that has not been joined: reading or writing it here races with the thread; reach it through an atomic, or join first")
    }
    if checker.failure_kind == .ThreadFrameEscape {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` was started at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, " over the address of this frame's storage: it can be joined here, not detached, handed on, returned or stored; give it storage from an arena to do those")
    }
    if checker.failure_kind == .ResourceMovedWhileBorrowed {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` has a pointer taken to it at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, " that lives until this block ends, so it cannot be moved or closed here")
    }
    if checker.failure_kind == .RegionReset {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` points into a region that was reset at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, ", so it cannot be used here")
    }
    if checker.failure_kind == .RegionEscape {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` cannot leave the function because its region is reset by a deferred call at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "; copy it to longer-lived storage or remove the deferred reset")
    }
    if checker.failure_kind == .ViewMutated {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` is a view of a container that was changed at line ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, ", so it cannot be used here; take the view again")
    }
    if checker.failure_kind == .ResourceCopy {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` is a resource, which ")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, " would copy; move it, or `os.dup` it")
    }
    if checker.failure_kind == .ResourcePartialMove {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` was moved out of its aggregate, which cannot then move whole; move every field, or none")
    }
    if checker.failure_kind == .FieldMissing {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` has no field `")
        try write_all(file, checker.failure_detail2)
        try write_all(file, "`")
        if checker.failure_fix_kind == 4u8 && checker.failure_fix_text.len != 0usize {
            try write_all(file, "; did you mean `")
            try write_all(file, checker.failure_fix_text)
            try write_all(file, "`?")
        }
        ret ok
    }
    if checker.failure_kind == .MissingZeroValue {
        try write_all(file, "type `")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` has no zero value because `")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "` has no member at 0")
    }
    if checker.failure_kind == .MissingUndefValue {
        // An array type has no name of its own: it is named by what it holds.
        if checker.failure_detail.len == 0usize {
            try write_all(file, "an array holding `")
            try write_all(file, checker.failure_detail2)
            try write_all(file, "` has no undefined value because `")
        } else {
            try write_all(file, "type `")
            try write_all(file, checker.failure_detail)
            try write_all(file, "` has no undefined value because `")
        }
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "` admits only its members; a read of it would be an `invalid` check")
    }
    if checker.failure_kind == .UnionRepresentation {
        try write_all(file, "union `")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` reads one field's bytes as another's: `")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "` admits only its members, and no check validates the bytes a sibling field wrote -- hold the integer and convert it, or use a `union enum`")
    }
    if checker.failure_kind == .ForeignRepresentation {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` crosses the C ABI and would hand checked code bytes the other side wrote: `")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "` admits only its members, and no check validates a value the other side chose -- declare the integer it writes and convert it")
    }
    if checker.failure_kind == .CastRepresentation {
        try write_all(file, "`mem.cast` to a pointer to `")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` from bytes of another type: `")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "` admits only its members, and no check validates what the pointer reads -- cast from a pointer to the same type or the `*void` one was erased to, or read the bytes and convert them")
    }
    if checker.failure_kind == .UndefReferenceRead {
        try write_all(file, "`undef` leaves `")
        try write_all(file, checker.failure_detail)
        if checker.failure_detail2.len == 0usize {
            try write_all(file, "` a reference the program never wrote")
        } else {
            try write_all(file, ".")
            try write_all(file, checker.failure_detail2)
            try write_all(file, "` a reference the program never wrote")
        }
        ret write_all(file, "; no bounds or null check can validate a base and a length that were never chosen -- write it before the value is read")
    }
    if checker.failure_kind == .IteratorMissing {
        try write_all(file, "protocol iteration needs `fn ")
        try write_snake_name(file, checker.failure_detail)
        try write_all(file, "_next")
        try write_all(file, "(it: *")
        try write_all(file, checker.failure_detail)
        ret write_all(file, ") -> (T, bool)`")
    }
    if checker.failure_kind == .ProtocolMissing {
        try write_all(file, "no `")
        try write_all(file, checker.failure_detail2)
        try write_all(file, "` protocol for `")
        try write_all(file, checker.failure_detail)
        try write_all(file, "`; declare `fn ")
        try write_snake_name(file, checker.failure_detail)
        try write_all(file, "_")
        try write_all(file, checker.failure_detail2)
        try write_all(file, "` in the module that declares the type")
        // The candidate rule 4 does not read (D430): named, so the fix is a move.
        if checker.failure_candidate < checker.function_count {
            try write_all(file, "; `")
            if checker.failure_candidate_module.len != 0usize {
                try write_all(file, checker.failure_candidate_module)
                try write_all(file, ".")
            }
            try write_all(file, checker.functions[checker.failure_candidate].name)
            try write_all(file, "` is declared outside it")
        }
        ret ok
    }
    if checker.failure_kind == .ProtocolSignature {
        try write_all(file, "protocol `")
        try write_all(file, checker.failure_detail2)
        try write_all(file, "` must take `")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` by value as its first parameter")
    }
    if checker.failure_kind == .ProtocolGenericType {
        try write_all(file, "a generic protocol function for `")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` is not supported yet")
    }
    if checker.failure_kind == .ExternWithoutImport {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` is an extern fn with no `@import(LIBRARY, SYMBOL)`, so there is nothing to bind it to")
    }
    if checker.failure_kind == .ArgumentPack {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` declares a `...` parameter: an argument pack belongs to the three intrinsics `printf`, `format` and `gpu.launch` alone, and a C variadic to an `extern fn`")
    }
    if checker.failure_kind == .DeclarationFailed {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` failed in its declaration, reported above, so this use of it is not checked")
    }
    if checker.failure_kind == .GpuAttribute {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` carries `@gpu` without a usable workgroup size: one to three positive integer literals whose product is at most 1024, then at most one `caps(...)` of distinct `gpu.Cap` members and one `ftz`, on a function that is not extern")
    }
    if checker.failure_kind == .GpuLaunch {
        if checker.failure_detail.len == 0usize { ret write_all(file, checker.failure_detail2) }
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` ")
        ret write_all(file, checker.failure_detail2)
    }
    if checker.failure_kind == .ExternType {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` is an extern fn and `")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "` does not cross the C ABI (spec section 5's table), so it cannot be a parameter or return of one")
    }
    if check_error == check.ComptimeDeferred {
        ret write_all(file, "a constant that calls a function is used in a type or another module-scope declaration, which is settled before the program's functions are known")
    }
    if checker.failure_kind == .ComptimeEvaluation {
        if checker.failure_detail.len == 0usize {
            try write_all(file, "a `when` condition cannot be evaluated at compile time: it reached ")
            ret write_all(file, checker.failure_detail2)
        }
        try write_all(file, "constant `")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` cannot be evaluated at compile time: its call reached ")
        ret write_all(file, checker.failure_detail2)
    }
    if checker.failure_kind == .WhenCondition {
        ret write_all(file, "a `when` condition is a question about the target -- `target.arch` or `target.os` compared with a member, under `!`, `&&`, `||` and parentheses -- or a bool the compile-time interpreter can evaluate")
    }
    if checker.failure_kind == .VariadicArgument {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` is a C variadic and `")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "` cannot stand in its `...` position: only the C ABI table crosses, and there are no default promotions -- write `i32(x)` or `f64(x)`")
    }
    if checker.failure_kind == .MetaFieldOwner {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` is not a field of `")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "`")
    }
    if checker.failure_kind == .MetaShape {
        try write_all(file, "`meta.")
        try write_all(file, checker.failure_detail2)
        try write_all(file, "` has nothing to enumerate for `")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "`")
    }
    if checker.failure_kind == .AtomicElement {
        try write_all(file, "`Atomic[")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "]` is not a type: an atomic holds an integer or a pointer")
    }
    if checker.failure_kind == .VectorShape {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "[T, N]` is not in section 4's table: T is an integer or float primitive other than usize and isize, and N times its size is 16, 32 or 64 bytes")
    }
    if checker.failure_kind == .MaskStorage {
        try write_all(file, "`Mask[T, N]` is register-only (section 4): ")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "; a mask is a local, a parameter, a return value or an intrinsic operand, and `simd.bits(m)` is how one is stored")
    }
    if checker.failure_kind == .AtomicOrdering {
        try write_all(file, "`atomic.")
        try write_all(file, checker.failure_detail)
        try write_all(file, "` may not take the ordering `.")
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "`")
    }
    if checker.failure_kind == .NotAType {
        if checker.failure_detail.len != 0usize {
            try write_all(file, "`")
            try write_all(file, checker.failure_detail)
            ret write_all(file, "` has no usable type; `type` is one only as a compile-time parameter, not something a field or binding can hold (spec section 9)")
        }
        ret write_all(file, "this is not a type")
    }
    if checker.failure_kind == .AggregateFieldCount {
        try write_all(file, "this literal gives a different number of fields than `")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` declares")
    }
    if checker.failure_kind == .GenericInference {
        try write_all(file, "cannot infer compile-time parameter `")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "`")
    }
    // A call or an operator named (T028).
    if checker.failure_kind == .CallUnknown && checker.failure_detail.len != 0usize {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` is not a function, a conversion or a function value, so it cannot be called")
    }
    if checker.failure_kind == .CallArity && checker.failure_detail.len != 0usize {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        if checker.failure_detail2.len == 0usize { ret write_all(file, "` is given a number of arguments, or of compile-time arguments in `[...]`, that it does not take") }
        try write_all(file, "` ")
        ret write_all(file, checker.failure_detail2)
    }
    if checker.failure_kind == .OperatorOperands && checker.failure_detail.len != 0usize {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        // A unary expression starts with its operator.
        let detail2 = checker.failure_detail2
        let detail = checker.failure_detail
        if detail2.len >= detail.len && same(detail2[0usize..detail.len], detail) {
            try write_all(file, "` does not apply to the operand of `")
        } else {
            try write_all(file, "` does not apply to the operands of `")
        }
        try write_all(file, checker.failure_detail2)
        ret write_all(file, "`")
    }
    if checker.failure_kind == .CallDiscarded && checker.failure_detail.len != 0usize {
        try write_all(file, "the results of `")
        try write_all(file, checker.failure_detail)
        if checker.failure_detail2.len != 0usize {
            try write_all(file, "` besides its err are discarded (")
            try write_all(file, checker.failure_detail2)
            ret write_all(file, " left after `try`): bind them with `let`, or `let _ =` what is not needed")
        }
        ret write_all(file, "` are discarded: bind them with `let`, or `let _ =` what is not needed")
    }
    if checker.failure_kind == .ContextMissing && checker.failure_detail.len != 0usize {
        try write_all(file, "a value in `")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` has no type: give the literal a suffix, as in `3u32` or `1.5f64`, or the binding a type")
    }
    if checker.failure_kind == .TypeInvalid && checker.failure_detail.len != 0usize {
        try write_all(file, "a type, member or field in `")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` is not valid where it is written")
    }
    if checker.failure_kind == .NotSupported && checker.failure_detail.len != 0usize {
        try write_all(file, "`")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "` uses something the checker does not support here")
    }
    if checker.failure_kind == .ReturnCount && checker.failure_detail.len != 0usize {
        try write_all(file, "ret gives ")
        try write_all(file, checker.failure_detail)
        if same(checker.failure_detail, "1") { try write_all(file, " value") } else { try write_all(file, " values") }
        try write_all(file, " and this function returns ")
        ret write_all(file, checker.failure_detail2)
    }
    if checker.failure_kind == .NonExhaustive {
        try write_all(file, "non-exhaustive switch; missing member `")
        try write_all(file, checker.failure_detail)
        ret write_all(file, "`")
    }
    // `Generic` means nothing along the way recorded a reason, so the error value is
    // the only evidence of which check rejected the program. Naming it turns "type
    // checking failed" from a dead end into somewhere to start.
    if checker.failure_kind == .GpuElement || (checker.failure_kind == .Generic && check_error == check.DeviceElement) {
        ret write_all(file, "a `gpu.Buf[T]` holds device memory, so its element is a device storage type: a fixed-width integer, a float, an enum, `err`, or a struct or array of them -- not `usize`, `isize`, `bool`, a pointer, a slice or a union (spec section 10)")
    }
    if checker.failure_kind == .Generic {
        let name = check.error_name(check_error)
        if name.len != 0usize {
            try write_all(file, "type checking failed: ")
            ret write_all(file, name)
        }
    }
    ret write_all(file, check.diagnostic_message(checker.failure_kind))
}

fn print_check_diagnostic(report: *Sink, g: *graph.Graph, checker: *check.Checker, check_error: err) -> err {
    if check_error == mem.Exhausted { ret exhausted_diagnostic(report) }
    var path = "<unknown>"
    if checker.failure_module < g.count { path = g.modules[checker.failure_module].path }
    var message_storage: [4096]u8 = zero
    var message = capture_sink(message_storage[..])
    try write_check_message(&message, checker, check_error)
    // A mismatch names its two types (D401, H09): in the message, and as `expected`
    // and `actual` fields of the record.
    var expected_storage: [256]u8 = zero
    var actual_storage: [256]u8 = zero
    let mismatch = checker.failure_kind == .InitializerType || checker.failure_kind == .ReturnType || checker.failure_kind == .ProtocolSignature || (checker.failure_kind == .Generic && check_error == check.TypeMismatch)
    if mismatch && checker.failure_expected.kind != .Invalid {
        // (D1676) Two function types apart only by convention -- which matters over an
        // aggregate by value -- read `fn` and `fn`; spelled whole, the foreign one `extern`.
        let conventions_differ = checker.failure_expected.kind == .Function && checker.failure_actual.kind == .Function && checker.failure_expected.foreign != checker.failure_actual.foreign
        var expected_out: tool.Out = zero
        expected_out.bytes = expected_storage[..]
        if conventions_differ {
            try tool.convention_type_text(&expected_out, checker, g, checker.failure_expected)
        } else {
        if checker.failure_kind == .ProtocolSignature {
            try tool.function_type_text(&expected_out, checker, g, checker.failure_expected)
        } else {
            try tool.type_text(&expected_out, checker, g, checker.failure_expected, 0usize)
        }
        }
        var actual_out: tool.Out = zero
        actual_out.bytes = actual_storage[..]
        if conventions_differ {
            try tool.convention_type_text(&actual_out, checker, g, checker.failure_actual)
        } else {
        if checker.failure_kind == .ProtocolSignature {
            try tool.function_type_text(&actual_out, checker, g, checker.failure_actual)
        } else {
            try tool.type_text(&actual_out, checker, g, checker.failure_actual, 0usize)
        }
        }
        report.expected_text = expected_storage[..expected_out.count]
        report.actual_text = actual_storage[..actual_out.count]
        // The return-type words stay as they are: tests/neper0 holds the bootstrap and
        // this front end to the same line, and the bootstrap spells no types.
        if checker.failure_kind == .ProtocolSignature {
            message.count = 0usize
            try write_all(&message, "protocol `")
            try write_all(&message, checker.failure_detail2)
            try write_all(&message, "` requires `")
            try write_all(&message, report.expected_text)
            try write_all(&message, "`, found `")
            try write_all(&message, report.actual_text)
            try write_all(&message, "`")
        } else {
        if checker.failure_kind != .ReturnType {
            message.count = 0usize
            try write_all(&message, "type mismatch: expected `")
            try write_all(&message, report.expected_text)
            try write_all(&message, "`, found `")
            try write_all(&message, report.actual_text)
            try write_all(&message, "`")
        }
        }
    }
    report.related_token = checker.failure_related
    report.has_related = checker.failure_has_related
    report.related_note = checker.failure_related_note
    // The safety family's typed fact (D545, H18): the name in the message's
    // backticks -- the resource, view or type the rule is about -- as `symbol`.
    let code = check.diagnostic_code(checker.failure_kind)
    if code.len > 9usize && same(code[0usize..9usize], "E-SAFETY-") && checker.failure_detail.len != 0usize { report.symbol_text = checker.failure_detail }
    // A failure in an instance's body (D466, H19): the instance is the last one
    // checked with the template's name in the failing module -- `checked` is set
    // before its body is walked -- and its first request site is related, in
    // whichever module asked, when nothing else is.
    if !report.has_related { try relate_instance_site(report, g, checker) }
    report.fix_text = checker.failure_fix_text
    report.fix_at = checker.failure_fix_at
    report.fix_kind = checker.failure_fix_kind
    if checker.failure_fix_kind == 4u8 { report.fix_end = checker.failure_mismatch_end }
    // A conversion as the fix (D444, H09): a mismatch of two scalar numbers at a
    // one-token expression -- a name or a literal -- is wrapped in the expected type,
    // `maybe`, since a narrowing conversion changes what the program computes.
    var conversion_storage: [512]u8 = zero
    let scalar_expected = checker.failure_expected.kind == .Integer || checker.failure_expected.kind == .Float
    let scalar_actual = checker.failure_actual.kind == .Integer || checker.failure_actual.kind == .Float
    if mismatch && checker.failure_expected.kind != .Invalid && checker.failure_fix_kind == 3u8 && checker.failure_mismatch_end != 0usize && scalar_expected && scalar_actual && checker.failure_module < g.count {
        let failing_text = module_text(g, checker.failure_module)
        if checker.failure_mismatch_end <= failing_text.len && checker.failure_fix_at < checker.failure_mismatch_end && report.expected_text.len + checker.failure_mismatch_end - checker.failure_fix_at + 2usize <= conversion_storage.len {
            var conversion_at = tool.nptest_copy(conversion_storage[..], 0usize, report.expected_text)
            conversion_at = tool.nptest_copy(conversion_storage[..], conversion_at, "(")
            conversion_at = tool.nptest_copy(conversion_storage[..], conversion_at, failing_text[checker.failure_fix_at..checker.failure_mismatch_end])
            conversion_at = tool.nptest_copy(conversion_storage[..], conversion_at, ")")
            report.fix_text = conversion_storage[0usize..conversion_at]
            report.fix_end = checker.failure_mismatch_end
        }
    }
    let emitted = emit_diagnostic(report, path, module_text(g, checker.failure_module), module_lines(g, checker.failure_module), checker.failure_token, checker.failure_has_token, check.diagnostic_code(checker.failure_kind), message_storage[..message.count])
    report.has_related = false
    report.chain_count = 0usize
    report.fix_text = ""
    report.expected_text = ""
    report.actual_text = ""
    ret emitted
}

// A module's text, and none for an index past the graph (a diagnostic with no token).
fn module_text(g: *graph.Graph, module_index: usize) -> str {
    if module_index < g.count { ret g.modules[module_index].text }
    ret ""
}

fn module_lines(g: *graph.Graph, module_index: usize) -> []usize {
    var none: [1]usize = zero
    if module_index < g.count { ret g.modules[module_index].lines }
    ret none[0usize..0usize]
}

// The name facts of one diagnostic (D514), cleared once it is written.
fn clear_name_facts(report: *Sink) {
    report.symbol_text = ""
    report.owner_text = ""
    report.near_text = ""
}

// `e.mem.Arena` is the runtime's (D552, H05): `neper_mem_alloc`, `mark` and `reset`
// are the embedded runtime's code (D149), compiled before any program, and they read
// `base` at 0, `cap` at 8 and `off` at 16 of the arena the program hands them. A
// library whose `Arena` is laid out otherwise -- its fields reversed found the arena
// "exhausted" at the first allocation -- is refused here, at the declaration, before
// anything is lowered against it.
fn verify_runtime_arena(report: *Sink, checker: *check.Checker, g: *graph.Graph) -> err {
    let (mem_module, has_mem) = graph.find_module(g, "e.mem")
    if !has_mem { ret ok }
    var at = 0usize
    while at < checker.aggregate_count {
        let aggregate = checker.aggregates[at]
        if aggregate.module_index == mem_module && same(aggregate.name, "Arena") {
            let arena = check.make_type(.Named, "Arena", mem_module)
            let (info, info_error) = layout.type_info(checker, arena)
            let (base, base_error) = layout.field(checker, arena, "base")
            let (cap, cap_error) = layout.field(checker, arena, "cap")
            let (off, off_error) = layout.field(checker, arena, "off")
            let laid_out = info_error == ok && base_error == ok && cap_error == ok && off_error == ok && info.size == 24usize && base.offset == 0usize && cap.offset == 8usize && off.offset == 16usize && base.ty.kind == .Pointer && cap.ty.kind == .Integer && off.ty.kind == .Integer
            if laid_out { ret ok }
            try print_token_diagnostic(report, g, mem_module, aggregate.token, "E-LINK-0002", "`e.mem.Arena` is not laid out as the runtime reads it: `base: *u8` at 0, `cap: usize` at 8, `off: usize` at 16, twenty-four bytes")
            try finish_report(report)
            os.exit(1i32)
            ret ok
        }
        at += 1usize
    }
    ret ok
}

fn print_token_diagnostic(report: *Sink, g: *graph.Graph, module_index: usize, token: lex.Token, code: str, message: str) -> err {
    var path = "<unknown>"
    if module_index < g.count { path = g.modules[module_index].path }
    ret emit_diagnostic(report, path, module_text(g, module_index), module_lines(g, module_index), token, true, code, message)
}

// A syntax error names its position and, where the parser knows why, its reason.
// A keyword in a binding position is the one reason worth spelling out: it reads
// as an ordinary name and the generic "unexpected" wording explains nothing.
// Spec section 3: a soft delimiter still open at a column-0 declaration keyword is
// E-SYNTAX-0012, reported at the opener and naming the keyword that ended it (D275).
fn print_barrier_failure(report: *Sink, path: str, text: str, opener: lex.Token, keyword: lex.Token) -> err {
    var no_lines: [1]usize = zero
    var message_storage: [256]u8 = zero
    var message = capture_sink(message_storage[..])
    try write_all(&message, "`")
    try write_all(&message, lex.token_text(text, opener))
    try write_all(&message, "` opened here is still unclosed at `")
    try write_all(&message, lex.token_text(text, keyword))
    try write_all(&message, "` on line ")
    try write_usize(&message, lex.line_of(text, no_lines[0usize..0usize], usize(keyword.start)))
    ret emit_diagnostic(report, path, text, no_lines[0usize..0usize], opener, true, "E-SYNTAX-0012", message.capture[0usize..message.count])
}

fn print_parse_failure(report: *Sink, path: str, text: str, token: lex.Token, reserved_name: bool, too_deep: bool, expected: str) -> err {
    var no_lines: [1]usize = zero
    var message_storage: [1024]u8 = zero
    var message = capture_sink(message_storage[..])
    var code = "E-SYNTAX-9999"
    if too_deep {
        try write_all(&message, "nesting deeper than 128 levels of expressions, blocks and operators")
        ret emit_diagnostic(report, path, text, no_lines[0usize..0usize], token, true, code, message_storage[..message.count])
    }
    if reserved_name {
        code = "E-NAME-0003"
        try write_all(&message, "`")
        try write_all(&message, lex.token_text(text, token))
        try write_all(&message, "` is a keyword and cannot name a local or parameter")
    } else {
        // A token the scanner refused is a lexical error under its own code (D215).
        if token.kind == .Invalid {
            code = lex.invalid_code(text, token)
            try write_invalid_literal(&message, text, token)
        } else {
            try write_all(&message, "unexpected ")
            if token.kind == .Eof {
                try write_all(&message, "end of file")
            } else {
                if token.kind == .Newline {
                    try write_all(&message, "end of line")
                } else {
                    try write_all(&message, "`")
                    try write_all(&message, lex.token_text(text, token))
                    try write_all(&message, "`")
                }
            }
            if expected.len != 0usize {
                try write_all(&message, "; expected ")
                try write_all(&message, expected)
            }
        }
    }
    ret emit_diagnostic(report, path, text, no_lines[0usize..0usize], token, true, code, message_storage[..message.count])
}

// What is wrong with a token the scanner refused (T028): for a quoted literal, the
// escape it does not know with the ones it does, a missing closing quote, a control
// byte, or a character literal that is not one character; otherwise `invalid token`.
fn write_invalid_literal(message: *Sink, text: str, token: lex.Token) -> err {
    let start = usize(token.start)
    var end = usize(token.end)
    if end > text.len { end = text.len }
    if start < text.len && text[start] >= 128u8 { ret write_all(message, "a byte that is not valid UTF-8, or a non-ASCII character outside a string, character literal or comment") }
    if start < text.len && text[start] == 9u8 { ret write_all(message, "a tab; indent and separate with spaces") }
    if start < text.len && (text[start] < 32u8 || text[start] == 127u8) { ret write_all(message, "a control byte outside a string or character literal") }
    if start >= end || (text[start] != 34u8 && text[start] != 39u8) { ret write_all(message, "invalid token") }
    let quote = text[start]
    var noun = "string literal"
    if quote == 39u8 { noun = "character literal" }
    var at = start + 1usize
    while at < end && text[at] != quote {
        let byte = text[at]
        if byte == 92u8 && at + 1usize < end {
            let escaped = text[at + 1usize]
            var legal = escaped == 110u8 || escaped == 116u8 || escaped == 114u8 || escaped == 92u8 || escaped == 34u8 || escaped == 39u8 || escaped == 48u8
            var width = 2usize
            if escaped == 120u8 {
                legal = at + 3usize < end && lex.is_hex(text[at + 2usize]) && lex.is_hex(text[at + 3usize])
                width = 4usize
                if at + width > end { width = end - at }
            }
            if !legal {
                try write_all(message, "invalid escape `")
                try write_all(message, text[at..at + width])
                try write_all(message, "` in a ")
                try write_all(message, noun)
                ret write_all(message, "; the escapes are \\n \\t \\r \\\\ \\\" \\' \\0 and \\xHH")
            }
            at += width
            continue
        }
        if byte < 32u8 && byte != 10u8 && byte != 13u8 {
            try write_all(message, "a control byte inside a ")
            try write_all(message, noun)
            ret write_all(message, "; write it as an escape")
        }
        at += 1usize
    }
    if at >= end {
        try write_all(message, noun)
        ret write_all(message, " is not closed before the end of the line")
    }
    if quote == 39u8 { ret write_all(message, "a character literal holds exactly one character") }
    ret write_all(message, "invalid token")
}

// Every module is parsed while the graph is loaded, so a syntax error anywhere in
// the program surfaces here with the module that holds it.
fn load_graph(a: *mem.Arena, report: *Sink, loaded: *graph.Graph, path: str, root: str, arch: str, target_os: str) -> err {
    var no_hot: HotLoad = zero
    var no_held: [1][]const u8 = zero
    ret load_graph_in(a, report, loaded, &no_hot, no_held[0usize..0usize], path, root, arch, target_os, "")
}

// A hot build's loader (D322). The one-at-a-time loader parsed every module to find its
// imports and then declared every module so the edge rule could compare; a warm build of
// a two-million-line program spent six seconds there on modules it then kept. Here a
// module whose text hashes as its artifact says, in the artifact's build mode, is
// `unchanged`: its imports come from the artifact's Imports section and it is not
// parsed. Once the graph is complete, a module is `stable` when it is unchanged and
// every edge its artifact recorded names a stable module -- its fresh interface would
// be its artifact's, since the same source declares the same things -- and a stable
// module is kept as it stands. Everything else, and everything it imports, is parsed,
// resolved and declared as before, and the edge rule decides the unchanged among them
// against the interfaces of their targets, fresh or held.
// Whether an incremental build kept any module from its artifact: reason 3 (stable) or 4
// (unchanged, every edge holding). That is `--summary`'s warm build.
fn kept_any(reason: []u8, count: usize) -> bool {
    var at = 0usize
    while at < count && at < reason.len {
        if reason[at] == 3u8 || reason[at] == 4u8 { ret true }
        at += 1usize
    }
    ret false
}

type HotLoad = struct {
    on: bool,
    release: bool,
    unchecked: bool,
    triple: str,
    directory: str,
    // `emit-em-all --incremental`: the directory the command names, which holds the
    // artifacts and their signed manifest; empty for an executable's `.neper` tree.
    em_directory: str,
    scratch: *binary.Buffer,
    // Per module, sized to the graph's capacity: whether the source is unchanged
    // since its artifact, and whether the module is stable. The artifacts themselves
    // travel beside it as `held`, which the link reads.
    unchanged: []bool,
    stable: []bool,
    // Why each module was kept or rebuilt (D363, H14): 0 no artifact, 1 the source
    // changed, 2 the mode changed, 3 stable, 4 unchanged with every edge holding,
    // 5 unchanged with an edge that did not hold; the manifest lists them.
    reason: []u8,
    // An artifact whose recorded imports closed a cycle (D472, H24): its edges are
    // not the source's, so it is read as no artifact at all (`invalid-artifact`).
    distrust: []bool,
    // The checksum the previous manifest recorded per module (D473, H24), and the
    // checksum of the artifact read now; an artifact whose checksum is not the
    // recorded one is `invalid-artifact`, though the file is whole by it.
    recorded: []usize,
    recorded_known: []bool,
    hash_now: []usize,
    recorded_artifact_sha: []str,
    artifact_sha_now: []str,
    // The bytes' SHA-256 per module as the hot load read them (D507), for the
    // verification of a key hit and for the manifest's input line; and the
    // injected collision, `--fault-collision`, under which every key is a hit.
    sha_now: []str,
    fault_collision: bool,
    // The previous manifest's records, indexed by module name once (D473): the
    // value is a slot of `manifest_values`.
    manifest_read: bool,
    manifest_names: lookup.Index,
    manifest_values: []usize,
    manifest_sha_values: []str,
}

// A wave's artifacts on worker threads (D324): each worker reads its modules' artifacts
// into an arena of its own, validates them and compares the text's hash and the build
// mode, writing only its own modules' slots. Reading and checksumming a two-million-
// line program's artifacts -- hundreds of megabytes -- was two seconds of a warm build
// on one core. A worker's arena is sized by its texts, eight bytes of artifact per byte
// of text with a margin; a worker that runs out leaves the rest of its modules to the
// main thread, which does them out of the program's arena.
type ArtifactWorker = struct {
    arena: mem.Arena,
    modules: []usize,
    count: usize,
    paths: []str,
    texts: []str,
    held: [][]const u8,
    unchanged: []bool,
    reason: []u8,
    mode_id: usize,
    compiler_identity: usize,
    stopped: bool,
    stopped_at: usize,
    // The manifest's recorded content hashes (D473), and where the hash read goes.
    recorded: []usize,
    recorded_known: []bool,
    hash_now: []usize,
    recorded_artifact_sha: []str,
    artifact_sha_now: []str,
    sha_now: []str,
    fault_collision: bool,
    previous: [][]const u8,
}

fn artifact_worker_module(w: *ArtifactWorker, at: usize) -> err {
    let module_index = w.modules[at]
    let (old, old_error) = load_artifact(&w.arena, w.paths[at])
    if old_error == mem.Exhausted { ret old_error }
    let (sha, sha_error) = source_sha_now(&w.arena, old, old_error, w.texts[at], w.recorded_artifact_sha[module_index])
    if sha_error != ok { ret sha_error }
    w.sha_now[module_index] = sha
    var (reason, unchanged) = artifact_identity(&w.arena, old, old_error, w.texts[at], sha, w.mode_id, w.compiler_identity, w.fault_collision)
    if unchanged {
        let (hash, artifact_sha, verified) = artifact_content_verified(&w.arena, old, w.recorded[module_index], w.recorded_artifact_sha[module_index], w.recorded_known[module_index])
        w.hash_now[module_index] = hash
        w.artifact_sha_now[module_index] = artifact_sha
        if !verified {
            reason = 6u8
            unchanged = false
        }
    }
    w.reason[module_index] = reason
    w.unchanged[module_index] = unchanged
    if unchanged { w.held[module_index] = old }
    // (D1515) A module whose source changed keeps its artifact aside when this
    // compiler wrote it and the manifest vouches for it: the rebuild may reuse the
    // emission of the functions whose selection reads the same.
    if reason == 1u8 && module_index < w.previous.len && previous_trusted(&w.arena, old, w.compiler_identity, w.recorded[module_index], w.recorded_artifact_sha[module_index], w.recorded_known[module_index]) { w.previous[module_index] = old }
    ret ok
}

// The SHA-256 of a module's bytes as the hot load compares it. Where the manifest
// recorded the source's length and CRC-32C instead (an `emit-em-all` directory) and
// the text still has both, the bytes are the ones the artifact was built from and the
// digest is the artifact's own; anything else is hashed.
fn source_sha_now(a: *mem.Arena, old: []const u8, old_error: err, text: str, recorded: str) -> (str, err) {
    if old_error == ok && recorded.len == 16usize {
        let (crc, crc_error) = artifact_hash.crc32c(text, 0usize, 0usize)
        var key = 0usize
        var at = 0usize
        while at < 16usize {
            var nibble = usize(recorded[at]) - 48usize
            if recorded[at] >= 97u8 { nibble = usize(recorded[at]) - 87usize }
            key = (key << 4usize) | nibble
            at += 1usize
        }
        if crc_error == ok && key == ((text.len << 32usize) | crc) {
            let (written_sha, written_interface, written_error) = em.artifact_manifest_digests(old)
            if written_error == ok && written_sha.len == 64usize { ret (written_sha, ok) }
        }
    }
    let (sha, sha_error) = artifact_hash.sha256_hex(a, text)
    ret (sha, sha_error)
}

fn previous_trusted(a: *mem.Arena, old: []const u8, compiler_identity: usize, recorded: usize, recorded_sha: str, recorded_known: bool) -> bool {
    let (old_compiler, old_compiler_error) = em.artifact_compiler_hash(old)
    if old_compiler_error != ok || compiler_identity == 0usize || old_compiler != compiler_identity { ret false }
    let (hash, sha, verified) = artifact_content_verified(a, old, recorded, recorded_sha, recorded_known)
    ret verified
}

// The artifact's checksum, checked against the manifest's record when there is one
// (D473, H24): the checksum, and whether it is the recorded one. A module the
// previous authenticated manifest did not record is rebuilt. The manifest is the
// anchor: a file whole by its own checksum but not the
// one the manifest saw written -- replaced, or rewritten with the checksum redone --
// is not the cache's.
fn artifact_content_verified(a: *mem.Arena, old: []const u8, recorded: usize, recorded_sha: str, recorded_known: bool) -> (usize, str, bool) {
    let (checksum, checksum_error) = em.artifact_checksum(old)
    if checksum_error != ok { ret (0usize, "", false) }
    // An `emit-em-all` directory records no SHA-256 (sixteen digits of source record in
    // its place): the artifact is the recorded one by its checksum alone.
    var sha = ""
    if recorded_sha.len != 16usize {
        let (hashed, sha_error) = artifact_hash.sha256_hex(a, old)
        if sha_error != ok { ret (checksum, "", false) }
        sha = hashed
    }
    if !recorded_known || checksum != recorded || (recorded_sha.len != 16usize && !same(sha, recorded_sha)) { ret (checksum, sha, false) }
    // (D1325) A kept artifact's Interface must read back whole, declarations and
    // types, so the declarations can come from it rather than a lexed tree.
    if em.interface_payloads_read(old) != ok { ret (checksum, sha, false) }
    ret (checksum, sha, true)
}

// A key hit proved (D507, H15): the 64-bit key is a candidate fingerprint, not an
// equality. The bytes are the artifact's when their SHA-256 is the one it carries;
// when they are not -- a comment edited, D504, or a collision -- the canonical
// text's SHA-256 must be, and an artifact without that digest is rebuilt.
fn artifact_source_verified(a: *mem.Arena, old: []const u8, text_now: str, sha_now: str) -> bool {
    let (old_sha, old_interface, digests_error) = em.artifact_manifest_digests(old)
    if digests_error != ok { ret false }
    if same(old_sha, sha_now) { ret true }
    let (canonical_old, canonical_error) = em.artifact_canonical_sha256(old)
    if canonical_error != ok || canonical_old.len != 64usize { ret false }
    let (canonical_now, now_error) = em.canonical_sha256_hex(a, text_now)
    if now_error != ok { ret false }
    ret same(canonical_old, canonical_now)
}

// Whether an artifact on disk is the module as it stands (D205, D211, D368, D398):
// the reason code the manifest names, and whether the artifact is kept. A file that
// is there and is not an artifact -- a failed checksum, a bad layout -- is rebuilt
// like a missing one; a source, mode or compiler that differs is its own reason.
fn artifact_identity(a: *mem.Arena, old: []const u8, old_error: err, text_now: str, sha_now: str, mode_id: usize, compiler_identity: usize, fault_collision: bool) -> (u8, bool) {
    if old_error == em.InvalidArtifact { ret (6u8, false) }
    if old_error != ok { ret (0u8, false) }
    let (old_hash, old_hash_error) = em.artifact_source_hash(old)
    let (old_mode, old_mode_error) = em.artifact_mode(old)
    let (old_compiler, old_compiler_error) = em.artifact_compiler_hash(old)
    // The canonical text's hash is this compiler's function of the bytes (D933): an
    // artifact this compiler wrote from the same bytes -- its SHA-256 is the one the
    // verification below trusts -- holds the value the text would hash to now, so the
    // text is not stripped of its comments again at every warm build.
    var new_hash = old_hash
    var new_hash_error = old_hash_error
    let (written_sha, written_interface, written_error) = em.artifact_manifest_digests(old)
    let same_bytes = written_error == ok && same(written_sha, sha_now)
    if !(same_bytes && compiler_identity != 0usize && old_compiler_error == ok && old_compiler == compiler_identity) {
        (new_hash, new_hash_error) = em.source_text_hash(a, text_now)
    }
    if old_hash_error != ok || old_mode_error != ok || old_compiler_error != ok || new_hash_error != ok { ret (6u8, false) }
    if old_mode != mode_id { ret (2u8, false) }
    if old_hash != new_hash && !fault_collision { ret (1u8, false) }
    // The key is a candidate (D507, H15): the hit is proved by the bytes, or it is a
    // source change like any other.
    if !artifact_source_verified(a, old, text_now, sha_now) { ret (1u8, false) }
    // No identity means the compiler cannot prove it wrote this artifact: rebuild it
    // rather than trusting an artifact whose enum numbering/diagnostic tables may be
    // from another compiler build (the #1634 warm-cache failure).
    if compiler_identity == 0usize { ret (9u8, false) }
    // The compiler that wrote it is not this one (D398, H15): its code generation may
    // differ, so the artifact is rebuilt, whatever its source says.
    if old_compiler != compiler_identity {
        // The same compiler under other options (D431, H15): the top byte of the
        // identity is the inline cap, so a cap's artifacts are that cap's.
        if (old_compiler & OPTIONS_MASK) == (compiler_identity & OPTIONS_MASK) { ret (8u8, false) }
        ret (7u8, false)
    }
    ret (3u8, true)
}

// The identity below its options (D431): CRC-32C in the low word, size above, up to bit 54; bit 55 is
// `--gpu glsl` (D5888) and the top byte the other options.
const OPTIONS_MASK: usize = 36028797018963967usize

fn artifact_worker_entry(w: *ArtifactWorker) {
    var at = 0usize
    while at < w.count {
        let module_error = artifact_worker_module(w, at)
        if module_error != ok {
            w.stopped = true
            w.stopped_at = at
            ret
        }
        at += 1usize
    }
}

fn load_wave_artifacts(a: *mem.Arena, loaded: *graph.Graph, hot: *HotLoad, held: [][]const u8, directory: str, mode_id: usize, wave_start: usize, wave_end: usize, list: []usize) -> err {
    let wave_count = wave_end - wave_start
    if wave_count == 0usize { ret ok }
    var worker_count = wave_count
    let most_workers = graph.worker_cap(loaded, 8usize)
    if worker_count > most_workers { worker_count = most_workers }
    let (workers, workers_error) = mem.alloc[ArtifactWorker](a, worker_count)
    if workers_error != ok { ret workers_error }
    let (paths, paths_error) = mem.alloc[str](a, wave_count)
    if paths_error != ok { ret paths_error }
    let (texts, texts_error) = mem.alloc[str](a, wave_count)
    if texts_error != ok { ret texts_error }
    // Module i of the wave goes to worker i mod count, largest first would be better
    // but the sizes are alike enough; each worker's modules are gathered into a run.
    let (owner, owner_error) = mem.alloc[usize](a, wave_count)
    if owner_error != ok { ret owner_error }
    var loads: [8]usize = zero
    var order_at = 0usize
    while order_at < wave_count {
        var lightest = 0usize
        var worker_at = 1usize
        while worker_at < worker_count {
            if loads[worker_at] < loads[lightest] { lightest = worker_at }
            worker_at += 1usize
        }
        loads[lightest] += loaded.modules[wave_start + order_at].text.len + 4096usize
        owner[order_at] = lightest
        order_at += 1usize
    }
    var filled = 0usize
    var worker_at = 0usize
    while worker_at < worker_count {
        var blank: ArtifactWorker = zero
        workers[worker_at] = blank
        let first = filled
        var bytes = 0usize
        var list_at = 0usize
        while list_at < wave_count {
            if owner[list_at] == worker_at {
                let module_index = wave_start + list_at
                list[filled] = module_index
                let (artifact_path, path_error) = compiled_module_path(a, directory, loaded.modules[module_index].name, hot.triple)
                if path_error != ok { ret path_error }
                paths[filled] = artifact_path
                texts[filled] = loaded.modules[module_index].text
                bytes += loaded.modules[module_index].text.len
                filled += 1usize
            }
            list_at += 1usize
        }
        let (arena, arena_error) = graph.reserved_arena(a)
        if arena_error != ok { ret arena_error }
        workers[worker_at].arena = arena
        workers[worker_at].modules = list[first..filled]
        workers[worker_at].count = filled - first
        workers[worker_at].paths = paths[first..filled]
        workers[worker_at].texts = texts[first..filled]
        workers[worker_at].held = held
        workers[worker_at].unchanged = hot.unchanged
        workers[worker_at].reason = hot.reason
        workers[worker_at].recorded = hot.recorded
        workers[worker_at].recorded_known = hot.recorded_known
        workers[worker_at].hash_now = hot.hash_now
        workers[worker_at].recorded_artifact_sha = hot.recorded_artifact_sha
        workers[worker_at].artifact_sha_now = hot.artifact_sha_now
        workers[worker_at].sha_now = hot.sha_now
        workers[worker_at].fault_collision = hot.fault_collision
        workers[worker_at].previous = loaded.previous
        workers[worker_at].mode_id = mode_id
        workers[worker_at].compiler_identity = loaded.compiler_identity
        worker_at += 1usize
    }
    var threads: [8]os.Thread = zero
    var started: [8]bool = zero
    let stack_bytes = graph.thread_stack(a, 4194304usize)
    worker_at = 1usize
    while worker_at < worker_count {
        started[worker_at] = false
        let (thread, spawn_error) = os.thread_create[ArtifactWorker](artifact_worker_entry, &workers[worker_at], stack_bytes)
        if spawn_error == ok {
            threads[worker_at] = thread
            started[worker_at] = true
        }
        worker_at += 1usize
    }
    artifact_worker_entry(&workers[0usize])
    // Every started worker is joined before returning; the first error is returned after.
    var join_error = ok
    worker_at = 1usize
    while worker_at < worker_count {
        if started[worker_at] {
            let joined = os.thread_join(threads[worker_at])
            if joined != ok && join_error == ok { join_error = joined }
        } else {
            artifact_worker_entry(&workers[worker_at])
        }
        worker_at += 1usize
    }
    if join_error != ok { ret join_error }
    // What a worker left, out of the program's arena.
    worker_at = 0usize
    while worker_at < worker_count {
        loaded.worker_bytes += graph.arena_touched(&workers[worker_at].arena)
        if workers[worker_at].stopped {
            var remaining = workers[worker_at].stopped_at
            while remaining < workers[worker_at].count {
                let module_index = workers[worker_at].modules[remaining]
                let (old, old_error) = load_artifact(a, workers[worker_at].paths[remaining])
                if old_error == mem.Exhausted { ret old_error }
                let (sha, sha_error) = source_sha_now(a, old, old_error, loaded.modules[module_index].text, hot.recorded_artifact_sha[module_index])
                if sha_error != ok { ret sha_error }
                hot.sha_now[module_index] = sha
                var (reason, unchanged) = artifact_identity(a, old, old_error, loaded.modules[module_index].text, sha, mode_id, loaded.compiler_identity, hot.fault_collision)
                if unchanged {
                    let (hash, artifact_sha, verified) = artifact_content_verified(a, old, hot.recorded[module_index], hot.recorded_artifact_sha[module_index], hot.recorded_known[module_index])
                    hot.hash_now[module_index] = hash
                    hot.artifact_sha_now[module_index] = artifact_sha
                    if !verified {
                        reason = 6u8
                        unchanged = false
                    }
                }
                hot.reason[module_index] = reason
                hot.unchanged[module_index] = unchanged
                if unchanged { held[module_index] = old }
                remaining += 1usize
            }
        }
        worker_at += 1usize
    }
    ret ok
}

fn load_graph_hot(a: *mem.Arena, loaded: *graph.Graph, hot: *HotLoad, held: [][]const u8, path: str, root: str, arch: str, target_os: str, project_root: str) -> err {
    try graph.begin(a, loaded, path, root, arch, target_os, project_root)
    var directory = hot.em_directory
    if directory.len == 0usize {
        let (made, made_error) = artifact_directory(a, loaded, hot.release)
        if made_error != ok { ret made_error }
        directory = made
    }
    hot.directory = directory
    var mode_id = 0usize
    if hot.release { mode_id = 1usize }
    if hot.unchecked && hot.release { mode_id = 2usize }
    if hot.unchecked && !hot.release { mode_id = 3usize }
    let (list, list_error) = mem.alloc[usize](a, loaded.modules.len)
    if list_error != ok { ret list_error }
    // The previous build's manifest (D473, H24): authenticate it with the per-user key
    // before any module record can authorize cache reuse, then index it once.
    if !hot.manifest_read {
        hot.manifest_read = true
        var (manifest_path, manifest_path_error) = with_suffix(a, dirname(directory[0usize..directory.len - 1usize]), "build-manifest.json")
        if hot.em_directory.len != 0usize { (manifest_path, manifest_path_error) = tool.manifest_join(a, directory, "build-manifest.json") }
        if manifest_path_error != ok { ret manifest_path_error }
        let (manifest_text, manifest_error) = source.load(a, manifest_path)
        if manifest_error == ok && artifact_hash.cache_auth_verify(a, manifest_text) { try index_manifest_hashes(a, hot, manifest_text, loaded.modules.len) }
    }
    var module_at = 0usize
    while loaded.scanned < loaded.count {
        let wave_start = loaded.scanned
        let wave_end = loaded.count
        try graph.wave_texts(a, loaded, wave_start, wave_end)
        var to_parse = 0usize
        module_at = wave_start
        while module_at < wave_end {
            let (recorded, recorded_sha, recorded_known) = manifest_recorded_hash(hot, loaded.modules[module_at].name)
            hot.recorded[module_at] = recorded
            hot.recorded_artifact_sha[module_at] = recorded_sha
            hot.recorded_known[module_at] = recorded_known
            module_at += 1usize
        }
        try load_wave_artifacts(a, loaded, hot, held, directory, mode_id, wave_start, wave_end, list)
        module_at = wave_start
        while module_at < wave_end {
            // A distrusted artifact (D472) is no artifact: its module is parsed.
            if hot.unchanged[module_at] && module_at < hot.distrust.len && hot.distrust[module_at] {
                hot.unchanged[module_at] = false
                hot.reason[module_at] = 6u8
                held[module_at] = held[module_at][0usize..0usize]
            }
            if hot.unchanged[module_at] {
                let old = held[module_at]
                if true {
                    let (import_count, import_count_error) = em.artifact_import_count(old)
                    if import_count_error != ok { ret import_count_error }
                    var import_at = 0usize
                    while import_at < import_count {
                        let (name_index, qualifier_index, import_error) = em.artifact_import_at(old, import_at)
                        if import_error != ok { ret import_error }
                        let (name, name_error) = artifact_string(a, old, name_index)
                        if name_error != ok { ret name_error }
                        let (qualifier, qualifier_error) = artifact_string(a, old, qualifier_index)
                        if qualifier_error != ok { ret qualifier_error }
                        try graph.add_import(loaded, module_at, name, qualifier)
                        import_at += 1usize
                    }
                }
            }
            if !hot.unchanged[module_at] {
                list[to_parse] = module_at
                to_parse += 1usize
            }
            module_at += 1usize
        }
        try graph.front_modules(a, loaded, list[0usize..to_parse])
        try graph.wave_imports(a, loaded, wave_start, wave_end)
    }
    try graph.finish(loaded)
    // Stability, to a fixed point over the artifacts' edges: the import graph has no
    // cycle, so a few rounds settle it.
    let (module_entries, module_entries_error) = mem.alloc[lookup.Entry](a, loaded.count * 8usize + 256usize)
    if module_entries_error != ok { ret module_entries_error }
    var modules: lookup.Index = zero
    try lookup.attach(&modules, module_entries)
    var name_at = 0usize
    while name_at < loaded.count {
        try lookup.insert(&modules, 0usize, 0usize, loaded.modules[name_at].name, name_at)
        hot.stable[name_at] = hot.unchanged[name_at]
        name_at += 1usize
    }
    var settled = false
    while !settled {
        settled = true
        module_at = 0usize
        while module_at < loaded.count {
            if hot.stable[module_at] {
                let old = held[module_at]
                let (edge_count, count_error) = em.artifact_dependency_count(old)
                if count_error != ok { ret count_error }
                let (deps, strings, open_error) = em.dependencies_open(old)
                if open_error != ok { ret open_error }
                var edge_at = 0usize
                while edge_at < edge_count && hot.stable[module_at] {
                    let (dependency, dependency_error) = em.dependency_in(old, deps, strings, edge_at)
                    if dependency_error != ok { ret dependency_error }
                    let (target_name, target_name_error) = artifact_string_in(old, strings, dependency.module_index)
                    if target_name_error != ok { ret target_name_error }
                    let (target_at, found_target) = lookup.find(&modules, 0usize, 0usize, target_name)
                    if !found_target || !hot.stable[target_at] {
                        hot.stable[module_at] = false
                        settled = false
                    }
                    edge_at += 1usize
                }
            }
            module_at += 1usize
        }
    }
    // What the front end must still cover now: every changed module and everything it
    // imports, since declaring one needs its imports declared. An unchanged module
    // that is not stable waits for settle, which parses it only if it must be rebuilt.
    var needed = 0usize
    module_at = 0usize
    while module_at < loaded.count {
        if !hot.unchanged[module_at] {
            list[needed] = module_at
            needed += 1usize
        }
        module_at += 1usize
    }
    var queue_at = 0usize
    while queue_at < needed {
        let module_index = list[queue_at]
        let end = loaded.modules[module_index].first_import + loaded.modules[module_index].import_count
        var import_at = loaded.modules[module_index].first_import
        while import_at < end {
            let imported = loaded.imports[import_at].target
            var listed = false
            var scan = 0usize
            while scan < needed {
                if list[scan] == imported {
                    listed = true
                    break
                }
                scan += 1usize
            }
            if !listed {
                list[needed] = imported
                needed += 1usize
            }
            import_at += 1usize
        }
        queue_at += 1usize
    }
    var unparsed = 0usize
    queue_at = 0usize
    loaded.interfaces = held
    while queue_at < needed {
        // (D1511, C036) A stable import in a debug build declares from its artifact's
        // Interface when that says everything the checker needs: no tree at all. A
        // stable module is never rebuilt later in the build, so what is declared
        // from it stands; a release build still wants the oracle's short bodies.
        let candidate = list[queue_at]
        if !loaded.modules[candidate].has_tree && !hot.release && hot.unchanged[candidate] && candidate < hot.stable.len && hot.stable[candidate] && candidate < loaded.from_interface.len && em.interface_decodable(held[candidate]) {
            loaded.from_interface[candidate] = true
            queue_at += 1usize
            continue
        }
        if !loaded.modules[list[queue_at]].has_tree {
            list[unparsed] = list[queue_at]
            unparsed += 1usize
            // An unchanged import of a changed module is parsed for its declarations
            // alone (D392): a header tree, in a debug build. A release build's oracle
            // wants the bodies it would inline from, which are the short ones (D421):
            // the header tree keeps those and skips the rest.
            if hot.unchanged[list[queue_at]] && list[queue_at] < loaded.want_headers.len { loaded.want_headers[list[queue_at]] = true }
        }
        queue_at += 1usize
    }
    ret graph.front_modules(a, loaded, list[0usize..unparsed])
}

// The compiler's own identity (D398, H15): the hash of its executable, written into
// every artifact and compared on every incremental load, so a rebuilt compiler
// rebuilds what it reads. The executable is found as the command line named it
// (`os.executable_path` is outside the bootstrap's fixed surface); a compiler that
// cannot find or read itself that way leaves zero, which compares as nothing -- the
// behaviour before the field.
fn learn_compiler_identity(a: *mem.Arena, loaded: *graph.Graph, self_path: str, args: []str) {
    loaded.gpu_glsl = gpu_glsl_flag(args)
    if self_path.len == 0usize { ret }
    let (self_bytes, self_error) = source.load(a, self_path)
    if self_error != ok { ret }
    // CRC-32C of the bytes with the size above it (D411): the CRC32 instruction
    // makes the eight megabytes of the compiler a fraction of a millisecond, where
    // xxHash64 in its own code was a sixth of a warm build's CPU.
    let (self_crc, self_crc_error) = artifact_hash.crc32c(self_bytes, 0usize, 0usize)
    if self_crc_error != ok { ret }
    // The options that change what the compiler writes ride in the top byte (D431,
    // H15): `--inline-cap N` as N + 1 in the low six bits, zero without the flag, so
    // a warm build under another cap rebuilds every module as `options-changed`; a
    // cap past 62 counts as 62, the caps a measurement uses being small. The two bits
    // above carry the instruction level less one (D765), so a build at another level
    // rebuilds every module the same way rather than linking the other level's code.
    var options = inline_cap_flag(args)
    if options > 63usize { options = 63usize }
    options += (cpu_level_flag(args) - 1usize) * 64usize
    loaded.cpu_level = cpu_level_flag(args)
    // (D5888) Bit 55, below the options byte, is `--gpu glsl`: those kernels' modules carry GLSL as well.
    var glsl_bit = 0usize
    if loaded.gpu_glsl { glsl_bit = 36028797018963968usize }
    loaded.compiler_identity = ((self_crc | (self_bytes.len << 32usize)) & OPTIONS_MASK) | glsl_bit | (options << 56usize)
}

fn init_hot_load(a: *mem.Arena, hot: *HotLoad, scratch: *binary.Buffer, loaded: *graph.Graph, args: []str, on: bool, release: bool, unchecked: bool) -> err {
    hot.on = on
    hot.release = release
    hot.unchecked = unchecked
    hot.scratch = scratch
    if !on { ret ok }
    if same(args[1usize], "emit-em-all") { hot.em_directory = args[6usize] }
    // A release build's header trees keep the oracle's candidates (D421): the
    // declarations of at most the tokens `lower.oracle_module` looks at.
    loaded.header_body_cap = 0usize
    if release { loaded.header_body_cap = lower.oracle_candidate_tokens() }
    let (triple, triple_error) = target_triple(a, args[4usize], args[5usize])
    if triple_error != ok { ret triple_error }
    hot.triple = triple
    let (scratch_storage, scratch_error) = mem.alloc[u8](a, 4194304usize)
    if scratch_error != ok { ret scratch_error }
    try binary.init(scratch, scratch_storage)
    let (unchanged, unchanged_error) = mem.alloc[bool](a, loaded.modules.len)
    if unchanged_error != ok { ret unchanged_error }
    let (stable, stable_error) = mem.alloc[bool](a, loaded.modules.len)
    if stable_error != ok { ret stable_error }
    let (reason, reason_error) = mem.alloc[u8](a, loaded.modules.len)
    if reason_error != ok { ret reason_error }
    let (distrust, distrust_error) = mem.alloc[bool](a, loaded.modules.len)
    if distrust_error != ok { ret distrust_error }
    let (recorded, recorded_error) = mem.alloc[usize](a, loaded.modules.len)
    if recorded_error != ok { ret recorded_error }
    let (recorded_known, recorded_known_error) = mem.alloc[bool](a, loaded.modules.len)
    if recorded_known_error != ok { ret recorded_known_error }
    let (hash_now, hash_now_error) = mem.alloc[usize](a, loaded.modules.len)
    if hash_now_error != ok { ret hash_now_error }
    let (recorded_artifact_sha, recorded_artifact_sha_error) = mem.alloc[str](a, loaded.modules.len)
    if recorded_artifact_sha_error != ok { ret recorded_artifact_sha_error }
    let (artifact_sha_now, artifact_sha_now_error) = mem.alloc[str](a, loaded.modules.len)
    if artifact_sha_now_error != ok { ret artifact_sha_now_error }
    let (sha_now, sha_now_error) = mem.alloc[str](a, loaded.modules.len)
    if sha_now_error != ok { ret sha_now_error }
    var at = 0usize
    while at < loaded.modules.len {
        unchanged[at] = false
        stable[at] = false
        reason[at] = 0u8
        distrust[at] = false
        recorded[at] = 0usize
        recorded_known[at] = false
        hash_now[at] = 0usize
        recorded_artifact_sha[at] = ""
        artifact_sha_now[at] = ""
        sha_now[at] = ""
        at += 1usize
    }
    hot.sha_now = sha_now
    hot.fault_collision = has_flag(args, "--fault-collision")
    hot.unchanged = unchanged
    hot.stable = stable
    hot.reason = reason
    hot.distrust = distrust
    hot.recorded = recorded
    hot.recorded_known = recorded_known
    hot.hash_now = hash_now
    hot.recorded_artifact_sha = recorded_artifact_sha
    hot.artifact_sha_now = artifact_sha_now
    ret ok
}

// Every module's artifact bytes for the link, empty until the hot loader or settle
// fills them.
fn clear_held(held: [][]const u8) {
    var no_bytes: []const u8 = zero
    var at = 0usize
    while at < held.len {
        held[at] = no_bytes
        at += 1usize
    }
}

// Every module's manifest digests (D323), before the manifest is written: a parsed
// module's from its text and tokens, an unparsed one's from its artifact, which
// carries them since format 7; a module with neither is scanned for them.
fn fill_manifest_digests(a: *mem.Arena, loaded: *graph.Graph, held: [][]const u8, sha_now: []str) -> err {
    var module_at = 0usize
    while module_at < loaded.count {
        if loaded.modules[module_at].sha256.len == 0usize {
            // The input's digest is the bytes' own (D507, H15): the one the hot load
            // took, or taken now -- never the artifact's, which is of the bytes it
            // was built from, and a kept module's may differ by a comment (D504).
            var sha = ""
            if module_at < sha_now.len { sha = sha_now[module_at] }
            if sha.len != 64usize {
                let (computed, sha_error) = artifact_hash.sha256_hex(a, loaded.modules[module_at].text)
                if sha_error != ok { ret sha_error }
                sha = computed
            }
            loaded.modules[module_at].sha256 = sha
            var carried = false
            if !loaded.modules[module_at].has_tree && module_at < held.len && held[module_at].len != 0usize {
                let (artifact_sha, interface_sha, digests_error) = em.artifact_manifest_digests(held[module_at])
                if digests_error != ok { ret digests_error }
                if interface_sha.len == 64usize {
                    loaded.modules[module_at].interface_sha256 = interface_sha
                    carried = true
                }
            }
            if !carried {
                let (interface_sha, interface_error) = tool.manifest_interface_sha256(a, loaded, module_at)
                if interface_error != ok { ret interface_error }
                loaded.modules[module_at].interface_sha256 = interface_sha
            }
        }
        module_at += 1usize
    }
    ret ok
}

fn load_graph_in(a: *mem.Arena, report: *Sink, loaded: *graph.Graph, hot: *HotLoad, held: [][]const u8, path: str, root: str, arch: str, target_os: str, project_root: str) -> err {
    var no_lines: [1]usize = zero
    var load_error = ok
    if hot.on {
        load_error = load_graph_hot(a, loaded, hot, held, path, root, arch, target_os, project_root)
        // A cycle closed by an artifact's recorded imports (D472, H24): a kept
        // module's imports come from its artifact, and an artifact that names a
        // module which imports it is damaged or forged -- no source can spell that
        // cycle. The artifact is distrusted and the load runs again with the module
        // parsed, once per such artifact; a cycle the sources close is reported.
        var retries = 0usize
        while load_error == graph.ImportCycle && loaded.has_import_failure && loaded.failure_module < loaded.count && loaded.failure_module < hot.unchanged.len && hot.unchanged[loaded.failure_module] && retries < loaded.count {
            hot.distrust[loaded.failure_module] = true
            clear_held(held)
            load_error = load_graph_hot(a, loaded, hot, held, path, root, arch, target_os, project_root)
            retries += 1usize
        }
    } else {
        load_error = graph.load(a, loaded, path, root, arch, target_os, project_root)
    }
    // The kept modules' checksums (D473), for the manifest.
    if hot.on && load_error == ok {
        var hashed_at = 0usize
        while hashed_at < loaded.count && hashed_at < hot.unchanged.len {
            if hot.unchanged[hashed_at] {
                loaded.modules[hashed_at].artifact_hash = hot.hash_now[hashed_at]
                loaded.modules[hashed_at].artifact_hash_known = true
                loaded.modules[hashed_at].artifact_sha256 = hot.artifact_sha_now[hashed_at]
                loaded.modules[hashed_at].artifact_sha256_known = true
            }
            hashed_at += 1usize
        }
    }
    report.toolchain_root = loaded.toolchain_root
    report.project_root = loaded.project.root
    report.project_has_sources = loaded.project.has_sources
    // The operand is what was loaded (D427), unless a flag already named it.
    if report.operand_source.len == 0usize { report.operand_source = path }
    if load_error != ok && loaded.has_failure && loaded.failure_module < loaded.count {
        let module = loaded.modules[loaded.failure_module]
        if loaded.failure_barrier {
            try print_barrier_failure(report, module.path, module.text, loaded.failure_token, loaded.failure_keyword)
        } else {
            try print_parse_failure(report, module.path, module.text, loaded.failure_token, loaded.failure_reserved_name, loaded.failure_too_deep, loaded.failure_expected)
        }
        try finish_report(report)
        os.exit(1i32)
    }
    // The project's asset manifest (D777): what `project.yaml` declares that the
    // loader cannot take is reported at the manifest under E-MODULE-9999.
    if load_error == assets.InvalidManifest || load_error == assets.AssetMissing || load_error == assets.AssetTooLarge {
        var message_storage: [512]u8 = zero
        let message = asset_failure_message(message_storage[..], load_error, loaded.asset_missing)
        let (manifest_path, manifest_path_error) = tool.manifest_join(a, loaded.project.root, "project.yaml")
        if manifest_path_error != ok { ret manifest_path_error }
        var no_token: lex.Token = zero
        try emit_diagnostic(report, manifest_path, "", no_lines[0usize..0usize], no_token, false, "E-MODULE-9999", message)
        try finish_report(report)
        os.exit(1i32)
    }
    // A `use` naming no module, or closing a cycle, is reported at the module that
    // wrote it under docs/diagnostics.md's E-MODULE codes (D215).
    if load_error != ok && loaded.has_import_failure && loaded.failure_module < loaded.count {
        var message_storage: [1024]u8 = zero
        var message = capture_sink(message_storage[..])
        var code = "E-MODULE-0001"
        try write_all(&message, "`use ")
        try write_all(&message, loaded.failure_import)
        if load_error == graph.ImportCycle {
            code = "E-MODULE-0002"
            try write_all(&message, "` closes an import cycle")
        } else {
            if load_error == graph.DuplicateModule {
                try write_all(&message, "` is defined by both source roots")
            } else {
                if load_error == project.ModuleNotFound {
                    try write_all(&message, "` names no module under the source root or the toolchain")
                } else {
                    if load_error == project.NoVariant {
                        try write_all(&message, "` ")
                        try write_all(&message, loaded.variant_note)
                    } else {
                        code = "E-MODULE-9999"
                        if load_error == project.AmbiguousVariant {
                            try write_all(&message, "` has more than one source variant for the target")
                        } else {
                            try write_all(&message, "` cannot be resolved")
                        }
                    }
                }
            }
        }
        var no_token: lex.Token = zero
        try emit_diagnostic(report, loaded.modules[loaded.failure_module].path, "", no_lines[0usize..0usize], no_token, false, code, message_storage[..message.count])
        try finish_report(report)
        os.exit(1i32)
    }
    ret load_error
}

fn named_resolve_failure(resolve_error: err) -> bool {
    ret resolve_error == resolve.UnknownConvention || resolve_error == resolve.ModuleShadow || resolve_error == resolve.DuplicateLocal || resolve_error == resolve.ReservedLocal || resolve_error == resolve.ReservedName || resolve_error == resolve.DuplicateName || resolve_error == resolve.QualifierCollision
}

fn resolve_name_code(resolve_error: err) -> str {
    if resolve_error == resolve.DuplicateName { ret "E-NAME-0001" }
    if resolve_error == resolve.QualifierCollision { ret "E-NAME-0002" }
    ret "E-NAME-0003"
}

fn write_resolve_name_message(failure: *Sink, resolver: *resolve.Resolver, resolve_error: err) -> err {
    if resolve_error == resolve.UnknownConvention { ret write_all(failure, "is not a calling convention; spec section 5 names c, sysv, win64 and stdcall") }
    if resolve_error == resolve.ReservedLocal { ret write_all(failure, "is a reserved name and cannot name a local or parameter") }
    if resolve_error == resolve.ReservedName { ret write_all(failure, "is a reserved name and cannot name a declaration") }
    if resolve_error == resolve.QualifierCollision { ret write_all(failure, "collides with a use qualifier in this module") }
    if resolve_error == resolve.DuplicateName {
        try write_all(failure, "already names a module-scope ")
        try write_all(failure, resolver.failure_owner)
        ret write_all(failure, "; each name may be declared once per namespace")
    }
    if resolve_error == resolve.ModuleShadow {
        try write_all(failure, "already names a module-scope ")
        try write_all(failure, resolver.failure_owner)
        ret write_all(failure, "; a local or parameter may not reuse it")
    }
    ret write_all(failure, "is already bound in an active scope")
}

fn print_resolve_name_diagnostic(report: *Sink, g: *graph.Graph, resolver: *resolve.Resolver, resolve_error: err) -> err {
    var path = "<unknown>"
    if resolver.failure_module < g.count { path = g.modules[resolver.failure_module].path }
    var message_storage: [4096]u8 = zero
    var message = capture_sink(message_storage[..])
    try write_all(&message, "`")
    try write_all(&message, resolver.failure_name)
    try write_all(&message, "` ")
    try write_resolve_name_message(&message, resolver, resolve_error)
    // A local that collides (T029): renamed with every use in its scope, as one
    // `maybe` fix the repair loop applies without a model turn.
    var sites: [256]usize = zero
    var fresh_storage: [80]u8 = zero
    var site_count = 0usize
    if resolver.failure_module < g.count && (resolve_error == resolve.ModuleShadow || resolve_error == resolve.ReservedLocal || resolve_error == resolve.DuplicateLocal) {
        let tokens = g.modules[resolver.failure_module].tokens
        let module_text_of = g.modules[resolver.failure_module].text
        let owner = resolver.failure_owner
        let callable = same(owner, "function") || same(owner, "extern function") || same(owner, "compiler intrinsic")
        let qualifier = same(owner, "use qualifier")
        let typed = resolve_error == resolve.ReservedLocal && resolve.is_builtin_type(resolver.failure_name)
        site_count = rename_sites(tokens, module_text_of, resolver.failure_name, usize(resolver.failure_token.start), callable, qualifier, typed, sites[..])
        let fresh = free_local_name(resolver, resolver.failure_module, tokens, module_text_of, resolver.failure_name, fresh_storage[..])
        if site_count != 0usize && fresh.len != 0usize {
            report.fix_text = fresh
            report.fix_at = usize(resolver.failure_token.start)
            report.fix_end = usize(resolver.failure_token.end)
            report.fix_kind = 5u8
            report.fix_sites = sites[0usize..site_count]
        }
    }
    let emitted = emit_diagnostic(report, path, module_text(g, resolver.failure_module), module_lines(g, resolver.failure_module), resolver.failure_token, true, resolve_name_code(resolve_error), message_storage[..message.count])
    report.fix_text = ""
    report.fix_kind = 0u8
    ret emitted
}

// The token beside `at` in the given direction, past newlines (comments are trivia); `at` itself
// when there is none.
fn neighbour_token(tokens: []lex.Token, at: usize, forward: bool) -> usize {
    var probe = at
    while true {
        if forward {
            if probe + 1usize >= tokens.len { ret at }
            probe += 1usize
        } else {
            if probe == 0usize { ret at }
            probe = probe - 1usize
        }
        if tokens[probe].kind != .Newline { ret probe }
    }
    ret at
}

// Where a colliding local stands (T029): its own token, then every identifier of the
// same spelling up to the end of its scope -- the block a `let` or `var` is in, or the
// body a parameter, `for` name or capture heads. Not a use: a member or variant after
// `.`, a field label in a literal, and by the collision's kind a call of the function
// it collides with, a qualified path through the qualifier, or the builtin type in a
// type position or conversion. Zero sites when more than `sites` holds, so a rename is
// never partial.
fn rename_sites(tokens: []lex.Token, module_text_of: str, name: str, start: usize, callable: bool, qualifier: bool, typed: bool, sites: []usize) -> usize {
    var declared = 0usize
    while declared < tokens.len && usize(tokens[declared].start) != start { declared += 1usize }
    if declared == tokens.len || sites.len == 0usize { ret 0usize }
    // A `let`/`var` name ends with its block; a header's name ends with the body after it.
    var back = declared
    var statement = false
    while true {
        let previous = neighbour_token(tokens, back, false)
        if previous == back { break }
        let kind = tokens[previous].kind
        if kind == .KwLet || kind == .KwVar {
            statement = true
            break
        }
        if kind != .Identifier && kind != .PunctComma && kind != .PunctLParen { break }
        back = previous
    }
    sites[0usize] = start
    var count = 1usize
    var depth = 0usize
    var at = declared + 1usize
    while at < tokens.len {
        let kind = tokens[at].kind
        if kind == .PunctLBrace { depth += 1usize }
        if kind == .PunctRBrace {
            if depth == 0usize { ret count }
            depth = depth - 1usize
            if depth == 0usize && !statement { ret count }
        }
        if kind == .Identifier && same(lex.token_text(module_text_of, tokens[at]), name) {
            let before = tokens[neighbour_token(tokens, at, false)].kind
            let after_at = neighbour_token(tokens, at, true)
            let after = tokens[after_at].kind
            var counted = before != .PunctDot
            if after == .PunctColon && (before == .PunctLBrace || before == .PunctComma) { counted = false }
            if callable && after == .PunctLParen { counted = false }
            if qualifier && after == .PunctDot {
                let member_at = neighbour_token(tokens, after_at, true)
                let member = lex.token_text(module_text_of, tokens[member_at])
                let past = tokens[neighbour_token(tokens, member_at, true)].kind
                if past == .PunctLParen || past == .PunctLBracket || (member.len != 0usize && member[0usize] >= 65u8 && member[0usize] <= 90u8) { counted = false }
            }
            if typed && (after == .PunctLParen || after == .PunctLBracket || before == .PunctColon || before == .PunctArrow || before == .PunctStar || before == .PunctRBracket || before == .PunctLBracket || before == .KwConst) { counted = false }
            if counted {
                if count == sites.len { ret 0usize }
                sites[count] = usize(tokens[at].start)
                count += 1usize
            }
        }
        at += 1usize
    }
    ret count
}

// A name for the renamed local (T029): `name_value`, then `name_value2` to `9`, the
// first that is not reserved, not a module-scope name, and not spelt by any identifier
// in the module; empty when none is.
fn free_local_name(resolver: *resolve.Resolver, module_index: usize, tokens: []lex.Token, module_text_of: str, name: str, storage: []u8) -> str {
    let base = name.len + 6usize
    if base + 1usize > storage.len { ret "" }
    var at = tool.nptest_copy(storage, 0usize, name)
    at = tool.nptest_copy(storage, at, "_value")
    var attempt = 1u8
    while attempt <= 9u8 {
        var length = base
        if attempt > 1u8 {
            storage[base] = 48u8 + attempt
            length = base + 1usize
        }
        let candidate = storage[0usize..length]
        var taken = resolve.reserved(candidate)
        if !taken {
            let (owner, owned) = resolve.module_name_owner(resolver, module_index, candidate)
            taken = owned
        }
        var scan = 0usize
        while !taken && scan < tokens.len {
            if tokens[scan].kind == .Identifier && same(lex.token_text(module_text_of, tokens[scan]), candidate) { taken = true }
            scan += 1usize
        }
        if !taken { ret candidate }
        attempt += 1u8
    }
    ret ""
}

fn print_resolve_diagnostic(report: *Sink, g: *graph.Graph, resolver: *resolve.Resolver, resolve_error: err) -> err {
    if resolve_error == mem.Exhausted { ret exhausted_diagnostic(report) }
    if resolve_error == resolve.UnknownName && resolver.failure_has_token {
        if resolver.failure_has_context {
            try print_token_diagnostic(report, g, resolver.failure_module, resolver.failure_context_token, "E-TYPE-0002", "initializer type does not match binding")
        }
        // The nearest name as a fix (D445, H09): named in the message and offered as
        // one `maybe` edit over the token.
        // The name as a fact (D514, H18): the token's text, and the candidate.
        if resolver.failure_module < g.count && usize(resolver.failure_token.end) <= g.modules[resolver.failure_module].text.len {
            report.symbol_text = lex.token_text(g.modules[resolver.failure_module].text, resolver.failure_token)
        }
        report.near_text = resolver.failure_near
        // The name itself in the message (T028), so a second site reads apart from an
        // unfixed first one.
        var near_storage: [512]u8 = zero
        var near_at = tool.nptest_copy(near_storage[..], 0usize, "unknown value name `")
        near_at = tool.nptest_copy(near_storage[..], near_at, report.symbol_text)
        near_at = tool.nptest_copy(near_storage[..], near_at, "`")
        if resolver.failure_near.len != 0usize {
            near_at = tool.nptest_copy(near_storage[..], near_at, "; did you mean `")
            near_at = tool.nptest_copy(near_storage[..], near_at, resolver.failure_near)
            near_at = tool.nptest_copy(near_storage[..], near_at, "`?")
            report.fix_text = resolver.failure_near
            report.fix_at = usize(resolver.failure_token.start)
            report.fix_end = usize(resolver.failure_token.end)
            report.fix_kind = 4u8
        }
        let unknown_emitted = print_token_diagnostic(report, g, resolver.failure_module, resolver.failure_token, "E-NAME-9999", near_storage[0usize..near_at])
        report.fix_text = ""
        clear_name_facts(report)
        ret unknown_emitted
    }
    // An unknown type name (D485, H09): at its token, the nearest type in scope
    // named and offered as a `maybe` fix, as an unknown value name is.
    if resolve_error == resolve.UnknownType && resolver.failure_has_token {
        var type_storage: [512]u8 = zero
        var type_at = tool.nptest_copy(type_storage[..], 0usize, "unknown type `")
        type_at = tool.nptest_copy(type_storage[..], type_at, resolver.failure_name)
        type_at = tool.nptest_copy(type_storage[..], type_at, "`")
        if resolver.failure_near.len != 0usize {
            type_at = tool.nptest_copy(type_storage[..], type_at, "; did you mean `")
            type_at = tool.nptest_copy(type_storage[..], type_at, resolver.failure_near)
            type_at = tool.nptest_copy(type_storage[..], type_at, "`?")
            report.fix_text = resolver.failure_near
            report.fix_at = usize(resolver.failure_token.start)
            report.fix_end = usize(resolver.failure_token.end)
            report.fix_kind = 4u8
        }
        report.symbol_text = resolver.failure_name
        report.near_text = resolver.failure_near
        let type_emitted = print_token_diagnostic(report, g, resolver.failure_module, resolver.failure_token, "E-NAME-9999", type_storage[0usize..type_at])
        report.fix_text = ""
        clear_name_facts(report)
        ret type_emitted
    }
    // A module without the member named (D447, H09): the module and the member in
    // the message, the nearest export named and offered as a `maybe` fix.
    if resolve_error == resolve.UnknownMember && resolver.failure_has_token {
        var member_storage: [512]u8 = zero
        var member_at = tool.nptest_copy(member_storage[..], 0usize, "`")
        member_at = tool.nptest_copy(member_storage[..], member_at, resolver.failure_owner)
        member_at = tool.nptest_copy(member_storage[..], member_at, "` has no member `")
        member_at = tool.nptest_copy(member_storage[..], member_at, resolver.failure_name)
        member_at = tool.nptest_copy(member_storage[..], member_at, "`")
        // A toolchain module the project replaced (D821): the member is missing from
        // the project's file, which the message names, since every module -- the
        // toolchain's own included -- is resolved against the replacement (spec 2).
        let owner_module = resolver.failure_target
        if owner_module < g.count && g.modules[owner_module].name.len > 2usize && g.modules[owner_module].name[0usize] == 101u8 && g.modules[owner_module].name[1usize] == 46u8 {
            let (toolchain_relative, under_toolchain) = project.relative_under(g.modules[owner_module].path, g.toolchain_root, "lib")
            if !under_toolchain {
                member_at = tool.nptest_copy(member_storage[..], member_at, "; `")
                member_at = tool.nptest_copy(member_storage[..], member_at, g.modules[owner_module].name)
                member_at = tool.nptest_copy(member_storage[..], member_at, "` is `")
                member_at = tool.nptest_copy(member_storage[..], member_at, g.modules[owner_module].path)
                member_at = tool.nptest_copy(member_storage[..], member_at, "`, the project's replacement of the toolchain's")
            }
        }
        if resolver.failure_near.len != 0usize {
            member_at = tool.nptest_copy(member_storage[..], member_at, "; did you mean `")
            member_at = tool.nptest_copy(member_storage[..], member_at, resolver.failure_near)
            member_at = tool.nptest_copy(member_storage[..], member_at, "`?")
            report.fix_text = resolver.failure_near
            report.fix_at = usize(resolver.failure_token.start)
            report.fix_end = usize(resolver.failure_token.end)
            report.fix_kind = 4u8
        }
        report.symbol_text = resolver.failure_name
        report.owner_text = resolver.failure_owner
        report.near_text = resolver.failure_near
        let member_emitted = print_token_diagnostic(report, g, resolver.failure_module, resolver.failure_token, "E-NAME-9999", member_storage[0usize..member_at])
        report.fix_text = ""
        clear_name_facts(report)
        ret member_emitted
    }
    // Declaration and scope collisions carry an exact token and the offending
    // name; docs/diagnostics.md reserves E-NAME-0001 through E-NAME-0003 for them.
    if resolver.failure_has_token && named_resolve_failure(resolve_error) {
        ret print_resolve_name_diagnostic(report, g, resolver, resolve_error)
    }
    var token: lex.Token = zero
    if resolver.failure_has_token { token = resolver.failure_token }
    ret print_token_diagnostic(report, g, resolver.failure_module, token, "E-NAME-9999", "name resolution failed")
}

// The NIR pools are program-wide (D302): a capacity that fills names the whole program,
// not the function being lowered when it filled, and the message says which pool and
// how large the program is so the limit reads as a limit rather than a fault in `main`.
fn write_capacity_diagnostic(message: *Sink, builder: *nir.Builder, name: str) -> err {
    var pool = "NIR"
    var limit = 0usize
    if builder.instruction_count >= builder.instructions.len {
        pool = "NIR instruction"
        limit = builder.instructions.len
    } else {
        if builder.block_count >= builder.blocks.len {
            pool = "NIR block"
            limit = builder.blocks.len
        } else {
            if builder.operand_count >= builder.operands.len {
                pool = "NIR operand"
                limit = builder.operands.len
            } else {
                if builder.function_count >= builder.functions.len {
                    pool = "NIR function"
                    limit = builder.functions.len
                } else {
                    if builder.function_ref_count >= builder.function_refs.len {
                        pool = "NIR function reference"
                        limit = builder.function_refs.len
                    } else {
                        if builder.string_count >= builder.strings.len {
                            pool = "NIR string"
                            limit = builder.strings.len
                        }
                    }
                }
            }
        }
    }
    try write_all(message, pool)
    try write_all(message, " capacity")
    if limit != 0usize {
        try write_all(message, " (")
        try write_usize(message, limit)
        try write_all(message, ")")
    }
    try write_all(message, " exhausted while lowering `")
    try write_all(message, name)
    try write_all(message, "`: the program so far is ")
    try write_usize(message, builder.function_count)
    try write_all(message, " functions, ")
    try write_usize(message, builder.block_count)
    try write_all(message, " blocks and ")
    try write_usize(message, builder.instruction_count)
    try write_all(message, " instructions; the pools are sized once per program, and a program this large has to be split")
    ret ok
}

fn print_lower_diagnostic(report: *Sink, g: *graph.Graph, checker: *check.Checker, builder: *nir.Builder, lower_error: err) -> err {
    if lower_error == mem.Exhausted { ret exhausted_diagnostic(report) }
    var path = "<unknown>"
    if checker.failure_module < g.count { path = g.modules[checker.failure_module].path }
    var message_storage: [1024]u8 = zero
    var message = capture_sink(message_storage[..])
    if lower_error == nir.Capacity {
        try write_capacity_diagnostic(&message, builder, checker.failure_name)
        ret emit_diagnostic(report, path, module_text(g, checker.failure_module), module_lines(g, checker.failure_module), checker.failure_token, checker.failure_has_token, "E-TYPE-9999", message_storage[..message.count])
    }
    // The lowering tables are fixed: name the limit instead of the bare error.
    if lower_error == check.Capacity || lower_error == check.ArgumentCount {
        try write_all(&message, "the lowering tables are full: ")
        if lower_error == check.ArgumentCount {
            try write_all(&message, "a call has more than 32 arguments")
        } else {
            try write_all(&message, "one block tracks at most 256 defers/breaks, 33 call results, 512 enum decisions and 32 tagged-union fields")
        }
        ret emit_diagnostic(report, path, module_text(g, checker.failure_module), module_lines(g, checker.failure_module), checker.failure_token, checker.failure_has_token, "E-LIMIT-9999", message_storage[..message.count])
    }
    try write_all(&message, "cannot lower `")
    try write_all(&message, checker.failure_name)
    try write_all(&message, "`: ")
    if lower_error == check.Unsupported {
        try write_all(&message, "construct is not implemented in self-hosted lowering")
    } else {
        if lower_error == nir.Unverified {
            // The verifier's refusal (D342): the instruction and operand, for whoever
            // reads the NIR; a compiler bug, never the program's.
            try write_all(&message, "lowering failed: the NIR verifier refused instruction ")
            try write_usize(&message, builder.verify_instruction)
            try write_all(&message, " at operand ")
            try write_usize(&message, builder.verify_operand)
            if builder.verify_instruction < builder.instruction_count {
                let refused = builder.instructions[builder.verify_instruction]
                try write_all(&message, " (opcode ")
                try write_usize(&message, em.opcode_id(refused.opcode))
                try write_all(&message, ", operand value ")
                if builder.verify_operand < refused.operand_count { try write_usize(&message, builder.operands[refused.first_operand + builder.verify_operand]) }
                try write_all(&message, ")")
            }
        }
        if lower_error == nir.InvalidControlFlow {
            try write_all(&message, "lowering failed: invalid NIR control flow")
        } else {
            if lower_error == check.InvalidSwitch {
                try write_all(&message, "lowering failed: invalid switch")
            } else {
                if lower_error == check.MissingReturn {
                    try write_all(&message, "lowering failed: missing return")
                } else {
                    if lower_error == check.InvalidType {
                        try write_all(&message, "lowering failed: invalid type")
                    } else {
                        if lower_error == nir.InvalidValue {
                            try write_all(&message, "lowering failed: invalid NIR value")
                        } else {
                            try write_all(&message, "lowering failed")
                            if lower_error == binary.Capacity { try write_all(&message, ": the artifact's staging buffer is full") }
                            if lower_error == nir.TooLong { try write_all(&message, ": a body over the oracle's cap") }
                            if lower_error == check.Capacity { try write_all(&message, ": the checker's tables are full") }
                            if lower_error == regalloc.Capacity { try write_all(&message, ": the allocator's tables are full") }
                            if lower_error == emit_x64.InvalidByte { try write_all(&message, ": an instruction's encoding was out of range") }
                            if lower_error == emit_x64.Capacity { try write_all(&message, ": the code buffer is full") }
                            if lower_error == regalloc.InvalidIR { try write_all(&message, ": the allocator refused the NIR") }
                            if lower_error == regalloc.NoRegisters { try write_all(&message, ": the allocator ran out of registers") }
                            if lower_error == lower.FunctionNotFound { try write_all(&message, ": a function was not found") }
                            if lower_error == graph.ModuleDropped { try write_all(&message, ": a module's front was dropped") }
                            if lower_error == lower.HelperInlineMissing { try write_all(&message, ": a barrier helper has no inlinable body") }
                            if lower_error == lower.BarrierInlineCycle { try write_all(&message, ": a barrier helper call chain is cyclic or indirect") }
                            if lower_error == codegen_x64.Unsupported { try write_all(&message, ": the selector does not support the instruction") }
                            // Anything else names itself (D872): the error value is the only
                            // evidence of which step refused the body.
                            let lower_name = check.error_name(lower_error)
                            if lower_name.len != 0usize {
                                try write_all(&message, ": ")
                                try write_all(&message, lower_name)
                            }
                            // A mismatch names its two types here as it does at check time (D401).
                            if lower_error == check.TypeMismatch && checker.failure_expected.kind != .Invalid {
                                var expected_storage: [256]u8 = zero
                                var expected_out: tool.Out = zero
                                expected_out.bytes = expected_storage[..]
                                try tool.type_text(&expected_out, checker, g, checker.failure_expected, 0usize)
                                var actual_storage: [256]u8 = zero
                                var actual_out: tool.Out = zero
                                actual_out.bytes = actual_storage[..]
                                try tool.type_text(&actual_out, checker, g, checker.failure_actual, 0usize)
                                try write_all(&message, ": expected `")
                                try write_all(&message, expected_storage[..expected_out.count])
                                try write_all(&message, "`, found `")
                                try write_all(&message, actual_storage[..actual_out.count])
                                try write_all(&message, "`")
                            }
                        }
                    }
                }
            }
        }
    }
    ret emit_diagnostic(report, path, module_text(g, checker.failure_module), module_lines(g, checker.failure_module), checker.failure_token, checker.failure_has_token, "E-TYPE-9999", message_storage[..message.count])
}

fn print_codegen_diagnostic(report: *Sink, g: *graph.Graph, builder: *nir.Builder, function: nir.Function, context: *codegen_x64.FunctionContext, codegen_error: err) -> err {
    var module_index = function.module_index
    var path = "<unknown>"
    var message_storage: [1024]u8 = zero
    var message = capture_sink(message_storage[..])
    try write_all(&message, "cannot select machine code for `")
    // (D1528, H19) A failing instruction copied from another function is that
    // function's source: the span is its module's, and the message names the
    // function it was inlined into and every body it came through.
    var origin = 0usize
    if context.failure_instruction < builder.instruction_count { origin = usize(builder.instructions[context.failure_instruction].inline_origin) }
    if origin != 0usize && origin <= builder.inlined.len {
        // The chain from the body inlined here inward (D565): its last node is the
        // function whose source holds the instruction.
        var chain: [8]usize = zero
        var depth = 0usize
        var cursor = origin
        while cursor != 0usize && cursor <= builder.inlined.len && depth < chain.len {
            chain[depth] = cursor - 1usize
            depth += 1usize
            cursor = builder.inlined[cursor - 1usize].caller_function
        }
        let innermost = builder.inlined[chain[depth - 1usize]]
        module_index = innermost.callee_module
        if module_index < g.count { try write_all(&message, g.modules[module_index].name) }
        try write_all(&message, ".")
        try write_all(&message, innermost.name)
        try write_all(&message, "` inlined into `")
        if function.module_index < g.count { try write_all(&message, g.modules[function.module_index].name) }
        try write_all(&message, ".")
        try write_all(&message, function.name)
        try write_all(&message, "`")
        // The bodies it came through, from the innermost intermediate outward.
        var hop = depth - 1usize
        while hop > 0usize {
            hop = hop - 1usize
            let through = builder.inlined[chain[hop]]
            if hop == depth - 2usize { try write_all(&message, " through `") } else { try write_all(&message, "`, `") }
            if through.callee_module < g.count { try write_all(&message, g.modules[through.callee_module].name) }
            try write_all(&message, ".")
            try write_all(&message, through.name)
        }
        if depth > 1usize { try write_all(&message, "`") }
    } else {
        try write_all(&message, function.name)
        try write_all(&message, "`")
    }
    if module_index < g.count { path = g.modules[module_index].path }
    // Which table filled, when one did: the selector's own errors are capacities.
    if codegen_error == codegen_x64.Unsupported {
        try write_all(&message, " (an instruction this target does not select, or a fixup, relocation or line table is full")
        if context.failure_instruction < builder.instruction_count {
            try write_all(&message, "; opcode ")
            try write_all(&message, nir.opcode_name(builder.instructions[context.failure_instruction].opcode))
        }
        try write_all(&message, ")")
    }
    if codegen_error == emit_x64.Capacity { try write_all(&message, " (the machine code buffer is full)") }
    if codegen_error == codegen_x64.FaultSelect { try write_all(&message, " (made to fail by --fault-select-inlined)") }
    if codegen_error == regalloc.Capacity { try write_all(&message, " (the register allocator's tables are full)") }
    ret emit_diagnostic(report, path, module_text(g, module_index), module_lines(g, module_index), context.failure_token, true, "E-CODEGEN-9999", message_storage[..message.count])
}

fn write_qualified_error(file: *Sink, module_name: str, error_name: str) -> err {
    try write_all(file, module_name)
    try write_all(file, ".")
    ret write_all(file, error_name)
}

fn print_error_table_diagnostic(report: *Sink, g: *graph.Graph, conflict: *error_table.Conflict, validation_error: err) -> err {
    var no_lines: [1]usize = zero
    var message_storage: [1024]u8 = zero
    var message = capture_sink(message_storage[..])
    var code = "E-LINK-9999"
    if validation_error == error_table.HashZero {
        code = "E-ERROR-9999"
        try write_all(&message, "error `")
        try write_qualified_error(&message, conflict.first_module, conflict.first_name)
        try write_all(&message, "` hashes to reserved value 0; rename it")
    } else {
        try write_all(&message, "error hash collision: `")
        try write_qualified_error(&message, conflict.first_module, conflict.first_name)
        try write_all(&message, "` and `")
        try write_qualified_error(&message, conflict.second_module, conflict.second_name)
        try write_all(&message, "` have the same 32-bit FNV-1a value")
    }
    var origin: lex.Token = zero
    var path = "<unknown>"
    if g.count > 0usize { path = g.modules[0usize].path }
    ret emit_diagnostic(report, path, "", no_lines[0usize..0usize], origin, false, code, message_storage[..message.count])
}

// The instance a template-body failure belongs to, and its request site as the
// diagnostic's related location (D466): "in the instance `module.name[T]`, requested here".
// A related span in a named module (D466, D543): under the operand's identity when
// it is the operand, under the module's own otherwise.
fn write_related_span(report: *Sink, path: str, text: str, lines: []usize, token: lex.Token) -> err {
    let at = lex.span_of(text, lines, token)
    let is_operand = same_path(path, report.operand_source)
    if report.operand_path.len != 0usize && is_operand { ret write_span(report, report.operand_path, at, true) }
    ret write_module_span(report, path, at, is_operand)
}

// The note of an instance's request (D466): `in the instance module.name[args]`,
// requested here`, kept in the checker's arena.
fn instance_request_note(g: *graph.Graph, checker: *check.Checker, instance: usize, note_out: *str) -> err {
    let generic = checker.function_generics[instance]
    var note_storage: [512]u8 = zero
    var note: tool.Out = zero
    note.bytes = note_storage[..]
    try tool.text(&note, "in the instance `")
    try tool.text(&note, g.modules[checker.functions[instance].module_index].name)
    try tool.byte(&note, 46u8)
    try tool.text(&note, checker.functions[instance].name)
    try tool.byte(&note, 91u8)
    var argument_at = 0usize
    while argument_at < generic.comptime_count {
        if argument_at != 0usize { try tool.text(&note, ", ") }
        let argument = checker.generic_arguments[generic.first_argument + argument_at]
        if argument.kind == .Type {
            try tool.type_text(&note, checker, g, argument.ty, 0usize)
        } else {
            if argument.kind == .Integer { try tool.decimal(&note, argument.value) } else { try tool.text(&note, argument.text) }
        }
        argument_at += 1usize
    }
    try tool.text(&note, "]`, requested here")
    let (kept, kept_error) = mem.alloc[u8](checker.arena, note.count)
    if kept_error != ok { ret kept_error }
    os.copy_bytes(kept, note_storage[..note.count])
    *note_out = kept
    ret ok
}

fn relate_instance_site(report: *Sink, g: *graph.Graph, checker: *check.Checker) -> err {
    report.chain_count = 0usize
    var found = checker.function_count
    var at = checker.function_count
    while at > check.own_rows(checker) && found == checker.function_count {
        at = at - 1usize
        let generic = checker.function_generics[at]
        if generic.instance && generic.checked && generic.has_site && checker.functions[at].module_index == checker.failure_module && same(checker.functions[at].name, checker.failure_name) { found = at }
    }
    if found == checker.function_count { ret ok }
    let generic = checker.function_generics[found]
    if generic.site_module >= g.count { ret ok }
    var kept = ""
    try instance_request_note(g, checker, found, &kept)
    report.related_note = kept
    // The chain (D543, H09): the instance whose body asked, and so on up, three at most.
    var above = usize(generic.site_function)
    while above < checker.function_count && report.chain_count < 3usize {
        let link = checker.function_generics[above]
        if !link.instance || !link.has_site || link.site_module >= g.count { break }
        var link_note = ""
        try instance_request_note(g, checker, above, &link_note)
        var link_site: lex.Token = zero
        link_site.start = u32(link.site_offset)
        link_site.end = u32(link.site_offset)
        report.chain_notes[report.chain_count] = link_note
        report.chain_tokens[report.chain_count] = link_site
        report.chain_paths[report.chain_count] = g.modules[link.site_module].path
        report.chain_texts[report.chain_count] = g.modules[link.site_module].text
        report.chain_lines[report.chain_count] = g.modules[link.site_module].lines
        report.chain_count += 1usize
        above = usize(link.site_function)
    }
    var site: lex.Token = zero
    site.start = u32(generic.site_offset)
    site.end = u32(generic.site_offset)
    report.related_token = site
    report.has_related = true
    report.related_foreign = true
    report.related_path = g.modules[generic.site_module].path
    report.related_text = g.modules[generic.site_module].text
    report.related_lines = g.modules[generic.site_module].lines
    ret ok
}

// The cascade's storage (D950), before the checker's mark: the poison list outlives
// every rerun of the declarations.
fn begin_cascade(a: *mem.Arena, resolver: *resolve.Resolver, report: *Sink) -> err {
    let (kept, kept_error) = mem.alloc[resolve.KeptFailure](a, CASCADE_LIMIT)
    if kept_error != ok { ret kept_error }
    resolver.kept = kept
    resolver.kept_count = 0usize
    resolver.keep_going = true
    let (modules, modules_error) = mem.alloc[usize](a, CASCADE_LIMIT)
    if modules_error != ok { ret modules_error }
    let (names, names_error) = mem.alloc[str](a, CASCADE_LIMIT)
    if names_error != ok { ret names_error }
    let (interface, interface_error) = mem.alloc[bool](a, CASCADE_LIMIT)
    if interface_error != ok { ret interface_error }
    let (records, records_error) = mem.alloc[usize](a, CASCADE_LIMIT)
    if records_error != ok { ret records_error }
    report.cascade.modules = modules
    report.cascade.names = names
    report.cascade.interface = interface
    report.cascade.records = records
    report.cascade.count = 0usize
    report.cascade.on = true
    ret ok
}

fn add_poison(report: *Sink, module_index: usize, name: str, interface: bool, record: usize) {
    let at = report.cascade.count
    if name.len == 0usize || at >= report.cascade.modules.len { ret }
    report.cascade.modules[at] = module_index
    report.cascade.names[at] = name
    report.cascade.interface[at] = interface
    report.cascade.records[at] = record
    report.cascade.count = at + 1usize
}

// The poison list to the checker, which leaves out what it names.
fn install_poison(checker: *check.Checker, report: *Sink) {
    checker.poison_modules = report.cascade.modules
    checker.poison_names = report.cascade.names
    checker.poison_interface = report.cascade.interface
    checker.poison_count = report.cascade.count
}

// Whether a failure is a cascade (D950): its token names a declaration whose own
// interface failed -- as `name` in the same module, or as `q.name` through an import
// -- and then the record of that declaration's error.
fn cascade_parent(g: *graph.Graph, report: *Sink, module_index: usize, token: lex.Token) -> (usize, bool) {
    if !report.cascade.on || module_index >= g.count { ret (0usize, false) }
    let text = g.modules[module_index].text
    if usize(token.end) > text.len || usize(token.end) <= usize(token.start) { ret (0usize, false) }
    let name = lex.token_text(text, token)
    var owner = module_index
    if usize(token.start) >= 2usize && text[usize(token.start) - 1usize] == 46u8 {
        var qualifier_start = usize(token.start) - 1usize
        while qualifier_start > 0usize && (lex.is_alnum(text[qualifier_start - 1usize]) || text[qualifier_start - 1usize] == 95u8) { qualifier_start = qualifier_start - 1usize }
        let qualifier = text[qualifier_start..usize(token.start) - 1usize]
        let import_end = g.modules[module_index].first_import + g.modules[module_index].import_count
        var import_at = g.modules[module_index].first_import
        while import_at < import_end {
            if same(g.imports[import_at].qualifier, qualifier) { owner = g.imports[import_at].target }
            import_at += 1usize
        }
    }
    var at = 0usize
    while at < report.cascade.count {
        if report.cascade.interface[at] && report.cascade.modules[at] == owner && same(report.cascade.names[at], name) { ret (report.cascade.records[at], true) }
        at += 1usize
    }
    ret (0usize, false)
}

// The resolver's kept failures, each as its diagnostic, and each declaration they
// failed in on the poison list (D950).
fn print_kept_resolve_failures(report: *Sink, g: *graph.Graph, resolver: *resolve.Resolver) -> err {
    var at = 0usize
    while at < resolver.kept_count {
        let failure = resolve.select_kept(resolver, at)
        // A name that failed because its declaration's syntax did (D954): a note under
        // that failure, and the declaration it is in accounted to the same one.
        let (parent, cascaded) = cascade_parent(g, report, resolver.kept[at].module_index, resolver.kept[at].token)
        var record = report.count
        if cascaded { record = parent }
        report.as_note = cascaded
        report.note_parent = parent
        let printed = print_resolve_diagnostic(report, g, resolver, failure)
        report.as_note = false
        if printed != ok { ret printed }
        add_poison(report, resolver.kept[at].module_index, resolver.kept[at].declaration, resolver.kept[at].interface, record)
        at += 1usize
    }
    ret ok
}

// Every syntax failure recovery went past (D954), module by module in the order they
// were loaded, each at its own token; then each top-level declaration holding one on
// the poison list, accounted to its first failure's record -- its interface when the
// failure is outside its body, else its body alone.
fn print_recovered_syntax(report: *Sink, g: *graph.Graph) -> err {
    var module_index = 0usize
    while module_index < g.count {
        if g.modules[module_index].has_tree && g.modules[module_index].tree.failure_count != 0usize {
            try print_module_syntax(report, g, module_index)
        }
        module_index += 1usize
    }
    ret ok
}

fn print_module_syntax(report: *Sink, g: *graph.Graph, module_index: usize) -> err {
    // The kept tree, as every pass takes it: one copy in a local, read from there.
    var tree: parse.Tree = zero
    try graph.parse_module(g, module_index, &tree)
    let path = g.modules[module_index].path
    let text = g.modules[module_index].text
    let tokens = g.modules[module_index].tokens
    let first_record = report.count
    // Each failure's declaration, by its top-level node: the first failure in a
    // declaration is its error, and a later one in the same declaration -- recovery
    // resynchronizing -- a note under it.
    var declaration_of: [64]usize = zero
    var record_of: [64]usize = zero
    var group_of: [64]usize = zero
    var failure = 0usize
    while failure < tree.failure_count && failure < 64usize {
        let at = tree.failures[failure]
        var owner = 0usize
        var node_at = 1usize
        while node_at < tree.count {
            let candidate = tree.nodes[node_at]
            if candidate.top_level && usize(candidate.token_end) > usize(candidate.token_start) && usize(candidate.token_end) <= tokens.len {
                if usize(at.start) >= usize(tokens[usize(candidate.token_start)].start) && usize(at.start) < usize(tokens[usize(candidate.token_end) - 1usize].end) { owner = node_at }
            }
            node_at += 1usize
        }
        declaration_of[failure] = owner
        var earlier = failure
        var scan = 0usize
        while scan < failure {
            if owner != 0usize && declaration_of[scan] == owner && earlier == failure { earlier = scan }
            scan += 1usize
        }
        // Outside every declaration or in a top-level error node, right after another failure with no whole
        // declaration between them: the tokens recovery skipped to resynchronize, a
        // note under that failure's own error.
        var debris = owner == 0usize
        if owner != 0usize && tree.nodes[owner].kind == .ErrorNode { debris = true }
        if debris && earlier == failure && failure > 0usize {
            let previous = tree.failures[failure - 1usize]
            var between = false
            var node_scan = 1usize
            while node_scan < tree.count {
                let candidate = tree.nodes[node_scan]
                if candidate.top_level && candidate.kind != .ErrorNode && usize(candidate.token_end) > usize(candidate.token_start) && usize(candidate.token_end) <= tokens.len {
                    if usize(tokens[usize(candidate.token_start)].start) > usize(previous.start) && usize(tokens[usize(candidate.token_end) - 1usize].end) <= usize(at.start) { between = true }
                }
                node_scan += 1usize
            }
            if !between { earlier = failure - 1usize }
        }
        record_of[failure] = report.count
        if earlier != failure {
            // The root of the earlier failure's group: its own record when it is an
            // error, its parent when it is a note.
            report.as_note = true
            report.note_parent = record_of[earlier]
            if group_of[earlier] != earlier { report.note_parent = record_of[group_of[earlier]] }
        }
        group_of[failure] = failure
        if earlier != failure { group_of[failure] = group_of[earlier] }
        if tree.failure_barriers[failure] {
            try print_barrier_failure(report, path, text, at, tree.failure_keywords[failure])
        } else {
            // The reserved name and the nesting bound are the first failure's flags.
            let first = failure == 0usize
            var wanted = ""
            if first { wanted = tree.failure_expected }
            try print_parse_failure(report, path, text, at, first && tree.failure_reserved_name, first && tree.failure_too_deep, wanted)
        }
        report.as_note = false
        failure += 1usize
    }
    var node_index = 1usize
    while node_index < tree.count {
        let node = tree.nodes[node_index]
        if node.top_level && usize(node.token_end) > usize(node.token_start) && usize(node.token_end) <= tokens.len {
            let (broken, in_body) = parse.declaration_broken(&tree, node)
            if broken {
                let start = usize(tokens[usize(node.token_start)].start)
                let end = usize(tokens[usize(node.token_end) - 1usize].end)
                var record = first_record
                var scan = 0usize
                while scan < tree.failure_count && scan < 64usize {
                    if usize(tree.failures[scan].start) >= start && usize(tree.failures[scan].start) < end {
                        record = record_of[scan]
                        scan = tree.failure_count
                    } else {
                        scan += 1usize
                    }
                }
                var name_at = usize(node.token_start) + 1usize
                if node.kind == .ExternDecl { name_at += 1usize }
                // An error node names a declaration only when it starts as one; the
                // debris recovery skipped (`ret y`) names nothing.
                var named = true
                if node.kind == .ErrorNode {
                    let lead = tokens[usize(node.token_start)].kind
                    named = lead == .KwFn || lead == .KwType || lead == .KwConst || lead == .KwVar
                }
                if named && name_at < usize(node.token_end) && tokens[name_at].kind == .Identifier {
                    add_poison(report, module_index, lex.token_text(text, tokens[name_at]), !in_body, record)
                }
            }
        }
        node_index += 1usize
    }
    ret ok
}

// The checker's failure printed as its error, or as a note under the error it is a
// cascade of (D950).
fn print_check_failure_classified(report: *Sink, loaded: *graph.Graph, checker: *check.Checker, check_error: err) -> (usize, err) {
    let (parent, cascaded) = cascade_parent(loaded, report, checker.failure_module, checker.failure_token)
    let record = report.count
    report.as_note = cascaded
    report.note_parent = parent
    let printed = print_queued_check_diagnostics(report, loaded, checker, check_error)
    report.as_note = false
    if cascaded { ret (parent, printed) }
    ret (record, printed)
}

// The declarations, going on past each failing one (D950, H09): the failure printed --
// as its error, or as a note under the error it is a cascade of -- the declaration left
// out, and the declarations again from a fresh checker. Each pass is whole, and there
// are at most as many as failing declarations; a failure no declaration accounts for
// is returned, as before.
fn check_file_declarations(a: *mem.Arena, report: *Sink, checker: *check.Checker, resolver: *resolve.Resolver, loaded: *graph.Graph) -> err {
    let checker_mark = mem.mark(a)
    try init_cli_checker(a, checker, loaded, report)
    checker.arena = a
    install_poison(checker, report)
    var check_error = check.run_declarations(checker, resolver, loaded)
    let cascade_limit = CASCADE_LIMIT
    while check_error != ok && report.cascade.on && checker.failure_has_token && checker.has_declaration && checker.diagnostic_count <= 1usize && report.cascade.count < cascade_limit {
        let (already_at, already) = check.poisoned(checker, checker.declaration_module, checker.declaration, true)
        if already { ret check_error }
        let failed_module = checker.declaration_module
        let failed_name = checker.declaration
        let (record, printed) = print_check_failure_classified(report, loaded, checker, check_error)
        if printed != ok { ret printed }
        add_poison(report, failed_module, failed_name, true, record)
        mem.reset(a, checker_mark)
        let fresh_checker: check.Checker = zero
        *checker = fresh_checker
        try init_cli_checker(a, checker, loaded, report)
        checker.arena = a
        install_poison(checker, report)
        check_error = check.run_declarations(checker, resolver, loaded)
    }
    ret check_error
}

// The bodies checked one function at a time (D553, H09): where `check.run` stopped
// at the program's first failing function, `check-file --json` prints that
// function's diagnostic, clears it and goes on to the next, so a harness reads every
// function's first error from one run; the instances the bodies made follow, each
// the same way. The plain output stops at the first, as neper-0's does, which the
// parity fixtures hold. A failure with no token -- a limit, the deadline, an
// internal one -- is answered as the error for the caller to print, as before.
fn check_file_bodies(report: *Sink, checker: *check.Checker, resolver: *resolve.Resolver, loaded: *graph.Graph) -> err {
    var failures = report.cascade.count
    let body_failure = check_bodies_each(report, checker, resolver, loaded, &failures)
    if body_failure != ok { try print_check_diagnostic(report, loaded, checker, body_failure) }
    if body_failure != ok || failures != 0usize {
        try finish_report(report)
        os.exit(1i32)
    }
    let (reachable, reachable_error) = mem.alloc[bool](checker.arena, checker.function_count)
    if reachable_error != ok { ret reachable_error }
    let profile_error = check.device_reachable_functions(checker, loaded, reachable)
    if profile_error != ok {
        try print_check_diagnostic(report, loaded, checker, profile_error)
        try finish_report(report)
        os.exit(1i32)
    }
    ret ok
}

// The failure's diagnostics, then the failure put down (D553): the queued ones when
// the declarations left several -- neper-0 prints them all -- else the one recorded.
fn print_queued_check_diagnostics(report: *Sink, loaded: *graph.Graph, checker: *check.Checker, check_error: err) -> err {
    if checker.diagnostic_count == 0usize {
        try print_check_diagnostic(report, loaded, checker, check_error)
    } else {
        var diagnostic_at = 0usize
        while diagnostic_at < checker.diagnostic_count {
            select_check_diagnostic(checker, checker.diagnostics[diagnostic_at])
            try print_check_diagnostic(report, loaded, checker, check_error)
            diagnostic_at += 1usize
        }
    }
    check.clear_failure(checker)
    ret ok
}

fn check_bodies_each(report: *Sink, checker: *check.Checker, resolver: *resolve.Resolver, loaded: *graph.Graph, failures: *usize) -> err {
    var order_at = 0usize
    while order_at < loaded.order_count {
        let module_index = loaded.order[order_at]
        order_at += 1usize
        if !loaded.modules[module_index].has_tree { continue }
        var tree: parse.Tree = zero
        try check.begin_module_bodies(checker, resolver, loaded, module_index, &tree)
        var node_index = 1usize
        while node_index < tree.count {
            let node = tree.nodes[node_index]
            // A function a failure already accounts for is not checked again (D950):
            // its interface failed, or its body did while its names were resolved.
            var accounted = false
            if node.top_level && node.kind == .FnDecl && report.cascade.on {
                let (function_name, function_name_error) = check.declaration_name(checker, loaded.modules[module_index].text, node)
                if function_name_error == ok {
                    let (poison_at, found) = check.poisoned(checker, module_index, function_name, false)
                    accounted = found
                }
            }
            if node.top_level && node.kind == .FnDecl && !accounted {
                let body_error = check.check_function(checker, resolver, loaded, &tree, module_index, node, node_index)
                if body_error != ok {
                    if !checker.failure_has_token { ret body_error }
                    let (body_record, body_printed) = print_check_failure_classified(report, loaded, checker, body_error)
                    if body_printed != ok { ret body_printed }
                    *failures += 1usize
                    // The plain output keeps to the first (D553): neper-0's parity.
                    if !report.json { ret ok }
                }
            }
            node_index += 1usize
        }
    }
    var instance_index = check.own_rows(checker)
    while instance_index < checker.function_count {
        if checker.function_generics[instance_index].instance && !checker.function_generics[instance_index].checked && !checker.functions[instance_index].generic {
            checker.function_generics[instance_index].checked = true
            let instance_error = check.check_instance(checker, resolver, loaded, instance_index)
            if instance_error != ok {
                if !checker.failure_has_token { ret instance_error }
                try print_queued_check_diagnostics(report, loaded, checker, instance_error)
                *failures += 1usize
                if !report.json { ret ok }
            }
        }
        instance_index += 1usize
    }
    ret ok
}

fn select_check_diagnostic(checker: *check.Checker, diagnostic: check.Diagnostic) {
    checker.failure_module = diagnostic.module_index
    checker.failure_kind = diagnostic.kind
    checker.failure_token = diagnostic.token
    checker.failure_has_token = true
    checker.failure_detail = diagnostic.detail
    checker.failure_detail2 = diagnostic.detail2
    checker.failure_related = diagnostic.related
    checker.failure_has_related = diagnostic.has_related
    checker.failure_related_note = diagnostic.related_note
}

// The per-module front end (D304), each sweep in dependency order. Helpers rather than
// loops in `main`, which is at the bootstrap's local limit.
// Every module's declarations collected in dependency order, then every module's
// names validated against them on worker threads (D328): validation reads the
// symbols and writes only its own locals and failure. A collection failure at some
// module is reported as the one-module-at-a-time sweep reported it -- after the
// modules before it validated -- so the diagnostic is the same one.
fn resolve_per_module(a: *mem.Arena, resolver: *resolve.Resolver, loaded: *graph.Graph) -> err {
    try resolve.begin(resolver, loaded)
    var collected = 0usize
    var collect_error = ok
    while collected < loaded.order_count {
        // An unparsed module (D322) declares nothing the program refers to.
        if loaded.modules[loaded.order[collected]].has_tree {
            collect_error = resolve.collect_module(resolver, loaded, loaded.order[collected])
            if collect_error != ok { break }
        } else {
            // (D1511) A stable import declared from its Interface.
            if declared_from_interface(loaded, loaded.order[collected]) {
                collect_error = em.declare_interface_symbols(resolver, loaded, loaded.order[collected], loaded.interfaces[loaded.order[collected]])
                if collect_error != ok { break }
            }
        }
        collected += 1usize
    }
    if collect_error != ok {
        var order_at = 0usize
        while order_at < collected {
            if loaded.modules[loaded.order[order_at]].has_tree { try resolve.validate_module(resolver, loaded, loaded.order[order_at]) }
            order_at += 1usize
        }
        ret collect_error
    }
    resolve.fill_index(resolver)
    // The modules to the workers, largest first to the least loaded, each worker's
    // in dependency order.
    let (workers, workers_error) = mem.alloc[ResolveWorker](a, LOWER_WORKERS)
    if workers_error != ok { ret workers_error }
    let (list, list_error) = mem.alloc[usize](a, loaded.order_count + 1usize)
    if list_error != ok { ret list_error }
    let (owner, owner_error) = mem.alloc[usize](a, loaded.count + 1usize)
    if owner_error != ok { ret owner_error }
    var pending = 0usize
    var order_at = 0usize
    while order_at < loaded.order_count {
        owner[loaded.order[order_at]] = LOWER_WORKERS
        if loaded.modules[loaded.order[order_at]].has_tree {
            list[pending] = loaded.order[order_at]
            pending += 1usize
        }
        order_at += 1usize
    }
    var worker_count = pending
    let most_workers = graph.worker_cap(loaded, LOWER_WORKERS)
    if worker_count > most_workers { worker_count = most_workers }
    var sort_at = 0usize
    while sort_at < pending {
        var best = sort_at
        var scan = sort_at + 1usize
        while scan < pending {
            if loaded.modules[list[scan]].text.len > loaded.modules[list[best]].text.len { best = scan }
            scan += 1usize
        }
        let swap = list[sort_at]
        list[sort_at] = list[best]
        list[best] = swap
        sort_at += 1usize
    }
    var loads: [LOWER_WORKERS]usize = zero
    sort_at = 0usize
    while sort_at < pending {
        var lightest = 0usize
        var worker_at = 1usize
        while worker_at < worker_count {
            if loads[worker_at] < loads[lightest] { lightest = worker_at }
            worker_at += 1usize
        }
        loads[lightest] += loaded.modules[list[sort_at]].text.len + 4096usize
        owner[list[sort_at]] = lightest
        sort_at += 1usize
    }
    let (runs, runs_error) = mem.alloc[usize](a, loaded.order_count + 1usize)
    if runs_error != ok { ret runs_error }
    var filled = 0usize
    var worker_at = 0usize
    while worker_at < worker_count {
        var blank: ResolveWorker = zero
        workers[worker_at] = blank
        let first = filled
        order_at = 0usize
        while order_at < loaded.order_count {
            if owner[loaded.order[order_at]] == worker_at {
                runs[filled] = loaded.order[order_at]
                filled += 1usize
            }
            order_at += 1usize
        }
        workers[worker_at].modules = runs[first..filled]
        workers[worker_at].count = filled - first
        workers[worker_at].loaded = loaded
        let (locals, locals_error) = mem.alloc[resolve.Local](a, resolver.locals.len)
        if locals_error != ok { ret locals_error }
        resolve.fork(&workers[worker_at].resolver, resolver, locals)
        worker_at += 1usize
    }
    var threads: [LOWER_WORKERS]os.Thread = zero
    var started: [LOWER_WORKERS]bool = zero
    let stack_bytes = graph.thread_stack(a, 16777216usize)
    worker_at = 1usize
    while worker_at < worker_count {
        started[worker_at] = false
        let (thread, spawn_error) = os.thread_create[ResolveWorker](resolve_worker_entry, &workers[worker_at], stack_bytes)
        if spawn_error == ok {
            threads[worker_at] = thread
            started[worker_at] = true
        }
        worker_at += 1usize
    }
    if worker_count != 0usize { resolve_worker_entry(&workers[0usize]) }
    // Every started worker is joined before returning; the first error is returned after.
    var join_error = ok
    worker_at = 1usize
    while worker_at < worker_count {
        if started[worker_at] {
            let joined = os.thread_join(threads[worker_at])
            if joined != ok && join_error == ok { join_error = joined }
        } else {
            resolve_worker_entry(&workers[worker_at])
        }
        worker_at += 1usize
    }
    if join_error != ok { ret join_error }
    // The failure at the module earliest in dependency order is the build's.
    var lowest_order = loaded.order_count
    var lowest_worker = 0usize
    worker_at = 0usize
    while worker_at < worker_count {
        if workers[worker_at].stopped {
            let failed = workers[worker_at].modules[workers[worker_at].stopped_at]
            var position = 0usize
            while position < loaded.order_count && loaded.order[position] != failed { position += 1usize }
            if position < lowest_order {
                lowest_order = position
                lowest_worker = worker_at
            }
        }
        worker_at += 1usize
    }
    if lowest_order < loaded.order_count {
        let failing = &workers[lowest_worker].resolver
        resolver.failure_module = failing.failure_module
        resolver.failure_token = failing.failure_token
        resolver.failure_has_token = failing.failure_has_token
        resolver.failure_context_token = failing.failure_context_token
        resolver.failure_has_context = failing.failure_has_context
        resolver.failure_name = failing.failure_name
        resolver.failure_owner = failing.failure_owner
        ret workers[lowest_worker].failure
    }
    ret ok
}

type ResolveWorker = struct {
    resolver: resolve.Resolver,
    modules: []usize,
    count: usize,
    loaded: *graph.Graph,
    stopped: bool,
    stopped_at: usize,
    failure: err,
}

fn resolve_worker_entry(w: *ResolveWorker) {
    var at = 0usize
    while at < w.count {
        let validate_error = resolve.validate_module(&w.resolver, w.loaded, w.modules[at])
        if validate_error != ok {
            w.stopped = true
            w.stopped_at = at
            w.failure = validate_error
            ret
        }
        at += 1usize
    }
}

fn declarations_per_module(checker: *check.Checker, resolver: *resolve.Resolver, loaded: *graph.Graph) -> err {
    try check.begin_declarations(checker, resolver, loaded)
    var order_at = 0usize
    while order_at < loaded.order_count {
        if loaded.modules[loaded.order[order_at]].has_tree {
            try check.declarations_module(checker, resolver, loaded, loaded.order[order_at])
        } else {
            if declared_from_interface(loaded, loaded.order[order_at]) { try em.declare_interface_records(checker, loaded, loaded.order[order_at], loaded.interfaces[loaded.order[order_at]]) }
        }
        order_at += 1usize
    }
    ret check.finish_declarations(checker)
}

// (D1511) Whether a module declares from its artifact's Interface.
fn declared_from_interface(loaded: *graph.Graph, module_index: usize) -> bool {
    ret module_index < loaded.from_interface.len && loaded.from_interface[module_index] && module_index < loaded.interfaces.len
}

// (D1514) How many modules declared from their Interface.
fn decoded_count(loaded: *graph.Graph) -> usize {
    var count = 0usize
    var at = 0usize
    while at < loaded.count {
        if declared_from_interface(loaded, at) { count += 1usize }
        at += 1usize
    }
    ret count
}

// The body sweep, and the first inlining oracle inside it (D313): a module's bodies
// are checked and its short functions lowered into the oracle on the one parse, in
// graph order, which is the order both oracles walk. An oracle error is a lowering
// diagnostic, printed here where the builder that has its site still is.
fn bodies_per_module(checker: *check.Checker, resolver: *resolve.Resolver, loaded: *graph.Graph, report: *Sink, oracle: *nir.Builder, signatures: *nir.Signatures, bindings: []lower.Binding, entries: []nir.InlineEntry, entry_count: *usize, with_oracle: bool, skip: []bool) -> err {
    var defers: lower.DeferState = zero
    var cursor = 0usize
    if with_oracle { try lower.begin_inline_oracle(checker, oracle, entry_count) }
    var order_at = 0usize
    while order_at < loaded.order_count {
        // A kept module's bodies are not checked (D319): its code is its artifact's, and
        // an instance of one of its generics is checked from its tree when it is made.
        if (loaded.order[order_at] < skip.len && skip[loaded.order[order_at]]) || !loaded.modules[loaded.order[order_at]].has_tree {
            order_at += 1usize
            continue
        }
        try check.bodies_module(checker, resolver, loaded, loaded.order[order_at])
        report.build.bodies_checked += 1usize
        if with_oracle {
            let oracle_error = lower.oracle_module(checker, loaded, oracle, signatures, bindings, entries, entry_count, loaded.order[order_at], &cursor, &defers)
            if oracle_error != ok {
                try print_lower_diagnostic(report, loaded, checker, oracle, oracle_error)
                try finish_report(report)
                os.exit(1i32)
                ret ok
            }
        }
        order_at += 1usize
    }
    ret check.finish_bodies(checker, resolver, loaded)
}

// The first oracle's builder (D212): no copies in its bodies, its checks kept as
// every release lowering's are (D355), and its own record of what it inlined,
// which is nothing.
fn init_first_oracle(a: *mem.Arena, oracle: *nir.Builder, signatures: *nir.Signatures, checker: *check.Checker, loaded: *graph.Graph) -> err {
    // Built before the bodies are checked (D313), so the signature types are sized by
    // the checker's pools rather than by what the bodies will have added to them.
    try init_oracle_nir(a, oracle, signatures, checker.parameters.len + checker.return_types.len + 1usize, loaded.total_bytes)
    // The oracle lowers what the release build inlines (D355): the checks stay in
    // its bodies, since they are the bodies.
    oracle.nocheck = false
    oracle.release = true
    let (inlined, inlined_error) = mem.alloc[nir.InlinedRef](a, sized(8192usize, loaded.total_bytes, 64usize))
    if inlined_error != ok { ret inlined_error }
    oracle.inlined = inlined
    ret ok
}


// What the code emission leaves for the link (D314): the machine code, where each kept
// function starts in it, and the relocations and line rows over it.
type Code = struct {
    machine: emit_x64.Buffer,
    function_offsets: []usize,
    relocations: []codegen_x64.Relocation,
    relocation_count: usize,
    lines: []codegen_x64.LineEntry,
    line_count: usize,
}

// The fold (D130, D157): two functions that compile to the same bytes share one copy,
// keyed by the content hash the `.em` carries and folded in the same order, so an
// executable linked from artifacts and one compiled from source come out identical.
type Fold = struct {
    wanted: bool,
    hashes: []usize,
    offsets: []usize,
    count: usize,
    scratch: binary.Buffer,
}

fn init_fold(a: *mem.Arena, fold: *Fold, function_count: usize) -> err {
    fold.wanted = true
    let (hashes, hashes_error) = mem.alloc[usize](a, function_count + 1usize)
    if hashes_error != ok { ret hashes_error }
    fold.hashes = hashes
    let (offsets, offsets_error) = mem.alloc[usize](a, function_count + 1usize)
    if offsets_error != ok { ret offsets_error }
    fold.offsets = offsets
    let (scratch, scratch_error) = mem.alloc[u8](a, 2097152usize)
    if scratch_error != ok { ret scratch_error }
    try binary.init(&fold.scratch, scratch)
    ret ok
}

// Whether the function at `start..end` of `output` duplicates one already folded, and
// where that one is. A function too large for the scratch is simply not folded: the
// hash cannot be formed, so it is left unique, which is always safe.
fn fold_function(loaded: *graph.Graph, builder: *nir.Builder, output: *emit_x64.Buffer, start: usize, end: usize, relocations: []codegen_x64.Relocation, relocation_count: usize, record_as: usize, fold: *Fold) -> (usize, bool) {
    fold.scratch.count = 0usize
    let hash_input_error = em.write_code_hash_input(loaded, builder, output, start, end, relocations, relocation_count, &fold.scratch)
    if hash_input_error != ok { ret (0usize, false) }
    let (content, content_error) = artifact_hash.xxhash64(fold.scratch.bytes[0usize..fold.scratch.count])
    if content_error != ok { ret (0usize, false) }
    var fold_at = 0usize
    while fold_at < fold.count {
        if fold.hashes[fold_at] == content { ret (fold.offsets[fold_at], true) }
        fold_at += 1usize
    }
    if fold.count < fold.hashes.len {
        fold.hashes[fold.count] = content
        fold.offsets[fold.count] = record_as
        fold.count += 1usize
    }
    ret (0usize, false)
}

// Section 13's per-function pass for the functions from `first` on: live ranges and
// registers, then the machine code into the context's output, with the fold when an
// executable is being made. A selection failure is printed and ends the build here.
fn codegen_functions(a: *mem.Arena, report: *Sink, loaded: *graph.Graph, builder: *nir.Builder, context: *codegen_x64.FunctionContext, first: usize, function_offsets: []usize, emit: bool, fold: *Fold, reuse: *Reuse) -> err {
    // The lowered functions end here; a trap's data and stubs come after, made as the
    // functions before them are selected.
    let lowered_end = builder.function_count
    var function_at = first
    while function_at < builder.function_count {
        if report.timing { report.regalloc_ns = report.regalloc_ns -% nptest_now() }
        var pool = codegen_x64.register_pool_count()
        if context.abi == .Aapcs64 { pool = codegen_a64.register_pool_count() }
        builder.vector_registers_a64 = context.abi == .Aapcs64
        let (stack_slots, allocation_error) = regalloc.allocate(builder, function_at, pool, context.ranges, context.allocations, a)
        if report.timing { report.regalloc_ns = report.regalloc_ns +% nptest_now() }
        if allocation_error != ok { ret allocation_error }
        // Register pressure (D450, H20): counted on the builder, summed for `--stats`.
        builder.values_allocated += builder.functions[function_at].value_count
        builder.values_spilled += stack_slots
        if stack_slots != 0usize { builder.functions_spilling += 1usize }
        if emit {
            let function_start = context.output.count
            function_offsets[function_at] = function_start
            let relocation_start = *context.relocation_count
            let line_start = *context.line_count
            let var_start = builder.debug.var_count
            if reuse.on && function_at < lowered_end {
                let (spliced, splice_error) = splice_function(loaded, builder, function_at, reuse, context)
                if splice_error != ok { ret splice_error }
                if spliced {
                    reuse.reused += 1usize
                    function_at += 1usize
                    continue
                }
                // Undone: the asks a replay made are the ones selection makes first.
                context.output.count = function_start
                *context.relocation_count = relocation_start
                *context.line_count = line_start
                builder.debug.var_count = var_start
            }
            if report.timing { report.codegen_ns = report.codegen_ns -% nptest_now() }
            var codegen_error: err = ok
            if context.abi == .Aapcs64 {
                codegen_error = codegen_a64.function(builder, function_at, stack_slots, context)
            } else {
                codegen_error = codegen_x64.function(builder, function_at, stack_slots, context)
            }
            if report.timing { report.codegen_ns = report.codegen_ns +% nptest_now() }
            // A worker's arena run dry in selection is the worker's, not the program's
            // (D1527): the generous worker does the module over (D325).
            if codegen_error == mem.Exhausted { ret codegen_error }
            if codegen_error != ok {
                try print_codegen_diagnostic(report, loaded, builder, builder.functions[function_at], context, codegen_error)
                try finish_report(report)
                os.exit(1i32)
                ret ok
            }
            // Per-instance cost (D453, H06): a generic instance's instructions and bytes,
            // an `instance-cost` record of the build's `--explain` stream.
            if builder.explain && builder.functions[function_at].instance != 0usize { explain_instance_cost(builder, function_at, context.output.count - function_start) }
            if fold.wanted {
                if report.timing { report.fold_ns = report.fold_ns -% nptest_now() }
                let (folded_at, folded) = fold_function(loaded, builder, context.output, function_start, context.output.count, context.relocations, *context.relocation_count, function_start, fold)
                if folded {
                    context.output.count = function_start
                    *context.relocation_count = relocation_start
                    *context.line_count = line_start
                    builder.debug.var_count = var_start
                    function_offsets[function_at] = folded_at
                }
                if report.timing { report.fold_ns = report.fold_ns +% nptest_now() }
            }
        }
        function_at += 1usize
    }
    ret ok
}

// (D1515, C036) A rebuilt module's previous artifact, open for reuse: its code
// functions, their Emission records and line rows, and an index by name and
// instance. A function whose emission identity is its previous one takes its
// previous bytes, relocations and rows instead of being selected again.
type Reuse = struct {
    on: bool,
    bytes: []const u8,
    functions: []em.CodeFunction,
    count: usize,
    emission_first: usize,
    line_starts: []usize,
    line_counts: []usize,
    var_starts: []usize,
    var_counts: []usize,
    names: lookup.Index,
    module_index: usize,
    reused: usize,
}

// The previous artifact opened, or `on` false when it cannot be: no Emission
// section, or one that does not match its Code section.
fn reuse_open(a: *mem.Arena, bytes: []const u8, module_index: usize, reuse: *Reuse) -> err {
    reuse.on = false
    let (count, count_error) = em.artifact_code_count(bytes)
    if count_error != ok || count == 0usize { ret ok }
    let (emission_first, has_emission) = em.emission_records(bytes, count)
    if !has_emission { ret ok }
    let (functions, functions_error) = mem.alloc[em.CodeFunction](a, count)
    if functions_error != ok { ret functions_error }
    let (read_count, read_error) = em.read_code_functions(bytes, functions)
    if read_error != ok || read_count != count { ret ok }
    let (starts, starts_error) = mem.alloc[usize](a, count)
    if starts_error != ok { ret starts_error }
    let (counts, counts_error) = mem.alloc[usize](a, count)
    if counts_error != ok { ret counts_error }
    if em.code_lines_index(bytes, count, starts, counts) != ok { ret ok }
    let (var_starts, var_starts_error) = mem.alloc[usize](a, count)
    if var_starts_error != ok { ret var_starts_error }
    let (var_counts, var_counts_error) = mem.alloc[usize](a, count)
    if var_counts_error != ok { ret var_counts_error }
    if em.code_vars_index(bytes, count, var_starts, var_counts) != ok { ret ok }
    let (entries, entries_error) = mem.alloc[lookup.Entry](a, count * 8usize + 256usize)
    if entries_error != ok { ret entries_error }
    var names: lookup.Index = zero
    try lookup.attach(&names, entries)
    var at = 0usize
    while at < count {
        let (name, name_error) = em.artifact_string(bytes, functions[at].name_index)
        if name_error != ok { ret ok }
        try lookup.insert(&names, functions[at].instance, 0usize, name, at)
        at += 1usize
    }
    reuse.bytes = bytes
    reuse.functions = functions
    reuse.count = count
    reuse.emission_first = emission_first
    reuse.line_starts = starts
    reuse.line_counts = counts
    reuse.var_starts = var_starts
    reuse.var_counts = var_counts
    reuse.names = names
    reuse.module_index = module_index
    reuse.on = true
    ret ok
}

// One function's previous emission laid in place of its selection, when its
// identity is the previous one's: the bytes, each relocation to the target it
// named, a trap stub asked for again (D927) so this build names it as a selection
// would, and the line rows. False, with what was laid left for the caller to undo,
// when anything does not carry over.
fn splice_function(loaded: *graph.Graph, builder: *nir.Builder, function_at: usize, reuse: *Reuse, context: *codegen_x64.FunctionContext) -> (bool, err) {
    if function_at < builder.emission_first || function_at >= builder.emission_end || function_at >= builder.emission.len { ret (false, ok) }
    let current = builder.functions[function_at]
    let (old_index, found) = lookup.find(&reuse.names, current.instance, 0usize, current.name)
    if !found { ret (false, ok) }
    let (old_identity, old_moves) = em.emission_at(reuse.bytes, reuse.emission_first, old_index)
    if old_identity == 0usize || old_identity != builder.emission[function_at] { ret (false, ok) }
    let old = reuse.functions[old_index]
    let start = context.output.count
    if old.code_length > context.output.bytes.len - start { ret (false, ok) }
    if codegen_x64.emit_text(context.output, reuse.bytes[old.code_start..old.code_start + old.code_length]) != ok { ret (false, ok) }
    var at = 0usize
    while at < old.relocation_count {
        let (relocation, relocation_error) = em.code_relocation_raw(reuse.bytes, old, at)
        if relocation_error != ok { ret (false, ok) }
        let (module_name, module_name_error) = em.artifact_string(reuse.bytes, relocation.module_index)
        let (name, name_error) = em.artifact_string(reuse.bytes, relocation.name_index)
        if module_name_error != ok || name_error != ok { ret (false, ok) }
        let (target_module, has_module) = graph.find_module(loaded, module_name)
        if !has_module { ret (false, ok) }
        if *context.relocation_count == context.relocations.len { ret (false, ok) }
        if relocation.global {
            let (global_index, has_global) = builder_global(builder, target_module, name)
            if !has_global { ret (false, ok) }
            if codegen_x64.add_global_relocation(context.relocations, context.relocation_count, start + relocation.displacement_at, global_index) != ok { ret (false, ok) }
        } else {
            var reference = 0usize
            if target_module == reuse.module_index && codegen_x64.is_trap_function(name) {
                let (stub_ref, stub_made, stub_error) = replay_stub(builder, current, reuse, name)
                if stub_error != ok { ret (false, stub_error) }
                if !stub_made { ret (false, ok) }
                reference = stub_ref
            } else {
                // A site that laid its own records called the runtime directly, which
                // the module's trap state decided; it is selected again.
                if same(name, "neper_trap") || same(name, "neper_symbols") { ret (false, ok) }
                let (interned, intern_error) = nir.intern_function(builder, target_module, name, relocation.instance)
                if intern_error != ok { ret (false, intern_error) }
                if relocation.imported && builder.function_refs[interned].library.len == 0usize { ret (false, ok) }
                reference = interned
            }
            if codegen_x64.add_relocation(context.relocations, context.relocation_count, start + relocation.displacement_at, reference) != ok { ret (false, ok) }
        }
        at += 1usize
    }
    let rows = reuse.line_counts[old_index]
    if rows > context.lines.len - *context.line_count { ret (false, ok) }
    var row_at = 0usize
    while row_at < rows {
        let row = reuse.line_starts[old_index] + row_at * 12usize
        let (path, path_error) = em.artifact_string(reuse.bytes, binary.read_u32_at(reuse.bytes, row + 8usize))
        if path_error != ok { ret (false, ok) }
        var entry: codegen_x64.LineEntry = zero
        entry.offset = start + binary.read_u32_at(reuse.bytes, row)
        entry.line = u32(binary.read_u32_at(reuse.bytes, row + 4usize))
        entry.path = path
        context.lines[*context.line_count] = entry
        *context.line_count = *context.line_count + 1usize
        row_at += 1usize
    }
    // (D1582) And its named locals, their types as the previous artifact spelled them,
    // and the structs those name, taken whole the first time.
    let vars = reuse.var_counts[old_index]
    if vars > builder.debug.vars.len - builder.debug.var_count { ret (false, ok) }
    let (old_strings, old_strings_found, old_strings_error) = em.find_section_unchecked(reuse.bytes, em.strings_kind())
    if old_strings_error != ok || !old_strings_found { ret (false, ok) }
    if vars != 0usize && builder.debug.inherited == 0usize {
        if !em.inherit_definitions(reuse.bytes, old_strings, &builder.debug) { ret (false, ok) }
    }
    var var_at = 0usize
    while var_at < vars {
        let (placed, placed_error) = em.read_var(reuse.bytes, old_strings, reuse.var_starts[old_index] + var_at * em.var_record_size(), start)
        if placed_error != ok { ret (false, ok) }
        builder.debug.vars[builder.debug.var_count] = placed
        builder.debug.var_count += 1usize
        var_at += 1usize
    }
    ret (true, ok)
}

// A trap stub the previous artifact named, asked for again: its path and message
// records read from the previous data functions it points at, and its operand moves
// from the Emission section. The ask is the one a selection of the site makes.
fn replay_stub(builder: *nir.Builder, current: nir.Function, reuse: *Reuse, stub_name: str) -> (usize, bool, err) {
    let (stub_index, has_stub) = lookup.find(&reuse.names, 0usize, 0usize, stub_name)
    if !has_stub { ret (0usize, false, ok) }
    let stub = reuse.functions[stub_index]
    if stub.relocation_count < 2usize { ret (0usize, false, ok) }
    let (identity, moves) = em.emission_at(reuse.bytes, reuse.emission_first, stub_index)
    let (path_text, path_found) = replay_record(reuse, stub, 0usize)
    let (message_text, message_found) = replay_record(reuse, stub, 1usize)
    if !path_found || !message_found { ret (0usize, false, ok) }
    var path: [1]codegen_x64.TrapPiece = zero
    path[0usize] = codegen_x64.trap_piece(path_text)
    var message: [1]codegen_x64.TrapPiece = zero
    message[0usize] = codegen_x64.trap_piece(message_text)
    let (stub_ref, is_shared, shared_error) = codegen_x64.trap_shared_stub(builder, current, path[..], message[..], moves)
    ret (stub_ref, is_shared, shared_error)
}

// The record a stub's relocation `which` names: the data function's bytes past the
// two of its length.
fn replay_record(reuse: *Reuse, stub: em.CodeFunction, which: usize) -> (str, bool) {
    let (relocation, relocation_error) = em.code_relocation_raw(reuse.bytes, stub, which)
    if relocation_error != ok { ret ("", false) }
    let (name, name_error) = em.artifact_string(reuse.bytes, relocation.name_index)
    if name_error != ok { ret ("", false) }
    let (data_index, has_data) = lookup.find(&reuse.names, 0usize, 0usize, name)
    if !has_data { ret ("", false) }
    let data = reuse.functions[data_index]
    if data.code_length < 2usize { ret ("", false) }
    ret (reuse.bytes[data.code_start + 2usize..data.code_start + data.code_length], true)
}

fn builder_global(builder: *nir.Builder, module_index: usize, name: str) -> (usize, bool) {
    var at = 0usize
    while at < builder.global_count {
        if builder.globals[at].module_index == module_index && same(builder.globals[at].name, name) { ret (at, true) }
        at += 1usize
    }
    ret (0usize, false)
}

// (D1515) Each lowered function's emission identity, from `first` to the end, into
// the builder's table the writer reads; the scratch grows to the function (D541).
fn note_emission(w: *LowerWorker, a: *mem.Arena, first: usize) -> err {
    if w.builder.emission.len < w.builder.functions.len {
        let (storage, storage_error) = mem.alloc[usize](a, w.builder.functions.len)
        if storage_error != ok { ret storage_error }
        w.builder.emission = storage
    }
    w.builder.emission_first = first
    w.builder.emission_end = w.builder.function_count
    var at = first
    while at < w.builder.function_count {
        var (identity, identity_error) = em.emission_hash(&w.checker, w.loaded, &w.builder, at, &w.hot.scratch)
        var grown = 0usize
        while identity_error == binary.Capacity && grown < 8usize {
            let (bigger, bigger_error) = mem.alloc[u8](a, w.hot.scratch.bytes.len * 2usize)
            if bigger_error != ok { ret bigger_error }
            try binary.init(&w.hot.scratch, bigger)
            (identity, identity_error) = em.emission_hash(&w.checker, w.loaded, &w.builder, at, &w.hot.scratch)
            grown += 1usize
        }
        // A function the canonical form cannot write has no identity, and is selected.
        if identity_error != ok { identity = 0usize }
        w.builder.emission[at] = identity
        at += 1usize
    }
    ret ok
}

fn machine_abi_of(args: []str) -> codegen_x64.Abi {
    if same(args[4usize], "aarch64") { ret .Aapcs64 }
    if same(args[5usize], "windows") { ret .Windows }
    ret .SystemV
}

// The whole lowered program selected in one pass, for the artifact, object and
// disassembly paths that keep every function (D314 moved the executable path out).
fn emit_whole_program(a: *mem.Arena, report: *Sink, loaded: *graph.Graph, builder: *nir.Builder, emit_machine_code: bool, want_fold: bool, abi: codegen_x64.Abi, code: *Code) -> err {
    let (ranges, ranges_error) = mem.alloc[regalloc.LiveRange](a, builder.instruction_count + 4096usize)
    if ranges_error != ok { ret ranges_error }
    let (allocations, allocations_error) = mem.alloc[regalloc.Allocation](a, builder.instruction_count + 4096usize)
    if allocations_error != ok { ret allocations_error }
    if allocations_error != ok { ret allocations_error }
    var machine_capacity = 1usize
    if emit_machine_code {
        // One entry per emitted byte, so this allocation is eight times the
        // code it will hold and it dominates the arena. Selecting the compiler
        // itself needs between 16 and 32 bytes per NIR instruction, measured by
        // bisecting the multiplier until emission reports `emit_x64.Capacity`;
        // 96 kept three to six times that; 56 -- twice the 28 the checks of
        // D194-D202 brought it to -- is what leaves room for the inlining oracle
        // (D207) in the default arena, and the line rows (D209), at most one per
        // instruction and sixteen bytes each, are the eight on top. Overrunning it
        // is a clean `Capacity` error, never a wrong instruction.
        // ... plus the symbol table appended after the code (D206), a header and a
        // name per function.
        var names_total = 0usize
        var named_at = 0usize
        while named_at < builder.function_count {
            names_total += builder.functions[named_at].module_name.len + 1usize + builder.functions[named_at].name.len
            named_at += 1usize
        }
        // Forty-eight a NIR instruction, not twenty-four (D319): a debug build's trap site
        // carries its path and message in the code, and a program of short arithmetic
        // functions -- the scale benchmark -- filled the buffer at twenty-four.
        machine_capacity = builder.instruction_count * 48usize + builder.function_count * 48usize + names_total + 65536usize
    }
    let (machine_storage, machine_storage_error) = mem.alloc[u8](a, machine_capacity)
    if machine_storage_error != ok { ret machine_storage_error }
    report.build.pools[stats.POOL_MACHINE] = machine_storage.len
    var machine: emit_x64.Buffer = zero
    try emit_x64.init(&machine, machine_storage)
    let (block_offsets, block_offsets_error) = mem.alloc[usize](a, builder.block_count + 1usize)
    if block_offsets_error != ok { ret block_offsets_error }
    let (fixups, fixups_error) = mem.alloc[codegen_x64.Fixup](a, builder.instruction_count + 16usize)
    if fixups_error != ok { ret fixups_error }
    // Two per trap site -- the call and the symbol table (D206) -- and one per call,
    // so the count follows the instructions rather than a constant.
    let (relocations, relocations_error) = mem.alloc[codegen_x64.Relocation](a, builder.instruction_count + 4096usize)
    if relocations_error != ok { ret relocations_error }
    report.build.pools[stats.POOL_RELOCATIONS] = relocations.len
    // Indexed by NIR function index, like the signature table above: sized to the
    // function count and not to a constant of its own.
    let (function_offsets, function_offsets_error) = mem.alloc[usize](a, builder.functions.len + 1usize)
    if function_offsets_error != ok { ret function_offsets_error }
    // Two functions that compile to the same bytes -- a duplicate generic instance, or two
    // distinct functions that happen to agree -- share one copy in the image, keyed by the
    // same content hash the `.em` carries and folded in the same order, so an executable
    // linked from artifacts and one compiled from source come out identical (D130, D157).
    // Only when producing an executable: an `.em` or `.o` keeps every function so the fold
    // can happen once, at the link that consumes it.
    var fold: Fold = zero
    if want_fold { try init_fold(a, &fold, builder.function_count) }
    var relocation_count = 0usize
    report.arena_used = mem.stats(a).used
    try report_phase(report, "codegen setup")
    var codegen_context: codegen_x64.FunctionContext = zero
    codegen_context.allocations = allocations
    codegen_context.arena = a
    codegen_context.has_arena = true
    codegen_context.ranges = ranges
    codegen_context.abi = abi
    codegen_context.block_offsets = block_offsets
    codegen_context.fixups = fixups
    codegen_context.relocations = relocations
    codegen_context.relocation_count = &relocation_count
    codegen_context.output = &machine
    // Section 13's line table (D209): a row per line change, so at most one per instruction.
    let (line_entries, line_entries_error) = mem.alloc[codegen_x64.LineEntry](a, builder.instruction_count + 16usize)
    if line_entries_error != ok { ret line_entries_error }
    report.build.pools[stats.POOL_LINE_ENTRIES] = line_entries.len
    var line_count = 0usize
    codegen_context.lines = line_entries
    codegen_context.line_count = &line_count
    var no_reuse: Reuse = zero
    try codegen_functions(a, report, loaded, builder, &codegen_context, 0usize, function_offsets, emit_machine_code, &fold, &no_reuse)
    code.machine = machine
    code.function_offsets = function_offsets
    code.relocations = relocations
    code.relocation_count = relocation_count
    code.lines = line_entries
    code.line_count = line_count
    ret ok
}

// The executable path (D314): each module is lowered and selected as it is discovered,
// in the order `lower.reachable_modules` walks, and its bodies discarded before the
// next, so the arena holds one module's NIR rather than the program's. What `main`
// reaches is then found over the relocations -- the same edges the pruner walked over
// instructions, and the same walk `em_link` makes over artifacts -- and the kept
// functions are copied into the image's buffer in order, folded as before.
// The hot build's state (D319): whether it is one, which modules are kept, and where
// the artifacts are, with the writer's tables once they are made.
type HotBuild = struct {
    on: bool,
    keep: []bool,
    // `--fault-write N` (D435, H24): the module, by load order, whose artifact write
    // is made to die after staging and before the replace -- as a crash would --
    // so a suite can read what the next build finds; `fault_on` false for none.
    fault_on: bool,
    fault_module: usize,
    // `emit-em-all` on the crew: each artifact is saved to `directory` as it is written,
    // with nothing of a hot build's reuse recorded in it.
    saves: bool,
    directory: str,
    triple: str,
    release: bool,
    unchecked: bool,
    strings: em.StringTable,
    sections: []em.Section,
    scratch: binary.Buffer,
    artifact: binary.Buffer,
}

// A repeated build of an unchanged program (C097): every module kept, the compiler and
// the command line the last image was linked under, and the file at the output path
// still that image's bytes -- then there is nothing to link, and nothing is written. The
// key hashes the compiler's identity, the command line, and each module's name with its
// artifact's checksum; the stamp beside the artifacts holds the key and the image's
// SHA-256, written by `record_image` after a build writes its executable.
// Asked right after the hot load, when every module is stable -- its source and every
// dependency's unchanged since its artifact, which is what makes it kept -- so neither
// the checker nor the link runs.
fn image_current(a: *mem.Arena, hot: *HotLoad, loaded: *graph.Graph, held: [][]const u8, args: []str) -> bool {
    if !all_stable(hot, loaded, held) { ret false }
    let (key, stamp) = image_key(a, hot.directory, hot.triple, loaded, held, args)
    if key.len == 0usize { ret false }
    // The stamp: the key, a space, the image's SHA-256, a newline, then the libraries.
    let (recorded, recorded_error) = source.load(a, stamp)
    if recorded_error != ok || recorded.len < 130usize || recorded[129usize] != 10u8 || !same(recorded[0usize..64usize], key) { ret false }
    let (image, image_error) = source.load(a, args[6usize])
    if image_error != ok { ret false }
    var digest: [64]u8 = zero
    artifact_hash.sha256_hex_into(image, digest[..])
    if !same(recorded[65usize..129usize], digest[..]) { ret false }
    ret stamped_libraries(a, loaded, recorded, args) == ok
}

// Every module stable since its artifact, and the artifact held.
fn all_stable(hot: *HotLoad, loaded: *graph.Graph, held: [][]const u8) -> bool {
    if !hot.on || hot.stable.len < loaded.count || held.len < loaded.count { ret false }
    var module_at = 0usize
    while module_at < loaded.count {
        if !hot.stable[module_at] || held[module_at].len == 0usize || (module_at < hot.distrust.len && hot.distrust[module_at]) { ret false }
        module_at += 1usize
    }
    ret true
}

// What `emit-em-all --incremental` did with each module, in load order; `keep` empty
// when nothing was rebuilt.
fn print_em_outcome(loaded: *graph.Graph, keep: []bool) -> err {
    var module_at = 0usize
    while module_at < loaded.count {
        if module_at >= keep.len || keep[module_at] { try io.print("kept ") } else { try io.print("rebuilt ") }
        try io.print(loaded.modules[module_at].name)
        try io.print("\n")
        module_at += 1usize
    }
    ret io.print("compiled modules written\n")
}

// The key of the image the command line links from the artifacts in the directory, and
// the stamp's path; an empty key when an artifact cannot be read. A module this build
// rebuilt is read from the artifact it just wrote; a kept one is already held.
fn image_key(a: *mem.Arena, directory: str, triple: str, loaded: *graph.Graph, held: [][]const u8, args: []str) -> (str, str) {
    if args.len < 7usize || held.len < loaded.count { ret ("", "") }
    var size = 24usize
    var arg_at = 1usize
    while arg_at < args.len {
        size += args[arg_at].len + 1usize
        arg_at += 1usize
    }
    var module_at = 0usize
    while module_at < loaded.count {
        size += loaded.modules[module_at].name.len + 24usize
        module_at += 1usize
    }
    let (text, text_error) = mem.alloc[u8](a, size)
    if text_error != ok { ret ("", "") }
    var at = put_number(text, 0usize, loaded.compiler_identity)
    arg_at = 1usize
    while arg_at < args.len {
        // What does not change the image is not the image's: timing, the worker count
        // and its schedule (section 15 makes the image independent of both).
        if same(args[arg_at], "-j") {
            arg_at += 1usize
        } else {
            if !same(args[arg_at], "--time") && !same(args[arg_at], "--perturb") {
                at = tool.nptest_copy(text, at, args[arg_at])
                at = tool.nptest_copy(text, at, "\n")
            }
        }
        arg_at += 1usize
    }
    module_at = 0usize
    while module_at < loaded.count {
        var artifact = held[module_at]
        if artifact.len == 0usize {
            let (path, path_error) = compiled_module_path(a, directory, loaded.modules[module_at].name, triple)
            if path_error != ok { ret ("", "") }
            let (fresh, fresh_error) = load_artifact(a, path)
            if fresh_error != ok { ret ("", "") }
            artifact = fresh
        }
        let (checksum, checksum_error) = em.artifact_checksum(artifact)
        if checksum_error != ok { ret ("", "") }
        at = tool.nptest_copy(text, at, loaded.modules[module_at].name)
        at = put_number(text, at, checksum)
        module_at += 1usize
    }
    let (key, key_error) = mem.alloc[u8](a, 64usize)
    if key_error != ok { ret ("", "") }
    artifact_hash.sha256_hex_into(text[0usize..at], key)
    let (stamp, stamp_error) = tool.manifest_join(a, directory, "image.stamp")
    if stamp_error != ok { ret ("", "") }
    ret (key, stamp)
}

// The libraries the image imports by name (T014): the builder's, in its import order, and
// whether they can be looked for here -- only when this machine is the target's.
fn note_libraries(a: *mem.Arena, loaded: *graph.Graph, builder: *nir.Builder, arch: str, os_name: str) -> err {
    let count = nir.import_library_count(builder)
    let (names, names_error) = mem.alloc[str](a, count + 1usize)
    if names_error != ok { ret names_error }
    var at = 0usize
    while at < count {
        names[at] = nir.import_library_name(builder, at)
        at += 1usize
    }
    loaded.libraries = names[0usize..count]
    ret note_resolvable(a, loaded, arch, os_name)
}

fn note_resolvable(a: *mem.Arena, loaded: *graph.Graph, arch: str, os_name: str) -> err {
    let (built_for, built_for_error) = target_triple(a, arch, os_name)
    if built_for_error != ok { ret built_for_error }
    loaded.libraries_resolvable = same(built_for, host_target(a))
    ret ok
}

// The manifest of a build that linked nothing (C097): every module kept as the hot load
// found it, no work done, the image the file at the output path already is.
fn noop_manifest(a: *mem.Arena, loaded: *graph.Graph, held: [][]const u8, hot: *HotLoad, args: []str, release: bool, unchecked: bool) -> err {
    let (image, image_error) = source.load(a, args[6usize])
    if image_error != ok { ret image_error }
    try fill_manifest_digests(a, loaded, held, hot.sha_now)
    var module_at = 0usize
    while module_at < loaded.count {
        if !loaded.modules[module_at].has_tree && module_at < held.len && held[module_at].len != 0usize {
            let (carried, carried_count, carried_found, carried_error) = em.artifact_inventory(held[module_at])
            if carried_error == ok && carried_found {
                loaded.modules[module_at].inventory = carried
                loaded.modules[module_at].inventory_count = carried_count
                loaded.modules[module_at].inventory_known = true
            }
        }
        module_at += 1usize
    }
    loaded.work_bodies_checked = 0usize
    loaded.work_modules_lowered = 0usize
    loaded.work_functions_lowered = 0usize
    loaded.work_declarations_checked = 0usize
    ret tool.manifest_file(a, loaded, args[4usize], args[5usize], release, unchecked, args[6usize], image, hot.reason[0usize..loaded.count], true)
}

// The stamp `image_current` reads, after a build wrote `image` (C097); a stamp that
// cannot be written costs the next build its shortcut and nothing else.
fn record_image(a: *mem.Arena, hot: *HotBuild, loaded: *graph.Graph, held: [][]const u8, args: []str, image: []const u8) {
    if !hot.on { ret }
    let (key, stamp) = image_key(a, hot.directory, hot.triple, loaded, held, args)
    if key.len != 64usize { ret }
    // The key, the image's SHA-256, then each library the image imports on a line of its
    // own (T014), so a build that links nothing writes the same manifest.
    var size = 130usize
    var library_at = 0usize
    while library_at < loaded.libraries.len {
        size += loaded.libraries[library_at].len + 1usize
        library_at += 1usize
    }
    let (line, line_error) = mem.alloc[u8](a, size)
    if line_error != ok { ret }
    var at = tool.nptest_copy(line, 0usize, key)
    at = tool.nptest_copy(line, at, " ")
    artifact_hash.sha256_hex_into(image, line[at..at + 64usize])
    line[129usize] = 10u8
    at = 130usize
    library_at = 0usize
    while library_at < loaded.libraries.len {
        at = tool.nptest_copy(line, at, loaded.libraries[library_at])
        at = tool.nptest_copy(line, at, "\n")
        library_at += 1usize
    }
    let written = write_file(a, stamp, line[0usize..at])
}

// The libraries a stamp lists after its first line (T014).
fn stamped_libraries(a: *mem.Arena, loaded: *graph.Graph, recorded: str, args: []str) -> err {
    var count = 0usize
    var at = 130usize
    while at < recorded.len {
        if recorded[at] == 10u8 { count += 1usize }
        at += 1usize
    }
    let (names, names_error) = mem.alloc[str](a, count + 1usize)
    if names_error != ok { ret names_error }
    var start = 130usize
    var filled = 0usize
    at = 130usize
    while at < recorded.len {
        if recorded[at] == 10u8 {
            names[filled] = recorded[start..at]
            filled += 1usize
            start = at + 1usize
        }
        at += 1usize
    }
    loaded.libraries = names[0usize..filled]
    ret note_resolvable(a, loaded, args[4usize], args[5usize])
}

fn put_number(into: []u8, at: usize, value: usize) -> usize {
    var digits: [20]u8 = zero
    var count = 0usize
    var rest = value
    while count == 0usize || rest != 0usize {
        digits[count] = u8(48usize + rest % 10usize)
        rest = rest / 10usize
        count += 1usize
    }
    var to = at
    while count > 0usize && to < into.len {
        count = count - 1usize
        into[to] = digits[count]
        to += 1usize
    }
    if to < into.len {
        into[to] = 10u8
        to += 1usize
    }
    ret to
}

// `.neper/<mode>/em/` under the project root, made when it is missing.
fn artifact_directory(a: *mem.Arena, loaded: *graph.Graph, release: bool) -> (str, err) {
    var mode = "debug"
    if release { mode = "release" }
    let (dot_dir, dot_error) = tool.manifest_join(a, loaded.project.root, ".neper")
    if dot_error != ok { ret ("", dot_error) }
    let (mode_dir, mode_error) = tool.manifest_join(a, dot_dir, mode)
    if mode_error != ok { ret ("", mode_error) }
    let (em_dir, em_error) = tool.manifest_join(a, mode_dir, "em")
    if em_error != ok { ret ("", em_error) }
    let dot_made = ensure_dir(a, dot_dir)
    if dot_made != ok { ret ("", dot_made) }
    let mode_made = ensure_dir(a, mode_dir)
    if mode_made != ok { ret ("", mode_made) }
    let em_made = ensure_dir(a, em_dir)
    if em_made != ok { ret ("", em_made) }
    ret (em_dir, ok)
}

fn init_hot_writer(a: *mem.Arena, hot: *HotBuild, largest_bytes: usize) -> err {
    let (string_values, string_values_error) = mem.alloc[str](a, 32768usize)
    if string_values_error != ok { ret string_values_error }
    let (string_slots, string_slots_error) = mem.alloc[usize](a, 131072usize)
    if string_slots_error != ok { ret string_slots_error }
    try em.init_strings(&hot.strings, string_values, string_slots)
    let (sections, sections_error) = mem.alloc[em.Section](a, 11usize)
    if sections_error != ok { ret sections_error }
    hot.sections = sections
    let (scratch_storage, scratch_storage_error) = mem.alloc[u8](a, 4194304usize)
    if scratch_storage_error != ok { ret scratch_storage_error }
    try binary.init(&hot.scratch, scratch_storage)
    // Sized by the largest module (D325): its artifact is some bytes per byte of text.
    let (artifact_storage, artifact_storage_error) = mem.alloc[u8](a, largest_bytes * 8usize + 4194304usize)
    if artifact_storage_error != ok { ret artifact_storage_error }
    try binary.init(&hot.artifact, artifact_storage)
    ret ok
}

// A module's artifact from the staging buffers, written before its bodies go: the
// artifact's NIR section reads them.
fn write_hot_artifact(a: *mem.Arena, checker: *check.Checker, loaded: *graph.Graph, builder: *nir.Builder, module_index: usize, context: *codegen_x64.FunctionContext, stage_offsets: []usize, hot: *HotBuild, held_all: [][]const u8) -> err {
    var mode: em.BuildMode = .Debug
    if hot.release { mode = .Release }
    if hot.unchecked && hot.release { mode = .Unchecked }
    if hot.unchecked && !hot.release { mode = .DebugUnchecked }
    hot.artifact.count = 0usize
    // The module's unsafe inventory (D457), rendered here on the worker so a warm
    // build copies it from the artifact instead of scanning every module's text. Into
    // the writer's scratch, free until em.write_module (D1661).
    let (inventory, inventory_count, inventory_error) = tool.module_inventory(a, hot.scratch.bytes, loaded.modules[module_index].name, loaded.modules[module_index].text, loaded.modules[module_index].lines)
    if inventory_error != ok { ret inventory_error }
    loaded.modules[module_index].inventory = inventory
    loaded.modules[module_index].inventory_count = inventory_count
    loaded.modules[module_index].inventory_known = true
    var write_error = em.write_module(checker, loaded, builder, module_index, hot.triple, mode, context.output, stage_offsets, context.relocations, *context.relocation_count, context.lines, *context.line_count, &hot.strings, hot.sections, &hot.scratch, &hot.artifact)
    // The scratch grows to the function (D541): a function's content hash is taken
    // over a copy of its whole code, and one of twenty-seven thousand statements
    // filled the four megabytes, "cannot lower" with no cause named. The writer
    // starts over with a scratch twice the size, from the worker's arena, as often
    // as it fills; sized to every module up front, it cost every worker of the
    // static gate's workload three megabytes it never used.
    var grown = 0usize
    while write_error == binary.Capacity && grown < 8usize {
        let (bigger, bigger_error) = mem.alloc[u8](a, hot.scratch.bytes.len * 2usize)
        if bigger_error != ok { ret bigger_error }
        try binary.init(&hot.scratch, bigger)
        hot.artifact.count = 0usize
        write_error = em.write_module(checker, loaded, builder, module_index, hot.triple, mode, context.output, stage_offsets, context.relocations, *context.relocation_count, context.lines, *context.line_count, &hot.strings, hot.sections, &hot.scratch, &hot.artifact)
        grown += 1usize
    }
    if write_error != ok { ret write_error }
    let (held, held_error) = mem.alloc[u8](a, hot.artifact.count)
    if held_error != ok { ret held_error }
    try binary.pack(&hot.artifact, held)
    held_all[module_index] = held
    // The artifact's checksum (D473), for the manifest.
    let (written_hash, written_hash_error) = em.artifact_checksum(held)
    if written_hash_error != ok { ret written_hash_error }
    loaded.modules[module_index].artifact_hash = written_hash
    loaded.modules[module_index].artifact_hash_known = true
    // An `emit-em-all` directory's manifest records no SHA-256.
    if !hot.saves {
        let (written_sha, written_sha_error) = artifact_hash.sha256_hex(a, held)
        if written_sha_error != ok { ret written_sha_error }
        loaded.modules[module_index].artifact_sha256 = written_sha
        loaded.modules[module_index].artifact_sha256_known = true
    }
    // A cold build holds its artifacts for the link alone (D325); a hot one keeps them.
    if !hot.on && !hot.saves { ret ok }
    let (artifact_path, artifact_path_error) = compiled_module_path(a, hot.directory, loaded.modules[module_index].name, hot.triple)
    if artifact_path_error != ok { ret artifact_path_error }
    if hot.fault_on && hot.fault_module == module_index {
        // The write dies between the staging and the replace (D435): the staging file is
        // left, the previous artifact if any is whole, and the build stops here.
        let (staged, staged_error) = stage_bytes(a, artifact_path, held)
        if staged_error != ok { ret staged_error }
        ret ArtifactWriteFault
    }
    ret save_bytes(a, artifact_path, held)
}

// An artifact write made to fail by `--fault-write` (D435).
error ArtifactWriteFault

// The link over every module's artifact, kept and fresh alike, in module order with
// the root first: what `link-em` does with the artifacts named in that order, which
// is the order the source path lays functions out in, so a hot build's image is a
// cold one's byte for byte (D214).
fn link_hot_artifacts(a: *mem.Arena, report: *Sink, loaded: *graph.Graph, builder: *nir.Builder, hot: *HotBuild, held: [][]const u8, code: *Code) -> err {
    let (artifacts, artifacts_error) = mem.alloc[em_link.Artifact](a, loaded.count)
    if artifacts_error != ok { ret artifacts_error }
    var module_index = 0usize
    while module_index < loaded.count {
        if held[module_index].len != 0usize {
            artifacts[module_index].bytes = held[module_index]
        } else {
            let (artifact_path, artifact_path_error) = compiled_module_path(a, hot.directory, loaded.modules[module_index].name, hot.triple)
            if artifact_path_error != ok { ret artifact_path_error }
            let (bytes, load_error) = load_artifact(a, artifact_path)
            if load_error != ok { ret load_error }
            artifacts[module_index].bytes = bytes
        }
        module_index += 1usize
    }
    let (errors_valid, errors_error) = merge_artifact_error_tables(a, artifacts)
    if errors_error != ok { ret errors_error }
    if !errors_valid {
        try finish_report(report)
        os.exit(1i32)
        ret ok
    }
    var program: em_link.Program = zero
    let assemble_error = em_link.assemble(a, artifacts, &program, loaded.jobs)
    if assemble_error == em_link.MissingSymbol && program.missing_symbol.len != 0usize {
        try stderr_text("error: no artifact defines `")
        try stderr_text(program.missing_symbol)
        try stderr_text("`\n")
        os.exit(1i32)
    }
    if assemble_error != ok { ret assemble_error }
    report.build.unreached_functions = program.unreached_functions
    report.build.unreached_bytes = program.unreached_bytes
    loaded.worker_bytes += program.worker_bytes
    // The assembled builder replaces the program's: what the image carries of the
    // build itself -- the arena size (D225) and the mode -- comes across.
    let arena_bytes = builder.arena_bytes
    let release = builder.release
    let nocheck = builder.nocheck
    let cpu_level = builder.cpu_level
    *builder = program.builder
    builder.arena_bytes = arena_bytes
    builder.release = release
    builder.nocheck = nocheck
    builder.cpu_level = cpu_level
    code.machine = program.machine
    code.function_offsets = program.function_offsets
    code.relocations = program.relocations
    code.relocation_count = program.relocation_count
    code.lines = program.lines
    code.line_count = program.line_count
    ret ok
}

// The modules lowered, selected and written as artifacts on worker threads (D325), and
// the image linked from the artifacts, kept and fresh alike: the hot build's link
// (D319), which every executable takes now. Since D326 the same workers check the
// bodies first: a worker's checker is a copy that shares the declaration tables and
// owns a tail of every table a body check or a lowering appends to -- the instances
// its modules make, their types, signatures and generic arguments, and their
// parameters and returns; the instances, parameters and returns are a window in the
// crew's tables where the crew made them (D1670, D1671) -- with its locals, its
// caches and its diagnostics; its builder,
// staging, artifact writer and, in a release build, its two inlining oracles are its
// own. A worker writes only its own modules' artifact slots. The modules go to the
// workers largest first to the least loaded, and a worker that cannot go on -- an
// error, or an arena run dry -- stops where it is: the lowest failing module's error
// is the build's, reported as the one-at-a-time loop reported it, and the modules of
// a dry worker are done again on the main thread by a generous worker with the
// whole-program pools.
// The workers (D325, D326): eight, since twelve on the twelve-core machine this is
// measured on lowered no faster; the arena caps how many are actually made.
const LOWER_WORKERS: usize = 8usize

// A budget under one worker's setup (D1527).
error BudgetTooSmall

// A worker's arena: the root's capacity reserved, or its share of `--memory-budget`.
fn worker_arena(a: *mem.Arena, loaded: *graph.Graph, worker_count: usize) -> (mem.Arena, err) {
    if loaded.memory_budget != 0usize {
        let (share, share_error) = graph.reserved_arena_sized(a, loaded.memory_budget / worker_count)
        ret (share, share_error)
    }
    let (whole, whole_error) = graph.reserved_arena(a)
    ret (whole, whole_error)
}

// (D1527) The least arena a worker is admitted with under `--memory-budget`: an
// eighth of what the compiler's own build reached across its eight workers, rounded.
const WORKER_FLOOR: usize = 268435456usize

// The generous worker's slot, past the last thread's: a function, since the bootstrap
// reads a constant before `{` as an aggregate literal.
fn generous_slot() -> usize { ret LOWER_WORKERS }

type LowerWorker = struct {
    arena: mem.Arena,
    checker: check.Checker,
    builder: nir.Builder,
    signatures: nir.Signatures,
    bindings: []lower.Binding,
    context: codegen_x64.FunctionContext,
    stage: emit_x64.Buffer,
    relocation_count: usize,
    line_count: usize,
    stage_offsets: []usize,
    hot: HotBuild,
    report: Sink,
    modules: []usize,
    count: usize,
    loaded: *graph.Graph,
    resolver: *resolve.Resolver,
    held: [][]const u8,
    stopped: bool,
    stopped_at: usize,
    failure: err,
    // Whether the failure was a lowering's (a lowering diagnostic) or the checker's,
    // and which builder it was lowering into: 1 the first oracle, 2 the second, 3 the
    // program's.
    failed_lowering: bool,
    // The cancellation came from inside a module's body sweep (D441).
    cancelled_inside: bool,
    failed_builder: usize,
    // Taken over by the generous worker during the body sweep: its first entries are
    // the generous worker's, not its own partial ones.
    replaced_in_sweep: bool,
    scale: usize,
    // The worker's share of the program's text, which its tails are sized from.
    share: usize,
    forked: bool,
    // Made on the main thread, set up on its own (D402).
    setup_pending: bool,
    fork_id: usize,
    // (D1670, D1671) Its window in the crew's function, parameter and return tables;
    // zero is a copy.
    window: TableWindow,
    // Handed to the generous worker: nothing of this one's is used any more.
    replaced: bool,
    // Which modules' bodies are checked: a kept module's are not in a debug build.
    body_skip: []bool,
    // The inlining oracles of a release build (D326), built by this worker for its
    // own modules: the first over the bodies, the second over the first's entries.
    release: bool,
    oracle: nir.Builder,
    oracle_signatures: nir.Signatures,
    second: nir.Builder,
    second_signatures: nir.Signatures,
    first_entries: []nir.InlineEntry,
    first_count: usize,
    second_entries: []nir.InlineEntry,
    second_count: usize,
    // Where this worker's first entries start in the crew's table of all of them,
    // which is where the second oracle's cursor over them starts.
    first_offset: usize,
    cursor: usize,
    defers: lower.DeferState,
    elapsed_ns: usize,
    body_ns: usize,
    // What the worker did (D405): the modules whose bodies it checked, the functions
    // it lowered.
    bodies_checked: usize,
    functions_lowered: usize,
    // (D1515) The lowered functions whose previous emission was laid in place.
    functions_reused: usize,
    // (D1520) The arena allocations its lowered functions make, by call site.
    allocation_sites: usize,
    second_ns: usize,
    lower_ns: usize,
    write_ns: usize,
}

// The workers of one build (D326): made before the bodies are checked, kept through
// the second oracle and the lowering, so a module's instances stay with the checker
// that made them.
type Crew = struct {
    on: bool,
    workers: []LowerWorker,
    count: usize,
    // What `init_lower_worker` takes (D402): kept so a worker other than the first
    // sets itself up on its own thread, its pools touched there and in parallel.
    setup: WorkerSetup,
    generous_made: bool,
    release: bool,
    first_all: []nir.InlineEntry,
    first_all_count: usize,
    second_all: []nir.InlineEntry,
    second_all_count: usize,
    // (D1667) Whether the lowered modules' fronts go back once the crew has joined:
    // the build's crew, not the one `emit_per_module` makes for itself.
    drops: bool,
    // (D1670, D1671) The program's function, parameter and return rows once, then a
    // window of each worker's own, in a reservation of the crew's (`crew_windows`);
    // `on` false where the workers copy.
    window: TableWindow,
    window_arena: mem.Arena,
}

// (D1670) A worker's slices of the crew's parameter and return tables: the program's
// rows, the windows of the workers before it, which it never reads, then its own,
// where the slices end. Its own rows are numbered from its window's start, not from the
// program's end as a copy's were, so an instance's `first_parameter` and `first_return`
// depend on its worker: every read goes through them or a `< count` guard, and nothing
// may keep them past the build. A full window is refused after as many rows as a full
// tail was. The program's counts it was cut from are kept, and a fork that finds other
// counts copies. `on` false is the copy.
// (D1671) The function and generic tables likewise, the two sharing one base. Its own
// function rows are one run from `function_base`, where `check.own_rows` puts every
// instance scan; a walk over every row steps over the others' with `check.function_row`.
// An instance's index is its worker's, and an image carries its owner, name and number,
// which depend on its own module alone.
type TableWindow = struct {
    on: bool,
    parameters: []check.Parameter,
    parameter_program: usize,
    parameter_base: usize,
    return_types: []check.Type,
    return_program: usize,
    return_base: usize,
    functions: []check.Function,
    generics: []check.FunctionGeneric,
    function_program: usize,
    function_base: usize,
}

// The worker's checker forked from the program's (D326): the declaration tables
// copied, with a tail of its own on each one a body check or a lowering appends to,
// sized from the worker's share of the text; the comptime parameters, which nothing
// appends to, are shared (D1662), and the functions, parameters and returns are a
// window in the crew's tables where the crew made them (D1670, D1671). The copies are
// made on the worker's thread, out of its arena, so eight of them cost the time of one.
fn fork_checker(a: *mem.Arena, into: *check.Checker, from: *check.Checker, share: usize, largest: usize, fork_id: usize, window: TableWindow) -> err {
    *into = *from
    into.fork.id = fork_id
    into.fork.window = 0usize
    // A worker's steps are its own (D474): the sum over the workers is the build's.
    into.interp_total = 0usize
    let bytes = share * 2usize + largest
    // (D1671) The window only while the program is as the crew cut it from: its
    // function rows the declarations alone, every one of them in the name index.
    var windowed = window.on && from.parameter_count == window.parameter_program && from.return_type_count == window.return_program
    windowed = windowed && from.function_count == window.function_program && from.function_count == from.signature_function_count
    windowed = windowed && from.names.indexed[1usize] == from.function_count
    if windowed {
        into.functions = window.functions
        into.function_generics = window.generics
        into.function_count = window.function_base
        into.fork.window = window.function_base
        // The index's walk starts at its own rows, which are instances and never
        // indexed, so it reads nothing of the other workers' windows.
        into.names.indexed[1usize] = window.function_base
        into.parameters = window.parameters
        into.parameter_count = window.parameter_base
        into.return_types = window.return_types
        into.return_type_count = window.return_base
    } else {
        let (functions, functions_error) = mem.alloc[check.Function](a, from.function_count + function_tail(bytes))
        if functions_error != ok { ret functions_error }
        try copy_functions(functions, from.functions[0usize..from.function_count])
        into.functions = functions
        let (generics, generics_error) = mem.alloc[check.FunctionGeneric](a, functions.len)
        if generics_error != ok { ret generics_error }
        try copy_generics(generics, from.function_generics[0usize..from.function_count])
        into.function_generics = generics
        let (parameters, parameters_error) = mem.alloc[check.Parameter](a, from.parameter_count + parameter_tail(bytes))
        if parameters_error != ok { ret parameters_error }
        try copy_parameters(parameters, from.parameters[0usize..from.parameter_count])
        into.parameters = parameters
        let (return_types, return_types_error) = mem.alloc[check.Type](a, from.return_type_count + return_tail(bytes))
        if return_types_error != ok { ret return_types_error }
        try copy_types(return_types, from.return_types[0usize..from.return_type_count])
        into.return_types = return_types
    }
    // (D1662) Shared: nothing collects a comptime parameter after the declarations,
    // and the slice ends at the count, so one that did would be refused as Capacity.
    into.comptime_parameters = from.comptime_parameters[0usize..from.comptime_parameter_count]
    let (generic_arguments, generic_arguments_error) = mem.alloc[check.GenericArgument](a, from.generic_argument_count + sized(1024usize, bytes, 256usize))
    if generic_arguments_error != ok { ret generic_arguments_error }
    try copy_generic_arguments(generic_arguments, from.generic_arguments[0usize..from.generic_argument_count])
    into.generic_arguments = generic_arguments
    let (aggregates, aggregates_error) = mem.alloc[check.Aggregate](a, from.aggregate_count + sized(1024usize, bytes, 256usize))
    if aggregates_error != ok { ret aggregates_error }
    try copy_aggregates(aggregates, from.aggregates[0usize..from.aggregate_count])
    into.aggregates = aggregates
    let (fields, fields_error) = mem.alloc[check.AggregateField](a, from.aggregate_field_count + sized(2048usize, bytes, 128usize))
    if fields_error != ok { ret fields_error }
    try copy_fields(fields, from.aggregate_fields[0usize..from.aggregate_field_count])
    into.aggregate_fields = fields
    let (switches, switches_error) = mem.alloc[check.CheckedSwitch](a, from.checked_switch_count + sized(1024usize, bytes, 256usize))
    if switches_error != ok { ret switches_error }
    try copy_switches(switches, from.checked_switches[0usize..from.checked_switch_count])
    into.checked_switches = switches
    let (signatures, signatures_error) = mem.alloc[check.FunctionSignature](a, from.function_signature_count + sized(1024usize, bytes, 64usize))
    if signatures_error != ok { ret signatures_error }
    try copy_signatures(signatures, from.function_signatures[0usize..from.function_signature_count])
    into.function_signatures = signatures
    let (types, types_error) = mem.alloc[check.Type](a, from.type_count + sized(16384usize, bytes, 40usize))
    if types_error != ok { ret types_error }
    try copy_types(types, from.types[0usize..from.type_count])
    into.types = types
    // The constant expressions too (D505): a body's fold (D500) and a comptime call
    // copy the expression into the table and drop it after, so eight workers on the
    // program's one table wrote over each other's copies, and a comparison with a
    // parameter could evaluate as another worker's constant and fold a branch away.
    let (constant_exprs, constant_exprs_error) = mem.alloc[check.ConstantExpr](a, from.constant_expr_count + sized(4096usize, bytes, 256usize))
    if constant_exprs_error != ok { ret constant_exprs_error }
    try copy_constant_exprs(constant_exprs, from.constant_exprs[0usize..from.constant_expr_count])
    into.constant_exprs = constant_exprs
    let (locals, locals_error) = mem.alloc[check.Local](a, from.locals.len)
    if locals_error != ok { ret locals_error }
    into.locals = locals
    let (resources, resources_error) = mem.alloc[check.Resource](a, from.locals.len)
    if resources_error != ok { ret resources_error }
    into.resources = resources
    var no_resource_aliases: []check.ResourceAlias = zero
    into.resource_aliases = no_resource_aliases
    into.resource_alias_count = 0usize
    into.local_count = 0usize
    let (diagnostics, diagnostics_error) = mem.alloc[check.Diagnostic](a, from.diagnostics.len)
    if diagnostics_error != ok { ret diagnostics_error }
    into.diagnostics = diagnostics
    into.diagnostic_count = 0usize
    let (call_cache, call_cache_error) = mem.alloc[check.CallCacheEntry](a, from.call_cache.len)
    if call_cache_error != ok { ret call_cache_error }
    into.call_cache = call_cache
    let (expr_cache, expr_cache_error) = mem.alloc[check.ExprCacheEntry](a, from.expr_cache.len)
    if expr_cache_error != ok { ret expr_cache_error }
    into.expr_cache = expr_cache
    var clear_cache = 0usize
    while clear_cache < call_cache.len {
        var blank_call: check.CallCacheEntry = zero
        call_cache[clear_cache] = blank_call
        clear_cache += 1usize
    }
    clear_cache = 0usize
    while clear_cache < expr_cache.len {
        var blank_expr: check.ExprCacheEntry = zero
        expr_cache[clear_cache] = blank_expr
        clear_cache += 1usize
    }
    into.call_generation = from.call_generation + 1usize
    let (spans, spans_error) = mem.alloc[usize](a, from.writer_spans.len)
    if spans_error != ok { ret spans_error }
    try copy_usizes(spans, from.writer_spans)
    into.writer_spans = spans
    // (D1662) Only a declaration's hash is asked for (em.body_hash's three callers),
    // and a row past the table is hashed without the memo.
    var hashed = from.signature_function_count
    if hashed > from.body_hashes.len { hashed = from.body_hashes.len }
    let (body_hashes, body_hashes_error) = mem.alloc[usize](a, hashed)
    if body_hashes_error != ok { ret body_hashes_error }
    try copy_usizes(body_hashes, from.body_hashes[0usize..hashed])
    into.body_hashes = body_hashes
    into.fork_types = from.type_count
    into.fork_aggregates = from.aggregate_count
    into.fork_signatures = from.function_signature_count
    // The memo (D327): a table per module, made when its bodies are checked, and the
    // types the answers are given as, interned.
    var memo_modules = 1usize
    if from.has_graph { memo_modules = from.graph.count + 1usize }
    let (memo_tables, memo_tables_error) = mem.alloc[[]usize](a, memo_modules)
    if memo_tables_error != ok { ret memo_tables_error }
    var memo_at = 0usize
    while memo_at < memo_tables.len {
        var none: []usize = zero
        memo_tables[memo_at] = none
        memo_at += 1usize
    }
    into.memo_tables = memo_tables
    let (memo_types, memo_types_error) = mem.alloc[check.Type](a, sized(4096usize, bytes, 64usize))
    if memo_types_error != ok { ret memo_types_error }
    into.memo_types = memo_types
    into.memo_type_count = 0usize
    // (D1662) Slots for the types the memo meets, doubled as they come (check.memo_grow):
    // four for every type it could hold was 8 MB a worker cleared at `-j 4` over the
    // million-line program, where a worker meets under 2,000.
    let (memo_slots, memo_slots_error) = mem.alloc[usize](a, 1024usize)
    if memo_slots_error != ok { ret memo_slots_error }
    try clear_usizes(memo_slots)
    into.memo_slots = memo_slots
    into.memo_on = true
    into.interp_ready = false
    // (D1569) The interpreter's memory, too, is the worker's own.
    var no_interp_space: check.InterpSpace = zero
    into.interp_space = no_interp_space
    into.arena = a
    ret ok
}

fn copy_functions(into: []check.Function, from: []check.Function) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_constant_exprs(into: []check.ConstantExpr, from: []check.ConstantExpr) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_generics(into: []check.FunctionGeneric, from: []check.FunctionGeneric) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_parameters(into: []check.Parameter, from: []check.Parameter) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_types(into: []check.Type, from: []check.Type) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

// A worker's own function, parameter and return rows, past the program's: a copy's
// tail and a crew window alike (D1670, D1671), `bytes` being the worker's share twice
// and the largest module.
fn function_tail(bytes: usize) -> usize { ret sized(1024usize, bytes, 128usize) }

fn parameter_tail(bytes: usize) -> usize { ret sized(2048usize, bytes, 64usize) }

fn return_tail(bytes: usize) -> usize { ret sized(4096usize, bytes, 64usize) }

// (D1670) The crew's parameter and return tables, and (D1671) its function and generic
// tables: the program's rows copied once, on the main thread, then a window of each
// worker's own, which is where it appends once the declarations are done. Every worker
// copied the program's rows into its arena before: 13 MB each over the million-line
// program for the parameters and returns, and the functions' more. Only where there is
// a copy to save, with nothing but declarations in the program's function table, and
// never under `--memory-budget`, whose shares a table outside the workers' arenas
// would escape. A reservation or an allocation that fails leaves the workers copying,
// and only address is lost.
fn crew_windows(a: *mem.Arena, crew: *Crew, loaded: *graph.Graph, checker: *check.Checker, worker_count: usize, bytes: usize) -> err {
    if worker_count < 2usize || loaded.memory_budget != 0usize || checker.function_count != checker.signature_function_count { ret ok }
    let (window_arena, window_arena_error) = graph.reserved_arena(a)
    if window_arena_error != ok { ret ok }
    crew.window_arena = window_arena
    let (parameters, parameters_error) = mem.alloc[check.Parameter](&crew.window_arena, checker.parameter_count + worker_count * parameter_tail(bytes))
    if parameters_error != ok { ret ok }
    let (returns, returns_error) = mem.alloc[check.Type](&crew.window_arena, checker.return_type_count + worker_count * return_tail(bytes))
    if returns_error != ok { ret ok }
    let (functions, functions_error) = mem.alloc[check.Function](&crew.window_arena, checker.function_count + worker_count * function_tail(bytes))
    if functions_error != ok { ret ok }
    let (generics, generics_error) = mem.alloc[check.FunctionGeneric](&crew.window_arena, functions.len)
    if generics_error != ok { ret ok }
    try copy_parameters(parameters, checker.parameters[0usize..checker.parameter_count])
    try copy_types(returns, checker.return_types[0usize..checker.return_type_count])
    try copy_functions(functions, checker.functions[0usize..checker.function_count])
    try copy_generics(generics, checker.function_generics[0usize..checker.function_count])
    crew.window.functions = functions
    crew.window.generics = generics
    crew.window.function_program = checker.function_count
    crew.window.on = true
    crew.window.parameters = parameters
    crew.window.parameter_program = checker.parameter_count
    crew.window.return_types = returns
    crew.window.return_program = checker.return_type_count
    ret ok
}

// (D1670) Worker `at`'s window: its rows follow the program's and the windows of the
// workers before it, and its slices end where its rows do.
fn worker_window(crew: *Crew, at: usize, bytes: usize) -> TableWindow {
    var window = crew.window
    if !window.on { ret window }
    window.parameter_base = window.parameter_program + at * parameter_tail(bytes)
    window.parameters = crew.window.parameters[0usize..window.parameter_base + parameter_tail(bytes)]
    window.return_base = window.return_program + at * return_tail(bytes)
    window.return_types = crew.window.return_types[0usize..window.return_base + return_tail(bytes)]
    window.function_base = window.function_program + at * function_tail(bytes)
    window.functions = crew.window.functions[0usize..window.function_base + function_tail(bytes)]
    window.generics = crew.window.generics[0usize..window.function_base + function_tail(bytes)]
    ret window
}

fn copy_generic_arguments(into: []check.GenericArgument, from: []check.GenericArgument) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_aggregates(into: []check.Aggregate, from: []check.Aggregate) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_fields(into: []check.AggregateField, from: []check.AggregateField) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_switches(into: []check.CheckedSwitch, from: []check.CheckedSwitch) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_signatures(into: []check.FunctionSignature, from: []check.FunctionSignature) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

fn copy_usizes(into: []usize, from: []usize) -> err {
    var at = 0usize
    while at < from.len {
        into[at] = from[at]
        at += 1usize
    }
    ret ok
}

// The worker's builder, staging, artifact writer and oracles, out of the program's
// arena on the main thread; the checker is forked on the worker's own thread.
fn init_lower_worker(a: *mem.Arena, w: *LowerWorker, checker: *check.Checker, loaded: *graph.Graph, resolver: *resolve.Resolver, report: *Sink, abi: codegen_x64.Abi, hot: *HotBuild, held: [][]const u8, bindings: []lower.Binding, program: *nir.Builder, release: bool, body_skip: []bool) -> err {
    w.loaded = loaded
    w.resolver = resolver
    w.held = held
    w.report = *report
    w.report.regalloc_ns = 0usize
    w.report.codegen_ns = 0usize
    w.report.fold_ns = 0usize
    w.release = release
    w.body_skip = body_skip
    w.forked = false
    w.replaced = false
    // Until forked, the checker is the program's: what `declare_globals` reads. Its
    // arena is the worker's from here (D402): a set-up on the worker's thread must
    // not allocate from the program's.
    w.checker = *checker
    w.checker.arena = a
    // The builder and its staging, sized as the one-at-a-time path sized its own; its
    // signature types by the worker's share (D326), where the program's count was
    // eight times what eight workers between them needed.
    let signature_types = sized(4096usize, w.share * 2usize + loaded.largest_bytes, 64usize)
    try init_cli_nir(a, &w.builder, &w.signatures, signature_types, loaded, &w.report, loaded.largest_bytes, w.scale, !release)
    // What the program's builder carries of the build: the mode, the arena, the oracle.
    w.builder.release = program.release
    w.builder.apple_variadic = program.apple_variadic
    w.builder.nocheck = program.nocheck
    w.builder.arena_bytes = program.arena_bytes
    w.builder.cpu_level = program.cpu_level
    w.builder.fault_select_inlined = program.fault_select_inlined
    // The lowering's explanations (D453): the cost of every generic instance.
    w.builder.explain = program.explain
    w.builder.explain_json = program.explain_json
    w.builder.has_oracle = program.has_oracle
    w.builder.oracle = program.oracle
    w.builder.oracle_signatures = program.oracle_signatures
    w.builder.inline_entries = program.inline_entries
    w.builder.inline_entry_count = program.inline_entry_count
    w.builder.device_entries = program.device_entries
    w.builder.device_entry_count = program.device_entry_count
    let (inlined, inlined_error) = mem.alloc[nir.InlinedRef](a, sized(8192usize, loaded.largest_bytes, 16usize))
    if inlined_error != ok { ret inlined_error }
    w.builder.inlined = inlined
    w.builder.inlined_count = 0usize
    let (inlined_marks, inlined_marks_error) = mem.alloc[u8](a, inlined.len)
    if inlined_marks_error != ok { ret inlined_marks_error }
    w.builder.inlined_marks = inlined_marks
    w.bindings = bindings
    try lower.declare_globals(&w.checker, &w.builder)
    let body_capacity = w.builder.instructions.len
    let (ranges, ranges_error) = mem.alloc[regalloc.LiveRange](a, body_capacity + 4096usize)
    if ranges_error != ok { ret ranges_error }
    let (allocations, allocations_error) = mem.alloc[regalloc.Allocation](a, body_capacity + 4096usize)
    if allocations_error != ok { ret allocations_error }
    let (stage_storage, stage_storage_error) = mem.alloc[u8](a, body_capacity * 24usize + 65536usize)
    if stage_storage_error != ok { ret stage_storage_error }
    try emit_x64.init(&w.stage, stage_storage)
    let (block_offsets, block_offsets_error) = mem.alloc[usize](a, w.builder.blocks.len + 1usize)
    if block_offsets_error != ok { ret block_offsets_error }
    let (fixups, fixups_error) = mem.alloc[codegen_x64.Fixup](a, body_capacity + 16usize)
    if fixups_error != ok { ret fixups_error }
    let (stage_relocations, stage_relocations_error) = mem.alloc[codegen_x64.Relocation](a, body_capacity + 4096usize)
    if stage_relocations_error != ok { ret stage_relocations_error }
    let (stage_lines, stage_lines_error) = mem.alloc[codegen_x64.LineEntry](a, body_capacity + 16usize)
    if stage_lines_error != ok { ret stage_lines_error }
    let (stage_offsets, stage_offsets_error) = mem.alloc[usize](a, w.builder.functions.len + 1usize)
    if stage_offsets_error != ok { ret stage_offsets_error }
    w.stage_offsets = stage_offsets
    w.relocation_count = 0usize
    w.line_count = 0usize
    w.context.allocations = allocations
    w.context.arena = &w.arena
    w.context.has_arena = true
    w.context.ranges = ranges
    w.context.abi = abi
    w.context.block_offsets = block_offsets
    w.context.fixups = fixups
    w.context.relocations = stage_relocations
    w.context.relocation_count = &w.relocation_count
    w.context.output = &w.stage
    w.context.lines = stage_lines
    w.context.line_count = &w.line_count
    w.hot = *hot
    try init_hot_writer(a, &w.hot, loaded.largest_bytes)
    // A release build's oracles (D326), sized from the worker's share as the program's
    // were sized from the program: the first is built with the bodies, the second
    // over the first's entries once every worker has them.
    if release {
        let oracle_bytes = w.share * 2usize + loaded.largest_bytes
        try init_oracle_nir(a, &w.oracle, &w.oracle_signatures, signature_types, oracle_bytes)
        w.oracle.nocheck = false
        w.oracle.release = true
        w.oracle.inline_cap = program.inline_cap
        w.oracle.cpu_level = program.cpu_level
        w.oracle.explain = program.explain
        w.oracle.explain_json = program.explain_json
        let (oracle_inlined, oracle_inlined_error) = mem.alloc[nir.InlinedRef](a, sized(1024usize, oracle_bytes, 64usize))
        if oracle_inlined_error != ok { ret oracle_inlined_error }
        w.oracle.inlined = oracle_inlined
        let (first_entries, first_entries_error) = mem.alloc[nir.InlineEntry](a, sized(1024usize, oracle_bytes, 128usize))
        if first_entries_error != ok { ret first_entries_error }
        w.first_entries = first_entries
        w.first_count = 0usize
        try init_oracle_nir(a, &w.second, &w.second_signatures, signature_types, oracle_bytes)
        w.second.nocheck = false
        w.second.release = true
        w.second.inline_cap = program.inline_cap
        w.second.cpu_level = program.cpu_level
        w.second.explain = program.explain
        w.second.explain_json = program.explain_json
        w.second.oracle = &w.oracle
        w.second.oracle_signatures = &w.oracle_signatures
        w.second.has_oracle = true
        let (second_inlined, second_inlined_error) = mem.alloc[nir.InlinedRef](a, sized(1024usize, oracle_bytes, 64usize))
        if second_inlined_error != ok { ret second_inlined_error }
        w.second.inlined = second_inlined
        let (second_entries, second_entries_error) = mem.alloc[nir.InlineEntry](a, sized(1024usize, oracle_bytes, 128usize))
        if second_entries_error != ok { ret second_entries_error }
        w.second_entries = second_entries
        w.second_count = 0usize
        // A crew worker's: the generous one runs its first oracle again between the
        // modules it lowers.
        let generous_fork = generous_slot() + 1usize
        if w.fork_id != generous_fork { share_first_oracle(w) }
    }
    ret ok
}

// (D1669) The first oracle and the builder a worker lowers into share their pools, the
// longer of each two holding both at the length each was given. Their lives do not
// meet: the first oracle is read last by the second oracles, which every worker has
// built before any lowers, and the lowering copies only the second's bodies
// (`crew.second_all`). The lowering's first module then writes into pages the first
// oracle committed with the bodies, where it touched a megabyte of each pool afresh the
// moment the lowering began. Not the inlined records: the first oracle inlines nothing,
// so it never wrote them.
fn share_first_oracle(w: *LowerWorker) {
    if w.oracle.functions.len < w.builder.functions.len { w.oracle.functions = w.builder.functions[0usize..w.oracle.functions.len] } else { w.builder.functions = w.oracle.functions[0usize..w.builder.functions.len] }
    if w.oracle.blocks.len < w.builder.blocks.len { w.oracle.blocks = w.builder.blocks[0usize..w.oracle.blocks.len] } else { w.builder.blocks = w.oracle.blocks[0usize..w.builder.blocks.len] }
    if w.oracle.instructions.len < w.builder.instructions.len { w.oracle.instructions = w.builder.instructions[0usize..w.oracle.instructions.len] } else { w.builder.instructions = w.oracle.instructions[0usize..w.builder.instructions.len] }
    if w.oracle.operands.len < w.builder.operands.len { w.oracle.operands = w.builder.operands[0usize..w.oracle.operands.len] } else { w.builder.operands = w.oracle.operands[0usize..w.builder.operands.len] }
    if w.oracle.function_refs.len < w.builder.function_refs.len { w.oracle.function_refs = w.builder.function_refs[0usize..w.oracle.function_refs.len] } else { w.builder.function_refs = w.oracle.function_refs[0usize..w.builder.function_refs.len] }
    if w.oracle.strings.len < w.builder.strings.len { w.oracle.strings = w.builder.strings[0usize..w.oracle.strings.len] } else { w.builder.strings = w.oracle.strings[0usize..w.builder.strings.len] }
    if w.oracle_signatures.entries.len < w.signatures.entries.len { w.oracle_signatures.entries = w.signatures.entries[0usize..w.oracle_signatures.entries.len] } else { w.signatures.entries = w.oracle_signatures.entries[0usize..w.signatures.entries.len] }
    if w.oracle_signatures.types.len < w.signatures.types.len { w.oracle_signatures.types = w.signatures.types[0usize..w.oracle_signatures.types.len] } else { w.signatures.types = w.oracle_signatures.types[0usize..w.signatures.types.len] }
}

fn stop_worker(w: *LowerWorker, at: usize, failure: err, lowering: usize) {
    w.stopped = true
    w.stopped_at = at
    w.failure = failure
    w.failed_lowering = lowering != 0usize
    w.failed_builder = lowering
}

fn worker_forked(w: *LowerWorker, a: *mem.Arena, program: *check.Checker) -> err {
    if w.forked {
        w.checker.arena = a
        ret ok
    }
    try fork_checker(a, &w.checker, program, w.share, w.loaded.largest_bytes, w.fork_id, w.window)
    w.forked = true
    ret ok
}

fn body_wanted(w: *LowerWorker, module_index: usize) -> bool {
    if !w.loaded.modules[module_index].has_tree { ret false }
    ret !(module_index < w.body_skip.len && w.body_skip[module_index])
}

// The body sweep of the worker's modules (D326), and the first oracle inside it as
// the one-at-a-time sweep had it (D313); then the instances they made. `program` is
// the checker the worker's is forked from, read only.
fn body_worker_run(w: *LowerWorker, a: *mem.Arena, program: *check.Checker, from: usize) {
    let started = nptest_now()
    let fork_error = worker_forked(w, a, program)
    if fork_error != ok {
        stop_worker(w, from, fork_error, 0usize)
        ret
    }
    // The oracle's globals, as the one-at-a-time sweep declared them (D313).
    if w.release && from == 0usize {
        // The entry count is the worker's own: the generous worker begins more than once.
        var first_count = 0usize
        let begin_error = lower.begin_inline_oracle(&w.checker, &w.oracle, &first_count)
        if begin_error != ok {
            stop_worker(w, from, begin_error, 1usize)
            ret
        }
    }
    var at = from
    while at < w.count {
        let module_index = w.modules[at]
        // A checkpoint between modules (D422, H16): a worker past the build's
        // deadline stops here, and the crew cancels the build.
        if past_deadline(&w.report) {
            stop_worker(w, at, Cancelled, 0usize)
            ret
        }
        // A kept module's bodies are not checked (D224); in release its inline
        // candidates are still lowered for the oracle (D391), which needs no body
        // check to have run: the candidates are small and call no instance.
        if body_wanted(w, module_index) {
            let check_error = check.bodies_module(&w.checker, w.resolver, w.loaded, module_index)
            if check_error == check.Cancelled {
                // The deadline passed between two functions (D441): the same
                // cancellation as between modules, said to be inside one.
                stop_worker(w, at, Cancelled, 0usize)
                w.cancelled_inside = true
                ret
            }
            if check_error != ok {
                stop_worker(w, at, check_error, 0usize)
                ret
            }
            w.bodies_checked += 1usize
        }
        if w.release && w.loaded.modules[module_index].has_tree {
            let oracle_error = lower.oracle_module(&w.checker, w.loaded, &w.oracle, &w.oracle_signatures, w.bindings, w.first_entries, &w.first_count, module_index, &w.cursor, &w.defers)
            if oracle_error != ok {
                stop_worker(w, at, oracle_error, 1usize)
                ret
            }
        }
        at += 1usize
    }
    let finish_error = check.finish_bodies(&w.checker, w.resolver, w.loaded)
    if finish_error != ok { stop_worker(w, w.count, finish_error, 0usize) }
    w.body_ns += nptest_now() - started
}

type BodyStart = struct {
    worker: *LowerWorker,
    program: *check.Checker,
    setup: *WorkerSetup,
}

// The arguments of a worker's set-up (D402), as the crew was begun with.
type WorkerSetup = struct {
    loaded: *graph.Graph,
    checker: *check.Checker,
    resolver: *resolve.Resolver,
    report: *Sink,
    abi: codegen_x64.Abi,
    hot: *HotBuild,
    held: [][]const u8,
    builder: *nir.Builder,
    release: bool,
    body_skip: []bool,
}

// A worker that was made but not set up (D402) sets itself up first: the pools of
// its builder, stages and oracles are sized and touched on its own thread, where
// eight workers' set-ups took eight times as long on the main thread, one after
// the other, before any body was checked. A set-up that fails stops the worker
// the way a failed fork does, and the crew's replacement rules apply.
fn body_worker_entry(start: *BodyStart) {
    let w = start.worker
    if w.setup_pending {
        w.setup_pending = false
        let s = start.setup
        let setup_error = init_lower_worker(&w.arena, w, s.checker, s.loaded, s.resolver, s.report, s.abi, s.hot, s.held, w.bindings, s.builder, s.release, s.body_skip)
        if setup_error != ok {
            stop_worker(w, 0usize, setup_error, 0usize)
            ret
        }
    }
    body_worker_run(w, &w.arena, start.program, 0usize)
}

// The second oracle's share of one worker (D326): its modules' first entries lowered
// again, against every worker's first oracle.
fn second_worker_run(w: *LowerWorker, from: usize) {
    let started = nptest_now()
    var defers: lower.DeferState = zero
    if from == 0usize {
        var second_count = 0usize
        let begin_error = lower.begin_inline_oracle(&w.checker, &w.second, &second_count)
        if begin_error != ok {
            stop_worker(w, from, begin_error, 2usize)
            ret
        }
    }
    var at = from
    while at < w.count {
        let module_index = w.modules[at]
        if w.loaded.modules[module_index].has_tree {
            let oracle_error = lower.oracle_module(&w.checker, w.loaded, &w.second, &w.second_signatures, w.bindings, w.second_entries, &w.second_count, module_index, &w.cursor, &defers)
            if oracle_error != ok {
                stop_worker(w, at, oracle_error, 2usize)
                ret
            }
        }
        at += 1usize
    }
    w.second_ns += nptest_now() - started
}

fn second_worker_entry(w: *LowerWorker) {
    second_worker_run(w, 0usize)
}

// One module through the worker's builder, staging and writer, as the one-at-a-time
// path did it (D314): lowered, selected, its artifact written, and discarded (D1664).
fn lower_worker_module(w: *LowerWorker, a: *mem.Arena, module_index: usize) -> err {
    w.checker.arena = a
    w.context.arena = a
    let mark = nir.mark(&w.builder)
    let signature_mark = w.signatures.count
    let first = w.builder.function_count
    let lower_started = nptest_now()
    try lower.module(&w.checker, w.loaded, module_index, &w.builder, &w.signatures, w.bindings)
    w.lower_ns += nptest_now() - lower_started
    w.functions_lowered += w.builder.function_count - first
    w.allocation_sites += allocation_sites(&w.builder, first)
    w.stage.count = 0usize
    w.relocation_count = 0usize
    w.line_count = 0usize
    w.builder.debug.var_count = 0usize
    w.builder.debug.definition_count = 0usize
    w.builder.debug.inherited = 0usize
    var no_fold: Fold = zero
    // (D1515) What the artifact records for the next build to reuse, and, in a hot
    // build of a module rebuilt with a previous artifact (a source change; D1516: an
    // edge that did not hold, and a release build), that artifact's emission.
    var reuse: Reuse = zero
    // A directory of artifacts records none: a rebuilt artifact is the cold build's.
    if w.hot.on && !w.hot.saves {
        try note_emission(w, a, first)
        if !w.builder.explain && module_index < w.loaded.previous.len && w.loaded.previous[module_index].len != 0usize { try reuse_open(a, w.loaded.previous[module_index], module_index, &reuse) }
    }
    try codegen_functions(a, &w.report, w.loaded, &w.builder, &w.context, first, w.stage_offsets, true, &no_fold, &reuse)
    w.functions_reused += reuse.reused
    let write_started = nptest_now()
    try write_hot_artifact(a, &w.checker, w.loaded, &w.builder, module_index, &w.context, w.stage_offsets, &w.hot, w.held)
    w.write_ns += nptest_now() - write_started
    // (D1664) The module goes whole once its artifact is written: its functions,
    // references, strings, inlined records, trap text and signatures, which the worker
    // kept to the end of the build for every module it lowered. The writer's search for
    // an inlined callee's NIR walked the earlier modules' functions too, and interning
    // found their references; both now find only the module's own. The writer's spans
    // over the builder's rows go first: `update_spans` sees a shrink only below what it
    // scanned, and a module lowering as many functions as the last would have lost its
    // first rows from its artifact.
    em.span_clear_rows(&w.checker, &w.builder)
    try nir.discard_module(&w.builder, mark)
    w.signatures.count = signature_mark
    // (D1668) The module's own lowering and artifact were its tokens' and tree's last
    // readers, and this worker is its owner, or the generous one running alone after
    // the join. A template's module is not droppable and stays for the other workers.
    if w.loaded.drops_on && w.loaded.modules[module_index].droppable {
        check.forget_front(&w.checker, module_index)
        try graph.drop_front(w.loaded, module_index)
    }
    ret ok
}

fn lower_wanted(w: *LowerWorker, module_index: usize) -> bool {
    ret !(w.hot.on && w.hot.keep[module_index])
}

fn lower_worker_run(w: *LowerWorker, a: *mem.Arena, program: *check.Checker, from: usize) {
    let started = nptest_now()
    let fork_error = worker_forked(w, a, program)
    if fork_error != ok {
        stop_worker(w, from, fork_error, 3usize)
        ret
    }
    var at = from
    while at < w.count {
        // A checkpoint between modules (D422): as in the body sweep.
        if past_deadline(&w.report) {
            stop_worker(w, at, Cancelled, 3usize)
            break
        }
        // (D1668) `--fault-dry N`: the first worker runs dry before the Nth module of
        // its run, as though its arena had, and the generous worker takes the rest over
        // after the fronts of the modules before it went.
        if w.loaded.fault_dry != 0usize && w.fork_id == 1usize && at + 1usize == w.loaded.fault_dry {
            stop_worker(w, at, mem.Exhausted, 3usize)
            break
        }
        if lower_wanted(w, w.modules[at]) {
            let module_error = lower_worker_module(w, a, w.modules[at])
            if module_error == check.Cancelled {
                // The deadline passed between two functions of the module (D442).
                stop_worker(w, at, Cancelled, 3usize)
                w.cancelled_inside = true
                break
            }
            if module_error != ok {
                stop_worker(w, at, module_error, 3usize)
                break
            }
        }
        at += 1usize
    }
    w.elapsed_ns += nptest_now() - started
}

fn lower_worker_entry(start: *BodyStart) {
    lower_worker_run(start.worker, &start.worker.arena, start.program, 0usize)
}

// Whether a worker stopped for want of room rather than on the program: what the
// generous worker takes over.
fn ran_dry(w: *LowerWorker) -> bool {
    ret w.stopped && (w.failure == mem.Exhausted || w.failure == nir.Capacity || w.failure == check.Capacity || w.failure == lookup.Capacity)
}

// The workers made and given their modules (D326): as many as the arena has room
// for, the modules largest first to the least loaded, each worker's in module order.
// The first worker is set up and measured; each further one is added while what it
// cost fits in what is left with a quarter gibibyte kept back for the link and a
// generous fallback. Its arena holds its checker's fork, the artifacts it holds at
// some bytes per byte of text, and what lowering allocates.
fn crew_begin(a: *mem.Arena, crew: *Crew, report: *Sink, loaded: *graph.Graph, checker: *check.Checker, resolver: *resolve.Resolver, builder: *nir.Builder, bindings: []lower.Binding, abi: codegen_x64.Abi, hot: *HotBuild, held: [][]const u8, release: bool, body_skip: []bool) -> err {
    crew.release = release
    // The finders' indexes filled here, once (D326): the workers read them and never
    // write, since an instance is not indexed.
    check.fill_indexes(checker)
    resolve.fill_index(resolver)
    let (list, list_error) = mem.alloc[usize](a, loaded.count + 1usize)
    if list_error != ok { ret list_error }
    // Which worker each module goes to; one past the last worker is none.
    let (owner, owner_error) = mem.alloc[usize](a, loaded.count + 1usize)
    if owner_error != ok { ret owner_error }
    var pending = 0usize
    var module_at = 0usize
    while module_at < loaded.count {
        owner[module_at] = generous_slot() + 1usize
        let body = loaded.modules[module_at].has_tree && !(module_at < body_skip.len && body_skip[module_at])
        let lowered = loaded.modules[module_at].has_tree && !(hot.on && hot.keep[module_at])
        // A kept module in release is still listed: its inline candidates go through
        // the oracle (D391), though its bodies are neither checked nor lowered.
        let oracled = release && loaded.modules[module_at].has_tree
        if body || lowered || oracled {
            list[pending] = module_at
            pending += 1usize
        }
        module_at += 1usize
    }
    var worker_count = pending
    let most_workers = graph.worker_cap(loaded, LOWER_WORKERS)
    if worker_count > most_workers { worker_count = most_workers }
    // (D1527, H16) Admission under a memory budget: as many workers as the budget
    // gives each at least WORKER_FLOOR, each held to an equal share of it. A worker
    // its share runs dry hands its modules to the generous worker (D325), which is
    // the backpressure: the work is done, later and in less memory, never refused.
    if loaded.memory_budget != 0usize {
        var admitted = loaded.memory_budget / WORKER_FLOOR
        if admitted == 0usize { admitted = 1usize }
        if worker_count > admitted { worker_count = admitted }
    }
    var order_at = 0usize
    while order_at < pending {
        var best = order_at
        var scan = order_at + 1usize
        while scan < pending {
            if loaded.modules[list[scan]].text.len > loaded.modules[list[best]].text.len { best = scan }
            scan += 1usize
        }
        let swap = list[order_at]
        list[order_at] = list[best]
        list[best] = swap
        order_at += 1usize
    }
    // `--perturb` (D331): the modules handed out smallest first and round-robin, so
    // every module's worker and every worker's order differ from the schedule
    // above, and the harness can require the same image of both.
    if loaded.perturb {
        var low = 0usize
        var high = pending
        while low + 1usize < high {
            high = high - 1usize
            let swap = list[low]
            list[low] = list[high]
            list[high] = swap
            low += 1usize
        }
    }
    var loads: [LOWER_WORKERS]usize = zero
    order_at = 0usize
    while order_at < pending {
        var lightest = 0usize
        var worker_at = 1usize
        while worker_at < worker_count {
            if loads[worker_at] < loads[lightest] { lightest = worker_at }
            worker_at += 1usize
        }
        if loaded.perturb { lightest = order_at % worker_count }
        loads[lightest] += loaded.modules[list[order_at]].text.len + 4096usize
        owner[list[order_at]] = lightest
        order_at += 1usize
    }
    var largest_share = 0usize
    var share_at = 0usize
    while share_at < worker_count {
        if loads[share_at] > largest_share { largest_share = loads[share_at] }
        share_at += 1usize
    }
    // The share sizes every worker's tails, and so its window (D1670).
    let tail_bytes = largest_share * 2usize + loaded.largest_bytes
    try crew_windows(a, crew, loaded, checker, worker_count, tail_bytes)
    let (runs, runs_error) = mem.alloc[usize](a, loaded.count + 1usize)
    if runs_error != ok { ret runs_error }
    let (workers, workers_error) = mem.alloc[LowerWorker](a, generous_slot() + 1usize)
    if workers_error != ok { ret workers_error }
    crew.workers = workers
    var worker_at = 0usize
    var worker_cost = 0usize
    var fork_cost = 0usize
    while worker_at < worker_count {
        if worker_at != 0usize {
            let stats_now = mem.stats(a)
            if stats_now.used + worker_cost + 268435456usize > stats_now.capacity {
                var reassign = 0usize
                while reassign < loaded.count {
                    if owner[reassign] >= worker_at { owner[reassign] = owner[reassign] % worker_at }
                    reassign += 1usize
                }
                worker_count = worker_at
                break
            }
        }
        let cost_before = mem.stats(a).used
        var blank: LowerWorker = zero
        workers[worker_at] = blank
        // The worker's arena first (D339): a reservation of its own, committed as it
        // is touched, and every pool of the worker -- its builder, its stages, its
        // bindings, its oracles and its forked checker -- is taken from it, where they
        // were taken from the program's arena, sized from the program and charged whole.
        let (arena, arena_error) = worker_arena(a, loaded, worker_count)
        if arena_error != ok { ret arena_error }
        workers[worker_at].arena = arena
        let (worker_bindings, bindings_error) = mem.alloc[lower.Binding](&workers[worker_at].arena, bindings.len)
        if bindings_error == mem.Exhausted && loaded.memory_budget != 0usize { ret BudgetTooSmall }
        if bindings_error != ok { ret bindings_error }
        workers[worker_at].scale = 4usize
        workers[worker_at].share = largest_share
        workers[worker_at].fork_id = worker_at + 1usize
        workers[worker_at].window = worker_window(crew, worker_at, tail_bytes)
        // The first worker is set up and forked here, on the main thread; the others
        // set up and fork on their own threads (D402), their bindings kept for it.
        if worker_at == 0usize {
            // Under a budget, one worker's setup that does not fit its share is the
            // budget's failure, named, not an exhausted compiler (D1527).
            let setup_error = init_lower_worker(&workers[worker_at].arena, &workers[worker_at], checker, loaded, resolver, report, abi, hot, held, worker_bindings, builder, release, body_skip)
            if setup_error == mem.Exhausted && loaded.memory_budget != 0usize { ret BudgetTooSmall }
            if setup_error != ok { ret setup_error }
            let fork_error = worker_forked(&workers[0usize], &workers[0usize].arena, checker)
            if fork_error == mem.Exhausted && loaded.memory_budget != 0usize { ret BudgetTooSmall }
            if fork_error != ok { ret fork_error }
        } else {
            workers[worker_at].bindings = worker_bindings
            workers[worker_at].setup_pending = true
        }
        worker_cost = mem.stats(a).used - cost_before
        worker_at += 1usize
    }
    var filled = 0usize
    worker_at = 0usize
    while worker_at < worker_count {
        let first = filled
        module_at = 0usize
        while module_at < loaded.count {
            if owner[module_at] == worker_at {
                runs[filled] = module_at
                filled += 1usize
            }
            module_at += 1usize
        }
        if loaded.perturb {
            var low = first
            var high = filled
            while low + 1usize < high {
                high = high - 1usize
                let swap = runs[low]
                runs[low] = runs[high]
                runs[high] = swap
                low += 1usize
            }
        }
        workers[worker_at].modules = runs[first..filled]
        workers[worker_at].count = filled - first
        worker_at += 1usize
    }
    crew.count = worker_count
    loaded.workers_admitted = worker_count
    crew.on = true
    crew.setup = WorkerSetup { loaded: loaded, checker: checker, resolver: resolver, report: report, abi: abi, hot: hot, held: held, builder: builder, release: release, body_skip: body_skip }
    ret ok
}

// The generous worker (D325): whole-program pools, the program's arena, made when a
// worker first runs dry, taking over every module of each such worker.
fn crew_generous(a: *mem.Arena, crew: *Crew, loaded: *graph.Graph, checker: *check.Checker, resolver: *resolve.Resolver, report: *Sink, abi: codegen_x64.Abi, hot: *HotBuild, held: [][]const u8, bindings: []lower.Binding, program: *nir.Builder, body_skip: []bool) -> err {
    if crew.generous_made { ret ok }
    var blank: LowerWorker = zero
    crew.workers[LOWER_WORKERS] = blank
    let (generous_bindings, generous_bindings_error) = mem.alloc[lower.Binding](a, bindings.len)
    if generous_bindings_error != ok { ret generous_bindings_error }
    crew.workers[LOWER_WORKERS].scale = 1usize
    crew.workers[LOWER_WORKERS].share = loaded.total_bytes
    crew.workers[LOWER_WORKERS].fork_id = LOWER_WORKERS + 1usize
    try init_lower_worker(a, &crew.workers[LOWER_WORKERS], checker, loaded, resolver, report, abi, hot, held, generous_bindings, program, crew.release, body_skip)
    try worker_forked(&crew.workers[LOWER_WORKERS], a, checker)
    crew.generous_made = true
    ret ok
}

// The generous worker does one worker's modules over from the bodies (D326): the
// dry worker's tail is abandoned whole, and an instance's number depends only on its
// own module's order, so the redone modules come out the same.
fn crew_replace(a: *mem.Arena, crew: *Crew, worker_at: usize, in_sweep: bool, loaded: *graph.Graph, checker: *check.Checker, resolver: *resolve.Resolver, report: *Sink, abi: codegen_x64.Abi, hot: *HotBuild, held: [][]const u8, bindings: []lower.Binding, program: *nir.Builder, body_skip: []bool) -> err {
    try crew_generous(a, crew, loaded, checker, resolver, report, abi, hot, held, bindings, program, body_skip)
    let dry = &crew.workers[worker_at]
    let generous = &crew.workers[LOWER_WORKERS]
    dry.replaced = true
    dry.replaced_in_sweep = in_sweep
    generous.modules = dry.modules
    generous.count = dry.count
    generous.stopped = false
    generous.cursor = 0usize
    body_worker_run(generous, a, checker, 0usize)
    ret ok
}

fn crew_failure(report: *Sink, loaded: *graph.Graph, w: *LowerWorker) -> err {
    // A worker that stopped at the deadline (D422): the build is cancelled, not failed.
    if w.failure == Cancelled {
        // Inside a function (D540): the statement's tick found the deadline passed.
        if w.failed_lowering && w.checker.cancelled_in_function { ret cancel_build(report, "lowering, inside a function") }
        if w.failed_lowering && w.cancelled_inside { ret cancel_build(report, "lowering, between functions") }
        if w.failed_lowering { ret cancel_build(report, "lowering, between modules") }
        if w.checker.cancelled_in_function { ret cancel_build(report, "the body sweep, inside a function") }
        if w.cancelled_inside { ret cancel_build(report, "the body sweep, between functions") }
        ret cancel_build(report, "the body sweep, between modules")
    }
    // The injected fault (D435, H24): the build dies as a crash would, no image.
    if w.failure == ArtifactWriteFault {
        try emit_command_diagnostic(report, "E-CLI-9999", "an artifact write was made to fail by --fault-write: the build stops as a crash would, its staged file left and every published artifact whole; no image was written")
        try finish_report(report)
        os.exit(1i32)
        ret ok
    }
    if w.failed_lowering {
        var builder = &w.builder
        if w.failed_builder == 1usize { builder = &w.oracle }
        if w.failed_builder == 2usize { builder = &w.second }
        try print_lower_diagnostic(report, loaded, &w.checker, builder, w.failure)
    } else {
        if w.checker.diagnostic_count == 0usize {
            try print_check_diagnostic(report, loaded, &w.checker, w.failure)
        } else {
            var diagnostic_at = 0usize
            while diagnostic_at < w.checker.diagnostic_count {
                select_check_diagnostic(&w.checker, w.checker.diagnostics[diagnostic_at])
                try print_check_diagnostic(report, loaded, &w.checker, w.failure)
                diagnostic_at += 1usize
            }
        }
    }
    try finish_report(report)
    os.exit(1i32)
    ret ok
}

// The worker that failed on the program at the lowest module, if one did: its error
// is the build's. A worker that ran dry is not a failure.
fn crew_lowest_failure(crew: *Crew, loaded: *graph.Graph) -> (usize, bool) {
    var lowest_failure = loaded.count + 1usize
    var lowest_worker = 0usize
    var worker_at = 0usize
    while worker_at <= crew.count {
        var index = worker_at
        if worker_at == crew.count { index = generous_slot() }
        if (index != generous_slot() || crew.generous_made) && crew.workers[index].stopped && !ran_dry(&crew.workers[index]) {
            var failed = loaded.count
            if crew.workers[index].stopped_at < crew.workers[index].count { failed = crew.workers[index].modules[crew.workers[index].stopped_at] }
            if failed < lowest_failure {
                lowest_failure = failed
                lowest_worker = index
            }
        }
        worker_at += 1usize
    }
    ret (lowest_worker, lowest_failure <= loaded.count)
}

// The bodies of every module checked on the workers (D326), the first oracle with
// them in a release build, then each worker's instances; a worker that ran dry has
// its modules done over by the generous one.
fn crew_bodies(a: *mem.Arena, crew: *Crew, report: *Sink, loaded: *graph.Graph, checker: *check.Checker, resolver: *resolve.Resolver, abi: codegen_x64.Abi, hot: *HotBuild, held: [][]const u8, bindings: []lower.Binding, program: *nir.Builder, body_skip: []bool) -> err {
    var starts: [LOWER_WORKERS]BodyStart = zero
    var threads: [LOWER_WORKERS]os.Thread = zero
    var started: [LOWER_WORKERS]bool = zero
    let stack_bytes = graph.thread_stack(a, 16777216usize)
    var worker_at = 1usize
    while worker_at < crew.count {
        starts[worker_at].worker = &crew.workers[worker_at]
        starts[worker_at].program = checker
        starts[worker_at].setup = &crew.setup
        started[worker_at] = false
        let (thread, spawn_error) = os.thread_create[BodyStart](body_worker_entry, &starts[worker_at], stack_bytes)
        if spawn_error == ok {
            threads[worker_at] = thread
            started[worker_at] = true
        }
        worker_at += 1usize
    }
    if crew.count != 0usize { body_worker_run(&crew.workers[0usize], &crew.workers[0usize].arena, checker, 0usize) }
    // Every started worker is joined before returning; the first error is returned after.
    var join_error = ok
    worker_at = 1usize
    while worker_at < crew.count {
        if started[worker_at] {
            let joined = os.thread_join(threads[worker_at])
            if joined != ok && join_error == ok { join_error = joined }
        } else {
            starts[worker_at].worker = &crew.workers[worker_at]
            starts[worker_at].program = checker
            starts[worker_at].setup = &crew.setup
            body_worker_entry(&starts[worker_at])
        }
        worker_at += 1usize
    }
    if join_error != ok { ret join_error }
    worker_at = 0usize
    while worker_at < crew.count {
        if ran_dry(&crew.workers[worker_at]) { try crew_replace(a, crew, worker_at, true, loaded, checker, resolver, report, abi, hot, held, bindings, program, body_skip) }
        worker_at += 1usize
    }
    let (failed_worker, failed) = crew_lowest_failure(crew, loaded)
    if failed { ret crew_failure(report, loaded, &crew.workers[failed_worker]) }
    if report.timing {
        var line_storage: [512]u8 = zero
        var line = capture_sink(line_storage[..])
        try write_all(&line, "  workers, ms (bodies):")
        worker_at = 0usize
        while worker_at < crew.count {
            try write_all(&line, " ")
            try write_usize(&line, crew.workers[worker_at].body_ns / 1000000usize)
            worker_at += 1usize
        }
        try write_all(&line, "\n")
        try stderr_text(line_storage[..line.count])
    }
    ret ok
}

// What the driver learns after the bodies -- the program's error table -- given to
// every worker's checker, forked before it was known.
fn crew_errors(crew: *Crew, values: []usize, spellings: []str, count: usize) {
    var worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            crew.workers[worker_at].checker.error_values = values
            crew.workers[worker_at].checker.error_spellings = spellings
            crew.workers[worker_at].checker.error_count = count
        }
        worker_at += 1usize
    }
}

// (D5700) Every worker's kernel facts in every worker's checker and the program's,
// after the bodies: a launch's requirements are the kernel's, whoever checked it.
fn crew_kernel_facts(crew: *Crew, checker: *check.Checker) {
    var worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            check.adopt_kernel_facts(checker, &crew.workers[worker_at].checker)
        }
        worker_at += 1usize
    }
    worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            check.adopt_kernel_facts(&crew.workers[worker_at].checker, checker)
        }
        worker_at += 1usize
    }
}

// Every worker's entries in one table, worker-major, each worker's in its own module
// order: a cursor from a worker's offset walks its own entries as the sweep recorded
// them, and a search by key finds any worker's.
fn crew_gather(a: *mem.Arena, crew: *Crew, second: bool) -> err {
    var total = 0usize
    var worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            if second { total += crew.workers[worker_at].second_count } else { total += crew.workers[worker_at].first_count }
        }
        worker_at += 1usize
    }
    let (all, all_error) = mem.alloc[nir.InlineEntry](a, total + 1usize)
    if all_error != ok { ret all_error }
    var filled = 0usize
    worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            let w = &crew.workers[worker_at]
            var count = w.first_count
            if second { count = w.second_count }
            if !second { w.first_offset = filled }
            var at = 0usize
            while at < count {
                if second { all[filled] = w.second_entries[at] } else { all[filled] = w.first_entries[at] }
                filled += 1usize
                at += 1usize
            }
        }
        worker_at += 1usize
    }
    if second {
        crew.second_all = all
        crew.second_all_count = filled
    } else {
        crew.first_all = all
        crew.first_all_count = filled
    }
    ret ok
}

// The second oracle on the workers (D326): each lowers its own modules' first
// entries again against every worker's first oracle, and the program's builders are
// then given every worker's second entries.
fn crew_second_oracle(a: *mem.Arena, crew: *Crew, report: *Sink, loaded: *graph.Graph, checker: *check.Checker, resolver: *resolve.Resolver, abi: codegen_x64.Abi, hot: *HotBuild, held: [][]const u8, bindings: []lower.Binding, program: *nir.Builder, body_skip: []bool) -> err {
    try crew_gather(a, crew, false)
    var worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            crew.workers[worker_at].second.inline_entries = crew.first_all
            crew.workers[worker_at].second.inline_entry_count = crew.first_all_count
            crew.workers[worker_at].cursor = crew.workers[worker_at].first_offset
        }
        worker_at += 1usize
    }
    var threads: [LOWER_WORKERS]os.Thread = zero
    var started: [LOWER_WORKERS]bool = zero
    let stack_bytes = graph.thread_stack(a, 16777216usize)
    worker_at = 1usize
    while worker_at < crew.count {
        started[worker_at] = false
        if !crew.workers[worker_at].replaced {
            let (thread, spawn_error) = os.thread_create[LowerWorker](second_worker_entry, &crew.workers[worker_at], stack_bytes)
            if spawn_error == ok {
                threads[worker_at] = thread
                started[worker_at] = true
            }
        }
        worker_at += 1usize
    }
    if crew.count != 0usize && !crew.workers[0usize].replaced { second_worker_run(&crew.workers[0usize], 0usize) }
    var join_error = ok
    worker_at = 1usize
    while worker_at < crew.count {
        if started[worker_at] {
            let joined = os.thread_join(threads[worker_at])
            if joined != ok && join_error == ok { join_error = joined }
        } else {
            if !crew.workers[worker_at].replaced { second_worker_run(&crew.workers[worker_at], 0usize) }
        }
        worker_at += 1usize
    }
    if join_error != ok { ret join_error }
    // The generous worker's turn: the modules it took over in the sweep, whose first
    // entries are its own, in the order it made them; and those of any worker that
    // ran dry just now, whose bodies it checks over first and whose own first entries,
    // complete, it walks.
    var generous_cursor = 0usize
    if crew.generous_made { generous_cursor = crew.workers[LOWER_WORKERS].first_offset }
    worker_at = 0usize
    while worker_at < crew.count {
        let dry = ran_dry(&crew.workers[worker_at])
        if crew.workers[worker_at].replaced || dry {
            if dry { try crew_replace(a, crew, worker_at, false, loaded, checker, resolver, report, abi, hot, held, bindings, program, body_skip) }
            let generous = &crew.workers[LOWER_WORKERS]
            generous.modules = crew.workers[worker_at].modules
            generous.count = crew.workers[worker_at].count
            generous.cursor = crew.workers[worker_at].first_offset
            if crew.workers[worker_at].replaced_in_sweep { generous.cursor = generous_cursor }
            generous.second.inline_entries = crew.first_all
            generous.second.inline_entry_count = crew.first_all_count
            second_worker_run(generous, 0usize)
            if crew.workers[worker_at].replaced_in_sweep { generous_cursor = generous.cursor }
        }
        worker_at += 1usize
    }
    let (failed_worker, failed) = crew_lowest_failure(crew, loaded)
    if failed { ret crew_failure(report, loaded, &crew.workers[failed_worker]) }
    try crew_gather(a, crew, true)
    worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            crew.workers[worker_at].builder.has_oracle = true
            crew.workers[worker_at].builder.oracle = &crew.workers[worker_at].second
            crew.workers[worker_at].builder.oracle_signatures = &crew.workers[worker_at].second_signatures
            crew.workers[worker_at].builder.inline_entries = crew.second_all
            crew.workers[worker_at].builder.inline_entry_count = crew.second_all_count
        }
        worker_at += 1usize
    }
    if report.timing {
        var line_storage: [512]u8 = zero
        var line = capture_sink(line_storage[..])
        try write_all(&line, "  workers, ms (second oracle):")
        worker_at = 0usize
        while worker_at < crew.count {
            try write_all(&line, " ")
            try write_usize(&line, crew.workers[worker_at].second_ns / 1000000usize)
            worker_at += 1usize
        }
        try write_all(&line, "\n")
        try stderr_text(line_storage[..line.count])
    }
    ret ok
}

// The modules lowered, selected and written on the crew's workers (D325, D326), and
// the image linked from the artifacts.
fn crew_emit(a: *mem.Arena, crew: *Crew, report: *Sink, loaded: *graph.Graph, checker: *check.Checker, resolver: *resolve.Resolver, builder: *nir.Builder, bindings: []lower.Binding, lowered: []bool, abi: codegen_x64.Abi, hot: *HotBuild, held: [][]const u8, code: *Code, body_skip: []bool) -> err {
    var clear_at = 0usize
    while clear_at < loaded.count {
        lowered[clear_at] = false
        clear_at += 1usize
    }
    // (D1668) Before any lowering thread starts, timed for `--time`.
    let drops_started = nptest_now()
    if crew.drops { try begin_drops(a, crew, loaded, checker, builder, hot) }
    let drops_ns = nptest_now() - drops_started
    var starts: [LOWER_WORKERS]BodyStart = zero
    var threads: [LOWER_WORKERS]os.Thread = zero
    var started: [LOWER_WORKERS]bool = zero
    let stack_bytes = graph.thread_stack(a, 16777216usize)
    var worker_at = 1usize
    while worker_at < crew.count {
        started[worker_at] = false
        if !crew.workers[worker_at].replaced {
            starts[worker_at].worker = &crew.workers[worker_at]
            starts[worker_at].program = checker
            let (thread, spawn_error) = os.thread_create[BodyStart](lower_worker_entry, &starts[worker_at], stack_bytes)
            if spawn_error == ok {
                threads[worker_at] = thread
                started[worker_at] = true
            }
        }
        worker_at += 1usize
    }
    if crew.count != 0usize && !crew.workers[0usize].replaced { lower_worker_run(&crew.workers[0usize], &crew.workers[0usize].arena, checker, 0usize) }
    var join_error = ok
    worker_at = 1usize
    while worker_at < crew.count {
        if started[worker_at] {
            let joined = os.thread_join(threads[worker_at])
            if joined != ok && join_error == ok { join_error = joined }
        } else {
            if !crew.workers[worker_at].replaced { lower_worker_run(&crew.workers[worker_at], &crew.workers[worker_at].arena, checker, 0usize) }
        }
        worker_at += 1usize
    }
    if join_error != ok { ret join_error }
    let (failed_worker, failed) = crew_lowest_failure(crew, loaded)
    if failed { ret crew_failure(report, loaded, &crew.workers[failed_worker]) }
    // (D1667) The lowering's threads have joined: what runs from here runs alone.
    if crew.drops { loaded.drops_alone = true }
    // What the workers left: a worker replaced in an earlier phase has every module
    // lowered by the generous one, whose checker has them; one that ran dry now has
    // the rest of its modules lowered there, after their bodies are checked there.
    worker_at = 0usize
    while worker_at < crew.count {
        // A worker replaced in the body sweep keeps the stop it ran dry at, but the
        // generous one checked all its modules and lowers all of them (D1527: from
        // its first, where the stop had been taken as where lowering ran dry).
        let replaced_before = crew.workers[worker_at].replaced
        let dry = ran_dry(&crew.workers[worker_at]) && !replaced_before
        if replaced_before || dry {
            let generous = &crew.workers[LOWER_WORKERS]
            var from = 0usize
            if dry {
                from = crew.workers[worker_at].stopped_at
                try crew_generous(a, crew, loaded, checker, resolver, report, abi, hot, held, bindings, builder, body_skip)
                generous.builder.has_oracle = crew.workers[worker_at].builder.has_oracle
                generous.builder.oracle = &generous.second
                generous.builder.oracle_signatures = &generous.second_signatures
                generous.builder.inline_entries = crew.second_all
                generous.builder.inline_entry_count = crew.second_all_count
                generous.builder.device_entries = crew.workers[worker_at].builder.device_entries
                generous.builder.device_entry_count = crew.workers[worker_at].builder.device_entry_count
                generous.modules = crew.workers[worker_at].modules
                generous.count = crew.workers[worker_at].count
                generous.stopped = false
                body_worker_run(generous, a, checker, from)
                crew.workers[worker_at].replaced = true
            }
            generous.modules = crew.workers[worker_at].modules
            generous.count = crew.workers[worker_at].count
            generous.stopped = false
            lower_worker_run(generous, a, checker, from)
            if generous.stopped { ret crew_failure(report, loaded, generous) }
        }
        var done = 0usize
        while done < crew.workers[worker_at].count {
            if lower_wanted(&crew.workers[worker_at], crew.workers[worker_at].modules[done]) {
                lowered[crew.workers[worker_at].modules[done]] = true
                report.build.modules_lowered += 1usize
            }
            done += 1usize
        }
        report.build.bodies_checked += crew.workers[worker_at].bodies_checked
        report.build.functions_lowered += crew.workers[worker_at].functions_lowered
        report.build.functions_reused += crew.workers[worker_at].functions_reused
        report.build.allocation_sites += crew.workers[worker_at].allocation_sites
        report.regalloc_ns = report.regalloc_ns +% crew.workers[worker_at].report.regalloc_ns
        report.codegen_ns = report.codegen_ns +% crew.workers[worker_at].report.codegen_ns
        builder.instruction_total += crew.workers[worker_at].builder.instruction_total
        if crew.workers[worker_at].builder.instruction_peak > builder.instruction_peak { builder.instruction_peak = crew.workers[worker_at].builder.instruction_peak }
        worker_at += 1usize
    }
    if crew.generous_made {
        report.build.bodies_checked += crew.workers[LOWER_WORKERS].bodies_checked
        report.build.functions_lowered += crew.workers[LOWER_WORKERS].functions_lowered
        report.build.functions_reused += crew.workers[LOWER_WORKERS].functions_reused
        report.build.allocation_sites += crew.workers[LOWER_WORKERS].allocation_sites
        report.regalloc_ns = report.regalloc_ns +% crew.workers[LOWER_WORKERS].report.regalloc_ns
        report.codegen_ns = report.codegen_ns +% crew.workers[LOWER_WORKERS].report.codegen_ns
        builder.instruction_total += crew.workers[LOWER_WORKERS].builder.instruction_total
        if crew.workers[LOWER_WORKERS].builder.instruction_peak > builder.instruction_peak { builder.instruction_peak = crew.workers[LOWER_WORKERS].builder.instruction_peak }
    }
    report.arena_used = mem.stats(a).used
    try report_phase(report, "lower and codegen")
    // The lowering's explanations (D453): the instances' costs, in worker order.
    var cost_worker = 0usize
    while cost_worker < crew.count {
        try flush_explanations(report, &crew.workers[cost_worker].builder)
        cost_worker += 1usize
    }
    if crew.generous_made { try flush_explanations(report, &crew.workers[LOWER_WORKERS].builder) }
    if crew.count != 0usize && crew.workers[0usize].builder.explain { try explain_unavailable(report, crew.workers[0usize].builder.explain_json) }
    if report.timing {
        try stderr_text("  of which regalloc: ")
        try report_ms(report.regalloc_ns)
        try stderr_text("  of which codegen: ")
        try report_ms(report.codegen_ns)
        if crew.drops {
            try stderr_text("  of which settling the drops: ")
            try report_ms(drops_ns)
        }
        try report_count("nir instructions in all", builder.instruction_total)
        try report_count("nir instructions, largest module", builder.instruction_peak)
        // Each worker's wall time (D326): the phase is as long as its slowest worker.
        var workers_storage: [512]u8 = zero
        var workers_line = capture_sink(workers_storage[..])
        try write_all(&workers_line, "  workers, ms (lower/write):")
        worker_at = 0usize
        while worker_at < crew.count {
            try write_all(&workers_line, " ")
            try write_usize(&workers_line, crew.workers[worker_at].elapsed_ns / 1000000usize)
            try write_all(&workers_line, "(")
            try write_usize(&workers_line, crew.workers[worker_at].lower_ns / 1000000usize)
            try write_all(&workers_line, "/")
            try write_usize(&workers_line, crew.workers[worker_at].write_ns / 1000000usize)
            try write_all(&workers_line, ")")
            worker_at += 1usize
        }
        try write_all(&workers_line, "\n")
        try stderr_text(workers_storage[..workers_line.count])
        // Which workers ran dry, and so had their modules done over by the generous one.
        if crew.generous_made {
            var replaced = 0usize
            worker_at = 0usize
            while worker_at < crew.count {
                if crew.workers[worker_at].replaced { replaced += 1usize }
                worker_at += 1usize
            }
            try report_count("workers replaced by the generous one", replaced)
        }
    }
    // `emit-em-all` ends with the artifacts on disk: a program whose error tables collide,
    // or that has no `main`, still compiles to them, and only a link refuses it.
    if hot.saves { ret ok }
    if crew.drops { try release_fronts(loaded, lowered, crew, checker, resolver) }
    try link_hot_artifacts(a, report, loaded, builder, hot, held, code)
    report.arena_used = mem.stats(a).used
    try report_phase(report, "link from artifacts")
    // What the crew's arenas committed (D339), for `--stats`; and the bounds checks
    // the workers' lowerings proved away (D356).
    var touched_at = 0usize
    while touched_at < crew.count {
        loaded.worker_bytes += graph.arena_touched(&crew.workers[touched_at].arena)
        report.build.bounds_elided += crew.workers[touched_at].builder.bounds_elided + crew.workers[touched_at].oracle.bounds_elided
        report.build.snapshots_copied += crew.workers[touched_at].builder.snapshots_copied + crew.workers[touched_at].oracle.snapshots_copied
        report.build.snapshots_elided += crew.workers[touched_at].builder.snapshots_elided + crew.workers[touched_at].oracle.snapshots_elided
        report.build.values_allocated += crew.workers[touched_at].builder.values_allocated
        report.build.values_spilled += crew.workers[touched_at].builder.values_spilled
        report.build.functions_spilling += crew.workers[touched_at].builder.functions_spilling
        touched_at += 1usize
    }
    // The crew's windows once (D1670).
    if crew.window.on { loaded.worker_bytes += graph.arena_touched(&crew.window_arena) }
    ret ok
}

// (D1668) What the lowering may give back, settled on the main thread before a lowering
// thread starts and never changed after: each module's lowering worker, by the fork its
// checker reads as, and whether its block goes back once its artifact is written. A
// module declaring a generic function or aggregate is kept to the join, since any worker
// lowers an instance from its template. The inlined callees' body hashes are taken
// first, for a writer whose callee's module another worker has given back by then, and
// every checker lets go of what it held of the fronts.
fn begin_drops(a: *mem.Arena, crew: *Crew, loaded: *graph.Graph, checker: *check.Checker, builder: *nir.Builder, hot: *HotBuild) -> err {
    var worker_at = 0usize
    while worker_at < crew.count {
        var at = 0usize
        while at < crew.workers[worker_at].count {
            let module_index = crew.workers[worker_at].modules[at]
            loaded.modules[module_index].crew_owner = crew.workers[worker_at].fork_id
            loaded.modules[module_index].droppable = loaded.modules[module_index].front.cap != 0usize && !(hot.on && hot.keep[module_index])
            at += 1usize
        }
        worker_at += 1usize
    }
    var function_at = check.function_row(checker, 0usize)
    while function_at < checker.function_count {
        let declared_in = checker.functions[function_at].module_index
        if checker.functions[function_at].generic && declared_in < loaded.count { loaded.modules[declared_in].droppable = false }
        function_at = check.function_row(checker, function_at + 1usize)
    }
    var aggregate_at = 0usize
    while aggregate_at < checker.aggregate_count {
        let owning = checker.aggregates[aggregate_at].module_index
        if checker.aggregates[aggregate_at].generic && owning < loaded.count { loaded.modules[owning].droppable = false }
        aggregate_at += 1usize
    }
    // Every callee the lowering can copy in: the second oracle's entries, and what each
    // entry's own body copied (`emit_inlined_call`). A canonical declaration is at most
    // four bytes of length and one of text per byte of its module (`canonical_text`).
    let mark = mem.mark(a)
    let (storage, storage_error) = mem.alloc[u8](a, loaded.largest_bytes * 5usize + 65536usize)
    if storage_error != ok { ret storage_error }
    var scratch: binary.Buffer = zero
    try binary.init(&scratch, storage)
    var entry_at = 0usize
    while entry_at < crew.second_all_count {
        try prefill_one(crew, checker, loaded, builder, crew.second_all[entry_at].module_index, crew.second_all[entry_at].name, &scratch)
        entry_at += 1usize
    }
    // The device oracle's callees too (D4201): a kernel's module copies them into its
    // `K$spirv` and records them as body edges, long after their own module is given back.
    var device_at = 0usize
    while device_at < builder.device_entry_count {
        let device_entry = builder.device_entries[device_at]
        try prefill_one(crew, checker, loaded, builder, device_entry.module_index, device_entry.name, &scratch)
        if device_at == 0usize {
            var nested_at = 0usize
            while nested_at < device_entry.oracle.inlined_count {
                let nested = device_entry.oracle.inlined[nested_at]
                try prefill_one(crew, checker, loaded, builder, nested.callee_module, nested.name, &scratch)
                nested_at += 1usize
            }
        }
        device_at += 1usize
    }
    worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            var record_at = 0usize
            while record_at < crew.workers[worker_at].second.inlined_count {
                let record = crew.workers[worker_at].second.inlined[record_at]
                try prefill_one(crew, checker, loaded, builder, record.callee_module, record.name, &scratch)
                record_at += 1usize
            }
            check.forget_fronts(&crew.workers[worker_at].checker)
        }
        worker_at += 1usize
    }
    mem.reset(a, mark)
    check.forget_fronts(checker)
    loaded.drops_on = true
    ret ok
}

// (D1668) One callee's hash on the program's checker, copied into every worker's.
fn prefill_one(crew: *Crew, checker: *check.Checker, loaded: *graph.Graph, builder: *nir.Builder, module_index: usize, name: str, scratch: *binary.Buffer) -> err {
    let (index, filled, fill_error) = em.prefill_body_hash(checker, loaded, builder, module_index, name, scratch)
    if fill_error != ok { ret fill_error }
    if !filled { ret ok }
    var worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) {
            if index < crew.workers[worker_at].checker.body_hashes.len { crew.workers[worker_at].checker.body_hashes[index] = checker.body_hashes[index] }
        }
        worker_at += 1usize
    }
    ret ok
}

// (D1667) After the lowering nothing reads a lowered module's tokens or tree: the link
// reads artifacts, the manifest the digests the writer stored, `--stats` the counts
// `drop_front` took. Every checker and the resolver let go of what they held of them.
// (D1668) What is left by then is what was kept to the join: the templates' modules.
fn release_fronts(loaded: *graph.Graph, lowered: []bool, crew: *Crew, checker: *check.Checker, resolver: *resolve.Resolver) -> err {
    var module_at = 0usize
    while module_at < loaded.count {
        if lowered[module_at] { try graph.drop_front(loaded, module_at) }
        module_at += 1usize
    }
    check.forget_fronts(checker)
    var worker_at = 0usize
    while worker_at <= generous_slot() {
        if worker_at < crew.count || (worker_at == generous_slot() && crew.generous_made) { check.forget_fronts(&crew.workers[worker_at].checker) }
        worker_at += 1usize
    }
    resolver.has_tokens_module = false
    resolver.tokens = resolver.tokens[0usize..0usize]
    resolver.token_count = 0usize
    ret ok
}

// The executable path without a crew (D325): the bodies were checked on the main
// thread, so the workers are made now, fork from the finished checker, and lower.
fn emit_per_module(a: *mem.Arena, report: *Sink, loaded: *graph.Graph, checker: *check.Checker, resolver: *resolve.Resolver, builder: *nir.Builder, bindings: []lower.Binding, lowered: []bool, abi: codegen_x64.Abi, hot: *HotBuild, held: [][]const u8, code: *Code) -> err {
    var crew: Crew = zero
    // Every module's bodies are checked already: none is wanted here.
    let (all_skip, all_skip_error) = mem.alloc[bool](a, loaded.count + 1usize)
    if all_skip_error != ok { ret all_skip_error }
    var skip_at = 0usize
    while skip_at < all_skip.len {
        all_skip[skip_at] = true
        skip_at += 1usize
    }
    try crew_begin(a, &crew, report, loaded, checker, resolver, builder, bindings, abi, hot, held, false, all_skip)
    ret crew_emit(a, &crew, report, loaded, checker, resolver, builder, bindings, lowered, abi, hot, held, code, all_skip)
}

// A failure that reaches the top (D344, H10): the arena or a table full, or an
// internal failure, is reported as a diagnostic with a registered code -- as a record
// under `--json`, so the stream still ends in its result -- rather than as the bare
// `error: <name>` line the runtime prints for an escaped error. A resource limit is
// the registry's E-TYPE-9999 and exits 1, as the pools' limit does; anything else is
// an internal failure, E-TOOL-9999, exit 2. Deterministic either way: the same input
// on the same machine ends the same way.

// The query commands' shared pipeline (D362): the program loaded, resolved and
// checked with the checker's explain table open, then the command's writer.
// `kind` is 1 for `explain-file`, 2 for `context-file --symbol`, 3 for `uses-file`,
// 4 for `plan-rename-file`, 5 for `context-file --module` (D397), 6 for
// `plan-add-parameter-file` (D406), 7 for `query-batch` (D409), 8 for
// `plan-replace-expression-file` (D414), 9 for `plan-change-signature-file` (D415), 10
// for `test-impact-file` (D423).
// The stream's `command` per query kind (D520), as each query's header names it.
// The query's header, held until a record needs it (D521): the query's own writer
// puts its header out itself, so the held one is dropped before it runs.
fn hold_query_header(a: *mem.Arena, report: *Sink, kind: usize) -> err {
    ret hold_header_named(a, report, query_command_name(kind))
}

fn hold_header_named(a: *mem.Arena, report: *Sink, name: str) -> err {
    let (storage, storage_error) = mem.alloc[u8](a, 256usize)
    if storage_error != ok { ret storage_error }
    var at = tool.nptest_copy(storage[..], 0usize, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"")
    at = tool.nptest_copy(storage[..], at, name)
    at = tool.nptest_copy(storage[..], at, "\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    report.pending_header = storage[0usize..at]
    ret ok
}

fn query_command_name(kind: usize) -> str {
    if kind == 2usize || kind == 5usize { ret "context" }
    if kind == 3usize { ret "uses" }
    if kind == 4usize { ret "plan-rename" }
    if kind == 6usize { ret "plan-add-parameter" }
    if kind == 8usize { ret "plan-replace-expression" }
    if kind == 9usize { ret "plan-change-signature" }
    if kind == 10usize { ret "test-impact" }
    if kind == 7usize { ret "query-batch" }
    ret "explain"
}

fn is_context_spelling(spelling: str) -> bool {
    if same(spelling, "context") { ret true }
    ret same(spelling, "context-file")
}

// The named form of the `context-file` flags (T078): `PATH ROOT ARCH OS` first, then
// `--json`, `--symbol NAME` or `--module NAME`, and the page flags `--budget N`,
// `--bytes N`, `--cursor N`, `--unchecked`, in any order. The result is the order
// `query_file` reads. A flag in none of those spellings is E-CLI-9999 exit 2, naming it.
fn context_arguments(a: *mem.Arena, args: []str) -> ([]str, err) {
    var empty: []str = zero
    if args.len < 7usize { ret (empty, QueryUsage) }
    var subject_flag = ""
    var subject = ""
    var at = 6usize
    let (extras, extra_error) = mem.alloc[str](a, args.len)
    if extra_error != ok { ret (empty, extra_error) }
    var extra_count = 0usize
    while at < args.len {
        if same(args[at], "--json") {
            at += 1usize
        } else {
            if same(args[at], "--symbol") || same(args[at], "--module") {
                if at + 1usize >= args.len || subject_flag.len != 0usize { ret (empty, QueryUsage) }
                if args[at + 1usize].len == 0usize { ret (empty, QueryUsage) }
                subject_flag = args[at]
                subject = args[at + 1usize]
                at += 2usize
            } else {
                if same(args[at], "--budget") || same(args[at], "--bytes") || same(args[at], "--cursor") {
                    if at + 1usize >= args.len || !decimal_ok(args[at + 1usize]) { ret (empty, QueryUsage) }
                    extras[extra_count] = args[at]
                    extras[extra_count + 1usize] = args[at + 1usize]
                    extra_count += 2usize
                    at += 2usize
                } else {
                    if same(args[at], "--unchecked") {
                        extras[extra_count] = args[at]
                        extra_count += 1usize
                        at += 1usize
                    } else {
                        let shown_start: err = stderr_text("error[E-CLI-9999]: unknown flag `")
                        let shown_flag: err = stderr_text(args[at])
                        let shown_end: err = stderr_text("`\n")
                        os.exit(2i32)
                        ret (empty, ok)
                    }
                }
            }
        }
    }
    if subject_flag.len == 0usize { ret (empty, QueryUsage) }
    let (normalized, normalized_error) = mem.alloc[str](a, 9usize + extra_count)
    if normalized_error != ok { ret (empty, normalized_error) }
    var copy = 0usize
    while copy < 6usize {
        normalized[copy] = args[copy]
        copy += 1usize
    }
    normalized[6usize] = "--json"
    normalized[7usize] = subject_flag
    normalized[8usize] = subject
    copy = 0usize
    while copy < extra_count {
        normalized[9usize + copy] = extras[copy]
        copy += 1usize
    }
    ret (normalized[0usize..9usize + extra_count], ok)
}

fn query_file(a: *mem.Arena, report: *Sink, args: []str, kind: usize) -> err {
    var loaded: graph.Graph = zero
    try init_cli_graph(a, &loaded)
    // The stream from the load on (D521, H18): a module that does not parse, or a
    // name that does not resolve, is a record under the query's header, exit 1.
    report.json = true
    report.file = os.stdout()
    try hold_query_header(a, report, kind)
    // An editor's buffers in place of files (D524, H15): `--overlay PATH=FILE` after
    // the query's own arguments, as a build takes them (D502).
    try load_overlays(a, args, &loaded)
    let load_error = load_graph(a, report, &loaded, args[2usize], args[3usize], args[4usize], args[5usize])
    if load_error != ok {
        if load_error == mem.Exhausted { ret exhausted_diagnostic(report) }
        try emit_command_diagnostic(report, "E-CLI-9999", "the operand cannot be read as a module")
        try finish_report(report)
        os.exit(2i32)
        ret ok
    }
    // The operand's map, for what a generator owns (D512): read quietly, since a
    // query's stream begins with its own header.
    if loaded.count != 0usize {
        report.map_quiet = true
        try load_source_map(a, report, args[2usize], loaded.modules[0usize].text)
        note_owned_ranges(report, &loaded, 0usize)
        if kind == 4usize || kind == 6usize || kind == 7usize || kind == 8usize || kind == 9usize { try note_dependency_owned_ranges(a, &loaded) }
    }
    var resolver: resolve.Resolver = zero
    try init_cli_resolver(a, &resolver, &loaded, report)
    let resolve_error = resolve.collect(&resolver, &loaded)
    if resolve_error != ok {
        try print_resolve_diagnostic(report, &loaded, &resolver, resolve_error)
        try finish_report(report)
        os.exit(1i32)
        ret ok
    }
    var checker: check.Checker = zero
    try init_cli_checker(a, &checker, &loaded, report)
    checker.arena = a
    // Sized for a program's field accesses too (D420): the compiler's own are past
    // sixty thousand, and an overflow makes every answer incomplete.
    let (explains, explains_error) = mem.alloc[check.Explain](a, 524288usize)
    if explains_error != ok { ret explains_error }
    checker.explains = explains
    // (D1554, C053, H08) A context page goes on past a body that fails, so a
    // function that does check can still be answered for.
    var check_error = ok
    var failed: []bool = zero
    if kind == 2usize {
        let (failed_storage, failed_error) = mem.alloc[bool](a, checker.functions.len)
        if failed_error != ok { ret failed_error }
        // An allocation is not cleared: nothing has failed yet.
        var clearing = 0usize
        while clearing < failed_storage.len {
            failed_storage[clearing] = false
            clearing += 1usize
        }
        failed = failed_storage
        check_error = check.run_partial(&checker, &resolver, &loaded, failed)
    } else {
        check_error = check.run(&checker, &resolver, &loaded)
    }
    if check_error != ok && kind == 2usize && check_error != mem.Exhausted {
        let partial_error = partial_context(a, report, &checker, &loaded, args, failed, check_error)
        if partial_error != tool.NotChecked {
            if partial_error != ok { ret partial_error }
            os.exit(1i32)
            ret ok
        }
    }
    if check_error != ok {
        // `explain-file` over a program that does not check (D430, H06): the stream
        // still -- what the checker decided before it stopped, the dispatch that found
        // nothing with why, then the diagnostic and a result of exit 1.
        if kind == 1usize {
            try tool.explain_json(a, &checker, &loaded, true)
            var stream = json_sink()
            try print_check_diagnostic(&stream, &loaded, &checker, check_error)
            try finish_report(&stream)
            os.exit(1i32)
            ret ok
        }
        // Every other query over a program that does not check (D520, H08, H18): the
        // stream still -- its header, the diagnostic, a result of exit 1 -- where a
        // harness reading JSON had found the diagnostic as text on stderr and nothing
        // on stdout. The batch too (D523): one stream under `query-batch`, since no
        // line of it can be answered.
        try print_check_diagnostic(report, &loaded, &checker, check_error)
        try finish_report(report)
        os.exit(1i32)
        ret ok
    }
    // Checked: the query writes its own header, and the held one is dropped.
    report.pending_header = ""
    report.json = false
    report.file = os.stderr()
    var target_storage: [64]u8 = zero
    var target_at = tool.nptest_copy(target_storage[..], 0usize, args[4usize])
    target_storage[target_at] = 45u8
    target_at = tool.nptest_copy(target_storage[..], target_at + 1usize, args[5usize])
    let target_text = target_storage[0usize..target_at]
    var query_error = ok
    if kind == 1usize { query_error = tool.explain_json(a, &checker, &loaded, false) }
    if kind == 2usize || kind == 5usize {
        var budget = 64usize
        var byte_budget = 0usize
        var cursor = 0usize
        var checks = "retained"
        var flag_at = 9usize
        while flag_at < args.len {
            // The whole-image boundary as context (D555, H27): unlike the page and
            // overlay flags, `--unchecked` stands alone and may appear among them.
            if same(args[flag_at], "--unchecked") {
                checks = "off"
                flag_at += 1usize
            } else {
                if flag_at + 1usize >= args.len { break }
                if same(args[flag_at], "--budget") && decimal_ok(args[flag_at + 1usize]) { budget = decimal_value(args[flag_at + 1usize]) }
                // `--bytes N` (D400, H08): a budget in serialized bytes beside the record budget.
                if same(args[flag_at], "--bytes") && decimal_ok(args[flag_at + 1usize]) { byte_budget = decimal_value(args[flag_at + 1usize]) }
                if same(args[flag_at], "--cursor") && decimal_ok(args[flag_at + 1usize]) { cursor = decimal_value(args[flag_at + 1usize]) }
                flag_at += 2usize
            }
        }
        if kind == 2usize { query_error = tool.context_json(a, &checker, &loaded, args[8usize], budget, byte_budget, cursor, target_text, checks) }
        // The catalogue (D397): every function of a module, contract facts alone.
        if kind == 5usize { query_error = tool.catalog_json(a, &checker, &loaded, args[8usize], budget, byte_budget, cursor, target_text, checks) }
    }
    if kind == 3usize { query_error = tool.uses_json(a, &checker, &loaded, args[8usize]) }
    if kind == 4usize { query_error = tool.plan_rename_json(a, &checker, &loaded, args[8usize], args[10usize]) }
    if kind == 6usize {
        var argument = args[12usize]
        var overrides = ""
        if same(args[11usize], "--arguments") {
            // The file of per-call arguments (D455): the `*` line is the default.
            let (overrides_text, overrides_error) = source.load(a, args[12usize])
            if overrides_error != ok { ret overrides_error }
            overrides = overrides_text
            argument = ""
        }
        query_error = tool.plan_parameter_json(a, &checker, &loaded, args[8usize], args[10usize], argument, overrides)
    }
    // The batch (D409, H16): one program loaded, resolved and checked, and every
    // line of the batch file answered from it as its own stream, in order.
    if kind == 7usize {
        let batch_checks = image_checks_after(args, 9usize)
        query_error = query_batch(a, &checker, &loaded, args, target_text, batch_checks)
    }
    if kind == 8usize { query_error = tool.plan_replace_json(a, &checker, &loaded, args[8usize], args[10usize]) }
    if kind == 9usize { query_error = tool.plan_signature_json(a, &checker, &loaded, args[8usize], args[10usize]) }
    if kind == 10usize { query_error = tool.impact_json(a, &checker, &loaded, args[8usize], args.len >= 10usize && same(args[9usize], "--why")) }
    // A refused query's stream said exit 2, and so does the process (D406).
    if query_error == tool.Refused {
        os.exit(2i32)
        ret ok
    }
    if query_error != ok { ret query_error }
    os.exit(0i32)
    ret ok
}

// `query-batch PATH ROOT ARCH OS --json --batch FILE [--unchecked]` (D409, D556,
// H16/H27): the batch file --
// `-` for standard input -- holds one query per line, words separated by spaces:
// `context SYMBOL [BUDGET [BYTES [CURSOR]]]`, `catalog MODULE [BUDGET [BYTES [CURSOR]]]`,
// `uses SYMBOL`, `signature SYMBOL ORDER` (D562), `memory` (D410: the arena's use and capacity, for a harness
// that watches what a batch retains). Each line's answer is a whole stream (header to result), written in
// the line's order, so a harness splits the output at the headers; a blank line is
// passed over, a line no query reads gets a diagnostic stream of its own. A refused
// query or an unreadable line makes the process exit 2 once every line is answered.
fn query_batch(a: *mem.Arena, base_checker: *check.Checker, base_loaded: *graph.Graph, args: []str, target_text: str, checks: str) -> err {
    // The checked graph and checker are the reusable snapshot. The batch input is
    // session storage; each line after it is temporary request storage (D558, H16).
    let snapshot_used = mem.stats(a).used
    let batch_path = args[8usize]
    // (D1526) The snapshot slots, session storage: slot 0 is the base, pinned.
    let (slots, slots_error) = mem.alloc[BatchSnapshot](a, BATCH_SLOTS)
    if slots_error != ok { ret slots_error }
    var slot_at = 0usize
    while slot_at < slots.len {
        var empty_slot: BatchSnapshot = zero
        slots[slot_at] = empty_slot
        slot_at += 1usize
    }
    slots[0usize].valid = true
    slots[0usize].pinned = true
    var session: BatchSession = zero
    session.slots = slots
    session.budget = 2usize
    session.base_loaded = base_loaded
    session.base_checker = base_checker
    var batch = ""
    if same(batch_path, "-") {
        let (from_stdin, stdin_error) = source.load_stdin(a)
        if stdin_error != ok { ret stdin_error }
        batch = from_stdin
    } else {
        let (from_file, file_error) = source.load(a, batch_path)
        if file_error != ok { ret file_error }
        batch = from_file
    }
    let session_used = mem.stats(a).used
    var request_peak = 0usize
    var queries_completed = 0usize
    var refused = false
    var line_start = 0usize
    while line_start < batch.len {
        var line_end = line_start
        while line_end < batch.len && batch[line_end] != 10u8 { line_end += 1usize }
        var line = batch[line_start..line_end]
        if line.len != 0usize && line[line.len - 1usize] == 13u8 { line = line[0usize..line.len - 1usize] }
        line_start = line_end + 1usize
        if line.len == 0usize { continue }
        // The words: the query, its subject, up to three numbers.
        var words: [5]str = zero
        var word_count = 0usize
        var at = 0usize
        while at < line.len && word_count < 5usize {
            while at < line.len && line[at] == 32u8 { at += 1usize }
            let word_start = at
            while at < line.len && line[at] != 32u8 { at += 1usize }
            if at > word_start {
                words[word_count] = line[word_start..at]
                word_count += 1usize
            }
        }
        var budget = 64usize
        var byte_budget = 0usize
        var cursor = 0usize
        if word_count > 2usize && decimal_ok(words[2usize]) { budget = decimal_value(words[2usize]) }
        if word_count > 3usize && decimal_ok(words[3usize]) { byte_budget = decimal_value(words[3usize]) }
        if word_count > 4usize && decimal_ok(words[4usize]) { cursor = decimal_value(words[4usize]) }
        var line_error = ok
        var known = false
        var query = false
        // A request arena of its own (D410, H16): what a query allocates -- its
        // output storage, its site tables -- is given back when the line is answered,
        // so a batch of a thousand lines holds what one line holds. The snapshot --
        // the graph, the resolver, the checker and its explain table -- lies below the
        // mark and stays.
        let request_mark = mem.mark(a)
        if word_count >= 1usize && same(words[0usize], "memory") {
            known = true
            line_error = tool.batch_memory(a, snapshot_used, session_used, request_peak, queries_completed)
        }
        if word_count >= 1usize && !known {
            let (snapshot_line, snapshot_error) = batch_snapshot_line(a, &session, args, words[0usize..word_count])
            if snapshot_line {
                known = true
                line_error = snapshot_error
            }
        }
        // The current snapshot, taken after any line that moved it.
        let checker = batch_checker(&session)
        let loaded = batch_loaded(&session)
        if word_count >= 2usize && same(words[0usize], "context") {
            known = true
            query = true
            line_error = tool.context_json(a, checker, loaded, words[1usize], budget, byte_budget, cursor, target_text, checks)
        }
        if word_count >= 2usize && same(words[0usize], "catalog") {
            known = true
            query = true
            line_error = tool.catalog_json(a, checker, loaded, words[1usize], budget, byte_budget, cursor, target_text, checks)
        }
        if word_count >= 2usize && same(words[0usize], "uses") {
            known = true
            query = true
            line_error = tool.uses_json(a, checker, loaded, words[1usize])
        }
        if word_count == 3usize && same(words[0usize], "signature") {
            known = true
            query = true
            line_error = tool.plan_signature_json(a, checker, loaded, words[1usize], words[2usize])
        }
        if !known {
            try tool.batch_line_refused(a, line)
            line_error = tool.Refused
        }
        let request_end = mem.stats(a).used
        if request_end > session_used && request_end - session_used > request_peak {
            request_peak = request_end - session_used
        }
        mem.reset(a, request_mark)
        if query && line_error == ok { queries_completed += 1usize }
        if line_error == tool.Refused { refused = true } else { if line_error != ok { ret line_error } }
    }
    if refused { ret tool.Refused }
    ret ok
}

// (D1526, H16) A batch's snapshots: the base one query-batch checked, and up to
// `budget - 1` more, each the program under one set of edits, checked into an arena
// of its own. `edit PATH FILE` and `revert PATH` move the batch to the snapshot of
// the edited set, found in a slot when one holds exactly that set (a hit) or checked
// into a slot (a miss) -- a free one, else the least recently used one not pinned,
// whose arena is reset (an eviction). `pin` and `unpin` hold or
// release the current snapshot; `use KEY` goes back to a snapshot by its key, and a
// key that was evicted is refused as stale. `snapshots` reports the slots. A queried
// snapshot is always the current one, so no query outlives its storage.
const BATCH_SLOTS: usize = 8usize
const BATCH_EDITS: usize = 16usize

type BatchSnapshot = struct {
    arena: mem.Arena,
    has_arena: bool,
    loaded: graph.Graph,
    resolver: resolve.Resolver,
    checker: check.Checker,
    valid: bool,
    pinned: bool,
    used_at: usize,
    key: usize,
    // The edits it was checked under, in its own arena.
    edit_paths: [BATCH_EDITS]str,
    edit_texts: [BATCH_EDITS]str,
    edit_count: usize,
}

type BatchSession = struct {
    slots: []BatchSnapshot,
    budget: usize,
    current: usize,
    tick: usize,
    hits: usize,
    misses: usize,
    evictions: usize,
    base_loaded: *graph.Graph,
    base_checker: *check.Checker,
}

// The key of an edit set: its paths and texts hashed, order-free. A candidate only:
// a hit is proved by comparing the texts (H15).
fn edit_set_key(paths: []str, texts: []str) -> usize {
    var key = 0usize
    var at = 0usize
    while at < paths.len {
        let (path_hash, path_error) = artifact_hash.xxhash64(paths[at])
        let (text_hash, text_error) = artifact_hash.xxhash64(texts[at])
        key = key +% ((path_hash *% 1099511628211usize) ^ text_hash)
        at += 1usize
    }
    ret key
}

fn same_edit_set(slot: *BatchSnapshot, paths: []str, texts: []str) -> bool {
    if slot.edit_count != paths.len { ret false }
    var at = 0usize
    while at < paths.len {
        var found = false
        var scan = 0usize
        while scan < slot.edit_count {
            if same(slot.edit_paths[scan], paths[at]) && same(slot.edit_texts[scan], texts[at]) { found = true }
            scan += 1usize
        }
        if !found { ret false }
        at += 1usize
    }
    ret true
}

// The slot of the current snapshot's edit set changed at `path`: `text` in place of
// the old, or the path dropped when `text` is empty and `drop` is set; checked into
// a slot on a miss. The index of the slot, and whether there was one to use.
fn batch_move(a: *mem.Arena, session: *BatchSession, args: []str, path: str, text: str, drop: bool) -> (usize, bool, err) {
    var paths: [BATCH_EDITS]str = zero
    var texts: [BATCH_EDITS]str = zero
    var count = 0usize
    let from = session.slots[session.current]
    var at = 0usize
    while at < from.edit_count {
        if !same(from.edit_paths[at], path) {
            paths[count] = from.edit_paths[at]
            texts[count] = from.edit_texts[at]
            count += 1usize
        }
        at += 1usize
    }
    if !drop {
        if count == paths.len { ret (0usize, false, ok) }
        paths[count] = path
        texts[count] = text
        count += 1usize
    }
    session.tick += 1usize
    // The base snapshot is the empty set.
    if count == 0usize {
        session.hits += 1usize
        session.slots[0usize].used_at = session.tick
        ret (0usize, true, ok)
    }
    let key = edit_set_key(paths[0usize..count], texts[0usize..count])
    var slot_at = 1usize
    while slot_at < session.budget {
        if session.slots[slot_at].valid && session.slots[slot_at].key == key && same_edit_set(&session.slots[slot_at], paths[0usize..count], texts[0usize..count]) {
            session.hits += 1usize
            session.slots[slot_at].used_at = session.tick
            ret (slot_at, true, ok)
        }
        slot_at += 1usize
    }
    // A miss: a free slot, else the least recently used one neither pinned nor
    // current, else the current one when it is not pinned -- the batch is leaving it,
    // and no query is open across lines.
    var chosen = session.budget
    slot_at = 1usize
    while slot_at < session.budget {
        if !session.slots[slot_at].valid && chosen == session.budget { chosen = slot_at }
        slot_at += 1usize
    }
    if chosen == session.budget {
        slot_at = 1usize
        while slot_at < session.budget {
            let candidate = session.slots[slot_at]
            if !candidate.pinned && slot_at != session.current && (chosen == session.budget || candidate.used_at < session.slots[chosen].used_at) { chosen = slot_at }
            slot_at += 1usize
        }
        if chosen == session.budget && session.current != 0usize && !session.slots[session.current].pinned { chosen = session.current }
        if chosen == session.budget { ret (0usize, false, ok) }
        session.evictions += 1usize
    }
    session.misses += 1usize
    var command = "edit"
    if drop { command = "revert" }
    let check_error = batch_check(a, &session.slots[chosen], args, paths[0usize..count], texts[0usize..count], command)
    // An edit that does not check makes no snapshot (H16). When it took the current
    // slot, the batch is back at the base snapshot, which is always there.
    if check_error != ok {
        if chosen == session.current { session.current = 0usize }
        ret (chosen, false, check_error)
    }
    session.slots[chosen].key = key
    session.slots[chosen].used_at = session.tick
    ret (chosen, true, ok)
}

// The program under the edits, checked into the slot's own arena, reset first. A
// program that does not check leaves the slot empty: no snapshot stands for it.
fn batch_check(a: *mem.Arena, slot: *BatchSnapshot, args: []str, paths: []str, texts: []str, command: str) -> err {
    slot.valid = false
    slot.pinned = false
    if !slot.has_arena {
        let (arena, arena_error) = graph.reserved_arena(a)
        if arena_error != ok { ret arena_error }
        slot.arena = arena
        slot.has_arena = true
    }
    let sa = &slot.arena
    mem.reset(sa, 0usize)
    var no_graph: graph.Graph = zero
    slot.loaded = no_graph
    var no_resolver: resolve.Resolver = zero
    slot.resolver = no_resolver
    var no_checker: check.Checker = zero
    slot.checker = no_checker
    slot.edit_count = 0usize
    var at = 0usize
    while at < paths.len {
        let (path_copy, path_error) = copy_text(sa, paths[at])
        if path_error != ok { ret path_error }
        let (text_copy, text_error) = copy_text(sa, texts[at])
        if text_error != ok { ret text_error }
        slot.edit_paths[at] = path_copy
        slot.edit_texts[at] = text_copy
        at += 1usize
    }
    slot.edit_count = paths.len
    var report = json_sink()
    try hold_header_named(sa, &report, command)
    try init_cli_graph(sa, &slot.loaded)
    try load_overlays(sa, args, &slot.loaded)
    at = 0usize
    while at < slot.edit_count {
        if slot.loaded.overlay_count == slot.loaded.overlay_paths.len { ret tool_usage() }
        slot.loaded.overlay_paths[slot.loaded.overlay_count] = slot.edit_paths[at]
        slot.loaded.overlay_texts[slot.loaded.overlay_count] = slot.edit_texts[at]
        slot.loaded.overlay_count += 1usize
        at += 1usize
    }
    try load_graph(sa, &report, &slot.loaded, args[2usize], args[3usize], args[4usize], args[5usize])
    try init_cli_resolver(sa, &slot.resolver, &slot.loaded, &report)
    let resolve_error = resolve.collect(&slot.resolver, &slot.loaded)
    if resolve_error != ok {
        try print_resolve_diagnostic(&report, &slot.loaded, &slot.resolver, resolve_error)
        try finish_report(&report)
        ret tool.Refused
    }
    try init_cli_checker(sa, &slot.checker, &slot.loaded, &report)
    slot.checker.arena = sa
    let (explains, explains_error) = mem.alloc[check.Explain](sa, 524288usize)
    if explains_error != ok { ret explains_error }
    slot.checker.explains = explains
    let check_error = check.run(&slot.checker, &slot.resolver, &slot.loaded)
    if check_error != ok {
        try print_check_diagnostic(&report, &slot.loaded, &slot.checker, check_error)
        try finish_report(&report)
        ret tool.Refused
    }
    slot.valid = true
    ret ok
}

fn copy_text(a: *mem.Arena, text: str) -> (str, err) {
    let (bytes, bytes_error) = mem.alloc[u8](a, text.len + 1usize)
    if bytes_error != ok { ret ("", bytes_error) }
    let copied = nptest_append(bytes, 0usize, text)
    ret (bytes[0usize..copied], ok)
}

// The batch's current program, as the queries read it.
fn batch_loaded(session: *BatchSession) -> *graph.Graph {
    if session.current == 0usize { ret session.base_loaded }
    ret &session.slots[session.current].loaded
}

fn batch_checker(session: *BatchSession) -> *check.Checker {
    if session.current == 0usize { ret session.base_checker }
    ret &session.slots[session.current].checker
}

// A snapshot line's answer: one stream, `snapshot` records none, the result data
// the current key, the slots and the counts.
fn batch_snapshot_result(session: *BatchSession, command: str, ok_line: bool, reason: str) -> err {
    var out = json_sink()
    try write_all(&out, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"")
    try write_all(&out, command)
    try write_all(&out, "\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
    if !ok_line {
        try emit_command_diagnostic(&out, "E-TOOL-0003", reason)
        ret write_all(&out, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
    }
    try write_all(&out, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"snapshot\":\"")
    try write_hex16(&out, session.slots[session.current].key)
    try write_all(&out, "\",\"pinned\":")
    if session.slots[session.current].pinned { try write_all(&out, "true") } else { try write_all(&out, "false") }
    try write_all(&out, ",\"budget\":")
    try write_usize(&out, session.budget)
    var live = 0usize
    var pinned = 0usize
    var arena_used = 0usize
    var at = 0usize
    while at < session.budget {
        if session.slots[at].valid { live += 1usize }
        if session.slots[at].valid && session.slots[at].pinned { pinned += 1usize }
        if at != 0usize && session.slots[at].has_arena { arena_used += mem.stats(&session.slots[at].arena).used }
        at += 1usize
    }
    try write_all(&out, ",\"live\":")
    try write_usize(&out, live)
    try write_all(&out, ",\"pinned_count\":")
    try write_usize(&out, pinned)
    try write_all(&out, ",\"hits\":")
    try write_usize(&out, session.hits)
    try write_all(&out, ",\"misses\":")
    try write_usize(&out, session.misses)
    try write_all(&out, ",\"evictions\":")
    try write_usize(&out, session.evictions)
    try write_all(&out, ",\"snapshot_arena_used\":")
    try write_usize(&out, arena_used)
    ret write_all(&out, "}}\n")
}

fn write_hex16(out: *Sink, value: usize) -> err {
    let digits = "0123456789abcdef"
    var text: [16]u8 = zero
    var at = 0usize
    while at < 16usize {
        text[at] = digits[(value >> ((15usize - at) * 4usize)) & 15usize]
        at += 1usize
    }
    ret write_all(out, text[..])
}

// `edit`, `revert`, `pin`, `unpin`, `use`, `budget` and `snapshots` lines.
fn batch_snapshot_line(a: *mem.Arena, session: *BatchSession, args: []str, words: []str) -> (bool, err) {
    let verb = words[0usize]
    if same(verb, "snapshots") && words.len == 1usize { ret (true, batch_snapshot_result(session, "snapshots", true, "")) }
    if same(verb, "pin") && words.len == 1usize {
        session.slots[session.current].pinned = true
        ret (true, batch_snapshot_result(session, "pin", true, ""))
    }
    if same(verb, "unpin") && words.len == 1usize {
        // The base snapshot is the batch's own and stays pinned.
        if session.current != 0usize { session.slots[session.current].pinned = false }
        ret (true, batch_snapshot_result(session, "unpin", true, ""))
    }
    if same(verb, "budget") && words.len == 2usize && decimal_ok(words[1usize]) {
        let asked = decimal_value(words[1usize])
        if asked < 1usize || asked > BATCH_SLOTS || asked < session.budget {
            let refused = batch_snapshot_result(session, "budget", false, "a snapshot budget is from the slots in use up to eight")
            ret (true, tool.Refused)
        }
        session.budget = asked
        ret (true, batch_snapshot_result(session, "budget", true, ""))
    }
    if same(verb, "use") && words.len == 2usize {
        var at = 0usize
        while at < session.budget {
            if session.slots[at].valid {
                let slot_key = session.slots[at].key
                if hex16_is(words[1usize], slot_key) {
                    session.current = at
                    session.tick += 1usize
                    session.slots[at].used_at = session.tick
                    ret (true, batch_snapshot_result(session, "use", true, ""))
                }
            }
            at += 1usize
        }
        let stale = batch_snapshot_result(session, "use", false, "the snapshot is stale: no slot holds it, it was evicted or never made")
        ret (true, tool.Refused)
    }
    if (same(verb, "edit") && words.len == 3usize) || (same(verb, "revert") && words.len == 2usize) {
        var text = ""
        let drop = same(verb, "revert")
        if !drop {
            let (loaded_text, load_error) = source.load(a, words[2usize])
            if load_error != ok {
                let unreadable = batch_snapshot_result(session, verb, false, "the edit's file cannot be read")
                ret (true, tool.Refused)
            }
            text = loaded_text
        }
        let (slot, found, move_error) = batch_move(a, session, args, words[1usize], text, drop)
        if move_error == tool.Refused { ret (true, tool.Refused) }
        if move_error != ok { ret (true, move_error) }
        if !found {
            let full = batch_snapshot_result(session, verb, false, "no snapshot slot is free: every one is pinned, or the edit set is full")
            ret (true, tool.Refused)
        }
        session.current = slot
        ret (true, batch_snapshot_result(session, verb, true, ""))
    }
    ret (false, ok)
}

fn hex16_is(text: str, value: usize) -> bool {
    if text.len != 16usize { ret false }
    let digits = "0123456789abcdef"
    var at = 0usize
    while at < 16usize {
        if text[at] != digits[(value >> ((15usize - at) * 4usize)) & 15usize] { ret false }
        at += 1usize
    }
    ret true
}

// Spec section 2's spellings -- `neper build FILE`, `neper check FILE`, ... -- are
// rewritten into the positional forms and dispatched (D276). (D1605) Tried here,
// before `dispatch` rather than inside it, so a short spelling holds one `dispatch`
// frame and not two: the C bootstrap's is 150 KB, and with the lowering crew beneath
// it the stage-1 compiler's 1 MB stack overflowed.
fn run_arguments(a: *mem.Arena, args: []str) -> err {
    // `--help`, `-h` and `help` print the usage text on stdout; success (T054).
    if args.len == 2usize {
        if same(args[1usize], "help") || same(args[1usize], "--help") || same(args[1usize], "-h") {
            try usage_to_stdout()
            ret ok
        }
    }
    let short_result = dispatch_short_form(a, args)
    if short_result != NotShortForm { ret short_result }
    // (D5908) `emit-shared-library` is `emit-executable` with `--shared-library` after it: the same build, another image.
    if args.len >= 7usize && same(args[1usize], "emit-shared-library") {
        let (rewritten, rewritten_error) = mem.alloc[str](a, args.len + 1usize)
        if rewritten_error != ok { ret rewritten_error }
        var copied = 0usize
        while copied < args.len {
            rewritten[copied] = args[copied]
            copied += 1usize
        }
        rewritten[1usize] = "emit-executable"
        rewritten[args.len] = "--shared-library"
        ret dispatch(a, rewritten)
    }
    ret dispatch(a, args)
}

// What `project.yaml`'s assets did wrong (D777), the unreadable file named (T013).
fn asset_failure_message(storage: []u8, failure: err, missing: str) -> str {
    if failure == assets.AssetMissing {
        if missing.len == 0usize { ret "`project.yaml` declares an asset whose file cannot be read" }
        var at = tool.nptest_copy(storage, 0usize, "`project.yaml` declares an asset whose file cannot be read: `")
        at = tool.nptest_copy(storage, at, missing)
        at = tool.nptest_copy(storage, at, "`")
        ret storage[0usize..at]
    }
    if failure == assets.AssetTooLarge { ret "`project.yaml` declares more assets, attributes or bytes than the registry holds" }
    ret "`project.yaml` has an `assets:` entry the loader does not accept: a name, `path`, `media_type` and `attributes` are what an entry may carry"
}

// Which of the compiler's fixed tables a Capacity error is (T013); empty for any other.
fn capacity_name(result: err) -> str {
    if result == nir.Capacity { ret "the NIR tables" }
    if result == graph.Capacity { ret "the module graph" }
    if result == check.Capacity { ret "the checker's tables" }
    if result == resolve.Capacity { ret "the resolver's tables" }
    if result == lookup.Capacity { ret "a symbol index" }
    if result == em.Capacity { ret "an artifact's tables" }
    if result == regalloc.Capacity { ret "the register allocator's tables" }
    if result == emit_x64.Capacity { ret "the machine-code buffer" }
    ret ""
}

// Whether the command's operand names something that is there; a flag or nothing at all counts as there.
fn operand_present(a: *mem.Arena, operand: str) -> bool {
    if operand.len == 0usize || operand[0usize] == 45u8 { ret true }
    // An open, not `os.stat`, which the bootstrap does not seed: only an absent name is
    // missing, so a directory, which Windows refuses to open, is still present.
    let flags = os.OpenFlags { read: true, write: false, create: false, truncate: false, append: false }
    let (file, open_error) = os.open(a, operand, flags)
    if open_error == ok {
        let close_error = os.close(file)
        ret true
    }
    ret open_error != os.NotFound
}

fn main(a: *mem.Arena, args: []str) -> err {
    let result = run_arguments(a, args)
    if result == ok { ret ok }
    var code = "E-TOOL-9999"
    var message = "internal compiler failure"
    var status = 2i32
    if result == mem.Exhausted {
        code = "E-TYPE-9999"
        message = "resource limit: the compiler's arena is exhausted; the program is larger than this compiler was built to hold"
        status = 1i32
    }
    // A full table named (T013): which one, not an internal failure.
    var detail_storage: [512]u8 = zero
    let limit = capacity_name(result)
    if limit.len != 0usize {
        code = "E-TYPE-9999"
        var at = tool.nptest_copy(detail_storage[..], 0usize, "resource limit: ")
        at = tool.nptest_copy(detail_storage[..], at, limit)
        at = tool.nptest_copy(detail_storage[..], at, " is full; the program is larger than this compiler was built to hold")
        message = detail_storage[0usize..at]
        status = 1i32
    }
    // A file the command reads that is not there or not readable is the input's failure, not
    // the compiler's: the operand by name when it is the one missing.
    if result == os.NotFound || result == os.Denied {
        code = "E-CLI-9999"
        var at = 0usize
        if args.len > 2usize && !operand_present(a, args[2usize]) {
            at = tool.nptest_copy(detail_storage[..], at, "the operand `")
            at = tool.nptest_copy(detail_storage[..], at, args[2usize])
            if result == os.Denied { at = tool.nptest_copy(detail_storage[..], at, "` cannot be read: access denied") } else { at = tool.nptest_copy(detail_storage[..], at, "` does not exist") }
        } else {
            if result == os.Denied { at = tool.nptest_copy(detail_storage[..], at, "a file the command reads cannot be read: access denied") } else { at = tool.nptest_copy(detail_storage[..], at, "a file the command reads does not exist") }
        }
        message = detail_storage[0usize..at]
        status = 2i32
    }
    // A form the checker has no rule for, reaching here without a site of its own.
    if result == check.Unsupported {
        code = "E-TYPE-0009"
        message = "the program uses a construct the checker does not support yet"
        status = 1i32
    }
    // The project's `project.yaml` assets (D777, D792), from a command whose load does not
    // report them at the manifest: the input's failure under the load's own code (T013).
    if result == assets.InvalidManifest || result == assets.AssetMissing || result == assets.AssetTooLarge {
        code = "E-MODULE-9999"
        message = asset_failure_message(detail_storage[..], result, "")
        status = 1i32
    }
    // A corrupt artifact named on the command line is the input's failure, not the
    // compiler's (D368, H24): it is refused and never linked.
    if result == BudgetTooSmall {
        code = "E-CLI-9999"
        message = "the --memory-budget does not hold one lowering worker for this program; give it more"
        status = 1i32
    }
    if result == em.InvalidArtifact {
        code = "E-LINK-0001"
        message = "a compiled module is malformed or its checksum does not match: the artifact was not read; rebuild it"
        status = 1i32
    }
    var json = false
    var at = 1usize
    while at < args.len {
        if same(args[at], "--json") { json = true }
        at += 1usize
    }
    if !json {
        var human = stderr_sink()
        try emit_command_diagnostic(&human, code, message)
        // A named limit or input failure is reported once (D546), under its own status; an
        // internal failure keeps the runtime's line with the error's name, for whoever
        // debugs the compiler.
        if !same(code, "E-TOOL-9999") { os.exit(status) }
        ret result
    }
    var report = json_sink()
    if json_failure(&report, code, message, status) != ok {
        // The JSON output itself cannot be written -- stdout closed, a full device: the
        // one ASCII line tooling section 2 allows on stderr, and exit 2 (T001).
        var unwritable = stderr_sink()
        let said = write_all(&unwritable, "error: the JSON output cannot be written\n")
        os.exit(2i32)
    }
    os.exit(status)
    ret ok
}

fn json_failure(report: *Sink, code: str, message: str, status: i32) -> err {
    try emit_command_diagnostic(report, code, message)
    try write_all(report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":")
    if status == 2i32 { try write_all(report, "2") } else { try write_all(report, "1") }
    ret write_all(report, ",\"data\":{\"diagnostics\":1}}\n")
}

// A numeric flag is validated before dispatch: a value that is not a decimal or that
// overflows usize is a usage error naming the flag, not the generic usage line.
fn numeric_flag_usage(args: []str) -> err {
    var at = 2usize
    while at < args.len {
        if same(args[at], "--") { ret ok }
        let flag = args[at]
        let numeric = same(flag, "--deadline") || same(flag, "--capture") || same(flag, "--fault-select-inlined") || same(flag, "-j") || same(flag, "--inline-cap") || same(flag, "--instances") || same(flag, "--fault-write")
        if numeric {
            var bad = true
            if at + 1usize < args.len { if decimal_ok(args[at + 1usize]) { bad = false } }
            if bad {
                let shown: err = stderr_text("error[E-CLI-9999]: usage: ")
                let shown_flag: err = stderr_text(flag)
                let shown_mid: err = stderr_text(" needs a decimal number\n")
                try usage_to_stderr()
                os.exit(2i32)
            }
            at += 1usize
        }
        at += 1usize
    }
    ret ok
}

// Whether the module names a `graph-file` command line carries -- everything after the
// six leading arguments -- include `name`.
fn names_module(args: []str, name: str) -> bool {
    var at = 6usize
    while at < args.len {
        if same(args[at], name) { ret true }
        at += 1usize
    }
    ret false
}

fn dispatch(a: *mem.Arena, args: []str) -> err {
    let numeric_error = numeric_flag_usage(args)
    if numeric_error != ok { ret numeric_error }
    var report = stderr_sink()
    if args.len == 2usize && same(args[1usize], "self-test") {
        try self_test(a)
        try io.print("selfhost lexer ok\n")
        ret ok
    }
    if args.len == 3usize && same(args[1usize], "validate-em") {
        let (bytes, load_error) = load_artifact(a, args[2usize])
        if load_error != ok { ret load_error }
        try em.validate(bytes)
        let (code_count, code_count_error) = em.artifact_code_count(bytes)
        if code_count_error != ok { ret code_count_error }
        var function_at = 0usize
        while function_at < code_count {
            let (function, function_error) = em.artifact_code_function_at(bytes, function_at)
            if function_error != ok { ret function_error }
            var relocation_at = 0usize
            while relocation_at < function.relocation_count {
                let (relocation, relocation_error) = em.artifact_code_relocation_at(bytes, function, relocation_at)
                if relocation_error != ok { ret relocation_error }
                relocation_at += 1usize
            }
            function_at += 1usize
        }
        try io.print("compiled module valid\n")
        ret ok
    }
    if args.len == 4usize && same(args[1usize], "check-em-edge") {
        let (dependent, dependent_error) = load_artifact(a, args[2usize])
        if dependent_error != ok { ret dependent_error }
        let (target_artifact, target_error) = load_artifact(a, args[3usize])
        if target_error != ok { ret target_error }
        let (count, count_error) = em.artifact_dependency_count(dependent)
        if count_error != ok { ret count_error }
        // A dependent may hold several edges into one module, so every edge
        // that targets this artifact has to be current.
        var edge_count = 0usize
        var edge_at = 0usize
        while edge_at < count {
            let (targets_module, targets_error) = em.dependency_targets_module(dependent, edge_at, target_artifact)
            if targets_error != ok { ret targets_error }
            if targets_module {
                edge_count += 1usize
                let (matches, match_error) = em.dependency_matches(dependent, edge_at, target_artifact)
                if match_error != ok { ret match_error }
                if !matches {
                    try io.print("dependency stale\n")
                    os.exit(1i32)
                    ret ok
                }
            }
            edge_at += 1usize
        }
        if edge_count == 0usize { ret em.InvalidArtifact }
        try io.print("dependency current\n")
        ret ok
    }
    if args.len >= 4usize && same(args[1usize], "link-em") {
        let (artifacts, artifacts_error) = mem.alloc[em_link.Artifact](a, args.len - 3usize)
        if artifacts_error != ok { ret artifacts_error }
        var artifact_at = 0usize
        while artifact_at < artifacts.len {
            let (bytes, load_error) = load_artifact(a, args[artifact_at + 3usize])
            if load_error != ok { ret load_error }
            artifacts[artifact_at].bytes = bytes
            artifact_at += 1usize
        }
        let (errors_valid, errors_error) = merge_artifact_error_tables(a, artifacts)
        if errors_error != ok { ret errors_error }
        if !errors_valid {
            os.exit(1i32)
            ret ok
        }
        var program: em_link.Program = zero
        let assemble_error = em_link.assemble(a, artifacts, &program, 0usize)
        if assemble_error == em_link.MissingSymbol && program.missing_symbol.len != 0usize {
            try stderr_text("error: no artifact defines `")
            try stderr_text(program.missing_symbol)
            try stderr_text("`\n")
            os.exit(1i32)
        }
        if assemble_error != ok { ret assemble_error }
        let (target_index, target_error) = em.artifact_target_index(artifacts[0usize].bytes)
        if target_error != ok { ret target_error }
        let (is_windows, windows_error) = em.string_matches(artifacts[0usize].bytes, target_index, "x64-windows")
        if windows_error != ok { ret windows_error }
        let (is_linux, linux_error) = em.string_matches(artifacts[0usize].bytes, target_index, "x64-linux")
        if linux_error != ok { ret linux_error }
        if !is_windows && !is_linux { ret em_link.TargetMismatch }
        // The symbol and line table goes after the code before the image is sized (D206, D209).
        let (packed, packed_error) = link_artifact_image(a, &program, is_windows)
        if packed_error != ok { ret packed_error }
        try save_bytes(a, args[2usize], packed)
        if is_linux { try os.set_mode(a, args[2usize], 493u32) }
        try io.print("artifact executable written\n")
        ret ok
    }
    if args.len >= 4usize && same(args[1usize], "check-em-errors") {
        let (artifacts, artifacts_error) = mem.alloc[em_link.Artifact](a, args.len - 2usize)
        if artifacts_error != ok { ret artifacts_error }
        var artifact_at = 0usize
        while artifact_at < artifacts.len {
            let (bytes, load_error) = load_artifact(a, args[artifact_at + 2usize])
            if load_error != ok { ret load_error }
            artifacts[artifact_at].bytes = bytes
            let (error_count, count_error) = em.artifact_error_count(bytes)
            if count_error != ok { ret count_error }
            artifact_at += 1usize
        }
        var left_artifact = 0usize
        while left_artifact < artifacts.len {
            let (left_count, left_count_error) = em.artifact_error_count(artifacts[left_artifact].bytes)
            if left_count_error != ok { ret left_count_error }
            var left_at = 0usize
            while left_at < left_count {
                let (left, left_error) = em.artifact_error_at(artifacts[left_artifact].bytes, left_at)
                if left_error != ok { ret left_error }
                var right_artifact = left_artifact
                while right_artifact < artifacts.len {
                    let (right_count, right_count_error) = em.artifact_error_count(artifacts[right_artifact].bytes)
                    if right_count_error != ok { ret right_count_error }
                    var right_at = 0usize
                    if right_artifact == left_artifact { right_at = left_at + 1usize }
                    while right_at < right_count {
                        let (right, right_error) = em.artifact_error_at(artifacts[right_artifact].bytes, right_at)
                        if right_error != ok { ret right_error }
                        if left.value == right.value {
                            let (same_module, module_error) = em.strings_equal(artifacts[left_artifact].bytes, left.module_index, artifacts[right_artifact].bytes, right.module_index)
                            if module_error != ok { ret module_error }
                            let (same_name, name_error) = em.strings_equal(artifacts[left_artifact].bytes, left.name_index, artifacts[right_artifact].bytes, right.name_index)
                            if name_error != ok { ret name_error }
                            if !same_module || !same_name {
                                try print_artifact_error_collision(a, artifacts[left_artifact].bytes, left, artifacts[right_artifact].bytes, right)
                                os.exit(1i32)
                                ret ok
                            }
                        }
                        right_at += 1usize
                    }
                    right_artifact += 1usize
                }
                left_at += 1usize
            }
            left_artifact += 1usize
        }
        try io.print("error tables merged\n")
        ret ok
    }
    if args.len == 3usize && same(args[1usize], "scan") {
        let scan_error = lex.validate(args[2usize])
        if scan_error != ok { ret scan_error }
        try io.print("scan ok\n")
        ret ok
    }
    if args.len == 3usize && same(args[1usize], "parse") {
        let parse_error = validate_cli_parse(a, &report, "<argument>", args[2usize])
        if parse_error != ok { ret parse_error }
        try io.print("parse ok\n")
        ret ok
    }
    if args.len == 3usize && same(args[1usize], "info") && same(args[2usize], "--json") { ret tool.info_json(a, host_target(a)) }
    if args.len == 4usize && same(args[1usize], "info") && same(args[2usize], "--json") && same(args[3usize], "--capabilities") { ret tool.capabilities_json(a) }
    if args.len >= 3usize && args.len <= 6usize && (same(args[1usize], "tokens") || same(args[1usize], "parse")) && !(args.len == 3usize && same(args[1usize], "parse")) { ret tool_command(a, args) }
    if args.len == 3usize && same(args[1usize], "scan-file") {
        let (text, load_error) = source.load(a, args[2usize])
        if load_error != ok { ret load_error }
        let scan_error = lex.validate(text)
        if scan_error != ok { ret scan_error }
        try io.print("scan file ok\n")
        ret ok
    }
    if args.len == 3usize && same(args[1usize], "parse-file") {
        let (text, load_error) = source.load(a, args[2usize])
        if load_error != ok { ret load_error }
        let parse_error = validate_cli_parse(a, &report, args[2usize], text)
        if parse_error != ok { ret parse_error }
        try io.print("parse file ok\n")
        ret ok
    }
    if args.len == 5usize && same(args[1usize], "project-file") {
        let (discovered, discovery_error) = project.discover(a, args[2usize])
        if discovery_error != ok { ret discovery_error }
        let (module, module_error) = project.module_name(a, discovered, args[2usize])
        if module_error != ok { ret module_error }
        if !same(discovered.root, args[3usize]) || !same(module, args[4usize]) { ret project.InvalidPath }
        try io.print("project file ok\n")
        ret ok
    }
    if args.len == 8usize && same(args[1usize], "select-file") {
        var listings: project.Listings = zero
        let (selected, selection_error) = project.select_source(a, &listings, args[2usize], args[3usize], args[4usize], args[5usize], args[6usize])
        if selection_error != ok { ret selection_error }
        if !project.path_equal(selected, args[7usize]) { ret project.InvalidPath }
        try io.print("source variant ok\n")
        ret ok
    }
    if args.len >= 7usize && same(args[1usize], "graph-file") {
        var loaded: graph.Graph = zero
        try init_cli_graph(a, &loaded)
        try load_graph(a, &report, &loaded, args[2usize], args[3usize], args[4usize], args[5usize])
        // The names given must be exactly what loaded, not a sample of it: that is what the
        // command asserts. It is not a full table, though, and returning Capacity here
        // reported a module list that had gone stale as the compiler running out of room.
        // Name the module that surprised us instead, since that is the whole diagnosis.
        if loaded.count != args.len - 6usize {
            var unnamed = 0usize
            while unnamed < loaded.count {
                let loaded_name = loaded.modules[unnamed].name
                if !names_module(args, loaded_name) {
                    try io.print("graph-file: loaded `")
                    try io.print(loaded_name)
                    try io.print("`, which the command line did not name\n")
                }
                unnamed += 1usize
            }
            ret project.InvalidPath
        }
        var expected = 6usize
        while expected < args.len {
            if !graph.has_module(&loaded, args[expected]) { ret project.ModuleNotFound }
            expected += 1usize
        }
        try io.print("module graph ok\n")
        ret ok
    }
    if args.len == 6usize && same(args[1usize], "resolve-file") {
        var loaded: graph.Graph = zero
        try init_cli_graph(a, &loaded)
        try load_graph(a, &report, &loaded, args[2usize], args[3usize], args[4usize], args[5usize])
        var resolver: resolve.Resolver = zero
        try init_cli_resolver(a, &resolver, &loaded, &report)
        try resolve.collect(&resolver, &loaded)
        try io.print("module resolve ok\n")
        ret ok
    }
    // The query commands (D359, D361, D362): `explain-file`, `context-file` and
    // `uses-file`, each `PATH ROOT ARCH OS --json` with its own flags after, share
    // one pipeline -- load, resolve, check with the explain table open -- in
    // `query_file`, which keeps `main`'s own locals few.
    if args.len >= 7usize && same(args[1usize], "explain-file") && same(args[6usize], "--json") && overlays_only_after(args, 7usize) { ret query_file(a, &report, args, 1usize) }
    // T078: the query commands take their flags by name. `context` is `context-file`, and
    // after the four positional arguments the flags may come in any order.
    if args.len >= 7usize && is_context_spelling(args[1usize]) {
        let (context_args, context_error) = context_arguments(a, args)
        if context_error == QueryUsage { ret tool_usage() }
        if context_error != ok { ret context_error }
        var context_kind = 2usize
        if same(context_args[7usize], "--module") { context_kind = 5usize }
        ret query_file(a, &report, context_args, context_kind)
    }
    if args.len >= 9usize && same(args[1usize], "uses-file") && same(args[6usize], "--json") && same(args[7usize], "--symbol") && overlays_only_after(args, 9usize) { ret query_file(a, &report, args, 3usize) }
    // `plan-rename-file PATH ROOT ARCH OS --json --symbol module.name --to NEW` (D376, H29).
    if args.len >= 11usize && same(args[1usize], "plan-rename-file") && same(args[6usize], "--json") && same(args[7usize], "--symbol") && same(args[9usize], "--to") && identifier_ok(args[10usize]) && overlays_only_after(args, 11usize) { ret query_file(a, &report, args, 4usize) }
    // `plan-change-signature-file PATH ROOT ARCH OS --json --symbol module.name --order I,J,...` (D415, H29).
    if args.len >= 11usize && same(args[1usize], "plan-change-signature-file") && same(args[6usize], "--json") && same(args[7usize], "--symbol") && same(args[9usize], "--order") && overlays_only_after(args, 11usize) { ret query_file(a, &report, args, 9usize) }
    // `plan-replace-expression-file PATH ROOT ARCH OS --json --span START:END --with EXPR` (D414, H29).
    if args.len >= 11usize && same(args[1usize], "plan-replace-expression-file") && same(args[6usize], "--json") && same(args[7usize], "--span") && same(args[9usize], "--with") && args[10usize].len != 0usize && overlays_only_after(args, 11usize) { ret query_file(a, &report, args, 8usize) }
    // `test-impact-file PATH ROOT ARCH OS --json --changed m1,m2` (D423, H10): the tests an edit reaches.
    if args.len >= 9usize && same(args[1usize], "test-impact-file") && same(args[6usize], "--json") && same(args[7usize], "--changed") && (overlays_only_after(args, 9usize) || (args.len >= 10usize && same(args[9usize], "--why") && overlays_only_after(args, 10usize))) { ret query_file(a, &report, args, 10usize) }
    // `query-batch PATH ROOT ARCH OS --json --batch FILE [--unchecked]` (D409,
    // D556, H16/H27): many queries, one check and one intended image policy.
    if args.len >= 9usize && same(args[1usize], "query-batch") && same(args[6usize], "--json") && same(args[7usize], "--batch") && policy_overlays_only_after(args, 9usize) { ret query_file(a, &report, args, 7usize) }
    // `plan-add-parameter-file PATH ROOT ARCH OS --json --symbol module.name --parameter "name: T" --argument EXPR` (D406, H17).
    // `--argument EXPR` for every call, or `--arguments FILE` per call (D455, H29).
    if args.len >= 13usize && same(args[1usize], "plan-add-parameter-file") && same(args[6usize], "--json") && same(args[7usize], "--symbol") && same(args[9usize], "--parameter") && (same(args[11usize], "--argument") || same(args[11usize], "--arguments")) && args[10usize].len != 0usize && args[12usize].len != 0usize && overlays_only_after(args, 13usize) { ret query_file(a, &report, args, 6usize) }
    // `check-file PATH ROOT ARCH OS [--json]`: with `--json`, the stream of docs/tooling.md
    // -- header, a diagnostic record each, the result -- on stdout (D228).
    // `eval EXPR ROOT ARCH OS [FILE]` (D1577): a constant folded and printed.
    if (args.len == 6usize || args.len == 7usize) && same(args[1usize], "eval") { ret eval_command(a, args) }
    if args.len >= 6usize && same(args[1usize], "check-file") && check_flags(a, &report, args) {
        if report.json {
            try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"check\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
        }
        var loaded: graph.Graph = zero
        try init_cli_graph(a, &loaded)
        // `-` is stdin under the `--path` identity (D490), as `index-file` has it (D488).
        var operand = args[2usize]
        if same(operand, "-") {
            if report.operand_path.len == 0usize { ret tool_usage() }
            let (piped, piped_error) = operand_text(a, "-")
            if piped_error != ok {
                if !report.json { ret piped_error }
                try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read")
                try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
                os.exit(2i32)
                ret ok
            }
            loaded.root_text = piped
            loaded.root_text_given = true
            operand = report.operand_path
            report.operand_source = operand
        }
        // The overlays (D524): an editor's buffers, for a check as for a build.
        try load_overlays(a, args, &loaded)
        // A JSON check keeps a module's recovered tree and goes on (D954).
        if report.json { loaded.keep_going = true }
        let load_error = load_graph(a, &report, &loaded, operand, args[3usize], args[4usize], args[5usize])
        if load_error == ok && loaded.count != 0usize && !loaded.root_text_given { try load_source_map(a, &report, args[2usize], loaded.modules[0usize].text) }
        // The ranges the generator owns (D512), for the plans' edit records.
        note_owned_ranges(&report, &loaded, 0usize)
        if load_error != ok {
            // Not a diagnostic of the source but of the command: the operand itself.
            if !report.json { ret load_error }
            if load_error == mem.Exhausted { ret exhausted_diagnostic(&report) }
        try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read as a module")
            try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
            os.exit(2i32)
            ret ok
        }
        var resolver: resolve.Resolver = zero
        try init_cli_resolver(a, &resolver, &loaded, &report)
        // Going on past a failing declaration (D950, H09): a JSON check reports each
        // declaration's first failure and checks the rest without it.
        if report.json { try begin_cascade(a, &resolver, &report) }
        if report.json { try print_recovered_syntax(&report, &loaded) }
        let resolve_error = resolve.collect(&resolver, &loaded)
        if resolve_error == resolve.KeptFailures {
            try print_kept_resolve_failures(&report, &loaded, &resolver)
        } else {
            if resolve_error != ok {
                try print_resolve_diagnostic(&report, &loaded, &resolver, resolve_error)
                try finish_report(&report)
                os.exit(1i32)
                ret ok
            }
        }
        var checker: check.Checker = zero
        let check_error = check_file_declarations(a, &report, &checker, &resolver, &loaded)
        if check_error != ok {
            if checker.diagnostic_count == 0usize {
                try print_check_diagnostic(&report, &loaded, &checker, check_error)
            } else {
                var diagnostic_at = 0usize
                while diagnostic_at < checker.diagnostic_count {
                    select_check_diagnostic(&checker, checker.diagnostics[diagnostic_at])
                    try print_check_diagnostic(&report, &loaded, &checker, check_error)
                    diagnostic_at += 1usize
                }
            }
            try finish_report(&report)
            os.exit(1i32)
            ret ok
        }
        // Every function's first error (D553, H09): the bodies one function at a
        // time, each failure printed and put down, the check going on to the next.
        try check_file_bodies(&report, &checker, &resolver, &loaded)
        var error_conflict: error_table.Conflict = zero
        let error_declaration_error = error_table.validate_declarations(&resolver, &loaded, &error_conflict)
        if error_declaration_error != ok {
            try print_error_table_diagnostic(&report, &loaded, &error_conflict, error_declaration_error)
            try finish_report(&report)
            os.exit(1i32)
            ret ok
        }
        if report.json { try finish_report(&report) }
        // A stale map failed the command however clean the module was (D300).
        if report.map_stale { os.exit(1i32) }
        if !report.json { try io.print("module check ok\n") }
        ret ok
    }
    // `index-file PATH ROOT ARCH OS --json` (D232): the operand module's symbol records.
    if (args.len == 7usize || (args.len == 8usize && same(args[7usize], "--absolute-paths"))) && same(args[1usize], "index-file") && same(args[6usize], "--json") { ret index_command(a, args) }
    // `... --json --path REL` (D298): the operand's identity under its project's src.
    if args.len == 9usize && same(args[1usize], "index-file") && same(args[6usize], "--json") && (same(args[7usize], "--path") || same(args[7usize], "--toolchain-path") || same(args[7usize], "--project-path")) { ret index_command(a, args) }
    // `apply-plan PLAN --root DIR [--project-src DIR] [--json]` (D481, H29): the plans applied by the compiler.
    if args.len >= 5usize && same(args[1usize], "apply-plan") && same(args[3usize], "--root") { ret apply_plan_command(a, args) }
    // `compare-manifests A B [--cross-host] [--json]` (D482, D4304): two build manifests held against each other.
    if args.len >= 4usize && args.len <= 6usize && same(args[1usize], "compare-manifests") && compare_flags_ok(args) { ret compare_manifests_command(a, args) }
    // `index-project DIR ROOT ARCH OS WORKDIR --json` (D298): every module under DIR/src
    // and DIR/lib, one stream.
    if (args.len == 8usize || (args.len == 9usize && same(args[8usize], "--all"))) && same(args[1usize], "index-project") && same(args[7usize], "--json") { ret index_project_command(a, args) }
    // `fmt-file PATH [--json]` (D234): the operand's canonical layout as one `formatted` record.
    // `-` reads stdin under a `--path` identity, on every form (D289).
    let fmt_args = fmt_form(args)
    if fmt_args.len == 5usize && same(fmt_args[1usize], "fmt-file") && same(fmt_args[3usize], "--check") && same(fmt_args[4usize], "--json") { ret fmt_check_command(a, args) }
    if fmt_args.len == 4usize && same(fmt_args[1usize], "fmt-file") && same(fmt_args[3usize], "--json") { ret fmt_command(a, args) }
    if fmt_args.len == 3usize && same(fmt_args[1usize], "fmt-file") { ret fmt_plain_command(a, args) }
    // `fmt-file PATH --write` (D295): the canonical text back into the file, when it differs.
    if fmt_args.len == 4usize && same(fmt_args[1usize], "fmt-file") && same(fmt_args[3usize], "--write") { ret fmt_write_command(a, args, args[2usize]) }
    // `fmt-project DIR --write|--check` (D295): every `.e` under DIR/src and DIR/lib.
    if (args.len == 4usize || (args.len == 5usize && same(args[4usize], "--json"))) && same(args[1usize], "fmt-project") && (same(args[3usize], "--write") || same(args[3usize], "--check")) { ret fmt_project_command(a, args) }
    // `check-project DIR TOOLCHAIN_ROOT ARCH OS WORKDIR --json` (D262): every module under
    // DIR/src, one stream.
    if args.len == 8usize && same(args[1usize], "check-project") && same(args[7usize], "--json") { ret check_project_command(a, args) }
    if args.len == 7usize && same(args[1usize], "build-manifest-file") && same(args[6usize], "--json") { ret manifest_command(a, args) }
    if args.len >= 4usize && same(args[1usize], "manifest-em") && same(args[args.len - 1usize], "--json") { ret artifact_manifest_command(a, args) }
    // `--compact` last (T041, H32): the same test stream without its passing `test` records;
    // `test_summary` still counts them, so an all-pass stream is its header, summary and result.
    // `--retries N` (T041, H39): a test that does not pass is run again up to N more times. Both
    // flags come last, in either order.
    var compact = false
    var retries = 0usize
    var targs = args
    var flag_pass = 0usize
    while flag_pass < 2usize {
        let test_form = targs.len >= 9usize && (same(targs[1usize], "test-file") || same(targs[1usize], "test-project"))
        if test_form && !compact && same(targs[targs.len - 1usize], "--compact") {
            compact = true
            targs = targs[0usize..targs.len - 1usize]
        }
        if test_form && retries == 0usize && targs.len >= 10usize && same(targs[targs.len - 2usize], "--retries") && decimal_ok(targs[targs.len - 1usize]) {
            retries = decimal_value(targs[targs.len - 1usize])
            if retries > 8usize { retries = 8usize }
            targs = targs[0usize..targs.len - 2usize]
        }
        flag_pass += 1usize
    }
    // `test-file ... --json [--path REL] --only n1,n2` (D424, H10): the named tests alone.
    if targs.len >= 10usize && same(targs[1usize], "test-file") && same(targs[targs.len - 2usize], "--only") && (same(targs[7usize], "--json") || same(targs[8usize], "--json")) { ret test_command(a, targs, compact, retries) }
    if targs.len == 8usize && same(targs[1usize], "test-file") && same(targs[7usize], "--json") { ret test_command(a, targs, compact, retries) }
    if targs.len == 9usize && same(targs[1usize], "test-file") && same(targs[8usize], "--json") { ret test_command(a, targs, compact, retries) }
    // `... --json --path REL` (D263): the operand's identity under its project's src.
    if targs.len == 10usize && same(targs[1usize], "test-file") && same(targs[7usize], "--json") && (same(targs[8usize], "--path") || same(targs[8usize], "--project-path")) { ret test_command(a, targs, compact, retries) }
    if targs.len == 11usize && same(targs[1usize], "test-file") && same(targs[8usize], "--json") && (same(targs[9usize], "--path") || same(targs[9usize], "--project-path")) { ret test_command(a, targs, compact, retries) }
    // `test-project DIR TOOLCHAIN_ROOT ARCH OS WORKDIR [TIMEOUT_MS] --json` (D263): every
    // module under DIR/src, one stream.
    if targs.len == 8usize && same(targs[1usize], "test-project") && same(targs[7usize], "--json") { ret test_project_command(a, targs, compact, retries) }
    if targs.len == 9usize && same(targs[1usize], "test-project") && same(targs[8usize], "--json") { ret test_project_command(a, targs, compact, retries) }
    // `emit-executable FILE ROOT spv none OUT` (D1610): the program's kernels as one
    // SPIR-V module, and no executable.
    if args.len == 7usize && same(args[1usize], "emit-executable") && same(args[4usize], "spv") { ret spirv_command(a, args) }
    if args.len == 7usize && same(args[1usize], "emit-executable") && same(args[4usize], "msl") { ret msl_command(a, args) }
    if args.len >= 7usize && (same(args[1usize], "emit-executable") || same(args[1usize], "run")) && same(args[4usize], "wasm32") && same(args[5usize], "wasi") { ret wasm_command(a, args) }
    let writes_object = args.len == 7usize && same(args[1usize], "emit-object")
    // `emit-executable ... --release`: section 11's release build, every debug-only
    // check left out and the release results in their place (D204), and the inliner
    // on (D211); `emit-em-all` takes it too, and `--incremental` with it in any order.
    let trailing_flags = args.len >= 8usize && flags_known(args)
    let release_build = trailing_flags && (same(args[1usize], "emit-executable") || same(args[1usize], "emit-em-all") || same(args[1usize], "run") || same(args[1usize], "dis-file")) && has_flag(args, "--release")
    // `--unchecked` (D355, H03): every row of section 11's table but the always-on ones
    // left out of the whole image, an unsafe boundary the manifest records as
    // `checks: off`; not the default of any mode, and a mode of its own in a debug
    // build as in a release one (D929).
    let unchecked_build = trailing_flags && (same(args[1usize], "emit-executable") || same(args[1usize], "emit-em-all") || same(args[1usize], "run") || same(args[1usize], "dis-file")) && has_flag(args, "--unchecked")
    // `run PATH ROOT ARCH OS OUTPUT [--release] [--arena SIZE] --json` (D231): a build, then
    // the program's whole output as one `run` record before the result.
    let running = trailing_flags && same(args[1usize], "run") && has_flag(args, "--json")
    let writes_executable = ((args.len == 7usize || trailing_flags) && same(args[1usize], "emit-executable")) || running
    // A hot build (D319): the executable from artifacts under `.neper/<mode>/em/`, a
    // module's kept when its source and every interface it depends on are unchanged.
    let hot_build = writes_executable && trailing_flags && has_flag(args, "--incremental")
    let writes_em = args.len == 7usize && same(args[1usize], "emit-em")
    // `emit-em-all ... --incremental`: section 12's edge rule decides which of the
    // artifacts already in the directory are kept and which are replaced (D205).
    let incremental_build = trailing_flags && same(args[1usize], "emit-em-all") && has_flag(args, "--incremental")
    let writes_all_em = (args.len == 7usize || trailing_flags) && same(args[1usize], "emit-em-all")
    // `emit-em-all` takes the executable path's crew: one thread lowered, selected and
    // wrote 745 modules while seven cores sat idle. `--whole` keeps the program lowered
    // whole on one thread, the path no crew makes, which the crew's image is held against.
    // An incremental one takes the hot loader with it; under `--whole` the edge rule
    // still runs over every module parsed.
    let crew_em = writes_all_em && !(trailing_flags && has_flag(args, "--whole"))
    let crew_build = writes_executable || crew_em
    // `dis-file PATH ROOT ARCH OS --json` (D233): the codegen pipeline, then per-function bytes.
    // `dis-file ... --json --release` (D542): the release image, its inlined ranges named.
    let disassemble = (args.len == 7usize || trailing_flags) && same(args[1usize], "dis-file") && same(args[6usize], "--json")
    if (args.len == 6usize && (same(args[1usize], "nir-file") || same(args[1usize], "codegen-file") || same(args[1usize], "object-file"))) || writes_object || writes_executable || writes_em || writes_all_em || disassemble {
        let emit_object = same(args[1usize], "object-file") || writes_object
        let emit_machine_code = same(args[1usize], "codegen-file") || emit_object || writes_executable || writes_em || writes_all_em || disassemble
        // `emit-executable ... --json` (D230): section 7's build stream, diagnostics as
        // records and the result naming the executable.
        // `dis-file --json` (D522): the stream from the load on, its header held.
        if disassemble {
            report.json = true
            report.file = os.stdout()
            report.pending_header = "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"dis\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n"
        }
        if writes_executable && has_flag(args, "--json") {
            report.json = true
            report.file = os.stdout()
            if running {
                try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"run\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
            } else {
                try write_all(&report, "{\"schema\":\"neper-stream\",\"version\":1,\"record\":\"header\",\"command\":\"build\",\"tool_version\":\"0.1.0\",\"language_version\":\"0.1\",\"grammar_revision\":3}\n")
            }
        }
        var loaded: graph.Graph = zero
        try init_cli_graph(a, &loaded)
        // The overlays (D502): an editor's buffers in place of files, before the load.
        try load_overlays(a, args, &loaded)
        // (D1666) A build that writes an executable keeps each module's front in a
        // reservation of its own.
        loaded.module_blocks = crew_build
        // Every artifact writer and executable embedding device code knows which
        // compiler it is (D398, D1734).
        if writes_executable || writes_em || writes_all_em { learn_compiler_identity(a, &loaded, args[0usize], args) }
        if trailing_flags {
            loaded.jobs = jobs_flag(args)
            if loaded.jobs == 0usize { loaded.jobs = jobs_environment(a) }
            loaded.perturb = has_flag(args, "--perturb")
            loaded.memory_budget = memory_budget_flag(args)
        } else {
            loaded.jobs = jobs_environment(a)
        }
        report.timing = trailing_flags && has_flag(args, "--time")
        report.build.full = trailing_flags && has_flag(args, "--stats-full")
        report.build.table = report.build.full || (trailing_flags && has_flag(args, "--stats"))
        report.build.summary = trailing_flags && has_flag(args, "--summary")
        report.build.on = report.build.table || report.build.summary
        // (D1667) `--stats` counts a released module's tree as its block goes back.
        loaded.counts_wanted = report.build.on
        // With `--json` the table is a `stats` record of the stream (D476).
        report.build.json = report.json
        report.build.release = release_build
        report.build.arch = args[4usize]
        report.build.target_os = args[5usize]
        report.phase_started = nptest_now()
        report.build.started = report.phase_started
        if trailing_flags {
            let (deadline_ms, has_deadline) = deadline_flag(args)
            report.deadline_set = has_deadline
            report.deadline_ns = deadline_ms * 1000000usize
        }
        // A hot build's loader (D322): the artifacts decide what is parsed. Set up in a
        // helper: `main` is at the bootstrap's cap of locals.
        var hot_load: HotLoad = zero
        var hot_scratch: binary.Buffer = zero
        try init_hot_load(a, &hot_load, &hot_scratch, &loaded, args, hot_build || (incremental_build && crew_em), release_build, unchecked_build)
        loaded.gui = same(string_flag(args, "--subsystem"), "gui")
        let (held_all, held_all_error) = mem.alloc[[]const u8](a, loaded.modules.len)
        if held_all_error != ok { ret held_all_error }
        clear_held(held_all)
        let load_error = load_graph_in(a, &report, &loaded, &hot_load, held_all, args[2usize], args[3usize], args[4usize], args[5usize], project_flag(args))
        report.build.warm = hot_load.on && kept_any(hot_load.reason, loaded.count)
        report.arena_used = mem.stats(a).used
        try report_phase(&report, "load and parse")
        if load_error == ok && loaded.count != 0usize { try load_source_map(a, &report, args[2usize], loaded.modules[0usize].text) }
        // Nothing to check or link (C097): every module stable since its artifact, nothing
        // reported (a stale source map fails the build), and the output the image this
        // command line last wrote. The stream and `--stats` builds go the whole way.
        // Not with `--resources`: the files it names are not in the image's key.
        if hot_build && load_error == ok && report.count == 0usize && !report.json && !report.build.on && string_flag(args, "--resources").len == 0usize && image_current(a, &hot_load, &loaded, held_all, args) {
            try noop_manifest(a, &loaded, held_all, &hot_load, args, release_build, unchecked_build)
            try io.print("executable written\n")
            ret ok
        }
        // The same for a directory of artifacts: every module stable, nothing to write.
        if incremental_build && load_error == ok && report.count == 0usize && !report.json && !report.build.on && all_stable(&hot_load, &loaded, held_all) { ret print_em_outcome(&loaded, hot_load.stable[0usize..0usize]) }
        if load_error != ok {
            if disassemble {
                report.pending_header = ""
                var envelope = json_sink()
                ret unreadable_operand(&envelope, "dis", "{\"functions\":0}")
            }
            if !report.json { ret load_error }
            if load_error == mem.Exhausted { ret exhausted_diagnostic(&report) }
        try emit_command_diagnostic(&report, "E-CLI-9999", "the operand cannot be read as a module")
            try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
            os.exit(2i32)
            ret ok
        }
        var resolver: resolve.Resolver = zero
        try init_cli_resolver(a, &resolver, &loaded, &report)
        // The front end runs per module in dependency order (D304), each module parsed
        // once per sweep; the incremental artifact build keeps the whole-program passes,
        // whose `keep` mask it decides between declarations and bodies.
        var resolve_error = ok
        if (crew_em || !incremental_build) && loaded.order_count == loaded.count {
            resolve_error = resolve_per_module(a, &resolver, &loaded)
        } else {
            resolve_error = resolve.collect(&resolver, &loaded)
        }
        report.arena_used = mem.stats(a).used
        try report_phase(&report, "resolve")
        if resolve_error != ok {
            try print_resolve_diagnostic(&report, &loaded, &resolver, resolve_error)
            try finish_report(&report)
            os.exit(1i32)
            ret ok
        }
        var checker: check.Checker = zero
        try init_cli_checker(a, &checker, &loaded, &report)
        checker.arena = a
        // The deadline inside the body sweep (D441, H16): the checker reads the clock
        // between functions, in the program checker and every fork of it.
        if report.deadline_set {
            checker.deadline_ns = report.deadline_ns
            checker.started_ns = report.build.started
        }
        // `--fault-cancel N` (D540): the deadline passes at the Nth statement tick.
        if trailing_flags { note_fault_cancel(args, &checker) }
        // `--fault-dry N` (D1668): the first lowering worker runs dry at its Nth module.
        if trailing_flags { note_fault_dry(args, &loaded) }
        // The declarations first; then, incrementally, the edge rule decides the kept
        // modules from the Interfaces they give, and only the other bodies are checked
        // (D224). `keep` is what lowering skips below.
        let (keep, keep_error) = mem.alloc[bool](a, loaded.count)
        if keep_error != ok { ret keep_error }
        let held = held_all[0usize..loaded.count]
        var keep_at = 0usize
        while keep_at < loaded.count {
            keep[keep_at] = false
            keep_at += 1usize
        }
        var check_error = ok
        if (crew_em || !incremental_build) && loaded.order_count == loaded.count {
            check_error = declarations_per_module(&checker, &resolver, &loaded)
        } else {
            check_error = check.run_declarations(&checker, &resolver, &loaded)
        }
        report.arena_used = mem.stats(a).used
        try report_phase(&report, "check declarations")
        // The runtime's arena (D552): `e.mem.Arena` laid out as the runtime reads it.
        if check_error == ok { try verify_runtime_arena(&report, &checker, &loaded) }
        // The declarations collected (D446, H14): every module's, from lexed trees.
        report.build.declarations_checked = checker.signature_function_count + checker.aggregate_count + checker.constant_count + checker.global_count
        report.build.modules_decoded = decoded_count(&loaded)
        var artifact_dir = ""
        if args.len > 6usize { artifact_dir = args[6usize] }
        if hot_build {
            let (hot_dir, hot_dir_error) = artifact_directory(a, &loaded, release_build)
            if hot_dir_error != ok { ret hot_dir_error }
            artifact_dir = hot_dir
        }
        if check_error == ok && ((writes_all_em && incremental_build) || hot_build) {
            let (settle_strings, settle_strings_error) = mem.alloc[str](a, 32768usize)
            if settle_strings_error != ok { ret settle_strings_error }
            let (settle_slots, settle_slots_error) = mem.alloc[usize](a, 131072usize)
            if settle_slots_error != ok { ret settle_slots_error }
            var settle_table: em.StringTable = zero
            try em.init_strings(&settle_table, settle_strings, settle_slots)
            let (settle_scratch_storage, settle_scratch_error) = mem.alloc[u8](a, 4194304usize)
            if settle_scratch_error != ok { ret settle_scratch_error }
            var settle_scratch: binary.Buffer = zero
            try binary.init(&settle_scratch, settle_scratch_storage)
            let (settle_triple, settle_triple_error) = target_triple(a, args[4usize], args[5usize])
            if settle_triple_error != ok { ret settle_triple_error }
            var settle_mode: em.BuildMode = .Debug
            if release_build { settle_mode = .Release }
            if unchecked_build && release_build { settle_mode = .Unchecked }
            if unchecked_build && !release_build { settle_mode = .DebugUnchecked }
            let settle_error = settle_early(a, &checker, &loaded, artifact_dir, settle_triple, settle_mode, &settle_table, &settle_scratch, keep, held, &hot_load)
            // A module the edge rule rebuilds is resolved late (D322), and a name it
            // lost -- a declaration deleted from a dependency -- surfaced as an internal
            // failure (D495, H14): it is the resolver's diagnostic, as a cold build's.
            if settle_error != ok && resolver.failure_has_token {
                try print_resolve_diagnostic(&report, &loaded, &resolver, settle_error)
                try finish_report(&report)
                os.exit(1i32)
                ret ok
            }
            // So is a declaration the checker refuses there (D1677): a record that gained
            // `@reorder`, or lost its C layout, under an extern declared again. It goes to
            // the diagnostics below, as a cold build's declaration failure does.
            if settle_error != ok && checker.failure_has_token { check_error = settle_error }
            if settle_error != ok && check_error == ok { ret settle_error }
            report.arena_used = mem.stats(a).used
            try report_phase(&report, "settle")
        }
        // Section 12's inlining (D207): the small functions are lowered first into the
        // oracle, in module order on every path, and the program's own lowering copies
        // them in at their calls. A debug build does not inline (D211): every frame
        // in its backtrace is a real call, so the oracle is not even built. The first
        // oracle rides the body sweep (D313); the entry table is one slot when it is not.
        var first_oracle: nir.Builder = zero
        var first_signatures: nir.Signatures = zero
        var first_entry_count = 0usize
        var first_capacity = 1usize
        if release_build { first_capacity = sized(4096usize, loaded.total_bytes, 128usize) }
        let (first_entries, first_entries_error) = mem.alloc[nir.InlineEntry](a, first_capacity)
        if first_entries_error != ok { ret first_entries_error }
        let (bindings, bindings_error) = mem.alloc[lower.Binding](a, sized(16384usize, loaded.total_bytes, 64usize))
        if bindings_error != ok { ret bindings_error }
        report.build.pools[stats.POOL_BINDINGS] = bindings.len
        checker.arena = a
        let fused = check_error == ok && (crew_em || !incremental_build) && loaded.order_count == loaded.count
        // A release build checks every body, kept or not: the oracle inlines from
        // all of them, and a hot release image is then the cold one's (D319).
        var body_skip = keep
        // The executable path's crew (D326): the workers that check the bodies, build
        // the oracles and lower, made now so a module's instances stay with the
        // checker that made them.
        var crew: Crew = zero
        var hot: HotBuild = zero
        // What the workers copy the build mode from until the program builder exists.
        var early_builder: nir.Builder = zero
        // The cap and the explanations (D348) ride the builder the oracles copy from.
        early_builder.cpu_level = 1usize
        early_builder.apple_variadic = same(args[4usize], "aarch64") && same(args[5usize], "macos")
        if trailing_flags {
            early_builder.inline_cap = inline_cap_flag(args)
            early_builder.cpu_level = cpu_level_flag(args)
            early_builder.fault_select_inlined = fault_select_flag(args)
            early_builder.explain = has_flag(args, "--explain")
            early_builder.explain_json = report.json
        }
        if crew_build {
            hot.on = hot_build || incremental_build
            hot.saves = crew_em
            hot.keep = keep
            hot.directory = artifact_dir
            hot.release = release_build
            hot.unchecked = unchecked_build
            if trailing_flags {
                let (fault_module, fault_on) = decimal_flag(args, "--fault-write")
                hot.fault_on = fault_on
                hot.fault_module = fault_module
            }
            let (hot_triple, hot_triple_error) = target_triple(a, args[4usize], args[5usize])
            if hot_triple_error != ok { ret hot_triple_error }
            hot.triple = hot_triple
        }
        let with_crew = fused && crew_build
        if with_crew {
            crew.drops = true
            try crew_begin(a, &crew, &report, &loaded, &checker, &resolver, &early_builder, bindings, machine_abi_of(args), &hot, held, release_build, body_skip)
        }
        if release_build && !with_crew {
            try init_first_oracle(a, &first_oracle, &first_signatures, &checker, &loaded)
            first_oracle.inline_cap = early_builder.inline_cap
            first_oracle.cpu_level = early_builder.cpu_level
            first_oracle.explain = early_builder.explain
            first_oracle.explain_json = early_builder.explain_json
        }
        if fused {
            if with_crew {
                try crew_bodies(a, &crew, &report, &loaded, &checker, &resolver, machine_abi_of(args), &hot, held, bindings, &early_builder, body_skip)
            } else {
                check_error = bodies_per_module(&checker, &resolver, &loaded, &report, &first_oracle, &first_signatures, bindings, first_entries, &first_entry_count, release_build, body_skip)
            }
        } else {
            if check_error == ok { check_error = check.check_bodies(&checker, &resolver, &loaded, keep) }
        }
        report.arena_used = mem.stats(a).used
        try report_phase(&report, "check bodies")
        if check_error != ok {
            if checker.diagnostic_count == 0usize {
                try print_check_diagnostic(&report, &loaded, &checker, check_error)
            } else {
                var diagnostic_at = 0usize
                while diagnostic_at < checker.diagnostic_count {
                    select_check_diagnostic(&checker, checker.diagnostics[diagnostic_at])
                    try print_check_diagnostic(&report, &loaded, &checker, check_error)
                    diagnostic_at += 1usize
                }
            }
            try finish_report(&report)
            os.exit(1i32)
            ret ok
        }
        if trailing_flags { try check_instance_budget(&report, args, &checker, &crew, with_crew) }
        if trailing_flags { try check_comptime_budget(&report, args, &checker, &crew, with_crew) }
        var error_conflict: error_table.Conflict = zero
        var error_validation_error = error_table.validate_declarations(&resolver, &loaded, &error_conflict)
        if error_validation_error == ok && writes_executable {
            error_validation_error = error_table.validate_link(&resolver, &loaded, &error_conflict)
        }
        if error_validation_error != ok {
            try print_error_table_diagnostic(&report, &loaded, &error_conflict, error_validation_error)
            try finish_report(&report)
            os.exit(1i32)
            ret ok
        }
        // Every error in the program is known now and not before, so this is where
        // the merged table is built. `push_err` expands against it.
        let (error_values, error_values_error) = mem.alloc[usize](a, 4096usize)
        if error_values_error != ok { ret error_values_error }
        let (error_spellings, error_spellings_error) = mem.alloc[str](a, 4096usize)
        if error_spellings_error != ok { ret error_spellings_error }
        let (error_count, error_build_error) = error_table.build(a, &resolver, &loaded, error_values, error_spellings)
        if error_build_error != ok { ret error_build_error }
        checker.error_values = error_values
        checker.error_spellings = error_spellings
        checker.error_count = error_count
        if with_crew {
            crew_errors(&crew, error_values, error_spellings, error_count)
            crew_kernel_facts(&crew, &checker)
        }
        checker.arena = a
        var builder: nir.Builder = zero
        var signatures: nir.Signatures = zero
        // One more parameter type than the declarations need: `neper_report_failure`,
        // which lowering synthesizes for `main`'s failure line (D199), has no declaration.
        var builder_scale = 1usize
        let per_module = writes_executable || (crew_em && with_crew)
        if per_module { builder_scale = 64usize }
        try init_cli_nir(a, &builder, &signatures, checker.parameter_count + checker.return_type_count + 1usize, &loaded, &report, body_bytes_of(&loaded, per_module), builder_scale, !release_build)
        builder.apple_variadic = same(args[4usize], "aarch64") && same(args[5usize], "macos")
        let (lowered_modules, lowered_modules_error) = mem.alloc[bool](a, loaded.count + 1usize)
        if lowered_modules_error != ok { ret lowered_modules_error }
        let (kept_functions, kept_functions_error) = mem.alloc[bool](a, builder.functions.len + 1usize)
        if kept_functions_error != ok { ret kept_functions_error }
        // A release build keeps section 11's memory rows (D355, H03): `nocheck` is
        // `@nocheck`'s and `--unchecked`'s, and the arithmetic rows read `release`.
        builder.nocheck = unchecked_build
        builder.release = release_build
        builder.arena_bytes = arena_flag(args)
        builder.cpu_level = early_builder.cpu_level
        builder.fault_select_inlined = early_builder.fault_select_inlined
        var oracle: nir.Builder = zero
        var oracle_signatures: nir.Signatures = zero
        let (inlined, inlined_error) = mem.alloc[nir.InlinedRef](a, sized(8192usize, loaded.total_bytes, 64usize))
        if inlined_error != ok { ret inlined_error }
        builder.inlined = inlined
        builder.inlined_count = 0usize
        let (inlined_marks, inlined_marks_error) = mem.alloc[u8](a, inlined.len)
        if inlined_marks_error != ok { ret inlined_marks_error }
        builder.inlined_marks = inlined_marks
        builder.has_oracle = false
        if release_build && with_crew {
            // The two oracles on the crew (D326): the first was built with the bodies,
            // the second is built now against it, worker by worker.
            try crew_second_oracle(a, &crew, &report, &loaded, &checker, &resolver, machine_abi_of(args), &hot, held, bindings, &builder, body_skip)
            builder.has_oracle = true
            builder.inline_entries = crew.second_all
            builder.inline_entry_count = crew.second_all_count
            report.arena_used = mem.stats(a).used
            try report_phase(&report, "inline oracles")
            // The workers' explanations (D408), in worker order, first oracle then second.
            var explain_worker = 0usize
            while explain_worker < crew.count {
                try flush_explanations(&report, &crew.workers[explain_worker].oracle)
                try flush_explanations(&report, &crew.workers[explain_worker].second)
                explain_worker += 1usize
            }
            if crew.generous_made {
                try flush_explanations(&report, &crew.workers[LOWER_WORKERS].oracle)
                try flush_explanations(&report, &crew.workers[LOWER_WORKERS].second)
            }
            if report.timing {
                try report_count("first oracle entries", crew.first_all_count)
                try report_count("second oracle entries", crew.second_all_count)
            }
        }
        if release_build && !with_crew {
            // Twice (D212): the first oracle's bodies hold no copies; the second is
            // lowered against it, so its bodies hold one level of copies, and a call
            // the program inlines from it is two levels deep. Each pass records, per
            // function, the callees it copied, for the body edges. The first was built
            // in the body sweep unless that sweep was the incremental one (D313).
            if !fused {
                let first_error = lower.build_inline_oracle(&checker, &loaded, &first_oracle, &first_signatures, bindings, first_entries, &first_entry_count)
                if first_error != ok {
                    try print_lower_diagnostic(&report, &loaded, &checker, &first_oracle, first_error)
                    try finish_report(&report)
                    os.exit(1i32)
                    ret ok
                }
            }
            try init_oracle_nir(a, &oracle, &oracle_signatures, checker.parameter_count + checker.return_type_count + 1usize, loaded.total_bytes)
            oracle.nocheck = false
            oracle.release = true
            oracle.cpu_level = early_builder.cpu_level
            oracle.oracle = &first_oracle
            oracle.oracle_signatures = &first_signatures
            oracle.has_oracle = true
            oracle.inline_entries = first_entries
            oracle.inline_entry_count = first_entry_count
            let (oracle_inlined, oracle_inlined_error) = mem.alloc[nir.InlinedRef](a, sized(8192usize, loaded.total_bytes, 64usize))
            if oracle_inlined_error != ok { ret oracle_inlined_error }
            oracle.inlined = oracle_inlined
            let (inline_entries, inline_entries_error) = mem.alloc[nir.InlineEntry](a, sized(4096usize, loaded.total_bytes, 128usize))
            if inline_entries_error != ok { ret inline_entries_error }
            var inline_entry_count = 0usize
            let oracle_error = lower.build_inline_oracle(&checker, &loaded, &oracle, &oracle_signatures, bindings, inline_entries, &inline_entry_count)
            report.arena_used = mem.stats(a).used
            try report_phase(&report, "inline oracles")
            try flush_explanations(&report, &first_oracle)
            if report.timing {
                try report_count("first oracle entries", first_entry_count)
                try report_count("second oracle entries", inline_entry_count)
            }
            if oracle_error != ok {
                try print_lower_diagnostic(&report, &loaded, &checker, &oracle, oracle_error)
                try finish_report(&report)
            os.exit(1i32)
                ret ok
            }
            builder.oracle = &oracle
            builder.oracle_signatures = &oracle_signatures
            builder.has_oracle = true
            builder.inline_entries = inline_entries
            builder.inline_entry_count = inline_entry_count
        }
        let (device_reachable, device_reachable_error) = mem.alloc[bool](a, checker.function_count)
        if device_reachable_error != ok { ret device_reachable_error }
        check_error = check.device_reachable_functions(&checker, &loaded, device_reachable)
        if check_error != ok {
            try print_check_diagnostic(&report, &loaded, &checker, check_error)
            try finish_report(&report)
            os.exit(1i32)
            ret ok
        }
        let (needs_barrier_oracle, needs_barrier_error) = lower.barrier_helper_present(&checker, &loaded, device_reachable)
        if needs_barrier_error != ok { ret needs_barrier_error }
        if needs_barrier_oracle {
            let (barrier, barrier_error) = build_barrier_oracle(a, &checker, &loaded, bindings, device_reachable, early_builder.cpu_level, release_build, false)
            if barrier_error != ok {
                try print_lower_diagnostic(&report, &loaded, &checker, barrier.builder, barrier_error)
                try finish_report(&report)
                os.exit(1i32)
                ret ok
            }
            var marked_count = 0usize
            var entry_at = 0usize
            while entry_at < barrier.count {
                if barrier.entries[entry_at].mandatory { marked_count += 1usize }
                entry_at += 1usize
            }
            let (combined, combined_error) = mem.alloc[nir.InlineEntry](a, marked_count + builder.inline_entry_count)
            if combined_error != ok { ret combined_error }
            var at = 0usize
            entry_at = 0usize
            while entry_at < barrier.count {
                if barrier.entries[entry_at].mandatory {
                    combined[at] = barrier.entries[entry_at]
                    at += 1usize
                }
                entry_at += 1usize
            }
            entry_at = 0usize
            while entry_at < builder.inline_entry_count {
                combined[at] = builder.inline_entries[entry_at]
                at += 1usize
                entry_at += 1usize
            }
            builder.has_oracle = true
            builder.inline_entries = combined
            builder.inline_entry_count = at
            var worker_at = 0usize
            while worker_at < crew.count {
                crew.workers[worker_at].builder.has_oracle = true
                crew.workers[worker_at].builder.inline_entries = combined
                crew.workers[worker_at].builder.inline_entry_count = at
                worker_at += 1usize
            }
        }
        // The device oracle (D24, D4201): every plain function a kernel reaches, flattened,
        // for the kernel's own module to copy into its `K$spirv` when another module
        // declares the helper.
        if lower.device_helper_present(&checker, device_reachable) {
            let (device, device_error) = build_barrier_oracle(a, &checker, &loaded, bindings, device_reachable, early_builder.cpu_level, release_build, true)
            if device_error != ok {
                try print_lower_diagnostic(&report, &loaded, &checker, device.builder, device_error)
                try finish_report(&report)
                os.exit(1i32)
                ret ok
            }
            builder.device_entries = device.entries
            builder.device_entry_count = device.count
            var device_worker_at = 0usize
            while device_worker_at <= generous_slot() && device_worker_at < crew.workers.len {
                crew.workers[device_worker_at].builder.device_entries = device.entries
                crew.workers[device_worker_at].builder.device_entry_count = device.count
                device_worker_at += 1usize
            }
        }
        var artifact_mode: em.BuildMode = .Debug
        if release_build { artifact_mode = .Release }
        if unchecked_build && release_build { artifact_mode = .Unchecked }
        if unchecked_build && !release_build { artifact_mode = .DebugUnchecked }
        // The executable path lowers and selects a module at a time (D314); the rest
        // lower the program whole, since an artifact or an object keeps every function.
        var lower_error = ok
        if !per_module {
            if writes_all_em {
                lower_error = lower.all_modules(&checker, &loaded, &builder, &signatures, bindings, lowered_modules, keep)
            } else {
                lower_error = lower.reachable_modules(&checker, &loaded, &builder, &signatures, bindings, lowered_modules)
                report.arena_used = mem.stats(a).used
                try report_phase(&report, "lower")
            }
        }
        if lower_error == ok {
            // Everything was lowered so that the order is the one the artifacts also use; what
            // nothing reaches is dropped now, which both link paths do identically.
            // An artifact holds the whole module (D214): the linker that consumes it
            // prunes, as the executable path does here.
            if !(writes_em || writes_all_em || per_module) {
                let prune_error = nir.prune_unreachable(&builder, kept_functions, false)
                report.arena_used = mem.stats(a).used
                try report_phase(&report, "prune")
                if prune_error != ok {
                    try print_lower_diagnostic(&report, &loaded, &checker, &builder, prune_error)
                    try finish_report(&report)
            os.exit(1i32)
                    ret ok
                }
            }
        }
        if lower_error != ok {
            try print_lower_diagnostic(&report, &loaded, &checker, &builder, lower_error)
            try finish_report(&report)
            os.exit(1i32)
            ret ok
        }
        var code: Code = zero
        if per_module {
            if with_crew {
                // The workers' builders carry the program's mode and arena from the
                // one made early; what the oracles added they were given above.
                var mode_at = 0usize
                while mode_at <= generous_slot() {
                    if mode_at < crew.count || (mode_at == generous_slot() && crew.generous_made) {
                        crew.workers[mode_at].builder.release = builder.release
                        crew.workers[mode_at].builder.cpu_level = builder.cpu_level
                        crew.workers[mode_at].builder.nocheck = builder.nocheck
                        crew.workers[mode_at].builder.arena_bytes = builder.arena_bytes
                    }
                    mode_at += 1usize
                }
                try crew_emit(a, &crew, &report, &loaded, &checker, &resolver, &builder, bindings, lowered_modules, machine_abi_of(args), &hot, held, &code, body_skip)
                if crew_em {
                    try tool.em_manifest_file(a, &loaded, args[6usize])
                    if incremental_build { ret print_em_outcome(&loaded, keep) }
                    try io.print("compiled modules written\n")
                    ret ok
                }
            } else {
                try emit_per_module(a, &report, &loaded, &checker, &resolver, &builder, bindings, lowered_modules, machine_abi_of(args), &hot, held, &code)
            }
        } else {
            try emit_whole_program(a, &report, &loaded, &builder, emit_machine_code, writes_executable, machine_abi_of(args), &code)
        }
        if emit_machine_code {
            if writes_em || writes_all_em {
                // One entry per byte of the artifact, and `e.str` alone compiles to
                // more than 256 KiB, so the old quarter-megabyte stopped every
                // `emit-em-all` over a module that uses it.
                let (artifact_storage, artifact_storage_error) = mem.alloc[u8](a, loaded.largest_bytes * 8usize + 8388608usize)
                if artifact_storage_error != ok { ret artifact_storage_error }
                var artifact: binary.Buffer = zero
                try binary.init(&artifact, artifact_storage)
                // And the scratch (D541): a function's whole code goes through it.
                let (scratch_storage, scratch_storage_error) = mem.alloc[u8](a, loaded.largest_bytes * 8usize + 4194304usize)
                if scratch_storage_error != ok { ret scratch_storage_error }
                var scratch: binary.Buffer = zero
                try binary.init(&scratch, scratch_storage)
                let (string_values, string_values_error) = mem.alloc[str](a, 32768usize)
                if string_values_error != ok { ret string_values_error }
                let (string_slots, string_slots_error) = mem.alloc[usize](a, 131072usize)
                if string_slots_error != ok { ret string_slots_error }
                var strings: em.StringTable = zero
                try em.init_strings(&strings, string_values, string_slots)
                let (sections, sections_error) = mem.alloc[em.Section](a, 11usize)
                if sections_error != ok { ret sections_error }
                let (triple, triple_error) = target_triple(a, args[4usize], args[5usize])
                if triple_error != ok { ret triple_error }
                let (packed, packed_error) = mem.alloc[u8](a, artifact_storage.len)
                if packed_error != ok { ret packed_error }
                if writes_em {
                    let (root_inventory, root_inventory_count, root_inventory_error) = tool.module_inventory(a, scratch_storage, loaded.modules[0usize].name, loaded.modules[0usize].text, loaded.modules[0usize].lines)
                    if root_inventory_error != ok { ret root_inventory_error }
                    loaded.modules[0usize].inventory = root_inventory
                    loaded.modules[0usize].inventory_count = root_inventory_count
                    loaded.modules[0usize].inventory_known = true
                    try em.write_module(&checker, &loaded, &builder, 0usize, triple, artifact_mode, &code.machine, code.function_offsets, code.relocations, code.relocation_count, code.lines, code.line_count, &strings, sections, &scratch, &artifact)
                    try binary.pack(&artifact, packed)
                    try save_bytes(a, args[6usize], packed[..artifact.count])
                    try io.print("compiled module written\n")
                    ret ok
                }
                // The edge rule was settled before lowering (D214): a kept module was not
                // lowered and its artifact on disk stands; the rest are written.
                var module_at = 0usize
                while module_at < loaded.count {
                    if !keep[module_at] {
                        artifact.count = 0usize
                        let (each_inventory, each_inventory_count, each_inventory_error) = tool.module_inventory(a, scratch_storage, loaded.modules[module_at].name, loaded.modules[module_at].text, loaded.modules[module_at].lines)
                        if each_inventory_error != ok { ret each_inventory_error }
                        loaded.modules[module_at].inventory = each_inventory
                        loaded.modules[module_at].inventory_count = each_inventory_count
                        loaded.modules[module_at].inventory_known = true
                        try em.write_module(&checker, &loaded, &builder, module_at, triple, artifact_mode, &code.machine, code.function_offsets, code.relocations, code.relocation_count, code.lines, code.line_count, &strings, sections, &scratch, &artifact)
                        try binary.pack(&artifact, packed)
                        let (artifact_path, artifact_path_error) = compiled_module_path(a, args[6usize], loaded.modules[module_at].name, triple)
                        if artifact_path_error != ok { ret artifact_path_error }
                        try save_bytes(a, artifact_path, packed[..artifact.count])
                    }
                    if incremental_build {
                        if keep[module_at] { try io.print("kept ") } else { try io.print("rebuilt ") }
                        try io.print(loaded.modules[module_at].name)
                        try io.print("\n")
                    }
                    module_at += 1usize
                }
                try io.print("compiled modules written\n")
                ret ok
            }
            if same(args[4usize], "aarch64") {
                try codegen_a64.resolve_calls(&builder, code.function_offsets, code.relocations, code.relocation_count, &code.machine)
            } else {
                try codegen_x64.resolve_calls(&builder, code.function_offsets, code.relocations, code.relocation_count, &code.machine)
            }
            if disassemble {
                if report.map_stale {
                    try finish_report(&report)
                    os.exit(1i32)
                }
                report.pending_header = ""
                try tool.disassembly_json(a, args[4usize], args[5usize], &builder, code.function_offsets, code.machine.bytes, code.machine.count, code.relocations, code.relocation_count, checker.functions[0usize..checker.function_count], &loaded, code.lines, code.line_count, has_flag(args, "--att"))
                ret ok
            }
            if writes_executable {
                // A stale map (section 8, D300): the analysis ran and reported, no artifact.
                if report.map_stale {
                    try finish_report(&report)
                    os.exit(1i32)
                }
                if !per_module {
                    report.arena_used = mem.stats(a).used
                    try report_phase(&report, "regalloc and codegen")
                }
                if report.timing {
                    try stderr_text("  of which folding: ")
                    try report_ms(report.fold_ns)
                }
                // The symbol table first, then the image buffer sized from the code with it
                // (D306): sized before it, a mebibyte of slack covered the table of a small
                // program and not the twenty of a large one.
                let table_at = code.machine.count
                try codegen_x64.append_symbol_table(&builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, code.lines, code.line_count, same(args[4usize], "aarch64"))
                if machine_abi_of(args) == .Windows { try load_resources(a, &report, args, &builder) }
                let executable_capacity = code.machine.count + 1048576usize + nir.global_area_size(&builder) + link_elf.debug_bound(&builder, code.lines[..code.line_count]) + builder.rsrc.len
                let (executable_storage, executable_storage_error) = mem.alloc[u8](a, executable_capacity)
                if executable_storage_error != ok { ret executable_storage_error }
                report.build.pools[stats.POOL_IMAGE] = executable_storage.len
                var executable: emit_x64.Buffer = zero
                try emit_x64.init(&executable, executable_storage)
                // A truncated import order must fail the link rather than drop imports silently.
                if !nir.import_order_ok(&builder) { ret nir.Capacity }
                if has_flag(args, "--shared-library") { try collect_exports(&loaded, &checker, &builder, args) }
                builder.strip = has_flag(args, "--strip")
                builder.gui = loaded.gui
                if machine_abi_of(args) == .Windows {
                    try link_pe.write(&builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, code.lines[..code.line_count], table_at, &executable)
                } else {
                    if machine_abi_of(args) == .Aapcs64 {
                        // aarch64-none is a kernel's Image (D2126), not an ELF, and
                        // aarch64-neperos the Image of a program NeperOS runs (D2127).
                        if same(args[5usize], "none") || same(args[5usize], "neperos") {
                            try link_image_a64.write(&builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, table_at, same(args[5usize], "neperos"), &executable)
                        } else {
                            if same(args[5usize], "macos") {
                                try link_macho.write(same(args[4usize], "x64"), &builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, code.lines[..code.line_count], table_at, &executable)
                            } else {
                                builder.android = same(args[5usize], "android")
                                try link_elf_a64.write(&builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, code.lines[..code.line_count], table_at, &executable)
                            }
                        }
                    } else {
                        if same(args[5usize], "macos") {
                            try link_macho.write(true, &builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, code.lines[..code.line_count], table_at, &executable)
                        } else {
                            builder.android = same(args[5usize], "android")
                            try link_elf.write(&builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, code.lines[..code.line_count], table_at, &executable)
                        }
                    }
                }
                report.arena_used = mem.stats(a).used
                try report_phase(&report, "link")
                if report.timing { try report_counts(&loaded, &resolver, &checker, &builder) }
                let (packed, packed_error) = mem.alloc[u8](a, executable.count)
                if packed_error != ok { ret packed_error }
                try emit_x64.pack(&executable, packed)
                // The fastest hash of the image is none (D332): a build whose image is
                // already the file at the output path writes nothing -- the file's mtime
                // stays, so nothing watching the binary wakes -- and the manifest takes
                // that file's digest from the manifest that recorded it. The answer rides
                // `report.build` rather than a local: `dispatch` is at the bootstrap's
                // 256-local ceiling.
                report.build.image_unchanged = source.matches(a, args[6usize], packed)
                var save_error = ok
                if !report.build.image_unchanged { save_error = save_executable(a, args[6usize], packed, args[5usize]) }
                if save_error != ok {
                    if !report.json { ret save_error }
                    try emit_command_diagnostic(&report, "E-CLI-9999", "the executable could not be written")
                    try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
                    os.exit(2i32)
                    ret ok
                }
                try report_phase(&report, "write executable")
                // Every build writes `.neper/<mode>/build-manifest.json` under the project root
                // (section 7, D254), with the executable it just wrote as the one artifact.
                try fill_manifest_digests(a, &loaded, held, hot_load.sha_now)
                // A kept module's unsafe inventory from its artifact (D457): the manifest
                // copies it and scans only the modules the build parsed.
                var inventory_at = 0usize
                while inventory_at < loaded.count {
                    if !loaded.modules[inventory_at].has_tree && inventory_at < held.len && held[inventory_at].len != 0usize {
                        let (carried, carried_count, carried_found, carried_error) = em.artifact_inventory(held[inventory_at])
                        if carried_error == ok && carried_found {
                            loaded.modules[inventory_at].inventory = carried
                            loaded.modules[inventory_at].inventory_count = carried_count
                            loaded.modules[inventory_at].inventory_known = true
                        }
                    }
                    inventory_at += 1usize
                }
                // What the build did (D405, H14), for the manifest's `work`.
                loaded.work_bodies_checked = report.build.bodies_checked
                loaded.work_modules_lowered = report.build.modules_lowered
                loaded.work_functions_lowered = report.build.functions_lowered
                loaded.work_declarations_checked = report.build.declarations_checked
                var no_reasons: []u8 = zero
                var reasons = no_reasons
                if hot_load.on { reasons = hot_load.reason[0usize..loaded.count] }
                try note_libraries(a, &loaded, &builder, args[4usize], args[5usize])
                try tool.manifest_file(a, &loaded, args[4usize], args[5usize], release_build, unchecked_build, args[6usize], packed, reasons, report.build.image_unchanged)
                if hot_build { record_image(a, &hot, &loaded, held, args, packed) }
                try report_phase(&report, "manifest")
                report.build.wall_ms = (nptest_now() - report.build.started) / 1000000usize
                report.build.image_bytes = packed.len
                if running {
                    report.build.capture_limit = capture_flag(args)
                    report.build.started = nptest_now()
                    let (status, stdout_captured, stderr_captured, run_error) = run_program(a, &report, args[6usize], program_arguments(args), args, args[6usize])
                    report.build.ran = true
                    report.build.run_ms = (nptest_now() - report.build.started) / 1000000usize
                    report.build.exit_code = status
                    if report.build.on { try stats.print(a, &report.build, &loaded, &resolver, &checker, &builder, host_target(a)) }
                    if run_error != ok {
                        try emit_command_diagnostic(&report, "E-CLI-9999", "the executable could not be run")
                        try write_all(&report, "{\"record\":\"result\",\"ok\":false,\"exit_code\":2,\"data\":{\"diagnostics\":1}}\n")
                        os.exit(2i32)
                        ret ok
                    }
                    try chunk_output(a, &report, args, stdout_captured, stderr_captured)
                    try tool.run_record(a, &loaded, checker.functions[0usize..checker.signature_function_count], status, unless_chunked(args, stdout_captured), unless_chunked(args, stderr_captured), loaded.modules[0usize].name, basename(args[2usize]), loaded.modules[0usize].text, loaded.modules[0usize].spelling)
                    try write_all(&report, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"executable\":")
                    try write_json_string(&report, args[6usize])
                    try write_all(&report, ",\"process_exit_code\":")
                    if status < 0i32 {
                        try write_all(&report, "-")
                        try write_usize(&report, usize(0i32 - status))
                    } else {
                        try write_usize(&report, usize(status))
                    }
                    // What the run record holds of the child's output, and what there was (D370).
                    try write_all(&report, ",\"stdout_bytes\":")
                    try write_usize(&report, report.build.stdout_bytes)
                    try write_all(&report, ",\"stderr_bytes\":")
                    try write_usize(&report, report.build.stderr_bytes)
                    try write_all(&report, ",\"capture_limit\":")
                    try write_usize(&report, report.build.capture_limit)
                    if report.build.stdout_bytes > report.build.capture_limit || report.build.stderr_bytes > report.build.capture_limit {
                        try write_all(&report, ",\"captured_complete\":false")
                    } else {
                        try write_all(&report, ",\"captured_complete\":true")
                    }
                    ret write_all(&report, ",\"diagnostics\":0}}\n")
                }
                if report.json {
                    if report.build.on { try stats.print(a, &report.build, &loaded, &resolver, &checker, &builder, host_target(a)) }
                    try write_all(&report, "{\"record\":\"result\",\"ok\":true,\"exit_code\":0,\"data\":{\"executable\":")
                    try write_json_string(&report, args[6usize])
                    ret write_all(&report, ",\"diagnostics\":0}}\n")
                }
                try io.print("executable written\n")
                if report.build.on { try stats.print(a, &report.build, &loaded, &resolver, &checker, &builder, host_target(a)) }
                ret ok
            }
            if emit_object {
                let object_capacity = code.machine.count + builder.function_count * 256usize + code.relocation_count * 32usize + 65536usize
                let (object_storage, object_storage_error) = mem.alloc[u8](a, object_capacity)
                if object_storage_error != ok { ret object_storage_error }
                var object: emit_x64.Buffer = zero
                try emit_x64.init(&object, object_storage)
                if machine_abi_of(args) == .Windows {
                    let (symbols, symbols_error) = mem.alloc[object_coff.Symbol](a, sized(16384usize, loaded.total_bytes, 64usize))
                    if symbols_error != ok { ret symbols_error }
                    try object_coff.write(&builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, symbols, &object)
                } else {
                    let (symbols, symbols_error) = mem.alloc[object_elf.Symbol](a, sized(16384usize, loaded.total_bytes, 64usize))
                    if symbols_error != ok { ret symbols_error }
                    try object_elf.write(&builder, &code.machine, code.function_offsets, code.relocations, code.relocation_count, symbols, &object)
                }
                if writes_object {
                    let (packed, packed_error) = mem.alloc[u8](a, object.count)
                    if packed_error != ok { ret packed_error }
                    try emit_x64.pack(&object, packed)
                    try save_bytes(a, args[6usize], packed)
                    try io.print("object written\n")
                    ret ok
                }
                try io.print("module object ok\n")
                ret ok
            }
            try io.print("module codegen ok\n")
            ret ok
        }
        try io.print("module nir ok\n")
        ret ok
    }
    // A command that takes flags, given one it does not know (T079): refused by name.
    if args.len >= 7usize && (same(args[1usize], "check-file") || same(args[1usize], "test-file") || same(args[1usize], "index-file") || same(args[1usize], "dis-file") || same(args[1usize], "build-manifest-file") || same(args[1usize], "emit-executable") || same(args[1usize], "run") || same(args[1usize], "check-project") || same(args[1usize], "test-project") || same(args[1usize], "index-project")) {
        let unknown = unknown_argument(args)
        if unknown.len != 0usize {
            let (named, named_error) = with_suffix(a, "the command does not take this argument: ", unknown)
            if named_error != ok { ret named_error }
            try refuse_cli(args, named)
            ret ok
        }
    }
    try stderr_text("error[E-CLI-9999]: usage: neper-self self-test | validate-em ARTIFACT | check-em-edge DEPENDENT TARGET | check-em-errors ARTIFACT... | manifest-em ARTIFACT... --json | link-em OUTPUT ARTIFACT... | scan|parse SOURCE | scan-file|parse-file PATH | project-file PATH ROOT MODULE | select-file ROOT SOURCE_ROOT MODULE ARCH OS PATH | graph-file PATH TOOLCHAIN_ROOT ARCH OS MODULE... | resolve-file|check-file|nir-file|codegen-file|object-file PATH TOOLCHAIN_ROOT ARCH OS | emit-object|emit-executable|emit-em|emit-em-all PATH TOOLCHAIN_ROOT ARCH OS OUTPUT [--release] [--incremental] [--arena SIZE] [-j N] [--perturb] [--inline-cap N] [--deadline MS] [--instances N] [--fault-write N] [--explain] [--json] [--time] [--stats|--stats-full] | run PATH TOOLCHAIN_ROOT ARCH OS OUTPUT [--release] [--arena SIZE] [-j N] [--capture N] [--deadline MS] [--subgroup-width 8|16|32|64] [--gpu-inventory FILE] --json [--time] [--stats|--stats-full] [-- ARGS...]\n")
    os.exit(1i32)
    ret ok
}

