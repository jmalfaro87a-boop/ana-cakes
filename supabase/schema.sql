-- =========================================================
-- Ana Cakes · Base de datos (Supabase / PostgreSQL)
-- Pegar completo en Supabase → SQL Editor → Run
-- =========================================================

-- Productos y precios (el servidor calcula el total con estos precios)
create table if not exists products (
  k      text primary key,
  name   text not null,
  price  integer not null check (price >= 0)
);
insert into products (k, name, price) values
  ('u', 'Porción personal', 2300),
  ('p', 'Queque pequeño 1 lb', 7000),
  ('m', 'Queque mediano 1,5 lb', 10500),
  ('g', 'Queque grande 2 lb', 13000)
on conflict (k) do update set name = excluded.name, price = excluded.price;

-- Clientes: se crean solos con cada pedido (clave = teléfono de 8 dígitos)
create table if not exists customers (
  phone  text primary key check (phone ~ '^[0-9]{8}$'),
  name   text not null,
  since  timestamptz not null default now(),
  last   timestamptz not null default now()
);
alter table customers add column if not exists notes text not null default '';

-- Pedidos
create table if not exists orders (
  code         text primary key,
  phone        text not null references customers(phone) on update cascade,
  name         text not null,
  pickup_date  date not null,
  items        jsonb not null,
  total        integer not null,
  pay          text not null check (pay in ('sinpe','efectivo')),
  paid         boolean not null default false,
  paid_at      timestamptz,
  status       text not null default 'pendiente'
               check (status in ('pendiente','confirmado','horno','listo','entregado','cancelado')),
  notes        text not null default '',
  src          text not null default 'web' check (src in ('web','manual')),
  created_at   timestamptz not null default now(),
  log          jsonb not null default '{}'::jsonb,   -- fecha de cada cambio de estado
  notified     jsonb not null default '{}'::jsonb    -- avisos de WhatsApp enviados por estado
);
create index if not exists orders_phone_idx on orders(phone);
alter table orders add column if not exists seller text not null default '';
create index if not exists orders_date_idx  on orders(pickup_date);

-- Administradores (usuarios de Supabase Auth autorizados)
create table if not exists admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid());
$$;

-- ---------- Seguridad (RLS): los clientes NO pueden leer la tabla ----------
alter table products  enable row level security;
alter table customers enable row level security;
alter table orders    enable row level security;
alter table admins    enable row level security;

drop policy if exists products_read  on products;
drop policy if exists products_admin on products;
drop policy if exists customers_admin on customers;
drop policy if exists orders_admin   on orders;
drop policy if exists admins_self    on admins;

create policy products_read   on products  for select using (true);
create policy products_admin  on products  for all using (is_admin()) with check (is_admin());
create policy customers_admin on customers for all using (is_admin()) with check (is_admin());
create policy orders_admin    on orders    for all using (is_admin()) with check (is_admin());
create policy admins_self     on admins    for select using (user_id = auth.uid());

-- ---------- Permisos de tabla (las reglas RLS de arriba limitan qué filas) ----------
revoke all on products, customers, orders, admins from anon, authenticated;
grant select on products to anon, authenticated;
grant select, insert, update, delete on products, customers, orders to authenticated;
grant select on admins to authenticated;

-- ---------- Vendedores (lista de validación, solo administradoras) ----------
create table if not exists sellers (
  name       text primary key,
  created_at timestamptz not null default now()
);
alter table sellers enable row level security;
drop policy if exists sellers_admin on sellers;
create policy sellers_admin on sellers for all using (is_admin()) with check (is_admin());
revoke all on sellers from anon, authenticated;
grant select, insert, update, delete on sellers to authenticated;
insert into sellers (name) values ('Jessy Alfaro'), ('Ana Lidieth') on conflict do nothing;

-- ---------- Hacer un pedido (clientes y administradores) ----------
create or replace function place_order(
  p_name text, p_phone text, p_date date, p_items jsonb,
  p_pay text, p_notes text default '', p_src text default 'web'
) returns orders
language plpgsql security definer set search_path = public as $$
declare
  v_phone text := right(regexp_replace(coalesce(p_phone,''), '\D', '', 'g'), 8);
  v_name  text := btrim(coalesce(p_name,''));
  v_total integer := 0;
  v_count integer := 0;
  v_code  text;
  v_abc   text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_row   orders;
  r record;
