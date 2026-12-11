-- =====================================================================
-- Vor dem CSV-Import: Fremdschlüssel deaktivieren
-- Dann ist die Reihenfolge beim Import in DataGrip egal.
-- =====================================================================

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
