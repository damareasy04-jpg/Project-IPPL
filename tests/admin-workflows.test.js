const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const adminSource = fs.readFileSync(path.join(__dirname, '..', 'src', 'js', 'admin', 'Admin.js'), 'utf8');
const start = adminSource.indexOf('function issueNext(');
const end = adminSource.indexOf('// ================= PENGUMUMAN =================', start);
const issueWorkflow = adminSource.slice(start, end);
const fineStart = adminSource.indexOf('function fineReject(');
const fineEnd = adminSource.indexOf('// ================= LAPORAN KENDALA =================', fineStart);
const fineRejectWorkflow = adminSource.slice(fineStart, fineEnd);
const adminSessionStart = adminSource.indexOf('function loadAdminSession()');
const adminSessionEnd = adminSource.indexOf('\nconst addCalendarDays', adminSessionStart);
const adminSessionWorkflow = adminSource.slice(adminSessionStart, adminSessionEnd);
const setLoanStatusStart = adminSource.indexOf('function setLoanStatus(');
const setLoanStatusEnd = adminSource.indexOf('\nconst hasPendingReturn', setLoanStatusStart);
const setLoanStatusWorkflow = adminSource.slice(setLoanStatusStart, setLoanStatusEnd);
const loanOkStart = adminSource.indexOf('async function loanOk(');
const loanNoStart = adminSource.indexOf('\nfunction loanNo(', loanOkStart);
const loanOutStart = adminSource.indexOf('\nfunction loanOut(', loanNoStart);
const loanDecisionWorkflow = adminSource.slice(loanOkStart, loanOutStart);
const pendingReturnStart = adminSource.indexOf('const hasPendingReturn =');
const pendingReturnEnd = adminSource.indexOf(';', pendingReturnStart) + 1;
const pendingReturnWorkflow = adminSource.slice(pendingReturnStart, pendingReturnEnd);
const bookingStart = adminSource.indexOf('function bkSet(');
const bookingEnd = adminSource.indexOf('// ================= DENDA & SANKSI =================', bookingStart);
const bookingWorkflow = adminSource.slice(bookingStart, bookingEnd);

function createContext(issue, asset) {
    const context = vm.createContext({
        db: { laporan: [issue], assets: [asset] },
        TAHAP: ['Dilaporkan', 'Ditinjau Admin', 'Dalam Perbaikan', 'Selesai'],
        me: () => ({ name: 'Admin Uji' }),
        asetOf: id => context.db.assets.find(item => item.id === id),
        showToast: message => { context.lastToast = message; },
        notifyUser: () => {},
        log: () => {},
        save: () => {},
        render: () => {},
        window: { kompasBackend: { isConfigured: false } }
    });
    context.formData = null;
    context.formModal = (title, fields, callback) => {
        context.formData = { title, fields, callback };
    };
    vm.runInContext(issueWorkflow, context, { filename: 'Admin/Admin.js issue workflow' });
    return context;
}

async function callForm(context, values) {
    return context.formData.callback(values);
}

function createLoanDecisionContext(backend = { isConfigured: false }) {
    const loan = {
        id: 'TRX-TEST', nim: '198020261001', nama: 'Budi Uji', status: 'Menunggu Persetujuan',
        items: [{ toolId: 'ASSET-1', nama: 'Alat Uji', qty: 1 }], riwayat: []
    };
    const context = vm.createContext({
        db: { loans: [loan] },
        adminUserEligibility: () => '',
        userOf: nim => ({ nim, status: 'Aktif', role: 'Mahasiswa' }),
        loanAvailability: () => 1,
        newPickupCode: () => 'A1B2C3',
        me: () => ({ name: 'Admin Uji' }),
        notifyUser: (...args) => { context.notification = args; },
        log: () => {},
        save: () => { context.saved = true; },
        render: () => {},
        showToast: message => { context.toast = message; },
        window: { kompasBackend: backend },
        formModal: (title, fields, callback) => { context.formData = { title, fields, callback }; }
    });
    vm.runInContext(setLoanStatusWorkflow + loanDecisionWorkflow, context);
    return context;
}

function createCloudBookingContext(updateBooking) {
    const booking = {
        id: 'BKG-TEST',
        nim: '198020261001',
        ruang: 'Lab Uji',
        tglMulai: '2099-01-05',
        status: 'Menunggu Persetujuan',
        details: {}
    };
    const context = vm.createContext({
        db: { bookings: [booking], policy: { kapasitas: {} } },
        ui: {},
        me: () => ({ name: 'Admin Uji' }),
        window: { kompasBackend: { isConfigured: true, updateBooking } },
        formModal: (title, fields, callback) => { context.formData = { callback }; },
        confirm: () => true,
        showToast: message => { context.toast = message; },
        refreshCloudAdminData: async () => {
            context.refreshed = true;
            context.db.bookings[0].status = 'Ditolak';
        },
        bookingHasEnded: () => false,
        adminUserEligibility: () => '',
        isAdminWorkday: () => true,
        adminWorkingDays: () => 1,
        bookingDateRangesOverlap: () => false,
        todayISO: () => '2099-01-01',
        render: () => {},
        notifyUser: () => {},
        log: () => {},
        save: () => {}
    });
    vm.runInContext(bookingWorkflow, context);
    return context;
}

