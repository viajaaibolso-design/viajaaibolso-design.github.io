-- ---------------------------------------------------------------------
-- MIGRAÇÃO v9 — corrige recursão infinita nas políticas de RLS criadas
-- na v8 (viagens compartilhadas)
--
-- O QUE ESTAVA ACONTECENDO:
-- a política "membro vê viagens em que foi convidado" (em
-- public.viagens) consulta public.viagem_membros para decidir se a
-- linha pode ser vista; e as políticas de public.viagem_membros ("dono
-- e membros veem os membros da viagem" e "dono gerencia os membros da
-- viagem") consultam de volta public.viagens pelo mesmo motivo. Como as
-- duas tabelas têm RLS habilitado, qualquer consulta a uma delas força
-- o Postgres a reavaliar a política da outra, que por sua vez reavalia
-- a primeira de novo -- um ciclo que nunca termina e estoura com o erro
-- "infinite recursion detected in policy for relation ...".
--
-- Isso quebrou TODA consulta a viagens (não só de quem usa viagens
-- compartilhadas): a view viagens_resumo e a função dashboard_fase1
-- (usadas por ViagemService().listar() e pelo Dashboard) sempre
-- devolviam erro 500 depois que a v8 foi aplicada. O INSERT de uma
-- viagem nova continuava funcionando normalmente (a política de INSERT
-- não entra nesse ciclo), mas a lista de viagens nunca mais recarregava
-- depois -- dando a impressão de que a viagem "não tinha sido salva",
-- quando na verdade ela estava no banco, só não conseguia ser lida de
-- volta.
--
-- A SOLUÇÃO: mover as duas consultas cruzadas para dentro de funções
-- SECURITY DEFINER (eh_dono_da_viagem / eh_membro_da_viagem), que rodam
-- com os privilégios de quem criou a função (aqui, quem rodar esta
-- migração no SQL Editor) e por isso NÃO reaplicam as políticas de RLS
-- de quem as chamou -- isso quebra o ciclo. É a solução recomendada
-- pela própria documentação do Supabase para esse tipo de recursão.
--
-- Rode este bloco inteiro no SQL Editor do Supabase. É seguro rodar
-- mais de uma vez (idempotente).
-- ---------------------------------------------------------------------

-- ---------------------------------------------------------------------
-- 1. Funções auxiliares (SECURITY DEFINER -- não reaplicam RLS)
-- ---------------------------------------------------------------------
create or replace function public.eh_dono_da_viagem(p_viagem_id uuid, p_user_id uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1 from public.viagens v
    where v.id = p_viagem_id and v.user_id = p_user_id
  );
$$;

create or replace function public.eh_membro_da_viagem(p_viagem_id uuid, p_user_id uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1 from public.viagem_membros vm
    where vm.id_viagem = p_viagem_id and vm.id_usuario = p_user_id
  );
$$;

grant execute on function public.eh_dono_da_viagem(uuid, uuid) to authenticated;
grant execute on function public.eh_membro_da_viagem(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 2. Recria as políticas afetadas usando as funções acima em vez de
--    subconsultas diretas na tabela "do outro lado" do ciclo
-- ---------------------------------------------------------------------

drop policy if exists "dono e membros veem os membros da viagem" on public.viagem_membros;
create policy "dono e membros veem os membros da viagem"
  on public.viagem_membros for select
  using (
    auth.uid() = id_usuario
    or public.eh_dono_da_viagem(id_viagem, auth.uid())
  );

drop policy if exists "dono gerencia os membros da viagem" on public.viagem_membros;
create policy "dono gerencia os membros da viagem"
  on public.viagem_membros for all
  using (public.eh_dono_da_viagem(id_viagem, auth.uid()))
  with check (public.eh_dono_da_viagem(id_viagem, auth.uid()));

drop policy if exists "membro vê viagens em que foi convidado" on public.viagens;
create policy "membro vê viagens em que foi convidado"
  on public.viagens for select
  using (public.eh_membro_da_viagem(id, auth.uid()));

drop policy if exists "dono e membros gerenciam despesas da viagem" on public.despesas;
create policy "dono e membros gerenciam despesas da viagem"
  on public.despesas for all
  using (
    public.eh_dono_da_viagem(despesas.viagem_id, auth.uid())
    or public.eh_membro_da_viagem(despesas.viagem_id, auth.uid())
  )
  with check (
    public.eh_dono_da_viagem(despesas.viagem_id, auth.uid())
    or public.eh_membro_da_viagem(despesas.viagem_id, auth.uid())
  );
