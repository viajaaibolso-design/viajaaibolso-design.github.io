-- ---------------------------------------------------------------------
-- MIGRAÇÃO v8 — Conta Premium (simulada, sem gateway de pagamento real)
--
-- Três peças:
--   1. profiles.premium — campo booleano simples, ativado/desativado
--      manualmente pelo próprio usuário na tela de Perfil (não há
--      cobrança real nesta versão: o objetivo, neste momento do TCC, é
--      demonstrar a diferenciação de plano gratuito/premium no produto).
--   2. sessoes_ativas — controla quantos aparelhos podem estar logados
--      ao mesmo tempo na mesma conta: 1 no plano gratuito, 2 no premium.
--      Ao atingir o limite, a sessão mais antiga é derrubada
--      automaticamente (ver função registrar_sessao abaixo).
--   3. viagem_membros — viagens compartilhadas/colaborativas (premium):
--      o dono de uma viagem pode convidar outro usuário (pelo e-mail),
--      que passa a ver e registrar despesas naquela viagem também.
--
-- Rode este bloco inteiro no SQL Editor do Supabase. É seguro rodar mais
-- de uma vez (idempotente).
-- ---------------------------------------------------------------------

-- ---------------------------------------------------------------------
-- 1. CONTA PREMIUM (campo simulado)
-- ---------------------------------------------------------------------
alter table public.profiles
  add column if not exists premium boolean not null default false;

-- ---------------------------------------------------------------------
-- 2. SESSÕES ATIVAS (limite de aparelhos simultâneos)
-- ---------------------------------------------------------------------
create table if not exists public.sessoes_ativas (
  id_usuario uuid not null references auth.users (id) on delete cascade,
  device_id text not null,
  device_label text,
  criado_em timestamptz not null default now(),
  ultimo_acesso timestamptz not null default now(),
  primary key (id_usuario, device_id)
);

alter table public.sessoes_ativas enable row level security;

drop policy if exists "usuário gerencia as próprias sessões" on public.sessoes_ativas;
create policy "usuário gerencia as próprias sessões"
  on public.sessoes_ativas for all
  using (auth.uid() = id_usuario)
  with check (auth.uid() = id_usuario);

-- Registra/atualiza o aparelho atual e aplica o limite (1 gratuito / 2
-- premium), derrubando a sessão mais antiga quando o limite é excedido.
-- Usa auth.uid() internamente (não recebe o id do usuário por parâmetro)
-- para que um usuário nunca possa mexer nas sessões de outro.
create or replace function public.registrar_sessao(
  p_device_id text,
  p_device_label text default null
)
returns json
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_premium boolean;
  v_limite int;
begin
  if v_user_id is null then
    raise exception 'Não autenticado';
  end if;

  select coalesce(premium, false) into v_premium
  from public.profiles where id = v_user_id;

  v_limite := case when v_premium then 2 else 1 end;

  insert into public.sessoes_ativas (id_usuario, device_id, device_label, ultimo_acesso)
  values (v_user_id, p_device_id, p_device_label, now())
  on conflict (id_usuario, device_id)
  do update set ultimo_acesso = now(),
                device_label = coalesce(excluded.device_label, public.sessoes_ativas.device_label);

  -- Mantém só as N sessões mais recentemente ativas (N = v_limite); como
  -- a sessão deste aparelho acabou de ter ultimo_acesso atualizado para
  -- now(), ela nunca é removida por essa própria chamada.
  delete from public.sessoes_ativas
  where id_usuario = v_user_id
    and device_id not in (
      select device_id from public.sessoes_ativas
      where id_usuario = v_user_id
      order by ultimo_acesso desc
      limit v_limite
    );

  return json_build_object('premium', v_premium, 'limite', v_limite);
end;
$$;

grant execute on function public.registrar_sessao(text, text) to authenticated;

-- ---------------------------------------------------------------------
-- 3. USO MENSAL DO AGENTE DE VIAGENS (limite do plano gratuito)
-- ---------------------------------------------------------------------
create or replace function public.contar_mensagens_mes()
returns integer
language sql
stable
security invoker
set search_path = public
as $$
  select count(*)::int
  from public.mensagens m
  join public.conversas c on c.id = m.conversa_id
  where c.user_id = auth.uid()
    and m.papel = 'user'
    and m.created_at >= date_trunc('month', now());
$$;

grant execute on function public.contar_mensagens_mes() to authenticated;

-- ---------------------------------------------------------------------
-- 4. VIAGENS COMPARTILHADAS/COLABORATIVAS (premium)
-- ---------------------------------------------------------------------

