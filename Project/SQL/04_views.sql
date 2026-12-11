-- =====================================================================
-- Views für die Abfragen (Oracle)
-- =====================================================================

-- Jede Interaktion in beide Richtungen: gene_id -> partner_id.
-- Weil Paare normalisiert gespeichert sind (gene_a_id <= gene_b_id), muss man
-- sonst bei jeder Abfrage beide Spalten prüfen.
CREATE OR REPLACE VIEW v_interaction_both AS
SELECT i.gene_a_id AS gene_id, i.gene_b_id AS partner_id,
       i.interaction_id, i.pubmed_id, i.throughput, i.score,
       t.type_id, t.name AS type_name, t.category, t.severity
FROM interaction i
JOIN interaction_type t ON t.type_id = i.type_id
UNION ALL
SELECT i.gene_b_id, i.gene_a_id,
       i.interaction_id, i.pubmed_id, i.throughput, i.score,
       t.type_id, t.name, t.category, t.severity
FROM interaction i
JOIN interaction_type t ON t.type_id = i.type_id
WHERE i.gene_a_id <> i.gene_b_id;


-- Humane SL-Partner, ein Datensatz pro Genpaar (in beide Richtungen).
-- Zählt nur Typen mit severity (SGD, negative genetic, SL).
CREATE OR REPLACE VIEW v_sl_partner AS
SELECT e.gene_id,
       e.partner_id,
       MAX(e.severity)               AS max_severity,
       COUNT(*)                      AS anzahl_interaktionen,
       COUNT(DISTINCT e.pubmed_id)   AS anzahl_publikationen,
       CASE
           WHEN MAX(CASE WHEN e.throughput IN ('Low', 'Both')  THEN 1 ELSE 0 END) = 1
            AND MAX(CASE WHEN e.throughput IN ('High', 'Both') THEN 1 ELSE 0 END) = 1 THEN 'Both'
           WHEN MAX(CASE WHEN e.throughput IN ('Low', 'Both')  THEN 1 ELSE 0 END) = 1 THEN 'Low'
           WHEN MAX(CASE WHEN e.throughput = 'High'            THEN 1 ELSE 0 END) = 1 THEN 'High'
       END                           AS throughput
FROM v_interaction_both e
JOIN gene g ON g.gene_id = e.gene_id
WHERE g.taxid = 9606
  AND e.severity IS NOT NULL
GROUP BY e.gene_id, e.partner_id;


-- Interaktionen zwischen Orthologen, zurückübersetzt auf das humane Genpaar.
-- Beispiel: Gibt es zwischen X' und Y' (Ratte / E. coli) eine Interaktion,
-- erscheint hier die Zeile (X, Y, taxid).
CREATE OR REPLACE VIEW v_ortholog_interaction AS
SELECT ox.human_gene_id,
       oy.human_gene_id                                       AS human_partner_id,
       g.taxid,
       MAX(e.severity)                                        AS max_severity,
       COUNT(DISTINCT e.interaction_id)                       AS anzahl_interaktionen,
       COUNT(DISTINCT CASE WHEN e.severity IS NOT NULL THEN e.interaction_id END)
                                                              AS anzahl_sl_evidenz,
       COUNT(DISTINCT CASE WHEN e.category = 'physical' THEN e.interaction_id END)
                                                              AS anzahl_physisch
FROM orthology ox
JOIN gene g                 ON g.gene_id = ox.ortholog_gene_id
JOIN v_interaction_both e   ON e.gene_id = ox.ortholog_gene_id
JOIN orthology oy           ON oy.ortholog_gene_id = e.partner_id
GROUP BY ox.human_gene_id, oy.human_gene_id, g.taxid;
