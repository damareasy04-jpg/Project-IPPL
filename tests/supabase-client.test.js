const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', 'src', 'js', 'services', 'supabase-client.js'), 'utf8');

function createBackend(session, authOverrides = {}, functionOverrides = {}, queryOverrides = {}) {
    let getUserCalls = 0;
    const profile = {
        id: 'auth-user',
        nim: '198020261001',
        name: 'Mahasiswa Uji',
        email: 'uji@example.test',
        role: 'Mahasiswa',
        status: 'Aktif',
        program_study: 'Teknik Uji',
        phone: '0800000000',
        details: { fakultas: 'Fakultas Uji' }
    };
    const query = {
        select() { return this; },
        eq() { return this; },
        update() { return this; },
        single: async () => ({ data: profile, error: null }),
        maybeSingle: async () => ({ data: { reference_code: 'TRX-TEST' }, error: null })
    };
    Object.assign(query, queryOverrides);
    const client = {
        auth: {
            getSession: async () => ({ data: { session }, error: null }),
            getUser: async () => {
                getUserCalls += 1;
                return { data: { user: { id: profile.id } }, error: null };
            },
            signInWithPassword: async () => ({ error: null }),
            signUp: async () => ({ data: { session: {} }, error: null }),
            ...authOverrides
        },
        functions: {
            invoke: async () => ({ data: null, error: null }),
            ...functionOverrides
        },
        from: () => query
    };
    const context = vm.createContext({
        window: {
            KOMPAS_SUPABASE_CONFIG: { url: 'https://example.supabase.co', anonKey: 'public-test-key' },
            location: { origin: 'https://app.example.test', pathname: '/index.html' },
            supabase: { createClient: () => client }
        },
        console
    });
    vm.runInContext(source, context);
    return { backend: context.window.kompasBackend, getUserCalls: () => getUserCalls };
}

test('getProfile treats a missing Auth session as signed out', async () => {
    const { backend, getUserCalls } = createBackend(null);

    assert.equal(await backend.getProfile(), null);
    assert.equal(getUserCalls(), 0);
});

test('getProfile still loads the authenticated profile when a session exists', async () => {
    const { backend, getUserCalls } = createBackend({ access_token: 'test-token' });

    const profile = await backend.getProfile();
    assert.equal(profile.id, 'auth-user');
    assert.equal(profile.role, 'Mahasiswa');
    assert.equal(profile.fakultas, 'Fakultas Uji');
    assert.equal(getUserCalls(), 1);
});

test('signIn gives actionable guidance when email confirmation is pending', async () => {
    const { backend } = createBackend(null, {
        signInWithPassword: async () => ({ error: { code: 'email_not_confirmed', message: 'Email not confirmed' } })
    });

    await assert.rejects(
        backend.signIn('uji@example.test', 'password'),
        /Email belum dikonfirmasi/
    );
});

test('signUp explains Supabase email rate limits in Indonesian', async () => {
    const { backend } = createBackend(null, {
        signUp: async () => ({ data: { session: null }, error: { message: 'email rate limit exceeded' } })
    });

    await assert.rejects(
        backend.signUp({
            name: 'Mahasiswa Uji',
            nim: '198020261001',
            email: 'uji@example.test',
            password: 'strong-test-password',
            programStudy: 'Teknik Uji'
        }),
        /Batas pengiriman email sementara tercapai/
    );
});

test('signUp explains confirmation email delivery failures and warns against duplicate registration', async () => {
    const { backend } = createBackend(null, {
        signUp: async () => ({ data: { session: null }, error: { message: 'Error sending confirmation email' } })
    });

    await assert.rejects(
        backend.signUp({
            name: 'Mahasiswa Uji',
            nim: '198020261001',
            email: 'uji@example.test',
            password: 'strong-test-password',
            programStudy: 'Teknik Uji'
        }),
        error => error.message.includes('Akun Auth mungkin menunggu konfirmasi')
            && error.message.includes('memeriksa Authentication')
            && error.message.toLowerCase().includes('jangan daftar ulang')
    );
});

test('signUp sends confirmation links back to the app URL where registration started', async () => {
    let signupOptions;
    const { backend } = createBackend(null, {
        signUp: async ({ options }) => {
            signupOptions = options;
            return { data: { session: null }, error: null };
        }
    });

    const result = await backend.signUp({
        name: 'Mahasiswa Uji',
        nim: '198020261001',
        email: 'uji@example.test',
        password: 'strong-test-password',
        programStudy: 'Teknik Uji'
    });

    assert.equal(signupOptions.emailRedirectTo, 'https://app.example.test/index.html?email_verified=1');
    assert.equal(result.needsEmailConfirmation, true);
});

test('signUp rejects Supabase projects that return a session before email confirmation', async () => {
    let signedOut = false;
    const { backend } = createBackend(null, {
        signUp: async () => ({ data: { session: {} }, error: null }),
        signOut: async () => {
            signedOut = true;
            return { error: null };
        }
    });

    await assert.rejects(
        backend.signUp({
            name: 'Mahasiswa Uji',
            nim: '198020261001',
            email: 'uji@example.test',
            password: 'strong-test-password',
            programStudy: 'Teknik Uji'
        }),
        /Verifikasi email wajib diaktifkan/
    );
    assert.equal(signedOut, true);
});

test('updateLoan points to the required schema script when pickup_code is missing', async () => {
    const { backend } = createBackend(null, {}, {}, {
        maybeSingle: async () => ({
            data: null,
            error: {
                code: 'PGRST204',
                message: "Could not find the 'pickup_code' column of 'loan_requests' in the schema cache"
            }
        })
    });

    await assert.rejects(
        backend.updateLoan('TRX-TEST', { status: 'Siap Diambil', pickup_code: 'A1B2C3' }, 'Menunggu Persetujuan'),
        /supabase\/sql-editor\/20_loan_cloud_support\.sql/
    );
});

test('NIM login surfaces a safe, actionable Edge Function error', async () => {
    const { backend } = createBackend(null, {}, {
        invoke: async () => ({
            data: null,
            error: {
                message: 'Edge Function returned a non-2xx status code',
                context: {
                    clone: () => ({
                        json: async () => ({
                            error: 'NPM/NIP, email, atau kata sandi tidak cocok. Jika konfirmasi email aktif, pastikan email sudah dikonfirmasi.',
                        })
                    })
                }
            }
        })
    });

    await assert.rejects(
        backend.signIn('198020261001', 'password'),
        /pastikan email sudah dikonfirmasi/
    );
});
