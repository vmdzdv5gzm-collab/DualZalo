const { Menu, Tray, nativeImage } = require('electron');

/** Manages the Windows system tray icon and dynamic profile menu. */
class TrayController {
  constructor({ iconPath, controller, onOpenDashboard, onQuit }) {
    this.iconPath = iconPath;
    this.controller = controller;
    this.onOpenDashboard = onOpenDashboard;
    this.onQuit = onQuit;
    this.tray = null;
  }

  init(initialState) {
    const icon = nativeImage.createFromPath(this.iconPath).resize({ width: 16, height: 16 });
    this.tray = new Tray(icon);
    this.tray.setToolTip('DualZalo');
    this.tray.on('double-click', this.onOpenDashboard);
    this.rebuild(initialState);
  }

  hasTray() {
    return Boolean(this.tray);
  }

  rebuild(state) {
    if (!this.tray) return;
    const items = [
      { label: `DualZalo (${state.runningCount} running)`, enabled: false },
      { type: 'separator' }
    ];

    for (const profile of state.profiles) {
      if (profile.isRunning) {
        items.push({
          label: `${profile.name} — Running (PID ${profile.runningPID})`,
          submenu: [
            { label: 'Show Window', click: () => this.controller.focus(profile.id) },
            { label: 'Graceful Stop', enabled: !profile.isStopping, click: () => this.controller.stop(profile.id) }
          ]
        });
      } else {
        items.push({
          label: `Launch ${profile.name}`,
          enabled: state.isZaloInstalled && !profile.isStopping,
          click: () => this.controller.launch(profile.id)
        });
      }
    }

    if (state.quickLaunch.shouldShowQuickLaunch || state.anyRunning) {
      items.push({ type: 'separator' });
      if (state.quickLaunch.shouldShowQuickLaunch) {
        items.push({
          label: state.quickLaunch.title,
          enabled: state.quickLaunch.canQuickLaunch,
          click: () => this.controller.launchSelected()
        });
      }
      if (state.anyRunning) {
        items.push({
          label: 'Stop All',
          enabled: state.canStopAll,
          click: () => this.controller.stopAll()
        });
      }
    }

    items.push(
      { type: 'separator' },
      { label: 'Open Dashboard', click: this.onOpenDashboard },
      { label: 'Quit DualZalo', click: this.onQuit }
    );

    this.tray.setContextMenu(Menu.buildFromTemplate(items));
  }
}

module.exports = { TrayController };
