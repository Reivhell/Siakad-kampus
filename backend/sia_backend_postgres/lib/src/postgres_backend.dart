import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:sia_backend_core/sia_backend_core.dart';

class PostgresBackend
    implements
        AuthRepository,
        UserRepository,
        MasterRepository,
        CivitasRepository,
        DashboardRepository,
        DosenRepository,
        AuditRepository,
        LetterRepository {
  PostgresBackend(String url, {int maxConnections = 10}) {
    final uri = Uri.parse(url);
    // Password di URL biasanya percent-encoded (mis. %40 untuk @).
    final userInfo = uri.userInfo.split(':').map(Uri.decodeComponent).toList();
    final isLocal = uri.host == '127.0.0.1' || uri.host == 'localhost';
    final ssl = switch (uri.queryParameters['sslmode']) {
      'disable' => SslMode.disable,
      'require' => SslMode.require,
      _ => isLocal ? SslMode.disable : SslMode.require,
    };
    _pool = Pool.withEndpoints(
      [
        Endpoint(
          host: uri.host,
          port: uri.hasPort ? uri.port : 5432,
          database: uri.pathSegments.first,
          username: userInfo.first,
          password: userInfo.length > 1 && userInfo[1].isNotEmpty
              ? userInfo[1]
              : null,
        ),
      ],
      settings: PoolSettings(maxConnectionCount: maxConnections, sslMode: ssl),
    );
  }

  late final Pool<void> _pool;

  Future<void> close() => _pool.close();

  // ---------------------------------------------------------------- auth

  @override
  Future<AppUser?> authenticate(String identifier, String password) async {
    final result = await _pool.execute(
      Sql.named('''
        SELECT u.id, u.email, u.nama_lengkap, u.telepon, u.url_avatar, u.aktif,
               COALESCE(array_agg(r.nama ORDER BY r.nama)
                   FILTER (WHERE r.nama IS NOT NULL), '{}') AS roles
        FROM auth.users au
        JOIN public."user" u ON u.id = au.id
        LEFT JOIN public.user_role ur ON ur.id_user = u.id
        LEFT JOIN public.role r ON r.id = ur.id_role
        WHERE au.encrypted_password = crypt(@password, au.encrypted_password)
        GROUP BY u.id, u.email, u.nama_lengkap, u.telepon, u.url_avatar, u.aktif
        HAVING
          -- Email boleh dipakai semua akun yang punya peran dikenal.
          (lower(u.email) = @identifier
              AND COALESCE(bool_or(r.nama IN ('ADMIN', 'DOSEN', 'MAHASISWA')), false))
          -- Angka dicocokkan ke NPM mahasiswa atau NIDN dosen, bukan ditebak.
          OR (EXISTS (SELECT 1 FROM public.mahasiswa m
                      WHERE m.id_user = u.id AND m.npm = @identifier)
              AND COALESCE(bool_or(r.nama = 'MAHASISWA'), false))
          OR (EXISTS (SELECT 1 FROM public.dosen d
                      WHERE d.id_user = u.id AND d.nidn = @identifier)
              AND COALESCE(bool_or(r.nama = 'DOSEN'), false))
      '''),
      parameters: {'identifier': identifier, 'password': password},
    );
    if (result.isEmpty) return null;
    return _toUser(result.first);
  }

  @override
  Future<AppUser?> findById(String id) async {
    final result = await _pool.execute(
      Sql.named(
        '$_userSelect WHERE u.id = @id GROUP BY u.id, u.email, u.nama_lengkap, u.telepon, u.url_avatar, u.aktif',
      ),
      parameters: {'id': id},
    );
    return result.isEmpty ? null : _toUser(result.first);
  }

  @override
  Future<void> recordLogin(
    String userId, {
    String? ip,
    String? userAgent,
  }) async {
    await _pool.execute(
      Sql.named('''
        INSERT INTO public.log_aktivitas (id_user, aksi, entitas, alamat_ip, user_agent, metadata)
        VALUES (@id, 'LOGIN', 'user', @ip, @agent, '{"source":"api"}'::jsonb)
      '''),
      parameters: {'id': userId, 'ip': ip, 'agent': userAgent},
    );
  }

  // ---------------------------------------------------------------- users

  @override
  Future<Page<AppUser>> list(
    AppUser actor,
    PageRequest request, {
    String? role,
  }) {
    return _asUser(actor, (tx) async {
      final params = {
        'q': request.query,
        'role': role,
        'limit': request.limit,
        'offset': request.offset,
      };
      final count = await tx.execute(
        Sql.named('''
          SELECT count(*) FROM public."user" u
          WHERE (@q::text IS NULL OR u.email ILIKE '%' || @q || '%' OR u.nama_lengkap ILIKE '%' || @q || '%')
            AND (@role::text IS NULL OR EXISTS (
              SELECT 1 FROM public.user_role ur JOIN public.role r ON r.id = ur.id_role
              WHERE ur.id_user = u.id AND r.nama = @role
            ))
        '''),
        parameters: {'q': request.query, 'role': role},
      );
      final rows = await tx.execute(
        Sql.named('''
          $_userSelect
          WHERE (@q::text IS NULL OR u.email ILIKE '%' || @q || '%' OR u.nama_lengkap ILIKE '%' || @q || '%')
            AND (@role::text IS NULL OR EXISTS (
              SELECT 1 FROM public.user_role ur JOIN public.role r ON r.id = ur.id_role
              WHERE ur.id_user = u.id AND r.nama = @role
            ))
          GROUP BY u.id, u.email, u.nama_lengkap, u.telepon, u.url_avatar, u.aktif
          ORDER BY u.nama_lengkap
          LIMIT @limit OFFSET @offset
        '''),
        parameters: params,
      );
      return Page(
        items: rows.map(_toUser).toList(),
        total: _int(count.first[0]),
        page: request.page,
        limit: request.limit,
      );
    });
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
    try {
      final user = await _pool.runTx((tx) async {
        final auth = await tx.execute(
          Sql.named('''
            INSERT INTO auth.users (email, encrypted_password, email_confirmed_at, raw_user_meta_data)
            VALUES (@email, crypt(@password, gen_salt('bf')), now(),
                    jsonb_build_object('nama_lengkap', @nama::text))
            RETURNING id
          '''),
          parameters: {
            'email': email,
            'password': password!,
            'nama': namaLengkap,
          },
        );
        final id = auth.first[0]! as String;
        await tx.execute(
          Sql.named('''
            INSERT INTO public."user" (id, email, nama_lengkap, telepon, aktif)
            VALUES (@id, @email, @nama, @telepon, true)
          '''),
          parameters: {
            'id': id,
            'email': email,
            'nama': namaLengkap,
            'telepon': telepon,
          },
        );
        await _replaceRoles(tx, id, roles);
        await _audit(tx, actor.id, 'USER_CREATE', 'user', id, {'email': email});
        return id;
      });
      return (await findById(user))!;
    } on ServerException catch (e) {
      throw _mapError(e);
    }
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
    try {
      await _asUser(actor, (tx) async {
        await tx.execute(
          Sql.named('''
            UPDATE public."user"
            SET nama_lengkap = COALESCE(@nama, nama_lengkap),
                telepon = COALESCE(@telepon, telepon),
                url_avatar = COALESCE(@avatar, url_avatar),
                aktif = COALESCE(@aktif, aktif)
            WHERE id = @id
          '''),
          parameters: {
            'id': id,
            'nama': namaLengkap,
            'telepon': telepon,
            'avatar': urlAvatar,
            'aktif': aktif,
          },
        );
        if (roles != null) await _replaceRoles(tx, id, roles);
        await _audit(tx, actor.id, 'USER_UPDATE', 'user', id, {
          'roles': ?roles,
          'aktif': ?aktif,
        });
      });
      final user = await findById(id);
      if (user == null) {
        throw const NotFoundException('Pengguna tidak ditemukan.');
      }
      return user;
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<List<String>> roles(AppUser actor) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute(
        'SELECT nama FROM public.role ORDER BY nama',
      );
      return rows.map((r) => r[0]! as String).toList();
    });
  }

  @override
  Future<void> resetPassword(AppUser actor, String id, String password) async {
    try {
      await _asUser(actor, (tx) async {
        await tx.execute(
          Sql.named('''
            UPDATE auth.users
            SET encrypted_password = crypt(@password, gen_salt('bf')),
                updated_at = now()
            WHERE id = @id
          '''),
          parameters: {'id': id, 'password': password},
        );
        await _audit(tx, actor.id, 'USER_RESET_PASSWORD', 'user', id, const {});
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  // -------------------------------------------------------------- master

  @override
  Future<List<ProgramStudi>> programStudi(AppUser actor) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute(
        'SELECT id, nama, kode, jenjang FROM public.program_studi ORDER BY nama',
      );
      return rows
          .map(
            (r) => ProgramStudi(
              id: r[0]! as String,
              nama: r[1]! as String,
              kode: r[2]! as String,
              jenjang: r[3]! as String,
            ),
          )
          .toList();
    });
  }

  @override
  Future<List<PeriodeAkademik>> periode(AppUser actor) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute('''
        SELECT id, nama, tahun_akademik, semester, tanggal_mulai, tanggal_selesai, aktif
        FROM public.periode_akademik ORDER BY aktif DESC, tanggal_mulai DESC
      ''');
      return rows
          .map(
            (r) => PeriodeAkademik(
              id: r[0]! as String,
              nama: r[1]! as String,
              tahunAkademik: r[2]! as String,
              semester: r[3]! as String,
              tanggalMulai: r[4]! as DateTime,
              tanggalSelesai: r[5]! as DateTime,
              aktif: r[6]! as bool,
            ),
          )
          .toList();
    });
  }

  @override
  Future<List<Ruangan>> ruangan(AppUser actor) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute(
        'SELECT id, kode, nama, kapasitas, gedung FROM public.ruangan ORDER BY kode',
      );
      return rows
          .map(
            (r) => Ruangan(
              id: r[0]! as String,
              kode: r[1]! as String,
              nama: r[2]! as String,
              kapasitas: _int(r[3]),
              gedung: r[4] as String?,
            ),
          )
          .toList();
    });
  }

  @override
  Future<List<MataKuliah>> mataKuliah(AppUser actor) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute('''
        SELECT id, kode, nama, sks, semester, jenis, sks_teori, sks_praktikum, deskripsi
        FROM public.mata_kuliah ORDER BY kode
      ''');
      return rows
          .map(
            (r) => MataKuliah(
              id: r[0]! as String,
              kode: r[1]! as String,
              nama: r[2]! as String,
              sks: _int(r[3]),
              semester: _int(r[4]),
              jenis: r[5]! as String,
              sksTeori: _int(r[6]),
              sksPraktikum: _int(r[7]),
              deskripsi: r[8] as String?,
            ),
          )
          .toList();
    });
  }

  @override
  Future<List<Kurikulum>> kurikulum(AppUser actor) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute('''
        SELECT id, id_program_studi, nama, tahun, aktif, total_sks_lulus
        FROM public.kurikulum ORDER BY tahun DESC, nama
      ''');
      return rows
          .map(
            (r) => Kurikulum(
              id: r[0]! as String,
              idProgramStudi: r[1]! as String,
              nama: r[2]! as String,
              tahun: _int(r[3]),
              aktif: r[4]! as bool,
              totalSksLulus: _int(r[5]),
            ),
          )
          .toList();
    });
  }

  @override
  Future<ProgramStudi> saveProgramStudi(
    AppUser actor, {
    String? id,
    required String kode,
    required String nama,
    required String jenjang,
  }) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute(
        Sql.named(
          id == null
              ? "INSERT INTO public.program_studi (kode, nama, jenjang) VALUES (@kode, @nama, @jenjang) RETURNING id, nama, kode, jenjang"
              : "UPDATE public.program_studi SET kode=@kode, nama=@nama, jenjang=@jenjang WHERE id=@id::uuid RETURNING id, nama, kode, jenjang",
        ),
        parameters: {'id': id, 'kode': kode, 'nama': nama, 'jenjang': jenjang},
      );
      await tx.execute(
        Sql.named(
          "INSERT INTO public.log_aktivitas (id_user, aksi, entitas, id_entitas, metadata) VALUES (@u, @a, 'program_studi', @e, '{}'::jsonb)",
        ),
        parameters: {
          'u': actor.id,
          'a': id == null ? 'PRODI_CREATE' : 'PRODI_UPDATE',
          'e': rows.first[0],
        },
      );
      final r = rows.first;
      return ProgramStudi(
        id: r[0]! as String,
        nama: r[1]! as String,
        kode: r[2]! as String,
        jenjang: r[3]! as String,
      );
    });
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
  }) {
    return _asUser(actor, (tx) async {
      if (aktif) {
        await tx.execute(
          'UPDATE public.periode_akademik SET aktif = false WHERE aktif = true',
        );
      }
      final p = {
        'id': id,
        'nama': nama,
        'ta': tahunAkademik,
        'sem': semester,
        'mulai': tanggalMulai.toIso8601String().split('T').first,
        'selesai': tanggalSelesai.toIso8601String().split('T').first,
        'aktif': aktif,
      };
      final rows = await tx.execute(
        Sql.named(
          id == null
              ? "INSERT INTO public.periode_akademik (nama,tahun_akademik,semester,tanggal_mulai,tanggal_selesai,aktif) VALUES (@nama,@ta,@sem,@mulai::date,@selesai::date,@aktif) RETURNING id,nama,tahun_akademik,semester,tanggal_mulai,tanggal_selesai,aktif"
              : "UPDATE public.periode_akademik SET nama=@nama,tahun_akademik=@ta,semester=@sem,tanggal_mulai=@mulai::date,tanggal_selesai=@selesai::date,aktif=@aktif WHERE id=@id::uuid RETURNING id,nama,tahun_akademik,semester,tanggal_mulai,tanggal_selesai,aktif",
        ),
        parameters: p,
      );
      await tx.execute(
        Sql.named(
          "INSERT INTO public.log_aktivitas (id_user, aksi, entitas, id_entitas, metadata) VALUES (@u, @a, 'periode_akademik', @e, '{}'::jsonb)",
        ),
        parameters: {
          'u': actor.id,
          'a': id == null ? 'PERIODE_CREATE' : 'PERIODE_UPDATE',
          'e': rows.first[0],
        },
      );
      return _toPeriode(rows.first);
    });
  }

  @override
  Future<PeriodeAkademik> activatePeriode(AppUser actor, String id) {
    return _asUser(actor, (tx) async {
      await tx.execute(
        'UPDATE public.periode_akademik SET aktif = false WHERE aktif = true',
      );
      final rows = await tx.execute(
        Sql.named(
          "UPDATE public.periode_akademik SET aktif = true WHERE id=@id::uuid RETURNING id,nama,tahun_akademik,semester,tanggal_mulai,tanggal_selesai,aktif",
        ),
        parameters: {'id': id},
      );
      if (rows.isEmpty) {
        throw const NotFoundException('Periode tidak ditemukan.');
      }
      await tx.execute(
        Sql.named(
          "INSERT INTO public.log_aktivitas (id_user, aksi, entitas, id_entitas, metadata) VALUES (@u, 'PERIODE_ACTIVATE', 'periode_akademik', @e, '{}'::jsonb)",
        ),
        parameters: {'u': actor.id, 'e': id},
      );
      return _toPeriode(rows.first);
    });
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
  }) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute(
        Sql.named(
          id == null
              ? "INSERT INTO public.ruangan (kode,nama,kapasitas,gedung) VALUES (@kode,@nama,@kap,@gedung) RETURNING id,kode,nama,kapasitas,gedung"
              : "UPDATE public.ruangan SET kode=@kode,nama=@nama,kapasitas=@kap,gedung=@gedung WHERE id=@id::uuid RETURNING id,kode,nama,kapasitas,gedung",
        ),
        parameters: {
          'id': id,
          'kode': kode,
          'nama': nama,
          'kap': kapasitas,
          'gedung': gedung,
        },
      );
      await tx.execute(
        Sql.named(
          "INSERT INTO public.log_aktivitas (id_user, aksi, entitas, id_entitas, metadata) VALUES (@u, @a, 'ruangan', @e, '{}'::jsonb)",
        ),
        parameters: {
          'u': actor.id,
          'a': id == null ? 'RUANGAN_CREATE' : 'RUANGAN_UPDATE',
          'e': rows.first[0],
        },
      );
      final r = rows.first;
      return Ruangan(
        id: r[0]! as String,
        kode: r[1]! as String,
        nama: r[2]! as String,
        kapasitas: _int(r[3]),
        gedung: r[4] as String?,
      );
    });
  }

  PeriodeAkademik _toPeriode(ResultRow r) => PeriodeAkademik(
    id: r[0]! as String,
    nama: r[1]! as String,
    tahunAkademik: r[2]! as String,
    semester: r[3]! as String,
    tanggalMulai: (r[4] as DateTime),
    tanggalSelesai: (r[5] as DateTime),
    aktif: r[6]! as bool,
  );

  // ------------------------------------------------------------- civitas

  @override
  Future<Page<Mahasiswa>> listMahasiswa(
    AppUser actor,
    PageRequest request, {
    String? status,
  }) {
    return _asUser(actor, (tx) async {
      final params = {
        'q': request.query,
        'status': status,
        'limit': request.limit,
        'offset': request.offset,
      };
      const filter = '''
        WHERE (@q::text IS NULL OR m.npm ILIKE '%' || @q || '%' OR m.nama_lengkap ILIKE '%' || @q || '%')
          AND (@status::text IS NULL OR m.status = @status)
      ''';
      final count = await tx.execute(
        Sql.named('SELECT count(*) FROM public.mahasiswa m $filter'),
        parameters: {'q': request.query, 'status': status},
      );
      final rows = await tx.execute(
        Sql.named('''
          SELECT m.npm, m.id_user, m.nama_lengkap, m.id_program_studi, m.tahun_masuk,
                 m.jenis_kelamin, m.tanggal_lahir, m.status, m.id_dosen_wali, m.nik,
                 m.nama_ibu_kandung
          FROM public.mahasiswa m $filter
          ORDER BY m.npm LIMIT @limit OFFSET @offset
        '''),
        parameters: params,
      );
      return Page(
        items: rows.map(_toMahasiswa).toList(),
        total: _int(count.first[0]),
        page: request.page,
        limit: request.limit,
      );
    });
  }

  @override
  Future<Page<Dosen>> listDosen(
    AppUser actor,
    PageRequest request, {
    String? status,
  }) {
    return _asUser(actor, (tx) async {
      final params = {
        'q': request.query,
        'status': status,
        'limit': request.limit,
        'offset': request.offset,
      };
      const filter = '''
        WHERE (@q::text IS NULL OR d.nidn ILIKE '%' || @q || '%' OR d.nama_lengkap ILIKE '%' || @q || '%')
          AND (@status::text IS NULL OR d.status = @status)
      ''';
      final count = await tx.execute(
        Sql.named('SELECT count(*) FROM public.dosen d $filter'),
        parameters: {'q': request.query, 'status': status},
      );
      final rows = await tx.execute(
        Sql.named('''
          SELECT d.nidn, d.id_user, d.nama_lengkap, d.id_program_studi, d.status,
                 d.gelar_akademik, d.jenis_kelamin, d.tanggal_lahir
          FROM public.dosen d $filter
          ORDER BY d.nama_lengkap LIMIT @limit OFFSET @offset
        '''),
        parameters: params,
      );
      return Page(
        items: rows.map(_toDosen).toList(),
        total: _int(count.first[0]),
        page: request.page,
        limit: request.limit,
      );
    });
  }

  @override
  Future<String> nextNpm(AppUser actor, String prefix) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute(
        Sql.named('SELECT public.fn_next_npm(@prefix)'),
        parameters: {'prefix': prefix},
      );
      return rows.first[0]! as String;
    });
  }

  @override
  Future<Mahasiswa> createMahasiswa(
    AppUser actor,
    CreateMahasiswaInput input,
  ) async {
    try {
      return await _pool.runTx((tx) async {
        final npm = input.npm ?? await _generateNpm(tx, input);
        final password = input.password!;

        final auth = await tx.execute(
          Sql.named('''
            INSERT INTO auth.users (email, encrypted_password, email_confirmed_at)
            VALUES (@email, crypt(@password, gen_salt('bf')), now()) RETURNING id
          '''),
          parameters: {
            'email': input.email.toLowerCase(),
            'password': password,
          },
        );
        final id = auth.first[0]! as String;

        await tx.execute(
          Sql.named('''
            INSERT INTO public."user" (id, email, nama_lengkap, telepon, aktif)
            VALUES (@id, @email, @nama, @telepon, true)
          '''),
          parameters: {
            'id': id,
            'email': input.email.toLowerCase(),
            'nama': input.namaLengkap.trim(),
            'telepon': input.telepon,
          },
        );
        await _replaceRoles(tx, id, const ['MAHASISWA']);
        await tx.execute(
          Sql.named('''
            INSERT INTO public.mahasiswa
              (npm, id_user, nama_lengkap, id_program_studi, tahun_masuk,
               jenis_kelamin, tanggal_lahir, status, id_dosen_wali, nik, nama_ibu_kandung)
            VALUES (@npm, @id, @nama, @prodi, @tahun, @jk, @lahir, 'AKTIF',
                    @wali, @nik, @ibu)
          '''),
          parameters: {
            'npm': npm,
            'id': id,
            'nama': input.namaLengkap.trim(),
            'prodi': input.idProgramStudi,
            'tahun': input.tahunMasuk,
            'jk': input.jenisKelamin,
            'lahir': input.tanggalLahir,
            'wali': input.idDosenWali,
            'nik': input.nik,
            'ibu': input.namaIbuKandung,
          },
        );
        await _audit(tx, actor.id, 'MAHASISWA_CREATE', 'mahasiswa', npm, {
          'email': input.email,
        });
        return (await _findMahasiswa(tx, npm))!;
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<Dosen> createDosen(AppUser actor, CreateDosenInput input) async {
    try {
      return await _pool.runTx((tx) async {
        final password = input.password!;
        final auth = await tx.execute(
          Sql.named('''
            INSERT INTO auth.users (email, encrypted_password, email_confirmed_at)
            VALUES (@email, crypt(@password, gen_salt('bf')), now()) RETURNING id
          '''),
          parameters: {
            'email': input.email.toLowerCase(),
            'password': password,
          },
        );
        final id = auth.first[0]! as String;

        await tx.execute(
          Sql.named('''
            INSERT INTO public."user" (id, email, nama_lengkap, telepon, aktif)
            VALUES (@id, @email, @nama, @telepon, true)
          '''),
          parameters: {
            'id': id,
            'email': input.email.toLowerCase(),
            'nama': input.namaLengkap.trim(),
            'telepon': input.telepon,
          },
        );
        await _replaceRoles(tx, id, const ['DOSEN']);
        await tx.execute(
          Sql.named('''
            INSERT INTO public.dosen
              (nidn, id_user, nama_lengkap, id_program_studi, gelar_akademik,
               jenis_kelamin, tanggal_lahir, status)
            VALUES (@nidn, @id, @nama, @prodi, @gelar, @jk, @lahir, 'AKTIF')
          '''),
          parameters: {
            'nidn': input.nidn,
            'id': id,
            'nama': input.namaLengkap.trim(),
            'prodi': input.idProgramStudi,
            'gelar': input.gelarAkademik,
            'jk': input.jenisKelamin,
            'lahir': input.tanggalLahir,
          },
        );
        await _audit(tx, actor.id, 'DOSEN_CREATE', 'dosen', input.nidn, {
          'email': input.email,
        });
        return (await _findDosen(tx, input.nidn))!;
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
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
    try {
      return await _asUser(actor, (tx) async {
        await tx.execute(
          Sql.named('''
            UPDATE public.mahasiswa
            SET nama_lengkap = COALESCE(@nama, nama_lengkap),
                status = COALESCE(@status, status),
                id_dosen_wali = COALESCE(@wali, id_dosen_wali)
            WHERE npm = @npm
          '''),
          parameters: {
            'npm': npm,
            'nama': namaLengkap,
            'status': status,
            'wali': idDosenWali,
          },
        );
        if (telepon != null) {
          await tx.execute(
            Sql.named('''
              UPDATE public."user" u SET telepon = @telepon
              FROM public.mahasiswa m WHERE m.id_user = u.id AND m.npm = @npm
            '''),
            parameters: {'npm': npm, 'telepon': telepon},
          );
        }
        await _audit(tx, actor.id, 'MAHASISWA_UPDATE', 'mahasiswa', npm, {
          'status': ?status,
        });
        final mhs = await _findMahasiswa(tx, npm);
        if (mhs == null) {
          throw const NotFoundException('Mahasiswa tidak ditemukan.');
        }
        return mhs;
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<Dosen> updateDosen(
    AppUser actor,
    String nidn, {
    String? namaLengkap,
    String? status,
    String? telepon,
  }) async {
    try {
      return await _asUser(actor, (tx) async {
        await tx.execute(
          Sql.named('''
            UPDATE public.dosen
            SET nama_lengkap = COALESCE(@nama, nama_lengkap),
                status = COALESCE(@status, status)
            WHERE nidn = @nidn
          '''),
          parameters: {'nidn': nidn, 'nama': namaLengkap, 'status': status},
        );
        if (telepon != null) {
          await tx.execute(
            Sql.named('''
              UPDATE public."user" u SET telepon = @telepon
              FROM public.dosen d WHERE d.id_user = u.id AND d.nidn = @nidn
            '''),
            parameters: {'nidn': nidn, 'telepon': telepon},
          );
        }
        await _audit(tx, actor.id, 'DOSEN_UPDATE', 'dosen', nidn, {
          'status': ?status,
        });
        final dosen = await _findDosen(tx, nidn);
        if (dosen == null) {
          throw const NotFoundException('Dosen tidak ditemukan.');
        }
        return dosen;
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  // ------------------------------------------------------------ dashboard

  @override
  Future<DashboardStats> stats(AppUser actor) {
    return _asUser(actor, (tx) async {
      final rows = await tx.execute('SELECT * FROM public.v_dashboard_stats');
      final r = rows.first;
      return DashboardStats(
        mahasiswaAktif: _int(r[0]),
        dosenAktif: _int(r[1]),
        programStudi: _int(r[2]),
        krsAktif: _int(r[3]),
        krsMenunggu: _int(r[4]),
        suratMenunggu: _int(r[5]),
        aktivitasHariIni: _int(r[6]),
      );
    });
  }

  @override
  Future<Page<AuditLog>> listLogs(AppUser actor, PageRequest request) {
    return _asUser(actor, (tx) async {
      final count = await tx.execute(
        'SELECT count(*) FROM public.log_aktivitas',
      );
      final rows = await tx.execute(
        Sql.named('''
          SELECT id, id_user, aksi, entitas, id_entitas, metadata, alamat_ip, dibuat_pada
          FROM public.log_aktivitas ORDER BY dibuat_pada DESC, id DESC
          LIMIT @limit OFFSET @offset
        '''),
        parameters: {'limit': request.limit, 'offset': request.offset},
      );
      return Page(
        items: rows
            .map(
              (r) => AuditLog(
                id: r[0]! as String,
                idUser: r[1] as String?,
                aksi: r[2]! as String,
                entitas: r[3]! as String,
                idEntitas: r[4] as String?,
                metadata: (r[5] as Map?)?.cast<String, Object?>(),
                alamatIp: r[6] as String?,
                dibuatPada: r[7]! as DateTime,
              ),
            )
            .toList(),
        total: _int(count.first[0]),
        page: request.page,
        limit: request.limit,
      );
    });
  }

  @override
  Future<Map<String, Object?>?> verifyLetter(String token) async {
    final result = await _pool.execute(
      Sql.named('SELECT * FROM public.fn_verify_letter(@token::uuid)'),
      parameters: {'token': token},
    );
    return result.isEmpty ? null : result.first.toColumnMap();
  }

  // ---------------------------------------------------------------- dosen

  @override
  Future<DosenDashboard> dashboard(AppUser actor, {String? periodeId}) {
    return _asUser(actor, (tx) async {
      final periode = await _dosenPeriode(tx, periodeId);
      final nidn = await _currentNidn(tx);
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
      final profil = await _dosenProfile(tx, nidn);
      final kelas = await _dosenKelasRows(tx, nidn, periode.id);
      final jadwal = await _dosenJadwalRows(tx, nidn, periode.id, null);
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
    return _asUser(actor, (tx) async {
      final periode = await _dosenPeriode(tx, periodeId);
      final nidn = await _currentNidn(tx);
      final items = nidn == null
          ? const <KelasAmpuan>[]
          : await _dosenKelasRows(tx, nidn, periode.id);
      return DosenKelas(periode: periode, items: items);
    });
  }

  @override
  Future<bool> ownsKelas(AppUser actor, String kelasId) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return false;
      final rows = await tx.execute(
        Sql.named('''
          SELECT 1 FROM public.kelas_dosen
          WHERE id_kelas = @kelas::uuid AND id_dosen = @nidn
          LIMIT 1
        '''),
        parameters: {'kelas': kelasId, 'nidn': nidn},
      );
      return rows.isNotEmpty;
    });
  }

  @override
  Future<List<PesertaKelas>> peserta(AppUser actor, String kelasId) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return const [];
      final rows = await tx.execute(
        Sql.named('''
          SELECT m.npm, m.nama_lengkap, ps.nama, k.status
          FROM public.krs k
          JOIN public.mahasiswa m ON m.npm = k.id_mahasiswa
          JOIN public.program_studi ps ON ps.id = m.id_program_studi
          WHERE k.id_kelas = @kelas::uuid
            AND k.status = 'AKTIF'
            AND EXISTS (
              SELECT 1 FROM public.kelas_dosen kd
              WHERE kd.id_kelas = k.id_kelas AND kd.id_dosen = @nidn
            )
          ORDER BY m.nama_lengkap
        '''),
        parameters: {'kelas': kelasId, 'nidn': nidn},
      );
      return rows
          .map(
            (r) => PesertaKelas(
              npm: r[0]! as String,
              namaLengkap: r[1]! as String,
              prodi: r[2]! as String,
              statusKrs: r[3]! as String,
            ),
          )
          .toList();
    });
  }

  @override
  Future<List<JadwalMengajar>> jadwal(
    AppUser actor, {
    String? periodeId,
    String? kelasId,
  }) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return const [];
      // Jadwal per kelas tidak dibatasi periode aktif, agar kelas dari
      // periode lain tetap menampilkan jadwalnya.
      final periode = periodeId == null && kelasId == null
          ? await _dosenPeriode(tx, null)
          : null;
      return _dosenJadwalRows(tx, nidn, periodeId ?? periode?.id, kelasId);
    });
  }

  Future<PeriodeAkademik> _dosenPeriode(TxSession tx, String? periodeId) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT id, nama, tahun_akademik, semester, tanggal_mulai,
               tanggal_selesai, aktif
        FROM public.periode_akademik
        WHERE (@id::uuid IS NOT NULL AND id = @id::uuid)
           OR (@id::uuid IS NULL AND aktif)
        ORDER BY aktif DESC, tanggal_mulai DESC
        LIMIT 1
      '''),
      parameters: {'id': periodeId},
    );
    if (rows.isEmpty) {
      throw const NotFoundException('Periode akademik tidak ditemukan.');
    }
    final r = rows.first;
    return PeriodeAkademik(
      id: r[0]! as String,
      nama: r[1]! as String,
      tahunAkademik: r[2]! as String,
      semester: r[3]! as String,
      tanggalMulai: r[4]! as DateTime,
      tanggalSelesai: r[5]! as DateTime,
      aktif: r[6]! as bool,
    );
  }

  Future<String?> _currentNidn(TxSession tx) async {
    final rows = await tx.execute('SELECT public.fn_current_dosen_nidn()');
    return rows.isEmpty ? null : rows.first[0] as String?;
  }

  Future<DosenProfile?> _dosenProfile(TxSession tx, String nidn) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT d.nidn, d.nama_lengkap, d.gelar_akademik, d.id_program_studi,
               ps.nama, d.status
        FROM public.dosen d
        JOIN public.program_studi ps ON ps.id = d.id_program_studi
        WHERE d.nidn = @nidn
      '''),
      parameters: {'nidn': nidn},
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return DosenProfile(
      nidn: r[0]! as String,
      namaLengkap: r[1]! as String,
      gelarAkademik: r[2] as String?,
      idProgramStudi: r[3]! as String,
      prodi: r[4]! as String,
      status: r[5]! as String,
    );
  }

  Future<List<KelasAmpuan>> _dosenKelasRows(
    TxSession tx,
    String nidn,
    String periodeId,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT kl.id, kl.kode, kl.kapasitas, kl.jumlah_terdaftar,
               mk.id, mk.kode, mk.nama, mk.sks, kd.pengampu_utama,
               (SELECT count(*) FROM public.krs k
                  WHERE k.id_kelas = kl.id AND k.status = 'AKTIF'),
               (SELECT count(*) FROM public.krs k
                  WHERE k.id_kelas = kl.id AND k.status = 'DRAFT'),
               (SELECT count(*) FROM public.krs k
                  WHERE k.id_kelas = kl.id AND k.status = 'MENUNGGU_APPROVAL'),
               (SELECT count(DISTINCT p.pertemuan_ke)
                  FROM public.presensi p WHERE p.id_kelas = kl.id),
               COALESCE(ns.status, 'KOSONG'),
               COALESCE(ns.peserta, 0),
               COALESCE(ns.terisi, 0)
        FROM public.kelas kl
        JOIN public.kelas_dosen kd
          ON kd.id_kelas = kl.id AND kd.id_dosen = @nidn
        JOIN public.mata_kuliah mk ON mk.id = kl.id_mata_kuliah
        LEFT JOIN LATERAL (
          SELECT CASE
                   WHEN count(*) FILTER (WHERE k2.status = 'AKTIF') = 0
                     THEN 'KOSONG'
                   WHEN bool_and(n.sudah_final) THEN 'FINAL'
                   ELSE 'DRAFT'
                 END AS status,
                 count(DISTINCT k2.id)
                   FILTER (WHERE k2.status = 'AKTIF') AS peserta,
                 count(n.id)
                   FILTER (WHERE n.id IS NOT NULL AND k2.status = 'AKTIF')
                   AS terisi
          FROM public.krs k2
          LEFT JOIN public.nilai n ON n.id_krs = k2.id
          WHERE k2.id_kelas = kl.id
        ) ns ON true
        WHERE kl.id_periode_akademik = @periode::uuid
        ORDER BY kl.kode
      '''),
      parameters: {'nidn': nidn, 'periode': periodeId},
    );
    return rows
        .map(
          (r) => KelasAmpuan(
            id: r[0]! as String,
            kode: r[1]! as String,
            kapasitas: _int(r[2]),
            terdaftar: _int(r[3]),
            idMataKuliah: r[4]! as String,
            kodeMk: r[5]! as String,
            namaMk: r[6]! as String,
            sks: _int(r[7]),
            pengampuUtama: r[8]! as bool,
            pesertaAktif: _int(r[9]),
            krsDraft: _int(r[10]),
            krsMenunggu: _int(r[11]),
            pertemuan: _int(r[12]),
            nilaiStatus: r[13]! as String,
            nilaiPeserta: _int(r[14]),
            nilaiTerisi: _int(r[15]),
          ),
        )
        .toList();
  }

  Future<List<JadwalMengajar>> _dosenJadwalRows(
    TxSession tx,
    String nidn,
    String? periodeId,
    String? kelasId,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT j.id, j.hari, j.jam_mulai, j.jam_selesai,
               r.nama, r.kode, kl.id, kl.kode, mk.nama
        FROM public.jadwal_kelas j
        JOIN public.kelas kl ON kl.id = j.id_kelas
        JOIN public.kelas_dosen kd
          ON kd.id_kelas = kl.id AND kd.id_dosen = @nidn
        JOIN public.mata_kuliah mk ON mk.id = kl.id_mata_kuliah
        LEFT JOIN public.ruangan r ON r.id = j.id_ruangan
        WHERE (@periode::uuid IS NULL
               OR kl.id_periode_akademik = @periode::uuid)
          AND (@kelas::uuid IS NULL OR kl.id = @kelas::uuid)
        ORDER BY j.hari, j.jam_mulai
      '''),
      parameters: {'nidn': nidn, 'periode': periodeId, 'kelas': kelasId},
    );
    return rows
        .map(
          (r) => JadwalMengajar(
            id: r[0]! as String,
            hari: _int(r[1]),
            jamMulai: _time(r[2]),
            jamSelesai: _time(r[3]),
            ruang: r[4] as String?,
            kodeRuang: r[5] as String?,
            kelasId: r[6]! as String,
            kelasKode: r[7]! as String,
            namaMk: r[8]! as String,
          ),
        )
        .toList();
  }

  // ----------------------------------------------------------- F3 presensi

  @override
  Future<PresensiKelas> presensiKelas(AppUser actor, String kelasId) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) {
        return PresensiKelas(kelasId: kelasId, items: const []);
      }
      final rows = await tx.execute(
        Sql.named('''
          SELECT p.id, p.id_kelas, p.pertemuan_ke, p.tanggal_pertemuan, p.topik,
                 p.metode, p.id_dosen_pengajar, p.jam_mulai, p.jam_selesai,
                 rp.id_krs, k.id_mahasiswa, m.nama_lengkap, rp.status, rp.keterangan
          FROM public.presensi p
          JOIN public.kelas_dosen kd
            ON kd.id_kelas = p.id_kelas AND kd.id_dosen = @nidn
          LEFT JOIN public.rekap_presensi rp ON rp.id_presensi = p.id
          LEFT JOIN public.krs k ON k.id = rp.id_krs
          LEFT JOIN public.mahasiswa m ON m.npm = k.id_mahasiswa
          WHERE p.id_kelas = @kelas::uuid
          ORDER BY p.pertemuan_ke, m.nama_lengkap
        '''),
        parameters: {'nidn': nidn, 'kelas': kelasId},
      );
      final byId = <String, _PertemuanBuilder>{};
      for (final r in rows) {
        final id = r[0]! as String;
        final b = byId.putIfAbsent(
          id,
          () => _PertemuanBuilder(
            id: id,
            kelasId: r[1]! as String,
            pertemuanKe: _int(r[2]),
            tanggal: _asDate(r[3]),
            topik: r[4] as String?,
            metode: (r[5] as String?) ?? 'LURING',
            idDosenPengajar: r[6] as String?,
            jamMulai: r[7] == null ? null : _time(r[7]),
            jamSelesai: r[8] == null ? null : _time(r[8]),
          ),
        );
        if (r[9] != null) {
          b.rekap.add(
            RekapPresensiItem(
              krsId: r[9]! as String,
              npm: (r[10] as String?) ?? '',
              namaLengkap: (r[11] as String?) ?? '-',
              status: (r[12] as String?) ?? 'ALPHA',
              keterangan: r[13] as String?,
            ),
          );
        }
      }
      final items = byId.values.map((b) => b.build()).toList()
        ..sort((a, b) => a.pertemuanKe.compareTo(b.pertemuanKe));
      return PresensiKelas(kelasId: kelasId, items: items);
    });
  }

  @override
  Future<bool> ownsPresensi(AppUser actor, String presensiId) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return false;
      final rows = await tx.execute(
        Sql.named('''
          SELECT 1 FROM public.presensi p
          JOIN public.kelas_dosen kd
            ON kd.id_kelas = p.id_kelas AND kd.id_dosen = @nidn
          WHERE p.id = @id::uuid
          LIMIT 1
        '''),
        parameters: {'nidn': nidn, 'id': presensiId},
      );
      return rows.isNotEmpty;
    });
  }

  @override
  Future<PertemuanPresensi> buatPertemuan(
    AppUser actor,
    String kelasId,
    CreatePertemuanInput input,
  ) async {
    try {
      return await _asUser(actor, (tx) async {
        final nidn = await _currentNidn(tx);
        if (nidn == null) throw const ForbiddenException();
        final own = await tx.execute(
          Sql.named('''
            SELECT 1 FROM public.kelas_dosen
            WHERE id_kelas = @k::uuid AND id_dosen = @n
            LIMIT 1
          '''),
          parameters: {'k': kelasId, 'n': nidn},
        );
        if (own.isEmpty) {
          throw const ForbiddenException('Anda bukan pengampu kelas ini.');
        }
        await tx.execute(
          Sql.named("SELECT pg_advisory_xact_lock(hashtext('presensi:' || @k))"),
          parameters: {'k': kelasId},
        );
        final next = await tx.execute(
          Sql.named('''
            SELECT COALESCE(MAX(pertemuan_ke), 0) + 1
            FROM public.presensi WHERE id_kelas = @k::uuid
          '''),
          parameters: {'k': kelasId},
        );
        final ke = _int(next.first[0]);
        final pengajar = input.idDosenPengajar ?? nidn;
        final inserted = await tx.execute(
          Sql.named('''
            INSERT INTO public.presensi
              (id_kelas, pertemuan_ke, tanggal_pertemuan, topik, metode,
               id_dosen_pengajar, jam_mulai, jam_selesai)
            VALUES
              (@k::uuid, @ke, @tanggal::date, @topik, @metode,
               @pengajar, @jamMulai::time, @jamSelesai::time)
            RETURNING id, tanggal_pertemuan, jam_mulai, jam_selesai
          '''),
          parameters: {
            'k': kelasId,
            'ke': ke,
            'tanggal': _dateOnly(input.tanggalPertemuan),
            'topik': input.topik,
            'metode': input.metode,
            'pengajar': pengajar,
            'jamMulai': input.jamMulai,
            'jamSelesai': input.jamSelesai,
          },
        );
        final r = inserted.first;
        return PertemuanPresensi(
          id: r[0]! as String,
          kelasId: kelasId,
          pertemuanKe: ke,
          tanggalPertemuan: _asDate(r[1]),
          topik: input.topik,
          metode: input.metode,
          idDosenPengajar: pengajar,
          jamMulai: r[2] == null ? null : _time(r[2]),
          jamSelesai: r[3] == null ? null : _time(r[3]),
        );
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<PertemuanPresensi> simpanRekap(
    AppUser actor,
    String presensiId,
    List<RekapInputItem> items,
  ) async {
    try {
      return await _asUser(actor, (tx) async {
        final nidn = await _currentNidn(tx);
        if (nidn == null) throw const ForbiddenException();
        final pres = await tx.execute(
          Sql.named('''
            SELECT p.id, p.id_kelas, p.pertemuan_ke, p.tanggal_pertemuan,
                   p.topik, p.metode, p.id_dosen_pengajar, p.jam_mulai,
                   p.jam_selesai, kl.kode
            FROM public.presensi p
            JOIN public.kelas kl ON kl.id = p.id_kelas
            JOIN public.kelas_dosen kd
              ON kd.id_kelas = p.id_kelas AND kd.id_dosen = @n
            WHERE p.id = @id::uuid
            LIMIT 1
          '''),
          parameters: {'n': nidn, 'id': presensiId},
        );
        if (pres.isEmpty) {
          throw const ForbiddenException('Anda bukan pengampu kelas ini.');
        }
        final pr = pres.first;
        final kelasId = pr[1]! as String;
        final ke = _int(pr[2]);
        final kodeKelas = (pr[9] as String?) ?? '-';
        final pesertaRows = await tx.execute(
          Sql.named('''
            SELECT k.id, k.id_mahasiswa, m.nama_lengkap
            FROM public.krs k
            JOIN public.mahasiswa m ON m.npm = k.id_mahasiswa
            WHERE k.id_kelas = @kelas::uuid AND k.status = 'AKTIF'
            ORDER BY m.nama_lengkap
          '''),
          parameters: {'kelas': kelasId},
        );
        final aktif = <String, ({String npm, String nama})>{
          for (final r in pesertaRows)
            r[0]! as String: (npm: r[1]! as String, nama: r[2]! as String),
        };
        if (aktif.isEmpty) {
          throw const ValidationException(
            'Tidak ada peserta KRS AKTIF di kelas ini.',
          );
        }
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
        final existingRows = await tx.execute(
          Sql.named('''
            SELECT id_krs, status
            FROM public.rekap_presensi WHERE id_presensi = @id::uuid
          '''),
          parameters: {'id': presensiId},
        );
        final existing = <String, String>{
          for (final r in existingRows)
            r[0]! as String: r[1]! as String,
        };
        for (final it in items) {
          final prev = existing[it.krsId];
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
          await tx.execute(
            Sql.named('''
              INSERT INTO public.rekap_presensi
                (id_presensi, id_krs, status, keterangan)
              VALUES (@p::uuid, @krs::uuid, @status, @ket)
              ON CONFLICT (id_presensi, id_krs) DO UPDATE
              SET status = EXCLUDED.status,
                  keterangan = EXCLUDED.keterangan,
                  dicatat_pada = now()
            '''),
            parameters: {
              'p': presensiId,
              'krs': it.krsId,
              'status': it.status,
              'ket': it.keterangan,
            },
          );
        }
        final jumlah = <String, int>{};
        for (final it in items) {
          jumlah[it.status] = (jumlah[it.status] ?? 0) + 1;
        }
        final action = existing.isEmpty
            ? 'DOSEN_CATAT_PRESENSI'
            : 'DOSEN_UBAH_PRESENSI';
        await _audit(tx, actor.id, action, 'presensi', presensiId, {
          'kelas': kodeKelas,
          'pertemuan_ke': ke,
          'hadir': jumlah['HADIR'] ?? 0,
          'alpha': jumlah['ALPHA'] ?? 0,
        });
        final rekap = [
          for (final it in items)
            RekapPresensiItem(
              krsId: it.krsId,
              npm: aktif[it.krsId]!.npm,
              namaLengkap: aktif[it.krsId]!.nama,
              status: it.status,
              keterangan: it.keterangan,
            ),
        ]..sort((a, b) => a.namaLengkap.compareTo(b.namaLengkap));
        return PertemuanPresensi(
          id: presensiId,
          kelasId: kelasId,
          pertemuanKe: ke,
          tanggalPertemuan: _asDate(pr[3]),
          topik: pr[4] as String?,
          metode: (pr[5] as String?) ?? 'LURING',
          idDosenPengajar: pr[6] as String?,
          jamMulai: pr[7] == null ? null : _time(pr[7]),
          jamSelesai: pr[8] == null ? null : _time(pr[8]),
          rekap: rekap,
        );
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  // -------------------------------------------------------------- F4 nilai

  @override
  Future<NilaiKelas> nilaiKelas(AppUser actor, String kelasId) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) throw const ForbiddenException();
      return _readNilaiKelas(tx, nidn, kelasId);
    });
  }

  @override
  Future<bool> isPengampuUtama(AppUser actor, String kelasId) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return false;
      final rows = await tx.execute(
        Sql.named('''
          SELECT 1 FROM public.kelas_dosen
          WHERE id_kelas = @k::uuid AND id_dosen = @n AND pengampu_utama
          LIMIT 1
        '''),
        parameters: {'k': kelasId, 'n': nidn},
      );
      return rows.isNotEmpty;
    });
  }

  @override
  Future<NilaiKelas> simpanNilai(
    AppUser actor,
    String kelasId,
    List<NilaiRowUpdate> rows,
  ) async {
    try {
      return await _asUser(actor, (tx) async {
        final nidn = await _currentNidn(tx);
        if (nidn == null) throw const ForbiddenException();
        final own = await tx.execute(
          Sql.named('''
            SELECT kl.kode
            FROM public.kelas kl
            JOIN public.kelas_dosen kd
              ON kd.id_kelas = kl.id AND kd.id_dosen = @n
            WHERE kl.id = @k::uuid
            LIMIT 1
          '''),
          parameters: {'n': nidn, 'k': kelasId},
        );
        if (own.isEmpty) {
          throw const ForbiddenException('Anda bukan pengampu kelas ini.');
        }
        final kodeKelas = (own.first[0] as String?) ?? '-';
        final ids = rows.map((r) => r.krsId).toList();
        if (ids.isNotEmpty) {
          final valid = await tx.execute(
            Sql.named('''
              SELECT k.id FROM public.krs k
              WHERE k.id_kelas = @k::uuid
                AND k.status = 'AKTIF'
                AND k.id = ANY(@ids::uuid[])
            '''),
            parameters: {'k': kelasId, 'ids': ids},
          );
          if (valid.length != ids.length) {
            throw const ValidationException(
              'Ada peserta yang bukan KRS AKTIF kelas ini.',
            );
          }
        }
        for (final row in rows) {
          await tx.execute(
            Sql.named('''
              INSERT INTO public.nilai
                (id, id_krs, nilai_tugas, nilai_uts, nilai_uas, nilai_akhir,
                 huruf_nilai, bobot_nilai, sudah_final)
              VALUES
                (gen_random_uuid(), @krs::uuid, @tugas::numeric,
                 @uts::numeric, @uas::numeric, @akhir::numeric, @huruf,
                 @bobot::numeric, false)
              ON CONFLICT (id_krs) DO UPDATE SET
                nilai_tugas = EXCLUDED.nilai_tugas,
                nilai_uts = EXCLUDED.nilai_uts,
                nilai_uas = EXCLUDED.nilai_uas,
                nilai_akhir = EXCLUDED.nilai_akhir,
                huruf_nilai = EXCLUDED.huruf_nilai,
                bobot_nilai = EXCLUDED.bobot_nilai,
                diperbarui_pada = now()
            '''),
            parameters: {
              'krs': row.krsId,
              'tugas': row.nilaiTugas,
              'uts': row.nilaiUts,
              'uas': row.nilaiUas,
              'akhir': row.nilaiAkhir,
              'huruf': row.hurufNilai,
              'bobot': row.bobotNilai,
            },
          );
        }
        await _audit(tx, actor.id, 'DOSEN_INPUT_NILAI', 'nilai', kelasId, {
          'kelas': kodeKelas,
          'peserta': rows.length,
        });
        return _readNilaiKelas(tx, nidn, kelasId);
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<NilaiKelas> finalisasiNilai(AppUser actor, String kelasId) async {
    try {
      return await _asUser(actor, (tx) async {
        final nidn = await _currentNidn(tx);
        if (nidn == null) throw const ForbiddenException();
        final own = await tx.execute(
          Sql.named('''
            SELECT kl.kode, EXISTS (
              SELECT 1 FROM public.kelas_dosen kd
              WHERE kd.id_kelas = kl.id AND kd.id_dosen = @n
                AND kd.pengampu_utama
            )
            FROM public.kelas kl
            JOIN public.kelas_dosen kd2
              ON kd2.id_kelas = kl.id AND kd2.id_dosen = @n
            WHERE kl.id = @k::uuid
            LIMIT 1
          '''),
          parameters: {'n': nidn, 'k': kelasId},
        );
        if (own.isEmpty) {
          throw const ForbiddenException('Anda bukan pengampu kelas ini.');
        }
        if (own.first[1] != true) {
          throw const ForbiddenException(
            'Hanya pengampu utama yang dapat memfinalisasi nilai.',
          );
        }
        final kodeKelas = (own.first[0] as String?) ?? '-';
        final rows = await tx.execute(
          Sql.named('''
            SELECT k.id,
                   (n.id IS NOT NULL AND n.nilai_tugas IS NOT NULL
                    AND n.nilai_uts IS NOT NULL AND n.nilai_uas IS NOT NULL),
                   n.sudah_final
            FROM public.krs k
            LEFT JOIN public.nilai n ON n.id_krs = k.id
            WHERE k.id_kelas = @k::uuid AND k.status = 'AKTIF'
          '''),
          parameters: {'k': kelasId},
        );
        if (rows.isEmpty) {
          throw const ValidationException(
            'Tidak ada peserta KRS AKTIF untuk difinalisasi.',
          );
        }
        final belum = rows.where((r) => r[1] != true).length;
        if (belum > 0) {
          throw ValidationException(
            'Nilai belum lengkap untuk $belum peserta.',
          );
        }
        final sudah = rows.where((r) => r[2] == true).length;
        if (sudah == rows.length) {
          throw const ConflictException('Nilai kelas sudah difinalisasi.');
        }
        await tx.execute(
          Sql.named('''
            UPDATE public.nilai n
            SET sudah_final = true
            FROM public.krs k
            WHERE n.id_krs = k.id
              AND k.id_kelas = @k::uuid
              AND k.status = 'AKTIF'
              AND NOT n.sudah_final
          '''),
          parameters: {'k': kelasId},
        );
        final hasil = await _readNilaiKelas(tx, nidn, kelasId);
        await _audit(tx, actor.id, 'DOSEN_FINALISASI_NILAI', 'nilai', kelasId, {
          'kelas': kodeKelas,
          'peserta': hasil.peserta.length,
          'distribusi': hasil.distribusi,
        });
        return hasil;
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  Future<NilaiKelas> _readNilaiKelas(
    TxSession tx,
    String nidn,
    String kelasId,
  ) async {
    final info = await tx.execute(
      Sql.named('''
        SELECT kl.id, kl.kode, mk.nama, mk.sks, kl.id_periode_akademik,
               EXISTS (
                 SELECT 1 FROM public.kelas_dosen kd
                 WHERE kd.id_kelas = kl.id AND kd.id_dosen = @n
                   AND kd.pengampu_utama
               )
        FROM public.kelas kl
        JOIN public.mata_kuliah mk ON mk.id = kl.id_mata_kuliah
        WHERE kl.id = @k::uuid
        LIMIT 1
      '''),
      parameters: {'n': nidn, 'k': kelasId},
    );
    if (info.isEmpty) {
      throw const NotFoundException('Kelas tidak ditemukan.');
    }
    final ir = info.first;
    final rows = await tx.execute(
      Sql.named('''
        SELECT k.id, k.id_mahasiswa, m.nama_lengkap,
               n.nilai_tugas, n.nilai_uts, n.nilai_uas, n.nilai_akhir,
               n.huruf_nilai, n.bobot_nilai, COALESCE(n.sudah_final, false)
        FROM public.krs k
        JOIN public.mahasiswa m ON m.npm = k.id_mahasiswa
        LEFT JOIN public.nilai n ON n.id_krs = k.id
        WHERE k.id_kelas = @k::uuid AND k.status = 'AKTIF'
        ORDER BY m.nama_lengkap
      '''),
      parameters: {'k': kelasId},
    );
    final peserta = rows
        .map(
          (r) => NilaiPeserta(
            krsId: r[0]! as String,
            npm: r[1]! as String,
            namaLengkap: r[2]! as String,
            nilaiTugas: _double(r[3]),
            nilaiUts: _double(r[4]),
            nilaiUas: _double(r[5]),
            nilaiAkhir: _double(r[6]),
            hurufNilai: r[7] as String?,
            bobotNilai: _double(r[8]),
            sudahFinal: r[9] == true,
          ),
        )
        .toList();
    final status = peserta.isEmpty
        ? 'KOSONG'
        : peserta.every((p) => p.sudahFinal)
        ? 'FINAL'
        : 'DRAFT';
    return NilaiKelas(
      kelasId: kelasId,
      kodeKelas: ir[1]! as String,
      namaMk: ir[2]! as String,
      sks: _int(ir[3]),
      pengampuUtama: ir[5] == true,
      status: status,
      bobot: Map<String, double>.from(DosenThresholds.defaultWeights),
      peserta: peserta,
      periodeId: ir[4] as String?,
    );
  }

  // --------------------------------------------------------------- F5 wali

  @override
  Future<bool> isWali(AppUser actor, String npm) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return false;
      final rows = await tx.execute(
        Sql.named('''
          SELECT 1 FROM public.mahasiswa
          WHERE npm = @npm AND id_dosen_wali = @n
          LIMIT 1
        '''),
        parameters: {'npm': npm, 'n': nidn},
      );
      return rows.isNotEmpty;
    });
  }

  @override
  Future<List<WaliKrsPlan>> waliKrsMenunggu(AppUser actor) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return const [];
      final periode = await _dosenPeriode(tx, null);
      final asuhan = await _readWaliAsuhan(tx, nidn, periode);
      final asuhanByNpm = {for (final a in asuhan) a.npm: a};
      final rows = await tx.execute(
        Sql.named('''
          SELECT m.npm, m.nama_lengkap, ps.nama, k.id, k.id_kelas,
                 kl.kode, mk.nama, mk.sks, k.status
          FROM public.mahasiswa m
          JOIN public.program_studi ps ON ps.id = m.id_program_studi
          JOIN public.krs k ON k.id_mahasiswa = m.npm
          JOIN public.kelas kl ON kl.id = k.id_kelas
          JOIN public.mata_kuliah mk ON mk.id = kl.id_mata_kuliah
          WHERE m.id_dosen_wali = @nidn
            AND k.id_periode_akademik = @periode::uuid
            AND k.status = 'MENUNGGU_APPROVAL'
          ORDER BY m.nama_lengkap, kl.kode
        '''),
        parameters: {'nidn': nidn, 'periode': periode.id},
      );
      if (rows.isEmpty) return const [];
      final kelasIds = rows.map((r) => r[4]! as String).toSet().toList();
      final jadwalRows = await tx.execute(
        Sql.named('''
          SELECT id_kelas, hari, jam_mulai, jam_selesai
          FROM public.jadwal_kelas
          WHERE id_kelas = ANY(@ids::uuid[])
          ORDER BY id_kelas, hari, jam_mulai
        '''),
        parameters: {'ids': kelasIds},
      );
      final jadwalByKelas = <String, List<WaliJadwalSlot>>{};
      for (final r in jadwalRows) {
        jadwalByKelas
            .putIfAbsent(r[0]! as String, () => [])
            .add(
              WaliJadwalSlot(
                hari: _int(r[1]),
                jamMulai: _time(r[2]),
                jamSelesai: _time(r[3]),
              ),
            );
      }
      final plans = <String, _PlanBuilder>{};
      for (final r in rows) {
        final npm = r[0]! as String;
        final builder = plans.putIfAbsent(npm, () {
          final a = asuhanByNpm[npm];
          return _PlanBuilder(
            npm: npm,
            namaLengkap: r[1]! as String,
            prodi: r[2]! as String,
            periodeId: periode.id,
            periodeNama: periode.nama,
            semester: a?.semester ?? 1,
            ipsLalu: a?.ipsTerakhir,
          );
        });
        final kelasId = r[4]! as String;
        builder.rows.add(
          WaliKrsRow(
            krsId: r[3]! as String,
            kelasId: kelasId,
            kodeKelas: r[5]! as String,
            namaMk: r[6]! as String,
            sks: _int(r[7]),
            status: r[8]! as String,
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
  }) async {
    try {
      await _asUser(actor, (tx) async {
        final nidn = await _currentNidn(tx);
        if (nidn == null) throw const ForbiddenException();
        final target = await tx.execute(
          Sql.named('''
            SELECT k.id, mk.sks
            FROM public.krs k
            JOIN public.kelas kl ON kl.id = k.id_kelas
            JOIN public.mata_kuliah mk ON mk.id = kl.id_mata_kuliah
            JOIN public.mahasiswa m ON m.npm = k.id_mahasiswa
            WHERE k.id_mahasiswa = @npm
              AND k.id_periode_akademik = @periode::uuid
              AND k.status = 'MENUNGGU_APPROVAL'
              AND m.id_dosen_wali = @nidn
          '''),
          parameters: {'npm': npm, 'periode': periodeId, 'nidn': nidn},
        );
        if (target.isEmpty) {
          throw const NotFoundException(
            'Tidak ada KRS menunggu persetujuan untuk mahasiswa ini.',
          );
        }
        final totalSks = target.fold<int>(0, (s, r) => s + _int(r[1]));
        final periodeRows = await tx.execute(
          Sql.named('SELECT nama FROM public.periode_akademik WHERE id = @id::uuid'),
          parameters: {'id': periodeId},
        );
        final periodeNama = periodeRows.isEmpty
            ? null
            : periodeRows.first[0] as String?;
        final status = setujui ? 'AKTIF' : 'BATAL';
        final aksi = setujui ? 'DOSEN_SETUJUI_KRS' : 'DOSEN_TOLAK_KRS';
        for (final r in target) {
          final krsId = r[0]! as String;
          await tx.execute(
            Sql.named('''
              UPDATE public.krs
              SET status = @status,
                  disetujui_oleh_pa = @setujui,
                  catatan_pa = @catatan,
                  disetujui_pada = now(),
                  disetujui_oleh = @actor,
                  diperbarui_pada = now()
              WHERE id = @id::uuid
            '''),
            parameters: {
              'status': status,
              'setujui': setujui,
              'catatan': catatan,
              'actor': actor.id,
              'id': krsId,
            },
          );
          await _audit(tx, actor.id, aksi, 'krs', krsId, {
            'npm': npm,
            'total_sks': totalSks,
            'periode': periodeNama,
            'catatan': ?catatan,
          });
        }
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<List<WaliAsuhan>> waliAsuhan(AppUser actor) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return const [];
      final periode = await _dosenPeriode(tx, null);
      return _readWaliAsuhan(tx, nidn, periode);
    });
  }

  Future<List<WaliAsuhan>> _readWaliAsuhan(
    TxSession tx,
    String nidn,
    PeriodeAkademik periode,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT m.npm, m.nama_lengkap, ps.nama, m.tahun_masuk, m.status
        FROM public.mahasiswa m
        JOIN public.program_studi ps ON ps.id = m.id_program_studi
        WHERE m.id_dosen_wali = @nidn
        ORDER BY m.nama_lengkap
      '''),
      parameters: {'nidn': nidn},
    );
    if (rows.isEmpty) return const [];
    final npms = rows.map((r) => r[0]! as String).toList();
    final ips = await _ipsSummaries(tx, npms);
    final bimbinganRows = await tx.execute(
      Sql.named('''
        SELECT id_mahasiswa, MAX(tanggal_konsultasi)
        FROM public.bimbingan_akademik
        WHERE id_dosen = @nidn AND id_mahasiswa = ANY(@npms::text[])
        GROUP BY id_mahasiswa
      '''),
      parameters: {'nidn': nidn, 'npms': npms},
    );
    final bimbinganTerakhir = <String, DateTime>{
      for (final r in bimbinganRows)
        r[0]! as String: _asDate(r[1]),
    };
    return rows.map((r) {
      final npm = r[0]! as String;
      final summary = ips[npm];
      return WaliAsuhan(
        npm: npm,
        nama: r[1]! as String,
        prodi: r[2]! as String,
        semester: _semesterFor(_int(r[3]), periode),
        totalSks: summary?.totalSks ?? 0,
        ipsHistory: summary?.ipsHistory ?? const [],
        hasProposal: false,
        status: (r[4] as String?) ?? 'AKTIF',
        bimbinganTerakhir: bimbinganTerakhir[npm],
      );
    }).toList();
  }

  Future<Map<String, _IpsSummary>> _ipsSummaries(
    TxSession tx,
    List<String> npms,
  ) async {
    if (npms.isEmpty) return const {};
    final rows = await tx.execute(
      Sql.named('''
        SELECT h.npm, h.id_periode_akademik, p.tanggal_mulai, p.id,
               h.kode_mk, h.sks, h.bobot_nilai, h.sudah_final
        FROM public.v_khs h
        JOIN public.periode_akademik p ON p.id = h.id_periode_akademik
        WHERE h.npm = ANY(@npms::text[])
        ORDER BY h.npm, p.tanggal_mulai, p.id
      '''),
      parameters: {'npms': npms},
    );
    final periodAgg = <String, Map<String, _IpsAgg>>{};
    final bestMk = <String, Map<String, ({int sks, double bobot})>>{};
    for (final r in rows) {
      if (r[7] != true) continue;
      final bobot = _double(r[6]);
      if (bobot == null) continue;
      final sks = _int(r[5]);
      if (sks <= 0) continue;
      final npm = r[0]! as String;
      final periodeKey = r[1]! as String;
      final agg = periodAgg
          .putIfAbsent(npm, () => {})
          .putIfAbsent(periodeKey, () => _IpsAgg());
      agg.weighted += sks * bobot;
      agg.sks += sks;
      final mk = r[4] as String? ?? periodeKey;
      final best = bestMk.putIfAbsent(npm, () => {});
      final prev = best[mk];
      if (prev == null || bobot > prev.bobot) {
        best[mk] = (sks: sks, bobot: bobot);
      }
    }
    final out = <String, _IpsSummary>{};
    for (final npm in npms) {
      final aggs = periodAgg[npm];
      final history = <double>[];
      if (aggs != null) {
        for (final agg in aggs.values) {
          if (agg.sks <= 0) continue;
          history.add(double.parse((agg.weighted / agg.sks).toStringAsFixed(2)));
        }
      }
      final totalSks = bestMk[npm]?.values
              .where((v) => v.bobot >= DosenThresholds.bobotLulusMin)
              .fold<int>(0, (s, v) => s + v.sks) ??
          0;
      out[npm] = _IpsSummary(ipsHistory: history, totalSks: totalSks);
    }
    return out;
  }

  static int _semesterFor(int tahunMasuk, PeriodeAkademik periode) {
    final startYear =
        int.tryParse(periode.tahunAkademik.split('/').first) ??
        DateTime.now().year;
    final offset = periode.semester.toUpperCase() == 'GENAP' ? 2 : 1;
    final s = (startYear - tahunMasuk) * 2 + offset;
    return s < 1 ? 1 : s;
  }

  @override
  Future<List<BimbinganEntry>> bimbingan(AppUser actor, {String? npm}) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return const [];
      final rows = await tx.execute(
        Sql.named('''
          SELECT b.id, b.id_mahasiswa, COALESCE(m.nama_lengkap, '-'),
                 b.id_dosen, b.id_periode_akademik, b.tanggal_konsultasi,
                 b.topik_bimbingan, b.catatan_dosen, b.solusi_rekomendasi,
                 b.status_verifikasi_krs, b.dibuat_pada
          FROM public.bimbingan_akademik b
          LEFT JOIN public.mahasiswa m ON m.npm = b.id_mahasiswa
          WHERE b.id_dosen = @nidn
            AND (@npm::text IS NULL OR b.id_mahasiswa = @npm)
          ORDER BY b.tanggal_konsultasi DESC, b.dibuat_pada DESC
        '''),
        parameters: {'nidn': nidn, 'npm': npm},
      );
      return rows.map(_mapBimbingan).toList();
    });
  }

  BimbinganEntry _mapBimbingan(ResultRow r) => BimbinganEntry(
    id: r[0]! as String,
    npm: r[1]! as String,
    namaMahasiswa: r[2]! as String,
    idDosen: r[3]! as String,
    idPeriodeAkademik: r[4]! as String,
    tanggalKonsultasi: _asDate(r[5]),
    topikBimbingan: r[6]! as String,
    catatanDosen: r[7]! as String,
    solusiRekomendasi: r[8] as String?,
    statusVerifikasiKrs: r[9] == true,
    dibuatPada: r[10] == null ? null : _asDate(r[10]),
  );

  @override
  Future<BimbinganEntry> catatBimbingan(
    AppUser actor,
    CatatBimbinganInput input,
  ) async {
    try {
      return await _asUser(actor, (tx) async {
        final nidn = await _currentNidn(tx);
        if (nidn == null) throw const ForbiddenException();
        final wali = await tx.execute(
          Sql.named('''
            SELECT m.nama_lengkap FROM public.mahasiswa m
            WHERE m.npm = @npm AND m.id_dosen_wali = @n
            LIMIT 1
          '''),
          parameters: {'npm': input.npm, 'n': nidn},
        );
        if (wali.isEmpty) {
          throw const ForbiddenException(
            'Anda bukan dosen wali mahasiswa ini.',
          );
        }
        final nama = (wali.first[0] as String?) ?? '-';
        final periode = await _dosenPeriode(tx, null);
        final tanggal = input.tanggalKonsultasi ?? DateTime.now();
        final inserted = await tx.execute(
          Sql.named('''
            INSERT INTO public.bimbingan_akademik
              (id_mahasiswa, id_dosen, id_periode_akademik,
               tanggal_konsultasi, topik_bimbingan, catatan_dosen,
               solusi_rekomendasi)
            VALUES
              (@npm, @nidn, @periode::uuid, @tanggal::date, @topik,
               @catatan, @solusi)
            RETURNING id, tanggal_konsultasi, dibuat_pada
          '''),
          parameters: {
            'npm': input.npm,
            'nidn': nidn,
            'periode': periode.id,
            'tanggal': _dateOnly(tanggal),
            'topik': input.topikBimbingan,
            'catatan': input.catatanDosen,
            'solusi': input.solusiRekomendasi,
          },
        );
        final r = inserted.first;
        final id = r[0]! as String;
        final topikSingkat = input.topikBimbingan.length > 120
            ? input.topikBimbingan.substring(0, 120)
            : input.topikBimbingan;
        await _audit(tx, actor.id, 'DOSEN_BUAT_BIMBINGAN', 'bimbingan_akademik', id, {
          'npm': input.npm,
          'topik': topikSingkat,
          'id_bimbingan': id,
        });
        return BimbinganEntry(
          id: id,
          npm: input.npm,
          namaMahasiswa: nama,
          idDosen: nidn,
          idPeriodeAkademik: periode.id,
          tanggalKonsultasi: _asDate(r[1]),
          topikBimbingan: input.topikBimbingan,
          catatanDosen: input.catatanDosen,
          solusiRekomendasi: input.solusiRekomendasi,
          statusVerifikasiKrs: false,
          dibuatPada: r[2] == null ? null : _asDate(r[2]),
        );
      });
    } on ServerException catch (e) {
      throw _mapError(e);
    }
  }

  // ----------------------------------------------------------- F6 pantauan

  @override
  Future<PantauanRaw> pantauanRaw(AppUser actor, {String? periodeId}) {
    return _asUser(actor, (tx) async {
      final nidn = await _currentNidn(tx);
      if (nidn == null) return const PantauanRaw();
      final periode = await _dosenPeriode(tx, periodeId);
      final hadirRows = await tx.execute(
        Sql.named('''
          SELECT v.id_kelas, kl.kode, v.npm, m.nama_lengkap,
                 v.hadir, v.izin, v.sakit, v.alpha, v.dispensasi,
                 v.total_pertemuan
          FROM public.v_rekap_presensi_mhs v
          JOIN public.kelas kl ON kl.id = v.id_kelas
          JOIN public.mahasiswa m ON m.npm = v.npm
          JOIN public.kelas_dosen kd
            ON kd.id_kelas = v.id_kelas AND kd.id_dosen = @nidn
          WHERE kl.id_periode_akademik = @periode::uuid
          ORDER BY kl.kode, m.nama_lengkap
        '''),
        parameters: {'nidn': nidn, 'periode': periode.id},
      );
      final kehadiran = hadirRows
          .map(
            (r) => PantauanKehadiranRow(
              kelasId: r[0]! as String,
              kodeKelas: r[1]! as String,
              npm: r[2]! as String,
              nama: r[3]! as String,
              hadir: _int(r[4]),
              izin: _int(r[5]),
              sakit: _int(r[6]),
              alpha: _int(r[7]),
              dispensasi: _int(r[8]),
              total: _int(r[9]),
            ),
          )
          .toList();
      final nilaiRows = await tx.execute(
        Sql.named('''
          SELECT k.id_kelas, kl.kode, mk.nama, k.id_mahasiswa,
                 m.nama_lengkap, n.huruf_nilai, COALESCE(n.sudah_final, false)
          FROM public.krs k
          JOIN public.kelas kl ON kl.id = k.id_kelas
          JOIN public.mata_kuliah mk ON mk.id = kl.id_mata_kuliah
          JOIN public.mahasiswa m ON m.npm = k.id_mahasiswa
          LEFT JOIN public.nilai n ON n.id_krs = k.id
          JOIN public.kelas_dosen kd
            ON kd.id_kelas = k.id_kelas AND kd.id_dosen = @nidn
          WHERE kl.id_periode_akademik = @periode::uuid
            AND k.status = 'AKTIF'
          ORDER BY kl.kode, m.nama_lengkap
        '''),
        parameters: {'nidn': nidn, 'periode': periode.id},
      );
      final nilai = nilaiRows
          .map(
            (r) => PantauanNilaiRow(
              kelasId: r[0]! as String,
              kodeKelas: r[1]! as String,
              namaMk: r[2]! as String,
              npm: r[3]! as String,
              nama: r[4]! as String,
              huruf: r[5] as String?,
              sudahFinal: r[6] == true,
            ),
          )
          .toList();
      final asuhan = await _readWaliAsuhan(tx, nidn, periode);
      return PantauanRaw(
        kehadiran: kehadiran,
        nilai: nilai,
        asuhan: asuhan,
      );
    });
  }

  // --------------------------------------------------------------- helpers

  Future<T> _asUser<T>(AppUser actor, Future<T> Function(TxSession tx) fn) {
    return _pool.runTx((tx) async {
      await tx.execute('SET LOCAL ROLE authenticated');
      await tx.execute(
        Sql.named("SELECT set_config('request.jwt.claim.sub', @sub, true)"),
        parameters: {'sub': actor.id},
      );
      return fn(tx);
    });
  }

  Future<String> _generateNpm(TxSession tx, CreateMahasiswaInput input) async {
    final prodi = await tx.execute(
      Sql.named('SELECT kode FROM public.program_studi WHERE id = @id'),
      parameters: {'id': input.idProgramStudi},
    );
    if (prodi.isEmpty) {
      throw const ValidationException('Program studi tidak ditemukan.');
    }
    final kode = prodi.first[0]! as String;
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
    final rows = await tx.execute(
      Sql.named('SELECT public.fn_next_npm(@prefix)'),
      parameters: {'prefix': prefix},
    );
    return rows.first[0]! as String;
  }

  Future<Mahasiswa?> _findMahasiswa(TxSession tx, String npm) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT npm, id_user, nama_lengkap, id_program_studi, tahun_masuk,
               jenis_kelamin, tanggal_lahir, status, id_dosen_wali, nik, nama_ibu_kandung
        FROM public.mahasiswa WHERE npm = @npm
      '''),
      parameters: {'npm': npm},
    );
    return rows.isEmpty ? null : _toMahasiswa(rows.first);
  }

  Future<Dosen?> _findDosen(TxSession tx, String nidn) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT nidn, id_user, nama_lengkap, id_program_studi, status,
               gelar_akademik, jenis_kelamin, tanggal_lahir
        FROM public.dosen WHERE nidn = @nidn
      '''),
      parameters: {'nidn': nidn},
    );
    return rows.isEmpty ? null : _toDosen(rows.first);
  }

  Future<void> _replaceRoles(
    TxSession tx,
    String userId,
    List<String> roles,
  ) async {
    await tx.execute(
      Sql.named('DELETE FROM public.user_role WHERE id_user = @id'),
      parameters: {'id': userId},
    );
    await tx.execute(
      Sql.named('''
        INSERT INTO public.user_role (id, id_user, id_role)
        SELECT gen_random_uuid(), @id, r.id FROM public.role r WHERE r.nama = ANY(@roles::text[])
        ON CONFLICT (id_user, id_role) DO NOTHING
      '''),
      parameters: {'id': userId, 'roles': roles},
    );
  }

  Future<void> _audit(
    TxSession tx,
    String actorId,
    String aksi,
    String entitas,
    String idEntitas,
    Map<String, Object?> metadata,
  ) async {
    await tx.execute(
      Sql.named('''
        INSERT INTO public.log_aktivitas (id_user, aksi, entitas, id_entitas, metadata)
        VALUES (@user, @aksi, @entitas, @id, @metadata::jsonb)
      '''),
      parameters: {
        'user': actorId,
        'aksi': aksi,
        'entitas': entitas,
        'id': idEntitas,
        'metadata': jsonEncode(metadata),
      },
    );
  }

  AppUser _toUser(ResultRow row) => AppUser(
    id: row[0]! as String,
    email: row[1]! as String,
    namaLengkap: row[2]! as String,
    telepon: row[3] as String?,
    urlAvatar: row[4] as String?,
    aktif: row[5]! as bool,
    roles: (row[6] as List?)?.cast<String>() ?? const [],
  );

  Mahasiswa _toMahasiswa(ResultRow r) => Mahasiswa(
    npm: r[0]! as String,
    idUser: r[1]! as String,
    namaLengkap: r[2]! as String,
    idProgramStudi: r[3]! as String,
    tahunMasuk: _int(r[4]),
    jenisKelamin: r[5]! as String,
    tanggalLahir: r[6] as DateTime?,
    status: r[7]! as String,
    idDosenWali: r[8] as String?,
    nik: r[9] as String?,
    namaIbuKandung: r[10] as String?,
  );

  Dosen _toDosen(ResultRow r) => Dosen(
    nidn: r[0]! as String,
    idUser: r[1]! as String,
    namaLengkap: r[2]! as String,
    idProgramStudi: r[3]! as String,
    status: r[4]! as String,
    gelarAkademik: r[5] as String?,
    jenisKelamin: r[6] as String?,
    tanggalLahir: r[7] as DateTime?,
  );

  static int _int(Object? value) => (value as num?)?.toInt() ?? 0;

  static double? _double(Object? value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  static DateTime _asDate(Object? value) {
    if (value is DateTime) return value;
    return DateTime.parse(value.toString());
  }

  static String _dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _time(Object? value) {
    if (value is Time) {
      return '${value.hour.toString().padLeft(2, '0')}:'
          '${value.minute.toString().padLeft(2, '0')}';
    }
    final text = value?.toString() ?? '';
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(text);
    return match == null
        ? text
        : '${match.group(1)!.padLeft(2, '0')}:${match.group(2)}';
  }

  static Exception _mapError(ServerException e) {
    if (e.code == '23505') return const ConflictException('Data sudah ada.');
    if (e.code == '42501') return const ForbiddenException();
    if (e.code == '23503' || e.code == '23514' || e.code == '22001') {
      return ValidationException(e.message);
    }
    return e;
  }
}

const _userSelect = '''
  SELECT u.id, u.email, u.nama_lengkap, u.telepon, u.url_avatar, u.aktif,
         COALESCE(array_agg(r.nama ORDER BY r.nama) FILTER (WHERE r.nama IS NOT NULL), '{}') AS roles
  FROM public."user" u
  LEFT JOIN public.user_role ur ON ur.id_user = u.id
  LEFT JOIN public.role r ON r.id = ur.id_role
''';

class _PertemuanBuilder {
  _PertemuanBuilder({
    required this.id,
    required this.kelasId,
    required this.pertemuanKe,
    required this.tanggal,
    required this.topik,
    required this.metode,
    required this.idDosenPengajar,
    required this.jamMulai,
    required this.jamSelesai,
  });

  final String id;
  final String kelasId;
  final int pertemuanKe;
  final DateTime tanggal;
  final String? topik;
  final String metode;
  final String? idDosenPengajar;
  final String? jamMulai;
  final String? jamSelesai;
  final List<RekapPresensiItem> rekap = [];

  PertemuanPresensi build() => PertemuanPresensi(
    id: id,
    kelasId: kelasId,
    pertemuanKe: pertemuanKe,
    tanggalPertemuan: tanggal,
    topik: topik,
    metode: metode,
    idDosenPengajar: idDosenPengajar,
    jamMulai: jamMulai,
    jamSelesai: jamSelesai,
    rekap: rekap,
  );
}

class _PlanBuilder {
  _PlanBuilder({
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

class _IpsAgg {
  double weighted = 0;
  int sks = 0;
}

class _IpsSummary {
  const _IpsSummary({required this.ipsHistory, required this.totalSks});
  final List<double> ipsHistory;
  final int totalSks;
  double? get ipsTerakhir => ipsHistory.isEmpty ? null : ipsHistory.last;
}
