-- =====================================================================
-- Synthetic Lethality Datenbank – DDL/DML-Skript (Oracle)
-- Umsetzung von ERD/ERD.md
--
-- Ablauf in DataGrip:
--   1. Teil 1 (DDL) und Teil 2a ausführen
--   2. CSV-Dateien importieren (siehe Teil 2b)
--   3. Teil 2c ausführen
-- Danach können die Abfragen (05_abfragen.sql, abfrage_1.sql) ausgeführt werden.
-- =====================================================================


-- #####################################################################
-- TEIL 1: DDL
-- #####################################################################

-- ---------------------------------------------------------------------
-- 1a. Alle Tabellen löschen
-- Fehler "ORA-00942: table or view does not exist" beim ersten Lauf ignorieren
-- ---------------------------------------------------------------------

DROP TABLE interaction_phenotype    CASCADE CONSTRAINTS PURGE;
DROP TABLE interaction              CASCADE CONSTRAINTS PURGE;
DROP TABLE phenotype                CASCADE CONSTRAINTS PURGE;
DROP TABLE detection_method         CASCADE CONSTRAINTS PURGE;
DROP TABLE interaction_type         CASCADE CONSTRAINTS PURGE;
DROP TABLE orthology                CASCADE CONSTRAINTS PURGE;
DROP TABLE essentiality_publication CASCADE CONSTRAINTS PURGE;
DROP TABLE essentiality             CASCADE CONSTRAINTS PURGE;
DROP TABLE publication              CASCADE CONSTRAINTS PURGE;
DROP TABLE gene_synonym             CASCADE CONSTRAINTS PURGE;
DROP TABLE gene_identifier          CASCADE CONSTRAINTS PURGE;
DROP TABLE gene                     CASCADE CONSTRAINTS PURGE;
DROP TABLE organism                 CASCADE CONSTRAINTS PURGE;


-- ---------------------------------------------------------------------
-- 1b. Tabellen, Constraints und Indizes anlegen
-- ---------------------------------------------------------------------

CREATE TABLE organism (
    taxid       NUMBER(10)      CONSTRAINT pk_organism PRIMARY KEY,
    name        VARCHAR2(100)   NOT NULL,
    oma_code    VARCHAR2(10)    CONSTRAINT uq_organism_oma UNIQUE
);

CREATE TABLE gene (
    gene_id     NUMBER(10)      CONSTRAINT pk_gene PRIMARY KEY,
    taxid       NUMBER(10)      NOT NULL CONSTRAINT fk_gene_organism REFERENCES organism (taxid),
    symbol      VARCHAR2(100)
);

CREATE TABLE gene_identifier (
    gene_id     NUMBER(10)      CONSTRAINT fk_gene_identifier_gene REFERENCES gene (gene_id),
    id_type     VARCHAR2(20)    CONSTRAINT ck_gene_identifier_type
                                CHECK (id_type IN ('ENTREZ', 'UNIPROT', 'UNIPROT_NAME', 'OMA', 'SYSTEMATIC')),
    id_value    VARCHAR2(50),
    CONSTRAINT pk_gene_identifier PRIMARY KEY (gene_id, id_type, id_value)
);

-- SYNONYM ist in Oracle ein reserviertes Wort, daher synonym_name
CREATE TABLE gene_synonym (
    gene_id       NUMBER(10)    CONSTRAINT fk_gene_synonym_gene REFERENCES gene (gene_id),
    synonym_name  VARCHAR2(255),
    CONSTRAINT pk_gene_synonym PRIMARY KEY (gene_id, synonym_name)
);

CREATE TABLE publication (
    pubmed_id     NUMBER(10)    CONSTRAINT pk_publication PRIMARY KEY,
    first_author  VARCHAR2(100),
    year          NUMBER(4)
);

CREATE TABLE essentiality (
    gene_id       NUMBER(10)    CONSTRAINT pk_essentiality PRIMARY KEY
                                CONSTRAINT fk_essentiality_gene REFERENCES gene (gene_id),
    is_essential  NUMBER(1)     NOT NULL CONSTRAINT ck_essentiality_bool CHECK (is_essential IN (0, 1))
);

CREATE TABLE essentiality_publication (
    gene_id     NUMBER(10)      CONSTRAINT fk_ess_pub_essentiality REFERENCES essentiality (gene_id),
    pubmed_id   NUMBER(10)      CONSTRAINT fk_ess_pub_publication REFERENCES publication (pubmed_id),
    CONSTRAINT pk_essentiality_publication PRIMARY KEY (gene_id, pubmed_id)
);

