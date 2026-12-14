const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { ProfileStore, sanitizeBundleName } = require('../src/core/ProfileStore');
const { ZaloWindowsLauncher } = require('../src/core/ZaloWindowsLauncher');
const { AppController } = require('../src/core/AppController');

function makeTempDir() {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'dualzalo-win-test-'));
}

test('ProfileStore creates defaults, persists CRUD, and keeps empty workspace empty', () => {
  const dir = makeTempDir();
  try {
    const store = new ProfileStore({ baseDir: dir });
    assert.equal(store.profiles.length, 2);
    assert.equal(store.profiles[0].name, 'Zalo 1 — Personal');
    assert.equal(store.profiles[1].name, 'Zalo 2 — Work');

    const added = store.addProfile({ name: 'Zalo 3 — Shop', colorHex: '#F59E0B', iconName: 'bag.fill' });
    assert.equal(store.profiles.length, 3);

    const reloaded = new ProfileStore({ baseDir: dir });
    assert.equal(reloaded.profiles.length, 3);
    assert.equal(reloaded.profiles[2].name, 'Zalo 3 — Shop');

    reloaded.deleteProfile(added.id);
    reloaded.deleteProfile(reloaded.profiles[1].id);
    reloaded.deleteProfile(reloaded.profiles[0].id);
    const emptyReloaded = new ProfileStore({ baseDir: dir });
    assert.equal(emptyReloaded.profiles.length, 0);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('ProfileStore quickLaunchState opens all selected accounts and normalizes legacy profiles', () => {
  const dir = makeTempDir();
  try {
    fs.writeFileSync(
      path.join(dir, 'profiles.json'),
      JSON.stringify([{ id: 'LEGACY-1', name: 'Legacy Profile', colorHex: '#0068FF', iconName: 'person', autoLaunch: false }]),
      'utf8'
    );
    const legacyStore = new ProfileStore({ baseDir: dir });
    assert.equal(legacyStore.profiles[0].isSelected, true);

    fs.rmSync(path.join(dir, 'profiles.json'));
    const store = new ProfileStore({ baseDir: dir });
    store.addProfile({ name: 'Zalo 3 — Shop', colorHex: '#F59E0B', iconName: 'cart' });

    const running = new Map();
    const stopping = new Set();

    let ql = store.quickLaunchState(running, stopping, true);
    assert.equal(ql.shouldShowQuickLaunch, true);
    assert.equal(ql.title, 'Open all selected (3)');
    assert.equal(ql.canQuickLaunch, true);

    store.toggleSelection(store.profiles[1].id);
    ql = store.quickLaunchState(running, stopping, true);
    assert.equal(ql.title, 'Open all selected (2)');

    store.setAllSelected(false);
    ql = store.quickLaunchState(running, stopping, true);
    assert.equal(ql.shouldShowQuickLaunch, true);
    assert.equal(ql.canQuickLaunch, false);
    assert.equal(ql.title, 'Select accounts to open');

    store.setAllSelected(true);
    running.set(store.profiles[0].id, 1001);
    ql = store.quickLaunchState(running, stopping, true);
    assert.equal(ql.shouldShowQuickLaunch, true);
    assert.equal(ql.title, 'Open remaining (2)');

    running.set(store.profiles[1].id, 1002);
    running.set(store.profiles[2].id, 1003);
    ql = store.quickLaunchState(running, stopping, true);
    assert.equal(ql.shouldShowQuickLaunch, false);
    assert.equal(ql.canQuickLaunch, false);

    assert.equal(sanitizeBundleName('Zalo 1 / Work: *Test*'), 'Zalo 1 - Work- -Test-');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('ZaloWindowsLauncher prepares isolated directories and preserves session on clearCaches', () => {
  const dir = makeTempDir();
  try {
    const launcher = new ZaloWindowsLauncher({ baseDir: dir, customZaloPath: 'C:\\Zalo\\Zalo.exe' });
    const store = new ProfileStore({ baseDir: dir });
    const profile = store.profiles[0];

    const dirs = launcher.prepareDirectories(profile);
    assert.equal(fs.existsSync(dirs.appDataRoaming), true);
    assert.equal(fs.existsSync(dirs.appDataLocal), true);
    assert.equal(fs.existsSync(dirs.userData), true);
    assert.equal(fs.existsSync(dirs.tmp), true);

    const sessionFile = path.join(dirs.userData, 'Cookies');
    const cacheDir = path.join(dirs.userData, 'Cache');
    fs.mkdirSync(cacheDir, { recursive: true });
    const cachedBlob = path.join(cacheDir, 'blob.bin');
    fs.writeFileSync(sessionFile, 'auth-token');
    fs.writeFileSync(cachedBlob, 'x'.repeat(4096));

    const bytesBefore = launcher.calculateStorageSize(profile);
    assert.ok(bytesBefore >= 4096);

    launcher.clearCaches(profile);
    assert.equal(fs.existsSync(sessionFile), true);
    assert.equal(fs.existsSync(cachedBlob), false);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('AppController manages launchSelected, selection toggles, stopAll, and cache guard', async () => {
  const dir = makeTempDir();
  try {
    const store = new ProfileStore({ baseDir: dir });
    store.addProfile({ name: 'Zalo 3 — Shop', colorHex: '#F59E0B', iconName: 'cart' });
    let nextPid = 5000;
    const alivePids = new Set();
    const stoppedPids = [];

    const stubLauncher = {
      isZaloInstalled: () => true,
      resolveZaloExecutable: () => 'C:\\Zalo\\Zalo.exe',
      setCustomZaloPath: () => {},
      shortcutExists: () => false,
      calculateStorageSize: () => 1024,
      prepareDirectories: (profile) => ({ profileRoot: path.join(dir, 'profiles', profile.id) }),
      clearCaches: () => {},
      removeProfileData: () => {},
      isProcessAlive: (pid) => alivePids.has(pid),
      launch: () => {
        const pid = nextPid++;
        alivePids.add(pid);
        return pid;
      },
      gracefulStop: async (pid) => {
        stoppedPids.push(pid);
        alivePids.delete(pid);
      },
      discoverRunningProfilePIDs: async () => new Map()
    };

    const controller = new AppController({ store, launcher: stubLauncher });
    const events = [];
    controller.on('state', (state) => events.push(state));

    controller.toggleSelection(store.profiles[1].id);
    let state = controller.serializeState();
    assert.equal(state.selectedCount, 2);
    assert.equal(state.allSelected, false);

    controller.launch(store.profiles[0].id);
    state = controller.serializeState();
    assert.equal(state.runningCount, 1);
    assert.match(state.banner.message, /Launched Zalo 1/);

    controller.clearCaches(store.profiles[0].id);
    state = controller.serializeState();
    assert.equal(state.banner.kind, 'error');
    assert.match(state.banner.message, /Stop Zalo 1/);

    controller.launchSelected();
    state = controller.serializeState();
    assert.equal(state.runningCount, 2);
    assert.equal(state.profiles[1].isRunning, false);
    assert.equal(state.profiles[2].isRunning, true);
    assert.equal(state.quickLaunch.shouldShowQuickLaunch, false);

    controller.setAllSelected(true);
    state = controller.serializeState();
    assert.equal(state.selectedCount, 3);
    assert.equal(state.quickLaunch.title, 'Open remaining (1)');

    await controller.stopAll();
    state = controller.serializeState();
    assert.equal(state.runningCount, 0);
    assert.equal(stoppedPids.length, 2);
    assert.ok(events.length >= 5);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
