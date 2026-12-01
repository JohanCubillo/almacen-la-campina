-- BORRA todo lo del almacén en el esquema public (tablas, vistas, funciones,
-- tipos y secuencias), para restaurar un respaldo encima.
-- No toca: las cuentas (auth), los archivos (storage), las extensiones ni
-- rls_auto_enable (la usa Supabase). Las reglas de storage que dependen de
-- funciones de public se borran aquí y se vuelven a poner con storage.sql.
-- Solo lo usa el workflow "Restaurar respaldo".
do $$
declare x text; lista text[];
begin
  select array_agg(format('drop %s if exists %s cascade', case c.relkind when 'v' then 'view' else 'materialized view' end, c.oid::regclass))
    into lista from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('v', 'm');
  foreach x in array coalesce(lista, '{}') loop execute x; end loop;

  select array_agg(format('drop table if exists %s cascade', c.oid::regclass))
    into lista from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p');
  foreach x in array coalesce(lista, '{}') loop execute x; end loop;

  select array_agg(format('drop sequence if exists %s cascade', c.oid::regclass))
    into lista from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'S';
  foreach x in array coalesce(lista, '{}') loop execute x; end loop;

  select array_agg(format('drop %s if exists %s cascade', case p.prokind when 'p' then 'procedure' when 'a' then 'aggregate' else 'function' end, p.oid::regprocedure))
    into lista from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname <> 'rls_auto_enable'
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  foreach x in array coalesce(lista, '{}') loop execute x; end loop;

  select array_agg(format('drop type if exists %s cascade', t.oid::regtype))
    into lista from pg_type t
   where t.typnamespace = 'public'::regnamespace and t.typtype in ('e', 'c', 'd')
     and not exists (select 1 from pg_class c where c.reltype = t.oid);
  foreach x in array coalesce(lista, '{}') loop execute x; end loop;
end $$;
