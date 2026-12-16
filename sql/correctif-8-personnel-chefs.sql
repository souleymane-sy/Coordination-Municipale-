-- COORDINATION & GESTION MUNICIPALE · Commune de Thiaroye sur Mer
-- Correctif 8 : Personnel.
-- 1. Le salaire est rangé à part (rubrique « sal ») : seuls le Maire, le SM, le SP, la cheffe de la Division DAGF et le Bureau du personnel le lisent.
-- 2. Le dossier administratif (rubrique « rh », sans le salaire) devient lisible :
--    par le chef de division pour les agents de sa division, par le chef de bureau pour les agents de son bureau, et par chaque agent pour sa propre fiche.
-- À lancer une fois dans Supabase > SQL Editor. Conçue et créée par Souleymane SY · © 2026 Tous droits réservés.

create or replace function public.cm_salaire_lisible() returns boolean
language sql stable security definer set search_path = public as $$
  select (public.cm_compte()).uid is not null and (public.cm_finances() or coalesce(public.cm_moi()->>'bureauId','') like '%personnel%')
$$;

create or replace function public.cm_rh_lisible(agent text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.cm_moi(); n int := public.cm_niveau(); a jsonb;
begin
  if (public.cm_compte()).uid is null then return false; end if;
  if n <= 2 or public.cm_salaire_lisible() then return true; end if;
  if m is null then return false; end if;
  if m->>'id' = agent then return true; end if;
  select data into a from public.docs where col = 'utilisateurs' and id = agent;
  if a is null then return false; end if;
  if n = 3 and coalesce(m->>'divisionId','') <> '' and a->>'divisionId' = m->>'divisionId' then return true; end if;
  if n = 4 and coalesce(m->>'bureauId','') <> '' and a->>'bureauId' = m->>'bureauId' then return true; end if;
  return false;
end $$;

revoke all on function public.cm_salaire_lisible, public.cm_rh_lisible from public, anon;
grant execute on function public.cm_salaire_lisible, public.cm_rh_lisible to authenticated;

drop policy if exists lire on public.docs;
create policy lire on public.docs for select to authenticated
  using (case when col = 'rh' then public.cm_rh_lisible(id)
              when col = 'sal' then public.cm_salaire_lisible()
              else public.cm_peut_lire(col, data, maj_par) end);

-- la fiche du super administrateur reste protégée, salaire compris
create or replace function public.cm_protege_proprio() returns trigger
language plpgsql security definer set search_path = public as $$
declare a text := public.cm_agent_proprio();
begin
  if a is not null and old.col in ('utilisateurs', 'rh', 'sal') and old.id = a and not public.cm_proprio() then
    raise exception 'La fiche du super administrateur ne peut être modifiée que par lui';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;

-- déplacement des salaires déjà saisis vers la rubrique « sal » (la fiche du super administrateur comprise)
alter table public.docs disable trigger cm_protege_proprio;
insert into public.docs (col, id, data, maj_par)
  select 'sal', id, jsonb_build_object('salaire', data->'salaire'), maj_par from public.docs where col = 'rh' and data ? 'salaire'
  on conflict (col, id) do update set data = excluded.data;
update public.docs set data = data - 'salaire' where col = 'rh' and data ? 'salaire';
alter table public.docs enable trigger cm_protege_proprio;

select 'Correctif 8 installé' as etat, (select count(*) from public.docs where col = 'sal') as salaires_deplaces;
