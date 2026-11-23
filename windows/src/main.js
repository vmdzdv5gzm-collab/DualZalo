const path = require('node:path');
const {
  app,
  BrowserWindow,
  Menu,
  Tray,
  dialog,
  ipcMain,
  nativeImage,
  session,
  shell
} = require('electron');
const { ProfileStore, COLOR_PRESETS, ICON_PRESETS } = require('./profiles');
const { ZaloWindowsLauncher } = require('./launcher');

const ALLOWED_WEB_SUFFIXES = ['zalo.me', 'zaloapp.com', 'zadn.vn', 'zdn.vn', 'zing.vn'];

function isAllowedZaloHost(rawUrl) {
  try {
    const host = new URL(rawUrl).hostname.toLowerCase();
    return ALLOWED_WEB_SUFFIXES.some((s) => host === s || host.endsWith('.' + s));
  } catch {
    return false;
  }
}

let mainWindow = null;
let tray = null;
let isQuitting = false;
let store = null;
let launcher = null;
let monitorTimer = null;

const runningPIDs = new Map();
const stoppingIDs = new Set();
const profileSizes = new Map();
let lastBanner = null;

function setBanner(kind, message, revealPath = null) {
  lastBanner = { id: Date.now() + '-' + Math.random().toString(36).slice(2), kind, message, revealPath };
  broadcastState();
}

function serializeState() {
  const isZaloInstalled = launcher.isZaloInstalled();
  const quickLaunch = store.quickLaunchState(runningPIDs, stoppingIDs, isZaloInstalled);
  return {
    profiles: store.profiles.map((p) => ({
      ...p,
      runningPID: runningPIDs.get(p.id) || null,
      isRunning: runningPIDs.has(p.id) && launcher.isProcessAlive(runningPIDs.get(p.id)),
      isStopping: stoppingIDs.has(p.id),
      sizeBytes: profileSizes.has(p.id) ? profileSizes.get(p.id) : null,
      hasShortcut: launcher.shortcutExists(p)
    })),
    isZaloInstalled,
    zaloPath: launcher.resolveZaloExecutable(),
    customZaloPath: store.settings.customZaloPath,
    runningCount: runningPIDs.size,
    anyRunning: runningPIDs.size > 0,
    canStopAll: Array.from(runningPIDs.keys()).some((id) => !stoppingIDs.has(id)),
    quickLaunch: {
      shouldShowQuickLaunch: quickLaunch.shouldShowQuickLaunch,
      title: quickLaunch.title,
      canQuickLaunch: quickLaunch.canQuickLaunch,
      help: quickLaunch.help
    },
    banner: lastBanner,
    presets: { colors: COLOR_PRESETS, icons: ICON_PRESETS }
  };
}

function broadcastState() {
  const state = serializeState();
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('dualzalo:state', state);
  }
  rebuildTrayMenu(state);
}

function refreshDiskUsage(profile) {
  try {
    const bytes = launcher.calculateStorageSize(profile);
    profileSizes.set(profile.id, bytes);
  } catch {
    profileSizes.set(profile.id, 0);
  }
}

function refreshAllDiskUsage() {
  for (const profile of store.profiles) {
    refreshDiskUsage(profile);
  }
  broadcastState();
}

async function reconcileProcesses() {
  const discovered = await launcher.discoverRunningProfilePIDs(store.profiles);
  let changed = false;

  for (const [id, pid] of runningPIDs.entries()) {
    if (!launcher.isProcessAlive(pid)) {
      runningPIDs.delete(id);
      changed = true;
    }
  }
  for (const [id, pid] of discovered.entries()) {
    if (runningPIDs.get(id) !== pid) {
      runningPIDs.set(id, pid);
      changed = true;
    }
  }

  if (changed) {
    broadcastState();
  }
}

function launchProfile(profile) {
  const existing = runningPIDs.get(profile.id);
  if (existing && launcher.isProcessAlive(existing)) {
    launcher.focusWindow(existing);
    return;
  }

  try {
    const pid = launcher.launch(profile, (exitedPid) => {
      if (runningPIDs.get(profile.id) === exitedPid) {
        runningPIDs.delete(profile.id);
      }
      refreshDiskUsage(profile);
      broadcastState();
    });
    runningPIDs.set(profile.id, pid);
    store.updateProfile({ id: profile.id, lastLaunched: new Date().toISOString() });
    refreshDiskUsage(profile);
    setBanner('success', `Launched ${profile.name} (PID ${pid}).`);
  } catch (err) {
    setBanner('error', err.message || String(err));
  }
}

