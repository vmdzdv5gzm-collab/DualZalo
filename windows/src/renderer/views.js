/** Stateless view renderers consuming DualZalo state snapshots and UI callbacks. */
window.DualZaloViews = (() => {
  const {
    glyph,
    el,
    formatBytes,
    profileCountLabel,
    createProfileBadge,
    createStatusPill,
    createActionButton
  } = window.DualZaloDOM;

  let toastTimer = null;

  function renderSidebar(state, { onSelectProfile }) {
    const list = document.getElementById('sidebar-profiles');
    list.innerHTML = '';

    for (const profile of state.profiles) {
      const row = el('div', 'sidebar-profile');
      const dot = el('span', 'dot');
      dot.style.background = profile.colorHex;
      const name = el('span', 'sidebar-profile-name', profile.name);
      const status = el('span', 'status-text', profile.isRunning ? 'Live' : 'Off');
      if (profile.isRunning) status.style.color = '#34C759';
      row.append(dot, name, status);
      row.onclick = () => onSelectProfile(profile);
      list.appendChild(row);
    }

    document.getElementById('sidebar-subtitle').textContent = `${state.runningCount} running`;
    document.getElementById('zalo-status-dot').classList.toggle('installed', state.isZaloInstalled);
    document.getElementById('zalo-status-text').textContent = state.isZaloInstalled ? 'Installed' : 'Not found';
  }

  function renderHeaderAndHero(state) {
    const summary = `${profileCountLabel(state.profiles.length)} · ${state.runningCount} running`;
    document.getElementById('page-subtitle').textContent = summary;
    document.getElementById('hero-meta').textContent = summary;

    const ql = state.quickLaunch;
    for (const id of ['btn-top-launchboth', 'btn-hero-launchboth']) {
      const btn = document.getElementById(id);
      btn.classList.toggle('hidden', !ql.shouldShowQuickLaunch);
      btn.textContent = ql.title;
      btn.disabled = !ql.canQuickLaunch;
      btn.title = ql.help;
    }

    for (const id of ['btn-top-stopall', 'btn-hero-stopall']) {
      const btn = document.getElementById(id);
      btn.classList.toggle('hidden', !state.anyRunning);
      btn.disabled = !state.canStopAll;
    }

    const summaryEl = document.getElementById('selection-summary');
    summaryEl.textContent = state.profiles.length > 0
      ? `${state.selectedCount} of ${state.profiles.length} selected`
      : '';

    const toggleAllBtn = document.getElementById('btn-toggle-select-all');
    toggleAllBtn.classList.toggle('hidden', state.profiles.length <= 1);
    toggleAllBtn.textContent = state.allSelected ? 'Deselect All' : 'Select All';

    document.getElementById('missing-zalo-banner').classList.toggle('hidden', state.isZaloInstalled);
  }

  function buildProfileMoreMenu(profile, isZaloInstalled, { closeMenu, onEditProfile }) {
    const menu = el('div', 'more-menu');
    const items = [
      ['Edit Profile…', () => onEditProfile(profile), false],
      ['Show Profile Folder', () => window.dualzalo.openFolder(profile.id), false],
      [
        profile.hasShortcut ? 'Rebuild Desktop Shortcut' : 'Create Desktop Shortcut',
        () => window.dualzalo.createShortcut(profile.id),
        !isZaloInstalled
      ]
    ];

    for (const [label, handler, disabled] of items) {
      const btn = el('button', '', label);
      btn.disabled = Boolean(disabled);
      btn.onclick = () => {
        closeMenu();
        handler();
      };
      menu.appendChild(btn);
    }

    menu.appendChild(document.createElement('hr'));

    const clearBtn = el('button', '', 'Clear Caches');
    clearBtn.disabled = profile.isRunning || profile.isStopping;
    clearBtn.onclick = () => {
      closeMenu();
      window.dualzalo.clearCaches(profile.id);
    };

    const deleteBtn = el('button', 'danger', 'Delete Profile & Data');
    deleteBtn.onclick = () => {
      closeMenu();
      if (confirm(`Delete "${profile.name}" and its isolated data folder?`)) {
        window.dualzalo.deleteProfile(profile.id, true);
      }
    };

    menu.append(clearBtn, deleteBtn);
    return menu;
  }

  function renderProfilesGrid(state, { openMenuId, onToggleMenu, onCloseMenu, onEditProfile }) {
    const grid = document.getElementById('profiles-grid');
    grid.innerHTML = '';

    for (const profile of state.profiles) {
      const card = el('div', 'glass-card profile-card');
      if (profile.isRunning) card.style.borderColor = profile.colorHex;

      const top = el('div', 'card-top');
      const topRight = el('div', 'card-top-right');
      const selectBtn = el(
        'button',
        profile.isSelected ? 'select-toggle selected' : 'select-toggle',
        profile.isSelected ? '✓' : ''
      );
      if (profile.isSelected) {
        selectBtn.style.background = profile.colorHex;
      }
      selectBtn.title = profile.isSelected
        ? 'Included in batch open — click to deselect'
        : 'Excluded from batch open — click to select';
      selectBtn.setAttribute('aria-label', selectBtn.title);
      selectBtn.onclick = (event) => {
        event.stopPropagation();
        window.dualzalo.toggleSelection(profile.id);
      };
      topRight.append(createStatusPill(profile), selectBtn);
      top.append(createProfileBadge(profile), topRight);

      const titleRow = el('div', 'card-title-row');
      titleRow.appendChild(el('div', 'card-title', profile.name));
      if (profile.hasShortcut) {
        titleRow.appendChild(el('span', 'dock-tag', 'Shortcut'));
      }

      const meta = el('div', 'card-meta');
      const leftMeta = profile.isRunning && profile.runningPID
        ? `PID ${profile.runningPID}`
        : profile.lastLaunched
          ? `Opened ${new Date(profile.lastLaunched).toLocaleDateString()}`
          : 'Ready to launch';
      meta.append(el('span', '', leftMeta), el('span', '', formatBytes(profile.sizeBytes)));

      const actions = el('div', 'card-actions');
      const primary = profile.isRunning
        ? createActionButton('Show Window', 'primary-btn pill-soft', () => window.dualzalo.focus(profile.id), {
            color: profile.colorHex
          })
        : createActionButton('Launch Zalo', 'primary-btn', () => window.dualzalo.launch(profile.id), {
            background: profile.colorHex,
            color: '#fff',
            disabled: !state.isZaloInstalled || profile.isStopping
          });
      actions.appendChild(primary);

      if (profile.isRunning) {
        actions.appendChild(
          createActionButton('Stop', 'pill-danger', () => window.dualzalo.stop(profile.id), {
            disabled: profile.isStopping
          })
        );
      }

      const moreBtn = createActionButton('•••', 'pill-subtle', (event) => {
        event.stopPropagation();
        onToggleMenu(profile.id);
      });
      actions.appendChild(moreBtn);

      if (openMenuId === profile.id) {
        actions.appendChild(
          buildProfileMoreMenu(profile, state.isZaloInstalled, {
            closeMenu: onCloseMenu,
            onEditProfile
          })
        );
      }

      card.append(top, titleRow, meta, el('div', 'card-divider'), actions);
      grid.appendChild(card);
    }
  }

  function renderStorage(state) {
    const total = state.profiles.reduce((sum, profile) => sum + (profile.sizeBytes || 0), 0);
    document.getElementById('storage-total').textContent = `${formatBytes(total)} across ${profileCountLabel(state.profiles.length)}`;

    const bar = document.getElementById('storage-bar');
    const legend = document.getElementById('storage-legend');
    const list = document.getElementById('storage-list');
    bar.innerHTML = '';
    legend.innerHTML = '';
    list.innerHTML = '';

    for (const profile of state.profiles) {
      if (total > 0 && profile.sizeBytes > 0) {
        const seg = el('div', 'storage-segment');
        seg.style.width = `${Math.max(3, (profile.sizeBytes / total) * 100)}%`;
        seg.style.background = profile.colorHex;
        bar.appendChild(seg);
      }

      const legendItem = el('span', 'legend-item');
      const dot = el('span', 'legend-dot');
      dot.style.background = profile.colorHex;
      legendItem.append(dot, el('span', '', `${profile.name} (${formatBytes(profile.sizeBytes)})`));
      legend.appendChild(legendItem);

      const row = el('div', 'storage-row');
      const info = el('div', 'storage-row-info');
      info.append(el('div', 'storage-row-name', profile.name), el('div', 'muted-text', formatBytes(profile.sizeBytes)));
      row.append(
        createProfileBadge(profile, 'medium'),
        info,
        createActionButton('Show Folder', 'pill-subtle', () => window.dualzalo.openFolder(profile.id)),
        createActionButton('Clear Caches', 'pill-subtle', () => window.dualzalo.clearCaches(profile.id), {
          disabled: profile.isRunning || profile.isStopping
        })
      );
      list.appendChild(row);
    }
  }

  function renderBanner(state) {
    const toast = document.getElementById('toast');
    const banner = state.banner;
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

  function renderModalPreview(state, modalState, onUpdateModal) {
    const nameVal = document.getElementById('input-profile-name').value.trim();
    document.getElementById('modal-title').textContent = nameVal || (modalState.mode === 'create' ? 'New Profile' : 'Edit Profile');
    const previewBadge = document.getElementById('modal-preview-badge');
    previewBadge.style.background = modalState.colorHex;
    previewBadge.textContent = glyph(modalState.iconName);

    const colorsRow = document.getElementById('modal-colors');
    colorsRow.innerHTML = '';
    for (const c of state.presets.colors) {
      const selected = c.hex === modalState.colorHex;
      const btn = el('button', 'swatch-btn' + (selected ? ' selected' : ''), selected ? '✓' : '');
      btn.style.background = c.hex;
      btn.title = c.name;
      btn.onclick = () => onUpdateModal({ colorHex: c.hex });
      colorsRow.appendChild(btn);
    }

    const iconsRow = document.getElementById('modal-icons');
    iconsRow.innerHTML = '';
    for (const icon of state.presets.icons) {
      const selected = icon.id === modalState.iconName;
      const btn = el('button', 'icon-choice' + (selected ? ' selected' : ''), glyph(icon.id));
      if (selected) btn.style.background = modalState.colorHex;
      btn.title = icon.label;
      btn.onclick = () => onUpdateModal({ iconName: icon.id });
      iconsRow.appendChild(btn);
    }
  }

  return {
    renderSidebar,
    renderHeaderAndHero,
    renderProfilesGrid,
    renderStorage,
    renderBanner,
    renderModalPreview
  };
})();
