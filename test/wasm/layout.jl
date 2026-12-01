# CImGui.jl and ImPlot.jl hard-code the layout of cimgui's structs (as generated from a native build): sizes, field
# offsets and bit-fields. They must be those of the structs as compiled for wasm64. A probe program, compiled for wasm64
# with the library's own defines against its installed headers, prints the real layout of every struct of cimgui's
# generator data (share/*/structs_and_enums.json); the bindings' layout is read off the loaded packages: `sizeof`,
# `fieldoffset`, and the `getproperty(::Ptr{T}, f)` accessors called on a null pointer.

const BINDINGS = (CImGui.lib, ImPlot)

"The `-D` flags the library's cimgui.cpp was compiled with (share/compile_commands.json)."
function library_defines()
    commands = JSON.parsefile(joinpath(PREFIX, "share", "compile_commands.json"))
    command = only(c["command"] for c in commands if endswith(c["file"], "/cimgui/cimgui.cpp"))
    filter(startswith("-D"), Base.shell_split(command))
end

"`(struct, [(field, is bit-field)])` of the generator data, as C names them."
function generator_structs()
    out = Tuple{String, Vector{Tuple{String, Bool}}}[]
    for lib in ("cimgui", "cimplot", "cimnodes")
        d = JSON.parsefile(joinpath(PREFIX, "share", lib, "structs_and_enums.json"))
        templated = keys(get(d, "templated_structs", Dict()))
        for (s, fields) in d["structs"]
            s in templated && continue
            names = Tuple{String, Bool}[]
            for f in fields
                if haskey(f, "bitfield")
                    push!(names, (f["name"], true))
                elseif (m = match(r"^[A-Za-z_]\w*", f["name"])) !== nothing
                    push!(names, (m.match, false))
                elseif !isempty(f["name"])   # an array size the generator split off into the name: the name is in the type
                    push!(names, (match(r"(\w+)\[", f["type"])[1], false))
                else                         # an anonymous union: each member
                    append!(names, ((m[1], false) for m in eachmatch(r"(\w+)(?:\[\w+\])?;", f["type"])))
                end
            end
            push!(out, (s, names))
        end
    end
    out
end

"A C program printing `S <struct> <size>`, `F <struct>.<field> <offset>` and `B <struct>.<field> <first bit> <width>`."
function probe_source(structs)
    io = IOBuffer()
    println(io, """
        #define CIMGUI_DEFINE_ENUMS_AND_STRUCTS
        #include "cimgui.h"
        #include "cimplot.h"
        #include "cimnodes.h"
        #include <stdio.h>
        #include <stddef.h>
        #include <string.h>
        static void bits(const char *name, const unsigned char *p, size_t n) {
          long first = -1, count = 0;
          for (size_t i = 0; i < 8 * n; i++) if (p[i / 8] >> (i % 8) & 1) { if (first < 0) first = (long)i; count++; }
          printf("B %s %ld %ld\\n", name, first, count);
        }
        int main(void) {""")
    for (s, fields) in structs
        println(io, "  printf(\"S $s %zu\\n\", sizeof($s));")
        for (f, bitfield) in fields
            if bitfield   # its bits: those set by assigning all ones
                println(io, "  { _Alignas($s) static unsigned char b[sizeof($s)]; memset(b, 0, sizeof b); ",
                        "(($s *)b)->$f = -1; bits(\"$s.$f\", b, sizeof b); }")
            else
                println(io, "  printf(\"F $s.$f %zu\\n\", offsetof($s, $f));")
            end
        end
    end
    println(io, "  return 0;\n}")
    String(take!(io))
end

"The probe's output, compiled for wasm64 and run in Node."
function wasm64_layout(structs)
    mktempdir() do dir
        write(joinpath(dir, "probe.c"), probe_source(structs))
        run(`$(WasmPages.emcc()) -m64 -w $(library_defines()) -I$(joinpath(PREFIX, "include"))
             $(joinpath(dir, "probe.c")) -o $(joinpath(dir, "probe.js"))`)
        readlines(`$(NodeJS_24_jll.node()) $(joinpath(dir, "probe.js"))`)
    end
end

"The bindings' type of the C struct `s`, or nothing."
function binding_type(s)
    for m in BINDINGS
        isdefined(m, Symbol(s)) || continue
        T = getfield(m, Symbol(s))
        T isa DataType && isstructtype(T) && return T
    end
    nothing
end

has_accessor(T) = any(m -> m.sig == Tuple{typeof(getproperty), Ptr{T}, Symbol}, methods(getproperty, (Ptr{T}, Symbol)))

"The bindings' layout of field `f` of `T`: `(offset,)`, `(first bit, width)` of a bit-field, or nothing if unknown."
function binding_field(T, f::Symbol)
    if has_accessor(T)
        r = try getproperty(Ptr{T}(C_NULL), f) catch; nothing end
        r isa Ptr && return (Int(r),)
        r isa Tuple{Ptr, Integer, Integer} && return (8 * Int(r[1]) + r[2], Int(r[3]))
    end
    hasfield(T, f) ? (Int(fieldoffset(T, Base.fieldindex(T, f))),) : nothing
end

@testset "struct layouts: bindings vs wasm64" begin
    structs = generator_structs()
    mismatches, nstructs, nfields = String[], 0, 0
    for line in wasm64_layout(structs)
        kind, key, vals... = split(line)
        vals = parse.(Int, vals)
        s, f = kind == "S" ? (key, nothing) : split(key, '.')
        T = binding_type(s)
        T === nothing && (kind == "S" && push!(mismatches, "$s: not in the bindings"); continue)
        if kind == "S"
            nstructs += 1
            sizeof(T) == only(vals) || push!(mismatches, "size of $s: bindings $(sizeof(T)), wasm64 $(only(vals))")
        else
            nfields += 1
            b = binding_field(T, Symbol(f))
            b == Tuple(vals) || push!(mismatches, "$key: bindings $(something(b, "none")), wasm64 $(Tuple(vals))")
        end
    end
    foreach(println, mismatches)
    @test isempty(mismatches)
    # every struct and field of the generator data was probed
    @test nstructs == length(structs) == 166
    @test nfields == sum(length ∘ last, structs)
end
