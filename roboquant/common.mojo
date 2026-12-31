from decimo import Decimal128, ROUND_DOWN

# Single place to define common types used in the roboquant framework.
# This allows for easy changes to the underlying types if needed.

# Market data like Prices and volumes are represented as a Float.
# For trading, this is sufficient since roboquant is not a ledger
# and does not require the precision of Decimal. 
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


def round_number(value: Float, base: String) raises -> Size:
    """
    Flexible rounding of a float number to a multiple of the provided base.
    By default, it will round down (towards zero).
    
    Internally used for the rounding order sizes.

    Args:
        value: The float number to round.
        base: The base to round to, e.g. "0.01" for two decimal places, "0.05" for rounding to the nearest 5 cents.

    For example:
    ```mojo
    round_number(3.1899, "0.01") # 3.18
    round_number(3.1899, "0.05") # 3.15
    ```
    """
    var v = Size.from_float_scalar(value)
    var b = Size(base)
    return b * (v / b).quantize(1, rounding_mode=ROUND_DOWN)
    # return Size(value)