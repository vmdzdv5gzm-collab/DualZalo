/** Shared DOM constructors and display formatters for the DualZalo renderer. */
window.DualZaloDOM = (() => {
  const ICON_GLYPHS = {
    'person.fill': '👤',
    person: '👤',
    'briefcase.fill': '💼',
    briefcase: '💼',
    'bag.fill': '🛍️',
    'star.fill': '⭐',
    'bubble.left.and.bubble.right.fill': '💬',
    'paperplane.fill': '✈️',
    'headphones': '🎧',
    'building.2.fill': '🏢'
  };

  function glyph(iconName) {
    return ICON_GLYPHS[iconName] || '💬';
  }

  function el(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function formatBytes(bytes) {
    if (bytes === null || bytes === undefined) return 'Calculating…';
    if (bytes < 1024) return `${bytes} B`;
    const units = ['KB', 'MB', 'GB', 'TB'];
    let value = bytes / 1024;
    let i = 0;
    while (value >= 1024 && i < units.length - 1) {
      value /= 1024;
      i += 1;
    }
    return `${value.toFixed(value >= 10 ? 0 : 1)} ${units[i]}`;
  }

  function profileCountLabel(count) {
    return count === 1 ? '1 profile' : `${count} profiles`;
  }

  function createProfileBadge(profile, extraClass = '') {
    const cls = extraClass ? `profile-badge ${extraClass}` : 'profile-badge';
    const badge = el('div', cls, glyph(profile.iconName));
    badge.style.background = profile.colorHex;
    return badge;
  }

  function createStatusPill(profile) {
    const pill = el('div', profile.isRunning && !profile.isStopping ? 'status-pill live' : 'status-pill');
    const pulse = el('span', 'pulse');
    const label = profile.isStopping ? 'Stopping…' : profile.isRunning ? 'Running' : 'Stopped';
    pill.append(pulse, el('span', '', label));
    return pill;
  }

  function createActionButton(label, variantClass, onClick, options = {}) {
    const btn = el('button', `pill-btn ${variantClass}`.trim(), label);
    btn.disabled = Boolean(options.disabled);
    if (options.background) btn.style.background = options.background;
    if (options.color) btn.style.color = options.color;
    btn.onclick = onClick;
    return btn;
  }

  return {
    ICON_GLYPHS,
    glyph,
    el,
    formatBytes,
    profileCountLabel,
    createProfileBadge,
    createStatusPill,
    createActionButton
  };
})();
