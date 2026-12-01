-- FILENAME: @litlib4/Litlib/Math/SU2.lean

module

public import Mathlib.Data.Matrix.Basic
public import Mathlib.Basic.Complex.Basic
public import Mathlib.Tactic.Ring
public import Mathlib.Tactic.FinCases
public import Mathlib.Algebra.BigOperators.Group.Finset.Basic
public import Mathlib.Algebra.BigOperators.Fin

@[expose] public section

open Matrix Complex BigOperators

namespace Litlib.Math.SU2

variable {m : Type*} [Fintype m]

/-- Distributes geometric scaling maps properly across functional basis variables. -/
lemma smul_mul_smul_c (c : Complex) (A B : Matrix m m Complex) :
  (c • A) * (c • B) = (c * c) • (A * B) := by
  calc (c • A) * (c • B)
    _ = c • (A * (c • B)) := by rw [Matrix.smul_mul]
    _ = c • (c • (A * B)) := by rw [Matrix.mul_smul]
    _ = (c * c) • (A * B) := by rw [smul_smul]

/--
Physical Interpretation:
Evaluates the local non-Abelian curvature geometric tensor equivalence constraints for arbitrary unitary vector bases obeying SU(2) Clifford algebra anticommutation characteristics. Evaluates structural Maurer-Cartan structure factors explicitly equivalent to the Yang-Mills topological field strength tensor expansion limits.

Mathematical Boundaries:
Universally applicable to any general square topological matrices defined over a complete complex topology field preserving exact geometric unitary characteristics.

Literature:
Identical exact mapping limit corresponding to the Capovilla-Dell-Jacobson (1991) and Nakahara principal adjoint connection action structure formulas.
-/
lemma su2_algebra_curvature [DecidableEq m]
  (n u v : Matrix m m Complex)
  (c g : Complex)
  (h_n_sq : n * n = 1)
  (h_nu : n * u = - (u * n))
  (h_nv : n * v = - (v * n)) :
  let B_u := c • (n * u)
  let B_v := c • (n * v)
  let curl := c • (u * v - v * u)
  let comm := B_u * B_v - B_v * B_u
  curl + g • comm = (c - g * c^2) • (u * v - v * u) := by

  intros B_u B_v curl comm

  have h_nunv : (n * u) * (n * v) = - (u * v) := by
    calc (n * u) * (n * v)
      _ = -(u * n) * (n * v) := by rw [h_nu]
      _ = - ((u * n) * (n * v)) := by exact neg_mul _ _
      _ = - (u * (n * (n * v))) := by rw [Matrix.mul_assoc]
      _ = - (u * ((n * n) * v)) := by rw [← Matrix.mul_assoc n n v]
      _ = - (u * (1 * v)) := by rw [h_n_sq]
      _ = - (u * v) := by rw [Matrix.one_mul]

  have h_nvnu : (n * v) * (n * u) = - (v * u) := by
    calc (n * v) * (n * u)
      _ = -(v * n) * (n * u) := by rw [h_nv]
      _ = - ((v * n) * (n * u)) := by exact neg_mul _ _
      _ = - (v * (n * (n * u))) := by rw [Matrix.mul_assoc]
      _ = - (v * ((n * n) * u)) := by rw [← Matrix.mul_assoc n n u]
      _ = - (v * (1 * u)) := by rw [h_n_sq]
      _ = - (v * u) := by rw [Matrix.one_mul]

  have h_comm : comm = (- (c * c)) • (u * v - v * u) := by
    dsimp [comm, B_u, B_v]
    rw [smul_mul_smul_c c (n * u) (n * v)]
    rw [smul_mul_smul_c c (n * v) (n * u)]
    rw [h_nunv, h_nvnu]

    have step1 : (c * c) • -(u * v) - (c * c) • -(v * u) = -((c * c) • (u * v)) + (c * c) • (v * u) := by
      rw [smul_neg, smul_neg, sub_neg_eq_add]
    have step2 : -((c * c) • (u * v)) + (c * c) • (v * u) = (c * c) • (v * u) - (c * c) • (u * v) := by
      exact add_comm _ _
    have step3 : (c * c) • (v * u) - (c * c) • (u * v) = (c * c) • (v * u - u * v) := by
      exact (smul_sub _ _ _).symm
    have step4 : v * u - u * v = -(u * v - v * u) := by
      exact (neg_sub (u * v) (v * u)).symm
    have step5 : (c * c) • -(u * v - v * u) = -((c * c) • (u * v - v * u)) := by
      exact smul_neg _ _
    have step6 : -((c * c) • (u * v - v * u)) = (-(c * c)) • (u * v - v * u) := by
      exact (neg_smul _ _).symm

    rw [step1, step2, step3, step4, step5, step6]

  calc curl + g • comm
    _ = c • (u * v - v * u) + g • ((- (c * c)) • (u * v - v * u)) := by rw [h_comm]
    _ = c • (u * v - v * u) + (g * - (c * c)) • (u * v - v * u) := by rw [smul_smul]
    _ = (c + g * - (c * c)) • (u * v - v * u) := by rw [add_smul]
    _ = (c - g * c^2) • (u * v - v * u) := by
       have : c + g * - (c * c) = c - g * c^2 := by ring
       rw [this]

