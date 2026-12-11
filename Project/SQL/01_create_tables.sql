-- =====================================================================
-- Synthetic Lethality Datenbank – Tabellen anlegen (Oracle)
-- Umsetzung von ERD/ERD.md
-- Reihenfolge: zuerst 00_drop_tables.sql (falls schon vorhanden), dann dieses Skript
-- =====================================================================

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
