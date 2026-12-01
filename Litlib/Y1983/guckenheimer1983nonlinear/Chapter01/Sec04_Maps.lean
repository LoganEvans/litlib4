-- FILENAME: @litlib4/Litlib/Y1983/guckenheimer1983nonlinear/Chapter01/Sec04_Maps.lean

module

public import Litlib.Core
public import Mathlib.Topology.Basic
public import Mathlib.Analysis.InnerProductSpace.Basic
public import Mathlib.Analysis.Calculus.FDeriv.Basic
public import Mathlib.Analysis.Calculus.ContDiff.Basic
public import Mathlib.Analysis.SpecialFunctions.Trigonometric.Basic

@[expose] public section

namespace Litlib.Y1983.guckenheimer1983nonlinear

Litlib.equation "guckenheimer1983nonlinear"
  eq "Theorem 1.4.1"
  page "18"
  kind "theorem"
class Theorem1_4_1
  (E : Type*) [NormedAddCommGroup E] [NormedSpace ℝ E] [CompleteSpace E]
  (G : E → E)
  (is_C1_diffeomorphism : (E → E) → Prop)
  (is_C1_diffeomorphism_iff : ∀ f, is_C1_diffeomorphism f ↔ 
    ContDiff ℝ 1 f ∧ ∃ g, ContDiff ℝ 1 g ∧ f ∘ g = id ∧ g ∘ f = id)
  (x_bar : E)
  (_hx_bar : G x_bar = x_bar)
  (is_hyperbolic_map_linear : (E →L[ℝ] E) → Prop)
  (is_hyperbolic_map_linear_iff : ∀ A, is_hyperbolic_map_linear A ↔ 
    ∀ θ : ℝ, ∀ x : E, A (A x) - (2 * Real.cos θ) • A x + x = 0 → x = 0)
  (DG : E →L[ℝ] E)
  (_hDG : HasFDerivAt G DG x_bar)
  (_h_diff : is_C1_diffeomorphism G)
  (_h_fixed : is_hyperbolic_map_linear DG)
  (is_homeomorphism_on : (E → E) → Set E → Prop)
  (is_homeomorphism_on_iff : ∀ h U, is_homeomorphism_on h U ↔ 
    Set.BijOn h U (h '' U) ∧ ContinuousOn h U ∧ 
    ∃ g, Set.LeftInvOn g h U ∧ Set.RightInvOn g h U ∧ ContinuousOn g (h '' U))
  where
  /--
  Hartman-Grobman Theorem for Maps: Theorem 1.4.1.
  Extends local topological equivalence to discrete dynamical systems (diffeomorphisms) 
  near a fixed point. Hyperbolicity is strictly enforced by barring linear operators from 
  possessing eigenvalues on the unit circle (`λ = e^(iθ)`).
  -/
  hartman_grobman_map : ∃ (U : Set E), IsOpen U ∧ x_bar ∈ U ∧
    ∃ (h : E → E),
    is_homeomorphism_on h U ∧
    ∀ ξ, ξ ∈ U → G ξ ∈ U → h (G ξ) = DG (h ξ)

Litlib.equation "guckenheimer1983nonlinear"
  eq "Theorem 1.4.2"
  page "18"
  kind "theorem"
class Theorem1_4_2
  (E : Type*) [NormedAddCommGroup E] [NormedSpace ℝ E] [CompleteSpace E]
  (r : ℕ∞) (_hr : 1 ≤ r)
  (G : E → E)
  (_h_diff : ContDiff ℝ r G)
  (x_bar : E)
  (_hx_bar : G x_bar = x_bar)
  (is_hyperbolic_map_linear : (E →L[ℝ] E) → Prop)
  (is_hyperbolic_map_linear_iff : ∀ A, is_hyperbolic_map_linear A ↔ 
    ∀ θ : ℝ, ∀ x : E, A (A x) - (2 * Real.cos θ) • A x + x = 0 → x = 0)
  (DG : E →L[ℝ] E)
  (_hDG : HasFDerivAt G DG x_bar)
  (_h_hyperbolic : is_hyperbolic_map_linear DG)
  (Ws_loc Wu_loc : Set E)
  (Es Eu : Submodule ℝ E)
  (is_stable_subspace_map : (E →L[ℝ] E) → Submodule ℝ E → Prop)
  (is_stable_subspace_map_iff : ∀ A S, is_stable_subspace_map A S ↔ 
    ∀ v ∈ S, ∃ c > 0, ∃ α ∈ Set.Ioo (0:ℝ) 1, ∀ n : ℕ, ‖A^[n] v‖ ≤ c * α^n * ‖v‖)
  (is_unstable_subspace_map : (E →L[ℝ] E) → Submodule ℝ E → Prop)
  (is_unstable_subspace_map_iff : ∀ A S, is_unstable_subspace_map A S ↔ 
    ∀ v ∈ S, ∃ c > 0, ∃ α > 1, ∀ n : ℕ, ∃ w ∈ S, A^[n] w = v ∧ ‖w‖ ≤ c * (α⁻¹)^n * ‖v‖)
  (_h_Es : is_stable_subspace_map DG Es)
  (_h_Eu : is_unstable_subspace_map DG Eu)
  where
  /--
  Local Stable and Unstable Manifold Theorem for Maps: Theorem 1.4.2.
  Defines the rigorous existence of invariant manifolds corresponding to exponential 
  contraction and expansion directions for iterations of a discrete map on a Banach space.
  -/
  stable_manifold_map_exists : 
    ∃ (V_s : Set Es) (psi_s : Es → E) (incl_s : Es →L[ℝ] E), 
      IsOpen V_s ∧ (0 : Es) ∈ V_s ∧
      (∀ v, incl_s v = (v : E)) ∧
      ContDiff ℝ r psi_s ∧
      psi_s 0 = x_bar ∧
      HasFDerivAt psi_s incl_s 0 ∧
      Ws_loc = psi_s '' V_s
  unstable_manifold_map_exists : 
    ∃ (V_u : Set Eu) (psi_u : Eu → E) (incl_u : Eu →L[ℝ] E), 
      IsOpen V_u ∧ (0 : Eu) ∈ V_u ∧
      (∀ v, incl_u v = (v : E)) ∧
      ContDiff ℝ r psi_u ∧
      psi_u 0 = x_bar ∧
      HasFDerivAt psi_u incl_u 0 ∧
      Wu_loc = psi_u '' V_u

end Litlib.Y1983.guckenheimer1983nonlinear