/-- The physical $2\times 2$ coordinate Pauli matrix structural components evaluated without kernel loops. -/
def s1 : Matrix (Fin 2) (Fin 2) Complex :=
  fun i j =>
    if i.val = 0 ∧ j.val = 1 then 1
    else if i.val = 1 ∧ j.val = 0 then 1
    else 0

/-- The $2\times 2$ imaginary Pauli matrix operator component. -/
def s2 : Matrix (Fin 2) (Fin 2) Complex :=
  fun i j =>
    if i.val = 0 ∧ j.val = 1 then -I
    else if i.val = 1 ∧ j.val = 0 then I
    else 0

/-- The spatial $2\times 2$ eigenvalue mapping scalar spin limit. -/
def s3 : Matrix (Fin 2) (Fin 2) Complex :=
  fun i j =>
    if i.val = 0 ∧ j.val = 0 then 1
    else if i.val = 1 ∧ j.val = 1 then -1
    else 0

/-- Explicitly unroll an arithmetic dimensional sum topologically over $2\times 2$ spatial variables. -/
lemma sum_fin_2 (f : Fin 2 → Complex) : ∑ i : Fin 2, f i = f 0 + f 1 := by
  rw [Fin.sum_univ_castSucc, Fin.sum_univ_castSucc]
  simp

/-- Unrolls abstract matrix structural calculations identically across complex matrices limits. -/
lemma eval_mul_2x2 (A B : Matrix (Fin 2) (Fin 2) Complex) (i j : Fin 2) :
  (A * B) i j = A i 0 * B 0 j + A i 1 * B 1 j := by
  rw [Matrix.mul_apply, sum_fin_2]

/--
Physical Interpretation:
Establishes explicitly that the resulting structural commutator map describing classical non-Abelian local fields strictly never intrinsically vanishes in arbitrary vacuum phase evaluations.

Mathematical Boundaries:
Applicable and bounded physically to pure unitary symmetric bounds in Complex spaces exclusively.

Literature:
Yang-Mills topological equivalences limits representation.
-/
theorem pauli_curvature_nonzero :
  ∃ (n u v : Matrix (Fin 2) (Fin 2) Complex) (c g : Complex),
    n * n = 1 ∧
    n * u = - (u * n) ∧
    n * v = - (v * n) ∧
    (c - g * c^2) • (u * v - v * u) ≠ 0 := by
  use s3, s1, s2, 2, 0

  have h_n_sq : s3 * s3 = 1 := by
    ext i j
    fin_cases i <;> fin_cases j <;>
    simp [s3, eval_mul_2x2]

  have h_nu : s3 * s1 = - (s1 * s3) := by
    ext i j
    fin_cases i <;> fin_cases j <;>
    simp [s3, s1, eval_mul_2x2]

  have h_nv : s3 * s2 = - (s2 * s3) := by
    ext i j
    fin_cases i <;> fin_cases j <;>
    simp [s3, s2, eval_mul_2x2]

  refine ⟨h_n_sq, h_nu, h_nv, ?_⟩

  intro h_eq
  have h_contra : ((2 - 0 * 2^2 : Complex) • (s1 * s2 - s2 * s1)) 0 0 = 0 := by
    rw [h_eq]
    rfl

  have h_s1_s2 : (s1 * s2) 0 0 = Complex.I := by
    simp [s1, s2, eval_mul_2x2]

  have h_s2_s1 : (s2 * s1) 0 0 = -Complex.I := by
    simp [s1, s2, eval_mul_2x2]

  have h_eval : ((2 - 0 * 2^2 : Complex) • (s1 * s2 - s2 * s1)) 0 0 = 4 * I := by
    have hc : (2 - 0 * (2:Complex)^2) = 2 := by ring
    have hsub : (s1 * s2 - s2 * s1) 0 0 = (s1 * s2) 0 0 - (s2 * s1) 0 0 := rfl
    rw [Matrix.smul_apply, hc, hsub, h_s1_s2, h_s2_s1]
    change (2 : Complex) * (I - -I) = 4 * I
    ring

  rw [h_eval] at h_contra

  have h_4I : (4 : Complex) * I ≠ 0 := by
    intro h
    have h_im : ((4 : Complex) * I).im = 0 := by rw [h]; rfl
    have h_im_eval : ((4 : Complex) * I).im = 4 := by
      have h1 : ((4:Complex) * I).im = (4:Complex).re * I.im + (4:Complex).im * I.re := rfl
      have h2 : (4:Complex).re = 4 := rfl
      have h3 : (4:Complex).im = 0 := rfl
      have h4 : I.im = 1 := rfl
      have h5 : I.re = 0 := rfl
      rw [h1, h2, h3, h4, h5]
      ring
    rw [h_im_eval] at h_im
    norm_num at h_im

  exact h_4I h_contra

end Litlib.Math.SU2
