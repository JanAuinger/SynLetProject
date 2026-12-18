-- =====================================================================
-- Abfrage 1
-- Voraussetzung: 01_create_tables.sql, CSV-Import, 04_views.sql
--
-- :gen ist ein Parameter, DataGrip fragt beim Ausführen danach.
-- Erlaubt sind das Gensymbol (z. B. BRCA1) oder die Entrez-ID (z. B. 672).
-- =====================================================================


-- ---------------------------------------------------------------------
-- Nur Gen X, Partner Y und Rang. Essentielle Partner fallen weg,
-- es werden nur die 10 besten Partner angezeigt
-- ---------------------------------------------------------------------
WITH x AS (
    SELECT g.gene_id
    FROM gene g
    WHERE g.taxid = 9606
      AND (UPPER(g.symbol) = UPPER(:gen)
           OR g.gene_id IN (SELECT gi.gene_id
                            FROM gene_identifier gi
                            WHERE gi.id_type = 'ENTREZ'
                              AND gi.id_value = :gen))
),
kandidat AS (
    SELECT p.gene_id,
           p.partner_id,
           p.max_severity,
           p.throughput,
           CASE WHEN eco.anzahl_sl_evidenz > 0 THEN 1 ELSE 0 END
         + CASE WHEN rat.anzahl_interaktionen > 0 THEN 1 ELSE 0 END  AS anzahl_arten_erhalten
    FROM x
    JOIN v_sl_partner p                  ON p.gene_id = x.gene_id
    LEFT JOIN essentiality ess           ON ess.gene_id = p.partner_id
    LEFT JOIN v_ortholog_interaction rat ON rat.human_gene_id = p.gene_id
                                        AND rat.human_partner_id = p.partner_id
                                        AND rat.taxid = 10116
    LEFT JOIN v_ortholog_interaction eco ON eco.human_gene_id = p.gene_id
                                        AND eco.human_partner_id = p.partner_id
                                        AND eco.taxid = 316407
    WHERE NVL(ess.is_essential, 0) = 0
)
SELECT DENSE_RANK() OVER (ORDER BY k.max_severity DESC,
                                   k.anzahl_arten_erhalten DESC,
                                   CASE WHEN k.throughput IN ('Low', 'Both') THEN 0 ELSE 1 END)
                                        AS rang,
       gx.symbol                        AS gen_x,
       gy.symbol                        AS partner_y
FROM kandidat k
JOIN gene gx ON gx.gene_id = k.gene_id
JOIN gene gy ON gy.gene_id = k.partner_id
ORDER BY rang, gy.symbol
FETCH FIRST 10 ROWS ONLY;

