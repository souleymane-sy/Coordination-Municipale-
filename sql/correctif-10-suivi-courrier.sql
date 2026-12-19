-- COORDINATION & GESTION MUNICIPALE · Commune de Thiaroye sur Mer
-- Correctif 10 : la fiche du courrier montre le traitement des services associés (co-imputation).
-- Qui peut lire un courrier (Bureau du courrier, Cabinet…) peut aussi LIRE les tâches créées
-- à partir de ce courrier (lien.courrier). Lecture seulement : l'écriture ne change pas.
-- À lancer une fois dans Supabase > SQL Editor (après les correctifs 7, 8 et 9).

create or replace function public.cm_tache_courrier_lisible(d jsonb) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c record;
begin
  if coalesce(d->'lien'->>'courrier','') = '' then return false; end if;
  select data, maj_par into c from public.docs where col = 'entrees' and id = d->'lien'->>'courrier';
  if c.data is null or c.data->>'registreId' <> 'courrier' then return false; end if;
  return public.cm_entree_visible(c.data, c.maj_par);
end $$;
revoke all on function public.cm_tache_courrier_lisible from public, anon;
grant execute on function public.cm_tache_courrier_lisible to authenticated;

drop policy if exists lire on public.docs;
create policy lire on public.docs for select to authenticated
  using (case when col = 'rh' then public.cm_rh_lisible(id)
              when col = 'sal' then public.cm_salaire_lisible()
              else public.cm_peut_lire(col, data, maj_par)
                   or (col = 'entrees' and public.cm_tache_courrier_lisible(data)) end);

select 'correctif 10 installé' as etat;
