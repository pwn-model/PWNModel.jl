# BeetleMovementRobinet system. Mirrors the sibling Go implementation's
# `sys.BeetleMovementRobinet`.
#
# Port of the dispersal model of Monochamus galloprovincialis by C. Robinet
# (INRA Orléans, 2018; see robinet_model.R and robinet_model.md): an
# uncorrelated random walk with daily steps, independent of trees.
#
# Each movement step is one day. Beetles rest for initial_resting_days after
# emergence, and for resting_days after each day on which flight is possible.
# As in the original, this rest schedule depends on age only, not on whether
# a beetle actually flew. On flight days, a beetle flies with a probability
# depending on its maturation status, an exponentially distributed distance
# in a uniformly random direction. Beetles leaving the world die.
#
# Each day, a beetle is in feeding mode during the maturation feeding period
# (duration_feeding), and with feeding_probability after it, else in egg
# laying mode. As in BeetleMovement, it is counted in FeedingInfectedBeetles
# if the cell it is in at the end of the day holds healthy trees (feeding
# mode) or damaged trees (egg laying mode), according to the presence grids
# of the tree attraction resources.
#
# Defaults of the original R code (function disp in robinet_model.R),
# translated to this system's parameters:
#
#     steps_per_tick:              7     # Daily steps in weekly ticks; implied by the daily time step.
#     distance_per_step_immature:  1340  # 0.67 * alpha, at emergence.
#     distance_per_step_mature:    2000  # alpha.
#     flight_probability_immature: 0.45  # pfimmat.
#     flight_probability_mature:   0.61  # pfmat.
#     duration_feeding:            3     # Maturation at age 20 days, rounded to whole weeks (21 days).
#     resting_days:                1     # repos.
#     initial_resting_days:        12    # reposini.
#
# The original increases the immature mean distance by 0.016 * alpha
# (32 m) per day, reaching 0.99 * alpha on the last immature day rather
# than alpha at maturation, as here. feeding_probability has no counterpart
# in the original, which does not model feeding or egg laying. The
# original's adult longevity (agemax, 120 days) is not a parameter of this
# system (see BeetleEmergence).
#
# Exponential flight distances are drawn via randexp(rng.xoshiro), like in
# BeetleEmergence, to match the Go implementation's util.ExpFloat64.
mutable struct BeetleMovementRobinet <: System
    # Movement steps (days) per tick.
    const steps_per_tick::Int
    # Mean flight distance, in meters, of beetles at emergence. Increases
    # linearly with age to distance_per_step_mature at the end of maturation
    # feeding.
    const distance_per_step_immature::Float64
    # Mean flight distance, in meters, of mature beetles.
    const distance_per_step_mature::Float64
    const flight_probability_immature::Float64 # Per flight day.
    const flight_probability_mature::Float64   # Per flight day.
    const duration_feeding::Int                # Maturation feeding period, in ticks.
    # feeding_probability is the probability that a beetle past
    # duration_feeding feeds on a given day.
    const feeding_probability::Float64
    const resting_days::Int         # Rest days after each flight day.
    const initial_resting_days::Int # Rest days after emergence.

    _feeding_infected::Grid{UInt32}

    # _to_remove is a reused buffer for beetles that left the world.
    _to_remove::Vector{Entity}

    _distance_in_cells::Float64
    _distance_imm_in_cells::Float64
    _distance_slope::Float64 # Increase of the immature mean flight distance per day, in cells.
    _feeding_days::Int       # Maturation feeding period, in days.

    function BeetleMovementRobinet(
        steps_per_tick::Int, distance_per_step_immature::Float64, distance_per_step_mature::Float64,
        flight_probability_immature::Float64, flight_probability_mature::Float64, duration_feeding::Int,
        feeding_probability::Float64, resting_days::Int, initial_resting_days::Int,
    )
        return new(
            steps_per_tick, distance_per_step_immature, distance_per_step_mature,
            flight_probability_immature, flight_probability_mature, duration_feeding,
            feeding_probability, resting_days, initial_resting_days,
            Grid(0, 0, 1, UInt32(0)), Entity[],
            0.0, 0.0, 0.0, 0,
        )
    end
end

BeetleMovementRobinet(;
    steps_per_tick::Int, distance_per_step_immature::Float64, distance_per_step_mature::Float64,
    flight_probability_immature::Float64, flight_probability_mature::Float64, duration_feeding::Int,
    feeding_probability::Float64, resting_days::Int, initial_resting_days::Int,
) = BeetleMovementRobinet(
    steps_per_tick,
    distance_per_step_immature,
    distance_per_step_mature,
    flight_probability_immature,
    flight_probability_mature,
    duration_feeding,
    feeding_probability,
    resting_days,
    initial_resting_days,
)

function initialize!(s::BeetleMovementRobinet, w::World)
    ws = get_resource(w, WorldSize)
    s._feeding_infected = Grid(ws.width, ws.height, ws.cell_size, UInt32(0))

    add_resource!(w, FeedingInfectedBeetles(s._feeding_infected))

    s._feeding_days = s.duration_feeding * s.steps_per_tick
    s._distance_in_cells = s.distance_per_step_mature / ws.cell_size
    s._distance_imm_in_cells = s.distance_per_step_immature / ws.cell_size
    s._distance_slope = (s._distance_in_cells - s._distance_imm_in_cells) / s._feeding_days
end

function update!(s::BeetleMovementRobinet, w::World)
    tick = get_resource(w, Time).tick
    rng = get_resource(w, Rng)

    healthy = get_resource(w, HealthyTreeAttraction).presence
    damaged = get_resource(w, DamagedTreeAttraction).presence

    fill!(s._feeding_infected, UInt32(0))

    for (entities, beetle_positions, emergence_ticks) in Query(w, (BeetlePosition, EmergenceTick))
        for i in eachindex(entities)
            pos = beetle_positions[i]
            x, y = pos.x, pos.y
            age_at_tick_start = (tick - emergence_ticks[i].tick_of_emergence) * s.steps_per_tick

            for step in 0:(s.steps_per_tick-1)
                age = age_at_tick_start + step # In days. 0 on the day of emergence.
                immature = age < s._feeding_days

                if is_flight_day(s, age)
                    prob, mean_dist = s.flight_probability_mature, s._distance_in_cells
                    if immature
                        prob = s.flight_probability_immature
                        mean_dist = s._distance_imm_in_cells + s._distance_slope * age
                    end
                    if rand(rng) < prob
                        dist = randexp(rng.xoshiro) * mean_dist
                        dx, dy = random_direction(rng)
                        # Go's math.Round rounds halves away from zero,
                        # Julia's default round to even.
                        x += round(Int, dx * dist, RoundNearestTiesAway)
                        y += round(Int, dy * dist, RoundNearestTiesAway)
                        if !checkbounds(Bool, s._feeding_infected, x, y)
                            # The beetle left the world and dies.
                            push!(s._to_remove, entities[i])
                            break
                        end
                    end
                end

                presence = (immature || rand(rng) < s.feeding_probability) ? healthy : damaged
                if presence[x, y]
                    s._feeding_infected[x, y] += UInt32(1)
                end
            end

            beetle_positions[i] = BeetlePosition(x, y)
        end
    end

    for e in s._to_remove
        remove_entity!(w, e)
    end
    empty!(s._to_remove)
end

# is_flight_day returns whether beetles of the given age, in days, can fly:
# after the initial rest, every (resting_days+1)-th day.
function is_flight_day(s::BeetleMovementRobinet, age::Int)
    return age >= s.initial_resting_days && (age - s.initial_resting_days) % (s.resting_days + 1) == 0
end
