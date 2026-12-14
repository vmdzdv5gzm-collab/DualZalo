const EventEmitter = require('node:events');
const { COLOR_PRESETS, ICON_PRESETS } = require('./ProfileStore');

class AppController extends EventEmitter {
  constructor({ store, launcher }) {
    super();
    this.store = store;
    this.launcher = launcher;
    this.runningPIDs = new Map();
    this.stoppingIDs = new Set();
    this.profileSizes = new Map();
    this.banner = null;
    this.monitorTimer = null;
  }

  emitState() {
    this.emit('state', this.serializeState());
  }

  setBanner(kind, message, revealPath = null) {
    this.banner = {
      id: `${Date.now()}-${Math.random().toString(36).slice(2)}`,
      kind,
      message,
      revealPath
    };
    this.emitState();
  }

  dismissBanner() {
    this.banner = null;
    this.emitState();
  }

  serializeState() {
    const isZaloInstalled = this.launcher.isZaloInstalled();
    const quickLaunch = this.store.quickLaunchState(this.runningPIDs, this.stoppingIDs, isZaloInstalled);
    const selectedCount = this.store.profiles.filter((p) => p.isSelected !== false).length;
    const allSelected = this.store.profiles.length > 0 && selectedCount === this.store.profiles.length;

    return {
      profiles: this.store.profiles.map((p) => {
        const pid = this.runningPIDs.get(p.id) || null;
        return {
          ...p,
          isSelected: p.isSelected !== false,
          runningPID: pid,
          isRunning: Boolean(pid && this.launcher.isProcessAlive(pid)),
          isStopping: this.stoppingIDs.has(p.id),
          sizeBytes: this.profileSizes.has(p.id) ? this.profileSizes.get(p.id) : null,
          hasShortcut: this.launcher.shortcutExists(p)
        };
      }),
      isZaloInstalled,
      zaloPath: this.launcher.resolveZaloExecutable(),
      customZaloPath: this.store.settings.customZaloPath,
      runningCount: this.runningPIDs.size,
      anyRunning: this.runningPIDs.size > 0,
      selectedCount,
      allSelected,
      canStopAll: Array.from(this.runningPIDs.keys()).some((id) => !this.stoppingIDs.has(id)),
      quickLaunch: {
        shouldShowQuickLaunch: quickLaunch.shouldShowQuickLaunch,
        title: quickLaunch.title,
        canQuickLaunch: quickLaunch.canQuickLaunch,
        help: quickLaunch.help
      },
      banner: this.banner,
      presets: { colors: COLOR_PRESETS, icons: ICON_PRESETS }
    };
  }

  refreshDiskUsage(profile) {
    try {
      this.profileSizes.set(profile.id, this.launcher.calculateStorageSize(profile));
    } catch {
      this.profileSizes.set(profile.id, 0);
    }
  }

  refreshAllDiskUsage() {
    for (const profile of this.store.profiles) {
      this.refreshDiskUsage(profile);
    }
    this.emitState();
  }

  addProfile(payload) {
    const created = this.store.addProfile(payload);
    if (created) {
      this.refreshDiskUsage(created);
      this.setBanner('success', `Created profile "${created.name}".`);
    }
    return created;
  }

  updateProfile(payload) {
    const updated = this.store.updateProfile(payload);
    this.emitState();
    return updated;
  }

  async deleteProfile(id, removeData) {
    const profile = this.store.profiles.find((p) => p.id === id);
    if (!profile) return;
    if (this.runningPIDs.has(id)) {
      await this.stop(id);
    }
    if (removeData) {
      this.launcher.removeProfileData(profile);
    }
    this.store.deleteProfile(id);
    this.profileSizes.delete(id);
    this.setBanner('info', `Deleted profile "${profile.name}".`);
  }

  startProfileProcess(profile) {
    const pid = this.launcher.launch(profile, (exitedPid) => {
      if (this.runningPIDs.get(profile.id) === exitedPid) {
        this.runningPIDs.delete(profile.id);
      }
      this.refreshDiskUsage(profile);
      this.emitState();
    });
    this.runningPIDs.set(profile.id, pid);
    this.store.updateProfile({ id: profile.id, lastLaunched: new Date().toISOString() });
    this.refreshDiskUsage(profile);
    return pid;
  }

  launch(id) {
    const profile = this.store.profiles.find((p) => p.id === id);
    if (!profile) return;

    const existing = this.runningPIDs.get(profile.id);
    if (existing && this.launcher.isProcessAlive(existing)) {
      this.launcher.focusWindow(existing);
      return;
    }

    try {
      const pid = this.startProfileProcess(profile);
      this.setBanner('success', `Launched ${profile.name} (PID ${pid}).`);
    } catch (err) {
      this.setBanner('error', err.message || String(err));
    }
  }

