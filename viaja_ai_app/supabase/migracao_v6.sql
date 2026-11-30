-- =====================================================================
-- ViajAí Bolso — Migração v6: corrige duplicidade e ícones divergentes
-- na tabela categorias (DEF-01: "ícones genéricos em 4 das 7 categorias
-- no formulário de cadastro").
--
-- Causa raiz: o insert de categorias em schema.sql usava
-- "on conflict do nothing" sem nenhuma restrição unique na coluna
-- "nome" — ou seja, "on conflict" não tinha contra o que comparar, e
-- reexecutar o script (ex.: ao reaplicar o schema em outro ambiente, ou
-- colar o bloco de novo por engano) podia inserir linhas repetidas para
-- a mesma categoria, cada uma com seu próprio id. Se o valor de "icone"
-- usado em alguma dessas execuções não bater com os nomes de ícone que
-- o app espera hoje (lib/screens/despesas_screen.dart e
-- dashboard_screen.dart), a linha "errada" cai no ícone genérico
-- (Icons.more_horiz) sempre que for ela a aparecer para o usuário.
--
-- Esta migração: (1) reaponta qualquer despesa que esteja referenciando
-- uma linha duplicada para uma única linha "canônica" por nome de
-- categoria; (2) remove as duplicatas, agora que nenhuma despesa mais
-- depende delas; (3) adiciona a restrição unique que faltava, para que
-- isso não aconteça de novo; e (4) corrige o ícone de cada categoria
-- para o valor atual esperado pelo app.
--
-- Rodar UMA VEZ no SQL Editor do Supabase (Project > SQL Editor > New
-- query > colar tudo abaixo > Run). Todos os comandos são seguros de
-- rodar mais de uma vez.
-- =====================================================================

-- 1. Repassa despesas de linhas duplicadas para a linha canônica (a de
--    menor id) de cada nome de categoria.
with canonicas as (
  select nome, min(id::text)::uuid as id_canonico
  from public.categorias
  group by nome
),
mapa_duplicadas as (
  select c.id as id_duplicado, k.id_canonico
  from public.categorias c
  join canonicas k on k.nome = c.nome
  where c.id <> k.id_canonico
)
update public.despesas d
set categoria_id = m.id_canonico
from mapa_duplicadas m
where d.categoria_id = m.id_duplicado;

-- 2. Remove as duplicatas (agora sem nenhuma despesa apontando para
--    elas).
with canonicas as (
  select nome, min(id::text)::uuid as id_canonico
  from public.categorias
  group by nome
)
delete from public.categorias c
using canonicas k
where k.nome = c.nome and c.id <> k.id_canonico;

-- 3. Garante que "nome" não pode duplicar de novo.
alter table public.categorias
  drop constraint if exists categorias_nome_key;
alter table public.categorias
  add constraint categorias_nome_key unique (nome);

-- 4. Corrige o ícone de cada categoria para o valor atual esperado pelo
--    app. Com "nome" agora unique, isto é um upsert de verdade.
insert into public.categorias (nome, icone) values
  ('Alimentação', 'restaurant'),
  ('Transporte', 'directions_car'),
  ('Hospedagem', 'hotel'),
  ('Lazer', 'attractions'),
  ('Compras', 'shopping_bag'),
  ('Saúde', 'medical_services'),
  ('Outros', 'category')
on conflict (nome) do update set icone = excluded.icone;
