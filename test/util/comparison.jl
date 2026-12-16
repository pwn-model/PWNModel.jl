@testset "Comparison" begin
    # Results for a smaller than, equal to and larger than b.
    expected = [
        "eq" => (false, true, false),
        "lt" => (true, false, false),
        "le" => (true, true, false),
        "gt" => (false, false, true),
        "ge" => (false, true, true),
    ]
    for (op, results) in expected
        compare = PWNModel.Comparison(op)
        @test (compare(1.0, 2.0), compare(2.0, 2.0), compare(3.0, 2.0)) == results
        @test !compare(NaN, 2.0)
    end

    @test_throws "unknown comparison \"ne\"" PWNModel.Comparison("ne")
end
