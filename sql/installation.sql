-- =====================================================================
-- COORDINATION MUNICIPALE (Commune de Thiaroye sur Mer)
-- Script d'installation de la base Supabase. À coller UNE SEULE FOIS
-- dans Supabase > SQL Editor > New query, puis cliquer sur « Run ».
-- Avant de lancer : remplacez, tout en bas, VOTRE_IDENTIFIANT et
-- VOTRE_MOT_DE_PASSE par l'identifiant et le mot de passe que vous
-- voulez utiliser (8 caractères au moins). Ne les communiquez à personne.
-- Le script peut être relancé sans danger : il ne supprime aucune donnée.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- 1. Tables ------------------------------------------------------------
-- Toutes les données de la plateforme : une ligne par fiche.
create table if not exists public.docs (
  col  text not null,                 -- rubrique (utilisateurs, entrees, finances…)
  id   text not null,                 -- identifiant de la fiche
  data jsonb not null default '{}'::jsonb,
  maj_le  timestamptz not null default now(),
  maj_par uuid default auth.uid(),
  primary key (col, id)
);
alter table public.docs replica identity full;

-- Comptes de connexion : un compte = un agent de l'organigramme.
create table if not exists public.comptes (
  uid      uuid primary key references auth.users(id) on delete cascade,
  login    text unique not null,
  agent_id text,                      -- fiche de l'agent dans « utilisateurs »
  admin    boolean not null default false,
  actif    boolean not null default true,
  cree_le  timestamptz not null default now()
);

-- 2. Fonctions d'habilitation ------------------------------------------
create or replace function public.cm_compte() returns public.comptes
language sql stable security definer set search_path = public as $$
  select * from public.comptes where uid = auth.uid() and actif
$$;

-- Fiche de l'agent connecté (rôle, division, bureau).
create or replace function public.cm_moi() returns jsonb
language sql stable security definer set search_path = public as $$
  select d.data || jsonb_build_object('id', d.id)
  from public.comptes c join public.docs d on d.col = 'utilisateurs' and d.id = c.agent_id
  where c.uid = auth.uid() and c.actif and coalesce(d.data->>'statut','') <> 'suspendu'
$$;

create or replace function public.cm_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select admin from public.comptes where uid = auth.uid() and actif), false)
      or coalesce(public.cm_moi()->>'roleCode','') = 'SP_COS'
$$;

-- Niveau : 1 Maire, 2 SM et SP, 3 chef de division, 4 chef de bureau, 5 agent.
create or replace function public.cm_niveau() returns int
language sql stable security definer set search_path = public as $$
  select case
    when public.cm_admin() then 2
    else case public.cm_moi()->>'roleCode'
      when 'MAIRE' then 1 when 'SM' then 2 when 'SP_COS' then 2
      when 'CHEF_DIV' then 3 when 'CHEF_BUR' then 4 when 'AGENT' then 5
      else 9 end
  end
$$;

create or replace function public.cm_finances() returns boolean
language sql stable security definer set search_path = public as $$
  select public.cm_niveau() <= 2
      or (public.cm_moi()->>'roleCode' = 'CHEF_DIV' and public.cm_moi()->>'divisionId' = 'dagf')
$$;

