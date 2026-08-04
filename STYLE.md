# Style

## Documentation

Documentation associated to a global declaration has to be enclosed in `/* */`. It's not programatic, use human language.

```odin
/*
Deinitializes memory created by foo and bar.

"ptr" must not be nil.

Example:

  ptr1, err := foo()
  baz(ptr1)

  ptr2, err := bar()
  baz(ptr2)

Returns if the memory was deintialized.
*/
baz :: proc(ptr: rawptr) -> bool
```

Points to consider:

- Comments must not pass over 80 columns.
- Markdown is allowed; otherwise prefer plain text.
- Code example must be indented with with two spaces, and a newline before the heading and after the end of the example, if more content follows.
  - If the procedure is part of a sequence, show the full example.

Documentation alone isn't enforceable. If it's appliable, use enforceable documentation:

```odin
foo :: proc(i: int) {
    assert(i > 0, "'i' must be positive")
}

Big :: struct {
    x, y: int,
}
#assert(size_of(Big) == 16)
#assert(align_of(Big) == 8)
```

## Naming conventions

Same as Odin's [naming and style convention](https://github.com/odin-lang/examples/wiki/Naming-and-style-convention).

## Code formatting

- Inline, when possible.
- No brace wrapping (Allman style)
- Tab for indentation.
- `100` character column limit.

Take advantage of `odinfmt.json`, that it will already do the dirty work for you.

`80` character column limit is preferrable, over `100`. However, because naming isn't abbreviated like in C style programming, the limit is hit very quickly.

## Procedures

- Procedure name abbreviation to a single letter per meaning of word is disallowed. Things like `context` to `ctx` is fine.
- Only pass parameters by pointer, if their state is being modified.

## Nil

TBD.

The problem:

```odin
Field :: struct {
	using node:    Node,
	docs:          ^Comment_Group, // possibly nil
	names:         []^Expr, // Could be polymorphic
	type:          ^Expr,
	default_value: ^Expr, // possibly nil
	tag:           tokenizer.Token,
	flags:         Field_Flags,
	comment:       ^Comment_Group, // possibly nil
}
```

If `default_value` can be guaranteed to never be nil in the user code, it's a win compared to an optional.

## Imports and dependencies

Imports go at the bottom of the file. If a import name is given an alias, make it consistent across the entire project.

The Odin convention is to put them at the top, but because putting them anywhere is possible, I've chosen to do it at the bottom. There is a major complaint about it being a bad idea and obfuscate it's dependencies, but in reality the dependencies don't really matter much in Odin. Just for the sake of comparation, Zig would be hellish if this was done at the end of the file.

Odin's convention to dependencies is to vendor things, so you likely have a `vendor` directory in the root of the project, and you know what is being used, if that's the concern. Also, imports don't bring symbols from a single file, which would likely pollute the file namespace very quickly, but from the whole package, which by it's nature is equivalent to include every file from the package, and from the files from the current directory **implicitly**.

## Userspace

The use of `@(private)` is discouraged; prefer prefixing things with `_` as per the Odin's internal naming convention. Let the user mess around, if they need to.

When private really makes sense?

```odin
@(private)
tprintf :: fmt.tprintf // global aliasing

@(private = "file")
T :: testing.T

// repetitive simple things, although this is unrealistic
foo1 :: proc() { baz(1,1) }
foo2 :: proc() { baz(1,2) }
foo3 :: proc() { baz(1,3) }
foo4 :: proc() { baz(1,4) }
@(private)
baz :: proc(x, y: i32) -> i32 { return x + y }

// The nature of this struct was meant for foo and bar, and not
// for anything else
foo :: proc() -> Struct { /* ... */ }
bar :: proc(s: Struct) { /* ... */ }
baz :: proc() {
    s := foo()
    bar(s)
}

@(private)
Struct :: struct {
    x, y: i32,
}

import "core:fmt"
import "core:testing"
```

It's fine to break `_foo` as much as you want, but avoid breaking `foo`.

## Tests

Write tests alongside their package, in a dedicated `test.odin` file, and taking advantage of the `#+test` build tag.
