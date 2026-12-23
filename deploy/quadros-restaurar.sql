-- Com o servidor antigo parado e antes do deploy da versão nova: devolve as
-- marcas que quadros-voltar.sql guardou. Sem elas o servidor não sabe mais que
-- o id antigo de um quadro foi aposentado, e um arquivo antigo importado
-- criaria uma nota com ele.
--
-- Só muda uma marca que ainda está como quadros-voltar.sql a deixou. O que a
-- versão antiga escreveu depois tem outro seq e fica como está. Uma marca que
-- a versão antiga podou por idade (seq até o tombstone_floor do livro) não
-- volta: a versão nova também a teria podado.
--
-- Se a conta não fechar, nada muda e a tabela volta_quadros fica. Só
-- contagens saem no log.
BEGIN;
SET LOCAL lock_timeout = '30s';
LOCK TABLE note_tombstones IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE conta ON COMMIT DROP AS
SELECT (SELECT count(*) FROM volta_quadros) AS guardadas,
       (SELECT count(*) FROM volta_quadros g JOIN vault_heads h USING (vault_id)
         WHERE g.seq <= h.tombstone_floor
           AND NOT EXISTS (SELECT 1 FROM note_tombstones t
                            WHERE (t.vault_id, t.note_id, t.seq) = (g.vault_id, g.note_id, g.seq))) AS podadas,
       0::bigint AS restauradas;
WITH volta AS (
  UPDATE note_tombstones t SET reason = g.reason, new_id = g.new_id
    FROM volta_quadros g
   WHERE (t.vault_id, t.note_id, t.seq) = (g.vault_id, g.note_id, g.seq)
     AND t.reason = 'deleted' AND t.new_id IS NULL
     AND (t.deleted_at, t.crdt_epoch, t.old_path) IS NOT DISTINCT FROM (g.deleted_at, g.crdt_epoch, g.old_path)
  RETURNING 1)
UPDATE conta SET restauradas = (SELECT count(*) FROM volta);
DO $$
DECLARE c conta;
BEGIN
  SELECT * INTO c FROM conta;
  IF c.restauradas + c.podadas <> c.guardadas THEN
    RAISE EXCEPTION 'a conta não fecha: % guardadas, % restauradas, % podadas. Nada foi alterado',
      c.guardadas, c.restauradas, c.podadas;
  END IF;
END $$;
SELECT * FROM conta;
-- Se não for 0, alguém importou um arquivo antigo enquanto a versão antiga estava no ar:
-- veja essas notas, que podem ter texto restrito em pasta aberta.
SELECT count(*) AS ids_antigos_em_uso FROM notes n
 WHERE EXISTS (SELECT 1 FROM volta_quadros g WHERE g.vault_id = n.vault_id AND g.note_id = n.id);
DROP TABLE volta_quadros;
COMMIT;