CREATE TABLE interaction_type (
    type_id     NUMBER(5)       CONSTRAINT pk_interaction_type PRIMARY KEY,
    psi_mi_id   VARCHAR2(10)    NOT NULL CONSTRAINT uq_interaction_type_psi UNIQUE,
    name        VARCHAR2(100)   NOT NULL,
    category    VARCHAR2(20)    NOT NULL CONSTRAINT ck_interaction_type_cat CHECK (category IN ('genetic', 'physical')),
    -- 1 = synthetic growth defect, 2 = negative genetic, 3 = synthetic lethality, sonst NULL
    severity    NUMBER(1)       CONSTRAINT ck_interaction_type_sev CHECK (severity BETWEEN 1 AND 3)
);

CREATE TABLE detection_method (
    method_id   NUMBER(5)       CONSTRAINT pk_detection_method PRIMARY KEY,
    psi_mi_id   VARCHAR2(10),
    name        VARCHAR2(100)   NOT NULL
);

CREATE TABLE phenotype (
    ontology_id VARCHAR2(20)    CONSTRAINT pk_phenotype PRIMARY KEY,
    name        VARCHAR2(255)
);

CREATE TABLE interaction (
    interaction_id  NUMBER(10)      CONSTRAINT pk_interaction PRIMARY KEY,
    gene_a_id       NUMBER(10)      NOT NULL CONSTRAINT fk_interaction_gene_a REFERENCES gene (gene_id),
    gene_b_id       NUMBER(10)      NOT NULL CONSTRAINT fk_interaction_gene_b REFERENCES gene (gene_id),
    type_id         NUMBER(5)       NOT NULL CONSTRAINT fk_interaction_type REFERENCES interaction_type (type_id),
    method_id       NUMBER(5)       CONSTRAINT fk_interaction_method REFERENCES detection_method (method_id),
    pubmed_id       NUMBER(10)      NOT NULL CONSTRAINT fk_interaction_publication REFERENCES publication (pubmed_id),
    throughput      VARCHAR2(4)     CONSTRAINT ck_interaction_throughput CHECK (throughput IN ('High', 'Low', 'Both')),
    score           NUMBER,
    qualifications  VARCHAR2(4000),
    source_db       VARCHAR2(20)    NOT NULL,
    -- Paare normalisiert: (A,B) und (B,A) werden gleich gespeichert
    CONSTRAINT ck_interaction_pair CHECK (gene_a_id <= gene_b_id)
);

CREATE TABLE interaction_phenotype (
    interaction_id  NUMBER(10)      CONSTRAINT fk_int_phen_interaction REFERENCES interaction (interaction_id),
    ontology_id     VARCHAR2(20)    CONSTRAINT fk_int_phen_phenotype REFERENCES phenotype (ontology_id),
    CONSTRAINT pk_interaction_phenotype PRIMARY KEY (interaction_id, ontology_id)
);

CREATE TABLE orthology (
    human_gene_id     NUMBER(10)    CONSTRAINT fk_orthology_human REFERENCES gene (gene_id),
    ortholog_gene_id  NUMBER(10)    CONSTRAINT fk_orthology_ortholog REFERENCES gene (gene_id),
    oma_group         NUMBER(10),
    CONSTRAINT pk_orthology PRIMARY KEY (human_gene_id, ortholog_gene_id)
);

-- Indizes für die Abfragen (Primärschlüssel sind automatisch indiziert)
CREATE INDEX ix_gene_taxid             ON gene (taxid);
CREATE INDEX ix_gene_symbol            ON gene (UPPER(symbol));
CREATE INDEX ix_gene_identifier_value  ON gene_identifier (id_type, id_value);
CREATE INDEX ix_interaction_gene_a     ON interaction (gene_a_id, gene_b_id);
CREATE INDEX ix_interaction_gene_b     ON interaction (gene_b_id, gene_a_id);
CREATE INDEX ix_interaction_type       ON interaction (type_id);
CREATE INDEX ix_orthology_ortholog     ON orthology (ortholog_gene_id);


-- ---------------------------------------------------------------------
-- 1c. Views für die Abfragen
-- ---------------------------------------------------------------------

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


-- #####################################################################
-- TEIL 2: DML
-- Die Daten werden nicht über INSERT-Anweisungen eingefügt, sondern aus
-- CSV-Dateien importiert. Die Daten umfassen über 450.000 Zeilen
-- (z. B. interaction mit 208.406 Zeilen).
-- #####################################################################

-- ---------------------------------------------------------------------
-- 2a. Vor dem CSV-Import: Fremdschlüssel deaktivieren
-- Dann ist die Reihenfolge beim Import in DataGrip egal.
-- ---------------------------------------------------------------------

