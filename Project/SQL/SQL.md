# SQL

Alle Skripte sind für Oracle geschrieben und werden in DataGrip ausgeführt. Der Import ist in [`../Import/README.md`](../Import/README.md) beschrieben.

| Datei | Inhalt |
|---|---|
| `00_drop_tables.sql` | Löscht alle Tabellen |
| `01_create_tables.sql` | Tabellen, Constraints und Indizes laut ERD |
| `02_import_vorbereiten.sql` | Fremdschlüssel vor dem CSV-Import deaktivieren |
| `03_import_abschliessen.sql` | Fremdschlüssel aktivieren und prüfen, Zeilenanzahl |
| `04_views.sql` | Hilfs-Views für die Abfragen |
| `05_abfragen.sql` | Abfragen zum Projektziel |
| `abfrage_1.sql` | Abfrage 1b allein (Kurzfassung der Kernabfrage) |
| `ddl_dml.sql` | Abgabe: DDL (00, 01, 04) und DML (Import 02, 03) in einer Datei |

## Views

- **`v_interaction_both`**: jede Interaktion in beide Richtungen (`gene_id` → `partner_id`), damit man nicht immer `gene_a_id` und `gene_b_id` prüfen muss
- **`v_sl_partner`**: humane SL-Partner pro Genpaar, mit stärkster Evidenz, Anzahl Interaktionen und Publikationen und Throughput
- **`v_ortholog_interaction`**: Interaktionen zwischen Orthologen (Ratte, E. coli), zurückübersetzt auf das humane Genpaar

## Abfragen

`:gen` und `:partner` sind Parameter, DataGrip fragt beim Ausführen danach (Symbol wie `KRAS` oder Entrez-ID wie `3845`).

1. **SL-Partner von Gen X mit Bewertung** (Kernabfrage): stärkste Evidenz, Publikationen, Throughput, Essentialität, Erhaltung in Ratte / E. coli. Reihung nach Target-Eignung: nicht essentiell → Stärke (SL > negative genetic > SGD) → Erhaltung über die Arten → gezielt bestätigt (Low Throughput). Anzahl Interaktionen und Publikationen zählen nicht, gleich gute Partner haben denselben Rang.
   - **1b. Kurzfassung:** nur Gen X, Partner Y und Rang, die 10 besten nicht essentiellen Partner
2. **Gen suchen** über Symbol, Synonym oder ID
3. **Einzelnachweise** für ein Paar X–Y (Publikation, Bemerkungen, Phänotyp)
4. **Ortholog-Interaktionen** für ein Paar X–Y
5. **Übersicht:** Gene mit den meisten SL-Partnern
6. **Über die Arten erhaltene SL-Paare** in der ganzen Datenbank

### Bewertung in Abfrage 1

| Bewertung | Bedingung |
|---|---|
| ungeeignet (Y essentiell) | Y ist essentiell, Ausschalten würde auch gesunde Zellen töten |
| Top-Kandidat | nicht essentiell und (in einer anderen Art erhalten oder Low-Throughput-Bestätigung) |
| Kandidat (nur Screen) | nicht essentiell, aber nur aus High-Throughput-Screens |

## Bekannte Grenzen der Daten

- Mit den aktuellen Daten ist **kein einziges** humanes SL-Paar über Orthologe erhalten. Abfrage 6 liefert daher keine Zeilen. Grund: Nur 571 SL-Paare haben auf beiden Seiten ein Ratten-Ortholog und nur 2 ein E.-coli-Ortholog. Die Ratten-Daten enthalten außerdem nur physische Interaktionen.
- Einige wichtige Gene fehlen im OMA-Export (z. B. **KRAS**), dort steht „kein Ortholog“.
- Für manche Partner gibt es keine Essentialitätsdaten („unbekannt“).
