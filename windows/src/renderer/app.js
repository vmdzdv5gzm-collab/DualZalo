(() => {
  const Views = window.DualZaloViews;

  let appState = null;
  let openMenuId = null;
  let modalState = { mode: 'create', id: null, colorHex: '#6366F1', iconName: 'person' };

  function switchPage(page) {
    document.querySelectorAll('.nav-item').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.page === page);
    });
    document.querySelectorAll('.page').forEach((section) => {
      section.classList.toggle('active', section.id === `page-${page}`);
    });
    document.getElementById('page-title').textContent = page === 'storage' ? 'Storage' : 'All Profiles';
  }

  function renderProfiles() {
    Views.renderProfilesGrid(appState, {
      openMenuId,
      onToggleMenu: (id) => {
        openMenuId = openMenuId === id ? null : id;
        renderProfiles();
      },
      onCloseMenu: () => {
        openMenuId = null;
      },
      onEditProfile: (profile) => openModal('edit', profile)
    });
  }

  function renderAll() {
    if (!appState) return;
    Views.renderSidebar(appState, {
      onSelectProfile: (profile) => {
        switchPage('desktop');
        if (profile.isRunning) window.dualzalo.focus(profile.id);
      }
    });
    Views.renderHeaderAndHero(appState);
    renderProfiles();
    Views.renderStorage(appState);
    Views.renderBanner(appState);
  }

  function refreshModal() {
    Views.renderModalPreview(appState, modalState, (patch) => {
      Object.assign(modalState, patch);
      refreshModal();
    });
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
    refreshModal();
    document.getElementById('modal-backdrop').classList.remove('hidden');
    document.getElementById('input-profile-name').focus();
  }

  document.addEventListener('DOMContentLoaded', async () => {
    document.querySelectorAll('.nav-item').forEach((btn) => {
      btn.onclick = () => switchPage(btn.dataset.page);
    });

    document.addEventListener('click', () => {
      if (openMenuId !== null) {
        openMenuId = null;
        renderProfiles();
      }
    });

    const clickBindings = {
      'btn-new-profile': () => openModal('create'),
      'btn-inline-new': () => openModal('create'),
      'btn-toggle-select-all': () => appState && window.dualzalo.setAllSelected(!appState.allSelected),
      'btn-top-launchboth': () => window.dualzalo.launchSelected(),
      'btn-hero-launchboth': () => window.dualzalo.launchSelected(),
      'btn-top-stopall': () => window.dualzalo.stopAll(),
      'btn-hero-stopall': () => window.dualzalo.stopAll(),
      'btn-refresh-storage': () => window.dualzalo.refreshStorage(),
      'btn-pick-zalo': () => window.dualzalo.pickZaloPath(),
      'btn-locate-zalo': () => window.dualzalo.pickZaloPath(),
      'toast-close': () => window.dualzalo.dismissBanner(),
      'btn-modal-cancel': () => document.getElementById('modal-backdrop').classList.add('hidden')
    };

    for (const [id, handler] of Object.entries(clickBindings)) {
      document.getElementById(id).onclick = handler;
    }

    document.getElementById('input-profile-name').oninput = refreshModal;
    document.getElementById('btn-modal-save').onclick = async () => {
      const name = document.getElementById('input-profile-name').value.trim();
      if (!name) return;
      if (modalState.mode === 'create') {
        await window.dualzalo.addProfile({ name, colorHex: modalState.colorHex, iconName: modalState.iconName });
      } else {
        await window.dualzalo.updateProfile({
          id: modalState.id,
          name,
          colorHex: modalState.colorHex,
          iconName: modalState.iconName
        });
      }
      document.getElementById('modal-backdrop').classList.add('hidden');
    };

    window.dualzalo.onState((state) => {
      appState = state;
      renderAll();
    });
    appState = await window.dualzalo.getState();
    renderAll();
  });
})();
