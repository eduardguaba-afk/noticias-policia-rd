-- Pegar completo en Supabase > SQL Editor > Run. Se puede ejecutar más de una vez.
create table if not exists public.noticias (
  id              text primary key,
  titulo          text not null,
  url             text not null check (url ~ '^https?://'),
  medio           text not null,
  dominio         text not null,
  resumen         text not null default '',
  publicada       timestamptz not null,
  tema            text not null,
  sobre_director  boolean not null default false,
  recogida        timestamptz not null default now()
);
alter table public.noticias add column if not exists imagen text not null default '';
create index if not exists noticias_publicada_idx on public.noticias (publicada desc, id);

-- La app (clave pública) solo puede leer. Solo el recolector (clave secreta) escribe.
alter table public.noticias enable row level security;
drop policy if exists "lectura publica" on public.noticias;
create policy "lectura publica" on public.noticias for select to anon, authenticated using (true);
revoke all on public.noticias from anon, authenticated;
grant select on public.noticias to anon, authenticated;
grant all on public.noticias to service_role;
