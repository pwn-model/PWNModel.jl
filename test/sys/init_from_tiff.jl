const TEST_TIFF = joinpath(@__DIR__, "..", "testdata", "test.tif")

# InitFromTiff with default values for parameters that are not relevant for a test.
function tiff_system(;
    path=TEST_TIFF, band="pine", compare="eq", value=1, damage_prevalence=0.0, beetle_prevalence=0.0,
)
    return InitFromTiff(; path, band, compare, value, damage_prevalence, beetle_prevalence)
end

function tiff_world()
    world = World(Position, Damaged, Colonized)
    add_resource!(world, Rng(1))
    return world
end

@testset "InitFromTiff" begin
    world = tiff_world()

    s = tiff_system()
    PWNModel.initialize!(s, world)

    ws = get_resource(world, WorldSize)
    trees = get_resource(world, TreeGrid).grid

    @test ws.width == 96
    @test ws.height == 67
    @test ws.cell_size == 5

    @test trees.width == ws.width
    @test trees.height == ws.height
    @test trees.cell_size == ws.cell_size

    @test get_resource(world, GeoReference) == GeoReference(743100, 4460285, 5)
end

@testset "InitFromTiff creates trees" begin
    world = tiff_world()

    s = tiff_system(; damage_prevalence=0.4, beetle_prevalence=0.5)
    PWNModel.initialize!(s, world)

    trees = get_resource(world, TreeGrid).grid

    total, damaged, colonized, misplaced, invalid = 0, 0, 0, 0, 0
    for (entities, positions) in Query(world, (Position,))
        for i in eachindex(entities)
            is_damaged = has_components(world, entities[i], (Damaged,))
            is_colonized = has_components(world, entities[i], (Colonized,))
            total += 1
            damaged += is_damaged
            colonized += is_colonized
            misplaced += trees[positions[i].x, positions[i].y] != entities[i]
            invalid += is_colonized && !is_damaged
        end
    end

    @test total == 755
    @test isapprox(damaged, 755 * 0.4; rtol=0.25)
    @test isapprox(colonized, 755 * 0.4 * 0.5; rtol=0.25)
    @test misplaced == 0 # the tree grid points to the tree at each position
    @test invalid == 0   # every colonized tree is also damaged

    # Grid row 1 is the southern edge.
    @test !is_zero(trees[1, 67])
    @test is_zero(trees[41, 67])
    @test is_zero(trees[1, 1])
    @test !is_zero(trees[41, 1])
end

@testset "InitFromTiff reads the selected band" begin
    read_band(band) = PWNModel.ArchGDAL.read(TEST_TIFF) do ds
        PWNModel._read_band(tiff_system(; band=band), ds)
    end

    pine = read_band("pine")
    @test size(pine) == (96, 67)
    @test count(==(1), pine) == 755

    # First row, i.e. the northern edge.
    @test pine[1, 1] == 1
    @test pine[41, 1] == 0
    # Last row, i.e. the southern edge.
    @test pine[1, 67] == 0
    @test pine[41, 67] == 1

    # A different band, with nodata values.
    genus = read_band("genus")
    @test genus[20, 67] == 6
    @test isnan(genus[1, 67])

    @test_throws "no band \"oak\", available bands: [\"canopy_cover\", \"forest\", \"genus\", \"pine\", \"loss_after\"]" read_band(
        "oak",
    )
end

@testset "InitFromTiff selects cells" begin
    AG = PWNModel.ArchGDAL

    # Matrix of selected cells, indexed like the model's grids.
    function select(path, band, compare, value)
        s = tiff_system(; path=path, band=band, compare=compare, value=value)
        values, mask = AG.read(ds -> (PWNModel._read_band(s, ds), PWNModel._read_mask(s, ds)), path)
        return [PWNModel._is_selected(s, values, mask, x, y) for x in axes(values, 1), y in axes(values, 2)]
    end

    pine = select(TEST_TIFF, "pine", "eq", 1)
    @test count(pine) == 755
    # Grid row 1 is the southern edge.
    @test pine[1, 67]
    @test !pine[41, 67]
    @test !pine[1, 1]
    @test pine[41, 1]

    @test count(select(TEST_TIFF, "genus", "eq", 2)) == 755
    # All cells with genus > 2, but not those with NaN.
    @test count(select(TEST_TIFF, "genus", "gt", 2)) == 226

    # With and without a numeric nodata value.
    mktempdir() do dir
        for (nodata, expected) in ((-9999, 2), (nothing, 3))
            path = joinpath(dir, "nodata_$nodata.tif")
            AG.create(path; driver=AG.getdriver("GTiff"), width=2, height=2, nbands=1, dtype=Float32) do ds
                band = AG.getband(ds, 1)
                AG.GDAL.gdalsetdescription(band, "pine")
                isnothing(nodata) || AG.setnodatavalue!(band, nodata)
                AG.write!(band, Float32[-9999 0; 1 2])
            end
            @test count(select(path, "pine", "lt", 2)) == expected
        end
    end
end

@testset "InitFromTiff from config" begin
    config(params) = parse_config(
        "systems: [{type: InitFromTiff, path: a.tif, band: pine, damage_prevalence: 0.1, beetle_prevalence: 0, $params}]",
    )

    s = only(config("compare: ge, value: 1").systems)
    @test s == tiff_system(; path="a.tif", compare="ge", damage_prevalence=0.1)

    @test_throws "unknown comparison \"foo\"" config("compare: foo, value: 1")
    @test_throws "missing parameter \"compare\"" config("value: 1")
end

@testset "InitFromTiff rejects unsuitable files" begin
    AG = PWNModel.ArchGDAL

    # Writes a small TIFF with the given EPSG code (0 for none) and cell size.
    function write_tiff(path, epsg, dx, dy)
        AG.create(path; driver=AG.getdriver("GTiff"), width=4, height=3, nbands=1, dtype=Float32) do ds
            gt = Cdouble[1000, dx, 0, 2000, 0, -dy]
            AG.GDAL.gdalsetgeotransform(ds, gt)
            AG.GDAL.gdalsetdescription(AG.getband(ds, 1), "pine")
            epsg > 0 && AG.setproj!(ds, AG.toWKT(AG.importEPSG(epsg)))
        end
        return path
    end
    init(path) = PWNModel.initialize!(tiff_system(; path=path), tiff_world())

    mktempdir() do dir
        @test init(write_tiff(joinpath(dir, "ok.tif"), 25830, 5, 5)) === nothing
        @test_throws "CRS is in degrees" init(write_tiff(joinpath(dir, "degrees.tif"), 4326, 5, 5))
        @test_throws "no coordinate reference system" init(write_tiff(joinpath(dir, "no_crs.tif"), 0, 5, 5))
        @test_throws "need square cells" init(write_tiff(joinpath(dir, "rect.tif"), 25830, 5, 10))
        @test_throws "need square cells" init(write_tiff(joinpath(dir, "fraction.tif"), 25830, 2.5, 2.5))
    end
end
