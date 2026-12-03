package odd_archive

import rt "base:runtime"
import "core:bufio"
import "core:fmt"
import "core:io"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"

ZMEX_MAGIC :: []u8{122, 77, 69, 88, 43, 7, 5, 3}

ZMEX_DEBUG :: #config(ZMEX_DEBUG, true)

// Some assumptions
#assert(size_of(int) == size_of(i64))
#assert(size_of(os.Permissions) == size_of(u32))

/*
WIP. This format may still change.

Archive format:

Header:

  - [8]byte magic
  - i64     all file count
  - i64     root file count
  - i64     directory count
  - i64     tail location

Repeated by directory count:

  - i16     dirname length
  - i64     dirname offset
  - i32     permissions
  - i64     file count
  - [^]u8   dirname

  All writes are contiguous

Repeated by root file count:

  - i16     filename length
  - [^]u8   filename (relative path)
  - byte    type
  - i64     filename offset
  - i32     permissions
  - i64     content size
  - i64     content offset

  All writes are contiguous

Tail:

All file contents are laid out contiguously.
*/
zMEX :: struct {
	output:    string,
	dirs:      #soa[dynamic]zMEX_Dir,
	files:     #soa[dynamic]zMEX_File,
	root:      #soa[]zMEX_File,
	filenames: strings.Builder,
	dirnames:  strings.Builder,
	tail:      i64,
}

// 18 bytes
zMEX_Dir :: struct {
	perm:       os.Permissions, // 4 bytes (u32)
	dirlen:     i16, // 2 bytes
	offset:     i64, // 8 bytes
	file_count: i32, // 4 bytes
	files:      #soa[]zMEX_File,
}

// OLD: Each file metadata writes: 23 bytes + len(relpath)
// NEW: 31 bytes
zMEX_File :: struct {
	type:       File_Type, // 1 byte
	perm:       os.Permissions, // 4 bytes (u32)
	size:       i64, // 8 bytes
	offset:     i64, // 8 bytes
	filelen:    i16, // 2 bytes
	fileoffset: i64, // 8 bytes
	metadata:   string,
}

// Note: has to be in sync with os.File_Type. Odin's defaults to i32, I think.
// Next Odin release is expected to grow this list
File_Type :: enum byte {
	Undetermined,
	Regular,
	Directory,
	Symlink,
	Named_Pipe,
	Socket,
	Block_Device,
	Character_Device,
}

/*
All filenames are written to a string builder. This will returned the metadata to
retrive the filename back from the builder.

This is used to write all filenames at once.
*/
make_name :: proc(b: ^strings.Builder, s: string) -> (n: int, off: i64, err: os.Error) {
	off = i64(len(b.buf))
	n = strings.write_string(b, s) or_return
	return
}

/*
More efficient than os.join then make_name
*/
join_and_make_name :: proc(
	b: ^strings.Builder,
	ss: ..string,
) -> (
	n: int,
	off: i64,
	err: os.Error,
) {
	off = i64(len(b.buf))
	for s, i in ss {
		if len(s) == 0 do continue
		n += strings.write_string(b, s) or_return
		if i + 1 < len(ss) {
			n += 1
			strings.write_byte(b, '/')
		}
	}
	return
}

/*
Helper to get the filenames back from the string builder.
*/
get_name :: proc(b: strings.Builder, size: i16, off: i64) -> (out: string, ok: bool) #optional_ok {
	if int(off + i64(size)) > len(b.buf) do return
	return string(b.buf[off:off + i64(size)]), true
}

get_filename :: proc(b: strings.Builder, file: zMEX_File) -> (out: string, ok: bool) #optional_ok {
	if int(file.fileoffset + i64(file.filelen)) > len(b.buf) do return
	return string(b.buf[file.fileoffset:file.fileoffset + i64(file.filelen)]), true
}

get_dirname :: proc(b: strings.Builder, dir: zMEX_Dir) -> (out: string, ok: bool) #optional_ok {
	if int(dir.offset + i64(dir.dirlen)) > len(b.buf) do return
	return string(b.buf[dir.offset:dir.offset + i64(dir.dirlen)]), true
}

/*
A simple and dumb filepath.rel with no allocations.
"base" MUST be present in target, and it's chopped, rather than compute relative path.
*/
rel :: proc(base, target: string) -> (str: string, ok: bool) #optional_ok {
	// /home/foo      /home/foo/bar.c
	if len(base) > len(target) do return
	if base != target[:len(base)] do return
	ok = true
	str = target[len(base):]
	if len(str) == 0 do return
	// +1 skips the '/' <- /bar.c
	if str[0] == '/' do str = str[1:]
	return
}

