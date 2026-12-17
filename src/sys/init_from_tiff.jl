"""
    BandCriterion(; band, compare, value)

A criterion for selecting cells by the value of a TIFF band, for
[`InitFromTiff`](@ref).

It is fulfilled where "<band value> <compare> <value>" is true, e.g.
"canopy_cover gt 0.5". It is never fulfilled in cells where the band has no data.

# Arguments

  - `band`: name (GDAL description) of the band.
  - `compare`: operator for comparing band values to `value`, one of `"eq"`,
    `"lt"`, `"le"`, `"gt"` and `"ge"`.
  - `value`: value to compare band values to.
"""
struct BandCriterion
    band::String
    compare::Comparison
    value::Float64
end

function BandCriterion(; band::AbstractString, compare::AbstractString, value::Real)
    return BandCriterion(band, Comparison(compare), value)
end

"""
    InitFromTiff(; path, any_of, damage_prevalence, beetle_prevalence)

Initializes the world size, the geo-reference, the tree grid and the trees from
one or more bands of a GeoTIFF file.

A tree is created in each cell that fulfills at least one of the criteria in
`any_of`. Damage and beetle colonization of trees are initialized like in
`InitTrees`.

# Arguments

  - `path`: path to the GeoTIFF file. Requires a projected coordinate system
    with square cells of a whole-metre size.
  - `any_of`: list of [`BandCriterion`](@ref)s for cells with trees, at least one.
    In a config file, a list of mappings with the fields of `BandCriterion`,
    without a `type` key.
  - `damage_prevalence`: probability of a tree to be damaged.
  - `beetle_prevalence`: probability of a damaged tree to be colonized.
"""
struct InitFromTiff <: System
    path::String
    any_of::Vector{BandCriterion}
    damage_prevalence::Float64
    beetle_prevalence::Float64
end

function InitFromTiff(;
    path::AbstractString,
    any_of::AbstractVector,
    damage_prevalence::Real,
    beetle_prevalence::Real,
)
    criteria = BandCriterion[_band_criterion(c) for c in any_of]
    return InitFromTiff(path, criteria, damage_prevalence, beetle_prevalence)
end

_band_criterion(c::BandCriterion) = c
# From a config file: same checks for unknown and missing keys as for any other config entry.
_band_criterion(c::AbstractDict) = _construct(BandCriterion, c)

function initialize!(s::InitFromTiff, w::World)
    if isempty(s.any_of)
        throw(ArgumentError("$(s.path): need at least one criterion in any_of"))
    end

    # TODO: For systematic experiments with multiple model runs from a single
    # startup, read and process the TIFF data only once, and re-use it when
    # initializing the individual runs.
    ArchGDAL.read(s.path) do ds
        _init_resources!(s, w, ds)
        _init_trees!(s, w, _select_cells(s, ds))
    end
    return nothing
end

function _init_resources!(s::InitFromTiff, w::World, ds::ArchGDAL.AbstractDataset)
    wkt = ArchGDAL.getproj(ds)
    if isempty(wkt)
        throw(ArgumentError("$(s.path): no coordinate reference system"))
    end
    if ArchGDAL.importWKT(crs -> ArchGDAL.GDAL.osrisgeographic(crs) != 0, wkt)
        throw(ArgumentError("$(s.path): CRS is in degrees, need a projected CRS in metres"))
    end

    gt = _geotransform(s, ds)
    dx, dy = abs(gt[2]), abs(gt[6])
    cell_size = round(Int, dx)
    if cell_size <= 0 || abs(dx - cell_size) > 1e-6 || abs(dy - dx) > 1e-6
        throw(ArgumentError("$(s.path): need square cells with a whole-metre size, got $dx x $dy"))
    end

    width, height = Int(ArchGDAL.width(ds)), Int(ArchGDAL.height(ds))
    add_resource!(w, WorldSize(; width=width * cell_size, height=height * cell_size, cell_size=cell_size))

    # The TIFF's origin is its upper-left corner, with a negative cell height.
    xll, yll = min(gt[1], gt[1] + width * gt[2]), min(gt[4], gt[4] + height * gt[6])
    add_resource!(w, GeoReference(xll, yll, cell_size))

    add_resource!(w, TreeGrid(width, height, cell_size))
    return nothing
end

