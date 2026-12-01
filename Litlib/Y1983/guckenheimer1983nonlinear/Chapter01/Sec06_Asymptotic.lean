-- FILENAME: @litlib4/Litlib/Y1983/guckenheimer1983nonlinear/Chapter01/Sec06_Asymptotic.lean

module

public import Litlib.Core
public import Mathlib.Topology.Basic
public import Mathlib.Order.Filter.AtTopBot.Defs
public import Mathlib.Basic.Real.Basic

@[expose] public section

namespace Litlib.Y1983.guckenheimer1983nonlinear

open Filter Topology

/--
Rigorous Topological Asymptotic Bound: Defines the geometric limit set 
comprising all points in the phase space that a forward-time flow trajectory 
accumulates toward asymptotically (t → ∞).
-/
def omega_limit_set {E : Type*} [TopologicalSpace E] (flow : ℝ → E → E) (x : E) : Set E :=
  { y | ∃ (t : ℕ → ℝ), Tendsto t atTop atTop ∧ Tendsto (fun n => flow (t n) x) atTop (nhds y) }

/--
Basin of Attraction Constraint: Maps the topological subset of initial conditions 
whose forward-time ω-limit sets are entirely contained within the target set A.
-/
def basin_of_attraction {E : Type*} [TopologicalSpace E] (flow : ℝ → E → E) (A : Set E) : Set E :=
  { x | omega_limit_set flow x ⊆ A }

end Litlib.Y1983.guckenheimer1983nonlinear
