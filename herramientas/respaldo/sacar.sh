#!/usr/bin/env bash
# Saca la copia de la base de Almacén La Campiña a una carpeta (sin comprimir ni subir).
# La usan los workflows "Respaldo diario" y "Restaurar respaldo".
#   herramientas/respaldo/sacar.sh "<DB_URL>" <carpeta>
# Deja en la carpeta:
#   almacen.dump  todo lo del almacén CON sus permisos (sin ellos, al restaurar quedaría todo abierto)
#   storage.sql   buckets de archivos, sus reglas y las tablas del tiempo real
#   huella.txt    huella para comprobar que una restauración quedó igual
#   usuarios.dump las cuentas del panel (si Supabase deja leerlas)
#   LEAME.txt
# Nunca imprime datos.
set -euo pipefail
DB="$1"; DIR="$2"
AQUI="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$DIR"

pg_dump "$DB" --format=custom --no-owner --schema=public --file="$DIR/almacen.dump"
pg_restore --list "$DIR/almacen.dump" > /dev/null                      # se puede leer: no quedó a medias
psql "$DB" -X -q -At -v ON_ERROR_STOP=1 -f "$AQUI/extras.sql" > "$DIR/storage.sql"
psql "$DB" -X -q -At -v ON_ERROR_STOP=1 -f "$AQUI/huella.sql" > "$DIR/huella.txt"
[ -s "$DIR/huella.txt" ] || { echo "::error::No se pudo sacar la huella."; exit 1; }

if pg_dump "$DB" --format=custom --no-owner --no-privileges --data-only \
     --table=auth.users --table=auth.identities --file="$DIR/usuarios.dump" 2> /dev/null; then
  echo "Con las cuentas del panel."
else
  rm -f "$DIR/usuarios.dump"
  echo "::warning::No se pudieron copiar las cuentas del panel; los datos del almacén sí."
fi

printf 'Respaldo de Almacén La Campiña\nFecha: %s (hora de Costa Rica)\nCómo volver a cargarlo: RESPALDO.md en el repositorio (workflow "Restaurar respaldo").\n' \
  "$(TZ=America/Costa_Rica date '+%Y-%m-%d %H:%M')" > "$DIR/LEAME.txt"