/*
Every file will write these many bytes as header
*/
_file_bytes :: #force_inline proc "contextless" (len: int) -> i64 {
	return i64((size_of(i32) * 1) + len + size_of(File_Type) + size_of(i16) + (3 * size_of(i64)))
}

/*
Every dir will write these many bytes as header
*/
_dir_bytes :: #force_inline proc "contextless" (len: int) -> i64 {
	return i64((size_of(i32) * 2) + len + size_of(i16) + size_of(i64))
}

/*
Written once
*/
_header_bytes :: i64(size_of([8]u8) + (size_of(i64) * 4))

/*
List of paths or files to generate a zMEX table

Preparing won't archive anything, only stage what's to be done.
*/
prepare :: proc {
	prepare_from_path,
	prepare_from_file,
}

prepare_from_path :: proc(paths: []string) -> (zmex: zMEX, err: os.Error) {
	root_files: [dynamic]zMEX_File
	cwd := os.stat(".", context.temp_allocator) or_return

	for path in paths {
		fi := os.stat(path, context.temp_allocator) or_return
		prepare_from_file_info(&zmex, &root_files, fi, cwd) or_return
	}

	offset := len(zmex.files)
	file_count := len(root_files)
	if file_count > 0 {
		append(&zmex.files, ..root_files[:])
	}
	zmex.root = zmex.files[offset:offset + file_count]

	zmex.tail += _header_bytes
	return
}

prepare_from_file :: proc(files: []^os.File) -> (zmex: zMEX, err: os.Error) {
	root_files: [dynamic]zMEX_File
	cwd := os.stat(".", context.temp_allocator) or_return

	for file in files {
		fi := os.fstat(file, context.temp_allocator) or_return
		prepare_from_file_info(&zmex, &root_files, fi, cwd) or_return
	}

	offset := len(zmex.files)
	file_count := len(files)
	if file_count > 0 {
		append(&zmex.files, ..root_files[:])
	}
	zmex.root = zmex.files[offset:offset + file_count]

	zmex.tail += _header_bytes
	return
}

/*
This procedure has the sole to goal to reduce boilerplate in prepare_* procedures
*/
prepare_from_file_info :: #force_inline proc(
	zmex: ^zMEX,
	files: ^[dynamic]zMEX_File,
	fi, root_fi: os.File_Info,
) -> (
	err: os.Error,
) {
	#partial switch fi.type {
	case .Regular:
		n, off := make_name(&zmex.filenames, fi.name) or_return
		zmex.tail += _file_bytes(n)

		append(files, collect_file(fi, n, off)) or_return

		return
	case .Symlink:
		n, off := make_name(&zmex.filenames, fi.name) or_return
		zmex.tail += _file_bytes(n)

		if symlink, is_valid := collect_symlink(fi, n, off, fi.name); is_valid {
			append(files, symlink) or_return
		}

		return
	case .Directory:
		_prepare_dir(zmex, fi, fi) or_return
	case .Undetermined:
		panic(fmt.tprintf("undetermined file type: %s", fi.name))
	case:
	}
	return
}

collect_file :: proc(file: os.File_Info, n: int, off: i64) -> zMEX_File {
	assert(file.type == .Regular)
	return zMEX_File {
		.Regular,
		file.mode,
		i64(file.size),
		0, // offset is empty until archive or unarchive
		i16(n),
		off,
		"", // regular files
	}
}

/*
An invalid symlink is just ignored.

Invalid symlinks links to a file/dir outside of the archive.

WIP.
*/
collect_symlink :: proc(
	file: os.File_Info,
	n: int,
	off: i64,
	base: string,
) -> (
	zfile: zMEX_File,
	is_valid: bool,
) {
	assert(file.type == .Symlink)

	link_path, oserr := os.read_link(file.fullpath, context.temp_allocator)
	if oserr != nil do return

	if !os.is_absolute_path(link_path) {
		link_path, oserr = filepath.join(
			{os.dir(file.fullpath), link_path},
			context.temp_allocator,
		)
		if oserr != nil do return
	}

	path, rerr := filepath.rel(os.dir(file.fullpath), link_path, context.allocator)
	if rerr != nil {
		fmt.eprintln("couldn't generate relative symlink path:", file.fullpath, link_path)
		return
	}

	link_path = path

	zfile = zMEX_File {
		.Symlink,
		file.mode,
		i64(len(link_path)),
		0, // offset is empty until archive or unarchive
		i16(n),
		off,
		link_path,
	}
	is_valid = true
	return
}

