-- =====================================================================
-- Abfragen zum Projektziel (Oracle)
-- Voraussetzung: 01_create_tables.sql, CSV-Import, 04_views.sql
--
-- :gen ist ein Parameter, DataGrip fragt beim Ausführen danach.
-- Erlaubt sind das Gensymbol (z. B. BRCA1) oder die Entrez-ID (z. B. 672).
-- =====================================================================


-- ---------------------------------------------------------------------
-- Abfrage 1 (Kernabfrage): Welche SL-Partner hat das mutierte Gen X und
-- welche davon eignen sich als Target?
--
-- Pro Partner Y:
--   * stärkste Evidenz (SL > negative genetic > SGD)
--   * Anzahl Interaktionen / Publikationen, Throughput
--   * Essentialität von Y (essentiell = schlechtes Target, weil das
--     Ausschalten von Y auch gesunde Zellen tötet)
--   * Ist die Beziehung über Orthologe in Ratte bzw. E. coli erhalten?
--
-- Reihung nach Eignung als Target (Anzahl Interaktionen / Publikationen
-- zählen nicht):
--   1. nicht essentiell vor essentiell
--   2. Stärke: SL > negative genetic > SGD
--   3. in wie vielen anderen Arten erhalten (Ratte, E. coli)
--   4. gezielt bestätigt (Low Throughput) vor reinem Screen (High Throughput)
-- Gleich gute Partner bekommen denselben Rang.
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
           p.anzahl_interaktionen,
           p.anzahl_publikationen,
           p.throughput,
           ess.is_essential,
           rat.anzahl_interaktionen  AS ratte_interaktionen,
           eco.anzahl_interaktionen  AS ecoli_interaktionen,
           eco.anzahl_sl_evidenz     AS ecoli_sl_evidenz,
           CASE WHEN EXISTS (SELECT 1 FROM orthology o JOIN gene g ON g.gene_id = o.ortholog_gene_id
                             WHERE o.human_gene_id = p.gene_id AND g.taxid = 10116)
                 AND EXISTS (SELECT 1 FROM orthology o JOIN gene g ON g.gene_id = o.ortholog_gene_id
                             WHERE o.human_gene_id = p.partner_id AND g.taxid = 10116)
                THEN 1 ELSE 0 END    AS ratte_orthologe,
           CASE WHEN EXISTS (SELECT 1 FROM orthology o JOIN gene g ON g.gene_id = o.ortholog_gene_id
                             WHERE o.human_gene_id = p.gene_id AND g.taxid = 316407)
                 AND EXISTS (SELECT 1 FROM orthology o JOIN gene g ON g.gene_id = o.ortholog_gene_id
                             WHERE o.human_gene_id = p.partner_id AND g.taxid = 316407)
                THEN 1 ELSE 0 END    AS ecoli_orthologe
    FROM x
    JOIN v_sl_partner p                  ON p.gene_id = x.gene_id
    LEFT JOIN essentiality ess           ON ess.gene_id = p.partner_id
    LEFT JOIN v_ortholog_interaction rat ON rat.human_gene_id = p.gene_id
                                        AND rat.human_partner_id = p.partner_id
                                        AND rat.taxid = 10116
    LEFT JOIN v_ortholog_interaction eco ON eco.human_gene_id = p.gene_id
                                        AND eco.human_partner_id = p.partner_id
                                        AND eco.taxid = 316407
),
bewertet AS (
    SELECT k.*,
           CASE WHEN k.ecoli_sl_evidenz > 0 THEN 1 ELSE 0 END
         + CASE WHEN k.ratte_interaktionen > 0 THEN 1 ELSE 0 END  AS anzahl_arten_erhalten
    FROM kandidat k
)
SELECT DENSE_RANK() OVER (ORDER BY NVL(b.is_essential, 0),
                                   b.max_severity DESC,
                                   b.anzahl_arten_erhalten DESC,
                                   CASE WHEN b.throughput IN ('Low', 'Both') THEN 0 ELSE 1 END)
                                                                AS rang,
       gx.symbol                                                AS gen_x,
       gy.symbol                                                AS partner_y,
       t.name                                                   AS staerkste_evidenz,
       b.anzahl_interaktionen,
       b.anzahl_publikationen,
       b.throughput,
       CASE b.is_essential WHEN 1 THEN 'ja' WHEN 0 THEN 'nein' ELSE 'unbekannt' END
                                                                AS y_essentiell,
       CASE WHEN b.ratte_interaktionen > 0 THEN 'ja (' || b.ratte_interaktionen || ')'
            WHEN b.ratte_orthologe = 1     THEN 'nein'
            ELSE 'kein Ortholog' END                            AS erhalten_ratte,
       CASE WHEN b.ecoli_sl_evidenz > 0    THEN 'ja, negativ genetisch (' || b.ecoli_sl_evidenz || ')'
            WHEN b.ecoli_interaktionen > 0 THEN 'nur andere Interaktion (' || b.ecoli_interaktionen || ')'
            WHEN b.ecoli_orthologe = 1     THEN 'nein'
            ELSE 'kein Ortholog' END                            AS erhalten_ecoli,
       CASE WHEN b.is_essential = 1 THEN 'ungeeignet (Y essentiell)'
            WHEN b.anzahl_arten_erhalten > 0
              OR b.throughput IN ('Low', 'Both') THEN 'Top-Kandidat'
            ELSE 'Kandidat (nur Screen)' END                    AS bewertung
