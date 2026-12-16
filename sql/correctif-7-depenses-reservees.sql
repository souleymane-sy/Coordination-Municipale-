-- COORDINATION & GESTION MUNICIPALE · Commune de Thiaroye sur Mer
-- Correctif 7 : la chaîne des dépenses est réservée.
-- Un registre marqué « restreint = finances » (la chaîne de la dépense) n'est lisible que par le Maire, le SM, le SP,
-- la cheffe de la Division DAGF, et les agents ou bureaux nommés dans « Peuvent aussi saisir » du registre.
-- Le chef du Bureau des recettes et les agents de recouvrement ne le voient plus (recettes, recouvrements et contribuables inchangés).
-- À lancer une fois dans Supabase > SQL Editor. Conçue et créée par Souleymane SY · © 2026 Tous droits réservés.

create or replace function public.cm_entree_visible(e jsonb, auteur uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.cm_moi(); n int := public.cm_niveau(); r jsonb; sp boolean;
begin
  if n <= 2 then return true; end if;
  if m is null then return false; end if;
  select data into r from public.docs where col = 'registres' and id = e->>'registreId';
  sp := r is not null and coalesce(r->'saisiePar','[]'::jsonb) ?| array[coalesce(m->>'id',''), coalesce(m->>'divisionId',''), coalesce(m->>'bureauId','')];
  if r is not null and coalesce(r->>'restreint','') = 'finances' and not public.cm_finances() and not sp then return false; end if;
  if auteur = auth.uid() then return true; end if;
  if exists (select 1 from jsonb_each_text(coalesce(e->'v','{}'::jsonb)) x where x.value = m->>'id') then return true; end if;
  if n = 3 and m->>'divisionId' is not null and (e->>'serviceId' = m->>'divisionId'
     or exists (select 1 from jsonb_each_text(coalesce(e->'v','{}'::jsonb)) x where x.value = m->>'divisionId')) then return true; end if;
  if n = 4 and m->>'bureauId' is not null and e->>'bureauId' = m->>'bureauId' then return true; end if;
  if r is not null then
    if sp then return true; end if;
    if coalesce((r->>'partage')::boolean,false) and coalesce(r->'services','[]'::jsonb) ? coalesce(m->>'divisionId','') then return true; end if;
    if n >= 4 and coalesce((r->>'ouvert')::boolean,false) and e->>'serviceId' = m->>'divisionId' and auteur = auth.uid() then return true; end if;
  end if;
  return false;
end $$;

-- marque la chaîne de la dépense comme réservée (l'application le fait aussi à la première connexion du SP)
update public.docs set data = data || '{"restreint":"finances"}'::jsonb where col = 'registres' and id = 'depenses';

select 'Correctif 7 installé : chaîne des dépenses réservée' as etat;
