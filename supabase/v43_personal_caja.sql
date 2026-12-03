-- =========================================================
--  v43 · Personal con código, caja que cobra, autorizaciones y bitácora de comprobantes
--
--  1. Personal: cada persona (Tomás, Bismark…) tiene su código de 4 a 6 números.
--     Las compus entran con un usuario de puesto (ventas1, ventas2, caja) y antes de
--     mandar una venta a caja (o de cobrar) se pone el código: así se sabe quién la hizo
--     y su nombre sale en la factura y en el recibo.
--  2. Quién cobra: todos / solo el administrador / solo caja (usuarios con permiso "Caja").
--  3. Autorizaciones: el administrador escoge qué necesita el código de alguien que autoriza
--     (notas de crédito, ventas a crédito, estados de cuenta).
--  4. Bitácora: cada tiquete, factura y nota de crédito queda anotado (antes no salían).
-- =========================================================

-- ---------- 1. personal ----------
create table if not exists public.personal (
  id         bigint generated always as identity primary key,
  nombre     text not null check (char_length(btrim(nombre)) between 2 and 40),
  pin        text not null unique,                  -- hash del código (nunca el código)
  vende      boolean not null default true,
  cobra      boolean not null default false,
  autoriza   boolean not null default false,
  activo     boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.personal enable row level security;
drop policy if exists personal_admin on public.personal;
create policy personal_admin on public.personal for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop trigger if exists trg_auditoria on public.personal;
create trigger trg_auditoria after insert or delete or update on public.personal
  for each row when (auth.uid() is not null) execute function public.registrar_auditoria();

-- la sal es una sola (así el código dice quién es); no la ve nadie directo
create table if not exists public.personal_conf (
  id  smallint primary key default 1 check (id = 1),
  sal text not null default encode(extensions.gen_random_bytes(16), 'hex')
);
insert into public.personal_conf (id) values (1) on conflict do nothing;
alter table public.personal_conf enable row level security;

-- intentos malos por usuario del panel (5 malos = 5 minutos)
create table if not exists public.personal_intentos (
  user_id       uuid primary key,
  fallos        int not null default 0,
  bloqueo_hasta timestamptz
);
alter table public.personal_intentos enable row level security;

create or replace function public.personal_guardar(p_id bigint, p_nombre text, p_codigo text, p_vende boolean, p_cobra boolean, p_autoriza boolean, p_activo boolean)
returns bigint language plpgsql security definer set search_path = '' as $$
declare v_sal text; v_pin text; v_id bigint;
begin
  if not public.es_administrador() then raise exception 'Solo el administrador agrega o cambia el personal.' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_nombre, ''))) < 2 then raise exception 'Escriba el nombre.'; end if;
  if p_codigo is not null and p_codigo <> '' then
    if p_codigo !~ '^[0-9]{4,6}$' then raise exception 'El código son de 4 a 6 números.'; end if;
    if p_codigo ~ '^(\d)\1+$' or '0123456789' like '%' || p_codigo || '%' or '9876543210' like '%' || p_codigo || '%' then
      raise exception 'Ese código es muy fácil de adivinar (1111, 1234…). Use otro.';
    end if;
    select sal into v_sal from public.personal_conf where id = 1;
    v_pin := public.hash_pin(p_codigo, v_sal);
    if exists (select 1 from public.personal where pin = v_pin and id is distinct from p_id) then
      raise exception 'Ese código ya lo tiene otra persona. Use otro.';
    end if;
  elsif p_id is null then
    raise exception 'Ponga el código de la persona.';
  end if;
  if p_id is null then
    insert into public.personal (nombre, pin, vende, cobra, autoriza, activo)
    values (btrim(p_nombre), v_pin, coalesce(p_vende, true), coalesce(p_cobra, false), coalesce(p_autoriza, false), coalesce(p_activo, true))
    returning id into v_id;
  else
    update public.personal set nombre = btrim(p_nombre), pin = coalesce(v_pin, pin), vende = coalesce(p_vende, vende),
           cobra = coalesce(p_cobra, cobra), autoriza = coalesce(p_autoriza, autoriza), activo = coalesce(p_activo, activo), updated_at = now()
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Esa persona ya no existe.'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.personal_lista()
returns setof jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', id, 'nombre', nombre, 'vende', vende, 'cobra', cobra, 'autoriza', autoriza, 'activo', activo)
  from public.personal where public.is_admin() order by activo desc, nombre;
