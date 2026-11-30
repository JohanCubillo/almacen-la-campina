-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v32 · PIN AL COBRAR
-- Corra este archivo DESPUÉS de v27_cobra_admin.sql. Se puede correr las
-- veces que quiera.
--
-- En Datos del negocio → Usuarios del panel, a cada empleado se le puede
-- poner un PIN de 4 números y marcar "Pide PIN al cobrar". Desde ahí,
-- antes de registrar un pago o un abono el panel le pide su PIN: si alguien
-- usa la sesión abierta de otro, no puede cobrar a su nombre.
-- - Con internet lo revisa la base (5 intentos malos = 5 minutos sin poder).
--   La base no acepta el pago si el PIN no se puso en los últimos 3 minutos.
-- - Sin internet lo revisa el panel con una copia cifrada del PIN guardada
--   en esa compu; el pago queda marcado "Cobrado sin internet".
-- - El PIN se guarda cifrado (nadie lo puede leer, ni el administrador):
--   si se olvida, el administrador le pone uno nuevo.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'pagos' and column_name = 'sin_internet') then
    raise exception 'Primero corra v27_cobra_admin.sql.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1. Los PIN (tabla cerrada: solo se usa con las funciones de abajo)
-- ---------------------------------------------------------------------
create table if not exists public.pines (
  user_id       uuid primary key references auth.users(id) on delete cascade,
  pide          boolean not null default false,
  sal           text,
  hash          text,
  fallos        smallint not null default 0,
  bloqueo_hasta timestamptz,
  ok_hasta      timestamptz,
  cambiado_por  uuid,
  cambiado_at   timestamptz
);
alter table public.pines enable row level security;
revoke all on public.pines from anon, authenticated;

-- el mismo cálculo lo hace el panel (para revisarlo sin internet): 5000 vueltas de SHA-256
create or replace function public.hash_pin(p_pin text, p_sal text)
returns text language plpgsql immutable set search_path = '' as $$
declare h bytea; s bytea := convert_to(p_sal, 'UTF8'); i int;
begin
  h := extensions.digest(convert_to(p_sal || ':' || p_pin, 'UTF8'), 'sha256');
  for i in 2..5000 loop
    h := extensions.digest(h || s, 'sha256');
  end loop;
  return encode(h, 'hex');
end $$;
revoke all on function public.hash_pin(text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2. El administrador: poner PIN y prender o apagar "pide PIN"
--    p_pin null = no se cambia el PIN; p_pide null = no se cambia el interruptor
-- ---------------------------------------------------------------------
create or replace function public.poner_pin(p_user uuid, p_pin text, p_pide boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_sal text; v_tiene boolean;
begin
  if not public.es_administrador() then raise exception 'Solo el administrador (con el código del celular) pone los PIN.' using errcode = '42501'; end if;
  if not exists (select 1 from public.admins where user_id = p_user and rol = 'usuario') then
    raise exception 'El PIN es para empleados.' using errcode = 'P0001';
  end if;
  if p_pin is not null and p_pin !~ '^[0-9]{4}$' then raise exception 'El PIN son 4 números.' using errcode = 'P0001'; end if;

  insert into public.pines (user_id) values (p_user) on conflict (user_id) do nothing;
  if p_pin is not null then
    v_sal := encode(extensions.gen_random_bytes(16), 'hex');
    update public.pines set sal = v_sal, hash = public.hash_pin(p_pin, v_sal), fallos = 0, bloqueo_hasta = null, ok_hasta = null
     where user_id = p_user;
  end if;
  select hash is not null into v_tiene from public.pines where user_id = p_user;
  if p_pide is true and not v_tiene then raise exception 'Primero póngale un PIN.' using errcode = 'P0001'; end if;
  update public.pines set pide = coalesce(p_pide, pide), cambiado_por = auth.uid(), cambiado_at = now() where user_id = p_user;
  return (select jsonb_build_object('pide', pide, 'tiene', hash is not null) from public.pines where user_id = p_user);
end $$;
revoke all on function public.poner_pin(uuid, text, boolean) from public, anon;
grant execute on function public.poner_pin(uuid, text, boolean) to authenticated;

-- para la lista de usuarios del administrador
create or replace function public.pines_panel()
returns table (user_id uuid, pide boolean, tiene boolean) language sql stable security definer set search_path = '' as $$
  select p.user_id, p.pide, p.hash is not null from public.pines p where public.es_administrador();
$$;
revoke all on function public.pines_panel() from public, anon;
grant execute on function public.pines_panel() to authenticated;

-- ---------------------------------------------------------------------
-- 3. El empleado: su propio interruptor (y la copia para revisar sin internet)
-- ---------------------------------------------------------------------
create or replace function public.mi_pin()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce((select jsonb_build_object('pide', true, 'sal', sal, 'hash', hash)
                     from public.pines where user_id = auth.uid() and pide and hash is not null),
                  jsonb_build_object('pide', false));
$$;
revoke all on function public.mi_pin() from public, anon;
grant execute on function public.mi_pin() to authenticated;

create or replace function public.verificar_pin(p_pin text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.pines%rowtype;
begin
  select * into r from public.pines where user_id = auth.uid() for update;
  if not found or not r.pide or r.hash is null then return jsonb_build_object('ok', true); end if;
  if r.bloqueo_hasta > now() then
    return jsonb_build_object('ok', false, 'bloqueado_hasta', r.bloqueo_hasta);
  end if;
  if coalesce(p_pin, '') ~ '^[0-9]{4}$' and public.hash_pin(p_pin, r.sal) = r.hash then
    update public.pines set fallos = 0, bloqueo_hasta = null, ok_hasta = now() + interval '3 minutes' where user_id = auth.uid();
    return jsonb_build_object('ok', true);
  end if;
  if r.fallos + 1 >= 5 then
    update public.pines set fallos = 0, bloqueo_hasta = now() + interval '5 minutes', ok_hasta = null where user_id = auth.uid();
    return jsonb_build_object('ok', false, 'bloqueado_hasta', now() + interval '5 minutes');
  end if;
  update public.pines set fallos = r.fallos + 1, ok_hasta = null where user_id = auth.uid();
  return jsonb_build_object('ok', false, 'quedan', 4 - r.fallos);
end $$;
revoke all on function public.verificar_pin(text) from public, anon;
grant execute on function public.verificar_pin(text) to authenticated;

-- ---------------------------------------------------------------------
-- 4. La base no deja cobrar (con internet) sin el PIN reciente
-- ---------------------------------------------------------------------
create or replace function public.pin_al_cobrar()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_pide boolean; v_ok timestamptz;
begin
  if auth.uid() is null then return new; end if;
  select pide and hash is not null, ok_hasta into v_pide, v_ok from public.pines where user_id = auth.uid();
  if not coalesce(v_pide, false) then return new; end if;
  -- lo cobrado sin internet ya lo revisó el panel en esa compu
  if coalesce(new.sin_internet, false)
     or coalesce(current_setting('lc.pago_sin_internet', true), '') = 'si'
     or coalesce(new.nota, '') = 'Registrado sin internet' then
    return new;
  end if;
  if v_ok is null or v_ok < now() then
    raise exception 'Ponga su PIN para cobrar.' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.pin_al_cobrar() from public, anon, authenticated;
drop trigger if exists trg_pin_al_cobrar on public.pagos;
create trigger trg_pin_al_cobrar before insert on public.pagos
  for each row execute function public.pin_al_cobrar();

-- (sin bitácora de esta tabla: guardaría la copia cifrada del PIN y cada cobro)
