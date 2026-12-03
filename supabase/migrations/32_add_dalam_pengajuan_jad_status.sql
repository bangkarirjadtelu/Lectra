-- 32_add_dalam_pengajuan_jad_status.sql
-- Menambahkan status 'DALAM PENGAJUAN' pada tabel progress_jad dan RPC get_public_jad_summary

DO $$
DECLARE
  v_constraint TEXT;
BEGIN
  SELECT conname INTO v_constraint
  FROM pg_constraint
  WHERE conrelid = 'public.progress_jad'::regclass
    AND contype = 'c'
    AND pg_get_constraintdef(oid) ILIKE '%BELUM TERCAPAI%';

  IF v_constraint IS NOT NULL THEN
    EXECUTE format('ALTER TABLE public.progress_jad DROP CONSTRAINT %I', v_constraint);
  END IF;
END $$;

ALTER TABLE public.progress_jad
  ADD CONSTRAINT progress_jad_status_check
  CHECK (status IN ('BELUM ADA DATA', 'DALAM PROSES', 'DALAM PENGAJUAN', 'TERCAPAI', 'BELUM TERCAPAI', 'TIDAK DITARGETKAN'));

-- Update RPC get_public_jad_summary agar DALAM PENGAJUAN ikut terhitung di total_dalam_proses & pembagi persentase
DROP FUNCTION IF EXISTS public.get_public_jad_summary(SMALLINT);
DROP FUNCTION IF EXISTS public.get_public_jad_summary(SMALLINT, TEXT);

CREATE OR REPLACE FUNCTION public.get_public_jad_summary(p_tahun SMALLINT, p_jenis TEXT DEFAULT 'all')
RETURNS TABLE (
    total_dosen_penerima BIGINT,
    total_tercapai BIGINT,
    total_dalam_proses BIGINT,
    total_belum_tercapai BIGINT,
    total_belum_ada_data BIGINT,
    total_tidak_ditargetkan BIGINT,
    persentase_keberhasilan NUMERIC,
    anggaran_tercapai BIGINT,
    anggaran_dalam_proses BIGINT,
    anggaran_belum_tercapai BIGINT,
    anggaran_belum_ada_data BIGINT,
    anggaran_tidak_ditargetkan BIGINT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    RETURN QUERY
    WITH GabunganAlokasi AS (
        SELECT a.dosen_id, a.jenis_anggaran, a.nominal_anggaran
        FROM public.alokasi_anggaran a
        WHERE a.tahun = p_tahun AND (p_jenis = 'all' OR a.jenis_anggaran = p_jenis)
        UNION ALL
        SELECT adt.dosen_id, a.jenis_anggaran, a.nominal_anggaran
        FROM public.alokasi_dosen_tambahan adt
        JOIN public.alokasi_anggaran a ON a.id = adt.alokasi_id
        WHERE a.tahun = p_tahun AND (p_jenis = 'all' OR a.jenis_anggaran = p_jenis)
    ),
    RekapDosen AS (
        SELECT 
            dosen_id, 
            SUM(nominal_anggaran)::BIGINT AS total_nominal
        FROM GabunganAlokasi
        GROUP BY dosen_id
    ),
    RekapJAD AS (
        SELECT 
            r.dosen_id,
            r.total_nominal,
            COALESCE(p.status, 'BELUM TERCAPAI') AS status_jad
        FROM RekapDosen r
        LEFT JOIN public.progress_jad p ON p.dosen_id = r.dosen_id AND p.tahun = p_tahun
    )
    SELECT
        COUNT(dosen_id)::BIGINT AS total_dosen_penerima,
        COUNT(dosen_id) FILTER (WHERE status_jad = 'TERCAPAI')::BIGINT AS total_tercapai,
        COUNT(dosen_id) FILTER (WHERE status_jad IN ('DALAM PROSES', 'DALAM PENGAJUAN'))::BIGINT AS total_dalam_proses,
        COUNT(dosen_id) FILTER (WHERE status_jad = 'BELUM TERCAPAI')::BIGINT AS total_belum_tercapai,
        COUNT(dosen_id) FILTER (WHERE status_jad = 'BELUM ADA DATA')::BIGINT AS total_belum_ada_data,
        COUNT(dosen_id) FILTER (WHERE status_jad = 'TIDAK DITARGETKAN')::BIGINT AS total_tidak_ditargetkan,
        COALESCE(
            ROUND(
                (COUNT(dosen_id) FILTER (WHERE status_jad = 'TERCAPAI') * 100.0) / 
                NULLIF(COUNT(dosen_id) FILTER (WHERE status_jad IN ('TERCAPAI', 'DALAM PROSES', 'DALAM PENGAJUAN', 'BELUM TERCAPAI')), 0)
            , 1), 
        0)::NUMERIC AS persentase_keberhasilan,
        COALESCE(SUM(total_nominal) FILTER (WHERE status_jad = 'TERCAPAI'), 0)::BIGINT AS anggaran_tercapai,
        COALESCE(SUM(total_nominal) FILTER (WHERE status_jad IN ('DALAM PROSES', 'DALAM PENGAJUAN')), 0)::BIGINT AS anggaran_dalam_proses,
        COALESCE(SUM(total_nominal) FILTER (WHERE status_jad = 'BELUM TERCAPAI'), 0)::BIGINT AS anggaran_belum_tercapai,
        COALESCE(SUM(total_nominal) FILTER (WHERE status_jad = 'BELUM ADA DATA'), 0)::BIGINT AS anggaran_belum_ada_data,
        COALESCE(SUM(total_nominal) FILTER (WHERE status_jad = 'TIDAK DITARGETKAN'), 0)::BIGINT AS anggaran_tidak_ditargetkan
    FROM RekapJAD;
END;
$$;
GRANT EXECUTE ON FUNCTION public.get_public_jad_summary(SMALLINT, TEXT) TO anon, authenticated;