function launchBoth() {
  const state = store.quickLaunchState(runningPIDs, stoppingIDs, launcher.isZaloInstalled());
  if (!state.shouldShowQuickLaunch || !state.canQuickLaunch) return;

  const launchedNames = [];
  for (const profile of state.targets) {
    const existing = runningPIDs.get(profile.id);
    if (existing && launcher.isProcessAlive(existing)) continue;
    try {
      const pid = launcher.launch(profile, (exitedPid) => {
        if (runningPIDs.get(profile.id) === exitedPid) {
          runningPIDs.delete(profile.id);
        }
        refreshDiskUsage(profile);
        broadcastState();
      });
      runningPIDs.set(profile.id, pid);
      store.updateProfile({ id: profile.id, lastLaunched: new Date().toISOString() });
      refreshDiskUsage(profile);
      launchedNames.push(profile.name);
    } catch (err) {
      setBanner('error', err.message || String(err));
      return;
    }
  }

  if (launchedNames.length > 0) {
    setBanner('success', `Launched ${launchedNames.join(' & ')}.`);
  }
}

async function stopProfile(profile) {
  const pid = runningPIDs.get(profile.id);
  if (!pid || stoppingIDs.has(profile.id)) return;

  stoppingIDs.add(profile.id);
  broadcastState();

  const exited = await launcher.gracefulStop(pid, 5000);
  stoppingIDs.delete(profile.id);

  if (exited || !launcher.isProcessAlive(pid)) {
    runningPIDs.delete(profile.id);
    refreshDiskUsage(profile);
    setBanner('info', `Gracefully stopped ${profile.name}.`);
  } else {
    setBanner(
      'error',
      `${profile.name} (PID ${pid}) is still shutting down or waiting on a dialog. Close it directly to protect your chat database.`
    );
  }
}

async function stopAll() {
  const active = store.profiles.filter((p) => runningPIDs.has(p.id));
  await Promise.all(active.map((p) => stopProfile(p)));
}

function createWindow() {
  const iconPath = path.join(__dirname, '..', 'build', 'icon.png');
  mainWindow = new BrowserWindow({
    width: 1060,
    height: 660,
    minWidth: 780,
    minHeight: 520,
    title: 'DualZalo',
    icon: iconPath,
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      webviewTag: true
    }
  });

  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  mainWindow.on('close', (event) => {
    if (!isQuitting && tray) {
      event.preventDefault();
      mainWindow.hide();
    }
  });
}

function showDashboard() {
  if (!mainWindow || mainWindow.isDestroyed()) {
    createWindow();
  } else {
    if (mainWindow.isMinimized()) mainWindow.restore();
    mainWindow.show();
    mainWindow.focus();
  }
}

function createTray() {
  const iconPath = path.join(__dirname, '..', 'build', 'icon.png');
  const icon = nativeImage.createFromPath(iconPath).resize({ width: 16, height: 16 });
  tray = new Tray(icon);
  tray.setToolTip('DualZalo');
  tray.on('double-click', showDashboard);
  rebuildTrayMenu(serializeState());
}

function rebuildTrayMenu(state) {
  if (!tray) return;
  const items = [];

  items.push({ label: `DualZalo (${state.runningCount} running)`, enabled: false });
  items.push({ type: 'separator' });

  for (const profile of state.profiles) {
    if (profile.isRunning) {
      items.push({
        label: `${profile.name} — Running (PID ${profile.runningPID})`,
        submenu: [
          { label: 'Show Window', click: () => launcher.focusWindow(profile.runningPID) },
          { label: 'Graceful Stop', enabled: !profile.isStopping, click: () => stopProfile(profile) }
        ]
      });
    } else {
      items.push({
        label: `Launch ${profile.name}`,
        enabled: state.isZaloInstalled && !profile.isStopping,
        click: () => launchProfile(profile)
      });
    }
  }

  if (state.quickLaunch.shouldShowQuickLaunch || state.anyRunning) {
    items.push({ type: 'separator' });
    if (state.quickLaunch.shouldShowQuickLaunch) {
      items.push({
        label: state.quickLaunch.title,
        enabled: state.quickLaunch.canQuickLaunch,
        click: () => launchBoth()
      });
    }
    if (state.anyRunning) {
      items.push({
        label: 'Stop All',
        enabled: state.canStopAll,
        click: () => stopAll()
      });
    }
  }

  items.push({ type: 'separator' });
  items.push({ label: 'Open Dashboard', click: showDashboard });
  items.push({
    label: 'Quit DualZalo',
    click: () => {
      isQuitting = true;
      app.quit();
    }
  });

  tray.setContextMenu(Menu.buildFromTemplate(items));
}

function configureWebviewPermissions() {
  app.on('web-contents-created', (_event, contents) => {
    if (contents.getType() !== 'webview') return;

    contents.setWindowOpenHandler(({ url }) => {
      if (isAllowedZaloHost(url)) {
        contents.loadURL(url);
      } else {
        shell.openExternal(url);
      }
      return { action: 'deny' };
    });

    const ses = contents.session;
    if (ses && !ses.__dualzaloConfigured) {
      ses.__dualzaloConfigured = true;
      ses.setPermissionRequestHandler((_wc, permission, callback, details) => {
        const origin = details?.requestingUrl || '';
        if (isAllowedZaloHost(origin) && ['media', 'notifications', 'fullscreen', 'clipboard-sanitized-write'].includes(permission)) {
          callback(true);
          return;
        }
        callback(false);
      });
    }
  });
}

