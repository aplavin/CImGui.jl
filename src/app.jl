## Apps: one definition that runs natively and, with WasmPages, in the browser

"""
    init(::Type{A}, args...) -> state

Defined by an app `A`: create the app's ImGui context (and any other, e.g. ImPlot's) and return the app's state. Called
once, before the backends are initialised for the context: natively with [`run`](@ref)'s `args`, in the browser
([`web_part`](@ref)) without.
"""
function init end

"""
    ui!(::Type{A}, state)

Defined by an app `A`: one frame of the app's windows, called between `NewFrame()` and `Render()` with the state
[`init`](@ref) returned. Returning `:imgui_exit_loop` ends the loop: natively [`run`](@ref) returns, in the browser
([`web_part`](@ref)) the page says the app stopped.
"""
function ui! end

"""
    run(::Type{A}, args...; backend = :GlfwOpenGL3, kwargs...) -> state

Run app `A` natively: `set_backend(backend)`, `state = init(A, args...)`, then [`render`](@ref) the current context
calling `ui!(A, state)` each frame, until the window closes or `ui!` returns `:imgui_exit_loop`; return `state`.
`kwargs` are `render`'s, but `wait`: `run` waits for the loop to end.
"""
function run(::Type{A}, args...; backend::Symbol = :GlfwOpenGL3, kwargs...) where {A}
    haskey(kwargs, :wait) && throw(ArgumentError("run waits for the app's loop to end: no `wait` keyword"))
    set_backend(backend)
    state = init(A, args...)
    render(GetCurrentContext(); kwargs...) do
        ui!(A, state)
    end
    state
end

"""
    render_frame(ui, clear) -> ui()

One frame of the GLFW and OpenGL 3 backends, the same natively and in the browser: ImGui's new frame, `ui()` (the
windows), `Render()`, `clear()` (the backend's: the framebuffer's viewport and background), then ImGui's draw data
drawn.
"""
function render_frame(ui::U, clear::C) where {U, C}
    lib.ImGui_ImplOpenGL3_NewFrame()
    lib.ImGui_ImplGlfw_NewFrame()
    NewFrame()
    result = ui()
    Render()
    clear()
    lib.ImGui_ImplOpenGL3_RenderDrawData(Ptr{Cint}(GetDrawData()))   # declared `Ptr{Cint}` in the bindings
    result
end

"""
    web_part(::Type{A}; clear_color = (0, 0, 0, 1), exports = []) -> WasmPages.Part

The part of a WasmPages module that runs app `A` in the browser as [`run`](@ref) does natively: a canvas filling the
page, the C library CImGuiPack built for wasm64, and one entry point, `cimgui_main`, which calls `init(A)`, creates
the GLFW window on the canvas and runs the loop of frames, suspended until each animation frame (WebAssembly
JavaScript Promise Integration: Chrome 137, Firefox 153, Safari 27 or later; elsewhere the page says it cannot start),
until `ui!` returns `:imgui_exit_loop`. `clear_color`: the colour behind the app's windows. One app per page, its type
`A` concrete (`struct MyApp end`, or `MyApp{P}` with all its parameters). The
page's `wasmPages.frames`: the number of animation frames the loop waited for.

`exports`: `f => argtypes` pairs, each an entry point named `nameof(f)` that returns `f(state, args...)` (`args` of the
types `argtypes`) with the app's state, for the page's own code and tests to read or change the app between frames.
Each `f` is a function without captured values. Like every export of the module, they return promises. The state is
read with the type `Base.promote_op(CImGui.init, Type{A})` as the module infers it, which must be concrete: else
building the page fails.

Implemented by the WasmPages extension.
"""
function web_part end
