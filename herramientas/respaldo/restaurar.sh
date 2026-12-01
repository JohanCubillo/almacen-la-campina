#!/usr/bin/env bash
# Restaura un respaldo de Almacén La Campiña ENCIMA de la base indicada.
# BORRA todo lo del almacén en esa base (esquema public) y carga el respaldo.
# Lo usa el workflow "Restaurar respaldo"; también sirve a mano:
#   herramientas/respaldo/restaurar.sh "<DB_URL>" <carpeta con almacen.dump, storage.sql y huella.txt>
# Al final compara la huella: si no queda igual que al respaldar, sale con error.
set -euo pipefail
export PGOPTIONS="-c client_min_messages=warning"
DB="$1"; DIR="$2"
AQUI="$(cd "$(dirname "$0")" && pwd)"
PSQL=(psql "$DB" -X -q -v ON_ERROR_STOP=1)

for f in almacen.dump storage.sql huella.txt; do
  [ -s "$DIR/$f" ] || { echo "::error::El respaldo no trae $f (los respaldos de antes del 1 de diciembre de 2026 no se pueden restaurar con este script: no guardaban los permisos)."; exit 1; }
done

echo "1/5 Borrando lo que hay en la base…"
"${PSQL[@]}" -f "$AQUI/borrar.sql"

echo "2/5 Cargando el respaldo…"
# Mientras se carga, los objetos nuevos NO reciben los permisos automáticos de Supabase:
# así quedan exactamente con los permisos que tenían (vienen dentro del respaldo).
"${PSQL[@]}" -c "alter default privileges in schema public revoke all on tables from anon, authenticated, service_role;
                 alter default privileges in schema public revoke all on functions from anon, authenticated, service_role;
                 alter default privileges in schema public revoke all on sequences from anon, authenticated, service_role;"
volver_permisos() {
  "${PSQL[@]}" -c "alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
                   alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
                   alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;"
}
trap volver_permisos EXIT
# No se cargan: el esquema public y sus permisos (ya existen), rls_auto_enable (es de Supabase)
# ni los "permisos automáticos" del esquema (son de Supabase; los de supabase_admin no se pueden cambiar).
pg_restore -l "$DIR/almacen.dump" | grep -v -E ' SCHEMA - public | COMMENT - SCHEMA public | ACL - SCHEMA public | DEFAULT ACL |rls_auto_enable' > "$DIR/lista.txt"
pg_restore --no-owner --exit-on-error --single-transaction -L "$DIR/lista.txt" -d "$DB" "$DIR/almacen.dump"
trap - EXIT
volver_permisos

echo "3/5 Archivos (buckets y sus reglas) y tiempo real…"
"${PSQL[@]}" -f "$DIR/storage.sql"

echo "4/5 Avisando a la API que la base cambió…"
"${PSQL[@]}" -c "notify pgrst, 'reload schema';" || true

echo "5/5 Comparando con la huella del respaldo…"
psql "$DB" -X -q -At -f "$AQUI/huella.sql" > "$DIR/huella-ahora.txt"
# la tabla de respaldos cambia sola (cada respaldo anota una fila): no cuenta
if diff <(grep -v '^tabla.respaldos_nube=' "$DIR/huella.txt") <(grep -v '^tabla.respaldos_nube=' "$DIR/huella-ahora.txt") > "$DIR/diferencias.txt"; then
  echo "Todo igual que en el respaldo: datos, permisos, reglas, disparadores y archivos."
else
  echo "::error::La base restaurada no quedó igual que el respaldo:"
  cat "$DIR/diferencias.txt"
  exit 1
fi
