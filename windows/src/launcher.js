const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { execFile, spawn } = require('node:child_process');
const { promisify } = require('node:util');
const { defaultBaseDir, sanitizeBundleName } = require('./profiles');

const execFileAsync = promisify(execFile);

class ZaloWindowsLauncher {
  constructor({
    baseDir = defaultBaseDir(),
    customZaloPath = null,
    env = process.env,
    realHomeDir = os.homedir(),
    platform = process.platform,
    spawnImpl = spawn,
    execFileImpl = execFileAsync
  } = {}) {
    this.baseDir = baseDir;
    this.customZaloPath = customZaloPath;
    this.env = env;
    this.realHomeDir = realHomeDir;
    this.platform = platform;
    this.spawnImpl = spawnImpl;
    this.execFileImpl = execFileImpl;
  }

  setCustomZaloPath(filePath) {
    this.customZaloPath = filePath || null;
  }

  candidateZaloPaths() {
    const localAppData = this.env.LOCALAPPDATA || path.join(this.realHomeDir, 'AppData', 'Local');
    const programFiles = this.env.ProgramFiles || 'C:\\Program Files';
    const programFilesX86 = this.env['ProgramFiles(x86)'] || 'C:\\Program Files (x86)';

    return [
      path.join(localAppData, 'Programs', 'Zalo', 'Zalo.exe'),
      path.join(localAppData, 'Zalo', 'Zalo.exe'),
      path.join(localAppData, 'ZaloPC', 'Zalo.exe'),
      path.join(programFiles, 'Zalo', 'Zalo.exe'),
      path.join(programFilesX86, 'Zalo', 'Zalo.exe')
    ];
  }

  resolveZaloExecutable() {
    if (this.customZaloPath && fs.existsSync(this.customZaloPath)) {
      return this.customZaloPath;
    }
    for (const candidate of this.candidateZaloPaths()) {
      if (fs.existsSync(candidate)) {
        return candidate;
      }
    }
    return null;
  }

  isZaloInstalled() {
    return this.resolveZaloExecutable() !== null;
  }

  directories(profile) {
    const profileRoot = path.join(this.baseDir, 'Profiles', profile.id);
    const home = path.join(profileRoot, 'Home');
    const appDataRoaming = path.join(home, 'AppData', 'Roaming');
    const appDataLocal = path.join(home, 'AppData', 'Local');
    const userData = path.join(profileRoot, 'UserData');
    const tmp = path.join(profileRoot, 'Tmp');

    return {
      profileRoot,
      home,
      appDataRoaming,
      appDataLocal,
      userData,
      tmp
    };
  }

  prepareDirectories(profile) {
    const dirs = this.directories(profile);
    for (const dir of [
      dirs.profileRoot,
      dirs.home,
      dirs.appDataRoaming,
      dirs.appDataLocal,
      dirs.userData,
      dirs.tmp
    ]) {
      fs.mkdirSync(dir, { recursive: true });
    }

    // Junctions on Windows let Zalo's file picker open the user's normal Downloads/Desktop/Documents.
    if (this.platform === 'win32') {
      for (const folder of ['Downloads', 'Desktop', 'Documents']) {
        const source = path.join(this.realHomeDir, folder);
        const dest = path.join(dirs.home, folder);
        if (fs.existsSync(source) && !fs.existsSync(dest)) {
          try {
            fs.symlinkSync(source, dest, 'junction');
          } catch {
            // Non-fatal if junction cannot be created
          }
        }
      }
    }

    return dirs;
  }

  buildLaunchConfig(profile, baseEnv = this.env) {
    const dirs = this.directories(profile);
    return {
      executablePath: this.resolveZaloExecutable(),
      args: [`--user-data-dir=${dirs.userData}`],
      env: {
        ...baseEnv,
        USERPROFILE: dirs.home,
        HOME: dirs.home,
        APPDATA: dirs.appDataRoaming,
        LOCALAPPDATA: dirs.appDataLocal,
        TEMP: dirs.tmp,
        TMP: dirs.tmp,
        ZALO_PROFILE_ID: profile.id
      },
      dirs
    };
  }

