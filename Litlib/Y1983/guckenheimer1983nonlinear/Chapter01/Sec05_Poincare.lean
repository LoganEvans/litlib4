-- FILENAME: @litlib4/Litlib/Y1983/guckenheimer1983nonlinear/Chapter01/Sec05_Poincare.lean

module

public import Litlib.Core
public import Mathlib.Basic.Real.Basic

@[expose] public section

namespace Litlib.Y1983.guckenheimer1983nonlinear

Litlib.equation "guckenheimer1983nonlinear"
  eq "Proposition 1.5.1"
  page "32"
  kind "proposition"
class Proposition1_5_1
  (mathieu_trace : ℝ → ℝ → ℝ)
  (is_neutrally_stable : ℝ → ℝ → Prop)
  (is_neutrally_stable_iff : ∀ α β, is_neutrally_stable α β ↔ abs (mathieu_trace α β) < 2)
  (is_saddle_type : ℝ → ℝ → Prop)
  (is_saddle_type_iff : ∀ α β, is_saddle_type α β ↔ abs (mathieu_trace α β) > 2)
  where
  /--
  Mathieu Equation Stability Constraint: Proposition 1.5.1.
  Calculates the bounds determining whether the linear parametrically excited Mathieu 
  system behaves as a saddle or a neutrally stable center. Predicate definitions strictly 
  bound the absolute value of the trace matrix operator.
  -/
  neutrally_stable_0 : ∀ α, (∀ n : ℤ, α ≠ (n : ℝ) / 2) → 
    ∃ β_max > 0, ∀ β, 0 < abs β → abs β < β_max → is_neutrally_stable α β
  saddle_type_pi : ∀ α, α ≠ 0 → 
    ∃ β_max > 0, ∀ β, 0 < abs β → abs β < β_max → is_saddle_type α β

end Litlib.Y1983.guckenheimer1983nonlinear
