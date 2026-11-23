const ICON_GLYPHS = {
  person: '👤',
  briefcase: '💼',
  building: '🏢',
  star: '⭐',
  bolt: '⚡',
  cart: '🛒',
  headphones: '🎧',
  shield: '🛡️'
};

let appState = null;
let currentPage = 'desktop';
let openMenuId = null;
let modalState = { mode: 'create', id: null, colorHex: '#6366F1', iconName: 'person' };
let webSelection = { left: null, right: null };
let toastTimer = null;

function formatBytes(bytes) {
  if (bytes === null || bytes === undefined) return 'Calculating…';
  if (bytes === 0) return '0 KB';
  const units = ['B', 'KB', 'MB', 'GB'];
  let val = bytes;
  let idx = 0;
  while (val >= 1024 && idx < units.length - 1) {
    val /= 1024;
    idx += 1;
  }
  return `${val >= 10 || idx <= 1 ? Math.round(val) : val.toFixed(1)} ${units[idx]}`;
}

function glyph(iconName) {
  return ICON_GLYPHS[iconName] || '👤';
}

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function switchPage(page) {
  currentPage = page;
  document.querySelectorAll('.nav-item').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.page === page);
  });
  document.querySelectorAll('.page').forEach((sec) => {
    sec.classList.toggle('active', sec.id === `page-${page}`);
  });
  const titles = { desktop: 'Desktop', web: 'Split View', storage: 'Storage' };
  document.getElementById('page-title').textContent = titles[page] || 'Desktop';
  if (page === 'web') renderWebPanes();
}

function renderSidebar() {
  const list = document.getElementById('sidebar-profiles');
  list.innerHTML = '';
  for (const p of appState.profiles) {
    const row = el('button', 'sidebar-profile-row');
    const badge = el('div', 'profile-badge small', glyph(p.iconName));
    badge.style.background = p.colorHex;
    const name = el('span', 'sidebar-profile-name', p.name);
    const dot = el('span', p.isRunning ? 'dot live' : 'dot');
    row.append(badge, name, dot);
    row.onclick = () => {
      switchPage('desktop');
      if (p.isRunning) window.dualzalo.focus(p.id);
    };
    list.appendChild(row);
  }

  document.getElementById('sidebar-subtitle').textContent = `${appState.runningCount} running`;
  const statusDot = document.getElementById('zalo-status-dot');
  statusDot.classList.toggle('installed', appState.isZaloInstalled);
  document.getElementById('zalo-status-text').textContent = appState.isZaloInstalled ? 'Installed' : 'Not found';
}

function renderHeaderAndHero() {
  const countText = appState.profiles.length === 1 ? '1 profile' : `${appState.profiles.length} profiles`;
  const sub = `${countText} · ${appState.runningCount} running`;
  document.getElementById('page-subtitle').textContent = sub;
  document.getElementById('hero-meta').textContent = sub;

  const ql = appState.quickLaunch;
  const topLaunch = document.getElementById('btn-top-launchboth');
  const heroLaunch = document.getElementById('btn-hero-launchboth');
  const topStop = document.getElementById('btn-top-stopall');
  const heroStop = document.getElementById('btn-hero-stopall');

  topLaunch.classList.toggle('hidden', !ql.shouldShowQuickLaunch);
  heroLaunch.classList.toggle('hidden', !ql.shouldShowQuickLaunch);
  topLaunch.textContent = ql.title;
  heroLaunch.textContent = ql.title;
  topLaunch.disabled = !ql.canQuickLaunch;
  heroLaunch.disabled = !ql.canQuickLaunch;
  topLaunch.title = ql.help;
  heroLaunch.title = ql.help;

  topStop.classList.toggle('hidden', !appState.anyRunning);
  heroStop.classList.toggle('hidden', !appState.anyRunning);
  topStop.disabled = !appState.canStopAll;
  heroStop.disabled = !appState.canStopAll;

  document.getElementById('missing-zalo-banner').classList.toggle('hidden', appState.isZaloInstalled);
}

