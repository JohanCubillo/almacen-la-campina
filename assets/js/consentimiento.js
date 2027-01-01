// =====================================================================
//  Conectar un asistente (Claude, ChatGPT) al panel: la página de permiso de OAuth.
//  Supabase Auth manda aquí con ?authorization_id=… Se entra con el usuario del panel
//  (con el código del autenticador si el usuario lo usa) y se permite o no.
// =====================================================================
(function () {
  "use strict";
  document.documentElement.classList.add("panel-ok");           // admin.css esconde la página hasta esto
  const C = window.APP_CONFIG, db = window.db;
  const $ = (s) => document.querySelector(s);
  const vistas = ["#cCargando", "#cEntrar", "#cCodigo", "#cPermiso", "#cError"];
  const ver = (id) => vistas.forEach((v) => { $(v).hidden = v !== id; });
  const error = (m) => { $("#errorMsg").textContent = m; ver("#cError"); };
  const id = new URLSearchParams(location.search).get("authorization_id");
  let factor = null;

  async function seguir() {
    if (!db) return error("El panel no está configurado.");
    if (!id || !/^[A-Za-z0-9_-]{8,128}$/.test(id)) return error("Falta el permiso que pidió el asistente. Vuelva al asistente e intente conectar otra vez.");
    const { data: { session } } = await db.auth.getSession();
    if (!session) return ver("#cEntrar");
    // ¿quién es y si tiene que poner el código del autenticador?
    const acc = await db.rpc("mi_acceso");
    if (acc.error || !acc.data || acc.data.activo === false) { await db.auth.signOut(); $("#entrarMsg").textContent = "Ese usuario no tiene acceso al panel."; return ver("#cEntrar"); }
    if (acc.data.pide_codigo) {
      const { data: aal } = await db.auth.mfa.getAuthenticatorAssuranceLevel();
      if (aal?.currentLevel !== "aal2") {
        const { data: fs } = await db.auth.mfa.listFactors();
        factor = (fs?.totp || []).find((f) => f.status === "verified");
        if (!factor) return error("Su usuario necesita el autenticador del celular. Entre primero al panel para configurarlo y después conecte el asistente.");
        return ver("#cCodigo");
      }
    }
    // el permiso que pide el asistente
    const { data, error: e } = await db.auth.oauth.getAuthorizationDetails(id);
    if (e) return error(/not found|expired|404/i.test(e.message || "") ? "El pedido de conexión venció. Vuelva al asistente e intente conectar otra vez." : "No se pudo leer el pedido de conexión: " + (e.message || e));
    if (!data.authorization_id && data.redirect_url) return location.assign(data.redirect_url);   // ya lo había permitido
    const app = (data.client && (data.client.name || data.client.client_name)) || "Un asistente";
    let destino = "";
    try { destino = new URL(data.redirect_uri).host; } catch { /* sin destino */ }
    $("#permTitulo").textContent = `¿Permitir que ${app} use el panel?`;
    $("#permQuien").textContent = `Va a actuar como ${acc.data.nombre || session.user.email} en el panel de ${C.NEGOCIO}. Podrá:`;
    $("#permDestino").textContent = destino ? `Al permitir, vuelve a ${destino}.` + (/(^|\.)(claude\.ai|claude\.com|chatgpt\.com|openai\.com)$/.test(destino) ? "" : " Ojo: no es Claude ni ChatGPT. Permita solo si usted lo conectó.") : "";
    ver("#cPermiso");
  }

  $("#formEntrar").addEventListener("submit", async (e) => {
    e.preventDefault();
    const f = e.currentTarget, b = f.querySelector("button");
    b.disabled = true; $("#entrarMsg").textContent = "";
    const u = f.email.value.trim().toLowerCase();
    const email = u.includes("@") ? u : `${u}@${C.DOMINIO_PERSONAL || "usuarios.lacampina.local"}`;
    const { error: er } = await db.auth.signInWithPassword({ email, password: f.password.value });
    f.password.value = ""; b.disabled = false;
    if (er) { $("#entrarMsg").textContent = "Usuario o contraseña incorrectos."; return; }
    seguir();
  });
  $("#formCodigo").addEventListener("submit", async (e) => {
    e.preventDefault();
    const f = e.currentTarget, b = f.querySelector("button");
    b.disabled = true; $("#codigoMsg").textContent = "";
    const { error: er } = await db.auth.mfa.challengeAndVerify({ factorId: factor.id, code: f.codigo.value.trim() });
    f.codigo.value = ""; b.disabled = false;
    if (er) { $("#codigoMsg").textContent = "Código incorrecto o vencido. Espere el siguiente y pruebe otra vez."; return; }
    seguir();
  });
  $("#btnSi").addEventListener("click", async () => {
    $("#btnSi").disabled = $("#btnNo").disabled = true;
    const { data, error: er } = await db.auth.oauth.approveAuthorization(id, { skipBrowserRedirect: true });
    if (er || !data?.redirect_url) { $("#permMsg").textContent = "No se pudo permitir: " + ((er && er.message) || "intente otra vez."); $("#btnSi").disabled = $("#btnNo").disabled = false; return; }
    location.assign(data.redirect_url);
  });
  $("#btnNo").addEventListener("click", async () => {
    $("#btnSi").disabled = $("#btnNo").disabled = true;
    const { data } = await db.auth.oauth.denyAuthorization(id, { skipBrowserRedirect: true });
    if (data?.redirect_url) location.assign(data.redirect_url); else error("No se conectó.");
  });
  seguir().catch((e) => error("Algo falló: " + (e && e.message || e)));
})();