BEGIN
    FOR c IN (SELECT table_name, constraint_name
              FROM user_constraints
              WHERE constraint_type = 'R'
                AND table_name IN ('GENE', 'GENE_IDENTIFIER', 'GENE_SYNONYM', 'ESSENTIALITY',
                                   'ESSENTIALITY_PUBLICATION', 'INTERACTION',
                                   'INTERACTION_PHENOTYPE', 'ORTHOLOGY'))
    LOOP
        EXECUTE IMMEDIATE 'ALTER TABLE ' || c.table_name || ' DISABLE CONSTRAINT ' || c.constraint_name;
    END LOOP;
END;
/


-- ---------------------------------------------------------------------
-- 2b. CSV-Import (manuell in DataGrip)
--
-- Die CSV-Dateien liegen in Project/Import/csv/, eine Datei pro Tabelle
-- (Dateiname = Tabellenname). Sie werden mit Project/Import/prepare_data.py
-- aus den Rohdaten in Project/Daten/ erzeugt:
--     python3 Project/Import/prepare_data.py
--
-- Import: im Database-Explorer Rechtsklick auf die Tabelle
--   -> "Import Data from File..." -> passende Datei aus csv/ wählen
--   - Format: CSV, "First row is header" anhaken
--   - Leere Werte werden zu NULL
--
-- Genaue Beschreibung: Project/Import/README.md
-- ---------------------------------------------------------------------


-- ---------------------------------------------------------------------
-- 2c. Nach dem CSV-Import: Fremdschlüssel wieder aktivieren (prüft alle
-- Daten) und Zeilenanzahl kontrollieren
-- ---------------------------------------------------------------------
BEGIN
    FOR c IN (SELECT table_name, constraint_name
              FROM user_constraints
              WHERE constraint_type = 'R'
                AND status = 'DISABLED'
                AND table_name IN ('GENE', 'GENE_IDENTIFIER', 'GENE_SYNONYM', 'ESSENTIALITY',
                                   'ESSENTIALITY_PUBLICATION', 'INTERACTION',
                                   'INTERACTION_PHENOTYPE', 'ORTHOLOGY'))
    LOOP
        EXECUTE IMMEDIATE 'ALTER TABLE ' || c.table_name || ' ENABLE VALIDATE CONSTRAINT ' || c.constraint_name;
    END LOOP;
END;
/

-- Statistiken aktualisieren, damit der Optimizer die Indizes richtig nutzt
BEGIN
    DBMS_STATS.GATHER_SCHEMA_STATS(ownname => USER);
END;
/

-- Erwartet:
-- ORGANISM 3, GENE 43716, GENE_IDENTIFIER 107625, GENE_SYNONYM 8346, PUBLICATION 966,
-- ESSENTIALITY 18528, ESSENTIALITY_PUBLICATION 56338, INTERACTION_TYPE 10,
-- DETECTION_METHOD 12, PHENOTYPE 3, INTERACTION 208406, INTERACTION_PHENOTYPE 2191,
-- ORTHOLOGY 22077
SELECT 'ORGANISM' AS tabelle, COUNT(*) AS anzahl FROM organism
UNION ALL SELECT 'GENE', COUNT(*) FROM gene
UNION ALL SELECT 'GENE_IDENTIFIER', COUNT(*) FROM gene_identifier
UNION ALL SELECT 'GENE_SYNONYM', COUNT(*) FROM gene_synonym
UNION ALL SELECT 'PUBLICATION', COUNT(*) FROM publication
UNION ALL SELECT 'ESSENTIALITY', COUNT(*) FROM essentiality
UNION ALL SELECT 'ESSENTIALITY_PUBLICATION', COUNT(*) FROM essentiality_publication
UNION ALL SELECT 'INTERACTION_TYPE', COUNT(*) FROM interaction_type
UNION ALL SELECT 'DETECTION_METHOD', COUNT(*) FROM detection_method
UNION ALL SELECT 'PHENOTYPE', COUNT(*) FROM phenotype
UNION ALL SELECT 'INTERACTION', COUNT(*) FROM interaction
UNION ALL SELECT 'INTERACTION_PHENOTYPE', COUNT(*) FROM interaction_phenotype
UNION ALL SELECT 'ORTHOLOGY', COUNT(*) FROM orthology;

-- Sichtprobe: Gibt es humane SL-Paare mit Symbolen?
SELECT ga.symbol AS gen_a, gb.symbol AS gen_b, t.name AS typ, p.first_author, p.year
FROM interaction i
JOIN gene ga ON ga.gene_id = i.gene_a_id
JOIN gene gb ON gb.gene_id = i.gene_b_id
JOIN interaction_type t ON t.type_id = i.type_id
JOIN publication p ON p.pubmed_id = i.pubmed_id
WHERE t.severity = 3
FETCH FIRST 10 ROWS ONLY;
