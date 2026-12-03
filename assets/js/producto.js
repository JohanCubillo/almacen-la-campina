// Página de un producto: botón "Compartir" (en el celular abre WhatsApp, Instagram, Facebook…; en la compu copia el enlace)
(() => {
  const b = document.getElementById("btnCompartir");
  if (!b) return;
  const url = b.dataset.url, titulo = b.dataset.titulo;
  b.hidden = false;
  b.addEventListener("click", async () => {
    if (navigator.share) {
      try { await navigator.share({ title: titulo, text: `${titulo} en Almacén La Campiña`, url }); return; } catch (e) { if (e && e.name === "AbortError") return; }
    }
    try { await navigator.clipboard.writeText(url); b.textContent = "Enlace copiado"; }
    catch { window.prompt("Copie el enlace:", url); }
    setTimeout(() => (b.textContent = "Compartir"), 2500);
  });
})();
