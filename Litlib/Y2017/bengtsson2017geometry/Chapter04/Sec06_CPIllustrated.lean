-- FILENAME: @litlib4/Litlib/Y2017/bengtsson2017geometry/Chapter04/Sec06_CPIllustrated.lean

module

public import Litlib.Core
public import Mathlib.Basic.Complex.Basic
public import Mathlib.Data.Matrix.Basic
public import Mathlib.Data.Fintype.Basic
public import Litlib.Y2017.bengtsson2017geometry.Paper

@[expose] public section

namespace Litlib.Y2017.bengtsson2017geometry

open Finset

Litlib.equation "bengtsson2017geometry"
  eq "4.62"
  page "111"
  kind "definition"
/--
Physical Interpretation: Maps a pure state vector in a complex projective space to its corresponding density matrix representation.
Mathematical Boundaries: The state vector must be strictly non-zero to ensure the trace normalization in the denominator does not vanish.
-/
class Eq4_62 (N : ℕ)
    (rho : (Fin N → ℂ) → Matrix (Fin N) (Fin N) ℂ) where
  -- Non-Degeneracy Constraint: Z must be non-zero to ensure the trace/denominator is non-zero.
  rho_def : ∀ (Z : Fin N → ℂ) (α β : Fin N),
    Z ≠ 0 →
    rho Z α β = (Z α * star (Z β)) / (∑ i, Z i * star (Z i))

end Litlib.Y2017.bengtsson2017geometry
