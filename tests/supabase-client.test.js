const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', 'src', 'js', 'supabase-client.js'), 'utf8');

function createBackend(session) {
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
        single: async () => ({ data: profile, error: null })
    };
    const client = {
        auth: {
            getSession: async () => ({ data: { session }, error: null }),
            getUser: async () => {
                getUserCalls += 1;
                return { data: { user: { id: profile.id } }, error: null };
            }
        },
        from: () => query
    };
    const context = vm.createContext({
        window: {
            KOMPAS_SUPABASE_CONFIG: { url: 'https://example.supabase.co', anonKey: 'public-test-key' },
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