test('admin session migrates from shared legacy storage into the current tab', () => {
    const shared = new Map([['active_admin', JSON.stringify({ name: 'Admin Uji', nim: '198001012005' })]]);
    const tab = new Map();
    const storage = values => ({
        getItem(key) { return values.get(key) ?? null; },
        setItem(key, value) { values.set(key, String(value)); },
        removeItem(key) { values.delete(key); }
    });
    const context = vm.createContext({
        SES: 'kompas_session_admin',
        LEGACY_SES: 'active_admin',
        sessionStorage: storage(tab),
        localStorage: storage(shared)
    });
    vm.runInContext(adminSessionWorkflow, context);

    assert.deepEqual(JSON.parse(JSON.stringify(vm.runInContext('loadAdminSession()', context))), { name: 'Admin Uji', nim: '198001012005' });
    assert.equal(tab.get('kompas_session_admin'), JSON.stringify({ name: 'Admin Uji', nim: '198001012005' }));
    assert.equal(shared.has('active_admin'), false);
});

test('admin detects only outstanding return requests for borrowed loans', () => {
    const context = vm.createContext({
        OUT: ['Dipinjam', 'Terlambat'],
        itemRemaining: item => Math.max(0, item.qty - (item.returnedQty || 0))
    });
    vm.runInContext(pendingReturnWorkflow, context);

    assert.equal(vm.runInContext("hasPendingReturn({ status: 'Dipinjam', items: [{ qty: 4, returnedQty: 1, returnRequestedQty: 2 }] })", context), true);
    assert.equal(vm.runInContext("hasPendingReturn({ status: 'Selesai', items: [{ qty: 4, returnRequestedQty: 2 }] })", context), false);
    assert.equal(vm.runInContext("hasPendingReturn({ status: 'Dipinjam', items: [{ qty: 4, returnRequestedQty: 0 }] })", context), false);
});

test('admin approval moves a pending user loan to ready for pickup', () => {
    const context = createLoanDecisionContext();
    vm.runInContext("loanOk('TRX-TEST')", context);

    assert.equal(context.db.loans[0].status, 'Siap Diambil');
    assert.equal(context.db.loans[0].kode, 'A1B2C3');
    assert.equal(context.saved, true);
    assert.match(context.notification[1], /Peminjaman disetujui/);
});

test('admin approval persists in Supabase before updating the visible loan state', async () => {
    let updateArguments;
    const context = createLoanDecisionContext({
        isConfigured: true,
        updateLoan: async (...args) => { updateArguments = args; }
    });

    await vm.runInContext("loanOk('TRX-TEST')", context);

    assert.deepEqual(JSON.parse(JSON.stringify(updateArguments)), ['TRX-TEST', {
        status: 'Siap Diambil',
        pickup_code: 'A1B2C3'
    }, 'Menunggu Persetujuan']);
    assert.equal(context.db.loans[0].status, 'Siap Diambil');
    assert.equal(context.saved, true);
});

test('admin rejection records a reason and notifies the user', () => {
    const context = createLoanDecisionContext();
    vm.runInContext("loanNo('TRX-TEST')", context);
    context.formData.callback({ alasan: 'Jadwal alat tidak tersedia' });

    assert.equal(context.db.loans[0].status, 'Ditolak');
    assert.equal(context.db.loans[0].alasan, 'Jadwal alat tidak tersedia');
    assert.equal(context.saved, true);
    assert.match(context.notification[1], /Peminjaman ditolak/);
    assert.match(context.notification[2], /Jadwal alat tidak tersedia/);
});

test('admin booking decisions persist online and leave stale state unchanged on failure', async () => {
    let updateArguments;
    const context = createCloudBookingContext(async (...args) => { updateArguments = args; });
    vm.runInContext("bkSet('BKG-TEST', 'Ditolak')", context);
    await context.formData.callback({ alasan: 'Ruangan tidak tersedia' });

    assert.deepEqual(JSON.parse(JSON.stringify(updateArguments)), ['BKG-TEST', {
        status: 'Ditolak',
        rejection_reason: 'Ruangan tidak tersedia',
        details: {}
    }, 'Menunggu Persetujuan']);
    assert.equal(context.refreshed, true);
    assert.equal(context.db.bookings[0].status, 'Ditolak');

    const failed = createCloudBookingContext(async () => { throw new Error('offline'); });
    vm.runInContext("bkSet('BKG-TEST', 'Ditolak')", failed);
    const result = await failed.formData.callback({ alasan: 'Ruangan tidak tersedia' });
    assert.equal(result, false);
    assert.equal(failed.db.bookings[0].status, 'Menunggu Persetujuan');
    assert.equal(failed.toast, 'offline');
});