# _geotransform returns the 6 coefficients of the transformation from pixel to
# map coordinates: x = gt[1] + col*gt[2] + row*gt[3], y = gt[4] + col*gt[5] + row*gt[6].
#
# Calls GDAL directly, as ArchGDAL.getgeotransform passes a raw pointer without
# protecting the array, and returns a default if there is no transformation.
function _geotransform(s::InitFromTiff, ds::ArchGDAL.AbstractDataset)
    gt = zeros(Cdouble, 6)
    if ArchGDAL.GDAL.gdalgetgeotransform(ds, gt) != ArchGDAL.GDAL.CE_None
        throw(ArgumentError("$(s.path): not geo-referenced"))
    end
    return gt
end

# _init_trees! creates trees in all selected cells, as returned by _select_cells.
function _init_trees!(s::InitFromTiff, w::World, selected::Matrix{Bool})
    trees = get_resource(w, TreeGrid)
    rng = get_resource(w, Rng)

    # Not pre-allocated for all cells, as landscapes can be large but sparse.
    cells = Position[]
    damaged = Position[]
    colonized = Position[]

    for y in 1:trees.grid.height, x in 1:trees.grid.width
        if !selected[x, y]
            continue
        end
        r = rand(rng)
        if r < s.damage_prevalence
            if r < s.damage_prevalence * s.beetle_prevalence
                push!(colonized, Position(x, y))
            else
                push!(damaged, Position(x, y))
            end
        else
            push!(cells, Position(x, y))
        end
    end

    new_entities!(w, length(cells), (Position,)) do (entities, positions)
        for i in eachindex(entities)
            positions[i] = cells[i]
            trees.grid[cells[i].x, cells[i].y] = entities[i]
        end
    end

    new_entities!(w, length(damaged), (Position, Damaged)) do (entities, positions, _)
        for i in eachindex(entities)
            positions[i] = damaged[i]
            trees.grid[damaged[i].x, damaged[i].y] = entities[i]
        end
    end

    new_entities!(w, length(colonized), (Position, Damaged, Colonized)) do (entities, positions, _, _)
        for i in eachindex(entities)
            positions[i] = colonized[i]
            trees.grid[colonized[i].x, colonized[i].y] = entities[i]
        end
    end
    return nothing
end

# _select_cells returns which cells fulfill any criterion, as a matrix indexed
# [x, y] like the model's grids, i.e. y = 1 is the southern edge.
#
# Goes band by band instead of cell by cell, as the bands' value types are only
# known at runtime. That way, also only one band at a time is kept in memory.
function _select_cells(s::InitFromTiff, ds::ArchGDAL.AbstractDataset)
    selected = fill(false, Int(ArchGDAL.width(ds)), Int(ArchGDAL.height(ds)))
    for c in s.any_of
        band = _find_band(s, ds, c.band)
        _select!(selected, c, _read_band(band), _read_mask(band))
    end
    return selected
end

# _select! adds the cells that have data and fulfill the criterion to selected.
# The values and mask must be as returned by _read_band and _read_mask.
function _select!(selected::Matrix{Bool}, c::BandCriterion, values::Matrix, mask::Union{Matrix{UInt8},Nothing})
    for y in axes(selected, 2)
        # Row 1 is the northern edge in the TIFF, but the southern edge in the grid.
        row = size(values, 2) + 1 - y
        for x in axes(selected, 1)
            if !isnothing(mask) && mask[x, row] == 0
                continue
            end
            selected[x, y] |= c.compare(Float64(values[x, row]), c.value)
        end
    end
    return nothing
end

# _read_band reads the values of a band, as a matrix indexed [column, row].
#
# Values are as in the file, incl. nodata values (e.g. NaN), and row 1 is the
# northern edge.
_read_band(band::ArchGDAL.AbstractRasterBand) = ArchGDAL.read(band)

# _read_mask reads the validity mask of a band, indexed like the values from
# _read_band: 0 for cells without data, i.e. cells that have the nodata value or
# are masked in the file. Returns nothing if all cells are valid.
function _read_mask(band::ArchGDAL.AbstractRasterBand)
    if ArchGDAL.GDAL.gdalgetmaskflags(band) & ArchGDAL.GDAL.GMF_ALL_VALID != 0
        return nothing
    end
    return ArchGDAL.read(ArchGDAL.getmaskband(band))
end

# _find_band returns the band with the given name.
function _find_band(s::InitFromTiff, ds::ArchGDAL.AbstractDataset, name::String)
    names = [ArchGDAL.GDAL.gdalgetdescription(ArchGDAL.getband(ds, i)) for i in 1:ArchGDAL.nraster(ds)]
    index = findfirst(==(name), names)
    if isnothing(index)
        throw(ArgumentError("$(s.path): no band \"$name\", available bands: $names"))
    end
    return ArchGDAL.getband(ds, index)
end