collect_dir :: proc(
	dir: os.File_Info,
	n: int,
	offset: i64,
	file_count: i32,
	files: #soa[]zMEX_File,
) -> zMEX_Dir {
	assert(dir.type == .Directory)
	return zMEX_Dir{dir.mode, i16(n), offset, file_count, files}
}

/*
Iterates over all files in a directory.

Regular and symbolic link files are appended to a local 'files' buffer, so later
we can slice the files from a directory.

All filenames and dirnames are appended to zmex.filenames and zmex.dirnames to
produce a single string of names for each, so the write is done once (*twice).

Symbolic links will never be archived as absolute paths, and must refer to files
within the archive, otherwise they are ignored.
*/
_prepare_dir :: proc(zmex: ^zMEX, dir_fi, root_fi: os.File_Info) -> (err: os.Error) {
	assert(zmex != nil && dir_fi.type == .Directory)

	wn, woff := make_name(&zmex.dirnames, rel(os.dir(root_fi.fullpath), dir_fi.fullpath)) or_return
	zmex.tail += _dir_bytes(wn)

	cwd := strings.clone(get_name(zmex.dirnames, i16(wn), woff), context.temp_allocator)

	files: [dynamic]zMEX_File

	file := os.open(dir_fi.fullpath) or_return
	defer os.close(file)

	it := os.read_directory_iterator_create(file)
	defer os.read_directory_iterator_destroy(&it)

	for fi in os.read_directory_iterator(&it) {
		_ = os.read_directory_iterator_error(&it) or_return

		#partial switch fi.type {
		case .Regular:
			n, off := make_name(&zmex.filenames, fi.name) or_return
			zmex.tail += _file_bytes(n)

			append(&files, collect_file(fi, n, off)) or_return
			continue
		case .Symlink:
			n, off := make_name(&zmex.filenames, fi.name) or_return
			zmex.tail += _file_bytes(n)

			if symlink, is_valid := collect_symlink(fi, n, off, root_fi.fullpath); is_valid {
				append(&files, symlink) or_return
			}

		case .Directory:
			_prepare_dir(zmex, fi, root_fi) or_return
		case .Undetermined:
			panic(fmt.tprintf("undetermined file type: %s", fi.name))
		case:
		}
	}

	files_offset := len(zmex.files)
	file_count := len(files)

	if file_count > 0 {
		append(&zmex.files, ..files[:])
	}

	append(
		&zmex.dirs,
		collect_dir(
			dir_fi,
			wn,
			woff,
			i32(file_count),
			zmex.files[files_offset:files_offset + file_count],
		),
	) or_return

	return
}

is_zmex :: proc(file: ^os.File) -> bool {
	magic: [8]byte
	_, err := os.read(file, magic[:])
	if err != nil do return false
	if mem.compare(magic[:], ZMEX_MAGIC) != 0 do return false
	return true
}