function renderProfilesGrid() {
  const grid = document.getElementById('profiles-grid');
  grid.innerHTML = '';

  for (const p of appState.profiles) {
    const card = el('div', 'glass-card profile-card');
    if (p.isRunning) card.style.borderColor = p.colorHex;

    const top = el('div', 'card-top');
    const badge = el('div', 'profile-badge', glyph(p.iconName));
    badge.style.background = p.colorHex;

    const pill = el('div', p.isRunning && !p.isStopping ? 'status-pill live' : 'status-pill');
    const pulse = el('span', 'pulse');
    const pillText = el('span', '', p.isStopping ? 'Stopping…' : p.isRunning ? 'Running' : 'Stopped');
    pill.append(pulse, pillText);
    top.append(badge, pill);

    const titleRow = el('div', 'card-title-row');
    const title = el('div', 'card-title', p.name);
    titleRow.appendChild(title);
    if (p.hasShortcut) {
      titleRow.appendChild(el('span', 'dock-tag', 'Shortcut'));
    }

    const meta = el('div', 'card-meta');
    const leftMeta = p.isRunning && p.runningPID
      ? `PID ${p.runningPID}`
      : p.lastLaunched ? `Opened ${new Date(p.lastLaunched).toLocaleDateString()}` : 'Ready to launch';
    meta.append(el('span', '', leftMeta), el('span', '', formatBytes(p.sizeBytes)));

    const divider = el('div', 'card-divider');

    const actions = el('div', 'card-actions');
    const primary = el('button', 'pill-btn primary-btn');
    if (p.isRunning) {
      primary.className += ' pill-soft';
      primary.style.color = p.colorHex;
      primary.textContent = 'Show Window';
      primary.onclick = () => window.dualzalo.focus(p.id);
    } else {
      primary.style.background = p.colorHex;
      primary.style.color = '#fff';
      primary.textContent = 'Launch Zalo';
      primary.disabled = !appState.isZaloInstalled || p.isStopping;
      primary.onclick = () => window.dualzalo.launch(p.id);
    }
    actions.appendChild(primary);

    if (p.isRunning) {
      const stopBtn = el('button', 'pill-btn pill-danger', 'Stop');
      stopBtn.disabled = p.isStopping;
      stopBtn.onclick = () => window.dualzalo.stop(p.id);
      actions.appendChild(stopBtn);
    }

    const moreBtn = el('button', 'pill-btn pill-subtle', '•••');
    moreBtn.onclick = (e) => {
      e.stopPropagation();
      openMenuId = openMenuId === p.id ? null : p.id;
      renderProfilesGrid();
    };
    actions.appendChild(moreBtn);

    if (openMenuId === p.id) {
      const menu = el('div', 'more-menu');
      const items = [
        ['Edit Profile…', () => openModal('edit', p)],
        ['Show Profile Folder', () => window.dualzalo.openFolder(p.id)],
        [p.hasShortcut ? 'Rebuild Desktop Shortcut' : 'Create Desktop Shortcut', () => window.dualzalo.createShortcut(p.id), !appState.isZaloInstalled]
      ];
      for (const [label, fn, disabled] of items) {
        const b = el('button', '', label);
        b.disabled = Boolean(disabled);
        b.onclick = () => { openMenuId = null; fn(); };
        menu.appendChild(b);
      }
      menu.appendChild(document.createElement('hr'));
      const clearBtn = el('button', '', 'Clear Caches');
      clearBtn.disabled = p.isRunning || p.isStopping;
      clearBtn.onclick = () => { openMenuId = null; window.dualzalo.clearCaches(p.id); };
      const delBtn = el('button', 'danger', 'Delete Profile & Data');
      delBtn.onclick = () => {
        openMenuId = null;
        if (confirm(`Delete "${p.name}" and its isolated data folder?`)) {
          window.dualzalo.deleteProfile(p.id, true);
        }
      };
      menu.append(clearBtn, delBtn);
      actions.appendChild(menu);
    }

    card.append(top, titleRow, meta, divider, actions);
    grid.appendChild(card);
  }
}

function renderStorage() {
  const total = appState.profiles.reduce((s, p) => s + (p.sizeBytes || 0), 0);
  const countLabel = appState.profiles.length === 1 ? '1 profile' : `${appState.profiles.length} profiles`;
  document.getElementById('storage-total').textContent = `${formatBytes(total)} across ${countLabel}`;

  const bar = document.getElementById('storage-bar');
  const legend = document.getElementById('storage-legend');
  bar.innerHTML = '';
  legend.innerHTML = '';

  for (const p of appState.profiles) {
    if (total > 0 && p.sizeBytes > 0) {
      const seg = el('div', 'storage-segment');
      seg.style.width = `${Math.max(3, (p.sizeBytes / total) * 100)}%`;
      seg.style.background = p.colorHex;
      bar.appendChild(seg);
    }
    const item = el('span', 'legend-item');
    const dot = el('span', 'legend-dot');
    dot.style.background = p.colorHex;
    item.append(dot, el('span', '', `${p.name} (${formatBytes(p.sizeBytes)})`));
    legend.appendChild(item);
  }

  const list = document.getElementById('storage-list');
  list.innerHTML = '';
  for (const p of appState.profiles) {
    const row = el('div', 'storage-row');
    const badge = el('div', 'profile-badge medium', glyph(p.iconName));
    badge.style.background = p.colorHex;
    const info = el('div', 'storage-row-info');
    info.append(el('div', 'storage-row-name', p.name), el('div', 'muted-text', formatBytes(p.sizeBytes)));
    const showBtn = el('button', 'pill-btn pill-subtle', 'Show Folder');
    showBtn.onclick = () => window.dualzalo.openFolder(p.id);
    const clearBtn = el('button', 'pill-btn pill-subtle', 'Clear Caches');
    clearBtn.disabled = p.isRunning || p.isStopping;
    clearBtn.onclick = () => window.dualzalo.clearCaches(p.id);
    row.append(badge, info, showBtn, clearBtn);
    list.appendChild(row);
  }
}

