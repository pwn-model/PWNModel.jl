"""
GeoReference resource. Converts between map coordinates and cells of the
tree grid.

Cell (1, 1) is the lower-left (south-western) cell of the grid, so x and y
increase with the map coordinates.

Only present if the landscape is geo-referenced, e.g. when it was read from
a GeoTIFF.
"""
struct GeoReference
    xll::Float64   # X coordinate of the grid's outer lower-left corner, in meters.
    yll::Float64   # Y coordinate of the grid's outer lower-left corner, in meters.
    cell_size::Int # Cell size of the tree grid in meters.
end

"""
    to_cell(g::GeoReference, x::Real, y::Real) -> Tuple{Int,Int}

Returns the (1-based) cell that contains the given map coordinates.

The returned cell is outside the grid if the coordinates are.
"""
function to_cell(g::GeoReference, x::Real, y::Real)
    # Floor instead of truncating, so that coordinates just outside the
    # western and southern edges don't end up in cell 1.
    return floor(Int, (x - g.xll) / g.cell_size) + 1, floor(Int, (y - g.yll) / g.cell_size) + 1
end

"""
    to_map(g::GeoReference, x::Int, y::Int) -> Tuple{Float64,Float64}

Returns the map coordinates of the center of the given (1-based) cell.
"""
function to_map(g::GeoReference, x::Int, y::Int)
    return g.xll + (x - 0.5) * g.cell_size, g.yll + (y - 0.5) * g.cell_size
end
