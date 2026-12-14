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
      lastLaunched: null,
      isSelected: true
    },
    {
      id: 'D0A10002-0000-4000-8000-000000000002',
      name: 'Zalo 2 — Work',
      colorHex: '#10B981',
      iconName: 'briefcase',
      autoLaunch: false,
      lastLaunched: null,
      isSelected: true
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

function writeJsonAtomic(filePath, data) {
  const dir = path.dirname(filePath);
  fs.mkdirSync(dir, { recursive: true });
  const tmp = path.join(dir, `.${path.basename(filePath)}.${process.pid}.tmp`);
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2), 'utf8');
  fs.renameSync(tmp, filePath);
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
          this.profiles = parsed.map((p) => ({
            ...p,
            isSelected: p.isSelected !== false
          }));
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
    writeJsonAtomic(this.profilesFile, this.profiles);
  }

  saveSettings() {
    writeJsonAtomic(this.settingsFile, this.settings);
  }

  setCustomZaloPath(filePath) {
    this.settings.customZaloPath = filePath || null;
    this.saveSettings();
  }

  addProfile({ name, colorHex = '#0068FF', iconName = 'person', autoLaunch = false, isSelected = true }) {
    const trimmed = String(name || '').trim();
    if (!trimmed) return null;

    const profile = {
      id: crypto.randomUUID().toUpperCase(),
      name: trimmed,
      colorHex,
      iconName,
      autoLaunch: Boolean(autoLaunch),
      lastLaunched: null,
      isSelected: isSelected !== false
    };
    this.profiles.push(profile);
    this.saveProfiles();
    return profile;
  }

  toggleSelection(id) {
    const profile = this.profiles.find((p) => p.id === id);
    if (!profile) return null;
    profile.isSelected = profile.isSelected === false;
    this.saveProfiles();
    return profile;
  }

  setAllSelected(selected) {
    const flag = Boolean(selected);
    let changed = false;
    for (const profile of this.profiles) {
      if ((profile.isSelected !== false) !== flag) {
        profile.isSelected = flag;
        changed = true;
      }
    }
    if (changed) {
      this.saveProfiles();
    }
    return this.profiles;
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
    const targets = this.profiles.filter((p) => p.isSelected !== false);
    const unlaunched = targets.filter((p) => !runningMap.has(p.id));
    const allTargetsRunning = targets.length > 0 && unlaunched.length === 0;
    const shouldShowQuickLaunch = this.profiles.length > 0 && !allTargetsRunning;

    let title = `Open all selected (${targets.length})`;
    if (targets.length === 0) {
      title = 'Select accounts to open';
    } else if (targets.some((p) => runningMap.has(p.id))) {
      title = unlaunched.length === 1 ? 'Open remaining (1)' : `Open remaining (${unlaunched.length})`;
    } else if (targets.length === 1) {
      title = 'Open selected (1)';
    }

    const anyStopping = targets.some((p) => stoppingSet.has(p.id));
    const canQuickLaunch = Boolean(isZaloInstalled) && targets.length > 0 && !allTargetsRunning && !anyStopping;
    let help;
    if (this.profiles.length === 0) {
      help = 'Create a profile to launch Zalo';
    } else if (targets.length === 0) {
      help = 'Select one or more profiles below to open them together';
    } else {
      help = 'Open ' + unlaunched.map((p) => p.name).join(', ');
    }

    return {
      targets,
      unlaunched,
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
