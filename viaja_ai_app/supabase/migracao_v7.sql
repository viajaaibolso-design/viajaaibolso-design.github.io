-- ---------------------------------------------------------------------
-- MIGRAÇÃO v7 — funções RPC que consolidam o carregamento do Dashboard
-- em 2 idas ao banco (antes eram até 5 consultas separadas: perfil,
-- viagens, gasto de hoje, maior gasto e últimas despesas). Cada ida ao
-- banco paga o custo de rede "de ida e volta" até o servidor do
-- Supabase, então menos idas = Dashboard aparece bem mais rápido,
-- principalmente logo depois de cadastrar uma viagem ou despesa nova.
--
-- Rode este bloco inteiro no SQL Editor do Supabase (Database > SQL
-- Editor). É seguro rodar mais de uma vez (create or replace).
-- ---------------------------------------------------------------------

-- Fase 1: substitui as 2 consultas de "perfil (viagem ativa manual)" e
-- "lista de viagens do usuário" por uma única chamada.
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
    ), '[]'::json)
  );
$$;

-- Fase 2: substitui as 3 consultas de "gasto de hoje", "maior gasto" e
-- "últimas despesas" (todas filtradas pela viagem ativa) por uma única
-- chamada.
create or replace function public.dashboard_fase2(p_viagem_id uuid, p_hoje date)
returns json
language sql
stable
security invoker
set search_path = public
as $$
  select json_build_object(
    'despesas_hoje', coalesce((
      select json_agg(json_build_object('valor', d.valor))
      from public.despesas d
      where d.viagem_id = p_viagem_id and d.data = p_hoje
    ), '[]'::json),
    'maior_gasto', (
      select json_build_object('valor', d.valor, 'categoria', c.nome)
      from public.despesas d
      left join public.categorias c on c.id = d.categoria_id
      where d.viagem_id = p_viagem_id
      order by d.valor desc nulls last
      limit 1
    ),
    'ultimas_despesas', coalesce((
      select json_agg(json_build_object(
        'descricao', u.descricao,
        'valor', u.valor,
        'data', u.data,
        'hora', u.hora,
        'categoria', u.cat_nome,
        'icone', u.cat_icone
      ) order by u.created_at desc)
      from (
        select d.descricao, d.valor, d.data, d.hora, d.created_at,
               c.nome as cat_nome, c.icone as cat_icone
        from public.despesas d
        left join public.categorias c on c.id = d.categoria_id
        where d.viagem_id = p_viagem_id
        order by d.created_at desc
        limit 5
      ) u
    ), '[]'::json)
  );
$$;

-- "security invoker" (padrão) faz as duas funções rodarem com os
-- privilégios/RLS de quem chama, então cada usuário continua só
-- enxergando os próprios dados, exatamente como antes com as consultas
-- separadas via PostgREST.
grant execute on function public.dashboard_fase1(uuid) to authenticated;
grant execute on function public.dashboard_fase2(uuid, date) to authenticated;