function resolveWebSelection() {
  const ids = appState.profiles.map((p) => p.id);
  const left = ids.includes(webSelection.left) ? webSelection.left : ids[0] || null;
  const right = (ids.includes(webSelection.right) && webSelection.right !== left)
    ? webSelection.right
    : ids.find((id) => id !== left) || left;
  webSelection = { left, right };
}

function renderWebPanes() {
  if (!appState || appState.profiles.length === 0) return;
  resolveWebSelection();

  for (const side of ['left', 'right']) {
    const profileId = webSelection[side];
    const profile = appState.profiles.find((p) => p.id === profileId) || appState.profiles[0];
    const select = document.getElementById(`web-select-${side}`);
    select.innerHTML = '';
    for (const p of appState.profiles) {
      const opt = document.createElement('option');
      opt.value = p.id;
      opt.textContent = p.name;
      opt.selected = p.id === profile.id;
      select.appendChild(opt);
    }
    const badge = document.getElementById(`web-badge-${side}`);
    badge.className = 'profile-badge small';
    badge.textContent = glyph(profile.iconName);
    badge.style.background = profile.colorHex;

    const webview = document.getElementById(`webview-${side}`);
    const targetPartition = `persist:dualzalo-${profile.id}`;
    if (webview.getAttribute('partition') !== targetPartition) {
      webview.setAttribute('partition', targetPartition);
      webview.src = 'https://chat.zalo.me';
    }
  }
}

function renderBanner() {
  const toast = document.getElementById('toast');
  const banner = appState.banner;
  if (!banner) {
    toast.classList.add('hidden');
    return;
  }
  toast.className = `toast ${banner.kind}`;
  document.getElementById('toast-text').textContent = banner.message;
  const revealBtn = document.getElementById('toast-reveal');
  revealBtn.classList.toggle('hidden', !banner.revealPath);
  revealBtn.onclick = () => window.dualzalo.showPath(banner.revealPath);

  if (toastTimer) clearTimeout(toastTimer);
  if (banner.kind !== 'error') {
    toastTimer = setTimeout(() => window.dualzalo.dismissBanner(), 4000);
  }
}

function renderAll() {
  if (!appState) return;
  renderSidebar();
  renderHeaderAndHero();
  renderProfilesGrid();
  renderStorage();
  renderBanner();
  if (currentPage === 'web') renderWebPanes();
}

function openModal(mode, profile = null) {
  modalState = {
    mode,
    id: profile ? profile.id : null,
    colorHex: profile ? profile.colorHex : '#6366F1',
    iconName: profile ? profile.iconName : 'person'
  };
  document.getElementById('input-profile-name').value = profile ? profile.name : '';
  document.getElementById('btn-modal-save').textContent = mode === 'create' ? 'Create Profile' : 'Save Changes';
  renderModalPreview();
  document.getElementById('modal-backdrop').classList.remove('hidden');
  document.getElementById('input-profile-name').focus();
}

function renderModalPreview() {
  const nameVal = document.getElementById('input-profile-name').value.trim();
  document.getElementById('modal-title').textContent = nameVal || (modalState.mode === 'create' ? 'New Profile' : 'Edit Profile');
  const previewBadge = document.getElementById('modal-preview-badge');
  previewBadge.style.background = modalState.colorHex;
  previewBadge.textContent = glyph(modalState.iconName);

  const colorsRow = document.getElementById('modal-colors');
  colorsRow.innerHTML = '';
  for (const c of appState.presets.colors) {
    const btn = el('button', 'swatch-btn' + (c.hex === modalState.colorHex ? ' selected' : ''), c.hex === modalState.colorHex ? '✓' : '');
    btn.style.background = c.hex;
    btn.title = c.name;
    btn.onclick = () => { modalState.colorHex = c.hex; renderModalPreview(); };
    colorsRow.appendChild(btn);
  }

  const iconsRow = document.getElementById('modal-icons');
  iconsRow.innerHTML = '';
  for (const icon of appState.presets.icons) {
    const selected = icon.id === modalState.iconName;
    const btn = el('button', 'icon-choice' + (selected ? ' selected' : ''), glyph(icon.id));
    if (selected) btn.style.background = modalState.colorHex;
    btn.title = icon.label;
    btn.onclick = () => { modalState.iconName = icon.id; renderModalPreview(); };
    iconsRow.appendChild(btn);
  }
}