-- Une ligne de registre est visible par : Maire, SM, SP ; son service ;
-- son bureau ; la personne à qui elle est imputée ; son auteur ; les services
-- avec qui le registre est partagé ou qui y saisissent.
create or replace function public.cm_entree_visible(e jsonb, auteur uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.cm_moi(); n int := public.cm_niveau(); r jsonb;
begin
  if n <= 2 then return true; end if;
  if m is null then return false; end if;
  if auteur = auth.uid() then return true; end if;
  if exists (select 1 from jsonb_each_text(coalesce(e->'v','{}'::jsonb)) x where x.value = m->>'id') then return true; end if;
  if n = 3 and m->>'divisionId' is not null and (e->>'serviceId' = m->>'divisionId'
     or exists (select 1 from jsonb_each_text(coalesce(e->'v','{}'::jsonb)) x where x.value = m->>'divisionId')) then return true; end if;
  if n = 4 and m->>'bureauId' is not null and e->>'bureauId' = m->>'bureauId' then return true; end if;
  select data into r from public.docs where col = 'registres' and id = e->>'registreId';
  if r is not null then
    if coalesce(r->'saisiePar','[]'::jsonb) ?| array[coalesce(m->>'id',''), coalesce(m->>'divisionId',''), coalesce(m->>'bureauId','')] then return true; end if;
    if coalesce((r->>'partage')::boolean,false) and coalesce(r->'services','[]'::jsonb) ? coalesce(m->>'divisionId','') then return true; end if;
    if n >= 4 and coalesce((r->>'ouvert')::boolean,false) and e->>'serviceId' = m->>'divisionId' and auteur = auth.uid() then return true; end if;
  end if;
  return false;
end $$;

-- Droit de lecture d'une fiche.
create or replace function public.cm_peut_lire(c text, d jsonb, auteur uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare n int := public.cm_niveau(); m jsonb;
begin
  if public.cm_compte() is null then return false; end if;
  if n <= 2 then return true; end if;
  if c in ('finances','execution') then return public.cm_finances(); end if;
  if c in ('journal','modeles') then return false; end if;
  if c = 'entrees' then return public.cm_entree_visible(d, auteur); end if;
  if c = 'rh' then
    m := public.cm_moi();
    return public.cm_finances() or coalesce(m->>'bureauId','') like '%personnel%';
  end if;
  return true;
end $$;

-- Droit d'écriture (création, modification, suppression).
create or replace function public.cm_peut_ecrire(c text, d jsonb, auteur uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.cm_moi(); n int := public.cm_niveau(); r jsonb;
begin
  if public.cm_compte() is null then return false; end if;
  if public.cm_admin() then return true; end if;
  if c = 'journal' then return true; end if;
  if c = 'execution' then return public.cm_finances(); end if;
  if c = 'entrees' then
    if n <= 2 then return true; end if;
    if public.cm_entree_visible(d, auteur) then return true; end if;
    select data into r from public.docs where col = 'registres' and id = d->>'registreId';
    if r is not null and coalesce((r->>'ouvert')::boolean,false) and d->>'serviceId' = m->>'divisionId' then return true; end if;
    if n = 3 and d->>'serviceId' = m->>'divisionId' then return true; end if;
    return false;
  end if;
  return false;  -- tout le reste : seul le SP (administrateur) modifie
end $$;

-- 3. Règles d'accès (RLS) ----------------------------------------------
alter table public.docs enable row level security;
alter table public.comptes enable row level security;

drop policy if exists lire on public.docs;
create policy lire on public.docs for select to authenticated
  using (public.cm_peut_lire(col, data, maj_par));
drop policy if exists creer on public.docs;
create policy creer on public.docs for insert to authenticated
  with check (public.cm_peut_ecrire(col, data, auth.uid()));
drop policy if exists modifier on public.docs;
create policy modifier on public.docs for update to authenticated
  using (public.cm_peut_ecrire(col, data, maj_par) or (col = 'entrees' and maj_par = auth.uid()))
  with check (public.cm_peut_ecrire(col, data, maj_par) or (col = 'entrees' and maj_par = auth.uid()));
drop policy if exists supprimer on public.docs;
create policy supprimer on public.docs for delete to authenticated
  using (public.cm_admin() or public.cm_niveau() <= 2 or (col = 'entrees' and maj_par = auth.uid()));

drop policy if exists lire_comptes on public.comptes;
create policy lire_comptes on public.comptes for select to authenticated
  using (uid = auth.uid() or public.cm_admin());

-- L'auteur d'origine d'une ligne est conservé quand quelqu'un d'autre la modifie.
create or replace function public.cm_docs_maj() returns trigger
language plpgsql as $$
begin
  new.maj_le := now();
  if tg_op = 'UPDATE' then new.maj_par := old.maj_par; else new.maj_par := coalesce(auth.uid(), new.maj_par); end if;
  return new;
end $$;
drop trigger if exists cm_docs_maj on public.docs;
create trigger cm_docs_maj before insert or update on public.docs
  for each row execute function public.cm_docs_maj();

-- Modification partielle d'une fiche (fusion des champs).
create or replace function public.cm_fusion(p_col text, p_id text, p_patch jsonb) returns jsonb
language sql security invoker set search_path = public as $$
  update public.docs set data = data || p_patch where col = p_col and id = p_id returning data
$$;

-- 4. Gestion des comptes par le SP --------------------------------------
create or replace function public.cm_creer_compte(p_login text, p_mdp text, p_agent text, p_admin boolean default false)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare v_uid uuid := gen_random_uuid(); v_mail text;
begin
  if not public.cm_admin() and exists (select 1 from public.comptes) then
    raise exception 'Seul le Secrétaire permanent peut créer des comptes';
  end if;
  p_login := lower(trim(p_login));
  if p_login !~ '^[a-z0-9][a-z0-9._]{2,30}$' then
    raise exception 'Identifiant invalide : 3 à 31 lettres minuscules, chiffres, points';
  end if;
  if length(p_mdp) < 8 then raise exception 'Mot de passe trop court : 8 caractères au moins'; end if;
  if exists (select 1 from public.comptes where login = p_login) then raise exception 'Cet identifiant existe déjà'; end if;
  v_mail := p_login || '@agents.coordination-municipale.local';
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token, reauthentication_token)
  values ('00000000-0000-0000-0000-000000000000', v_uid, 'authenticated', 'authenticated', v_mail,
    crypt(p_mdp, gen_salt('bf')), now(), '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object('login', p_login), now(), now(), '', '', '', '', '', '', '', '');
  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), v_uid, v_uid::text,
    jsonb_build_object('sub', v_uid::text, 'email', v_mail, 'email_verified', true), 'email', now(), now(), now());
  insert into public.comptes (uid, login, agent_id, admin) values (v_uid, p_login, p_agent, p_admin);
  return v_uid;
end $$;

create or replace function public.cm_mot_de_passe(p_uid uuid, p_mdp text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not (public.cm_admin() or p_uid = auth.uid()) then raise exception 'Non autorisé'; end if;
  if length(p_mdp) < 8 then raise exception 'Mot de passe trop court : 8 caractères au moins'; end if;
  update auth.users set encrypted_password = crypt(p_mdp, gen_salt('bf')), updated_at = now() where id = p_uid;
end $$;

create or replace function public.cm_compte_maj(p_uid uuid, p_agent text, p_actif boolean, p_admin boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.cm_admin() then raise exception 'Non autorisé'; end if;
  if p_uid = auth.uid() and (not p_actif or not p_admin) and (select admin from public.comptes where uid = p_uid) then
    raise exception 'Vous ne pouvez pas retirer vos propres droits';
  end if;
  update public.comptes set agent_id = p_agent, actif = p_actif, admin = p_admin where uid = p_uid;
  if not p_actif then delete from auth.sessions where user_id = p_uid; end if;
end $$;

create or replace function public.cm_compte_supprimer(p_uid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.cm_admin() then raise exception 'Non autorisé'; end if;
  if p_uid = auth.uid() then raise exception 'Vous ne pouvez pas supprimer votre propre compte'; end if;
  delete from auth.users where id = p_uid;
end $$;

revoke all on function public.cm_creer_compte, public.cm_mot_de_passe, public.cm_compte_maj, public.cm_compte_supprimer from public, anon;
grant execute on function public.cm_creer_compte, public.cm_mot_de_passe, public.cm_compte_maj, public.cm_compte_supprimer, public.cm_fusion to authenticated;
grant select, insert, update, delete on public.docs to authenticated;
grant select on public.comptes to authenticated;
revoke all on public.docs, public.comptes from anon;

-- 5. Mises à jour en direct ---------------------------------------------
do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; end $$;

-- 6. Fichiers (scans, PDF, photos) : espace privé ------------------------
insert into storage.buckets (id, name, public, file_size_limit)
values ('fichiers', 'fichiers', false, 20971520)
on conflict (id) do nothing;

drop policy if exists cm_fichiers_lire on storage.objects;
create policy cm_fichiers_lire on storage.objects for select to authenticated
  using (bucket_id = 'fichiers' and public.cm_compte() is not null);
drop policy if exists cm_fichiers_envoyer on storage.objects;
create policy cm_fichiers_envoyer on storage.objects for insert to authenticated
  with check (bucket_id = 'fichiers' and public.cm_compte() is not null);
drop policy if exists cm_fichiers_supprimer on storage.objects;
create policy cm_fichiers_supprimer on storage.objects for delete to authenticated
  using (bucket_id = 'fichiers' and public.cm_admin());

-- 7. Votre compte de Secrétaire permanent (administrateur) ----------------
-- Remplacez les deux valeurs ci-dessous avant de cliquer sur « Run ».
-- Ce compte n'est créé que s'il n'existe encore aucun compte.
do $$ begin
  if not exists (select 1 from public.comptes) then
    perform public.cm_creer_compte('VOTRE_IDENTIFIANT', 'VOTRE_MOT_DE_PASSE', null, true);
  end if;
end $$;

select login, admin, actif, cree_le from public.comptes;