$$;

-- copia para revisar el código sin internet en las compus del almacén
create or replace function public.personal_local()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when public.es_personal() then jsonb_build_object(
    'sal', (select sal from public.personal_conf where id = 1),
    'lista', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nombre', nombre, 'pin', pin, 'vende', vende, 'cobra', cobra, 'autoriza', autoriza)
                       order by nombre) from public.personal where activo), '[]'::jsonb)) end;
$$;

-- ¿de quién es este código? p_para: vende | cobra | autoriza
create or replace function public.personal_quien(p_codigo text, p_para text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare i public.personal_intentos%rowtype; v_sal text; r public.personal%rowtype;
begin
  if not public.es_personal() then raise exception 'Sin permiso.' using errcode = '42501'; end if;
  insert into public.personal_intentos (user_id) values (auth.uid()) on conflict do nothing;
  select * into i from public.personal_intentos where user_id = auth.uid() for update;
  if i.bloqueo_hasta > now() then return jsonb_build_object('ok', false, 'bloqueado_hasta', i.bloqueo_hasta); end if;
  select sal into v_sal from public.personal_conf where id = 1;
  if coalesce(p_codigo, '') ~ '^[0-9]{4,6}$' then
    select * into r from public.personal where pin = public.hash_pin(p_codigo, v_sal) and activo;
  end if;
  if r.id is null then
    if i.fallos + 1 >= 5 then
      update public.personal_intentos set fallos = 0, bloqueo_hasta = now() + interval '5 minutes' where user_id = auth.uid();
      return jsonb_build_object('ok', false, 'bloqueado_hasta', now() + interval '5 minutes');
    end if;
    update public.personal_intentos set fallos = i.fallos + 1 where user_id = auth.uid();
    return jsonb_build_object('ok', false, 'quedan', 4 - i.fallos);
  end if;
  update public.personal_intentos set fallos = 0, bloqueo_hasta = null where user_id = auth.uid();
  if (p_para = 'vende' and not r.vende) or (p_para = 'cobra' and not r.cobra) or (p_para = 'autoriza' and not r.autoriza) then
    return jsonb_build_object('ok', false, 'nombre', r.nombre,
      'error', r.nombre || case p_para when 'vende' then ' no está habilitado para vender.' when 'cobra' then ' no está habilitado para cobrar.' else ' no puede autorizar esto.' end);
  end if;
  return jsonb_build_object('ok', true, 'id', r.id, 'nombre', r.nombre, 'vende', r.vende, 'cobra', r.cobra, 'autoriza', r.autoriza);
end $$;

-- ---------- quién atendió cada venta ----------
alter table public.pedidos add column if not exists vendedor_id bigint references public.personal(id) on delete set null;
alter table public.pedidos add column if not exists vendedor text;
alter table public.pedidos add column if not exists cajero_id bigint references public.personal(id) on delete set null;
alter table public.pedidos add column if not exists cajero text;
alter table public.pedidos add column if not exists en_caja boolean not null default false;

-- esas columnas solo se cambian con marcar_atendio (nadie se pone otro nombre a mano)
create or replace function public.proteger_atendio()
returns trigger language plpgsql set search_path = '' as $$
begin
  if coalesce(current_setting('lc.atendio', true), '') <> 'si' then
    if tg_op = 'INSERT' then
      new.vendedor_id := null; new.vendedor := null; new.cajero_id := null; new.cajero := null; new.en_caja := false;
    else
      new.vendedor_id := old.vendedor_id; new.vendedor := old.vendedor;
      new.cajero_id := old.cajero_id; new.cajero := old.cajero; new.en_caja := old.en_caja;
    end if;
  end if;
  -- terminada o anulada: ya no espera en caja
  if new.en_caja and new.estado <> 'abierta' then new.en_caja := false; end if;
  return new;
end $$;
drop trigger if exists trg_proteger_atendio on public.pedidos;
create trigger trg_proteger_atendio before insert or update on public.pedidos for each row execute function public.proteger_atendio();

-- p_rol: vende (quién la hizo) · caja (la hizo y la manda a caja) · cobra (la cobró o facturó en caja)
create or replace function public.marcar_atendio(p_pedido bigint, p_rol text, p_personal bigint default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.personal%rowtype; v_estado text;
begin
  if not (public.puede('ventas') or public.puede('caja')) then raise exception 'Sin permiso.' using errcode = '42501'; end if;
  if p_rol not in ('vende', 'caja', 'cobra') then raise exception 'Rol desconocido.'; end if;
  select estado into v_estado from public.pedidos where id = p_pedido;
  if v_estado is null then raise exception 'La venta ya no existe.'; end if;
  if p_personal is not null then
    select * into r from public.personal where id = p_personal and activo;
    if r.id is null then raise exception 'Esa persona no está activa.'; end if;
    if p_rol in ('vende', 'caja') and not r.vende then raise exception '% no está habilitado para vender.', r.nombre; end if;
    if p_rol = 'cobra' and not r.cobra then raise exception '% no está habilitado para cobrar.', r.nombre; end if;
  end if;
  perform set_config('lc.atendio', 'si', true);
  perform set_config('lc.bitacora_origen', case p_rol when 'caja' then 'enviada a caja' when 'cobra' then 'atendida en caja' else 'vendedor' end, true);
  if p_rol in ('vende', 'caja') then
    update public.pedidos set vendedor_id = coalesce(r.id, vendedor_id), vendedor = coalesce(r.nombre, vendedor),
           en_caja = (p_rol = 'caja' and v_estado = 'abierta') or (en_caja and p_rol = 'vende')
     where id = p_pedido;
  else
    update public.pedidos set cajero_id = coalesce(r.id, cajero_id), cajero = coalesce(r.nombre, cajero), en_caja = false where id = p_pedido;
  end if;
  perform set_config('lc.atendio', '', true);
  perform set_config('lc.bitacora_origen', '', true);
  return jsonb_build_object('ok', true, 'nombre', r.nombre);
end $$;

-- ---------- 2. quién cobra: todos | admin | caja ----------
alter table public.config_cobro add column if not exists modo text;
update public.config_cobro set modo = case when solo_admin then 'admin' else 'todos' end where modo is null;
alter table public.config_cobro alter column modo set default 'todos';
alter table public.config_cobro alter column modo set not null;
alter table public.config_cobro drop constraint if exists config_cobro_modo_check;
alter table public.config_cobro add constraint config_cobro_modo_check check (modo in ('todos', 'admin', 'caja'));

create or replace function public.modo_cobro()
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select modo from public.config_cobro where id = 1), 'todos');
$$;
create or replace function public.solo_admin_cobra()
returns boolean language sql stable security definer set search_path = '' as $$
  select public.modo_cobro() <> 'todos';
