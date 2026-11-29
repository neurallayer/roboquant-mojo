from decimo import Decimal128

# Single place to define common types used in the roboquant framework.
# This allows for easy changes to the underlying types if needed.

# Prices are represented as Float64. For trading, this is sufficient since it is not a ledger
# and does not require the precision of Decimal128. 
comptime Price = Float64

# Sizes are represented as Decimal128 to allow for fractional sizes, especially for assets like crypto.
# This allows for precise calculations and avoids issues with floating-point arithmetic.
comptime Size = Decimal128

