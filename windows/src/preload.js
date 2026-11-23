const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('dualzalo', {
  getState: () => ipcRenderer.invoke('dualzalo:getState'),
  onState: (listener) => {
    const handler = (_event, state) => listener(state);
    ipcRenderer.on('dualzalo:state', handler);
    return () => ipcRenderer.removeListener('dualzalo:state', handler);
  },
  dismissBanner: () => ipcRenderer.invoke('dualzalo:dismissBanner'),
  addProfile: (payload) => ipcRenderer.invoke('dualzalo:addProfile', payload),
  updateProfile: (payload) => ipcRenderer.invoke('dualzalo:updateProfile', payload),
  deleteProfile: (id, removeData) => ipcRenderer.invoke('dualzalo:deleteProfile', { id, removeData }),
  launch: (id) => ipcRenderer.invoke('dualzalo:launch', id),
  launchBoth: () => ipcRenderer.invoke('dualzalo:launchBoth'),
  focus: (id) => ipcRenderer.invoke('dualzalo:focus', id),
  stop: (id) => ipcRenderer.invoke('dualzalo:stop', id),
  stopAll: () => ipcRenderer.invoke('dualzalo:stopAll'),
  createShortcut: (id) => ipcRenderer.invoke('dualzalo:createShortcut', id),
  openFolder: (id) => ipcRenderer.invoke('dualzalo:openFolder', id),
  showPath: (targetPath) => ipcRenderer.invoke('dualzalo:showPath', targetPath),
  clearCaches: (id) => ipcRenderer.invoke('dualzalo:clearCaches', id),
  refreshStorage: () => ipcRenderer.invoke('dualzalo:refreshStorage'),
  pickZaloPath: () => ipcRenderer.invoke('dualzalo:pickZaloPath'),
  clearWebSession: (id) => ipcRenderer.invoke('dualzalo:clearWebSession', id)
});
