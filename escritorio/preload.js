// Lo único que el panel puede pedirle al programa: imprimir directo, saber qué impresora usa y manejar la copia local.
const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("lcEscritorio", {
  imprimir: () => ipcRenderer.invoke("lc:imprimir"),
  info: () => ipcRenderer.invoke("lc:info"),
  // compu servidor (copia local): ver copia.js
  copia: {
    estado: () => ipcRenderer.invoke("lc:copia-estado"),
    escoger: () => ipcRenderer.invoke("lc:copia-escoger"),
    activar: (d) => ipcRenderer.invoke("lc:copia-activar", d),
    desactivar: () => ipcRenderer.invoke("lc:copia-desactivar"),
    ahora: () => ipcRenderer.invoke("lc:copia-ahora"),
    abrir: () => ipcRenderer.invoke("lc:copia-abrir"),
    alCambiar: (fn) => { const f = (_e, est) => fn(est); ipcRenderer.on("lc:copia-cambio", f); return () => ipcRenderer.removeListener("lc:copia-cambio", f); }
  }
});
