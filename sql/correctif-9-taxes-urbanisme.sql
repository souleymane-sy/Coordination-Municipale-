-- COORDINATION & GESTION MUNICIPALE · Commune de Thiaroye sur Mer
-- Correctif 9 : taxes d'urbanisme.
-- Les contribuables et encaissements des taxes d'urbanisme (autorisation de construire, mise en valeur, abattage d'arbres)
-- sont réservés à la DST ; les autres taxes au Bureau des recettes. Le Maire, le SM, le SP et la cheffe DAGF voient tout.
-- Reprend aussi la règle du correctif 7 (chaîne des dépenses réservée). À lancer une fois dans Supabase > SQL Editor.
-- Conçue et créée par Souleymane SY · © 2026 Tous droits réservés.

create or replace function public.cm_est_dst(div text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(div,'') <> '' and exists (select 1 from public.docs where col = 'divisions' and id = div
    and (id ~* '^dst$' or coalesce(data->>'sigle','') ~* '\mDST\M' or coalesce(data->>'nom','') ~* 'services techniques'))
$$;

create or replace function public.cm_entree_visible(e jsonb, auteur uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.cm_moi(); n int := public.cm_niveau(); r jsonb; sp boolean; urb boolean;
begin
  if n <= 2 then return true; end if;
  if m is null then return false; end if;
  -- taxes : urbanisme pour la DST, autres taxes pour les autres (sauf cheffe DAGF)
  if e->>'registreId' in ('contribuables','recouvrements') and not public.cm_finances() then
    urb := coalesce(case when e->>'registreId' = 'contribuables' then e->'v'->>'taxe' else e->'v'->>'ligne' end,'') ~* 'urbanis|construire|mise en valeur|abattage';
    if public.cm_est_dst(m->>'divisionId') then
      if not urb then return false; end if;
    elsif urb then return false; end if;
  end if;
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
    if n <= 4 and e->>'registreId' in ('contribuables','recouvrements') and public.cm_est_dst(m->>'divisionId') then return true; end if;
  end if;
  return false;
end $$;
revoke all on function public.cm_est_dst from public, anon;
grant execute on function public.cm_est_dst to authenticated;

select 'Correctif 9 installé : taxes d''urbanisme réservées à la DST' as etat;
