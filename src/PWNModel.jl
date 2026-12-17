module PWNModel

using ArchGDAL
using Ark
using Random
using YAML

include("util/timer.jl")
include("util/shuffle.jl")

include("ecs/res/tick.jl")
include("ecs/res/termination.jl")
include("ecs/res/scheduler_control.jl")
include("ecs/system.jl")
include("ecs/config.jl")
include("ecs/sys/fixed_termination.jl")
include("ecs/observers.jl")
include("ecs/scheduler.jl")
include("ecs/stats.jl")
include("ecs/reporter/csv_reporter.jl")

include("comps/tree.jl")
include("comps/beetle.jl")
include("res/grid.jl")
include("res/grids.jl")
include("res/world_size.jl")
include("res/geo_reference.jl")
include("res/rng.jl")
include("res/time.jl")

include("util/attraction_field.jl")
include("util/density_seeding.jl")
include("util/comparison.jl")

include("sys/init_grids.jl")
include("sys/init_trees.jl")
include("sys/init_tree_stands.jl")
include("sys/init_from_tiff.jl")
include("sys/update_time.jl")
include("sys/disease_course.jl")
include("sys/random_release.jl")
include("sys/damage_trees.jl")
include("sys/beetle_emergence.jl")
include("sys/beetle_mortality.jl")
include("sys/beetle_movement.jl")
include("sys/beetle_movement_by_field.jl")
include("sys/nematode_infection.jl")
include("sys/colonization.jl")
include("sys/tree_attraction.jl")

include("obs/tree_population.jl")
include("obs/tree_damage.jl")
include("obs/tree_colonization.jl")
include("obs/maps/tree_colonization.jl")
include("obs/maps/beetles.jl")
include("obs/maps/tree_attraction.jl")
include("obs/maps/tree_attraction_source.jl")

include("util/print.jl")

include("app.jl")

function __init__()
    _init_timer()
end

export Scheduler, tps!, fps!, initialize!, step!, finalize!, run!, update_ui!
export run_model, julia_main

export WorldStats, ArchetypeStats, TableStats, EntityStats, world_stats

export Config, load_config, parse_config, apply!, allow_external_module

export RowObserver, header, row, CSV
export Rng, Tick, Time
export Termination, FixedTermination, SchedulerControl, next_tps
export Grid, NO_CELL, cell_index, cell_coords, TreeGrid, WorldSize
export GeoReference, to_cell, to_map
export HealthyTreeAttraction, DamagedTreeAttraction, FeedingInfectedBeetles
export Position, Damaged, Infected, Colonized
export BeetlePosition, LifeExpectancy, WalkDirection
export InitGrids, InitTrees, InitTreeStands, TreeStand, InitFromTiff, BandCriterion
export UpdateTime, DiseaseCourse, RandomRelease, DamageTrees, Colonization
export BeetleEmergence, EmergenceTick, BeetleMortality, BeetleMovement, BeetleMovementByField
export NematodeInfection
export TreeAttraction
export TreePopulation, TreeDamage, TreeColonization
export TreeColonizationMap, BeetlesMap, TreeAttractionMap, TreeAttractionSourceMap
export trees_to_string

end
