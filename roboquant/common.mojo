from decimo import Decimal128

# Single place to define common types used in the roboquant framework.
# This allows for easy changes to the underlying types if needed.

# Prices and volumes are represented as Float.
# For trading, this is sufficient since roboquant is not a ledger
# and does not require the precision of Decimal128. 
comptime Float = Float32

@inline(.always)
def float_from_size(size: Size) -> Float:
    """Convert a Size to a Float. This is useful for calculations where we need to convert
    sizes to floats, such as when calculating the value of a position."""
    return Float(Float64(size))

@inline(.always)
def float_from_string(value: StringSpan) raises -> Float:
    """Convert a string to a Float."""
    return Float(atof(value))

 
# Sizes are represented as Decimal128 to allow for fractional sizes,
# especially for assets like crypto.
# This allows for precise calculations and avoids issues with
# floating-point arithmetic.
comptime Size = Decimal128

