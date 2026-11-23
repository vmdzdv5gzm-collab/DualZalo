const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const crypto = require('node:crypto');

const COLOR_PRESETS = [
  { name: 'Zalo Blue', hex: '#0068FF' },
  { name: 'Emerald', hex: '#10B981' },
  { name: 'Indigo', hex: '#6366F1' },
  { name: 'Amber', hex: '#F59E0B' },
  { name: 'Rose', hex: '#F43F5E' },
  { name: 'Purple', hex: '#A855F7' },
  { name: 'Teal', hex: '#14B8A6' }
];

const ICON_PRESETS = [
  { id: 'person', label: 'Person' },
  { id: 'briefcase', label: 'Briefcase' },
  { id: 'building', label: 'Work' },
  { id: 'star', label: 'Star' },
  { id: 'bolt', label: 'Fast' },
  { id: 'cart', label: 'Shop' },
  { id: 'headphones', label: 'Support' },
  { id: 'shield', label: 'Private' }
];

function defaultProfiles() {
  return [
    {
      id: 'D0A10001-0000-4000-8000-000000000001',
      name: 'Zalo 1 — Personal',
      colorHex: '#0068FF',
      iconName: 'person',
      autoLaunch: false,
      lastLaunched: null
    },
    {
      id: 'D0A10002-0000-4000-8000-000000000002',
      name: 'Zalo 2 — Work',
      colorHex: '#10B981',
      iconName: 'briefcase',
      autoLaunch: false,
      lastLaunched: null
    }
  ];
}

function sanitizeBundleName(name) {
  const cleaned = String(name || '')
    .replace(/[/:\\"?*|<>]/g, '-')
    .trim();
  return cleaned || 'Profile';
}

function defaultBaseDir(env = process.env) {
  if (env.APPDATA) {
    return path.join(env.APPDATA, 'DualZalo');
  }
  return path.join(os.homedir(), 'AppData', 'Roaming', 'DualZalo');
}

class ProfileStore {
  constructor({ baseDir = defaultBaseDir() } = {}) {
    this.baseDir = baseDir;
    this.profilesFile = path.join(baseDir, 'profiles.json');
    this.settingsFile = path.join(baseDir, 'settings.json');
    this.profiles = [];
    this.settings = { customZaloPath: null };
    this.loadOrInitialize();
  }

  loadOrInitialize() {
    fs.mkdirSync(this.baseDir, { recursive: true });
    if (fs.existsSync(this.settingsFile)) {
      try {
        const raw = JSON.parse(fs.readFileSync(this.settingsFile, 'utf8'));
        this.settings = { customZaloPath: raw.customZaloPath || null };
      } catch {
        this.settings = { customZaloPath: null };
      }
    }

    if (fs.existsSync(this.profilesFile)) {
      try {
        const parsed = JSON.parse(fs.readFileSync(this.profilesFile, 'utf8'));
        if (Array.isArray(parsed)) {
          this.profiles = parsed;
          return;
        }
      } catch {
        // Fall through to defaults if profiles.json is unreadable
      }
    }

    this.profiles = defaultProfiles();
    this.saveProfiles();
  }

  saveProfiles() {
    fs.mkdirSync(this.baseDir, { recursive: true });
    const tmp = path.join(this.baseDir, `.profiles.${process.pid}.tmp`);
    fs.writeFileSync(tmp, JSON.stringify(this.profiles, null, 2), 'utf8');
    fs.renameSync(tmp, this.profilesFile);
  }

  saveSettings() {
    fs.mkdirSync(this.baseDir, { recursive: true });
    const tmp = path.join(this.baseDir, `.settings.${process.pid}.tmp`);
    fs.writeFileSync(tmp, JSON.stringify(this.settings, null, 2), 'utf8');
    fs.renameSync(tmp, this.settingsFile);
  }

  setCustomZaloPath(filePath) {
    this.settings.customZaloPath = filePath || null;
    this.saveSettings();
  }

  addProfile({ name, colorHex = '#0068FF', iconName = 'person', autoLaunch = false }) {
    const trimmed = String(name || '').trim();
    if (!trimmed) return null;

    const profile = {
      id: crypto.randomUUID().toUpperCase(),
      name: trimmed,
      colorHex,
      iconName,
      autoLaunch: Boolean(autoLaunch),
      lastLaunched: null
    };
    this.profiles.push(profile);
    this.saveProfiles();
    return profile;
  }

  updateProfile(updated) {
    const idx = this.profiles.findIndex((p) => p.id === updated.id);
    if (idx === -1) return null;
    this.profiles[idx] = { ...this.profiles[idx], ...updated };
    this.saveProfiles();
    return this.profiles[idx];
  }

  deleteProfile(id) {
    const idx = this.profiles.findIndex((p) => p.id === id);
    if (idx === -1) return null;
    const [removed] = this.profiles.splice(idx, 1);
    this.saveProfiles();
    return removed;
  }

  quickLaunchState(runningMap, stoppingSet, isZaloInstalled) {
    const targets = this.profiles.slice(0, 2);
    const allTargetsRunning = targets.length > 0 && targets.every((p) => runningMap.has(p.id));
    const shouldShowQuickLaunch = targets.length > 0 && !allTargetsRunning;

    let title = 'Launch both';
    if (targets.some((p) => runningMap.has(p.id))) {
      title = 'Launch remaining';
    } else if (this.profiles.length === 1) {
      title = 'Launch profile';
    } else if (this.profiles.length >= 3) {
      title = 'Launch first two';
    }

    const anyStopping = targets.some((p) => stoppingSet.has(p.id));
    const canQuickLaunch = Boolean(isZaloInstalled) && shouldShowQuickLaunch && !anyStopping;
    const help = targets.length === 0
      ? 'Create a profile to launch Zalo'
      : 'Launch ' + targets.filter((p) => !runningMap.has(p.id)).map((p) => p.name).join(' and ');

    return {
      targets,
      shouldShowQuickLaunch,
      title,
      canQuickLaunch,
      help
    };
  }
}

module.exports = {
  COLOR_PRESETS,
  ICON_PRESETS,
  ProfileStore,
  defaultBaseDir,
  defaultProfiles,
  sanitizeBundleName
};