archive :: proc(zmex: ^zMEX, filename: string) -> os.Error {
	zmex.output = filename
	file_offset := int(zmex.tail)

	n: int

	output := os.open(filename, {.Write, .Trunc, .Create}, os.Permissions_Default_File) or_return
	defer os.close(output)
	wr := os.to_writer(output)

	stage_buf: [8 * 1028]byte = ---
	stage: bufio.Writer

	// TBD: Odin fmt has a cool trick to optimize bufio.Writer,
	// but is not priority right now
	bufio.writer_init_with_buf(&stage, wr, stage_buf[:])
	writer := bufio.writer_to_writer(&stage)

	magic := ZMEX_MAGIC
	root_file_count := int(len(zmex.root))
	all_file_count := int(len(zmex.files))
	dir_count := int(len(zmex.dirs))

	defer bufio.writer_flush(&stage)

	// Header
	io.write_slice(writer, magic[:], &n) or_return
	io.write_ptr(writer, &all_file_count, size_of(i64), &n) or_return
	io.write_ptr(writer, &root_file_count, size_of(i64), &n) or_return
	io.write_ptr(writer, &dir_count, size_of(i64), &n) or_return
	io.write_ptr(writer, &zmex.tail, size_of(i64), &n) or_return

	// Directories
	io.write_ptr(writer, raw_data(zmex.dirs.dirlen), size_of(i16) * dir_count, &n) or_return
	io.write_ptr(writer, raw_data(zmex.dirs.offset), size_of(i64) * dir_count, &n) or_return
	io.write_ptr(writer, raw_data(zmex.dirs.perm), size_of(i32) * dir_count, &n) or_return
	io.write_ptr(writer, raw_data(zmex.dirs.file_count), size_of(i32) * dir_count, &n) or_return
	io.write_slice(writer, zmex.dirnames.buf[:], &n) or_return

	// Files
	io.write_ptr(writer, raw_data(zmex.files.filelen), size_of(i16) * all_file_count, &n) or_return
	io.write_slice(writer, zmex.filenames.buf[:], &n) or_return
	io.write_ptr(writer, raw_data(zmex.files.type), all_file_count, &n) or_return
	io.write_ptr(
		writer,
		raw_data(zmex.files.fileoffset),
		size_of(i64) * all_file_count,
		&n,
	) or_return
	io.write_ptr(writer, raw_data(zmex.files.perm), size_of(i32) * all_file_count, &n) or_return
	io.write_ptr(writer, raw_data(zmex.files.size), size_of(i64) * all_file_count, &n) or_return

	for &file in zmex.files {
		file.offset = i64(file_offset)
		io.write_ptr(writer, &file_offset, size_of(i64), &n) or_return
		file_offset += int(file.size)
	}

	assert(n == int(zmex.tail))

	for &dir in zmex.dirs {
		for &file in dir.files {
			#partial switch file.type {
			case .Regular:
				dirname := get_dirname(zmex.dirnames, dir)
				fname := get_filename(zmex.filenames, file)
				path := os.join_path({dirname, fname}, context.temp_allocator) or_return
				input := os.open(path) or_return
				defer os.close(input)
				transfuse(writer, input) or_return
			case .Symlink:
				io.write_string(writer, file.metadata) or_return
			}
		}
	}
	for &file in zmex.files[all_file_count - root_file_count:] {
		#partial switch file.type {
		case .Regular:
			path := get_filename(zmex.filenames, file)
			input := os.open(path) or_return
			defer os.close(input)
			transfuse(writer, input) or_return
		case .Symlink:
			io.write_string(writer, file.metadata) or_return
		}
	}

	return nil
}

