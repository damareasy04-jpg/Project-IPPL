(() => {
    const config = window.KOMPAS_SUPABASE_CONFIG || {};
    const url = typeof config.url === 'string' ? config.url.trim() : '';
    const anonKey = typeof config.anonKey === 'string' ? config.anonKey.trim() : '';

    window.kompasSupabase = null;
    window.kompasBackend = Object.freeze({ isConfigured: false });

    function authErrorMessage(error, action) {
        const message = typeof error === 'string' ? error : typeof error?.message === 'string' ? error.message : '';
        const normalized = message.toLowerCase();
        const code = typeof error?.code === 'string' ? error.code.toLowerCase() : '';

        if (code === 'over_email_send_rate_limit' || normalized.includes('email rate limit exceeded')) {
            if (action === 'reset') {
                return 'Batas pengiriman email reset sementara tercapai. Jangan minta tautan berulang kali; tunggu sebelum mencoba lagi.';
            }
            return 'Batas pengiriman email sementara tercapai. Jangan daftar berulang kali. Periksa apakah akun sudah muncul di Authentication → Users, lalu tunggu atau minta Admin mengonfirmasi akun.';
        }
        if (code === 'email_not_confirmed' || normalized.includes('email not confirmed')) {
            return 'Email belum dikonfirmasi. Buka tautan terbaru di email. Profil aplikasi baru tersedia setelah konfirmasi berhasil. Jika email tidak masuk, minta Admin memeriksa pengiriman email. Jangan daftar ulang.';
        }
        if (normalized.includes('error sending confirmation email') || normalized.includes('failed to send confirmation email')) {
            return 'Supabase gagal mengirim email konfirmasi. Akun Auth mungkin menunggu konfirmasi, tetapi profil aplikasi belum dibuat. Jangan daftar ulang. Minta Admin memeriksa Authentication → Users dan pengaturan SMTP/email Supabase.';
        }
        if (normalized.includes('invalid login credentials') || normalized.includes('invalid credentials')) {
            return 'Email/NPM/NIP atau kata sandi tidak cocok.';
        }
        if (code === 'user_already_exists' || normalized.includes('already registered') || normalized.includes('already exists')) {
            return 'Email atau NPM/NIP sudah terdaftar. Coba masuk atau gunakan fitur lupa kata sandi.';
        }
        if (normalized.includes('database error saving new user') || normalized.includes('duplicate key')) {
            return 'Pendaftaran gagal saat menyiapkan profil. Pastikan NPM/NIP belum digunakan. Jika masih gagal, hubungi Admin.';
        }
        if (Number(error?.status) === 429 || code.includes('rate_limit') || normalized.includes('too many requests')) {
            return 'Terlalu banyak percobaan dalam waktu singkat. Tunggu beberapa saat sebelum mencoba lagi.';
        }
        if (normalized.includes('failed to fetch') || normalized.includes('failed to send a request') || normalized.includes('network request failed')) {
            if (action === 'signup') {
                return 'Koneksi ke layanan verifikasi Supabase terputus. Status pengiriman email belum diketahui; jangan ulangi pendaftaran berkali-kali. Periksa log Edge Function start-user-registration.';
            }
            return 'Tidak dapat terhubung ke layanan login. Periksa koneksi internet lalu coba lagi.';
        }

        if (message) return message;
        if (action === 'signup') return 'Pendaftaran gagal. Coba lagi nanti.';
        if (action === 'reset') return 'Permintaan reset kata sandi gagal. Coba lagi nanti.';
        return 'Login gagal. Coba lagi nanti.';
    }

    async function edgeFunctionErrorMessage(error, action) {
        const response = error?.context;
        if (response && typeof response.clone === 'function') {
            let payload;
            try {
                payload = await response.clone().json();
            } catch (parseError) {
                if (!(parseError instanceof SyntaxError)) throw parseError;
            }
            if (typeof payload?.error === 'string') {
                return authErrorMessage({ ...payload, message: payload.error }, action);
            }
        }
        return authErrorMessage(error, action);
    }

    if (!url && !anonKey) {
        console.info('Supabase belum dikonfigurasi; aplikasi tetap berjalan dengan penyimpanan lokal.');
        return;
    }

    if (!url || !anonKey) {
        throw new Error('Konfigurasi Supabase belum lengkap. Isi url dan anonKey di src/js/config/supabase-config.js.');
    }

    if (!window.supabase?.createClient) {
        throw new Error('Supabase JS gagal dimuat. Periksa koneksi internet atau CDN.');
    }

    const client = window.supabase.createClient(url, anonKey, {
        auth: {
            autoRefreshToken: true,
            detectSessionInUrl: true,
            persistSession: true
        }
    });
    window.kompasSupabase = client;

    const profileToUser = profile => ({
        ...(profile.details || {}),
        id: profile.id,
        nim: profile.nim,
        name: profile.name,
        email: profile.email,
        role: profile.role,
        status: profile.status,
        prodi: profile.program_study,
        hp: profile.phone,
        bekuSampai: profile.suspended_until || '',
        password: ''
    });

    async function getProfile() {
        const { data: sessionData, error: sessionError } = await client.auth.getSession();
        if (sessionError) throw new Error(sessionError.message);
        if (!sessionData.session) return null;

        const { data: authData, error: authError } = await client.auth.getUser();
        if (authError) throw new Error(authError.message);
        if (!authData.user) return null;

        const { data, error } = await client
            .from('profiles')
            .select('id, nim, name, email, role, status, program_study, phone, suspended_until, details, created_at')
            .eq('id', authData.user.id)
            .single();
        if (error) throw new Error(`Profil Supabase gagal dimuat: ${error.message}`);
        return profileToUser(data);
    }

    async function signIn(identifier, password) {
        const value = identifier.trim();
        if (value.includes('@')) {
            const { error } = await client.auth.signInWithPassword({
                email: value.toLowerCase(),
                password
            });
            if (error) throw new Error(authErrorMessage(error, 'login'));
        } else {
            const { data, error } = await client.functions.invoke('login-by-identifier', {
                body: { identifier: value, password }
            });
            if (error) throw new Error(await edgeFunctionErrorMessage(error, 'login'));
            if (data?.error) throw new Error(authErrorMessage(data, 'login'));
            if (!data?.access_token || !data?.refresh_token) {
                throw new Error('Layanan login tidak mengembalikan sesi yang valid.');
            }

            const { error: sessionError } = await client.auth.setSession({
                access_token: data.access_token,
                refresh_token: data.refresh_token
            });
            if (sessionError) throw new Error(authErrorMessage(sessionError, 'login'));
        }

        const profile = await getProfile();
        if (!profile) throw new Error('Profil akun tidak ditemukan di database.');
        return profile;
    }

    async function startRegistration({ name, nim, email, programStudy }) {
        const { data, error } = await client.functions.invoke('start-user-registration', {
            body: {
                name: name.trim(),
                nim: nim.trim(),
                email: email.trim().toLowerCase(),
                programStudy
            }
        });
        if (error) throw new Error(await edgeFunctionErrorMessage(error, 'signup'));
        if (data?.error) throw new Error(authErrorMessage(data, 'signup'));
        if (data?.sent !== true || typeof data.message !== 'string') {
            throw new Error('Layanan verifikasi tidak mengonfirmasi pengiriman email. Akun belum dibuat.');
        }
        return { message: data.message };
    }

    async function completeRegistration(token, password) {
        const { data, error } = await client.functions.invoke('complete-user-registration', {
            body: { token, password }
        });
        if (error) throw new Error(await edgeFunctionErrorMessage(error, 'signup'));
        if (data?.error) throw new Error(authErrorMessage(data, 'signup'));
        if (data?.completed !== true) {
            throw new Error('Layanan tidak mengonfirmasi pembuatan akun. Coba lagi atau hubungi Admin.');
        }
    }

    async function resetPassword(email) {
        const { error } = await client.auth.resetPasswordForEmail(email.trim().toLowerCase(), {
            redirectTo: `${window.location.origin}${window.location.pathname}`
        });
        if (error) throw new Error(authErrorMessage(error, 'reset'));
    }

    async function changePassword(password) {
        const { error } = await client.auth.updateUser({ password });
        if (error) throw new Error(error.message);
    }

    async function loadAssets(localAssets = [], seedIfEmpty = false, includeDeleted = false) {
        let query = client.from('assets').select('*').order('id');
        if (!includeDeleted) query = query.eq('is_deleted', false);
        const { data, error } = await query;
        if (error) throw new Error(`Data aset gagal dimuat: ${error.message}`);

        let rows = data;
        if (rows.length === 0 && seedIfEmpty) {
            const seedRows = localAssets.map(asset => ({
                id: asset.id,
                name: asset.name,
                category: asset.kategori || asset.category || '',
                location: asset.lokasi || asset.location || '',
                total: Number(asset.total) || 0,
                damaged: Number(asset.rusak) || 0,
                lost: Number(asset.hilang) || 0,
                price: Number(asset.harga ?? asset.price) || 0,
                status: asset.status || 'Tersedia',
                details: asset
            }));
            if (seedRows.length) {
                const { data: inserted, error: insertError } = await client
                    .from('assets')
                    .insert(seedRows)
                    .select('*');
                if (insertError) throw new Error(`Data awal aset gagal disalin: ${insertError.message}`);
                rows = inserted;
            }
        }

        return rows.map(asset => ({
            ...(asset.details || {}),
            id: asset.id,
            name: asset.name,
            kategori: asset.category,
            lokasi: asset.location,
            total: asset.total,
            rusak: asset.damaged,
            hilang: asset.lost,
            harga: Number(asset.price),
            status: asset.status,
            dihapus: asset.is_deleted
        }));
    }

    async function loadLoans() {
        const { data: requests, error: requestError } = await client
            .from('loan_requests')
            .select('*, loan_items(*), return_requests(*, return_items(*))')
            .order('created_at', { ascending: false });
        if (requestError) throw new Error(`Pengajuan peminjaman gagal dimuat: ${requestError.message}`);
        if (!requests.length) return [];

        const borrowerIds = [...new Set(requests.map(request => request.borrower_id))];
        const { data: profiles, error: profilesError } = await client
            .from('profiles')
            .select('id, nim, name')
            .in('id', borrowerIds);
        if (profilesError) throw new Error(`Data peminjam gagal dimuat: ${profilesError.message}`);
        const profilesById = new Map(profiles.map(profile => [profile.id, profile]));

        const loans = requests.map(request => {
            const borrower = profilesById.get(request.borrower_id);
            const pendingReturnItems = (request.return_requests || [])
                .filter(returnRequest => returnRequest.status === 'Menunggu Cek')
                .flatMap(returnRequest => returnRequest.return_items || []);
            return {
                id: request.reference_code,
                remoteId: request.id,
                nim: borrower?.nim || '',
                nama: borrower?.name || 'Pengguna',
                tipe: 'Individu',
                items: (request.loan_items || []).map(item => ({
                    remoteId: item.id,
                    toolId: item.asset_id,
                    nama: item.name_snapshot,
                    qty: item.quantity,
                    returnedQty: item.returned_quantity,
                    returnHistory: item.return_history || [],
                    returnRequestedQty: pendingReturnItems
                        .filter(returnItem => returnItem.loan_item_id === item.id)
                        .reduce((sum, returnItem) => sum + Number(returnItem.quantity || 0), 0),
                    returnRequestItemId: pendingReturnItems.find(returnItem => returnItem.loan_item_id === item.id)?.id || ''
                })),
                tujuanJenis: request.purpose_type,
                tujuan: request.purpose,
                tglAmbil: request.pickup_date,
                jamAmbil: String(request.pickup_time).slice(0, 5),
                tglKembali: request.due_date,
                jamKembali: String(request.due_time).slice(0, 5),
                surat: request.attachment_path || '',
                status: request.status,
                alasan: request.rejection_reason || '',
                kode: request.pickup_code || '',
                createdAt: request.created_at,
                out: request.details?.out || null,
                buktiFoto: request.details?.buktiFoto || '',
                dikembalikan: request.details?.dikembalikan || '',
                remind: Boolean(request.details?.remind),
                pengembalianDiajukan: (request.return_requests || []).some(returnRequest =>
                    returnRequest.status === 'Menunggu Cek'),
                return_requests: (request.return_requests || []).map(returnRequest => ({
                    ...returnRequest,
                    remoteId: returnRequest.id,
                    return_items: (returnRequest.return_items || []).map(returnItem => ({
                        ...returnItem,
                        remoteId: returnItem.id
                    }))
                })),
                riwayat: request.details?.riwayat || []
            };
        });
        return Promise.all(loans.map(async (loan, index) => {
            const path = requests[index].attachment_path;
            if (!path) return loan;
            const { data, error } = await client.storage
                .from('loan-attachments')
                .createSignedUrl(path, 300);
            if (error) throw new Error(`Lampiran ${loan.id} gagal dimuat: ${error.message}`);
            return { ...loan, attachmentUrl: data.signedUrl };
        }));
    }

    async function getCurrentUser() {
        const { data, error } = await client.auth.getUser();
        if (error) throw new Error(error.message);
        if (!data.user) throw new Error('Silakan masuk terlebih dahulu.');
        return data.user;
    }

    async function loadProfiles() {
        const { data, error } = await client
            .from('profiles')
            .select('id, nim, name, email, role, status, program_study, phone, suspended_until, details, created_at')
            .order('name');
        if (error) throw new Error(`Data pengguna gagal dimuat: ${error.message}`);
        return data.map(profile => ({
            ...profileToUser(profile),
            createdAt: profile.created_at
        }));
    }

    async function loadBookings() {
        const { data, error } = await client
            .from('bookings')
            .select('*')
            .order('created_at', { ascending: false });
        if (error) throw new Error(`Data booking gagal dimuat: ${error.message}`);
        if (!data.length) return [];

        const borrowerIds = [...new Set(data.map(booking => booking.borrower_id))];
        const { data: profiles, error: profileError } = await client
            .from('profiles')
            .select('id, nim, name')
            .in('id', borrowerIds);
        if (profileError) throw new Error(`Data pemesan booking gagal dimuat: ${profileError.message}`);
        const profilesById = new Map(profiles.map(profile => [profile.id, profile]));
        return data.map(booking => ({
            ...(booking.details || {}),
            details: booking.details || {},
            id: booking.reference_code,
            remoteId: booking.id,
            nim: profilesById.get(booking.borrower_id)?.nim || '',
            nama: profilesById.get(booking.borrower_id)?.name || 'Pengguna',
            ruang: booking.room_name,
            tglMulai: booking.start_date,
            tglSelesai: booking.end_date,
            jamMulai: String(booking.start_time).slice(0, 5),
            jamSelesai: String(booking.end_time).slice(0, 5),
            peserta: booking.participants,
            pj: booking.person_in_charge,
            kontak: booking.contact,
            tujuan: booking.purpose,
            status: booking.status,
            alasan: booking.rejection_reason || '',
            createdAt: booking.created_at
        }));
    }

    async function loadFines() {
        const { data, error } = await client
            .from('fines')
            .select('*, fine_payments(*)')
            .order('created_at', { ascending: false });
        if (error) throw new Error(`Data denda gagal dimuat: ${error.message}`);
        if (!data.length) return [];

        const borrowerIds = [...new Set(data.map(fine => fine.borrower_id))];
        const loanIds = [...new Set(data.map(fine => fine.loan_id))];
        const [profileResult, loanResult] = await Promise.all([
            client.from('profiles').select('id, nim, name').in('id', borrowerIds),
            client.from('loan_requests').select('id, reference_code, loan_items(name_snapshot, quantity)').in('id', loanIds)
        ]);
        if (profileResult.error) throw new Error(`Data pemilik denda gagal dimuat: ${profileResult.error.message}`);
        if (loanResult.error) throw new Error(`Data peminjaman denda gagal dimuat: ${loanResult.error.message}`);
        const profilesById = new Map(profileResult.data.map(profile => [profile.id, profile]));
        const loansById = new Map(loanResult.data.map(loan => [loan.id, loan]));

        return Promise.all(data.map(async fine => {
            const details = fine.details || {};
            const payment = (fine.fine_payments || []).slice().sort((a, b) =>
                String(b.created_at).localeCompare(String(a.created_at)))[0];
            let proofUrl = '';
            if (payment?.proof_path) {
                const { data: signed, error: signedError } = await client.storage
                    .from('payment-proofs')
                    .createSignedUrl(payment.proof_path, 300);
                if (signedError) throw new Error(`Bukti pembayaran ${fine.reference_code} gagal dimuat: ${signedError.message}`);
                proofUrl = signed.signedUrl;
            }
            const profile = profilesById.get(fine.borrower_id);
            const loan = loansById.get(fine.loan_id);
            return {
                ...details,
                details,
                id: fine.reference_code,
                remoteId: fine.id,
                paymentId: payment?.id || '',
                nim: profile?.nim || '',
                nama: profile?.name || 'Pengguna',
                loanId: loan?.reference_code || '',
                alat: details.alat || (loan?.loan_items || []).map(item => item.name_snapshot).join(', '),
                qty: details.qty || (loan?.loan_items || []).reduce((sum, item) => sum + item.quantity, 0),
                qtyAktif: details.qtyAktif ?? 0,
                frozenNominal: Number(details.frozenNominal || 0),
                hari: Number(details.hari || 0),
                nominal: Number(fine.amount),
                jatuhTempo: fine.due_date || '',
                status: fine.status,
                metode: payment?.method || details.metode || '',
                bukti: proofUrl || '',
                proofPath: payment?.proof_path || '',
                catatan: payment?.rejection_reason || details.catatan || '',
                dibayarAt: payment?.created_at || details.dibayarAt || '',
                createdAt: fine.created_at
            };
        }));
    }

    async function loadIssueReports() {
        const { data, error } = await client
            .from('issue_reports')
            .select('*')
            .order('created_at', { ascending: false });
        if (error) throw new Error(`Laporan kendala gagal dimuat: ${error.message}`);
        if (!data.length) return [];

        const borrowerIds = [...new Set(data.map(issue => issue.borrower_id))];
        const assetIds = [...new Set(data.map(issue => issue.asset_id))];
        const [profileResult, assetResult] = await Promise.all([
            client.from('profiles').select('id, nim, name').in('id', borrowerIds),
            client.from('assets').select('id, name').in('id', assetIds)
        ]);
        if (profileResult.error) throw new Error(`Data pelapor gagal dimuat: ${profileResult.error.message}`);
        if (assetResult.error) throw new Error(`Data aset laporan gagal dimuat: ${assetResult.error.message}`);
        const profilesById = new Map(profileResult.data.map(profile => [profile.id, profile]));
        const assetsById = new Map(assetResult.data.map(asset => [asset.id, asset]));

        return Promise.all(data.map(async issue => {
            const details = issue.details || {};
            let photoUrl = '';
            if (issue.photo_path) {
                const { data: signed, error: signedError } = await client.storage
                    .from('issue-attachments')
                    .createSignedUrl(issue.photo_path, 300);
                if (signedError) throw new Error(`Foto laporan ${issue.reference_code} gagal dimuat: ${signedError.message}`);
                photoUrl = signed.signedUrl;
            }
            const profile = profilesById.get(issue.borrower_id);
            const asset = assetsById.get(issue.asset_id);
            return {
                ...details,
                id: issue.reference_code,
                remoteId: issue.id,
                nim: profile?.nim || '',
                nama: profile?.name || 'Pengguna',
                toolId: issue.asset_id,
                toolName: asset?.name || issue.asset_id,
                jenis: issue.issue_type,
                ditemukan: issue.discovered,
                tingkat: issue.severity,
                tgl: issue.incident_date,
                jumlah: issue.quantity,
                deskripsi: issue.description,
                foto: photoUrl,
                photoPath: issue.photo_path || '',
                tahap: ['Dilaporkan', 'Ditinjau Admin', 'Dalam Perbaikan', 'Selesai'].indexOf(issue.status),
                applied: issue.applied,
                jumlahDipulihkan: issue.resolved_quantity,
                biaya: Number(issue.repair_cost),
                status: issue.status,
                createdAt: issue.created_at
            };
        }));
    }

    async function loadAnnouncements() {
        const { data, error } = await client.from('announcements').select('*').order('created_at', { ascending: false });
        if (error) throw new Error(`Pengumuman gagal dimuat: ${error.message}`);
        return data.map(item => ({
            id: item.id,
            judul: item.title,
            isi: item.body,
            tgl: item.created_at.slice(0, 10)
        }));
    }

    async function loadProcurement() {
        const { data, error } = await client.from('procurement_requests').select('*').order('created_at', { ascending: false });
        if (error) throw new Error(`Usulan pengadaan gagal dimuat: ${error.message}`);
        return data.map(item => ({
            ...(item.details || {}),
            id: item.reference_code,
            remoteId: item.id,
            item: item.item,
            pengusul: item.proposer,
            estimasi: Number(item.estimated_amount),
            realisasi: Number(item.realized_amount),
            status: item.status,
            createdAt: item.created_at
        }));
    }

    async function loadAuditEvents() {
        const { data, error } = await client.from('audit_events').select('*')
            .order('created_at', { ascending: false }).limit(300);
        if (error) throw new Error(`Log audit gagal dimuat: ${error.message}`);
        const actorIds = [...new Set(data.map(event => event.actor_id).filter(Boolean))];
        const { data: profiles, error: profileError } = actorIds.length
            ? await client.from('profiles').select('id, name').in('id', actorIds)
            : { data: [], error: null };
        if (profileError) throw new Error(`Nama pengguna audit gagal dimuat: ${profileError.message}`);
        const profilesById = new Map((profiles || []).map(profile => [profile.id, profile.name]));
        return data.map(event => ({
            t: event.created_at,
            user: profilesById.get(event.actor_id) || 'Sistem',
            aksi: `${event.action} ${event.table_name}${event.record_id ? ` ${event.record_id}` : ''}`
        }));
    }

    async function loadNotifications() {
        const { data, error } = await client
            .from('notifications')
            .select('*')
            .order('created_at', { ascending: false })
            .limit(300);
        if (error) throw new Error(`Notifikasi gagal dimuat: ${error.message}`);
        const currentUser = await getCurrentUser();
        const { data: profile, error: profileError } = await client
            .from('profiles')
            .select('nim')
            .eq('id', currentUser.id)
            .single();
        if (profileError) throw new Error(`Profil notifikasi gagal dimuat: ${profileError.message}`);
        return data.map(notification => ({
            ...(notification.data || {}),
            id: notification.id,
            remoteId: notification.id,
            t: notification.created_at,
            read: Boolean(notification.read_at),
            untuk: notification.recipient_role === 'Admin' ? 'ADMIN' : profile.nim,
            title: notification.title,
            desc: notification.description,
            view: notification.view_key,
            icon: notification.data?.icon || 'fa-bell',
            style: notification.data?.style || 'text-sky-600 bg-sky-50'
        }));
    }

    async function loadAppConfig() {
        const [policyResult, roomResult] = await Promise.all([
            client.from('app_policies').select('config').eq('id', 1).single(),
            client.from('rooms').select('*').order('name')
        ]);
        if (policyResult.error) throw new Error(`Kebijakan aplikasi gagal dimuat: ${policyResult.error.message}`);
        if (roomResult.error) throw new Error(`Daftar ruangan gagal dimuat: ${roomResult.error.message}`);
        const rooms = roomResult.data.map(room => ({
            name: room.name,
            capacity: room.capacity,
            isActive: room.is_active,
            ...(room.details || {})
        }));
        const config = policyResult.data.config || {};
        return {
            rooms,
            settings: config.settings || {},
            policy: {
                ...config,
                libur: Array.isArray(config.libur) ? config.libur.join('\n') : (config.libur || ''),
                kapasitas: Object.fromEntries(rooms.filter(room => room.isActive).map(room => [room.name, room.capacity]))
            }
        };
    }

    async function loadCloudData(isAdmin = false) {
        if (isAdmin) {
            const { error } = await client.rpc('refresh_overdue_loans');
            if (error) throw new Error(`Denda berjalan gagal diperbarui: ${error.message}`);
        }
        const [assets, loans, bookings, fines, laporan, notifications, config, pengumuman, procurement, logs] = await Promise.all([
            loadAssets([], false, isAdmin),
            loadLoans(),
            loadBookings(),
            loadFines(),
            loadIssueReports(),
            loadNotifications(),
            loadAppConfig(),
            loadAnnouncements(),
            isAdmin ? loadProcurement() : Promise.resolve([]),
            isAdmin ? loadAuditEvents() : Promise.resolve([])
        ]);
        const users = isAdmin ? await loadProfiles() : [];
        return { assets, loans, bookings, fines, laporan, notifications, users, pengumuman, procurement, logs, ...config };
    }

    async function saveAsset(asset) {
        const { error } = await client.from('assets').upsert({
            id: asset.id,
            name: asset.name,
            category: asset.kategori || '',
            location: asset.lokasi || '',
            total: Number(asset.total) || 0,
            damaged: Number(asset.rusak) || 0,
            lost: Number(asset.hilang) || 0,
            price: Number(asset.harga) || 0,
            status: asset.status || 'Tersedia',
            details: asset,
            is_deleted: Boolean(asset.dihapus)
        });
        if (error) throw new Error(`Aset gagal disimpan: ${error.message}`);
    }

    async function saveProfile(profile) {
        if (!profile.id) throw new Error('Profil belum memiliki ID Supabase.');
        const { data, error } = await client.from('profiles').update({
            nim: profile.nim,
            name: profile.name,
            email: String(profile.email || '').trim().toLowerCase(),
            role: profile.role,
            status: profile.status,
            program_study: profile.prodi || '',
            phone: profile.hp || '',
            suspended_until: profile.bekuSampai || null,
            details: {
                ...(profile.details || {}),
                ...(profile.createdAt ? { createdAt: profile.createdAt } : {})
            }
        }).eq('id', profile.id).select('id').maybeSingle();
        if (error) throw new Error(`Profil gagal disimpan: ${error.message}`);
        if (!data) throw new Error('Profil tidak ditemukan atau tidak memiliki izin untuk diubah.');
    }

    async function createBooking(booking) {
        const currentUser = await getCurrentUser();
        const { data, error } = await client.from('bookings').insert({
            borrower_id: currentUser.id,
            room_name: booking.ruang,
            start_date: booking.tglMulai,
            end_date: booking.tglSelesai,
            start_time: booking.jamMulai,
            end_time: booking.jamSelesai,
            participants: booking.peserta,
            person_in_charge: booking.pj,
            contact: booking.kontak,
            purpose: booking.tujuan,
            details: {}
        }).select('reference_code').single();
        if (error) throw new Error(`Booking gagal dikirim: ${error.message}`);
        return data.reference_code;
    }

    async function updateBooking(referenceCode, updates, expectedStatus) {
        const currentUser = await getCurrentUser();
        const profile = await getProfile();
        const isAdmin = profile?.role === 'Admin';
        const payload = {
            status: updates.status,
            rejection_reason: updates.rejection_reason || null,
            details: updates.details || {}
        };
        if (isAdmin && updates.status !== 'Dibatalkan') {
            payload.reviewed_by = currentUser.id;
            payload.reviewed_at = new Date().toISOString();
        }
        let query = client.from('bookings').update(payload).eq('reference_code', referenceCode);
        if (expectedStatus) query = query.eq('status', expectedStatus);
        const { data, error } = await query.select('reference_code').maybeSingle();
        if (error) throw new Error(`Perubahan booking gagal disimpan: ${error.message}`);
        if (!data) throw new Error('Booking tidak ditemukan atau statusnya sudah berubah.');
    }

    async function requestReturn(loan, items, note = '') {
        if (!loan.remoteId) throw new Error('ID peminjaman Supabase tidak ditemukan.');
        const { data, error } = await client.rpc('create_return_request', {
            p_loan_id: loan.remoteId,
            p_items: items.map(item => ({
                loan_item_id: item.remoteId,
                quantity: item.quantity
            })),
            p_note: note
        });
        if (error) throw new Error(error.message);
        return data;
    }

    async function reviewReturn(loan, decisions, note = '') {
        const pending = (loan.return_requests || []).find(request => request.status === 'Menunggu Cek');
        if (!pending?.remoteId) throw new Error('Pengajuan pengembalian Supabase tidak ditemukan.');
        const { error } = await client.rpc('review_return_request', {
            p_return_request_id: pending.remoteId,
            p_decisions: decisions.map(decision => ({
                return_item_id: decision.remoteId,
                quantity: decision.quantity,
                condition: decision.condition,
                note: decision.note || ''
            })),
            p_note: note
        });
        if (error) throw new Error(error.message);
    }

    async function uploadImageData(bucket, dataUrl) {
        if (typeof dataUrl !== 'string') throw new Error('Data gambar tidak valid.');
        const match = dataUrl.match(/^data:(image\/(?:jpeg|png|webp));base64,([A-Za-z0-9+/=]+)$/);
        if (!match) throw new Error('File harus berupa JPG, PNG, atau WEBP.');
        const bytes = Uint8Array.from(atob(match[2]), char => char.charCodeAt(0));
        if (bytes.byteLength > 5 * 1024 * 1024) throw new Error('Ukuran gambar maksimal 5 MB.');
        const currentUser = await getCurrentUser();
        const extension = match[1] === 'image/jpeg' ? 'jpg' : match[1].slice(6);
        const path = `${currentUser.id}/${crypto.randomUUID()}.${extension}`;
        const { error } = await client.storage.from(bucket).upload(path, new Blob([bytes], { type: match[1] }), {
            contentType: match[1],
            upsert: false
        });
        if (error) throw new Error(`Gambar gagal diunggah: ${error.message}`);
        return path;
    }

    async function createFinePayment(fine, method, proofPath) {
        if (!fine.remoteId) throw new Error('ID denda Supabase tidak ditemukan.');
        const { data, error } = await client.rpc('submit_fine_payment', {
            p_fine_id: fine.remoteId,
            p_method: method,
            p_proof_path: proofPath || null
        });
        if (error) throw new Error(error.message);
        return data;
    }

    async function reviewFinePayment(fine, decision, reason = '') {
        if (!fine.paymentId) throw new Error('Pembayaran Supabase tidak ditemukan.');
        const { error } = await client.rpc('review_fine_payment', {
            p_payment_id: fine.paymentId,
            p_decision: decision,
            p_reason: reason
        });
        if (error) throw new Error(error.message);
    }

    async function settleFineCash(fine) {
        if (!fine.remoteId) throw new Error('ID denda Supabase tidak ditemukan.');
        const { error } = await client.rpc('settle_fine_cash', { p_fine_id: fine.remoteId });
        if (error) throw new Error(error.message);
    }

    async function updateFine(fine, updates) {
        if (!fine.remoteId) throw new Error('ID denda Supabase tidak ditemukan.');
        const { data, error } = await client.from('fines').update({
            status: updates.status,
            details: { ...(fine.details || {}), ...updates.details }
        }).eq('id', fine.remoteId).eq('status', fine.status).select('id').maybeSingle();
        if (error) throw new Error(`Status denda gagal diperbarui: ${error.message}`);
        if (!data) throw new Error('Status denda sudah berubah. Muat ulang data sebelum mencoba kembali.');
    }

    async function createIssueReport(issue, photoPath) {
        const { data, error } = await client.rpc('create_issue_report', {
            p_asset_id: issue.toolId,
            p_issue_type: issue.jenis,
            p_discovered: issue.ditemukan,
            p_severity: issue.tingkat,
            p_incident_date: issue.tgl,
            p_quantity: issue.jumlah,
            p_description: issue.deskripsi,
            p_photo_path: photoPath || null
        });
        if (error) throw new Error(error.message);
        return data?.[0] || null;
    }

    async function advanceIssue(issue, nextStage, payload) {
        if (!issue.remoteId) throw new Error('ID laporan Supabase tidak ditemukan.');
        const { error } = await client.rpc('advance_issue_report', {
            p_report_id: issue.remoteId,
            p_next_stage: nextStage,
            p_payload: payload
        });
        if (error) throw new Error(error.message);
    }

    async function markNotificationsRead(notifications) {
        const ids = notifications.filter(notification => notification.remoteId && !notification.read)
            .map(notification => notification.remoteId);
        if (!ids.length) return;
        const { error } = await client.from('notifications')
            .update({ read_at: new Date().toISOString() })
            .in('id', ids);
        if (error) throw new Error(`Status notifikasi gagal diperbarui: ${error.message}`);
    }

    async function deleteImage(bucket, path) {
        const { error } = await client.storage.from(bucket).remove([path]);
        if (error) throw new Error(error.message);
    }

    async function inviteProfile(profile) {
        const { data, error } = await client.functions.invoke('admin-invite-user', {
            body: {
                name: profile.name,
                nim: profile.nim,
                email: profile.email,
                programStudy: profile.prodi || '',
                role: profile.role,
                status: profile.status
            }
        });
        if (error) throw new Error(error.message);
        if (data?.error) throw new Error(data.error);
        return data;
    }

    async function deleteProfile() {
        throw new Error('Akun Auth tidak dapat dihapus dari browser. Nonaktifkan akun agar riwayat tetap utuh.');
    }

    async function saveAppPolicy(policy) {
        const { data: user, error: userError } = await client.auth.getUser();
        if (userError) throw new Error(userError.message);
        const { error } = await client.from('app_policies').upsert({
            id: 1,
            config: { ...policy, libur: (policy.libur || '').split('\n').map(line => line.trim()).filter(Boolean) },
            updated_by: user.user?.id || null
        });
        if (error) throw new Error(`Kebijakan gagal disimpan: ${error.message}`);
    }

    async function saveAppSettings(settings) {
        const { data: current, error: readError } = await client.from('app_policies')
            .select('config').eq('id', 1).single();
        if (readError) throw new Error(`Pengaturan aplikasi gagal dimuat: ${readError.message}`);
        const { data: user, error: userError } = await client.auth.getUser();
        if (userError) throw new Error(userError.message);
        const config = current.config || {};
        const { error } = await client.from('app_policies').update({
            config: {
                ...config,
                settings: {
                    ...(config.settings || {}),
                    lembaga: settings.lembaga,
                    kopSurat: settings.kopSurat,
                    minPassword: settings.minPassword
                }
            },
            updated_by: user.user?.id || null
        }).eq('id', 1);
        if (error) throw new Error(`Pengaturan aplikasi gagal disimpan: ${error.message}`);
    }

    async function createAnnouncement(announcement) {
        const { data, error } = await client.from('announcements').insert({
            title: announcement.judul,
            body: announcement.isi
        }).select('id').single();
        if (error) throw new Error(`Pengumuman gagal diterbitkan: ${error.message}`);
        return data.id;
    }

    async function deleteAnnouncement(id) {
        const { error } = await client.from('announcements').delete().eq('id', id);
        if (error) throw new Error(`Pengumuman gagal dihapus: ${error.message}`);
    }

    async function createProcurement(proposal) {
        const { data, error } = await client.from('procurement_requests').insert({
            item: proposal.item,
            proposer: proposal.pengusul,
            estimated_amount: proposal.estimasi,
            realized_amount: 0,
            status: 'Diusulkan'
        }).select('reference_code').single();
        if (error) throw new Error(`Usulan pengadaan gagal disimpan: ${error.message}`);
        return data.reference_code;
    }

    async function updateProcurement(proposal, updates) {
        if (!proposal.remoteId) throw new Error('ID usulan Supabase tidak ditemukan.');
        const { data, error } = await client.from('procurement_requests').update({
            status: updates.status,
            realized_amount: updates.realisasi ?? proposal.realisasi
        }).eq('id', proposal.remoteId).eq('status', proposal.status)
            .select('reference_code').maybeSingle();
        if (error) throw new Error(`Usulan pengadaan gagal diperbarui: ${error.message}`);
        if (!data) throw new Error('Status usulan sudah berubah. Muat ulang data sebelum mencoba kembali.');
    }

    async function saveRoom(room) {
        const { error } = await client.from('rooms').upsert({
            name: room.name,
            capacity: Number(room.capacity),
            is_active: room.isActive !== false,
            details: room.details || {}
        });
        if (error) throw new Error(`Ruangan gagal disimpan: ${error.message}`);
    }

    async function uploadLoanAttachment(file) {
        if (!file) return null;
        const allowedTypes = new Set([
            'application/pdf',
            'application/msword',
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'image/jpeg',
            'image/png'
        ]);
        if (!allowedTypes.has(file.type)) {
            throw new Error('Lampiran harus berupa PDF, DOC, DOCX, JPG, atau PNG.');
        }
        if (file.size > 5 * 1024 * 1024) throw new Error('Ukuran lampiran maksimal 5 MB.');

        const { data: authData, error: authError } = await client.auth.getUser();
        if (authError) throw new Error(authError.message);
        if (!authData.user) throw new Error('Silakan masuk terlebih dahulu.');

        const safeName = file.name.replace(/[^\w.-]/g, '_');
        const path = `${authData.user.id}/${crypto.randomUUID()}-${safeName}`;
        const { error } = await client.storage.from('loan-attachments').upload(path, file, {
            contentType: file.type,
            upsert: false
        });
        if (error) throw new Error(`Lampiran gagal diunggah: ${error.message}`);
        return path;
    }

    async function deleteLoanAttachment(path) {
        const { error } = await client.storage.from('loan-attachments').remove([path]);
        if (error) throw new Error(error.message);
    }

    async function createLoanRequest(request) {
        const { data, error } = await client.rpc('create_loan_request', {
            p_purpose_type: request.tujuanJenis,
            p_purpose: request.tujuan,
            p_pickup_date: request.tglAmbil,
            p_pickup_time: request.jamAmbil,
            p_due_date: request.tglKembali,
            p_due_time: request.jamKembali,
            p_items: request.items.map(item => ({
                asset_id: item.toolId,
                quantity: item.qty
            })),
            p_attachment_path: request.attachmentPath || null
        });
        if (error) throw new Error(error.message);
        return data?.[0] || null;
    }

    async function updateLoan(referenceCode, updates, expectedStatus) {
        let query = client
            .from('loan_requests')
            .update(updates)
            .eq('reference_code', referenceCode);
        if (expectedStatus) query = query.eq('status', expectedStatus);
        const { data, error } = await query.select('reference_code').maybeSingle();
        if (error) {
            const message = String(error.message || '');
            if (message.toLowerCase().includes('pickup_code')
                && (error.code === '42703' || error.code === 'PGRST204' || message.toLowerCase().includes('column'))) {
                throw new Error('Persetujuan gagal karena skema Supabase belum memiliki kolom kode pengambilan. Jalankan supabase/sql-editor/20_loan_cloud_support.sql setelah skrip 19, lalu muat ulang aplikasi.');
            }
            throw new Error(`Perubahan pengajuan gagal disimpan: ${message}`);
        }
        if (!data) throw new Error('Pengajuan tidak ditemukan atau tidak memiliki izin untuk mengubahnya.');
    }

    window.kompasBackend = Object.freeze({
        isConfigured: true,
        getProfile,
        signIn,
        startRegistration,
        completeRegistration,
        resetPassword,
        changePassword,
        signOut: async () => {
            const { error } = await client.auth.signOut();
            if (error) throw new Error(error.message);
        },
        loadAssets,
        loadLoans,
        loadProfiles,
        loadBookings,
        loadFines,
        loadIssueReports,
        loadNotifications,
        loadAuditEvents,
        loadAppConfig,
        loadCloudData,
        uploadLoanAttachment,
        deleteLoanAttachment,
        createLoanRequest,
        updateLoan,
        saveAsset,
        saveProfile,
        createBooking,
        updateBooking,
        requestReturn,
        reviewReturn,
        uploadImageData,
        createFinePayment,
        reviewFinePayment,
        settleFineCash,
        updateFine,
        createIssueReport,
        advanceIssue,
        markNotificationsRead,
        deleteImage,
        inviteProfile,
        deleteProfile,
        saveAppPolicy,
        saveAppSettings,
        createAnnouncement,
        deleteAnnouncement,
        loadProcurement,
        createProcurement,
        updateProcurement,
        saveRoom
    });
})();
