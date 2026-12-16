const TEST_TIFF = joinpath(@__DIR__, "..", "testdata", "test.tif")

@testset "InitFromTiff" begin
    world = World()

    s = InitFromTiff(; path=TEST_TIFF, band="pine")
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

@testset "InitFromTiff reads the selected band" begin
    read_band(band) = PWNModel.ArchGDAL.read(TEST_TIFF) do ds
        PWNModel._read_band(InitFromTiff(; path=TEST_TIFF, band=band), ds)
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
    init(path) = PWNModel.initialize!(InitFromTiff(; path=path, band="pine"), World())

    mktempdir() do dir
        @test init(write_tiff(joinpath(dir, "ok.tif"), 25830, 5, 5)) === nothing
        @test_throws "CRS is in degrees" init(write_tiff(joinpath(dir, "degrees.tif"), 4326, 5, 5))
        @test_throws "no coordinate reference system" init(write_tiff(joinpath(dir, "no_crs.tif"), 0, 5, 5))
        @test_throws "need square cells" init(write_tiff(joinpath(dir, "rect.tif"), 25830, 5, 10))
        @test_throws "need square cells" init(write_tiff(joinpath(dir, "fraction.tif"), 25830, 2.5, 2.5))
    end
end
