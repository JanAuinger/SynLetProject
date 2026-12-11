-- =====================================================================
-- Nach dem CSV-Import: Fremdschlüssel wieder aktivieren (prüft alle Daten)
-- und Zeilenanzahl mit der Ausgabe von prepare_data.py vergleichen.
-- =====================================================================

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
