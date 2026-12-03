(() => {
    const config = window.KOMPAS_SUPABASE_CONFIG || {};
    const url = typeof config.url === 'string' ? config.url.trim() : '';
    const anonKey = typeof config.anonKey === 'string' ? config.anonKey.trim() : '';

    window.kompasSupabase = null;
    window.kompasBackend = Object.freeze({ isConfigured: false });

    if (!url && !anonKey) {
        console.info('Supabase belum dikonfigurasi; aplikasi tetap berjalan dengan penyimpanan lokal.');
        return;
    }

    if (!url || !anonKey) {
        throw new Error('Konfigurasi Supabase belum lengkap. Isi url dan anonKey di src/js/supabase-config.js.');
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
        id: profile.id,
        nim: profile.nim,
        name: profile.name,
        email: profile.email,
        role: profile.role,
        status: profile.status,
        prodi: profile.program_study,
        hp: profile.phone,
        password: ''
    });

    async function getProfile() {
        const { data: authData, error: authError } = await client.auth.getUser();
        if (authError) throw new Error(authError.message);
        if (!authData.user) return null;

        const { data, error } = await client
            .from('profiles')
            .select('id, nim, name, email, role, status, program_study, phone')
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
            if (error) throw new Error(error.message);
        } else {
            const { data, error } = await client.functions.invoke('login-by-identifier', {
                body: { identifier: value, password }
            });
            if (error) throw new Error(error.message);
            if (data?.error) throw new Error(data.error);
            if (!data?.access_token || !data?.refresh_token) {
                throw new Error('Layanan login tidak mengembalikan sesi yang valid.');
            }

            const { error: sessionError } = await client.auth.setSession({
                access_token: data.access_token,
                refresh_token: data.refresh_token
            });
            if (sessionError) throw new Error(sessionError.message);
        }

        const profile = await getProfile();
        if (!profile) throw new Error('Profil akun tidak ditemukan di database.');
        return profile;
    }

    async function signUp({ name, nim, email, password, programStudy }) {
        const { data, error } = await client.auth.signUp({
            email: email.trim().toLowerCase(),
            password,
            options: {
                data: {
                    name: name.trim(),
                    nim: nim.trim(),
                    program_study: programStudy
                }
            }
        });
        if (error) throw new Error(error.message);
        return { needsEmailConfirmation: !data.session };
    }

    async function resetPassword(email) {
        const { error } = await client.auth.resetPasswordForEmail(email.trim().toLowerCase(), {
            redirectTo: `${window.location.origin}${window.location.pathname}`
        });
        if (error) throw new Error(error.message);
    }

    async function changePassword(password) {
        const { error } = await client.auth.updateUser({ password });
        if (error) throw new Error(error.message);
    }

    async function loadAssets(localAssets = [], seedIfEmpty = false) {
        const { data, error } = await client
            .from('assets')
            .select('*')
            .eq('is_deleted', false)
            .order('id');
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
            .select('*, loan_items(*)')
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
            return {
                id: request.reference_code,
                remoteId: request.id,
                nim: borrower?.nim || '',
                nama: borrower?.name || 'Pengguna',
                tipe: 'Individu',
                items: (request.loan_items || []).map(item => ({
                    toolId: item.asset_id,
                    nama: item.name_snapshot,
                    qty: item.quantity,
                    returnedQty: item.returned_quantity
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
                riwayat: []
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
        if (error) throw new Error(`Perubahan pengajuan gagal disimpan: ${error.message}`);
        if (!data) throw new Error('Pengajuan tidak ditemukan atau tidak memiliki izin untuk mengubahnya.');
    }

    window.kompasBackend = Object.freeze({
        isConfigured: true,
        getProfile,
        signIn,
        signUp,
        resetPassword,
        changePassword,
        signOut: async () => {
            const { error } = await client.auth.signOut();
            if (error) throw new Error(error.message);
        },
        loadAssets,
        loadLoans,
        uploadLoanAttachment,
        deleteLoanAttachment,
        createLoanRequest,
        updateLoan
    });
})();
