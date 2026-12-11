# ERD – Synthetic Lethality Datenbank

Ziel: Zu einem mutierten humanen Gen X alle synthetisch letalen Partner finden, nach Interaktionsstärke, Evidenz und Essentialität bewerten und prüfen, ob die Beziehung über Orthologe auch in *Rattus norvegicus* bzw. *E. coli K-12* vorkommt.

```mermaid
erDiagram
    ORGANISM ||--o{ GENE : "hat"
    GENE ||--o{ GENE_IDENTIFIER : "hat"
    GENE ||--o{ GENE_SYNONYM : "hat"
    GENE ||--o| ESSENTIALITY : "hat"
    ESSENTIALITY ||--o{ ESSENTIALITY_PUBLICATION : "belegt durch"
    PUBLICATION ||--o{ ESSENTIALITY_PUBLICATION : "belegt"
    GENE ||--o{ INTERACTION : "Interaktor A"
    GENE ||--o{ INTERACTION : "Interaktor B"
    INTERACTION_TYPE ||--o{ INTERACTION : "klassifiziert"
    DETECTION_METHOD ||--o{ INTERACTION : "nachgewiesen mit"
    PUBLICATION ||--o{ INTERACTION : "beschreibt"
    INTERACTION ||--o{ INTERACTION_PHENOTYPE : "zeigt"
    PHENOTYPE ||--o{ INTERACTION_PHENOTYPE : "tritt auf in"
    GENE ||--o{ ORTHOLOGY : "humanes Gen"
    GENE ||--o{ ORTHOLOGY : "Ortholog"

    ORGANISM {
        int    taxid PK "NCBI Taxonomy ID, z.B. 9606, 10116, 316407"
        string name "z.B. Homo sapiens"
        string oma_code "HUMAN, RATNO, ECOBW"
    }

    GENE {
        int    gene_id PK "Surrogat-Schlüssel"
        int    taxid FK
        string symbol "z.B. TP53, dnaK"
    }

    GENE_IDENTIFIER {
        int    gene_id PK, FK
        string id_type PK "ENTREZ, UNIPROT, UNIPROT_NAME, OMA, SYSTEMATIC"
        string id_value PK "z.B. 7157, P04637, HUMAN03689"
    }

    GENE_SYNONYM {
        int    gene_id PK, FK
        string synonym_name PK "SYNONYM ist in Oracle reserviert"
    }

    ESSENTIALITY {
        int     gene_id PK, FK "nur humane Gene"
        int     is_essential "0 / 1 (Oracle hat kein BOOLEAN)"
    }

    ESSENTIALITY_PUBLICATION {
        int gene_id PK, FK
        int pubmed_id PK, FK
    }

    INTERACTION {
        int    interaction_id PK "BioGRID Interaction ID"
        int    gene_a_id FK
        int    gene_b_id FK
        int    type_id FK
        int    method_id FK "nullable, fehlt in der SL-Datei"
        int    pubmed_id FK
        string throughput "nullable: High, Low, Both (nur SL-Datei)"
        float  score "nullable"
        string qualifications "nullable, Freitext"
        string source_db "BIOGRID"
    }

    INTERACTION_TYPE {
        int    type_id PK
        string psi_mi_id UK "z.B. MI:2370"
        string name "synthetic lethality, negative genetic, physical association"
        string category "genetic, physical"
        int    severity "nullable: 1 = SGD, 2 = negative genetic, 3 = SL"
    }

    DETECTION_METHOD {
        int    method_id PK
        string psi_mi_id "nullable, z.B. MI:0254"
        string name "z.B. genetic interference"
    }

    PUBLICATION {
        int    pubmed_id PK
        string first_author "z.B. Babu M"
        int    year
    }

    PHENOTYPE {
        string ontology_id PK "z.B. APO:0000112"
        string name "z.B. inviable"
    }

    INTERACTION_PHENOTYPE {
        int    interaction_id PK, FK
        string ontology_id PK, FK
    }

    ORTHOLOGY {
        int    human_gene_id PK, FK
        int    ortholog_gene_id PK, FK
        int    oma_group "nullable"
    }
```

## Kern-Interaktionstypen

Die drei wichtigsten Typen für das Modell bilden eine Stufenfolge. Sie wird über `INTERACTION_TYPE.severity` abgebildet:

| severity | Typ | PSI-MI | Bedeutung |
|---|---|---|---|
| 1 | Synthetic Growth Defect | MI:2369 | Doppelmutante wächst deutlich schlechter als erwartet |
| 2 | Negative Genetic | MI:2373 | Quantitativ (Score) schlechtere Fitness als erwartet, z. B. E. coli SGA |
| 3 | Synthetic Lethality | MI:2370 | Doppelmutante ist nicht lebensfähig |

Alle anderen Typen (physische Interaktionen, positive genetic, rescue usw.) haben `severity = NULL` und zählen nicht als SL-Evidenz.

## Designentscheidungen

