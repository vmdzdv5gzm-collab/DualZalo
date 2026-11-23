const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { ProfileStore } = require('../src/profiles');
const { ZaloWindowsLauncher } = require('../src/launcher');

function makeTempDir() {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'dualzalo-win-test-'));
}

test('initializes default Personal & Work profiles and persists CRUD changes', () => {
  const tempDir = makeTempDir();
  try {
    const store = new ProfileStore({ baseDir: tempDir });
    assert.equal(store.profiles.length, 2);
    assert.equal(store.profiles[0].name, 'Zalo 1 — Personal');
    assert.equal(store.profiles[0].colorHex, '#0068FF');
    assert.equal(store.profiles[1].name, 'Zalo 2 — Work');
    assert.equal(store.profiles[1].colorHex, '#10B981');
    assert.ok(fs.existsSync(path.join(tempDir, 'profiles.json')));

    store.addProfile({ name: 'Zalo 3 — Shop', colorHex: '#F59E0B', iconName: 'cart' });
    assert.equal(store.profiles.length, 3);

    const reloaded = new ProfileStore({ baseDir: tempDir });
    assert.equal(reloaded.profiles.length, 3);
    assert.equal(reloaded.profiles[2].name, 'Zalo 3 — Shop');
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test('quickLaunchState hides quick launch button when both targets are running (no Show first profile)', () => {
  const tempDir = makeTempDir();
  try {
    const store = new ProfileStore({ baseDir: tempDir });
    const running = new Map();
    const stopping = new Set();

    let state = store.quickLaunchState(running, stopping, true);
    assert.equal(state.shouldShowQuickLaunch, true);
    assert.equal(state.title, 'Launch both');
    assert.equal(state.canQuickLaunch, true);

    running.set(store.profiles[0].id, 1001);
    state = store.quickLaunchState(running, stopping, true);
    assert.equal(state.shouldShowQuickLaunch, true);
    assert.equal(state.title, 'Launch remaining');

    running.set(store.profiles[1].id, 1002);
    state = store.quickLaunchState(running, stopping, true);
    assert.equal(state.shouldShowQuickLaunch, false);
    assert.equal(state.canQuickLaunch, false);
    assert.notEqual(state.title, 'Show first profile');
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test('builds isolated Windows env/args, skips symlinks in disk usage, and preserves session DB on cache clear', () => {
  const tempDir = makeTempDir();
  try {
    const baseDir = path.join(tempDir, 'DualZalo');
    const fakeRealHome = path.join(tempDir, 'RealUser');
    const fakeDownloads = path.join(fakeRealHome, 'Downloads');
    fs.mkdirSync(fakeDownloads, { recursive: true });
    fs.writeFileSync(path.join(fakeDownloads, 'big.bin'), Buffer.alloc(1024 * 512, 0xaa));

    const fakeZaloExe = path.join(tempDir, 'Zalo.exe');
    fs.writeFileSync(fakeZaloExe, 'stub');

    const launcher = new ZaloWindowsLauncher({
      baseDir,
      customZaloPath: fakeZaloExe,
      realHomeDir: fakeRealHome,
      platform: 'win32'
    });

    const profile = { id: 'TEST-PROFILE-1', name: 'Work' };
    const dirs = launcher.prepareDirectories(profile);

    assert.ok(fs.existsSync(dirs.home));
    assert.ok(fs.existsSync(dirs.appDataRoaming));
    assert.ok(fs.existsSync(dirs.appDataLocal));
    assert.ok(fs.existsSync(dirs.userData));
    assert.ok(fs.existsSync(dirs.tmp));

    // Symlink a large external folder inside Home to verify calculateStorageSize skips symlinks
    fs.symlinkSync(fakeDownloads, path.join(dirs.home, 'ExternalLink'));
    fs.writeFileSync(path.join(dirs.userData, 'Cookies'), Buffer.alloc(2048, 0x11));

    const bytes = launcher.calculateStorageSize(profile);
    assert.ok(bytes >= 2048);
    assert.ok(bytes < 200_000);

    const config = launcher.buildLaunchConfig(profile, {});
    assert.equal(config.executablePath, fakeZaloExe);
    assert.deepEqual(config.args, [`--user-data-dir=${dirs.userData}`]);
    assert.equal(config.env.USERPROFILE, dirs.home);
    assert.equal(config.env.HOME, dirs.home);
    assert.equal(config.env.APPDATA, dirs.appDataRoaming);
    assert.equal(config.env.LOCALAPPDATA, dirs.appDataLocal);
    assert.equal(config.env.TEMP, dirs.tmp);
    assert.equal(config.env.TMP, dirs.tmp);
    assert.equal(config.env.ZALO_PROFILE_ID, profile.id);

    const cacheFile = path.join(dirs.userData, 'Cache', 'blob.dat');
    fs.mkdirSync(path.dirname(cacheFile), { recursive: true });
    fs.writeFileSync(cacheFile, 'cached');
    fs.writeFileSync(path.join(dirs.tmp, 'lock'), 'lock');

    launcher.clearCaches(profile);
    assert.ok(fs.existsSync(path.join(dirs.userData, 'Cookies')));
    assert.ok(!fs.existsSync(cacheFile));
    assert.ok(!fs.existsSync(path.join(dirs.tmp, 'lock')));
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});