$$;
create or replace function public.puede_cobrar()
returns boolean language sql stable security definer set search_path = '' as $$
  select case public.modo_cobro()
    when 'todos' then true
    when 'admin' then public.es_administrador()
    else public.es_administrador() or public.puede('caja') end;
$$;

create or replace function public.cobro_solo_admin()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_offline boolean; v_quien text;
begin
  -- lo de la página (clientes sin cuenta) y lo que hace el sistema no pasa por aquí
  if auth.uid() is null or public.puede_cobrar() then
    if tg_op = 'INSERT' and coalesce(current_setting('lc.pago_sin_internet', true), '') = 'si' then new.sin_internet := true; end if;
    return new;
  end if;
  v_quien := case public.modo_cobro() when 'caja' then 'caja' else 'el administrador' end;
  if tg_op = 'INSERT' then
    v_offline := coalesce(new.sin_internet, false) or coalesce(current_setting('lc.pago_sin_internet', true), '') = 'si';
    if not v_offline then
      raise exception 'Solo % cobra. Guarde la venta con “Enviar a %”.', v_quien,
        case public.modo_cobro() when 'caja' then 'caja' else 'cobrar' end using errcode = '42501';
    end if;
    new.sin_internet := true;
    return new;
  end if;
  -- UPDATE: marcar "Ya lo vi en el banco" también es cobrar
  if coalesce(new.verificado, false) and not coalesce(old.verificado, false) then
    raise exception 'Solo % marca los pagos como vistos en el banco.', v_quien using errcode = '42501';
  end if;
  new.sin_internet := old.sin_internet;
  return new;
