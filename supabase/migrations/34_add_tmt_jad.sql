-- 34_add_tmt_jad.sql
-- Menambahkan kolom tmt_jad (Terhitung Mulai Tanggal JAD) ke progress_jad
-- dan memperbarui RPC get_admin_jad_list & get_public_dosen_profile

ALTER TABLE public.progress_jad
  ADD COLUMN IF NOT EXISTS tmt_jad DATE;

-- Update RPC get_admin_jad_list
DROP FUNCTION IF EXISTS public.get_admin_jad_list(SMALLINT);

CREATE OR REPLACE FUNCTION public.get_admin_jad_list(p_tahun SMALLINT)
RETURNS TABLE (
    dosen_id UUID,
    nama TEXT,
    nip TEXT,
    fakultas TEXT,
    program_studi TEXT,
    nominal_anggaran BIGINT,
    nominal_terpakai BIGINT,
    jenis_anggaran TEXT,
    opex_nominal BIGINT,
    opex_terpakai BIGINT,
    capex_nominal BIGINT,
    capex_terpakai BIGINT,
    progress_jad_id UUID,
    jabatan_awal TEXT,
    jabatan_target TEXT,
    status TEXT,
    tanggal_sk DATE,
    nomor_sk TEXT,
    tmt_jad DATE,
    dokumen_path TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    RETURN QUERY
    WITH AlokasiWithRealisasi AS (
        SELECT 
            a.id,
            a.dosen_id,
            a.jabatan_awal,
            a.target_jabatan,
            a.nominal_anggaran,
            a.jenis_anggaran,
            COALESCE(SUM(real.nominal), 0) AS terpakai
        FROM public.alokasi_anggaran a
        LEFT JOIN public.realisasi_anggaran real ON real.alokasi_id = a.id
        WHERE a.tahun = p_tahun
        GROUP BY a.id
        
        UNION ALL
        
        SELECT 
            a.id,
            adt.dosen_id,
            COALESCE(adt.jabatan_awal, a.jabatan_awal) AS jabatan_awal,
            COALESCE(adt.target_jabatan, a.target_jabatan) AS target_jabatan,
            a.nominal_anggaran,
            a.jenis_anggaran,
            COALESCE(SUM(real.nominal), 0) AS terpakai
        FROM public.alokasi_dosen_tambahan adt
        JOIN public.alokasi_anggaran a ON a.id = adt.alokasi_id
        LEFT JOIN public.realisasi_anggaran real ON real.alokasi_id = a.id
        WHERE a.tahun = p_tahun
        GROUP BY a.id, adt.dosen_id, adt.jabatan_awal, adt.target_jabatan
    ),
    RekapDosen AS (
        SELECT 
            AlokasiWithRealisasi.dosen_id AS rd_dosen_id, 
            MAX(AlokasiWithRealisasi.jabatan_awal) AS rd_jabatan_awal,
            MAX(AlokasiWithRealisasi.target_jabatan) AS rd_target_jabatan,
            SUM(AlokasiWithRealisasi.nominal_anggaran)::BIGINT AS rd_total_nominal,
            SUM(AlokasiWithRealisasi.terpakai)::BIGINT AS rd_nominal_terpakai,
            STRING_AGG(DISTINCT AlokasiWithRealisasi.jenis_anggaran, ', ') AS rd_jenis_anggaran,
            SUM(AlokasiWithRealisasi.nominal_anggaran) FILTER (WHERE AlokasiWithRealisasi.jenis_anggaran = 'OPEX')::BIGINT AS rd_opex_nominal,
            SUM(AlokasiWithRealisasi.terpakai) FILTER (WHERE AlokasiWithRealisasi.jenis_anggaran = 'OPEX')::BIGINT AS rd_opex_terpakai,
            SUM(AlokasiWithRealisasi.nominal_anggaran) FILTER (WHERE AlokasiWithRealisasi.jenis_anggaran = 'CAPEX')::BIGINT AS rd_capex_nominal,
            SUM(AlokasiWithRealisasi.terpakai) FILTER (WHERE AlokasiWithRealisasi.jenis_anggaran = 'CAPEX')::BIGINT AS rd_capex_terpakai
        FROM AlokasiWithRealisasi
        GROUP BY AlokasiWithRealisasi.dosen_id
    )
    SELECT 
        d.id AS dosen_id,
        d.nama,
        d.nip,
        d.fakultas,
        d.program_studi,
        r.rd_total_nominal AS nominal_anggaran,
        r.rd_nominal_terpakai AS nominal_terpakai,
        r.rd_jenis_anggaran AS jenis_anggaran,
        COALESCE(r.rd_opex_nominal, 0) AS opex_nominal,
        COALESCE(r.rd_opex_terpakai, 0) AS opex_terpakai,
        COALESCE(r.rd_capex_nominal, 0) AS capex_nominal,
        COALESCE(r.rd_capex_terpakai, 0) AS capex_terpakai,
        p.id AS progress_jad_id,
        COALESCE(p.jabatan_awal, r.rd_jabatan_awal, d.jabatan_fungsional) AS jabatan_awal,
        COALESCE(p.jabatan_target, r.rd_target_jabatan) AS jabatan_target,
        COALESCE(p.status, 'BELUM TERCAPAI') AS status,
        p.tanggal_sk,
        p.nomor_sk,
        p.tmt_jad,
        p.dokumen_path
    FROM RekapDosen r
    JOIN public.dosen d ON d.id = r.rd_dosen_id
    LEFT JOIN public.progress_jad p ON p.dosen_id = d.id AND p.tahun = p_tahun
    ORDER BY d.nama ASC;
END;
$$;
GRANT EXECUTE ON FUNCTION public.get_admin_jad_list(SMALLINT) TO authenticated;

-- Update RPC get_public_dosen_profile agar ikut mengembalikan tmt_jad
DROP FUNCTION IF EXISTS public.get_public_dosen_profile(UUID);
CREATE OR REPLACE FUNCTION public.get_public_dosen_profile(p_dosen_id UUID)
RETURNS JSON
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_dosen JSON;
    v_alokasi JSON;
    v_jad JSON;
BEGIN
    SELECT row_to_json(d) INTO v_dosen
    FROM (
        SELECT id, nama, nip, fakultas, program_studi, jabatan_fungsional
        FROM public.dosen
        WHERE id = p_dosen_id
    ) d;

    SELECT json_agg(row_to_json(a)) INTO v_alokasi
    FROM (
        SELECT a.tahun, a.jenis_anggaran, a.nominal_anggaran
        FROM public.alokasi_anggaran a
        WHERE a.dosen_id = p_dosen_id
        
        UNION ALL
        
        SELECT a.tahun, a.jenis_anggaran, a.nominal_anggaran
        FROM public.alokasi_dosen_tambahan adt
        JOIN public.alokasi_anggaran a ON a.id = adt.alokasi_id
        WHERE adt.dosen_id = p_dosen_id
        
        ORDER BY tahun DESC
    ) a;

    SELECT json_agg(row_to_json(j)) INTO v_jad
    FROM (
        SELECT tahun, jabatan_awal, jabatan_target, status, tanggal_sk, tmt_jad
        FROM public.progress_jad
        WHERE dosen_id = p_dosen_id
        ORDER BY tahun DESC
    ) j;

    RETURN json_build_object(
        'dosen', v_dosen,
        'alokasi', COALESCE(v_alokasi, '[]'::json),
        'jad', COALESCE(v_jad, '[]'::json)
    );
END;
$$;
GRANT EXECUTE ON FUNCTION public.get_public_dosen_profile(UUID) TO anon, authenticated;
