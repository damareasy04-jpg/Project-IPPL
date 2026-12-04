const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const userSource = fs.readFileSync(path.join(__dirname, '..', 'src', 'js', 'app', 'user.js'), 'utf8');
const redirectStart = userSource.indexOf('async function handleEmailVerificationRedirect() {');
const redirectEnd = userSource.indexOf('\nasync function initializeUserApp()', redirectStart);
const redirectSource = userSource.slice(redirectStart, redirectEnd);
const handlerStart = userSource.indexOf('async function handleRegister(e) {');
const handlerEnd = userSource.indexOf('\nasync function handleForgotPassword(e)', handlerStart);
const source = userSource.slice(handlerStart, handlerEnd);

test('email verification redirects to login and signs out the confirmation session', async () => {
    let signedOut = false;
    let replacedUrl;
    let alertMessage;
    let alertType;
    let authMode;
    const fields = {
        'view-login': { classList: { remove() {} } },
        'app-layout': { classList: { add() {} } },
        'auth-form-login': { classList: { toggle() {} } },
        'auth-form-register': { classList: { toggle() {} } },
        'auth-form-forgot': { classList: { toggle() {} } },
        'auth-alert': { classList: { add() {} } }
    };
    const context = vm.createContext({
        URL,
        document: { title: 'KOMPAS Lab' },
        window: {
            kompasBackend: {
                isConfigured: true,
                signOut: async () => { signedOut = true; }
            },
            location: { href: 'https://app.example.test/index.html?email_verified=1#access_token=test' },
            history: { replaceState: (_state, _title, url) => { replacedUrl = url; } }
        },
        $: id => fields[id],
        toggleAuthMode: mode => { authMode = mode; },
        showAuthAlert: (message, type) => {
            alertMessage = message;
            alertType = type;
        }
    });
    vm.runInContext(redirectSource, context);

    assert.equal(await context.handleEmailVerificationRedirect(), true);
    assert.equal(signedOut, true);
    assert.equal(replacedUrl, '/index.html');
    assert.equal(authMode, 'login');
    assert.match(alertMessage, /Email berhasil diverifikasi/);
    assert.equal(alertType, 'success');
});

test('email verification callback reports failed or expired links instead of success', async () => {
    let alertMessage;
    let alertType;
    const fields = {
        'view-login': { classList: { remove() {} } },
        'app-layout': { classList: { add() {} } },
        'auth-form-login': { classList: { toggle() {} } },
        'auth-form-register': { classList: { toggle() {} } },
        'auth-form-forgot': { classList: { toggle() {} } },
        'auth-alert': { classList: { add() {} } }
    };
    const context = vm.createContext({
        URL,
        document: { title: 'KOMPAS Lab' },
        window: {
            kompasBackend: { isConfigured: true, signOut: async () => {} },
            location: { href: 'https://app.example.test/index.html?email_verified=1&error_code=otp_expired&error_description=Link%20kedaluwarsa' },
            history: { replaceState() {} }
        },
        $: id => fields[id],
        toggleAuthMode() {},
        showAuthAlert: (message, type) => {
            alertMessage = message;
            alertType = type;
        }
    });
    vm.runInContext(redirectSource, context);

    assert.equal(await context.handleEmailVerificationRedirect(), true);
    assert.match(alertMessage, /Verifikasi email gagal: Link kedaluwarsa/);
    assert.equal(alertType, 'error');
});

test('registration does not add a local account when email verification is unavailable', async () => {
    const fields = {
        'reg-name': { value: 'Mahasiswa Uji' },
        'reg-nim': { value: '198020261001' },
        'reg-email': { value: 'uji@example.test' },
        'reg-password': { value: 'strong-test-password' },
        'reg-prodi': { value: 'Teknik Uji' }
    };
    const db = { users: [] };
    let alertMessage;
    const context = vm.createContext({
        window: { addEventListener() {} },
        document: { addEventListener() {} },
        setInterval() {},
        $: id => fields[id],
        cekSandiBaru: () => null,
        showAuthAlert: message => { alertMessage = message; },
        db
    });
    vm.runInContext(source, context);

    await context.handleRegister({
        preventDefault() {},
        currentTarget: {},
        target: {}
    });

    assert.equal(db.users.length, 0);
    assert.match(alertMessage, /memerlukan Supabase/);
});