end $$;

create or replace function public.poner_modo_cobro(p_modo text)
returns text language plpgsql security definer set search_path = '' as $$
begin
  if not public.es_administrador() then raise exception 'Solo el administrador cambia esto.' using errcode = '42501'; end if;
  if p_modo not in ('todos', 'admin', 'caja') then raise exception 'Modo desconocido.'; end if;
  update public.config_cobro set modo = p_modo, solo_admin = (p_modo <> 'todos'), cambiado_por = auth.uid(), cambiado_at = now() where id = 1;
  return p_modo;
end $$;
-- el interruptor viejo sigue funcionando (encendido = solo el administrador)
create or replace function public.poner_solo_admin_cobra(p_activo boolean)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform public.poner_modo_cobro(case when coalesce(p_activo, false) then 'admin' else 'todos' end);
  return coalesce(p_activo, false);
end $$;

-- ---------- 3. ajustes nuevos ----------
alter table public.ajustes drop constraint if exists ajuste_clave_valida;
alter table public.ajustes add constraint ajuste_clave_valida check (clave = any (array['telefono', 'whatsapp', 'telefono2', 'direccion', 'horario', 'horario_semana',
  'facebook', 'aviso', 'sinpe_numero', 'sinpe_titular', 'envio_activo', 'envio_zonas', 'envio_nota', 'condiciones_credito',
  'interes_mora_activo', 'interes_mora_pct', 'interes_mora_gracia', 'sesion_minutos', 'codigo_personal', 'autorizar']));
alter table public.ajustes drop constraint if exists ajuste_v43;
alter table public.ajustes add constraint ajuste_v43 check (
  (clave <> 'codigo_personal' or valor in ('si', 'no'))
  and (clave <> 'autorizar' or valor ~ '^((nc|credito|estado_cuenta)(,(nc|credito|estado_cuenta))*)?$'));
insert into public.ajustes (clave, valor) values ('codigo_personal', 'no'), ('autorizar', '') on conflict do nothing;

