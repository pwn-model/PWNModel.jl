"""
    InitFromTiff(; path, band)

Initializes the world size, the geo-reference and the tree grid from a GeoTIFF
file.

# Arguments

  - `path`: path to the GeoTIFF file. Requires a projected coordinate system
    with square cells of a whole-metre size.
  - `band`: name (GDAL description) of the band to read.
"""
struct InitFromTiff <: System
    path::String
    band::String
end

InitFromTiff(; path::AbstractString, band::AbstractString) = InitFromTiff(path, band)

function initialize!(s::InitFromTiff, w::World)
    ArchGDAL.read(s.path) do ds
        _init_resources!(s, w, ds)
        _read_band(s, ds) # TODO: create trees from the values.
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

# _read_band reads the values of the selected band, as a matrix indexed
# [column, row].
#
# Values are as in the file, incl. nodata values (e.g. NaN), and row 1 is the
# northern edge.
function _read_band(s::InitFromTiff, ds::ArchGDAL.AbstractDataset)
    return ArchGDAL.read(ArchGDAL.getband(ds, _find_band(s, ds)))
end

# _find_band returns the (1-based) index of the selected band.
function _find_band(s::InitFromTiff, ds::ArchGDAL.AbstractDataset)
    names = [ArchGDAL.GDAL.gdalgetdescription(ArchGDAL.getband(ds, i)) for i in 1:ArchGDAL.nraster(ds)]
    index = findfirst(==(s.band), names)
    if isnothing(index)
        throw(ArgumentError("$(s.path): no band \"$(s.band)\", available bands: $names"))
    end
    return index
end