  launch(profile, onExit) {
    const exePath = this.resolveZaloExecutable();
    if (!exePath) {
      throw new Error('Zalo.exe was not found. Install Zalo PC or select Zalo.exe manually.');
    }

    this.prepareDirectories(profile);
    const config = this.buildLaunchConfig(profile);

    const child = this.spawnImpl(exePath, config.args, {
      env: config.env,
      detached: true,
      stdio: 'ignore',
      windowsHide: false
    });

    child.unref();
    if (typeof onExit === 'function') {
      child.once('exit', (code) => onExit(child.pid, code));
    }
    return child.pid;
  }

  isProcessAlive(pid) {
    if (!pid || pid <= 0) return false;
    try {
      process.kill(pid, 0);
      return true;
    } catch (err) {
      return err && err.code === 'EPERM';
    }
  }

  async discoverRunningProfilePIDs(profiles) {
    if (this.platform !== 'win32' || profiles.length === 0) return new Map();

    const script =
      "Get-CimInstance Win32_Process -Filter \"Name='Zalo.exe'\" | Select-Object ProcessId,CommandLine | ConvertTo-Json -Compress";
    try {
      const { stdout } = await this.execFileImpl('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        script
      ]);
      const trimmed = (stdout || '').trim();
      if (!trimmed) return new Map();

      const parsed = JSON.parse(trimmed);
      const list = Array.isArray(parsed) ? parsed : [parsed];
      const result = new Map();

      for (const proc of list) {
        const pid = Number(proc.ProcessId);
        const cmd = String(proc.CommandLine || '');
        if (!pid || !cmd) continue;

        for (const profile of profiles) {
          const dirs = this.directories(profile);
          const flag = `--user-data-dir=${dirs.userData}`;
          if (cmd.toLowerCase().includes(flag.toLowerCase())) {
            result.set(profile.id, pid);
            break;
          }
        }
      }
      return result;
    } catch {
      return new Map();
    }
  }

  async gracefulStop(pid, timeoutMs = 5000) {
    if (!this.isProcessAlive(pid)) return true;

    if (this.platform === 'win32') {
      try {
        await this.execFileImpl('powershell.exe', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          `$p = Get-Process -Id ${Number(pid)} -ErrorAction SilentlyContinue; if ($p) { $null = $p.CloseMainWindow() }`
        ]);
      } catch {
        // Ignore and fall back to polling
      }
    } else {
      try {
        process.kill(pid, 'SIGTERM');
      } catch {
        // Ignore
      }
    }

    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      if (!this.isProcessAlive(pid)) return true;
      await new Promise((r) => setTimeout(r, 150));
    }
    return !this.isProcessAlive(pid);
  }

  async focusWindow(pid) {
    if (this.platform !== 'win32' || !this.isProcessAlive(pid)) return false;

    const ps = `
      Add-Type @"
        using System;
        using System.Runtime.InteropServices;
        public class Win32Focus {
          [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);
          [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
        }
"@
      $p = Get-Process -Id ${Number(pid)} -ErrorAction SilentlyContinue
      if ($p -and $p.MainWindowHandle -ne 0) {
        [Win32Focus]::ShowWindowAsync($p.MainWindowHandle, 9) | Out-Null
        [Win32Focus]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
      }
    `;
    try {
      await this.execFileImpl('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', ps]);
      return true;
    } catch {
      return false;
    }
  }

  shortcutPath(profile) {
    const desktop = path.join(this.realHomeDir, 'Desktop');
    return path.join(desktop, `Zalo - ${sanitizeBundleName(profile.name)}.lnk`);
  }

  shortcutExists(profile) {
    return fs.existsSync(this.shortcutPath(profile));
  }

  async createDesktopShortcut(profile) {
    const exePath = this.resolveZaloExecutable();
    if (!exePath) {
      throw new Error('Zalo.exe was not found. Install Zalo PC or select Zalo.exe first.');
    }

    const dirs = this.prepareDirectories(profile);
    const vbsPath = path.join(dirs.profileRoot, 'launch.vbs');
    const esc = (s) => String(s).replace(/"/g, '""');

    const vbs = [
      'Set sh = CreateObject("WScript.Shell")',
      'Set env = sh.Environment("PROCESS")',
      `env("USERPROFILE") = "${esc(dirs.home)}"`,
      `env("HOME") = "${esc(dirs.home)}"`,
      `env("APPDATA") = "${esc(dirs.appDataRoaming)}"`,
      `env("LOCALAPPDATA") = "${esc(dirs.appDataLocal)}"`,
      `env("TEMP") = "${esc(dirs.tmp)}"`,
      `env("TMP") = "${esc(dirs.tmp)}"`,
      `env("ZALO_PROFILE_ID") = "${esc(profile.id)}"`,
      `cmd = """${esc(exePath)}"" --user-data-dir=""${esc(dirs.userData)}"""`,
      'sh.Run cmd, 1, False'
    ].join('\r\n');

    fs.writeFileSync(vbsPath, vbs, 'utf8');

    const lnkPath = this.shortcutPath(profile);
    if (this.platform === 'win32') {
      const psEsc = (s) => String(s).replace(/'/g, "''");
      const ps = `
        $ws = New-Object -ComObject WScript.Shell
        $sc = $ws.CreateShortcut('${psEsc(lnkPath)}')
        $sc.TargetPath = 'wscript.exe'
        $sc.Arguments = '"${psEsc(vbsPath)}"'
        $sc.WorkingDirectory = '${psEsc(path.dirname(exePath))}'
        $sc.IconLocation = '${psEsc(exePath)},0'
        $sc.Description = 'Launch ${psEsc(profile.name)} in an isolated DualZalo sandbox'
        $sc.Save()
      `;
      await this.execFileImpl('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', ps]);
    }
    return lnkPath;
  }

  calculateStorageSize(profile) {
    const root = this.directories(profile).profileRoot;
    if (!fs.existsSync(root)) return 0;

    let total = 0;
    const stack = [root];
    while (stack.length > 0) {
      const current = stack.pop();
      let entries;
      try {
        entries = fs.readdirSync(current, { withFileTypes: true });
      } catch {
        continue;
      }

      for (const entry of entries) {
        const full = path.join(current, entry.name);
        let stat;
        try {
          stat = fs.lstatSync(full);
        } catch {
          continue;
        }
        if (stat.isSymbolicLink()) continue;
        if (stat.isDirectory()) {
          stack.push(full);
        } else if (stat.isFile()) {
          total += stat.size;
        }
      }
    }
    return total;
  }

  clearCaches(profile) {
    const dirs = this.directories(profile);
    const cacheDirs = [
      path.join(dirs.userData, 'Cache'),
      path.join(dirs.userData, 'Code Cache'),
      path.join(dirs.userData, 'GPUCache'),
      path.join(dirs.userData, 'DawnCache'),
      path.join(dirs.appDataRoaming, 'ZaloData', 'Cache'),
      path.join(dirs.appDataRoaming, 'ZaloData', 'Code Cache'),
      path.join(dirs.appDataRoaming, 'ZaloData', 'GPUCache'),
      path.join(dirs.appDataLocal, 'ZaloPC', 'Cache'),
      dirs.tmp
    ];

    for (const target of cacheDirs) {
      if (!fs.existsSync(target)) continue;
      for (const item of fs.readdirSync(target)) {
        fs.rmSync(path.join(target, item), { recursive: true, force: true });
      }
    }
  }

  removeProfileData(profile) {
    const root = this.directories(profile).profileRoot;
    if (fs.existsSync(root)) {
      fs.rmSync(root, { recursive: true, force: true });
    }
  }
}

module.exports = {
  ZaloWindowsLauncher
};