FROM bewertet b
JOIN gene gx              ON gx.gene_id = b.gene_id
JOIN gene gy              ON gy.gene_id = b.partner_id
JOIN interaction_type t   ON t.severity = b.max_severity
ORDER BY rang, gy.symbol;


-- ---------------------------------------------------------------------
-- Abfrage 1b: Kurzfassung von Abfrage 1
-- Nur Gen X, Partner Y und Rang. Essentielle Partner fallen weg,
-- es werden nur die 10 besten Partner angezeigt (gleiche Reihung wie Abfrage 1:
-- Stärke, Erhaltung über die Arten, gezielt bestätigt).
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


-- ---------------------------------------------------------------------
-- Abfrage 2: Gen suchen
-- Findet ein humanes Gen über Symbol, Synonym oder externe ID
-- (Entrez, UniProt, OMA ...). Hilft, wenn Abfrage 1 nichts liefert.
-- ---------------------------------------------------------------------
SELECT g.gene_id, g.symbol, 'SYMBOL' AS gefunden_ueber, g.symbol AS wert
FROM gene g
WHERE g.taxid = 9606 AND UPPER(g.symbol) = UPPER(:gen)
UNION
SELECT g.gene_id, g.symbol, 'SYNONYM', s.synonym_name
FROM gene g
JOIN gene_synonym s ON s.gene_id = g.gene_id
WHERE g.taxid = 9606 AND UPPER(s.synonym_name) = UPPER(:gen)
UNION
SELECT g.gene_id, g.symbol, gi.id_type, gi.id_value
FROM gene g
JOIN gene_identifier gi ON gi.gene_id = g.gene_id
WHERE g.taxid = 9606 AND UPPER(gi.id_value) = UPPER(:gen);


-- ---------------------------------------------------------------------
-- Abfrage 3: Evidenz im Detail für ein Paar X–Y
-- Alle Einzelnachweise mit Publikation, Throughput, Bemerkungen, Phänotyp.
-- :gen = Gen X, :partner = Gen Y (jeweils Symbol)
-- ---------------------------------------------------------------------
SELECT gx.symbol                         AS gen_x,
       gy.symbol                         AS partner_y,
       e.type_name                       AS typ,
       e.interaction_id                  AS biogrid_id,
       p.pubmed_id,
       p.first_author,
       p.year,
       e.throughput,
       i.qualifications,
       (SELECT LISTAGG(ph.name, ', ') WITHIN GROUP (ORDER BY ph.name)
        FROM interaction_phenotype ip
        JOIN phenotype ph ON ph.ontology_id = ip.ontology_id
        WHERE ip.interaction_id = e.interaction_id)   AS phaenotyp
FROM v_interaction_both e
JOIN gene gx         ON gx.gene_id = e.gene_id
JOIN gene gy         ON gy.gene_id = e.partner_id
JOIN interaction i   ON i.interaction_id = e.interaction_id
JOIN publication p   ON p.pubmed_id = e.pubmed_id
WHERE gx.taxid = 9606
  AND UPPER(gx.symbol) = UPPER(:gen)
  AND UPPER(gy.symbol) = UPPER(:partner)
  AND e.severity IS NOT NULL
ORDER BY p.year DESC, p.pubmed_id;