- **Externe IDs in eigener Tabelle `GENE_IDENTIFIER`.** Entrez, SwissProt, OMA-ID und systematischer Name liegen als Zeilen (`id_type`, `id_value`) neben dem Gen, nur das Symbol bleibt in `GENE`. So braucht es keine nullable Spalten, ein Gen kann mehrere IDs desselben Typs haben (z. B. mehrere UniProt-Accessions), und neue ID-Typen kommen ohne Schemaänderung dazu. Das ist nötig, weil E. coli nur über SwissProt bzw. Symbol mit OMA verknüpft werden kann. Die Entrez-IDs von W3110 (`129xxxxx`) kommen in OMA nicht vor.
- **Eine Tabelle `INTERACTION` für alle Interaktionsarten.** Humane SL-Paare (MI:2370), negative genetische Interaktionen von E. coli (MI:2373, SL-Ersatz) und physische Interaktionen der Ratte unterscheiden sich nur über `INTERACTION_TYPE`.
- **Stärke als Spalte statt eigener Tabellen.** SGD, negative genetic und SL sind alle genetische Interaktionen mit gleicher Struktur. Mit `severity` lassen sie sich sortieren und filtern (`severity >= 2`), ohne dass `INTERACTION` aufgeteilt wird.
- **Eine Zeile pro Interaktion und Publikation**, so wie in BioGRID. Wie stark ein Paar belegt ist, ergibt sich aus der Anzahl der Zeilen mit demselben Genpaar.
- **Paare normalisiert speichern.** Beim Import gilt `gene_a_id < gene_b_id`, damit (A,B) und (B,A) nicht doppelt zählen. In der SL-Datei gibt es 36 solcher Duplikate.
- **Mehrwertige Felder aufgelöst.** Synonyme und Phänotypen (in den Quellen `|`-getrennt) liegen in eigenen Tabellen. `Throughput` wird auf `High`, `Low` oder `Both` abgebildet.
- **`ORTHOLOGY` ist gerichtet**, von Mensch zu Ratte oder E. coli, weil die OMA-Dateien immer HUMAN-zu-X-Paare liefern. Den OMA-Beziehungstyp (1:1, 1:n, …) speichern wir nicht, für die Abfrage zählt nur, ob ein Ortholog existiert.
- **`ESSENTIALITY` ist optional (1:0..1)**, weil Daten nur für humane Gene vorliegen.
- **Nur relevante Zeilen importiert.** Aus der SL-Datei nur Mensch–Mensch-Paare (Rest ist v. a. Hefe, die in OMA fehlt), aus den MITAB-Dateien nur Interaktionen innerhalb der Art.
- **UniProt-Entry-Names getrennt.** OMA liefert teils Accessions (`P04637`), teils Entry-Names (`HSPA9_HUMAN`). Letztere werden als `UNIPROT_NAME` gespeichert und bei E. coli über das Symbol zugeordnet (`DNAK_ECOLI` → `dnaK`).
- **Platzhalter-Score.** `score = -20.0000002` (25.670-mal in W3110) wird beim Import als `NULL` behandelt.

## Datei → Tabelle

| Quelldatei | Tabellen |
|---|---|
| `BIOGRID-SYSTEM-Synthetic_Lethality-5.0.263.tab3.txt` | GENE, GENE_IDENTIFIER, GENE_SYNONYM, INTERACTION, PUBLICATION, PHENOTYPE, INTERACTION_PHENOTYPE |
| `BIOGRID-ORGANISM-Escherichia_coli_K12_W3110-4.4.225.mitab.txt` | GENE, GENE_IDENTIFIER, INTERACTION, PUBLICATION, DETECTION_METHOD |
| `BIOGRID-ORGANISM-Rattus_norvegicus-4.4.225.mitab.txt` | GENE, GENE_IDENTIFIER, INTERACTION, PUBLICATION, DETECTION_METHOD |
| `G-HumanEssential.tsv` | ESSENTIALITY, ESSENTIALITY_PUBLICATION, PUBLICATION |
| `OMA-Pairs_HUMAN-RATNO_*.csv` | GENE_IDENTIFIER (OMA, UNIPROT, UNIPROT_NAME), ORTHOLOGY |
| `OMA-Pairs_HUMAN-ECOBW_*.csv` | GENE_IDENTIFIER (OMA, UNIPROT, UNIPROT_NAME), ORTHOLOGY |

## Kernabfrage (Gen X)

1. Das humane Gen X über `GENE.symbol` oder über `GENE_IDENTIFIER` (z. B. `id_type = 'ENTREZ'`) suchen.
2. In `INTERACTION` alle Einträge mit `severity IS NOT NULL`, an denen X beteiligt ist → Partner Y. Pro Y zählt die höchste gefundene Stufe (SL > negative genetic > SGD).
3. Für jedes Y:
   - `ESSENTIALITY` prüfen. Ist Y essentiell, ist es ein schlechtes Target.
   - Evidenz zählen: Anzahl Publikationen, Throughput.
   - Über `ORTHOLOGY` die Orthologe X' und Y' bestimmen und nachsehen, ob es zwischen ihnen eine Interaktion in Ratte oder E. coli gibt (Erhaltung über die Arten). Bei E. coli zählt dafür v. a. *negative genetic*, weil dort kaum SL-Einträge existieren.
