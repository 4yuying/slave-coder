const { contextBridge, ipcRenderer } = require('electron')

const topics = new Set(['visibility', 'stop-mic', 'total', 'swing', 'impact', 'pet', 'listening'])
contextBridge.exposeInMainWorld('arcade', {
  initial: () => ipcRenderer.invoke('initial'),
  control: (name, value) => ipcRenderer.send('control', name, value),
  on: (topic, listener) => {
    if (topics.has(topic)) ipcRenderer.on(topic, (_, value) => listener(value))
  }
})
