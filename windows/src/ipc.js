/** Registers Electron IPC handlers bridging renderer calls to AppController and OS dialogs. */
function registerIpcHandlers({ ipcMain, controller, dialog, shell, getMainWindow }) {
  ipcMain.handle('dualzalo:getState', () => controller.serializeState());
  ipcMain.handle('dualzalo:dismissBanner', () => controller.dismissBanner());
  ipcMain.handle('dualzalo:addProfile', (_e, payload) => controller.addProfile(payload));
  ipcMain.handle('dualzalo:updateProfile', (_e, payload) => controller.updateProfile(payload));
  ipcMain.handle('dualzalo:deleteProfile', (_e, { id, removeData }) => controller.deleteProfile(id, removeData));
  ipcMain.handle('dualzalo:launch', (_e, id) => controller.launch(id));
  ipcMain.handle('dualzalo:launchSelected', () => controller.launchSelected());
  ipcMain.handle('dualzalo:launchBoth', () => controller.launchSelected());
  ipcMain.handle('dualzalo:toggleSelection', (_e, id) => controller.toggleSelection(id));
  ipcMain.handle('dualzalo:setAllSelected', (_e, selected) => controller.setAllSelected(selected));
  ipcMain.handle('dualzalo:focus', (_e, id) => controller.focus(id));
  ipcMain.handle('dualzalo:stop', (_e, id) => controller.stop(id));
  ipcMain.handle('dualzalo:stopAll', () => controller.stopAll());
  ipcMain.handle('dualzalo:createShortcut', (_e, id) => controller.createShortcut(id));
  ipcMain.handle('dualzalo:openFolder', (_e, id) => {
    const folderPath = controller.openFolderPath(id);
    if (folderPath) shell.openPath(folderPath);
  });
  ipcMain.handle('dualzalo:showPath', (_e, targetPath) => {
    if (targetPath) shell.showItemInFolder(targetPath);
  });
  ipcMain.handle('dualzalo:clearCaches', (_e, id) => controller.clearCaches(id));
  ipcMain.handle('dualzalo:refreshStorage', () => controller.refreshAllDiskUsage());
  ipcMain.handle('dualzalo:pickZaloPath', async () => {
    const res = await dialog.showOpenDialog(getMainWindow(), {
      title: 'Select Zalo.exe',
      filters: [{ name: 'Executable', extensions: ['exe'] }],
      properties: ['openFile']
    });
    if (!res.canceled && res.filePaths[0]) {
      controller.setCustomZaloPath(res.filePaths[0]);
    }
  });
}

module.exports = { registerIpcHandlers };
