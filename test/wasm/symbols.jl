# Every C function CImGui.jl and ImPlot.jl call (their `ccall`s, read off the methods' lowered code) is defined in the
# library built for wasm64: else an app calling it fails to link.

"""
The lowered code of method `m` of `g`; of a generated method (the bindings' variadic C functions), as generated for
no variadic arguments: the function it calls is the same for any.
"""
lowered(g, m::Method) = isdefined(m, :generator) ? only(code_lowered(g, NTuple{m.nargs - 2, Any})) :
                        Base.uncompressed_ir(m)

"The names of the C functions `mod`'s functions call."
function ccall_targets(mod::Module)
    out = Set{String}()
    for n in names(mod; all = true)
        isdefined(mod, n) || continue
        g = getfield(mod, n)
        g isa Function && parentmodule(g) === mod || continue
        for m in methods(g), s in lowered(g, m).code
            Meta.isexpr(s, :foreigncall) && Meta.isexpr(s.args[1], :tuple) && s.args[1].args[1] isa QuoteNode || continue
            push!(out, string(s.args[1].args[1].value))
        end
    end
    out
end

"The global symbols defined in the archive."
defined_symbols(archive) =
    Set(String(p[3]) for p in split.(eachline(`$(WasmPages.llvm_nm()) -g --defined-only $archive`))
        if length(p) == 3)

@testset "functions: bindings vs wasm64 library" begin
    called = union(ccall_targets(CImGui.lib), ccall_targets(ImPlot))
    missing_ = sort!(collect(setdiff(called, defined_symbols(joinpath(PREFIX, "lib", "libcimgui.a")))))
    foreach(println, missing_)
    @test isempty(missing_)
    @test length(called) == 2502
end