  toggleSelection(id) {
    this.store.toggleSelection(id);
    this.emitState();
  }

  setAllSelected(selected) {
    this.store.setAllSelected(selected);
    this.emitState();
  }

  launchSelected() {
    const state = this.store.quickLaunchState(this.runningPIDs, this.stoppingIDs, this.launcher.isZaloInstalled());
    if (!state.canQuickLaunch) return;

    const launchedNames = [];
    for (const profile of state.unlaunched) {
      const existing = this.runningPIDs.get(profile.id);
      if (existing && this.launcher.isProcessAlive(existing)) continue;
      try {
        this.startProfileProcess(profile);
        launchedNames.push(profile.name);
      } catch (err) {
        this.setBanner('error', err.message || String(err));
        return;
      }
    }

    if (launchedNames.length > 0) {
      this.setBanner('success', `Launched ${launchedNames.join(', ')}.`);
    }
  }

  launchBoth() {
    this.launchSelected();
  }

  async focus(id) {
    const pid = this.runningPIDs.get(id);
    if (!pid || !this.launcher.isProcessAlive(pid)) {
      this.runningPIDs.delete(id);
      this.emitState();
      return false;
    }
    return this.launcher.focusWindow(pid);
  }

  async stop(id) {
    const profile = this.store.profiles.find((p) => p.id === id);
    const pid = this.runningPIDs.get(id);
    if (!profile || !pid || this.stoppingIDs.has(id)) return;

    this.stoppingIDs.add(id);
    this.emitState();

    const exited = await this.launcher.gracefulStop(pid, 5000);
    this.stoppingIDs.delete(id);

    if (exited || !this.launcher.isProcessAlive(pid)) {
      this.runningPIDs.delete(id);
      this.refreshDiskUsage(profile);
      this.setBanner('info', `Gracefully stopped ${profile.name}.`);
    } else {
      this.setBanner(
        'error',
        `${profile.name} (PID ${pid}) is still shutting down or waiting on a dialog. Close it directly to protect your chat database.`
      );
    }
  }

  async stopAll() {
    const activeIds = this.store.profiles
      .filter((p) => this.runningPIDs.has(p.id))
      .map((p) => p.id);
    await Promise.all(activeIds.map((id) => this.stop(id)));
  }

  async createShortcut(id) {
    const profile = this.store.profiles.find((p) => p.id === id);
    if (!profile) return;
    try {
      const target = await this.launcher.createDesktopShortcut(profile);
      this.setBanner('success', `Created shortcut at ${target}`, target);
    } catch (err) {
      this.setBanner('error', err.message || String(err));
    }
  }

  openFolderPath(id) {
    const profile = this.store.profiles.find((p) => p.id === id);
    if (!profile) return null;
    return this.launcher.prepareDirectories(profile).profileRoot;
  }

  clearCaches(id) {
    const profile = this.store.profiles.find((p) => p.id === id);
    if (!profile) return;
    if (this.runningPIDs.has(id)) {
      this.setBanner('error', `Stop ${profile.name} before clearing its caches.`);
      return;
    }
    this.launcher.clearCaches(profile);
    this.refreshDiskUsage(profile);
    this.setBanner('success', `Cleared caches for ${profile.name}.`);
  }

  setCustomZaloPath(filePath) {
    this.store.setCustomZaloPath(filePath);
    this.launcher.setCustomZaloPath(filePath);
    this.setBanner('success', `Using Zalo executable at ${filePath}`);
  }

  async reconcileProcesses() {
    const discovered = await this.launcher.discoverRunningProfilePIDs(this.store.profiles);
    let changed = false;

    for (const [id, pid] of this.runningPIDs.entries()) {
      if (!this.launcher.isProcessAlive(pid)) {
        this.runningPIDs.delete(id);
        changed = true;
      }
    }
    for (const [id, pid] of discovered.entries()) {
      if (this.runningPIDs.get(id) !== pid) {
        this.runningPIDs.set(id, pid);
        changed = true;
      }
    }

    if (changed) {
      this.emitState();
    }
  }

  startMonitoring(intervalMs = 2500) {
    this.stopMonitoring();
    this.reconcileProcesses();
    this.monitorTimer = setInterval(() => this.reconcileProcesses(), intervalMs);
  }

  stopMonitoring() {
    if (this.monitorTimer) {
      clearInterval(this.monitorTimer);
      this.monitorTimer = null;
    }
  }
}

module.exports = { AppController };
