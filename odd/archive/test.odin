package odd_archive

import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"

@(test)
_basic :: proc(t: ^testing.T) {
	zmex, extracted: zMEX
	err: os.Error
	if zmex, err = prepare({"test.odin", "zmex.odin"}); err != nil {
		assert(false, fmt.tprintf("%s", os.error_string(err)))
	}
	if err = archive(&zmex, "test.zmex"); err != nil {
		assert(false, fmt.tprintf("%s", os.error_string(err)))
	}
	if extracted, err = unarchive("test.zmex"); err != nil {
		assert(false, fmt.tprintf("%s", os.error_string(err)))
	}

	for i in 0 ..< len(zmex.dirs) {
		a := zmex.dirs[i]
		b := zmex.dirs[i]
		assert(a.dirlen == b.dirlen)
		assert(a.file_count == b.file_count)
		assert(a.offset == b.offset)
		assert(a.perm == b.perm)
	}

	for i in 0 ..< len(zmex.files) {
		a := zmex.files[i]
		b := zmex.files[i]
		assert(a.filelen == b.filelen)
		assert(a.fileoffset == b.fileoffset)
		assert(a.offset == b.offset)
		assert(a.perm == b.perm)
		assert(a.type == b.type)
		assert(a.metadata == b.metadata)
	}

	assert(zmex.tail == extracted.tail)

	assert(mem.compare(zmex.dirnames.buf[:], extracted.dirnames.buf[:]) == 0)
	assert(mem.compare(zmex.filenames.buf[:], extracted.filenames.buf[:]) == 0)

	_test_contents(zmex, extracted)
}

_test_contents :: proc(zmex, extracted: zMEX) {
	a, b: []byte
	err: os.Error
	if a, err = extract_file_to_ram(zmex, zmex.files[0], context.temp_allocator); err != nil {
		assert(false, fmt.tprintf("%s", os.error_string(err)))
	}
	if b, err = extract_file_to_ram(extracted, extracted.files[0], context.temp_allocator);
	   err != nil {
		assert(false, fmt.tprintf("%s", os.error_string(err)))
	}

	assert(string(a) == string(b))
}