unarchive :: proc(filename: string) -> (zmex: zMEX, err: os.Error) {
	zmex.output = filename

	input := os.open(filename) or_return
	defer os.close(input)

	fi := os.fstat(input, context.temp_allocator) or_return

	if !is_zmex(input) do return {}, .Invalid_File

	br := os.to_reader(input)

	stage_buf: [8 * 1028]byte = ---
	stage: bufio.Reader

	bufio.reader_init_with_buf(&stage, br, stage_buf[:])
	reader := bufio.reader_to_stream(&stage)

	all_file_count: int
	root_file_count: int
	dir_count: int

	// Header
	io.read_ptr(reader, &all_file_count, size_of(i64)) or_return
	io.read_ptr(reader, &root_file_count, size_of(i64)) or_return
	io.read_ptr(reader, &dir_count, size_of(i64)) or_return
	io.read_ptr(reader, &zmex.tail, size_of(i64)) or_return

	zmex.dirs = make(#soa[dynamic]zMEX_Dir, dir_count) or_return
	zmex.files = make(#soa[dynamic]zMEX_File, all_file_count) or_return
	zmex.root = zmex.files[len(zmex.files) - int(root_file_count):]

	// Directories
	io.read_ptr(reader, raw_data(zmex.dirs.dirlen), size_of(i16) * dir_count) or_return
	io.read_ptr(reader, raw_data(zmex.dirs.offset), size_of(i64) * dir_count) or_return
	io.read_ptr(reader, raw_data(zmex.dirs.perm), size_of(i32) * dir_count) or_return
	io.read_ptr(reader, raw_data(zmex.dirs.file_count), size_of(i32) * dir_count) or_return

	dirname_size: int
	for dir in zmex.dirs {
		dirname_size += int(dir.dirlen)
	}

	resize(&zmex.dirnames.buf, dirname_size) or_return
	io.read_slice(reader, zmex.dirnames.buf[:]) or_return

	// Files
	io.read_ptr(reader, raw_data(zmex.files.filelen), size_of(i16) * all_file_count) or_return

	file_size: int
	for i in 0 ..< all_file_count {
		file := zmex.files[i]
		file_size += int(file.filelen)
	}

	resize(&zmex.filenames.buf, file_size) or_return
	io.read_slice(reader, zmex.filenames.buf[:]) or_return
	io.read_ptr(reader, raw_data(zmex.files.type), all_file_count) or_return
	io.read_ptr(reader, raw_data(zmex.files.fileoffset), size_of(i64) * all_file_count) or_return
	io.read_ptr(reader, raw_data(zmex.files.perm), size_of(i32) * all_file_count) or_return
	io.read_ptr(reader, raw_data(zmex.files.size), size_of(i64) * all_file_count) or_return
	io.read_ptr(reader, raw_data(zmex.files.offset), size_of(i64) * all_file_count) or_return

	x: int
	for &dir in zmex.dirs {
		dir.files = zmex.files[x:x + int(dir.file_count)]
		x += int(dir.file_count)
	}

	for &file in zmex.files {
		if file.type == .Symlink {
			os.seek(input, file.offset, .Start) or_return

			meta := make([]u8, file.size) or_return

			_, rerr := os.read_slice(input, meta[:])
			if rerr != nil {
				if rerr != .EOF do return
			}

			file.metadata = string(meta)
		}
	}

	return
}

extract :: proc {
	extract_file_to_ram,
	extract_file_to_fs,
	extract_to_fs,
}

extract_file_to_ram :: proc(
	zmex: zMEX,
	file: zMEX_File,
	allocator := context.allocator,
) -> (
	out: []byte,
	err: os.Error,
) {
	context.allocator = allocator
	out = make([]byte, file.size) or_return

	f := os.open(zmex.output) or_return
	defer os.close(f)

	os.seek(f, file.offset, .Start) or_return
	os.read(f, out) or_return

	return
}

extract_file_to_fs :: proc(zmex: zMEX, file: zMEX_File, out: ^os.File) -> (err: os.Error) {
	when ZMEX_DEBUG {
		fi := os.fstat(out, context.temp_allocator) or_return
		assert(fi.type == .Regular)
	}
	unimplemented()
}

extract_to_fs :: proc(zmex: zMEX, out: ^os.File) -> (err: os.Error) {
	when ZMEX_DEBUG {
		fi := os.fstat(out, context.temp_allocator) or_return
		assert(fi.type == .Directory)
	}
	unimplemented()
}

/*
Streams contents from src to dst.
*/
transfuse :: proc(dst: io.Stream, src: ^os.File, buf_size := 8 * 1024) -> (n: int, err: os.Error) {
	buf := make([]byte, buf_size, context.temp_allocator)
	defer delete(buf, context.temp_allocator)

	read_n: int
	for {
		read_n, err = os.read(src, buf)
		if read_n > 0 {
			n += io.write_slice(dst, buf[:read_n]) or_return
			continue
		}
		if err != nil {
			if err == .EOF do err = nil
			return
		}
	}
}

/*
Prints the zMEX archive, like ls
*/
print_zmex :: proc(zmex: zMEX, file := os.stdout) {
	for dir in zmex.dirs {
		print_file_permission(.Directory, dir.perm)
		fmt.printfln(" %s", get_name(zmex.dirnames, dir.dirlen, dir.offset))
		for f in dir.files {
			filename := get_name(zmex.filenames, f.filelen, f.fileoffset)
			if f.type == .Symlink {
				fmt.print(" ")
				print_file_permission(f.type, f.perm)
				fmt.fprintf(file, "%9d", f.size)
				when ZMEX_DEBUG {
					fmt.printfln(" [%d] %s -> %s", f.offset, filename, f.metadata)
				} else {
					fmt.printfln(" %s -> %s", filename, f.metadata)
				}
			} else if f.type == .Regular {
				fmt.print(" ")
				print_file_permission(f.type, f.perm)
				fmt.fprintf(file, "%9d", f.size)
				when ZMEX_DEBUG {
					fmt.printfln(" [%d] %s", f.offset, filename)
				} else {
					fmt.printfln(" %s", filename)
				}
			} else {
				unreachable()
			}
		}
		if len(dir.files) > 0 {
			fmt.println()
		}
	}
}

print_file_permission :: proc(type: File_Type, perm: os.Permissions, file := os.stdout) {
	buf: [10]u8
	mem.set(raw_data(buf[:]), '-', 10)

	#partial switch type {
	case .Directory:
		buf[0] = 'd'
	case .Symlink:
		buf[0] = 'l'
	case .Named_Pipe:
		buf[0] = 'p'
	case .Socket:
		buf[0] = 's'
	case .Block_Device:
		buf[0] = 'b'
	case .Character_Device:
		buf[0] = 'c'
	case:
	}

	if .Read_User in perm do buf[1] = 'r'
	if .Write_User in perm do buf[2] = 'w'
	if .Execute_User in perm do buf[3] = 'x'

	if .Read_Group in perm do buf[4] = 'r'
	if .Write_Group in perm do buf[5] = 'w'
	if .Execute_Group in perm do buf[6] = 'x'

	if .Read_Other in perm do buf[7] = 'r'
	if .Write_Other in perm do buf[8] = 'w'
	if .Execute_Other in perm do buf[9] = 'x'

	fmt.fprint(file, string(buf[:]))
}
