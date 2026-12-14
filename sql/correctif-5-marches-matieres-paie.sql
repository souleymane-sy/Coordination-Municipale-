-- COORDINATION & GESTION MUNICIPALE : correctif n° 5 (15 décembre 2026)
-- Droits d'accès des nouvelles rubriques « Marchés publics », « Comptabilité des matières » et « Paie ».
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». Sans risque pour les données.
--
-- Marchés publics (collection marches) :
--   lecture : Maire, SM, SP, chef de la DAGF, agents de la Cellule de passation des marchés,
--             agents du Bureau des finances (DAGF), agents habilités par le SP ;
--   saisie : les mêmes, sauf le Maire et le SM (consultation seulement).
-- Comptabilité des matières (collection matieres) :
--   lecture : Maire, SM, SP, chef de la DAGF, Bureau des finances et comptable des matières, agents habilités ;
--   saisie : les mêmes, sauf le Maire et le SM.
-- Paie (collection paie) : Maire, SM, SP (lecture), chef de la DAGF et Bureau du personnel (lecture et saisie).

create or replace function public.cm_module(p_col text, p_ecrire boolean) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  m jsonb := public.cm_moi();
  n int := public.cm_niveau();
  b text; d text; prm jsonb;
  chef_dagf boolean;
begin
  if (public.cm_compte()).uid is null or m is null then return false; end if;
  if public.cm_admin() then return true; end if;
  if n <= 2 and not p_ecrire then return true; end if;
  chef_dagf := coalesce(m->>'roleCode','') = 'CHEF_DIV' and coalesce(m->>'divisionId','') = 'dagf';
  select data->>'nom' into b from public.docs where col = 'bureaux' and id = m->>'bureauId';
  select data->>'nom' into d from public.docs where col = 'divisions' and id = m->>'divisionId';
  select data into prm from public.docs where col = 'parametres' and id = 'commune';
  b := coalesce(b, ''); d := coalesce(d, '');
  if p_col = 'marches' then
    return chef_dagf
      or (b || ' ' || d) ~* '(passation|march[ée]s publics)'
      or (coalesce(m->>'divisionId','') = 'dagf' and b ~* 'financ')
      or coalesce(prm->'mpAgents', '[]'::jsonb) ? coalesce(m->>'id','');
  elsif p_col = 'matieres' then
    return chef_dagf
      or b ~* '(mati[eè]re|financ)'
      or coalesce(prm->'cmAgents', '[]'::jsonb) ? coalesce(m->>'id','');
  elsif p_col = 'paie' then
    return chef_dagf or b ~* 'personnel';
  end if;
  return false;
end $$;

-- Lecture : ajout des trois rubriques (le reste est inchangé).
create or replace function public.cm_peut_lire(c text, d jsonb, auteur uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare n int := public.cm_niveau(); m jsonb;
begin
  if (public.cm_compte()).uid is null then return false; end if;
  if n <= 2 then return true; end if;
  if c in ('finances','execution') then return public.cm_finances(); end if;
  if c in ('marches','matieres','paie') then return public.cm_module(c, false); end if;
  if c in ('journal','modeles') then return false; end if;
  if c = 'entrees' then return public.cm_entree_visible(d, auteur); end if;
  if c = 'rh' then
    m := public.cm_moi();
    return public.cm_finances() or coalesce(m->>'bureauId','') like '%personnel%';
  end if;
  return true;
end $$;

-- Écriture : ajout des trois rubriques (le reste est inchangé).
create or replace function public.cm_peut_ecrire(c text, d jsonb, auteur uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.cm_moi(); n int := public.cm_niveau(); r jsonb;
begin
  if (public.cm_compte()).uid is null then return false; end if;
  if public.cm_admin() then return true; end if;
  if c = 'journal' then return true; end if;
  if c = 'execution' then return public.cm_finances(); end if;
  if c in ('marches','matieres','paie') then return public.cm_module(c, true); end if;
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

-- Suppression : les agents qui saisissent une rubrique peuvent aussi y supprimer.
drop policy if exists supprimer on public.docs;
create policy supprimer on public.docs for delete to authenticated
  using (public.cm_admin() or public.cm_niveau() <= 2 or (col = 'entrees' and maj_par = auth.uid())
         or (col in ('marches','matieres','paie') and public.cm_module(col, true)));

-- Vérification : doit afficher les trois rubriques.
select 'cm_module installé' as etat, count(*) as fonctions from pg_proc where proname in ('cm_module','cm_peut_lire','cm_peut_ecrire');
