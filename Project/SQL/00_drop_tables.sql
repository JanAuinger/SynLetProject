-- =====================================================================
-- Alle Tabellen der Synthetic Lethality Datenbank löschen (Oracle)
-- Fehler "ORA-00942: table or view does not exist" beim ersten Lauf ignorieren
-- =====================================================================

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
