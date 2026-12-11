# Datenimport (Oracle / DataGrip)

`prepare_data.py` liest die Rohdaten aus `Project/Daten`, vergibt die Schlüssel und schreibt pro Tabelle eine CSV-Datei nach `csv/` (Dateiname = Tabellenname, Spaltennamen = Spalten der Tabelle).

## Ablauf

1. CSVs erzeugen (nur Python 3, keine Pakete nötig):
   ```bash
   python3 Project/Import/prepare_data.py
   ```
2. In DataGrip auf der Oracle-Connection ausführen:
   - `SQL/00_drop_tables.sql` (nur wenn die Tabellen schon existieren)
   - `SQL/01_create_tables.sql`
   - `SQL/02_import_vorbereiten.sql` (deaktiviert die Fremdschlüssel)
3. CSVs importieren: im Database-Explorer Rechtsklick auf die Tabelle → **Import Data from File…** → passende Datei aus `csv/` wählen.
   - Format: CSV, **First row is header** anhaken
   - Leere Werte werden zu `NULL`
   - Wegen Schritt 2 ist die Reihenfolge egal. `interaction.csv` (~208.000 Zeilen) dauert am längsten.
4. `SQL/03_import_abschliessen.sql` ausführen: aktiviert und prüft die Fremdschlüssel und zeigt die Zeilenanzahl.
5. `SQL/04_views.sql` ausführen, danach die Abfragen in `SQL/05_abfragen.sql`.

## Erwartete Zeilen

| Tabelle | Zeilen |
|---|---:|
| organism | 3 |
| gene | 43.716 |
| gene_identifier | 107.625 |
| gene_synonym | 8.346 |
| publication | 966 |
| essentiality | 18.528 |
| essentiality_publication | 56.338 |
| interaction_type | 10 |
| detection_method | 12 |
| phenotype | 3 |
| interaction | 208.406 |
| interaction_phenotype | 2.191 |
| orthology | 22.077 |

## Was beim Aufbereiten passiert

- **SL-Datei:** nur Paare mit Mensch–Mensch (2.255 von 21.771 Zeilen). Der Rest ist v. a. Hefe, und Hefe ist in OMA nicht enthalten.
- **E. coli W3110 / Ratte:** nur Interaktionen innerhalb der Art, Mensch–Ratte-Paare usw. fallen weg.
- **Gene** werden über die Entrez-ID zusammengeführt. Gene, die nur in OMA oder in der Essentialitäts-Datei vorkommen, haben kein Symbol (`symbol = NULL`).
- **OMA → E. coli** wird über die UniProt-Accession bzw. über das Symbol aus dem UniProt-Entry-Name verknüpft (`DNAK_ECOLI` → `dnaK`), weil die OMA-Entrez-IDs nicht zu W3110 passen. 274 von 488 OMA-E.-coli-Genen werden so gefunden.
- **UniProt-Entry-Names** (z. B. `HSPA9_HUMAN`) aus OMA werden als `id_type = 'UNIPROT_NAME'` gespeichert, Accessions (z. B. `P04637`) als `UNIPROT`.
- Platzhalter-Score `-20.0000002` → `NULL`, HTML-Entities in `qualifications` (`&gt;`) werden dekodiert.
