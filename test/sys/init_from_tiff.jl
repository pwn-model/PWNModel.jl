const TEST_TIFF = joinpath(@__DIR__, "..", "testdata", "test.tif")

@testset "InitFromTiff" begin
    world = World()

    s = InitFromTiff(; path=TEST_TIFF)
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

@testset "InitFromTiff rejects unsuitable files" begin
    AG = PWNModel.ArchGDAL

    # Writes a small TIFF with the given EPSG code (0 for none) and cell size.
    function write_tiff(path, epsg, dx, dy)
        AG.create(path; driver=AG.getdriver("GTiff"), width=4, height=3, nbands=1, dtype=Float32) do ds
            gt = Cdouble[1000, dx, 0, 2000, 0, -dy]
            AG.GDAL.gdalsetgeotransform(ds, gt)
            epsg > 0 && AG.setproj!(ds, AG.toWKT(AG.importEPSG(epsg)))
        end
        return path
    end
    init(path) = PWNModel.initialize!(InitFromTiff(; path=path), World())

    mktempdir() do dir
        @test init(write_tiff(joinpath(dir, "ok.tif"), 25830, 5, 5)) === nothing
        @test_throws "CRS is in degrees" init(write_tiff(joinpath(dir, "degrees.tif"), 4326, 5, 5))
        @test_throws "no coordinate reference system" init(write_tiff(joinpath(dir, "no_crs.tif"), 0, 5, 5))
        @test_throws "need square cells" init(write_tiff(joinpath(dir, "rect.tif"), 25830, 5, 10))
        @test_throws "need square cells" init(write_tiff(joinpath(dir, "fraction.tif"), 25830, 2.5, 2.5))
    end
end