begin
  if length(v_name) < 1 or length(v_name) > 80 then raise exception 'Nombre inválido'; end if;
  if length(v_phone) <> 8 then raise exception 'Teléfono inválido'; end if;
  if p_date is null or p_date < (now() at time zone 'America/Costa_Rica')::date then raise exception 'Fecha inválida'; end if;
  if p_pay not in ('sinpe','efectivo') then raise exception 'Forma de pago inválida'; end if;

  for r in select key, value from jsonb_each_text(coalesce(p_items,'{}'::jsonb)) loop
    if r.value !~ '^[0-9]{1,2}$' then raise exception 'Cantidad inválida'; end if;
    if r.value::int > 0 then
      if not exists (select 1 from products where k = r.key) then raise exception 'Producto inválido'; end if;
      v_total := v_total + r.value::int * (select price from products where k = r.key);
      v_count := v_count + r.value::int;
    end if;
  end loop;
  if v_count = 0 then raise exception 'El pedido está vacío'; end if;

  loop
    v_code := 'AC-';
    for i in 1..4 loop v_code := v_code || substr(v_abc, 1 + floor(random()*length(v_abc))::int, 1); end loop;
    exit when not exists (select 1 from orders where code = v_code);
  end loop;

  insert into customers(phone, name) values (v_phone, v_name)
  on conflict (phone) do update set name = excluded.name, last = now();

  insert into orders(code, phone, name, pickup_date, items, total, pay, notes, src)
  values (v_code, v_phone, v_name, p_date, p_items, v_total, p_pay,
          left(coalesce(p_notes,''), 500),
          case when p_src = 'manual' and is_admin() then 'manual' else 'web' end)
  returning * into v_row;
  return v_row;
end $$;

-- ---------- "Mis pedidos": teléfono + código de cualquier pedido ----------
create or replace function my_orders(p_phone text, p_code text) returns setof orders
language plpgsql stable security definer set search_path = public as $$
declare v_phone text := right(regexp_replace(coalesce(p_phone,''), '\D', '', 'g'), 8);
begin
  if exists (select 1 from orders where phone = v_phone and code = upper(btrim(p_code))) then
    return query select * from orders where phone = v_phone order by created_at desc limit 50;
  end if;
end $$;

revoke all on function place_order(text,text,date,jsonb,text,text,text) from public;
revoke all on function my_orders(text,text) from public;
grant execute on function place_order(text,text,date,jsonb,text,text,text) to anon, authenticated;
grant execute on function my_orders(text,text) to anon, authenticated;

-- Avisos en vivo en el panel
do $$ begin
  alter publication supabase_realtime add table orders;
exception when duplicate_object then null; end $$;

-- ---------- Edición de pedidos y registro de eliminados ----------
alter table orders add column if not exists list_total integer;   -- precio de lista si se cobró distinto (descuento)
alter table orders add column if not exists edited_at timestamptz;
alter table orders add column if not exists edited_by text not null default '';

create table if not exists deleted_orders (
  id            bigserial primary key,
  code          text not null,
  data          jsonb not null,
  deleted_by    uuid,
  deleted_email text not null default '',
  reason        text not null default '',
  deleted_at    timestamptz not null default now()
);
alter table deleted_orders enable row level security;
drop policy if exists deleted_orders_admin on deleted_orders;
create policy deleted_orders_admin on deleted_orders for select using (is_admin());
revoke all on deleted_orders from anon, authenticated;
grant select on deleted_orders to authenticated;

create or replace function log_order_delete() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into deleted_orders (code, data, deleted_by, deleted_email, reason)
  values (old.code, to_jsonb(old), auth.uid(), coalesce(auth.jwt()->>'email', ''), coalesce(old.log->>'motivo', ''));
  return old;
end $$;
revoke all on function log_order_delete() from public;
drop trigger if exists orders_log_delete on orders;
create trigger orders_log_delete before delete on orders for each row execute function log_order_delete();

-- ---------- Registro de cancelados (misma tabla que eliminados) ----------
alter table deleted_orders add column if not exists kind text not null default 'eliminado'
  check (kind in ('eliminado','cancelado'));

create or replace function log_order_cancel() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'cancelado' and old.status is distinct from 'cancelado' then
    insert into deleted_orders (code, data, deleted_by, deleted_email, reason, kind)
    values (new.code, to_jsonb(new), auth.uid(), coalesce(auth.jwt()->>'email', ''), coalesce(new.log->>'motivo', ''), 'cancelado');
  end if;
  return new;
end $$;
revoke all on function log_order_cancel() from public;
drop trigger if exists orders_log_cancel on orders;
create trigger orders_log_cancel after update of status on orders for each row execute function log_order_cancel();
