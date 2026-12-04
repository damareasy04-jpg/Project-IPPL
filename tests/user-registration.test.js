const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const userSource = fs.readFileSync(path.join(__dirname, '..', 'src', 'js', 'app', 'user.js'), 'utf8');
const handlerStart = userSource.indexOf('async function handleRegister(e) {');
const handlerEnd = userSource.indexOf('\nasync function handleForgotPassword(e)', handlerStart);
const source = userSource.slice(handlerStart, handlerEnd);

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
