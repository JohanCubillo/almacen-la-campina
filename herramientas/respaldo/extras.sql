-- Lo que NO está en el esquema public pero depende de él, escrito como SQL
-- para volver a ponerlo después de restaurar: buckets de archivos, sus reglas
-- (storage.objects) y las tablas del tiempo real.
-- Uso al respaldar: psql "$DB_URL" -X -q -At -f extras.sql > storage.sql
select linea from (
  select 1 as o, format('insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values (%L, %L, %L, %s, %L) on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;',
         id, name, public, coalesce(file_size_limit::text, 'null'), allowed_mime_types) as linea, id as k
    from storage.buckets
  union all
  select 2, format('drop policy if exists %I on storage.objects; create policy %I on storage.objects as %s for %s to %s%s%s;',
         policyname, policyname, permissive, cmd,
         (select string_agg(case when r = 'public' then 'public' else quote_ident(r) end, ', ') from unnest(roles) r),
         coalesce(' using (' || qual || ')', ''), coalesce(' with check (' || with_check || ')', '')), policyname
    from pg_policies where schemaname = 'storage' and tablename = 'objects'
  union all
  select 3, format('do $x$ begin alter publication supabase_realtime add table %I.%I; exception when others then null; end $x$;', schemaname, tablename), tablename
    from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public'
) x order by o, k;