document.addEventListener('DOMContentLoaded', async () => {
  document.querySelectorAll('.nav-item').forEach((btn) => {
    btn.onclick = () => switchPage(btn.dataset.page);
  });

  document.addEventListener('click', () => {
    if (openMenuId !== null) {
      openMenuId = null;
      renderProfilesGrid();
    }
  });

  document.getElementById('btn-new-profile').onclick = () => openModal('create');
  document.getElementById('btn-inline-new').onclick = () => openModal('create');
  document.getElementById('btn-top-launchboth').onclick = () => window.dualzalo.launchBoth();
  document.getElementById('btn-hero-launchboth').onclick = () => window.dualzalo.launchBoth();
  document.getElementById('btn-top-stopall').onclick = () => window.dualzalo.stopAll();
  document.getElementById('btn-hero-stopall').onclick = () => window.dualzalo.stopAll();
  document.getElementById('btn-refresh-storage').onclick = () => window.dualzalo.refreshStorage();
  document.getElementById('btn-pick-zalo').onclick = () => window.dualzalo.pickZaloPath();
  document.getElementById('btn-locate-zalo').onclick = () => window.dualzalo.pickZaloPath();
  document.getElementById('btn-switch-web').onclick = () => switchPage('web');
  document.getElementById('toast-close').onclick = () => window.dualzalo.dismissBanner();

  document.getElementById('input-profile-name').oninput = renderModalPreview;
  document.getElementById('btn-modal-cancel').onclick = () => document.getElementById('modal-backdrop').classList.add('hidden');
  document.getElementById('btn-modal-save').onclick = async () => {
    const name = document.getElementById('input-profile-name').value.trim();
    if (!name) return;
    if (modalState.mode === 'create') {
      await window.dualzalo.addProfile({ name, colorHex: modalState.colorHex, iconName: modalState.iconName });
    } else {
      await window.dualzalo.updateProfile({ id: modalState.id, name, colorHex: modalState.colorHex, iconName: modalState.iconName });
    }
    document.getElementById('modal-backdrop').classList.add('hidden');
  };

  for (const side of ['left', 'right']) {
    const other = side === 'left' ? 'right' : 'left';
    document.getElementById(`web-select-${side}`).onchange = (e) => {
      const nextId = e.target.value;
      if (nextId === webSelection[other]) webSelection[other] = webSelection[side];
      webSelection[side] = nextId;
      renderWebPanes();
    };
    const wv = document.getElementById(`webview-${side}`);
    wv.addEventListener('did-navigate', (e) => {
      try { document.getElementById(`web-url-${side}`).textContent = new URL(e.url).host; } catch {}
    });
    document.getElementById(`web-back-${side}`).onclick = () => wv.canGoBack() && wv.goBack();
    document.getElementById(`web-fwd-${side}`).onclick = () => wv.canGoForward() && wv.goForward();
    document.getElementById(`web-reload-${side}`).onclick = () => wv.reload();
    document.getElementById(`web-home-${side}`).onclick = () => wv.loadURL('https://chat.zalo.me');
    document.getElementById(`web-clear-${side}`).onclick = async () => {
      const id = webSelection[side];
      if (id && confirm('Clear Zalo Web cookies and sign out of this pane?')) {
        await window.dualzalo.clearWebSession(id);
        wv.loadURL('https://chat.zalo.me');
      }
    };
  }

  const resizer = document.getElementById('split-resizer');
  resizer.onmousedown = () => {
    const onMove = (ev) => {
      const container = document.getElementById('split-container');
      const rect = container.getBoundingClientRect();
      const pct = Math.min(75, Math.max(25, ((ev.clientX - rect.left) / rect.width) * 100));
      document.getElementById('pane-left').style.flex = `0 0 ${pct}%`;
      document.getElementById('pane-right').style.flex = `1 1 0`;
    };
    const onUp = () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
  };

  window.dualzalo.onState((state) => {
    appState = state;
    renderAll();
  });
  appState = await window.dualzalo.getState();
  renderAll();
});
