## Apps: one definition that runs natively and, with WasmPages, in the browser

"""
    init(::Type{A}) -> state

Defined by an app `A`: create the app's ImGui context (and any other, e.g. ImPlot's) and return the app's state. Called
once, before the backends are initialised for the context.
"""
function init end

"""
    ui!(::Type{A}, state)

Defined by an app `A`: one frame of the app's windows, called between `NewFrame()` and `Render()` with the state
[`init`](@ref) returned. Natively, returning `:imgui_exit_loop` ends [`run`](@ref).
"""
function ui! end

"""
    run(::Type{A}; backend = :GlfwOpenGL3, kwargs...)

Run app `A` natively: `set_backend(backend)`, `state = init(A)`, then [`render`](@ref) the current context calling
`ui!(A, state)` each frame. `kwargs` are `render`'s.
"""
function run(::Type{A}; backend::Symbol = :GlfwOpenGL3, kwargs...) where {A}
    set_backend(backend)
    state = init(A)
    render(GetCurrentContext(); kwargs...) do
        ui!(A, state)
    end
end

"""
    web_part(::Type{A}; clear_color = (0f0, 0f0, 0f0, 1f0)) -> WasmPages.Part

The part of a WasmPages module that runs app `A` in the browser: a canvas filling the page, the module's entry points
`cimgui_init` (calls [`init`](@ref)) and `cimgui_frame` (calls [`ui!`](@ref)), the CImGuiPack library built for
wasm64, and the page's driver calling them once and per animation frame. `clear_color`: the colour behind the app's
windows. `init(A)` must be inferred to return a concrete type. Implemented by the WasmPages extension.
"""
function web_part end
