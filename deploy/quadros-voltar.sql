-- Antes de voltar para a versão que não conhece o reparo dos ids de quadros:
-- com o servidor novo parado e antes de iniciar o antigo.
--
-- O reparo troca o id de um quadro que era o caminho dele e deixa no feed do
-- livro a marca "rekeyed" do id antigo. A versão antiga mostra essa marca a
-- quem não vê a pasta, e o id antigo contém o título. Aqui cada marca é
-- guardada inteira, com o seq, e passa a "deleted", que a versão antiga
-- esconde de quem não vê a pasta.
--
-- A tabela volta_quadros contém títulos de notas de pastas restritas. Quem a
-- apaga é quadros-restaurar.sql, antes de ir de novo para a versão nova. Se
-- não for mais para a nova: DROP TABLE volta_quadros;
--
-- Pode rodar mais de uma vez. Só contagens saem no log.
BEGIN;
SET LOCAL lock_timeout = '30s';
CREATE TABLE IF NOT EXISTS volta_quadros (
  LIKE note_tombstones,
  PRIMARY KEY (vault_id, note_id, seq),
  -- Um livro apagado leva junto o que foi guardado dele.
  FOREIGN KEY (vault_id) REFERENCES vaults(id) ON DELETE CASCADE
);
REVOKE ALL ON volta_quadros FROM PUBLIC;
LOCK TABLE note_tombstones IN SHARE ROW EXCLUSIVE MODE;
INSERT INTO volta_quadros
SELECT * FROM note_tombstones WHERE reason = 'rekeyed' AND note_id LIKE '%.canvas'
ON CONFLICT DO NOTHING;
UPDATE note_tombstones t SET reason = 'deleted', new_id = NULL
  FROM volta_quadros g
 WHERE (t.vault_id, t.note_id, t.seq) = (g.vault_id, g.note_id, g.seq) AND t.reason = 'rekeyed';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM note_tombstones WHERE reason = 'rekeyed' AND note_id LIKE '%.canvas') THEN
    RAISE EXCEPTION 'sobrou marca de quadro com o id trocado: nada foi alterado';
  END IF;
END $$;
SELECT count(*) AS marcas_guardadas FROM volta_quadros;
COMMIT;
