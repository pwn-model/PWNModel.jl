"""
    Comparison(op::AbstractString)

Comparison operator, for use as a config parameter. One of `"eq"`, `"lt"`,
`"le"`, `"gt"` and `"ge"`.

There is intentionally no "not equal", as it would be true for NaN.

Call it to compare two values: `c(a, b)` reports whether "a <operator> b" is
true. Always false if `a` or `b` is NaN.
"""
struct Comparison
    op::Symbol

    function Comparison(op::AbstractString)
        if !(op in ("eq", "lt", "le", "gt", "ge"))
            throw(ArgumentError("unknown comparison \"$op\", use one of eq, lt, le, gt, ge"))
        end
        return new(Symbol(op))
    end
end

function (c::Comparison)(a::Float64, b::Float64)
    op = c.op
    op === :eq && return a == b
    op === :lt && return a < b
    op === :le && return a <= b
    op === :gt && return a > b
    return a >= b
end
