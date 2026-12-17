import 'package:supabase/supabase.dart';
import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:uuid/uuid.dart';

/// Implementasi [AuthRepository], [UserRepository], [MasterRepository],
/// [CivitasRepository], [DashboardRepository], [DosenRepository],
/// [AuditRepository], dan [LetterRepository] melalui Supabase (PostgREST +
/// GoTrue Auth) dengan kunci service role sehingga operasi backend melewati
/// RLS — ekuivalen [PostgresBackend] tapi melalui Supabase client daripada
/// `package:postgres` mentah.
///
/// Variabel lingkungan yang dibutuhkan:
///   - SUPABASE_URL
///   - SUPABASE_SERVICE_ROLE_KEY (hanya backend)
class SupabaseBackend
    implements
        AuthRepository,
        UserRepository,
        MasterRepository,
        CivitasRepository,
        DashboardRepository,
        DosenRepository,
        AuditRepository,
        LetterRepository {
  SupabaseBackend({String? url, String? serviceRoleKey}) {
    final u = (url ?? const String.fromEnvironment('SUPABASE_URL')).trim();
    final k =
        (serviceRoleKey ??
                const String.fromEnvironment('SUPABASE_SERVICE_ROLE_KEY'))
            .trim();
    if (u.isEmpty) {
      throw ArgumentError('SUPABASE_URL wajib diisi.');
    }
    if (k.isEmpty) {
      throw ArgumentError('SUPABASE_SERVICE_ROLE_KEY wajib diisi.');
    }
    _url = u;
    _serviceRoleKey = k;
    _client = SupabaseClient(u, k);
  }

  late final String _url;
  late final String _serviceRoleKey;
  late final SupabaseClient _client;

  // ================================================================== auth

  @override
  Future<AppUser?> authenticate(String identifier, String password) async {
    final id = normalizeIdentifier(identifier);
    if (id.isEmpty || password.isEmpty) return null;
    final email = await _resolveLoginEmail(id);
    if (email == null) return null;

    // Client sementara: signInWithPassword mengubah sesi client. Memakainya
    // pada client service-role akan membuat request berikutnya berjalan
    // sebagai user tersebut (RLS), bukan service role.
    final authClient = SupabaseClient(
      _url,
      _serviceRoleKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    try {
      final res = await authClient.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final user = res.user;
      if (user == null) return null;
      return await _fetchProfile(user.id);
    } on AuthException {
      return null;
    } finally {
      await authClient.dispose();
    }
  }

  @override
  Future<AppUser?> findById(String id) async {
    try {
      return await _fetchProfile(id);
    } on NotFoundException {
      return null;
    }
  }

  @override
  Future<void> recordLogin(
    String userId, {
    String? ip,
    String? userAgent,
  }) async {
    await run(
      () => _client.from('log_aktivitas').insert({
        'id_user': userId,
        'aksi': 'LOGIN',
        'entitas': 'user',
        'alamat_ip': ip,
        'user_agent': userAgent,
        'metadata': {'source': 'api'},
      }),
    );
  }

  // ================================================================== users

  @override
  Future<Page<AppUser>> list(
    AppUser actor,
    PageRequest request, {
    String? role,
  }) async {
    final normalized = request.normalized();
    final q = normalized.query;
    final roleIds = role == null
        ? const <String>{}
        : await _userIdsByRole(role);

    var countB = _client.from('user').select('id');
    if (q != null && q.isNotEmpty) {
      countB = countB.or('email.ilike.%$q%,nama_lengkap.ilike.%$q%');
    }
    if (roleIds.isNotEmpty) {
      countB = countB.inFilter('id', roleIds.toList(growable: false));
    }
    final countResp = await countB.count(CountOption.exact);
    final total = countResp.count;

    var dataB = _client
        .from('user')
        .select('id,email,nama_lengkap,telepon,url_avatar,aktif');
    if (q != null && q.isNotEmpty) {
      dataB = dataB.or('email.ilike.%$q%,nama_lengkap.ilike.%$q%');
    }
    if (roleIds.isNotEmpty) {
      dataB = dataB.inFilter('id', roleIds.toList(growable: false));
    }
    final offset = normalized.offset;
    final rows = await dataB
        .order('nama_lengkap')
        .range(offset, offset + normalized.limit - 1);
    final roleMap = await _roleNamesForUsers(
      rows.map((r) => r['id'] as String).toList(growable: false),
    );

    return Page(
      items: rows
          .map(
            (r) => AppUser(
              id: r['id'] as String,
              email: r['email'] as String,
              namaLengkap: r['nama_lengkap'] as String,
              telepon: r['telepon'] as String?,
              urlAvatar: r['url_avatar'] as String?,
              aktif: r['aktif'] as bool,
              roles: roleMap[r['id'] as String] ?? const [],
            ),
          )
          .toList(),
      total: total,
      page: normalized.page,
      limit: normalized.limit,
    );
  }

  @override
  Future<AppUser> create(
    AppUser actor, {
    required String email,
    required String namaLengkap,
    required List<String> roles,
    String? telepon,
    String? password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!_emailRe.hasMatch(cleanEmail)) {
      throw const ValidationException('Format email tidak valid.');
    }
    if (namaLengkap.trim().length < 3) {
      throw const ValidationException('Nama minimal 3 karakter.');
    }
    final cleanRoles = roles.map((e) => e.toUpperCase()).toSet().toList();
    if (cleanRoles.isEmpty ||
        !cleanRoles.every(
          (r) => r == 'ADMIN' || r == 'DOSEN' || r == 'MAHASISWA',
        )) {
      throw const ValidationException(
        'Role harus ADMIN, DOSEN, atau MAHASISWA.',
      );
    }
    if (password != null && password.length < 8) {
      throw const ValidationException('Password minimal 8 karakter.');
    }

    final uid = await run(() async {
      final created = await _client.auth.admin.createUser(
        AdminUserAttributes(
          email: cleanEmail,
          password: password!,
          emailConfirm: true,
          userMetadata: {'nama_lengkap': namaLengkap.trim()},
        ),
      );
      final id = created.user?.id;
      if (id == null) throw const UnauthorizedException('Gagal membuat akun.');
      await _client.from('user').insert({
        'id': id,
        'email': cleanEmail,
        'nama_lengkap': namaLengkap.trim(),
        'telepon': telepon?.trim(),
        'aktif': true,
      });
      await _replaceRoles(id, cleanRoles);
      await _audit(actor.id, 'USER_CREATE', 'user', id, {'email': cleanEmail});
      return id;
    });
    final user = await findById(uid);
    if (user == null) {
      throw const NotFoundException('Pengguna tidak ditemukan.');
    }
    return user;
  }

  @override
  Future<AppUser> update(
    AppUser actor,
    String id, {
    String? namaLengkap,
    String? telepon,
    String? urlAvatar,
    bool? aktif,
    List<String>? roles,
  }) async {
    if (namaLengkap != null && namaLengkap.trim().length < 3) {
      throw const ValidationException('Nama minimal 3 karakter.');
    }
    final cleanRoles = roles?.map((e) => e.toUpperCase()).toSet().toList();
    if (cleanRoles != null &&
        (cleanRoles.isEmpty ||
            !cleanRoles.every(
              (r) => r == 'ADMIN' || r == 'DOSEN' || r == 'MAHASISWA',
            ))) {
      throw const ValidationException(
        'Role harus ADMIN, DOSEN, atau MAHASISWA.',
      );
    }

    await run(() async {
      final fields = <String, Object?>{};
      if (namaLengkap != null) fields['nama_lengkap'] = namaLengkap.trim();
      if (telepon != null) fields['telepon'] = telepon.trim();
      if (urlAvatar != null) fields['url_avatar'] = urlAvatar;
      if (aktif != null) fields['aktif'] = aktif;
      if (fields.isNotEmpty) {
        await _client.from('user').update(fields).eq('id', id);
      }
      if (roles != null) await _replaceRoles(id, cleanRoles!);
      await _audit(actor.id, 'USER_UPDATE', 'user', id, {
        'roles': ?roles,
        'aktif': ?aktif,
      });
    });
    final user = await findById(id);
    if (user == null) {
      throw const NotFoundException('Pengguna tidak ditemukan.');
    }
    return user;
  }

  @override
  Future<List<String>> roles(AppUser actor) async {
    final rows = await _client.from('role').select('nama').order('nama');
    return rows.map((r) => r['nama'] as String).toList();
  }

  @override
  Future<void> resetPassword(AppUser actor, String id, String password) {
    return run(() async {
      await _client.auth.admin.updateUserById(
        id,
        attributes: AdminUserAttributes(password: password),
      );
      await _audit(actor.id, 'USER_RESET_PASSWORD', 'user', id, const {});
    });
  }

  // ================================================================== master

  @override
  Future<List<ProgramStudi>> programStudi(AppUser actor) async {
    final rows = await _client
        .from('program_studi')
        .select('id,nama,kode,jenjang')
        .order('nama');
    return rows
        .map(
          (r) => ProgramStudi(
            id: r['id'] as String,
            nama: r['nama'] as String,
            kode: r['kode'] as String,
            jenjang: r['jenjang'] as String,
          ),
        )
        .toList();
  }

  @override
  Future<List<PeriodeAkademik>> periode(AppUser actor) async {
    final rows = await _client
        .from('periode_akademik')
        .select(
          'id,nama,tahun_akademik,semester,tanggal_mulai,tanggal_selesai,aktif',
        )
        .order('aktif', ascending: false)
        .order('tanggal_mulai', ascending: false);
    return rows
        .map(
          (r) => PeriodeAkademik(
            id: r['id'] as String,
            nama: r['nama'] as String,
            tahunAkademik: r['tahun_akademik'] as String,
            semester: r['semester'] as String,
            tanggalMulai: _parseDate(r['tanggal_mulai'])!,
            tanggalSelesai: _parseDate(r['tanggal_selesai'])!,
            aktif: r['aktif'] as bool,
          ),
        )
        .toList();
  }

  @override
  Future<List<Ruangan>> ruangan(AppUser actor) async {
    final rows = await _client
        .from('ruangan')
        .select('id,kode,nama,kapasitas,gedung')
        .order('kode');
    return rows
        .map(
          (r) => Ruangan(
            id: r['id'] as String,
            kode: r['kode'] as String,
            nama: r['nama'] as String,
            kapasitas: _int(r['kapasitas']),
            gedung: r['gedung'] as String?,
          ),
        )
        .toList();
  }

  @override
  Future<List<MataKuliah>> mataKuliah(AppUser actor) async {
    final rows = await _client
        .from('mata_kuliah')
        .select(
          'id,kode,nama,sks,semester,jenis,sks_teori,sks_praktikum,deskripsi',
        )
        .order('kode');
    return rows
        .map(
          (r) => MataKuliah(
            id: r['id'] as String,
            kode: r['kode'] as String,
            nama: r['nama'] as String,
            sks: _int(r['sks']),
            semester: _int(r['semester']),
            jenis: r['jenis'] as String,
            sksTeori: _int(r['sks_teori']),
            sksPraktikum: _int(r['sks_praktikum']),
            deskripsi: r['deskripsi'] as String?,
          ),
        )
        .toList();
  }

  @override
  Future<List<Kurikulum>> kurikulum(AppUser actor) async {
    final rows = await _client
        .from('kurikulum')
        .select('id,id_program_studi,nama,tahun,aktif,total_sks_lulus')
        .order('tahun', ascending: false)
        .order('nama');
    return rows
        .map(
          (r) => Kurikulum(
            id: r['id'] as String,
            idProgramStudi: r['id_program_studi'] as String,
            nama: r['nama'] as String,
            tahun: _int(r['tahun']),
            aktif: r['aktif'] as bool,
            totalSksLulus: _int(r['total_sks_lulus']),
          ),
        )
        .toList();
  }

  @override
  Future<ProgramStudi> saveProgramStudi(
    AppUser actor, {
    String? id,
    required String kode,
    required String nama,
    required String jenjang,
  }) async {
    final payload = {'kode': kode, 'nama': nama, 'jenjang': jenjang};
    final row = id == null
        ? (await _client
              .from('program_studi')
              .insert(payload)
              .select()
              .single())
        : (await _client
              .from('program_studi')
              .update(payload)
              .eq('id', id)
              .select()
              .single());
    await _audit(
      actor.id,
      id == null ? 'PRODI_CREATE' : 'PRODI_UPDATE',
      'program_studi',
      row['id'] as String,
      {'kode': kode},
    );
    return ProgramStudi(
      id: row['id'] as String,
      nama: row['nama'] as String,
      kode: row['kode'] as String,
      jenjang: row['jenjang'] as String,
    );
  }

  @override
  Future<PeriodeAkademik> savePeriode(
    AppUser actor, {
    String? id,
    required String nama,
    required String tahunAkademik,
    required String semester,
    required DateTime tanggalMulai,
    required DateTime tanggalSelesai,
    bool aktif = false,
  }) async {
    if (aktif) {
      await _client
          .from('periode_akademik')
          .update({'aktif': false})
          .eq('aktif', true);
    }
    final payload = {
      'nama': nama,
      'tahun_akademik': tahunAkademik,
      'semester': semester,
      'tanggal_mulai': tanggalMulai.toIso8601String().split('T').first,
      'tanggal_selesai': tanggalSelesai.toIso8601String().split('T').first,
      'aktif': aktif,
    };
    final row = id == null
        ? (await _client
              .from('periode_akademik')
              .insert(payload)
              .select()
              .single())
        : (await _client
              .from('periode_akademik')
              .update(payload)
              .eq('id', id)
              .select()
              .single());
    await _audit(
      actor.id,
      id == null ? 'PERIODE_CREATE' : 'PERIODE_UPDATE',
      'periode_akademik',
      row['id'] as String,
      {'nama': nama},
    );
    return _toPeriode(row);
  }

  @override
  Future<PeriodeAkademik> activatePeriode(AppUser actor, String id) async {
    await _client
        .from('periode_akademik')
        .update({'aktif': false})
        .eq('aktif', true);
    final row = await _client
        .from('periode_akademik')
        .update({'aktif': true})
        .eq('id', id)
        .select()
        .single();
    await _audit(
      actor.id,
      'PERIODE_ACTIVATE',
      'periode_akademik',
      id,
      const {},
    );
    return _toPeriode(row);
  }

  @override
  Future<Ruangan> saveRuangan(
    AppUser actor, {
    String? id,
    required String kode,
    required String nama,
    required int kapasitas,
    String? gedung,
    bool aktif = true,
  }) async {
    final payload = {
      'kode': kode,
      'nama': nama,
      'kapasitas': kapasitas,
      'gedung': gedung,
    };
    final row = id == null
        ? (await _client.from('ruangan').insert(payload).select().single())
        : (await _client
              .from('ruangan')
              .update(payload)
              .eq('id', id)
              .select()
              .single());
    await _audit(
      actor.id,
      id == null ? 'RUANGAN_CREATE' : 'RUANGAN_UPDATE',
      'ruangan',
      row['id'] as String,
      {'kode': kode},
    );
    return Ruangan(
      id: row['id'] as String,
      kode: row['kode'] as String,
      nama: row['nama'] as String,
      kapasitas: _int(row['kapasitas']),
      gedung: row['gedung'] as String?,
    );
  }

  PeriodeAkademik _toPeriode(Map<String, dynamic> r) => PeriodeAkademik(
    id: r['id'] as String,
    nama: r['nama'] as String,
    tahunAkademik: r['tahun_akademik'] as String,
    semester: r['semester'] as String,
    tanggalMulai: _parseDate(r['tanggal_mulai'])!,
    tanggalSelesai: _parseDate(r['tanggal_selesai'])!,
    aktif: r['aktif'] as bool,
  );

  // ================================================================== civitas

  @override
  Future<Page<Mahasiswa>> listMahasiswa(
    AppUser actor,
    PageRequest request, {
    String? status,
  }) async {
    if (status != null && !{'AKTIF', 'CUTI', 'LULUS', 'DO'}.contains(status)) {
      throw const ValidationException('Status mahasiswa tidak valid.');
    }
    final normalized = request.normalized();
    final q = normalized.query;

    var countB = _client.from('mahasiswa').select('npm');
    if (q != null && q.isNotEmpty) {
      countB = countB.or('npm.ilike.%$q%,nama_lengkap.ilike.%$q%');
    }
    if (status != null) {
      countB = countB.eq('status', status);
    }
    final countResp = await countB.count(CountOption.exact);
    final total = countResp.count;

    var dataB = _client
        .from('mahasiswa')
        .select(
          'npm,id_user,nama_lengkap,id_program_studi,tahun_masuk,jenis_kelamin,tanggal_lahir,status,id_dosen_wali,nik,nama_ibu_kandung',
        );
    if (q != null && q.isNotEmpty) {
      dataB = dataB.or('npm.ilike.%$q%,nama_lengkap.ilike.%$q%');
    }
    if (status != null) {
      dataB = dataB.eq('status', status);
    }
    final offset = normalized.offset;
    final rows = await dataB
        .order('npm')
        .range(offset, offset + normalized.limit - 1);
    return Page(
      items: rows.map(_toMahasiswa).toList(),
      total: total,
      page: normalized.page,
      limit: normalized.limit,
    );
  }

  @override
  Future<Page<Dosen>> listDosen(
    AppUser actor,
    PageRequest request, {
    String? status,
  }) async {
    if (status != null && !{'AKTIF', 'TIDAK_AKTIF'}.contains(status)) {
      throw const ValidationException('Status dosen tidak valid.');
    }
    final normalized = request.normalized();
    final q = normalized.query;

    var countB = _client.from('dosen').select('nidn');
    if (q != null && q.isNotEmpty) {
      countB = countB.or('nidn.ilike.%$q%,nama_lengkap.ilike.%$q%');
    }
    if (status != null) {
      countB = countB.eq('status', status);
    }
    final countResp = await countB.count(CountOption.exact);
    final total = countResp.count;

    var dataB = _client
        .from('dosen')
        .select(
          'nidn,id_user,nama_lengkap,id_program_studi,status,gelar_akademik,jenis_kelamin,tanggal_lahir',
        );
    if (q != null && q.isNotEmpty) {
      dataB = dataB.or('nidn.ilike.%$q%,nama_lengkap.ilike.%$q%');
    }
    if (status != null) {
      dataB = dataB.eq('status', status);
    }
    final offset = normalized.offset;
    final rows = await dataB
        .order('nama_lengkap')
        .range(offset, offset + normalized.limit - 1);
    return Page(
      items: rows.map(_toDosen).toList(),
      total: total,
      page: normalized.page,
      limit: normalized.limit,
    );
  }

  @override
  Future<String> nextNpm(AppUser actor, String prefix) async {
    if (!RegExp(r'^[0-9]{7}$').hasMatch(prefix)) {
      throw const ValidationException('Prefix NPM harus 7 digit.');
    }
    final result = await _client.rpc('fn_next_npm', params: {'prefix': prefix});
    return result as String;
  }

  @override
  Future<Mahasiswa> createMahasiswa(
    AppUser actor,
    CreateMahasiswaInput input,
  ) async {
    if (!_emailRe.hasMatch(input.email.trim())) {
      throw const ValidationException('Format email tidak valid.');
    }
    if (input.namaLengkap.trim().length < 3) {
      throw const ValidationException('Nama minimal 3 karakter.');
    }
    if (!{'L', 'P'}.contains(input.jenisKelamin)) {
      throw const ValidationException('Jenis kelamin harus L atau P.');
    }
    final year = DateTime.now().year;
    if (input.tahunMasuk < 2000 || input.tahunMasuk > year + 1) {
      throw const ValidationException('Tahun masuk tidak valid.');
    }
    if (input.npm != null && !RegExp(r'^[0-9]{10}$').hasMatch(input.npm!)) {
      throw const ValidationException('NPM harus tepat 10 digit angka.');
    }
    if (input.password != null && input.password!.length < 8) {
      throw const ValidationException('Password minimal 8 karakter.');
    }

    return run(() async {
      final npm = input.npm ?? await _generateNpm(input);
      final password = input.password!;

      final created = await _client.auth.admin.createUser(
        AdminUserAttributes(
          email: input.email.toLowerCase(),
          password: password,
          emailConfirm: true,
        ),
      );
      final uid = created.user?.id;
      if (uid == null) throw const UnauthorizedException('Gagal membuat akun.');
      await _client.from('user').insert({
        'id': uid,
        'email': input.email.toLowerCase(),
        'nama_lengkap': input.namaLengkap.trim(),
        'telepon': input.telepon,
        'aktif': true,
      });
      await _replaceRoles(uid, const ['MAHASISWA']);
      await _client.from('mahasiswa').insert({
        'npm': npm,
        'id_user': uid,
        'nama_lengkap': input.namaLengkap.trim(),
        'id_program_studi': input.idProgramStudi,
        'tahun_masuk': input.tahunMasuk,
        'jenis_kelamin': input.jenisKelamin,
        'tanggal_lahir': input.tanggalLahir?.toIso8601String().split('T').first,
        'status': 'AKTIF',
        'id_dosen_wali': input.idDosenWali,
        'nik': input.nik,
        'nama_ibu_kandung': input.namaIbuKandung,
      });
      await _audit(actor.id, 'MAHASISWA_CREATE', 'mahasiswa', npm, {
        'email': input.email,
      });
      return (await _findMahasiswa(npm))!;
    });
  }

  @override
  Future<Dosen> createDosen(AppUser actor, CreateDosenInput input) async {
    if (!_emailRe.hasMatch(input.email.trim())) {
      throw const ValidationException('Format email tidak valid.');
    }
    if (!RegExp(r'^[0-9]{8,}$').hasMatch(input.nidn)) {
      throw const ValidationException('NIDN minimal 8 digit angka.');
    }
    if (input.namaLengkap.trim().length < 3) {
      throw const ValidationException('Nama minimal 3 karakter.');
    }
    if (input.password != null && input.password!.length < 8) {
      throw const ValidationException('Password minimal 8 karakter.');
    }

    return run(() async {
      final password = input.password!;
      final created = await _client.auth.admin.createUser(
        AdminUserAttributes(
          email: input.email.toLowerCase(),
          password: password,
          emailConfirm: true,
        ),
      );
      final uid = created.user?.id;
      if (uid == null) throw const UnauthorizedException('Gagal membuat akun.');
      await _client.from('user').insert({
        'id': uid,
        'email': input.email.toLowerCase(),
        'nama_lengkap': input.namaLengkap.trim(),
        'telepon': input.telepon,
        'aktif': true,
      });
      await _replaceRoles(uid, const ['DOSEN']);
      await _client.from('dosen').insert({
        'nidn': input.nidn,
        'id_user': uid,
        'nama_lengkap': input.namaLengkap.trim(),
        'id_program_studi': input.idProgramStudi,
        'gelar_akademik': input.gelarAkademik,
        'jenis_kelamin': input.jenisKelamin,
        'tanggal_lahir': input.tanggalLahir?.toIso8601String().split('T').first,
        'status': 'AKTIF',
      });
      await _audit(actor.id, 'DOSEN_CREATE', 'dosen', input.nidn, {
        'email': input.email,
      });
      return (await _findDosen(input.nidn))!;
    });
  }

  @override
  Future<Mahasiswa> updateMahasiswa(
    AppUser actor,
    String npm, {
    String? namaLengkap,
    String? status,
    String? idDosenWali,
    String? telepon,
  }) async {
    if (status != null && !{'AKTIF', 'CUTI', 'LULUS', 'DO'}.contains(status)) {
      throw const ValidationException('Status mahasiswa tidak valid.');
    }
    if (namaLengkap != null && namaLengkap.trim().length < 3) {
      throw const ValidationException('Nama minimal 3 karakter.');
    }

    await run(() async {
      await _client
          .from('mahasiswa')
          .update({
            if (namaLengkap != null) 'nama_lengkap': namaLengkap.trim(),
            'status': ?status,
            'id_dosen_wali': ?idDosenWali,
          })
          .eq('npm', npm);
      if (telepon != null) {
        final row = await _client
            .from('mahasiswa')
            .select('id_user')
            .eq('npm', npm)
            .maybeSingle();
        final idUser = row?['id_user'] as String?;
        if (idUser != null) {
          await _client
              .from('user')
              .update({'telepon': telepon.trim()})
              .eq('id', idUser);
        }
      }
      await _audit(actor.id, 'MAHASISWA_UPDATE', 'mahasiswa', npm, {
        'status': ?status,
      });
    });
    final mhs = await _findMahasiswa(npm);
    if (mhs == null) {
      throw const NotFoundException('Mahasiswa tidak ditemukan.');
    }
    return mhs;
  }

  @override
  Future<Dosen> updateDosen(
    AppUser actor,
    String nidn, {
    String? namaLengkap,
    String? status,
    String? telepon,
  }) async {
    if (status != null && !{'AKTIF', 'TIDAK_AKTIF'}.contains(status)) {
      throw const ValidationException('Status dosen tidak valid.');
    }
    if (namaLengkap != null && namaLengkap.trim().length < 3) {
      throw const ValidationException('Nama minimal 3 karakter.');
    }

    await run(() async {
      await _client
          .from('dosen')
          .update({
            if (namaLengkap != null) 'nama_lengkap': namaLengkap.trim(),
            'status': ?status,
          })
          .eq('nidn', nidn);
      if (telepon != null) {
        final row = await _client
            .from('dosen')
            .select('id_user')
            .eq('nidn', nidn)
            .maybeSingle();
        final idUser = row?['id_user'] as String?;
        if (idUser != null) {
          await _client
              .from('user')
              .update({'telepon': telepon.trim()})
              .eq('id', idUser);
        }
      }
      await _audit(actor.id, 'DOSEN_UPDATE', 'dosen', nidn, {
        'status': ?status,
      });
    });
    final dosen = await _findDosen(nidn);
    if (dosen == null) throw const NotFoundException('Dosen tidak ditemukan.');
    return dosen;
  }

  // ================================================================== dashboard

  @override
  Future<DashboardStats> stats(AppUser actor) async {
    final row = await _client.from('v_dashboard_stats').select().maybeSingle();
    if (row == null) {
      throw const NotFoundException('Statistik dashboard tidak tersedia.');
    }
    return DashboardStats(
      mahasiswaAktif: _int(row['mahasiswa_aktif']),
      dosenAktif: _int(row['dosen_aktif']),
      programStudi: _int(row['program_studi']),
      krsAktif: _int(row['krs_aktif']),
      krsMenunggu: _int(row['krs_menunggu']),
      suratMenunggu: _int(row['surat_menunggu']),
      aktivitasHariIni: _int(row['aktivitas_hari_ini']),
    );
  }

  // ================================================================== audit

  @override
  Future<Page<AuditLog>> listLogs(AppUser actor, PageRequest request) async {
    final normalized = request.normalized();

    var countB = _client.from('log_aktivitas').select('id');
    final countResp = await countB.count(CountOption.exact);
    final total = countResp.count;

    final offset = normalized.offset;
    final rows = await _client
        .from('log_aktivitas')
        .select(
          'id,id_user,aksi,entitas,id_entitas,metadata,alamat_ip,dibuat_pada',
        )
        .order('dibuat_pada', ascending: false)
        .order('id', ascending: false)
        .range(offset, offset + normalized.limit - 1);
    return Page(
      items: rows
          .map(
            (r) => AuditLog(
              id: r['id'] as String,
              idUser: r['id_user'] as String?,
              aksi: r['aksi'] as String,
              entitas: r['entitas'] as String,
              idEntitas: r['id_entitas'] as String?,
              metadata: (r['metadata'] as Map?)?.cast<String, Object?>(),
              alamatIp: r['alamat_ip'] as String?,
              dibuatPada: _parseDate(r['dibuat_pada'])!,
            ),
          )
          .toList(),
      total: total,
      page: normalized.page,
      limit: normalized.limit,
    );
  }

  // ================================================================== letters

  @override
  Future<Map<String, Object?>?> verifyLetter(String token) async {
    final rows = await _client.rpc(
      'fn_verify_letter',
      params: {'p_token': token},
    );
    if (rows is! List || rows.isEmpty) return null;
    final row = rows.first;
    return row is Map ? row.cast<String, Object?>() : null;
  }

  // ==================================================================== dosen

  @override
  Future<DosenDashboard> dashboard(AppUser actor, {String? periodeId}) {
    return run(() async {
      final periode = await _dosenPeriode(periodeId);
      final nidn = await _nidn(actor);
      if (nidn == null) {
        return DosenDashboard(
          periode: periode,
          kelas: const [],
          jadwal: const [],
          totalSks: 0,
          totalPesertaAktif: 0,
          kelasBelumFinal: 0,
        );
      }
      final profil = await _dosenProfile(nidn);
      final kelas = await _dosenKelasRows(nidn, periode.id);
      final jadwal = await _dosenJadwalRows(nidn, periode.id, null);
      return DosenDashboard(
        profil: profil,
        periode: periode,
        kelas: kelas,
        jadwal: jadwal,
        totalSks: kelas.fold(0, (sum, k) => sum + k.sks),
        totalPesertaAktif: kelas.fold(0, (sum, k) => sum + k.pesertaAktif),
        kelasBelumFinal: kelas.where((k) => k.nilaiStatus != 'FINAL').length,
      );
    });
  }

  @override
  Future<DosenKelas> kelas(AppUser actor, {String? periodeId}) {
    return run(() async {
      final periode = await _dosenPeriode(periodeId);
      final nidn = await _nidn(actor);
      final items = nidn == null
          ? const <KelasAmpuan>[]
          : await _dosenKelasRows(nidn, periode.id);
      return DosenKelas(periode: periode, items: items);
    });
  }

  @override
  Future<bool> ownsKelas(AppUser actor, String kelasId) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return false;
      final rows = await _client
          .from('kelas_dosen')
          .select('id_kelas')
          .eq('id_dosen', nidn)
          .eq('id_kelas', kelasId)
          .limit(1);
      return rows.isNotEmpty;
    });
  }

  @override
  Future<List<PesertaKelas>> peserta(AppUser actor, String kelasId) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return const [];
      final owned = await _client
          .from('kelas_dosen')
          .select('id_kelas')
          .eq('id_dosen', nidn)
          .eq('id_kelas', kelasId)
          .limit(1);
      if (owned.isEmpty) return const [];

      final krsRows = await _client
          .from('krs')
          .select('id_mahasiswa,status')
          .eq('id_kelas', kelasId)
          .eq('status', 'AKTIF');
      if (krsRows.isEmpty) return const [];

      final statusByNpm = {
        for (final r in krsRows)
          r['id_mahasiswa'] as String: r['status'] as String,
      };
      final npms = statusByNpm.keys.toList();
      final mhsRows = await _client
          .from('mahasiswa')
          .select('npm,nama_lengkap,id_program_studi')
          .inFilter('npm', npms);
      if (mhsRows.isEmpty) return const [];

      final prodiIds = mhsRows
          .map((r) => r['id_program_studi'] as String)
          .toSet()
          .toList();
      final prodiRows = await _client
          .from('program_studi')
          .select('id,nama')
          .inFilter('id', prodiIds);
      final prodiById = {
        for (final r in prodiRows) r['id'] as String: r['nama'] as String,
      };

      final items = mhsRows
          .map(
            (r) => PesertaKelas(
              npm: r['npm'] as String,
              namaLengkap: r['nama_lengkap'] as String,
              prodi: prodiById[r['id_program_studi']] ?? '-',
              statusKrs: statusByNpm[r['npm']] ?? 'AKTIF',
            ),
          )
          .toList();
      items.sort((a, b) => a.namaLengkap.compareTo(b.namaLengkap));
      return items;
    });
  }

  @override
  Future<List<JadwalMengajar>> jadwal(
    AppUser actor, {
    String? periodeId,
    String? kelasId,
  }) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return const [];
      final periode = periodeId == null && kelasId == null
          ? await _dosenPeriode(null)
          : null;
      return _dosenJadwalRows(nidn, periodeId ?? periode?.id, kelasId);
    });
  }

  Future<PeriodeAkademik> _dosenPeriode(String? periodeId) async {
    var query = _client
        .from('periode_akademik')
        .select(
          'id,nama,tahun_akademik,semester,tanggal_mulai,tanggal_selesai,aktif',
        );
    query = periodeId == null
        ? query.eq('aktif', true)
        : query.eq('id', periodeId);
    final rows = await query
        .order('aktif', ascending: false)
        .order('tanggal_mulai', ascending: false)
        .limit(1);
    if (rows.isEmpty) {
      throw const NotFoundException('Periode akademik tidak ditemukan.');
    }
    final r = rows.first;
    return PeriodeAkademik(
      id: r['id'] as String,
      nama: r['nama'] as String,
      tahunAkademik: r['tahun_akademik'] as String,
      semester: r['semester'] as String,
      tanggalMulai: _parseDate(r['tanggal_mulai'])!,
      tanggalSelesai: _parseDate(r['tanggal_selesai'])!,
      aktif: r['aktif'] == true,
    );
  }

  Future<String?> _nidn(AppUser actor) async {
    final row = await _client
        .from('dosen')
        .select('nidn')
        .eq('id_user', actor.id)
        .maybeSingle();
    return row?['nidn'] as String?;
  }

  Future<DosenProfile?> _dosenProfile(String nidn) async {
    final d = await _client
        .from('dosen')
        .select('nidn,nama_lengkap,gelar_akademik,id_program_studi,status')
        .eq('nidn', nidn)
        .maybeSingle();
    if (d == null) return null;
    final prodi = await _client
        .from('program_studi')
        .select('nama')
        .eq('id', d['id_program_studi'] as String)
        .maybeSingle();
    return DosenProfile(
      nidn: d['nidn'] as String,
      namaLengkap: d['nama_lengkap'] as String,
      gelarAkademik: d['gelar_akademik'] as String?,
      idProgramStudi: d['id_program_studi'] as String,
      prodi: prodi?['nama'] as String? ?? '-',
      status: d['status'] as String,
    );
  }

  Future<List<KelasAmpuan>> _dosenKelasRows(
    String nidn,
    String periodeId,
  ) async {
    final kdRows = await _client
        .from('kelas_dosen')
        .select('id_kelas,pengampu_utama')
        .eq('id_dosen', nidn);
    if (kdRows.isEmpty) return const [];

    final pengampu = {
      for (final r in kdRows)
        r['id_kelas'] as String: r['pengampu_utama'] == true,
    };
    final ids = pengampu.keys.toList();

    final kelasRows = await _client
        .from('kelas')
        .select(
          'id,kode,kapasitas,jumlah_terdaftar,'
          'mata_kuliah(id,kode,nama,sks)',
        )
        .inFilter('id', ids)
        .eq('id_periode_akademik', periodeId)
        .order('kode');
    if (kelasRows.isEmpty) return const [];

    final kelasIds = kelasRows.map((r) => r['id'] as String).toList();
    final krsRows = await _client
        .from('krs')
        .select('id,id_kelas,status')
        .inFilter('id_kelas', kelasIds);
    final presensiRows = await _client
        .from('presensi')
        .select('id_kelas,pertemuan_ke')
        .inFilter('id_kelas', kelasIds);

    final krsIds = krsRows.map((r) => r['id'] as String).toList();
    final nilaiRows = krsIds.isEmpty
        ? const <Map<String, dynamic>>[]
        : await _client
              .from('nilai')
              .select('id_krs,sudah_final')
              .inFilter('id_krs', krsIds);

    final aktif = <String, int>{};
    final draft = <String, int>{};
    final menunggu = <String, int>{};
    final activeKrs = <String, List<String>>{};
    for (final r in krsRows) {
      final idKelas = r['id_kelas'] as String;
      switch (r['status']) {
        case 'AKTIF':
          aktif[idKelas] = (aktif[idKelas] ?? 0) + 1;
          activeKrs.putIfAbsent(idKelas, () => []).add(r['id'] as String);
        case 'DRAFT':
          draft[idKelas] = (draft[idKelas] ?? 0) + 1;
        case 'MENUNGGU_APPROVAL':
          menunggu[idKelas] = (menunggu[idKelas] ?? 0) + 1;
      }
    }

    final finalByKrs = {
      for (final r in nilaiRows)
        r['id_krs'] as String: r['sudah_final'] == true,
    };
    final pertemuan = <String, Set<int>>{};
    for (final r in presensiRows) {
      pertemuan
          .putIfAbsent(r['id_kelas'] as String, () => <int>{})
          .add(_int(r['pertemuan_ke']));
    }

    return kelasRows.map((r) {
      final id = r['id'] as String;
      final mk = _embedded(r['mata_kuliah']);
      final active = activeKrs[id] ?? const <String>[];
      final status = active.isEmpty
          ? 'KOSONG'
          : active.every((krs) => finalByKrs[krs] == true)
          ? 'FINAL'
          : 'DRAFT';
      return KelasAmpuan(
        id: id,
        kode: r['kode'] as String,
        idMataKuliah: mk?['id'] as String? ?? '',
        kodeMk: mk?['kode'] as String? ?? '',
        namaMk: mk?['nama'] as String? ?? '-',
        sks: _int(mk?['sks']),
        kapasitas: _int(r['kapasitas']),
        terdaftar: _int(r['jumlah_terdaftar']),
        pesertaAktif: aktif[id] ?? 0,
        krsDraft: draft[id] ?? 0,
        krsMenunggu: menunggu[id] ?? 0,
        pengampuUtama: pengampu[id] ?? false,
        pertemuan: pertemuan[id]?.length ?? 0,
        nilaiStatus: status,
        nilaiPeserta: active.length,
        nilaiTerisi: active.where(finalByKrs.containsKey).length,
      );
    }).toList();
  }

  Future<List<JadwalMengajar>> _dosenJadwalRows(
    String nidn,
    String? periodeId,
    String? kelasId,
  ) async {
    final kdRows = await _client
        .from('kelas_dosen')
        .select('id_kelas')
        .eq('id_dosen', nidn);
    if (kdRows.isEmpty) return const [];

    var ids = kdRows.map((r) => r['id_kelas'] as String).toSet().toList();
    if (kelasId != null) {
      ids = ids.where((id) => id == kelasId).toList();
    }
    if (ids.isEmpty) return const [];

    var kelasQuery = _client
        .from('kelas')
        .select('id,kode,mata_kuliah(nama)')
        .inFilter('id', ids);
    if (periodeId != null) {
      kelasQuery = kelasQuery.eq('id_periode_akademik', periodeId);
    }
    final kelasRows = await kelasQuery.order('kode');
    if (kelasRows.isEmpty) return const [];

    final kelasById = {for (final r in kelasRows) r['id'] as String: r};
    final jadwalRows = await _client
        .from('jadwal_kelas')
        .select('id,id_kelas,hari,jam_mulai,jam_selesai,ruangan(nama,kode)')
        .inFilter('id_kelas', kelasById.keys.toList())
        .order('hari')
        .order('jam_mulai');

    return jadwalRows.map((r) {
      final kelas = kelasById[r['id_kelas'] as String]!;
      final mk = _embedded(kelas['mata_kuliah']);
      final ruang = _embedded(r['ruangan']);
      return JadwalMengajar(
        id: r['id'] as String,
        kelasId: kelas['id'] as String,
        kelasKode: kelas['kode'] as String,
        namaMk: mk?['nama'] as String? ?? '-',
        hari: _int(r['hari']),
        jamMulai: _hhmm(r['jam_mulai']),
        jamSelesai: _hhmm(r['jam_selesai']),
        ruang: ruang?['nama'] as String?,
        kodeRuang: ruang?['kode'] as String?,
      );
    }).toList();
  }

  // ----------------------------------------------------------- F3 presensi

  @override
  Future<PresensiKelas> presensiKelas(AppUser actor, String kelasId) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return PresensiKelas(kelasId: kelasId, items: const []);
      final presensiRows = await _client
          .from('presensi')
          .select(
            'id,id_kelas,pertemuan_ke,tanggal_pertemuan,topik,metode,'
            'id_dosen_pengajar,jam_mulai,jam_selesai',
          )
          .eq('id_kelas', kelasId)
          .order('pertemuan_ke');
      if (presensiRows.isEmpty) {
        return PresensiKelas(kelasId: kelasId, items: const []);
      }
      final ids = presensiRows.map((r) => r['id'] as String).toList();
      final rekapRows = await _client
          .from('rekap_presensi')
          .select('id_presensi,id_krs,status,keterangan')
          .inFilter('id_presensi', ids);
      final krsIds = rekapRows
          .map((r) => r['id_krs'] as String)
          .toSet()
          .toList();
      final krsRows = krsIds.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _client
                .from('krs')
                .select('id,id_mahasiswa')
                .inFilter('id', krsIds);
      final npmByKrs = {
        for (final r in krsRows)
          r['id'] as String: r['id_mahasiswa'] as String,
      };
      final npms = npmByKrs.values.toSet().toList();
      final mhsRows = npms.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _client
                .from('mahasiswa')
                .select('npm,nama_lengkap')
                .inFilter('npm', npms);
      final namaByNpm = {
        for (final r in mhsRows)
          r['npm'] as String: r['nama_lengkap'] as String,
      };
      final rekapByPresensi = <String, List<RekapPresensiItem>>{};
      for (final r in rekapRows) {
        final krsId = r['id_krs'] as String;
        final npm = npmByKrs[krsId] ?? '';
        rekapByPresensi
            .putIfAbsent(r['id_presensi'] as String, () => [])
            .add(
              RekapPresensiItem(
                krsId: krsId,
                npm: npm,
                namaLengkap: namaByNpm[npm] ?? '-',
                status: (r['status'] as String?) ?? 'ALPHA',
                keterangan: r['keterangan'] as String?,
              ),
            );
      }
      final items = presensiRows
          .map(
            (r) => PertemuanPresensi(
              id: r['id'] as String,
              kelasId: r['id_kelas'] as String,
              pertemuanKe: _int(r['pertemuan_ke']),
              tanggalPertemuan: _parseDate(r['tanggal_pertemuan'])!,
              topik: r['topik'] as String?,
              metode: (r['metode'] as String?) ?? 'LURING',
              idDosenPengajar: r['id_dosen_pengajar'] as String?,
              jamMulai: r['jam_mulai'] == null
                  ? null
                  : _hhmm(r['jam_mulai']),
              jamSelesai: r['jam_selesai'] == null
                  ? null
                  : _hhmm(r['jam_selesai']),
              rekap: (rekapByPresensi[r['id']] ?? [])
                ..sort((a, b) => a.namaLengkap.compareTo(b.namaLengkap)),
            ),
          )
          .toList();
      return PresensiKelas(kelasId: kelasId, items: items);
    });
  }

  @override
  Future<bool> ownsPresensi(AppUser actor, String presensiId) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return false;
      final p = await _client
          .from('presensi')
          .select('id_kelas')
          .eq('id', presensiId)
          .maybeSingle();
      if (p == null) return false;
      final rows = await _client
          .from('kelas_dosen')
          .select('id_kelas')
          .eq('id_kelas', p['id_kelas'] as String)
          .eq('id_dosen', nidn)
          .limit(1);
      return rows.isNotEmpty;
    });
  }

  @override
  Future<PertemuanPresensi> buatPertemuan(
    AppUser actor,
    String kelasId,
    CreatePertemuanInput input,
  ) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) throw const ForbiddenException();
      final owned = await _client
          .from('kelas_dosen')
          .select('id_kelas')
          .eq('id_kelas', kelasId)
          .eq('id_dosen', nidn)
          .limit(1);
      if (owned.isEmpty) {
        throw const ForbiddenException('Anda bukan pengampu kelas ini.');
      }
      final last = await _client
          .from('presensi')
          .select('pertemuan_ke')
          .eq('id_kelas', kelasId)
          .order('pertemuan_ke', ascending: false)
          .limit(1);
      final ke = last.isEmpty ? 1 : _int(last.first['pertemuan_ke']) + 1;
      final pengajar = input.idDosenPengajar ?? nidn;
      final row = await _client
          .from('presensi')
          .insert({
            'id_kelas': kelasId,
            'pertemuan_ke': ke,
            'tanggal_pertemuan': _dateOnly(input.tanggalPertemuan),
            'topik': input.topik,
            'metode': input.metode,
            'id_dosen_pengajar': pengajar,
            'jam_mulai': input.jamMulai,
            'jam_selesai': input.jamSelesai,
          })
          .select()
          .single();
      return PertemuanPresensi(
        id: row['id'] as String,
        kelasId: kelasId,
        pertemuanKe: _int(row['pertemuan_ke']),
        tanggalPertemuan: _parseDate(row['tanggal_pertemuan'])!,
        topik: input.topik,
        metode: input.metode,
        idDosenPengajar: pengajar,
        jamMulai: row['jam_mulai'] == null ? null : _hhmm(row['jam_mulai']),
        jamSelesai: row['jam_selesai'] == null
            ? null
            : _hhmm(row['jam_selesai']),
      );
    });
  }

  @override
  Future<PertemuanPresensi> simpanRekap(
    AppUser actor,
    String presensiId,
    List<RekapInputItem> items,
  ) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) throw const ForbiddenException();
      final pres = await _client
          .from('presensi')
          .select(
            'id,id_kelas,pertemuan_ke,tanggal_pertemuan,topik,metode,'
            'id_dosen_pengajar,jam_mulai,jam_selesai',
          )
          .eq('id', presensiId)
          .maybeSingle();
      if (pres == null) throw const NotFoundException('Presensi tidak ditemukan.');
      final kelasId = pres['id_kelas'] as String;
      final owned = await _client
          .from('kelas_dosen')
          .select('id_kelas')
          .eq('id_kelas', kelasId)
          .eq('id_dosen', nidn)
          .limit(1);
      if (owned.isEmpty) {
        throw const ForbiddenException('Anda bukan pengampu kelas ini.');
      }
      final kelas = await _client
          .from('kelas')
          .select('kode')
          .eq('id', kelasId)
          .maybeSingle();
      final kodeKelas = (kelas?['kode'] as String?) ?? '-';
      final krsRows = await _client
          .from('krs')
          .select('id,id_mahasiswa')
          .eq('id_kelas', kelasId)
          .eq('status', 'AKTIF');
      if (krsRows.isEmpty) {
        throw const ValidationException(
          'Tidak ada peserta KRS AKTIF di kelas ini.',
        );
      }
      final aktif = {
        for (final r in krsRows) r['id'] as String: r['id_mahasiswa'] as String,
      };
      final npms = aktif.values.toSet().toList();
      final mhsRows = await _client
          .from('mahasiswa')
          .select('npm,nama_lengkap')
          .inFilter('npm', npms);
      final namaByNpm = {
        for (final r in mhsRows)
          r['npm'] as String: r['nama_lengkap'] as String,
      };
      final inputById = {for (final it in items) it.krsId: it};
      for (final krsId in inputById.keys) {
        if (!aktif.containsKey(krsId)) {
          throw const ValidationException(
            'Peserta bukan bagian dari KRS AKTIF kelas ini.',
          );
        }
      }
      if (inputById.length != aktif.length) {
        throw ValidationException(
          'Rekap presensi belum lengkap: '
          '${aktif.length - inputById.length} peserta belum dipilih.',
        );
      }
      final existingRows = await _client
          .from('rekap_presensi')
          .select('id,id_krs,status')
          .eq('id_presensi', presensiId);
      final existingById = {
        for (final r in existingRows) r['id_krs'] as String: r,
      };
      for (final it in items) {
        final prev = existingById[it.krsId]?['status'] as String?;
        if (it.status == 'DISPENSASI' && prev != 'DISPENSASI') {
          throw const ValidationException(
            'Dispensasi hanya dapat diberikan admin.',
          );
        }
        if (prev == 'DISPENSASI' && it.status != 'DISPENSASI') {
          throw const ValidationException(
            'Dispensasi hanya dapat dicabut admin.',
          );
        }
      }
      for (final it in items) {
        final existing = existingById[it.krsId];
        if (existing == null) {
          await _client.from('rekap_presensi').insert({
            'id_presensi': presensiId,
            'id_krs': it.krsId,
            'status': it.status,
            'keterangan': it.keterangan,
          });
        } else {
          await _client
              .from('rekap_presensi')
              .update({
                'status': it.status,
                'keterangan': it.keterangan,
                'dicatat_pada': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('id', existing['id'] as String);
        }
      }
      final jumlah = <String, int>{};
      for (final it in items) {
        jumlah[it.status] = (jumlah[it.status] ?? 0) + 1;
      }
      final aksi = existingRows.isEmpty
          ? 'DOSEN_CATAT_PRESENSI'
          : 'DOSEN_UBAH_PRESENSI';
      await _audit(actor.id, aksi, 'presensi', presensiId, {
        'kelas': kodeKelas,
        'pertemuan_ke': _int(pres['pertemuan_ke']),
        'hadir': jumlah['HADIR'] ?? 0,
        'alpha': jumlah['ALPHA'] ?? 0,
      });
      final rekap = [
        for (final it in items)
          RekapPresensiItem(
            krsId: it.krsId,
            npm: aktif[it.krsId]!,
            namaLengkap: namaByNpm[aktif[it.krsId]!] ?? '-',
            status: it.status,
            keterangan: it.keterangan,
          ),
      ]..sort((a, b) => a.namaLengkap.compareTo(b.namaLengkap));
      return PertemuanPresensi(
        id: presensiId,
        kelasId: kelasId,
        pertemuanKe: _int(pres['pertemuan_ke']),
        tanggalPertemuan: _parseDate(pres['tanggal_pertemuan'])!,
        topik: pres['topik'] as String?,
        metode: (pres['metode'] as String?) ?? 'LURING',
        idDosenPengajar: pres['id_dosen_pengajar'] as String?,
        jamMulai: pres['jam_mulai'] == null
            ? null
            : _hhmm(pres['jam_mulai']),
        jamSelesai: pres['jam_selesai'] == null
            ? null
            : _hhmm(pres['jam_selesai']),
        rekap: rekap,
      );
    });
  }

  // -------------------------------------------------------------- F4 nilai

  @override
  Future<NilaiKelas> nilaiKelas(AppUser actor, String kelasId) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) throw const ForbiddenException();
      return _readNilaiKelas(nidn, kelasId);
    });
  }

  @override
  Future<bool> isPengampuUtama(AppUser actor, String kelasId) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return false;
      final rows = await _client
          .from('kelas_dosen')
          .select('id_kelas')
          .eq('id_kelas', kelasId)
          .eq('id_dosen', nidn)
          .eq('pengampu_utama', true)
          .limit(1);
      return rows.isNotEmpty;
    });
  }

  @override
  Future<NilaiKelas> simpanNilai(
    AppUser actor,
    String kelasId,
    List<NilaiRowUpdate> rows,
  ) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) throw const ForbiddenException();
      final own = await _client
          .from('kelas_dosen')
          .select('id_kelas')
          .eq('id_kelas', kelasId)
          .eq('id_dosen', nidn)
          .limit(1);
      if (own.isEmpty) {
        throw const ForbiddenException('Anda bukan pengampu kelas ini.');
      }
      final kelas = await _client
          .from('kelas')
          .select('kode')
          .eq('id', kelasId)
          .maybeSingle();
      final kodeKelas = (kelas?['kode'] as String?) ?? '-';
      final ids = rows.map((r) => r.krsId).toList();
      if (ids.isNotEmpty) {
        final valid = await _client
            .from('krs')
            .select('id')
            .eq('id_kelas', kelasId)
            .eq('status', 'AKTIF')
            .inFilter('id', ids);
        if (valid.length != ids.length) {
          throw const ValidationException(
            'Ada peserta yang bukan KRS AKTIF kelas ini.',
          );
        }
      }
      final existingRows = ids.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _client
                .from('nilai')
                .select('id,id_krs')
                .inFilter('id_krs', ids);
      final idByKrs = {
        for (final r in existingRows)
          r['id_krs'] as String: r['id'] as String,
      };
      for (final row in rows) {
        final payload = {
          'nilai_tugas': row.nilaiTugas,
          'nilai_uts': row.nilaiUts,
          'nilai_uas': row.nilaiUas,
          'nilai_akhir': row.nilaiAkhir,
          'huruf_nilai': row.hurufNilai,
          'bobot_nilai': row.bobotNilai,
        };
        final nilaiId = idByKrs[row.krsId];
        if (nilaiId == null) {
          await _client.from('nilai').insert({
            'id_krs': row.krsId,
            ...payload,
            'sudah_final': false,
          });
        } else {
          await _client.from('nilai').update(payload).eq('id', nilaiId);
        }
      }
      await _audit(actor.id, 'DOSEN_INPUT_NILAI', 'nilai', kelasId, {
        'kelas': kodeKelas,
        'peserta': rows.length,
      });
      return _readNilaiKelas(nidn, kelasId);
    });
  }

  @override
  Future<NilaiKelas> finalisasiNilai(AppUser actor, String kelasId) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) throw const ForbiddenException();
      final kd = await _client
          .from('kelas_dosen')
          .select('pengampu_utama')
          .eq('id_kelas', kelasId)
          .eq('id_dosen', nidn)
          .maybeSingle();
      if (kd == null) {
        throw const ForbiddenException('Anda bukan pengampu kelas ini.');
      }
      if (kd['pengampu_utama'] != true) {
        throw const ForbiddenException(
          'Hanya pengampu utama yang dapat memfinalisasi nilai.',
        );
      }
      final krsRows = await _client
          .from('krs')
          .select('id')
          .eq('id_kelas', kelasId)
          .eq('status', 'AKTIF');
      if (krsRows.isEmpty) {
        throw const ValidationException(
          'Tidak ada peserta KRS AKTIF untuk difinalisasi.',
        );
      }
      final krsIds = krsRows.map((r) => r['id'] as String).toList();
      final nilaiRows = await _client
          .from('nilai')
          .select('id_krs,nilai_tugas,nilai_uts,nilai_uas,sudah_final')
          .inFilter('id_krs', krsIds);
      final nilaiByKrs = {
        for (final r in nilaiRows) r['id_krs'] as String: r,
      };
      var belum = 0;
      var sudah = 0;
      for (final id in krsIds) {
        final n = nilaiByKrs[id];
        if (n == null ||
            n['nilai_tugas'] == null ||
            n['nilai_uts'] == null ||
            n['nilai_uas'] == null) {
          belum++;
        }
        if (n?['sudah_final'] == true) sudah++;
      }
      if (belum > 0) {
        throw ValidationException('Nilai belum lengkap untuk $belum peserta.');
      }
      if (sudah == krsIds.length) {
        throw const ConflictException('Nilai kelas sudah difinalisasi.');
      }
      await _client
          .from('nilai')
          .update({'sudah_final': true})
          .inFilter('id_krs', krsIds)
          .eq('sudah_final', false);
      final hasil = await _readNilaiKelas(nidn, kelasId);
      await _audit(actor.id, 'DOSEN_FINALISASI_NILAI', 'nilai', kelasId, {
        'kelas': hasil.kodeKelas,
        'peserta': hasil.peserta.length,
        'distribusi': hasil.distribusi,
      });
      return hasil;
    });
  }

  Future<NilaiKelas> _readNilaiKelas(String nidn, String kelasId) async {
    final k = await _client
        .from('kelas')
        .select('id,kode,id_periode_akademik,mata_kuliah(nama,sks)')
        .eq('id', kelasId)
        .maybeSingle();
    if (k == null) throw const NotFoundException('Kelas tidak ditemukan.');
    final mk = _embedded(k['mata_kuliah']);
    final kd = await _client
        .from('kelas_dosen')
        .select('pengampu_utama')
        .eq('id_kelas', kelasId)
        .eq('id_dosen', nidn)
        .maybeSingle();
    final krsRows = await _client
        .from('krs')
        .select('id,id_mahasiswa')
        .eq('id_kelas', kelasId)
        .eq('status', 'AKTIF');
    final krsIds = krsRows.map((r) => r['id'] as String).toList();
    final npms = krsRows.map((r) => r['id_mahasiswa'] as String).toSet().toList();
    final mhsRows = npms.isEmpty
        ? const <Map<String, dynamic>>[]
        : await _client
              .from('mahasiswa')
              .select('npm,nama_lengkap')
              .inFilter('npm', npms);
    final namaByNpm = {
      for (final r in mhsRows)
        r['npm'] as String: r['nama_lengkap'] as String,
    };
    final nilaiRows = krsIds.isEmpty
        ? const <Map<String, dynamic>>[]
        : await _client
              .from('nilai')
              .select(
                'id_krs,nilai_tugas,nilai_uts,nilai_uas,nilai_akhir,'
                'huruf_nilai,bobot_nilai,sudah_final',
              )
              .inFilter('id_krs', krsIds);
    final nilaiByKrs = {
      for (final r in nilaiRows) r['id_krs'] as String: r,
    };
    final peserta = krsRows.map((r) {
      final krsId = r['id'] as String;
      final npm = r['id_mahasiswa'] as String;
      final n = nilaiByKrs[krsId];
      return NilaiPeserta(
        krsId: krsId,
        npm: npm,
        namaLengkap: namaByNpm[npm] ?? '-',
        nilaiTugas: _double(n?['nilai_tugas']),
        nilaiUts: _double(n?['nilai_uts']),
        nilaiUas: _double(n?['nilai_uas']),
        nilaiAkhir: _double(n?['nilai_akhir']),
        hurufNilai: n?['huruf_nilai'] as String?,
        bobotNilai: _double(n?['bobot_nilai']),
        sudahFinal: n?['sudah_final'] == true,
      );
    }).toList()..sort((a, b) => a.namaLengkap.compareTo(b.namaLengkap));
    final status = peserta.isEmpty
        ? 'KOSONG'
        : peserta.every((p) => p.sudahFinal)
        ? 'FINAL'
        : 'DRAFT';
    return NilaiKelas(
      kelasId: kelasId,
      kodeKelas: k['kode'] as String,
      namaMk: (mk?['nama'] as String?) ?? '-',
      sks: _int(mk?['sks']),
      pengampuUtama: kd?['pengampu_utama'] == true,
      status: status,
      bobot: Map<String, double>.from(DosenThresholds.defaultWeights),
      peserta: peserta,
      periodeId: k['id_periode_akademik'] as String?,
    );
  }

  // --------------------------------------------------------------- F5 wali

  @override
  Future<bool> isWali(AppUser actor, String npm) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return false;
      final rows = await _client
          .from('mahasiswa')
          .select('npm')
          .eq('npm', npm)
          .eq('id_dosen_wali', nidn)
          .limit(1);
      return rows.isNotEmpty;
    });
  }

  @override
  Future<List<WaliKrsPlan>> waliKrsMenunggu(AppUser actor) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return const [];
      final periode = await _dosenPeriode(null);
      final asuhan = await _readWaliAsuhan(nidn, periode);
      if (asuhan.isEmpty) return const [];
      final asuhanByNpm = {for (final a in asuhan) a.npm: a};
      final rows = await _client
          .from('v_krs_detail')
          .select(
            'id,id_mahasiswa,nama_mahasiswa,id_kelas,kode_kelas,nama_mk,sks,'
            'id_periode_akademik,status',
          )
          .eq('id_periode_akademik', periode.id)
          .eq('status', 'MENUNGGU_APPROVAL')
          .inFilter('id_mahasiswa', asuhanByNpm.keys.toList());
      if (rows.isEmpty) return const [];
      final kelasIds = rows.map((r) => r['id_kelas'] as String).toSet().toList();
      final jadwalRows = await _client
          .from('jadwal_kelas')
          .select('id_kelas,hari,jam_mulai,jam_selesai')
          .inFilter('id_kelas', kelasIds)
          .order('hari')
          .order('jam_mulai');
      final jadwalByKelas = <String, List<WaliJadwalSlot>>{};
      for (final r in jadwalRows) {
        jadwalByKelas
            .putIfAbsent(r['id_kelas'] as String, () => [])
            .add(
              WaliJadwalSlot(
                hari: _int(r['hari']),
                jamMulai: _hhmm(r['jam_mulai']),
                jamSelesai: _hhmm(r['jam_selesai']),
              ),
            );
      }
      final plans = <String, _SupPlanBuilder>{};
      for (final r in rows) {
        final npm = r['id_mahasiswa'] as String;
        final builder = plans.putIfAbsent(npm, () {
          final a = asuhanByNpm[npm];
          return _SupPlanBuilder(
            npm: npm,
            namaLengkap:
                (r['nama_mahasiswa'] as String?) ??
                a?.nama ??
                '-',
            prodi: a?.prodi ?? '-',
            periodeId: periode.id,
            periodeNama: periode.nama,
            semester: a?.semester ?? 1,
            ipsLalu: a?.ipsTerakhir,
          );
        });
        final kelasId = r['id_kelas'] as String;
        builder.rows.add(
          WaliKrsRow(
            krsId: r['id'] as String,
            kelasId: kelasId,
            kodeKelas: (r['kode_kelas'] as String?) ?? '-',
            namaMk: (r['nama_mk'] as String?) ?? '-',
            sks: _int(r['sks']),
            status: r['status'] as String,
            jadwal: jadwalByKelas[kelasId] ?? const [],
          ),
        );
      }
      return plans.values.map((b) => b.build()).toList();
    });
  }

  @override
  Future<void> putusKrs(
    AppUser actor,
    String npm, {
    required String periodeId,
    required bool setujui,
    String? catatan,
  }) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) throw const ForbiddenException();
      final mhs = await _client
          .from('mahasiswa')
          .select('npm')
          .eq('npm', npm)
          .eq('id_dosen_wali', nidn)
          .maybeSingle();
      if (mhs == null) {
        throw const ForbiddenException('Anda bukan dosen wali mahasiswa ini.');
      }
      final target = await _client
          .from('v_krs_detail')
          .select('id,sks')
          .eq('id_mahasiswa', npm)
          .eq('id_periode_akademik', periodeId)
          .eq('status', 'MENUNGGU_APPROVAL');
      if (target.isEmpty) {
        throw const NotFoundException(
          'Tidak ada KRS menunggu persetujuan untuk mahasiswa ini.',
        );
      }
      final totalSks = target.fold<int>(0, (s, r) => s + _int(r['sks']));
      final periodeRow = await _client
          .from('periode_akademik')
          .select('nama')
          .eq('id', periodeId)
          .maybeSingle();
      final periodeNama = periodeRow?['nama'] as String?;
      final status = setujui ? 'AKTIF' : 'BATAL';
      final aksi = setujui ? 'DOSEN_SETUJUI_KRS' : 'DOSEN_TOLAK_KRS';
      final now = DateTime.now().toUtc().toIso8601String();
      for (final r in target) {
        final krsId = r['id'] as String;
        await _client
            .from('krs')
            .update({
              'status': status,
              'disetujui_oleh_pa': setujui,
              'catatan_pa': catatan,
              'disetujui_pada': now,
              'disetujui_oleh': actor.id,
              'diperbarui_pada': now,
            })
            .eq('id', krsId);
        await _audit(actor.id, aksi, 'krs', krsId, {
          'npm': npm,
          'total_sks': totalSks,
          'periode': periodeNama,
          'catatan': ?catatan,
        });
      }
    });
  }

  @override
  Future<List<WaliAsuhan>> waliAsuhan(AppUser actor) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return const [];
      final periode = await _dosenPeriode(null);
      return _readWaliAsuhan(nidn, periode);
    });
  }

  Future<List<WaliAsuhan>> _readWaliAsuhan(
    String nidn,
    PeriodeAkademik periode,
  ) async {
    final rows = await _client
        .from('mahasiswa')
        .select('npm,nama_lengkap,id_program_studi,tahun_masuk,status')
        .eq('id_dosen_wali', nidn)
        .order('nama_lengkap');
    if (rows.isEmpty) return const [];
    final npms = rows.map((r) => r['npm'] as String).toList();
    final prodiIds = rows
        .map((r) => r['id_program_studi'] as String)
        .toSet()
        .toList();
    final prodiRows = await _client
        .from('program_studi')
        .select('id,nama')
        .inFilter('id', prodiIds);
    final prodiByid = {
      for (final r in prodiRows) r['id'] as String: r['nama'] as String,
    };
    final ips = await _ipsSummariesSup(npms);
    final bimbinganRows = await _client
        .from('bimbingan_akademik')
        .select('id_mahasiswa,tanggal_konsultasi')
        .eq('id_dosen', nidn)
        .inFilter('id_mahasiswa', npms)
        .order('tanggal_konsultasi', ascending: false);
    final bimbinganTerakhir = <String, DateTime>{};
    for (final r in bimbinganRows) {
      final npm = r['id_mahasiswa'] as String;
      if (bimbinganTerakhir.containsKey(npm)) continue;
      final t = _parseDate(r['tanggal_konsultasi']);
      if (t != null) bimbinganTerakhir[npm] = t;
    }
    return rows.map((r) {
      final npm = r['npm'] as String;
      final summary = ips[npm];
      return WaliAsuhan(
        npm: npm,
        nama: r['nama_lengkap'] as String,
        prodi: prodiByid[r['id_program_studi']] ?? '-',
        semester: _semesterForSup(_int(r['tahun_masuk']), periode),
        totalSks: summary?.totalSks ?? 0,
        ipsHistory: summary?.ipsHistory ?? const [],
        hasProposal: false,
        status: (r['status'] as String?) ?? 'AKTIF',
        bimbinganTerakhir: bimbinganTerakhir[npm],
      );
    }).toList();
  }

  Future<Map<String, _SupIpsSummary>> _ipsSummariesSup(
    List<String> npms,
  ) async {
    if (npms.isEmpty) return const {};
    final periodeRows = await _client
        .from('periode_akademik')
        .select('id,tanggal_mulai')
        .order('tanggal_mulai');
    final periodeOrder = <String, int>{
      for (var i = 0; i < periodeRows.length; i++)
        periodeRows[i]['id'] as String: i,
    };
    final rows = await _client
        .from('v_khs')
        .select('npm,id_periode_akademik,kode_mk,sks,bobot_nilai,sudah_final')
        .inFilter('npm', npms);
    final periodAgg = <String, Map<String, _SupIpsAgg>>{};
    final bestMk = <String, Map<String, ({int sks, double bobot})>>{};
    for (final r in rows) {
      if (r['sudah_final'] != true) continue;
      final bobot = _double(r['bobot_nilai']);
      if (bobot == null) continue;
      final sks = _int(r['sks']);
      if (sks <= 0) continue;
      final npm = r['npm'] as String;
      final periodeKey =
          (r['id_periode_akademik'] as String?) ?? 'unknown';
      final agg = periodAgg
          .putIfAbsent(npm, () => {})
          .putIfAbsent(periodeKey, () => _SupIpsAgg());
      agg.weighted += sks * bobot;
      agg.sks += sks;
      final mk = (r['kode_mk'] as String?) ?? periodeKey;
      final best = bestMk.putIfAbsent(npm, () => {});
      final prev = best[mk];
      if (prev == null || bobot > prev.bobot) {
        best[mk] = (sks: sks, bobot: bobot);
      }
    }
    final out = <String, _SupIpsSummary>{};
    for (final npm in npms) {
      final aggs = periodAgg[npm];
      final keys = aggs == null
          ? const <String>[]
          : aggs.keys.toList()
        ..sort(
          (a, b) => (periodeOrder[a] ?? 9999).compareTo(
            periodeOrder[b] ?? 9999,
          ),
        );
      final history = <double>[];
      for (final key in keys) {
        final agg = aggs![key]!;
        if (agg.sks <= 0) continue;
        history.add(double.parse((agg.weighted / agg.sks).toStringAsFixed(2)));
      }
      final totalSks = bestMk[npm]?.values
              .where((v) => v.bobot >= DosenThresholds.bobotLulusMin)
              .fold<int>(0, (s, v) => s + v.sks) ??
          0;
      out[npm] = _SupIpsSummary(ipsHistory: history, totalSks: totalSks);
    }
    return out;
  }

  static int _semesterForSup(int tahunMasuk, PeriodeAkademik periode) {
    final startYear =
        int.tryParse(periode.tahunAkademik.split('/').first) ??
        DateTime.now().year;
    final offset = periode.semester.toUpperCase() == 'GENAP' ? 2 : 1;
    final s = (startYear - tahunMasuk) * 2 + offset;
    return s < 1 ? 1 : s;
  }

  @override
  Future<List<BimbinganEntry>> bimbingan(AppUser actor, {String? npm}) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return const [];
      var query = _client
          .from('bimbingan_akademik')
          .select(
            'id,id_mahasiswa,id_dosen,id_periode_akademik,tanggal_konsultasi,'
            'topik_bimbingan,catatan_dosen,solusi_rekomendasi,'
            'status_verifikasi_krs,dibuat_pada',
          )
          .eq('id_dosen', nidn);
      if (npm != null) query = query.eq('id_mahasiswa', npm);
      final rows = await query
          .order('tanggal_konsultasi', ascending: false)
          .order('dibuat_pada', ascending: false);
      if (rows.isEmpty) return const [];
      final npms = rows.map((r) => r['id_mahasiswa'] as String).toSet().toList();
      final mhsRows = await _client
          .from('mahasiswa')
          .select('npm,nama_lengkap')
          .inFilter('npm', npms);
      final namaByNpm = {
        for (final r in mhsRows)
          r['npm'] as String: r['nama_lengkap'] as String,
      };
      return rows
          .map(
            (r) => BimbinganEntry(
              id: r['id'] as String,
              npm: r['id_mahasiswa'] as String,
              namaMahasiswa: namaByNpm[r['id_mahasiswa']] ?? '-',
              idDosen: r['id_dosen'] as String,
              idPeriodeAkademik: r['id_periode_akademik'] as String,
              tanggalKonsultasi: _parseDate(r['tanggal_konsultasi'])!,
              topikBimbingan: r['topik_bimbingan'] as String,
              catatanDosen: r['catatan_dosen'] as String,
              solusiRekomendasi: r['solusi_rekomendasi'] as String?,
              statusVerifikasiKrs: r['status_verifikasi_krs'] == true,
              dibuatPada: _parseDate(r['dibuat_pada']),
            ),
          )
          .toList();
    });
  }

  @override
  Future<BimbinganEntry> catatBimbingan(
    AppUser actor,
    CatatBimbinganInput input,
  ) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) throw const ForbiddenException();
      final mhs = await _client
          .from('mahasiswa')
          .select('npm,nama_lengkap')
          .eq('npm', input.npm)
          .eq('id_dosen_wali', nidn)
          .maybeSingle();
      if (mhs == null) {
        throw const ForbiddenException('Anda bukan dosen wali mahasiswa ini.');
      }
      final periode = await _dosenPeriode(null);
      final tanggal = input.tanggalKonsultasi ?? DateTime.now();
      final row = await _client
          .from('bimbingan_akademik')
          .insert({
            'id_mahasiswa': input.npm,
            'id_dosen': nidn,
            'id_periode_akademik': periode.id,
            'tanggal_konsultasi': _dateOnly(tanggal),
            'topik_bimbingan': input.topikBimbingan,
            'catatan_dosen': input.catatanDosen,
            'solusi_rekomendasi': input.solusiRekomendasi,
          })
          .select()
          .single();
      final id = row['id'] as String;
      final topikSingkat = input.topikBimbingan.length > 120
          ? input.topikBimbingan.substring(0, 120)
          : input.topikBimbingan;
      await _audit(actor.id, 'DOSEN_BUAT_BIMBINGAN', 'bimbingan_akademik', id, {
        'npm': input.npm,
        'topik': topikSingkat,
        'id_bimbingan': id,
      });
      return BimbinganEntry(
        id: id,
        npm: input.npm,
        namaMahasiswa: mhs['nama_lengkap'] as String? ?? '-',
        idDosen: nidn,
        idPeriodeAkademik: periode.id,
        tanggalKonsultasi: _parseDate(row['tanggal_konsultasi'])!,
        topikBimbingan: input.topikBimbingan,
        catatanDosen: input.catatanDosen,
        solusiRekomendasi: input.solusiRekomendasi,
        statusVerifikasiKrs: row['status_verifikasi_krs'] == true,
        dibuatPada: _parseDate(row['dibuat_pada']),
      );
    });
  }

  // ----------------------------------------------------------- F6 pantauan

  @override
  Future<PantauanRaw> pantauanRaw(AppUser actor, {String? periodeId}) {
    return run(() async {
      final nidn = await _nidn(actor);
      if (nidn == null) return const PantauanRaw();
      final periode = await _dosenPeriode(periodeId);
      final kdRows = await _client
          .from('kelas_dosen')
          .select('id_kelas')
          .eq('id_dosen', nidn);
      final kdIds = kdRows.map((r) => r['id_kelas'] as String).toSet().toList();
      final kelasRows = kdIds.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _client
                .from('kelas')
                .select('id,kode,mata_kuliah(nama)')
                .inFilter('id', kdIds)
                .eq('id_periode_akademik', periode.id);
      final kelasById = {for (final r in kelasRows) r['id'] as String: r};
      final kelasIds = kelasById.keys.toList();
      final kehadiran = <PantauanKehadiranRow>[];
      final nilai = <PantauanNilaiRow>[];
      if (kelasIds.isNotEmpty) {
        final hadirRows = await _client
            .from('v_rekap_presensi_mhs')
            .select(
              'npm,id_kelas,hadir,izin,sakit,alpha,dispensasi,total_pertemuan',
            )
            .inFilter('id_kelas', kelasIds);
        final krsRows = await _client
            .from('krs')
            .select('id,id_kelas,id_mahasiswa')
            .inFilter('id_kelas', kelasIds)
            .eq('status', 'AKTIF');
        final krsIds = krsRows.map((r) => r['id'] as String).toList();
        final nilaiRows = krsIds.isEmpty
            ? const <Map<String, dynamic>>[]
            : await _client
                  .from('nilai')
                  .select('id_krs,huruf_nilai,sudah_final')
                  .inFilter('id_krs', krsIds);
        final nilaiByKrs = {
          for (final r in nilaiRows) r['id_krs'] as String: r,
        };
        final npms = <String>{
          ...hadirRows.map((r) => r['npm'] as String),
          ...krsRows.map((r) => r['id_mahasiswa'] as String),
        }.toList();
        final mhsRows = npms.isEmpty
            ? const <Map<String, dynamic>>[]
            : await _client
                  .from('mahasiswa')
                  .select('npm,nama_lengkap')
                  .inFilter('npm', npms);
        final namaByNpm = {
          for (final r in mhsRows)
            r['npm'] as String: r['nama_lengkap'] as String,
        };
        for (final r in hadirRows) {
          final kelasId = r['id_kelas'] as String;
          final kelas = kelasById[kelasId];
          if (kelas == null) continue;
          final npm = r['npm'] as String;
          kehadiran.add(
            PantauanKehadiranRow(
              kelasId: kelasId,
              kodeKelas: kelas['kode'] as String,
              npm: npm,
              nama: namaByNpm[npm] ?? '-',
              hadir: _int(r['hadir']),
              izin: _int(r['izin']),
              sakit: _int(r['sakit']),
              alpha: _int(r['alpha']),
              dispensasi: _int(r['dispensasi']),
              total: _int(r['total_pertemuan']),
            ),
          );
        }
        for (final r in krsRows) {
          final kelasId = r['id_kelas'] as String;
          final kelas = kelasById[kelasId];
          if (kelas == null) continue;
          final mk = _embedded(kelas['mata_kuliah']);
          final n = nilaiByKrs[r['id']];
          final npm = r['id_mahasiswa'] as String;
          nilai.add(
            PantauanNilaiRow(
              kelasId: kelasId,
              kodeKelas: kelas['kode'] as String,
              namaMk: (mk?['nama'] as String?) ?? '-',
              npm: npm,
              nama: namaByNpm[npm] ?? '-',
              huruf: n?['huruf_nilai'] as String?,
              sudahFinal: n?['sudah_final'] == true,
            ),
          );
        }
      }
      final asuhan = await _readWaliAsuhan(nidn, periode);
      return PantauanRaw(
        kehadiran: kehadiran,
        nilai: nilai,
        asuhan: asuhan,
      );
    });
  }

  // ================================================================== helpers

  Future<T> run<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on PostgrestException catch (e, st) {
      throw _mapError(e, st);
    } on AuthException catch (e, st) {
      throw _mapError(e, st);
    }
  }

  Exception _mapError(Object error, Object? stackTrace) {
    if (error is PostgrestException) {
      switch (error.code) {
        case '23505':
          return const ConflictException('Data sudah ada.');
        case '42501':
          return const ForbiddenException();
        case 'P0001':
          return ForbiddenException(
            error.message.isEmpty ? 'Operasi ditolak.' : error.message,
          );
        case '23503':
        case '23514':
        case '22001':
          return ValidationException(error.message);
      }
      return error;
    }
    if (error is AuthException) {
      final m = error.message;
      if (m.toLowerCase().contains('already registered') ||
          m.toLowerCase().contains('already exists')) {
        return const ConflictException('Data sudah ada.');
      }
      return UnauthorizedException(m);
    }
    return error is Exception ? error : Exception(error.toString());
  }

  /// Email login hanya untuk ADMIN. Angka dicocokkan ke NPM mahasiswa atau
  /// NIDN dosen di database Supabase, lalu role-nya diverifikasi.
  Future<String?> _resolveLoginEmail(String identifier) async {
    if (isEmailIdentifier(identifier)) {
      final u = await _client
          .from('user')
          .select('id,email')
          .ilike('email', identifier)
          .maybeSingle();
      if (u == null) return null;
      return await _emailIfRole(u['id'] as String, const {
        'ADMIN',
        'DOSEN',
        'MAHASISWA',
      });
    }

    if (!isNumericIdentifier(identifier)) return null;

    final m = await _client
        .from('mahasiswa')
        .select('id_user')
        .eq('npm', identifier)
        .maybeSingle();
    if (m != null) {
      return _emailIfRole(m['id_user'] as String, const {'MAHASISWA'});
    }

    final d = await _client
        .from('dosen')
        .select('id_user')
        .eq('nidn', identifier)
        .maybeSingle();
    if (d != null) {
      return _emailIfRole(d['id_user'] as String, const {'DOSEN'});
    }
    return null;
  }

  Future<String?> _emailIfRole(String userId, Set<String> allowed) async {
    final roles = await _roleNamesForUser(userId)
        .catchError((_) => const <String>[]);
    if (!roles.any(allowed.contains)) return null;
    final usr = await _client
        .from('user')
        .select('email')
        .eq('id', userId)
        .maybeSingle();
    return usr?['email'] as String?;
  }

  Future<AppUser> _fetchProfile(String userId) async {
    final row = await _client
        .from('user')
        .select('id,email,nama_lengkap,telepon,url_avatar,aktif')
        .eq('id', userId)
        .maybeSingle();
    if (row == null) throw const NotFoundException('Profil tidak ditemukan.');
    final roles = await _roleNamesForUser(userId);
    return AppUser(
      id: row['id'] as String,
      email: row['email'] as String,
      namaLengkap: row['nama_lengkap'] as String,
      telepon: row['telepon'] as String?,
      urlAvatar: row['url_avatar'] as String?,
      aktif: row['aktif'] as bool,
      roles: roles,
    );
  }

  Future<List<String>> _roleNamesForUser(String userId) async {
    final roleRows = await _client
        .from('user_role')
        .select('id_role')
        .eq('id_user', userId);
    if (roleRows.isEmpty) return const [];
    final ids = roleRows
        .map((r) => r['id_role'])
        .whereType<String>()
        .toList(growable: false);
    final names = await _client.from('role').select('nama').inFilter('id', ids);
    return names.map((r) => r['nama'] as String).toList();
  }

  Future<Set<String>> _userIdsByRole(String nama) async {
    final roleRow = await _client
        .from('role')
        .select('id')
        .eq('nama', nama)
        .maybeSingle();
    final roleId = roleRow?['id'] as String?;
    if (roleId == null) return {};
    final rows = await _client
        .from('user_role')
        .select('id_user')
        .eq('id_role', roleId);
    return rows.map((r) => r['id_user'] as String).toSet();
  }

  Future<Map<String, List<String>>> _roleNamesForUsers(
    List<String> userIds,
  ) async {
    if (userIds.isEmpty) return {};
    final urRows = await _client
        .from('user_role')
        .select('id_user,id_role')
        .inFilter('id_user', userIds);
    if (urRows.isEmpty) return {};
    final roleIds = urRows
        .map((r) => r['id_role'])
        .whereType<String>()
        .toSet()
        .toList(growable: false);
    final roleRows = await _client
        .from('role')
        .select('id,nama')
        .inFilter('id', roleIds);
    final roleNameById = <String, String>{};
    for (final r in roleRows) {
      roleNameById[r['id'] as String] = r['nama'] as String;
    }
    final map = <String, List<String>>{};
    for (final r in urRows) {
      final uid = r['id_user'] as String;
      final rid = r['id_role'] as String;
      final name = roleNameById[rid];
      if (name == null) continue;
      map.putIfAbsent(uid, () => <String>[]).add(name);
    }
    return map;
  }

  Future<void> _replaceRoles(String userId, List<String> roles) async {
    await _client.from('user_role').delete().eq('id_user', userId);
    if (roles.isEmpty) return;
    final roleRows = await _client
        .from('role')
        .select('id')
        .inFilter('nama', roles);
    final rows = roleRows
        .map(
          (r) => {
            'id': _newId(),
            'id_user': userId,
            'id_role': r['id'] as String,
          },
        )
        .toList(growable: false);
    await _client.from('user_role').insert(rows);
  }

  Future<void> _audit(
    String actorId,
    String aksi,
    String entitas,
    String idEntitas,
    Map<String, Object?> metadata,
  ) async {
    await _client.from('log_aktivitas').insert({
      'id_user': actorId,
      'aksi': aksi,
      'entitas': entitas,
      'id_entitas': idEntitas,
      'metadata': metadata,
    });
  }

  Future<String> _generateNpm(CreateMahasiswaInput input) async {
    final prodi = await _client
        .from('program_studi')
        .select('kode')
        .eq('id', input.idProgramStudi)
        .maybeSingle();
    if (prodi == null) {
      throw const ValidationException('Program studi tidak ditemukan.');
    }
    final kode = prodi['kode'] as String;
    final pp = RegExp(r'^[0-9]{2}$').hasMatch(kode)
        ? kode
        : switch (kode) {
            'TI' => '10',
            'SI' => '20',
            _ => '99',
          };
    final yy = (input.tahunMasuk % 100).toString().padLeft(2, '0');
    final prefix =
        '$yy'
        '001'
        '$pp';
    final result = await _client.rpc('fn_next_npm', params: {'prefix': prefix});
    return result as String;
  }

  Future<Mahasiswa?> _findMahasiswa(String npm) async {
    final rows = await _client
        .from('mahasiswa')
        .select(
          'npm,id_user,nama_lengkap,id_program_studi,tahun_masuk,jenis_kelamin,tanggal_lahir,status,id_dosen_wali,nik,nama_ibu_kandung',
        )
        .eq('npm', npm);
    if (rows.isEmpty) return null;
    return _toMahasiswa(rows.first);
  }

  Future<Dosen?> _findDosen(String nidn) async {
    final rows = await _client
        .from('dosen')
        .select(
          'nidn,id_user,nama_lengkap,id_program_studi,status,gelar_akademik,jenis_kelamin,tanggal_lahir',
        )
        .eq('nidn', nidn);
    if (rows.isEmpty) return null;
    return _toDosen(rows.first);
  }

  Mahasiswa _toMahasiswa(Map<String, dynamic> r) => Mahasiswa(
    npm: r['npm'] as String,
    idUser: r['id_user'] as String,
    namaLengkap: r['nama_lengkap'] as String,
    idProgramStudi: r['id_program_studi'] as String,
    tahunMasuk: _int(r['tahun_masuk']),
    jenisKelamin: r['jenis_kelamin'] as String,
    status: r['status'] as String,
    tanggalLahir: _parseDate(r['tanggal_lahir']),
    idDosenWali: r['id_dosen_wali'] as String?,
    nik: r['nik'] as String?,
    namaIbuKandung: r['nama_ibu_kandung'] as String?,
  );

  Dosen _toDosen(Map<String, dynamic> r) => Dosen(
    nidn: r['nidn'] as String,
    idUser: r['id_user'] as String,
    namaLengkap: r['nama_lengkap'] as String,
    idProgramStudi: r['id_program_studi'] as String,
    status: r['status'] as String,
    gelarAkademik: r['gelar_akademik'] as String?,
    jenisKelamin: r['jenis_kelamin'] as String?,
    tanggalLahir: _parseDate(r['tanggal_lahir']),
  );

  DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString());
  }

  String _hhmm(dynamic v) {
    final text = v?.toString() ?? '';
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(text);
    return match == null
        ? text
        : '${match.group(1)!.padLeft(2, '0')}:${match.group(2)}';
  }

  /// PostgREST mengembalikan relasi many-to-one sebagai objek, tetapi
  /// sebagian versi/konfigurasi dapat membungkusnya dalam list.
  Map<String, dynamic>? _embedded(dynamic value) {
    if (value is Map) return value.cast<String, dynamic>();
    if (value is List && value.isNotEmpty && value.first is Map) {
      return (value.first as Map).cast<String, dynamic>();
    }
    return null;
  }

  static int _int(Object? v) => (v as num?)?.toInt() ?? 0;

  static double? _double(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  static String _dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  String _newId() => const Uuid().v4();

  final RegExp _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  Future<void> close() => _client.dispose();
}
class _SupPlanBuilder {
  _SupPlanBuilder({
    required this.npm,
    required this.namaLengkap,
    required this.prodi,
    required this.periodeId,
    required this.periodeNama,
    required this.semester,
    required this.ipsLalu,
  });

  final String npm;
  final String namaLengkap;
  final String prodi;
  final String periodeId;
  final String? periodeNama;
  final int semester;
  final double? ipsLalu;
  final List<WaliKrsRow> rows = [];

  WaliKrsPlan build() => WaliKrsPlan(
    npm: npm,
    namaLengkap: namaLengkap,
    prodi: prodi,
    periodeId: periodeId,
    periodeNama: periodeNama,
    semester: semester,
    ipsLalu: ipsLalu,
    rows: rows,
  );
}

class _SupIpsAgg {
  double weighted = 0;
  int sks = 0;
}

class _SupIpsSummary {
  const _SupIpsSummary({required this.ipsHistory, required this.totalSks});
  final List<double> ipsHistory;
  final int totalSks;
  double? get ipsTerakhir => ipsHistory.isEmpty ? null : ipsHistory.last;
}