function registerIpc() {
  ipcMain.handle('dualzalo:getState', () => serializeState());
  ipcMain.handle('dualzalo:dismissBanner', () => {
    lastBanner = null;
    broadcastState();
  });
  ipcMain.handle('dualzalo:addProfile', (_e, payload) => {
    const created = store.addProfile(payload);
    if (created) {
      refreshDiskUsage(created);
      setBanner('success', `Created profile "${created.name}".`);
    }
  });
  ipcMain.handle('dualzalo:updateProfile', (_e, payload) => {
    store.updateProfile(payload);
    broadcastState();
  });
  ipcMain.handle('dualzalo:deleteProfile', async (_e, { id, removeData }) => {
    const profile = store.profiles.find((p) => p.id === id);
    if (!profile) return;
    if (runningPIDs.has(id)) {
      await stopProfile(profile);
    }
    if (removeData) {
      launcher.removeProfileData(profile);
    }
    store.deleteProfile(id);
    profileSizes.delete(id);
    setBanner('info', `Deleted profile "${profile.name}".`);
  });
  ipcMain.handle('dualzalo:launch', (_e, id) => {
    const profile = store.profiles.find((p) => p.id === id);
    if (profile) launchProfile(profile);
  });
  ipcMain.handle('dualzalo:launchBoth', () => launchBoth());
  ipcMain.handle('dualzalo:focus', async (_e, id) => {
    const pid = runningPIDs.get(id);
    if (!pid || !launcher.isProcessAlive(pid)) {
      runningPIDs.delete(id);
      broadcastState();
      return;
    }
    await launcher.focusWindow(pid);
  });
  ipcMain.handle('dualzalo:stop', async (_e, id) => {
    const profile = store.profiles.find((p) => p.id === id);
    if (profile) await stopProfile(profile);
  });
  ipcMain.handle('dualzalo:stopAll', () => stopAll());
  ipcMain.handle('dualzalo:createShortcut', async (_e, id) => {
    const profile = store.profiles.find((p) => p.id === id);
    if (!profile) return;
    try {
      const target = await launcher.createDesktopShortcut(profile);
      setBanner('success', `Created shortcut at ${target}`, target);
    } catch (err) {
      setBanner('error', err.message || String(err));
    }
  });
  ipcMain.handle('dualzalo:openFolder', (_e, id) => {
    const profile = store.profiles.find((p) => p.id === id);
    if (!profile) return;
    const dirs = launcher.prepareDirectories(profile);
    shell.openPath(dirs.profileRoot);
  });
  ipcMain.handle('dualzalo:showPath', (_e, targetPath) => {
    if (targetPath) shell.showItemInFolder(targetPath);
  });
  ipcMain.handle('dualzalo:clearCaches', (_e, id) => {
    const profile = store.profiles.find((p) => p.id === id);
    if (!profile) return;
    if (runningPIDs.has(id)) {
      setBanner('error', `Stop ${profile.name} before clearing its caches.`);
      return;
    }
    launcher.clearCaches(profile);
    refreshDiskUsage(profile);
    setBanner('success', `Cleared caches for ${profile.name}.`);
  });
  ipcMain.handle('dualzalo:refreshStorage', () => refreshAllDiskUsage());
  ipcMain.handle('dualzalo:pickZaloPath', async () => {
    const res = await dialog.showOpenDialog(mainWindow, {
      title: 'Select Zalo.exe',
      filters: [{ name: 'Executable', extensions: ['exe'] }],
      properties: ['openFile']
    });
    if (!res.canceled && res.filePaths[0]) {
      store.setCustomZaloPath(res.filePaths[0]);
      launcher.setCustomZaloPath(res.filePaths[0]);
      setBanner('success', `Using Zalo executable at ${res.filePaths[0]}`);
    }
  });
  ipcMain.handle('dualzalo:clearWebSession', async (_e, id) => {
    const ses = session.fromPartition(`persist:dualzalo-${id}`);
    await ses.clearStorageData();
  });
}

app.whenReady().then(() => {
  const baseDir = path.join(app.getPath('userData'));
  store = new ProfileStore({ baseDir });
  launcher = new ZaloWindowsLauncher({
    baseDir,
    customZaloPath: store.settings.customZaloPath
  });

  configureWebviewPermissions();
  registerIpc();
  createWindow();
  createTray();
  refreshAllDiskUsage();
  reconcileProcesses();

  monitorTimer = setInterval(reconcileProcesses, 2500);
});

app.on('before-quit', () => {
  isQuitting = true;
  if (monitorTimer) clearInterval(monitorTimer);
});

app.on('window-all-closed', () => {
  // Keep tray running unless user chose Quit DualZalo
});
