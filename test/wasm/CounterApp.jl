# An app whose `init` connects to an Isolates service, a counter: each of the first 100 frames sends `Add(2)`, the button
# `Add(1)`; the window shows the total the service replies.
module CounterApp

import CImGui as ig
import Isolates
using Isolates: Service, connect, send, foreach_received

struct Add
    k::Int64
end
struct Total
    n::Int64
end

mutable struct Counter{L}
    const link::L
    n::Int64
    changed::Bool
end
Counter(link) = Counter(link, 0, false)
Isolates.receive!(c::Counter, m::Add) = (c.n += m.k; c.changed = true)
Isolates.busy(c::Counter) = c.changed
Isolates.step!(c::Counter) = (send(c.link, Total(c.n)); c.changed = false)
const COUNTER = Service(Counter, Tuple{Add}, Tuple{Total})

struct App end

mutable struct State{L}
    const link::L
    total::Int64
    sent::Int64
    clicks::Int64
    button::NTuple{2, Float32}   # the button's centre
end

function ig.init(::Type{App})
    ig.CreateContext()
    ig.GetIO().IniFilename = C_NULL
    State(connect(COUNTER), 0, 0, 0, (0f0, 0f0))
end

function ig.ui!(::Type{App}, s::State)
    foreach_received(m -> (s.total = m.n), s.link)
    ig.SetNextWindowPos((0, 0))
    ig.SetNextWindowSize((300, 200))
    ig.Begin("Counter")
    if ig.Button("Add 1")
        send(s.link, Add(1))
        s.clicks += 1
    end
    lo, hi = ig.GetItemRectMin(), ig.GetItemRectMax()
    s.button = ((lo.x + hi.x) / 2, (lo.y + hi.y) / 2)
    ig.Text(string("total ", s.total))
    ig.End()
    if s.sent < 100
        send(s.link, Add(2))
        s.sent += 1
    end
    nothing
end

## exports of the test page

test_total(s::State) = Int32(s.total)
test_clicks(s::State) = Int32(s.clicks)
"Coordinate `i` of the button's centre."
test_button(s::State, i::Int32) = s.button[i]
const EXPORTS = [test_total => (), test_clicks => (), test_button => (Int32,)]

end
