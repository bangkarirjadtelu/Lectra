-- 33_allow_opex_over_budget.sql
-- Mengizinkan realisasi OPEX melebihi anggaran yang ditetapkan (sisa anggaran bisa minus)
-- Menghapus trigger pembatas OPEX pada tabel realisasi_anggaran & alokasi_anggaran

DROP TRIGGER IF EXISTS enforce_opex_budget_limit ON public.realisasi_anggaran;
DROP FUNCTION IF EXISTS public.check_opex_budget_limit();

DROP TRIGGER IF EXISTS enforce_alokasi_validity ON public.alokasi_anggaran;
DROP FUNCTION IF EXISTS public.check_alokasi_update_validity();