-- O e-mail do convidado fica salvo aqui no momento do convite (e não só
-- resolvido via join com profiles), porque a política de RLS de
-- profiles só deixa cada usuário ver o PRÓPRIO perfil — sem isso, o
-- dono da viagem não conseguiria nem ver o e-mail de quem convidou.
create table if not exists public.viagem_membros (
  id_viagem uuid not null references public.viagens (id) on delete cascade,
  id_usuario uuid not null references auth.users (id) on delete cascade,
  email text not null,
  papel text not null default 'convidado',
  convidado_em timestamptz not null default now(),
  primary key (id_viagem, id_usuario)
);

alter table public.viagem_membros enable row level security;

-- Dono da viagem e os próprios membros enxergam a lista de membros de
-- uma viagem (o dono, pra saber com quem compartilhou; o membro, pra
-- saber que faz parte dela).
drop policy if exists "dono e membros veem os membros da viagem" on public.viagem_membros;
create policy "dono e membros veem os membros da viagem"
  on public.viagem_membros for select
  using (
    auth.uid() = id_usuario
    or exists (
      select 1 from public.viagens v
      where v.id = viagem_membros.id_viagem and v.user_id = auth.uid()
    )
  );

-- Só o dono da viagem adiciona ou remove membros (o convite em si passa
-- pela Edge Function "convidar-viagem", que usa a service role key para
-- localizar o usuário pelo e-mail; a política abaixo garante que,
-- mesmo chamando a tabela direto, só o dono consegue inserir/remover).
drop policy if exists "dono gerencia os membros da viagem" on public.viagem_membros;
create policy "dono gerencia os membros da viagem"
  on public.viagem_membros for all
  using (
    exists (
      select 1 from public.viagens v
      where v.id = viagem_membros.id_viagem and v.user_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.viagens v
      where v.id = viagem_membros.id_viagem and v.user_id = auth.uid()
    )
  );

-- Membros convidados passam a enxergar a viagem (só leitura — editar
-- nome/destino/datas/orçamento ou excluir a viagem continua exclusivo
-- do dono, coberto pela política "usuário gerencia as próprias viagens"
-- já existente em schema.sql).
drop policy if exists "membro vê viagens em que foi convidado" on public.viagens;
create policy "membro vê viagens em que foi convidado"
  on public.viagens for select
  using (
    exists (
      select 1 from public.viagem_membros vm
      where vm.id_viagem = viagens.id and vm.id_usuario = auth.uid()
    )
  );

-- Despesas: membros convidados passam a poder ver E registrar despesas
-- na viagem compartilhada, não só o dono — substitui a política única
-- de schema.sql por uma que aceita as duas situações.
drop policy if exists "usuário gerencia despesas das próprias viagens" on public.despesas;
create policy "dono e membros gerenciam despesas da viagem"
  on public.despesas for all
  using (
    exists (
      select 1 from public.viagens v
      where v.id = despesas.viagem_id
        and (
          v.user_id = auth.uid()
          or exists (
            select 1 from public.viagem_membros vm
            where vm.id_viagem = v.id and vm.id_usuario = auth.uid()
          )
        )
    )
  )
  with check (
    exists (
      select 1 from public.viagens v
      where v.id = despesas.viagem_id
        and (
          v.user_id = auth.uid()
          or exists (
            select 1 from public.viagem_membros vm
            where vm.id_viagem = v.id and vm.id_usuario = auth.uid()
          )
        )
    )
  );

-- dashboard_fase1 (migracao_v7.sql) listava só as viagens do próprio
-- dono (v.user_id = p_user_id) — agora também inclui as viagens
-- compartilhadas em que o usuário é membro, senão elas nunca apareceriam
-- no dashboard de quem foi convidado.
create or replace function public.dashboard_fase1(p_user_id uuid)
returns json
language sql
stable
security invoker
set search_path = public
as $$
  select json_build_object(
    'viagem_ativa_id', (
      select p.viagem_ativa_id from public.profiles p where p.id = p_user_id
    ),
    'viagens', coalesce((
      select json_agg(v order by v.data_inicio desc nulls last)
      from public.viagens_resumo v
      where v.user_id = p_user_id
         or exists (
           select 1 from public.viagem_membros vm
           where vm.id_viagem = v.id and vm.id_usuario = p_user_id
         )
    ), '[]'::json)
  );
$$;

grant execute on function public.dashboard_fase1(uuid) to authenticated;
