-- Só leitura, só contagens: roda em cada deploy, depois do backup e antes da
-- versão nova. Nenhum título, caminho ou nome sai no log.
BEGIN READ ONLY;
SET LOCAL statement_timeout = '30s';
-- Q1: quadros com id que contém pasta (o servidor novo repara ao iniciar).
SELECT count(*) AS q1_quadros_a_reparar FROM notes WHERE strpos(id, '/') > 0 AND path LIKE '%.canvas';
-- Q2: precisa ser 0; o reparo não cobre estes.
SELECT count(*) AS q2_notas_com_barra_no_id FROM notes WHERE strpos(id, '/') > 0 AND path NOT LIKE '%.canvas';
-- Q3: quadros em pasta restrita com id legível (aproximado).
SELECT count(*) AS q3_quadros_restritos_com_id_legivel FROM notes n
 WHERE n.path LIKE '%.canvas' AND n.id !~ '^n[0-9a-z]{26}\.canvas$'
   AND EXISTS (SELECT 1 FROM folder_rules r WHERE r.vault_id = n.vault_id
               AND starts_with(lower(n.path), r.prefix_fold));
-- Q4: quadros cujo id é um nome de arquivo, mas não o caminho deles.
SELECT count(*) AS q4_quadros_com_id_de_outro_caminho FROM notes
 WHERE path LIKE '%.canvas' AND id <> path AND strpos(id, '/') = 0 AND id !~ '^n[0-9a-z]{26}\.canvas$';
SELECT count(*) AS quadros FROM notes WHERE path LIKE '%.canvas';
-- Q5: livros recebidos de outro servidor, e quantos têm o registro de acesso com
-- formato errado (precisa ser 0; é um indício, não uma prova).
SELECT count(*) AS q5_livros_de_outro_servidor,
       count(*) FILTER (WHERE jsonb_typeof(state) IS DISTINCT FROM 'object'
         OR coalesce(jsonb_typeof(state->'folders'), 'null') NOT IN ('array', 'null')
         OR coalesce(jsonb_typeof(state->'members'), 'null') NOT IN ('array', 'null')
         OR coalesce(jsonb_typeof(state->'roles'), 'null') NOT IN ('array', 'null')
         OR jsonb_typeof(held_folders) NOT IN ('array', 'null')) AS q5_com_formato_errado
  FROM replicated_control_state;
-- Precisa ser 0: pastas danificadas dentro de uma lista que parece boa.
SELECT count(*) AS q5_pastas_danificadas
  FROM replicated_control_state,
       jsonb_array_elements(CASE jsonb_typeof(state->'folders') WHEN 'array' THEN state->'folders' ELSE '[]'::jsonb END) f
 WHERE jsonb_typeof(f->'prefix') IS DISTINCT FROM 'string' OR btrim(f->>'prefix', ' /') = '';
-- Q6: nomes de pasta que começam ou terminam com espaço (qualquer tipo). As seis
-- precisam ser 0: a regra dessas pastas pode não proteger nada.
\set borda '(^|/)[[:space:]\\u00a0\\u2000-\\u200a\\u202f\\u3000][^/]*/|[[:space:]\\u00a0\\u2000-\\u200a\\u202f\\u3000]/'
SELECT (SELECT count(*) FROM folder_rules WHERE prefix ~ :'borda') AS q6_regras,
       (SELECT count(*) FROM folder_rules WHERE octet_length(normalize(prefix, NFC)) > 1024) AS q6_regras_longas,
       (SELECT count(*) FROM notes WHERE path ~ :'borda') AS q6_notas,
       (SELECT count(*) FROM notes n WHERE path ~ :'borda'
          AND EXISTS (SELECT 1 FROM folder_rules r WHERE r.vault_id = n.vault_id)) AS q6_notas_em_livro_com_regras,
       (SELECT count(*) FROM vault_files WHERE path ~ :'borda') AS q6_anexos,
       (SELECT count(*) FROM replicated_control_state s,
          jsonb_array_elements(CASE jsonb_typeof(s.state->'folders') WHEN 'array' THEN s.state->'folders' ELSE '[]'::jsonb END) f
         WHERE f->>'prefix' ~ :'borda') AS q6_recebidos;
SELECT (SELECT count(*) FROM identity_providers) AS provedores_sso,
       (SELECT count(*) FROM external_identities) AS identidades_externas,
       (SELECT count(*) FROM sso_access_requests) AS pedidos_de_acesso;
-- Q7: ligações com outros servidores (só papel, modo e estado, sem nomes).
SELECT role AS q7_papel, mode AS modo, status AS estado, count(*) AS ligacoes FROM vault_federations GROUP BY 1, 2, 3 ORDER BY 1, 2, 3;
-- Q8: notas que só existem no arquivo, sem histórico de edição no banco.
SELECT count(*) AS q8_notas_so_no_arquivo FROM notes n
 WHERE NOT EXISTS (SELECT 1 FROM note_yjs_snapshots s WHERE s.vault_id = n.vault_id AND s.note_id = n.id)
   AND NOT EXISTS (SELECT 1 FROM note_yjs_updates u WHERE u.vault_id = n.vault_id AND u.note_id = n.id);
-- Precisa ser 0: grupos do GitHub ligados a um provedor sem organização definida.
SELECT count(*) AS github_grupos_sem_organizacao FROM identity_providers p
 WHERE p.kind = 'github' AND EXISTS (SELECT 1 FROM group_mappings m WHERE m.provider_id = p.id)
   AND coalesce(jsonb_array_length(p.config->'allowed_orgs'), 0) = 0;
-- Q9: livros feitos por cópia, e comentários de nomes já apagados. Só importam para
-- o reparo das cópias, numa versão futura do servidor.
SELECT count(*) AS q9_livros_copiados FROM vaults WHERE copied_from IS NOT NULL;
SELECT count(*) AS q9_comentarios_sem_conta FROM note_comments WHERE user_id IS NULL;
-- Q10: notas novas com o mesmo identificador de uma nota que foi para uma pasta restrita.
SELECT count(DISTINCT (t.vault_id, t.note_id)) AS q10_ids_reusados FROM note_tombstones t
  JOIN notes n ON n.vault_id = t.vault_id AND n.id = t.note_id
 WHERE t.reason = 'hidden';
ROLLBACK;