-- queda en la bitácora quién autorizó qué
create or replace function public.autorizar(p_codigo text, p_que text, p_detalle text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_quien text;
begin
  if p_que not in ('nc', 'credito', 'estado_cuenta') then raise exception 'No se sabe qué autorizar.'; end if;
  r := public.personal_quien(p_codigo, 'autoriza');
  if not coalesce((r ->> 'ok')::boolean, false) then return r; end if;
  select coalesce(nullif(a.nombre, ''), 'Usuario') into v_quien from public.admins a where a.user_id = auth.uid();
  insert into public.auditoria (user_id, quien, tabla, accion, registro, etiqueta, cambios, origen, motivo)
  values (auth.uid(), coalesce(v_quien, 'Usuario'), 'autorizaciones', 'INSERT', r ->> 'id', left(nullif(btrim(coalesce(p_detalle, '')), ''), 120),
          jsonb_build_object('autorizo', r ->> 'nombre', 'que', p_que), 'autorización', null);
  return r;
end $$;

-- ---------- 4. bitácora de comprobantes electrónicos ----------
create or replace function public.auditar_fe()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_quien text; v_uid uuid; v_et text; v_cambios jsonb; v_tipo text;
begin
  v_tipo := case new.tipo when '01' then 'Factura' when '03' then 'Nota de crédito' when '04' then 'Tiquete' when '08' then 'Factura de compra' else 'Comprobante' end;
  if tg_op = 'UPDATE' then
    if new.estado is not distinct from old.estado and new.anulado is not distinct from old.anulado then return new; end if;
    v_cambios := '{}'::jsonb;
    if new.estado is distinct from old.estado then v_cambios := v_cambios || jsonb_build_object('estado', jsonb_build_array(old.estado, new.estado)); end if;
    if new.anulado is distinct from old.anulado then v_cambios := v_cambios || jsonb_build_object('anulado', jsonb_build_array(old.anulado, new.anulado)); end if;
    -- lo que contesta Hacienda lo anota el sistema; el detalle del rechazo va como motivo
    v_uid := auth.uid();
  else
    v_uid := coalesce(auth.uid(), new.creado_por);
    v_cambios := jsonb_build_object('tipo', v_tipo, 'total', new.total, 'estado', new.estado, 'ambiente', new.ambiente)
      || case when new.situacion = '3' then jsonb_build_object('situacion', 'sin internet') else '{}'::jsonb end;
  end if;
  if v_uid is not null then
    select coalesce(nullif(a.nombre, ''), 'Usuario') into v_quien from public.admins a where a.user_id = v_uid;
  end if;
  v_et := concat_ws(' · ', v_tipo || ' N.º ' || ltrim(right(new.consecutivo, 10), '0'),
                    (select p.codigo from public.pedidos p where p.id = new.pedido_id), new.receptor ->> 'nombre');
  insert into public.auditoria (user_id, quien, tabla, accion, registro, etiqueta, cambios, origen, motivo)
  values (v_uid, coalesce(v_quien, case when tg_op = 'UPDATE' then 'Hacienda' else 'Sistema' end), 'fe_documentos', tg_op, new.id::text,
          left(v_et, 120), v_cambios,
          case when new.reemplaza_id is not null and tg_op = 'INSERT' then 'reemplazo de un rechazado' end,
          case when tg_op = 'UPDATE' and new.estado = 'rechazado' then left(new.detalle, 300) end);
  return new;
end $$;
drop trigger if exists trg_auditoria_fe on public.fe_documentos;
create trigger trg_auditoria_fe after insert or update of estado, anulado on public.fe_documentos
  for each row execute function public.auditar_fe();

-- lo que ya se emitió antes de esta versión también queda en la bitácora
insert into public.auditoria (user_id, quien, tabla, accion, registro, etiqueta, cambios, origen, creado)
select f.creado_por, coalesce(nullif(a.nombre, ''), 'Sistema'), 'fe_documentos', 'INSERT', f.id::text,
       left(concat_ws(' · ', case f.tipo when '01' then 'Factura' when '03' then 'Nota de crédito' when '04' then 'Tiquete' when '08' then 'Factura de compra' else 'Comprobante' end
            || ' N.º ' || ltrim(right(f.consecutivo, 10), '0'), p.codigo, f.receptor ->> 'nombre'), 120),
       jsonb_build_object('total', f.total, 'estado', f.estado, 'ambiente', f.ambiente), 'anotado después', f.created_at
from public.fe_documentos f
left join public.admins a on a.user_id = f.creado_por
left join public.pedidos p on p.id = f.pedido_id
where not exists (select 1 from public.auditoria x where x.tabla = 'fe_documentos' and x.registro = f.id::text);

-- ---------- permisos de las funciones ----------
revoke all on function public.personal_guardar(bigint, text, text, boolean, boolean, boolean, boolean) from public, anon;
revoke all on function public.personal_lista() from public, anon;
revoke all on function public.personal_local() from public, anon;
revoke all on function public.personal_quien(text, text) from public, anon;
revoke all on function public.marcar_atendio(bigint, text, bigint) from public, anon;
revoke all on function public.poner_modo_cobro(text) from public, anon;
revoke all on function public.autorizar(text, text, text) from public, anon;
revoke all on function public.puede_cobrar() from public, anon;
revoke all on function public.modo_cobro() from public, anon;
revoke all on function public.auditar_fe() from public, anon, authenticated;
revoke all on function public.proteger_atendio() from public, anon, authenticated;
grant execute on function public.personal_guardar(bigint, text, text, boolean, boolean, boolean, boolean) to authenticated;
grant execute on function public.personal_lista() to authenticated;
grant execute on function public.personal_local() to authenticated;
grant execute on function public.personal_quien(text, text) to authenticated;
grant execute on function public.marcar_atendio(bigint, text, bigint) to authenticated;
grant execute on function public.poner_modo_cobro(text) to authenticated;
grant execute on function public.autorizar(text, text, text) to authenticated;
grant execute on function public.puede_cobrar() to authenticated;
grant execute on function public.modo_cobro() to authenticated;

-- teléfono 2 ya no se usa (lo pidió don Roberto)
delete from public.ajustes where clave = 'telefono2';
