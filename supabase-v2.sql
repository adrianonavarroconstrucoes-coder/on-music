-- ============================================================
-- On Music — atualização 2: cadastro de usuários e de administradores
-- ============================================================

-- Usuários do app (cadastro de entrada: nome + celular ou e-mail)
create table if not exists usuarios (
  id bigint generated always as identity primary key,
  created_at timestamptz default now(),
  nome text not null check (length(nome) between 2 and 80),
  telefone text,
  email text,
  aceite_contato boolean not null check (aceite_contato),
  origem text
);
-- celular OU e-mail (se a tabela já existia, ajusta)
alter table usuarios add column if not exists email text;
alter table usuarios alter column telefone drop not null;
alter table usuarios drop constraint if exists usuarios_telefone_check;
alter table usuarios drop constraint if exists usuarios_contato_check;
alter table usuarios add constraint usuarios_contato_check check (
  (telefone is not null and length(telefone) between 10 and 20) or (email is not null and email like '%_@_%._%'));
alter table usuarios enable row level security;
drop policy if exists "cadastrar usuario" on usuarios;
create policy "cadastrar usuario" on usuarios for insert to anon, authenticated with check (aceite_contato);
drop policy if exists "admin usuarios" on usuarios;
create policy "admin usuarios" on usuarios for all using (is_admin()) with check (is_admin());
grant insert on usuarios to anon, authenticated;
grant select, insert, update, delete on usuarios to authenticated;
grant usage, select on all sequences in schema public to anon, authenticated;

-- Administradores: nome, data e aprovação
alter table admins add column if not exists nome text;
alter table admins add column if not exists aprovado boolean not null default false;
alter table admins add column if not exists created_at timestamptz default now();

create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid() and aprovado);
$$;

drop policy if exists "ve o proprio cadastro" on admins;
create policy "ve o proprio cadastro" on admins for select using (user_id = auth.uid());
drop policy if exists "admin gerencia admins" on admins;
create policy "admin gerencia admins" on admins for update using (is_admin()) with check (is_admin());
drop policy if exists "admin remove admins" on admins;
create policy "admin remove admins" on admins for delete using (is_admin());
grant select, update, delete on admins to authenticated;

-- Quem cria conta no link do administrador entra como "aguardando aprovação"
create or replace function novo_admin() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into admins (user_id, email, nome, aprovado)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'nome', ''), false)
  on conflict (user_id) do nothing;
  return new;
end $$;
drop trigger if exists ao_criar_usuario on auth.users;
create trigger ao_criar_usuario after insert on auth.users
  for each row execute function novo_admin();

-- Para aprovar o PRIMEIRO administrador (depois ele aprova os outros pelo painel):
-- update admins set aprovado = true where email = 'SEU-EMAIL';

-- Contas criadas antes desta atualização entram como "aguardando aprovação"
insert into admins (user_id, email, nome, aprovado)
select id, email, coalesce(raw_user_meta_data->>'nome',''), false from auth.users
on conflict (user_id) do nothing;
