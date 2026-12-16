@testset "GeoReference to_cell" begin
    g = GeoReference(1000, 2000, 5)

    @test to_cell(g, 1000, 2000) == (1, 1)     # lower-left corner
    @test to_cell(g, 1004.9, 2004.9) == (1, 1) # inside first cell
    @test to_cell(g, 1005, 2010) == (2, 3)     # cell boundary
    @test to_cell(g, 999.9, 1999.9) == (0, 0)  # just outside west and south
end

@testset "GeoReference to_map" begin
    g = GeoReference(1000, 2000, 5)

    @test to_map(g, 1, 1) == (1002.5, 2002.5)
    @test to_cell(g, to_map(g, 8, 12)...) == (8, 12)
end
