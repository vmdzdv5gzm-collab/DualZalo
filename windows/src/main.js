const path = require('node:path');
const { app, BrowserWindow, dialog, ipcMain, shell } = require('electron');
const { ProfileStore } = require('./core/ProfileStore');
const { ZaloWindowsLauncher } = require('./core/ZaloWindowsLauncher');
const { AppController } = require('./core/AppController');
const { TrayController } = require('./tray');
const { registerIpcHandlers } = require('./ipc');

const ICON_PATH = path.join(__dirname, '..', 'build', 'icon.png');

let mainWindow = null;
let trayController = null;
let controller = null;
let isQuitting = false;

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1060,
    height: 660,
    minWidth: 780,
    minHeight: 520,
    title: 'DualZalo',
    icon: ICON_PATH,
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false
    }
  });

  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  mainWindow.on('close', (event) => {
    if (!isQuitting && trayController && trayController.hasTray()) {
      event.preventDefault();
      mainWindow.hide();
    }
  });
}

function showDashboard() {
  if (!mainWindow || mainWindow.isDestroyed()) {
    createWindow();
    return;
  }
  if (mainWindow.isMinimized()) mainWindow.restore();
  mainWindow.show();
  mainWindow.focus();
}

app.whenReady().then(() => {
  const baseDir = path.join(app.getPath('userData'));
  const store = new ProfileStore({ baseDir });
  const launcher = new ZaloWindowsLauncher({
    baseDir,
    customZaloPath: store.settings.customZaloPath
  });
  controller = new AppController({ store, launcher });

  trayController = new TrayController({
    iconPath: ICON_PATH,
    controller,
    onOpenDashboard: showDashboard,
    onQuit: () => {
      isQuitting = true;
      app.quit();
    }
  });

  controller.on('state', (state) => {
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('dualzalo:state', state);
    }
    trayController.rebuild(state);
  });

  registerIpcHandlers({
    ipcMain,
    controller,
    dialog,
    shell,
    getMainWindow: () => mainWindow
  });
  createWindow();
  trayController.init(controller.serializeState());
  controller.refreshAllDiskUsage();
  controller.reconcileProcesses();
  controller.startMonitoring(2500);
});

app.on('before-quit', () => {
  isQuitting = true;
  if (controller) controller.stopMonitoring();
});

app.on('window-all-closed', () => {
  // Keep tray running unless user chose Quit DualZalo
});