-- ---------------------------------------------------------------------
-- Abfrage 4: Welche Orthologe stecken hinter der Erhaltung?
-- Zeigt für das Paar X–Y die konkreten Interaktionen in Ratte / E. coli.
-- ---------------------------------------------------------------------
SELECT o.name                AS organismus,
       gxo.symbol            AS ortholog_x,
       gyo.symbol            AS ortholog_y,
       e.type_name           AS typ,
       e.score,
       e.pubmed_id
FROM gene gx
JOIN gene gy                ON gy.taxid = 9606 AND UPPER(gy.symbol) = UPPER(:partner)
JOIN orthology ox           ON ox.human_gene_id = gx.gene_id
JOIN orthology oy           ON oy.human_gene_id = gy.gene_id
JOIN v_interaction_both e   ON e.gene_id = ox.ortholog_gene_id
                           AND e.partner_id = oy.ortholog_gene_id
JOIN gene gxo               ON gxo.gene_id = ox.ortholog_gene_id
JOIN gene gyo               ON gyo.gene_id = oy.ortholog_gene_id
JOIN organism o             ON o.taxid = gxo.taxid
WHERE gx.taxid = 9606
  AND UPPER(gx.symbol) = UPPER(:gen)
ORDER BY o.name, e.severity DESC NULLS LAST, e.score;


-- ---------------------------------------------------------------------
-- Abfrage 5: Übersicht – humane Gene mit den meisten SL-Partnern
-- Gute Startpunkte für Gen X; zeigt auch, wie viele Partner nicht
-- essentiell sind (= potenzielle Targets).
-- ---------------------------------------------------------------------
SELECT g.symbol                                                     AS gen,
       COUNT(*)                                                     AS anzahl_sl_partner,
       SUM(CASE WHEN ess.is_essential = 0 THEN 1 ELSE 0 END)        AS nicht_essentielle_partner,
       SUM(CASE WHEN ess.is_essential = 1 THEN 1 ELSE 0 END)        AS essentielle_partner,
       SUM(CASE WHEN p.anzahl_publikationen > 1 THEN 1 ELSE 0 END)  AS partner_mehrfach_belegt
FROM v_sl_partner p
JOIN gene g                ON g.gene_id = p.gene_id
LEFT JOIN essentiality ess ON ess.gene_id = p.partner_id
GROUP BY g.symbol
ORDER BY anzahl_sl_partner DESC
FETCH FIRST 20 ROWS ONLY;


-- ---------------------------------------------------------------------
-- Abfrage 6: Über die Arten erhaltene SL-Paare (gesamte Datenbank)
-- Humane SL-Paare, deren Orthologe in E. coli negativ genetisch oder in
-- der Ratte überhaupt interagieren. Jedes Paar nur einmal (X < Y).
-- ---------------------------------------------------------------------
SELECT gx.symbol                                      AS gen_x,
       gy.symbol                                      AS gen_y,
       p.anzahl_publikationen,
       NVL(eco.anzahl_sl_evidenz, 0)                  AS ecoli_negativ_genetisch,
       NVL(rat.anzahl_interaktionen, 0)               AS ratte_interaktionen,
       CASE ex.is_essential WHEN 1 THEN 'ja' WHEN 0 THEN 'nein' ELSE 'unbekannt' END AS x_essentiell,
       CASE ey.is_essential WHEN 1 THEN 'ja' WHEN 0 THEN 'nein' ELSE 'unbekannt' END AS y_essentiell
FROM v_sl_partner p
JOIN gene gx                         ON gx.gene_id = p.gene_id
JOIN gene gy                         ON gy.gene_id = p.partner_id
LEFT JOIN essentiality ex            ON ex.gene_id = p.gene_id
LEFT JOIN essentiality ey            ON ey.gene_id = p.partner_id
LEFT JOIN v_ortholog_interaction eco ON eco.human_gene_id = p.gene_id
                                    AND eco.human_partner_id = p.partner_id
                                    AND eco.taxid = 316407
LEFT JOIN v_ortholog_interaction rat ON rat.human_gene_id = p.gene_id
                                    AND rat.human_partner_id = p.partner_id
                                    AND rat.taxid = 10116
WHERE p.gene_id < p.partner_id
  AND (eco.anzahl_sl_evidenz > 0 OR rat.anzahl_interaktionen > 0)
ORDER BY ecoli_negativ_genetisch DESC, ratte_interaktionen DESC, p.anzahl_publikationen DESC;
