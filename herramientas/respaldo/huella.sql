-- Huella de la base: una línea "clave=valor" por cosa importante.
-- Se saca al respaldar (huella.txt) y otra vez al restaurar; si las dos
-- son iguales, la base volvió exactamente como estaba (datos y permisos).
-- Uso: psql "$DB_URL" -X -q -At -f huella.sql
with tablas as (
  select c.relname as t from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r','p')
)
select linea from (
  -- filas y contenido de cada tabla
  select 'tabla.' || t || '=' ||
         (xpath('/row/n/text()', query_to_xml(format('select count(*) as n from public.%I', t), false, true, '')))[1]::text || ' filas, ' ||
         coalesce((xpath('/row/h/text()', query_to_xml(format('select md5(string_agg(x::text, chr(10) order by x::text)) as h from public.%I x', t), false, true, '')))[1]::text, 'vacía') as linea
    from tablas
  union all
  select 'funciones=' || count(*) from pg_proc where pronamespace = 'public'::regnamespace
  union all
  select 'permisos.funciones=' || md5(string_agg(p.oid::regprocedure::text || ':' ||
           has_function_privilege('anon', p.oid, 'execute') || ':' || has_function_privilege('authenticated', p.oid, 'execute') || ':' || p.prosecdef,
           ',' order by p.oid::regprocedure::text))
    from pg_proc p where p.pronamespace = 'public'::regnamespace
  union all
  select 'permisos.anon_puede_llamar=' || count(*) from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prorettype <> 'trigger'::regtype
     and has_function_privilege('anon', p.oid, 'execute')
  union all
  select 'permisos.tablas=' || md5(coalesce(string_agg(grantee || ':' || table_name || ':' || privilege_type, ',' order by grantee, table_name, privilege_type), ''))
    from information_schema.role_table_grants where table_schema = 'public' and grantee in ('anon', 'authenticated')
  union all
  select 'permisos.columnas=' || md5(coalesce(string_agg(grantee || ':' || table_name || '.' || column_name || ':' || privilege_type, ',' order by grantee, table_name, column_name, privilege_type), ''))
    from information_schema.column_privileges where table_schema = 'public' and grantee in ('anon', 'authenticated')
  union all
  select 'reglas.public=' || count(*) || ' ' || md5(coalesce(string_agg(tablename || ':' || policyname || ':' || cmd || ':' || array_to_string(roles, ' ') || ':' || coalesce(qual, '') || ':' || coalesce(with_check, ''), ',' order by tablename, policyname), ''))
    from pg_policies where schemaname = 'public'
  union all
  select 'reglas.storage=' || count(*) || ' ' || md5(coalesce(string_agg(tablename || ':' || policyname || ':' || cmd || ':' || array_to_string(roles, ' ') || ':' || coalesce(qual, '') || ':' || coalesce(with_check, ''), ',' order by tablename, policyname), ''))
    from pg_policies where schemaname = 'storage'
  union all
  select 'rls_apagado=' || count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r','p') and not relrowsecurity
  union all
  select 'disparadores=' || count(*) || ' ' || md5(coalesce(string_agg(tgrelid::regclass::text || ':' || tgname || ':' || tgfoid::regproc::text, ',' order by tgrelid::regclass::text, tgname), ''))
    from pg_trigger t join pg_class c on c.oid = t.tgrelid where c.relnamespace = 'public'::regnamespace and not t.tgisinternal
  union all
  select 'buckets=' || coalesce(string_agg(id || ':' || public || ':' || coalesce(file_size_limit::text, '-') || ':' || coalesce(array_to_string(allowed_mime_types, ' '), '-'), ',' order by id), '')
    from storage.buckets
  union all
  select 'tiempo_real=' || coalesce(string_agg(schemaname || '.' || tablename, ',' order by tablename), '')
    from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public'
) h order by linea;