test('repair reports track partial unit recovery and close only when all units are restored', async () => {
    const context = createContext({
        id: 'ISSUE-REPAIR', toolId: 'ASSET-1', toolName: 'Alat Uji', jenis: 'Rusak Fisik',
        jumlah: 2, tahap: 1, riwayat: []
    }, { id: 'ASSET-1', total: 5, rusak: 0, hilang: 0, servis: 0 });

    vm.runInContext("issueNext('ISSUE-REPAIR')", context);
    await callForm(context, { catatan: 'Mulai perbaikan' });
    assert.equal(context.db.assets[0].rusak, 2);

    vm.runInContext("issueNext('ISSUE-REPAIR')", context);
    await callForm(context, { jumlahPulih: 1, biaya: 200, catatan: 'Satu unit pulih' });
    assert.equal(context.db.laporan[0].tahap, 2);
    assert.equal(context.db.laporan[0].jumlahDipulihkan, 1);
    assert.equal(context.db.assets[0].rusak, 1);

    vm.runInContext("issueNext('ISSUE-REPAIR')", context);
    await callForm(context, { jumlahPulih: 1, biaya: 100, catatan: 'Unit kedua pulih' });
    assert.equal(context.db.laporan[0].tahap, 3);
    assert.equal(context.db.laporan[0].jumlahDipulihkan, 2);
    assert.equal(context.db.assets[0].rusak, 0);
    assert.equal(context.db.assets[0].servis, 300);
});

test('lost-item reports record exact replacement or compensation before closure', async () => {
    for (const method of ['Penggantian unit setara', 'Kompensasi / penyelesaian administratif']) {
        const context = createContext({
            id: `ISSUE-${method}`, toolId: 'ASSET-1', toolName: 'Alat Uji',
            jenis: 'Alat / Komponen Hilang', jumlah: 2, tahap: 1, riwayat: []
        }, { id: 'ASSET-1', total: 5, rusak: 0, hilang: 0, servis: 0 });

        vm.runInContext(`issueNext('ISSUE-${method}')`, context);
        await callForm(context, { catatan: 'Ditinjau' });
        assert.equal(context.db.assets[0].hilang, 2);

        vm.runInContext(`issueNext('ISSUE-${method}')`, context);
        await callForm(context, { metodePenyelesaian: method, jumlahPenyelesaian: 2, catatan: 'Penyelesaian dicatat' });
        assert.equal(context.db.laporan[0].tahap, 3);
        assert.equal(context.db.laporan[0].penyelesaian.metode, method);
        assert.equal(context.db.laporan[0].penyelesaian.jumlah, 2);
        assert.equal(context.db.assets[0].total, method === 'Penggantian unit setara' ? 7 : 5);
        assert.equal(context.db.assets[0].hilang, 2);
    }
});

test('rejected payment proof returns to unpaid status and stores the reason for resubmission', async () => {
    const context = vm.createContext({
        db: { fines: [{
            id: 'FINE-1', nim: '12345678', status: 'Menunggu Verifikasi',
            bukti: 'data:image/jpeg;base64,abc', metode: 'QRIS', dibayarAt: '2026-10-20T09:00:00Z'
        }] },
        me: () => ({ name: 'Admin Uji' }),
        showToast: message => { context.lastToast = message; },
        notifyUser: (...args) => { context.notification = args; },
        log: () => {},
        save: () => {},
        render: () => {},
        window: { kompasBackend: { isConfigured: false } }
    });
    context.formData = null;
    context.formModal = (title, fields, callback) => {
        context.formData = { title, fields, callback };
    };
    vm.runInContext(fineRejectWorkflow, context, { filename: 'Admin/Admin.js fine rejection workflow' });

    vm.runInContext("fineReject('FINE-1')", context);
    const rejected = await context.formData.callback({ alasan: 'Bukti tidak terbaca' });

    assert.equal(rejected, undefined);
    assert.equal(context.db.fines[0].status, 'Belum Dibayar');
    assert.equal(context.db.fines[0].bukti, '');
    assert.equal(context.db.fines[0].metode, '');
    assert.equal(context.db.fines[0].catatan, 'Bukti ditolak: Bukti tidak terbaca');
    assert.equal(context.db.fines[0].riwayatVerifikasi[0].alasan, 'Bukti tidak terbaca');
    assert.match(context.notification[2], /kirim ulang bukti pembayaran/);
});
