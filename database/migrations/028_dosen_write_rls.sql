-- Portal dosen F3–F6: perbaikan RLS kepemilikan (PA & asuhan), pengetatan
-- policy baca referensi, guard dispensasi presensi, dan guard finalisasi nilai.

-- Helper SECURITY DEFINER agar policy krs/nilai dapat memeriksa relasi wali
-- tanpa memicu rekursi RLS mahasiswa <-> krs.
CREATE OR REPLACE FUNCTION public.fn_is_wali_mahasiswa(p_npm text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.mahasiswa m
        WHERE m.npm = p_npm
          AND m.id_dosen_wali = public.fn_current_dosen_nidn()
    )
$$;

REVOKE ALL ON FUNCTION public.fn_is_wali_mahasiswa(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_is_wali_mahasiswa(text) TO authenticated;

-- 1. Mahasiswa: dosen wali boleh membaca mahasiswa asuhannya.
DROP POLICY IF EXISTS mahasiswa_select ON public.mahasiswa;
CREATE POLICY mahasiswa_select ON public.mahasiswa FOR SELECT TO authenticated
    USING (
        public.fn_is_admin()
        OR id_user = auth.uid()
        OR id_dosen_wali = public.fn_current_dosen_nidn()
        OR EXISTS (
            SELECT 1 FROM public.krs k
            JOIN public.kelas_dosen kd ON kd.id_kelas = k.id_kelas
            WHERE k.id_mahasiswa = mahasiswa.npm
              AND kd.id_dosen = public.fn_current_dosen_nidn()
        )
    );

-- 2. Referensi identitas/penugasan: buka seperlunya saja.
DROP POLICY IF EXISTS dosen_select ON public.dosen;
CREATE POLICY dosen_select ON public.dosen FOR SELECT TO authenticated
    USING (
        public.fn_is_admin()
        OR id_user = auth.uid()
        OR nidn = public.fn_current_dosen_nidn()
    );

DROP POLICY IF EXISTS kelas_dosen_select ON public.kelas_dosen;
CREATE POLICY kelas_dosen_select ON public.kelas_dosen FOR SELECT TO authenticated
    USING (
        public.fn_is_admin()
        OR id_dosen = public.fn_current_dosen_nidn()
    );

-- 3. KRS: PA boleh membaca KRS asuhan; update PA hanya oleh wali mahasiswa
--    tersebut (bukan pengampu kelas).
DROP POLICY IF EXISTS krs_select ON public.krs;
CREATE POLICY krs_select ON public.krs FOR SELECT TO authenticated
    USING (
        public.fn_is_admin()
        OR id_mahasiswa = public.fn_current_mhs_npm()
        OR public.fn_is_wali_mahasiswa(krs.id_mahasiswa)
        OR EXISTS (
            SELECT 1 FROM public.kelas_dosen kd
            WHERE kd.id_kelas = krs.id_kelas
              AND kd.id_dosen = public.fn_current_dosen_nidn()
        )
    );

DROP POLICY IF EXISTS krs_update_pa ON public.krs;
CREATE POLICY krs_update_pa ON public.krs FOR UPDATE TO authenticated
    USING (
        status = 'MENUNGGU_APPROVAL'
        AND public.fn_is_wali_mahasiswa(krs.id_mahasiswa)
    )
    WITH CHECK (
        status IN ('AKTIF', 'BATAL')
        AND public.fn_is_wali_mahasiswa(krs.id_mahasiswa)
    );

-- 4. Nilai: wali dapat membaca nilai asuhan untuk perhitungan IPS (v_khs).
DROP POLICY IF EXISTS nilai_select ON public.nilai;
CREATE POLICY nilai_select ON public.nilai FOR SELECT TO authenticated
    USING (
        public.fn_is_admin()
        OR EXISTS (
            SELECT 1 FROM public.krs k
            WHERE k.id = nilai.id_krs
              AND k.id_mahasiswa = public.fn_current_mhs_npm()
        )
        OR EXISTS (
            SELECT 1 FROM public.krs k
            WHERE k.id = nilai.id_krs
              AND public.fn_is_wali_mahasiswa(k.id_mahasiswa)
        )
        OR EXISTS (
            SELECT 1 FROM public.krs k
            JOIN public.kelas_dosen kd ON kd.id_kelas = k.id_kelas
            WHERE k.id = nilai.id_krs
              AND kd.id_dosen = public.fn_current_dosen_nidn()
        )
    );

-- 5. Bimbingan: hanya PA aktif yang boleh menulis bimbingan asuhannya.
DROP POLICY IF EXISTS bimbingan_dosen_write ON public.bimbingan_akademik;
CREATE POLICY bimbingan_dosen_write ON public.bimbingan_akademik FOR ALL TO authenticated
    USING (
        id_dosen = public.fn_current_dosen_nidn()
        AND public.fn_is_wali_mahasiswa(bimbingan_akademik.id_mahasiswa)
    )
    WITH CHECK (
        id_dosen = public.fn_current_dosen_nidn()
        AND public.fn_is_wali_mahasiswa(bimbingan_akademik.id_mahasiswa)
    );

-- 6. Guard dispensasi: hanya admin (atau service role backend) yang boleh
--    memberi/mencabut DISPENSASI. Dosen boleh mempertahankannya apa adanya.
CREATE OR REPLACE FUNCTION public.fn_guard_rekap_dispensasi()
RETURNS trigger
LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
    IF auth.uid() IS NOT NULL AND NOT public.fn_is_admin() THEN
        IF TG_OP = 'INSERT' AND NEW.status = 'DISPENSASI' THEN
            RAISE EXCEPTION 'Dispensasi hanya dapat diberikan admin.'
                USING ERRCODE = '42501';
        ELSIF TG_OP = 'UPDATE' THEN
            IF NEW.status = 'DISPENSASI' AND OLD.status IS DISTINCT FROM 'DISPENSASI' THEN
                RAISE EXCEPTION 'Dispensasi hanya dapat diberikan admin.'
                    USING ERRCODE = '42501';
            END IF;
            IF OLD.status = 'DISPENSASI' AND NEW.status IS DISTINCT FROM 'DISPENSASI' THEN
                RAISE EXCEPTION 'Dispensasi hanya dapat dicabut admin.'
                    USING ERRCODE = '42501';
            END IF;
            IF NEW.status = 'DISPENSASI'
               AND (NEW.id_presensi, NEW.id_krs)
                   IS DISTINCT FROM (OLD.id_presensi, OLD.id_krs) THEN
                RAISE EXCEPTION 'Dispensasi tidak dapat dipindahkan.'
                    USING ERRCODE = '42501';
            END IF;
        END IF;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_guard_rekap_dispensasi ON public.rekap_presensi;
CREATE TRIGGER trg_guard_rekap_dispensasi
    BEFORE INSERT OR UPDATE ON public.rekap_presensi
    FOR EACH ROW EXECUTE FUNCTION public.fn_guard_rekap_dispensasi();

-- 7. Guard finalisasi: hanya pengampu utama (atau admin) yang boleh
--    mengubah flag sudah_final.
CREATE OR REPLACE FUNCTION public.fn_guard_finalisasi_nilai()
RETURNS trigger
LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
DECLARE
    v_utama boolean;
BEGIN
    IF auth.uid() IS NULL OR public.fn_is_admin() THEN
        RETURN NEW;
    END IF;
    IF TG_OP = 'UPDATE'
       AND NEW.sudah_final IS NOT DISTINCT FROM OLD.sudah_final THEN
        RETURN NEW;
    END IF;
    IF NEW.sudah_final THEN
        SELECT EXISTS (
            SELECT 1
            FROM public.krs k
            JOIN public.kelas_dosen kd ON kd.id_kelas = k.id_kelas
            WHERE k.id = NEW.id_krs
              AND kd.id_dosen = public.fn_current_dosen_nidn()
              AND kd.pengampu_utama
        ) INTO v_utama;
        IF NOT v_utama THEN
            RAISE EXCEPTION 'Hanya pengampu utama yang dapat memfinalisasi nilai.'
                USING ERRCODE = '42501';
        END IF;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_guard_finalisasi_nilai ON public.nilai;
CREATE TRIGGER trg_guard_finalisasi_nilai
    BEFORE INSERT OR UPDATE ON public.nilai
    FOR EACH ROW EXECUTE FUNCTION public.fn_guard_finalisasi_nilai();
